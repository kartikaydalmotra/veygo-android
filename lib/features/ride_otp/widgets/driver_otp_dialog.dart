import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../services/driver_service.dart';

Future<bool> showDriverOtpDialog(
  BuildContext context, {
  required Future<void> Function(String otp) onVerify,
  required bool Function() isSessionValid,
  bool? Function()? resolvedRideResult,
}) async {
  if (!context.mounted || !isSessionValid()) {
    return false;
  }

  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => DriverOtpDialog(
      onVerify: onVerify,
      isSessionValid: isSessionValid,
      resolvedRideResult: resolvedRideResult,
    ),
  );

  return result == true;
}

class DriverOtpDialog extends StatefulWidget {
  final Future<void> Function(String otp) onVerify;
  final bool Function() isSessionValid;
  final bool? Function()? resolvedRideResult;

  const DriverOtpDialog({
    super.key,
    required this.onVerify,
    required this.isSessionValid,
    this.resolvedRideResult,
  });

  @override
  State<DriverOtpDialog> createState() => _DriverOtpDialogState();
}

class _DriverOtpDialogState extends State<DriverOtpDialog>
    with WidgetsBindingObserver {
  static const _green = Color(0xFF02CA51);
  static const _darkGreen = Color(0xFF00A943);
  static const _heading = Color(0xFF111820);
  static const _secondary = Color(0xFF64748B);
  static const _background = Color(0xFFF2FAF5);
  static const _border = Color(0xFFE5EEE8);

  final _controller = TextEditingController();
  final _focusNode = FocusNode();

  Timer? _timer;
  final Stopwatch _lockClock = Stopwatch();

  int _lockDuration = 0;
  int _requestEpoch = 0;
  int? _attemptsRemaining;

  bool _submitting = false;
  bool _foreground = true;
  bool _sessionLost = false;
  bool _refreshRequired = false;
  bool _closing = false;

  String? _error;

  int get _remainingSeconds {
    final milliseconds =
        (_lockDuration * 1000) - _lockClock.elapsedMilliseconds;

    if (milliseconds <= 0) return 0;

    return (milliseconds / 1000).ceil();
  }

  bool get _locked => _remainingSeconds > 0;

  bool get _validOtp =>
      _controller.text.length == 4 &&
      RegExp(r'^[0-9]{4}$').hasMatch(_controller.text);

  bool get _editable =>
      !_submitting &&
      !_locked &&
      !_sessionLost &&
      !_refreshRequired &&
      _foreground;

  bool get _canSubmit => _editable && _validOtp;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    final state = WidgetsBinding.instance.lifecycleState;

    _foreground = state == null || state == AppLifecycleState.resumed;

    _sessionLost = !widget.isSessionValid();

    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
  }

  bool _closeResolvedRide() {
    if (!mounted ||
        _closing ||
        !_foreground ||
        !widget.isSessionValid() ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    final result = widget.resolvedRideResult?.call();
    if (result == null) return false;
    _closing = true;
    _requestEpoch++;
    _timer?.cancel();
    _controller.clear();
    _focusNode.unfocus();
    Navigator.of(context).pop(result);
    return true;
  }

  void _tick() {
    if (!mounted || _closing) return;
    if (_closeResolvedRide()) return;

    if (!_sessionLost && !widget.isSessionValid()) {
      _requestEpoch++;
      _controller.clear();
      _focusNode.unfocus();

      setState(() {
        _sessionLost = true;
        _submitting = false;
        _error = 'Your session has changed. Reopen the ride.';
      });

      return;
    }

    if (_lockDuration > 0) {
      setState(() {
        if (_remainingSeconds == 0) {
          _lockDuration = 0;
          _lockClock.stop();
          _lockClock.reset();
          _attemptsRemaining = null;

          if (!_sessionLost && !_refreshRequired) {
            _error = null;
          }
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;

    final resumed = state == AppLifecycleState.resumed;

    if (!resumed) {
      _requestEpoch++;
      _controller.clear();
      _focusNode.unfocus();
    }

    setState(() {
      _foreground = resumed;

      if (!resumed && _submitting) {
        _refreshRequired = true;
        _submitting = false;
        _error = 'Verification was interrupted. Refresh the ride status.';
      }

      if (!widget.isSessionValid()) {
        _sessionLost = true;
        _submitting = false;
        _error = 'Your session has changed. Reopen the ride.';
      }
    });
  }

  bool _requestCurrent(int epoch) =>
      mounted &&
      epoch == _requestEpoch &&
      _foreground &&
      !_sessionLost &&
      widget.isSessionValid();

  Future<void> _submit() async {
    if (!_canSubmit || !widget.isSessionValid()) {
      return;
    }

    final otp = _controller.text;
    final epoch = ++_requestEpoch;

    _focusNode.unfocus();

    setState(() {
      _submitting = true;
      _error = null;
    });

    _controller.clear();

    try {
      await widget.onVerify(otp);

      // Explicit mounted check required by Flutter analyzer.
      if (!mounted || !_requestCurrent(epoch)) {
        return;
      }

      setState(() {
        _submitting = false;
      });

      _closing = true;
      _timer?.cancel();
      Navigator.of(context).pop(true);
    } on DriverRideOtpException catch (error) {
      if (!mounted || !_requestCurrent(epoch)) {
        return;
      }

      if (_closeResolvedRide()) return;

      setState(() {
        _submitting = false;
        _error = error.message;

        if (error.isIncorrect) {
          _attemptsRemaining = error.attemptsRemaining;
        } else if (error.isLocked) {
          _attemptsRemaining = 0;

          final retry = error.retryAfterSeconds;

          if (retry != null && retry > 0) {
            _lockDuration = retry;

            _lockClock
              ..reset()
              ..start();
          } else {
            _refreshRequired = true;
          }
        } else if (error.isAccessLost) {
          _sessionLost = true;
        } else if (error.statusCode == 400) {
          _attemptsRemaining = null;
        } else {
          _refreshRequired = true;
        }
      });
    } catch (_) {
      if (!mounted || !_requestCurrent(epoch)) {
        return;
      }

      if (_closeResolvedRide()) return;

      setState(() {
        _submitting = false;
        _refreshRequired = true;
        _error = 'Unable to confirm ride start. Refresh the ride status.';
      });
    }
  }

  String get _countdown {
    final seconds = _remainingSeconds;
    final minutes = seconds ~/ 60;
    final remainder = (seconds % 60).toString().padLeft(2, '0');

    return '$minutes:$remainder';
  }

  Widget _buildOtpInput() {
    return Semantics(
      label: 'Four-digit passenger ride OTP',
      child: TextField(
        controller: _controller,
        focusNode: _focusNode,
        enabled: _editable,
        autofocus: false,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done,
        autocorrect: false,
        enableSuggestions: false,
        enableInteractiveSelection: false,
        obscureText: true,
        obscuringCharacter: '●',
        maxLength: 4,
        textAlign: TextAlign.center,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(4),
        ],
        style: const TextStyle(
          color: _heading,
          fontSize: 28,
          fontWeight: FontWeight.w800,
          letterSpacing: 18,
        ),
        decoration: InputDecoration(
          counterText: '',
          hintText: '----',
          hintStyle: const TextStyle(
            color: _secondary,
            fontSize: 25,
            letterSpacing: 18,
          ),
          filled: true,
          fillColor: _background,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 20,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: _border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: _green, width: 2),
          ),
          disabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: _border),
          ),
        ),
        onChanged: (_) {
          setState(() {
            if (!_locked && !_refreshRequired) {
              _error = null;
            }
          });
        },
        onSubmitted: (_) {
          if (_canSubmit) {
            unawaited(_submit());
          }
        },
      ),
    );
  }

  Widget _buildNotice({
    required IconData icon,
    required Color background,
    required Color foreground,
    required String message,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 21, color: foreground),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: foreground,
                fontSize: 13,
                height: 1.45,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final closeOnly = _sessionLost || _refreshRequired;

    return PopScope(
      canPop: !_submitting,
      child: AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        contentPadding: const EdgeInsets.fromLTRB(22, 16, 22, 20),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    tooltip: 'Close',
                    onPressed: _submitting
                        ? null
                        : () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close_rounded, color: _secondary),
                  ),
                ),

                Center(
                  child: Container(
                    width: 72,
                    height: 72,
                    decoration: const BoxDecoration(
                      color: Color(0xFFE6F9ED),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.verified_user_outlined,
                      size: 35,
                      color: _darkGreen,
                    ),
                  ),
                ),

                const SizedBox(height: 18),

                const Text(
                  'Verify ride OTP',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                    color: _heading,
                  ),
                ),

                const SizedBox(height: 9),

                const Text(
                  'Ask your passenger for the four-digit OTP to start the ride.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _secondary,
                    fontSize: 14,
                    height: 1.5,
                  ),
                ),

                const SizedBox(height: 24),

                if (!closeOnly) ...[
                  _buildOtpInput(),
                  const SizedBox(height: 12),
                ],

                if (_error != null) ...[
                  Semantics(
                    liveRegion: true,
                    child: _buildNotice(
                      icon: Icons.error_outline,
                      background: const Color(0xFFFFF1F2),
                      foreground: const Color(0xFFB91C1C),
                      message: _error!,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                if (_attemptsRemaining != null &&
                    _attemptsRemaining! > 0 &&
                    !closeOnly) ...[
                  Text(
                    'Attempts remaining: $_attemptsRemaining',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFFB45309),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                if (_locked && !closeOnly) ...[
                  _buildNotice(
                    icon: Icons.timer_outlined,
                    background: const Color(0xFFFFF7ED),
                    foreground: const Color(0xFFB45309),
                    message: 'Try again in $_countdown.',
                  ),
                  const SizedBox(height: 12),
                ],

                _buildNotice(
                  icon: Icons.shield_outlined,
                  background: _background,
                  foreground: _darkGreen,
                  message: 'Verify the passenger before starting your trip.',
                ),

                const SizedBox(height: 22),

                SizedBox(
                  height: 54,
                  child: FilledButton(
                    onPressed: _submitting
                        ? null
                        : closeOnly
                        ? () => Navigator.of(context).pop(false)
                        : _canSubmit
                        ? () => unawaited(_submit())
                        : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: _green,
                      foregroundColor: const Color(0xFF040403),
                      disabledBackgroundColor: const Color(0xFFE5EEE8),
                      disabledForegroundColor: _secondary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15),
                      ),
                    ),
                    child: _submitting
                        ? const SizedBox(
                            width: 23,
                            height: 23,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: _darkGreen,
                            ),
                          )
                        : Text(
                            closeOnly
                                ? 'Close and refresh'
                                : _locked
                                ? 'Wait $_countdown'
                                : 'Verify & start ride',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),

                if (!closeOnly) ...[
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: _submitting
                        ? null
                        : () => Navigator.of(context).pop(false),
                    style: TextButton.styleFrom(foregroundColor: _secondary),
                    child: const Text('Cancel'),
                  ),
                ],

                const SizedBox(height: 12),

                const Divider(color: _border),

                const SizedBox(height: 8),

                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.lock_outline_rounded,
                      size: 15,
                      color: _darkGreen,
                    ),
                    SizedBox(width: 6),
                    Text(
                      'Protected by Veygo',
                      style: TextStyle(
                        color: _darkGreen,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _requestEpoch++;
    _timer?.cancel();
    _lockClock.stop();

    WidgetsBinding.instance.removeObserver(this);

    _controller.dispose();
    _focusNode.dispose();

    super.dispose();
  }
}
