import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/network/api_client.dart';
import '../models/driver_availability_model.dart';
import '../models/ride_model.dart';
import '../models/ride_offer_model.dart';

import 'driver_availability_session_controller.dart';
import 'driver_dispatch_service.dart';
import 'driver_service.dart';

class DriverDispatchController extends ChangeNotifier {
  final ValueNotifier<int> _countdownTick = ValueNotifier<int>(0);

  ValueListenable<int> get countdownListenable => _countdownTick;
  DriverDispatchController._();

  static final DriverDispatchController instance = DriverDispatchController._();

  // SERVICES

  final DriverAvailabilitySessionController _session =
      DriverAvailabilitySessionController.instance;

  final DriverDispatchService _dispatchService = DriverDispatchService();

  final DriverService _driverService = DriverService();

  // CONFIGURATION

  static const Duration pollingInterval = Duration(seconds: 5);

  static const Duration heartbeatInterval = Duration(seconds: 10);

  static const Duration countdownInterval = Duration(seconds: 1);

  // TIMERS

  Timer? _pollTimer;
  Timer? _countdownTimer;

  // STATE

  RideOfferModel? _currentOffer;
  RideModel? _acceptedRide;

  int? _deliveredRideId;
  int? _recoveringRideId;

  String? _observedSessionId;
  String? _dismissedOfferKey;
  String? _error;

  String _message = "You're offline";

  bool _initialized = false;
  bool _initializing = false;
  bool _changingStatus = false;
  bool _polling = false;
  bool _processingOffer = false;
  bool _connectionInterrupted = false;
  bool _suspended = false;
  bool _localBusy = false;
  bool _refreshing = false;
  bool _shuttingDown = false;
  bool _recoveringRide = false;
  bool _awaitingReconciliation = false;

  int _generation = 0;
  String? _authenticationToken;
  int? _authenticationGeneration;

  bool get _ownsAuthentication =>
      _authenticationToken != null &&
      _authenticationGeneration != null &&
      ApiClient.instance.isAuthenticationCurrent(_authenticationGeneration!) &&
      _session.hasCurrentAuthentication;

  void _invalidateDispatchAuthentication() {
    _generation++;
    _cancelTimers();
    _clearOffer();
    _acceptedRide = null;
    _deliveredRideId = null;
    _connectionInterrupted = true;
    _suspended = true;
    _error = 'Your authentication session has changed.';
    _message = 'Sign in again';
  }

  Future<void>? _statusOperation;
  Future<void>? _offerOperation;
  Future<void>? _shutdownOperation;

  // PUBLIC GETTERS

  DriverAvailabilityModel get availability {
    final snapshot = _session.availability;

    return DriverAvailabilityModel.fromJson({
      'driver_id': snapshot.driverId,
      'online': _session.isOnline,
      'busy': isBusy,
      'available_for_rides': canReceiveRides,
      'state': isBusy
          ? 'busy'
          : _session.isOnline
          ? 'online'
          : 'offline',
      'active_ride_id': snapshot.activeRideId,
      'active_ride_ids': snapshot.activeRideIds,
      'last_heartbeat': snapshot.lastHeartbeat,
      'online_since': snapshot.onlineSince,
      'heartbeat_timeout': snapshot.heartbeatTimeout,
      'server_time': snapshot.serverTime,
      'message': _message,
    });
  }

  RideOfferModel? get currentOffer => _currentOffer;

  RideModel? get acceptedRide => _acceptedRide;

  int? get deliveredRideId => _deliveredRideId;

  String? get error => _error ?? _session.error;

  String get message => _message;

  bool get initialized => _initialized;

  bool get initializing => _initializing;

  bool get changingStatus => _changingStatus || _session.isChangingStatus;

  bool get processingOffer => _processingOffer;

  bool get connectionInterrupted =>
      _connectionInterrupted || _session.connectionInterrupted;

  bool get isOnline =>
      _ownsAuthentication &&
      _initialized &&
      !_shuttingDown &&
      _session.isOnline;

  bool get isBusy => _localBusy || _awaitingReconciliation || _session.isBusy;

  bool get hasOffer =>
      _ownsAuthentication &&
      _currentOffer != null &&
      !_currentOffer!.isExpired &&
      _currentOffer!.belongsToSession(_session.sessionId);

  bool get canReceiveRides =>
      _ownsAuthentication &&
      _initialized &&
      !_initializing &&
      !_shuttingDown &&
      !_suspended &&
      !_refreshing &&
      !changingStatus &&
      !_processingOffer &&
      !connectionInterrupted &&
      !isBusy &&
      _session.canReceiveRides &&
      _session.sessionId != null;

  int get remainingSeconds => hasOffer ? _currentOffer!.remainingSeconds : 0;

  bool get canAcceptOffer =>
      canReceiveRides && hasOffer && remainingSeconds > 0;

  // SECURE SESSION INFORMATION

  String? get sessionId => _session.sessionId;

  bool get hasSecureSession => _session.hasSession;

  bool get isBackgroundOnline => _session.isBackgroundOnline;

  int get backgroundRemainingSeconds => _session.backgroundRemainingSeconds;

  String get availabilityStatusLabel => _session.statusLabel;

  String get availabilityStatusDescription => _session.statusDescription;

  // INITIALIZATION

  Future<void> initialize() async {
    if (_initialized || _initializing || _shuttingDown) {
      return;
    }

    _initializing = true;
    _error = null;

    notifyListeners();

    try {
      // The dashboard must initialize the secure
      // availability controller before dispatch.

      if (!_session.initialized || !_session.hasCurrentAuthentication) {
        throw StateError('Secure driver availability is not initialized.');
      }

      _authenticationToken = _session.expectedAccessToken;
      _authenticationGeneration = ApiClient.instance.authenticationGeneration;
      _generation++;

      _observedSessionId = _session.sessionId;

      _session.removeListener(_handleSessionChanged);

      _session.addListener(_handleSessionChanged);

      _initialized = true;

      _connectionInterrupted = _session.connectionInterrupted;

      _message = _session.statusDescription;

      _synchronizeRideState();

      _startTimers();
    } catch (_) {
      _initialized = false;

      _error = 'Unable to initialize driver availability.';

      _message = 'Availability unavailable';
    } finally {
      _initializing = false;

      notifyListeners();
    }

    if (_initialized && !_suspended) {
      unawaited(_pollForRide());
    }
  }

  // SECURE SESSION CHANGE LISTENER

  void _handleSessionChanged() {
    if (_initialized && !_shuttingDown && !_ownsAuthentication) {
      _invalidateDispatchAuthentication();
      notifyListeners();
      return;
    }
    if (!_ownsAuthentication || !_initialized || _shuttingDown) {
      return;
    }

    final newSessionId = _session.sessionId;

    if (_observedSessionId != newSessionId) {
      _generation++;

      _observedSessionId = newSessionId;

      _dismissedOfferKey = null;

      _clearOffer();
    }

    if (!_session.canReceiveRides ||
        _session.connectionInterrupted ||
        !_session.isForeground) {
      _clearOffer();
    }

    _message = _session.statusDescription;

    _synchronizeRideState();

    notifyListeners();

    if (canReceiveRides && !hasOffer) {
      unawaited(_pollForRide());
    }
  }

  // ACTIVE RIDE STATE

  void _synchronizeRideState({bool authoritative = false}) {
    if (!_ownsAuthentication) return;
    final snapshot = _session.availability;

    final activeRideId = snapshot.activeRideId;

    if (snapshot.isBusy) {
      _localBusy = true;

      _awaitingReconciliation = false;

      _clearOffer();

      if (activeRideId != null && activeRideId > 0) {
        if (_deliveredRideId != activeRideId) {
          _deliveredRideId = null;
        }

        if (_acceptedRide?.id != activeRideId) {
          _acceptedRide = null;
        }

        if (!_suspended &&
            !_processingOffer &&
            !_refreshing &&
            !_session.connectionInterrupted &&
            _deliveredRideId != activeRideId &&
            _acceptedRide == null) {
          unawaited(_recoverActiveRide(activeRideId));
        }
      }

      return;
    }

    // A confirmed server refresh may resolve
    // an uncertain accept or completed ride.

    if (authoritative && !_session.connectionInterrupted && !_processingOffer) {
      _localBusy = false;

      _awaitingReconciliation = false;

      _acceptedRide = null;

      _deliveredRideId = null;
    }
  }

  // TIMERS

  void _startTimers() {
    _cancelTimers();

    if (!_ownsAuthentication || !_initialized || _suspended || _shuttingDown) {
      return;
    }

    _pollTimer = Timer.periodic(pollingInterval, (_) {
      if (!_ownsAuthentication) {
        _invalidateDispatchAuthentication();
        notifyListeners();
        return;
      }
      if (_awaitingReconciliation || _connectionInterrupted) {
        unawaited(refresh());
        return;
      }

      if (_session.isBusy) {
        _synchronizeRideState();
        return;
      }

      unawaited(_pollForRide());
    });

    _countdownTimer = Timer.periodic(
      countdownInterval,
      (_) => _updateCountdown(),
    );
  }

  void _cancelTimers() {
    _pollTimer?.cancel();
    _pollTimer = null;

    _countdownTimer?.cancel();
    _countdownTimer = null;
  }

  // ONLINE AND OFFLINE

  Future<void> goOnline() {
    return setOnline(true);
  }

  Future<void> goOffline() {
    return setOnline(false);
  }

  Future<void> toggleOnline() {
    return setOnline(!_session.hasSession);
  }

  Future<void> setOnline(bool online) {
    if (_statusOperation != null) {
      return _statusOperation!;
    }

    if (!_ownsAuthentication ||
        !_initialized ||
        _shuttingDown ||
        _processingOffer ||
        _refreshing) {
      return Future<void>.value();
    }

    final operation = Future<void>.microtask(() => _setOnlineInternal(online));

    _statusOperation = operation;

    return operation.whenComplete(() {
      if (identical(_statusOperation, operation)) {
        _statusOperation = null;
      }
    });
  }

  Future<void> _setOnlineInternal(bool online) async {
    if (!_ownsAuthentication || _shuttingDown || _processingOffer) {
      return;
    }

    _changingStatus = true;

    _generation++;

    _error = null;

    _clearOffer();

    notifyListeners();

    try {
      if (online) {
        if (_suspended || !_session.isForeground) {
          throw StateError('Open the app before going online.');
        }

        await _session.goOnline();
      } else {
        await _session.goOffline();
      }

      _connectionInterrupted = _session.connectionInterrupted;

      _message = _session.statusDescription;

      _synchronizeRideState(authoritative: !_connectionInterrupted);
    } catch (_) {
      _error = online
          ? 'Unable to go online. Please try again.'
          : 'Unable to confirm offline status.';

      _connectionInterrupted = true;
    } finally {
      _changingStatus = false;

      notifyListeners();
    }

    if (canReceiveRides) {
      unawaited(_pollForRide());
    }
  }

  // CHECK ASYNCHRONOUS REQUEST OWNERSHIP

  bool _isCurrentRequest(int generation, String sessionId) {
    return _ownsAuthentication &&
        _initialized &&
        !_shuttingDown &&
        generation == _generation &&
        sessionId == _session.sessionId;
  }

  // POLL FOR INCOMING RIDE OFFERS

  Future<void> _pollForRide() async {
    if (!canReceiveRides ||
        _polling ||
        hasOffer ||
        _statusOperation != null ||
        _offerOperation != null) {
      return;
    }

    final currentSessionId = _session.sessionId;

    if (currentSessionId == null) {
      return;
    }

    final generation = _generation;

    _polling = true;

    try {
      final result = await _dispatchService.getNextOffer(
        expectedAccessToken: _authenticationToken!,
        sessionId: currentSessionId,
      );

      if (!_isCurrentRequest(generation, currentSessionId) ||
          !canReceiveRides) {
        return;
      }

      if (result.sessionId != currentSessionId) {
        _connectionInterrupted = true;

        _clearOffer();

        return;
      }

      final offer = result.offer;

      if (offer == null) {
        _clearOffer();

        final reason = result.reason;

        if (reason == 'driver_offline' ||
            reason == 'driver_busy' ||
            reason == 'offline' ||
            reason == 'busy') {
          _connectionInterrupted = true;
        }

        return;
      }

      if (!offer.isValidForSession(currentSessionId)) {
        return;
      }

      if (_dismissedOfferKey == offer.offerKey) {
        return;
      }

      final existing = _currentOffer;

      if (existing != null && existing.isSameOffer(offer)) {
        // Never reset an existing offer countdown.
        return;
      }

      _currentOffer = offer;

      _error = null;

      _connectionInterrupted = false;

      _message = 'Incoming ride request';
    } on DriverDispatchException catch (e) {
      if (!_isCurrentRequest(generation, currentSessionId)) {
        return;
      }

      _handleDispatchFailure(e);
    } catch (_) {
      if (_isCurrentRequest(generation, currentSessionId)) {
        _connectionInterrupted = true;

        _error = 'Unable to check incoming rides.';

        _clearOffer();
      }
    } finally {
      _polling = false;

      if (_ownsAuthentication && _initialized && !_shuttingDown) {
        notifyListeners();
      }
    }
  }

  // OFFER COUNTDOWN

  void _updateCountdown() {
    final offer = _currentOffer;

    if (offer == null) {
      return;
    }

    if (!offer.belongsToSession(_session.sessionId) ||
        offer.isExpired ||
        !_session.canReceiveRides) {
      _dismissedOfferKey = offer.offerKey;

      _clearOffer();

      if (!_processingOffer) {
        _message = _session.statusDescription;
      }

      notifyListeners();

      return;
    }

    _countdownTick.value++;
  }

  // ACCEPT RIDE

  Future<void> acceptCurrentOffer() {
    if (_offerOperation != null) {
      return _offerOperation!;
    }

    if (!canAcceptOffer) {
      return Future<void>.value();
    }

    final operation = Future<void>.microtask(_acceptCurrentOfferInternal);

    _offerOperation = operation;

    return operation.whenComplete(() {
      if (identical(_offerOperation, operation)) {
        _offerOperation = null;
      }
    });
  }

  Future<void> _acceptCurrentOfferInternal() async {
    final offer = _currentOffer;

    final currentSessionId = _session.sessionId;

    if (offer == null ||
        currentSessionId == null ||
        !canAcceptOffer ||
        !offer.isValidForSession(currentSessionId)) {
      return;
    }

    _processingOffer = true;

    _generation++;

    final generation = _generation;

    _error = null;

    _message = 'Accepting ride...';

    notifyListeners();

    try {
      final result = await _dispatchService.acceptOffer(
        offer.rideId,
        expectedAccessToken: _authenticationToken!,
        sessionId: currentSessionId,
        offeredAt: offer.offeredAt,
        expiresAt: offer.expiresAt,
      );

      if (!_isCurrentRequest(generation, currentSessionId)) {
        // The server may have accepted the ride.
        // Reconcile before receiving another offer.
        if (_ownsAuthentication && _initialized && !_shuttingDown) {
          _awaitingReconciliation = true;
        }

        return;
      }

      if (result.sessionId != currentSessionId ||
          result.rideId != offer.rideId) {
        _awaitingReconciliation = true;

        _connectionInterrupted = true;

        _clearOffer();

        return;
      }

      _localBusy = true;

      _awaitingReconciliation = false;

      _deliveredRideId = null;

      _dismissedOfferKey = offer.offerKey;

      _clearOffer();

      _message = result.message;

      final ride = result.ride;

      if (ride != null && ride.id == offer.rideId) {
        _acceptedRide = ride;
      } else {
        await _recoverActiveRide(offer.rideId);

        if (_acceptedRide == null) {
          _awaitingReconciliation = true;
        }
      }
    } on DriverDispatchException catch (e) {
      if (!_isCurrentRequest(generation, currentSessionId)) {
        if (_ownsAuthentication && _initialized && !_shuttingDown) {
          _awaitingReconciliation = true;
        }

        return;
      }

      _dismissedOfferKey = offer.offerKey;

      _clearOffer();

      // A failed network response does not prove
      // that the server rejected the acceptance.

      _awaitingReconciliation = true;

      _handleDispatchFailure(e);
    } catch (_) {
      if (_ownsAuthentication && _initialized && !_shuttingDown) {
        _awaitingReconciliation = true;

        _connectionInterrupted = true;

        _error = 'Unable to confirm ride acceptance.';

        _clearOffer();
      }
    } finally {
      _processingOffer = false;

      if (_ownsAuthentication && _initialized && !_shuttingDown) {
        notifyListeners();

        if (_awaitingReconciliation) {
          unawaited(refresh());
        }
      }
    }
  }

  // RECOVER ACTIVE RIDE

  Future<void> _recoverActiveRide(int rideId) async {
    if (!_ownsAuthentication ||
        rideId <= 0 ||
        _recoveringRide ||
        _shuttingDown ||
        _suspended ||
        !_initialized ||
        _deliveredRideId == rideId ||
        _acceptedRide?.id == rideId) {
      return;
    }

    final generation = _generation;

    final driverId = _session.driverId;

    _recoveringRide = true;

    _recoveringRideId = rideId;

    try {
      final ride = await _driverService.getActiveRideById(
        rideId,
        expectedAccessToken: _authenticationToken!,
      );

      if (!_ownsAuthentication ||
          !_initialized ||
          _shuttingDown ||
          _suspended ||
          generation != _generation ||
          driverId != _session.driverId ||
          _recoveringRideId != rideId) {
        return;
      }

      if (ride != null && ride.id == rideId) {
        _localBusy = true;

        _acceptedRide = ride;

        _clearOffer();

        _message = 'Active ride recovered';

        notifyListeners();
      }
    } catch (_) {
      if (_ownsAuthentication && generation == _generation && !_shuttingDown) {
        _error = 'Unable to recover active ride.';
      }
    } finally {
      _recoveringRide = false;

      _recoveringRideId = null;
    }
  }

  // DECLINE RIDE

  Future<void> declineCurrentOffer() {
    if (_offerOperation != null) {
      return _offerOperation!;
    }

    if (!canAcceptOffer) {
      return Future<void>.value();
    }

    final operation = Future<void>.microtask(_declineCurrentOfferInternal);

    _offerOperation = operation;

    return operation.whenComplete(() {
      if (identical(_offerOperation, operation)) {
        _offerOperation = null;
      }
    });
  }

  Future<void> _declineCurrentOfferInternal() async {
    final offer = _currentOffer;

    final currentSessionId = _session.sessionId;

    if (offer == null ||
        currentSessionId == null ||
        !canAcceptOffer ||
        !offer.isValidForSession(currentSessionId)) {
      return;
    }

    _processingOffer = true;

    _generation++;

    final generation = _generation;

    _error = null;

    _message = 'Declining ride...';

    notifyListeners();

    try {
      await _dispatchService.declineOffer(
        offer.rideId,
        expectedAccessToken: _authenticationToken!,
        sessionId: currentSessionId,
        offeredAt: offer.offeredAt,
        expiresAt: offer.expiresAt,
      );

      if (!_isCurrentRequest(generation, currentSessionId)) {
        return;
      }

      _dismissedOfferKey = offer.offerKey;

      _clearOffer();

      _message = 'Ride declined';
    } on DriverDispatchException catch (e) {
      if (!_isCurrentRequest(generation, currentSessionId)) {
        return;
      }

      _dismissedOfferKey = offer.offerKey;

      _clearOffer();

      _handleDispatchFailure(e);
    } catch (_) {
      if (_isCurrentRequest(generation, currentSessionId)) {
        _dismissedOfferKey = offer.offerKey;

        _clearOffer();

        _connectionInterrupted = true;

        _error = 'Unable to confirm ride decline.';
      }
    } finally {
      _processingOffer = false;

      if (_ownsAuthentication && _initialized && !_shuttingDown) {
        notifyListeners();
      }
    }
  }

  // DELIVER ACCEPTED RIDE TO DASHBOARD

  RideModel? takeAcceptedRide() {
    final ride = _acceptedRide;

    if (!_ownsAuthentication || ride == null || _shuttingDown || _suspended) {
      return null;
    }

    _acceptedRide = null;

    if (_deliveredRideId == ride.id) {
      return null;
    }

    _deliveredRideId = ride.id;

    _localBusy = true;

    _clearOffer();

    return ride;
  }

  // MARK RIDE AS ACTIVE

  void markRideActive({int? rideId}) {
    if (!_ownsAuthentication || _shuttingDown) {
      return;
    }

    _localBusy = true;

    final activeRideId =
        rideId ?? _acceptedRide?.id ?? _session.availability.activeRideId;

    if (activeRideId != null && activeRideId > 0) {
      _deliveredRideId = activeRideId;

      if (_acceptedRide?.id == activeRideId) {
        _acceptedRide = null;
      }
    }

    _clearOffer();

    _message = 'Ride in progress';

    notifyListeners();
  }

  // REFRESH AFTER COMPLETION OR CANCELLATION

  Future<void> refreshAfterRide() async {
    if (!_ownsAuthentication ||
        !_initialized ||
        _shuttingDown ||
        _processingOffer) {
      return;
    }

    _awaitingReconciliation = true;

    _clearOffer();

    await refresh();
  }

  // REFRESH SECURE SERVER STATUS

  Future<void> refresh() async {
    if (!_initialized) {
      await initialize();
      return;
    }

    if (!_ownsAuthentication ||
        _refreshing ||
        _shuttingDown ||
        _suspended ||
        _processingOffer ||
        _changingStatus) {
      return;
    }

    _refreshing = true;

    final driverId = _session.driverId;

    final mustReconcile = _awaitingReconciliation || _connectionInterrupted;

    notifyListeners();

    try {
      await _session.refresh();

      if (!_ownsAuthentication ||
          !_initialized ||
          _shuttingDown ||
          driverId != _session.driverId) {
        return;
      }

      _connectionInterrupted = _session.connectionInterrupted;

      if (!_connectionInterrupted) {
        _error = null;

        _synchronizeRideState(authoritative: mustReconcile);
      }

      if (!_session.canReceiveRides) {
        _clearOffer();
      }

      _message = _session.statusDescription;
    } catch (_) {
      _connectionInterrupted = true;

      _error = 'Unable to verify driver availability.';

      _clearOffer();
    } finally {
      _refreshing = false;

      if (_ownsAuthentication && _initialized && !_shuttingDown) {
        notifyListeners();
      }
    }

    if (_ownsAuthentication && _initialized && !_shuttingDown) {
      _synchronizeRideState();

      if (canReceiveRides) {
        unawaited(_pollForRide());
      }
    }
  }

  // APP BACKGROUND

  void suspend() {
    if (_shuttingDown) {
      return;
    }

    _suspended = true;

    _generation++;

    if (_processingOffer) {
      _awaitingReconciliation = true;
    }

    _cancelTimers();

    _clearOffer();

    notifyListeners();

    // Availability is intentionally NOT stopped.
    // AvailabilityLifecycleService manages
    // Android and iOS background availability.
  }

  // APP FOREGROUND

  Future<void> resume() async {
    if (_shuttingDown) {
      return;
    }

    if (_initialized && !_ownsAuthentication) {
      _invalidateDispatchAuthentication();
      notifyListeners();
      return;
    }
    _suspended = false;

    if (!_initialized) {
      await initialize();
      return;
    }

    _startTimers();

    await refresh();

    if (canReceiveRides) {
      unawaited(_pollForRide());
    }
  }

  // DISPATCH ERROR HANDLING

  void _handleDispatchFailure(DriverDispatchException exception) {
    if (!_ownsAuthentication || exception.isAuthenticationChanged) {
      _invalidateDispatchAuthentication();
      return;
    }
    _error = exception.message;

    if (exception.isSessionLost ||
        exception.isUnauthorized ||
        exception.isForbidden) {
      _generation++;

      _connectionInterrupted = true;

      _clearOffer();

      _message = 'Driver session requires verification';

      return;
    }

    if (exception.isDriverOffline || exception.isDriverBusy) {
      _connectionInterrupted = true;

      _clearOffer();

      return;
    }

    if (exception.isOfferUnavailable || exception.isConflict) {
      _clearOffer();

      _message = 'This ride is no longer available';

      return;
    }

    _connectionInterrupted = true;

    _clearOffer();

    _message = 'Reconnecting...';
  }

  // CLEAR CURRENT OFFER

  void _clearOffer() {
    _currentOffer = null;
  }

  // COMPLETE DISPATCH SHUTDOWN

  Future<void> shutdown() {
    if (_shutdownOperation != null) {
      return _shutdownOperation!;
    }

    _shuttingDown = true;

    _suspended = true;

    _generation++;

    _cancelTimers();

    _clearOffer();

    _session.removeListener(_handleSessionChanged);

    final operation = Future<void>.microtask(_shutdownInternal);

    _shutdownOperation = operation;

    return operation.whenComplete(() {
      if (identical(_shutdownOperation, operation)) {
        _shutdownOperation = null;
      }
    });
  }

  Future<void> _shutdownInternal() async {
    try {
      final statusOperation = _statusOperation;

      if (statusOperation != null) {
        try {
          await statusOperation;
        } catch (_) {
          // Continue shutdown.
        }
      }

      final offerOperation = _offerOperation;

      if (offerOperation != null) {
        try {
          await offerOperation;
        } catch (_) {
          // Continue shutdown.
        }
      }

      // Stops native Android availability and
      // revokes the secure server session.

      await _session.shutdown();
    } finally {
      _generation++;

      _cancelTimers();

      _clearOffer();

      _acceptedRide = null;

      _deliveredRideId = null;

      _recoveringRideId = null;

      _authenticationToken = null;
      _authenticationGeneration = null;
      _observedSessionId = null;

      _dismissedOfferKey = null;

      _error = null;

      _message = "You're offline";

      _initialized = false;
      _initializing = false;
      _changingStatus = false;
      _processingOffer = false;
      _connectionInterrupted = false;
      _localBusy = false;
      _refreshing = false;
      _awaitingReconciliation = false;

      _statusOperation = null;
      _offerOperation = null;

      _shuttingDown = false;

      notifyListeners();
    }
  }
}
