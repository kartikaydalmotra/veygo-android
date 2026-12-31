import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/ride_lifecycle_model.dart';

import 'ride_lifecycle_service.dart';
import 'driver_tracking_controller.dart';
import 'driver_dispatch_controller.dart';
import 'ride_alert_service.dart';

enum RideMonitoringState {
  idle,
  checking,
  active,
  reconnecting,
  completed,
  cancelled,
  accessLost,
  inactive,
  verificationFailed,
}

class RideLifecycleController extends ChangeNotifier {
  // SINGLETON

  RideLifecycleController._();

  static final RideLifecycleController instance = RideLifecycleController._();

  final RideLifecycleService _service = RideLifecycleService();

  final DriverTrackingController _tracking = DriverTrackingController.instance;

  final DriverDispatchController _dispatch = DriverDispatchController.instance;

  final RideAlertService _alerts = RideAlertService.instance;

  // CONFIGURATION

  static const Duration monitoringInterval = Duration(seconds: 5);

  static const Duration verificationTimeout = Duration(seconds: 15);

  // MONITORING STATE

  Timer? _monitoringTimer;

  RideLifecycleModel? _lifecycle;

  RideMonitoringState _state = RideMonitoringState.idle;

  int? _rideId;

  int _generation = 0;

  int _consecutiveFailures = 0;

  bool _monitoring = false;

  bool _suspended = false;

  bool _handlingTerminalState = false;

  bool _refreshRequested = false;

  Future<void>? _verificationOperation;

  Future<void>? _terminalOperation;

  String? _error;

  DateTime? _lastVerifiedAt;

  // PUBLIC GETTERS

  int? get rideId => _rideId;

  RideLifecycleModel? get lifecycle => _lifecycle;

  RideMonitoringState get state => _state;

  bool get isMonitoring => _monitoring;

  bool get isChecking => _verificationOperation != null;

  bool get isSuspended => _suspended;

  bool get isHandlingTerminalState => _handlingTerminalState;

  String? get error => _error;

  DateTime? get lastVerifiedAt => _lastVerifiedAt;

  int get consecutiveFailures => _consecutiveFailures;

  bool get isActive => _state == RideMonitoringState.active;

  bool get isCancelled => _state == RideMonitoringState.cancelled;

  bool get isCompleted => _state == RideMonitoringState.completed;

  bool get isReconnecting => _state == RideMonitoringState.reconnecting;

  bool get isAccessLost => _state == RideMonitoringState.accessLost;

  bool get isInactive => _state == RideMonitoringState.inactive;

  bool get isTerminal => isCancelled || isCompleted;

  bool get hasEnded => isTerminal || isAccessLost || isInactive;

  bool get hasFreshVerification {
    final verifiedAt = _lastVerifiedAt;

    if (verifiedAt == null) {
      return false;
    }

    final age = DateTime.now().difference(verifiedAt);

    return !age.isNegative && age <= verificationTimeout;
  }

  bool get canUpdateRide =>
      _monitoring &&
      !_suspended &&
      !_handlingTerminalState &&
      _state == RideMonitoringState.active &&
      _lifecycle?.isActive == true &&
      hasFreshVerification;

  String get displayId {
    final id = _rideId;

    if (id == null || id <= 0) {
      return 'Unavailable';
    }

    return '#VEY${id.toString().padLeft(5, '0')}';
  }

  // STATUS MESSAGE

  String get message {
    switch (_state) {
      case RideMonitoringState.idle:
        return 'No ride is being monitored.';

      case RideMonitoringState.checking:
        return 'Verifying ride status...';

      case RideMonitoringState.active:
        return 'Ride assignment verified.';

      case RideMonitoringState.reconnecting:
        return 'Connection interrupted. Retrying...';

      case RideMonitoringState.completed:
        return 'Ride completed successfully.';

      case RideMonitoringState.cancelled:
        return 'This ride has been cancelled.';

      case RideMonitoringState.accessLost:
        return _error ?? 'Access to this ride has been lost.';

      case RideMonitoringState.inactive:
        return 'This ride is no longer active.';

      case RideMonitoringState.verificationFailed:
        return _error ?? 'Unable to verify ride status.';
    }
  }

  // VERIFY CURRENT MONITOR SESSION

  bool _isCurrent(int generation, int rideId) {
    return generation == _generation &&
        _rideId == rideId &&
        _monitoring &&
        !_suspended &&
        !_handlingTerminalState;
  }

  // START MONITORING

  Future<void> startMonitoring({required int rideId}) async {
    if (rideId <= 0) {
      return;
    }

    if (_handlingTerminalState) {
      return;
    }

    // Prevent duplicate monitors.

    if (_monitoring && _rideId == rideId) {
      if (_suspended) {
        return;
      }

      await refresh();

      return;
    }

    // Do not replace an ongoing ride
    // with a different ride.

    if (_monitoring && _rideId != null && _rideId != rideId) {
      debugPrint('VEYGO LIFECYCLE: Another ride is already being monitored.');

      return;
    }

    // Do not restart a finished ride
    // using stale dashboard information.

    if (_rideId == rideId && hasEnded) {
      return;
    }

    _cancelTimer();

    ++_generation;

    _rideId = rideId;

    _lifecycle = null;

    _error = null;

    _lastVerifiedAt = null;

    _consecutiveFailures = 0;

    _refreshRequested = false;

    _monitoring = true;

    _state = RideMonitoringState.checking;

    _alerts.stopAlert();

    _dispatch.markRideActive(rideId: rideId);

    notifyListeners();

    if (_suspended) {
      return;
    }

    _startTimer();

    await refresh();

    debugPrint('VEYGO LIFECYCLE: Monitoring ride $rideId.');
  }

  // TIMER MANAGEMENT

  void _startTimer() {
    _cancelTimer();

    if (!_monitoring || _suspended || _handlingTerminalState) {
      return;
    }

    _monitoringTimer = Timer.periodic(monitoringInterval, (_) {
      unawaited(refresh());
    });
  }

  void _cancelTimer() {
    _monitoringTimer?.cancel();

    _monitoringTimer = null;
  }

  // REFRESH CURRENT RIDE
  //
  // Reuses an existing verification request
  // rather than sending duplicate requests.

  Future<void> refresh() {
    if (!_monitoring ||
        _suspended ||
        _handlingTerminalState ||
        _rideId == null) {
      return Future<void>.value();
    }

    final existingOperation = _verificationOperation;

    if (existingOperation != null) {
      return existingOperation;
    }

    final completer = Completer<void>();

    _verificationOperation = completer.future;

    final generation = _generation;

    final rideId = _rideId!;

    unawaited(
      _runVerification(
        generation: generation,
        rideId: rideId,
        completer: completer,
      ),
    );

    return completer.future;
  }

  // REQUEST A FRESH VERIFICATION
  //
  // Used after a status update to ensure
  // that an older in-flight response
  // cannot overwrite the new ride status.

  Future<void> refreshNow() async {
    if (!_monitoring ||
        _suspended ||
        _handlingTerminalState ||
        _rideId == null) {
      return;
    }

    final rideId = _rideId!;

    final generation = ++_generation;

    _lastVerifiedAt = null;

    _state = RideMonitoringState.checking;

    notifyListeners();

    final existingOperation = _verificationOperation;

    if (existingOperation != null) {
      await existingOperation;
    }

    if (!_isCurrent(generation, rideId)) {
      return;
    }

    await refresh();
  }

  // EXECUTE VERIFICATION REQUEST

  Future<void> _runVerification({
    required int generation,
    required int rideId,
    required Completer<void> completer,
  }) async {
    notifyListeners();

    try {
      final lifecycle = await _service.getLifecycle(rideId);

      if (!_isCurrent(generation, rideId)) {
        return;
      }

      _lifecycle = lifecycle;

      _error = null;

      _consecutiveFailures = 0;

      _lastVerifiedAt = DateTime.now();

      // CONFIRMED CANCELLATION

      if (lifecycle.isCancelled) {
        await _handleTerminalState(RideMonitoringState.cancelled, rideId);

        return;
      }

      // CONFIRMED COMPLETION

      if (lifecycle.isCompleted) {
        await _handleTerminalState(RideMonitoringState.completed, rideId);

        return;
      }

      // RIDE NO LONGER ACTIVE

      if (!lifecycle.isActive) {
        await _handleTerminalState(RideMonitoringState.inactive, rideId);

        return;
      }

      // ACTIVE RIDE VERIFIED

      _state = RideMonitoringState.active;

      notifyListeners();
    } on RideLifecycleException catch (error) {
      if (!_isCurrent(generation, rideId)) {
        return;
      }

      await _handleServiceError(error, rideId);
    } catch (error) {
      if (!_isCurrent(generation, rideId)) {
        return;
      }

      _consecutiveFailures++;

      _lastVerifiedAt = null;

      _error = 'Unable to verify ride status.';

      _state = RideMonitoringState.verificationFailed;

      debugPrint('VEYGO LIFECYCLE ERROR: $error');

      notifyListeners();
    } finally {
      if (identical(_verificationOperation, completer.future)) {
        _verificationOperation = null;
      }

      if (!completer.isCompleted) {
        completer.complete();
      }

      notifyListeners();

      // If the app resumed while an older
      // request was running, verify again.

      if (_refreshRequested &&
          _monitoring &&
          !_suspended &&
          !_handlingTerminalState) {
        _refreshRequested = false;

        unawaited(refresh());
      }
    }
  }

  // HANDLE NETWORK AND SERVER ERRORS

  Future<void> _handleServiceError(
    RideLifecycleException error,
    int rideId,
  ) async {
    _error = error.message;

    _lastVerifiedAt = null;

    _consecutiveFailures++;

    // CONFIRMED CANCELLATION ERROR

    if (error.isCancelled) {
      await _handleTerminalState(RideMonitoringState.cancelled, rideId);

      return;
    }

    // CONFIRMED COMPLETION ERROR

    if (error.isCompleted) {
      await _handleTerminalState(RideMonitoringState.completed, rideId);

      return;
    }

    // AUTHORIZATION OR ASSIGNMENT LOST
    //
    // Do not incorrectly report that the
    // passenger cancelled the ride.

    if (error.isAccessLost) {
      await _handleTerminalState(RideMonitoringState.accessLost, rideId);

      return;
    }

    // TEMPORARY NETWORK FAILURE
    //
    // Preserve the ride assignment and
    // existing GPS tracking.

    if (error.retryable) {
      _state = RideMonitoringState.reconnecting;

      notifyListeners();

      return;
    }

    // INVALID OR UNKNOWN SERVER RESPONSE

    _state = RideMonitoringState.verificationFailed;

    notifyListeners();
  }

  // HANDLE FINISHED OR UNAVAILABLE RIDE

  Future<void> _handleTerminalState(
    RideMonitoringState terminalState,
    int rideId,
  ) {
    if (_rideId != rideId) {
      return Future<void>.value();
    }

    final existingOperation = _terminalOperation;

    if (existingOperation != null) {
      return existingOperation;
    }

    final completer = Completer<void>();

    _terminalOperation = completer.future;

    _handlingTerminalState = true;

    _monitoring = false;

    _refreshRequested = false;

    ++_generation;

    _cancelTimer();

    _alerts.stopAlert();

    _state = terminalState;

    notifyListeners();

    unawaited(
      _performTerminalCleanup(
        terminalState: terminalState,
        rideId: rideId,
        completer: completer,
      ),
    );

    return completer.future;
  }

  // STOP GPS AND SYNCHRONIZE AVAILABILITY

  Future<void> _performTerminalCleanup({
    required RideMonitoringState terminalState,
    required int rideId,
    required Completer<void> completer,
  }) async {
    try {
      // Stop GPS only for the matching ride.

      if (_tracking.rideId == rideId) {
        await _tracking.stopTracking(
          message: terminalState == RideMonitoringState.completed
              ? 'Ride completed.'
              : terminalState == RideMonitoringState.cancelled
              ? 'Ride cancelled.'
              : 'Ride tracking stopped.',
        );
      }
    } catch (error) {
      debugPrint('VEYGO LIFECYCLE GPS CLEANUP ERROR: $error');

      _error = 'Unable to finish GPS cleanup.';
    }

    try {
      // Synchronize with WordPress.
      //
      // Never automatically force the
      // driver online after a ride ends.

      await _dispatch.refreshAfterRide();
    } catch (error) {
      debugPrint('VEYGO LIFECYCLE AVAILABILITY ERROR: $error');

      _error = 'Ride ended, but availability could not be refreshed.';
    } finally {
      _handlingTerminalState = false;

      _terminalOperation = null;

      if (!completer.isCompleted) {
        completer.complete();
      }

      notifyListeners();

      debugPrint('VEYGO LIFECYCLE: Ride $rideId ended with $terminalState.');
    }
  }

  // SUSPEND FOREGROUND MONITORING

  void suspend() {
    if (_suspended) {
      return;
    }

    _suspended = true;

    ++_generation;

    _refreshRequested = false;

    _lastVerifiedAt = null;

    _cancelTimer();

    if (_monitoring) {
      _state = RideMonitoringState.checking;
    }

    notifyListeners();
  }

  // RESUME MONITORING

  Future<void> resume() async {
    _suspended = false;

    if (!_monitoring || _rideId == null || _handlingTerminalState) {
      return;
    }

    final rideId = _rideId!;

    final generation = ++_generation;

    _lastVerifiedAt = null;

    _state = RideMonitoringState.checking;

    notifyListeners();

    _startTimer();

    final existingOperation = _verificationOperation;

    if (existingOperation != null) {
      _refreshRequested = true;

      await existingOperation;
    }

    if (!_isCurrent(generation, rideId)) {
      return;
    }

    _refreshRequested = false;

    await refresh();
  }

  // STOP MONITORING
  //
  // GPS is not stopped automatically
  // because an ongoing ride may still
  // require location sharing.

  void stopMonitoring() {
    if (_handlingTerminalState) {
      return;
    }

    ++_generation;

    _cancelTimer();

    _monitoring = false;

    _suspended = false;

    _refreshRequested = false;

    _rideId = null;

    _lifecycle = null;

    _error = null;

    _lastVerifiedAt = null;

    _consecutiveFailures = 0;

    _state = RideMonitoringState.idle;

    notifyListeners();
  }

  // CLEAR FINISHED RIDE INFORMATION

  void clearFinishedRide() {
    if (_monitoring || _handlingTerminalState) {
      return;
    }

    stopMonitoring();
  }

  // WAIT FOR TERMINAL CLEANUP

  Future<void> waitForCleanup() async {
    final operation = _terminalOperation;

    if (operation != null) {
      await operation;
    }
  }

  // RESET CONTROLLER

  void reset() {
    stopMonitoring();
  }

  // COMPLETE LOGOUT CLEANUP

  Future<void> shutdown() async {
    _suspended = true;

    ++_generation;

    _refreshRequested = false;

    _cancelTimer();

    _alerts.stopAlert();

    final terminalOperation = _terminalOperation;

    if (terminalOperation != null) {
      await terminalOperation;
    }

    final trackedRideId = _tracking.rideId;

    if (trackedRideId != null) {
      await _tracking.stopTracking(message: 'Driver signed out.');
    }

    stopMonitoring();
  }
}
