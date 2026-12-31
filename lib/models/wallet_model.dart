Map<String, dynamic> walletObject(Object? value) {
  if (value is! Map) {
    throw const FormatException('Invalid wallet response');
  }
  return Map<String, dynamic>.from(value);
}

int walletInt(Object? value, {int minimum = 0}) {
  if (value is! int || value < minimum) {
    throw const FormatException('Invalid wallet amount');
  }
  return value;
}

String walletMoney(int paise) {
  final rupees = paise ~/ 100;
  final fraction = (paise % 100).toString().padLeft(2, '0');
  return '\u20B9$rupees.$fraction';
}

class WalletModel {
  final int balancePaise;
  final int reservedPaise;
  final int availablePaise;
  final String status;
  final bool topUpEnabled;
  final bool ridePaymentEnabled;
  final bool cashEnabled;

  const WalletModel({
    required this.balancePaise,
    required this.reservedPaise,
    required this.availablePaise,
    required this.status,
    required this.topUpEnabled,
    required this.ridePaymentEnabled,
    required this.cashEnabled,
  });

  factory WalletModel.fromJson(Map<String, dynamic> json) {
    if (json['success'] != true) {
      throw const FormatException('Wallet request failed');
    }

    final wallet = walletObject(json['wallet']);
    final features = walletObject(json['features']);

    final balance = walletInt(wallet['balance_paise']);
    final reserved = walletInt(wallet['reserved_paise']);
    final available = walletInt(wallet['available_paise']);

    if (wallet['currency'] != 'INR' ||
        reserved > balance ||
        available != balance - reserved ||
        wallet['status'] is! String ||
        features['top_up_enabled'] is! bool ||
        features['ride_payment_enabled'] is! bool ||
        features['cash_enabled'] is! bool) {
      throw const FormatException('Invalid wallet data');
    }

    return WalletModel(
      balancePaise: balance,
      reservedPaise: reserved,
      availablePaise: available,
      status: wallet['status'] as String,
      topUpEnabled: features['top_up_enabled'] as bool,
      ridePaymentEnabled: features['ride_payment_enabled'] as bool,
      cashEnabled: features['cash_enabled'] as bool,
    );
  }
}

class WalletTransaction {
  final int id;
  final String direction;
  final String type;
  final int amountPaise;
  final int balanceAfterPaise;
  final String reference;
  final DateTime createdAt;

  const WalletTransaction({
    required this.id,
    required this.direction,
    required this.type,
    required this.amountPaise,
    required this.balanceAfterPaise,
    required this.reference,
    required this.createdAt,
  });

  bool get isCredit => direction == 'credit';

  bool get isTest => type.startsWith('test_');

  String get title {
    switch (type) {
      case 'test_credit':
        return 'Development credit';
      case 'test_debit':
        return 'Development debit';
      case 'test_ride_cancellation_fee':
        return 'Ride cancellation fee';
      case 'test_ride_refund':
        return 'Ride refund received';
      case 'test_ride_payment':
        return 'Development ride payment';
      case 'test_razorpay_topup':
        return 'Test wallet top-up';
      case 'top_up':
        return 'Wallet top-up';
      case 'ride_payment':
        return 'Ride payment';
      case 'refund':
        return 'Refund';
      default:
        return 'Wallet transaction';
    }
  }

  factory WalletTransaction.fromJson(Map<String, dynamic> json) {
    final direction = json['direction'];
    final type = json['type'];
    final reference = json['reference'];
    final timestamp = json['created_at'];

    if (json['currency'] != 'INR' ||
        !['credit', 'debit'].contains(direction) ||
        type is! String ||
        reference is! String ||
        timestamp is! String) {
      throw const FormatException('Invalid transaction');
    }

    final date = DateTime.tryParse(timestamp);

    if (date == null || !date.isUtc) {
      throw const FormatException('Invalid transaction date');
    }

    return WalletTransaction(
      id: walletInt(json['id'], minimum: 1),
      direction: direction as String,
      type: type,
      amountPaise: walletInt(json['amount_paise'], minimum: 1),
      balanceAfterPaise: walletInt(json['balance_after_paise']),
      reference: reference,
      createdAt: date,
    );
  }
}

class WalletTransactionPage {
  final List<WalletTransaction> transactions;
  final bool hasMore;
  final int? nextBeforeId;

  const WalletTransactionPage({
    required this.transactions,
    required this.hasMore,
    required this.nextBeforeId,
  });

  factory WalletTransactionPage.fromJson(Map<String, dynamic> json) {
    if (json['success'] != true ||
        json['transactions'] is! List ||
        json['has_more'] is! bool) {
      throw const FormatException('Invalid transaction history');
    }

    final items = (json['transactions'] as List)
        .map((item) => WalletTransaction.fromJson(walletObject(item)))
        .toList();

    final more = json['has_more'] as bool;
    final cursor = json['next_before_id'];

    for (var i = 1; i < items.length; i++) {
      if (items[i].id >= items[i - 1].id) {
        throw const FormatException('Invalid transaction ordering');
      }
    }

    if (more && (items.isEmpty || cursor != items.last.id)) {
      throw const FormatException('Invalid history cursor');
    }

    if (!more && cursor != null) {
      throw const FormatException('Unexpected history cursor');
    }

    return WalletTransactionPage(
      transactions: List.unmodifiable(items),
      hasMore: more,
      nextBeforeId: more ? walletInt(cursor, minimum: 1) : null,
    );
  }
}
