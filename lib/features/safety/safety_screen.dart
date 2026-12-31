import 'dart:async';

import 'safety_privacy.dart';
import 'emergency_share.dart';
import 'emergency_contacts_screen.dart';

import 'package:flutter/material.dart';

import '../../core/design/veygo_responsive.dart';

import 'package:url_launcher/url_launcher.dart';

class SafetyScreen extends StatefulWidget {
  final String? rideReference;

  const SafetyScreen({super.key, this.rideReference});

  @override
  State<SafetyScreen> createState() => _SafetyScreenState();
}

class _SafetyScreenState extends State<SafetyScreen>
    with WidgetsBindingObserver {
  static const green = Color(0xFF02CA51);
  static const red = Color(0xFFDC2626);

  final _privacy = SafetyPrivacySession();

  Timer? _sessionTimer;

  bool _foreground = true;
  bool _expired = false;

  bool get _privateActionsAllowed =>
      mounted && _foreground && !_expired && _privacy.valid;

  String? get rideReference =>
      _privateActionsAllowed ? widget.rideReference : null;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    _sessionTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted || _expired) return;

      if (!_privacy.valid) {
        setState(() => _expired = true);
        _sessionTimer?.cancel();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;

    setState(() {
      _foreground = state == AppLifecycleState.resumed;

      if (!_privacy.valid) {
        _expired = true;
      }
    });
  }

  @override
  void dispose() {
    _sessionTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _emergencyCall(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Emergency assistance'),
        content: const Text(
          'Open your phone dialler with 112, '
          'India\'s emergency helpline?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Open dialler'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    try {
      final opened = await launchUrl(
        Uri(scheme: 'tel', path: '112'),
        mode: LaunchMode.externalApplication,
      );

      if (opened) return;
    } catch (_) {
      // Provide a manual fallback.
    }

    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Unable to open dialler. Dial 112 manually.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_foreground) {
      return const Scaffold(
        backgroundColor: Color(0xFFF2FAF5),
        body: Center(
          child: Icon(
            Icons.shield_outlined,
            color: Color(0xFF02CA51),
            size: 64,
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: const Color(0xFFF2FAF5),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Safety Centre',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        centerTitle: true,
      ),
      body: VeygoResponsiveSafeArea(
        maxWidth: VeygoResponsive.contentMaxWidth,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Column(
                children: [
                  CircleAvatar(
                    radius: 38,
                    backgroundColor: Color(0xFFE8FAEF),
                    child: Icon(Icons.shield_outlined, color: green, size: 42),
                  ),
                  SizedBox(height: 18),
                  Text(
                    'Your safety matters',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                  ),
                  SizedBox(height: 10),
                  Text(
                    'Access emergency assistance '
                    'whenever you need it.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),
            Card(
              color: Colors.white,
              elevation: 0,
              child: ListTile(
                leading: const Icon(Icons.contacts_outlined, color: green),
                title: const Text('Emergency contacts'),
                subtitle: const Text('Manage trusted contacts'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  if (!_privateActionsAllowed) return;
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const EmergencyContactsScreen(),
                    ),
                  );
                },
              ),
            ),

            const SizedBox(height: 12),
            if (_privateActionsAllowed)
              EmergencyShareButton(rideReference: rideReference),

            if (!_privateActionsAllowed)
              const Card(
                child: ListTile(
                  leading: Icon(Icons.lock_outline),
                  title: Text('Private safety features unavailable'),
                  subtitle: Text(
                    'Return to your account and sign in again '
                    'to access contacts and location sharing. '
                    'Emergency calling remains available.',
                  ),
                ),
              ),
            const SizedBox(height: 24),
            SizedBox(
              height: 60,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: red,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onPressed: () => _emergencyCall(context),
                icon: const Icon(Icons.sos_rounded),
                label: const Text(
                  'Emergency SOS - 112',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            const SizedBox(height: 24),
            const Card(
              color: Colors.white,
              elevation: 0,
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Safety guidelines',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 16),
                    Text('Verify your ride details before boarding.'),
                    SizedBox(height: 12),
                    Text('Move to a safe public place if possible.'),
                    SizedBox(height: 12),
                    Text('Inform someone you trust if you feel unsafe.'),
                    SizedBox(height: 12),
                    Text('Call 112 in an emergency.'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Veygo does not automatically dispatch emergency '
              'services or transmit your location when you '
              'open the emergency dialler.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
