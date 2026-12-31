import 'package:veygo_ride/core/widgets/veygo_states.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/network/api_client.dart';
import '../../../../services/settlement_service.dart';

class WithdrawalHistoryScreen extends StatefulWidget {
  const WithdrawalHistoryScreen({super.key});

  @override
  State<WithdrawalHistoryScreen> createState() =>
      _WithdrawalHistoryScreenState();
}

class _WithdrawalHistoryScreenState extends State<WithdrawalHistoryScreen>
    with WidgetsBindingObserver {
  static const green = Color(0xFF02CA51);

  final _api = ApiClient.instance;
  final _service = SettlementService();
  final List<Map<String, dynamic>> _items = [];

  late final int _generation;
  Timer? _timer;

  bool _loading = false;
  bool _foreground = true;
  bool _hasMore = false;
  int? _cursor;
  int _version = 0;
  String? _error;

  bool get _valid =>
      mounted && _foreground && _api.isAuthenticationCurrent(_generation);

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);
    _generation = _api.authenticationGeneration;

    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted && !_api.isAuthenticationCurrent(_generation)) {
        _version++;

        setState(() {
          _items.clear();
          _loading = false;
          _hasMore = false;
          _cursor = null;
          _error = 'Session expired.';
        });

        _timer?.cancel();
      }
    });

    _load(reset: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;

    if (!_foreground) {
      _version++;

      setState(() {
        _items.clear();
        _loading = false;
        _hasMore = false;
        _cursor = null;
      });
    } else if (_valid) {
      _load(reset: true);
    }
  }

  Future<void> _load({bool reset = false}) async {
    if (!_valid || _loading) return;

    if (!reset && !_hasMore) return;

    final version = ++_version;

    setState(() {
      _loading = true;
      _error = null;

      if (reset) {
        _items.clear();
        _cursor = null;
        _hasMore = false;
      }
    });

    try {
      final token = await _api.getToken();

      if (!_valid || version != _version) return;

      if (token == null || token.isEmpty) {
        throw StateError('Missing session.');
      }

      final result = await _service.getWithdrawals(
        expectedAccessToken: token,
        beforeId: _cursor,
      );

      if (!_valid || version != _version) return;

      final rows = (result['items'] as List)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();

      setState(() {
        final existing = _items.map((e) => e['id']).toSet();

        _items.addAll(rows.where((e) => existing.add(e['id'])));

        _hasMore = result['has_more'] == true;
        _cursor = _hasMore ? result['next_before_id'] as int : null;

        _loading = false;
      });
    } catch (_) {
      if (!_valid || version != _version) return;

      setState(() {
        _loading = false;
        _error = 'Unable to load withdrawal history.';
      });
    }
  }

  String _money(int paise) => '\u20B9${(paise / 100).toStringAsFixed(2)}';

  Widget _withdrawalCard(Map<String, dynamic> item) {
    final status = item['status'] as String;

    final color = status == 'settled'
        ? green
        : status == 'rejected'
        ? Colors.redAccent
        : Colors.orange;

    final label = status == 'settled'
        ? 'Simulated settlement'
        : status == 'rejected'
        ? 'Rejected'
        : 'Pending approval';

    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: color.withAlpha(26),
                  child: Icon(Icons.account_balance_outlined, color: color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Withdrawal #${item['id']}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  _money(item['amount_paise'] as int),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              label,
              style: TextStyle(color: color, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              '${item['created_at'] ?? '-'} UTC',
              style: const TextStyle(color: Colors.grey),
            ),
            if (item['settlement_reference'] != null) ...[
              const SizedBox(height: 8),
              Text('Reference: ${item['settlement_reference']}'),
            ],
            if ((item['review_note'] ?? '').toString().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Note: ${item['review_note']}'),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2FAF5),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text('Withdrawal History'),
        centerTitle: true,
      ),
      body: !_valid
          ? const Center(child: Text('Session unavailable.'))
          : RefreshIndicator(
              color: green,
              onRefresh: () => _load(reset: true),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: Text(
                      'TEST MODE - No real bank transfers.',
                      style: TextStyle(color: Colors.grey),
                    ),
                  ),
                  ..._items.map(_withdrawalCard),
                  if (_loading && _items.isEmpty)
                    const SizedBox(height: 380, child: VeygoLoadingState())
                  else if (_loading)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(
                        child: CircularProgressIndicator(color: green),
                      ),
                    ),
                  if (_error != null)
                    VeygoErrorState(
                      title: 'Unable to load withdrawals',
                      message: _error!,
                      onRetry: _loading
                          ? null
                          : () => _load(reset: _items.isEmpty),
                    ),

                  if (!_loading && _error == null && _items.isEmpty)
                    const VeygoEmptyState(
                      icon: Icons.account_balance_outlined,
                      title: 'No withdrawals yet',
                      message:
                          'Your withdrawal requests and their status '
                          'will appear here.',
                    ),
                  if (_hasMore && !_loading && _error == null)
                    OutlinedButton(
                      onPressed: () => _load(),
                      child: const Text('Load more'),
                    ),
                ],
              ),
            ),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
