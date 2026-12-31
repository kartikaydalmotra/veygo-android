import 'dart:math';

import '../core/network/api_client.dart';

class SupportService {
  final _api = ApiClient.instance;

  static const _endpoint = 'veygo/v1/support/tickets';

  static String createRequestKey() {
    final random = Random.secure();

    return List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Future<Map<String, dynamic>> createTicket({
    required String category,
    required String subject,
    required String message,
    required String requestKey,
    required String expectedAccessToken,
  }) async {
    final response = await _api.post(
      _endpoint,
      expectedAccessToken: expectedAccessToken,
      data: {
        'category': category,
        'subject': subject,
        'message': message,
        'request_key': requestKey,
      },
    );

    final data = response.data;

    if (data is! Map ||
        data['success'] != true ||
        data['ticket_id'] is! int ||
        data['ticket_id'] <= 0 ||
        data['replayed'] is! bool ||
        ![
          'open',
          'in_progress',
          'resolved',
          'closed',
        ].contains(data['status'])) {
      throw const FormatException('Invalid support response.');
    }

    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> abandonRequest({
    required String requestKey,
    required String expectedAccessToken,
  }) async {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(requestKey)) {
      throw const FormatException('Invalid request key.');
    }

    final response = await _api.post(
      'veygo/v1/support/abandon',
      expectedAccessToken: expectedAccessToken,
      data: {'request_key': requestKey},
    );

    final data = response.data;

    if (data is! Map ||
        data['success'] != true ||
        data['safe_to_reset'] != true ||
        data['abandoned'] is! bool) {
      throw const FormatException('Invalid reset response.');
    }

    if (data['abandoned'] == false &&
        (data['ticket_id'] is! int ||
            data['ticket_id'] <= 0 ||
            ![
              'open',
              'in_progress',
              'resolved',
              'closed',
            ].contains(data['status']))) {
      throw const FormatException('Invalid recovered ticket.');
    }

    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> getTickets({
    required String expectedAccessToken,
    int? beforeId,
  }) async {
    final response = await _api.get(
      _endpoint,
      expectedAccessToken: expectedAccessToken,
      queryParameters: {'before_id': ?beforeId},
    );

    final data = response.data;

    if (data is! Map ||
        data['success'] != true ||
        data['items'] is! List ||
        data['has_more'] is! bool) {
      throw const FormatException('Invalid ticket history.');
    }

    final cursor = data['next_before_id'];

    if (data['has_more'] == true &&
        (cursor is! int ||
            cursor <= 0 ||
            (beforeId != null && cursor >= beforeId))) {
      throw const FormatException('Invalid ticket cursor.');
    }

    return Map<String, dynamic>.from(data);
  }
}
