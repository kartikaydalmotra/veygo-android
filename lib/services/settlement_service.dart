import 'dart:math';

import '../core/network/api_client.dart';

class SettlementService {
  final ApiClient _api = ApiClient.instance;

  static const String _base = 'veygo/v1/driver/settlements';

  static String createRequestKey() {
    final random = Random.secure();

    return List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Map<String, dynamic> _parse(dynamic data) {
    if (data is! Map || data['success'] != true) {
      throw const FormatException('Invalid settlement response.');
    }

    if (data['test_mode'] != true || data['payouts_enabled'] != false) {
      throw const FormatException('Unsupported settlement mode.');
    }

    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> getBalance({
    required String expectedAccessToken,
  }) async {
    final response = await _api.get(
      '$_base/balance',
      expectedAccessToken: expectedAccessToken,
    );

    final result = _parse(response.data);
    final account = result['account'];

    if (account is! Map || account['currency'] != 'INR') {
      throw const FormatException('Invalid settlement account.');
    }

    for (final key in [
      'available_paise',
      'reserved_paise',
      'commission_due_paise',
    ]) {
      final value = account[key];

      if (value is! int || value < 0) {
        throw const FormatException('Invalid settlement balance.');
      }
    }

    return result;
  }

  Future<Map<String, dynamic>> getWithdrawals({
    required String expectedAccessToken,
    int? beforeId,
  }) async {
    final response = await _api.get(
      '$_base/withdrawals',
      expectedAccessToken: expectedAccessToken,
      queryParameters: {'before_id': ?beforeId},
    );

    final result = _parse(response.data);

    if (result['items'] is! List || result['has_more'] is! bool) {
      throw const FormatException('Invalid withdrawal history.');
    }

    for (final item in result['items'] as List) {
      if (item is! Map ||
          item['id'] is! int ||
          item['amount_paise'] is! int ||
          item['amount_paise'] <= 0 ||
          item['currency'] != 'INR' ||
          !['pending', 'settled', 'rejected'].contains(item['status'])) {
        throw const FormatException('Invalid withdrawal record.');
      }
    }

    if (result['has_more'] == true &&
        (result['next_before_id'] is! int ||
            result['next_before_id'] <= 0 ||
            (beforeId != null && result['next_before_id'] >= beforeId))) {
      throw const FormatException('Invalid history cursor.');
    }

    return result;
  }

  Future<Map<String, dynamic>> requestWithdrawal({
    required int amountPaise,
    required String requestKey,
    required String expectedAccessToken,
  }) async {
    if (amountPaise < 10000 || amountPaise > 500000) {
      throw ArgumentError('Withdrawal must be Rs 100 to Rs 5000.');
    }

    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(requestKey)) {
      throw ArgumentError('Invalid withdrawal request key.');
    }

    final response = await _api.post(
      '$_base/withdrawals',
      expectedAccessToken: expectedAccessToken,
      data: {'amount_paise': amountPaise, 'request_key': requestKey},
    );

    final result = _parse(response.data);

    if (result['withdrawal_id'] is! int ||
        result['withdrawal_id'] <= 0 ||
        result['replayed'] is! bool ||
        !['pending', 'settled', 'rejected'].contains(result['status'])) {
      throw const FormatException('Invalid withdrawal response.');
    }

    return result;
  }
}
