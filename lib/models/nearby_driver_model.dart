import 'package:latlong2/latlong.dart';

// ==============================================
// NEARBY VEHICLE TYPE
// ==============================================

enum NearbyVehicleType { bike, auto, car }

extension NearbyVehicleTypeExtension on NearbyVehicleType {
  String get label {
    switch (this) {
      case NearbyVehicleType.bike:
        return 'Bike';

      case NearbyVehicleType.auto:
        return 'Auto';

      case NearbyVehicleType.car:
        return 'Car';
    }
  }

  String get value {
    switch (this) {
      case NearbyVehicleType.bike:
        return 'bike';

      case NearbyVehicleType.auto:
        return 'auto';

      case NearbyVehicleType.car:
        return 'car';
    }
  }
}

// ==============================================
// NEARBY DRIVER MODEL
// ==============================================

class NearbyDriverModel {
  final NearbyVehicleType vehicleType;
  final double latitude;
  final double longitude;

  const NearbyDriverModel({
    required this.vehicleType,
    required this.latitude,
    required this.longitude,
  });

  LatLng get position => LatLng(latitude, longitude);

  String get vehicleLabel => vehicleType.label;

  // ==============================================
  // CAMPUS BOUNDARIES
  // ==============================================

  static const double minLatitude = 31.625;
  static const double maxLatitude = 31.650;

  static const double minLongitude = 74.805;
  static const double maxLongitude = 74.840;

  static bool isInsideCampus(double latitude, double longitude) {
    return latitude.isFinite &&
        longitude.isFinite &&
        latitude >= minLatitude &&
        latitude <= maxLatitude &&
        longitude >= minLongitude &&
        longitude <= maxLongitude;
  }

  // ==============================================
  // JSON PARSING
  // ==============================================

  static NearbyVehicleType? parseVehicleType(dynamic value) {
    switch (value?.toString().trim().toLowerCase()) {
      case 'bike':
        return NearbyVehicleType.bike;

      case 'auto':
        return NearbyVehicleType.auto;

      case 'car':
        return NearbyVehicleType.car;

      default:
        return null;
    }
  }

  static double? _parseDouble(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }

    if (value is String) {
      return double.tryParse(value);
    }

    return null;
  }

  static const Set<String> _allowedFields = {
    'vehicle_type',
    'latitude',
    'longitude',
  };

  static bool _isApproximateCoordinate(double value) {
    if (!value.isFinite) {
      return false;
    }

    final scaled = value * 1000;

    return (scaled - scaled.round()).abs() <= 0.0000001;
  }

  factory NearbyDriverModel.fromJson(Map<String, dynamic> json) {
    if (json.length != _allowedFields.length ||
        !json.keys.every(_allowedFields.contains)) {
      throw const FormatException('Unexpected nearby vehicle fields.');
    }

    final vehicle = parseVehicleType(json['vehicle_type']);

    final latitude = _parseDouble(json['latitude']);

    final longitude = _parseDouble(json['longitude']);

    if (vehicle == null ||
        latitude == null ||
        longitude == null ||
        !isInsideCampus(latitude, longitude) ||
        !_isApproximateCoordinate(latitude) ||
        !_isApproximateCoordinate(longitude)) {
      throw const FormatException('Invalid nearby vehicle information.');
    }

    return NearbyDriverModel(
      vehicleType: vehicle,
      latitude: latitude,
      longitude: longitude,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'vehicle_type': vehicleType.value,
      'latitude': latitude,
      'longitude': longitude,
    };
  }
}

// ==============================================
// NEARBY DRIVER SNAPSHOT
// ==============================================

class NearbyDriversSnapshot {
  final List<NearbyDriverModel> drivers;

  final int serverTime;

  final int refreshAfterSeconds;

  final bool approximateLocations;

  final DateTime receivedAt;

  NearbyDriversSnapshot({
    required List<NearbyDriverModel> drivers,
    required this.serverTime,
    required this.refreshAfterSeconds,
    required this.approximateLocations,
    required this.receivedAt,
  }) : drivers = List.unmodifiable(drivers);

  int get total => drivers.length;

  int get bikeCount => drivers
      .where((driver) => driver.vehicleType == NearbyVehicleType.bike)
      .length;

  int get autoCount => drivers
      .where((driver) => driver.vehicleType == NearbyVehicleType.auto)
      .length;

  int get carCount => drivers
      .where((driver) => driver.vehicleType == NearbyVehicleType.car)
      .length;

  bool get hasDrivers => drivers.isNotEmpty;

  Duration get refreshInterval => Duration(seconds: refreshAfterSeconds);

  bool get isStale {
    final age = DateTime.now().difference(receivedAt);

    return age.isNegative || age >= const Duration(seconds: 30);
  }

  List<NearbyDriverModel> driversFor(NearbyVehicleType vehicleType) {
    return List.unmodifiable(
      drivers.where((driver) => driver.vehicleType == vehicleType),
    );
  }

  // ==============================================
  // SNAPSHOT JSON PARSING
  // ==============================================

  static const Set<String> _allowedSnapshotFields = {
    'success',
    'drivers',
    'total',
    'vehicle_counts',
    'approximate_locations',
    'server_time',
    'refresh_after',
  };

  static const Set<String> _allowedCountFields = {'bike', 'auto', 'car'};

  factory NearbyDriversSnapshot.fromJson(Map<String, dynamic> json) {
    if (json.length != _allowedSnapshotFields.length ||
        !json.keys.every(_allowedSnapshotFields.contains)) {
      throw const FormatException('Unexpected nearby drivers response fields.');
    }

    if (json['success'] != true ||
        json['approximate_locations'] != true ||
        json['drivers'] is! List) {
      throw const FormatException('Invalid nearby drivers response.');
    }

    final rawDrivers = json['drivers'] as List;

    final drivers = <NearbyDriverModel>[];

    if (rawDrivers.length > 100) {
      throw const FormatException('Nearby drivers response exceeds limit.');
    }

    for (final item in rawDrivers) {
      if (item is! Map) {
        throw const FormatException('Invalid nearby driver record.');
      }

      drivers.add(NearbyDriverModel.fromJson(Map<String, dynamic>.from(item)));
    }

    final serverTime = json['server_time'];
    final refreshAfter = json['refresh_after'];
    final total = json['total'];
    final counts = json['vehicle_counts'];

    if (serverTime is! int ||
        serverTime <= 0 ||
        refreshAfter is! int ||
        refreshAfter < 10 ||
        refreshAfter > 30 ||
        total is! int ||
        total != drivers.length) {
      throw const FormatException('Invalid nearby drivers metadata.');
    }

    if (counts is! Map ||
        counts.length != _allowedCountFields.length ||
        !counts.keys.every(_allowedCountFields.contains)) {
      throw const FormatException('Invalid nearby vehicle counts.');
    }

    for (final type in NearbyVehicleType.values) {
      final expected = drivers
          .where((driver) => driver.vehicleType == type)
          .length;

      final actual = counts[type.value];

      if (actual is! int || actual != expected) {
        throw const FormatException('Inconsistent nearby vehicle counts.');
      }
    }

    return NearbyDriversSnapshot(
      drivers: drivers,
      serverTime: serverTime,
      refreshAfterSeconds: refreshAfter,
      approximateLocations: true,
      receivedAt: DateTime.now(),
    );
  }
}
