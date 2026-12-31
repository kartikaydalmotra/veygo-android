import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/network/api_client.dart';

// ==============================================
// PUSH TOKEN EXCEPTION
// ==============================================

class PushTokenException implements Exception {
  const PushTokenException({
    required this.message,
    this.code,
    this.statusCode,
    this.retryable = false,
  });

  final String message;
  final String? code;
  final int? statusCode;
  final bool retryable;

  bool get isUnauthorized => statusCode == 401;

  bool get isForbidden => statusCode == 403;

  bool get isSessionChanged => code == 'AUTH_SESSION_CHANGED';

  @override
  String toString() => message;
}

// ==============================================
// PUSH TOKEN SERVICE
// ==============================================

class PushTokenService {
  PushTokenService({ApiClient? apiClient})
    : _api = apiClient ?? ApiClient.instance;

  final ApiClient _api;

  static const String _registerEndpoint = 'veygo/v1/push-tokens/register';

  static const String _unregisterEndpoint = 'veygo/v1/push-tokens/unregister';

  static const String _statusEndpoint = 'veygo/v1/push-tokens/status';

  // ==============================================
  // PLATFORM DETECTION
  // ==============================================

  String get platform {
    if (kIsWeb) {
      throw const PushTokenException(
        message: 'Web notifications are not supported.',
      );
    }

    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';

      case TargetPlatform.iOS:
        return 'ios';

      default:
        throw const PushTokenException(
          message: 'Unsupported notification platform.',
        );
    }
  }

  // ==============================================
  // FIREBASE TOKEN VALIDATION
  // ==============================================

  String _validateToken(String token) {
    final value = token.trim();

    if (value.length < 20 ||
        value.length > 4096 ||
        RegExp(r'[\x00-\x20\x7F]').hasMatch(value)) {
      throw const PushTokenException(message: 'Invalid Firebase device token.');
    }

    return value;
  }

  // ==============================================
  // AUTHENTICATION SESSION VALIDATION
  // ==============================================

  Future<String> _resolveAuthentication({String? expectedAccessToken}) async {
    final generation = _api.authenticationGeneration;

    final currentToken = await _api.getToken();

    if (!_api.isAuthenticationCurrent(generation)) {
      throw _sessionChangedException();
    }

    if (currentToken == null || currentToken.isEmpty) {
      throw const PushTokenException(
        message: 'Authentication is required.',
        code: 'AUTH_REQUIRED',
        statusCode: 401,
      );
    }

    if (expectedAccessToken != null && expectedAccessToken != currentToken) {
      throw _sessionChangedException();
    }

    return currentToken;
  }

  PushTokenException _sessionChangedException() {
    return const PushTokenException(
      message: 'Authentication session has changed.',
      code: 'AUTH_SESSION_CHANGED',
      retryable: false,
    );
  }

  void _verifyGeneration(int generation) {
    if (!_api.isAuthenticationCurrent(generation)) {
      throw _sessionChangedException();
    }
  }

  // ==============================================
  // REGISTER DEVICE TOKEN
  // ==============================================

  Future<void> registerToken({
    required String token,
    String appVersion = '',
    String? expectedAccessToken,
  }) async {
    final generation = _api.authenticationGeneration;

    final validatedToken = _validateToken(token);

    final authenticationToken = await _resolveAuthentication(
      expectedAccessToken: expectedAccessToken,
    );

    _verifyGeneration(generation);

    try {
      final response = await _api.post(
        _registerEndpoint,

        data: {
          'token': validatedToken,
          'platform': platform,
          'app_version': appVersion,
        },

        expectedAccessToken: authenticationToken,
      );

      _verifyGeneration(generation);

      final data = _asMap(response.data);

      if (data['success'] != true || data['registered'] != true) {
        throw PushTokenException(
          message: data['message']?.toString() ?? 'Device registration failed.',

          code: data['code']?.toString(),

          statusCode: response.statusCode,
        );
      }

      debugPrint('VEYGO: Push device registered successfully.');
    } on DioException catch (error) {
      _verifyGeneration(generation);

      throw _mapException(error);
    }
  }

  // ==============================================
  // UNREGISTER DEVICE TOKEN
  // ==============================================

  Future<void> unregisterToken({
    required String token,
    String? expectedAccessToken,
  }) async {
    final generation = _api.authenticationGeneration;

    final validatedToken = _validateToken(token);

    final authenticationToken = await _resolveAuthentication(
      expectedAccessToken: expectedAccessToken,
    );

    _verifyGeneration(generation);

    try {
      final response = await _api.post(
        _unregisterEndpoint,

        data: {'token': validatedToken},

        expectedAccessToken: authenticationToken,
      );

      _verifyGeneration(generation);

      final data = _asMap(response.data);

      if (data['success'] != true || data['registered'] != false) {
        throw PushTokenException(
          message:
              data['message']?.toString() ?? 'Device unregistration failed.',

          code: data['code']?.toString(),

          statusCode: response.statusCode,
        );
      }

      debugPrint('VEYGO: Push device unregistered successfully.');
    } on DioException catch (error) {
      _verifyGeneration(generation);

      throw _mapException(error);
    }
  }

  // ==============================================
  // GET REGISTRATION STATUS
  // ==============================================

  Future<PushTokenStatus> getStatus({String? expectedAccessToken}) async {
    final generation = _api.authenticationGeneration;

    final authenticationToken = await _resolveAuthentication(
      expectedAccessToken: expectedAccessToken,
    );

    _verifyGeneration(generation);

    try {
      final response = await _api.get(
        _statusEndpoint,

        expectedAccessToken: authenticationToken,
      );

      _verifyGeneration(generation);

      final data = _asMap(response.data);

      if (data['success'] != true) {
        throw PushTokenException(
          message:
              data['message']?.toString() ??
              'Unable to retrieve notification status.',

          code: data['code']?.toString(),

          statusCode: response.statusCode,
        );
      }

      final status = PushTokenStatus.fromJson(data);

      if (status.driverId <= 0 || status.registeredDevices < 0) {
        throw const PushTokenException(
          message: 'Invalid notification registration status.',
          code: 'INVALID_PUSH_STATUS',
        );
      }

      return status;
    } on DioException catch (error) {
      _verifyGeneration(generation);

      throw _mapException(error);
    }
  }

  // ==============================================
  // RESPONSE PARSING
  // ==============================================

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) {
      return value;
    }

    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }

    throw const PushTokenException(
      message: 'Invalid response from notification server.',
      code: 'INVALID_PUSH_RESPONSE',
    );
  }

  // ==============================================
  // ERROR HANDLING
  // ==============================================

  PushTokenException _mapException(DioException error) {
    if (error.type == DioExceptionType.cancel) {
      return _sessionChangedException();
    }

    final statusCode = error.response?.statusCode;

    final responseData = error.response?.data;

    String? code;
    String? message;

    if (responseData is Map) {
      code = responseData['code']?.toString();

      message = responseData['message']?.toString();
    }

    final retryable =
        error.type == DioExceptionType.connectionError ||
        error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        statusCode == 408 ||
        statusCode == 429 ||
        (statusCode != null && statusCode >= 500);

    return PushTokenException(
      message:
          message ??
          (retryable
              ? 'Notification server unavailable. Please try again.'
              : 'Unable to synchronize notification registration.'),

      code: code,

      statusCode: statusCode,

      retryable: retryable,
    );
  }
}

// ==============================================
// TOKEN STATUS MODEL
// ==============================================

class PushTokenStatus {
  const PushTokenStatus({
    required this.driverId,
    required this.registeredDevices,
    required this.notificationsRegistered,
  });

  final int driverId;

  final int registeredDevices;

  final bool notificationsRegistered;

  factory PushTokenStatus.fromJson(Map<String, dynamic> json) {
    return PushTokenStatus(
      driverId: int.tryParse(json['driver_id'].toString()) ?? 0,

      registeredDevices:
          int.tryParse(json['registered_devices'].toString()) ?? 0,

      notificationsRegistered: json['notifications_registered'] == true,
    );
  }
}
