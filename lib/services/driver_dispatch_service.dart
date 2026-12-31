import 'package:dio/dio.dart';

import '../core/network/api_client.dart';
import '../models/ride_model.dart';
import '../models/ride_offer_model.dart';

// ================================================
// DISPATCH EXCEPTION
// ================================================

class DriverDispatchException implements Exception {
  final String message;
  final String? code;
  final int? statusCode;
  final bool retryable;

  const DriverDispatchException({
    required this.message,
    this.code,
    this.statusCode,
    this.retryable = false,
  });

  bool get isUnauthorized => statusCode == 401;

  bool get isForbidden => statusCode == 403;

  bool get isConflict => statusCode == 409;

  bool get isOfferUnavailable =>
      code == 'veygo_offer_expired' ||
      code == 'veygo_ride_unavailable' ||
      statusCode == 404;

  bool get isDriverOffline => code == 'veygo_driver_offline';

  bool get isDriverBusy => code == 'veygo_driver_busy';

  bool get isSessionExpired => code == 'veygo_availability_session_expired';

  bool get isAuthenticationChanged => code == 'AUTH_SESSION_CHANGED';

  bool get isSessionLost =>
      isAuthenticationChanged ||
      isUnauthorized ||
      isForbidden ||
      isSessionExpired ||
      code == 'veygo_secure_session_required' ||
      code == 'INVALID_SESSION_ID' ||
      code == 'SESSION_REQUIRED';

  @override
  String toString() => message;
}

// ================================================
// NEXT OFFER RESPONSE
// ================================================

class DriverDispatchResult {
  final RideOfferModel? offer;
  final String? reason;
  final int serverTime;
  final String? sessionId;

  const DriverDispatchResult({
    required this.offer,
    required this.reason,
    required this.serverTime,
    this.sessionId,
  });

  bool get hasOffer => offer != null;
}

// ================================================
// ACCEPTED RIDE RESPONSE
// ================================================

class DriverAcceptanceResult {
  final int rideId;
  final RideModel? ride;
  final String message;
  final String? sessionId;

  const DriverAcceptanceResult({
    required this.rideId,
    required this.ride,
    required this.message,
    this.sessionId,
  });
}

// ================================================
// DRIVER DISPATCH API SERVICE
// ================================================

class DriverDispatchService {
  DriverDispatchService({ApiClient? apiClient})
    : _api = apiClient ?? ApiClient.instance;

  final ApiClient _api;

  static const String _endpoint = 'veygo/v1/driver-dispatch';

  // Keep legacy compatibility until the
  // secure controller and dashboard are integrated.
  //
  // Enable this during the coordinated cutover.

  static const bool requireSecureSession = false;

  // ==============================================
  // BUILD SESSION-BOUND REQUEST
  // ==============================================

  Map<String, dynamic> _buildRequest({
    String? sessionId,
    int? offeredAt,
    int? expiresAt,
  }) {
    final data = <String, dynamic>{};

    if (sessionId == null) {
      if (requireSecureSession) {
        throw const DriverDispatchException(
          message: 'An active availability session is required.',
          code: 'SESSION_REQUIRED',
          statusCode: 409,
        );
      }
    } else {
      if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(sessionId)) {
        throw const DriverDispatchException(
          message: 'Invalid availability session.',
          code: 'INVALID_SESSION_ID',
          statusCode: 409,
        );
      }

      data['session_id'] = sessionId;
    }

    if (offeredAt != null || expiresAt != null) {
      if (offeredAt == null ||
          expiresAt == null ||
          offeredAt <= 0 ||
          expiresAt <= offeredAt ||
          expiresAt - offeredAt > 30) {
        throw const DriverDispatchException(
          message: 'Invalid ride offer information.',
          code: 'INVALID_OFFER_IDENTITY',
        );
      }

      data['offered_at'] = offeredAt;
      data['expires_at'] = expiresAt;
    }

    return data;
  }

  // ==============================================
  // VERIFY RETURNED SESSION ID
  // ==============================================

  void _verifyResponseSession(
    Map<String, dynamic> data,
    String? expectedSessionId,
  ) {
    if (expectedSessionId == null) return;

    final returnedSessionId = data['session_id'];

    // Older backend responses may not echo
    // the authenticated availability session.
    //
    // When a session ID is returned, it must match.

    if (returnedSessionId != null &&
        returnedSessionId.toString() != expectedSessionId) {
      throw const DriverDispatchException(
        message: 'Your availability session has changed.',
        code: 'veygo_availability_session_expired',
        statusCode: 409,
      );
    }
  }

  // ==============================================
  // FETCH NEXT AVAILABLE RIDE OFFER
  // ==============================================

  Future<DriverDispatchResult> getNextOffer({
    String? sessionId,
    String? expectedAccessToken,
  }) async {
    final requestData = _buildRequest(sessionId: sessionId);

    final generation = _api.authenticationGeneration;

    try {
      final token = await _resolveAuthentication(
        generation,
        expectedAccessToken,
      );
      _verifyAuthentication(generation);

      final response = await _api.post(
        '$_endpoint/next',
        data: requestData,
        expectedAccessToken: token,
      );

      _verifyAuthentication(generation);

      final data = _parseResponse(response.data);

      _verifyResponseSession(data, sessionId);

      final serverTime = int.tryParse('${data['server_time']}') ?? 0;

      final rawOffer = data['offer'];

      RideOfferModel? offer;

      if (data['has_offer'] == true) {
        if (rawOffer is! Map || serverTime <= 0) {
          throw const DriverDispatchException(
            message: 'Invalid incoming ride offer.',
            code: 'INVALID_OFFER_RESPONSE',
          );
        }

        final offerData = Map<String, dynamic>.from(rawOffer);

        _verifyResponseSession(offerData, sessionId);

        offer = RideOfferModel.fromJson(
          offerData,
          serverTime: serverTime,
          sessionId: sessionId,
        );

        if (offer.rideId <= 0 ||
            offer.offeredAt <= 0 ||
            offer.expiresAt <= offer.offeredAt ||
            offer.expiresAt - offer.offeredAt > 30 ||
            offer.offeredAt > serverTime) {
          throw const DriverDispatchException(
            message: 'Invalid ride offer information.',
            code: 'INVALID_OFFER_RESPONSE',
          );
        }

        final returnedRideId = int.tryParse('${offerData['ride_id']}');

        if (returnedRideId != null && returnedRideId != offer.rideId) {
          throw const DriverDispatchException(
            message: 'Ride offer information does not match.',
            code: 'INVALID_OFFER_RESPONSE',
          );
        }

        if (offer.expiresAt <= serverTime || offer.isExpired) {
          return DriverDispatchResult(
            offer: null,
            reason: 'expired',
            serverTime: serverTime,
            sessionId: sessionId,
          );
        }
      }

      return DriverDispatchResult(
        offer: offer,
        reason: data['reason']?.toString(),
        serverTime: serverTime,
        sessionId: sessionId,
      );
    } on DioException catch (error) {
      _verifyAuthentication(generation);
      throw _handleDioException(error);
    } on FormatException {
      throw const DriverDispatchException(
        message: 'Unable to read the incoming ride offer.',
        code: 'INVALID_OFFER_RESPONSE',
      );
    }
  }

  // ==============================================
  // ACCEPT RIDE OFFER
  // ==============================================

  Future<DriverAcceptanceResult> acceptOffer(
    int rideId, {
    String? sessionId,
    int? offeredAt,
    int? expiresAt,
    String? expectedAccessToken,
  }) async {
    if (rideId <= 0) {
      throw ArgumentError('Invalid ride ID.');
    }

    if (sessionId != null && (offeredAt == null || expiresAt == null)) {
      throw const DriverDispatchException(
        message: 'Exact ride offer timestamps are required.',
        code: 'INVALID_OFFER_IDENTITY',
      );
    }

    final requestData = _buildRequest(
      sessionId: sessionId,
      offeredAt: offeredAt,
      expiresAt: expiresAt,
    );

    final generation = _api.authenticationGeneration;

    try {
      final token = await _resolveAuthentication(
        generation,
        expectedAccessToken,
      );
      _verifyAuthentication(generation);

      final response = await _api.post(
        '$_endpoint/$rideId/accept',
        data: requestData,
        expectedAccessToken: token,
      );

      _verifyAuthentication(generation);

      final data = _parseResponse(response.data);

      _verifyResponseSession(data, sessionId);

      final returnedRideId = int.tryParse('${data['booking_id']}');

      if (returnedRideId != null && returnedRideId != rideId) {
        throw const DriverDispatchException(
          message: 'Accepted ride information does not match.',
          code: 'INVALID_ACCEPTANCE_RESPONSE',
        );
      }

      RideModel? acceptedRide;

      final rawRide = data['ride'];

      if (rawRide is Map) {
        acceptedRide = RideModel.fromJson(Map<String, dynamic>.from(rawRide));

        if (acceptedRide.id != rideId) {
          throw const DriverDispatchException(
            message: 'Accepted ride information does not match.',
            code: 'INVALID_ACCEPTANCE_RESPONSE',
          );
        }
      }

      return DriverAcceptanceResult(
        rideId: rideId,
        ride: acceptedRide,
        message: data['message']?.toString() ?? 'Ride accepted successfully.',
        sessionId: sessionId,
      );
    } on DioException catch (error) {
      _verifyAuthentication(generation);
      throw _handleDioException(error);
    }
  }

  // ==============================================
  // DECLINE RIDE OFFER
  // ==============================================

  Future<void> declineOffer(
    int rideId, {
    String? sessionId,
    int? offeredAt,
    int? expiresAt,
    String? expectedAccessToken,
  }) async {
    if (rideId <= 0) {
      throw ArgumentError('Invalid ride ID.');
    }

    if (sessionId != null && (offeredAt == null || expiresAt == null)) {
      throw const DriverDispatchException(
        message: 'Exact ride offer timestamps are required.',
        code: 'INVALID_OFFER_IDENTITY',
      );
    }

    final requestData = _buildRequest(
      sessionId: sessionId,
      offeredAt: offeredAt,
      expiresAt: expiresAt,
    );

    final generation = _api.authenticationGeneration;

    try {
      final token = await _resolveAuthentication(
        generation,
        expectedAccessToken,
      );
      _verifyAuthentication(generation);

      final response = await _api.post(
        '$_endpoint/$rideId/decline',
        data: requestData,
        expectedAccessToken: token,
      );

      _verifyAuthentication(generation);

      final data = _parseResponse(response.data);

      _verifyResponseSession(data, sessionId);
    } on DioException catch (error) {
      _verifyAuthentication(generation);
      throw _handleDioException(error);
    }
  }

  // ==============================================
  // AUTHENTICATION PINNING
  // ==============================================

  DriverDispatchException _authenticationChanged() {
    return const DriverDispatchException(
      message: 'Your authentication session has changed.',
      code: 'AUTH_SESSION_CHANGED',
    );
  }

  void _verifyAuthentication(int generation) {
    if (!_api.isAuthenticationCurrent(generation)) {
      throw _authenticationChanged();
    }
  }

  Future<String> _resolveAuthentication(
    int generation,
    String? expectedAccessToken,
  ) async {
    _verifyAuthentication(generation);
    final token = await _api.getToken();
    _verifyAuthentication(generation);

    if (expectedAccessToken != null && expectedAccessToken != token) {
      throw _authenticationChanged();
    }

    if (token == null || token.trim().isEmpty) {
      throw const DriverDispatchException(
        message: 'An authenticated driver session is required.',
        code: 'AUTH_REQUIRED',
        statusCode: 401,
      );
    }

    return token;
  }

  // ==============================================
  // VALIDATE API RESPONSE
  // ==============================================

  Map<String, dynamic> _parseResponse(dynamic response) {
    if (response is! Map) {
      throw const DriverDispatchException(
        message: 'Invalid ride dispatch response.',
        code: 'INVALID_RESPONSE',
      );
    }

    final data = Map<String, dynamic>.from(response);

    if (data['success'] != true) {
      int? statusCode;

      final errorData = data['data'];

      if (errorData is Map) {
        statusCode = int.tryParse('${errorData['status']}');
      }

      throw DriverDispatchException(
        message: data['message']?.toString() ?? 'Ride dispatch request failed.',
        code: data['code']?.toString(),
        statusCode: statusCode,
        retryable: _isRetryableStatus(statusCode),
      );
    }

    return data;
  }

  // ==============================================
  // RETRY POLICY
  // ==============================================

  bool _isRetryableStatus(int? statusCode) {
    if (statusCode == null) return false;

    return statusCode == 408 ||
        statusCode == 429 ||
        (statusCode >= 500 && statusCode <= 599);
  }

  // ==============================================
  // HANDLE API ERRORS
  // ==============================================

  DriverDispatchException _handleDioException(DioException error) {
    final statusCode = error.response?.statusCode;

    final data = error.response?.data;

    String? code;
    String? serverMessage;

    if (data is Map) {
      code = data['code']?.toString();

      serverMessage = data['message']?.toString() ?? data['error']?.toString();
    }

    final networkError =
        error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.connectionError;

    final retryable = networkError || _isRetryableStatus(statusCode);

    String message;

    if (serverMessage != null && serverMessage.isNotEmpty) {
      message = serverMessage;
    } else if (statusCode == 401) {
      message = 'Your login session has expired.';
    } else if (statusCode == 403) {
      message = 'Your driver account is not authorized.';
    } else if (code == 'veygo_availability_session_expired') {
      message = 'Your availability session has expired.';
    } else if (statusCode == 409) {
      message = 'This ride is no longer available.';
    } else if (statusCode == 429) {
      message = 'Too many requests. Please try again.';
    } else if (networkError) {
      message = 'Unable to connect to Veygo.';
    } else if (error.type == DioExceptionType.badCertificate) {
      message = 'Unable to establish a secure connection.';
    } else if (error.type == DioExceptionType.cancel) {
      message = 'Ride dispatch request cancelled.';
    } else {
      message = 'Ride dispatch request failed.';
    }

    return DriverDispatchException(
      message: message,
      code: code,
      statusCode: statusCode,
      retryable: retryable,
    );
  }
}
