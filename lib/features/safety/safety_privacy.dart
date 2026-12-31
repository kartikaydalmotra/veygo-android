import '../../core/network/api_client.dart';

class SafetyPrivacySession {
  final _api = ApiClient.instance;

  late final int _generation;

  SafetyPrivacySession() {
    _generation = _api.authenticationGeneration;
  }

  bool get valid => _api.isAuthenticationCurrent(_generation);

  Future<String> contactsStorageKey() async {
    if (!valid) {
      throw StateError('Session expired.');
    }

    final token = await _api.getToken();

    if (!valid || token == null || token.isEmpty) {
      throw StateError('Session unavailable.');
    }

    final response = await _api.get(
      'veygo/v1/account/profile',
      expectedAccessToken: token,
    );

    if (!valid) {
      throw StateError('Session changed.');
    }

    final data = response.data;

    if (data is! Map || data['success'] != true || data['account'] is! Map) {
      throw const FormatException('Invalid account response.');
    }

    final account = data['account'] as Map;
    final id = account['id'];

    if (id is! int ||
        id <= 0 ||
        !['passenger', 'driver'].contains(account['role'])) {
      throw StateError('Account unavailable.');
    }

    return 'veygo_emergency_contacts_v2_$id';
  }
}
