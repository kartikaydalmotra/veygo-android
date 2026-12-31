import 'package:dio/dio.dart';

import '../core/network/api_client.dart';
import '../core/network/api_config.dart';
import '../models/ride_model.dart';

class DriverRideOtpException implements Exception {
  final String message;
  final String? code;
  final int? statusCode;
  final int? attemptsRemaining;
  final int? retryAfterSeconds;

  const DriverRideOtpException({
    required this.message,
    this.code,
    this.statusCode,
    this.attemptsRemaining,
    this.retryAfterSeconds,
  });

  bool get isIncorrect => code == 'veygo_otp_incorrect' && statusCode == 422;

  bool get isLocked => code == 'veygo_otp_locked' && statusCode == 429;

  bool get isAccessLost =>
      statusCode == 401 || statusCode == 403 || statusCode == 404;

  bool get isUnavailable => statusCode == 409;

  @override
  String toString() => message;
}

class DriverService {
  DriverService({ApiClient? apiClient})
    : _api = apiClient ?? ApiClient.instance;

  final ApiClient _api;

  static const Set<String> allowedStatuses = {
    'arriving',
    'in_progress',
    'completed',
  };

  static const Set<String> activeStatuses = {
    'accepted',
    'arriving',
    'in_progress',
  };

  // FETCH DRIVER RIDES

  Future<List<RideModel>> getDriverRides({String? expectedAccessToken}) async {
    final generation = _api.authenticationGeneration;
    final token = await _pin(expectedAccessToken, generation);
    try {
      final response = await _api.get(
        ApiConfig.driverRides,
        expectedAccessToken: token,
      );

      _check(generation);
      return _parseRideList(response.data);
    } on DioException catch (error) {
      _check(generation);
      throw Exception(_errorMessage(error));
    }
  }

  // FETCH AVAILABLE RIDES

  Future<List<RideModel>> getAvailableRides({
    String? expectedAccessToken,
  }) async {
    final rides = await getDriverRides(
      expectedAccessToken: expectedAccessToken,
    );

    return rides.where((ride) {
      final status = ride.status.toLowerCase().trim();

      return status == 'pending' &&
          (ride.driverId == null || ride.driverId == 0);
    }).toList();
  }

  // FETCH ACTIVE RIDES

  Future<List<RideModel>> getActiveRides({String? expectedAccessToken}) async {
    final rides = await getDriverRides(
      expectedAccessToken: expectedAccessToken,
    );

    return rides.where((ride) {
      return activeStatuses.contains(ride.status.toLowerCase().trim());
    }).toList();
  }

  // FETCH A SPECIFIC ACTIVE RIDE

  Future<RideModel?> getActiveRideById(
    int rideId, {
    String? expectedAccessToken,
  }) async {
    final rides = await getActiveRides(
      expectedAccessToken: expectedAccessToken,
    );

    for (final ride in rides) {
      if (ride.id == rideId) {
        return ride;
      }
    }

    return null;
  }

  // ACCEPT RIDE

  Future<void> acceptRide(int rideId, {String? expectedAccessToken}) async {
    final generation = _api.authenticationGeneration;
    final token = await _pin(expectedAccessToken, generation);
    try {
      await _api.post(
        '${ApiConfig.driverRides}/$rideId/accept',
        expectedAccessToken: token,
      );
      _check(generation);
    } on DioException catch (error) {
      _check(generation);
      throw Exception(_errorMessage(error));
    }
  }

  // UPDATE RIDE STATUS

  Future<void> updateRideStatus({
    required int rideId,
    required String status,
    String? expectedAccessToken,
  }) async {
    if (!allowedStatuses.contains(status)) {
      throw ArgumentError('Unsupported ride status: $status');
    }

    final generation = _api.authenticationGeneration;
    final token = await _pin(expectedAccessToken, generation);
    try {
      await _api.post(
        '${ApiConfig.driverRides}/$rideId/status',
        expectedAccessToken: token,
        data: {'status': status},
      );
      _check(generation);
    } on DioException catch (error) {
      _check(generation);
      throw Exception(_errorMessage(error));
    }
  }

  // START RIDE USING PASSENGER OTP

  Future<void> startRideWithOtp({
    required int rideId,
    required String otp,
    required String expectedAccessToken,
  }) async {
    if (rideId <= 0) {
      throw const DriverRideOtpException(message: 'Invalid ride reference.');
    }

    if (otp.length != 4 || !RegExp(r'^[0-9]{4}$').hasMatch(otp)) {
      throw const DriverRideOtpException(
        message: 'Enter the four-digit passenger OTP.',
        code: 'veygo_otp_required',
        statusCode: 400,
      );
    }

    final generation = _api.authenticationGeneration;

    try {
      final token = await _pin(expectedAccessToken, generation);

      final response = await _api.post(
        '${ApiConfig.driverRides}/$rideId/status',
        expectedAccessToken: token,
        data: {'status': 'in_progress', 'otp': otp},
      );

      _check(generation);

      final data = response.data;

      if (data is! Map ||
          data['success'] != true ||
          data['ride_id'] != rideId ||
          data['status'] != 'in_progress' ||
          data['driver_status'] != 'in_progress') {
        throw const DriverRideOtpException(
          message: 'Unable to confirm ride start. Refresh the ride status.',
        );
      }

      _check(generation);
    } on DioException catch (error) {
      if (!_api.isAuthenticationCurrent(generation)) {
        throw const DriverRideOtpException(
          message: 'Your session has changed. Please sign in again.',
          statusCode: 401,
        );
      }

      throw _mapRideOtpError(error);
    } on StateError {
      throw const DriverRideOtpException(
        message: 'Your session is unavailable or has changed.',
        statusCode: 401,
      );
    }
  }

  // MAP OTP ERRORS WITHOUT EXPOSING REQUEST CONTENT

  DriverRideOtpException _mapRideOtpError(DioException error) {
    final status = error.response?.statusCode;
    final response = error.response?.data;

    final code = response is Map ? response['code'] : null;

    final details = response is Map ? response['data'] : null;

    final rawAttempts = details is Map ? details['attempts_remaining'] : null;

    final rawRetry = details is Map ? details['retry_after'] : null;

    final attempts = rawAttempts is int && rawAttempts >= 0 && rawAttempts <= 5
        ? rawAttempts
        : null;

    final retry = rawRetry is int && rawRetry >= 0 && rawRetry <= 300
        ? rawRetry
        : null;

    if (status == 422 && code == 'veygo_otp_incorrect') {
      return DriverRideOtpException(
        message: 'Incorrect OTP. Please try again.',
        code: 'veygo_otp_incorrect',
        statusCode: 422,
        attemptsRemaining: attempts,
      );
    }

    if (status == 429 && code == 'veygo_otp_locked') {
      return DriverRideOtpException(
        message: 'Too many incorrect attempts. Please wait.',
        code: 'veygo_otp_locked',
        statusCode: 429,
        attemptsRemaining: 0,
        retryAfterSeconds: retry,
      );
    }

    switch (status) {
      case 400:
        return const DriverRideOtpException(
          message: 'Enter a valid four-digit passenger OTP.',
          statusCode: 400,
        );

      case 401:
        return const DriverRideOtpException(
          message: 'Your session has expired. Please sign in again.',
          statusCode: 401,
        );

      case 403:
        return const DriverRideOtpException(
          message: 'You no longer have access to this ride.',
          statusCode: 403,
        );

      case 404:
        return const DriverRideOtpException(
          message: 'Ride not found. Refresh your active rides.',
          statusCode: 404,
        );

      case 409:
        return DriverRideOtpException(
          message: code == 'veygo_otp_unavailable'
              ? 'Ask the passenger to refresh their ride OTP.'
              : 'Ride status has changed. Please refresh.',
          statusCode: 409,
        );

      case 429:
        return const DriverRideOtpException(
          message: 'Please wait before trying again.',
          statusCode: 429,
        );

      default:
        return DriverRideOtpException(
          message: 'Unable to confirm ride start. Check the ride status before retrying.',
          statusCode: status,
        );
    }
  }

  void _check(int generation) {
    if (!_api.isAuthenticationCurrent(generation)) {
      throw StateError('Authentication session changed.');
    }
  }

  Future<String> _pin(String? expected, int generation) async {
    _check(generation);
    final token = await _api.getToken();
    _check(generation);
    if (token == null ||
        token.isEmpty ||
        (expected != null && expected != token)) {
      throw StateError('Authentication session unavailable or changed.');
    }
    return token;
  }

  // PARSE API RESPONSE

  List<RideModel> _parseRideList(dynamic response) {
    dynamic items = response;

    if (items is Map) {
      items = items['rides'] ?? items['data'];
    }

    if (items is Map) {
      items = items['rides'];
    }

    if (items is! List) {
      throw const FormatException('Invalid driver rides response.');
    }

    return items
        .whereType<Map>()
        .map((item) => RideModel.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  // HANDLE API ERRORS

  String _errorMessage(DioException error) {
    final data = error.response?.data;

    if (data is Map) {
      return (data['message'] ?? data['error'] ?? 'Driver request failed.')
          .toString();
    }

    return error.message ?? 'Unable to connect to the server.';
  }
}
