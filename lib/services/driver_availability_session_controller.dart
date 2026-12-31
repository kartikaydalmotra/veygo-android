import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/network/api_client.dart';
import '../models/driver_availability_session_model.dart';
import 'driver_availability_session_service.dart';
import 'native_availability_service.dart';

enum AvailabilityConnectionState {
  offline,
  initializing,
  goingOnline,
  online,
  background,
  reconnecting,
  goingOffline,
  expired,
  failed,
}

class DriverAvailabilitySessionController extends ChangeNotifier {
  DriverAvailabilitySessionController._();

  static final DriverAvailabilitySessionController instance =
      DriverAvailabilitySessionController._();

  final DriverAvailabilitySessionService _service =
      DriverAvailabilitySessionService();

  final NativeAvailabilityService _native = NativeAvailabilityService.instance;

  static const Duration _heartbeatInterval = Duration(seconds: 10);

  static const Duration _statusInterval = Duration(seconds: 5);

  static const Duration _countdownInterval = Duration(seconds: 1);

  DriverAvailabilitySessionModel _availability =
      DriverAvailabilitySessionModel.offline();

  AvailabilityConnectionState _connectionState =
      AvailabilityConnectionState.offline;

  Timer? _heartbeatTimer;
  Timer? _statusTimer;
  Timer? _countdownTimer;

  Future<void> _operationQueue = Future<void>.value();

  String? _sessionId;
  String? _accessToken;
  int? _authenticationGeneration;
  final ApiClient _api = ApiClient.instance;
  String? _baseUrl;
  String? _error;

  int _driverId = 0;
  int _generation = 0;

  bool _initialized = false;
  bool _foreground = true;
  bool _changingStatus = false;
  bool _connectionInterrupted = false;
  bool _shuttingDown = false;
  bool _refreshQueued = false;
  bool _heartbeatQueued = false;
  bool _backgroundLeaseAllowed = true;
  bool _offlinePending = false;

  // ==============================================
  // PUBLIC GETTERS
  // ==============================================

  DriverAvailabilitySessionModel get availability => _availability;

  AvailabilityConnectionState get connectionState => _connectionState;

  String? get sessionId => _sessionId;

  bool get hasCurrentAuthentication =>
      _accessToken != null &&
      _authenticationGeneration != null &&
      _api.isAuthenticationCurrent(_authenticationGeneration!);

  String get expectedAccessToken {
    final token = _accessToken;
    if (token == null || !hasCurrentAuthentication) {
      throw const DriverAvailabilitySessionException(
        message: 'Your authentication session has changed.',
        code: 'AUTH_SESSION_CHANGED',
      );
    }
    return token;
  }

  String? get error => _error;

  int get driverId => _driverId;

  bool get initialized => _initialized;

  bool get isForeground => _foreground;

  bool get isChangingStatus => _changingStatus;

  bool get isShuttingDown => _shuttingDown;

  bool get connectionInterrupted => _connectionInterrupted;

  bool get hasSession => _sessionId != null && _sessionId!.isNotEmpty;

  bool get isOnline =>
      _initialized &&
      !_shuttingDown &&
      hasCurrentAuthentication &&
      !_connectionInterrupted &&
      !_offlinePending &&
      hasSession &&
      _availability.isOnline;

  bool get isBusy => _availability.isBusy;

  bool get isOffline => !isOnline;

  bool get isBackgroundOnline => isOnline && _availability.isBackgroundMode;

  bool get canReceiveRides =>
      isOnline &&
      _foreground &&
      !_changingStatus &&
      _availability.canReceiveRides;

  bool get backgroundLeaseAllowed => _backgroundLeaseAllowed;

  int get backgroundRemainingSeconds =>
      _availability.backgroundRemainingSeconds;

  String get backgroundCountdown => _availability.backgroundCountdown;

  bool get isAndroid => _native.isAndroid;

  bool get isIOS => _native.isIOS;

  String get statusLabel {
    switch (_connectionState) {
      case AvailabilityConnectionState.initializing:
        return 'Connecting';

      case AvailabilityConnectionState.goingOnline:
        return 'Going online';

      case AvailabilityConnectionState.goingOffline:
        return 'Going offline';

      case AvailabilityConnectionState.reconnecting:
        return 'Reconnecting';

      case AvailabilityConnectionState.expired:
        return 'Offline';

      case AvailabilityConnectionState.failed:
        return 'Offline';

      default:
        return _availability.statusLabel;
    }
  }

  String get statusDescription {
    if (_connectionInterrupted) {
      return 'Checking your availability connection.';
    }

    if (_error != null) {
      return _error!;
    }

    return _availability.statusDescription;
  }

  // ==============================================
  // SERIALIZE OPERATIONS
  // ==============================================

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final completer = Completer<T>();

    _operationQueue = _operationQueue.then<void>((_) async {
      try {
        final result = await operation();
        completer.complete(result);
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });

    return completer.future;
  }

  bool _isCurrent(int generation) {
    return generation == _generation && !_shuttingDown;
  }

  // ==============================================
  // INITIALIZATION
  // ==============================================

  Future<void> initialize({
    required int driverId,
    required String accessToken,
    required String baseUrl,
  }) {
    final authenticationGeneration = _api.authenticationGeneration;
    return _serialize<void>(() async {
      final currentToken = await _api.getToken();
      if (_shuttingDown ||
          !_api.isAuthenticationCurrent(authenticationGeneration) ||
          currentToken != accessToken) {
        throw const DriverAvailabilitySessionException(
          message: 'Your authentication session has changed.',
          code: 'AUTH_SESSION_CHANGED',
        );
      }
      if (driverId <= 0 ||
          !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(accessToken)) {
        throw ArgumentError('Invalid driver authentication.');
      }

      if (!isAndroid && !isIOS) {
        throw UnsupportedError('Driver availability requires Android or iOS.');
      }

      if (_initialized &&
          _driverId == driverId &&
          _accessToken == accessToken &&
          _authenticationGeneration == authenticationGeneration &&
          _baseUrl == baseUrl) {
        return;
      }

      if (_initialized) {
        throw StateError('Shut down the previous availability session first.');
      }

      final generation = ++_generation;

      _driverId = driverId;
      _accessToken = accessToken;
      _authenticationGeneration = authenticationGeneration;
      _baseUrl = baseUrl;

      _foreground = true;
      _shuttingDown = false;
      _connectionInterrupted = false;
      _error = null;

      _connectionState = AvailabilityConnectionState.initializing;

      notifyListeners();

      try {
        final result = await _service.getStatus(
          expectedAccessToken: expectedAccessToken,
        );

        if (!_isCurrent(generation)) return;

        _verifyDriver(result);

        // Do not automatically create or take over
        // an availability session during initialization.

        if (result.isOnline && result.hasSession) {
          _sessionId = result.sessionId;

          if (isAndroid &&
              result.isAndroidSession &&
              await _native.hasConfirmedHeartbeat(result.sessionId!)) {
            if (!_isCurrent(generation)) return;
            _applyAvailability(result);
          } else if (isIOS && result.isIOSSession) {
            final restored = await _service.enterForeground(
              expectedAccessToken: expectedAccessToken,
              sessionId: result.sessionId!,
            );

            if (!_isCurrent(generation)) return;

            _applyAvailability(restored);
          } else {
            // No verified native service exists.
            // Revoke the previous owned session.

            await _service.goOffline(
              expectedAccessToken: expectedAccessToken,
              sessionId: result.sessionId!,
            );

            if (!_isCurrent(generation)) return;

            _setLocalOffline();
          }
        } else {
          if (isAndroid) {
            await _native.stop();
          }

          _applyAvailability(result);
        }

        if (!_isCurrent(generation)) return;

        _initialized = true;

        _startTimers();
      } catch (error) {
        if (!_isCurrent(generation)) return;

        _initialized = false;
        _connectionInterrupted = true;

        _error = _errorMessage(error);

        _connectionState = AvailabilityConnectionState.failed;

        rethrow;
      } finally {
        notifyListeners();
      }
    });
  }

  // ==============================================
  // GO ONLINE
  // ==============================================

  Future<bool> goOnline() {
    return _serialize<bool>(() async {
      if (!_initialized || !_foreground || _shuttingDown || _changingStatus) {
        return false;
      }

      if (isOnline) return true;

      // An uncertain previous session must be
      // reconciled before creating a new one.

      if (hasSession) {
        await _refreshInternal();

        if (isOnline) return true;

        if (hasSession) {
          _error =
              'Please reconnect or go offline before starting a new session.';

          notifyListeners();
          return false;
        }
      }

      final generation = ++_generation;

      _changingStatus = true;
      _error = null;
      _connectionInterrupted = false;

      _connectionState = AvailabilityConnectionState.goingOnline;

      notifyListeners();

      String? createdSessionId;

      try {
        if (isAndroid && !await _native.isSupported()) {
          throw StateError(
            'Background availability is not supported on this device.',
          );
        }

        final result = await _service.goOnline(
          expectedAccessToken: expectedAccessToken,
          platform: isAndroid ? 'android' : 'ios',
        );

        createdSessionId = result.sessionId;

        if (!_isCurrent(generation)) {
          if (createdSessionId != null) {
            await _revokeBestEffort(createdSessionId);
          }

          return false;
        }

        _verifyDriver(result);

        final confirmedSessionId = createdSessionId;
        if (confirmedSessionId == null || confirmedSessionId.isEmpty) {
          throw StateError('Server did not return an availability session ID.');
        }

        _sessionId = confirmedSessionId;

        if (isAndroid) {
          await _native.start(
            baseUrl: _baseUrl!,
            accessToken: expectedAccessToken,
            sessionId: confirmedSessionId,
          );
        }

        if (!_isCurrent(generation)) {
          if (isAndroid) {
            await _native.stop();
          }

          await _revokeBestEffort(confirmedSessionId);

          return false;
        }

        // Verify backend ownership after native startup.

        final confirmed = isAndroid
            ? await _service.getStatus(expectedAccessToken: expectedAccessToken)
            : await _service.sendHeartbeat(
                expectedAccessToken: expectedAccessToken,
                sessionId: confirmedSessionId,
              );

        if (!_isCurrent(generation)) {
          await _revokeBestEffort(confirmedSessionId);

          return false;
        }

        if (!confirmed.isOnline ||
            !confirmed.belongsToSession(confirmedSessionId)) {
          throw StateError('Availability confirmation failed.');
        }
        _applyAvailability(confirmed);

        _startTimers();

        return true;
      } catch (error) {
        if (isAndroid) {
          await _stopNativeBestEffort();
        }

        if (createdSessionId != null) {
          await _revokeBestEffort(createdSessionId);
        } else {
          // An online request may have succeeded even
          // if its response was lost. Check the server.

          try {
            final current = await _service.getStatus(
              expectedAccessToken: expectedAccessToken,
            );

            _verifyDriver(current);

            if (current.hasSession && current.sessionId != null) {
              await _revokeBestEffort(current.sessionId!);
            }
          } catch (_) {
            // The server heartbeat timeout remains
            // the final fallback.
          }
        }

        if (_isCurrent(generation)) {
          _setLocalOffline();

          _error = _errorMessage(error);

          _connectionState = AvailabilityConnectionState.failed;
        }

        return false;
      } finally {
        _changingStatus = false;
        notifyListeners();
      }
    });
  }

  // ==============================================
  // GO OFFLINE
  // ==============================================

  Future<bool> goOffline() {
    return _serialize<bool>(() async {
      if (!_initialized || _shuttingDown) {
        return false;
      }

      return _goOfflineInternal();
    });
  }

  Future<bool> _goOfflineInternal() async {
    ++_generation;

    final previousSessionId = _sessionId;
    _offlinePending = true;

    _changingStatus = true;

    _connectionState = AvailabilityConnectionState.goingOffline;

    _error = null;

    _cancelTimers();

    notifyListeners();

    bool nativeStopped = true;

    try {
      if (isAndroid) {
        try {
          await _native.stop();
        } catch (_) {
          nativeStopped = false;
        }
      }

      if (previousSessionId != null) {
        try {
          final result = await _service.goOffline(
            expectedAccessToken: expectedAccessToken,
            sessionId: previousSessionId,
          );

          _verifyDriver(result);
          if (result.isOnline) {
            throw StateError("Offline status not confirmed.");
          }
          _applyAvailability(result);
        } on DriverAvailabilitySessionException catch (error) {
          if (!error.isSessionLost) {
            rethrow;
          }

          _setLocalOffline();
        }
      } else {
        _setLocalOffline();
      }

      _offlinePending = false;
      if (!nativeStopped) {
        _error = 'Availability revoked. Native service shutdown could not be confirmed.';
      }

      return true;
    } catch (error) {
      // Do not report a confirmed offline state
      // while the server request is uncertain.

      _connectionInterrupted = true;

      _connectionState = AvailabilityConnectionState.reconnecting;

      _error =
          'Unable to confirm offline status. '
          'Your session will expire if heartbeats stop.';

      return false;
    } finally {
      _changingStatus = false;

      if (!_shuttingDown) {
        _startTimers();
      }

      notifyListeners();
    }
  }

  Future<bool> setOnline(bool online) {
    return online ? goOnline() : goOffline();
  }

  Future<bool> toggleOnline() {
    return hasSession ? goOffline() : goOnline();
  }

  // ==============================================
  // APPLY SERVER AVAILABILITY
  // ==============================================

  void _verifyDriver(DriverAvailabilitySessionModel result) {
    if (result.driverId != _driverId) {
      throw StateError('Availability belongs to another driver.');
    }
  }

  void _applyAvailability(DriverAvailabilitySessionModel result) {
    expectedAccessToken; // Reject stale authentication before applying state.
    if (!hasCurrentAuthentication) {
      throw StateError("Authentication session changed.");
    }
    _verifyDriver(result);

    _availability = result;

    _connectionInterrupted = false;
    _error = null;

    if (result.isOnline && result.hasSession) {
      _sessionId = result.sessionId;

      _connectionState = result.isBackgroundMode
          ? AvailabilityConnectionState.background
          : AvailabilityConnectionState.online;
    } else {
      _sessionId = null;

      _connectionState = AvailabilityConnectionState.offline;
    }
  }

  void _setLocalOffline() {
    _sessionId = null;
    _offlinePending = false;

    _availability = DriverAvailabilitySessionModel.offline(driverId: _driverId);

    _connectionInterrupted = false;

    _connectionState = AvailabilityConnectionState.offline;
  }

  // ==============================================
  // PERIODIC TIMERS
  // ==============================================

  void _startTimers() {
    _cancelTimers();

    if (!_initialized ||
        !hasCurrentAuthentication ||
        !_foreground ||
        _shuttingDown) {
      return;
    }

    _statusTimer = Timer.periodic(_statusInterval, (_) => _queueRefresh());

    // Android uses the native service.
    // iOS uses Flutter while in the foreground.

    if (isIOS && !_offlinePending) {
      _heartbeatTimer = Timer.periodic(
        _heartbeatInterval,
        (_) => _queueHeartbeat(),
      );
    }

    _countdownTimer = Timer.periodic(_countdownInterval, (_) {
      if (hasSession) {
        notifyListeners();
      }
    });
  }

  void _cancelTimers() {
    _heartbeatTimer?.cancel();
    _statusTimer?.cancel();
    _countdownTimer?.cancel();

    _heartbeatTimer = null;
    _statusTimer = null;
    _countdownTimer = null;
  }

  // ==============================================
  // HEARTBEAT MANAGEMENT
  // ==============================================

  void _queueHeartbeat() {
    if (_heartbeatQueued ||
        !_initialized ||
        !_foreground ||
        _changingStatus ||
        _shuttingDown ||
        !isIOS ||
        !hasSession) {
      return;
    }

    _heartbeatQueued = true;

    unawaited(
      _serialize<void>(() async {
        try {
          await _heartbeatInternal();
        } finally {
          _heartbeatQueued = false;
        }
      }),
    );
  }

  Future<void> _heartbeatInternal() async {
    final id = _sessionId;

    if (_offlinePending ||
        !_foreground ||
        !_initialized ||
        _shuttingDown ||
        id == null ||
        !isIOS ||
        !_availability.isHeartbeatMode) {
      return;
    }

    final generation = _generation;

    try {
      final result = await _service.sendHeartbeat(
        expectedAccessToken: expectedAccessToken,
        sessionId: id,
      );

      if (!_isCurrent(generation)) return;

      _applyAvailability(result);
    } catch (error) {
      if (!_isCurrent(generation)) return;

      await _handleSessionError(error);
    }

    notifyListeners();
  }

  // ==============================================
  // SERVER STATUS REFRESH
  // ==============================================

  void _queueRefresh() {
    if (_refreshQueued ||
        !_initialized ||
        !_foreground ||
        _changingStatus ||
        _shuttingDown) {
      return;
    }

    _refreshQueued = true;

    unawaited(
      _serialize<void>(() async {
        try {
          await _refreshInternal();
        } finally {
          _refreshQueued = false;
        }
      }),
    );
  }

  Future<void> refresh() {
    return _serialize<void>(_refreshInternal);
  }

  Future<void> _refreshInternal() async {
    if (!_initialized || _shuttingDown || !_foreground) {
      return;
    }

    final generation = _generation;
    final expectedSessionId = _sessionId;
    if (_offlinePending) {
      await _goOfflineInternal();
      return;
    }

    try {
      final result = await _service.getStatus(
        expectedAccessToken: expectedAccessToken,
      );

      if (!_isCurrent(generation)) return;

      _verifyDriver(result);

      if (expectedSessionId == null) {
        // Never silently adopt an unexpected session.

        if (result.isOnline) {
          _connectionInterrupted = true;

          _connectionState = AvailabilityConnectionState.reconnecting;

          _error = 'An unexpected availability session exists.';

          notifyListeners();
          return;
        }

        _applyAvailability(result);
      } else if (!result.isOnline ||
          !result.belongsToSession(expectedSessionId)) {
        await _expireSession(
          'Your availability session has expired or changed.',
        );

        if (!result.online) {
          _applyAvailability(result);
        }
      } else {
        if (isAndroid &&
            !await _native.hasConfirmedHeartbeat(expectedSessionId)) {
          await _revokeBestEffort(expectedSessionId);

          await _expireSession(
            'Background availability has stopped. Go online again.',
          );
        } else {
          if (!_isCurrent(generation)) return;
          _applyAvailability(result);
        }
      }
    } catch (error) {
      if (!_isCurrent(generation)) return;

      await _handleSessionError(error);
    }

    notifyListeners();
  }

  // ==============================================
  // IOS BACKGROUND PREFERENCE
  // ==============================================

  void setBackgroundLeaseAllowed(bool allowed) {
    _backgroundLeaseAllowed = allowed;

    notifyListeners();
  }

  // ==============================================
  // APP BACKGROUND LIFECYCLE
  // ==============================================

  Future<void> enterBackground() {
    _foreground = false;

    _cancelTimers();

    notifyListeners();

    return _serialize<void>(() async {
      if (!_initialized || _shuttingDown || _foreground || !hasSession) {
        return;
      }

      // Android continues using native heartbeats.

      if (isAndroid) return;

      final id = _sessionId!;

      if (_offlinePending || !_backgroundLeaseAllowed) {
        await _goOfflineInternal();
        return;
      }

      final generation = _generation;

      try {
        final result = await _service.enterBackground(
          expectedAccessToken: expectedAccessToken,
          sessionId: id,
        );

        if (!_isCurrent(generation)) return;

        _applyAvailability(result);
      } catch (error) {
        if (!_isCurrent(generation)) return;

        await _handleSessionError(error);
      }

      notifyListeners();
    });
  }

  // ==============================================
  // APP FOREGROUND LIFECYCLE
  // ==============================================

  Future<void> enterForeground() {
    _foreground = true;

    return _serialize<void>(() async {
      if (!_initialized || _shuttingDown) {
        return;
      }

      final generation = _generation;
      final id = _sessionId;

      try {
        if (_offlinePending) {
          await _goOfflineInternal();
        } else if (id == null) {
          await _refreshInternal();
        } else if (isIOS) {
          final current = await _service.getStatus(
            expectedAccessToken: expectedAccessToken,
          );

          if (!_isCurrent(generation)) return;

          _verifyDriver(current);

          if (!current.isOnline || !current.belongsToSession(id)) {
            await _expireSession('Your background availability has expired.');
          } else {
            final result = await _service.enterForeground(
              expectedAccessToken: expectedAccessToken,
              sessionId: id,
            );

            if (!_isCurrent(generation)) return;

            _applyAvailability(result);
          }
        } else {
          await _refreshInternal();
        }
      } catch (error) {
        if (!_isCurrent(generation)) return;

        await _handleSessionError(error);
      } finally {
        _startTimers();

        notifyListeners();
      }
    });
  }

  // ==============================================
  // SESSION ERROR HANDLING
  // ==============================================

  Future<void> _handleSessionError(Object error) async {
    if (!hasCurrentAuthentication ||
        (error is DriverAvailabilitySessionException &&
            (error.isAuthenticationChanged ||
                error.isUnauthorized ||
                error.isForbidden))) {
      _cancelTimers();
      await _expireSession(_errorMessage(error));
      _initialized = false;
      notifyListeners();
      return;
    }
    if (error is DriverAvailabilitySessionException && error.isSessionLost) {
      await _expireSession(error.message);
      return;
    }

    _connectionInterrupted = true;

    _connectionState = AvailabilityConnectionState.reconnecting;

    _error = _errorMessage(error);
  }

  Future<void> _expireSession(String message) async {
    ++_generation;

    if (isAndroid) {
      await _stopNativeBestEffort();
    }

    _setLocalOffline();

    _connectionState = AvailabilityConnectionState.expired;

    _error = message;

    notifyListeners();
  }

  // ==============================================
  // BEST-EFFORT CLEANUP
  // ==============================================

  Future<void> _revokeBestEffort(String sessionId) async {
    try {
      await _service.goOffline(
        expectedAccessToken: expectedAccessToken,
        sessionId: sessionId,
      );
    } catch (_) {
      // Server-side expiration is the fallback.
    }
  }

  Future<void> _stopNativeBestEffort() async {
    if (!isAndroid) return;

    try {
      await _native.stop();
    } catch (_) {
      // Server session revocation is also required.
    }
  }

  String _errorMessage(Object error) {
    if (error is DriverAvailabilitySessionException) {
      return error.message;
    }

    if (error is NativeAvailabilityException) {
      return error.message;
    }

    return 'Unable to update driver availability.';
  }

  // ==============================================
  // LOGOUT AND SESSION SHUTDOWN
  // ==============================================

  Future<void> shutdown() {
    _shuttingDown = true;

    ++_generation;

    _cancelTimers();

    notifyListeners();

    return _serialize<void>(() async {
      final previousSessionId = _sessionId;

      try {
        await _stopNativeBestEffort();

        if (previousSessionId != null) {
          await _revokeBestEffort(previousSessionId);
        }
      } finally {
        _cancelTimers();

        _sessionId = null;
        _accessToken = null;
        _authenticationGeneration = null;
        _baseUrl = null;
        _error = null;

        _driverId = 0;

        _initialized = false;
        _foreground = false;
        _changingStatus = false;
        _connectionInterrupted = false;
        _refreshQueued = false;
        _heartbeatQueued = false;
        _backgroundLeaseAllowed = true;
        _offlinePending = false;

        _availability = DriverAvailabilitySessionModel.offline();

        _connectionState = AvailabilityConnectionState.offline;

        _shuttingDown = false;

        notifyListeners();
      }
    });
  }
}
