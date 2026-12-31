import 'package:latlong2/latlong.dart';

import '../core/utils/ride_id_formatter.dart';
import '../services/campus_location_service.dart';

class RideModel {
  final int id;
  final LatLng? pickupPoint;
  final LatLng? dropPoint;
  final String pickup;
  final String drop;
  final String vehicle;
  final int passengers;
  final String status;
  final String paymentMethod;
  final String paymentStatus;
  final int reservedFarePaise;
  final int paidFarePaise;

  bool get isWalletPayment => paymentMethod == 'wallet';

  String get paymentLabel {
    if (paymentMethod == 'cash') {
      return 'Cash payment';
    }

    if (!isWalletPayment) {
      return 'Payment information unavailable';
    }

    switch (paymentStatus) {
      case 'reserved':
        return 'Wallet reserved - do not collect cash';
      case 'paid':
        return 'Paid by wallet';
      case 'released':
        return 'Wallet reservation released';
      default:
        return 'Wallet payment - verify status';
    }
  }

  final double estimatedFare;
  final double? finalFare;
  final double? distanceKm;
  final String bookingTime;
  final String? scheduledTime;
  final int? driverId;
  final String? driverName;

  const RideModel({
    required this.id,
    this.pickupPoint,
    this.dropPoint,
    required this.pickup,
    required this.drop,
    required this.vehicle,
    this.passengers = 1,
    this.status = 'pending',
    this.paymentMethod = 'unknown',
    this.paymentStatus = 'unknown',
    this.reservedFarePaise = 0,
    this.paidFarePaise = 0,
    this.estimatedFare = 0,
    this.finalFare,
    this.distanceKm,
    this.bookingTime = '',
    this.scheduledTime,
    this.driverId,
    this.driverName,
  });

  String get displayId => RideIdFormatter.format(id);

  factory RideModel.fromJson(Map<String, dynamic> json) {
    return RideModel(
      paymentMethod: _toString(json['payment_method'], fallback: 'unknown'),
      paymentStatus: _toString(json['payment_status'], fallback: 'unknown'),
      reservedFarePaise: _toInt(json['reserved_fare_paise']),
      paidFarePaise: _toInt(json['paid_fare_paise']),
      pickupPoint: _point(json, "pickup"),
      dropPoint: _point(json, "drop"),
      id: _toInt(json['id'] ?? json['booking_id']),
      pickup: _locationName(
        json['pickup'] ??
            json['pickup_name'] ??
            json['pickup_location'] ??
            json['pickup_address'],
      ),
      drop: _locationName(
        json['drop'] ??
            json['drop_name'] ??
            json['drop_location'] ??
            json['drop_address'],
      ),
      vehicle: _toString(
        json['vehicle'] ?? json['vehicle_type'],
        fallback: 'bike',
      ),
      passengers: _toInt(
        json['passengers'] ?? json['number_of_passengers'],
        fallback: 1,
      ),
      status: _toString(json['status'], fallback: 'pending'),
      estimatedFare: _toDouble(json['estimated_fare'] ?? json['fare']),
      finalFare: _resolveFinalFare(json),
      distanceKm: _nullableDouble(json['distance_km'] ?? json['distance']),
      bookingTime: _toString(json['booking_time'] ?? json['created_at']),
      scheduledTime: (json['scheduled_at'] ?? json['scheduled_time'])
          ?.toString(),
      driverId: (json['driver_id'] ?? json['assigned_driver_id']) == null
          ? null
          : _toInt(json['driver_id'] ?? json['assigned_driver_id']),
      driverName: json['driver_name']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'pickup': pickup,
      'drop': drop,
      'vehicle': vehicle,
      'passengers': passengers,
      'status': status,
      'payment_method': paymentMethod,
      'payment_status': paymentStatus,
      'reserved_fare_paise': reservedFarePaise,
      'paid_fare_paise': paidFarePaise,
      'estimated_fare': estimatedFare,
      'final_fare': finalFare,
      'distance_km': distanceKm,
      'booking_time': bookingTime,
      'scheduled_time': scheduledTime,
      'driver_id': driverId,
      'driver_name': driverName,
    };
  }

  static LatLng? _point(Map<String, dynamic> json, String key) {
    final value = json[key];
    final lat = _nullableDouble(
      json["${key}_lat"] ?? (value is Map ? value["lat"] : null),
    );
    final lng = _nullableDouble(
      json["${key}_lng"] ?? (value is Map ? value["lng"] : null),
    );
    if (lat == null ||
        lng == null ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat.abs() > 90 ||
        lng.abs() > 180) {
      return null;
    }
    return LatLng(lat, lng);
  }

  static String _locationName(dynamic value) {
    if (value is Map) {
      final name = _toString(
        value['name'] ?? value['address'] ?? value['label'],
      );

      if (name.trim().isNotEmpty) {
        return CampusLocationService.cleanLabel(name);
      }

      final lat = _nullableDouble(value['lat'] ?? value['latitude']);

      final lng = _nullableDouble(value['lng'] ?? value['longitude']);

      if (lat != null && lng != null && lat.abs() <= 90 && lng.abs() <= 180) {
        return CampusLocationService.resolve(LatLng(lat, lng));
      }

      return 'Location unavailable';
    }

    return CampusLocationService.cleanLabel(_toString(value));
  }

  static String _toString(dynamic value, {String fallback = ''}) {
    return value?.toString() ?? fallback;
  }

  static int _toInt(dynamic value, {int fallback = 0}) {
    if (value is int) return value;

    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  static double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();

    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  // Completed cash rides use the stored server booking fare
  // when no separate final_fare field is supplied.
  static double? _resolveFinalFare(Map<String, dynamic> json) {
    final explicit = json['final_fare'];

    if (explicit != null) {
      final amount = _nullableDouble(explicit);

      return amount != null && amount.isFinite && amount >= 0 ? amount : null;
    }

    final status = json['status']?.toString().trim().toLowerCase();
    final method = json['payment_method']?.toString().trim().toLowerCase();

    if (status != 'completed' || method != 'cash') {
      return null;
    }

    final amount = _nullableDouble(json['fare']);

    if (amount == null || !amount.isFinite || amount <= 0 || amount > 5000) {
      return null;
    }

    return amount;
  }

  static double? _nullableDouble(dynamic value) {
    if (value == null) return null;

    if (value is num) return value.toDouble();

    return double.tryParse(value.toString());
  }
}
