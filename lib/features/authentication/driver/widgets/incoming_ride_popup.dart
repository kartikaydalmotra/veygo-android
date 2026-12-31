import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/design/veygo_responsive.dart';

import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../models/ride_offer_model.dart';
import '../../../../services/campus_location_service.dart';
import '../../../../services/driver_dispatch_controller.dart';
import '../../../../services/ride_alert_service.dart';

class IncomingRidePopup extends StatefulWidget {
  final RideOfferModel offer;

  final LatLng? driverPosition;

  const IncomingRidePopup({
    super.key,
    required this.offer,
    this.driverPosition,
  });

  // SHOW INCOMING RIDE POPUP

  static Future<void> show({
    required BuildContext context,
    required RideOfferModel offer,
    LatLng? driverPosition,
  }) async {
    if (offer.isExpired) return;

    await showModalBottomSheet<void>(
      context: context,

      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(
        maxWidth: VeygoResponsive.contentMaxWidth,
      ),
      isDismissible: false,

      enableDrag: false,

      backgroundColor: Colors.transparent,

      barrierColor: Colors.black54,

      builder: (context) {
        return IncomingRidePopup(offer: offer, driverPosition: driverPosition);
      },
    );
  }

  @override
  State<IncomingRidePopup> createState() => _IncomingRidePopupState();
}

class _IncomingRidePopupState extends State<IncomingRidePopup> {
  final DriverDispatchController _controller =
      DriverDispatchController.instance;

  final RideAlertService _alertService = RideAlertService.instance;

  bool _closing = false;

  bool _submitting = false;

  bool _accepting = false;

  // CURRENT OFFER INFORMATION

  RideOfferModel get _offer => widget.offer;

  int get _remainingSeconds => _offer.remainingSeconds;

  bool get _isUrgent => _remainingSeconds <= 10;

  Color get _countdownColor => _isUrgent ? Colors.red : AppTheme.green;

  bool get _isCurrentOffer =>
      _controller.currentOffer?.offerKey == _offer.offerKey;

  bool get _canAccept =>
      !_closing &&
      !_submitting &&
      _isCurrentOffer &&
      _controller.canAcceptOffer &&
      !_offer.isExpired;

  bool get _canDecline =>
      !_closing &&
      !_submitting &&
      _isCurrentOffer &&
      !_controller.processingOffer;

  // INITIALIZE POPUP

  @override
  void initState() {
    super.initState();

    // Dedicated countdown listener.
    _controller.addListener(_onControllerChanged);

    _controller.countdownListenable.addListener(_onCountdownChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _closing) return;

      if (!_isCurrentOffer ||
          _offer.isExpired ||
          !_controller.canReceiveRides) {
        _closePopup();

        return;
      }

      // START SOUND AND VIBRATION

      _alertService.startAlert(
        offerKey: _offer.offerKey,

        remainingSeconds: _offer.remainingSeconds,
      );
    });
  }

  void _onCountdownChanged() {
    if (!mounted || _closing) return;

    setState(() {});
  }

  // STOP ALERT FOR THIS OFFER ONLY

  void _stopOwnAlert() {
    if (_alertService.activeOfferKey == _offer.offerKey) {
      _alertService.stopAlert();
    }
  }

  // LISTEN TO DISPATCH CONTROLLER

  void _onControllerChanged() {
    if (!mounted || _closing) return;

    // Keep the popup visible while
    // acceptance or decline is processing.

    if (_submitting || _controller.processingOffer) {
      setState(() {});

      return;
    }

    // CLOSE WHEN OFFER IS NO LONGER VALID

    if (!_isCurrentOffer ||
        _offer.isExpired ||
        !_controller.isOnline ||
        _controller.isBusy ||
        !_controller.canReceiveRides) {
      _stopOwnAlert();

      _closePopup();

      return;
    }

    // Countdown is updated through its dedicated notifier.
  }

  // SAFELY CLOSE THE POPUP

  void _closePopup() {
    if (!mounted || _closing) return;

    _closing = true;

    _stopOwnAlert();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      final route = ModalRoute.of(context);

      final navigator = route?.navigator;

      if (route != null && navigator != null && route.isActive) {
        if (route.isCurrent) {
          navigator.pop();
        } else {
          navigator.removeRoute(route);
        }
      }
    });

    // Ensure a frame is scheduled even
    // when the app is otherwise idle.

    WidgetsBinding.instance.ensureVisualUpdate();
  }

  // ACCEPT INCOMING RIDE

  Future<void> _acceptRide() async {
    if (!_canAccept) return;

    setState(() {
      _submitting = true;
      _accepting = true;
    });

    _stopOwnAlert();

    try {
      await _controller.acceptCurrentOffer();

      if (!mounted) return;

      if (_controller.acceptedRide?.id == _offer.rideId) {
        unawaited(_alertService.playAcceptedFeedback());
      }

      // Dashboard will handle navigation
      // to the accepted active ride.
    } catch (error) {
      debugPrint('VEYGO POPUP ACCEPT ERROR: $error');
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
          _accepting = false;
        });

        _closePopup();
      }
    }
  }

  // DECLINE INCOMING RIDE

  Future<void> _declineRide() async {
    if (!_canDecline) return;

    setState(() {
      _submitting = true;
      _accepting = false;
    });

    _stopOwnAlert();

    try {
      await _controller.declineCurrentOffer();
    } catch (error) {
      debugPrint('VEYGO POPUP DECLINE ERROR: $error');
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
        });

        _closePopup();
      }
    }
  }

  // FORMAT VEHICLE NAME

  String get _vehicleName {
    final vehicle = _offer.vehicle.trim().toLowerCase();

    switch (vehicle) {
      case 'bike':
        return 'BIKE';

      case 'auto':
        return 'AUTO';

      case 'car':
        return 'CAR';

      case 'e-rickshaw':
      case 'e_rickshaw':
        return 'E-RICKSHAW';

      default:
        return vehicle.isEmpty ? 'VEHICLE' : vehicle.toUpperCase();
    }
  }

  // VEHICLE ICON

  IconData get _vehicleIcon {
    switch (_offer.vehicle.trim().toLowerCase()) {
      case 'bike':
        return Icons.two_wheeler;

      case 'auto':
      case 'e-rickshaw':
      case 'e_rickshaw':
        return Icons.electric_rickshaw;

      default:
        return Icons.directions_car_filled;
    }
  }

  // FORMAT TRIP DISTANCE

  String get _tripDistance {
    final distance = _offer.distanceKm;

    if (distance == null || !distance.isFinite || distance < 0) {
      return 'Distance unavailable';
    }

    if (distance < 1) {
      return '${(distance * 1000).round()} m trip';
    }

    return '${distance.toStringAsFixed(1)} km trip';
  }

  // FORMAT PASSENGER COUNT

  String get _passengerCount {
    final count = _offer.passengers;

    return count == 1 ? '1 passenger' : '$count passengers';
  }

  // CHECK SCHEDULED RIDE

  bool get _isScheduled {
    final scheduledTime = _offer.ride.scheduledTime;

    return scheduledTime != null && scheduledTime.trim().isNotEmpty;
  }

  // FORMAT SCHEDULED PICKUP TIME

  String get _scheduledTimeLabel {
    final raw = _offer.ride.scheduledTime;

    if (raw == null || raw.trim().isEmpty) {
      return 'Not specified';
    }

    final parsed = DateTime.tryParse(raw);

    if (parsed == null) {
      return raw;
    }

    final local = parsed.toLocal();

    final date =
        '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}/'
        '${local.year}';

    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;

    final minute = local.minute.toString().padLeft(2, '0');

    final period = local.hour >= 12 ? 'PM' : 'AM';

    return '$date, $hour:$minute $period';
  }

  // CLEAN UP

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);

    _controller.countdownListenable.removeListener(_onCountdownChanged);

    _stopOwnAlert();

    super.dispose();
  }

  // BUILD POPUP

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;

    final progress = (_remainingSeconds / 30).clamp(0.0, 1.0).toDouble();

    final pickup = CampusLocationService.cleanLabel(_offer.pickup);

    final drop = CampusLocationService.cleanLabel(_offer.drop);

    return PopScope(
      canPop: false,

      child: Container(
        constraints: BoxConstraints(maxHeight: screenHeight * 0.94),

        decoration: const BoxDecoration(
          color: Colors.white,

          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),

        child: SafeArea(
          top: false,

          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              VeygoResponsive.isCompact(context) ||
                      VeygoResponsive.hasLargeText(context)
                  ? 14
                  : 20,
              12,
              VeygoResponsive.isCompact(context) ||
                      VeygoResponsive.hasLargeText(context)
                  ? 14
                  : 20,
              20,
            ),

            child: Column(
              mainAxisSize: MainAxisSize.min,

              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                // TOP HANDLE

                Center(
                  child: Container(
                    width: 38,
                    height: 4,

                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,

                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                // POPUP HEADING AND COUNTDOWN
                Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,

                      decoration: BoxDecoration(
                        color: const Color(0xFFE8FAEF),

                        borderRadius: BorderRadius.circular(16),
                      ),

                      child: const Icon(
                        Icons.notifications_active,

                        color: AppTheme.greenDark,

                        size: 25,
                      ),
                    ),

                    const SizedBox(width: 12),

                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,

                        children: [
                          const Text(
                            'New ride request',

                            style: TextStyle(
                              fontSize: 20,

                              fontWeight: FontWeight.w800,

                              color: AppTheme.heading,
                            ),
                          ),

                          const SizedBox(height: 4),

                          Text(
                            _offer.displayId,

                            style: const TextStyle(
                              fontSize: 13,

                              fontWeight: FontWeight.w600,

                              color: AppTheme.secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // CIRCULAR COUNTDOWN
                    SizedBox(
                      width: 58,
                      height: 58,

                      child: Stack(
                        alignment: Alignment.center,

                        children: [
                          SizedBox.expand(
                            child: CircularProgressIndicator(
                              value: progress,

                              strokeWidth: 4,

                              backgroundColor: AppTheme.border,

                              valueColor: AlwaysStoppedAnimation<Color>(
                                _countdownColor,
                              ),
                            ),
                          ),

                          Semantics(
                            label:
                                '$_remainingSeconds seconds remaining to respond to ride request',
                            container: true,
                            child: ExcludeSemantics(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,

                                children: [
                                  Text(
                                    '$_remainingSeconds',

                                    style: TextStyle(
                                      fontSize: 20,

                                      fontWeight: FontWeight.w900,

                                      color: _countdownColor,
                                    ),
                                  ),

                                  const Text(
                                    'SEC',

                                    style: TextStyle(
                                      fontSize: 9,

                                      fontWeight: FontWeight.w600,

                                      color: AppTheme.secondaryText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 22),

                // ESTIMATED FARE CARD
                Container(
                  width: double.infinity,

                  padding: const EdgeInsets.all(18),

                  decoration: BoxDecoration(
                    color: AppTheme.background,

                    borderRadius: BorderRadius.circular(18),

                    border: Border.all(color: AppTheme.border),
                  ),

                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,

                          children: [
                            const Text(
                              'Estimated fare',

                              style: TextStyle(
                                fontSize: 13,

                                color: AppTheme.secondaryText,

                                fontWeight: FontWeight.w500,
                              ),
                            ),

                            const SizedBox(height: 5),

                            Text(
                              'â‚¹${_offer.fare.toStringAsFixed(2)}',

                              style: const TextStyle(
                                fontSize: 36,

                                fontWeight: FontWeight.w900,

                                color: AppTheme.greenDark,

                                letterSpacing: -1.5,
                              ),
                            ),
                          ],
                        ),
                      ),

                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,

                        children: [
                          Icon(
                            _vehicleIcon,

                            size: 32,

                            color: AppTheme.greenDark,
                          ),

                          const SizedBox(height: 5),

                          Text(
                            _vehicleName,

                            style: const TextStyle(
                              fontSize: 14,

                              fontWeight: FontWeight.w800,

                              color: AppTheme.heading,
                            ),
                          ),

                          const SizedBox(height: 4),

                          Text(
                            _tripDistance,

                            style: const TextStyle(
                              fontSize: 12,

                              color: AppTheme.secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // PASSENGER INFORMATION
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,

                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),

                        borderRadius: BorderRadius.circular(23),
                      ),

                      child: const Icon(
                        Icons.person_outline,

                        size: 26,

                        color: AppTheme.secondaryText,
                      ),
                    ),

                    const SizedBox(width: 12),

                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,

                        children: [
                          Text(
                            _offer.passengerName,

                            maxLines: 2,

                            overflow: TextOverflow.ellipsis,

                            style: const TextStyle(
                              fontSize: 15,

                              fontWeight: FontWeight.w700,

                              color: AppTheme.heading,
                            ),
                          ),

                          const SizedBox(height: 4),

                          Text(
                            _passengerCount,

                            style: const TextStyle(
                              fontSize: 12,

                              color: AppTheme.secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ),

                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),

                      decoration: BoxDecoration(
                        color: _isScheduled
                            ? const Color(0xFFFFF4DF)
                            : const Color(0xFFE8FAEF),

                        borderRadius: BorderRadius.circular(8),
                      ),

                      child: Text(
                        _isScheduled ? 'Scheduled' : 'Ride now',

                        style: TextStyle(
                          fontSize: 11,

                          fontWeight: FontWeight.w700,

                          color: _isScheduled
                              ? Colors.orange.shade900
                              : AppTheme.greenDark,
                        ),
                      ),
                    ),
                  ],
                ),

                const Divider(height: 32),

                // PICKUP LOCATION
                _RideLocationRow(
                  icon: Icons.radio_button_checked,

                  iconColor: AppTheme.greenDark,

                  title: 'PICKUP',

                  location: pickup,

                  subtitle: _offer.pickupDistanceLabel(widget.driverPosition),
                ),

                // CONNECTING DOTTED LINE
                Padding(
                  padding: const EdgeInsets.only(left: 11),

                  child: Column(
                    children: List.generate(
                      4,
                      (index) => Container(
                        width: 2,
                        height: 4,

                        margin: const EdgeInsets.only(bottom: 3),

                        color: Colors.grey.shade400,
                      ),
                    ),
                  ),
                ),

                // DESTINATION LOCATION
                _RideLocationRow(
                  icon: Icons.location_on,

                  iconColor: AppTheme.heading,

                  title: 'DESTINATION',

                  location: drop,
                ),

                // SCHEDULED RIDE INFORMATION
                if (_isScheduled) ...[
                  const SizedBox(height: 18),

                  Container(
                    width: double.infinity,

                    padding: const EdgeInsets.all(12),

                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF8EB),

                      borderRadius: BorderRadius.circular(12),
                    ),

                    child: Row(
                      children: [
                        Icon(Icons.schedule, color: Colors.orange.shade800),

                        const SizedBox(width: 10),

                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,

                            children: [
                              const Text(
                                'Scheduled pickup',

                                style: TextStyle(
                                  fontSize: 12,

                                  color: AppTheme.secondaryText,
                                ),
                              ),

                              const SizedBox(height: 4),

                              Text(
                                _scheduledTimeLabel,

                                style: const TextStyle(
                                  fontSize: 14,

                                  fontWeight: FontWeight.w700,

                                  color: AppTheme.heading,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 24),

                // LINEAR COUNTDOWN
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),

                  child: LinearProgressIndicator(
                    value: progress,

                    minHeight: 5,

                    backgroundColor: AppTheme.border,

                    valueColor: AlwaysStoppedAnimation<Color>(_countdownColor),
                  ),
                ),

                const SizedBox(height: 9),

                Center(
                  child: Semantics(
                    liveRegion: _submitting || _remainingSeconds <= 0,
                    child: Text(
                      _submitting
                          ? _accepting
                                ? 'Confirming your ride...'
                                : 'Declining request...'
                          : _remainingSeconds <= 0
                          ? 'Ride offer expired'
                          : 'Respond within '
                                '$_remainingSeconds seconds',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _isUrgent ? Colors.red : AppTheme.secondaryText,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                // ACCEPT AND DECLINE BUTTONS
                Row(
                  children: [
                    Expanded(
                      flex: 1,

                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 54),
                        child: OutlinedButton(
                          onPressed: _canDecline ? _declineRide : null,

                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.heading,

                            side: const BorderSide(color: AppTheme.border),

                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),

                          child: const Text(
                            'Decline',

                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(width: 12),

                    Expanded(
                      flex: 2,

                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 54),
                        child: ElevatedButton(
                          onPressed: _canAccept ? _acceptRide : null,

                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.green,

                            foregroundColor: Colors.white,

                            elevation: 0,

                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),

                          child: _submitting && _accepting
                              ? const SizedBox(
                                  width: 23,
                                  height: 23,

                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,

                                    color: Colors.white,
                                  ),
                                )
                              : const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,

                                  children: [
                                    Icon(Icons.check_circle_outline, size: 21),

                                    SizedBox(width: 8),

                                    Flexible(
                                      child: Text(
                                        'Accept Ride',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                const Center(
                  child: Text(
                    'VEYGO RIDE',

                    style: TextStyle(
                      fontSize: 10,

                      fontWeight: FontWeight.w800,

                      letterSpacing: 2,

                      color: AppTheme.secondaryText,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// REUSABLE PICKUP AND DESTINATION ROW

class _RideLocationRow extends StatelessWidget {
  final IconData icon;

  final Color iconColor;

  final String title;

  final String location;

  final String? subtitle;

  const _RideLocationRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.location,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        Icon(icon, size: 24, color: iconColor),

        const SizedBox(width: 13),

        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,

            children: [
              Text(
                title,

                style: const TextStyle(
                  fontSize: 10,

                  fontWeight: FontWeight.w700,

                  letterSpacing: 0.7,

                  color: AppTheme.secondaryText,
                ),
              ),

              const SizedBox(height: 5),

              Text(
                location.trim().isEmpty ? 'Location unavailable' : location,

                style: const TextStyle(
                  fontSize: 16,

                  fontWeight: FontWeight.w700,

                  color: AppTheme.heading,

                  height: 1.3,
                ),
              ),

              if (subtitle != null) ...[
                const SizedBox(height: 5),

                Text(
                  subtitle!,

                  style: const TextStyle(
                    fontSize: 12,

                    fontWeight: FontWeight.w500,

                    color: AppTheme.secondaryText,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
