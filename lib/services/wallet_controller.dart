import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/wallet_model.dart';
import 'wallet_service.dart';

class WalletController extends ChangeNotifier {
  final WalletService service;

  WalletController(this.service) {
    _sessionTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!service.isCurrent && !_sessionLost) {
        clearSession();
      }
    });
  }

  WalletModel? wallet;
  List<WalletTransaction> transactions = [];
  bool loading = false;
  bool loadingMore = false;
  bool hasMore = false;
  String? error;

  int? _cursor;
  int _requestGeneration = 0;
  bool _disposed = false;
  bool _sessionLost = false;
  Timer? _sessionTimer;

  bool get sessionLost => _sessionLost || !service.isCurrent;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  bool _valid(int request) =>
      !_disposed && !sessionLost && request == _requestGeneration;

  void clearSession() {
    if (_disposed) return;

    _requestGeneration++;
    _sessionLost = true;
    wallet = null;
    transactions = [];
    loading = false;
    loadingMore = false;
    hasMore = false;
    _cursor = null;
    error = 'Please sign in again to access your wallet.';
    _notify();
  }

  void hideFinancialData() {
    if (_disposed) return;

    _requestGeneration++;
    wallet = null;
    transactions = [];
    loading = false;
    loadingMore = false;
    hasMore = false;
    _cursor = null;
    _notify();
  }

  Future<void> refresh() async {
    if (_disposed || loading) return;

    if (sessionLost) {
      clearSession();
      return;
    }

    final request = ++_requestGeneration;

    loading = true;
    loadingMore = false;
    error = null;
    wallet = null;
    transactions = [];
    hasMore = false;
    _cursor = null;
    _notify();

    try {
      final balance = await service.balance();
      final page = await service.transactions();

      if (!_valid(request)) return;

      wallet = balance;
      transactions = page.transactions;
      hasMore = page.hasMore;
      _cursor = page.nextBeforeId;
    } catch (exception) {
      if (!_valid(request)) return;

      if (exception is WalletException && exception.authenticationLost) {
        clearSession();
        return;
      }

      error = exception is WalletException
          ? exception.message
          : 'Unable to load wallet information.';
    } finally {
      if (_valid(request)) {
        loading = false;
        _notify();
      }
    }
  }

  Future<void> loadMore() async {
    if (_disposed ||
        loading ||
        loadingMore ||
        !hasMore ||
        _cursor == null ||
        sessionLost) {
      return;
    }

    final request = _requestGeneration;
    final cursor = _cursor!;

    loadingMore = true;
    error = null;
    _notify();

    try {
      final page = await service.transactions(beforeId: cursor);

      if (!_valid(request)) return;

      if (page.transactions.any((item) => item.id >= cursor)) {
        throw const FormatException('Invalid history page');
      }

      transactions = List.unmodifiable([...transactions, ...page.transactions]);

      hasMore = page.hasMore;
      _cursor = page.nextBeforeId;
    } catch (exception) {
      if (!_valid(request)) return;

      if (exception is WalletException && exception.authenticationLost) {
        clearSession();
        return;
      }

      error = 'Unable to load more transactions. Please retry.';
    } finally {
      if (_valid(request)) {
        loadingMore = false;
        _notify();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _requestGeneration++;
    _sessionTimer?.cancel();
    wallet = null;
    transactions = [];
    super.dispose();
  }
}
