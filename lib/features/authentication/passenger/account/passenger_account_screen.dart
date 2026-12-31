import 'package:veygo_ride/core/widgets/veygo_states.dart';

import '../../../account/account_settings_screen.dart';
import 'saved_places_screen.dart';
import '../../../../services/account_service.dart';
import '../../../account/widgets/account_components.dart';
import '../../../safety/safety_screen.dart';
import '../../../safety/emergency_contacts_screen.dart';
import '../../../../services/wallet_service.dart';
import '../../../../models/wallet_model.dart';

import '../../../support/support_screen.dart';
import '../../../support/support_history_screen.dart';
import '../../../ratings/profile_rating_card.dart';
import '../wallet/wallet_screen.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/network/api_client.dart';
import '../../../../models/user_model.dart';
import '../../../../services/auth_service.dart';
import '../passenger_footer.dart';

class PassengerAccountScreen extends StatefulWidget {
  const PassengerAccountScreen({super.key});
  @override
  State<PassengerAccountScreen> createState() => _PassengerAccountScreenState();
}

class _PassengerAccountScreenState extends State<PassengerAccountScreen> {
  final _auth = AuthService();
  late final AccountService _accountService;
  String _memberSince = '\u2014';
  bool _profileAvailable = false;
  bool _profileSaving = false;
  final _storage = const FlutterSecureStorage();
  final _api = ApiClient.instance;
  UserModel? _user;
  WalletModel? _accountWallet;
  bool _walletLoading = false;
  Map<String, dynamic> _prefs = {};
  bool _busy = false;
  String? _error;
  late final int _generation;
  bool get _current => mounted && _api.isAuthenticationCurrent(_generation);
  @override
  void initState() {
    super.initState();
    _generation = _api.authenticationGeneration;
    _accountService = AccountService();
    _load();
  }

  Future<void> _load() async {
    try {
      final user = await _auth.getCurrentUser();
      if (!mounted || !_current) return;
      if (user.id <= 0 ||
          !['passenger', 'veygo_passenger'].contains(user.role.toLowerCase())) {
        context.go('/role-selection');
        return;
      }
      final raw = await _storage.read(
        key: 'veygo_passenger_preferences_${user.id}',
      );
      if (!mounted || !_current) return;
      setState(() {
        _user = user;
        _prefs = raw == null ? {} : Map<String, dynamic>.from(jsonDecode(raw));
        _error = null;
      });
      await _loadServerProfile();
      if (!_current) return;
      await _loadAccountWallet();
      if (!_current) return;
      setState(() {});
    } catch (e) {
      if (_current) setState(() => _error = 'Unable to load account.');
    }
  }

  Future<void> _save(Map<String, dynamic> value) async {
    final user = _user;

    if (!_current || user == null || !_profileAvailable || _profileSaving) {
      return;
    }

    setState(() => _profileSaving = true);

    try {
      final result = await _accountService.updateProfile(
        nickname: value['nickname'] as String?,
        department: value['department'] as String?,
        hostel: value['hostel'] as String?,
        preferredVehicle: value['preferred_vehicle'] as String?,
      );

      if (!_current || _user?.id != user.id) return;

      _applyServerProfile(result, user.id);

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

  void _applyServerProfile(Map<String, dynamic> result, int expectedUserId) {
    final account = result['account'] as Map;

    if (account['id'] != expectedUserId || account['role'] != 'passenger') {
      throw StateError('Account identity mismatch.');
    }

    if (!_current || _user?.id != expectedUserId) return;

    final preferences = Map<String, dynamic>.from(result['preferences'] as Map);

    final date = DateTime.tryParse(account['member_since']?.toString() ?? '');

    setState(() {
      _prefs = preferences;
      _profileAvailable = true;
      _memberSince = date == null
          ? '\u2014'
          : '${date.month.toString().padLeft(2, '0')}/${date.year}';
    });
  }

  Future<void> _loadServerProfile() async {
    final user = _user;

    if (!_current || user == null || _profileSaving) return;

    setState(() => _profileAvailable = false);

    try {
      final result = await _accountService.getProfile();

      if (!_current || _user?.id != user.id) return;

      _applyServerProfile(result, user.id);
    } catch (_) {
      if (_current) {
        setState(() => _profileAvailable = false);
      }
    }
  }

  Future<void> _ridePreferences() async {
    if (!_current || !_profileAvailable || _profileSaving) {
      if (_current) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Refresh your account and retry.')),
        );
      }
      return;
    }

    final current = _prefs['preferred_vehicle'];
    var selected = ['none', 'bike', 'auto', 'car'].contains(current)
        ? current as String
        : 'none';

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Ride preferences'),
          content: DropdownButtonFormField<String>(
            initialValue: selected,
            decoration: const InputDecoration(labelText: 'Preferred vehicle'),
            items: const [
              DropdownMenuItem(value: 'none', child: Text('No preference')),
              DropdownMenuItem(value: 'bike', child: Text('Bike')),
              DropdownMenuItem(value: 'auto', child: Text('Auto')),
              DropdownMenuItem(value: 'car', child: Text('Car')),
            ],
            onChanged: (value) {
              if (value != null) {
                update(() => selected = value);
              }
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, selected),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (result != null && _current) {
      await _save({'preferred_vehicle': result});
    }
  }

  String get _name => (_prefs['nickname'] as String?)?.trim().isNotEmpty == true
      ? _prefs['nickname'] as String
      : _user?.name ?? 'Passenger';
  void _page(String title, List<Widget> children) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(title: Text(title)),
        body: ListView(padding: const EdgeInsets.all(20), children: children),
      ),
    ),
  );
  Widget _copy(String title, String value) => ListTile(
    title: Text(title),
    subtitle: Text(value),
    trailing: IconButton(
      icon: const Icon(Icons.copy),
      onPressed: () => Clipboard.setData(ClipboardData(text: value)),
    ),
  );
  void _edit() async {
    if (!_current || _user == null || _profileSaving) {
      return;
    }

    if (!_profileAvailable) {
      await _loadServerProfile();
      if (!_current) return;
    }

    if (!_profileAvailable) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile unavailable. Please retry.')),
      );
      return;
    }
    if (!mounted) return;
    final result = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (_) => _ProfileEditor(user: _user!, prefs: _prefs),
      ),
    );
    if (result != null && _current) await _save(result);
  }

  Future<void> _logout() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Sign out?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (yes != true || !_current) return;
    setState(() => _busy = true);
    try {
      await _auth.logout();
      if (mounted) context.go('/role-selection');
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Sign out failed. Please retry.')),
        );
      }
    }
  }

  Future<void> _loadAccountWallet() async {
    if (!_current || _user == null || _walletLoading) return;

    setState(() {
      _walletLoading = true;
      _accountWallet = null;
    });

    try {
      final wallet = await WalletService(generation: _generation).balance();

      if (!_current) return;
      setState(() => _accountWallet = wallet);
    } catch (_) {
      if (_current) setState(() => _accountWallet = null);
    } finally {
      if (_current) setState(() => _walletLoading = false);
    }
  }

  Future<void> _openAccountPage(Widget page) async {
    if (!_current || _busy) return;

    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));

    if (_current) await _loadAccountWallet();
  }

  void _openWallet() {
    _openAccountPage(const WalletScreen());
  }

  void _openSupport() {
    _openAccountPage(const SupportScreen());
  }

  void _openSafety() {
    _openAccountPage(const SafetyScreen());
  }

  void _openContacts() {
    _openAccountPage(const EmergencyContactsScreen());
  }

  void _openRides() {
    if (_current && !_busy) context.go('/passenger-rides');
  }

  String _accountMoney(int paise) {
    return '\u20B9${paise ~/ 100}.${(paise % 100).toString().padLeft(2, '0')}';
  }

  Widget _walletPanel() {
    final wallet = _accountWallet;

    return AccountPanel(
      dark: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: _openWallet,
            child: const Row(
              children: [
                Icon(
                  Icons.account_balance_wallet_outlined,
                  color: AccountColors.green,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Veygo Wallet',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right, color: Colors.white),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Available balance',
            style: TextStyle(color: Color(0xFFCBD5E1)),
          ),
          const SizedBox(height: 5),
          Text(
            _walletLoading
                ? 'Loading...'
                : wallet == null
                ? 'Unavailable'
                : _accountMoney(wallet.availablePaise),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 16),
          AccountPrimaryButton(label: 'Open wallet', onPressed: _openWallet),
          const SizedBox(height: 8),
          const Text(
            'Test payments only',
            style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 11),
          ),
        ],
      ),
    );
  }

  void _accountInformation() {
    if (!_current) return;

    _openAccountPage(
      const AccountSettingsScreen(page: AccountSettingsPage.privacy),
    );
  }

  void _paymentMethods() {
    if (!_current) return;
    _page('Payment methods', [
      const AccountPanel(
        child: Column(
          children: [
            ListTile(
              leading: Icon(Icons.payments_outlined),
              title: Text('Cash'),
              subtitle: Text('Pay the driver directly'),
            ),
            Divider(),
            ListTile(
              leading: Icon(Icons.account_balance_wallet_outlined),
              title: Text('Veygo Wallet'),
              subtitle: Text('Subject to account eligibility and balance'),
            ),
            Divider(),
            ListTile(
              leading: Icon(Icons.qr_code),
              title: Text('UPI'),
              subtitle: Text('Razorpay test checkout'),
            ),
            Divider(),
            ListTile(
              leading: Icon(Icons.credit_card),
              title: Text('Card'),
              subtitle: Text('Razorpay test checkout'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      const Text(
        'Available payment options are confirmed during booking. '
        'Live gateway payments are not enabled.',
      ),
    ]);
  }

  void _aboutVeygo() {
    if (!_current) return;
    _page('About Veygo', [
      const AccountPanel(
        child: Column(
          children: [
            AccountBrand(),
            SizedBox(height: 12),
            Text('Your everyday ride partner'),
            SizedBox(height: 12),
            Text('Campus ride booking and driver services'),
          ],
        ),
      ),
      const SizedBox(height: 16),
      AccountAction(
        icon: Icons.headset_mic_outlined,
        title: 'Help centre',
        subtitle: 'Contact Veygo support',
        onTap: _openSupport,
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AccountColors.background,
    appBar: AppBar(
      title: const Text(
        'Account',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
      centerTitle: false,
      backgroundColor: AccountColors.background,
      surfaceTintColor: Colors.transparent,
      actions: const [
        Padding(
          padding: EdgeInsets.only(right: 20),
          child: Center(child: AccountBrand()),
        ),
      ],
    ),
    bottomNavigationBar: const PassengerFooter(index: 3),
    body: !_current
        ? const Center(child: Text('Please sign in again.'))
        : _busy
        ? const VeygoLoadingState()
        : _user == null
        ? Center(
            child: _error == null
                ? const CircularProgressIndicator()
                : TextButton(onPressed: _load, child: Text(_error!)),
          )
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                AccountProfileCard(
                  name: _name,
                  subtitle: _user!.phone.isNotEmpty
                      ? _user!.phone
                      : _user!.email,
                  onManage: _edit,
                  metrics: [
                    AccountMetric(label: 'Total rides', value: '\u2014'),
                    AccountMetric(label: 'Member since', value: _memberSince),
                    AccountMetric(label: 'Account', value: 'Passenger'),
                  ],
                ),
                const SizedBox(height: 12),
                const ProfileRatingCard(),
                const SizedBox(height: 14),
                _walletPanel(),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: AccountQuickAction(
                        icon: Icons.directions_car_outlined,
                        title: 'My rides',
                        onTap: _openRides,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AccountQuickAction(
                        icon: Icons.headset_mic_outlined,
                        title: 'Help centre',
                        onTap: _openSupport,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AccountQuickAction(
                        icon: Icons.shield_outlined,
                        title: 'Safety',
                        onTap: _openSafety,
                      ),
                    ),
                  ],
                ),
                AccountSection(
                  title: 'Your account',
                  children: [
                    AccountAction(
                      icon: Icons.person_outline,
                      title: 'Personal information',
                      subtitle: 'Name, phone and email',
                      onTap: _edit,
                    ),
                    AccountAction(
                      icon: Icons.place_outlined,
                      title: 'Saved places',
                      subtitle: 'Home, college and favourites',
                      onTap: () => _openAccountPage(const SavedPlacesScreen()),
                    ),
                    AccountAction(
                      icon: Icons.tune,
                      title: 'Ride preferences',
                      subtitle: 'Personalise your ride experience',
                      onTap: _ridePreferences,
                    ),
                  ],
                ),
                AccountSection(
                  title: 'Payments & activity',
                  children: [
                    AccountAction(
                      icon: Icons.credit_card,
                      title: 'Payment methods',
                      subtitle: 'Cash, wallet, UPI and card',
                      onTap: _paymentMethods,
                    ),
                    AccountAction(
                      icon: Icons.receipt_long_outlined,
                      title: 'Transaction history',
                      subtitle: 'View wallet transactions',
                      onTap: _openWallet,
                    ),
                    AccountAction(
                      icon: Icons.refresh,
                      title: 'Recover payment',
                      subtitle: 'Recover wallet payments',
                      onTap: _openWallet,
                    ),
                    AccountAction(
                      icon: Icons.card_giftcard,
                      title: 'Offers & rewards',
                      subtitle: 'Invite friends to Veygo',
                      onTap: () => _page('Offers & rewards', [
                        _copy(
                          'Invitation',
                          'Try Veygo Ride for campus travel at GNDU.',
                        ),
                        const Text('Referral rewards are not available yet.'),
                      ]),
                    ),
                  ],
                ),
                AccountSection(
                  title: 'Safety & security',
                  children: [
                    AccountAction(
                      icon: Icons.contacts_outlined,
                      title: 'Emergency contacts',
                      subtitle: 'Manage trusted contacts',
                      onTap: _openContacts,
                    ),
                    AccountAction(
                      icon: Icons.shield_outlined,
                      title: 'Safety centre',
                      subtitle: 'Ride safety and assistance',
                      onTap: _openSafety,
                    ),
                    AccountAction(
                      icon: Icons.lock_outline,
                      title: 'Privacy & security',
                      subtitle: 'Account information and assistance',
                      onTap: _accountInformation,
                    ),
                  ],
                ),
                AccountSection(
                  title: 'Preferences',
                  children: [
                    AccountAction(
                      icon: Icons.notifications_outlined,
                      title: 'Notifications',
                      subtitle: 'Notification permissions',
                      onTap: () => _openAccountPage(
                        const AccountSettingsScreen(
                          page: AccountSettingsPage.notifications,
                        ),
                      ),
                    ),
                    AccountAction(
                      icon: Icons.language,
                      title: 'Language',
                      subtitle: 'English',
                      onTap: () => _openAccountPage(
                        const AccountSettingsScreen(
                          page: AccountSettingsPage.language,
                        ),
                      ),
                    ),
                    AccountAction(
                      icon: Icons.palette_outlined,
                      title: 'Appearance',
                      subtitle: 'Veygo default',
                      onTap: () => _openAccountPage(
                        const AccountSettingsScreen(
                          page: AccountSettingsPage.appearance,
                        ),
                      ),
                    ),
                  ],
                ),
                AccountSection(
                  title: 'Help & information',
                  children: [
                    AccountAction(
                      icon: Icons.headset_mic_outlined,
                      title: 'Help centre',
                      subtitle: 'Get help with your rides',
                      onTap: _openSupport,
                    ),
                    AccountAction(
                      icon: Icons.forum_outlined,
                      title: 'My support tickets',
                      subtitle: 'Track support requests',
                      onTap: () =>
                          _openAccountPage(const SupportHistoryScreen()),
                    ),
                    AccountAction(
                      icon: Icons.policy_outlined,
                      title: 'Legal information',
                      subtitle: 'Draft policies pending approval',
                      onTap: () => _page('Legal information', const [
                        Text(
                          'Draft policies - pending operator approval',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        ExpansionTile(
                          title: Text('Terms of use'),
                          children: [
                            ListTile(
                              title: Text(
                                'Provide accurate booking information, '
                                'respect drivers and follow campus rules. '
                                'Service depends on driver availability.',
                              ),
                            ),
                          ],
                        ),
                        ExpansionTile(
                          title: Text('Privacy'),
                          children: [
                            ListTile(
                              title: Text(
                                'Account and trip information is used '
                                'to operate bookings. Location is used '
                                'for pickup and tracking. Retention '
                                'and deletion terms require approval.',
                              ),
                            ),
                          ],
                        ),
                        ExpansionTile(
                          title: Text('Cancellation and refunds'),
                          children: [
                            ListTile(
                              title: Text(
                                'Cancellation availability depends on '
                                'ride status. Applicable charges are '
                                'disclosed before confirmation.',
                              ),
                            ),
                          ],
                        ),
                      ]),
                    ),
                    AccountAction(
                      icon: Icons.info_outline,
                      title: 'About Veygo',
                      subtitle: 'Application information',
                      onTap: _aboutVeygo,
                    ),
                  ],
                ),
                AccountLogoutButton(onPressed: _logout),
                const AccountFooter(),
              ],
            ),
          ),
  );
}

class _ProfileEditor extends StatefulWidget {
  final UserModel user;
  final Map<String, dynamic> prefs;
  const _ProfileEditor({required this.user, required this.prefs});
  @override
  State<_ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<_ProfileEditor> {
  late final TextEditingController _name, _department, _hostel;
  @override
  void initState() {
    super.initState();
    _name = TextEditingController(
      text: widget.prefs['nickname']?.toString() ?? widget.user.name,
    );
    _department = TextEditingController(
      text: widget.prefs['department']?.toString() ?? '',
    );
    _hostel = TextEditingController(
      text: widget.prefs['hostel']?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _department.dispose();
    _hostel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Edit profile')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const CircleAvatar(radius: 40, child: Icon(Icons.person, size: 40)),
        const SizedBox(height: 16),
        const Text('Personal preferences are saved to your Veygo account.'),
        TextField(
          controller: _name,
          maxLength: 60,
          decoration: const InputDecoration(
            labelText: 'Preferred display name',
          ),
        ),
        TextField(
          controller: _department,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Department (optional)'),
        ),
        TextField(
          controller: _hostel,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Hostel (optional)'),
        ),
        ListTile(
          title: const Text('Account email'),
          subtitle: Text(widget.user.email),
        ),
        ListTile(
          title: const Text('Registered phone'),
          subtitle: Text(widget.user.phone),
        ),
        const Text(
          'Account identity and photo changes require a verified server profile API.',
        ),
        const SizedBox(height: 20),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, {
            ...widget.prefs,
            'nickname': _name.text.trim(),
            'department': _department.text.trim(),
            'hostel': _hostel.text.trim(),
          }),
          child: const Text('Save preferences'),
        ),
      ],
    ),
  );
}
