import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/network/api_client.dart';
import '../models/user_model.dart';

import 'driver_tracking_controller.dart';
import 'driver_dispatch_controller.dart';
import 'driver_availability_session_controller.dart';
import 'availability_lifecycle_service.dart';
import 'native_availability_service.dart';
import 'ride_lifecycle_controller.dart';
import 'ride_alert_service.dart';
import 'push_token_controller.dart';
import 'incoming_push_controller.dart';

class AuthService {
  AuthService({ApiClient? apiClient}) : _api = apiClient ?? ApiClient.instance;

  final ApiClient _api;

  // API ENDPOINTS

  static const String _loginEndpoint = 'veygo/v1/mobile/login';

  static const String _registerEndpoint = 'veygo/v1/mobile/register';

  static const String _profileEndpoint = 'veygo/v1/mobile/me';

  static const String _logoutEndpoint = 'veygo/v1/mobile/logout';

  // AUTHENTICATION STATE

  static Future<void>? _logoutOperation;

  static Future<void> _authQueue = Future<void>.value();

  static int _sessionGeneration = 0;

  static bool _changingAccount = false;

  // CONTROLLERS

  static final PushTokenController _pushTokens = PushTokenController.instance;

  static final IncomingPushController _incomingPush =
      IncomingPushController.instance;

  static final DriverDispatchController _dispatch =
      DriverDispatchController.instance;

  static final DriverAvailabilitySessionController _availability =
      DriverAvailabilitySessionController.instance;

  static final AvailabilityLifecycleService _availabilityLifecycle =
      AvailabilityLifecycleService.instance;

  static final NativeAvailabilityService _nativeAvailability =
      NativeAvailabilityService.instance;

  static final RideLifecycleController _rideLifecycle =
      RideLifecycleController.instance;

  static final DriverTrackingController _tracking =
      DriverTrackingController.instance;

  static final RideAlertService _alerts = RideAlertService.instance;

  // ==============================================
  // SERIALIZE AUTHENTICATION OPERATIONS
  // ==============================================

  static Future<T> _serialize<T>(Future<T> Function() operation) {
    final completer = Completer<T>();

    _authQueue = _authQueue.then<void>((_) async {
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
  // LOGIN
  // ==============================================

  Future<UserModel> login({required String email, required String password}) {
    return _serialize<UserModel>(() async {
      final generation = ++_sessionGeneration;

      _changingAccount = true;

      try {
        // Stop all services belonging to
        // the previous authenticated account.

        await _prepareAccountChange();

        final response = await _api.post(
          _loginEndpoint,
          data: {'email': email.trim(), 'password': password},
        );

        final data = _responseMap(response.data);

        final token = (data['token'] ?? data['access_token'] ?? '').toString();

        if (token.isEmpty) {
          throw Exception('The server did not return a login token.');
        }

        final userJson = _asMap(data['user']);

        if (userJson.isEmpty) {
          throw Exception('The server did not return your account details.');
        }

        final user = UserModel.fromJson(userJson);

        if (user.id <= 0) {
          throw Exception('Invalid authenticated account.');
        }

        await _api.saveToken(token);

        _changingAccount = false;

        // Push registration must not block login.

        unawaited(_configurePushSession(user, generation));

        return user;
      } on DioException catch (error) {
        throw Exception(_errorMessage(error));
      } finally {
        _changingAccount = false;
      }
    });
  }

  // ==============================================
  // PASSENGER REGISTRATION
  // ==============================================

  Future<UserModel> register({
    required String name,
    required String email,
    required String phone,
    required String password,
    required String role,
  }) {
    return _serialize<UserModel>(() async {
      final generation = ++_sessionGeneration;

      _changingAccount = true;

      try {
        await _prepareAccountChange();

        final response = await _api.post(
          _registerEndpoint,
          data: {
            'name': name.trim(),
            'email': email.trim(),
            'phone': phone.trim(),
            'password': password,

            // WordPress independently enforces
            // passenger registration permissions.
          },
        );

        final data = _responseMap(response.data);

        final userJson = _asMap(data['user']);

        if (userJson.isEmpty) {
          throw Exception(
            'Registration succeeded but account details were missing.',
          );
        }

        final user = UserModel.fromJson(userJson);

        if (user.id <= 0) {
          throw Exception('Invalid registered account.');
        }

        final token = (data['token'] ?? data['access_token'] ?? '').toString();

        if (token.isNotEmpty) {
          await _api.saveToken(token);
        }

        _changingAccount = false;

        if (token.isNotEmpty) {
          unawaited(_configurePushSession(user, generation));
        }

        return user;
      } on DioException catch (error) {
        throw Exception(_errorMessage(error));
      } finally {
        _changingAccount = false;
      }
    });
  }

  // ==============================================
  // GET CURRENT USER PROFILE
  // ==============================================

  Future<UserModel> getCurrentUser() async {
    final generation = _sessionGeneration;
    final apiGeneration = _api.authenticationGeneration;

    _ensureCurrentSession(generation);
    final token = await _api.getToken();
    _ensureCurrentSession(generation);
    _ensureApiGeneration(apiGeneration);
    if (token == null || token.isEmpty) {
      throw StateError('An authenticated session is required.');
    }

    try {
      final response = await _api.get(
        _profileEndpoint,
        expectedAccessToken: token,
      );
      _ensureApiGeneration(apiGeneration);

      _ensureCurrentSession(generation);

      final data = _responseMap(response.data);

      final userJson = _asMap(data['user']);

      if (userJson.isEmpty) {
        throw Exception('Unable to retrieve your account details.');
      }

      final user = UserModel.fromJson(userJson);

      if (user.id <= 0) {
        throw Exception('Invalid authenticated account.');
      }

      // Prevent driver services from being reused
      // by another account or an unapproved driver.

      if (_availability.initialized &&
          (!_isApprovedDriver(user) || _availability.driverId != user.id)) {
        await _serialize<void>(() async {
          _ensureCurrentSession(generation);

          _ensureApiGeneration(apiGeneration);
          await _stopDriverServices();

          _ensureCurrentSession(generation);
          _ensureApiGeneration(apiGeneration);
        });
      }

      _ensureCurrentSession(generation);

      unawaited(_configurePushSession(user, generation));

      return user;
    } on DioException catch (error) {
      _ensureCurrentSession(generation);
      _ensureApiGeneration(apiGeneration);
      final statusCode = error.response?.statusCode;

      if (statusCode == 401 && _isCurrentSession(generation)) {
        await _invalidateAuthentication(generation, apiGeneration);
      }

      throw Exception(_errorMessage(error));
    }
  }

  // ==============================================
  // RESTORE EXISTING AUTHENTICATED SESSION
  // ==============================================

  Future<UserModel?> restoreSession() async {
    if (_logoutOperation != null || _changingAccount) {
      return null;
    }

    final loggedIn = await isLoggedIn();

    if (!loggedIn) {
      return null;
    }

    // The stored token alone is not enough.
    // Verify the account with WordPress.

    return getCurrentUser();
  }

  // ==============================================
  // APPROVED DRIVER VALIDATION
  // ==============================================

  bool _isApprovedDriver(UserModel user) {
    final role = user.role.trim().toLowerCase();

    final isDriver = role == 'driver' || role == 'veygo_driver';

    return user.id > 0 && isDriver && user.driverApproved;
  }

  // ==============================================
  // SESSION GENERATION PROTECTION
  // ==============================================

  bool _isCurrentSession(int generation) {
    return generation == _sessionGeneration &&
        !_changingAccount &&
        _logoutOperation == null;
  }

  void _ensureApiGeneration(int generation) {
    if (!_api.isAuthenticationCurrent(generation)) {
      throw StateError('The authentication session has changed.');
    }
  }

  void _ensureCurrentSession(int generation) {
    if (!_isCurrentSession(generation)) {
      throw Exception('The authentication session has changed.');
    }
  }

  // ==============================================
  // CONFIGURE PUSH NOTIFICATION SESSION
  // ==============================================

  Future<void> _configurePushSession(UserModel user, int generation) {
    return _serialize<void>(() async {
      if (!_isCurrentSession(generation)) {
        return;
      }

      try {
        if (!_isApprovedDriver(user)) {
          _incomingPush.shutdown();

          if (_pushTokens.isActive) {
            await _pushTokens.endSession();
          }

          return;
        }

        if (_pushTokens.isActive && _pushTokens.driverId != user.id) {
          _incomingPush.shutdown();

          await _pushTokens.endSession();
        }

        if (!_isCurrentSession(generation)) {
          return;
        }

        await _pushTokens.startSession(driverId: user.id);
      } catch (_) {
        debugPrint('VEYGO: Push session initialization incomplete.');
      }
    });
  }

  // ==============================================
  // PREPARE ACCOUNT CHANGE
  // ==============================================

  Future<void> _prepareAccountChange() async {
    final apiGeneration = _api.authenticationGeneration;
    final token = await _api.getToken();
    _ensureApiGeneration(apiGeneration);
    // The old token must remain available
    // until its services have been stopped.

    try {
      await _stopDriverServices();

      await _revokeAuthenticationToken(token, apiGeneration);
    } finally {
      _ensureApiGeneration(apiGeneration);
      await _api.clearToken();
    }
  }

  // ==============================================
  // STOP ALL DRIVER SERVICES
  // ==============================================

  Future<void> _stopDriverServices() async {
    // STEP 1:
    // Stop incoming notifications and ride alerts.

    _incomingPush.shutdown();

    _alerts.stopAlert();

    // STEP 2:
    // Stop new dispatch requests and monitoring.

    _dispatch.suspend();

    _rideLifecycle.suspend();

    // Stop GPS early:
    // Stop active ride GPS tracking.

    try {
      await _tracking.stopTracking(message: 'Driver signed out.');
    } catch (_) {
      debugPrint('VEYGO AUTH: GPS tracking cleanup incomplete.');
    }

    // STEP 3:
    // Prevent foreground/background lifecycle
    // transitions from renewing availability.

    try {
      await _availabilityLifecycle.detach();
    } catch (_) {
      debugPrint('VEYGO AUTH: Availability lifecycle cleanup incomplete.');
    }

    // STEP 4:
    // Stop ride lifecycle monitoring.

    try {
      await _rideLifecycle.shutdown();
    } catch (_) {
      debugPrint('VEYGO AUTH: Ride lifecycle cleanup incomplete.');
    }

    // STEP 5:
    // Stop dispatch and revoke secure availability.

    try {
      await _dispatch.shutdown();
    } catch (_) {
      debugPrint('VEYGO AUTH: Dispatch cleanup incomplete.');
    }

    // STEP 6:
    // Explicit secure availability cleanup.
    //
    // This also handles cases where availability
    // initialized before dispatch was initialized.

    {
      try {
        await _availability.shutdown();
      } catch (_) {
        debugPrint('VEYGO AUTH: Secure availability cleanup incomplete.');
      }
    }

    // STEP 7:
    // Defensive native Android service shutdown.

    if (_nativeAvailability.isAndroid) {
      try {
        await _nativeAvailability.stop();
      } catch (_) {
        debugPrint('VEYGO AUTH: Native availability cleanup incomplete.');
      }
    }

    // STEP 8:
    // Unregister Firebase push tokens while the
    // previous WordPress token is still available.

    try {
      await _pushTokens.endSession();
    } catch (_) {
      debugPrint('VEYGO AUTH: Push token cleanup incomplete.');
    }

    // STEP 10:
    // Reset ride alert state.

    _alerts.reset();
  }

  // ==============================================
  // REVOKE WORDPRESS AUTHENTICATION TOKEN
  // ==============================================

  Future<void> _revokeAuthenticationToken(
    String? token,
    int apiGeneration,
  ) async {
    try {
      _ensureApiGeneration(apiGeneration);

      if (token == null || token.isEmpty) {
        return;
      }

      await _api.post(_logoutEndpoint, expectedAccessToken: token);
    } catch (_) {
      // Local logout must still complete if
      // the server cannot be reached.
      //
      // Server-side availability expiry provides
      // additional protection against stale sessions.

      debugPrint('VEYGO AUTH: Server token revocation incomplete.');
    }
  }

  // ==============================================
  // INVALID OR EXPIRED AUTHENTICATION
  // ==============================================

  Future<void> _invalidateAuthentication(
    int expectedGeneration,
    int expectedApiGeneration,
  ) {
    return _serialize<void>(() async {
      if (!_isCurrentSession(expectedGeneration) ||
          !_api.isAuthenticationCurrent(expectedApiGeneration)) {
        return;
      }

      _sessionGeneration++;

      _changingAccount = true;

      try {
        await _stopDriverServices();
      } finally {
        try {
          if (_api.isAuthenticationCurrent(expectedApiGeneration)) {
            await _api.clearToken();
          }
        } finally {
          _changingAccount = false;
        }
      }
    });
  }

  // ==============================================
  // LOGOUT
  // ==============================================

  Future<void> logout() {
    final existing = _logoutOperation;

    if (existing != null) {
      return existing;
    }

    // Immediately invalidate pending profile
    // and push notification operations.

    _sessionGeneration++;

    _incomingPush.shutdown();

    _alerts.stopAlert();

    _dispatch.suspend();

    final operation = _serialize<void>(() async {
      _sessionGeneration++;

      _changingAccount = true;

      try {
        await _performLogout();
      } finally {
        _changingAccount = false;
      }
    });

    _logoutOperation = operation;

    return operation.whenComplete(() {
      if (identical(_logoutOperation, operation)) {
        _logoutOperation = null;
      }
    });
  }

  // ==============================================
  // COMPLETE LOGOUT CLEANUP
  // ==============================================

  Future<void> _performLogout() async {
    final apiGeneration = _api.authenticationGeneration;
    final token = await _api.getToken();
    _ensureApiGeneration(apiGeneration);
    try {
      await _stopDriverServices();

      await _revokeAuthenticationToken(token, apiGeneration);
    } finally {
      // Clear only the authentication being logged out.
      if (_api.isAuthenticationCurrent(apiGeneration)) {
        await _api.clearToken();
      }
    }
  }

  // ==============================================
  // CHECK LOCAL LOGIN SESSION
  // ==============================================

  Future<bool> isLoggedIn() async {
    if (_logoutOperation != null || _changingAccount) {
      return false;
    }

    final generation = _sessionGeneration;
    final apiGeneration = _api.authenticationGeneration;

    final token = await _api.getToken();

    return _isCurrentSession(generation) &&
        _api.isAuthenticationCurrent(apiGeneration) &&
        token != null &&
        token.isNotEmpty;
  }

  // ==============================================
  // RESPONSE HELPERS
  // ==============================================

  Map<String, dynamic> _responseMap(dynamic value) {
    final body = _asMap(value);

    if (body['data'] is Map) {
      return _asMap(body['data']);
    }

    return body;
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) {
      return value;
    }

    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }

    return {};
  }

  // ==============================================
  // API ERROR HANDLING
  // ==============================================

  String _errorMessage(DioException error) {
    final data = error.response?.data;

    if (data is Map) {
      final message = data['message'];

      if (message != null && message.toString().isNotEmpty) {
        return message.toString();
      }

      final errorMessage = data['error'];

      if (errorMessage != null) {
        return errorMessage.toString();
      }
    }

    if (error.response?.statusCode == 401) {
      return 'Your session has expired. Please sign in again.';
    }

    if (error.response?.statusCode == 403) {
      return 'You do not have permission to perform this action.';
    }

    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout) {
      return 'Connection timed out. Please try again.';
    }

    if (error.type == DioExceptionType.connectionError) {
      return 'Unable to connect to Veygo server. Check your connection.';
    }

    return error.message ?? 'Something went wrong. Please try again.';
  }
}
