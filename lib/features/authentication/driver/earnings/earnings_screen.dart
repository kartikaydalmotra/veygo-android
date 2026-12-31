import 'package:veygo_ride/core/widgets/veygo_states.dart';

import '../settlements/settlement_screen.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/design/veygo_responsive.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/ride_id_formatter.dart';

class EarningsScreen extends StatefulWidget {
  const EarningsScreen({super.key});

  @override
  State<EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends State<EarningsScreen>
    with WidgetsBindingObserver {
  final _api = ApiClient.instance;

  Map<String, dynamic>? _summary;
  List<Map<String, dynamic>> _rows = [];

  bool _loading = true;
  bool _foreground = true;
  String? _error;
  Timer? _timer;
  int _request = 0;
  late final int _generation;

  bool get _current =>
      mounted && _foreground && _api.isAuthenticationCurrent(_generation);

  @override
  void initState() {
    super.initState();

    _generation = _api.authenticationGeneration;
    WidgetsBinding.instance.addObserver(this);

    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted &&
          !_api.isAuthenticationCurrent(_generation) &&
          _error != 'Please sign in again.') {
        _clear('Please sign in again.');
      }
    });

    _load();
  }

  void _clear(String? error) {
    _request++;

    setState(() {
      _summary = null;
      _rows = [];
      _loading = false;
      _error = error;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;

    if (_current) {
      _load();
    } else {
      _clear(null);
    }
  }

  Future<void> _load() async {
    if (!_current) return;

    final request = ++_request;

    setState(() {
      _loading = true;
      _error = null;
      _summary = null;
      _rows = [];
    });

    try {
      final token = await _api.getToken();

      if (!_current || request != _request) return;

      if (token == null || token.isEmpty) {
        throw StateError('Authentication required');
      }

      final response = await _api.get(
        'veygo/v1/driver/earnings',
        expectedAccessToken: token,
      );

      if (!_current || request != _request) return;

      final data = Map<String, dynamic>.from(response.data as Map);

      if (data['success'] != true ||
          data['currency'] != 'INR' ||
          data['test_mode'] != true) {
        throw const FormatException('Invalid earnings response');
      }

      final summary = Map<String, dynamic>.from(data['summary'] as Map);

      final rows = (data['earnings'] as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();

      for (final key in [
        'rides',
        'gross_paise',
        'commission_paise',
        'net_paise',
        'cash_due_paise',
        'digital_due_paise',
        'review_count',
      ]) {
        final value = summary[key];

        if (value is! int || value < 0) {
          throw const FormatException('Invalid earnings amount');
        }
      }

      setState(() {
        _summary = summary;
        _rows = rows;
        _loading = false;
      });
    } catch (_) {
      if (!_current || request != _request) return;

      setState(() {
        _loading = false;
        _error = 'Unable to load earnings. Please retry.';
      });
    }
  }

  String _money(dynamic value) {
    final amount = int.tryParse(value.toString());

    if (amount == null || amount < 0) {
      return 'Unavailable';
    }

    final rupees = amount ~/ 100;
    final paise = (amount % 100).toString().padLeft(2, '0');

    return '\u20B9$rupees.$paise';
  }

  Widget _metric(String label, String value, IconData icon) {
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFFF2FAF5),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: AppTheme.greenDark, size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppTheme.heading,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                color: AppTheme.heading,
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _earningsDetail(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppTheme.secondaryText,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                color: AppTheme.heading,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _paymentBreakdown(Map<String, dynamic> row) {
    if (!_current) {
      return const SizedBox.shrink();
    }

    final payment = row['payment_method']?.toString();
    final recorded = row['review_status'] == 'recorded';

    final String method;
    final String paymentNotice;

    switch (payment) {
      case 'cash':
        method = 'Cash';
        paymentNotice =
            'Cash collection and platform commission '
            'require reconciliation.';
        break;
      case 'wallet':
        method = 'Wallet';
        paymentNotice =
            'Wallet earnings do not confirm that a '
            'driver payout has been completed.';
        break;
      case 'upi':
        method = 'UPI';
        paymentNotice =
            'Prepaid UPI earnings require settlement reconciliation.';
        break;
      case 'card':
        method = 'Card';
        paymentNotice =
            'Prepaid card earnings require settlement reconciliation.';
        break;
      default:
        method = 'Unavailable';
        paymentNotice = 'Payment method requires verification.';
    }

    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        leading: const Icon(
          Icons.receipt_long_outlined,
          color: AppTheme.greenDark,
          size: 21,
        ),
        iconColor: AppTheme.greenDark,
        collapsedIconColor: AppTheme.greenDark,
        title: const Text(
          'Payment details',
          style: TextStyle(
            color: AppTheme.greenDark,
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
        ),
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: const Color(0xFFF7FAF8),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _earningsDetail('Payment method', method),
                const Divider(height: 1, color: AppTheme.border),
                _earningsDetail(
                  'Earnings status',
                  recorded ? 'Provisional' : 'Review required',
                ),
                const Divider(height: 1, color: AppTheme.border),
                _earningsDetail(
                  'Settlement confirmation',
                  'Not available here',
                ),
                const SizedBox(height: 10),
                const Divider(color: AppTheme.border),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      color: AppTheme.secondaryText,
                      size: 18,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        paymentNotice,
                        style: const TextStyle(
                          color: AppTheme.secondaryText,
                          fontSize: 12,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text(
                  'Development mode. Refer to Settlements '
                  '& Withdrawals for settlement information.',
                  style: TextStyle(
                    color: AppTheme.secondaryText,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _premiumEarningsCard(Map<String, dynamic> row) {
    final payment = row['payment_method']?.toString();
    final recorded = row['review_status'] == 'recorded';

    final String paymentLabel;
    final IconData paymentIcon;

    switch (payment) {
      case 'cash':
        paymentLabel = 'Cash payment';
        paymentIcon = Icons.payments_outlined;
        break;
      case 'wallet':
        paymentLabel = 'Wallet payment';
        paymentIcon = Icons.account_balance_wallet_outlined;
        break;
      case 'upi':
        paymentLabel = 'UPI payment';
        paymentIcon = Icons.phone_android_outlined;
        break;
      case 'card':
        paymentLabel = 'Card payment';
        paymentIcon = Icons.credit_card_outlined;
        break;
      default:
        paymentLabel = 'Payment method unavailable';
        paymentIcon = Icons.receipt_long_outlined;
    }

    final bookingId = int.tryParse(row['booking_id'].toString());

    final reference = bookingId != null && bookingId > 0
        ? RideIdFormatter.format(bookingId)
        : 'Reference unavailable';

    final reviewColor = recorded
        ? AppTheme.secondaryText
        : const Color(0xFF92400E);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(21),
        border: Border.all(color: AppTheme.border),
      ),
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
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(paymentIcon, color: AppTheme.greenDark, size: 25),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      reference,
                      style: const TextStyle(
                        color: AppTheme.heading,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      paymentLabel,
                      style: const TextStyle(
                        color: AppTheme.secondaryText,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF2FAF5),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Net earnings',
                  style: TextStyle(color: AppTheme.secondaryText, fontSize: 12),
                ),
                const SizedBox(height: 5),
                Text(
                  _money(row['net_paise']),
                  style: const TextStyle(
                    color: AppTheme.greenDark,
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          _earningsDetail('Gross fare', _money(row['gross_paise'])),

          _earningsDetail('Veygo commission', _money(row['commission_paise'])),
          const Divider(color: AppTheme.border),
          _paymentBreakdown(row),

          const Divider(color: AppTheme.border),

          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                recorded
                    ? Icons.info_outline_rounded
                    : Icons.warning_amber_rounded,
                size: 17,
                color: reviewColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  recorded ? 'Provisional earnings' : 'Review required',
                  style: TextStyle(
                    color: reviewColor,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _body() {
    if (!_foreground) return const SizedBox.shrink();

    if (!_api.isAuthenticationCurrent(_generation)) {
      return const Center(child: Text('Please sign in again.'));
    }

    if (_loading) {
      return const VeygoLoadingState();
    }

    if (_summary == null) {
      return VeygoErrorState(
        title: 'Unable to load earnings',
        message: _error ?? 'Please try again.',
        onRetry: _load,
      );
    }

    final summary = _summary!;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: const Color(0xFF040403),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Total net earnings',
                  style: TextStyle(color: Colors.white),
                ),
                const SizedBox(height: 8),
                Text(
                  _money(summary['net_paise']),
                  style: const TextStyle(
                    color: Color(0xFF02CA51),
                    fontSize: 36,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Development mode - Provisional earnings',
                  style: TextStyle(color: Colors.white),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _metric(
            'Completed ride records',
            '${summary['rides']}',
            Icons.route_outlined,
          ),
          _metric(
            'Gross fares',
            _money(summary['gross_paise']),
            Icons.payments_outlined,
          ),
          _metric(
            'Veygo commission',
            _money(summary['commission_paise']),
            Icons.percent,
          ),
          _metric(
            'Cash commission due',
            _money(summary['cash_due_paise']),
            Icons.money_off,
          ),
          _metric(
            'Digital earnings payable',
            _money(summary['digital_due_paise']),
            Icons.account_balance_wallet_outlined,
          ),
          if (summary['review_count'] != 0)
            _metric(
              'Records requiring review',
              '${summary['review_count']}',
              Icons.warning_amber,
            ),
          const SizedBox(height: 16),
          const Text(
            'Payouts',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const Card(
            color: Colors.white,
            elevation: 0,
            child: ListTile(
              leading: Icon(Icons.lock_outline),
              title: Text('Withdraw earnings'),
              subtitle: Text('Unavailable in development mode'),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Recent ride earnings',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          if (_rows.isEmpty)
            const VeygoEmptyState(
              icon: Icons.account_balance_wallet_outlined,
              title: 'No ride earnings yet',
              message:
                  'Your completed ride earnings will '
                  'appear here once available.',
            ),
          ..._rows.map(_premiumEarningsCard),
          const SizedBox(height: 12),
          const Text(
            'Latest 100 ride records. Cash collection and '
            'refund adjustments require reconciliation.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.secondaryText),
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
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: SizedBox(
            height: 54,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF02CA51),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              icon: const Icon(Icons.account_balance_wallet_outlined),
              label: const Text(
                'Settlements & Withdrawals',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
              ),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SettlementScreen()),
                );
              },
            ),
          ),
        ),
      ),
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        centerTitle: true,
        title: const Text('Earnings'),
        actions: [
          IconButton(
            onPressed: _loading || !_current ? null : _load,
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
