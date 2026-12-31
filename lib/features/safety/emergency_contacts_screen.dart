import 'safety_privacy.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:url_launcher/url_launcher.dart';

class EmergencyContactsScreen extends StatefulWidget {
  const EmergencyContactsScreen({super.key});

  @override
  State<EmergencyContactsScreen> createState() =>
      _EmergencyContactsScreenState();
}

class _EmergencyContactsScreenState extends State<EmergencyContactsScreen>
    with WidgetsBindingObserver {
  final _privacy = SafetyPrivacySession();

  Timer? _privacyTimer;
  bool _foreground = true;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted || !_privacy.valid) return;

    setState(() {
      _foreground = state == AppLifecycleState.resumed;
    });
  }

  static const green = Color(0xFF02CA51);

  final _storage = const FlutterSecureStorage();
  List<Map<String, String>> _contacts = [];

  bool _loading = true;
  bool _saving = false;
  bool _error = false;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    _privacyTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;

      if (!_privacy.valid) {
        setState(() {});
        _privacyTimer?.cancel();
      }
    });
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = false;
    });

    try {
      final raw = await _storage.read(key: await _privacy.contactsStorageKey());

      final contacts = raw == null
          ? <Map<String, String>>[]
          : (jsonDecode(raw) as List)
                .map((e) => Map<String, String>.from(e as Map))
                .toList();

      if (!mounted || !_privacy.valid) return;

      setState(() {
        _contacts = contacts;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || !_privacy.valid) return;

      setState(() {
        _loading = false;
        _error = true;
      });
    }
  }

  Future<void> _save(List<Map<String, String>> contacts) async {
    if (_saving || _loading || _error) return;

    setState(() => _saving = true);

    try {
      await _storage.write(
        key: await _privacy.contactsStorageKey(),
        value: jsonEncode(contacts),
      );

      if (!mounted || !_privacy.valid) return;

      setState(() => _contacts = contacts);
    } catch (_) {
      if (mounted) {
        _message('Unable to save emergency contacts.');
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addContact() async {
    if (_contacts.length >= 5 || _saving) return;

    final contact = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const _ContactDialog(),
    );

    if (!mounted || contact == null) return;

    if (_contacts.any((e) => e['phone'] == contact['phone'])) {
      _message('This contact already exists.');
      return;
    }

    await _save([..._contacts, contact]);
  }

  Future<void> _removeContact(int index) async {
    if (_saving) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove contact?'),
        content: Text(
          'Remove ${_contacts[index]['name']} '
          'from emergency contacts?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true) return;

    final updated = [..._contacts]..removeAt(index);
    await _save(updated);
  }

  Future<void> _call(String phone) async {
    try {
      final opened = await launchUrl(
        Uri(scheme: 'tel', path: phone),
        mode: LaunchMode.externalApplication,
      );

      if (opened) return;
    } catch (_) {}

    if (mounted) {
      _message('Unable to open dialler. Dial $phone manually.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_privacy.valid || !_foreground) {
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
        centerTitle: true,
        title: const Text('Emergency Contacts'),
      ),
      floatingActionButton:
          _loading || _saving || _error || _contacts.length >= 5
          ? null
          : FloatingActionButton.extended(
              backgroundColor: green,
              foregroundColor: Colors.white,
              onPressed: _addContact,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Add contact'),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: green))
          : _error
          ? Center(
              child: TextButton(
                onPressed: _load,
                child: const Text('Unable to load. Retry'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
              children: [
                const Text(
                  'Trusted contacts',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Add up to five people you trust. '
                  'Contacts are saved on this device and '
                  'are not automatically notified.',
                  style: TextStyle(color: Colors.grey),
                ),
                const SizedBox(height: 24),
                if (_contacts.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(child: Text('No emergency contacts added.')),
                  ),
                for (int i = 0; i < _contacts.length; i++)
                  Card(
                    color: Colors.white,
                    elevation: 0,
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFE8FAEF),
                        child: Icon(Icons.person, color: green),
                      ),
                      title: Text(_contacts[i]['name']!),
                      subtitle: Text(_contacts[i]['phone']!),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Call contact',
                            onPressed: () => _call(_contacts[i]['phone']!),
                            icon: const Icon(Icons.call, color: green),
                          ),
                          IconButton(
                            tooltip: 'Remove contact',
                            onPressed: _saving ? null : () => _removeContact(i),
                            icon: const Icon(
                              Icons.delete_outline,
                              color: Colors.redAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _ContactDialog extends StatefulWidget {
  const _ContactDialog();

  @override
  State<_ContactDialog> createState() => _ContactDialogState();
}

class _ContactDialogState extends State<_ContactDialog> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _form = GlobalKey<FormState>();

  String get _normalizedPhone => _phone.text.replaceAll(RegExp(r'[\s()-]'), '');

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add emergency contact'),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _name,
              maxLength: 60,
              decoration: const InputDecoration(labelText: 'Contact name'),
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? 'Enter a name' : null,
            ),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              maxLength: 20,
              decoration: const InputDecoration(
                labelText: 'Phone number',
                hintText: '+91XXXXXXXXXX',
              ),
              validator: (_) =>
                  RegExp(r'^\+?[0-9]{10,15}$').hasMatch(_normalizedPhone)
                  ? null
                  : 'Enter a valid phone number',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF02CA51),
          ),
          onPressed: () {
            if (!_form.currentState!.validate()) return;

            Navigator.pop(context, {
              'name': _name.text.trim(),
              'phone': _normalizedPhone,
            });
          },
          child: const Text('Save contact'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }
}
