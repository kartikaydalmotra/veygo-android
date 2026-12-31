enum DriverAvailabilityMode { offline, heartbeat, background }

class DriverAvailabilitySessionModel {
  final int driverId;
  final String? sessionId;
  final String? platform;

  final bool online;
  final bool busy;
  final bool availableForRides;

  final String state;

  final int? activeRideId;
  final List<int> activeRideIds;

  final int lastHeartbeat;
  final int? onlineSince;
  final int heartbeatTimeout;
  final int serverTime;

  final DriverAvailabilityMode availabilityMode;

  final bool heartbeatFresh;
  final bool backgroundEnabled;

  final DriverBackgroundLeaseModel? backgroundLease;
  final int? backgroundExpiresAt;

  final String? message;

  final DateTime receivedAt;
  final Stopwatch _elapsed;

  DriverAvailabilitySessionModel({
    required this.driverId,
    required this.sessionId,
    required this.platform,
    required this.online,
    required this.busy,
    required this.availableForRides,
    required this.state,
    required this.activeRideId,
    required List<int> activeRideIds,
    required this.lastHeartbeat,
    required this.onlineSince,
    required this.heartbeatTimeout,
    required this.serverTime,
    required this.availabilityMode,
    required this.heartbeatFresh,
    required this.backgroundEnabled,
    required this.backgroundLease,
    required this.backgroundExpiresAt,
    this.message,
    DateTime? receivedAt,
  }) : activeRideIds = List.unmodifiable(activeRideIds),
       receivedAt = receivedAt ?? DateTime.now(),
       _elapsed = Stopwatch()..start();

  // ==============================================
  // OFFLINE FACTORY
  // ==============================================

  factory DriverAvailabilitySessionModel.offline({
    int driverId = 0,
    String? message,
  }) {
    return DriverAvailabilitySessionModel(
      driverId: driverId,
      sessionId: null,
      platform: null,
      online: false,
      busy: false,
      availableForRides: false,
      state: 'offline',
      activeRideId: null,
      activeRideIds: const [],
      lastHeartbeat: 0,
      onlineSince: null,
      heartbeatTimeout: 30,
      serverTime: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      availabilityMode: DriverAvailabilityMode.offline,
      heartbeatFresh: false,
      backgroundEnabled: false,
      backgroundLease: null,
      backgroundExpiresAt: null,
      message: message,
    );
  }

  // ==============================================
  // JSON FACTORY
  // ==============================================

  factory DriverAvailabilitySessionModel.fromJson(Map<String, dynamic> json) {
    final ids = <int>[];

    final rawIds = json['active_ride_ids'];

    if (rawIds is List) {
      for (final value in rawIds) {
        final id = _asInt(value);

        if (id > 0 && !ids.contains(id)) {
          ids.add(id);
        }
      }
    }

    final activeRideId = _positiveInt(json['active_ride_id']);

    if (activeRideId != null && !ids.contains(activeRideId)) {
      ids.insert(0, activeRideId);
    }

    final online = _asBool(json['online']);

    final busy = _asBool(json['busy']) || ids.isNotEmpty;

    final rawSessionId = _nullableString(json['session_id']);

    final validSessionId =
        rawSessionId != null && RegExp(r'^[a-f0-9]{64}$').hasMatch(rawSessionId)
        ? rawSessionId
        : null;

    // ============================================
    // SECURE SESSION PLATFORM FIX
    //
    // WordPress returns "session_platform".
    // Retain support for the older "platform" key.
    // ============================================

    final rawPlatform = _nullableString(
      json['session_platform'] ?? json['platform'],
    );

    final platform = rawPlatform == 'android' || rawPlatform == 'ios'
        ? rawPlatform
        : null;

    final mode = online
        ? _parseMode(json['availability_mode'])
        : DriverAvailabilityMode.offline;

    DriverBackgroundLeaseModel? lease;

    final rawLease = json['background_lease'];

    if (rawLease is Map) {
      lease = DriverBackgroundLeaseModel.fromJson(
        Map<String, dynamic>.from(rawLease),
      );
    }

    final backgroundExpiry =
        _positiveInt(json['background_expires_at']) ?? lease?.leaseExpiresAt;

    final timeout = _positiveInt(json['heartbeat_timeout']) ?? 30;

    final serverTime = _asInt(json['server_time']);

    return DriverAvailabilitySessionModel(
      driverId: _asInt(json['driver_id']),
      sessionId: online ? validSessionId : null,
      platform: online ? platform : null,
      online: online,
      busy: busy,
      availableForRides:
          online && !busy && _asBool(json['available_for_rides']),
      state:
          _nullableString(json['state']) ??
          (busy
              ? 'busy'
              : online
              ? 'online'
              : 'offline'),
      activeRideId: activeRideId ?? (ids.isNotEmpty ? ids.first : null),
      activeRideIds: ids,
      lastHeartbeat: _asInt(json['last_heartbeat']),
      onlineSince: _positiveInt(json['online_since']),
      heartbeatTimeout: timeout,
      serverTime: serverTime,
      availabilityMode: mode,
      heartbeatFresh: online && _asBool(json['heartbeat_fresh']),
      backgroundEnabled: online && _asBool(json['background_enabled']),
      backgroundLease: online && mode == DriverAvailabilityMode.background
          ? lease
          : null,
      backgroundExpiresAt: online && mode == DriverAvailabilityMode.background
          ? backgroundExpiry
          : null,
      message: _nullableString(json['message']),
    );
  }

  // ==============================================
  // SESSION VALIDATION
  // ==============================================

  bool get hasSession => sessionId != null && sessionId!.isNotEmpty;

  bool get hasValidSession =>
      online &&
      driverId > 0 &&
      hasSession &&
      serverTime > 0 &&
      (platform == 'android' || platform == 'ios') &&
      availabilityMode != DriverAvailabilityMode.offline;

  bool get isAndroidSession => hasValidSession && platform == 'android';

  bool get isIOSSession => hasValidSession && platform == 'ios';

  bool get isHeartbeatMode =>
      availabilityMode == DriverAvailabilityMode.heartbeat;

  bool get isBackgroundMode =>
      availabilityMode == DriverAvailabilityMode.background;

  bool get hasActiveRide => activeRideId != null || activeRideIds.isNotEmpty;

  bool belongsToSession(String expectedSessionId) {
    return hasSession && sessionId == expectedSessionId;
  }

  // ==============================================
  // SERVER TIME ESTIMATION
  // ==============================================

  int get estimatedServerTime {
    return serverTime + _elapsed.elapsed.inSeconds;
  }

  // ==============================================
  // HEARTBEAT EXPIRY
  // ==============================================

  int get heartbeatExpiresAt => lastHeartbeat + heartbeatTimeout;

  int get heartbeatRemainingSeconds {
    if (!hasValidSession || !isHeartbeatMode || lastHeartbeat <= 0) {
      return 0;
    }

    final remaining = heartbeatExpiresAt - estimatedServerTime;

    return remaining > 0 ? remaining : 0;
  }

  bool get isHeartbeatExpired => heartbeatRemainingSeconds <= 0;

  // ==============================================
  // BACKGROUND LEASE EXPIRY
  // ==============================================

  int get backgroundRemainingSeconds {
    if (!hasValidSession ||
        !isIOSSession ||
        !isBackgroundMode ||
        backgroundExpiresAt == null) {
      return 0;
    }

    final remaining = backgroundExpiresAt! - estimatedServerTime;

    return remaining > 0 ? remaining : 0;
  }

  bool get hasValidBackgroundLease =>
      isIOSSession &&
      isBackgroundMode &&
      backgroundEnabled &&
      backgroundRemainingSeconds > 0;

  bool get isBackgroundLeaseExpired => backgroundRemainingSeconds <= 0;

  // ==============================================
  // EFFECTIVE AVAILABILITY
  // ==============================================

  bool get isSessionExpired {
    if (!hasValidSession) return true;

    switch (availabilityMode) {
      case DriverAvailabilityMode.offline:
        return true;

      case DriverAvailabilityMode.heartbeat:
        return !heartbeatFresh || isHeartbeatExpired;

      case DriverAvailabilityMode.background:
        return !hasValidBackgroundLease;
    }
  }

  bool get isOnline => hasValidSession && !isSessionExpired;

  bool get isOffline => !isOnline;

  bool get isBusy => busy || hasActiveRide;

  bool get canReceiveRides => isOnline && !isBusy && availableForRides;

  // ==============================================
  // DISPLAY HELPERS
  // ==============================================

  String get statusLabel {
    if (isBusy) return 'Busy';
    if (!isOnline) return 'Offline';

    if (isBackgroundMode) {
      return 'Background online';
    }

    return 'Online';
  }

  String get statusDescription {
    if (isBusy) {
      return 'You have an active ride.';
    }

    if (!isOnline) {
      return 'Go online to receive ride requests.';
    }

    if (isBackgroundMode) {
      return 'Background availability is active.';
    }

    if (isAndroidSession) {
      return 'You are available for ride requests.';
    }

    return 'You are online and ready for rides.';
  }

  String get backgroundCountdown {
    final seconds = backgroundRemainingSeconds;

    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${remainder.toString().padLeft(2, '0')}';
  }

  DateTime? get onlineSinceDateTime => _epochToDateTime(onlineSince);

  DateTime? get lastHeartbeatDateTime => _epochToDateTime(lastHeartbeat);

  DateTime? get backgroundExpiryDateTime =>
      _epochToDateTime(backgroundExpiresAt);

  // ==============================================
  // JSON SERIALIZATION
  // ==============================================

  Map<String, dynamic> toJson() {
    return {
      'driver_id': driverId,
      'session_id': sessionId,
      'platform': platform,
      'online': online,
      'busy': busy,
      'available_for_rides': availableForRides,
      'state': state,
      'active_ride_id': activeRideId,
      'active_ride_ids': activeRideIds,
      'last_heartbeat': lastHeartbeat,
      'online_since': onlineSince,
      'heartbeat_timeout': heartbeatTimeout,
      'server_time': serverTime,
      'availability_mode': availabilityMode.name,
      'heartbeat_fresh': heartbeatFresh,
      'background_enabled': backgroundEnabled,
      'background_lease': backgroundLease?.toJson(),
      'background_expires_at': backgroundExpiresAt,
      'message': message,
    };
  }

  // ==============================================
  // PARSING HELPERS
  // ==============================================

  static DriverAvailabilityMode _parseMode(dynamic value) {
    switch (value?.toString().toLowerCase()) {
      case 'heartbeat':
        return DriverAvailabilityMode.heartbeat;

      case 'background':
        return DriverAvailabilityMode.background;

      default:
        return DriverAvailabilityMode.offline;
    }
  }

  static int _asInt(dynamic value) {
    if (value is int) return value;

    if (value is num && value.isFinite) {
      return value.toInt();
    }

    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static int? _positiveInt(dynamic value) {
    final number = _asInt(value);

    return number > 0 ? number : null;
  }

  static bool _asBool(dynamic value) {
    if (value is bool) return value;

    final normalized = value?.toString().toLowerCase();

    return normalized == 'true' || normalized == '1';
  }

  static String? _nullableString(dynamic value) {
    if (value == null) return null;

    final text = value.toString().trim();

    if (text.isEmpty || text == 'null') {
      return null;
    }

    return text;
  }

  static DateTime? _epochToDateTime(int? value) {
    if (value == null || value <= 0) {
      return null;
    }

    return DateTime.fromMillisecondsSinceEpoch(value * 1000);
  }
}

// ================================================
// IOS BACKGROUND LEASE MODEL
// ================================================

class DriverBackgroundLeaseModel {
  final int driverId;
  final String? platform;

  final int leaseStartedAt;
  final int leaseExpiresAt;
  final int secondsRemaining;

  const DriverBackgroundLeaseModel({
    required this.driverId,
    required this.platform,
    required this.leaseStartedAt,
    required this.leaseExpiresAt,
    required this.secondsRemaining,
  });

  factory DriverBackgroundLeaseModel.fromJson(Map<String, dynamic> json) {
    return DriverBackgroundLeaseModel(
      driverId: DriverAvailabilitySessionModel._asInt(json['driver_id']),
      platform: DriverAvailabilitySessionModel._nullableString(
        json['platform'],
      ),
      leaseStartedAt: DriverAvailabilitySessionModel._asInt(
        json['lease_started_at'],
      ),
      leaseExpiresAt: DriverAvailabilitySessionModel._asInt(
        json['lease_expires_at'],
      ),
      secondsRemaining: DriverAvailabilitySessionModel._asInt(
        json['seconds_remaining'],
      ),
    );
  }

  int get durationSeconds {
    final duration = leaseExpiresAt - leaseStartedAt;

    return duration > 0 ? duration : 0;
  }

  bool get isValid {
    return driverId > 0 &&
        platform == 'ios' &&
        leaseStartedAt > 0 &&
        leaseExpiresAt > leaseStartedAt &&
        durationSeconds <= 300;
  }

  DateTime? get startedAtDateTime =>
      DriverAvailabilitySessionModel._epochToDateTime(leaseStartedAt);

  DateTime? get expiresAtDateTime =>
      DriverAvailabilitySessionModel._epochToDateTime(leaseExpiresAt);

  Map<String, dynamic> toJson() {
    return {
      'driver_id': driverId,
      'platform': platform,
      'lease_started_at': leaseStartedAt,
      'lease_expires_at': leaseExpiresAt,
      'seconds_remaining': secondsRemaining,
    };
  }
}
