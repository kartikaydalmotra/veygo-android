import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/network/api_client.dart';

import 'push_notification_service.dart';
import 'push_token_service.dart';

enum PushRegistrationState {
  idle,
  requestingPermission,
  permissionDenied,
  registering,
  registered,
  retrying,
  failed,
}

class PushTokenController extends ChangeNotifier {
  PushTokenController._();

  static final PushTokenController instance = PushTokenController._();

  final PushNotificationService _notifications =
      PushNotificationService.instance;

  final PushTokenService _service = PushTokenService();

  final ApiClient _api = ApiClient.instance;

  static const Duration refreshInterval = Duration(hours: 12);

  // STREAMS AND TIMERS

  StreamSubscription<String>? _tokenSubscription;

  Timer? _retryTimer;
  Timer? _refreshTimer;

  Future<void>? _syncOperation;
  Future<void>? _stopOperation;

  final Set<String> _attemptedTokens = {};

  // REGISTRATION STATE

  PushRegistrationState _state = PushRegistrationState.idle;

  int? _driverId;

  String? _authenticationToken;

  String? _registeredToken;
  String? _pendingToken;
  String? _error;

  bool _active = false;
  bool _syncRequested = false;

  int _generation = 0;
  int _retryAttempt = 0;

  DateTime? _lastRegisteredAt;

  // ==============================================
  // PUBLIC GETTERS
  // ==============================================

  PushRegistrationState get state => _state;

  int? get driverId => _driverId;

  bool get isActive => _active;

  bool get isRegistered =>
      _active &&
      _state == PushRegistrationState.registered &&
      _registeredToken != null;

  bool get isRegistering =>
      _state == PushRegistrationState.registering ||
      _state == PushRegistrationState.requestingPermission;

  bool get isRetrying => _state == PushRegistrationState.retrying;

  bool get permissionDenied => _state == PushRegistrationState.permissionDenied;

  String? get error => _error;

  DateTime? get lastRegisteredAt => _lastRegisteredAt;

  String get statusMessage {
    switch (_state) {
      case PushRegistrationState.idle:
        return 'Notifications are not registered.';

      case PushRegistrationState.requestingPermission:
        return 'Checking notification permission...';

      case PushRegistrationState.permissionDenied:
        return 'Notification permission is disabled.';

      case PushRegistrationState.registering:
        return 'Connecting notifications...';

      case PushRegistrationState.registered:
        return 'Ride notifications are enabled.';

      case PushRegistrationState.retrying:
        return 'Reconnecting notifications...';

      case PushRegistrationState.failed:
        return _error ?? 'Unable to register notifications.';
    }
  }

  // ==============================================
  // START AUTHENTICATED DRIVER SESSION
  // ==============================================

  Future<void> startSession({required int driverId}) async {
    if (driverId <= 0) {
      throw ArgumentError('A valid driver ID is required.');
    }

    final stopping = _stopOperation;

    if (stopping != null) {
      await stopping;
    }

    final initialGeneration = _generation;

    final authenticationToken = await _api.getToken();

    if (initialGeneration != _generation || _stopOperation != null) {
      return;
    }

    if (authenticationToken == null || authenticationToken.isEmpty) {
      throw StateError('Authenticated session required.');
    }

    if (_active) {
      if (_driverId == driverId &&
          _authenticationToken == authenticationToken) {
        await refresh();

        return;
      }

      throw StateError('End the previous notification session first.');
    }

    final generation = ++_generation;

    _active = true;

    _driverId = driverId;

    _authenticationToken = authenticationToken;

    _registeredToken = null;
    _pendingToken = null;
    _lastRegisteredAt = null;

    _retryAttempt = 0;
    _error = null;

    _attemptedTokens.clear();

    _state = PushRegistrationState.requestingPermission;

    notifyListeners();

    await _requestSync(generation);
  }

  // ==============================================
  // SESSION GENERATION VALIDATION
  // ==============================================

  bool _isCurrent(int generation) {
    return _active &&
        generation == _generation &&
        _driverId != null &&
        _authenticationToken != null;
  }

  // ==============================================
  // AUTHENTICATION TOKEN VALIDATION
  // ==============================================

  Future<bool> _hasCurrentAuthentication(int generation) async {
    if (!_isCurrent(generation)) {
      return false;
    }

    final expectedToken = _authenticationToken;

    final currentToken = await _api.getToken();

    if (!_isCurrent(generation)) {
      return false;
    }

    if (expectedToken == null ||
        currentToken == null ||
        expectedToken != currentToken) {
      _retryTimer?.cancel();
      _retryTimer = null;

      _refreshTimer?.cancel();
      _refreshTimer = null;

      _syncRequested = false;

      _state = PushRegistrationState.failed;

      _error = 'Authentication session has changed.';

      try {
        await _notifications.endSession();
      } catch (_) {
        // Notification processing remains disabled.
      }

      if (_isCurrent(generation)) {
        notifyListeners();
      }

      return false;
    }

    return true;
  }

  Future<bool> _authenticationMatches(String? expectedToken) async {
    if (expectedToken == null || expectedToken.isEmpty) {
      return false;
    }

    try {
      final currentToken = await _api.getToken();

      return currentToken != null && currentToken == expectedToken;
    } catch (_) {
      return false;
    }
  }

  // ==============================================
  // FIREBASE TOKEN EVENTS
  // ==============================================

  void _listenForTokenChanges(int generation) {
    if (_tokenSubscription != null) {
      return;
    }

    _tokenSubscription = _notifications.onTokenRefresh.listen(
      (token) {
        if (!_isCurrent(generation)) {
          return;
        }

        if (token.trim().isEmpty) {
          return;
        }

        _pendingToken = token;

        unawaited(_requestSync(generation));
      },

      onError: (Object error) {
        if (!_isCurrent(generation)) {
          return;
        }

        _scheduleRetry(generation);
      },
    );
  }

  // ==============================================
  // SERIALIZED SYNCHRONIZATION
  // ==============================================

  Future<void> _requestSync(int generation) {
    if (!_isCurrent(generation)) {
      return Future<void>.value();
    }

    final existing = _syncOperation;

    if (existing != null) {
      _syncRequested = true;

      return existing;
    }

    final completer = Completer<void>();

    _syncOperation = completer.future;

    unawaited(_runSync(generation, completer));

    return completer.future;
  }

  Future<void> _runSync(int generation, Completer<void> completer) async {
    try {
      await _synchronize(generation);
    } catch (error) {
      if (_isCurrent(generation)) {
        _handleError(error, generation);
      }
    } finally {
      _syncOperation = null;

      final requested = _syncRequested;

      _syncRequested = false;

      if (!completer.isCompleted) {
        completer.complete();
      }

      if (requested &&
          _isCurrent(generation) &&
          _state != PushRegistrationState.retrying &&
          _state != PushRegistrationState.failed &&
          _state != PushRegistrationState.permissionDenied) {
        unawaited(_requestSync(generation));
      }
    }
  }

  // ==============================================
  // SYNCHRONIZE FIREBASE WITH WORDPRESS
  // ==============================================

  Future<void> _synchronize(int generation) async {
    if (!await _hasCurrentAuthentication(generation)) {
      return;
    }

    _retryTimer?.cancel();
    _retryTimer = null;

    await _notifications.initialize();

    if (!_isCurrent(generation)) {
      return;
    }

    bool permitted = await _notifications.hasPermission();

    if (!_isCurrent(generation)) {
      return;
    }

    if (!permitted && _state == PushRegistrationState.requestingPermission) {
      permitted = await _notifications.requestPermission();
    }

    if (!_isCurrent(generation)) {
      return;
    }

    if (!permitted) {
      await _disableNotifications(generation);

      return;
    }

    if (!await _hasCurrentAuthentication(generation)) {
      return;
    }

    final currentDriverId = _driverId;

    if (currentDriverId == null) {
      return;
    }

    _listenForTokenChanges(generation);

    // Bind notification processing to the
    // authenticated driver account.

    if (!_notifications.sessionActive ||
        !_notifications.isDriverSession ||
        _notifications.authenticatedUserId != currentDriverId) {
      if (_notifications.sessionActive) {
        await _notifications.endSession();
      }

      if (!_isCurrent(generation)) {
        return;
      }

      await _notifications.startSession(
        isDriver: true,
        userId: currentDriverId,
      );
    }

    if (!_isCurrent(generation)) {
      return;
    }

    if (!_notifications.sessionActive ||
        !_notifications.isDriverSession ||
        _notifications.authenticatedUserId != currentDriverId) {
      _scheduleRetry(generation);

      return;
    }

    // Explicitly maintain recipient binding.

    _notifications.bindAuthenticatedUser(userId: currentDriverId);

    final token = _pendingToken ?? await _notifications.getDeviceToken();

    if (!_isCurrent(generation)) {
      return;
    }

    if (token == null || token.trim().isEmpty) {
      _scheduleRetry(generation);

      return;
    }

    if (!await _hasCurrentAuthentication(generation)) {
      return;
    }

    final previousToken = _registeredToken;

    final lastRegistered = _lastRegisteredAt;

    final registrationAge = lastRegistered == null
        ? null
        : DateTime.now().difference(lastRegistered);

    final recentlyRegistered =
        registrationAge != null &&
        !registrationAge.isNegative &&
        registrationAge < refreshInterval;

    // Avoid unnecessary duplicate registrations.

    if (previousToken == token && recentlyRegistered) {
      _state = PushRegistrationState.registered;

      _error = null;

      _retryAttempt = 0;

      if (_pendingToken == token) {
        _pendingToken = null;
      }

      _startRefreshTimer(generation);

      notifyListeners();

      return;
    }

    _state = PushRegistrationState.registering;

    _error = null;

    notifyListeners();

    // Track every attempted registration.
    // A timeout does not prove that WordPress
    // failed to process the request.

    _attemptedTokens.add(token);

    await _service.registerToken(
      token: token,
      expectedAccessToken: _authenticationToken!,
    );

    if (!await _hasCurrentAuthentication(generation)) {
      return;
    }

    _registeredToken = token;

    _lastRegisteredAt = DateTime.now();

    if (_pendingToken == token) {
      _pendingToken = null;
    }

    // Remove old Firebase device registrations.

    for (final oldToken in _attemptedTokens.toList()) {
      if (!_isCurrent(generation)) {
        return;
      }

      if (oldToken == token) {
        continue;
      }

      if (!await _hasCurrentAuthentication(generation)) {
        return;
      }

      try {
        await _service.unregisterToken(
          token: oldToken,
          expectedAccessToken: _authenticationToken!,
        );

        _attemptedTokens.remove(oldToken);
      } catch (_) {
        debugPrint('VEYGO: Old push registration cleanup pending.');
      }
    }

    if (!_isCurrent(generation)) {
      return;
    }

    _retryAttempt = 0;

    _error = null;

    _state = PushRegistrationState.registered;

    _startRefreshTimer(generation);

    notifyListeners();

    debugPrint('VEYGO: Secure driver notifications synchronized.');
  }

  // ==============================================
  // HANDLE DISABLED NOTIFICATION PERMISSION
  // ==============================================

  Future<void> _disableNotifications(int generation) async {
    if (!_isCurrent(generation)) {
      return;
    }

    _retryTimer?.cancel();
    _retryTimer = null;

    _refreshTimer?.cancel();
    _refreshTimer = null;

    final subscription = _tokenSubscription;

    _tokenSubscription = null;

    try {
      await subscription?.cancel();
    } catch (_) {
      // Generation checks protect old callbacks.
    }

    try {
      await _notifications.endSession();
    } catch (_) {
      debugPrint('VEYGO: Notification cleanup incomplete.');
    }

    if (!_isCurrent(generation)) {
      return;
    }

    final tokens = <String>{
      ..._attemptedTokens,

      ?_registeredToken,

      ?_pendingToken,
    };

    for (final token in tokens) {
      if (!await _hasCurrentAuthentication(generation)) {
        return;
      }

      try {
        await _service.unregisterToken(
          token: token,
          expectedAccessToken: _authenticationToken!,
        );

        _attemptedTokens.remove(token);
      } catch (_) {
        // Retain the token for later cleanup.
      }
    }

    if (!_isCurrent(generation)) {
      return;
    }

    _registeredToken = null;
    _pendingToken = null;
    _lastRegisteredAt = null;

    _retryAttempt = 0;

    _error = null;

    _state = PushRegistrationState.permissionDenied;

    notifyListeners();
  }

  // ==============================================
  // ERROR HANDLING
  // ==============================================

  void _handleError(Object error, int generation) {
    if (!_isCurrent(generation)) {
      return;
    }

    if (error is PushTokenException) {
      _error = error.message;

      if (error.isSessionChanged ||
          error.isUnauthorized ||
          error.isForbidden ||
          !error.retryable) {
        _retryTimer?.cancel();
        _retryTimer = null;

        _refreshTimer?.cancel();
        _refreshTimer = null;

        _state = PushRegistrationState.failed;

        if (error.isSessionChanged ||
            error.isUnauthorized ||
            error.isForbidden) {
          unawaited(_stopNotificationProcessing());
        }

        notifyListeners();

        return;
      }
    } else {
      _error = 'Unable to connect notification services.';
    }

    _scheduleRetry(generation);
  }

  Future<void> _stopNotificationProcessing() async {
    try {
      await _notifications.endSession();
    } catch (_) {
      debugPrint('VEYGO: Notification session cleanup incomplete.');
    }
  }

  // ==============================================
  // AUTOMATIC RETRY
  // ==============================================

  void _scheduleRetry(int generation) {
    if (!_isCurrent(generation)) {
      return;
    }

    _retryTimer?.cancel();

    const retryDelays = [5, 10, 20, 40, 60, 120, 300];

    final index = _retryAttempt < retryDelays.length
        ? _retryAttempt
        : retryDelays.length - 1;

    final seconds = retryDelays[index];

    if (_retryAttempt < retryDelays.length) {
      _retryAttempt++;
    }

    _state = PushRegistrationState.retrying;

    notifyListeners();

    _retryTimer = Timer(Duration(seconds: seconds), () {
      if (_isCurrent(generation)) {
        unawaited(_requestSync(generation));
      }
    });
  }

  // ==============================================
  // PERIODIC REGISTRATION REFRESH
  // ==============================================

  void _startRefreshTimer(int generation) {
    _refreshTimer?.cancel();

    final lastRegistered = _lastRegisteredAt;

    Duration delay = refreshInterval;

    if (lastRegistered != null) {
      final elapsed = DateTime.now().difference(lastRegistered);

      if (!elapsed.isNegative) {
        delay = refreshInterval - elapsed;
      }
    }

    if (delay <= Duration.zero) {
      delay = const Duration(seconds: 1);
    }

    _refreshTimer = Timer(delay, () {
      if (_isCurrent(generation)) {
        _lastRegisteredAt = null;

        unawaited(_requestSync(generation));
      }
    });
  }

  // ==============================================
  // MANUAL REFRESH
  // ==============================================

  Future<void> refresh() async {
    if (!_active || _stopOperation != null) {
      return;
    }

    await _requestSync(_generation);
  }

  // ==============================================
  // REQUEST PERMISSION AGAIN
  // ==============================================

  Future<void> retryPermission() async {
    if (!_active || _stopOperation != null) {
      return;
    }

    _state = PushRegistrationState.requestingPermission;

    _error = null;

    _retryAttempt = 0;

    notifyListeners();

    await _requestSync(_generation);
  }

  // ==============================================
  // END AUTHENTICATED DRIVER SESSION
  //
  // Must be called before clearing or replacing
  // the WordPress authentication token.
  // ==============================================

  Future<void> endSession() {
    final existing = _stopOperation;

    if (existing != null) {
      return existing;
    }

    final completer = Completer<void>();

    _stopOperation = completer.future;

    unawaited(_performEndSession(completer));

    return completer.future;
  }

  Future<void> _performEndSession(Completer<void> completer) async {
    final hadSession = _active;

    final expectedAuthenticationToken = _authenticationToken;

    // Immediately invalidate pending callbacks.

    _active = false;

    _generation++;

    _syncRequested = false;

    _retryTimer?.cancel();
    _retryTimer = null;

    _refreshTimer?.cancel();
    _refreshTimer = null;

    try {
      final subscription = _tokenSubscription;

      _tokenSubscription = null;

      try {
        await subscription?.cancel();
      } catch (_) {
        debugPrint('VEYGO: Token subscription cleanup incomplete.');
      }

      // Disable incoming notification processing.

      await _stopNotificationProcessing();

      // Wait for any registration request that
      // started before logout.

      final pendingOperation = _syncOperation;

      if (pendingOperation != null) {
        try {
          await pendingOperation;
        } catch (_) {
          // Continue cleanup.
        }
      }

      final tokens = <String>{
        ..._attemptedTokens,

        ?_registeredToken,

        ?_pendingToken,

        if (hadSession && _notifications.deviceToken != null)
          _notifications.deviceToken!,
      };

      // Never unregister an old device token
      // using another account's authentication.

      for (final token in tokens) {
        final matches = await _authenticationMatches(
          expectedAuthenticationToken,
        );

        if (!matches) {
          break;
        }

        try {
          await _service.unregisterToken(
            token: token,
            expectedAccessToken: expectedAuthenticationToken!,
          );
        } catch (_) {
          debugPrint('VEYGO: Server push cleanup incomplete.');
        }
      }

      // Invalidate the Firebase registration
      // as an additional logout safeguard.

      if (hadSession) {
        final matches = await _authenticationMatches(
          expectedAuthenticationToken,
        );

        if (matches) {
          try {
            await _notifications.deleteDeviceToken();
          } catch (_) {
            debugPrint('VEYGO: Firebase token invalidation failed.');
          }
        }
      }

      // Defensive final cleanup.

      await _stopNotificationProcessing();
    } finally {
      _driverId = null;

      _authenticationToken = null;

      _registeredToken = null;
      _pendingToken = null;

      _attemptedTokens.clear();

      _lastRegisteredAt = null;

      _retryAttempt = 0;

      _error = null;

      _state = PushRegistrationState.idle;

      _stopOperation = null;

      notifyListeners();

      if (!completer.isCompleted) {
        completer.complete();
      }
    }
  }
}
