import '../core/network/api_client.dart';

class RatingService {
  final ApiClient _api = ApiClient.instance;

  Future<String> _token() async {
    final token = await _api.getToken();
    if (token == null || token.isEmpty) {
      throw StateError('Login required.');
    }
    return token;
  }

  Map<String, dynamic> _parse(dynamic data) {
    if (data is! Map || data['success'] != true) {
      throw StateError('Invalid rating response.');
    }
    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> getRideRating(
    int rideId, {
    String? expectedAccessToken,
  }) async {
    final token = expectedAccessToken ?? await _token();

    final response = await _api.get(
      'veygo/v1/ratings/$rideId',
      expectedAccessToken: token,
    );

    return _parse(response.data);
  }

  Future<void> submitRating({
    required int rideId,
    required int stars,
    required String expectedAccessToken,
    String feedback = '',
  }) async {
    if (rideId <= 0 || stars < 1 || stars > 5) {
      throw ArgumentError('Invalid rating.');
    }

    final response = await _api.post(
      'veygo/v1/ratings/$rideId',
      expectedAccessToken: expectedAccessToken,
      data: {'stars': stars, 'feedback': feedback.trim()},
    );

    _parse(response.data);
  }

  Future<Map<String, dynamic>> getMyRating() async {
    final token = await _token();

    final response = await _api.get(
      'veygo/v1/ratings/me',
      expectedAccessToken: token,
    );

    return _parse(response.data);
  }
}
