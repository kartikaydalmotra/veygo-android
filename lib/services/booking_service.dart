import 'package:dio/dio.dart';

import '../core/network/api_client.dart';
import '../core/network/api_config.dart';
import '../models/ride_model.dart';

class BookingService {
  BookingService({ApiClient? apiClient})
    : _api = apiClient ?? ApiClient.instance;

  final ApiClient _api;

  Future<RideModel> createBooking({
    required Map<String, dynamic> pickup,
    required Map<String, dynamic> drop,
    required String vehicle,
    required int passengers,
    String rideType = 'now',
    String? scheduledAt,
    String paymentMethod = 'cash',
    String? bookingRequestKey,
  }) async {
    if (!['cash', 'wallet'].contains(paymentMethod)) {
      throw ArgumentError('Invalid payment method.');
    }

    if (paymentMethod == 'wallet' &&
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(bookingRequestKey ?? '')) {
      throw ArgumentError('Wallet booking key required.');
    }

    final generation = _api.authenticationGeneration;
    final token = await _api.getToken();

    if (token == null || !_api.isAuthenticationCurrent(generation)) {
      throw Exception('Please sign in again.');
    }

    try {
      final response = await _api.post(
        ApiConfig.bookings,
        expectedAccessToken: token,
        data: {
          'pickup': pickup,
          'drop': drop,
          'vehicle': vehicle,
          'passengers': passengers,
          'ride_type': rideType,
          'scheduled_at': scheduledAt,
          'payment_method': paymentMethod,
          if (paymentMethod == 'wallet')
            'booking_request_key': bookingRequestKey,
        },
      );

      final body = _asMap(response.data);
      final data = _asMap(body['data'] ?? body);
      final booking = _asMap(data['booking'] ?? data['ride'] ?? data);

      if (booking.isEmpty) {
        throw Exception(
          body['message']?.toString() ??
              'The server returned an invalid booking response.',
        );
      }

      if (!_api.isAuthenticationCurrent(generation)) {
        throw Exception('Authentication session changed.');
      }

      final ride = RideModel.fromJson(booking);

      if (ride.id <= 0) {
        throw Exception('Booking confirmation unavailable.');
      }

      if (paymentMethod == 'wallet' && !ride.isWalletPayment) {
        throw Exception('Wallet payment confirmation unavailable.');
      }

      return ride;
    } on DioException catch (error) {
      throw Exception(_errorMessage(error));
    }
  }

  Future<List<RideModel>> getMyBookings() async {
    try {
      final response = await _api.get(ApiConfig.bookings);
      return _parseRideList(response.data);
    } on DioException catch (error) {
      throw Exception(_errorMessage(error));
    }
  }

  Future<void> cancelBooking(int bookingId, {int? confirmedFeePaise}) async {
    try {
      await _api.post(
        '${ApiConfig.bookings}/$bookingId/cancel',
        data: {'confirmed_fee_paise': ?confirmedFeePaise},
      );
    } on DioException catch (error) {
      throw Exception(_errorMessage(error));
    }
  }

  List<RideModel> _parseRideList(dynamic response) {
    dynamic items = response;

    if (items is Map) {
      items = items['bookings'] ?? items['rides'] ?? items['data'] ?? [];
    }

    if (items is Map) {
      items = items['bookings'] ?? items['rides'] ?? [];
    }

    if (items is! List) return [];

    return items
        .whereType<Map>()
        .map((item) => RideModel.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;

    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }

    return {};
  }

  String _errorMessage(DioException error) {
    final data = error.response?.data;

    if (data is Map) {
      return (data['message'] ?? data['error'] ?? 'Booking request failed.')
          .toString();
    }

    return error.message ?? 'Unable to connect to the server.';
  }
}
