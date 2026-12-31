import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/design/veygo_responsive.dart';

import 'package:dio/dio.dart';

import '../../core/network/api_client.dart';
import '../../services/support_service.dart';

class CreateTicketScreen extends StatefulWidget {
  const CreateTicketScreen({super.key});

  @override
  State<CreateTicketScreen> createState() => _CreateTicketScreenState();
}

class _CreateTicketScreenState extends State<CreateTicketScreen>
    with WidgetsBindingObserver {
  static const green = Color(0xFF02CA51);
  static const heading = Color(0xFF111820);
  static const secondary = Color(0xFF64748B);

  final _form = GlobalKey<FormState>();
  final _subject = TextEditingController();
  final _message = TextEditingController();

  final _api = ApiClient.instance;
  final _service = SupportService();

  late final int _generation;

  Timer? _privacyTimer;

  bool _foreground = true;
  bool _sessionExpired = false;

  void _checkSessionPrivacy() {
    if (!mounted || _sessionExpired) return;

    if (!_api.isAuthenticationCurrent(_generation)) {
      setState(() {
        _sessionExpired = true;
        _subject.clear();
        _message.clear();
        _requestKey = null;
        _pendingPayload = null;
        _storageKey = null;
        _error = null;
      });

      _privacyTimer?.cancel();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;

    _checkSessionPrivacy();

    setState(() {
      _foreground = state == AppLifecycleState.resumed;
    });
  }

  final _storage = const FlutterSecureStorage();

  String? _storageKey;
  bool _recovering = true;
  bool _recoveryFailed = false;

  Future<String> _pendingStorageKey(String token) async {
    final parts = token.split('.');

    if (parts.length != 3) {
      throw const FormatException('Invalid session token.');
    }

    final decoded = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );

    final id = int.tryParse(decoded['data']['user']['id'].toString());

    if (id == null || id <= 0) {
      throw const FormatException('Invalid account reference.');
    }

    return 'veygo_pending_support_v1_$id';
  }

  Future<void> _restorePendingTicket() async {
    try {
      final token = await _api.getToken();

      if (!_valid || token == null || token.isEmpty) {
        throw StateError('Session unavailable.');
      }

      final key = await _pendingStorageKey(token);
      final saved = await _storage.read(key: key);

      if (!_valid) return;

      _storageKey = key;

      if (saved != null) {
        final data = jsonDecode(saved);

        if (data is! Map ||
            data['request_key'] is! String ||
            !RegExp(r'^[a-f0-9]{64}$')
                .hasMatch(data['request_key'] as String) ||
            !_categories.containsKey(data['category']) ||
            data['subject'] is! String ||
            data['message'] is! String) {
          throw const FormatException('Invalid saved support request.');
        }

        _category = data['category'] as String;
        _subject.text = data['subject'] as String;
        _message.text = data['message'] as String;
        _requestKey = data['request_key'] as String;

        _pendingPayload = jsonEncode([_category, _subject.text, _message.text]);

        _uncertain = true;
        _error =
            'An unfinished request was recovered. '
            'Retry to confirm its submission.';
      }
    } catch (_) {
      if (!mounted) return;

      _recoveryFailed = true;
      _error =
          'Unable to recover saved requests safely. '
          'Close and reopen this screen.';
    } finally {
      if (mounted) {
        setState(() => _recovering = false);
      }
    }
  }

  Future<void> _persistPendingTicket(String subject, String message) async {
    final key = _storageKey;

    if (!_valid || key == null || _requestKey == null) {
      throw StateError('Request storage unavailable.');
    }

    await _storage.write(
      key: key,
      value: jsonEncode({
        'category': _category,
        'subject': subject,
        'message': message,
        'request_key': _requestKey,
      }),
    );
  }

  Future<void> _clearPendingTicket() async {
    final key = _storageKey;

    if (key == null) {
      throw StateError('Request storage unavailable.');
    }

    await _storage.delete(key: key);
  }

  String _category = 'ride';
  String? _requestKey;
  String? _pendingPayload;
  String? _error;

  bool _submitting = false;
  bool _uncertain = false;

  static const _categories = {
    'ride': 'Ride related',
    'payment': 'Payment issue',
    'wallet': 'Wallet issue',
    'driver': 'Driver related',
    'account': 'Account issue',
    'safety': 'Safety concern',
    'other': 'Other',
  };

  bool get _valid =>
      mounted && !_sessionExpired && _api.isAuthenticationCurrent(_generation);

  @override
  void initState() {
    super.initState();
    _generation = _api.authenticationGeneration;

    WidgetsBinding.instance.addObserver(this);

    _privacyTimer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _checkSessionPrivacy(),
    );
    _restorePendingTicket();
  }

  @override
  void dispose() {
    _privacyTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _subject.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _resetPendingRequest() async {
    if (!_foreground) return;
    if (!_valid ||
        _submitting ||
        _recovering ||
        _recoveryFailed ||
        !_uncertain ||
        _requestKey == null) {
      return;
    }

    final requestKey = _requestKey!;

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Reset unfinished request?'),
          content: const Text(
            'Veygo will check whether your previous request '
            'already created a ticket.\n\n'
            'Existing tickets will be preserved. If no ticket '
            'exists, the old request will be permanently blocked.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep request'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Reset request'),
            ),
          ],
        ),
      );

      if (!_valid || confirmed != true || _requestKey != requestKey) {
        return;
      }

      final token = await _api.getToken();

      if (!_valid || token == null || token.isEmpty) {
        throw StateError('Session unavailable.');
      }

      final result = await _service.abandonRequest(
        requestKey: requestKey,
        expectedAccessToken: token,
      );

      if (!_valid || _requestKey != requestKey) return;

      await _clearPendingTicket();

      if (!_valid) return;

      final abandoned = result['abandoned'] == true;

      setState(() {
        _requestKey = null;
        _pendingPayload = null;
        _uncertain = false;
        _error = null;

        if (!abandoned) {
          _subject.clear();
          _message.clear();
        }
      });

      final message = abandoned
          ? 'Previous request reset. You can edit your details.'
          : 'Ticket #${result['ticket_id']} already exists. '
                'View it in My Support Tickets.';

      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (!_valid) return;

      setState(() {
        _error =
            'Unable to confirm request reset. '
            'Your pending request has been retained.';
      });
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  Future<void> _submit() async {
    if (!_foreground) return;
    if (_submitting || _recovering || _recoveryFailed || !_valid) return;
    if (!_form.currentState!.validate()) return;

    FocusScope.of(context).unfocus();

    final subject = _subject.text.trim();
    final message = _message.text.trim();

    final payload = jsonEncode([_category, subject, message]);

    if (_pendingPayload != null && _pendingPayload != payload) {
      setState(() {
        _error = 'Retry the original request first.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final token = await _api.getToken();

      if (!_valid || token == null || token.isEmpty) {
        throw StateError('Session expired.');
      }

      _requestKey ??= SupportService.createRequestKey();
      _pendingPayload = payload;

      await _persistPendingTicket(subject, message);

      if (!_valid) return;

      final result = await _service.createTicket(
        category: _category,
        subject: subject,
        message: message,
        requestKey: _requestKey!,
        expectedAccessToken: token,
      );

      if (!_valid) return;

      await _clearPendingTicket();

      if (!_valid) return;

      _requestKey = null;
      _pendingPayload = null;

      setState(() {
        _submitting = false;
        _uncertain = false;
      });

      final ticketId = result['ticket_id'];

      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.check_circle_outline, color: green, size: 52),
          title: const Text('Ticket submitted'),
          content: Text(
            'Your support ticket #$ticketId has been '
            'submitted for manual review.',
            textAlign: TextAlign.center,
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
          ],
        ),
      );

      if (mounted) Navigator.pop(context, true);
    } on DioException catch (error) {
      if (!_valid) return;
      if (!mounted) return;

      final status = error.response?.statusCode;

      setState(() {
        _uncertain = _pendingPayload != null;

        _error = status == 401
            ? 'Your sign-in session has expired.'
            : status == 429
            ? 'Ticket limit reached. Retry later.'
            : status == 400 || status == 413
            ? 'Request rejected. Check support history '
                  'before resetting this request.'
            : 'Submission could not be confirmed. '
                  'Retry the original request.';
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _uncertain = _pendingPayload != null;

        _error = !_valid
            ? 'Your sign-in session has expired.'
            : 'Unable to confirm submission. Please retry.';
      });
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  InputDecoration _decoration(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: green),
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFE5EEE8)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: green),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_foreground) {
      return const Scaffold(
        backgroundColor: Color(0xFFF2FAF5),
        body: Center(
          child: Icon(Icons.shield_outlined, color: green, size: 64),
        ),
      );
    }
    if (!_valid) {
      return Scaffold(
        appBar: AppBar(title: const Text('Support')),
        body: const Center(child: Text('Your sign-in session has expired.')),
      );
    }

    if (_recovering) {
      return Scaffold(
        appBar: AppBar(title: const Text('Support')),
        body: const Center(child: CircularProgressIndicator(color: green)),
      );
    }

    final locked = _submitting || _uncertain || _recoveryFailed;

    return PopScope(
      canPop: !_submitting,
      child: Scaffold(
        backgroundColor: const Color(0xFFF2FAF5),
        appBar: AppBar(
          backgroundColor: Colors.white,
          centerTitle: true,
          title: const Text('Create Support Ticket'),
        ),
        body: VeygoResponsiveSafeArea(
          maxWidth: VeygoResponsive.formMaxWidth,
          child: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'Tell us what happened',
                  style: TextStyle(
                    color: heading,
                    fontSize: 25,
                    fontWeight: FontWeight.w800,
                  ),
                ),

                const SizedBox(height: 8),

                const Text(
                  'Provide relevant details so your '
                  'request can be reviewed.',
                  style: TextStyle(color: secondary),
                ),

                const SizedBox(height: 24),

                DropdownButtonFormField<String>(
                  initialValue: _category,
                  decoration: _decoration('Category', Icons.category_outlined),
                  items: _categories.entries.map((entry) {
                    return DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    );
                  }).toList(),
                  onChanged: locked
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() => _category = value);
                          }
                        },
                ),

                const SizedBox(height: 16),

                TextFormField(
                  controller: _subject,
                  readOnly: locked,
                  maxLength: 120,
                  decoration: _decoration('Subject', Icons.subject),
                  validator: (value) {
                    final text = value?.trim() ?? '';

                    if (text.length < 3 || utf8.encode(text).length > 120) {
                      return 'Enter a valid subject.';
                    }

                    return null;
                  },
                ),

                const SizedBox(height: 12),

                TextFormField(
                  controller: _message,
                  readOnly: locked,
                  minLines: 6,
                  maxLines: 10,
                  maxLength: 3000,
                  decoration: _decoration(
                    'Describe your issue',
                    Icons.edit_note,
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';

                    if (text.length < 10 || utf8.encode(text).length > 3000) {
                      return 'Enter a valid description.';
                    }

                    return null;
                  },
                ),

                const SizedBox(height: 12),

                const Card(
                  color: Colors.white,
                  elevation: 0,
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Never include passwords, OTPs, '
                      'card details or UPI PINs.\n\n'
                      'Support tickets are not monitored '
                      'as an emergency service. For immediate '
                      'danger, call 112.',
                      style: TextStyle(color: secondary, height: 1.5),
                    ),
                  ),
                ),

                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Colors.red)),
                ],

                if (_uncertain) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Retry before leaving this screen. '
                    'Check ticket history before creating '
                    'another request.',
                    style: TextStyle(color: secondary),
                  ),
                ],

                const SizedBox(height: 24),

                SizedBox(
                  height: 54,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: green,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _submitting || _recoveryFailed ? null : _submit,
                    icon: _submitting
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.send_rounded),
                    label: Text(
                      _submitting
                          ? 'Submitting...'
                          : _uncertain
                          ? 'Retry submission'
                          : 'Submit ticket',
                    ),
                  ),
                ),

                if (_uncertain) ...[
                  const SizedBox(height: 12),

                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFB45309),
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: _submitting || _recoveryFailed
                        ? null
                        : _resetPendingRequest,
                    icon: const Icon(Icons.restart_alt_rounded),
                    label: const Text('Reset unfinished request'),
                  ),

                  const SizedBox(height: 8),

                  const Text(
                    'Existing support tickets will not be deleted.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: secondary, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
