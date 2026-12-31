import 'dart:async';

import 'package:flutter/foundation.dart';

import 'driver_availability_session_controller.dart';
import 'driver_dispatch_controller.dart';
import 'push_notification_service.dart';
import 'push_token_controller.dart';
import 'ride_lifecycle_controller.dart';

class IncomingPushController {
  IncomingPushController._();

  static final IncomingPushController instance = IncomingPushController._();

  // CONTROLLERS AND SERVICES

  final DriverAvailabilitySessionController _availability =
      DriverAvailabilitySessionController.instance;

  final DriverDispatchController _dispatch = DriverDispatchController.instance;

  final PushNotificationService _notifications =
      PushNotificationService.instance;

  final PushTokenController _tokens = PushTokenController.instance;

  final RideLifecycleController _lifecycle = RideLifecycleController.instance;

  // CONFIGURATION

  static const Duration _eventRetention = Duration(minutes: 5);

  static const int _maximumStoredEvents = 200;

  // STREAM SUBSCRIPTIONS

  StreamSubscription<Map<String, dynamic>>? _messageSubscription;

  StreamSubscription<Map<String, dynamic>>? _tapSubscription;

  // STATE

  final Map<String, DateTime> _processedEvents = {};

  bool _initialized = false;

  bool _foreground = false;

  bool _processing = false;

  bool _refreshRequested = false;

  bool _pendingRideRefresh = false;

  int? _driverId;

  int _generation = 0;

  String? _observedSessionId;

  // PUBLIC GETTERS

  bool get initialized => _initialized;

  bool get isForeground => _foreground;

  bool get isProcessing => _processing;

  int? get driverId => _driverId;

  String? get sessionId => _availability.sessionId;

  // ==============================================
  // INITIALIZE AUTHENTICATED DRIVER SESSION
  // ==============================================

  void initialize({required int driverId}) {
    if (driverId <= 0) {
      throw ArgumentError('A valid driver ID is required.');
    }

    if (!_availability.initialized || _availability.driverId != driverId) {
      throw StateError('Secure driver availability must be initialized first.');
    }

    if (_initialized && _driverId == driverId) {
      return;
    }

    shutdown();

    final generation = ++_generation;

    _driverId = driverId;

    _initialized = true;

    _foreground = _availability.isForeground;

    _observedSessionId = _availability.sessionId;

    _availability.addListener(_handleAvailabilityChanged);

    _messageSubscription = _notifications.onMessage.listen(
      (data) {
        if (!_isCurrentGeneration(generation)) {
          return;
        }

        unawaited(_handleEvent(data, generation));
      },

      onError: (Object error) {
        debugPrint('VEYGO PUSH: Incoming message stream interrupted.');
      },
    );

    _tapSubscription = _notifications.onNotificationTap.listen(
      (data) {
        if (!_isCurrentGeneration(generation)) {
          return;
        }

        unawaited(_handleEvent(data, generation));
      },

      onError: (Object error) {
        debugPrint('VEYGO PUSH: Notification tap stream interrupted.');
      },
    );

    final pending = _notifications.takePendingNotification();

    if (pending != null) {
      unawaited(_handleEvent(pending, generation));
    }
  }

  // ==============================================
  // CHECK CONTROLLER GENERATION
  // ==============================================

  bool _isCurrentGeneration(int generation) {
    return _initialized && generation == _generation && _driverId != null;
  }

  // ==============================================
  // VERIFY AUTHENTICATED DRIVER
  // ==============================================

  bool _hasAuthenticatedDriver() {
    final currentDriverId = _driverId;

    return _initialized &&
        currentDriverId != null &&
        currentDriverId > 0 &&
        _availability.initialized &&
        !_availability.isShuttingDown &&
        _availability.driverId == currentDriverId &&
        _tokens.isActive &&
        _tokens.driverId == currentDriverId &&
        _notifications.sessionActive &&
        _notifications.isDriverSession;
  }

  // ==============================================
  // HANDLE AVAILABILITY SESSION CHANGES
  // ==============================================

  void _handleAvailabilityChanged() {
    if (!_initialized) {
      return;
    }

    if (!_availability.initialized ||
        _availability.isShuttingDown ||
        _availability.driverId != _driverId) {
      shutdown();

      return;
    }

    final currentSessionId = _availability.sessionId;

    if (_observedSessionId != currentSessionId) {
      _observedSessionId = currentSessionId;

      _processedEvents.clear();

      _refreshRequested = false;
    }

    if (!_availability.hasSession || !_availability.isOnline) {
      _refreshRequested = false;
    }
  }

  // ==============================================
  // PARSE PUSH DATA
  // ==============================================

  String _readString(dynamic value) {
    return value?.toString().trim() ?? '';
  }

  int _readInt(dynamic value) {
    if (value is int) {
      return value;
    }

    return int.tryParse(_readString(value)) ?? 0;
  }

  bool _isValidSessionId(String value) {
    return RegExp(r'^[a-f0-9]{64}$').hasMatch(value);
  }

  // ==============================================
  // VERIFY NOTIFICATION RECIPIENT
  // ==============================================

  bool _isValidRecipient(Map<String, dynamic> data) {
    if (!_hasAuthenticatedDriver()) {
      return false;
    }

    final recipientId = _readInt(data['recipient_id']);

    return recipientId > 0 && recipientId == _driverId;
  }

  // ==============================================
  // VERIFY SECURE RIDE OFFER
  // ==============================================

  bool _isValidRideOffer(Map<String, dynamic> data) {
    if (!_isValidRecipient(data)) {
      return false;
    }

    if (!_availability.hasSession ||
        !_availability.isOnline ||
        _availability.connectionInterrupted) {
      return false;
    }

    final incomingSessionId = _readString(data['session_id']);

    final currentSessionId = _availability.sessionId;

    // Reject legacy, missing or malformed
    // availability session identifiers.

    if (!_isValidSessionId(incomingSessionId) ||
        currentSessionId == null ||
        incomingSessionId != currentSessionId) {
      return false;
    }

    final rideId = _readInt(data['ride_id']);

    final offeredAt = _readInt(data['offered_at']);

    final expiresAt = _readInt(data['expires_at']);

    if (rideId <= 0 || offeredAt <= 0 || expiresAt <= offeredAt) {
      return false;
    }

    final offerDuration = expiresAt - offeredAt;

    if (offerDuration > 30) {
      return false;
    }

    final serverTime = _availability.availability.estimatedServerTime;

    if (serverTime <= 0) {
      return false;
    }

    if (expiresAt <= serverTime) {
      return false;
    }

    // Allow a small difference between the
    // last status snapshot and push creation.

    if (offeredAt > serverTime + 5) {
      return false;
    }

    return true;
  }

  // ==============================================
  // EVENT DEDUPLICATION
  // ==============================================

  String _eventKey(Map<String, dynamic> data) {
    final type = _readString(data['type']);

    final rideId = _readInt(data['ride_id']);

    final eventId = _readString(data['event_id']);

    final sessionId = _readString(data['session_id']);

    final offeredAt = _readInt(data['offered_at']);

    final expiresAt = _readInt(data['expires_at']);

    if (type == 'ride_offer') {
      return '$type:$sessionId:'
          '$rideId:$offeredAt:$expiresAt';
    }

    if (eventId.isNotEmpty) {
      return '$type:$rideId:$eventId';
    }

    // Without an event identifier, do not
    // suppress future legitimate ride updates.

    return '';
  }

  void _pruneProcessedEvents() {
    final now = DateTime.now();

    _processedEvents.removeWhere((_, timestamp) {
      return now.difference(timestamp) > _eventRetention;
    });

    while (_processedEvents.length >= _maximumStoredEvents) {
      _processedEvents.remove(_processedEvents.keys.first);
    }
  }

  bool _isDuplicateEvent(Map<String, dynamic> data) {
    final key = _eventKey(data);

    if (key.isEmpty) {
      return false;
    }

    _pruneProcessedEvents();

    if (_processedEvents.containsKey(key)) {
      return true;
    }

    _processedEvents[key] = DateTime.now();

    return false;
  }

  // ==============================================
  // HANDLE INCOMING PUSH EVENT
  // ==============================================

  Future<void> _handleEvent(Map<String, dynamic> data, int generation) async {
    if (!_isCurrentGeneration(generation) || !_isValidRecipient(data)) {
      return;
    }

    final type = _readString(data['type']);

    final rideId = _readInt(data['ride_id']);

    if (rideId <= 0) {
      return;
    }

    switch (type) {
      case 'ride_offer':
        if (!_isValidRideOffer(data)) {
          return;
        }

        if (_isDuplicateEvent(data)) {
          return;
        }

        await _handleRideOffer(generation);

        break;

      case 'ride_cancelled':
      case 'ride_updated':
        if (_isDuplicateEvent(data)) {
          return;
        }

        await _handleRideUpdate(rideId, generation);

        break;

      default:

        // Ignore unsupported event types.

        return;
    }
  }

  // ==============================================
  // HANDLE INCOMING RIDE OFFER
  // ==============================================

  Future<void> _handleRideOffer(int generation) async {
    if (!_isCurrentGeneration(generation) || !_hasAuthenticatedDriver()) {
      return;
    }

    if (!_foreground || !_availability.isForeground) {
      _refreshRequested = true;

      return;
    }

    if (!_availability.canReceiveRides ||
        !_dispatch.initialized ||
        _dispatch.isBusy) {
      return;
    }

    // Never construct a ride popup directly
    // from the Firebase notification payload.
    //
    // The dispatch controller must retrieve
    // the authoritative offer from WordPress.

    await _refreshDispatch();
  }

  // ==============================================
  // HANDLE RIDE CANCELLATION OR UPDATE
  // ==============================================

  Future<void> _handleRideUpdate(int rideId, int generation) async {
    if (!_isCurrentGeneration(generation) || !_hasAuthenticatedDriver()) {
      return;
    }

    if (!_foreground || !_availability.isForeground) {
      _pendingRideRefresh = true;

      return;
    }

    try {
      // Cancellation and ride updates remain
      // relevant even when the driver is offline.

      if (_lifecycle.isMonitoring && _lifecycle.rideId == rideId) {
        await _lifecycle.refreshNow();
      }

      if (!_isCurrentGeneration(generation)) {
        return;
      }

      if (_dispatch.initialized) {
        await _dispatch.refresh();
      }
    } catch (_) {
      if (_isCurrentGeneration(generation)) {
        _pendingRideRefresh = true;
      }
    }
  }

  // ==============================================
  // REFRESH AUTHORITATIVE RIDE DISPATCH
  // ==============================================

  Future<void> _refreshDispatch() async {
    if (!_initialized ||
        !_foreground ||
        !_hasAuthenticatedDriver() ||
        !_availability.isForeground) {
      return;
    }

    if (_processing) {
      _refreshRequested = true;

      return;
    }

    if (!_dispatch.initialized ||
        !_availability.canReceiveRides ||
        !_dispatch.isOnline ||
        _dispatch.isBusy) {
      return;
    }

    if (_dispatch.processingOffer || _dispatch.changingStatus) {
      _refreshRequested = true;

      return;
    }

    if (_dispatch.hasOffer) {
      // Preserve the existing offer countdown.

      return;
    }

    final generation = _generation;

    final expectedSessionId = _availability.sessionId;

    if (expectedSessionId == null) {
      return;
    }

    _processing = true;

    _refreshRequested = false;

    try {
      await _dispatch.refresh();

      if (!_isCurrentGeneration(generation) ||
          expectedSessionId != _availability.sessionId) {
        return;
      }
    } catch (_) {
      if (_isCurrentGeneration(generation) &&
          expectedSessionId == _availability.sessionId) {
        _refreshRequested = true;
      }
    } finally {
      if (_isCurrentGeneration(generation)) {
        _processing = false;
      }
    }
  }

  // ==============================================
  // APP ENTERS BACKGROUND
  // ==============================================

  void suspend() {
    if (!_initialized) {
      return;
    }

    _foreground = false;

    // Do not stop native availability.
    // Do not revoke the iOS background lease.
    // Do not unregister Firebase tokens.
  }

  // ==============================================
  // APP RETURNS TO FOREGROUND
  // ==============================================

  void resume() {
    if (!_initialized) {
      return;
    }

    _foreground = true;

    final generation = _generation;

    unawaited(_resumeInternal(generation));
  }

  Future<void> _resumeInternal(int generation) async {
    if (!_isCurrentGeneration(generation) ||
        !_foreground ||
        !_hasAuthenticatedDriver()) {
      return;
    }

    try {
      // Verify availability before processing
      // notifications received in the background.

      await _availability.refresh();

      if (!_isCurrentGeneration(generation) ||
          !_foreground ||
          !_availability.isForeground) {
        return;
      }

      if (_pendingRideRefresh) {
        _pendingRideRefresh = false;

        if (_lifecycle.isMonitoring) {
          await _lifecycle.refreshNow();
        }
      }

      if (!_isCurrentGeneration(generation) || !_foreground) {
        return;
      }

      final pending = _notifications.takePendingNotification();

      if (pending != null) {
        await _handleEvent(pending, generation);
      }

      if (!_isCurrentGeneration(generation) || !_foreground) {
        return;
      }

      if (_refreshRequested || _availability.canReceiveRides) {
        await _refreshDispatch();
      }

      if (!_isCurrentGeneration(generation)) {
        return;
      }

      if (_tokens.isActive && _tokens.driverId == _driverId) {
        await _tokens.refresh();
      }
    } catch (_) {
      debugPrint('VEYGO PUSH: Foreground synchronization incomplete.');
    }
  }

  // ==============================================
  // SHUTDOWN AUTHENTICATED PUSH SESSION
  // ==============================================

  void shutdown() {
    _generation++;

    _initialized = false;

    _foreground = false;

    _processing = false;

    _refreshRequested = false;

    _pendingRideRefresh = false;

    _driverId = null;

    _observedSessionId = null;

    _processedEvents.clear();

    _availability.removeListener(_handleAvailabilityChanged);

    final messageSubscription = _messageSubscription;

    final tapSubscription = _tapSubscription;

    _messageSubscription = null;

    _tapSubscription = null;

    if (messageSubscription != null) {
      unawaited(_cancelSubscription(messageSubscription));
    }

    if (tapSubscription != null) {
      unawaited(_cancelSubscription(tapSubscription));
    }
  }

  Future<void> _cancelSubscription(
    StreamSubscription<Map<String, dynamic>> subscription,
  ) async {
    try {
      await subscription.cancel();
    } catch (_) {
      debugPrint('VEYGO PUSH: Subscription cleanup incomplete.');
    }
  }
}
