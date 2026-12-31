import 'dart:ui' show Color;
import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../firebase_options.dart';

import 'driver_availability_session_controller.dart';

// --------------------------------------------------
// BACKGROUND FIREBASE MESSAGE HANDLER
// --------------------------------------------------

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }

  // Firebase notification payloads are displayed
  // by the operating system.
  //
  // Do not display duplicate notifications.
  //
  // The background isolate cannot safely rely on
  // the foreground availability controller.
  //
  // Never accept a ride, change availability,
  // or navigate directly from this handler.

  debugPrint('VEYGO: Background notification received.');
}

// --------------------------------------------------
// PUSH NOTIFICATION SERVICE
// --------------------------------------------------

class PushNotificationService {
  PushNotificationService._();

  static final PushNotificationService instance = PushNotificationService._();

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  final DriverAvailabilitySessionController _availability =
      DriverAvailabilitySessionController.instance;

  // --------------------------------------------------
  // NOTIFICATION CHANNELS
  // --------------------------------------------------

  static const String rideChannelId = 'veygo_incoming_rides';

  static const String cancellationChannelId = 'veygo_ride_cancellations';

  static const String generalChannelId = 'veygo_general_notifications';

  static const AndroidNotificationChannel _rideChannel =
      AndroidNotificationChannel(
        rideChannelId,
        'Incoming Ride Requests',
        description: 'New ride requests for Veygo drivers.',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      );

  static const AndroidNotificationChannel _cancellationChannel =
      AndroidNotificationChannel(
        cancellationChannelId,
        'Ride Cancellations',
        description: 'Important updates about cancelled rides.',
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
      );

  static const AndroidNotificationChannel _generalChannel =
      AndroidNotificationChannel(
        generalChannelId,
        'Veygo Notifications',
        description: 'General Veygo Ride notifications.',
        importance: Importance.defaultImportance,
        playSound: true,
      );

  // --------------------------------------------------
  // CONFIGURATION
  // --------------------------------------------------

  static const Duration _eventRetention = Duration(minutes: 5);

  static const Duration _pendingRetention = Duration(minutes: 5);

  static const int _maximumStoredEvents = 200;

  static const int _maximumOfferDuration = 30;

  // --------------------------------------------------
  // STATE
  // --------------------------------------------------

  bool _initialized = false;

  bool _sessionActive = false;

  bool _driverSession = false;

  int _sessionGeneration = 0;

  int? _authenticatedUserId;

  String? _deviceToken;

  String? _observedAvailabilitySession;

  Future<void>? _initializationOperation;

  StreamSubscription<RemoteMessage>? _foregroundSubscription;

  StreamSubscription<RemoteMessage>? _openedSubscription;

  StreamSubscription<String>? _tokenSubscription;

  Map<String, dynamic>? _pendingNotification;

  DateTime? _pendingReceivedAt;

  final Map<String, DateTime> _recentMessages = {};

  final Map<String, DateTime> _recentTaps = {};

  final StreamController<String> _tokenController =
      StreamController<String>.broadcast();

  final StreamController<Map<String, dynamic>> _messageController =
      StreamController<Map<String, dynamic>>.broadcast();

  final StreamController<Map<String, dynamic>> _notificationTapController =
      StreamController<Map<String, dynamic>>.broadcast();

  // --------------------------------------------------
  // PUBLIC GETTERS
  // --------------------------------------------------

  bool get initialized => _initialized;

  bool get sessionActive => _sessionActive;

  bool get isDriverSession => _driverSession;

  int? get authenticatedUserId => _authenticatedUserId;

  String? get deviceToken => _deviceToken;

  Stream<String> get onTokenRefresh => _tokenController.stream;

  Stream<Map<String, dynamic>> get onMessage => _messageController.stream;

  Stream<Map<String, dynamic>> get onNotificationTap =>
      _notificationTapController.stream;

  // --------------------------------------------------
  // INITIALIZATION
  // --------------------------------------------------

  Future<void> initialize() async {
    if (_initialized) {
      return;
    }

    final existing = _initializationOperation;

    if (existing != null) {
      await existing;

      return;
    }

    final operation = Future<void>.microtask(_initializeInternal);

    _initializationOperation = operation;

    try {
      await operation;
    } finally {
      if (identical(_initializationOperation, operation)) {
        _initializationOperation = null;
      }
    }
  }

  Future<void> _initializeInternal() async {
    try {
      const androidSettings = AndroidInitializationSettings(
        '@mipmap/ic_launcher',
      );

      const iosSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );

      const settings = InitializationSettings(
        android: androidSettings,
        iOS: iosSettings,
      );

      await _notifications.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: _handleLocalNotificationTap,
      );

      await _createNotificationChannels();

      // Foreground notifications are managed
      // by Veygo to prevent duplicate alerts.

      await _messaging.setForegroundNotificationPresentationOptions(
        alert: false,
        badge: false,
        sound: false,
      );

      _foregroundSubscription = FirebaseMessaging.onMessage.listen(
        (message) {
          unawaited(_handleForegroundMessage(message));
        },

        onError: (Object error) {
          debugPrint('VEYGO: Foreground notification stream interrupted.');
        },
      );

      _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
        _handleRemoteNotificationTap,

        onError: (Object error) {
          debugPrint('VEYGO: Notification navigation stream interrupted.');
        },
      );

      // The WordPress backend currently uses FCM registration tokens.
      // FID registration requires a coordinated backend migration.
      // ignore: deprecated_member_use
      _tokenSubscription = _messaging.onTokenRefresh.listen(
        (token) {
          if (token.trim().isEmpty) {
            return;
          }

          _deviceToken = token;

          if (_sessionActive) {
            _tokenController.add(token);
          }
        },

        onError: (Object error) {
          debugPrint('VEYGO: Firebase token refresh interrupted.');
        },
      );

      _availability.removeListener(_handleAvailabilityChanged);

      _availability.addListener(_handleAvailabilityChanged);

      // Handle launch from a Firebase notification.

      final initialMessage = await _messaging.getInitialMessage();

      if (initialMessage != null) {
        _handleRemoteNotificationTap(initialMessage);
      }

      // Handle launch from a local notification.

      final launchDetails = await _notifications
          .getNotificationAppLaunchDetails();

      if (launchDetails?.didNotificationLaunchApp == true) {
        final response = launchDetails?.notificationResponse;

        if (response != null) {
          _handleLocalNotificationTap(response);
        }
      }

      _initialized = true;
    } catch (_) {
      await _foregroundSubscription?.cancel();

      await _openedSubscription?.cancel();

      await _tokenSubscription?.cancel();

      _foregroundSubscription = null;

      _openedSubscription = null;

      _tokenSubscription = null;

      _availability.removeListener(_handleAvailabilityChanged);

      rethrow;
    }
  }

  // --------------------------------------------------
  // ANDROID NOTIFICATION CHANNELS
  // --------------------------------------------------

  Future<void> _createNotificationChannels() async {
    final androidPlugin = _notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    if (androidPlugin == null) {
      return;
    }

    await androidPlugin.createNotificationChannel(_rideChannel);

    await androidPlugin.createNotificationChannel(_cancellationChannel);

    await androidPlugin.createNotificationChannel(_generalChannel);
  }

  // --------------------------------------------------
  // NOTIFICATION PERMISSIONS
  // --------------------------------------------------

  Future<bool> requestPermission() async {
    final settings = await _messaging.requestPermission(
      alert: true,
      announcement: false,
      badge: true,
      carPlay: false,
      criticalAlert: false,
      provisional: false,
      sound: true,
    );

    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  Future<bool> hasPermission() async {
    final settings = await _messaging.getNotificationSettings();

    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  // --------------------------------------------------
  // DEVICE TOKEN
  // --------------------------------------------------

  Future<String?> getDeviceToken() async {
    final generation = _sessionGeneration;

    try {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final apnsToken = await _messaging.getAPNSToken();

        if (apnsToken == null) {
          return null;
        }
      }

      // Retain the existing FCM token contract until FID migration.
      // ignore: deprecated_member_use
      final token = await _messaging.getToken();

      if (generation != _sessionGeneration) {
        return null;
      }

      if (token == null || token.trim().isEmpty) {
        return null;
      }

      _deviceToken = token;

      return token;
    } catch (_) {
      debugPrint('VEYGO: Unable to retrieve Firebase device token.');

      return null;
    }
  }

  // --------------------------------------------------
  // AUTHENTICATED NOTIFICATION SESSION
  // --------------------------------------------------

  Future<String?> startSession({required bool isDriver, int? userId}) async {
    if (userId != null && userId <= 0) {
      throw ArgumentError('Invalid authenticated user ID.');
    }

    final generation = ++_sessionGeneration;

    await initialize();

    if (generation != _sessionGeneration) {
      return null;
    }

    final previousUserId = _authenticatedUserId;

    final resolvedUserId =
        userId ??
        (isDriver && _availability.initialized ? _availability.driverId : null);

    if (_sessionActive &&
        (_driverSession != isDriver || previousUserId != resolvedUserId)) {
      _clearPendingNotification();

      _recentMessages.clear();

      _recentTaps.clear();
    }

    _sessionActive = true;

    _driverSession = isDriver;

    _authenticatedUserId = resolvedUserId;

    _observedAvailabilitySession = _availability.sessionId;

    final token = await getDeviceToken();

    if (generation != _sessionGeneration || !_sessionActive) {
      return null;
    }

    if (token != null) {
      _tokenController.add(token);
    }

    return token;
  }

  // --------------------------------------------------
  // BIND AUTHENTICATED USER ID
  // --------------------------------------------------

  void bindAuthenticatedUser({required int userId}) {
    if (userId <= 0) {
      throw ArgumentError('Invalid authenticated user ID.');
    }

    if (!_sessionActive) {
      return;
    }

    if (_authenticatedUserId != null && _authenticatedUserId != userId) {
      _clearPendingNotification();

      _recentMessages.clear();

      _recentTaps.clear();
    }

    _authenticatedUserId = userId;
  }

  // --------------------------------------------------
  // END AUTHENTICATED SESSION
  // --------------------------------------------------

  Future<void> endSession() async {
    _sessionGeneration++;

    _sessionActive = false;

    _driverSession = false;

    _authenticatedUserId = null;

    _observedAvailabilitySession = null;

    _clearPendingNotification();

    _recentMessages.clear();

    _recentTaps.clear();

    if (_initialized) {
      await _notifications.cancelAll();
    }
  }

  Future<void> deleteDeviceToken() async {
    try {
      // Preserve FCM token revocation during authenticated logout.
      // ignore: deprecated_member_use
      await _messaging.deleteToken();
    } finally {
      _deviceToken = null;
    }
  }

  // --------------------------------------------------
  // AVAILABILITY SESSION CHANGES
  // --------------------------------------------------

  void _handleAvailabilityChanged() {
    final currentSessionId = _availability.sessionId;

    if (_observedAvailabilitySession != currentSessionId) {
      _observedAvailabilitySession = currentSessionId;

      _recentMessages.clear();

      _recentTaps.clear();
    }

    final pending = _pendingNotification;

    if (pending == null) {
      return;
    }

    if (_readString(pending['type']) != 'ride_offer') {
      return;
    }

    // Do not discard a cold-start notification
    // until availability initialization finishes.

    if (!_availability.initialized && !_availability.isShuttingDown) {
      return;
    }

    if (_availability.isShuttingDown ||
        currentSessionId == null ||
        _readString(pending['session_id']) != currentSessionId) {
      _clearPendingNotification();
    }
  }

  // --------------------------------------------------
  // PAYLOAD HELPERS
  // --------------------------------------------------

  String _readString(dynamic value) {
    return value?.toString().trim() ?? '';
  }

  int _readInt(dynamic value) {
    if (value is int) {
      return value;
    }

    return int.tryParse(_readString(value)) ?? 0;
  }

  bool _isRideMessage(String type) {
    return type == 'ride_offer' ||
        type == 'ride_cancelled' ||
        type == 'ride_updated';
  }

  bool _isValidSessionId(String value) {
    return RegExp(r'^[a-f0-9]{64}$').hasMatch(value);
  }

  // --------------------------------------------------
  // RESOLVE AUTHENTICATED RECIPIENT
  // --------------------------------------------------

  int? _resolveAuthenticatedUserId() {
    if (!_sessionActive) {
      return null;
    }

    final boundUserId = _authenticatedUserId;

    if (!_driverSession) {
      return boundUserId;
    }

    if (!_availability.initialized || _availability.isShuttingDown) {
      return null;
    }

    final driverId = _availability.driverId;

    if (driverId <= 0) {
      return null;
    }

    if (boundUserId != null && boundUserId != driverId) {
      return null;
    }

    return driverId;
  }

  // --------------------------------------------------
  // VALIDATE RECIPIENT
  // --------------------------------------------------

  bool _isValidRecipient(Map<String, dynamic> data) {
    final userId = _resolveAuthenticatedUserId();

    final recipientId = _readInt(data['recipient_id']);

    return userId != null && recipientId > 0 && recipientId == userId;
  }

  // --------------------------------------------------
  // VALIDATE OFFER STRUCTURE
  // --------------------------------------------------

  bool _hasValidOfferStructure(Map<String, dynamic> data) {
    final sessionId = _readString(data['session_id']);

    final rideId = _readInt(data['ride_id']);

    final recipientId = _readInt(data['recipient_id']);

    final offeredAt = _readInt(data['offered_at']);

    final expiresAt = _readInt(data['expires_at']);

    if (!_isValidSessionId(sessionId) ||
        rideId <= 0 ||
        recipientId <= 0 ||
        offeredAt <= 0 ||
        expiresAt <= offeredAt) {
      return false;
    }

    if (expiresAt - offeredAt > _maximumOfferDuration) {
      return false;
    }

    return true;
  }

  // --------------------------------------------------
  // VALIDATE SECURE RIDE OFFER
  // --------------------------------------------------

  bool _isValidRideOffer(Map<String, dynamic> data) {
    if (!_sessionActive ||
        !_driverSession ||
        !_isValidRecipient(data) ||
        !_hasValidOfferStructure(data)) {
      return false;
    }

    if (!_availability.initialized ||
        _availability.isShuttingDown ||
        !_availability.hasSession ||
        !_availability.isOnline ||
        _availability.connectionInterrupted) {
      return false;
    }

    final incomingSessionId = _readString(data['session_id']);

    final currentSessionId = _availability.sessionId;

    if (currentSessionId == null || incomingSessionId != currentSessionId) {
      return false;
    }

    final serverTime = _availability.availability.estimatedServerTime;

    final offeredAt = _readInt(data['offered_at']);

    final expiresAt = _readInt(data['expires_at']);

    if (serverTime <= 0 || expiresAt <= serverTime) {
      return false;
    }

    if (offeredAt > serverTime + 5) {
      return false;
    }

    return true;
  }

  // --------------------------------------------------
  // VALIDATE ALL INCOMING PAYLOADS
  // --------------------------------------------------

  bool _isValidPayload(Map<String, dynamic> data) {
    if (!_sessionActive) {
      return false;
    }

    final type = _readString(data['type']);

    if (type == 'ride_offer') {
      return _isValidRideOffer(data);
    }

    if (_isRideMessage(type)) {
      return _driverSession &&
          _isValidRecipient(data) &&
          _readInt(data['ride_id']) > 0;
    }

    // General notifications must also belong
    // to the authenticated account.

    return _isValidRecipient(data);
  }

  // --------------------------------------------------
  // EVENT DEDUPLICATION
  // --------------------------------------------------

  String _eventKey(Map<String, dynamic> data, {String? messageId}) {
    final type = _readString(data['type']);

    final recipientId = _readInt(data['recipient_id']);

    final rideId = _readInt(data['ride_id']);

    final eventId = _readString(data['event_id']);

    if (type == 'ride_offer') {
      final sessionId = _readString(data['session_id']);

      final offeredAt = _readInt(data['offered_at']);

      final expiresAt = _readInt(data['expires_at']);

      return '$type:$recipientId:'
          '$sessionId:$rideId:'
          '$offeredAt:$expiresAt';
    }

    final identifier = eventId.isNotEmpty ? eventId : messageId ?? '';

    if (identifier.isEmpty) {
      return '';
    }

    return '$type:$recipientId:'
        '$rideId:$identifier';
  }

  bool _isDuplicateEvent(
    Map<String, dynamic> data,
    Map<String, DateTime> cache, {
    String? messageId,
  }) {
    final now = DateTime.now();

    cache.removeWhere((_, time) => now.difference(time) > _eventRetention);

    final key = _eventKey(data, messageId: messageId);

    if (key.isEmpty) {
      return false;
    }

    if (cache.containsKey(key)) {
      return true;
    }

    while (cache.length >= _maximumStoredEvents) {
      cache.remove(cache.keys.first);
    }

    cache[key] = now;

    return false;
  }

  // --------------------------------------------------
  // FOREGROUND MESSAGES
  // --------------------------------------------------

  Future<void> _handleForegroundMessage(RemoteMessage message) async {
    if (!_sessionActive) {
      return;
    }

    final generation = _sessionGeneration;

    final data = Map<String, dynamic>.from(message.data);

    if (!_isValidPayload(data)) {
      return;
    }

    if (_isDuplicateEvent(
      data,
      _recentMessages,
      messageId: message.messageId,
    )) {
      return;
    }

    final type = _readString(data['type']);

    // Controllers must still verify the event
    // through the WordPress backend.

    _messageController.add(Map<String, dynamic>.from(data));

    // Incoming ride alerts and cancellation
    // dialogs are managed by the dashboard.

    if (_isRideMessage(type)) {
      return;
    }

    if (!_sessionIsCurrent(generation)) {
      return;
    }

    try {
      await _showLocalNotification(
        title:
            message.notification?.title ??
            data['title']?.toString() ??
            'Veygo Ride',

        body:
            message.notification?.body ??
            data['body']?.toString() ??
            'You have a new notification.',

        data: data,

        generation: generation,
      );
    } catch (_) {
      debugPrint('VEYGO: Unable to display local notification.');
    }
  }

  bool _sessionIsCurrent(int generation) {
    return _sessionActive && generation == _sessionGeneration;
  }

  // --------------------------------------------------
  // LOCAL NOTIFICATION DISPLAY
  // --------------------------------------------------

  Future<void> _showLocalNotification({
    required String title,
    required String body,
    required Map<String, dynamic> data,
    required int generation,
  }) async {
    if (!_sessionIsCurrent(generation) || !_isValidPayload(data)) {
      return;
    }

    final type = _readString(data['type']);

    final AndroidNotificationChannel channel;

    switch (type) {
      case 'ride_offer':
        channel = _rideChannel;
        break;

      case 'ride_cancelled':
        channel = _cancellationChannel;
        break;

      default:
        channel = _generalChannel;
    }

    final androidDetails = AndroidNotificationDetails(
      channel.id,
      channel.name,
      channelDescription: channel.description,
      importance: channel.importance,

      priority: type == 'ride_offer' ? Priority.max : Priority.high,

      playSound: true,

      enableVibration: true,

      color: const Color(0xFF02CA51),

      autoCancel: true,

      visibility: NotificationVisibility.private,
    );

    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    final id = DateTime.now().millisecondsSinceEpoch % 2147483647;

    if (!_sessionIsCurrent(generation)) {
      return;
    }

    await _notifications.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: details,
      payload: jsonEncode(data),
    );

    // Handle logout occurring while a local
    // notification is being displayed.

    if (!_sessionIsCurrent(generation)) {
      await _notifications.cancel(id: id);
    }
  }

  // --------------------------------------------------
  // REMOTE NOTIFICATION TAP
  // --------------------------------------------------

  void _handleRemoteNotificationTap(RemoteMessage message) {
    _processNotificationTap(Map<String, dynamic>.from(message.data));
  }

  // --------------------------------------------------
  // LOCAL NOTIFICATION TAP
  // --------------------------------------------------

  void _handleLocalNotificationTap(NotificationResponse response) {
    final payload = response.payload;

    if (payload == null || payload.isEmpty) {
      return;
    }

    try {
      final decoded = jsonDecode(payload);

      if (decoded is Map) {
        _processNotificationTap(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {
      debugPrint('VEYGO: Invalid notification payload.');
    }
  }

  // --------------------------------------------------
  // NOTIFICATION NAVIGATION EVENT
  // --------------------------------------------------

  void _processNotificationTap(Map<String, dynamic> data) {
    final type = _readString(data['type']);

    if (_readInt(data['recipient_id']) <= 0) {
      return;
    }

    if (type == 'ride_offer' && !_hasValidOfferStructure(data)) {
      return;
    }

    if (_isRideMessage(type) && _readInt(data['ride_id']) <= 0) {
      return;
    }

    if (!_sessionActive || (_driverSession && !_availability.initialized)) {
      // Cold-start notifications are retained
      // temporarily, but are not trusted until
      // authentication and availability are ready.

      _storePendingNotification(data);

      return;
    }

    if (!_isValidPayload(data)) {
      return;
    }

    if (_isDuplicateEvent(data, _recentTaps)) {
      return;
    }

    if (_notificationTapController.hasListener) {
      _notificationTapController.add(Map<String, dynamic>.from(data));
    } else {
      _storePendingNotification(data);
    }
  }

  // --------------------------------------------------
  // STORE PENDING NOTIFICATION
  // --------------------------------------------------

  void _storePendingNotification(Map<String, dynamic> data) {
    _pendingNotification = Map<String, dynamic>.from(data);

    _pendingReceivedAt = DateTime.now();
  }

  void _clearPendingNotification() {
    _pendingNotification = null;

    _pendingReceivedAt = null;
  }

  // --------------------------------------------------
  // RETRIEVE VERIFIED PENDING NOTIFICATION
  // --------------------------------------------------

  Map<String, dynamic>? takePendingNotification() {
    if (!_sessionActive) {
      return null;
    }

    final data = _pendingNotification;

    final receivedAt = _pendingReceivedAt;

    if (data == null || receivedAt == null) {
      return null;
    }

    if (DateTime.now().difference(receivedAt) > _pendingRetention) {
      _clearPendingNotification();

      return null;
    }

    if (_driverSession && !_availability.initialized) {
      return null;
    }

    _clearPendingNotification();

    if (!_isValidPayload(data)) {
      return null;
    }

    return Map<String, dynamic>.from(data);
  }

  // --------------------------------------------------
  // CLEAR DISPLAYED NOTIFICATIONS
  // --------------------------------------------------

  Future<void> clearAllNotifications() async {
    if (!_initialized) {
      return;
    }

    await _notifications.cancelAll();
  }
}
