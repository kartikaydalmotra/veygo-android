import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/design/veygo_responsive.dart';

import '../../../../core/network/api_client.dart';
import '../../../account/widgets/account_components.dart';
import '../../../support/support_screen.dart';

class DriverDetailsScreen extends StatefulWidget {
  final bool documents;
  final int accountId;

  const DriverDetailsScreen({
    super.key,
    required this.accountId,
    this.documents = false,
  });

  @override
  State<DriverDetailsScreen> createState() => _DriverDetailsScreenState();
}

class _DriverDetailsScreenState extends State<DriverDetailsScreen>
    with WidgetsBindingObserver {
  final _api = ApiClient.instance;

  late final int _generation;
  Timer? _timer;
  Map<String, dynamic>? _data;

  bool _loading = true;
  bool _foreground = true;
  int _request = 0;

  bool get _current =>
      mounted && _foreground && _api.isAuthenticationCurrent(_generation);

  @override
  void initState() {
    super.initState();

    _generation = _api.authenticationGeneration;

    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;

    WidgetsBinding.instance.addObserver(this);

    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted && !_api.isAuthenticationCurrent(_generation)) {
        _clear();
        _timer?.cancel();
      }
    });

    _load();
  }

  void _clear() {
    _request++;
    setState(() {
      _data = null;
      _loading = false;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;

    if (_current) {
      _load();
    } else {
      _clear();
    }
  }

  Future<void> _load() async {
    if (!_current) return;

    final request = ++_request;

    setState(() {
      _loading = true;
      _data = null;
    });

    bool valid() => _current && request == _request;

    try {
      final token = await _api.getToken();

      if (!valid() || token == null || token.isEmpty) return;

      final response = await _api.get(
        'veygo/v1/account/driver-details',
        expectedAccessToken: token,
      );

      if (!valid()) return;

      final data = response.data;

      if (data is! Map ||
          data['success'] != true ||
          data['account_id'] != widget.accountId ||
          data['driver_approved'] != true ||
          (data['application'] != null && data['application'] is! Map)) {
        throw const FormatException('Invalid driver details.');
      }

      setState(() {
        _data = Map<String, dynamic>.from(data);
      });
    } catch (_) {
      if (valid()) {
        setState(() => _data = null);
      }
    } finally {
      if (valid()) {
        setState(() => _loading = false);
      }
    }
  }

  String _value(dynamic value) {
    if (value is! String || value.trim().isEmpty) {
      return 'Unavailable';
    }

    return value;
  }

  Widget _field(String label, String value, IconData icon) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 4),
      leading: Icon(icon, color: AccountColors.greenDark),
      title: Text(
        label,
        style: const TextStyle(fontSize: 12, color: AccountColors.secondary),
      ),
      subtitle: Text(
        value,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: AccountColors.dark,
        ),
      ),
    );
  }

  Widget _body() {
    if (!_current) {
      return const Center(child: Text('Account unavailable.'));
    }

    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: AccountColors.green),
      );
    }

    final data = _data;

    if (data == null) {
      return Center(
        child: TextButton(
          onPressed: _load,
          child: const Text('Unable to load details. Retry'),
        ),
      );
    }

    final application = data['application'] as Map?;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          AccountPanel(
            dark: true,
            child: Column(
              children: [
                Icon(
                  widget.documents
                      ? Icons.verified_user_outlined
                      : Icons.directions_car_outlined,
                  color: AccountColors.green,
                  size: 42,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Approved driver account',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 19,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Driver ID: ${widget.accountId}',
                  style: const TextStyle(color: Colors.white70),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AccountPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.documents
                      ? 'Verification information'
                      : 'Application vehicle',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                if (application == null)
                  const Text(
                    'No approved application is linked to this account.',
                  )
                else ...[
                  _field(
                    'Application reference',
                    '#${application['id']}',
                    Icons.badge_outlined,
                  ),
                  if (widget.documents) ...[
                    _field(
                      'Application status',
                      _value(application['status']),
                      Icons.fact_check_outlined,
                    ),
                    _field(
                      'Licence declaration',
                      _value(application['licence_declaration']),
                      Icons.assignment_outlined,
                    ),
                  ] else ...[
                    _field(
                      'Vehicle type',
                      _value(application['vehicle']),
                      Icons.directions_car_outlined,
                    ),
                    _field(
                      'Ownership declaration',
                      _value(application['ownership']),
                      Icons.key_outlined,
                    ),
                  ],
                ],
                const Divider(),
                Text(
                  widget.documents
                      ? 'Individual document verification and document uploads are not available yet.'
                      : 'Registration number and vehicle documents are not available in this record.',
                  style: const TextStyle(
                    color: AccountColors.secondary,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AccountPrimaryButton(
            label: 'Request information update',
            onPressed: () {
              if (!_current) return;

              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const SupportScreen()),
              );
            },
          ),
          const AccountFooter(driver: true),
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
      backgroundColor: AccountColors.background,
      appBar: AppBar(
        title: Text(
          widget.documents ? 'Documents & verification' : 'Vehicle details',
        ),
        backgroundColor: AccountColors.background,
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
