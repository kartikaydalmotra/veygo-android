import 'package:dio/dio.dart';

import '../core/network/api_client.dart';
import '../models/driver_availability_model.dart';

// TYPED AVAILABILITY EXCEPTION

class DriverAvailabilityException implements Exception {
  final String message;
  final String? code;
  final int? statusCode;
  final bool retryable;

  const DriverAvailabilityException({
    required this.message,
    this.code,
    this.statusCode,
    this.retryable = false,
  });

  bool get isUnauthorized => statusCode == 401;

  bool get isForbidden => statusCode == 403;

  bool get isConflict => statusCode == 409;

  @override
  String toString() => message;
}

// DRIVER AVAILABILITY SERVICE

class DriverAvailabilityService {
  DriverAvailabilityService({ApiClient? apiClient})
    : _api = apiClient ?? ApiClient.instance;

  final ApiClient _api;

  // WORDPRESS REST API ENDPOINTS

  static const String _availabilityEndpoint = 'veygo/v1/driver-availability';

  static const String _statusEndpoint = '$_availabilityEndpoint/status';

  static const String _heartbeatEndpoint = '$_availabilityEndpoint/heartbeat';

  // GET CURRENT DRIVER AVAILABILITY

  Future<DriverAvailabilityModel> getAvailability() async {
    try {
      final response = await _api.get(_availabilityEndpoint);

      return _parseResponse(response.data);
    } on DioException catch (error) {
      throw _handleDioException(error);
    }
  }

  // SET DRIVER ONLINE OR OFFLINE

  Future<DriverAvailabilityModel> setAvailability({
    required bool online,
  }) async {
    try {
      final response = await _api.post(
        _statusEndpoint,

        data: {'online': online},
      );

      return _parseResponse(response.data);
    } on DioException catch (error) {
      throw _handleDioException(error);
    }
  }

  // GO ONLINE

  Future<DriverAvailabilityModel> goOnline() async {
    return setAvailability(online: true);
  }

  // GO OFFLINE

  Future<DriverAvailabilityModel> goOffline() async {
    return setAvailability(online: false);
  }

  // SEND HEARTBEAT TO WORDPRESS
  //
  // A heartbeat only extends an existing
  // online session. It cannot switch an
  // offline driver online.

  Future<DriverAvailabilityModel> sendHeartbeat() async {
    try {
      final response = await _api.post(_heartbeatEndpoint);

      return _parseResponse(response.data);
    } on DioException catch (error) {
      throw _handleDioException(error);
    }
  }

  // PARSE API RESPONSE

  DriverAvailabilityModel _parseResponse(dynamic response) {
    if (response is! Map) {
      throw const DriverAvailabilityException(
        message: 'Invalid driver availability response.',
      );
    }

    final data = Map<String, dynamic>.from(response);

    if (data['success'] == false) {
      throw DriverAvailabilityException(
        message:
            data['message']?.toString() ??
            'Driver availability request failed.',

        code: data['code']?.toString(),
      );
    }

    // ENSURE REQUIRED FIELDS ARE PRESENT

    if (!data.containsKey('online') ||
        !data.containsKey('busy') ||
        !data.containsKey('available_for_rides')) {
      throw const DriverAvailabilityException(
        message: 'Incomplete driver availability response.',
      );
    }

    return DriverAvailabilityModel.fromJson(data);
  }

  // HANDLE NETWORK AND SERVER ERRORS

  DriverAvailabilityException _handleDioException(DioException error) {
    final statusCode = error.response?.statusCode;

    final responseData = error.response?.data;

    String? code;

    String? serverMessage;

    if (responseData is Map) {
      code = responseData['code']?.toString();

      serverMessage =
          responseData['message']?.toString() ??
          responseData['error']?.toString();
    }

    // NETWORK CONNECTION ERRORS

    final networkError =
        error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.connectionError;

    // RETRYABLE HTTP STATUS CODES

    final retryable =
        networkError ||
        statusCode == 408 ||
        statusCode == 429 ||
        (statusCode != null && statusCode >= 500 && statusCode <= 599);

    String message;

    if (serverMessage != null && serverMessage.trim().isNotEmpty) {
      message = serverMessage;
    } else if (statusCode == 401) {
      message = 'Your session has expired. Please sign in again.';
    } else if (statusCode == 403) {
      message = 'Your driver account is not authorized.';
    } else if (statusCode == 409) {
      message = 'Your driver availability has changed.';
    } else if (networkError) {
      message = 'Unable to connect to Veygo. Check your internet connection.';
    } else if (statusCode != null && statusCode >= 500) {
      message = 'Veygo server is temporarily unavailable.';
    } else {
      message = error.message ?? 'Unable to update driver availability.';
    }

    return DriverAvailabilityException(
      message: message,
      code: code,
      statusCode: statusCode,
      retryable: retryable,
    );
  }
}
