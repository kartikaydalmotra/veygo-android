import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/network/api_client.dart';
import '../models/nearby_driver_model.dart';
import 'nearby_driver_service.dart';

// ==============================================
// NEARBY DRIVERS STATE
// ==============================================

enum NearbyDriversState {
  idle,
  loading,
  ready,
  empty,
  reconnecting,
  authenticationRequired,
  failed,
  paused,
}

// ==============================================
// PASSENGER NEARBY DRIVERS CONTROLLER
// ==============================================

class NearbyDriversController extends ChangeNotifier {
  NearbyDriversController({ApiClient? apiClient, NearbyDriverService? service})
    : _api = apiClient ?? ApiClient.instance,
      _service =
          service ??
          NearbyDriverService(apiClient: apiClient ?? ApiClient.instance);

  final ApiClient _api;
  final NearbyDriverService _service;

  // ==============================================
  // CONFIGURATION
  // ==============================================

  static const Duration defaultRefreshInterval = Duration(seconds: 15);

  static const Duration retryInterval = Duration(seconds: 15);

  static const Duration verificationInterval = Duration(seconds: 1);

  // ==============================================
  // INTERNAL STATE
  // ==============================================

  NearbyDriversState _state = NearbyDriversState.idle;

  String _message = 'Nearby vehicles are unavailable.';

  NearbyDriversSnapshot? _snapshot;

  NearbyVehicleType? _selectedVehicle;

  bool _running = false;
  bool _disposed = false;

  int _generation = 0;

  int? _authenticationGeneration;

  String? _accessToken;

  Timer? _refreshTimer;
  Timer? _verificationTimer;

  Future<void>? _refreshOperation;

  // ==============================================
  // PUBLIC GETTERS
  // ==============================================

  NearbyDriversState get state => _state;

  String get message => _message;

  bool get isRunning => _running;

  bool get isRefreshing => _refreshOperation != null;

  bool get isLoading => _state == NearbyDriversState.loading;

  bool get hasError =>
      _state == NearbyDriversState.failed ||
      _state == NearbyDriversState.reconnecting ||
      _state == NearbyDriversState.authenticationRequired;

  NearbyVehicleType? get selectedVehicle => _selectedVehicle;

  bool get _hasCurrentAuthentication {
    final generation = _authenticationGeneration;

    return generation != null && _api.isAuthenticationCurrent(generation);
  }

  NearbyDriversSnapshot? get snapshot {
    final current = _snapshot;

    if (!_running ||
        !_hasCurrentAuthentication ||
        current == null ||
        current.isStale) {
      return null;
    }

    return current;
  }

  List<NearbyDriverModel> get allDrivers =>
      snapshot?.drivers ?? const <NearbyDriverModel>[];

  List<NearbyDriverModel> get visibleDrivers {
    final current = snapshot;

    if (current == null) {
      return const <NearbyDriverModel>[];
    }

    final vehicle = _selectedVehicle;

    if (vehicle == null) {
      return current.drivers;
    }

    return current.driversFor(vehicle);
  }

  int get totalCount => allDrivers.length;

  int get visibleCount => visibleDrivers.length;

  int get bikeCount => snapshot?.bikeCount ?? 0;

  int get autoCount => snapshot?.autoCount ?? 0;

  int get carCount => snapshot?.carCount ?? 0;

  bool get hasDrivers => allDrivers.isNotEmpty;

  bool get hasVisibleDrivers => visibleDrivers.isNotEmpty;

  bool get hasFreshSnapshot => snapshot != null;

  DateTime? get lastUpdatedAt => snapshot?.receivedAt;

  bool get approximateLocations => true;

  // ==============================================
  // SAFE NOTIFICATIONS
  // ==============================================

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _setState(NearbyDriversState state, String message) {
    if (_disposed) {
      return;
    }

    _state = state;
    _message = message;

    _notify();
  }

  void _debug(String message) {
    if (kDebugMode) {
      debugPrint('VEYGO NEARBY VEHICLES: $message');
    }
  }

  // ==============================================
  // GENERATION VALIDATION
  // ==============================================

  bool _isCurrent(int generation) {
    return !_disposed && _running && generation == _generation;
  }

  // ==============================================
  // START VEHICLE DISCOVERY
  // ==============================================

  Future<void> start() async {
    if (_disposed) {
      return;
    }

    if (_running && _hasCurrentAuthentication) {
      return;
    }

    _invalidate();

    final generation = _generation;

    final authGeneration = _api.authenticationGeneration;

    _authenticationGeneration = authGeneration;
    _running = true;

    _setState(NearbyDriversState.loading, 'Finding nearby vehicles...');

    try {
      final token = await _api.getToken();

      if (!_isCurrent(generation)) {
        return;
      }

      if (!_api.isAuthenticationCurrent(authGeneration)) {
        _authenticationLost();
        return;
      }

      if (token == null || token.isEmpty) {
        _authenticationLost();
        return;
      }

      _accessToken = token;

      _startVerificationTimer();

      await refreshNow();
    } catch (_) {
      if (!_isCurrent(generation)) {
        return;
      }

      _invalidate();

      _setState(
        NearbyDriversState.failed,
        'Unable to initialize nearby vehicles.',
      );
    }
  }

  // ==============================================
  // PERIODIC SAFETY VERIFICATION
  // ==============================================

  void _startVerificationTimer() {
    _verificationTimer?.cancel();

    _verificationTimer = Timer.periodic(verificationInterval, (_) {
      if (_disposed || !_running) {
        return;
      }

      if (!_hasCurrentAuthentication) {
        _authenticationLost();
        return;
      }

      final current = _snapshot;

      if (current != null && current.isStale) {
        _snapshot = null;

        _setState(
          NearbyDriversState.reconnecting,
          'Refreshing vehicle locations...',
        );
      }
    });
  }

  // ==============================================
  // SCHEDULE AUTOMATIC REFRESH
  // ==============================================

  void _scheduleRefresh(Duration delay) {
    _refreshTimer?.cancel();
    _refreshTimer = null;

    if (_disposed || !_running) {
      return;
    }

    final generation = _generation;

    _refreshTimer = Timer(delay, () {
      _refreshTimer = null;

      if (!_isCurrent(generation)) {
        return;
      }

      unawaited(refreshNow());
    });
  }

  // ==============================================
  // MANUAL OR AUTOMATIC REFRESH
  // ==============================================

  Future<void> refreshNow() {
    if (_disposed || !_running) {
      return Future<void>.value();
    }

    final existing = _refreshOperation;

    if (existing != null) {
      return existing;
    }

    if (!_hasCurrentAuthentication) {
      _authenticationLost();
      return Future<void>.value();
    }

    if (_accessToken == null) {
      return Future<void>.value();
    }

    _refreshTimer?.cancel();
    _refreshTimer = null;

    final generation = _generation;

    final operation = Future<void>.microtask(() => _performRefresh(generation));

    _refreshOperation = operation;

    _notify();

    return operation.whenComplete(() {
      if (identical(_refreshOperation, operation)) {
        _refreshOperation = null;
      }

      if (!_isCurrent(generation)) {
        return;
      }

      if (!_hasCurrentAuthentication) {
        _authenticationLost();
        return;
      }

      final delay = _state == NearbyDriversState.reconnecting
          ? retryInterval
          : _snapshot?.refreshInterval ?? defaultRefreshInterval;

      _scheduleRefresh(delay);

      _notify();
    });
  }

  // ==============================================
  // FETCH NEARBY VEHICLES
  // ==============================================

  Future<void> _performRefresh(int generation) async {
    if (!_isCurrent(generation)) {
      return;
    }

    try {
      if (!_hasCurrentAuthentication) {
        _authenticationLost();
        return;
      }

      final expectedToken = _accessToken;

      final currentToken = await _api.getToken();

      if (!_isCurrent(generation)) {
        return;
      }

      if (!_hasCurrentAuthentication ||
          expectedToken == null ||
          currentToken != expectedToken) {
        _authenticationLost();
        return;
      }

      if (_snapshot == null && _state != NearbyDriversState.reconnecting) {
        _setState(NearbyDriversState.loading, 'Finding nearby vehicles...');
      }

      if (!_isCurrent(generation)) {
        return;
      }

      final requestTimer = Stopwatch()..start();

      final result = await _service.getNearbyDrivers(
        expectedAccessToken: expectedToken,
      );

      requestTimer.stop();

      if (!_isCurrent(generation)) {
        return;
      }

      if (!_hasCurrentAuthentication) {
        _authenticationLost();
        return;
      }

      // Never display exact unassigned driver locations.

      if (!result.approximateLocations) {
        _snapshot = null;

        _setState(
          NearbyDriversState.reconnecting,
          'Vehicle location privacy could not be verified.',
        );

        return;
      }

      // Reject excessively delayed responses.

      if (requestTimer.elapsed >= const Duration(seconds: 30)) {
        _snapshot = null;

        _setState(
          NearbyDriversState.reconnecting,
          'Vehicle information has expired. Retrying...',
        );

        return;
      }

      // Conservatively account for network request time
      // when determining local snapshot freshness.

      _snapshot = NearbyDriversSnapshot(
        drivers: result.drivers,
        serverTime: result.serverTime,
        refreshAfterSeconds: result.refreshAfterSeconds,
        approximateLocations: true,
        receivedAt: result.receivedAt.subtract(requestTimer.elapsed),
      );

      if (!hasFreshSnapshot) {
        _snapshot = null;

        _setState(
          NearbyDriversState.reconnecting,
          'Refreshing vehicle locations...',
        );

        return;
      }

      if (result.drivers.isEmpty) {
        _setState(
          NearbyDriversState.empty,
          'No available vehicles nearby right now.',
        );
      } else {
        _setState(
          NearbyDriversState.ready,
          'Nearby vehicle locations updated.',
        );
      }

      _debug('Snapshot updated: ${result.total} vehicles.');
    } on NearbyDriverException catch (error) {
      if (!_isCurrent(generation)) {
        return;
      }

      _snapshot = null;

      if (error.isAuthenticationLost || !_hasCurrentAuthentication) {
        _authenticationLost();
        return;
      }

      if (error.retryable) {
        _setState(NearbyDriversState.reconnecting, error.message);

        return;
      }

      _invalidate();

      _setState(NearbyDriversState.failed, error.message);
    } catch (_) {
      if (!_isCurrent(generation)) {
        return;
      }

      _snapshot = null;

      if (!_hasCurrentAuthentication) {
        _authenticationLost();
        return;
      }

      _setState(
        NearbyDriversState.reconnecting,
        'Unable to refresh nearby vehicles. Retrying...',
      );
    }
  }

  // ==============================================
  // VEHICLE TYPE FILTERING
  // ==============================================

  void selectVehicle(NearbyVehicleType? vehicle) {
    if (_disposed || _selectedVehicle == vehicle) {
      return;
    }

    _selectedVehicle = vehicle;

    _notify();
  }

  void showAllVehicles() {
    selectVehicle(null);
  }

  void showBikes() {
    selectVehicle(NearbyVehicleType.bike);
  }

  void showAutos() {
    selectVehicle(NearbyVehicleType.auto);
  }

  void showCars() {
    selectVehicle(NearbyVehicleType.car);
  }

  // ==============================================
  // RETRY FAILED DISCOVERY
  // ==============================================

  Future<void> retry() async {
    if (_disposed) {
      return;
    }

    if (_running && _hasCurrentAuthentication) {
      await refreshNow();
      return;
    }

    await start();
  }

  // ==============================================
  // AUTHENTICATION LOST
  // ==============================================

  void _authenticationLost() {
    _invalidate();

    _setState(
      NearbyDriversState.authenticationRequired,
      'Please log in to view nearby vehicles.',
    );

    _debug('Authentication is no longer valid.');
  }

  // ==============================================
  // INVALIDATE CURRENT DISCOVERY
  // ==============================================

  void _invalidate() {
    _running = false;

    _generation++;

    _refreshTimer?.cancel();
    _refreshTimer = null;

    _verificationTimer?.cancel();
    _verificationTimer = null;

    _snapshot = null;

    _accessToken = null;

    _authenticationGeneration = null;

    _refreshOperation = null;
  }

  // ==============================================
  // PAUSE DISCOVERY
  // ==============================================

  void pause() {
    if (_disposed) {
      return;
    }

    _invalidate();

    _setState(NearbyDriversState.paused, 'Nearby vehicle discovery paused.');
  }

  // ==============================================
  // RESUME DISCOVERY
  // ==============================================

  Future<void> resume() {
    return start();
  }

  // ==============================================
  // STOP DISCOVERY
  // ==============================================

  void stop() {
    if (_disposed) {
      return;
    }

    _invalidate();

    _selectedVehicle = null;

    _setState(NearbyDriversState.idle, 'Nearby vehicle discovery stopped.');
  }

  // ==============================================
  // DISPOSE
  // ==============================================

  @override
  void dispose() {
    if (_disposed) {
      return;
    }

    _disposed = true;

    _invalidate();

    super.dispose();
  }
}
