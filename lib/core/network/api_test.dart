import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';

import 'api_config.dart';

class ApiTest {
  static Future<void> testConnection() async {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
      ),
    );

    if (kDebugMode) debugPrint('VEYGO: Testing WordPress connection...');

    try {
      final response = await dio.get(ApiConfig.baseUrl);

      if (kDebugMode) debugPrint('VEYGO: CONNECTION SUCCESSFUL');
      if (kDebugMode) debugPrint('VEYGO: HTTP STATUS = ${response.statusCode}');
      if (kDebugMode) debugPrint('VEYGO: WEBSITE = ${response.data['name']}');
      if (kDebugMode) {
        debugPrint('VEYGO: NAMESPACES = ${response.data['namespaces']}');
      }
    } on DioException catch (e) {
      if (kDebugMode) debugPrint('VEYGO: CONNECTION FAILED');
      if (kDebugMode) debugPrint('VEYGO: ERROR = ${e.message}');
      if (kDebugMode) {
        debugPrint('VEYGO: HTTP STATUS = ${e.response?.statusCode}');
      }
    } catch (e) {
      if (kDebugMode) debugPrint('VEYGO: UNEXPECTED ERROR = $e');
    }
  }
}
