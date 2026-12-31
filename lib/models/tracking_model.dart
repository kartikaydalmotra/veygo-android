class TrackingModel {
  double? etaDistanceKm;
  int? etaMinutes;
  String? etaTarget;
  final int rideId;
  final double latitude;
  final double longitude;
  final String status;
  final String? updatedAt;

  final double? accuracy;
  final int? ageSeconds;
  final bool stale;
  final bool active;
  final bool available;

  TrackingModel({
    required this.rideId,
    required this.latitude,
    required this.longitude,
    required this.status,
    this.updatedAt,
    this.accuracy,
    this.ageSeconds,
    this.stale = false,
    this.active = false,
    this.available = false,
  });

  factory TrackingModel.fromJson(
    Map<String, dynamic> json, {
    int fallbackRideId = 0,
  }) {
    final location = json['location'] is Map
        ? Map<String, dynamic>.from(json['location'])
        : json;

    return TrackingModel(
      rideId: _toInt(
        json['ride_id'] ?? json['booking_id'] ?? json['id'],
        fallback: fallbackRideId,
      ),
      latitude: _toDouble(location['latitude'] ?? location['lat']),
      longitude: _toDouble(
        location['longitude'] ?? location['lng'] ?? location['lon'],
      ),
      status: (json['status'] ?? '').toString(),
      updatedAt: (json['updated_at'] ?? location['updated_at'])?.toString(),
      accuracy: _toNullableDouble(json['accuracy'] ?? location['accuracy']),
      ageSeconds: _toNullableInt(
        json['age_seconds'] ?? location['age_seconds'],
      ),
      stale: _toBool(json['stale']),
      active: _toBool(json['active']),
      available: _toBool(json['available']),
    );
  }

  bool get hasCoordinates {
    return active &&
        available &&
        !stale &&
        ageSeconds != null &&
        ageSeconds! >= 0 &&
        ageSeconds! <= 30 &&
        accuracy != null &&
        accuracy!.isFinite &&
        accuracy! >= 0 &&
        accuracy! <= 100 &&
        latitude.isFinite &&
        longitude.isFinite &&
        latitude >= 31.62 &&
        latitude <= 31.66 &&
        longitude >= 74.79 &&
        longitude <= 74.86;
  }

  static int _toInt(dynamic value, {int fallback = 0}) {
    if (value is int) return value;

    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  static int? _toNullableInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;

    return int.tryParse(value.toString());
  }

  static double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();

    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  static double? _toNullableDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();

    return double.tryParse(value.toString());
  }

  static bool _toBool(dynamic value) {
    if (value is bool) return value;

    if (value is num) {
      return value != 0;
    }

    if (value is String) {
      return value == '1' || value.toLowerCase() == 'true';
    }

    return false;
  }
}
