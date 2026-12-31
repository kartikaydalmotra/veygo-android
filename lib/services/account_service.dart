import '../core/network/api_client.dart';

class AccountService {
  AccountService() : _generation = ApiClient.instance.authenticationGeneration;

  final _api = ApiClient.instance;
  final int _generation;

  static const _path = 'veygo/v1/account/profile';

  bool get isCurrent => _api.isAuthenticationCurrent(_generation);

  void ensureCurrent() {
    if (!isCurrent) {
      throw StateError('Account session changed.');
    }
  }

  Future<String> _token() async {
    ensureCurrent();

    final token = await _api.getToken();

    ensureCurrent();

    if (token == null || token.isEmpty) {
      throw StateError('Authentication required.');
    }

    return token;
  }

  Map<String, dynamic> _parse(dynamic data) {
    ensureCurrent();

    if (data is! Map ||
        data['success'] != true ||
        data['account'] is! Map ||
        data['preferences'] is! Map) {
      throw const FormatException('Invalid account response.');
    }

    final account = data['account'] as Map;

    if (account['id'] is! int ||
        account['id'] <= 0 ||
        !['passenger', 'driver'].contains(account['role'])) {
      throw const FormatException('Invalid account identity.');
    }

    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> getProfile() async {
    final token = await _token();

    final response = await _api.get(_path, expectedAccessToken: token);

    return _parse(response.data);
  }

  Future<Map<String, dynamic>> updateProfile({
    String? nickname,
    String? department,
    String? hostel,
    String? preferredVehicle,
    List<Map<String, dynamic>>? savedPlaces,
  }) async {
    final token = await _token();

    final data = <String, dynamic>{
      'nickname': ?nickname?.trim(),
      'department': ?department?.trim(),
      'hostel': ?hostel?.trim(),
      'preferred_vehicle': ?preferredVehicle,
      'saved_places': ?savedPlaces,
    };

    if (data.isEmpty) {
      return getProfile();
    }

    final response = await _api.post(
      _path,
      data: data,
      expectedAccessToken: token,
    );

    return _parse(response.data);
  }
}
