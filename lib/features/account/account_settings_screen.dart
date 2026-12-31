import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/design/veygo_responsive.dart';

import 'package:url_launcher/url_launcher.dart';

import '../../core/network/api_client.dart';
import '../support/support_screen.dart';
import '../safety/emergency_contacts_screen.dart';
import '../safety/safety_screen.dart';
import 'widgets/account_components.dart';

enum AccountSettingsPage {
  privacy,
  notifications,
  language,
  appearance,
  preferences,
  policies,
}

class AccountSettingsScreen extends StatefulWidget {
  final AccountSettingsPage page;
  final bool driver;

  const AccountSettingsScreen({
    super.key,
    required this.page,
    this.driver = false,
  });

  @override
  State<AccountSettingsScreen> createState() => _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends State<AccountSettingsScreen>
    with WidgetsBindingObserver {
  final _api = ApiClient.instance;

  late final int _generation;
  Timer? _timer;

  bool _foreground = true;
  bool _expired = false;
  bool _opening = false;

  bool get _current =>
      mounted &&
      _foreground &&
      !_expired &&
      _api.isAuthenticationCurrent(_generation);

  @override
  void initState() {
    super.initState();

    _generation = _api.authenticationGeneration;

    final lifecycle = WidgetsBinding.instance.lifecycleState;

    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;

    WidgetsBinding.instance.addObserver(this);

    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted && !_api.isAuthenticationCurrent(_generation)) {
        setState(() => _expired = true);
        _timer?.cancel();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;

    setState(() {
      _foreground = state == AppLifecycleState.resumed;

      if (!_api.isAuthenticationCurrent(_generation)) {
        _expired = true;
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _open(Widget page) async {
    if (!_current || _opening) return;

    _opening = true;

    try {
      await Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => page));
    } finally {
      _opening = false;
    }
  }

  void _support() {
    _open(const SupportScreen());
  }

  String get _title {
    switch (widget.page) {
      case AccountSettingsPage.privacy:
        return 'Privacy & security';
      case AccountSettingsPage.notifications:
        return 'Notifications';
      case AccountSettingsPage.language:
        return 'Language';
      case AccountSettingsPage.appearance:
        return 'Appearance';
      case AccountSettingsPage.preferences:
        return 'App preferences';
      case AccountSettingsPage.policies:
        return 'Legal information';
    }
  }

  Widget _header(IconData icon, String title, String subtitle) {
    return AccountPanel(
      dark: widget.driver,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 38, color: AccountColors.green),
          const SizedBox(height: 16),
          Text(
            title,
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w800,
              color: widget.driver ? Colors.white : AccountColors.dark,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: TextStyle(
              height: 1.5,
              color: widget.driver ? Colors.white70 : AccountColors.secondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _note(String message) {
    return AccountPanel(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, color: AccountColors.greenDark),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                height: 1.5,
                color: AccountColors.secondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _privacy() {
    return [
      _header(
        Icons.shield_outlined,
        'Your privacy matters',
        'Manage account assistance, location privacy '
            'and personal safety.',
      ),
      AccountSection(
        title: 'Account security',
        children: [
          AccountAction(
            icon: Icons.lock_reset,
            title: 'Password recovery',
            subtitle: 'Request account recovery assistance',
            onTap: _support,
          ),
          AccountAction(
            icon: Icons.verified_user_outlined,
            title: 'Account identity',
            subtitle: 'Request verified email or mobile changes',
            onTap: _support,
          ),
          AccountAction(
            icon: Icons.devices_outlined,
            title: 'Unrecognised account activity',
            subtitle: 'Report suspicious activity',
            onTap: _support,
          ),
        ],
      ),
      AccountSection(
        title: 'Safety & privacy',
        children: [
          AccountAction(
            icon: Icons.contacts_outlined,
            title: 'Emergency contacts',
            subtitle: 'Manage trusted contacts',
            onTap: () => _open(const EmergencyContactsScreen()),
          ),
          AccountAction(
            icon: Icons.shield_outlined,
            title: 'Safety centre',
            subtitle: 'Emergency assistance and safety guidance',
            onTap: () => _open(const SafetyScreen()),
          ),
          AccountAction(
            icon: Icons.location_on_outlined,
            title: 'Location privacy',
            subtitle: 'Manage location access on your device',
            onTap: () => _information(
              'Location privacy',
              'Veygo uses location for pickup selection, '
                  'ride tracking and driver availability. '
                  'You can review location permissions in '
                  'your device settings. Restricting location '
                  'access may affect ride functionality.',
            ),
          ),
        ],
      ),
      AccountSection(
        title: 'Account data',
        children: [
          AccountAction(
            icon: Icons.download_outlined,
            title: 'Request account information',
            subtitle: 'Contact support about your account data',
            onTap: _support,
          ),
          AccountAction(
            icon: Icons.delete_outline,
            title: 'Request account deletion',
            subtitle: 'Support-assisted account closure',
            onTap: _deletion,
          ),
        ],
      ),
      _note(
        'Never share your password, ride OTP, payment PIN '
        'or banking credentials through support messages.',
      ),
    ];
  }

  Future<void> _information(String title, String message) async {
    if (!_current) return;

    await showDialog<void>(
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

  Future<void> _deletion() async {
    if (!_current || _opening) return;

    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Request account deletion'),
        content: const SingleChildScrollView(
          child: Text(
            'Account deletion requires identity verification '
            'and review of outstanding rides, refunds, wallet '
            'balances and driver settlements.\n\n'
            'Continue to support and create a ticket titled '
            '"Account deletion request".\n\n'
            'Opening support does not delete your account '
            'or automatically submit a request.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continue to support'),
          ),
        ],
      ),
    );

    if (proceed == true && _current) {
      _support();
    }
  }

  Future<void> _openNotificationSettings() async {
    if (!_current || _opening) return;

    _opening = true;

    try {
      final opened = await launchUrl(
        Uri.parse('app-settings:'),
        mode: LaunchMode.externalApplication,
      );

      if (!opened && _current) {
        await _information(
          'Notification settings',
          'Unable to open device settings. Please open '
              'your phone settings and manage Veygo notifications.',
        );
      }
    } catch (_) {
      if (_current) {
        await _information(
          'Notification settings',
          'Your device could not open app settings. '
              'Please manage Veygo notifications from system settings.',
        );
      }
    } finally {
      _opening = false;
    }
  }

  List<Widget> _notifications() {
    return [
      _header(
        Icons.notifications_outlined,
        'Stay informed',
        'Manage ride alerts and notification access.',
      ),
      AccountSection(
        title: 'Ride notifications',
        children: [
          AccountAction(
            icon: Icons.notifications_active_outlined,
            title: 'Device notification permissions',
            subtitle: 'Manage access in your phone settings',
            onTap: _openNotificationSettings,
          ),
          if (widget.driver)
            AccountAction(
              icon: Icons.volume_up_outlined,
              title: 'Ride alert sound & vibration',
              subtitle: 'Existing controls in the dashboard menu',
              onTap: () => _information(
                'Driver ride alerts',
                'Return to the driver dashboard and open '
                    'its menu to manage ride alert sound '
                    'and vibration.',
              ),
            ),
          AccountAction(
            icon: Icons.support_agent,
            title: 'Notification assistance',
            subtitle: 'Report missing ride notifications',
            onTap: _support,
          ),
        ],
      ),
      _note(
        'Disabling notifications may cause you to miss '
        'important ride updates. Delivery also depends '
        'on connectivity and device restrictions.',
      ),
    ];
  }

  List<Widget> _language() {
    return [
      _header(
        Icons.language,
        'App language',
        'English is the currently supported app language.',
      ),
      const AccountPanel(
        child: Column(
          children: [
            ListTile(
              leading: Icon(Icons.check_circle, color: AccountColors.greenDark),
              title: Text('English'),
              subtitle: Text('Current language'),
            ),
            Divider(),
            ListTile(
              leading: Icon(Icons.language),
              title: Text('Hindi'),
              subtitle: Text('Translation not available yet'),
              enabled: false,
            ),
            Divider(),
            ListTile(
              leading: Icon(Icons.language),
              title: Text('Punjabi'),
              subtitle: Text('Translation not available yet'),
              enabled: false,
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _appearance() {
    return [
      _header(
        Icons.palette_outlined,
        'Veygo appearance',
        'The original Veygo interface and brand colours.',
      ),
      AccountPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Veygo default',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                for (final color in [
                  AccountColors.green,
                  AccountColors.dark,
                  AccountColors.background,
                  Colors.white,
                ])
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.only(right: 8),
                      height: 55,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AccountColors.border),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.check_circle, color: AccountColors.greenDark),
              title: Text('Default appearance'),
              subtitle: Text('Currently active'),
            ),
          ],
        ),
      ),
      _note(
        'A separate dark theme is not available yet. '
        'Existing driver and passenger styling is preserved.',
      ),
    ];
  }

  List<Widget> _policies() {
    return [
      _header(
        Icons.policy_outlined,
        'Veygo policies',
        'Draft information pending operator approval.',
      ),
      AccountSection(
        title: 'Service information',
        children: [
          AccountAction(
            icon: Icons.description_outlined,
            title: 'Terms of use',
            subtitle: 'Final terms pending approval',
            onTap: () => _information(
              'Draft terms',
              'Use accurate booking information, respect '
                  'other users and follow applicable campus '
                  'and transportation rules.',
            ),
          ),
          AccountAction(
            icon: Icons.privacy_tip_outlined,
            title: 'Privacy information',
            subtitle: 'Final privacy policy pending approval',
            onTap: () => _information(
              'Draft privacy information',
              'Account and trip information is used to '
                  'operate the service. Final retention, '
                  'access and deletion policies require approval.',
            ),
          ),
          AccountAction(
            icon: Icons.receipt_long_outlined,
            title: 'Payments & refunds',
            subtitle: 'Payment and cancellation information',
            onTap: () => _information(
              'Payments & refunds',
              'Digital payments currently operate in test '
                  'mode. Cancellation eligibility and applicable '
                  'charges depend on the ride status.',
            ),
          ),
          if (widget.driver)
            AccountAction(
              icon: Icons.badge_outlined,
              title: 'Driver partner agreement',
              subtitle: 'Final agreement pending approval',
              onTap: _support,
            ),
        ],
      ),
      _note(
        'These summaries are not final approved legal '
        'agreements or production policies.',
      ),
    ];
  }

  List<Widget> _preferences() {
    return [
      _header(
        Icons.settings_outlined,
        'Personalise your app',
        'Review the available display and language options.',
      ),
      AccountSection(
        title: 'Preferences',
        children: [
          AccountAction(
            icon: Icons.language,
            title: 'Language',
            subtitle: 'English',
            onTap: () => _open(
              AccountSettingsScreen(
                page: AccountSettingsPage.language,
                driver: widget.driver,
              ),
            ),
          ),
          AccountAction(
            icon: Icons.palette_outlined,
            title: 'Appearance',
            subtitle: 'Veygo default',
            onTap: () => _open(
              AccountSettingsScreen(
                page: AccountSettingsPage.appearance,
                driver: widget.driver,
              ),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _content() {
    switch (widget.page) {
      case AccountSettingsPage.privacy:
        return _privacy();
      case AccountSettingsPage.notifications:
        return _notifications();
      case AccountSettingsPage.language:
        return _language();
      case AccountSettingsPage.appearance:
        return _appearance();
      case AccountSettingsPage.preferences:
        return _preferences();
      case AccountSettingsPage.policies:
        return _policies();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AccountColors.background,
      appBar: AppBar(
        title: Text(_title),
        backgroundColor: AccountColors.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: VeygoResponsiveSafeArea(
        maxWidth: VeygoResponsive.contentMaxWidth,
        child: !_current
            ? const Center(child: Text('Account session unavailable.'))
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final item in _content())
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: item,
                    ),
                  AccountFooter(driver: widget.driver),
                ],
              ),
      ),
    );
  }
}
