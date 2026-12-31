import 'package:dio/dio.dart';

import '../core/network/api_client.dart';

class DriverApplicationService {
  DriverApplicationService({ApiClient? apiClient})
    : _api = apiClient ?? ApiClient.instance;

  final ApiClient _api;

  static const String _endpoint = 'veygo/v1/driver-interest';

  Future<void> submitApplication({
    required String fullName,
    required String email,
    required String phone,
    required String campusId,
    required String vehicle,
    required String ownership,
    required String licence,
    required String route,
    required String message,
    required bool consent,
  }) async {
    try {
      final response = await _api.post(
        _endpoint,
        data: {
          'full_name': fullName.trim(),
          'email': email.trim(),
          'phone': phone.trim(),
          'campus_id': campusId.trim(),
          'vehicle': vehicle,
          'ownership': ownership,
          'licence': licence,
          'route': route.trim(),
          'message': message.trim(),
          'consent': consent,
        },
      );

      final data = response.data;

      if (data is Map && data['success'] == false) {
        throw Exception(
          data['message']?.toString() ?? 'Unable to submit your application.',
        );
      }
    } on DioException catch (error) {
      final data = error.response?.data;

      if (data is Map) {
        throw Exception(
          data['message']?.toString() ??
              data['error']?.toString() ??
              'Unable to submit your application.',
        );
      }

      throw Exception(error.message ?? 'Unable to connect to the server.');
    }
  }
}
