import 'package:dio/dio.dart';

import '../core/network/api_client.dart';
import '../models/wallet_model.dart';

class WalletException implements Exception {
  final String message;
  final bool authenticationLost;

  const WalletException(this.message, {this.authenticationLost = false});

  @override
  String toString() => message;
}

class WalletService {
  final ApiClient _api = ApiClient.instance;
  final int generation;

  WalletService({required this.generation});

  bool get isCurrent => _api.isAuthenticationCurrent(generation);

  void ensureCurrent() {
    if (!isCurrent) {
      throw const WalletException(
        'Your session has changed. Please sign in again.',
        authenticationLost: true,
      );
    }
  }

  Future<Map<String, dynamic>> _get(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    try {
      ensureCurrent();

      final token = await _api.getToken();

      ensureCurrent();

      if (token == null || token.isEmpty) {
        throw const WalletException(
          'Please sign in again.',
          authenticationLost: true,
        );
      }

      final response = await _api.get(
        path,
        queryParameters: query,
        expectedAccessToken: token,
      );

      ensureCurrent();

      return walletObject(response.data);
    } on DioException catch (error) {
      final status = error.response?.statusCode;

      if (!isCurrent || status == 401 || status == 403) {
        throw const WalletException(
          'Wallet access has expired. Please sign in again.',
          authenticationLost: true,
        );
      }

      if (status == 404) {
        throw const WalletException('This transaction is unavailable.');
      }

      throw const WalletException(
        'Unable to connect to your wallet. Please retry.',
      );
    } on FormatException {
      throw const WalletException('The wallet returned invalid information.');
    }
  }

  Future<Map<String, dynamic>> paymentActivity(
    String category, {
    int? beforeId,
  }) async {
    if (!['payments', 'notifications'].contains(category)) {
      throw ArgumentError('Invalid activity category');
    }

    final json = await _get(
      'veygo/v1/wallet/$category',
      query: {'limit': 20, 'before_id': ?beforeId},
    );

    ensureCurrent();

    if (json['success'] != true) {
      throw const FormatException('Invalid payment activity');
    }

    return json;
  }

  Future<Map<String, dynamic>> receipt(int id) async {
    if (id <= 0) {
      throw ArgumentError('Invalid transaction');
    }

    final json = await _get('veygo/v1/wallet/receipts/$id');

    ensureCurrent();

    if (json['success'] != true) {
      throw const FormatException('Receipt unavailable');
    }

    final receipt = walletObject(json['receipt']);
    final transaction = WalletTransaction.fromJson(
      walletObject(receipt['transaction']),
    );

    if (transaction.id != id) {
      throw const FormatException('Receipt identity mismatch');
    }

    return receipt;
  }

  Future<WalletModel> balance() async {
    final json = await _get('veygo/v1/wallet');
    ensureCurrent();
    return WalletModel.fromJson(json);
  }

  Future<WalletTransactionPage> transactions({
    int? beforeId,
    int limit = 20,
  }) async {
    final json = await _get(
      'veygo/v1/wallet/transactions',
      query: {'limit': limit, 'before_id': ?beforeId},
    );

    ensureCurrent();

    return WalletTransactionPage.fromJson(json);
  }

  Future<WalletTransaction> transaction(int id) async {
    final json = await _get('veygo/v1/wallet/transactions/$id');

    ensureCurrent();

    if (json['success'] != true) {
      throw const WalletException('Transaction unavailable.');
    }

    final item = WalletTransaction.fromJson(walletObject(json['transaction']));

    if (item.id != id) {
      throw const FormatException('Transaction identity mismatch');
    }

    return item;
  }
}
