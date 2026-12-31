import 'package:latlong2/latlong.dart';

import '../core/config/app_config.dart';

class LocationService {
  LocationService._();

  static const Distance _distance = Distance();

  static LatLng get campusCenter {
    return const LatLng(AppConfig.campusLatitude, AppConfig.campusLongitude);
  }

  static double distanceBetween({
    required double startLatitude,
    required double startLongitude,
    required double endLatitude,
    required double endLongitude,
  }) {
    final start = LatLng(startLatitude, startLongitude);

    final end = LatLng(endLatitude, endLongitude);

    return _distance.as(LengthUnit.Kilometer, start, end);
  }

  static double distanceFromCampus({
    required double latitude,
    required double longitude,
  }) {
    return distanceBetween(
      startLatitude: AppConfig.campusLatitude,
      startLongitude: AppConfig.campusLongitude,
      endLatitude: latitude,
      endLongitude: longitude,
    );
  }
}
