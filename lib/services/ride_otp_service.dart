import 'package:dio/dio.dart';

import '../core/network/api_client.dart';

class RideOtpException implements Exception {
  final String message;
  final int? statusCode;

  const RideOtpException({required this.message, this.statusCode});

  bool get isAccessLost =>
      statusCode == 401 || statusCode == 403 || statusCode == 404;

  bool get isUnavailable => statusCode == 409;

  @override
  String toString() => message;
}

class PassengerRideOtp {
  final int bookingId;
  final String status;
  final String otp;

  const PassengerRideOtp._({
    required this.bookingId,
    required this.status,
    required this.otp,
  });
}

class RideOtpService {
  RideOtpService({ApiClient? apiClient})
    : _api = apiClient ?? ApiClient.instance;

  final ApiClient _api;

  static const Set<String> _allowedStatuses = {'accepted', 'arriving'};

  static final RegExp _otpPattern = RegExp(r'^[0-9]{4}$');

  static const RideOtpException _sessionError = RideOtpException(
    message: 'Your session has changed. Please sign in again.',
    statusCode: 401,
  );

  Future<void> _assertSession(int generation, String token) async {
    if (!_api.isAuthenticationCurrent(generation)) {
      throw _sessionError;
    }

    final currentToken = await _api.getToken();

    if (!_api.isAuthenticationCurrent(generation) || currentToken != token) {
      throw _sessionError;
    }
  }

  Future<PassengerRideOtp> getPassengerOtp(
    int bookingId, {
    String? expectedAccessToken,
  }) async {
    if (bookingId <= 0) {
      throw const RideOtpException(message: 'Invalid ride reference.');
    }

    final generation = _api.authenticationGeneration;
    final token = await _api.getToken();

    if (!_api.isAuthenticationCurrent(generation) ||
        token == null ||
        token.isEmpty ||
        (expectedAccessToken != null && expectedAccessToken != token)) {
      throw _sessionError;
    }

    try {
      final response = await _api.get(
        'veygo/v1/bookings/$bookingId/otp',
        expectedAccessToken: token,
      );

      await _assertSession(generation, token);

      final data = response.data;

      if (data is! Map || data['success'] != true) {
        throw const RideOtpException(
          message: 'Ride OTP is currently unavailable.',
        );
      }

      final rawBookingId = data['booking_id'];
      final responseBookingId = rawBookingId is int
          ? rawBookingId
          : int.tryParse(rawBookingId?.toString() ?? '');

      final status = data['status'];
      final otp = data['otp'];
      final otpLength = data['otp_length'];

      if (responseBookingId != bookingId) {
        throw const RideOtpException(message: 'Unable to verify the ride OTP.');
      }

      if (status is! String || !_allowedStatuses.contains(status)) {
        throw const RideOtpException(
          message: 'OTP is not available for this ride stage.',
          statusCode: 409,
        );
      }

      if (otpLength != 4 ||
          otp is! String ||
          otp.length != 4 ||
          !_otpPattern.hasMatch(otp)) {
        throw const RideOtpException(message: 'Invalid ride OTP response.');
      }

      return PassengerRideOtp._(bookingId: bookingId, status: status, otp: otp);
    } on DioException catch (error) {
      await _assertSession(generation, token);

      throw _mapError(error.response?.statusCode);
    }
  }

  RideOtpException _mapError(int? statusCode) {
    switch (statusCode) {
      case 401:
        return _sessionError;

      case 403:
      case 404:
        return RideOtpException(
          message: 'Ride OTP is no longer accessible.',
          statusCode: statusCode,
        );

      case 409:
        return const RideOtpException(
          message: 'OTP is not available for this ride stage.',
          statusCode: 409,
        );

      case 429:
        return const RideOtpException(
          message: 'Please wait before refreshing the OTP.',
          statusCode: 429,
        );

      default:
        return RideOtpException(
          message: 'Unable to retrieve ride OTP. Please try again.',
          statusCode: statusCode,
        );
    }
  }
}
