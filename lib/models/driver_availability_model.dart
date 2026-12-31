class DriverAvailabilityModel {
  final int driverId;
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
  final String message;

  const DriverAvailabilityModel({
    required this.driverId,
    required this.online,
    required this.busy,
    required this.availableForRides,
    required this.state,
    required this.activeRideId,
    required this.activeRideIds,
    required this.lastHeartbeat,
    required this.onlineSince,
    required this.heartbeatTimeout,
    required this.serverTime,
    required this.message,
  });

  // DEFAULT OFFLINE STATE

  factory DriverAvailabilityModel.offline() {
    return const DriverAvailabilityModel(
      driverId: 0,
      online: false,
      busy: false,
      availableForRides: false,
      state: 'offline',
      activeRideId: null,
      activeRideIds: [],
      lastHeartbeat: 0,
      onlineSince: null,
      heartbeatTimeout: 30,
      serverTime: 0,
      message: 'You are offline.',
    );
  }

  // PARSE WORDPRESS API RESPONSE

  factory DriverAvailabilityModel.fromJson(Map<String, dynamic> json) {
    final activeRideIds = <int>[];

    final rawIds = json['active_ride_ids'];

    if (rawIds is List) {
      for (final item in rawIds) {
        final id = _toInt(item);

        if (id != null && id > 0) {
          activeRideIds.add(id);
        }
      }
    }

    final rawActiveRideId = _toInt(json['active_ride_id']);

    final activeRideId = rawActiveRideId != null && rawActiveRideId > 0
        ? rawActiveRideId
        : activeRideIds.isNotEmpty
        ? activeRideIds.first
        : null;

    final online = _toBool(json['online']);

    final busy =
        _toBool(json['busy']) ||
        activeRideId != null ||
        activeRideIds.isNotEmpty;

    final availableForRides =
        online && !busy && _toBool(json['available_for_rides']);

    return DriverAvailabilityModel(
      driverId: _toInt(json['driver_id']) ?? 0,

      online: online,

      busy: busy,

      availableForRides: availableForRides,

      state: busy
          ? 'busy'
          : online
          ? 'online'
          : 'offline',

      activeRideId: activeRideId,

      activeRideIds: List<int>.unmodifiable(activeRideIds),

      lastHeartbeat: _toInt(json['last_heartbeat']) ?? 0,

      onlineSince: _toInt(json['online_since']),

      heartbeatTimeout: _toInt(json['heartbeat_timeout']) ?? 30,

      serverTime: _toInt(json['server_time']) ?? 0,

      message: json['message']?.toString() ?? '',
    );
  }

  // AVAILABILITY HELPERS

  bool get isOffline => !online;

  bool get isOnline => online;

  bool get isBusy => busy;

  bool get hasActiveRide => activeRideId != null || activeRideIds.isNotEmpty;

  bool get canReceiveRides => online && !busy && availableForRides;

  // DASHBOARD STATUS LABEL

  String get statusLabel {
    if (busy) {
      return 'Ride in progress';
    }

    if (online) {
      return "You're online";
    }

    return "You're offline";
  }

  // DASHBOARD STATUS DESCRIPTION

  String get statusDescription {
    if (busy) {
      return 'Complete your current ride to receive new requests.';
    }

    if (online) {
      return 'Waiting for passenger requests.';
    }

    return 'Go online to start receiving rides.';
  }

  // CONVERT API TIMESTAMP TO LOCAL TIME

  DateTime? get onlineSinceDateTime {
    if (onlineSince == null || onlineSince! <= 0) {
      return null;
    }

    return DateTime.fromMillisecondsSinceEpoch(
      onlineSince! * 1000,
      isUtc: true,
    ).toLocal();
  }

  DateTime? get lastHeartbeatDateTime {
    if (lastHeartbeat <= 0) {
      return null;
    }

    return DateTime.fromMillisecondsSinceEpoch(
      lastHeartbeat * 1000,
      isUtc: true,
    ).toLocal();
  }

  // CONVERT TO JSON

  Map<String, dynamic> toJson() {
    return {
      'driver_id': driverId,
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
      'message': message,
    };
  }

  // SAFE INTEGER CONVERSION

  static int? _toInt(dynamic value) {
    if (value == null) {
      return null;
    }

    if (value is int) {
      return value;
    }

    if (value is num) {
      if (!value.isFinite) return null;

      return value.toInt();
    }

    return int.tryParse(value.toString());
  }

  // SAFE BOOLEAN CONVERSION

  static bool _toBool(dynamic value) {
    if (value is bool) {
      return value;
    }

    if (value is num) {
      return value == 1;
    }

    if (value is String) {
      final normalized = value.trim().toLowerCase();

      return normalized == 'true' || normalized == '1' || normalized == 'yes';
    }

    return false;
  }
}
