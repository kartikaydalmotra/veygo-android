import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../core/network/api_client.dart';
import '../models/nearby_driver_model.dart';
import 'nearby_driver_service.dart';

// ==============================================
// DRIVER DISCOVERY STATE
// ==============================================

enum DriverDiscoveryState {
  idle,
  starting,
  locating,
  reporting,
  active,
  waitingForGps,
  outsideCampus,
  permissionDenied,
  reconnecting,
  stopping,
  failed,
}

// ==============================================
// DRIVER DISCOVERY CONTROLLER
// ==============================================

class DriverDiscoveryController extends ChangeNotifier {
  DriverDiscoveryController._();

  static final DriverDiscoveryController instance =
      DriverDiscoveryController._();

  final ApiClient _api = ApiClient.instance;

  final NearbyDriverService _service = NearbyDriverService();

  // ==============================================
  // CONFIGURATION
  // ==============================================

  static const Duration updateInterval = Duration(seconds: 15);

  static const Duration locationTimeout = Duration(seconds: 12);

  static const Duration maximumPositionAge = Duration(seconds: 20);

  static const Duration retryInterval = Duration(seconds: 15);

  static final RegExp _sessionPattern = RegExp(r'^[a-f0-9]{64}$');

  // ==============================================
  // INTERNAL STATE
  // ==============================================

  DriverDiscoveryState _state = DriverDiscoveryState.idle;

  String _message = 'Driver discovery is inactive.';

  bool _running = false;

  int _generation = 0;

  int? _authenticationGeneration;

  String? _sessionId;

  String? _accessToken;

  Timer? _timer;

  Future<void>? _updateOperation;

  Future<void> _lifecycleQueue = Future<void>.value();

  DateTime? _lastSuccessfulUpload;

  int _consecutiveFailures = 0;

  // ==============================================
  // PUBLIC GETTERS
  // ==============================================

  DriverDiscoveryState get state => _state;

  String get message => _message;

  bool get isRunning => _running;

  bool get isReporting => _state == DriverDiscoveryState.reporting;

  bool get isUpdating => _updateOperation != null;

  String? get sessionId => _sessionId;

  DateTime? get lastSuccessfulUpload => _lastSuccessfulUpload;

  int get consecutiveFailures => _consecutiveFailures;

  bool get hasFreshLocation {
    final lastUpload = _lastSuccessfulUpload;

    if (!_running || lastUpload == null) {
      return false;
    }

    final age = DateTime.now().difference(lastUpload);

    return !age.isNegative && age < const Duration(seconds: 30);
  }

  bool get isVisibleToPassengers =>
      hasFreshLocation && _state == DriverDiscoveryState.active;

  // ==============================================
  // STATE MANAGEMENT
  // ==============================================

  void _setState(DriverDiscoveryState state, String message) {
    _state = state;
    _message = message;

    notifyListeners();
  }

  void _debug(String message) {
    if (kDebugMode) {
      debugPrint('VEYGO DISCOVERY: $message');
    }
  }

  // ==============================================
  // SERIALIZED LIFECYCLE OPERATIONS
  // ==============================================

  Future<void> _serialize(Future<void> Function() operation) {
    final result = _lifecycleQueue.then<void>((_) => operation());

    _lifecycleQueue = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );

    return result;
  }

  // ==============================================
  // GENERATION VALIDATION
  // ==============================================

  bool _isCurrent(int generation) {
    return _running && generation == _generation;
  }

  bool _hasCurrentAuthentication() {
    final authGeneration = _authenticationGeneration;

    return authGeneration != null &&
        _api.isAuthenticationCurrent(authGeneration);
  }

  Future<bool> _verifyAuthentication(int generation) async {
    if (!_isCurrent(generation) || !_hasCurrentAuthentication()) {
      return false;
    }

    final expectedToken = _accessToken;

    if (expectedToken == null || expectedToken.isEmpty) {
      return false;
    }

    final currentToken = await _api.getToken();

    return _isCurrent(generation) &&
        _hasCurrentAuthentication() &&
        currentToken == expectedToken;
  }

  // ==============================================
  // START DISCOVERY
  // ==============================================

  Future<void> start({
    required String sessionId,
    required String expectedAccessToken,
  }) {
    final requestedAuthGeneration = _api.authenticationGeneration;

    return _serialize(() async {
      if (sessionId.length != 64 || !_sessionPattern.hasMatch(sessionId)) {
        throw ArgumentError('Invalid driver availability session.');
      }

      if (expectedAccessToken.isEmpty) {
        throw ArgumentError('Authentication token is required.');
      }

      if (!_api.isAuthenticationCurrent(requestedAuthGeneration)) {
        return;
      }

      final currentToken = await _api.getToken();

      if (!_api.isAuthenticationCurrent(requestedAuthGeneration) ||
          currentToken != expectedAccessToken) {
        return;
      }

      // Avoid restarting the same session.

      if (_running &&
          _sessionId == sessionId &&
          _accessToken == expectedAccessToken &&
          _authenticationGeneration == requestedAuthGeneration) {
        return;
      }

      // Finish any previous discovery session.

      await _stopInternal(clearLocation: true);

      final verifiedToken = await _api.getToken();

      if (!_api.isAuthenticationCurrent(requestedAuthGeneration) ||
          verifiedToken != expectedAccessToken) {
        return;
      }

      _generation++;

      _sessionId = sessionId;

      _accessToken = expectedAccessToken;

      _authenticationGeneration = requestedAuthGeneration;

      _running = true;

      _consecutiveFailures = 0;

      _lastSuccessfulUpload = null;

      _setState(
        DriverDiscoveryState.starting,
        'Starting nearby vehicle discovery.',
      );

      _debug('Discovery started.');

      _scheduleUpdate(Duration.zero);
    });
  }

  // ==============================================
  // SCHEDULE NEXT GPS UPDATE
  // ==============================================

  void _scheduleUpdate(Duration delay) {
    _timer?.cancel();

    _timer = null;

    if (!_running) {
      return;
    }

    final generation = _generation;

    _timer = Timer(delay, () {
      _timer = null;

      if (!_isCurrent(generation)) {
        return;
      }

      unawaited(refreshNow());
    });
  }

  // ==============================================
  // MANUAL REFRESH
  // ==============================================

  Future<void> refreshNow() {
    if (!_running) {
      return Future<void>.value();
    }

    final existing = _updateOperation;

    if (existing != null) {
      return existing;
    }

    _timer?.cancel();

    _timer = null;

    final generation = _generation;

    final operation = Future<void>.microtask(() => _performUpdate(generation));

    _updateOperation = operation;

    return operation.whenComplete(() {
      if (identical(_updateOperation, operation)) {
        _updateOperation = null;
      }

      if (_isCurrent(generation)) {
        final delay = _state == DriverDiscoveryState.reconnecting
            ? retryInterval
            : updateInterval;

        _scheduleUpdate(delay);
      }
    });
  }

  // ==============================================
  // CHECK GPS PERMISSIONS
  // ==============================================

  Future<bool> _checkLocationAccess(int generation) async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();

    if (!_isCurrent(generation)) {
      return false;
    }

    if (!serviceEnabled) {
      await _hideLocation(
        generation,
        DriverDiscoveryState.waitingForGps,
        'Please enable GPS location services.',
      );

      return false;
    }

    final permission = await Geolocator.checkPermission();

    if (!_isCurrent(generation)) {
      return false;
    }

    final allowed =
        permission == LocationPermission.always ||
        permission == LocationPermission.whileInUse;

    if (!allowed) {
      await _hideLocation(
        generation,
        DriverDiscoveryState.permissionDenied,
        'Location permission is required.',
      );

      return false;
    }

    return true;
  }

  // ==============================================
  // REMOVE UNUSABLE DISCOVERY LOCATION
  // ==============================================

  Future<void> _hideLocation(
    int generation,
    DriverDiscoveryState state,
    String message,
  ) async {
    if (!_isCurrent(generation)) {
      return;
    }

    _lastSuccessfulUpload = null;

    _setState(state, message);

    if (!await _verifyAuthentication(generation)) {
      return;
    }

    final sessionId = _sessionId;
    final token = _accessToken;

    if (sessionId == null || token == null) {
      return;
    }

    try {
      await _service.clearLocation(
        sessionId: sessionId,
        expectedAccessToken: token,
      );
    } on NearbyDriverException catch (error) {
      if (!_isCurrent(generation)) {
        return;
      }

      if (error.isAuthenticationLost) {
        _terminate(
          DriverDiscoveryState.failed,
          'Driver authentication is no longer valid.',
        );

        return;
      }

      _debug('Location removal not confirmed.');
    }
  }

  // ==============================================
  // GET AND UPLOAD CURRENT GPS LOCATION
  // ==============================================

  Future<void> _performUpdate(int generation) async {
    try {
      if (!await _verifyAuthentication(generation)) {
        if (_isCurrent(generation)) {
          _terminate(
            DriverDiscoveryState.failed,
            'Authentication session has changed.',
          );
        }

        return;
      }

      final sessionId = _sessionId;
      final token = _accessToken;

      if (sessionId == null || token == null) {
        _terminate(
          DriverDiscoveryState.failed,
          'Availability session is unavailable.',
        );

        return;
      }

      final allowed = await _checkLocationAccess(generation);

      if (!allowed || !_isCurrent(generation)) {
        return;
      }

      _setState(DriverDiscoveryState.locating, 'Getting current GPS position.');

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: locationTimeout,
        ),
      );

      if (!_isCurrent(generation)) {
        return;
      }

      final positionAge = DateTime.now().difference(position.timestamp);

      if (positionAge < const Duration(seconds: -5) ||
          positionAge > maximumPositionAge) {
        await _hideLocation(
          generation,
          DriverDiscoveryState.waitingForGps,
          'Waiting for a fresh GPS position.',
        );

        return;
      }

      if (position.isMocked) {
        await _hideLocation(
          generation,
          DriverDiscoveryState.waitingForGps,
          'A genuine GPS position is required.',
        );

        return;
      }

      if (!position.accuracy.isFinite ||
          position.accuracy <= 0 ||
          position.accuracy > NearbyDriverService.maxAccuracy) {
        await _hideLocation(
          generation,
          DriverDiscoveryState.waitingForGps,
          'Waiting for a more accurate GPS position.',
        );

        return;
      }

      if (!NearbyDriverModel.isInsideCampus(
        position.latitude,
        position.longitude,
      )) {
        await _hideLocation(
          generation,
          DriverDiscoveryState.outsideCampus,
          'You are outside the Veygo service area.',
        );

        return;
      }

      // Recheck authentication after GPS acquisition.

      if (!await _verifyAuthentication(generation)) {
        if (_isCurrent(generation)) {
          _terminate(
            DriverDiscoveryState.failed,
            'Authentication session has changed.',
          );
        }

        return;
      }

      _setState(
        DriverDiscoveryState.reporting,
        'Updating nearby vehicle location.',
      );

      // A listener may have requested shutdown.

      if (!_isCurrent(generation)) {
        return;
      }

      final uploadStartedAt = DateTime.now();

      await _service.updateLocation(
        sessionId: sessionId,
        latitude: position.latitude,
        longitude: position.longitude,
        accuracy: position.accuracy,
        measuredAt: position.timestamp,
        expectedAccessToken: token,
      );

      if (!await _verifyAuthentication(generation)) {
        if (_isCurrent(generation)) {
          _terminate(
            DriverDiscoveryState.failed,
            'Authentication session has changed.',
          );
        }

        return;
      }

      _lastSuccessfulUpload = uploadStartedAt;

      _consecutiveFailures = 0;

      _setState(
        DriverDiscoveryState.active,
        'Nearby vehicle location updated.',
      );

      _debug('Location updated successfully.');
    } on NearbyDriverException catch (error) {
      if (!_isCurrent(generation)) {
        return;
      }

      await _handleServiceError(generation, error);
    } on TimeoutException {
      if (!_isCurrent(generation)) {
        return;
      }

      await _hideLocation(
        generation,
        DriverDiscoveryState.waitingForGps,
        'Waiting for GPS signal.',
      );
    } catch (_) {
      if (!_isCurrent(generation)) {
        return;
      }

      _consecutiveFailures++;

      await _hideLocation(
        generation,
        DriverDiscoveryState.reconnecting,
        'Unable to update vehicle location. Retrying.',
      );

      _debug('Location update failed.');
    }
  }

  // ==============================================
  // SERVICE ERROR HANDLING
  // ==============================================

  Future<void> _handleServiceError(
    int generation,
    NearbyDriverException error,
  ) async {
    if (!_isCurrent(generation)) {
      return;
    }

    if (error.isMeasurementReplay && !error.isAuthenticationLost) {
      _setState(DriverDiscoveryState.waitingForGps, error.message);

      return;
    }

    _consecutiveFailures++;

    _lastSuccessfulUpload = null;

    if (error.isAuthenticationLost || error.isSessionInvalid) {
      _terminate(DriverDiscoveryState.failed, error.message);

      return;
    }

    if (error.isVehicleMissing) {
      await _hideLocation(
        generation,
        DriverDiscoveryState.failed,
        error.message,
      );

      if (_isCurrent(generation)) {
        _terminate(DriverDiscoveryState.failed, error.message);
      }

      return;
    }

    if (error.isOutsideCampus) {
      await _hideLocation(
        generation,
        DriverDiscoveryState.outsideCampus,
        error.message,
      );

      return;
    }

    if (error.isLowAccuracy || error.isInvalidMeasurementTime) {
      await _hideLocation(
        generation,
        DriverDiscoveryState.waitingForGps,
        error.message,
      );

      return;
    }

    if (error.retryable) {
      _setState(DriverDiscoveryState.reconnecting, error.message);

      return;
    }

    await _hideLocation(generation, DriverDiscoveryState.failed, error.message);

    if (_isCurrent(generation)) {
      _terminate(DriverDiscoveryState.failed, error.message);
    }
  }

  // ==============================================
  // TERMINATE LOCAL DISCOVERY
  // ==============================================

  void _terminate(DriverDiscoveryState state, String message) {
    _running = false;

    _generation++;

    _timer?.cancel();

    _timer = null;

    _lastSuccessfulUpload = null;

    _sessionId = null;

    _accessToken = null;

    _authenticationGeneration = null;

    _setState(state, message);
  }

  // ==============================================
  // STOP DISCOVERY
  // ==============================================

  Future<void> stop({bool clearLocation = true}) {
    // Invalidate pending GPS operations immediately.

    _running = false;

    _generation++;

    _timer?.cancel();

    _timer = null;

    _lastSuccessfulUpload = null;

    return _serialize(() async {
      await _stopInternal(clearLocation: clearLocation);
    });
  }

  // ==============================================
  // INTERNAL STOP AND CLEANUP
  // ==============================================

  Future<void> _stopInternal({required bool clearLocation}) async {
    final oldSessionId = _sessionId;

    final oldToken = _accessToken;

    final oldAuthGeneration = _authenticationGeneration;

    _running = false;

    _generation++;

    _timer?.cancel();

    _timer = null;

    _lastSuccessfulUpload = null;

    _setState(
      DriverDiscoveryState.stopping,
      'Stopping nearby vehicle discovery.',
    );

    // Wait for an in-flight update before clearing.

    final pendingUpdate = _updateOperation;

    if (pendingUpdate != null) {
      try {
        await pendingUpdate;
      } catch (_) {
        _debug('Pending location operation ended.');
      }
    }

    if (clearLocation &&
        oldSessionId != null &&
        oldToken != null &&
        oldAuthGeneration != null &&
        _api.isAuthenticationCurrent(oldAuthGeneration)) {
      try {
        final currentToken = await _api.getToken();

        if (currentToken == oldToken &&
            _api.isAuthenticationCurrent(oldAuthGeneration)) {
          await _service.clearLocation(
            sessionId: oldSessionId,
            expectedAccessToken: oldToken,
          );
        }
      } catch (_) {
        _debug(
          'Location cleanup not confirmed. '
          'Server expiry will remove stale locations.',
        );
      }
    }

    _sessionId = null;

    _accessToken = null;

    _authenticationGeneration = null;

    _updateOperation = null;

    _consecutiveFailures = 0;

    _setState(DriverDiscoveryState.idle, 'Driver discovery is inactive.');

    _debug('Discovery stopped.');
  }

  // ==============================================
  // SHUTDOWN
  // ==============================================

  Future<void> shutdown() {
    return stop(clearLocation: true);
  }
}
