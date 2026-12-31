import 'package:veygo_ride/core/widgets/veygo_states.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';
import '../../services/support_service.dart';
import 'create_ticket_screen.dart';

class SupportHistoryScreen extends StatefulWidget {
  const SupportHistoryScreen({super.key});

  @override
  State<SupportHistoryScreen> createState() => _SupportHistoryScreenState();
}

class _SupportHistoryScreenState extends State<SupportHistoryScreen>
    with WidgetsBindingObserver {
  static const green = Color(0xFF02CA51);
  static const heading = Color(0xFF111820);
  static const secondary = Color(0xFF64748B);

  final _api = ApiClient.instance;
  final _service = SupportService();

  final List<Map<String, dynamic>> _tickets = [];

  late final int _generation;

  Timer? _sessionTimer;

  bool _loading = false;
  bool _foreground = true;
  bool _hasMore = false;

  int? _cursor;
  int _requestVersion = 0;

  String? _error;

  bool get _valid =>
      mounted && _foreground && _api.isAuthenticationCurrent(_generation);

  @override
  void initState() {
    super.initState();

    _generation = _api.authenticationGeneration;

    WidgetsBinding.instance.addObserver(this);

    _sessionTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;

      if (!_api.isAuthenticationCurrent(_generation)) {
        _requestVersion++;

        setState(() {
          _tickets.clear();
          _cursor = null;
          _hasMore = false;
          _loading = false;
          _error = 'Your sign-in session has expired.';
        });

        _sessionTimer?.cancel();
      }
    });

    _load(reset: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;

    if (!_foreground) {
      _requestVersion++;

      setState(() {
        _tickets.clear();
        _cursor = null;
        _hasMore = false;
        _loading = false;
      });
    } else {
      _load(reset: true);
    }
  }

  @override
  void dispose() {
    _sessionTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (!_valid || _loading) return;
    if (!reset && !_hasMore) return;

    final version = ++_requestVersion;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final token = await _api.getToken();

      if (!_valid || version != _requestVersion) return;

      if (token == null || token.isEmpty) {
        throw StateError('Session unavailable.');
      }

      final result = await _service.getTickets(
        expectedAccessToken: token,
        beforeId: reset ? null : _cursor,
      );

      if (!_valid || version != _requestVersion) return;

      final items = <Map<String, dynamic>>[];

      for (final item in result['items'] as List) {
        if (item is! Map ||
            item['id'] is! int ||
            item['id'] <= 0 ||
            item['subject'] is! String ||
            item['message'] is! String ||
            item['category'] is! String ||
            item['created_at'] is! String ||
            (item['admin_reply'] != null && item['admin_reply'] is! String) ||
            ![
              'open',
              'in_progress',
              'resolved',
              'closed',
            ].contains(item['status'])) {
          throw const FormatException('Invalid support ticket.');
        }

        items.add(Map<String, dynamic>.from(item));
      }

      setState(() {
        if (reset) _tickets.clear();

        final existing = _tickets.map((ticket) => ticket['id']).toSet();

        for (final item in items) {
          if (existing.add(item['id'])) {
            _tickets.add(item);
          }
        }

        _hasMore = result['has_more'] == true;
        _cursor = _hasMore ? result['next_before_id'] as int : null;
      });
    } catch (_) {
      if (!_valid || version != _requestVersion) return;

      setState(() {
        _error = 'Unable to load support tickets.';
      });
    } finally {
      if (mounted && version == _requestVersion) {
        setState(() => _loading = false);
      }
    }
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'open':
        return 'Open';
      case 'in_progress':
        return 'In progress';
      case 'resolved':
        return 'Resolved';
      case 'closed':
        return 'Closed';
      default:
        return 'Unknown';
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'open':
        return const Color(0xFFB45309);
      case 'in_progress':
        return const Color(0xFF2563EB);
      case 'resolved':
        return const Color(0xFF008D3A);
      default:
        return secondary;
    }
  }

  String _date(String value) {
    final parsed = DateTime.tryParse('${value.replaceFirst(' ', 'T')}Z');

    if (parsed == null) return '$value UTC';

    final date = parsed.toLocal();

    String two(int number) => number.toString().padLeft(2, '0');

    return '${two(date.day)}/${two(date.month)}/${date.year}'
        '  ${two(date.hour)}:${two(date.minute)}';
  }

  Future<void> _createTicket() async {
    if (!_valid) return;

    await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => const CreateTicketScreen()));

    if (_valid) {
      await _load(reset: true);
    }
  }

  Widget _ticketCard(Map<String, dynamic> ticket) {
    final status = ticket['status'] as String;
    final color = _statusColor(status);
    final reply = (ticket['admin_reply'] as String? ?? '').trim();

    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFFE5EEE8)),
      ),
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.all(16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Ticket #${ticket['id']}',
                  style: const TextStyle(color: secondary, fontSize: 12),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    _statusLabel(status),
                    style: TextStyle(
                      color: color,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              ticket['subject'] as String,
              style: const TextStyle(
                color: heading,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _date(ticket['created_at'] as String),
              style: const TextStyle(color: secondary, fontSize: 12),
            ),
          ],
        ),
        children: [
          const Divider(),

          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Category: ${ticket['category']}',
              style: const TextStyle(color: secondary, fontSize: 13),
            ),
          ),

          const SizedBox(height: 16),

          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Your message',
              style: TextStyle(fontWeight: FontWeight.w700, color: heading),
            ),
          ),

          const SizedBox(height: 8),

          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              ticket['message'] as String,
              style: const TextStyle(color: secondary, height: 1.5),
            ),
          ),

          const SizedBox(height: 20),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFF2FAF5),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.support_agent_rounded, color: green),
                    SizedBox(width: 8),
                    Text(
                      'Veygo Support',
                      style: TextStyle(
                        color: heading,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  reply.isEmpty ? 'No support reply yet.' : reply,
                  style: const TextStyle(color: secondary, height: 1.5),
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
      backgroundColor: const Color(0xFFF2FAF5),

      appBar: AppBar(
        backgroundColor: Colors.white,
        centerTitle: true,
        title: const Text('My Support Tickets'),
        actions: [
          IconButton(
            tooltip: 'Refresh tickets',
            onPressed: !_valid || _loading ? null : () => _load(reset: true),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),

      floatingActionButton: !_valid
          ? null
          : FloatingActionButton.extended(
              backgroundColor: green,
              foregroundColor: Colors.white,
              onPressed: _createTicket,
              icon: const Icon(Icons.add),
              label: const Text('New ticket'),
            ),

      body: !_valid
          ? const Center(child: Text('Support history unavailable.'))
          : RefreshIndicator(
              color: green,
              onRefresh: () => _load(reset: true),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
                children: [
                  const Text(
                    'Your support requests',
                    style: TextStyle(
                      fontSize: 24,
                      color: heading,
                      fontWeight: FontWeight.w800,
                    ),
                  ),

                  const SizedBox(height: 8),

                  const Text(
                    'View ticket updates and replies from Veygo.',
                    style: TextStyle(color: secondary),
                  ),

                  const SizedBox(height: 24),

                  if (_loading && _tickets.isEmpty)
                    const SizedBox(height: 380, child: VeygoLoadingState()),

                  if (_error != null)
                    VeygoErrorState(
                      title: 'Unable to load support tickets',
                      message: _error!,
                      onRetry: _loading ? null : () => _load(reset: true),
                    ),

                  if (!_loading && _error == null && _tickets.isEmpty)
                    VeygoEmptyState(
                      icon: Icons.confirmation_number_outlined,
                      title: 'No support tickets yet',
                      message: 'Create a ticket whenever you need help.',
                      actionLabel: 'Create ticket',
                      onAction: _createTicket,
                    ),

                  ..._tickets.map(_ticketCard),

                  if (_hasMore)
                    OutlinedButton(
                      onPressed: _loading ? null : () => _load(),
                      child: Text(
                        _loading ? 'Loading...' : 'Load older tickets',
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
