import 'package:veygo_ride/core/widgets/veygo_states.dart';

import 'widgets/wallet_transaction_header.dart';
import 'payment_activity_screen.dart';

import 'dart:convert';
import 'dart:math';

import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../../services/auth_service.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/design/veygo_responsive.dart';

import 'package:flutter/services.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_config.dart';
import '../../../../models/wallet_model.dart';
import '../../../../services/wallet_controller.dart';
import '../../../../services/wallet_service.dart';

const _green = Color(0xFF02CA51);
const _darkGreen = Color(0xFF00A943);
const _background = Color(0xFFF2FAF5);
const _heading = Color(0xFF111820);
const _secondary = Color(0xFF64748B);

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen>
    with WidgetsBindingObserver {
  late final WalletController _controller;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    _controller = WalletController(
      WalletService(generation: ApiClient.instance.authenticationGeneration),
    );

    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _paymentSuccess);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _paymentFailure);

    _controller.refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;

    if (_foreground) {
      _controller.refresh();
    } else {
      _controller.hideFinancialData();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _razorpay.clear();
    _controller.dispose();
    super.dispose();
  }

  final Razorpay _razorpay = Razorpay();

  final FlutterSecureStorage _paymentStorage = const FlutterSecureStorage();

  bool _paymentBusy = false;
  String? _paymentStorageKey;
  String? _paymentToken;
  Map<String, dynamic>? _pendingPayment;

  bool get _paymentSessionValid => mounted && _controller.service.isCurrent;

  void _paymentMessage(String message) {
    if (!_paymentSessionValid) return;

    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<Map<String, dynamic>> _paymentPost(
    String action,
    Map<String, dynamic> data,
  ) async {
    _controller.service.ensureCurrent();

    final token = _paymentToken;

    if (token == null) {
      throw StateError('Authentication required');
    }

    final response = await ApiClient.instance.post(
      'veygo/v1/wallet/topup/$action',
      data: data,
      expectedAccessToken: token,
    );

    _controller.service.ensureCurrent();

    final result = walletObject(response.data);

    if (result['success'] != true) {
      throw StateError('Payment request failed');
    }

    return result;
  }

  Future<void> _savePending() async {
    final key = _paymentStorageKey;
    final pending = _pendingPayment;

    if (key == null || pending == null) {
      throw StateError('Pending payment unavailable');
    }

    await _paymentStorage.write(key: key, value: jsonEncode(pending));
  }

  Future<void> _finishPayment() async {
    final key = _paymentStorageKey;

    if (key != null) {
      await _paymentStorage.delete(key: key);
    }

    _pendingPayment = null;

    if (!_paymentSessionValid) return;

    _paymentMessage('Test payment verified. Wallet updated.');

    await _controller.refresh();
  }

  Future<void> _verifyPending() async {
    final pending = _pendingPayment;

    if (pending == null) {
      throw StateError('No pending payment');
    }

    await _paymentPost('verify', {
      'record_id': pending['record_id'],
      'payment_id': pending['payment_id'],
      'signature': pending['signature'],
    });

    await _finishPayment();
  }

  Future<void> _startTopup({bool recoveryOnly = false}) async {
    if (!recoveryOnly && !ApiConfig.testPaymentsAllowed) {
      return;
    }
    if (_paymentBusy || !_paymentSessionValid) return;

    setState(() => _paymentBusy = true);

    bool checkoutOpened = false;

    try {
      final token = await ApiClient.instance.getToken();

      _controller.service.ensureCurrent();

      if (token == null) {
        throw StateError('Authentication required');
      }

      final user = await AuthService().getCurrentUser();

      _controller.service.ensureCurrent();

      _paymentToken = token;
      _paymentStorageKey = 'veygo_topup_v1_${user.id}';

      final saved = await _paymentStorage.read(key: _paymentStorageKey!);

      _controller.service.ensureCurrent();

      if (!mounted) return;

      if (saved != null) {
        _pendingPayment = walletObject(jsonDecode(saved));

        if (_pendingPayment!['account_id'] != user.id) {
          throw StateError('Payment account mismatch');
        }

        if (_pendingPayment!['signature'] != null) {
          await _verifyPending();
          return;
        }
      } else {
        _pendingPayment = null;

        if (recoveryOnly) {
          _paymentMessage('No pending payment found.');
          return;
        }

        final wallet = _controller.wallet;

        if (wallet == null ||
            !wallet.topUpEnabled ||
            wallet.status != 'active') {
          _paymentMessage('Test top-ups are disabled.');
          return;
        }

        final amount = await showModalBottomSheet<int>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          backgroundColor: Colors.white,
          showDragHandle: true,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          builder: (_) => _WalletTopupSheet(
            controller: _controller,
            isSessionValid: () => _paymentSessionValid && _foreground,
          ),
        );

        if (amount == null || !_paymentSessionValid || !_foreground) {
          return;
        }

        final currentWallet = _controller.wallet;

        if (currentWallet == null ||
            !currentWallet.topUpEnabled ||
            currentWallet.status != 'active' ||
            !const [5000, 10000, 20000, 50000].contains(amount) ||
            currentWallet.balancePaise + amount > 500000) {
          _paymentMessage(
            'Wallet availability changed. Refresh and try again.',
          );
          return;
        }

        final random = Random.secure();

        final requestKey = List.generate(
          32,
          (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();

        _pendingPayment = {
          'account_id': user.id,
          'request_key': requestKey,
          'amount_paise': amount,
        };

        await _savePending();
      }

      final pending = _pendingPayment!;

      var order = await _paymentPost('recover', {
        'request_key': pending['request_key'],
      });

      if (order['found'] == false) {
        if (recoveryOnly) {
          _paymentMessage('Order creation is pending.');
          return;
        }

        if (_controller.wallet?.topUpEnabled != true) {
          _paymentMessage('Test top-ups are disabled.');
          return;
        }

        order = await _paymentPost('create', {
          'request_key': pending['request_key'],
          'amount_paise': pending['amount_paise'],
        });
      }

      if (order['test_mode'] != true ||
          order['currency'] != 'INR' ||
          order['amount_paise'] != pending['amount_paise']) {
        throw StateError('Payment order mismatch');
      }

      if (order['status'] == 'credited') {
        await _finishPayment();
        return;
      }

      if (recoveryOnly || pending['order_id'] != null) {
        _paymentMessage(
          'Existing payment pending. Do not pay again until reconciled.',
        );
        return;
      }

      final orderId = order['order_id'];
      final keyId = order['key_id'];

      if (order['status'] != 'created' ||
          order['record_id'] is! int ||
          orderId is! String ||
          !orderId.startsWith('order_') ||
          keyId is! String ||
          !keyId.startsWith('rzp_test_')) {
        throw StateError('Payment order is not ready');
      }

      pending['record_id'] = order['record_id'];
      pending['order_id'] = orderId;

      await _savePending();

      if (!_paymentSessionValid ||
          !_foreground ||
          _controller.wallet?.topUpEnabled != true) {
        return;
      }

      if (!ApiConfig.testPaymentsAllowed) {
        throw StateError('Test checkout is disabled in this environment.');
      }

      _razorpay.open({
        'key': keyId,
        'amount': pending['amount_paise'],
        'currency': 'INR',
        'order_id': orderId,
        'name': 'VEYGO',
        'description': 'Test wallet top-up',
        'theme': {'color': '#02CA51'},
        'retry': {'enabled': false},
      });

      checkoutOpened = true;
    } catch (_) {
      _paymentMessage('Payment incomplete. Use Recover Payment.');
    } finally {
      if (!checkoutOpened && mounted) {
        setState(() => _paymentBusy = false);
      }
    }
  }

  Future<void> _paymentSuccess(PaymentSuccessResponse response) async {
    try {
      final pending = _pendingPayment;

      if (pending == null ||
          response.orderId != pending['order_id'] ||
          response.paymentId == null ||
          response.signature == null) {
        throw StateError('Invalid checkout response');
      }

      pending['payment_id'] = response.paymentId;
      pending['signature'] = response.signature;

      await _savePending();

      if (!_paymentSessionValid) return;

      await _verifyPending();
    } catch (_) {
      _paymentMessage('Verification pending. Use Recover Payment.');
    } finally {
      if (mounted) {
        setState(() => _paymentBusy = false);
      }
    }
  }

  void _paymentFailure(PaymentFailureResponse response) {
    if (!mounted) return;

    setState(() => _paymentBusy = false);

    _paymentMessage('Checkout closed. Pending order retained.');
  }

  Future<void> _openActivity(bool notifications) async {
    if (!_paymentSessionValid || _paymentBusy || !_foreground) return;

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PaymentActivityScreen(
          service: _controller.service,
          category: notifications ? 'notifications' : 'payments',
        ),
      ),
    );

    if (_paymentSessionValid && _foreground) {
      await _controller.refresh();
    }
  }

  Future<void> _openTransaction(WalletTransaction item) async {
    if (_controller.sessionLost) return;

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _TransactionDetailsScreen(
          service: _controller.service,
          transactionId: item.id,
        ),
      ),
    );

    if (mounted && _foreground) {
      await _controller.refresh();
    }
  }

  String _date(DateTime value) {
    final local = value.toLocal();
    final date = MaterialLocalizations.of(context).formatMediumDate(local);
    final time = TimeOfDay.fromDateTime(local).format(context);

    return '$date • $time';
  }

  Widget _balanceCard(WalletModel wallet) {
    final canTopUp =
        wallet.topUpEnabled &&
        wallet.status == 'active' &&
        !_paymentBusy &&
        _paymentSessionValid &&
        _foreground;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: const Color(0xFF040403),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: const Color(0xFF26382D)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text.rich(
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
          const SizedBox(height: 14),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Available balance',
                  style: TextStyle(
                    color: Color(0xFFB7C5BD),
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: const Color(0xFF193523),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(
                  Icons.account_balance_wallet_outlined,
                  color: Color(0xFF02CA51),
                  size: 25,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            walletMoney(wallet.availablePaise),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 38,
              fontWeight: FontWeight.w900,
              letterSpacing: -1.2,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 10),
          const Row(
            children: [
              Icon(
                Icons.verified_user_outlined,
                color: Color(0xFF02CA51),
                size: 15,
              ),
              SizedBox(width: 7),
              Flexible(
                child: Text(
                  'Server-verified balance',
                  style: TextStyle(
                    color: Color(0xFFB7C5BD),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Divider(height: 1, color: Color(0xFF344039)),
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, constraints) {
              final stacked =
                  constraints.maxWidth < 240 ||
                  MediaQuery.textScalerOf(context).scale(14) > 20;

              final total = _balanceMetric(
                'Total balance',
                walletMoney(wallet.balancePaise),
              );

              final reserved = _balanceMetric(
                'Reserved funds',
                walletMoney(wallet.reservedPaise),
              );

              if (stacked) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [total, const SizedBox(height: 16), reserved],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: total),
                  const SizedBox(width: 16),
                  Expanded(child: reserved),
                ],
              );
            },
          ),
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF02CA51),
                foregroundColor: const Color(0xFF040403),
                disabledBackgroundColor: const Color(0xFF26382D),
                disabledForegroundColor: const Color(0xFFB7C5BD),
                padding: const EdgeInsets.symmetric(
                  vertical: 16,
                  horizontal: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: canTopUp ? () => _startTopup() : null,
              icon: _paymentBusy
                  ? const SizedBox(
                      width: 19,
                      height: 19,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFFB7C5BD),
                      ),
                    )
                  : const Icon(Icons.add_circle_outline),
              label: Text(
                _paymentBusy
                    ? 'Processing...'
                    : !wallet.topUpEnabled
                    ? 'Add Money - Disabled'
                    : wallet.status != 'active'
                    ? 'Wallet restricted'
                    : 'Add Money',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _balanceMetric(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFFB7C5BD),
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }

  Widget _walletActionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
  }) {
    final enabled = onTap != null;

    return Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Color(0xFFE5EEE8)),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: enabled
                      ? const Color(0xFFE8F8EE)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  icon,
                  color: enabled ? _darkGreen : _secondary,
                  size: 24,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                style: TextStyle(
                  color: enabled ? _heading : _secondary,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: const TextStyle(
                  color: _secondary,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _walletActions() {
    final enabled = !_paymentBusy && _paymentSessionValid && _foreground;

    return LayoutBuilder(
      builder: (context, constraints) {
        final history = _walletActionTile(
          icon: Icons.receipt_long_outlined,
          title: 'Payment history',
          subtitle: 'Top-ups and payment status',
          onTap: enabled ? () => _openActivity(false) : null,
        );

        final recovery = _walletActionTile(
          icon: Icons.restore,
          title: 'Recover Payment',
          subtitle: 'Verify pending payments',
          onTap: enabled
              ? () {
                  if (!_foreground || !_paymentSessionValid || _paymentBusy) {
                    return;
                  }

                  _startTopup(recoveryOnly: true);
                }
              : null,
        );

        final stacked =
            constraints.maxWidth < 300 ||
            MediaQuery.textScalerOf(context).scale(15) > 21;

        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [history, const SizedBox(height: 12), recovery],
          );
        }

        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: history),
              const SizedBox(width: 12),
              Expanded(child: recovery),
            ],
          ),
        );
      },
    );
  }

  IconData _transactionIcon(WalletTransaction item) {
    switch (item.type) {
      case 'top_up':
      case 'test_razorpay_topup':
        return Icons.account_balance_wallet_outlined;

      case 'ride_payment':
      case 'test_ride_payment':
        return Icons.directions_car_outlined;

      case 'refund':
      case 'test_ride_refund':
        return Icons.replay;

      case 'test_ride_cancellation_fee':
        return Icons.receipt_long_outlined;

      default:
        return item.isCredit ? Icons.south_west : Icons.north_east;
    }
  }

  String _transactionTitle(WalletTransaction item) {
    switch (item.type) {
      case 'test_credit':
        return 'Wallet credit';

      case 'test_debit':
        return 'Wallet debit';

      case 'test_razorpay_topup':
        return 'Wallet top-up';

      case 'test_ride_payment':
        return 'Ride payment';

      default:
        return item.title;
    }
  }

  Widget _transactionTile(WalletTransaction item) {
    final credit = item.isCredit;

    final color = credit ? const Color(0xFF008A37) : _heading;

    final amount = '${credit ? '+' : '\u2212'}${walletMoney(item.amountPaise)}';

    final canOpen =
        _foreground && _paymentSessionValid && !_controller.sessionLost;

    return Material(
      key: ValueKey(item.id),
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFFE5EEE8)),
      ),
      child: InkWell(
        onTap: canOpen
            ? () {
                if (!_foreground ||
                    !_paymentSessionValid ||
                    _controller.sessionLost) {
                  return;
                }

                _openTransaction(item);
              }
            : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final stacked =
                  constraints.maxWidth < 290 ||
                  MediaQuery.textScalerOf(context).scale(14) > 20;

              final icon = Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: credit
                      ? const Color(0xFFE8F8EE)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(
                  _transactionIcon(item),
                  color: credit ? _darkGreen : _secondary,
                  size: 23,
                ),
              );

              final details = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _transactionTitle(item),
                    style: const TextStyle(
                      color: _heading,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    _date(item.createdAt),
                    style: const TextStyle(
                      color: _secondary,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                  if (item.isTest) ...[
                    const SizedBox(height: 5),
                    const Text(
                      'Test transaction',
                      style: TextStyle(
                        color: _secondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              );

              final amountText = Text(
                amount,
                textAlign: stacked ? TextAlign.start : TextAlign.end,
                style: TextStyle(
                  color: color,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              );

              if (stacked) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    icon,
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          details,
                          const SizedBox(height: 10),
                          amountText,
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.chevron_right,
                      color: _secondary,
                      size: 19,
                    ),
                  ],
                );
              }

              return Row(
                children: [
                  icon,
                  const SizedBox(width: 12),
                  Expanded(child: details),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        amountText,
                        const SizedBox(height: 6),
                        const Icon(
                          Icons.chevron_right,
                          color: _secondary,
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _emptyHistory() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 32),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE5EEE8)),
      ),
      child: Column(
        children: [
          Container(
            width: 78,
            height: 78,
            decoration: BoxDecoration(
              color: const Color(0xFFE8F8EE),
              borderRadius: BorderRadius.circular(25),
            ),
            child: const Icon(
              Icons.receipt_long_outlined,
              color: _darkGreen,
              size: 36,
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'No transactions yet',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _heading,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Your wallet top-ups, ride payments '
            'and refunds will appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(color: _secondary, fontSize: 13, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _message(String message, {bool retry = false}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.info_outline, color: _secondary, size: 42),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            if (retry)
              FilledButton(
                onPressed: _controller.refresh,
                child: const Text('Try again'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (!_foreground) {
      return const SizedBox.shrink();
    }

    if (_controller.sessionLost) {
      return _message('Please sign in again to access your wallet.');
    }

    if (_controller.loading) {
      return const VeygoLoadingState();
    }

    final wallet = _controller.wallet;

    if (wallet == null) {
      return VeygoErrorState(
        title: 'Wallet unavailable',
        message: _controller.error ?? 'Check your connection and try again.',
        onRetry: _paymentBusy ? null : _controller.refresh,
      );
    }

    return RefreshIndicator(
      onRefresh: _controller.refresh,
      color: _darkGreen,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
        children: [
          _balanceCard(wallet),
          const SizedBox(height: 14),
          _walletActions(),
          const SizedBox(height: 12),
          const Text(
            'Real-money top-ups are not enabled.',
            style: TextStyle(color: _secondary, fontSize: 12),
          ),
          if (wallet.status != 'active')
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('Your wallet is currently restricted.'),
            ),

          const SizedBox(height: 24),
          const Text(
            'Transaction history',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          if (_controller.transactions.isEmpty && _controller.error == null)
            _emptyHistory()
          else
            ..._controller.transactions.map(_transactionTile),
          if (_controller.error != null)
            VeygoErrorState(
              title: 'Wallet information incomplete',
              message: _controller.error!,
              onRetry: _paymentBusy || _controller.loadingMore
                  ? null
                  : _controller.refresh,
            ),
          if (_controller.hasMore)
            OutlinedButton(
              onPressed: _controller.loadingMore ? null : _controller.loadMore,
              child: Text(
                _controller.loadingMore
                    ? 'Loading...'
                    : 'Load more transactions',
              ),
            ),
          const SizedBox(height: 24),
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.verified_user_outlined, color: _darkGreen, size: 18),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Balance verified by Veygo server',
                  style: TextStyle(color: _secondary, fontSize: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: _background,
          appBar: AppBar(
            backgroundColor: Colors.white,
            foregroundColor: _heading,
            centerTitle: true,
            title: const Text('My Wallet'),
            actions: [
              IconButton(
                tooltip: 'Refresh wallet',
                onPressed: _controller.loading || _controller.sessionLost
                    ? null
                    : _controller.refresh,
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
      },
    );
  }
}

class _WalletTopupSheet extends StatefulWidget {
  final WalletController controller;
  final bool Function() isSessionValid;

  const _WalletTopupSheet({
    required this.controller,
    required this.isSessionValid,
  });

  @override
  State<_WalletTopupSheet> createState() => _WalletTopupSheetState();
}

class _WalletTopupSheetState extends State<_WalletTopupSheet>
    with WidgetsBindingObserver {
  static const _amounts = [5000, 10000, 20000, 50000];

  int? _selectedPaise;
  bool _foreground = true;
  bool _closing = false;
  Timer? _sessionTimer;

  bool get _current =>
      mounted &&
      _foreground &&
      widget.isSessionValid() &&
      !widget.controller.sessionLost;

  bool _allowed(int amount) {
    final wallet = widget.controller.wallet;

    return _current &&
        !widget.controller.loading &&
        wallet != null &&
        wallet.topUpEnabled &&
        wallet.status == 'active' &&
        _amounts.contains(amount) &&
        wallet.balancePaise + amount <= 500000;
  }

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    _sessionTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted || _closing) {
        return;
      }

      if (!_current && _selectedPaise != null) {
        setState(() => _selectedPaise = null);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) {
      return;
    }

    setState(() {
      _foreground = state == AppLifecycleState.resumed;

      if (!_foreground) {
        _selectedPaise = null;
      }
    });
  }

  @override
  void dispose() {
    _sessionTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _continue() {
    final amount = _selectedPaise;

    if (_closing || amount == null || !_allowed(amount)) {
      return;
    }

    setState(() => _closing = true);

    Navigator.of(context).pop(amount);
  }

  Widget _amountTile(int amount) {
    final available = _allowed(amount);
    final selected = available && _selectedPaise == amount;

    return Semantics(
      selected: selected,
      button: true,
      enabled: available,
      child: Material(
        color: selected
            ? const Color(0xFFE8F8EE)
            : available
            ? Colors.white
            : const Color(0xFFF1F5F9),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? _green : const Color(0xFFE5EEE8),
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: available && !_closing
              ? () {
                  if (_allowed(amount)) {
                    setState(() => _selectedPaise = amount);
                  }
                }
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
            child: Text(
              walletMoney(amount),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: !available
                    ? _secondary
                    : selected
                    ? _darkGreen
                    : _heading,
                fontSize: 19,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _notice(String message) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, color: _secondary, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: _secondary,
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final selected = _selectedPaise;

        final canContinue = !_closing && selected != null && _allowed(selected);

        final hasAvailableAmount = _amounts.any(_allowed);

        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8F8EE),
                        borderRadius: BorderRadius.circular(17),
                      ),
                      child: const Icon(
                        Icons.account_balance_wallet_outlined,
                        color: _darkGreen,
                        size: 29,
                      ),
                    ),
                    const Spacer(),
                    const Text.rich(
                      TextSpan(
                        style: TextStyle(
                          color: Color(0xFF040403),
                          fontSize: 23,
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
                  ],
                ),
                const SizedBox(height: 18),
                const Text(
                  'Add Money',
                  style: TextStyle(
                    color: _heading,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Choose an amount to top up your wallet.',
                  style: TextStyle(color: _secondary, fontSize: 14),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: const Color(0xFF040403),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    children: [
                      const Text(
                        'Selected amount',
                        style: TextStyle(
                          color: Color(0xFFB7C5BD),
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        canContinue ? walletMoney(selected) : 'Select amount',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                const Text(
                  'Select amount',
                  style: TextStyle(
                    color: _heading,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final stacked =
                        constraints.maxWidth < 240 ||
                        MediaQuery.textScalerOf(context).scale(19) > 27;

                    if (stacked) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final amount in _amounts)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _amountTile(amount),
                            ),
                        ],
                      );
                    }

                    return Column(
                      children: [
                        Row(
                          children: [
                            Expanded(child: _amountTile(5000)),
                            const SizedBox(width: 12),
                            Expanded(child: _amountTile(10000)),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(child: _amountTile(20000)),
                            const SizedBox(width: 12),
                            Expanded(child: _amountTile(50000)),
                          ],
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 18),
                if (!_current)
                  _notice('Wallet session unavailable. Close and try again.')
                else if (!hasAvailableAmount)
                  _notice(
                    'No top-up amounts are currently available. '
                    'Check your wallet status and balance limit.',
                  )
                else
                  _notice(
                    'Test payments only. Real-money top-ups '
                    'are not enabled.',
                  ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: canContinue ? _continue : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: _green,
                    foregroundColor: const Color(0xFF040403),
                    disabledBackgroundColor: const Color(0xFFE5EEE8),
                    disabledForegroundColor: _secondary,
                    padding: const EdgeInsets.symmetric(
                      vertical: 17,
                      horizontal: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(Icons.arrow_forward),
                  label: Text(
                    canContinue
                        ? 'Continue with ${walletMoney(selected)}'
                        : 'Select an amount',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      color: _darkGreen,
                      size: 17,
                    ),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Secure checkout powered by Razorpay',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _secondary, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TransactionDetailsScreen extends StatefulWidget {
  final WalletService service;
  final int transactionId;

  const _TransactionDetailsScreen({
    required this.service,
    required this.transactionId,
  });

  @override
  State<_TransactionDetailsScreen> createState() =>
      _TransactionDetailsScreenState();
}

class _TransactionDetailsScreenState extends State<_TransactionDetailsScreen>
    with WidgetsBindingObserver {
  WalletTransaction? _transaction;
  String? _error;
  bool _loading = true;
  bool _foreground = true;
  int _request = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!widget.service.isCurrent && mounted) {
        _invalidate();
      }
    });

    _load();
  }

  void _invalidate() {
    if (_transaction == null &&
        !_loading &&
        _error == 'Please sign in again.') {
      return;
    }

    _request++;

    setState(() {
      _transaction = null;
      _loading = false;
      _error = 'Please sign in again.';
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;

    if (_foreground) {
      _load();
    } else {
      _request++;
      setState(() => _transaction = null);
    }
  }

  Future<void> _load() async {
    final request = ++_request;

    setState(() {
      _transaction = null;
      _loading = true;
      _error = null;
    });

    try {
      final item = await widget.service.transaction(widget.transactionId);

      if (!mounted || request != _request) return;

      widget.service.ensureCurrent();

      setState(() {
        _transaction = item;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;

      setState(() {
        _loading = false;
        _error = 'Unable to load transaction details.';
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _request++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = _transaction;

    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        title: const Text('Transaction details'),
        backgroundColor: Colors.white,
      ),
      body: !_foreground
          ? const SizedBox.shrink()
          : !widget.service.isCurrent
          ? const Center(child: Text('Please sign in again.'))
          : _loading
          ? const Center(child: CircularProgressIndicator())
          : item == null
          ? Center(
              child: TextButton(
                onPressed: _load,
                child: Text(_error ?? 'Try again'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                WalletTransactionHeader(
                  amount:
                      '${item.isCredit ? '+' : '\u2212'}${walletMoney(item.amountPaise)}',
                  title: item.title,
                  description: item.isCredit ? 'Wallet credit' : 'Wallet debit',
                  icon: item.isCredit ? Icons.south_west : Icons.north_east,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: _green,
                    foregroundColor: const Color(0xFF040403),
                    padding: const EdgeInsets.symmetric(
                      vertical: 16,
                      horizontal: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: () {
                    if (!widget.service.isCurrent || !_foreground) return;

                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PaymentActivityScreen(
                          service: widget.service,
                          category: 'receipt',
                          transactionId: item.id,
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.receipt_long),
                  label: const Text('View digital receipt'),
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
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 20, 16, 8),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Transaction information',
                            style: TextStyle(
                              color: _heading,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      ListTile(
                        title: const Text('Transaction ID'),
                        subtitle: Text('${item.id}'),
                      ),
                      ListTile(
                        title: const Text('Reference'),
                        subtitle: Text(item.reference),
                        trailing: IconButton(
                          tooltip: 'Copy reference',
                          icon: const Icon(Icons.copy),
                          onPressed: () {
                            if (!mounted ||
                                !widget.service.isCurrent ||
                                !_foreground) {
                              return;
                            }
                            Clipboard.setData(
                              ClipboardData(text: item.reference),
                            );
                          },
                        ),
                      ),
                      ListTile(
                        title: const Text('Date and time'),
                        subtitle: Text(
                          '${MaterialLocalizations.of(context).formatMediumDate(item.createdAt.toLocal())}'
                          ' - ${TimeOfDay.fromDateTime(item.createdAt.toLocal()).format(context)}',
                        ),
                      ),
                      ListTile(
                        title: const Text('Balance after transaction'),
                        subtitle: Text(walletMoney(item.balanceAfterPaise)),
                      ),
                      if (item.isTest)
                        const ListTile(
                          leading: Icon(Icons.science_outlined),
                          title: Text('Test transaction'),
                          subtitle: Text('Not real money'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
