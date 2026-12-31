import 'package:dio/dio.dart';

import '../core/network/api_client.dart';
import '../models/nearby_driver_model.dart';

// ==============================================
// NEARBY DRIVER EXCEPTION
// ==============================================

class NearbyDriverException implements Exception {
  final String message;
  final String? code;
  final int? statusCode;
  final bool retryable;

  const NearbyDriverException({
    required this.message,
    this.code,
    this.statusCode,
    this.retryable = false,
  });

  bool get isUnauthorized => statusCode == 401;

  bool get isForbidden => statusCode == 403;

  bool get isAuthenticationChanged => code == 'AUTH_SESSION_CHANGED';

  bool get isSessionInvalid => code == 'veygo_nearby_session_invalid';

  bool get isOutsideCampus => code == 'veygo_nearby_outside_campus';

  bool get isLowAccuracy => code == 'veygo_nearby_low_accuracy';

  bool get isInvalidMeasurementTime =>
      code == 'veygo_nearby_invalid_measurement_time';

  bool get isDuplicateMeasurement =>
      statusCode == 409 && code == 'veygo_nearby_duplicate_measurement';

  bool get isOutOfOrderMeasurement =>
      statusCode == 409 && code == 'veygo_nearby_out_of_order_measurement';

  bool get isMeasurementReplay =>
      isDuplicateMeasurement || isOutOfOrderMeasurement;

  bool get isVehicleMissing => code == 'veygo_nearby_vehicle_missing';

  bool get isAuthenticationLost =>
      isUnauthorized || isForbidden || isAuthenticationChanged;

  @override
  String toString() => message;
}

// ==============================================
// NEARBY DRIVER SERVICE
// ==============================================

class NearbyDriverService {
  NearbyDriverService({ApiClient? apiClient})
    : _api = apiClient ?? ApiClient.instance;

  final ApiClient _api;

  static const String _endpoint = 'veygo/v1/nearby-drivers';

  static const Duration locationUpdateInterval = Duration(seconds: 15);

  static const Duration passengerRefreshInterval = Duration(seconds: 15);

  static const double maxAccuracy = 100;

  static final RegExp _sessionPattern = RegExp(r'^[a-f0-9]{64}$');

  // ==============================================
  // GET NEARBY DRIVERS
  // ==============================================

  Future<NearbyDriversSnapshot> getNearbyDrivers({
    String? expectedAccessToken,
  }) {
    return _request<NearbyDriversSnapshot>(
      (token) => _api.get(_endpoint, expectedAccessToken: token),

      (data) => NearbyDriversSnapshot.fromJson(data),

      expectedAccessToken: expectedAccessToken,
    );
  }

  // ==============================================
  // REPORT DRIVER LOCATION
  // ==============================================

  Future<void> updateLocation({
    required String sessionId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required DateTime measuredAt,
    required String expectedAccessToken,
  }) async {
    _validateSessionId(sessionId);

    if (!NearbyDriverModel.isInsideCampus(latitude, longitude)) {
      throw const NearbyDriverException(
        message: 'Location is outside the Veygo service area.',
        code: 'veygo_nearby_outside_campus',
        statusCode: 422,
      );
    }

    if (!accuracy.isFinite || accuracy <= 0 || accuracy > maxAccuracy) {
      throw const NearbyDriverException(
        message: 'Waiting for a more accurate GPS position.',
        code: 'veygo_nearby_low_accuracy',
        statusCode: 422,
      );
    }

    final measurementAge = DateTime.now().difference(measuredAt);

    if (measurementAge > const Duration(seconds: 20) ||
        measurementAge < const Duration(seconds: -5)) {
      throw const NearbyDriverException(
        message: 'Waiting for a fresh GPS position.',
        code: 'veygo_nearby_invalid_measurement_time',
        statusCode: 422,
      );
    }

    await _request<void>(
      (token) => _api.post(
        '$_endpoint/location',

        data: {
          'session_id': sessionId,
          'latitude': latitude,
          'longitude': longitude,
          'accuracy': accuracy,
          'measured_at_ms': measuredAt.millisecondsSinceEpoch,
        },

        expectedAccessToken: token,
      ),

      (data) {
        if (data['location_updated'] != true) {
          throw const NearbyDriverException(
            message: 'The server did not confirm location update.',
            code: 'INVALID_LOCATION_RESPONSE',
          );
        }
      },

      expectedAccessToken: expectedAccessToken,
    );
  }

  // ==============================================
  // CLEAR DRIVER LOCATION
  // ==============================================

  Future<void> clearLocation({
    required String sessionId,
    required String expectedAccessToken,
  }) async {
    _validateSessionId(sessionId);

    await _request<void>(
      (token) => _api.post(
        '$_endpoint/clear',

        data: {'session_id': sessionId},

        expectedAccessToken: token,
      ),

      (data) {
        if (data['location_cleared'] != true) {
          throw const NearbyDriverException(
            message: 'The server did not confirm location removal.',
            code: 'INVALID_CLEAR_RESPONSE',
          );
        }
      },

      expectedAccessToken: expectedAccessToken,
    );
  }

  // ==============================================
  // SESSION VALIDATION
  // ==============================================

  void _validateSessionId(String sessionId) {
    if (sessionId.length != 64 || !_sessionPattern.hasMatch(sessionId)) {
      throw const NearbyDriverException(
        message: 'A valid availability session is required.',
        code: 'veygo_nearby_session_invalid',
        statusCode: 409,
      );
    }
  }

  // ==============================================
  // AUTHENTICATION VALIDATION
  // ==============================================

  void _verifyGeneration(int generation) {
    if (!_api.isAuthenticationCurrent(generation)) {
      throw const NearbyDriverException(
        message: 'Your authentication session has changed.',
        code: 'AUTH_SESSION_CHANGED',
      );
    }
  }

  Future<String> _resolveAuthentication({
    required int generation,
    String? expectedAccessToken,
  }) async {
    _verifyGeneration(generation);

    final token = await _api.getToken();

    _verifyGeneration(generation);

    if (expectedAccessToken != null && token != expectedAccessToken) {
      throw const NearbyDriverException(
        message: 'Your authentication session has changed.',
        code: 'AUTH_SESSION_CHANGED',
      );
    }

    if (token == null || token.isEmpty) {
      throw const NearbyDriverException(
        message: 'Please log in to continue.',
        code: 'AUTH_REQUIRED',
        statusCode: 401,
      );
    }

    return token;
  }

  // ==============================================
  // AUTHENTICATED REQUEST
  // ==============================================

  Future<T> _request<T>(
    Future<Response<dynamic>> Function(String accessToken) operation,

    T Function(Map<String, dynamic> data) parser, {
    String? expectedAccessToken,
  }) async {
    final generation = _api.authenticationGeneration;

    try {
      final token = await _resolveAuthentication(
        generation: generation,
        expectedAccessToken: expectedAccessToken,
      );

      _verifyGeneration(generation);

      final response = await operation(token);

      _verifyGeneration(generation);

      final rawData = response.data;

      if (rawData is! Map) {
        throw const NearbyDriverException(
          message: 'Invalid response from nearby driver service.',
          code: 'INVALID_RESPONSE',
        );
      }

      final data = Map<String, dynamic>.from(rawData);

      if (data['success'] != true) {
        throw NearbyDriverException(
          message:
              data['message']?.toString() ??
              'Unable to complete nearby driver request.',

          code: data['code']?.toString(),

          statusCode: response.statusCode,
        );
      }

      final result = parser(data);

      _verifyGeneration(generation);

      return result;
    } on NearbyDriverException {
      _verifyGeneration(generation);

      rethrow;
    } on DioException catch (error) {
      _verifyGeneration(generation);

      throw _mapDioException(error);
    } on FormatException {
      _verifyGeneration(generation);

      throw const NearbyDriverException(
        message: 'Invalid nearby vehicle data received.',
        code: 'INVALID_RESPONSE',
      );
    } catch (_) {
      _verifyGeneration(generation);

      throw const NearbyDriverException(
        message: 'Unable to process nearby driver information.',
        code: 'NEARBY_UNKNOWN_ERROR',
      );
    }
  }

  // ==============================================
  // NETWORK ERROR HANDLING
  // ==============================================

  NearbyDriverException _mapDioException(DioException error) {
    if (error.type == DioExceptionType.cancel) {
      return const NearbyDriverException(
        message: 'Nearby driver request was cancelled.',
        code: 'REQUEST_CANCELLED',
      );
    }

    final statusCode = error.response?.statusCode;

    final data = error.response?.data;

    String? backendCode;
    String? backendMessage;

    if (data is Map) {
      backendCode = data['code']?.toString();

      backendMessage = data['message']?.toString();
    }

    final networkError =
        error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.connectionError;

    final serverError =
        statusCode != null && statusCode >= 500 && statusCode <= 599;

    final retryable =
        networkError || serverError || statusCode == 408 || statusCode == 429;

    String message;

    if (statusCode == 401) {
      message = 'Your login session has expired.';
    } else if (statusCode == 403) {
      message = 'You are not authorized to use this service.';
    } else if (backendCode == 'veygo_nearby_session_invalid') {
      message = 'Your online availability session is no longer valid.';
    } else if (backendCode == 'veygo_nearby_outside_campus') {
      message = 'Location is outside the Veygo service area.';
    } else if (backendCode == 'veygo_nearby_low_accuracy') {
      message = 'Waiting for a more accurate GPS position.';
    } else if (backendCode == 'veygo_nearby_duplicate_measurement') {
      message = 'Waiting for a new GPS position.';
    } else if (backendCode == 'veygo_nearby_out_of_order_measurement') {
      message = 'Waiting for a newer GPS position.';
    } else if (backendCode == 'veygo_nearby_invalid_measurement_time') {
      message = 'Waiting for a fresh GPS position.';
    } else if (backendCode == 'veygo_nearby_vehicle_missing') {
      message = 'Approved vehicle information is unavailable.';
    } else if (networkError) {
      message = 'Unable to connect. Check your internet connection.';
    } else if (serverError) {
      message = 'Nearby driver service is temporarily unavailable.';
    } else {
      message = backendMessage ?? 'Unable to complete nearby driver request.';
    }

    return NearbyDriverException(
      message: message,
      code: backendCode,
      statusCode: statusCode,
      retryable: retryable,
    );
  }
}
