import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class RideAlertService {
  // SINGLETON SERVICE

  RideAlertService._();

  static final RideAlertService instance = RideAlertService._();

  // ALERT CONFIGURATION

  static const Duration alertInterval = Duration(seconds: 3);

  static const Duration maximumAlertDuration = Duration(seconds: 30);

  Timer? _repeatTimer;
  Timer? _expiryTimer;

  String? _activeOfferKey;

  bool _isPlaying = false;
  bool _pulseInProgress = false;

  bool _soundEnabled = true;
  bool _vibrationEnabled = true;

  int _generation = 0;

  // PUBLIC GETTERS

  bool get isPlaying => _isPlaying;

  bool get soundEnabled => _soundEnabled;

  bool get vibrationEnabled => _vibrationEnabled;

  String? get activeOfferKey => _activeOfferKey;

  // ENABLE OR DISABLE SOUND

  void setSoundEnabled(bool enabled) {
    _soundEnabled = enabled;
  }

  // ENABLE OR DISABLE VIBRATION

  void setVibrationEnabled(bool enabled) {
    _vibrationEnabled = enabled;
  }

  // START INCOMING RIDE ALERT

  void startAlert({required String offerKey, int remainingSeconds = 30}) {
    if (offerKey.trim().isEmpty || remainingSeconds <= 0) {
      stopAlert();

      return;
    }

    // Prevent the same ride from
    // restarting its alert repeatedly.

    if (_isPlaying && _activeOfferKey == offerKey) {
      return;
    }

    // Stop any previous ride alert.

    stopAlert();

    final generation = ++_generation;

    _activeOfferKey = offerKey;

    _isPlaying = true;

    final safeDuration = remainingSeconds
        .clamp(1, maximumAlertDuration.inSeconds)
        .toInt();

    debugPrint('VEYGO ALERT: Started for $offerKey');

    // Play immediately.

    unawaited(_playAlertPulse(generation));

    // Repeat every three seconds.

    _repeatTimer = Timer.periodic(alertInterval, (_) {
      if (!_isCurrent(generation)) {
        return;
      }

      unawaited(_playAlertPulse(generation));
    });

    // Automatically stop when the
    // ride offer countdown expires.

    _expiryTimer = Timer(Duration(seconds: safeDuration), () {
      if (_isCurrent(generation)) {
        stopAlert();
      }
    });
  }

  // VERIFY CURRENT ALERT SESSION

  bool _isCurrent(int generation) {
    return _isPlaying && generation == _generation;
  }

  // PLAY SOUND AND HAPTIC FEEDBACK

  Future<void> _playAlertPulse(int generation) async {
    if (!_isCurrent(generation) || _pulseInProgress) {
      return;
    }

    _pulseInProgress = true;

    try {
      // PLAY SYSTEM ALERT SOUND

      if (_soundEnabled && _isCurrent(generation)) {
        try {
          await SystemSound.play(SystemSoundType.alert);
        } catch (error) {
          debugPrint('VEYGO ALERT SOUND ERROR: $error');
        }
      }

      // FIRST HAPTIC PULSE

      if (_vibrationEnabled && _isCurrent(generation)) {
        try {
          await HapticFeedback.vibrate();
        } catch (error) {
          debugPrint('VEYGO ALERT VIBRATION ERROR: $error');
        }
      }

      // SHORT GAP BETWEEN PULSES

      await Future<void>.delayed(const Duration(milliseconds: 250));

      // SECOND HAPTIC PULSE

      if (_vibrationEnabled && _isCurrent(generation)) {
        try {
          await HapticFeedback.heavyImpact();
        } catch (error) {
          debugPrint('VEYGO ALERT HAPTIC ERROR: $error');
        }
      }
    } finally {
      _pulseInProgress = false;
    }
  }

  // STOP INCOMING RIDE ALERT

  void stopAlert() {
    final wasPlaying = _isPlaying;

    ++_generation;

    _isPlaying = false;

    _activeOfferKey = null;

    _repeatTimer?.cancel();

    _expiryTimer?.cancel();

    _repeatTimer = null;

    _expiryTimer = null;

    if (wasPlaying) {
      debugPrint('VEYGO ALERT: Stopped.');
    }
  }

  // PLAY RIDE ACCEPTANCE FEEDBACK

  Future<void> playAcceptedFeedback() async {
    stopAlert();

    if (!_vibrationEnabled) {
      return;
    }

    try {
      await HapticFeedback.mediumImpact();
    } catch (error) {
      debugPrint('VEYGO ACCEPT FEEDBACK ERROR: $error');
    }
  }

  // PLAY RIDE COMPLETION FEEDBACK

  Future<void> playCompletedFeedback() async {
    stopAlert();

    if (!_vibrationEnabled) {
      return;
    }

    try {
      await HapticFeedback.heavyImpact();
    } catch (error) {
      debugPrint('VEYGO COMPLETE FEEDBACK ERROR: $error');
    }
  }

  // RESET SERVICE DURING LOGOUT

  void reset() {
    stopAlert();

    _soundEnabled = true;

    _vibrationEnabled = true;
  }
}
