import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/network/api_client.dart';

class LocationUploadException implements Exception {
  final String message;
  final bool retryable;
  final int? statusCode;
  final String? code;

  const LocationUploadException({
    required this.message,
    required this.retryable,
    this.statusCode,
    this.code,
  });

  @override
  String toString() => message;
}

class DriverLocationService {
  DriverLocationService({ApiClient? apiClient})
    : _api = apiClient ?? ApiClient.instance;

  final ApiClient _api;

  Future<void> sendLocation({
    required int rideId,
    required double latitude,
    required double longitude,
    required double accuracy,
    required int measuredAtMs,
  }) async {
    try {
      await _api.post(
        'veygo/v1/tracking/$rideId/location',
        data: {
          'latitude': latitude,
          'longitude': longitude,
          'accuracy': accuracy,
          'measured_at_ms': measuredAtMs,
        },
      );

      if (kDebugMode) {
        debugPrint('VEYGO GPS: Location uploaded for ride $rideId.');
      }
    } on DioException catch (error) {
      final statusCode = error.response?.statusCode;
      final data = error.response?.data;

      String? backendCode;
      String? backendMessage;

      if (data is Map) {
        backendCode = data['code']?.toString();
        backendMessage = data['message']?.toString();
      }

      final isNetworkError =
          error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.sendTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.connectionError;

      final isServerError =
          statusCode != null && statusCode >= 500 && statusCode <= 599;

      final retryable =
          isNetworkError ||
          isServerError ||
          statusCode == 408 ||
          statusCode == 429;

      String message;

      if (backendCode == 'veygo_tracking_outside_area') {
        message = 'Location is outside the Veygo service area.';
      } else if (backendCode == 'veygo_tracking_bad_coords') {
        message = 'Invalid GPS location. Waiting for a new position.';
      } else if (statusCode == 401) {
        message = 'Your session has expired. Please log in again.';
      } else if (statusCode == 403) {
        message = 'You are not authorized to track this ride.';
      } else if (statusCode == 404) {
        message = 'Ride or tracking service not found.';
      } else if (statusCode == 409) {
        message = 'This ride is no longer active.';
      } else if (statusCode == 429) {
        message = 'Too many location requests. Please wait.';
      } else if (isNetworkError) {
        message = 'Connection unavailable.';
      } else if (isServerError) {
        message = 'Tracking server is temporarily unavailable.';
      } else {
        message = backendMessage ?? 'Unable to upload driver location.';
      }

      if (kDebugMode) {
        debugPrint('========== VEYGO GPS ERROR ==========');
        debugPrint('Ride ID: $rideId');
        debugPrint('HTTP status: $statusCode');
        debugPrint('Backend code: $backendCode');
        debugPrint('Dio type: ${error.type}');
        debugPrint('Retryable: $retryable');
        debugPrint('Message: $message');
        debugPrint('=====================================');
      }

      throw LocationUploadException(
        message: message,
        retryable: retryable,
        statusCode: statusCode,
        code: backendCode,
      );
    }
  }
}
