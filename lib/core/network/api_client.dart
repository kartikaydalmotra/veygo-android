import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_config.dart';

class ApiClient {
  ApiClient._();

  static final ApiClient instance = ApiClient._();

  static const String _tokenKey = 'veygo_access_token';

  static const String _generationKey = 'veygo_auth_generation';

  static const String _expectedTokenKey = 'veygo_expected_token';

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  // ==============================================
  // AUTHENTICATION STATE
  // ==============================================

  String? _accessToken;

  bool _credentialsLoaded = false;

  bool _credentialsChanging = false;

  int _authenticationGeneration = 0;

  Future<void> _credentialQueue = Future<void>.value();

  Future<void>? _loadingOperation;

  CancelToken _sessionCancelToken = CancelToken();

  // ==============================================
  // PUBLIC GETTERS
  // ==============================================

  int get authenticationGeneration => _authenticationGeneration;

  bool get credentialsChanging => _credentialsChanging;

  // ==============================================
  // DIO CONFIGURATION
  // ==============================================

  late final Dio dio =
      Dio(
          BaseOptions(
            baseUrl: ApiConfig.baseUrl,

            connectTimeout: ApiConfig.connectTimeout,

            receiveTimeout: ApiConfig.receiveTimeout,

            followRedirects: false,

            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
          ),
        )
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: _handleRequest,
            onResponse: _handleResponse,
          ),
        );

  // ==============================================
  // SERIALIZED CREDENTIAL OPERATIONS
  // ==============================================

  Future<T> _serializeCredentials<T>(Future<T> Function() operation) {
    final completer = Completer<T>();

    _credentialQueue = _credentialQueue.then<void>((_) async {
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
  // LOAD STORED AUTHENTICATION
  // ==============================================

  Future<void> _ensureCredentialsLoaded() {
    if (_credentialsLoaded) {
      return Future<void>.value();
    }

    final existing = _loadingOperation;

    if (existing != null) {
      return existing;
    }

    final operation = _serializeCredentials<void>(() async {
      if (_credentialsLoaded) {
        return;
      }

      final token = await _storage.read(key: _tokenKey);

      _accessToken = token == null || token.isEmpty ? null : token;

      _credentialsLoaded = true;
    });

    _loadingOperation = operation;

    return operation.whenComplete(() {
      if (identical(_loadingOperation, operation)) {
        _loadingOperation = null;
      }
    });
  }

  // ==============================================
  // AUTHENTICATION GENERATION
  // ==============================================

  bool isAuthenticationCurrent(int generation) {
    return !_credentialsChanging && generation == _authenticationGeneration;
  }

  void _invalidatePendingRequests() {
    _authenticationGeneration++;

    final previousCancelToken = _sessionCancelToken;

    _sessionCancelToken = CancelToken();

    if (!previousCancelToken.isCancelled) {
      previousCancelToken.cancel('Authentication session changed.');
    }
  }

  // ==============================================
  // REQUEST CANCELLATION ERROR
  // ==============================================

  DioException _sessionChangedError(RequestOptions options) {
    return DioException(
      requestOptions: options,

      type: DioExceptionType.cancel,

      error: 'Authentication session changed.',

      message: 'The request belongs to an inactive authentication session.',
    );
  }

  // ==============================================
  // REQUEST INTERCEPTOR
  // ==============================================

  Future<void> _handleRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final requestedGeneration = options.extra[_generationKey];

    final generation = requestedGeneration is int
        ? requestedGeneration
        : _authenticationGeneration;

    try {
      if (!isAuthenticationCurrent(generation)) {
        handler.reject(_sessionChangedError(options));

        return;
      }

      await _ensureCredentialsLoaded();

      if (!isAuthenticationCurrent(generation)) {
        handler.reject(_sessionChangedError(options));

        return;
      }

      final token = _accessToken;

      // Verify explicitly pinned credentials.

      final expectedToken = options.extra.remove(_expectedTokenKey);

      if (expectedToken != null && expectedToken != token) {
        handler.reject(_sessionChangedError(options));

        return;
      }

      // Prevent inherited or outdated
      // authorization headers.

      options.headers.removeWhere(
        (key, _) => key.toLowerCase() == 'authorization',
      );

      // Never attach authentication credentials
      // to an unrelated external server.

      final baseUri = Uri.parse(ApiConfig.baseUrl);

      final requestUri = options.uri;

      final sameOrigin =
          requestUri.scheme == baseUri.scheme &&
          requestUri.host == baseUri.host &&
          requestUri.port == baseUri.port;

      if (!sameOrigin) {
        handler.reject(
          DioException(
            requestOptions: options,

            type: DioExceptionType.cancel,

            message: 'Request destination is not authorized.',
          ),
        );

        return;
      }

      if (token != null && token.isNotEmpty) {
        options.headers['Authorization'] = 'Bearer $token';
      }

      options.extra[_generationKey] = generation;

      options.cancelToken ??= _sessionCancelToken;

      if (!isAuthenticationCurrent(generation)) {
        handler.reject(_sessionChangedError(options));

        return;
      }

      handler.next(options);
    } catch (error, stackTrace) {
      handler.reject(
        DioException(
          requestOptions: options,

          type: DioExceptionType.unknown,

          error: error,

          stackTrace: stackTrace,

          message: 'Unable to prepare authenticated request.',
        ),
      );
    }
  }

  // ==============================================
  // RESPONSE INTERCEPTOR
  // ==============================================

  void _handleResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    final generation = response.requestOptions.extra[_generationKey];

    if (generation is! int || !isAuthenticationCurrent(generation)) {
      handler.reject(_sessionChangedError(response.requestOptions));

      return;
    }

    handler.next(response);
  }

  // ==============================================
  // REQUEST OPTIONS
  // ==============================================

  Options _requestOptions({String? expectedAccessToken}) {
    return Options(
      extra: {
        _generationKey: _authenticationGeneration,

        _expectedTokenKey: ?expectedAccessToken,
      },
    );
  }

  // ==============================================
  // GET REQUEST
  // ==============================================

  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    String? expectedAccessToken,
  }) {
    return dio.get<dynamic>(
      path,

      queryParameters: queryParameters,

      options: _requestOptions(expectedAccessToken: expectedAccessToken),

      cancelToken: _sessionCancelToken,
    );
  }

  // ==============================================
  // POST REQUEST
  // ==============================================

  Future<Response<dynamic>> post(
    String path, {
    dynamic data,
    String? expectedAccessToken,
  }) {
    return dio.post<dynamic>(
      path,

      data: data,

      options: _requestOptions(expectedAccessToken: expectedAccessToken),

      cancelToken: _sessionCancelToken,
    );
  }

  // ==============================================
  // SAVE AUTHENTICATION TOKEN
  // ==============================================

  Future<void> saveToken(String token) {
    if (token.trim().isEmpty) {
      throw ArgumentError('Authentication token cannot be empty.');
    }

    _credentialsChanging = true;

    _invalidatePendingRequests();

    final generation = _authenticationGeneration;

    _accessToken = null;

    return _serializeCredentials<void>(() async {
      try {
        await _storage.write(key: _tokenKey, value: token);

        if (generation == _authenticationGeneration) {
          _accessToken = token;

          _credentialsLoaded = true;
        }
      } catch (_) {
        _accessToken = null;

        _credentialsLoaded = true;

        rethrow;
      } finally {
        if (generation == _authenticationGeneration) {
          _credentialsChanging = false;
        }
      }
    });
  }

  // ==============================================
  // GET AUTHENTICATION TOKEN
  // ==============================================

  Future<String?> getToken() async {
    final generation = _authenticationGeneration;

    if (_credentialsChanging) {
      return null;
    }

    await _ensureCredentialsLoaded();

    if (!isAuthenticationCurrent(generation)) {
      return null;
    }

    return _accessToken;
  }

  // ==============================================
  // CLEAR AUTHENTICATION TOKEN
  // ==============================================

  Future<void> clearToken() {
    _credentialsChanging = true;

    _invalidatePendingRequests();

    final generation = _authenticationGeneration;

    // Immediately remove credentials from memory.

    _accessToken = null;

    _credentialsLoaded = true;

    return _serializeCredentials<void>(() async {
      try {
        await _storage.delete(key: _tokenKey);
      } finally {
        if (generation == _authenticationGeneration) {
          _credentialsChanging = false;
        }
      }
    });
  }
}
