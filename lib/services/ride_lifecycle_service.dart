import 'package:dio/dio.dart';

import '../core/network/api_client.dart';
import '../models/ride_lifecycle_model.dart';

class RideLifecycleException implements Exception {
  final String message;
  final String? code;
  final int? statusCode;
  final bool retryable;

  const RideLifecycleException({
    required this.message,
    this.code,
    this.statusCode,
    this.retryable = false,
  });

  bool get isUnauthorized => statusCode == 401;

  bool get isForbidden => statusCode == 403;

  bool get isNotFound => statusCode == 404;

  bool get isConflict => statusCode == 409;

  bool get isCancelled => code == 'veygo_ride_cancelled';

  bool get isCompleted => code == 'veygo_ride_completed';

  bool get isNotAssigned => code == 'veygo_not_assigned';

  bool get isAccessLost => isUnauthorized || isForbidden || isNotFound;

  @override
  String toString() => message;
}

class RideLifecycleService {
  RideLifecycleService({ApiClient? apiClient})
    : _api = apiClient ?? ApiClient.instance;

  final ApiClient _api;

  static const String _endpoint = 'veygo/v1/driver-rides';

  // FETCH AUTHORITATIVE RIDE STATUS

  Future<RideLifecycleModel> getLifecycle(int rideId) async {
    if (rideId <= 0) {
      throw const RideLifecycleException(message: 'Invalid ride ID.');
    }

    try {
      final response = await _api.get('$_endpoint/$rideId/lifecycle');

      final data = response.data;

      if (data is! Map) {
        throw const RideLifecycleException(
          message: 'Invalid ride lifecycle response.',
        );
      }

      final json = Map<String, dynamic>.from(data);

      if (json['success'] != true) {
        throw RideLifecycleException(
          message: (json['message'] ?? 'Unable to verify ride status.')
              .toString(),

          code: json['code']?.toString(),
        );
      }

      final lifecycle = RideLifecycleModel.fromJson(json);

      if (lifecycle.rideId != rideId) {
        throw const RideLifecycleException(
          message: 'Ride lifecycle response does not match the requested ride.',
        );
      }

      return lifecycle;
    } on DioException catch (error) {
      throw _mapDioException(error);
    } on FormatException catch (error) {
      throw RideLifecycleException(message: error.message);
    }
  }

  // MAP NETWORK AND SERVER ERRORS

  RideLifecycleException _mapDioException(DioException error) {
    final statusCode = error.response?.statusCode;

    final data = error.response?.data;

    String? code;

    String message = 'Unable to verify ride status.';

    if (data is Map) {
      code = data['code']?.toString();

      message = (data['message'] ?? data['error'] ?? message).toString();
    }

    final networkError = const {
      DioExceptionType.connectionTimeout,
      DioExceptionType.sendTimeout,
      DioExceptionType.receiveTimeout,
      DioExceptionType.connectionError,
    }.contains(error.type);

    final retryable =
        networkError ||
        statusCode == 408 ||
        statusCode == 429 ||
        (statusCode != null && statusCode >= 500);

    if (networkError) {
      message = 'Connection interrupted. Checking ride status again shortly.';
    } else if (statusCode == 401) {
      message = 'Your session has expired. Please sign in again.';
    } else if (statusCode == 404) {
      message = 'Ride information is no longer available.';
    }

    return RideLifecycleException(
      message: message,

      code: code,

      statusCode: statusCode,

      retryable: retryable,
    );
  }
}
