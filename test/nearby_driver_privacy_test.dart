import 'package:flutter_test/flutter_test.dart';

import 'package:veygo_ride/models/nearby_driver_model.dart';

Map<String, dynamic> vehicle() {
  return {'vehicle_type': 'bike', 'latitude': 31.638, 'longitude': 74.820};
}

Map<String, dynamic> snapshot() {
  return {
    'success': true,
    'drivers': [vehicle()],
    'total': 1,
    'vehicle_counts': {'bike': 1, 'auto': 0, 'car': 0},
    'approximate_locations': true,
    'server_time': 1800000000,
    'refresh_after': 15,
  };
}

void main() {
  group('Veygo nearby vehicle privacy', () {
    test('01 Valid approximate vehicle accepted', () {
      final result = NearbyDriverModel.fromJson(vehicle());

      expect(result.vehicleType, NearbyVehicleType.bike);
      expect(result.latitude, 31.638);
      expect(result.longitude, 74.820);
    });

    test('02 Driver ID rejected', () {
      final data = vehicle()..['driver_id'] = 2;

      expect(() => NearbyDriverModel.fromJson(data), throwsFormatException);
    });

    test('03 Driver name rejected', () {
      final data = vehicle()..['driver_name'] = 'Test Driver';

      expect(() => NearbyDriverModel.fromJson(data), throwsFormatException);
    });

    test('04 Phone number rejected', () {
      final data = vehicle()..['phone'] = 'test';

      expect(() => NearbyDriverModel.fromJson(data), throwsFormatException);
    });

    test('05 Session ID rejected', () {
      final data = vehicle()..['session_id'] = 'test';

      expect(() => NearbyDriverModel.fromJson(data), throwsFormatException);
    });

    test('06 Session hash rejected', () {
      final data = vehicle()..['session_hash'] = 'test';

      expect(() => NearbyDriverModel.fromJson(data), throwsFormatException);
    });

    test('07 Update timestamp rejected', () {
      final data = vehicle()..['updated_at'] = 1800000000;

      expect(() => NearbyDriverModel.fromJson(data), throwsFormatException);
    });

    test('08 Excessive latitude precision rejected', () {
      final data = vehicle()..['latitude'] = 31.638247;

      expect(() => NearbyDriverModel.fromJson(data), throwsFormatException);
    });

    test('09 Excessive longitude precision rejected', () {
      final data = vehicle()..['longitude'] = 74.820193;

      expect(() => NearbyDriverModel.fromJson(data), throwsFormatException);
    });

    test('10 Outside campus coordinates rejected', () {
      final data = vehicle()..['latitude'] = 31.670;

      expect(() => NearbyDriverModel.fromJson(data), throwsFormatException);
    });

    test('11 Invalid vehicle type rejected', () {
      final data = vehicle()..['vehicle_type'] = 'truck';

      expect(() => NearbyDriverModel.fromJson(data), throwsFormatException);
    });

    test('12 Missing coordinate rejected', () {
      final data = vehicle()..remove('latitude');

      expect(() => NearbyDriverModel.fromJson(data), throwsFormatException);
    });

    test('13 Non-finite coordinate rejected', () {
      final data = vehicle()..['latitude'] = double.nan;

      expect(() => NearbyDriverModel.fromJson(data), throwsFormatException);
    });

    test('14 Valid snapshot accepted', () {
      final result = NearbyDriversSnapshot.fromJson(snapshot());

      expect(result.total, 1);
      expect(result.bikeCount, 1);
      expect(result.autoCount, 0);
      expect(result.carCount, 0);
      expect(result.approximateLocations, isTrue);
    });

    test('15 Unexpected snapshot field rejected', () {
      final data = snapshot()..['driver_ids'] = [2];

      expect(() => NearbyDriversSnapshot.fromJson(data), throwsFormatException);
    });

    test('16 Exact-location snapshot rejected', () {
      final data = snapshot()..['approximate_locations'] = false;

      expect(() => NearbyDriversSnapshot.fromJson(data), throwsFormatException);
    });

    test('17 Incorrect total rejected', () {
      final data = snapshot()..['total'] = 2;

      expect(() => NearbyDriversSnapshot.fromJson(data), throwsFormatException);
    });

    test('18 Incorrect vehicle counts rejected', () {
      final data = snapshot();

      data['vehicle_counts'] = {'bike': 0, 'auto': 1, 'car': 0};

      expect(() => NearbyDriversSnapshot.fromJson(data), throwsFormatException);
    });

    test('19 Unexpected count fields rejected', () {
      final data = snapshot();

      data['vehicle_counts'] = {'bike': 1, 'auto': 0, 'car': 0, 'driver_id': 2};

      expect(() => NearbyDriversSnapshot.fromJson(data), throwsFormatException);
    });

    test('20 Invalid refresh interval rejected', () {
      final data = snapshot()..['refresh_after'] = 1;

      expect(() => NearbyDriversSnapshot.fromJson(data), throwsFormatException);
    });

    test('21 More than 100 vehicles rejected', () {
      final data = snapshot();

      data['drivers'] = List.generate(101, (_) => vehicle());

      data['total'] = 101;

      data['vehicle_counts'] = {'bike': 101, 'auto': 0, 'car': 0};

      expect(() => NearbyDriversSnapshot.fromJson(data), throwsFormatException);
    });

    test('22 Empty valid snapshot accepted', () {
      final data = snapshot();

      data['drivers'] = [];
      data['total'] = 0;

      data['vehicle_counts'] = {'bike': 0, 'auto': 0, 'car': 0};

      final result = NearbyDriversSnapshot.fromJson(data);

      expect(result.total, 0);
      expect(result.hasDrivers, isFalse);
    });

    test('23 Multiple vehicle types accepted', () {
      final data = snapshot();

      data['drivers'] = [
        vehicle(),
        {'vehicle_type': 'auto', 'latitude': 31.640, 'longitude': 74.824},
        {'vehicle_type': 'car', 'latitude': 31.642, 'longitude': 74.826},
      ];

      data['total'] = 3;

      data['vehicle_counts'] = {'bike': 1, 'auto': 1, 'car': 1};

      final result = NearbyDriversSnapshot.fromJson(data);

      expect(result.total, 3);
      expect(result.bikeCount, 1);
      expect(result.autoCount, 1);
      expect(result.carCount, 1);
    });

    test('24 Overlapping approximate positions accepted', () {
      final data = snapshot();

      data['drivers'] = [vehicle(), vehicle()];
      data['total'] = 2;

      data['vehicle_counts'] = {'bike': 2, 'auto': 0, 'car': 0};

      final result = NearbyDriversSnapshot.fromJson(data);

      expect(result.total, 2);
      expect(result.bikeCount, 2);
    });
  });
}
