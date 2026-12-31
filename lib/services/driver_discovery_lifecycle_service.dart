import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../core/network/api_client.dart';

import 'driver_availability_session_controller.dart';
import 'driver_dispatch_controller.dart';
import 'driver_discovery_controller.dart';
import 'ride_lifecycle_controller.dart';

// ==============================================
// DRIVER DISCOVERY LIFECYCLE SERVICE
// ==============================================

class DriverDiscoveryLifecycleService with WidgetsBindingObserver {
  DriverDiscoveryLifecycleService._();

  static final DriverDiscoveryLifecycleService instance =
      DriverDiscoveryLifecycleService._();

  final ApiClient _api = ApiClient.instance;

  final DriverAvailabilitySessionController _availability =
      DriverAvailabilitySessionController.instance;

  final DriverDispatchController _dispatch = DriverDispatchController.instance;

  final DriverDiscoveryController _discovery =
      DriverDiscoveryController.instance;

  final RideLifecycleController _rideLifecycle =
      RideLifecycleController.instance;

  // ==============================================
  // INTERNAL STATE
  // ==============================================

  bool _attached = false;

  bool _foreground = false;

  bool _synchronizing = false;

  bool _syncRequested = false;

  bool _syncScheduled = false;

  Timer? _verificationTimer;

  String? _requestedSessionId;

  int? _requestedAuthenticationGeneration;

  Future<void>? _stopOperation;

  // ==============================================
  // PUBLIC GETTERS
  // ==============================================

  bool get isAttached => _attached;

  bool get isForeground => _foreground;

  bool get isDiscoveryRunning => _discovery.isRunning;

  // ==============================================
  // DRIVER ELIGIBILITY
  // ==============================================

  bool get _isEligible {
    return _attached &&
        _foreground &&
        _availability.initialized &&
        _availability.hasCurrentAuthentication &&
        !_availability.isShuttingDown &&
        _availability.isForeground &&
        _availability.canReceiveRides &&
        !_availability.isBackgroundOnline &&
        !_availability.isBusy &&
        _availability.sessionId != null &&
        _dispatch.initialized &&
        _dispatch.isOnline &&
        !_dispatch.connectionInterrupted &&
        !_dispatch.changingStatus &&
        !_dispatch.processingOffer &&
        !_dispatch.isBusy &&
        !_rideLifecycle.isMonitoring &&
        !_rideLifecycle.isHandlingTerminalState;
  }

  // ==============================================
  // ATTACH GLOBAL LIFECYCLE LISTENERS
  // ==============================================

  void attach() {
    if (_attached) {
      return;
    }

    _attached = true;

    final state = WidgetsBinding.instance.lifecycleState;

    _foreground = state == null || state == AppLifecycleState.resumed;

    WidgetsBinding.instance.addObserver(this);

    _availability.addListener(_handleStateChanged);

    _dispatch.addListener(_handleStateChanged);

    _rideLifecycle.addListener(_handleStateChanged);

    // Periodic verification protects against
    // missed controller notifications.

    _verificationTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _handleStateChanged(),
    );

    _handleStateChanged();

    _debug('Discovery lifecycle attached.');
  }

  // ==============================================
  // APPLICATION FOREGROUND / BACKGROUND
  // ==============================================

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_attached) {
      return;
    }

    _foreground = state == AppLifecycleState.resumed;

    _handleStateChanged();
  }

  // ==============================================
  // HANDLE CONTROLLER CHANGES
  // ==============================================

  void _handleStateChanged() {
    if (!_attached) {
      return;
    }

    final sessionId = _availability.sessionId;

    final authGeneration = _api.authenticationGeneration;

    final ownershipChanged =
        _requestedSessionId != null &&
        (_requestedSessionId != sessionId ||
            _requestedAuthenticationGeneration != authGeneration);

    if (!_isEligible || ownershipChanged) {
      _requestedSessionId = null;

      _requestedAuthenticationGeneration = null;

      _requestStop();
    }

    _scheduleSynchronization();
  }

  // ==============================================
  // STOP DISCOVERY IMMEDIATELY
  // ==============================================

  void _requestStop() {
    if (_stopOperation != null) {
      return;
    }

    if (!_discovery.isRunning &&
        !_discovery.isUpdating &&
        _discovery.sessionId == null &&
        !_synchronizing) {
      return;
    }

    // stop() invalidates pending GPS operations
    // immediately, before asynchronous cleanup.

    final operation = _discovery.stop(clearLocation: true);

    _stopOperation = operation;

    unawaited(_finishStop(operation));
  }

  Future<void> _finishStop(Future<void> operation) async {
    try {
      await operation;
    } catch (_) {
      _debug('Discovery cleanup incomplete.');
    } finally {
      if (identical(_stopOperation, operation)) {
        _stopOperation = null;
      }

      if (_attached) {
        _scheduleSynchronization();
      }
    }
  }

  // ==============================================
  // COALESCE REPEATED STATE NOTIFICATIONS
  // ==============================================

  void _scheduleSynchronization() {
    if (!_attached) {
      return;
    }

    _syncRequested = true;

    if (_synchronizing || _syncScheduled) {
      return;
    }

    _syncScheduled = true;

    scheduleMicrotask(() {
      _syncScheduled = false;

      if (!_attached) {
        return;
      }

      unawaited(_synchronize());
    });
  }

  // ==============================================
  // SYNCHRONIZE DISCOVERY STATE
  // ==============================================

  Future<void> _synchronize() async {
    if (!_attached || _synchronizing) {
      return;
    }

    _synchronizing = true;

    _syncRequested = false;

    try {
      final pendingStop = _stopOperation;

      if (pendingStop != null) {
        await pendingStop;
      }

      if (!_isEligible) {
        if (_discovery.isRunning || _discovery.sessionId != null) {
          await _discovery.stop(clearLocation: true);
        }

        _requestedSessionId = null;

        _requestedAuthenticationGeneration = null;

        return;
      }

      final sessionId = _availability.sessionId;

      if (sessionId == null) {
        return;
      }

      final authGeneration = _api.authenticationGeneration;

      final accessToken = _availability.expectedAccessToken;

      // Keep the existing discovery session
      // running without restarting its GPS timer.

      if (_discovery.isRunning &&
          _discovery.sessionId == sessionId &&
          _requestedSessionId == sessionId &&
          _requestedAuthenticationGeneration == authGeneration) {
        return;
      }

      // Do not repeatedly restart a controller
      // that terminated with a permanent error.

      if (!_discovery.isRunning &&
          _discovery.state == DriverDiscoveryState.failed &&
          _requestedSessionId == sessionId &&
          _requestedAuthenticationGeneration == authGeneration) {
        return;
      }

      _requestedSessionId = sessionId;

      _requestedAuthenticationGeneration = authGeneration;

      await _discovery.start(
        sessionId: sessionId,
        expectedAccessToken: accessToken,
      );

      // Recheck eligibility after asynchronous
      // initialization has completed.

      if (!_isEligible ||
          _availability.sessionId != sessionId ||
          !_api.isAuthenticationCurrent(authGeneration)) {
        _requestedSessionId = null;

        _requestedAuthenticationGeneration = null;

        await _discovery.stop(clearLocation: true);

        return;
      }

      _debug('Discovery synchronized successfully.');
    } catch (_) {
      _requestedSessionId = null;

      _requestedAuthenticationGeneration = null;

      try {
        await _discovery.stop(clearLocation: true);
      } catch (_) {
        // Server-side expiry remains the fallback.
      }

      _debug('Discovery synchronization incomplete.');
    } finally {
      _synchronizing = false;

      if (_attached && _syncRequested) {
        _scheduleSynchronization();
      }
    }
  }

  // ==============================================
  // DETACH AND CLEANUP
  // ==============================================

  Future<void> detach() async {
    _attached = false;

    _foreground = false;

    _syncRequested = false;

    _verificationTimer?.cancel();

    _verificationTimer = null;

    WidgetsBinding.instance.removeObserver(this);

    _availability.removeListener(_handleStateChanged);

    _dispatch.removeListener(_handleStateChanged);

    _rideLifecycle.removeListener(_handleStateChanged);

    _requestedSessionId = null;

    _requestedAuthenticationGeneration = null;

    await _discovery.stop(clearLocation: true);

    _debug('Discovery lifecycle detached.');
  }

  // ==============================================
  // DEBUG LOGGING
  // ==============================================

  void _debug(String message) {
    if (kDebugMode) {
      debugPrint('VEYGO DISCOVERY LIFECYCLE: $message');
    }
  }
}
