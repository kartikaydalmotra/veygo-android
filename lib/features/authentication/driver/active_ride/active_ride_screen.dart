import '../../../safety/safety_screen.dart';
import '../../../ride_completion/driver_completion_screen.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/design/veygo_responsive.dart';

import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../models/ride_model.dart';
import '../../../../core/network/api_client.dart';
import '../../../../services/driver_service.dart';
import '../../../ride_otp/widgets/driver_otp_dialog.dart';
import '../../../../services/driver_tracking_controller.dart';
import '../../../../services/driver_dispatch_controller.dart';
import '../../../../services/campus_location_service.dart';
import '../../../../services/ride_alert_service.dart';
import '../../../../services/ride_lifecycle_controller.dart';
import 'driver_navigation_map.dart';

class ActiveRideScreen extends StatefulWidget {
  final RideModel ride;

  const ActiveRideScreen({super.key, required this.ride});

  @override
  State<ActiveRideScreen> createState() => _ActiveRideScreenState();
}

class _ActiveRideScreenState extends State<ActiveRideScreen>
    with WidgetsBindingObserver {
  final DriverService _driverService = DriverService();

  final DriverTrackingController _tracking = DriverTrackingController.instance;

  final DriverDispatchController _dispatch = DriverDispatchController.instance;

  final RideAlertService _alerts = RideAlertService.instance;

  final RideLifecycleController _lifecycle = RideLifecycleController.instance;
  bool _ending = false;
  bool _reactionScheduled = false;

  late RideModel _ride;
  late String _status;

  bool _loading = false;
  bool _verifying = false;
  bool _verified = false;
  bool _confirming = false;

  String? _error;

  // ACTIVE RIDE STATUS

  bool get _isActive =>
      const {'accepted', 'arriving', 'in_progress'}.contains(_status);

  bool get _isCompleted => _status == 'completed';

  bool get _trackingActive =>
      _tracking.rideId == _ride.id && _tracking.isTracking;

  // INITIALIZE ACTIVE RIDE

  @override
  void initState() {
    super.initState();

    _ride = widget.ride;

    _status = _ride.status.trim().toLowerCase();

    WidgetsBinding.instance.addObserver(this);

    _lifecycle.addListener(_onLifecycleChanged);

    _tracking.addListener(_onTrackingChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      _alerts.stopAlert();

      _dispatch.markRideActive(rideId: _ride.id);

      unawaited(_verifyActiveRide());
    });
  }

  // APP LIFECYCLE

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _isActive && !_loading) {
      unawaited(_verifyActiveRide());
    }
  }

  // VERIFY USING THE AUTHORITATIVE LIFECYCLE ENDPOINT

  Future<void> _verifyActiveRide() async {
    if (!mounted || _verifying || _loading || _ending) return;
    setState(() {
      _verifying = true;
      _verified = false;
    });
    try {
      await _lifecycle.startMonitoring(rideId: _ride.id);
      if (!mounted) return;
      if (_lifecycle.rideId == _ride.id && !_lifecycle.hasEnded) {
        await _lifecycle.refreshNow();
      }
    } finally {
      if (mounted) {
        setState(() {
          _verifying = false;
        });
        _onLifecycleChanged();
      }
    }
  }

  void _onLifecycleChanged() {
    if (!mounted || _reactionScheduled) return;
    _reactionScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reactionScheduled = false;
      if (!mounted || _lifecycle.rideId != _ride.id) return;
      final ended = _lifecycle.hasEnded;
      setState(() {
        _verified = _lifecycle.canUpdateRide && !_loading;
        if (ended) {
          _status = _lifecycle.isCompleted
              ? 'completed'
              : _lifecycle.isCancelled
              ? 'cancelled'
              : 'unavailable';
        } else if (!_loading && _lifecycle.canUpdateRide) {
          final snapshot = _lifecycle.lifecycle;
          if (snapshot != null) {
            _ride = snapshot.ride ?? _ride;
            _status = snapshot.status;
          }
        }
        _error = _lifecycle.error;
      });
      if (ended) {
        if (!_loading &&
            !_confirming &&
            !_verifying &&
            !_lifecycle.isHandlingTerminalState) {
          unawaited(_returnAfterEnd());
        }
      } else if (_verified && !_verifying && !_loading) {
        unawaited(_startTracking());
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _returnAfterEnd() async {
    if (!mounted ||
        _ending ||
        _loading ||
        _confirming ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _ending = true;
    if (_lifecycle.isCompleted) {
      await _alerts.playCompletedFeedback();
      if (!mounted) return;
      _showMessage('Ride completed successfully!');

      if (mounted &&
          ModalRoute.of(context)?.isCurrent == true &&
          _lifecycle.rideId == _ride.id &&
          _lifecycle.isCompleted) {
        final completedRide = _lifecycle.lifecycle?.ride ?? _ride;

        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => DriverCompletionScreen(ride: completedRide),
          ),
        );
      }

      if (!mounted) return;
    }
    // The dashboard owns the cancellation dialog, avoiding duplicate alerts.
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    } else {
      _ending = false;
    }
  }

  // TRACKING STATE UPDATES

  void _onTrackingChanged() {
    if (!mounted) return;

    setState(() {});
  }

  // START GPS SHARING

  Future<void> _startTracking() async {
    if (!mounted ||
        !_isActive ||
        !_verified ||
        !_lifecycle.canUpdateRide ||
        _lifecycle.rideId != _ride.id ||
        _tracking.isStarting) {
      return;
    }

    if (_tracking.rideId != null && _tracking.rideId != _ride.id) {
      _showMessage('Another ride is currently being tracked.');

      return;
    }

    if (_trackingActive) return;

    await _tracking.startTracking(rideId: _ride.id);
  }

  // NEXT RIDE STATUS

  String? get _nextStatus {
    switch (_status) {
      case 'accepted':
        return 'arriving';

      case 'arriving':
        return 'in_progress';

      case 'in_progress':
        return 'completed';

      default:
        return null;
    }
  }

  String get _actionLabel {
    switch (_status) {
      case 'accepted':
        return 'START TOWARDS PICKUP';

      case 'arriving':
        return 'START RIDE';

      case 'in_progress':
        return 'COMPLETE RIDE';

      default:
        return 'RETURN TO DASHBOARD';
    }
  }

  // STATUS DISPLAY

  String get _statusTitle {
    switch (_status) {
      case 'accepted':
        return 'Ride accepted';

      case 'arriving':
        return 'Heading towards pickup';

      case 'in_progress':
        return 'Ride in progress';

      case 'completed':
        return 'Ride completed';

      case 'cancelled':
        return 'Ride cancelled';

      default:
        return _status.replaceAll('_', ' ');
    }
  }

  String get _statusDescription {
    switch (_status) {
      case 'accepted':
        return 'Proceed towards the passenger pickup location.';

      case 'arriving':
        return 'Start the ride after picking up your passenger.';

      case 'in_progress':
        return 'Take your passenger to the destination safely.';

      case 'completed':
        return 'Your ride has been completed successfully.';

      case 'cancelled':
        return 'This ride is no longer active.';

      default:
        return 'Check your current ride status.';
    }
  }

  // CONFIRM NEXT ACTION

  Future<void> _handleNextAction() async {
    if (_loading || _verifying || _confirming) {
      return;
    }

    final nextStatus = _nextStatus;

    if (nextStatus == null) {
      if (_lifecycle.hasEnded) {
        await _returnAfterEnd();
        return;
      }
      Navigator.of(context).pop();
      return;
    }

    if (!_verified || !_lifecycle.canUpdateRide) {
      await _verifyActiveRide();
      return;
    }

    if (nextStatus == 'in_progress') {
      await _startRideWithPassengerOtp();
      return;
    }

    if (nextStatus == 'completed') {
      _confirming = true;

      bool? confirmed;

      try {
        confirmed = await showDialog<bool>(
          context: context,

          builder: (dialogContext) {
            final completing = nextStatus == 'completed';

            return AlertDialog(
              title: Text(completing ? 'Complete ride?' : 'Start ride?'),

              content: Text(
                completing
                    ? 'Confirm that your passenger '
                          'has reached the destination.'
                    : 'Confirm that you have picked '
                          'up your passenger.',
              ),

              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext, false);
                  },

                  child: const Text('Cancel'),
                ),

                ElevatedButton(
                  onPressed: () {
                    Navigator.pop(dialogContext, true);
                  },

                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.green,

                    foregroundColor: Colors.white,
                  ),

                  child: const Text('Confirm'),
                ),
              ],
            );
          },
        );
      } finally {
        _confirming = false;
        _onLifecycleChanged();
      }

      if (confirmed != true || !mounted) {
        return;
      }
    }

    await _updateStatus(nextStatus);
  }

  // UPDATE STATUS AND REVERIFY EVEN IF THE RESPONSE IS LOST

  bool get _canDriverCancel =>
      !_loading &&
      !_ending &&
      _verified &&
      _lifecycle.canUpdateRide &&
      _lifecycle.rideId == _ride.id &&
      ['wallet', 'upi', 'card'].contains(_ride.paymentMethod) &&
      ['accepted', 'arriving'].contains(_status);

  Future<void> _confirmDriverCancellation() async {
    if (!_canDriverCancel) return;

    final rideId = _ride.id;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this ride?'),
        content: Text(
          _ride.paymentMethod == 'wallet'
              ? 'The passenger will not be charged. '
                    'Their full wallet reservation will be released.'
              : 'The passenger will not be charged a cancellation fee. '
                    'Their full test payment will be submitted for refund '
                    'to the original payment method.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep ride'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel ride'),
          ),
        ],
      ),
    );

    if (!mounted ||
        confirmed != true ||
        !_canDriverCancel ||
        _ride.id != rideId) {
      return;
    }

    await _updateStatus('cancelled');
  }

  // OTP START RIDE INTEGRATION
  //
  // Keep disabled until mandatory server-side OTP
  // enforcement and database guards are verified.

  static const bool _otpBackendReady = bool.fromEnvironment(
    'VEYGO_OTP_BACKEND_READY',
    defaultValue: true,
  );

  bool get _canStartRideWithOtp =>
      mounted &&
      !_loading &&
      !_ending &&
      _verified &&
      _lifecycle.canUpdateRide &&
      _lifecycle.rideId == _ride.id &&
      _ride.id > 0 &&
      _status == 'arriving' &&
      _nextStatus == 'in_progress';

  Future<void> _startRideWithPassengerOtp() async {
    if (!_canStartRideWithOtp || _confirming) {
      return;
    }

    final api = ApiClient.instance;
    final generation = api.authenticationGeneration;
    final rideId = _ride.id;

    setState(() {
      _confirming = true;
      _error = null;
    });

    bool sessionValid() {
      return mounted &&
          api.isAuthenticationCurrent(generation) &&
          !api.credentialsChanging;
    }

    bool requestAllowed() {
      return sessionValid() &&
          _canStartRideWithOtp &&
          _ride.id == rideId &&
          _confirming &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    }

    try {
      final token = await api.getToken();

      if (!mounted || !requestAllowed()) {
        return;
      }

      if (token == null || token.isEmpty) {
        _showMessage('Your session has expired. Please sign in again.');
        return;
      }

      final otpVerified = await showDriverOtpDialog(
        context,
        isSessionValid: sessionValid,
        resolvedRideResult: () {
          if (!sessionValid() || _ride.id != rideId) return null;
          if (_lifecycle.rideId != rideId || _lifecycle.hasEnded) {
            return false;
          }
          if (_lifecycle.canUpdateRide &&
              _lifecycle.lifecycle?.status == 'in_progress') {
            return true;
          }
          return null;
        },
        onVerify: (otp) async {
          if (!requestAllowed()) {
            throw const DriverRideOtpException(
              message: 'Ride status has changed. Close and refresh.',
              statusCode: 409,
            );
          }

          // Fail closed during staged deployment.
          // Never submit OTP to the legacy unprotected
          // ride-start handler.

          if (!_otpBackendReady) {
            throw const DriverRideOtpException(
              message: 'OTP verification is not enabled on this build yet.',
              statusCode: 503,
            );
          }

          final currentToken = await api.getToken();

          if (!requestAllowed() || currentToken != token) {
            throw const DriverRideOtpException(
              message: 'Your session or ride has changed. Refresh and retry.',
              statusCode: 401,
            );
          }

          await _driverService.startRideWithOtp(
            rideId: rideId,
            otp: otp,
            expectedAccessToken: token,
          );

          if (!sessionValid()) {
            throw const DriverRideOtpException(
              message: 'Your session has changed. Refresh the ride.',
              statusCode: 401,
            );
          }
        },
      );

      if (otpVerified &&
          sessionValid() &&
          _ride.id == rideId &&
          _lifecycle.rideId == rideId &&
          !_lifecycle.hasEnded) {
        await _lifecycle.refreshNow();

        if (sessionValid() && _ride.id == rideId) {
          _onLifecycleChanged();
        }
      }
    } catch (_) {
      if (mounted && sessionValid()) {
        _showMessage('Unable to confirm ride start. Checking ride status.');
      }
    } finally {
      try {
        if (sessionValid() &&
            _lifecycle.rideId == rideId &&
            !_lifecycle.hasEnded) {
          await _lifecycle.refreshNow();
        }
      } catch (_) {
        if (mounted && sessionValid()) {
          _showMessage('Unable to refresh ride status. Please retry.');
        }
      } finally {
        if (mounted) {
          setState(() {
            _confirming = false;
            _verified = false;
          });

          _onLifecycleChanged();
        }
      }
    }
  }

  Future<void> _updateStatus(String nextStatus) async {
    // Ride start must use the dedicated OTP handler.
    // Do not fall back to the legacy status update.
    if (nextStatus == 'in_progress') {
      return;
    }

    if (!mounted ||
        _loading ||
        _ending ||
        !_verified ||
        !_lifecycle.canUpdateRide ||
        _lifecycle.rideId != _ride.id ||
        (nextStatus == 'cancelled'
            ? !_canDriverCancel
            : nextStatus != _nextStatus)) {
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _driverService.updateRideStatus(
        rideId: _ride.id,
        status: nextStatus,
      );
    } catch (error) {
      if (mounted) {
        _showMessage('Unable to confirm update. Checking ride status.');
      }
    } finally {
      try {
        if (_lifecycle.rideId == _ride.id && !_lifecycle.hasEnded) {
          await _lifecycle.refreshNow();
        }
      } finally {
        if (mounted) {
          setState(() {
            _loading = false;
            _verified = false;
          });
          _onLifecycleChanged();
        }
      }
    }
  }

  // CURRENT GPS PLACE NAME

  String get _currentLocationName {
    final position = _tracking.latestPosition;

    if (!_trackingActive || position == null) {
      return 'Waiting for GPS location...';
    }

    return CampusLocationService.resolve(
      LatLng(position.latitude, position.longitude),
    );
  }

  // SHOW MESSAGE

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  // CLEANUP

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);

    _lifecycle.removeListener(_onLifecycleChanged);

    _tracking.removeListener(_onTrackingChanged);

    // Do not stop GPS here.
    // Tracking must continue when the driver
    // returns to the dashboard mid-ride.

    super.dispose();
  }

  // MAIN SCREEN

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_loading,

      child: Scaffold(
        backgroundColor: AppTheme.background,

        body: SafeArea(
          top: false,
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compactHeight = constraints.maxHeight < 500;
              final largeText = VeygoResponsive.hasLargeText(context);
              final mapHeight =
                  (constraints.maxHeight *
                          (compactHeight || largeText ? 0.42 : 0.49))
                      .clamp(compactHeight ? 180.0 : 280.0, 440.0)
                      .toDouble();

              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Stack(
                      children: [
                        if (_verified && _isActive)
                          DriverNavigationMap(
                            key: ValueKey('${_ride.id}:$_status'),
                            rideId: _ride.id,
                            status: _status,
                            height: mapHeight,
                            topControlsInset:
                                MediaQuery.viewPaddingOf(context).top + 62,
                          )
                        else
                          Container(
                            height: mapHeight,
                            color: AppTheme.background,
                            alignment: Alignment.center,
                            child: Icon(
                              _isCompleted
                                  ? Icons.check_circle_outline
                                  : Icons.navigation_outlined,
                              color: AppTheme.greenDark,
                              size: 54,
                            ),
                          ),

                        Positioned(
                          top: MediaQuery.viewPaddingOf(context).top + 8,
                          left: 12,
                          right: 12,
                          child: _buildFloatingRideControls(),
                        ),
                      ],
                    ),
                    Container(
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(26),
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 36,
                              height: 4,
                              decoration: BoxDecoration(
                                color: AppTheme.border,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          _buildStatusCard(),
                          const SizedBox(height: 12),
                          _buildRideProgress(),
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            _buildErrorCard(),
                          ],
                          const SizedBox(height: 12),
                          _buildRouteCard(),
                          const SizedBox(height: 12),
                          _buildPremiumVehicleCard(),
                          const SizedBox(height: 12),
                          _buildFareCard(),
                          const SizedBox(height: 12),
                          _card(
                            child: ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                _ride.isWalletPayment
                                    ? Icons.account_balance_wallet_outlined
                                    : Icons.payments_outlined,
                                color: AppTheme.greenDark,
                              ),
                              title: const Text(
                                'Payment information',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                              subtitle: Text(
                                _ride.paymentMethod == 'unknown'
                                    ? 'Verify payment method before collecting money.'
                                    : _ride.paymentLabel,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          _buildTrackingCard(),
                          const SizedBox(height: 12),
                          _buildAvailabilityCard(),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,

          child: Container(
            color: Colors.white,

            padding: const EdgeInsets.all(18),

            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: ElevatedButton(
                onPressed: _loading || _verifying ? null : _handleNextAction,

                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.green,

                  foregroundColor: Colors.white,

                  elevation: 0,

                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),

                child: _loading || _verifying
                    ? const SizedBox(
                        width: 24,
                        height: 24,

                        child: CircularProgressIndicator(
                          color: Colors.white,

                          strokeWidth: 2.5,
                        ),
                      )
                    : Text(
                        !_verified && _isActive ? 'VERIFY RIDE' : _actionLabel,

                        style: const TextStyle(
                          fontSize: 15,

                          fontWeight: FontWeight.w800,

                          letterSpacing: 0.4,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // STATUS CARD

  Widget _buildFloatingRideControls() {
    return Row(
      children: [
        _floatingRideButton(
          icon: Icons.arrow_back_rounded,
          tooltip: 'Back',
          onPressed: _loading ? null : () => Navigator.of(context).maybePop(),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            height: 46,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x16000000),
                  blurRadius: 12,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Text(
              _ride.displayId,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppTheme.heading,
                fontWeight: FontWeight.w800,
                fontSize: 13,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        _floatingRideButton(
          icon: Icons.sos_rounded,
          tooltip: 'Safety and emergency SOS',
          color: const Color(0xFFDC2626),
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => SafetyScreen(
                  rideReference: (_verified && _isActive && _ride.id > 0)
                      ? _ride.id.toString()
                      : null,
                ),
              ),
            );
          },
        ),
        const SizedBox(width: 6),
        _floatingRideButton(
          icon: Icons.refresh_rounded,
          tooltip: 'Refresh ride',
          onPressed: _verifying || _loading ? null : _verifyActiveRide,
        ),
        if (_canDriverCancel) ...[
          const SizedBox(width: 6),
          _floatingRideButton(
            icon: Icons.cancel_outlined,
            tooltip: 'Cancel ride',
            color: const Color(0xFFDC2626),
            onPressed: _confirmDriverCancellation,
          ),
        ],
      ],
    );
  }

  Widget _floatingRideButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
    Color color = AppTheme.heading,
  }) {
    return Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            color: Color(0x16000000),
            blurRadius: 12,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        color: color,
        icon: Icon(icon, size: 23),
      ),
    );
  }

  Widget _buildPremiumVehicleCard() {
    final vehicle = _ride.vehicle.toLowerCase().trim();

    final asset = switch (vehicle) {
      'bike' => 'assets/images/passenger_bike.png',
      'auto' => 'assets/images/passenger_auto.png',
      'car' => 'assets/images/passenger_car.png',
      _ => null,
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF2FAF5),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 100,
            height: 70,
            child: asset == null
                ? const Icon(
                    Icons.directions_car_outlined,
                    color: AppTheme.greenDark,
                    size: 42,
                  )
                : Image.asset(
                    asset,
                    fit: BoxFit.contain,
                    errorBuilder: (_, error, stackTrace) => const Icon(
                      Icons.directions_car_outlined,
                      color: AppTheme.greenDark,
                      size: 42,
                    ),
                  ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'YOUR VEHICLE',
                  style: TextStyle(
                    color: AppTheme.secondaryText,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _ride.vehicle.toUpperCase(),
                  style: const TextStyle(
                    color: AppTheme.heading,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_ride.passengers} passenger(s)',
                  style: const TextStyle(
                    color: AppTheme.secondaryText,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusCard() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: const Color(0xFFE6F9ED),
            borderRadius: BorderRadius.circular(15),
          ),
          child: Icon(
            _isCompleted
                ? Icons.check_circle_outline
                : Icons.navigation_rounded,
            color: AppTheme.greenDark,
            size: 26,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _statusTitle,
                style: const TextStyle(
                  color: AppTheme.heading,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _statusDescription,
                style: const TextStyle(
                  color: AppTheme.secondaryText,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
  // RIDE PROGRESS TRACKER

  Widget _buildRideProgress() {
    final step = switch (_status) {
      'accepted' => 0,
      'arriving' => 1,
      'in_progress' => 2,
      'completed' => 3,
      _ => -1,
    };

    return _card(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          _progressStep('Accepted', Icons.check, step >= 0),

          _progressLine(step >= 1),

          _progressStep('Pickup', Icons.location_on_outlined, step >= 1),

          _progressLine(step >= 2),

          _progressStep('On trip', Icons.directions_car_outlined, step >= 2),

          _progressLine(step >= 3),

          _progressStep('Done', Icons.flag_outlined, step >= 3),
        ],
      ),
    );
  }

  Widget _progressStep(String label, IconData icon, bool reached) {
    return Expanded(
      flex: 3,

      child: Column(
        children: [
          Container(
            width: 38,
            height: 38,

            decoration: BoxDecoration(
              color: reached ? AppTheme.green : Colors.grey.shade200,

              shape: BoxShape.circle,
            ),

            child: Icon(
              icon,

              color: reached ? Colors.white : AppTheme.secondaryText,

              size: 19,
            ),
          ),

          const SizedBox(height: 7),

          Text(
            label,

            textAlign: TextAlign.center,

            style: TextStyle(
              fontSize: 10,

              fontWeight: FontWeight.w700,

              color: reached ? AppTheme.greenDark : AppTheme.secondaryText,
            ),
          ),
        ],
      ),
    );
  }

  Widget _progressLine(bool reached) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.only(top: 18),

        child: Container(
          height: 3,

          color: reached ? AppTheme.green : AppTheme.border,
        ),
      ),
    );
  }

  // PICKUP AND DESTINATION CARD

  Widget _buildRouteCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          const Text(
            'Trip details',

            style: TextStyle(
              fontSize: 18,

              fontWeight: FontWeight.w800,

              color: AppTheme.heading,
            ),
          ),

          const SizedBox(height: 20),

          _detailRow(
            icon: Icons.radio_button_checked,

            label: 'PICKUP',

            value: CampusLocationService.cleanLabel(_ride.pickup),

            color: AppTheme.greenDark,
          ),

          const Padding(
            padding: EdgeInsets.only(left: 11),

            child: SizedBox(
              height: 22,

              child: VerticalDivider(width: 2, thickness: 2),
            ),
          ),

          _detailRow(
            icon: Icons.location_on,

            label: 'DESTINATION',

            value: CampusLocationService.cleanLabel(_ride.drop),
          ),

          const Divider(height: 30),

          _detailRow(
            icon: Icons.people_outline,

            label: 'PASSENGERS',

            value: '${_ride.passengers}',
          ),

          const SizedBox(height: 16),

          _detailRow(
            icon: Icons.directions_car_outlined,

            label: 'VEHICLE',

            value: _ride.vehicle.toUpperCase(),
          ),

          if (_ride.distanceKm != null) ...[
            const SizedBox(height: 16),

            _detailRow(
              icon: Icons.route_outlined,

              label: 'TRIP DISTANCE',

              value: '${_ride.distanceKm!.toStringAsFixed(2)} km',
            ),
          ],

          if (_ride.scheduledTime != null &&
              _ride.scheduledTime!.trim().isNotEmpty) ...[
            const SizedBox(height: 16),

            _detailRow(
              icon: Icons.schedule,

              label: 'SCHEDULED PICKUP',

              value: _ride.scheduledTime!,
            ),
          ],
        ],
      ),
    );
  }

  // FARE CARD

  Widget _buildFareCard() {
    final fare = _ride.finalFare ?? _ride.estimatedFare;

    return _card(
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(13),

            decoration: BoxDecoration(
              color: AppTheme.background,

              borderRadius: BorderRadius.circular(14),
            ),

            child: const Icon(
              Icons.currency_rupee,

              color: AppTheme.greenDark,

              size: 30,
            ),
          ),

          const SizedBox(width: 14),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                Text(
                  _ride.finalFare != null ? 'Final fare' : 'Estimated fare',

                  style: const TextStyle(
                    color: AppTheme.secondaryText,

                    fontSize: 13,
                  ),
                ),

                const SizedBox(height: 5),

                Text(
                  '\u20B9${fare.toStringAsFixed(2)}',

                  style: const TextStyle(
                    fontSize: 30,

                    fontWeight: FontWeight.w900,

                    color: AppTheme.greenDark,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // GPS TRACKING CARD

  Widget _buildTrackingCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Row(
            children: [
              Icon(
                _trackingActive ? Icons.gps_fixed : Icons.gps_off,

                color: _trackingActive ? AppTheme.greenDark : Colors.orange,

                size: 25,
              ),

              const SizedBox(width: 10),

              const Expanded(
                child: Text(
                  'Live location sharing',

                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),

              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),

                decoration: BoxDecoration(
                  color: _trackingActive
                      ? const Color(0xFFE8FAEF)
                      : const Color(0xFFFFF4DF),

                  borderRadius: BorderRadius.circular(20),
                ),

                child: Text(
                  _trackingActive ? 'ACTIVE' : 'INACTIVE',

                  style: TextStyle(
                    fontSize: 10,

                    fontWeight: FontWeight.w800,

                    color: _trackingActive
                        ? AppTheme.greenDark
                        : Colors.orange.shade900,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          Text(
            _isActive ? _tracking.message : 'Location sharing is stopped.',

            style: const TextStyle(fontSize: 13, color: AppTheme.secondaryText),
          ),

          if (_trackingActive) ...[
            const Divider(height: 26),

            _detailRow(
              icon: Icons.my_location,

              label: 'CURRENT LOCATION',

              value: _currentLocationName,

              color: AppTheme.greenDark,
            ),

            const SizedBox(height: 12),

            const Text(
              'Location tracking continues when '
              'you return to the dashboard.',

              style: TextStyle(
                fontSize: 12,

                color: AppTheme.secondaryText,

                height: 1.4,
              ),
            ),
          ],

          if (_isActive &&
              _verified &&
              !_trackingActive &&
              !_tracking.isStarting) ...[
            const SizedBox(height: 10),

            OutlinedButton.icon(
              onPressed: _startTracking,

              icon: const Icon(Icons.refresh),

              label: const Text('Restart GPS tracking'),
            ),
          ],
        ],
      ),
    );
  }

  // DISPATCH AVAILABILITY CARD

  Widget _buildAvailabilityCard() {
    return ListenableBuilder(
      listenable: _dispatch,

      builder: (context, child) {
        final online = _dispatch.isOnline;

        return _card(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,

            children: [
              Icon(
                online ? Icons.radio : Icons.power_settings_new,

                color: online ? AppTheme.greenDark : AppTheme.secondaryText,
              ),

              const SizedBox(width: 12),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    const Text(
                      'New ride requests paused',

                      style: TextStyle(
                        fontSize: 14,

                        fontWeight: FontWeight.w800,
                      ),
                    ),

                    const SizedBox(height: 6),

                    Text(
                      online
                          ? 'You will resume receiving '
                                'ride requests after '
                                'completing this ride.'
                          : 'You will remain offline '
                                'after completing this ride.',

                      style: const TextStyle(
                        fontSize: 12,

                        height: 1.4,

                        color: AppTheme.secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ERROR CARD

  Widget _buildErrorCard() {
    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(15),

      decoration: BoxDecoration(
        color: const Color(0xFFFFF1E5),

        borderRadius: BorderRadius.circular(14),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Text(
            _error ?? '',

            style: TextStyle(
              color: Colors.orange.shade900,

              fontSize: 13,

              height: 1.4,
            ),
          ),

          const SizedBox(height: 8),

          TextButton(
            onPressed: _verifying || _loading ? null : _verifyActiveRide,

            child: const Text('Verify ride again'),
          ),
        ],
      ),
    );
  }

  // REUSABLE WHITE CARD

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(17),

      decoration: BoxDecoration(
        color: Colors.white,

        borderRadius: BorderRadius.circular(17),

        border: Border.all(color: AppTheme.border),
      ),

      child: child,
    );
  }

  // REUSABLE DETAIL ROW

  Widget _detailRow({
    required IconData icon,
    required String label,
    required String value,
    Color color = AppTheme.heading,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        Icon(icon, color: color, size: 24),

        const SizedBox(width: 13),

        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,

            children: [
              Text(
                label,

                style: const TextStyle(
                  fontSize: 10,

                  letterSpacing: 0.5,

                  fontWeight: FontWeight.w700,

                  color: AppTheme.secondaryText,
                ),
              ),

              const SizedBox(height: 5),

              Text(
                value,

                style: const TextStyle(
                  fontSize: 15,

                  fontWeight: FontWeight.w700,

                  color: AppTheme.heading,

                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
