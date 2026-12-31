import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

class CurrentLocationService {
  CurrentLocationService._();

  // GNDU service area.
  static const double minLatitude = 31.625;
  static const double maxLatitude = 31.650;
  static const double minLongitude = 74.805;
  static const double maxLongitude = 74.840;

  // GPS quality requirements.
  static const double maxAccuracyMeters = 50;
  static const Duration maxLocationAge = Duration(seconds: 30);

  static const Duration locationTimeout = Duration(seconds: 20);

  // Prevent duplicate simultaneous GPS requests.
  static Future<LatLng>? _pendingRequest;

  // ============================================
  // CAMPUS VALIDATION
  // ============================================

  static bool isInsideCampus(LatLng point) {
    return point.latitude.isFinite &&
        point.longitude.isFinite &&
        point.latitude >= minLatitude &&
        point.latitude <= maxLatitude &&
        point.longitude >= minLongitude &&
        point.longitude <= maxLongitude;
  }

  // ============================================
  // PUBLIC GPS METHOD
  // ============================================

  static Future<LatLng> getCurrentCampusLocation() {
    return _pendingRequest ??= _requestLocation().whenComplete(() {
      _pendingRequest = null;
    });
  }

  // ============================================
  // LOCATION PERMISSIONS
  // ============================================

  static Future<void> _checkPermissions() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();

    if (!serviceEnabled) {
      throw Exception(
        'Your phone location is turned off. '
        'Enable GPS and try again.',
      );
    }

    var permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.deniedForever) {
      throw Exception(
        'Location permission is permanently denied. '
        'Enable location access from your phone Settings.',
      );
    }

    if (permission != LocationPermission.whileInUse &&
        permission != LocationPermission.always) {
      throw Exception(
        'Location permission was not granted. '
        'Allow location access or choose a point manually.',
      );
    }
  }

  // ============================================
  // GPS REQUEST
  // ============================================

  static Future<LatLng> _requestLocation() async {
    await _checkPermissions();

    late final Position position;

    try {
      position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: locationTimeout,
        ),
      );
    } on TimeoutException {
      throw Exception(
        'Unable to detect your location in time. '
        'Try again in an open area or select a point manually.',
      );
    } on LocationServiceDisabledException {
      throw Exception(
        'Your phone location was turned off. '
        'Enable GPS and try again.',
      );
    } on PermissionDeniedException {
      throw Exception(
        'Location permission is unavailable. '
        'Check your phone Settings.',
      );
    }

    // Reject invalid coordinates.
    if (!position.latitude.isFinite ||
        !position.longitude.isFinite ||
        position.latitude.abs() > 90 ||
        position.longitude.abs() > 180) {
      throw Exception('Invalid GPS location received. Please try again.');
    }

    // Reject unreliable GPS readings.
    if (!position.accuracy.isFinite ||
        position.accuracy <= 0 ||
        position.accuracy > maxAccuracyMeters) {
      throw Exception(
        'Your GPS location is not accurate enough. '
        'Move to an open area or adjust the map manually.',
      );
    }

    // Reject stale or significantly future-dated readings.
    final age = DateTime.now().difference(position.timestamp);

    if (age > maxLocationAge || age < const Duration(seconds: -5)) {
      throw Exception(
        'An outdated or invalid GPS reading was received. '
        'Please try again.',
      );
    }

    final point = LatLng(position.latitude, position.longitude);

    // Validate service area.
    if (!isInsideCampus(point)) {
      throw Exception(
        'Your current location is outside the GNDU '
        'service area. Please select a pickup point '
        'inside the service area.',
      );
    }

    return point;
  }
}
