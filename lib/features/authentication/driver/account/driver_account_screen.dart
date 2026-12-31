import 'package:veygo_ride/core/widgets/veygo_states.dart';

import '../../../account/account_settings_screen.dart';
import 'driver_details_screen.dart';
import '../../../../services/account_service.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/design/veygo_responsive.dart';

import '../../../../core/network/api_client.dart';
import '../../../../models/user_model.dart';
import '../../../../services/auth_service.dart';
import '../../../../services/settlement_service.dart';

import '../../../account/widgets/account_components.dart';
import '../../../ratings/profile_rating_card.dart';
import '../../../safety/safety_screen.dart';
import '../../../safety/emergency_contacts_screen.dart';
import '../../../support/support_screen.dart';
import '../../../support/support_history_screen.dart';

import '../earnings/earnings_screen.dart';
import '../settlements/settlement_screen.dart';
import '../settlements/withdrawal_history_screen.dart';

class DriverAccountScreen extends StatefulWidget {
  const DriverAccountScreen({super.key});

  @override
  State<DriverAccountScreen> createState() => _DriverAccountScreenState();
}

class _DriverAccountScreenState extends State<DriverAccountScreen>
    with WidgetsBindingObserver {
  final _api = ApiClient.instance;
  late final AccountService _accountService;
  String _nickname = '';
  bool _profileSaving = false;

  late final int _generation;

  UserModel? _user;
  Map<String, dynamic>? _earnings;
  Map<String, dynamic>? _settlement;

  Timer? _sessionTimer;

  bool _loading = true;
  bool _foreground = true;
  bool _opening = false;
  bool _expired = false;

  int _request = 0;

  bool get _current =>
      mounted &&
      _foreground &&
      !_expired &&
      _api.isAuthenticationCurrent(_generation);

  @override
  void initState() {
    super.initState();

    _generation = _api.authenticationGeneration;
    _accountService = AccountService();

    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;

    WidgetsBinding.instance.addObserver(this);

    _sessionTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted || _expired) return;

      if (!_api.isAuthenticationCurrent(_generation)) {
        _request++;

        setState(() {
          _expired = true;
          _user = null;
          _earnings = null;
          _settlement = null;
          _loading = false;
        });
      }
    });

    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;

    _request++;

    setState(() {
      _foreground = state == AppLifecycleState.resumed;
      _user = null;
      _earnings = null;
      _settlement = null;
    });

    if (_current) _load();
  }

  @override
  void dispose() {
    _request++;
    _sessionTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    if (!_current) return;

    final request = ++_request;

    setState(() {
      _loading = true;
      _user = null;
      _earnings = null;
      _settlement = null;
    });

    bool valid() => _current && request == _request;

    try {
      final user = await AuthService().getCurrentUser();

      if (!valid()) return;

      if (!user.driverApproved ||
          ![
            'driver',
            'veygo_driver',
          ].contains(user.role.trim().toLowerCase())) {
        throw StateError('Approved driver required.');
      }

      final token = await _api.getToken();

      if (!valid() || token == null || token.isEmpty) return;

      setState(() {
        _user = user;
        _nickname = '';
      });

      try {
        final profile = await _accountService.getProfile();

        if (!valid()) return;

        final account = profile['account'] as Map;
        final preferences = profile['preferences'] as Map;

        if (account['id'] == user.id && account['role'] == 'driver') {
          setState(() {
            _nickname = preferences['nickname']?.toString() ?? '';
          });
        }
      } catch (_) {
        // Retain the registered name when preferences are unavailable.
      }

      if (!valid()) return;

      await Future.wait<void>([
        () async {
          try {
            final response = await _api.get(
              'veygo/v1/driver/earnings',
              expectedAccessToken: token,
            );

            if (!valid()) return;

            final data = response.data;

            if (data is! Map ||
                data['success'] != true ||
                data['summary'] is! Map) {
              return;
            }

            final summary = Map<String, dynamic>.from(data['summary'] as Map);

            for (final key in [
              'rides',
              'gross_paise',
              'net_paise',
              'commission_paise',
            ]) {
              final value = summary[key];

              if (value is! int || value < 0) return;
            }

            setState(() => _earnings = summary);
          } catch (_) {
            // Unavailable financial data is never shown as zero.
          }
        }(),
        () async {
          try {
            final result = await SettlementService().getBalance(
              expectedAccessToken: token,
            );

            if (!valid()) return;

            setState(() {
              _settlement = Map<String, dynamic>.from(result['account'] as Map);
            });
          } catch (_) {
            // Settlement eligibility remains server-controlled.
          }
        }(),
      ]);
    } catch (_) {
      if (valid()) setState(() => _user = null);
    } finally {
      if (valid()) setState(() => _loading = false);
    }
  }

  Future<void> _open(Widget page) async {
    if (!_current || _opening || _user == null) return;

    _opening = true;

    try {
      await Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => page));

      if (_current) await _load();
    } finally {
      _opening = false;
    }
  }

  void _openEarnings() {
    _open(const EarningsScreen());
  }

  void _openSettlements() {
    _open(const SettlementScreen());
  }

  void _openSupport() {
    _open(const SupportScreen());
  }

  void _openSafety() {
    _open(const SafetyScreen());
  }

  String _money(dynamic paise) {
    if (paise is! int || paise < 0) return '\u2014';

    return '\u20B9${paise ~/ 100}.${(paise % 100).toString().padLeft(2, '0')}';
  }

  void _information(String title, String message) {
    if (!_current) return;

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _profile() async {
    final user = _user;

    if (!_current || user == null || _profileSaving || _opening) {
      return;
    }

    var nickname = _nickname;

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Personal information'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Registered name: ${user.name}'),
              const SizedBox(height: 8),
              Text('Driver ID: ${user.id}'),
              const SizedBox(height: 8),
              Text('Email: ${user.email}'),
              const SizedBox(height: 8),
              Text('Mobile: ${user.phone}'),
              const SizedBox(height: 8),
              const Text('Driver approval: Approved'),
              const SizedBox(height: 20),
              TextFormField(
                initialValue: nickname,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: 'Preferred display name',
                  prefixIcon: Icon(Icons.person_outline),
                ),
                onChanged: (value) => nickname = value,
              ),
              const Text(
                'Registered identity changes require verification.',
                style: TextStyle(fontSize: 12, color: AccountColors.secondary),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, nickname.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (result == null || !_current || _user?.id != user.id) {
      return;
    }

    setState(() => _profileSaving = true);

    try {
      final profile = await _accountService.updateProfile(nickname: result);

      if (!_current || _user?.id != user.id) return;

      final account = profile['account'] as Map;

      if (account['id'] != user.id || account['role'] != 'driver') {
        throw StateError('Account identity mismatch.');
      }

      final preferences = profile['preferences'] as Map;

      setState(() {
        _nickname = preferences['nickname']?.toString() ?? '';
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Profile saved.')));
    } catch (_) {
      if (_current) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to save profile. Please retry.'),
          ),
        );
      }
    } finally {
      if (_current) {
        setState(() => _profileSaving = false);
      }
    }
  }

  Widget _action(
    IconData icon,
    String title,
    String subtitle, [
    VoidCallback? callback,
  ]) {
    return AccountAction(
      icon: icon,
      title: title,
      subtitle: subtitle,
      onTap: callback == null
          ? null
          : () {
              if (_current) callback();
            },
    );
  }

  Widget _earningsPanel() {
    return AccountPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.account_balance_wallet_outlined,
                color: AccountColors.greenDark,
              ),
              SizedBox(width: 10),
              Text(
                'Earnings overview',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            'Available settlement balance',
            style: TextStyle(color: AccountColors.secondary),
          ),
          const SizedBox(height: 6),
          Text(
            _money(_settlement?['available_paise']),
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AccountColors.background,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: AccountMetric(
                    label: 'Total net earnings',
                    value: _money(_earnings?['net_paise']),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AccountColors.background,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: AccountMetric(
                    label: 'Commission due',
                    value: _money(_settlement?['commission_due_paise']),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          AccountPrimaryButton(
            label: 'View settlements',
            onPressed: _openSettlements,
          ),
          const SizedBox(height: 8),
          const Text(
            'Test settlements only. Real payouts disabled.',
            style: TextStyle(fontSize: 11, color: AccountColors.secondary),
          ),
        ],
      ),
    );
  }

  Widget _content() {
    if (!_current) {
      return const Center(child: Text('Account unavailable.'));
    }

    if (_loading && _user == null) {
      return const VeygoLoadingState();
    }

    final user = _user;

    if (user == null) {
      return VeygoErrorState(title: 'Unable to load account', onRetry: _load);
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          AccountProfileCard(
            name: _nickname.trim().isNotEmpty
                ? _nickname
                : user.name.isEmpty
                ? 'Driver'
                : user.name,
            subtitle: 'Veygo driver partner',
            driver: true,
            onManage: _profile,
            metrics: [
              const AccountMetric(
                label: 'Account',
                value: 'Approved',
                dark: true,
              ),
              AccountMetric(
                label: 'Recorded trips',
                value: _earnings?['rides']?.toString() ?? '\u2014',
                dark: true,
              ),
              const AccountMetric(
                label: 'Partner',
                value: 'Driver',
                dark: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          const ProfileRatingCard(),
          const SizedBox(height: 14),
          _earningsPanel(),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: AccountQuickAction(
                  icon: Icons.bar_chart,
                  title: 'Earnings',
                  onTap: _openEarnings,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AccountQuickAction(
                  icon: Icons.history,
                  title: 'Trip records',
                  onTap: _openEarnings,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AccountQuickAction(
                  icon: Icons.headset_mic_outlined,
                  title: 'Support',
                  onTap: _openSupport,
                ),
              ),
            ],
          ),
          AccountSection(
            title: 'Driver profile',
            children: [
              _action(
                Icons.person_outline,
                'Personal information',
                'Manage your personal details',
                _profile,
              ),
              _action(
                Icons.two_wheeler,
                'Vehicle details',
                'View approved application vehicle',
                () => _open(DriverDetailsScreen(accountId: user.id)),
              ),
              _action(
                Icons.fact_check_outlined,
                'Documents & verification',
                'Application and verification information',
                () => _open(
                  DriverDetailsScreen(accountId: user.id, documents: true),
                ),
              ),
              _action(
                Icons.insights,
                'Driver performance',
                'Ratings and recorded trip earnings',
                _openEarnings,
              ),
            ],
          ),
          AccountSection(
            title: 'Financial management',
            children: [
              _action(
                Icons.bar_chart,
                'Earnings statement',
                'View recorded earnings',
                _openEarnings,
              ),
              _action(
                Icons.account_balance_wallet_outlined,
                'Settlements & withdrawals',
                'Balance and settlement activity',
                _openSettlements,
              ),
              _action(
                Icons.percent,
                'Commission details',
                'Platform fees and outstanding dues',
                _openEarnings,
              ),
              _action(
                Icons.account_balance_outlined,
                'Bank account details',
                'Real payouts not available yet',
                () => _information(
                  'Bank account details',
                  'Bank account registration and verification '
                      'will become available after secure payout '
                      'integration. Do not submit bank details '
                      'through support messages.',
                ),
              ),
              _action(
                Icons.receipt_long_outlined,
                'Financial history',
                'Withdrawal and settlement records',
                () => _open(const WithdrawalHistoryScreen()),
              ),
            ],
          ),
          AccountSection(
            title: 'Driving preferences',
            children: [
              _action(
                Icons.event_available,
                'Availability settings',
                'Manage availability from the dashboard',
                () => Navigator.pop(context),
              ),
              _action(
                Icons.navigation_outlined,
                'Navigation preferences',
                'Automatic ride navigation',
                () => _information(
                  'Navigation preferences',
                  'Navigation currently follows the active ride '
                      'and available route information. '
                      'Custom route selection and navigation voice '
                      'preferences are not currently supported.',
                ),
              ),
              _action(
                Icons.notifications_outlined,
                'Notifications',
                'Ride alerts and device permissions',
                () => _open(
                  const AccountSettingsScreen(
                    page: AccountSettingsPage.notifications,
                    driver: true,
                  ),
                ),
              ),
            ],
          ),
          AccountSection(
            title: 'Safety & support',
            children: [
              _action(
                Icons.shield_outlined,
                'Driver safety centre',
                'Emergency assistance',
                _openSafety,
              ),
              _action(
                Icons.contacts_outlined,
                'Emergency contacts',
                'Manage trusted contacts',
                () => _open(const EmergencyContactsScreen()),
              ),
              _action(
                Icons.headset_mic_outlined,
                'Help centre',
                'Get assistance with driver issues',
                _openSupport,
              ),
              _action(
                Icons.forum_outlined,
                'My support tickets',
                'Track requests and disputes',
                () => _open(const SupportHistoryScreen()),
              ),
            ],
          ),
          AccountSection(
            title: 'Account settings',
            children: [
              _action(
                Icons.lock_outline,
                'Privacy & security',
                'Account security and privacy',
                () => _open(
                  const AccountSettingsScreen(
                    page: AccountSettingsPage.privacy,
                    driver: true,
                  ),
                ),
              ),
              _action(
                Icons.settings_outlined,
                'Language & appearance',
                'English and Veygo default',
                () => _open(
                  const AccountSettingsScreen(
                    page: AccountSettingsPage.preferences,
                    driver: true,
                  ),
                ),
              ),
              _action(
                Icons.policy_outlined,
                'Driver policies',
                'Partner terms pending approval',
                () => _open(
                  const AccountSettingsScreen(
                    page: AccountSettingsPage.policies,
                    driver: true,
                  ),
                ),
              ),
              _action(
                Icons.info_outline,
                'About Veygo',
                'Application information',
                () => _information(
                  'VEYGO',
                  'Veygo Driver Partner\n\n'
                      'Campus ride booking and driver services.',
                ),
              ),
            ],
          ),
          AccountLogoutButton(
            onPressed: () {
              if (_current && !_opening) {
                Navigator.pop(context, true);
              }
            },
          ),
          const AccountFooter(driver: true),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AccountColors.background,
      appBar: AppBar(
        backgroundColor: AccountColors.background,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Driver account',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 18),
            child: Center(child: AccountBrand()),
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
}
