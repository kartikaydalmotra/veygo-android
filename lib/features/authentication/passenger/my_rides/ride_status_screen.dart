import '../../../safety/safety_screen.dart';
import '../../../ratings/ride_rating_dialog.dart';
import '../../../ride_completion/widgets/ride_completion_summary.dart';
import '../../../ride_history/widgets/ride_payment_breakdown.dart';

import 'dart:async';

import '../widgets/passenger_trip_map.dart';
import 'passenger_live_map.dart';

import 'package:flutter/material.dart';

import '../../../../core/routing/app_route_observer.dart';

import 'package:flutter/services.dart';

import '../../../support/support_screen.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/network/api_client.dart';
import '../../../../models/ride_model.dart';
import '../../../../services/booking_service.dart';
import '../../../../services/ride_otp_service.dart';
import '../../../../services/driver_rating_service.dart';
import '../../../ride_otp/widgets/passenger_otp_card.dart';

class RideStatusScreen extends StatefulWidget {
  final RideModel ride;
  const RideStatusScreen({super.key, required this.ride});
  @override
  State<RideStatusScreen> createState() => _RideStatusScreenState();
}

class _RideStatusScreenState extends State<RideStatusScreen>
    with WidgetsBindingObserver, RouteAware {
  final _service = BookingService();
  final _otpService = RideOtpService();

  String? _passengerOtp;
  bool _otpLoading = false;
  int _otpEpoch = 0;
  int _rideRefreshEpoch = 0;
  Timer? _otpExpiryTimer;

  PageRoute<dynamic>? _subscribedRoute;

  bool get _otpEligible =>
      _authorized &&
      _foreground &&
      _fresh &&
      !_cancelling &&
      _ride.id == widget.ride.id &&
      (_status == 'accepted' || _status == 'arriving');

  bool get _otpRouteVisible =>
      mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  void _clearOtp() {
    _otpEpoch++;
    _otpExpiryTimer?.cancel();
    _otpExpiryTimer = null;
    _passengerOtp = null;
    _otpLoading = false;
  }

  bool _otpRequestCurrent(int epoch, int bookingId) {
    return mounted &&
        epoch == _otpEpoch &&
        _otpEligible &&
        _otpRouteVisible &&
        _ride.id == bookingId;
  }

  Future<void> _refreshPassengerOtp() async {
    if (!mounted || !_otpEligible || !_otpRouteVisible || _otpLoading) {
      return;
    }

    final epoch = ++_otpEpoch;
    final bookingId = _ride.id;
    final driverId = _ride.driverId;

    setState(() {
      _otpLoading = true;
    });

    try {
      final token = await _api.getToken();

      if (!_otpRequestCurrent(epoch, bookingId) || driverId != _ride.driverId) {
        return;
      }

      if (token == null || token.isEmpty) {
        setState(_clearOtp);
        return;
      }

      final result = await _otpService.getPassengerOtp(
        bookingId,
        expectedAccessToken: token,
      );

      if (!_otpRequestCurrent(epoch, bookingId) || driverId != _ride.driverId) {
        return;
      }

      setState(() {
        _passengerOtp = result.otp;
        _otpLoading = false;

        _otpExpiryTimer?.cancel();

        _otpExpiryTimer = Timer(const Duration(seconds: 15), () {
          if (!mounted || epoch != _otpEpoch) {
            return;
          }

          if (_passengerOtp != null) {
            setState(_clearOtp);
          }
        });
      });
    } catch (_) {
      if (!_otpRequestCurrent(epoch, bookingId) || driverId != _ride.driverId) {
        return;
      }

      setState(() {
        _passengerOtp = null;
        _otpLoading = false;
      });
    } finally {
      if (mounted && epoch == _otpEpoch && _otpLoading) {
        setState(() {
          _otpLoading = false;

          if (!_otpEligible || !_otpRouteVisible) {
            _passengerOtp = null;
          }
        });
      }
    }
  }

  Widget _buildPassengerOtpCard() {
    if (!_otpEligible || !_otpRouteVisible) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: PassengerOtpCard(
        otp: _passengerOtp,
        loading: _otpLoading && _passengerOtp == null,
        authorized: _otpEligible,
        onRetry: _otpLoading ? null : () => unawaited(_refreshPassengerOtp()),
      ),
    );
  }

  final _api = ApiClient.instance;
  late RideModel _ride;
  late int _generation;
  Timer? _timer;
  bool _busy = false, _cancelling = false, _fresh = false, _foreground = true;
  String? _error;
  String get _status => _ride.status.trim().toLowerCase();
  bool get _terminal =>
      ['completed', 'cancelled', 'declined'].contains(_status);
  bool get _trackable => [
    'accepted',
    'arriving',
    'in_progress',
    'ongoing',
    'started',
  ].contains(_status);
  bool get _canCancel =>
      ['pending', 'confirmed', 'accepted', 'arriving'].contains(_status);
  bool get _authorized => _api.isAuthenticationCurrent(_generation);

  @override
  void initState() {
    super.initState();
    _ride = widget.ride;
    _generation = _api.authenticationGeneration;
    WidgetsBinding.instance.addObserver(this);

    _foreground =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
    _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;

    setState(() {
      _foreground = state == AppLifecycleState.resumed;
      _rideRefreshEpoch++;
      _fresh = false;
      _clearOtp();
      _clearAssignedDriverRating();
    });

    if (_foreground) {
      unawaited(_refresh());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final route = ModalRoute.of(context);

    if (route is PageRoute<dynamic> && route != _subscribedRoute) {
      if (_subscribedRoute != null) {
        appRouteObserver.unsubscribe(this);
      }

      _subscribedRoute = route;
      appRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPushNext() {
    if (!mounted) return;

    if (_passengerOtp != null || _otpLoading) {
      setState(_clearOtp);
    } else {
      _clearOtp();
    }
  }

  @override
  void didPopNext() {
    if (mounted && _otpEligible) {
      unawaited(_refreshPassengerOtp());
    }
  }

  @override
  void dispose() {
    appRouteObserver.unsubscribe(this);
    _subscribedRoute = null;

    _rideRefreshEpoch++;
    _clearOtp();
    _clearAssignedDriverRating();
    _otpExpiryTimer?.cancel();
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted || _busy || _cancelling || !_foreground) {
      return;
    }

    if (!_authorized) {
      setState(() {
        _fresh = false;
        _clearOtp();
        _clearAssignedDriverRating();
        _error = 'Your sign-in session has changed.';
      });

      _timer?.cancel();
      return;
    }

    final refreshEpoch = ++_rideRefreshEpoch;

    _busy = true;

    try {
      final rides = await _service.getMyBookings();

      if (!mounted ||
          !_authorized ||
          !_foreground ||
          _cancelling ||
          refreshEpoch != _rideRefreshEpoch) {
        return;
      }

      final matches = rides.where((r) => r.id == widget.ride.id);

      if (matches.isEmpty) {
        throw Exception('Ride not available.');
      }

      final latest = matches.first;

      setState(() {
        final previousStatus = _status;
        final previousDriverId = _ride.driverId;

        _ride = latest;
        _fresh = true;
        _error = null;

        if (!_otpEligible ||
            previousStatus != _status ||
            previousDriverId != _ride.driverId) {
          _clearOtp();
        }

        if (!_driverRatingEligible || previousDriverId != _ride.driverId) {
          _clearAssignedDriverRating();
        }
      });

      if (_terminal) {
        _timer?.cancel();
      }

      if (_otpEligible) {
        unawaited(_refreshPassengerOtp());
      }

      if (_driverRatingEligible) {
        unawaited(_refreshAssignedDriverRating());
      }
    } catch (_) {
      if (mounted && refreshEpoch == _rideRefreshEpoch) {
        setState(() {
          _fresh = false;
          _clearOtp();
          _clearAssignedDriverRating();
          _error = 'Unable to refresh ride. Please retry.';
        });
      }
    } finally {
      _busy = false;
    }
  }

  final _driverRatingService = DriverRatingService();

  DriverRatingSummary? _assignedDriverRating;

  bool _driverRatingLoading = false;

  int _driverRatingEpoch = 0;

  int? _ratingRequestedDriver;

  DateTime? _driverRatingAttemptedAt;

  bool get _driverRatingEligible =>
      mounted &&
      _authorized &&
      !_api.credentialsChanging &&
      _foreground &&
      _fresh &&
      !_cancelling &&
      _ride.id == widget.ride.id &&
      (_ride.driverId ?? 0) > 0 &&
      _trackable;

  void _clearAssignedDriverRating() {
    _driverRatingEpoch++;
    _assignedDriverRating = null;
    _driverRatingLoading = false;
    _ratingRequestedDriver = null;
    _driverRatingAttemptedAt = null;
  }

  bool _driverRatingRequestCurrent(int epoch, int bookingId, int driverId) {
    return _driverRatingEligible &&
        _driverRatingEpoch == epoch &&
        _ride.id == bookingId &&
        _ride.driverId == driverId;
  }

  Future<void> _refreshAssignedDriverRating() async {
    if (!_driverRatingEligible) {
      return;
    }

    final bookingId = _ride.id;
    final driverId = _ride.driverId!;

    if (_ratingRequestedDriver != driverId) {
      _clearAssignedDriverRating();
    }

    if (_driverRatingLoading) return;

    final attemptedAt = _driverRatingAttemptedAt;

    if (attemptedAt != null &&
        DateTime.now().difference(attemptedAt) < const Duration(seconds: 60)) {
      return;
    }

    final epoch = ++_driverRatingEpoch;

    setState(() {
      _ratingRequestedDriver = driverId;
      _driverRatingLoading = true;
      _driverRatingAttemptedAt = DateTime.now();
    });

    try {
      final token = await _api.getToken();

      if (!_driverRatingRequestCurrent(epoch, bookingId, driverId)) {
        return;
      }

      if (token == null || token.isEmpty) {
        setState(_clearAssignedDriverRating);
        return;
      }

      final result = await _driverRatingService.getAssignedDriverRating(
        bookingId: bookingId,
        driverId: driverId,
        expectedAccessToken: token,
      );

      if (!_driverRatingRequestCurrent(epoch, bookingId, driverId)) {
        return;
      }

      setState(() {
        _assignedDriverRating = result;
      });
    } catch (_) {
      if (_driverRatingRequestCurrent(epoch, bookingId, driverId)) {
        setState(() {
          _assignedDriverRating = null;
        });
      }
    } finally {
      if (mounted && _driverRatingEpoch == epoch) {
        setState(() {
          _driverRatingLoading = false;

          if (!_driverRatingEligible || _ride.driverId != driverId) {
            _clearAssignedDriverRating();
          }
        });
      }
    }
  }

  Widget _buildAssignedDriverRating() {
    if (!_driverRatingEligible) {
      return const SizedBox.shrink();
    }

    final rating = _assignedDriverRating;

    if (rating == null ||
        rating.bookingId != _ride.id ||
        rating.driverId != _ride.driverId) {
      if (_driverRatingLoading) {
        return const SizedBox(
          width: 15,
          height: 15,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: AppTheme.greenDark,
          ),
        );
      }

      return const Tooltip(
        message: 'Driver rating unavailable',
        child: Text(
          '\u2014',
          style: TextStyle(color: AppTheme.secondaryText, fontSize: 14),
        ),
      );
    }

    if (rating.reviewCount == 0) {
      return const Tooltip(
        message: 'No reviews yet',
        child: Text(
          'New',
          style: TextStyle(
            color: AppTheme.greenDark,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }

    return Semantics(
      label:
          '${rating.displayLabel} out of 5 stars, '
          '${rating.reviewCount} reviews',
      child: Tooltip(
        message: '${rating.reviewCount} reviews',
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.star_rounded, color: Color(0xFFFFB800), size: 21),
            const SizedBox(width: 3),
            Text(
              rating.displayLabel,
              style: const TextStyle(
                color: AppTheme.heading,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _ratingOpen = false;

  Future<void> _openDriverRating() async {
    if (!_authorized ||
        !_foreground ||
        !_fresh ||
        _status != 'completed' ||
        _ratingOpen) {
      return;
    }

    setState(() => _ratingOpen = true);

    try {
      final submitted = await showRideRatingDialog(
        context,
        rideId: _ride.id,
        ratingDriver: true,
      );

      if (!mounted || !_authorized) return;

      if (submitted == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Thank you for your rating!'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _ratingOpen = false);
      }
    }
  }

  Future<void> _cancel() async {
    if (_cancelling || !_fresh || !_canCancel || !_authorized) return;
    final confirmedRideId = _ride.id;
    final confirmedStatus = _ride.status;
    final confirmedFee =
        _ride.paymentMethod == 'wallet' &&
            ['accepted', 'arriving'].contains(_ride.status)
        ? (_ride.reservedFarePaise < 1000 ? _ride.reservedFarePaise : 1000)
        : 0;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this ride?'),
        content: Text(
          confirmedFee > 0
              ? 'A cancellation fee of INR ${(confirmedFee / 100).toStringAsFixed(2)} will be deducted from your wallet. The remaining reservation will be released.'
              : 'Your booking request will be cancelled without a cancellation fee.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep ride'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel ride'),
          ),
        ],
      ),
    );
    if (!mounted || yes != true || !_authorized || !_canCancel || _cancelling) {
      return;
    }
    setState(() {
      _cancelling = true;
      _clearAssignedDriverRating();
    });
    try {
      if (_ride.id != confirmedRideId || _ride.status != confirmedStatus) {
        throw Exception('Ride status changed. Please confirm again.');
      }
      await _service.cancelBooking(
        confirmedRideId,
        confirmedFeePaise: confirmedFee,
      );
    } catch (e) {
      if (mounted && _authorized) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) {
        setState(() => _cancelling = false);
        await _refresh();
      }
    }
  }

  String get _headline {
    switch (_status) {
      case 'pending':
        return _ride.scheduledTime?.isNotEmpty == true
            ? 'Scheduled booking requested'
            : 'Finding your driver';
      case 'confirmed':
        return 'Booking confirmed';
      case 'accepted':
        return 'Driver assigned';
      case 'arriving':
        return 'Driver is on the way';
      case 'in_progress':
      case 'ongoing':
      case 'started':
        return 'Your ride is in progress';
      case 'completed':
        return 'Ride completed';
      case 'cancelled':
        return 'Ride cancelled';
      default:
        return _status.replaceAll('_', ' ');
    }
  }

  bool get _searching =>
      _fresh && _status == 'pending' && _ride.scheduledTime?.isNotEmpty != true;

  String get _statusDescription {
    if (_error != null) return _error!;
    if (!_fresh) return 'Checking latest status...';

    switch (_status) {
      case 'pending':
        return _searching
            ? 'Looking for available drivers near you.'
            : 'Your scheduled ride request has been received.';
      case 'confirmed':
        return 'Your booking has been confirmed.';
      case 'accepted':
        return 'A driver has accepted your ride.';
      case 'arriving':
        return 'Get ready at your pickup location.';
      case 'in_progress':
      case 'ongoing':
      case 'started':
        return 'You are on your way to your destination.';
      case 'completed':
        return 'Thank you for riding with Veygo.';
      case 'cancelled':
        return 'This booking has been cancelled.';
      case 'declined':
        return 'This booking was declined.';
      default:
        return 'View your latest ride details below.';
    }
  }

  String get _vehicleName {
    switch (_ride.vehicle.toLowerCase()) {
      case 'bike':
        return 'Veygo Bike';
      case 'auto':
        return 'Veygo Auto';
      case 'car':
        return 'Veygo Car';
      default:
        return _ride.vehicle;
    }
  }

  IconData get _statusIcon {
    switch (_status) {
      case 'completed':
        return Icons.check_circle_outline;
      case 'cancelled':
      case 'declined':
        return Icons.cancel_outlined;
      case 'arriving':
        return Icons.near_me_outlined;
      case 'in_progress':
      case 'ongoing':
      case 'started':
        return Icons.navigation_outlined;
      default:
        return Icons.local_taxi_outlined;
    }
  }

  void _openSafety() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SafetyScreen(
          rideReference: (_authorized && _fresh && !_terminal && _ride.id > 0)
              ? _ride.id.toString()
              : null,
        ),
      ),
    );
  }

  BoxDecoration _panelDecoration({
    Color color = Colors.white,
    double radius = 20,
  }) {
    return BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: AppTheme.border),
    );
  }

  Widget _mapButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    Color color = AppTheme.heading,
  }) {
    return Material(
      color: Colors.white,
      elevation: 2,
      shadowColor: const Color(0x18000000),
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, color: color),
        constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      ),
    );
  }

  Widget _mapHeader(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final shortScreen = screenHeight < 600;
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 20.8;

    final mapHeight = (screenHeight * (shortScreen || largeText ? 0.36 : 0.43))
        .clamp(shortScreen ? 180.0 : (largeText ? 220.0 : 300.0), 480.0)
        .toDouble();

    return SizedBox(
      height: mapHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_authorized && _fresh && _trackable)
            PassengerLiveMap(
              key: ValueKey('${_ride.id}:$_status:${_ride.driverId}'),
              rideId: _ride.id,
              status: _status,
              pickup: _ride.pickupPoint,
              destination: _ride.dropPoint,
              vehicle: _ride.vehicle,
              topInset: topInset + 65,
            )
          else
            PassengerTripMap(
              pickup: _ride.pickupPoint,
              destination: _ride.dropPoint,
              height: mapHeight,
              edgeToEdge: true,
            ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topInset + 85,
            child: const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xF5FFFFFF),
                      Color(0xBFFFFFFF),
                      Color(0x00FFFFFF),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: topInset + 8,
            left: 14,
            right: 14,
            child: Row(
              children: [
                _mapButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Back',
                  onPressed: () => Navigator.pop(context),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(30),
                      ),
                      child: Text(
                        _ride.displayId,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.heading,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                _mapButton(
                  icon: Icons.sos_rounded,
                  tooltip: 'Safety and emergency SOS',
                  color: const Color(0xFFDC2626),
                  onPressed: _openSafety,
                ),
              ],
            ),
          ),
          Positioned(
            right: 14,
            bottom: 16,
            child: _mapButton(
              icon: Icons.refresh_rounded,
              tooltip: 'Refresh ride status',
              onPressed: _refresh,
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusPanel() {
    final failed = _status == 'cancelled' || _status == 'declined';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (_searching)
              const _DriverSearchRadar()
            else
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: failed
                      ? const Color(0xFFFEF2F2)
                      : const Color(0xFFE6F9ED),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _statusIcon,
                  size: 29,
                  color: failed ? const Color(0xFFDC2626) : AppTheme.greenDark,
                ),
              ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _headline,
                    style: const TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.heading,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _statusDescription,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: _error == null
                            ? AppTheme.secondaryText
                            : const Color(0xFFB45309),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_searching) ...[
          const SizedBox(height: 18),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: const LinearProgressIndicator(
              minHeight: 4,
              color: AppTheme.green,
              backgroundColor: AppTheme.border,
            ),
          ),
        ],
      ],
    );
  }

  Widget _vehiclePanel() {
    final vehicle = _ride.vehicle.toLowerCase();
    final supported = const ['bike', 'auto', 'car'].contains(vehicle);

    final fare = _ride.finalFare ?? _ride.estimatedFare;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _panelDecoration(color: AppTheme.background),
      child: Row(
        children: [
          if (supported)
            Image.asset(
              'assets/images/passenger_$vehicle.png',
              width: 76,
              height: 64,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const SizedBox(
                width: 76,
                child: Icon(
                  Icons.local_taxi_outlined,
                  color: AppTheme.greenDark,
                  size: 38,
                ),
              ),
            )
          else
            const SizedBox(width: 76, child: Icon(Icons.local_taxi_outlined)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _vehicleName,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.heading,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '${_ride.passengers} '
                  '${_ride.passengers == 1 ? "passenger" : "passengers"}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.secondaryText,
                  ),
                ),
                Text(
                  _ride.scheduledTime?.isNotEmpty == true
                      ? 'Scheduled ride'
                      : 'Ride Now',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.secondaryText,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '\u20B9${fare.toStringAsFixed(2)}',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.heading,
                  ),
                ),
                Text(
                  _ride.finalFare == null ? 'Estimated fare' : 'Final fare',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.secondaryText,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _locationRow({
    required String label,
    required String value,
    required IconData icon,
    required bool pickup,
  }) {
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: pickup ? const Color(0xFFE6F9ED) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(
            icon,
            size: 23,
            color: pickup ? AppTheme.greenDark : AppTheme.heading,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.secondaryText,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                value.isEmpty ? 'Location unavailable' : value,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.heading,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tripPanel() {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: _panelDecoration(),
      child: Column(
        children: [
          _locationRow(
            label: 'Pickup location',
            value: _ride.pickup,
            icon: Icons.my_location,
            pickup: true,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: 42,
              height: 27,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  3,
                  (_) => Container(
                    width: 2,
                    height: 4,
                    margin: const EdgeInsets.symmetric(vertical: 2),
                    color: const Color(0xFFA3B5AA),
                  ),
                ),
              ),
            ),
          ),
          _locationRow(
            label: 'Destination',
            value: _ride.drop,
            icon: Icons.location_on_outlined,
            pickup: false,
          ),
        ],
      ),
    );
  }

  Widget _metricCard({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _panelDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppTheme.greenDark, size: 23),
          const SizedBox(height: 10),
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: AppTheme.secondaryText),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppTheme.heading,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppTheme.secondaryText, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.secondaryText,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.heading,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w800,
        color: AppTheme.heading,
      ),
    );
  }

  Widget _ratingPanel() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _panelDecoration(color: AppTheme.background),
      child: Column(
        children: [
          const Icon(Icons.star_rounded, color: Color(0xFFFFB800), size: 42),
          const SizedBox(height: 8),
          _sectionTitle('How was your ride?'),
          const SizedBox(height: 6),
          const Text(
            'Rate your driver and share your experience.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.secondaryText),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _ratingOpen ? null : _openDriverRating,
              icon: const Icon(Icons.star_outline),
              label: const Text('Rate / view rating'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentBreakdown() {
    if (!_authorized ||
        !_foreground ||
        !_fresh ||
        _cancelling ||
        _ride.id != widget.ride.id) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: RidePaymentBreakdown(
        key: ValueKey('payment-${_ride.id}'),
        ride: _ride,
      ),
    );
  }

  Widget _buildCompletedRideScreen(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppTheme.heading,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          'Ride completed',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh ride',
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          color: AppTheme.greenDark,
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
            children: [
              RideCompletionSummary(
                rideReference: _ride.displayId,
                isDriver: false,
                finalFare: _ride.finalFare,
                distanceKm: _ride.distanceKm,
                paymentLabel: _ride.paymentLabel,
              ),

              if (_ride.driverName?.trim().isNotEmpty == true) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: _panelDecoration(),
                  child: Row(
                    children: [
                      const CircleAvatar(
                        radius: 26,
                        backgroundColor: Color(0xFFE6F9ED),
                        child: Icon(
                          Icons.person_outline,
                          color: AppTheme.greenDark,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Your driver',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.secondaryText,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _ride.driverName!,
                              style: const TextStyle(
                                color: AppTheme.heading,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 18),
              _ratingPanel(),

              const SizedBox(height: 22),
              _vehiclePanel(),

              const SizedBox(height: 24),
              _sectionTitle('Your trip'),
              const SizedBox(height: 12),
              _tripPanel(),
              _buildPaymentBreakdown(),

              if (_ride.bookingTime.isNotEmpty ||
                  _ride.scheduledTime?.isNotEmpty == true) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: _panelDecoration(radius: 16),
                  child: Column(
                    children: [
                      if (_ride.bookingTime.isNotEmpty)
                        _detailRow(
                          Icons.calendar_today_outlined,
                          'Booked at',
                          _ride.bookingTime,
                        ),
                      if (_ride.scheduledTime?.isNotEmpty == true)
                        _detailRow(
                          Icons.schedule,
                          'Scheduled pickup',
                          _ride.scheduledTime!,
                        ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 20),
              const Divider(color: AppTheme.border),

              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.support_agent_rounded,
                  color: AppTheme.greenDark,
                ),
                title: const Text(
                  'Help & Support',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const SupportScreen(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: AppTheme.border)),
          ),
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.green,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 54),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
            ),
            onPressed: () => Navigator.of(context).maybePop(),
            child: const Text(
              'Done',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_authorized) {
      return const Scaffold(
        body: Center(child: Text('Sign-in session changed. Return to home.')),
      );
    }

    if (_fresh && _authorized && _status == 'completed') {
      return _buildCompletedRideScreen(context);
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Colors.white,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: Colors.white,
        body: RefreshIndicator(
          color: AppTheme.greenDark,
          onRefresh: _refresh,
          child: ListView(
            padding: EdgeInsets.zero,
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              _mapHeader(context),
              Container(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: AppTheme.border,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                      const SizedBox(height: 22),

                      _statusPanel(),

                      const SizedBox(height: 22),

                      _buildPassengerOtpCard(),

                      if (_fresh && _trackable) ...[
                        if (_ride.driverName?.isNotEmpty == true) ...[
                          Container(
                            padding: const EdgeInsets.all(15),
                            decoration: _panelDecoration(),
                            child: Row(
                              children: [
                                const CircleAvatar(
                                  radius: 25,
                                  backgroundColor: Color(0xFFE6F9ED),
                                  child: Icon(
                                    Icons.person_outline,
                                    color: AppTheme.greenDark,
                                    size: 28,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Your driver',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: AppTheme.secondaryText,
                                        ),
                                      ),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              _ride.driverName!,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 18,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          _buildAssignedDriverRating(),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                      ],

                      _vehiclePanel(),

                      const SizedBox(height: 22),
                      _sectionTitle('Your trip'),
                      const SizedBox(height: 12),
                      _tripPanel(),
                      _buildPaymentBreakdown(),

                      const SizedBox(height: 14),

                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _metricCard(
                              icon: Icons.route_outlined,
                              label: 'Trip distance',
                              value: _ride.distanceKm == null
                                  ? 'Unavailable'
                                  : '${_ride.distanceKm!.toStringAsFixed(2)} km',
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _metricCard(
                              icon: Icons.payments_outlined,
                              label: 'Payment',
                              value: _ride.paymentLabel,
                            ),
                          ),
                        ],
                      ),

                      if (_ride.bookingTime.isNotEmpty ||
                          _ride.scheduledTime?.isNotEmpty == true) ...[
                        const SizedBox(height: 18),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: _panelDecoration(radius: 16),
                          child: Column(
                            children: [
                              if (_ride.bookingTime.isNotEmpty)
                                _detailRow(
                                  Icons.calendar_today_outlined,
                                  'Booked at',
                                  _ride.bookingTime,
                                ),
                              if (_ride.scheduledTime?.isNotEmpty == true)
                                _detailRow(
                                  Icons.schedule,
                                  'Scheduled pickup',
                                  _ride.scheduledTime!,
                                ),
                            ],
                          ),
                        ),
                      ],

                      const SizedBox(height: 20),
                      const Divider(color: AppTheme.border),

                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.support_agent_rounded,
                          color: AppTheme.greenDark,
                        ),
                        title: const Text(
                          'Help & Support',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => const SupportScreen(),
                          ),
                        ),
                      ),

                      if (_fresh && _canCancel) ...[
                        const SizedBox(height: 10),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFDC2626),
                            side: const BorderSide(color: Color(0xFFFECACA)),
                            minimumSize: const Size(0, 52),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(15),
                            ),
                          ),
                          onPressed: _cancelling ? null : _cancel,
                          child: Text(
                            _cancelling ? 'Cancelling...' : 'Cancel ride',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],

                      const SizedBox(height: 24),

                      const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.shield_outlined,
                            color: AppTheme.greenDark,
                            size: 17,
                          ),
                          SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Safe rides. Smarter campus travel.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11,
                                color: AppTheme.secondaryText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DriverSearchRadar extends StatefulWidget {
  const _DriverSearchRadar();

  @override
  State<_DriverSearchRadar> createState() => _DriverSearchRadarState();
}

class _DriverSearchRadarState extends State<_DriverSearchRadar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Searching for available drivers',
      child: Container(
        width: 60,
        height: 60,
        decoration: const BoxDecoration(
          color: Color(0xFFE6F9ED),
          shape: BoxShape.circle,
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFBCEBCD), width: 2),
              ),
            ),
            Container(
              width: 29,
              height: 29,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.green, width: 1.5),
              ),
            ),
            RotationTransition(
              turns: _controller,
              child: const SizedBox(
                width: 44,
                height: 44,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: 3,
                    height: 22,
                    child: ColoredBox(color: AppTheme.greenDark),
                  ),
                ),
              ),
            ),
            const CircleAvatar(radius: 4, backgroundColor: AppTheme.greenDark),
          ],
        ),
      ),
    );
  }
}
