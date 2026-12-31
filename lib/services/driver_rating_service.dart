import '../core/network/api_client.dart';

class DriverRatingSummary {
  const DriverRatingSummary({
    required this.bookingId,
    required this.driverId,
    required this.reviewCount,
    required this.averageRating,
  });

  final int bookingId;
  final int driverId;
  final int reviewCount;
  final double? averageRating;

  String get displayLabel {
    if (reviewCount == 0) {
      return 'New';
    }

    return averageRating?.toStringAsFixed(1) ?? 'Unavailable';
  }
}

class DriverRatingService {
  final ApiClient _api = ApiClient.instance;

  Future<DriverRatingSummary> getAssignedDriverRating({
    required int bookingId,
    required int driverId,
    String? expectedAccessToken,
  }) async {
    if (bookingId <= 0 || driverId <= 0) {
      throw ArgumentError('Invalid ride assignment.');
    }

    final generation = _api.authenticationGeneration;
    final token = expectedAccessToken ?? await _api.getToken();

    if (token == null ||
        token.isEmpty ||
        !_api.isAuthenticationCurrent(generation) ||
        _api.credentialsChanging) {
      throw StateError('Authentication required.');
    }

    final currentToken = await _api.getToken();

    if (currentToken != token ||
        !_api.isAuthenticationCurrent(generation) ||
        _api.credentialsChanging) {
      throw StateError('Authentication changed.');
    }

    final response = await _api.get(
      'veygo/v1/ratings/driver/$bookingId',
      expectedAccessToken: token,
    );

    final latestToken = await _api.getToken();

    if (latestToken != token ||
        !_api.isAuthenticationCurrent(generation) ||
        _api.credentialsChanging) {
      throw StateError('Authentication changed.');
    }

    final data = response.data;

    if (data is! Map ||
        data['success'] != true ||
        data['booking_id'] != bookingId ||
        data['driver_id'] != driverId) {
      throw StateError('Invalid driver rating response.');
    }

    final count = data['review_count'];
    final rawAverage = data['average_rating'];

    if (count is! int || count < 0) {
      throw StateError('Invalid review count.');
    }

    double? average;

    if (count == 0) {
      if (rawAverage != null) {
        throw StateError('Invalid empty rating summary.');
      }
    } else {
      if (rawAverage is! num) {
        throw StateError('Invalid average rating.');
      }

      average = rawAverage.toDouble();

      if (!average.isFinite || average < 1 || average > 5) {
        throw StateError('Invalid average rating.');
      }
    }

    return DriverRatingSummary(
      bookingId: bookingId,
      driverId: driverId,
      reviewCount: count,
      averageRating: average,
    );
  }
}
