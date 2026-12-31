import 'package:veygo_ride/core/widgets/veygo_states.dart';

import 'widgets/wallet_transaction_header.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/design/veygo_responsive.dart';

import 'package:flutter/services.dart';

import '../../../../models/wallet_model.dart';
import '../../../../services/wallet_service.dart';

const _green = Color(0xFF02CA51);
const _darkGreen = Color(0xFF00A943);
const _background = Color(0xFFF2FAF5);
const _secondary = Color(0xFF64748B);

class PaymentActivityScreen extends StatefulWidget {
  final WalletService service;
  final String category;
  final int? transactionId;

  const PaymentActivityScreen({
    super.key,
    required this.service,
    required this.category,
    this.transactionId,
  });

  @override
  State<PaymentActivityScreen> createState() => _PaymentActivityScreenState();
}

class _PaymentActivityScreenState extends State<PaymentActivityScreen>
    with WidgetsBindingObserver {
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic>? _receipt;

  bool _loading = true;
  bool _foreground = true;
  String? _error;
  int? _cursor;
  int _request = 0;
  Timer? _timer;

  bool get _isReceipt => widget.category == 'receipt';

  bool get _notifications => widget.category == 'notifications';

  bool get _current => mounted && widget.service.isCurrent && _foreground;

  String get _title => _isReceipt
      ? 'Digital receipt'
      : _notifications
      ? 'Notifications'
      : 'Payment history';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted && !widget.service.isCurrent) {
        if (_items.isNotEmpty ||
            _receipt != null ||
            _loading ||
            _error != 'Please sign in again.') {
          _clear('Please sign in again.');
        }
      }
    });

    _load();
  }

  void _clear(String? message) {
    _request++;

    setState(() {
      _items = [];
      _receipt = null;
      _cursor = null;
      _loading = false;
      _error = message;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;

    if (_foreground && widget.service.isCurrent) {
      _load();
    } else {
      _clear(null);
    }
  }

  Future<void> _load({bool more = false}) async {
    if (!mounted || !_current) return;
    if (more && (_loading || _cursor == null)) return;

    final request = ++_request;
    final before = more ? _cursor : null;

    setState(() {
      _loading = true;
      _error = null;

      if (!more) {
        _items = [];
        _receipt = null;
        _cursor = null;
      }
    });

    try {
      if (_isReceipt) {
        final receipt = await widget.service.receipt(widget.transactionId!);

        if (!_current || request != _request) return;

        setState(() {
          _receipt = receipt;
          _loading = false;
        });

        return;
      }

      final data = await widget.service.paymentActivity(
        widget.category,
        beforeId: before,
      );

      if (!_current || request != _request) return;

      final raw = data[widget.category];

      if (raw is! List || data['has_more'] is! bool) {
        throw const FormatException('Invalid activity');
      }

      final rows = raw.map(walletObject).toList();

      int? previous = before;

      for (final row in rows) {
        final id = _notifications ? row['transaction_id'] : row['id'];

        final amount = row['amount_paise'];

        if (id is! int ||
            id <= 0 ||
            amount is! int ||
            amount <= 0 ||
            row['currency'] != 'INR' ||
            (previous != null && id >= previous)) {
          throw const FormatException('Invalid payment record');
        }

        previous = id;
      }

      final next = data['next_before_id'];

      if (data['has_more'] == true &&
          (rows.isEmpty || next is! int || next != previous)) {
        throw const FormatException('Invalid pagination');
      }

      setState(() {
        _items = more ? [..._items, ...rows] : rows;
        _cursor = data['has_more'] == true ? next as int : null;
        _loading = false;
      });
    } catch (_) {
      if (!_current || request != _request) return;

      setState(() {
        _loading = false;
        _error = 'Unable to load payment information.';
      });
    }
  }

  String _date(dynamic raw) {
    final value = raw?.toString() ?? '';

    final normalized = value.contains('T')
        ? value
        : '${value.replaceFirst(' ', 'T')}Z';

    final parsed = DateTime.tryParse(normalized);

    if (parsed == null) return 'Date unavailable';

    final local = parsed.toLocal();

    return '${MaterialLocalizations.of(context).formatMediumDate(local)}'
        ' - ${TimeOfDay.fromDateTime(local).format(context)}';
  }

  Widget _row(String title, String value) {
    return ListTile(
      title: Text(
        title,
        style: const TextStyle(color: _secondary, fontSize: 13),
      ),
      subtitle: SelectableText(
        value,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
      ),
    );
  }

  Widget _receiptBody() {
    final receipt = _receipt!;

    final item = WalletTransaction.fromJson(
      walletObject(receipt['transaction']),
    );

    final gateway = receipt['gateway'] == null
        ? null
        : walletObject(receipt['gateway']);

    final number = receipt['receipt_number'].toString();

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        WalletTransactionHeader(
          amount: walletMoney(item.amountPaise),
          title: item.title,
          description: 'Recorded in wallet ledger',
          icon: Icons.receipt_long_outlined,
          dark: false,
        ),
        const SizedBox(height: 24),
        Card(
          color: Colors.white,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: const BorderSide(color: Color(0xFFE5EEE8)),
          ),
          child: Column(
            children: [
              _row('Receipt number', number),
              _row('Merchant', 'VEYGO'),
              _row('Transaction ID', item.id.toString()),
              _row('Reference', item.reference),
              _row('Date', _date(item.createdAt.toUtc().toIso8601String())),
              _row('Direction', item.isCredit ? 'Credit' : 'Debit'),
              _row('Status', 'Recorded in wallet ledger'),
              if (gateway != null) ...[
                const Divider(),
                _row('Razorpay order', gateway['razorpay_order_id'].toString()),
                _row(
                  'Razorpay payment',
                  gateway['razorpay_payment_id'].toString(),
                ),
                _row('Gateway status', gateway['status'].toString()),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: _green,
            foregroundColor: const Color(0xFF040403),
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          onPressed: () async {
            if (!mounted || !_current) return;

            final text = [
              'VEYGO - TEST RECEIPT',
              'Receipt: $number',
              'Transaction: ${item.id}',
              'Amount: ${walletMoney(item.amountPaise)}',
              'Type: ${item.title}',
              'Reference: ${item.reference}',
              'Date: ${item.createdAt.toUtc().toIso8601String()}',
              if (gateway != null) 'Payment: ${gateway['razorpay_payment_id']}',
              'Test transaction acknowledgement. Not a tax invoice.',
            ].join('\n');

            await Clipboard.setData(ClipboardData(text: text));

            if (!mounted || !_current) return;

            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('Receipt copied')));
          },
          icon: const Icon(Icons.copy),
          label: const Text('Copy receipt'),
        ),
        const SizedBox(height: 12),
        const Text(
          'Test receipt. Not a tax invoice.',
          textAlign: TextAlign.center,
          style: TextStyle(color: _secondary),
        ),
      ],
    );
  }

  Widget _activityHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: const Color(0xFF040403),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text.rich(
                  TextSpan(
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 25,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.8,
                    ),
                    children: [
                      TextSpan(text: 'VEY'),
                      TextSpan(
                        text: 'GO',
                        style: TextStyle(color: _green),
                      ),
                    ],
                  ),
                  semanticsLabel: 'VEYGO',
                ),
              ),
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: const Color(0xFF193523),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(
                  _notifications
                      ? Icons.notifications_none
                      : Icons.receipt_long_outlined,
                  color: _green,
                  size: 25,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            _notifications ? 'Payment activity' : 'Your payments',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 25,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _notifications
                ? 'View your wallet payment updates.'
                : 'View your wallet top-ups and payment status.',
            style: const TextStyle(
              color: Color(0xFFB7C5BD),
              fontSize: 13,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  String _paymentStatusLabel(String status) {
    switch (status) {
      case 'credited':
        return 'Credited successfully';

      case 'failed':
        return 'Payment failed';

      case 'cancelled':
        return 'Payment cancelled';

      case 'creating':
        return 'Creating payment order';

      case 'created':
        return 'Payment order created';

      case 'pending':
        return 'Payment pending';

      default:
        return status.isEmpty
            ? 'Payment status unavailable'
            : 'Order status: $status';
    }
  }

  Color _paymentStatusColor(String status) {
    switch (status) {
      case 'credited':
        return const Color(0xFF008A37);

      case 'failed':
      case 'cancelled':
        return const Color(0xFFB91C1C);

      case 'creating':
      case 'created':
      case 'pending':
        return const Color(0xFFA16207);

      default:
        return _secondary;
    }
  }

  IconData _paymentStatusIcon(String status) {
    switch (status) {
      case 'credited':
        return Icons.check_circle_outline;

      case 'failed':
      case 'cancelled':
        return Icons.error_outline;

      case 'creating':
      case 'created':
      case 'pending':
        return Icons.schedule;

      default:
        return Icons.info_outline;
    }
  }

  Widget _activityTile(Map<String, dynamic> item) {
    final status = item['status']?.toString() ?? '';
    final category = item['category']?.toString() ?? '';

    final title = _notifications
        ? item['title']?.toString() ?? 'Payment activity'
        : 'Wallet top-up';

    final subtitle = _notifications
        ? item['message']?.toString() ?? ''
        : _paymentStatusLabel(status);

    final rawAmount = item['amount_paise'];

    final amount = rawAmount is int && rawAmount >= 0
        ? walletMoney(rawAmount)
        : 'Unavailable';

    final transactionId = item['transaction_id'];

    final canOpenReceipt =
        _notifications && _current && transactionId is int && transactionId > 0;

    final statusColor = _notifications
        ? _secondary
        : _paymentStatusColor(status);

    final statusIcon = _notifications
        ? Icons.info_outline
        : _paymentStatusIcon(status);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Color(0xFFE5EEE8)),
        ),
        child: InkWell(
          onTap: canOpenReceipt
              ? () {
                  if (!mounted || !_current) {
                    return;
                  }

                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PaymentActivityScreen(
                        service: widget.service,
                        category: 'receipt',
                        transactionId: transactionId,
                      ),
                    ),
                  );
                }
              : null,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8F8EE),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Icon(
                        category == 'refund'
                            ? Icons.replay
                            : _notifications
                            ? Icons.notifications_none
                            : Icons.account_balance_wallet_outlined,
                        color: _darkGreen,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              color: Color(0xFF111820),
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            _date(item['created_at']),
                            style: const TextStyle(
                              color: _secondary,
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  amount,
                  style: const TextStyle(
                    color: Color(0xFF111820),
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 14),
                const Divider(height: 1, color: Color(0xFFE5EEE8)),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(statusIcon, color: statusColor, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        subtitle,
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          height: 1.4,
                        ),
                      ),
                    ),
                    if (canOpenReceipt)
                      const Icon(Icons.chevron_right, color: _secondary),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _emptyActivity() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 34),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE5EEE8)),
      ),
      child: Column(
        children: [
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              color: const Color(0xFFE8F8EE),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Icon(
              _notifications
                  ? Icons.notifications_none
                  : Icons.receipt_long_outlined,
              color: _darkGreen,
              size: 35,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            _notifications
                ? 'No payment notifications yet'
                : 'No payment orders yet',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF111820),
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _notifications
                ? 'Your payment updates will appear here.'
                : 'Your wallet top-up orders will appear here.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _secondary,
              fontSize: 13,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    if (!_foreground) return const SizedBox.shrink();

    if (!widget.service.isCurrent) {
      return const Center(child: Text('Please sign in again.'));
    }

    if (_loading && _items.isEmpty) {
      return const VeygoLoadingState();
    }

    if (_isReceipt && _receipt != null) {
      return _receiptBody();
    }

    if (_isReceipt) {
      return VeygoErrorState(
        title: 'Unable to load receipt',
        message: _error ?? 'Please try again.',
        onRetry: _loading ? null : () => _load(),
      );
    }

    return RefreshIndicator(
      color: _darkGreen,
      onRefresh: () => _load(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          _activityHeader(),
          const SizedBox(height: 14),
          const Row(
            children: [
              Icon(Icons.info_outline, color: _secondary, size: 17),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Test payments only',
                  style: TextStyle(color: _secondary, fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_items.isEmpty && _error == null) _emptyActivity(),

          ..._items.map(_activityTile),
          if (_error != null)
            VeygoErrorState(
              title: 'Unable to load payment activity',
              message: _error!,
              onRetry: _loading ? null : () => _load(),
            ),
          if (_cursor != null)
            OutlinedButton(
              onPressed: _loading ? null : () => _load(more: true),
              child: Text(_loading ? 'Loading...' : 'Load more'),
            ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _request++;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        centerTitle: true,
        title: Text(_title),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading || !_current ? null : () => _load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: VeygoResponsiveContent(
          maxWidth: VeygoResponsive.contentMaxWidth,
          padded: false,
          child: _body(),
        ),
      ),
    );
  }
}
