import 'package:dio/dio.dart';

import '../core/network/api_client.dart';
import '../models/driver_availability_session_model.dart';

// ==============================================
// AVAILABILITY SESSION EXCEPTION
// ==============================================

class DriverAvailabilitySessionException implements Exception {
  final String message;
  final String? code;
  final int? statusCode;
  final bool retryable;

  const DriverAvailabilitySessionException({
    required this.message,
    this.code,
    this.statusCode,
    this.retryable = false,
  });

  bool get isUnauthorized => statusCode == 401;

  bool get isForbidden => statusCode == 403;

  bool get isConflict => statusCode == 409;

  bool get isAuthenticationChanged => code == 'AUTH_SESSION_CHANGED';

  bool get isSessionExpired => code == 'veygo_availability_session_expired';

  bool get isSessionLost =>
      isUnauthorized ||
      isForbidden ||
      isSessionExpired ||
      isConflict ||
      isAuthenticationChanged;

  @override
  String toString() => message;
}

// ==============================================
// AVAILABILITY SESSION SERVICE
// ==============================================

class DriverAvailabilitySessionService {
  final ApiClient _api;

  DriverAvailabilitySessionService({ApiClient? apiClient})
    : _api = apiClient ?? ApiClient.instance;

  static const String _endpoint = 'veygo/v1/driver-session';

  // ==============================================
  // GET CURRENT AVAILABILITY SESSION
  // ==============================================

  Future<DriverAvailabilitySessionModel> getStatus({
    String? expectedAccessToken,
  }) {
    return _request(
      (token) => _api.get(_endpoint, expectedAccessToken: token),
      expectedAccessToken: expectedAccessToken,
    );
  }

  // ==============================================
  // CREATE A NEW ONLINE SESSION
  // ==============================================

  Future<DriverAvailabilitySessionModel> goOnline({
    required String platform,
    String? expectedAccessToken,
  }) async {
    final normalizedPlatform = platform.trim().toLowerCase();

    if (normalizedPlatform != 'android' && normalizedPlatform != 'ios') {
      throw const DriverAvailabilitySessionException(
        message: 'Unsupported availability platform.',
        code: 'INVALID_PLATFORM',
      );
    }

    final result = await _request(
      (token) => _api.post(
        '$_endpoint/online',
        data: {'platform': normalizedPlatform},
        expectedAccessToken: token,
      ),
      expectedAccessToken: expectedAccessToken,
    );

    if (!result.hasValidSession ||
        !result.isOnline ||
        result.platform != normalizedPlatform ||
        !result.isHeartbeatMode) {
      throw const DriverAvailabilitySessionException(
        message: 'The server did not create a valid availability session.',
        code: 'INVALID_SESSION_RESPONSE',
      );
    }

    return result;
  }

  // ==============================================
  // GO OFFLINE
  // ==============================================

  Future<DriverAvailabilitySessionModel> goOffline({
    required String sessionId,
    String? expectedAccessToken,
  }) async {
    _validateSessionId(sessionId);

    final result = await _request(
      (token) => _api.post(
        '$_endpoint/offline',
        data: {'session_id': sessionId},
        expectedAccessToken: token,
      ),
      expectedAccessToken: expectedAccessToken,
    );

    if (result.online) {
      throw const DriverAvailabilitySessionException(
        message: 'The availability session has changed.',
        code: 'veygo_availability_session_expired',
        statusCode: 409,
      );
    }

    return result;
  }

  // ==============================================
  // RENEW SESSION HEARTBEAT
  // ==============================================

  Future<DriverAvailabilitySessionModel> sendHeartbeat({
    required String sessionId,
    String? expectedAccessToken,
  }) async {
    _validateSessionId(sessionId);

    final result = await _request(
      (token) => _api.post(
        '$_endpoint/heartbeat',
        data: {'session_id': sessionId},
        expectedAccessToken: token,
      ),
      expectedAccessToken: expectedAccessToken,
    );

    _verifySession(result, sessionId);

    if (!result.isHeartbeatMode) {
      throw const DriverAvailabilitySessionException(
        message: 'The session is not in heartbeat mode.',
        code: 'INVALID_AVAILABILITY_MODE',
        statusCode: 409,
      );
    }

    return result;
  }

  // ==============================================
  // ENTER IOS BACKGROUND AVAILABILITY
  // ==============================================

  Future<DriverAvailabilitySessionModel> enterBackground({
    required String sessionId,
    String? expectedAccessToken,
  }) async {
    _validateSessionId(sessionId);

    final result = await _request(
      (token) => _api.post(
        '$_endpoint/background',
        data: {'session_id': sessionId},
        expectedAccessToken: token,
      ),
      expectedAccessToken: expectedAccessToken,
    );

    _verifySession(result, sessionId);

    final lease = result.backgroundLease;

    if (!result.isIOSSession ||
        !result.isBackgroundMode ||
        !result.hasValidBackgroundLease ||
        lease == null ||
        !lease.isValid ||
        lease.driverId != result.driverId ||
        lease.leaseExpiresAt != result.backgroundExpiresAt) {
      throw const DriverAvailabilitySessionException(
        message: 'The server did not grant a valid background lease.',
        code: 'INVALID_BACKGROUND_LEASE',
      );
    }

    return result;
  }

  // ==============================================
  // RETURN IOS SESSION TO FOREGROUND
  // ==============================================

  Future<DriverAvailabilitySessionModel> enterForeground({
    required String sessionId,
    String? expectedAccessToken,
  }) async {
    _validateSessionId(sessionId);

    final result = await _request(
      (token) => _api.post(
        '$_endpoint/foreground',
        data: {'session_id': sessionId},
        expectedAccessToken: token,
      ),
      expectedAccessToken: expectedAccessToken,
    );

    _verifySession(result, sessionId);

    if (!result.isIOSSession ||
        !result.isHeartbeatMode ||
        result.backgroundEnabled) {
      throw const DriverAvailabilitySessionException(
        message: 'Unable to restore foreground availability.',
        code: 'INVALID_FOREGROUND_RESPONSE',
      );
    }

    return result;
  }

  // ==============================================
  // SESSION ID VALIDATION
  // ==============================================

  void _validateSessionId(String sessionId) {
    final valid = RegExp(r'^[a-f0-9]{64}$').hasMatch(sessionId);

    if (!valid) {
      throw const DriverAvailabilitySessionException(
        message: 'Invalid availability session ID.',
        code: 'INVALID_SESSION_ID',
      );
    }
  }

  // ==============================================
  // VERIFY SESSION OWNERSHIP
  // ==============================================

  void _verifySession(
    DriverAvailabilitySessionModel result,
    String expectedSessionId,
  ) {
    if (!result.hasValidSession ||
        !result.isOnline ||
        !result.belongsToSession(expectedSessionId)) {
      throw const DriverAvailabilitySessionException(
        message: 'Your availability session has expired or changed.',
        code: 'veygo_availability_session_expired',
        statusCode: 409,
      );
    }
  }

  // ==============================================
  // AUTHENTICATION CHANGE EXCEPTION
  // ==============================================

  DriverAvailabilitySessionException _authenticationChangedException() {
    return const DriverAvailabilitySessionException(
      message: 'Your authentication session has changed.',
      code: 'AUTH_SESSION_CHANGED',
      retryable: false,
    );
  }

  // ==============================================
  // AUTHENTICATION GENERATION VALIDATION
  // ==============================================

  void _verifyAuthenticationGeneration(int generation) {
    if (!_api.isAuthenticationCurrent(generation)) {
      throw _authenticationChangedException();
    }
  }

  // ==============================================
  // RESOLVE AND PIN AUTHENTICATION TOKEN
  // ==============================================

  Future<String> _resolveAuthentication({
    required int generation,
    String? expectedAccessToken,
  }) async {
    _verifyAuthenticationGeneration(generation);

    final currentToken = await _api.getToken();

    _verifyAuthenticationGeneration(generation);

    if (expectedAccessToken != null && expectedAccessToken != currentToken) {
      throw _authenticationChangedException();
    }

    if (currentToken == null || currentToken.trim().isEmpty) {
      throw const DriverAvailabilitySessionException(
        message: 'An authenticated driver session is required.',
        code: 'AUTH_REQUIRED',
        statusCode: 401,
        retryable: false,
      );
    }

    return currentToken;
  }

  // ==============================================
  // EXECUTE AUTHENTICATION-BOUND API REQUEST
  // ==============================================

  Future<DriverAvailabilitySessionModel> _request(
    Future<Response<dynamic>> Function(String accessToken) operation, {
    String? expectedAccessToken,
  }) async {
    // Capture the authentication generation before
    // any asynchronous credential operations.

    final generation = _api.authenticationGeneration;

    try {
      final authenticationToken = await _resolveAuthentication(
        generation: generation,
        expectedAccessToken: expectedAccessToken,
      );

      _verifyAuthenticationGeneration(generation);

      // Every availability request is explicitly
      // pinned to the resolved authentication token.

      final response = await operation(authenticationToken);

      // Never process a response belonging to an
      // authentication session that has changed.

      _verifyAuthenticationGeneration(generation);

      final statusCode = response.statusCode;

      if (statusCode == null || statusCode < 200 || statusCode >= 300) {
        throw _serverException(response.data, statusCode);
      }

      final result = _parseResponse(response.data);

      _verifyAuthenticationGeneration(generation);

      return result;
    } on DriverAvailabilitySessionException {
      _verifyAuthenticationGeneration(generation);

      rethrow;
    } on DioException catch (error) {
      // An outdated request must not trigger
      // recovery using another account.

      _verifyAuthenticationGeneration(generation);

      throw _handleDioException(error);
    } catch (_) {
      _verifyAuthenticationGeneration(generation);

      throw const DriverAvailabilitySessionException(
        message: 'Unable to process the availability response.',
        code: 'AVAILABILITY_REQUEST_FAILED',
        retryable: false,
      );
    }
  }

  // ==============================================
  // PARSE SERVER RESPONSE
  // ==============================================

  DriverAvailabilitySessionModel _parseResponse(dynamic data) {
    if (data is! Map) {
      throw const DriverAvailabilitySessionException(
        message: 'Invalid availability response from server.',
        code: 'INVALID_RESPONSE',
      );
    }

    final json = Map<String, dynamic>.from(data);

    if (json['success'] != true) {
      throw _serverException(json, null);
    }

    if (!json.containsKey('driver_id') ||
        !json.containsKey('online') ||
        !json.containsKey('server_time')) {
      throw const DriverAvailabilitySessionException(
        message: 'The availability response is incomplete.',
        code: 'INCOMPLETE_RESPONSE',
      );
    }

    final result = DriverAvailabilitySessionModel.fromJson(json);

    if (result.driverId <= 0 || result.serverTime <= 0) {
      throw const DriverAvailabilitySessionException(
        message: 'The server returned invalid session information.',
        code: 'INVALID_RESPONSE',
      );
    }

    if (result.online && !result.hasValidSession) {
      throw const DriverAvailabilitySessionException(
        message: 'The server returned an invalid online session.',
        code: 'INVALID_SESSION_RESPONSE',
      );
    }

    return result;
  }

  // ==============================================
  // SERVER ERROR HANDLING
  // ==============================================

  DriverAvailabilitySessionException _serverException(
    dynamic data,
    int? statusCode,
  ) {
    String? code;
    String? message;

    if (data is Map) {
      code = data['code']?.toString();
      message = data['message']?.toString();

      final errorData = data['data'];

      if (statusCode == null && errorData is Map) {
        statusCode = int.tryParse(errorData['status']?.toString() ?? '');
      }
    }

    return DriverAvailabilitySessionException(
      message: message ?? _defaultErrorMessage(statusCode),
      code: code,
      statusCode: statusCode,
      retryable: _isRetryableStatus(statusCode),
    );
  }

  // ==============================================
  // NETWORK ERROR HANDLING
  // ==============================================

  DriverAvailabilitySessionException _handleDioException(DioException error) {
    if (error.type == DioExceptionType.cancel) {
      return const DriverAvailabilitySessionException(
        message: 'The availability request was cancelled.',
        code: 'REQUEST_CANCELLED',
        retryable: false,
      );
    }

    final response = error.response;

    if (response != null) {
      return _serverException(response.data, response.statusCode);
    }

    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const DriverAvailabilitySessionException(
          message: 'Connection timed out. Please try again.',
          code: 'CONNECTION_TIMEOUT',
          retryable: true,
        );

      case DioExceptionType.connectionError:
        return const DriverAvailabilitySessionException(
          message:
              'Unable to connect to Veygo. Check your internet connection.',
          code: 'CONNECTION_ERROR',
          retryable: true,
        );

      case DioExceptionType.cancel:
        return const DriverAvailabilitySessionException(
          message: 'The availability request was cancelled.',
          code: 'REQUEST_CANCELLED',
          retryable: false,
        );

      case DioExceptionType.badCertificate:
        return const DriverAvailabilitySessionException(
          message: 'Unable to establish a secure connection.',
          code: 'INVALID_CERTIFICATE',
          retryable: false,
        );

      default:
        return const DriverAvailabilitySessionException(
          message: 'Unable to communicate with the availability server.',
          code: 'NETWORK_ERROR',
          retryable: true,
        );
    }
  }

  // ==============================================
  // RETRY POLICY
  // ==============================================

  bool _isRetryableStatus(int? statusCode) {
    if (statusCode == null) return false;

    return statusCode == 408 || statusCode == 429 || statusCode >= 500;
  }

  // ==============================================
  // DEFAULT ERROR MESSAGES
  // ==============================================

  String _defaultErrorMessage(int? statusCode) {
    switch (statusCode) {
      case 400:
        return 'Invalid availability request.';

      case 401:
        return 'Your login session has expired.';

      case 403:
        return 'You are not authorized to receive rides.';

      case 404:
        return 'Availability service is unavailable.';

      case 409:
        return 'Your availability session has changed.';

      case 429:
        return 'Too many requests. Please try again.';

      case 500:
      case 502:
      case 503:
      case 504:
        return 'Veygo server is temporarily unavailable.';

      default:
        return 'Unable to update driver availability.';
    }
  }
}
