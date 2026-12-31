import 'package:flutter/foundation.dart';

// VEYGO_ENVIRONMENT_CONFIGURATION

enum VeygoEnvironment { development, staging, production }

class ApiConfig {
  ApiConfig._();

  static const String _environmentName = String.fromEnvironment(
    'VEYGO_ENV',
    defaultValue: 'development',
  );

  static const String _configuredSiteUrl = String.fromEnvironment(
    'VEYGO_SITE_URL',
    defaultValue: '',
  );

  static const String _developmentSiteUrl = 'http://10.0.2.2:10006/';

  static const Duration connectTimeout = Duration(seconds: 20);

  static const Duration receiveTimeout = Duration(seconds: 30);

  static const String bookings = 'veygo/v1/bookings';

  static const String driverRides = 'veygo/v1/driver-rides';

  static const String myRides = 'veygo/v1/tracking/my-rides';

  static VeygoEnvironment get environment {
    switch (_environmentName) {
      case 'development':
        return VeygoEnvironment.development;
      case 'staging':
        return VeygoEnvironment.staging;
      case 'production':
        return VeygoEnvironment.production;
      default:
        throw StateError('Unsupported VEYGO_ENV.');
    }
  }

  static bool get isDevelopment => environment == VeygoEnvironment.development;

  static bool get isStaging => environment == VeygoEnvironment.staging;

  static bool get isProduction => environment == VeygoEnvironment.production;

  // VEYGO_PAYMENT_ENVIRONMENT_POLICY
  static const bool _testPaymentsEnabled = bool.fromEnvironment(
    'VEYGO_TEST_PAYMENTS_ENABLED',
    defaultValue: true,
  );

  static bool get testPaymentsAllowed =>
      _testPaymentsEnabled && (isDevelopment || isStaging);

  // Live payment activation is reserved for P10.10.
  static const bool livePaymentsAllowed = false;

  static String get siteUrl => _validatedSiteUri().toString();

  static String get baseUrl =>
      _validatedSiteUri().resolve('wp-json/').toString();

  static void validate() {
    _validatedSiteUri();
  }

  static Uri _validatedSiteUri() {
    final currentEnvironment = environment;

    if (currentEnvironment == VeygoEnvironment.development && !kDebugMode) {
      throw StateError('Development environment requires a debug build.');
    }

    final configured = _configuredSiteUrl.trim();

    if (configured.isEmpty &&
        currentEnvironment != VeygoEnvironment.development) {
      throw StateError('VEYGO_SITE_URL is required for this environment.');
    }

    final raw = configured.isEmpty ? _developmentSiteUrl : configured;

    final uri = Uri.tryParse(raw);

    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw StateError('Invalid VEYGO_SITE_URL.');
    }

    if (uri.path != '' && uri.path != '/') {
      throw StateError('VEYGO_SITE_URL must be the WordPress site origin.');
    }

    final host = uri.host.toLowerCase();

    if (currentEnvironment != VeygoEnvironment.development) {
      if (uri.scheme != 'https') {
        throw StateError('HTTPS is required outside development.');
      }

      final localOrInvalidHost =
          !host.contains('.') ||
          host.endsWith('.') ||
          host.endsWith('.local') ||
          host.endsWith('.localhost') ||
          host.endsWith('.internal') ||
          host.endsWith('.test') ||
          host.endsWith('.invalid') ||
          host.endsWith('.example') ||
          host.contains(':') ||
          RegExp(r'^[0-9.]+$').hasMatch(host);

      if (localOrInvalidHost) {
        throw StateError('A valid remote hostname is required.');
      }
    } else if (uri.scheme == 'http') {
      const allowedLocalHosts = {'localhost', '127.0.0.1', '::1', '10.0.2.2'};

      if (!allowedLocalHosts.contains(host)) {
        throw StateError('Development HTTP is restricted to local hosts.');
      }
    }

    return uri.replace(path: '/');
  }
}
