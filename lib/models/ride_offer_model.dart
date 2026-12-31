import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'ride_model.dart';

class RideOfferModel {
  static const int maxOfferDuration = 30;

  final RideModel ride;

  final String passengerName;

  final LatLng? pickupPosition;
  final LatLng? dropPosition;

  final int offeredAt;
  final int expiresAt;
  final int serverTime;
  final int secondsRemaining;

  final DateTime receivedAt;

  // SECURE SESSION OWNERSHIP

  final String? sessionId;

  // MONOTONIC COUNTDOWN

  final Stopwatch _countdown;

  RideOfferModel({
    required this.ride,
    required this.passengerName,
    required this.pickupPosition,
    required this.dropPosition,
    required this.offeredAt,
    required this.expiresAt,
    required this.serverTime,
    required this.secondsRemaining,
    required this.receivedAt,
    this.sessionId,
  }) : _countdown = Stopwatch()..start();

  // PARSE DISPATCH API RESPONSE

  factory RideOfferModel.fromJson(
    Map<String, dynamic> json, {
    required int serverTime,
    String? sessionId,
  }) {
    if (serverTime <= 0) {
      throw const FormatException('Invalid dispatch server time.');
    }

    if (sessionId != null && !_isValidSessionId(sessionId)) {
      throw const FormatException('Invalid availability session.');
    }

    final responseSessionId = json['session_id'];

    if (responseSessionId != null) {
      if (responseSessionId is! String ||
          !_isValidSessionId(responseSessionId) ||
          responseSessionId != sessionId) {
        throw const FormatException('Ride offer session mismatch.');
      }
    }

    final rawRide = json['ride'];

    if (rawRide is! Map) {
      throw const FormatException('Invalid incoming ride information.');
    }

    final rideData = Map<String, dynamic>.from(rawRide);

    final ride = RideModel.fromJson(rideData);

    if (ride.id <= 0) {
      throw const FormatException('Invalid incoming ride ID.');
    }

    if (json.containsKey('ride_id') && _toInt(json['ride_id']) != ride.id) {
      throw const FormatException('Incoming ride ID mismatch.');
    }

    // VALIDATE OFFER TIMESTAMPS

    final offeredAt = _toInt(json['offered_at']) ?? 0;

    final expiresAt = _toInt(json['expires_at']) ?? 0;

    if (offeredAt <= 0 ||
        expiresAt <= offeredAt ||
        offeredAt > serverTime ||
        expiresAt - offeredAt > maxOfferDuration) {
      throw const FormatException('Invalid ride offer timestamps.');
    }

    // NEVER EXTEND SERVER OFFER EXPIRY

    final serverRemaining = expiresAt - serverTime;

    final reportedRemaining =
        _toInt(json['seconds_remaining']) ?? serverRemaining;

    final safeRemaining = math
        .min(reportedRemaining, serverRemaining)
        .clamp(0, maxOfferDuration)
        .toInt();

    final passengerName = rideData['passenger_name']?.toString().trim();

    return RideOfferModel(
      ride: ride,

      passengerName: passengerName == null || passengerName.isEmpty
          ? 'Veygo Passenger'
          : passengerName,

      pickupPosition: _parsePosition(
        rideData['pickup_lat'],
        rideData['pickup_lng'],
      ),

      dropPosition: _parsePosition(rideData['drop_lat'], rideData['drop_lng']),

      offeredAt: offeredAt,

      expiresAt: expiresAt,

      serverTime: serverTime,

      secondsRemaining: safeRemaining,

      receivedAt: DateTime.now(),

      sessionId: sessionId,
    );
  }

  // RIDE IDENTIFICATION

  int get rideId => ride.id;

  String get displayId => ride.displayId;

  String get offerKey => '$rideId:$offeredAt:$expiresAt';

  // SESSION VALIDATION

  bool get hasSecureSession =>
      sessionId != null && _isValidSessionId(sessionId!);

  bool get isLegacyOffer => sessionId == null;

  bool belongsToSession(String? currentSessionId) {
    if (!hasSecureSession ||
        currentSessionId == null ||
        !_isValidSessionId(currentSessionId)) {
      return false;
    }

    return sessionId == currentSessionId;
  }

  bool isValidForSession(String? currentSessionId) {
    return !isExpired && belongsToSession(currentSessionId);
  }

  bool isSameOffer(RideOfferModel other) {
    return rideId == other.rideId &&
        offeredAt == other.offeredAt &&
        expiresAt == other.expiresAt &&
        sessionId == other.sessionId;
  }

  // COUNTDOWN

  int get offerDurationSeconds => expiresAt - offeredAt;

  int get _safeInitialSeconds {
    return math
        .min(secondsRemaining, expiresAt - serverTime)
        .clamp(0, maxOfferDuration)
        .toInt();
  }

  DateTime get localDeadline =>
      receivedAt.add(Duration(seconds: _safeInitialSeconds));

  int get remainingMilliseconds {
    final initialMilliseconds = _safeInitialSeconds * 1000;

    final remaining = initialMilliseconds - _countdown.elapsedMilliseconds;

    return math.max(0, remaining);
  }

  int get remainingSeconds {
    final milliseconds = remainingMilliseconds;

    if (milliseconds <= 0) {
      return 0;
    }

    return (milliseconds / 1000).ceil();
  }

  bool get isExpired => remainingMilliseconds <= 0;

  int get estimatedServerTime => serverTime + _countdown.elapsed.inSeconds;

  double get countdownProgress {
    if (offerDurationSeconds <= 0) {
      return 0.0;
    }

    final totalMilliseconds = offerDurationSeconds * 1000;

    return (remainingMilliseconds / totalMilliseconds)
        .clamp(0.0, 1.0)
        .toDouble();
  }

  // RIDE INFORMATION

  String get pickup => ride.pickup;

  String get drop => ride.drop;

  String get vehicle => ride.vehicle;

  int get passengers => ride.passengers;

  double get fare => ride.finalFare ?? ride.estimatedFare;

  double? get distanceKm => ride.distanceKm;

  // DISTANCE BETWEEN DRIVER AND PICKUP

  double? distanceFromDriver(LatLng? driverPosition) {
    if (driverPosition == null || pickupPosition == null) {
      return null;
    }

    if (!driverPosition.latitude.isFinite ||
        !driverPosition.longitude.isFinite ||
        driverPosition.latitude < -90 ||
        driverPosition.latitude > 90 ||
        driverPosition.longitude < -180 ||
        driverPosition.longitude > 180) {
      return null;
    }

    const distance = Distance();

    final result = distance.as(
      LengthUnit.Kilometer,
      driverPosition,
      pickupPosition!,
    );

    if (!result.isFinite || result < 0) {
      return null;
    }

    return result;
  }

  String pickupDistanceLabel(LatLng? driverPosition) {
    final distanceKm = distanceFromDriver(driverPosition);

    if (distanceKm == null) {
      return 'Distance unavailable';
    }

    if (distanceKm < 1) {
      return '${(distanceKm * 1000).round()} m away';
    }

    return '${distanceKm.toStringAsFixed(1)} km away';
  }

  // SAFE SESSION ID VALIDATION

  static bool _isValidSessionId(String value) {
    return value.length == 64 && RegExp(r'^[a-f0-9]{64}$').hasMatch(value);
  }

  // SAFE GPS COORDINATE PARSING

  static LatLng? _parsePosition(dynamic rawLatitude, dynamic rawLongitude) {
    final latitude = _toDouble(rawLatitude);

    final longitude = _toDouble(rawLongitude);

    if (latitude == null ||
        longitude == null ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180 ||
        (latitude == 0 && longitude == 0)) {
      return null;
    }

    return LatLng(latitude, longitude);
  }

  // SAFE INTEGER PARSING

  static int? _toInt(dynamic value) {
    if (value == null) return null;

    if (value is int) return value;

    if (value is num && value.isFinite && value == value.truncate()) {
      return value.toInt();
    }

    return int.tryParse(value.toString().trim());
  }

  // SAFE DOUBLE PARSING

  static double? _toDouble(dynamic value) {
    if (value == null) return null;

    if (value is num) {
      return value.toDouble();
    }

    return double.tryParse(value.toString().trim());
  }
}
