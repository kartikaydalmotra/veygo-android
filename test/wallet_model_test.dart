import 'package:flutter_test/flutter_test.dart';
import 'package:veygo_ride/models/wallet_model.dart';

Map<String, dynamic> validWallet() => {
  'success': true,
  'wallet': {
    'currency': 'INR',
    'balance_paise': 50000,
    'reserved_paise': 10000,
    'available_paise': 40000,
    'status': 'active',
  },
  'features': {
    'top_up_enabled': false,
    'ride_payment_enabled': false,
    'cash_enabled': true,
  },
};

Map<String, dynamic> validTransaction(int id) => {
  'id': id,
  'direction': 'credit',
  'type': 'test_credit',
  'amount_paise': 5000,
  'balance_after_paise': 5000,
  'reference': 'test-1',
  'currency': 'INR',
  'created_at': '2026-12-28T10:00:00Z',
};

void main() {
  test('Valid wallet balance', () {
    final wallet = WalletModel.fromJson(validWallet());
    expect(wallet.balancePaise, 50000);
    expect(wallet.availablePaise, 40000);
  });

  test('Correct currency formatting', () {
    expect(walletMoney(0), '₹0.00');
    expect(walletMoney(5), '₹0.05');
    expect(walletMoney(1050), '₹10.50');
  });

  test('Reject negative balance', () {
    final json = validWallet();
    json['wallet']['balance_paise'] = -1;
    expect(() => WalletModel.fromJson(json), throwsFormatException);
  });

  test('Reject excessive reserved funds', () {
    final json = validWallet();
    json['wallet']['reserved_paise'] = 60000;
    expect(() => WalletModel.fromJson(json), throwsFormatException);
  });

  test('Reject inconsistent available balance', () {
    final json = validWallet();
    json['wallet']['available_paise'] = 1;
    expect(() => WalletModel.fromJson(json), throwsFormatException);
  });

  test('Reject floating point amounts', () {
    final json = validWallet();
    json['wallet']['balance_paise'] = 50000.0;
    expect(() => WalletModel.fromJson(json), throwsFormatException);
  });

  test('Reject invalid currency', () {
    final json = validWallet();
    json['wallet']['currency'] = 'USD';
    expect(() => WalletModel.fromJson(json), throwsFormatException);
  });

  test('Payment features remain disabled', () {
    final wallet = WalletModel.fromJson(validWallet());
    expect(wallet.topUpEnabled, false);
    expect(wallet.ridePaymentEnabled, false);
    expect(wallet.cashEnabled, true);
  });

  test('Valid transaction', () {
    final item = WalletTransaction.fromJson(validTransaction(1));
    expect(item.isCredit, true);
    expect(item.isTest, true);
    expect(item.amountPaise, 5000);
  });

  test('Reject invalid transaction direction', () {
    final json = validTransaction(1);
    json['direction'] = 'unknown';
    expect(() => WalletTransaction.fromJson(json), throwsFormatException);
  });

  test('Reject zero transaction amount', () {
    final json = validTransaction(1);
    json['amount_paise'] = 0;
    expect(() => WalletTransaction.fromJson(json), throwsFormatException);
  });

  test('Reject invalid timestamp', () {
    final json = validTransaction(1);
    json['created_at'] = 'invalid';
    expect(() => WalletTransaction.fromJson(json), throwsFormatException);
  });

  test('Valid paginated history', () {
    final page = WalletTransactionPage.fromJson({
      'success': true,
      'transactions': [validTransaction(3), validTransaction(2)],
      'has_more': true,
      'next_before_id': 2,
    });

    expect(page.transactions.length, 2);
    expect(page.nextBeforeId, 2);
  });

  test('Reject duplicate transaction IDs', () {
    expect(
      () => WalletTransactionPage.fromJson({
        'success': true,
        'transactions': [validTransaction(2), validTransaction(2)],
        'has_more': false,
        'next_before_id': null,
      }),
      throwsFormatException,
    );
  });

  test('Reject incorrect pagination cursor', () {
    expect(
      () => WalletTransactionPage.fromJson({
        'success': true,
        'transactions': [validTransaction(2)],
        'has_more': true,
        'next_before_id': 9,
      }),
      throwsFormatException,
    );
  });

  test('Empty transaction history', () {
    final page = WalletTransactionPage.fromJson({
      'success': true,
      'transactions': [],
      'has_more': false,
      'next_before_id': null,
    });

    expect(page.transactions, isEmpty);
    expect(page.hasMore, false);
  });
}
