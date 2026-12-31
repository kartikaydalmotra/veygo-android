import 'withdrawal_history_screen.dart';

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/design/veygo_responsive.dart';

import '../../../../core/network/api_client.dart';
import '../../../../services/settlement_service.dart';

class SettlementScreen extends StatefulWidget {
  const SettlementScreen({super.key});

  @override
  State<SettlementScreen> createState() => _SettlementScreenState();
}

class _SettlementScreenState extends State<SettlementScreen>
    with WidgetsBindingObserver {
  static const green = Color(0xFF02CA51);
  static const background = Color(0xFFF2FAF5);

  final _api = ApiClient.instance;
  final _service = SettlementService();

  Map<String, dynamic>? _data;
  Timer? _sessionTimer;
  late final int _generation;

  bool _loading = true;
  bool _foreground = true;
  String? _error;

  bool get _valid =>
      mounted && _foreground && _api.isAuthenticationCurrent(_generation);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _generation = _api.authenticationGeneration;

    _sessionTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted && !_api.isAuthenticationCurrent(_generation)) {
        setState(() {
          _data = null;
          _loading = false;
          _error = 'Session expired. Please sign in again.';
        });
        _sessionTimer?.cancel();
      }
    });

    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;

    if (!_foreground && mounted) {
      setState(() => _data = null);
    } else if (_valid) {
      _load();
    }
  }

  int _loadVersion = 0;

  Future<void> _load() async {
    if (!_valid) return;

    final version = ++_loadVersion;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final token = await _api.getToken();

      if (!_valid || version != _loadVersion) return;

      if (token == null || token.isEmpty) {
        throw StateError('Missing session.');
      }

      final result = await _service.getBalance(expectedAccessToken: token);

      if (!_valid || version != _loadVersion) return;

      setState(() {
        _data = result;
        _loading = false;
      });
    } catch (_) {
      if (!_valid || version != _loadVersion) return;

      setState(() {
        _data = null;
        _loading = false;
        _error = 'Settlement balance unavailable.';
      });
    }
  }

  String _money(int paise) => '\u20B9${(paise / 100).toStringAsFixed(2)}';

  Widget _metric(String label, int amount, IconData icon, Color color) {
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        contentPadding: const EdgeInsets.all(16),
        leading: CircleAvatar(
          backgroundColor: color.withAlpha(26),
          child: Icon(icon, color: color),
        ),
        title: Text(label),
        trailing: Text(
          _money(amount),
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }

  final _storage = const FlutterSecureStorage();

  bool _submitting = false;

  Future<String> _pendingKey(String token) async {
    if (!_valid) {
      throw StateError('Session expired.');
    }

    final response = await _api.get(
      'veygo/v1/account/profile',
      expectedAccessToken: token,
    );

    if (!_valid) {
      throw StateError('Session changed.');
    }

    final data = response.data;

    if (data is! Map || data['success'] != true || data['account'] is! Map) {
      throw const FormatException('Invalid account response.');
    }

    final account = data['account'] as Map;
    final id = account['id'];

    if (id is! int || id <= 0 || account['role'] != 'driver') {
      throw const FormatException('Missing driver identity.');
    }

    return 'veygo_pending_withdrawal_v1_$id';
  }

  Future<void> _withdraw() async {
    if (!_valid || _submitting || _data == null) return;

    if (_data!['withdrawals_enabled'] != true) return;

    setState(() => _submitting = true);

    try {
      final token = await _api.getToken();

      if (!_valid || token == null || token.isEmpty) return;

      final storageKey = await _pendingKey(token);
      final saved = await _storage.read(key: storageKey);

      if (!_valid) return;

      int amount;
      String requestKey;

      if (saved != null) {
        final pending = jsonDecode(saved);

        amount = pending['amount_paise'] as int;
        requestKey = pending['request_key'] as String;

        if (amount < 10000 ||
            amount > 500000 ||
            !RegExp(r'^[a-f0-9]{64}$').hasMatch(requestKey)) {
          throw const FormatException('Invalid pending request.');
        }

        if (!mounted) return;
        final retry = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Recover withdrawal'),
            content: Text(
              'A previous request for ${_money(amount)} '
              'has an unconfirmed result. Retry the same request?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Later'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Recover'),
              ),
            ],
          ),
        );

        if (retry != true || !_valid) return;
      } else {
        final account = _data!['account'] as Map;
        final available = account['available_paise'] as int;
        final due = account['commission_due_paise'] as int;

        if (due > 0 || available < 10000) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Insufficient eligible balance.')),
          );
          return;
        }

        if (!mounted) return;
        final selected = await showDialog<int>(
          context: context,
          builder: (_) => _WithdrawalAmountDialog(
            maximum: available < 500000 ? available : 500000,
          ),
        );

        if (selected == null || !_valid) return;

        amount = selected;
        requestKey = SettlementService.createRequestKey();

        await _storage.write(
          key: storageKey,
          value: jsonEncode({
            'amount_paise': amount,
            'request_key': requestKey,
          }),
        );
      }

      if (!_valid) return;

      final result = await _service.requestWithdrawal(
        amountPaise: amount,
        requestKey: requestKey,
        expectedAccessToken: token,
      );

      if (!_valid) return;

      await _storage.delete(key: storageKey);

      if (!_valid) return;

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Test withdrawal #${result['withdrawal_id']}: '
            '${result['status']}',
          ),
        ),
      );

      await _load();
    } catch (_) {
      if (!_valid) return;

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Request could not be confirmed. '
            'Retry using the same withdrawal button.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  Widget _content() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: green));
    }

    if (_error != null || _data == null || !_valid) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.account_balance_wallet_outlined,
              size: 48,
              color: Colors.grey,
            ),
            const SizedBox(height: 16),
            Text(_error ?? 'Balance unavailable.'),
            TextButton(
              onPressed: _valid ? _load : null,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    final account = Map<String, dynamic>.from(_data!['account'] as Map);

    final available = account['available_paise'] as int;
    final reserved = account['reserved_paise'] as int;
    final due = account['commission_due_paise'] as int;

    return RefreshIndicator(
      color: green,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF00A943), Color(0xFF02CA51)],
              ),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Available balance',
                  style: TextStyle(color: Colors.white, fontSize: 15),
                ),
                const SizedBox(height: 12),
                Text(
                  _money(available),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 38,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'TEST MODE',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _metric(
            'Reserved withdrawals',
            reserved,
            Icons.pending_actions_rounded,
            Colors.orange,
          ),
          _metric(
            'Outstanding commission',
            due,
            Icons.receipt_long_rounded,
            Colors.redAccent,
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 54,
            child: FilledButton.icon(
              onPressed:
                  _valid &&
                      !_submitting &&
                      _data?['withdrawals_enabled'] == true
                  ? _withdraw
                  : null,
              icon: const Icon(Icons.account_balance_rounded),
              label: Text(_submitting ? 'Processing...' : 'Withdraw money'),
              style: FilledButton.styleFrom(
                backgroundColor: green,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'How settlements work',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 10),
                Text(
                  'Outstanding cash ride commission is adjusted '
                  'against eligible digital earnings.',
                ),
                SizedBox(height: 10),
                Text(
                  'Settlements are simulated. '
                  'No real bank transfers are available.',
                  style: TextStyle(color: Colors.grey),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Settlements',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Withdrawal history',
            icon: const Icon(Icons.history_rounded),
            onPressed: _valid && !_submitting
                ? () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const WithdrawalHistoryScreen(),
                      ),
                    );

                    if (_valid) {
                      await _load();
                    }
                  }
                : null,
          ),
          IconButton(
            onPressed: _valid && !_loading ? _load : null,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: VeygoResponsiveContent(
          maxWidth: VeygoResponsive.contentMaxWidth,
          padded: false,
          child: _content(),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _sessionTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

class _WithdrawalAmountDialog extends StatefulWidget {
  final int maximum;

  const _WithdrawalAmountDialog({required this.maximum});

  @override
  State<_WithdrawalAmountDialog> createState() =>
      _WithdrawalAmountDialogState();
}

class _WithdrawalAmountDialogState extends State<_WithdrawalAmountDialog> {
  final _controller = TextEditingController();
  String? _error;

  void _confirm() {
    final value = _controller.text.trim();

    if (!RegExp(r'^\d{1,4}(\.\d{1,2})?$').hasMatch(value)) {
      setState(() => _error = 'Enter a valid amount.');
      return;
    }

    final parts = value.split('.');
    final amount =
        int.parse(parts.first) * 100 +
        (parts.length == 2 ? int.parse(parts[1].padRight(2, '0')) : 0);

    if (amount < 10000 || amount > widget.maximum) {
      setState(() => _error = 'Amount outside allowed limits.');
      return;
    }

    Navigator.pop(context, amount);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Request withdrawal'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Minimum: Rs 100\n'
            'Maximum: Rs ${(widget.maximum / 100).toStringAsFixed(2)}',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Amount',
              prefixText: '\u20B9 ',
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          const Text('Test withdrawal only. No real bank transfer.'),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _confirm,
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF02CA51),
          ),
          child: const Text('Confirm'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}
