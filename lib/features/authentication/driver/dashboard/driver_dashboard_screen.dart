import '../account/driver_account_screen.dart';
import '../../../support/support_screen.dart';
import '../../../ratings/profile_rating_card.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/design/veygo_responsive.dart';

import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_config.dart';
import '../../../../services/driver_availability_session_controller.dart';
import '../../../../services/availability_lifecycle_service.dart';
import '../../../../models/ride_model.dart';
import '../../../../services/auth_service.dart';
import '../../../../services/campus_location_service.dart';
import '../../../../services/driver_dispatch_controller.dart';
import '../../../../services/driver_service.dart';
import '../../../../services/driver_tracking_controller.dart';
import '../../../../services/ride_alert_service.dart';
import '../../../../services/ride_lifecycle_controller.dart';
import '../../../../services/incoming_push_controller.dart';

import '../widgets/incoming_ride_popup.dart';

class DriverDashboardScreen extends StatefulWidget {
  const DriverDashboardScreen({super.key});

  @override
  State<DriverDashboardScreen> createState() => _DriverDashboardScreenState();
}

class _DriverDashboardScreenState extends State<DriverDashboardScreen>
    with WidgetsBindingObserver {
  // SERVICES AND CONTROLLERS

  final DriverDispatchController _dispatch = DriverDispatchController.instance;

  final DriverTrackingController _tracking = DriverTrackingController.instance;

  final RideAlertService _alerts = RideAlertService.instance;

  final _lifecycle = RideLifecycleController.instance;

  final IncomingPushController _incomingPush = IncomingPushController.instance;

  final _availabilitySession = DriverAvailabilitySessionController.instance;
  final _availabilityLifecycle = AvailabilityLifecycleService.instance;
  Future<void>? _dashboardInitialization;
  bool _initializingAvailability = false;
  String? _availabilityError;
  bool _initializingPush = false;
  final Set<int> _endedRideIds = {};
  String? _pendingEndMessage;
  bool _endDialogOpen = false;

  final DriverService _driverService = DriverService();

  final MapController _mapController = MapController();

  static const LatLng _campusCenter = LatLng(31.6380, 74.8234);

  // DASHBOARD STATE

  StreamSubscription<Position>? _positionSubscription;

  LatLng? _driverPosition;

  // Isolated GPS rendering notifications.
  final ValueNotifier<LatLng?> _driverPositionListenable =
      ValueNotifier<LatLng?>(null);

  List<RideModel> _activeRides = [];

  bool _mapReady = false;
  bool _followDriver = true;
  bool _locating = false;
  bool _loadingRides = false;
  bool _popupOpen = false;
  bool _openingRide = false;
  bool _secondaryScreenOpen = false;
  bool _loggingOut = false;
  bool _foreground = true;
  bool _reactionScheduled = false;

  int _locationGeneration = 0;

  String? _locationError;
  String? _rideError;
  String? _lastDispatchError;

  Future<void> _openDriverAccount() async {
    if (!_dashboardIsActive ||
        _secondaryScreenOpen ||
        _openingRide ||
        _popupOpen) {
      return;
    }

    _secondaryScreenOpen = true;

    try {
      final logout = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(builder: (_) => const DriverAccountScreen()),
      );

      if (!mounted || _loggingOut) return;

      if (logout == true) {
        await _confirmLogout();
      }
    } finally {
      _secondaryScreenOpen = false;

      if (_dashboardIsActive) {
        _scheduleDispatchReaction();
      }
    }
  }

  // INITIALIZE DASHBOARD

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground =
        state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;

    _dispatch.addListener(_onDispatchChanged);

    _tracking.addListener(_onTrackingChanged);
    _lifecycle.addListener(_onLifecycleChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      unawaited(_initializeDashboard());
    });
  }

  bool get _dashboardIsActive => mounted && !_loggingOut && _foreground;

  Future<void> _initializeDashboard() {
    return _dashboardInitialization ??= Future<void>.microtask(() async {
      try {
        await _initializeDashboardInternal();
      } finally {
        _dashboardInitialization = null;
      }
    });
  }

  Future<void> _initializeDashboardInternal() async {
    if (!_dashboardIsActive) return;
    setState(() {
      _initializingAvailability = true;
      _availabilityError = null;
    });
    try {
      if (!_availabilitySession.initialized) {
        final user = await AuthService().getCurrentUser();
        if (!_dashboardIsActive) return;
        final role = user.role.trim().toLowerCase();
        if (user.id <= 0 ||
            !user.driverApproved ||
            (role != 'driver' && role != 'veygo_driver')) {
          throw StateError('Approved driver account required.');
        }
        final token = await ApiClient.instance.getToken();
        if (!_dashboardIsActive) return;
        if (token == null || token.isEmpty) {
          throw StateError('Authentication session unavailable.');
        }
        await _availabilitySession.initialize(
          driverId: user.id,
          accessToken: token,
          baseUrl: ApiConfig.baseUrl,
        );
      }
      if (!mounted || _loggingOut) return;
      _availabilityLifecycle.attach();
      await _availabilityLifecycle.synchronize();
      if (!_dashboardIsActive) return;
      await _dispatch.resume();
      if (!_dashboardIsActive) return;
      if (!_dispatch.initialized) throw StateError('Dispatch unavailable.');
      await _lifecycle.resume();
      if (!_dashboardIsActive) return;
      unawaited(_initializeIncomingPush());
      await _loadActiveRides();
      if (!_dashboardIsActive) return;
      await _startDashboardLocation();
      _scheduleDispatchReaction();
    } catch (_) {
      if (!mounted || _loggingOut) return;
      setState(
        () => _availabilityError = 'Unable to connect to Veygo. Please retry.',
      );
      _dispatch.suspend();
      _showMessage(_availabilityError!);
    } finally {
      if (mounted) setState(() => _initializingAvailability = false);
    }
  }

  // AUTHENTICATED INCOMING PUSH INTEGRATION

  Future<void> _initializeIncomingPush() async {
    if (!mounted || _loggingOut || !_foreground || _initializingPush) {
      return;
    }

    if (_incomingPush.initialized) {
      _incomingPush.resume();
      return;
    }

    _initializingPush = true;

    try {
      final user = await AuthService().getCurrentUser();

      if (!mounted || _loggingOut || !_foreground) {
        return;
      }

      final role = user.role.trim().toLowerCase();

      final approvedDriver =
          user.id > 0 &&
          user.driverApproved &&
          (role == 'driver' || role == 'veygo_driver');

      if (!approvedDriver) {
        _incomingPush.shutdown();
        return;
      }

      _incomingPush.initialize(driverId: user.id);

      _incomingPush.resume();
    } catch (_) {
      debugPrint('VEYGO: Incoming push initialization incomplete.');
    } finally {
      _initializingPush = false;
    }
  }

  // APPLICATION LIFECYCLE

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_loggingOut) return;

    if (state == AppLifecycleState.resumed) {
      _foreground = true;

      unawaited(_resumeDashboard());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _foreground = false;

      _incomingPush.suspend();

      _alerts.stopAlert();

      _dispatch.suspend();
      _lifecycle.suspend();

      unawaited(_stopDashboardLocation());
    }
  }

  Future<void> _resumeDashboard() async {
    if (!_dashboardIsActive) return;
    final pending = _dashboardInitialization;
    if (pending != null) await pending;
    if (_dashboardIsActive) await _initializeDashboard();
  }

  // LISTEN FOR DISPATCH UPDATES

  void _onDispatchChanged() {
    if (!mounted || _loggingOut) return;

    setState(() {});

    _scheduleDispatchReaction();
  }

  void _scheduleDispatchReaction() {
    if (!mounted || _reactionScheduled || _loggingOut) {
      return;
    }

    _reactionScheduled = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reactionScheduled = false;

      if (!mounted || _loggingOut) return;

      unawaited(_handleDispatchState());
    });

    WidgetsBinding.instance.ensureVisualUpdate();
  }

  // HANDLE INCOMING AND ACCEPTED RIDES

  Future<void> _handleDispatchState() async {
    if (!mounted ||
        !_foreground ||
        _loggingOut ||
        _popupOpen ||
        _openingRide ||
        _secondaryScreenOpen) {
      return;
    }

    if (ModalRoute.of(context)?.isCurrent != true) {
      return;
    }

    if (_endDialogOpen || _lifecycle.isHandlingTerminalState) return;
    final endMessage = _pendingEndMessage;
    if (endMessage != null) {
      _pendingEndMessage = null;
      _endDialogOpen = true;
      try {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Ride ended'),
            content: Text(endMessage),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Back to dashboard'),
              ),
            ],
          ),
        );
      } finally {
        _endDialogOpen = false;
        _scheduleDispatchReaction();
      }
      return;
    }

    // SHOW NEW CONNECTION OR DISPATCH ERRORS

    final error = _dispatch.error;

    if (error == null) {
      _lastDispatchError = null;
    } else if (error != _lastDispatchError) {
      _lastDispatchError = error;

      _showMessage(error);
    }

    // OPEN SUCCESSFULLY ACCEPTED RIDE

    final acceptedRide = _dispatch.takeAcceptedRide();

    if (acceptedRide != null && !_endedRideIds.contains(acceptedRide.id)) {
      await _openActiveRide(acceptedRide);

      return;
    }

    // RECOVER SERVER-ASSIGNED RIDE

    final activeRideId = _dispatch.availability.activeRideId;

    if (activeRideId != null &&
        !_endedRideIds.contains(activeRideId) &&
        !_loadingRides &&
        !_activeRides.any((ride) => ride.id == activeRideId)) {
      await _loadActiveRides();

      return;
    }

    if (_lifecycle.isMonitoring || _activeRides.isNotEmpty) return;

    // DISPLAY NEW RIDE OFFER

    final offer = _dispatch.currentOffer;

    if (offer == null || offer.isExpired || !_dispatch.canReceiveRides) {
      return;
    }

    _popupOpen = true;

    try {
      await IncomingRidePopup.show(
        context: context,
        offer: offer,
        driverPosition: _driverPosition,
      );
    } finally {
      _popupOpen = false;

      _alerts.stopAlert();

      if (mounted && !_loggingOut) {
        _scheduleDispatchReaction();
      }
    }
  }

  void _onLifecycleChanged() {
    if (!mounted || _loggingOut) return;
    final id = _lifecycle.rideId;
    if (id != null &&
        _lifecycle.hasEnded &&
        !_lifecycle.isHandlingTerminalState &&
        _endedRideIds.add(id)) {
      _activeRides.removeWhere((ride) => ride.id == id);
      _pendingEndMessage = '${_lifecycle.displayId}: ${_lifecycle.message}';
      if (_lifecycle.isCompleted) _pendingEndMessage = null;
      unawaited(_startDashboardLocation());
    }
    setState(() {});
    _scheduleDispatchReaction();
  }

  // TRACKING CONTROLLER UPDATES

  void _onTrackingChanged() {
    if (!mounted || _loggingOut) return;

    final position = _tracking.latestPosition;

    if (position != null && _tracking.isTracking) {
      _updateDriverPosition(position);
    } else {
      setState(() {});
    }
  }

  // LOAD ACTIVE RIDES

  Future<void> _loadActiveRides() async {
    if (_loadingRides || !mounted || _loggingOut) {
      return;
    }

    setState(() {
      _loadingRides = true;
      _rideError = null;
    });

    try {
      final rides = await _driverService.getActiveRides();

      if (!mounted || _loggingOut) return;

      setState(() {
        final previous = _activeRides;
        _activeRides = rides
            .where((ride) => !_endedRideIds.contains(ride.id))
            .toList();
        if (_lifecycle.isMonitoring) {
          for (final ride in previous) {
            if (ride.id == _lifecycle.rideId &&
                !_activeRides.any((r) => r.id == ride.id)) {
              _activeRides.add(ride);
            }
          }
        }
      });

      if (_activeRides.length == 1) {
        final ride = _activeRides.first;
        await _lifecycle.startMonitoring(rideId: ride.id);
        if (!mounted ||
            _loggingOut ||
            !_foreground ||
            _lifecycle.rideId != ride.id ||
            !_lifecycle.canUpdateRide) {
          return;
        }

        final trackingRideId = _tracking.rideId;

        if (trackingRideId == null || trackingRideId == ride.id) {
          if (!_tracking.isTracking && !_tracking.isStarting) {
            await _stopDashboardLocation();

            if (!mounted || _loggingOut) return;

            await _tracking.startTracking(rideId: ride.id);
          }
        }
      }
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _rideError = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _loadingRides = false;
        });
      }
    }
  }

  // START LOCAL DASHBOARD GPS
  //
  // Dashboard GPS is used only for the
  // driver's own map position.
  //
  // Passenger location sharing continues
  // through DriverTrackingController.

  Future<void> _startDashboardLocation() async {
    if (!mounted ||
        !_foreground ||
        _loggingOut ||
        _locating ||
        _positionSubscription != null) {
      return;
    }

    if (_tracking.isTracking || _tracking.isStarting) {
      final position = _tracking.latestPosition;

      if (position != null) {
        _updateDriverPosition(position);
      }

      return;
    }

    final generation = ++_locationGeneration;

    setState(() {
      _locating = true;
      _locationError = null;
    });

    try {
      final enabled = await Geolocator.isLocationServiceEnabled();

      if (!_locationIsCurrent(generation)) {
        return;
      }

      if (!enabled) {
        setState(() {
          _locationError = 'Turn on device location.';
        });

        return;
      }

      var permission = await Geolocator.checkPermission();

      if (!_locationIsCurrent(generation)) {
        return;
      }

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (!_locationIsCurrent(generation)) {
        return;
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        setState(() {
          _locationError = 'Location permission is required.';
        });

        return;
      }

      try {
        final lastPosition = await Geolocator.getLastKnownPosition();

        if (!_locationIsCurrent(generation)) {
          return;
        }

        if (lastPosition != null) {
          _updateDriverPosition(lastPosition);
        }
      } catch (_) {
        // Continue with live GPS stream.
      }

      if (!_locationIsCurrent(generation)) {
        return;
      }

      _positionSubscription =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 5,
            ),
          ).listen(
            (position) {
              if (!_locationIsCurrent(generation)) {
                return;
              }

              _updateDriverPosition(position);
            },

            onError: (Object error) {
              if (!_locationIsCurrent(generation)) {
                return;
              }

              setState(() {
                _locationError = 'Unable to receive GPS location.';
              });

              unawaited(_stopDashboardLocation());
            },

            onDone: () {
              if (!_locationIsCurrent(generation)) {
                return;
              }

              _positionSubscription = null;

              setState(() {
                _locationError = 'GPS location stream interrupted.';
              });
            },
          );
    } catch (error) {
      if (!_locationIsCurrent(generation)) {
        return;
      }

      setState(() {
        _locationError = 'Unable to access your location.';
      });
    } finally {
      if (mounted && generation == _locationGeneration) {
        setState(() {
          _locating = false;
        });
      }
    }
  }

  bool _locationIsCurrent(int generation) {
    return mounted &&
        _foreground &&
        !_loggingOut &&
        generation == _locationGeneration;
  }

  // STOP DASHBOARD GPS

  Future<void> _stopDashboardLocation() async {
    ++_locationGeneration;

    final subscription = _positionSubscription;

    _positionSubscription = null;

    _locating = false;

    try {
      await subscription?.cancel();
    } catch (error) {
      debugPrint('VEYGO DASHBOARD GPS ERROR: $error');
    }
  }

  // UPDATE DRIVER MAP MARKER

  void _updateDriverPosition(Position position) {
    if (!mounted ||
        _loggingOut ||
        !position.latitude.isFinite ||
        !position.longitude.isFinite) {
      return;
    }

    final point = LatLng(position.latitude, position.longitude);

    _driverPosition = point;
    _driverPositionListenable.value = point;

    // Rebuild the dashboard only when an existing location
    // error actually needs to be cleared.
    if (_locationError != null) {
      setState(() {
        _locationError = null;
      });
    }

    if (_mapReady && _followDriver) {
      _moveMap(point);
    }
  }

  // MOVE MAP SAFELY

  void _moveMap(LatLng point) {
    if (!_mapReady || !mounted) return;

    try {
      _mapController.move(point, 16.5);
    } catch (error) {
      debugPrint('VEYGO MAP MOVE ERROR: $error');
    }
  }

  // RECENTER MAP

  Future<void> _recenterMap() async {
    if (!mounted) return;

    setState(() {
      _followDriver = true;
    });

    final position = _driverPosition;

    if (position != null) {
      _moveMap(position);

      return;
    }

    _moveMap(_campusCenter);

    await _startDashboardLocation();

    if (mounted && _locationError != null) {
      _showMessage(_locationError!);
    }
  }

  // GO ONLINE OR OFFLINE

  Future<void> _toggleAvailability() async {
    if (!_dashboardIsActive ||
        _initializingAvailability ||
        _dispatch.changingStatus ||
        _dispatch.processingOffer) {
      return;
    }
    if (!_availabilitySession.initialized || !_dispatch.initialized) {
      await _initializeDashboard();
      return;
    }
    if (_availabilitySession.hasSession) {
      await _dispatch.goOffline();
    } else if (_dispatch.connectionInterrupted) {
      await _dispatch.refresh();
    } else {
      if (_driverPosition == null) await _startDashboardLocation();
      if (!_dashboardIsActive) return;
      if (_driverPosition == null || _locationError != null) {
        _showMessage(
          _locationError ?? 'Wait for your GPS location before going online.',
        );
        return;
      }
      await _dispatch.goOnline();
    }
    if (mounted) _scheduleDispatchReaction();
  }

  // OPEN ACCEPTED ACTIVE RIDE

  Future<void> _openActiveRide(RideModel ride) async {
    if (!mounted || _openingRide || _loggingOut) {
      return;
    }

    if (_tracking.rideId != null && _tracking.rideId != ride.id) {
      _showMessage('Another ride is currently being tracked.');

      return;
    }

    setState(() {
      _openingRide = true;
    });

    _alerts.stopAlert();

    _dispatch.markRideActive(rideId: ride.id);

    await _stopDashboardLocation();

    try {
      if (!mounted || _loggingOut) return;

      await _lifecycle.startMonitoring(rideId: ride.id);
      if (!mounted || _loggingOut || _lifecycle.hasEnded || !_foreground) {
        return;
      }
      await context.push('/driver-active-ride', extra: ride);
    } catch (error) {
      if (mounted) {
        _showMessage(error.toString());
      }
    } finally {
      if (mounted && !_loggingOut) {
        await _dispatch.refreshAfterRide();

        await _loadActiveRides();

        await _startDashboardLocation();

        if (mounted) {
          setState(() {
            _openingRide = false;
          });

          _scheduleDispatchReaction();
        }
      }
    }
  }

  // OPEN CURRENT ACTIVE RIDE

  Future<void> _openCurrentRide() async {
    if (_loadingRides || _openingRide || _loggingOut) {
      return;
    }

    await _loadActiveRides();

    if (!mounted) return;

    if (_activeRides.isEmpty) {
      _showMessage(_rideError ?? 'You have no active rides.');

      return;
    }

    if (_activeRides.length == 1) {
      await _openActiveRide(_activeRides.first);

      return;
    }

    // Handle existing accounts that
    // already have multiple assigned rides.

    final selected = await showModalBottomSheet<RideModel>(
      context: context,

      builder: (context) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,

            children: [
              const Padding(
                padding: EdgeInsets.all(20),

                child: Text(
                  'Your active rides',

                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
              ),

              ..._activeRides.map(
                (ride) => ListTile(
                  leading: const Icon(
                    Icons.directions_car,
                    color: AppTheme.greenDark,
                  ),

                  title: Text(ride.displayId),

                  subtitle: Text('${ride.pickup} \u2192 ${ride.drop}'),

                  onTap: () {
                    Navigator.pop(context, ride);
                  },
                ),
              ),
            ],
          ),
        );
      },
    );

    if (selected != null && mounted) {
      await _openActiveRide(selected);
    }
  }

  // OPEN EARNINGS

  Future<void> _openEarnings() async {
    if (!mounted || _secondaryScreenOpen || _popupOpen || _loggingOut) {
      return;
    }

    _secondaryScreenOpen = true;

    try {
      await context.push('/driver-earnings');
    } finally {
      _secondaryScreenOpen = false;

      if (mounted && !_loggingOut) {
        _scheduleDispatchReaction();
      }
    }
  }

  // REFRESH DASHBOARD

  Future<void> _refreshDashboard() async {
    if (!_dashboardIsActive ||
        _initializingAvailability ||
        _dispatch.processingOffer ||
        _dispatch.changingStatus) {
      return;
    }
    if (!_availabilitySession.initialized || !_dispatch.initialized) {
      await _initializeDashboard();
      return;
    }
    await _availabilityLifecycle.synchronize();
    if (!_dashboardIsActive) return;
    await _dispatch.refresh();
    if (!_dashboardIsActive) return;
    await _loadActiveRides();
    if (_dashboardIsActive) _scheduleDispatchReaction();
  }

  // SHOW SNACKBAR

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  // LOGOUT CONFIRMATION

  Future<void> _confirmLogout() async {
    if (_loggingOut) return;

    if (_isBusy || _tracking.isTracking) {
      _showMessage('Complete your active ride before signing out.');

      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,

      builder: (context) {
        return AlertDialog(
          title: const Text('Sign out?'),

          content: const Text(
            'You will go offline and stop receiving ride requests.',
          ),

          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context, false);
              },

              child: const Text('Cancel'),
            ),

            TextButton(
              onPressed: () {
                Navigator.pop(context, true);
              },

              child: const Text(
                'Sign out',
                style: TextStyle(color: Colors.red),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed == true && mounted) {
      await _logout();
    }
  }

  // SIGN OUT SAFELY

  Future<void> _logout() async {
    if (_loggingOut ||
        _isBusy ||
        _initializingAvailability ||
        _dispatch.processingOffer ||
        _dispatch.changingStatus) {
      return;
    }
    setState(() => _loggingOut = true);
    try {
      _incomingPush.shutdown();
      _alerts.reset();
      _dispatch.suspend();
      await _stopDashboardLocation();
      await _dashboardInitialization;
      await _lifecycle.shutdown();
      await _availabilityLifecycle.detach();
      await _dispatch.shutdown();
      await _tracking.stopTracking();
      await AuthService().logout();
      if (mounted) context.go('/role-selection');
    } catch (_) {
      if (!mounted) return;
      setState(() => _loggingOut = false);
      _showMessage('Unable to complete sign out.');
      if (_foreground) await _initializeDashboard();
    }
  }

  // DASHBOARD STATUS HELPERS

  bool get _isBusy =>
      _dispatch.isBusy ||
      _lifecycle.isMonitoring ||
      _lifecycle.isHandlingTerminalState ||
      _activeRides.isNotEmpty;

  Color get _statusColor {
    if (_initializingAvailability || _availabilityError != null) {
      return Colors.orange;
    }
    if (_dispatch.connectionInterrupted) {
      return Colors.orange;
    }

    if (_isBusy) {
      return Colors.blue;
    }

    return _dispatch.isOnline ? AppTheme.green : Colors.grey;
  }

  String get _statusLabel {
    if (_initializingAvailability) return 'Connecting...';
    if (_availabilityError != null) return 'Connection unavailable';
    if (_dispatch.initializing) {
      return 'Connecting...';
    }

    if (_dispatch.connectionInterrupted) {
      return 'Reconnecting...';
    }

    if (_isBusy) {
      return 'Active ride';
    }

    return _dispatch.isOnline ? "You're online" : "You're offline";
  }

  // CLEANUP

  @override
  void dispose() {
    _incomingPush.shutdown();

    WidgetsBinding.instance.removeObserver(this);

    _dispatch.removeListener(_onDispatchChanged);

    _lifecycle.removeListener(_onLifecycleChanged);
    _lifecycle.suspend();

    _tracking.removeListener(_onTrackingChanged);

    _alerts.stopAlert();

    _dispatch.suspend();

    unawaited(_stopDashboardLocation());

    _mapController.dispose();
    _driverPositionListenable.dispose();

    super.dispose();
  }

  // MAIN DASHBOARD UI

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,

      drawer: _buildDrawer(),

      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _buildCampusMap(),
                  Positioned(
                    top: MediaQuery.paddingOf(context).top,
                    left: 0,
                    right: 0,
                    child: VeygoResponsiveControls(child: _buildHeader()),
                  ),
                ],
              ),
            ),

            VeygoResponsiveControls(child: _buildAvailabilityPanel(context)),

            VeygoResponsiveControls(child: _buildBottomNavigation(context)),
          ],
        ),
      ),
    );
  }

  // HEADER

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),

      child: Row(
        children: [
          Builder(
            builder: (context) {
              return _roundButton(
                icon: Icons.menu_rounded,
                semanticLabel: 'Open navigation menu',
                elevated: true,

                onPressed: () {
                  Scaffold.of(context).openDrawer();
                },
              );
            },
          ),

          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: const Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'VEY',
                        style: TextStyle(color: AppTheme.black),
                      ),
                      TextSpan(
                        text: 'GO',
                        style: TextStyle(color: AppTheme.green),
                      ),
                    ],
                  ),
                  style: TextStyle(
                    fontSize: 29,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -1.5,
                  ),
                ),
              ),
            ),
          ),

          _roundButton(
            icon: Icons.account_balance_wallet_outlined,
            semanticLabel: 'Open earnings',

            color: AppTheme.greenDark,
            elevated: true,

            onPressed: _openEarnings,
          ),
        ],
      ),
    );
  }

  // CAMPUS MAP

  Widget _buildCampusMap() {
    final offer = _dispatch.currentOffer;

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,

          options: MapOptions(
            initialCenter: _driverPosition ?? _campusCenter,

            initialZoom: 16,

            minZoom: 13,

            maxZoom: 19,

            onMapReady: () {
              _mapReady = true;

              final position = _driverPosition;

              if (position != null && _followDriver) {
                _moveMap(position);
              }
            },

            onPositionChanged: (camera, hasGesture) {
              if (hasGesture) {
                _followDriver = false;
              }
            },
          ),

          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',

              userAgentPackageName: 'com.veygo.ride',
            ),

            // DRIVER ACCURACY AREA
            ValueListenableBuilder<LatLng?>(
              valueListenable: _driverPositionListenable,
              builder: (context, driverPosition, child) {
                return CircleLayer(
                  circles: driverPosition == null
                      ? const <CircleMarker>[]
                      : [
                          CircleMarker(
                            point: driverPosition,
                            radius: 38,
                            color: AppTheme.green.withValues(alpha: 0.12),
                            borderColor: AppTheme.green.withValues(alpha: 0.25),
                            borderStrokeWidth: 1,
                          ),
                        ],
                );
              },
            ),

            // STRAIGHT-LINE TRIP PREVIEW
            if (offer?.pickupPosition != null && offer?.dropPosition != null)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: [offer!.pickupPosition!, offer.dropPosition!],

                    color: AppTheme.green,

                    strokeWidth: 4,
                  ),
                ],
              ),

            // MAP MARKERS
            ValueListenableBuilder<LatLng?>(
              valueListenable: _driverPositionListenable,
              builder: (context, driverPosition, child) {
                return MarkerLayer(
                  markers: [
                    if (driverPosition != null)
                      Marker(
                        point: driverPosition,
                        width: 48,
                        height: 48,
                        child: _buildDriverMarker(),
                      ),

                    if (offer?.pickupPosition != null)
                      Marker(
                        point: offer!.pickupPosition!,
                        width: 44,
                        height: 44,
                        child: const Icon(
                          Icons.location_on,
                          color: AppTheme.greenDark,
                          size: 42,
                        ),
                      ),

                    if (offer?.dropPosition != null)
                      Marker(
                        point: offer!.dropPosition!,
                        width: 44,
                        height: 44,
                        child: const Icon(
                          Icons.location_on,
                          color: AppTheme.heading,
                          size: 42,
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),

        // ONLINE/OFFLINE STATUS PILL
        Positioned(
          top: MediaQuery.paddingOf(context).top + 84,
          left: 0,
          right: 0,

          child: Center(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),

              decoration: BoxDecoration(
                color: Colors.white,

                borderRadius: BorderRadius.circular(30),

                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),

                    blurRadius: 15,

                    offset: const Offset(0, 4),
                  ),
                ],
              ),

              child: Row(
                mainAxisSize: MainAxisSize.min,

                children: [
                  Container(
                    width: 10,
                    height: 10,

                    decoration: BoxDecoration(
                      color: _statusColor,
                      shape: BoxShape.circle,
                    ),
                  ),

                  const SizedBox(width: 9),

                  Flexible(
                    child: Text(
                      _statusLabel,

                      style: const TextStyle(
                        fontSize: 14,

                        fontWeight: FontWeight.w700,

                        color: AppTheme.heading,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // RECENTER AND REFRESH BUTTONS
        Positioned(
          right: 14,
          bottom: 48,

          child: Column(
            children: [
              _roundButton(
                icon: Icons.refresh_rounded,
                semanticLabel: 'Refresh dashboard',

                onPressed: _refreshDashboard,

                elevated: true,
              ),

              const SizedBox(height: 12),

              _roundButton(
                icon: Icons.my_location_rounded,
                semanticLabel: 'Recenter map on current location',

                color: AppTheme.greenDark,

                onPressed: _recenterMap,

                elevated: true,
              ),
            ],
          ),
        ),

        // CURRENT LOCATION CARD
        Positioned(
          left: 14,
          right: 76,
          bottom: 48,

          child: Container(
            padding: const EdgeInsets.all(12),

            decoration: BoxDecoration(
              color: Colors.white,

              borderRadius: BorderRadius.circular(14),

              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),

                  blurRadius: 12,

                  offset: const Offset(0, 3),
                ),
              ],
            ),

            child: Row(
              children: [
                const Icon(
                  Icons.location_on_outlined,

                  color: AppTheme.greenDark,

                  size: 23,
                ),

                const SizedBox(width: 8),

                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,

                    crossAxisAlignment: CrossAxisAlignment.start,

                    children: [
                      const Text(
                        'CURRENT LOCATION',

                        style: TextStyle(
                          fontSize: 9,

                          fontWeight: FontWeight.w700,

                          color: AppTheme.secondaryText,
                        ),
                      ),

                      const SizedBox(height: 4),

                      ValueListenableBuilder<LatLng?>(
                        valueListenable: _driverPositionListenable,
                        builder: (context, position, child) {
                          final locationName = position == null
                              ? (_locating
                                    ? 'Finding your location...'
                                    : 'Location unavailable')
                              : CampusLocationService.resolve(position);

                          return Text(
                            locationName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.heading,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),

        // MAP ATTRIBUTION
        Positioned(
          right: 5,
          bottom: 4,

          child: Container(
            color: Colors.white70,

            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),

            child: const Text(
              '\u00A9 OpenStreetMap contributors',

              style: TextStyle(fontSize: 10, color: Colors.black87),
            ),
          ),
        ),
      ],
    );
  }

  // DRIVER GPS MARKER

  Widget _buildDriverMarker() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,

        shape: BoxShape.circle,

        border: Border.all(
          color: _dispatch.isOnline ? AppTheme.green : Colors.grey,

          width: 3,
        ),

        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.15), blurRadius: 8),
        ],
      ),

      child: Icon(
        Icons.navigation_rounded,

        color: _dispatch.isOnline ? AppTheme.greenDark : Colors.grey.shade700,

        size: 28,
      ),
    );
  }

  // BOTTOM AVAILABILITY PANEL

  Widget _buildAvailabilityPanel(BuildContext context) {
    final compactWidth =
        VeygoResponsive.isCompact(context) ||
        VeygoResponsive.hasLargeText(context);
    final online = _dispatch.isOnline;

    final busy = _isBusy;

    final hasSession = _availabilitySession.hasSession;
    final loading =
        _initializingAvailability ||
        _dispatch.initializing ||
        _dispatch.changingStatus ||
        _loggingOut;

    String heading;

    String description;

    if (_dispatch.connectionInterrupted) {
      heading = 'Reconnecting...';

      description = 'Checking your connection to Veygo.';
    } else if (busy) {
      heading = 'You have an active ride';

      description = 'Complete your current ride to receive new requests.';
    } else if (online) {
      heading = 'Finding rides nearby...';

      description = 'New ride requests will appear automatically.';
    } else {
      heading = "You're offline";

      description = 'Go online to start receiving rides.';
    }

    return Container(
      width: double.infinity,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.46,
      ),

      padding: EdgeInsets.fromLTRB(
        compactWidth ? 14 : 20,
        compactWidth ? 14 : 18,
        compactWidth ? 14 : 20,
        16,
      ),

      decoration: BoxDecoration(
        color: Colors.white,

        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),

            blurRadius: 20,

            offset: const Offset(0, -4),
          ),
        ],
      ),

      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,

          children: [
            Container(
              width: 36,
              height: 4,

              decoration: BoxDecoration(
                color: Colors.grey.shade300,

                borderRadius: BorderRadius.circular(10),
              ),
            ),

            const SizedBox(height: 16),

            // ONLINE SEARCH INDICATOR
            if (online && !busy && !_dispatch.connectionInterrupted)
              const Padding(
                padding: EdgeInsets.only(bottom: 10),

                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,

                  children: [
                    SizedBox(
                      width: 15,
                      height: 15,

                      child: CircularProgressIndicator(
                        strokeWidth: 2,

                        color: AppTheme.green,
                      ),
                    ),

                    SizedBox(width: 8),

                    Flexible(
                      child: Text(
                        'SEARCHING GNDU CAMPUS',

                        style: TextStyle(
                          fontSize: 10,

                          letterSpacing: 0.8,

                          fontWeight: FontWeight.w800,

                          color: AppTheme.greenDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            Text(
              heading,

              textAlign: TextAlign.center,

              style: const TextStyle(
                fontSize: 22,

                fontWeight: FontWeight.w900,

                color: AppTheme.heading,

                letterSpacing: -0.5,
              ),
            ),

            const SizedBox(height: 7),

            Text(
              description,

              textAlign: TextAlign.center,

              style: const TextStyle(
                fontSize: 13,
                color: AppTheme.secondaryText,
              ),
            ),

            if (_availabilitySession.hasSession) ...[
              const SizedBox(height: 10),
              Text(
                _availabilitySession.isAndroid
                    ? 'Background ride requests depend on device connectivity and service availability.'
                    : _availabilitySession.backgroundLeaseAllowed
                    ? 'Background availability may last up to 5 minutes.'
                    : 'Background availability is disabled.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppTheme.secondaryText,
                ),
              ),
            ],

            // GPS WARNING
            if (_locationError != null) ...[
              const SizedBox(height: 12),

              Row(
                mainAxisAlignment: MainAxisAlignment.center,

                children: [
                  const Icon(
                    Icons.location_off_outlined,

                    size: 16,

                    color: Colors.orange,
                  ),

                  const SizedBox(width: 6),

                  Flexible(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _locationError!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.orange,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],

            // ACTIVE RIDE INFORMATION
            if (_activeRides.isNotEmpty) ...[
              const SizedBox(height: 14),

              _buildActiveRideCard(_activeRides.first),
            ],

            const SizedBox(height: 18),

            // PRIMARY ACTION BUTTON
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: loading || _dispatch.processingOffer
                    ? null
                    : busy
                    ? _openCurrentRide
                    : _toggleAvailability,

                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(0, 56),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  backgroundColor: busy || !hasSession
                      ? AppTheme.green
                      : AppTheme.heading,

                  foregroundColor: Colors.white,

                  elevation: 0,

                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),

                child: loading
                    ? Semantics(
                        label: 'Updating driver availability',
                        liveRegion: true,
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2.5,
                          ),
                        ),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,

                        children: [
                          Icon(
                            busy
                                ? Icons.directions_car
                                : Icons.power_settings_new,

                            size: 22,
                          ),

                          const SizedBox(width: 10),

                          Flexible(
                            child: Text(
                              busy
                                  ? 'OPEN ACTIVE RIDE'
                                  : !_dispatch.initialized
                                  ? 'RECONNECT'
                                  : hasSession
                                  ? 'GO OFFLINE'
                                  : _dispatch.connectionInterrupted
                                  ? 'RECONNECT'
                                  : 'GO ONLINE',

                              style: const TextStyle(
                                fontSize: 16,

                                fontWeight: FontWeight.w800,

                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),

            if (busy && hasSession)
              TextButton(
                onPressed: loading || _dispatch.processingOffer
                    ? null
                    : () {
                        unawaited(_dispatch.goOffline());
                      },

                child: const Text('Go offline after current ride'),
              ),
          ],
        ),
      ),
    );
  }

  // ACTIVE RIDE SUMMARY CARD

  Widget _buildActiveRideCard(RideModel ride) {
    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(13),

      decoration: BoxDecoration(
        color: AppTheme.background,

        borderRadius: BorderRadius.circular(14),

        border: Border.all(color: AppTheme.border),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  ride.displayId,

                  style: const TextStyle(
                    fontSize: 13,

                    fontWeight: FontWeight.w800,

                    color: AppTheme.greenDark,
                  ),
                ),
              ),

              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  '\u20B9${(ride.finalFare ?? ride.estimatedFare).toStringAsFixed(2)}',
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: AppTheme.heading,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          _smallLocationRow(
            Icons.radio_button_checked,

            CampusLocationService.cleanLabel(ride.pickup),

            AppTheme.greenDark,
          ),

          const SizedBox(height: 7),

          _smallLocationRow(
            Icons.location_on,

            CampusLocationService.cleanLabel(ride.drop),

            AppTheme.heading,
          ),
        ],
      ),
    );
  }

  Widget _smallLocationRow(IconData icon, String label, Color color) {
    return Row(
      children: [
        Icon(icon, size: 17, color: color),

        const SizedBox(width: 9),

        Expanded(
          child: Text(
            label,

            maxLines: 1,

            overflow: TextOverflow.ellipsis,

            style: const TextStyle(
              fontSize: 13,

              fontWeight: FontWeight.w600,

              color: AppTheme.heading,
            ),
          ),
        ),
      ],
    );
  }

  // BOTTOM NAVIGATION

  Widget _buildBottomNavigation(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,

        border: Border(top: BorderSide(color: AppTheme.border)),
      ),

      padding: EdgeInsets.symmetric(
        horizontal: MediaQuery.sizeOf(context).width < 360 ? 4 : 0,
        vertical: 8,
      ),

      child: Row(
        children: [
          Expanded(
            child: _navigationItem(
              icon: Icons.map_outlined,

              label: 'Home',

              selected: true,

              onTap: () {
                unawaited(_recenterMap());
              },
            ),
          ),

          Expanded(
            child: _navigationItem(
              icon: Icons.directions_car_outlined,

              label: 'Active ride',

              onTap: _openCurrentRide,
            ),
          ),

          Expanded(
            child: _navigationItem(
              icon: Icons.account_balance_wallet_outlined,

              label: 'Earnings',

              onTap: _openEarnings,
            ),
          ),
        ],
      ),
    );
  }

  Widget _navigationItem({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool selected = false,
  }) {
    final color = selected ? AppTheme.greenDark : AppTheme.secondaryText;

    return Semantics(
      label: label,
      button: true,
      selected: selected,
      container: true,
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,

          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),

            child: Column(
              mainAxisSize: MainAxisSize.min,

              children: [
                Icon(icon, color: color, size: 25),

                const SizedBox(height: 4),

                Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,

                  style: TextStyle(
                    fontSize: 11,

                    color: color,

                    fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ROUND MAP AND HEADER BUTTONS

  Widget _roundButton({
    required IconData icon,
    required String semanticLabel,
    required VoidCallback onPressed,
    Color color = AppTheme.heading,
    bool elevated = false,
  }) {
    return Semantics(
      label: semanticLabel,
      button: true,
      onTap: onPressed,
      child: ExcludeSemantics(
        child: Material(
          color: elevated ? Colors.white : const Color(0xFFF2F5F3),

          elevation: elevated ? 3 : 0,

          shape: const CircleBorder(),

          child: InkWell(
            onTap: onPressed,

            customBorder: const CircleBorder(),

            child: SizedBox(
              width: 48,
              height: 48,

              child: Icon(icon, color: color, size: 24),
            ),
          ),
        ),
      ),
    );
  }

  // DRIVER SIDE MENU

  Widget _buildDrawer() {
    return Drawer(
      backgroundColor: Colors.white,

      child: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,

              color: AppTheme.background,

              padding: const EdgeInsets.all(24),

              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,

                children: [
                  Container(
                    width: 60,
                    height: 60,

                    decoration: const BoxDecoration(
                      color: AppTheme.green,

                      shape: BoxShape.circle,
                    ),

                    child: const Icon(
                      Icons.person,

                      color: Colors.white,

                      size: 34,
                    ),
                  ),

                  const SizedBox(height: 16),

                  const Text(
                    'Veygo Driver',

                    style: TextStyle(
                      fontSize: 23,

                      fontWeight: FontWeight.w900,

                      color: AppTheme.heading,
                    ),
                  ),

                  const SizedBox(height: 6),

                  Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,

                        decoration: BoxDecoration(
                          color: _statusColor,

                          shape: BoxShape.circle,
                        ),
                      ),

                      const SizedBox(width: 7),

                      Flexible(
                        child: Text(
                          _statusLabel,

                          style: const TextStyle(
                            fontSize: 13,

                            color: AppTheme.secondaryText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,

                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: ProfileRatingCard(),
                  ),
                  ListTile(
                    leading: const Icon(
                      Icons.map_outlined,

                      color: AppTheme.greenDark,
                    ),

                    title: const Text('Dashboard'),

                    onTap: () {
                      Navigator.pop(context);
                    },
                  ),

                  ListTile(
                    leading: const Icon(
                      Icons.person_outline,
                      color: AppTheme.greenDark,
                    ),
                    title: const Text('Account'),
                    onTap: _loggingOut
                        ? null
                        : () {
                            Navigator.pop(context);
                            unawaited(_openDriverAccount());
                          },
                  ),

                  ListTile(
                    leading: const Icon(Icons.directions_car_outlined),

                    title: const Text('Active ride'),

                    onTap: () {
                      Navigator.pop(context);

                      unawaited(_openCurrentRide());
                    },
                  ),

                  ListTile(
                    leading: const Icon(Icons.account_balance_wallet_outlined),

                    title: const Text('Earnings'),

                    onTap: () {
                      Navigator.pop(context);

                      unawaited(_openEarnings());
                    },
                  ),

                  const Divider(),

                  if (_availabilitySession.isIOS)
                    SwitchListTile(
                      title: const Text('Background availability'),
                      subtitle: const Text(
                        'Stay available for up to 5 minutes when supported.',
                      ),
                      value: _availabilitySession.backgroundLeaseAllowed,
                      activeThumbColor: AppTheme.green,
                      onChanged: _loggingOut || _initializingAvailability
                          ? null
                          : (enabled) {
                              setState(
                                () => _availabilitySession
                                    .setBackgroundLeaseAllowed(enabled),
                              );
                            },
                    ),
                  SwitchListTile(
                    secondary: const Icon(Icons.volume_up_outlined),

                    title: const Text('Ride alert sound'),

                    value: _alerts.soundEnabled,

                    activeThumbColor: AppTheme.green,

                    onChanged: (enabled) {
                      setState(() {
                        _alerts.setSoundEnabled(enabled);
                      });
                    },
                  ),

                  SwitchListTile(
                    secondary: const Icon(Icons.vibration),

                    title: const Text('Ride alert vibration'),

                    value: _alerts.vibrationEnabled,

                    activeThumbColor: AppTheme.green,

                    onChanged: (enabled) {
                      setState(() {
                        _alerts.setVibrationEnabled(enabled);
                      });
                    },
                  ),

                  ListTile(
                    leading: const Icon(Icons.refresh),

                    title: const Text('Refresh dashboard'),

                    onTap: () {
                      Navigator.pop(context);

                      unawaited(_refreshDashboard());
                    },
                  ),

                  const Divider(),

                  ListTile(
                    leading: const Icon(
                      Icons.support_agent_rounded,
                      color: AppTheme.greenDark,
                    ),
                    title: const Text('Help & Support'),
                    onTap: _loggingOut
                        ? null
                        : () {
                            if (!mounted || _loggingOut) return;

                            final navigator = Navigator.of(context);
                            navigator.pop();

                            navigator.push(
                              MaterialPageRoute<void>(
                                builder: (_) => const SupportScreen(),
                              ),
                            );
                          },
                  ),

                  const Divider(),

                  ListTile(
                    leading: const Icon(Icons.logout, color: Colors.red),

                    title: const Text(
                      'Sign out',

                      style: TextStyle(
                        color: Colors.red,

                        fontWeight: FontWeight.w600,
                      ),
                    ),

                    onTap: () {
                      Navigator.pop(context);

                      unawaited(_confirmLogout());
                    },
                  ),
                ],
              ),
            ),

            const Padding(
              padding: EdgeInsets.all(18),

              child: Text(
                'VEYGO RIDE \u2022 DRIVER',

                style: TextStyle(
                  fontSize: 10,

                  letterSpacing: 2,

                  fontWeight: FontWeight.w800,

                  color: AppTheme.secondaryText,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
