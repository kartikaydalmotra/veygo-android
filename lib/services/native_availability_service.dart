import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class NativeAvailabilityException implements Exception {
  final String code;
  final String message;

  const NativeAvailabilityException({
    required this.code,
    required this.message,
  });

  @override
  String toString() => message;
}

class NativeAvailabilityService {
  NativeAvailabilityService._();

  static final NativeAvailabilityService instance =
      NativeAvailabilityService._();

  static const MethodChannel _channel = MethodChannel(
    'com.veygo.ride/driver_availability',
  );

  static const Duration _methodTimeout = Duration(seconds: 5);

  static const Duration _startupTimeout = Duration(seconds: 5);

  static const Duration _pollInterval = Duration(milliseconds: 250);

  Future<void> _operationQueue = Future<void>.value();

  // ==============================================
  // PLATFORM SUPPORT
  // ==============================================

  bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<bool> isSupported() async {
    if (!isAndroid) return false;

    return await _invoke<bool>('isAvailabilityServiceSupported') ?? false;
  }

  // ==============================================
  // NATIVE METHOD INVOCATION
  // ==============================================

  Future<T?> _invoke<T>(
    String method, [
    Map<String, dynamic>? arguments,
  ]) async {
    try {
      return await _channel
          .invokeMethod<T>(method, arguments)
          .timeout(_methodTimeout);
    } on PlatformException catch (error) {
      throw NativeAvailabilityException(
        code: error.code,
        message: error.message ?? 'Native availability operation failed.',
      );
    } on MissingPluginException {
      throw const NativeAvailabilityException(
        code: 'NATIVE_PLUGIN_MISSING',
        message: 'Native availability service is not installed.',
      );
    } on TimeoutException {
      throw const NativeAvailabilityException(
        code: 'NATIVE_TIMEOUT',
        message: 'Native availability service did not respond.',
      );
    }
  }

  // ==============================================
  // SERIALIZE START AND STOP OPERATIONS
  // ==============================================

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final completer = Completer<T>();

    _operationQueue = _operationQueue.then<void>((_) async {
      try {
        final result = await operation();
        completer.complete(result);
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });

    return completer.future;
  }

  // ==============================================
  // VALIDATE SESSION PARAMETERS
  // ==============================================

  void _validate({
    required String baseUrl,
    required String accessToken,
    required String sessionId,
  }) {
    final uri = Uri.tryParse(baseUrl);

    final validUrl =
        uri != null &&
        uri.hasAuthority &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        (uri.scheme == 'https' ||
            (kDebugMode &&
                uri.scheme == 'http' &&
                const [
                  '10.0.2.2',
                  'localhost',
                  '127.0.0.1',
                ].contains(uri.host)));

    if (!validUrl) {
      throw const NativeAvailabilityException(
        code: 'INVALID_BASE_URL',
        message: 'Invalid availability API URL.',
      );
    }

    if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(accessToken)) {
      throw const NativeAvailabilityException(
        code: 'INVALID_ACCESS_TOKEN',
        message: 'Invalid authentication token.',
      );
    }

    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(sessionId)) {
      throw const NativeAvailabilityException(
        code: 'INVALID_SESSION_ID',
        message: 'Invalid availability session.',
      );
    }
  }

  // ==============================================
  // CHECK SERVICE STATUS
  // ==============================================

  Future<bool> hasConfirmedHeartbeat(String sessionId) async {
    if (!isAndroid) return false;
    return await _invoke<bool>('hasConfirmedHeartbeat', {
          'session_id': sessionId,
        }) ??
        false;
  }

  Future<bool> isRunning() async {
    if (!isAndroid) return false;

    return await _invoke<bool>('isAvailabilityServiceRunning') ?? false;
  }

  // ==============================================
  // WAIT FOR NATIVE SERVICE STATE
  // ==============================================

  Future<bool> _waitForState({
    required bool running,
    required Duration timeout,
  }) async {
    final stopwatch = Stopwatch()..start();

    while (stopwatch.elapsed < timeout) {
      if (await isRunning() == running) {
        return true;
      }

      await Future<void>.delayed(_pollInterval);
    }

    return await isRunning() == running;
  }

  // ==============================================
  // START FOREGROUND AVAILABILITY SERVICE
  // ==============================================

  Future<void> start({
    required String baseUrl,
    required String accessToken,
    required String sessionId,
  }) {
    return _serialize<void>(() async {
      if (!isAndroid) {
        throw const NativeAvailabilityException(
          code: 'UNSUPPORTED_PLATFORM',
          message: 'Native availability is supported only on Android.',
        );
      }

      _validate(
        baseUrl: baseUrl,
        accessToken: accessToken,
        sessionId: sessionId,
      );

      if (!await isSupported()) {
        throw const NativeAvailabilityException(
          code: 'UNSUPPORTED_ANDROID_VERSION',
          message: 'This Android version does not support driver availability.',
        );
      }

      // Stop any previous service before starting
      // a new authenticated availability session.

      await _stopInternal();

      final normalizedUrl = baseUrl.replaceFirst(RegExp(r'/+$'), '');

      try {
        final response = await _invoke<Map<dynamic, dynamic>>(
          'startAvailabilityService',
          {
            'base_url': normalizedUrl,
            'access_token': accessToken,
            'session_id': sessionId,
          },
        );

        if (response?['success'] != true ||
            response?['start_requested'] != true) {
          throw const NativeAvailabilityException(
            code: 'SERVICE_START_REJECTED',
            message: 'Unable to request availability service startup.',
          );
        }

        final started = await _waitForState(
          running: true,
          timeout: _startupTimeout,
        );

        if (started) {
          final watch = Stopwatch()..start();
          while (watch.elapsed < const Duration(seconds: 15)) {
            if (await hasConfirmedHeartbeat(sessionId)) return;
            if (!await isRunning()) break;
            await Future<void>.delayed(_pollInterval);
          }
        }

        {
          throw const NativeAvailabilityException(
            code: 'SERVICE_START_TIMEOUT',
            message: 'Driver availability service failed to start.',
          );
        }
      } catch (_) {
        // Clean up a partially started service.

        try {
          await _stopInternal();
        } catch (_) {
          // Preserve the original startup error.
        }

        rethrow;
      }
    });
  }

  // ==============================================
  // STOP FOREGROUND AVAILABILITY SERVICE
  // ==============================================

  Future<void> _stopInternal() async {
    if (!isAndroid) return;

    final response = await _invoke<Map<dynamic, dynamic>>(
      'stopAvailabilityService',
    );

    if (response?['success'] != true) {
      throw const NativeAvailabilityException(
        code: 'SERVICE_STOP_REJECTED',
        message: 'Unable to stop driver availability service.',
      );
    }

    final stopped = await _waitForState(
      running: false,
      timeout: _startupTimeout,
    );

    if (!stopped) {
      throw const NativeAvailabilityException(
        code: 'SERVICE_STOP_TIMEOUT',
        message: 'Driver availability service did not stop.',
      );
    }
  }

  Future<void> stop() {
    return _serialize<void>(_stopInternal);
  }

  // ==============================================
  // RESTART FOREGROUND AVAILABILITY SERVICE
  // ==============================================

  Future<void> restart({
    required String baseUrl,
    required String accessToken,
    required String sessionId,
  }) {
    return start(
      baseUrl: baseUrl,
      accessToken: accessToken,
      sessionId: sessionId,
    );
  }
}
