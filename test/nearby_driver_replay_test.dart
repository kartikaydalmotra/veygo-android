import 'package:flutter_test/flutter_test.dart';
import 'package:veygo_ride/services/nearby_driver_service.dart';

void main() {
  group('Nearby driver replay error classification', () {
    test('01 identifies duplicate measurement', () {
      const error = NearbyDriverException(
        message: 'Duplicate measurement',
        code: 'veygo_nearby_duplicate_measurement',
        statusCode: 409,
      );

      expect(error.isDuplicateMeasurement, isTrue);
      expect(error.isOutOfOrderMeasurement, isFalse);
      expect(error.isMeasurementReplay, isTrue);
    });

    test('02 identifies out-of-order measurement', () {
      const error = NearbyDriverException(
        message: 'Out-of-order measurement',
        code: 'veygo_nearby_out_of_order_measurement',
        statusCode: 409,
      );

      expect(error.isOutOfOrderMeasurement, isTrue);
      expect(error.isDuplicateMeasurement, isFalse);
      expect(error.isMeasurementReplay, isTrue);
    });

    test('03 duplicate is not invalid session', () {
      const error = NearbyDriverException(
        message: 'Duplicate',
        code: 'veygo_nearby_duplicate_measurement',
        statusCode: 409,
      );

      expect(error.isSessionInvalid, isFalse);
      expect(error.isAuthenticationLost, isFalse);
    });

    test('04 out-of-order is not invalid session', () {
      const error = NearbyDriverException(
        message: 'Older measurement',
        code: 'veygo_nearby_out_of_order_measurement',
        statusCode: 409,
      );

      expect(error.isSessionInvalid, isFalse);
      expect(error.isAuthenticationLost, isFalse);
    });

    test('05 invalid session remains identifiable', () {
      const error = NearbyDriverException(
        message: 'Invalid session',
        code: 'veygo_nearby_session_invalid',
        statusCode: 409,
      );

      expect(error.isSessionInvalid, isTrue);
      expect(error.isMeasurementReplay, isFalse);
    });

    test('06 expired authentication is not replay', () {
      const error = NearbyDriverException(
        message: 'Unauthorized',
        statusCode: 401,
      );

      expect(error.isAuthenticationLost, isTrue);
      expect(error.isMeasurementReplay, isFalse);
    });

    test('07 forbidden request is not replay', () {
      const error = NearbyDriverException(
        message: 'Forbidden',
        statusCode: 403,
      );

      expect(error.isAuthenticationLost, isTrue);
      expect(error.isMeasurementReplay, isFalse);
    });

    test('08 invalid measurement time is not replay', () {
      const error = NearbyDriverException(
        message: 'Invalid measurement time',
        code: 'veygo_nearby_invalid_measurement_time',
        statusCode: 422,
      );

      expect(error.isInvalidMeasurementTime, isTrue);
      expect(error.isMeasurementReplay, isFalse);
    });

    test('09 low accuracy remains identifiable', () {
      const error = NearbyDriverException(
        message: 'Low accuracy',
        code: 'veygo_nearby_low_accuracy',
        statusCode: 422,
      );

      expect(error.isLowAccuracy, isTrue);
      expect(error.isMeasurementReplay, isFalse);
    });

    test('10 unknown conflict is not replay', () {
      const error = NearbyDriverException(
        message: 'Unknown conflict',
        statusCode: 409,
      );

      expect(error.isMeasurementReplay, isFalse);
      expect(error.isSessionInvalid, isFalse);
    });

    test('11 replay code cannot override authentication failure', () {
      const error = NearbyDriverException(
        message: 'Unauthorized',
        code: 'veygo_nearby_duplicate_measurement',
        statusCode: 401,
      );

      expect(error.isAuthenticationLost, isTrue);
      expect(error.isMeasurementReplay, isFalse);
    });

    test('12 temporary server failure remains retryable', () {
      const error = NearbyDriverException(
        message: 'Service unavailable',
        statusCode: 503,
        retryable: true,
      );

      expect(error.retryable, isTrue);
      expect(error.isMeasurementReplay, isFalse);
      expect(error.isAuthenticationLost, isFalse);
    });
  });
}
