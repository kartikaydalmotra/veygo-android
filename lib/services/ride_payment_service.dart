import '../core/network/api_client.dart';
import '../core/network/api_config.dart';

class RidePaymentService {
  RidePaymentService({required this.generation, required this.accessToken});

  final ApiClient _api = ApiClient.instance;
  final int generation;
  final String accessToken;

  static const enabled = bool.fromEnvironment(
    'VEYGO_DIRECT_CHECKOUT_READY',
    defaultValue: true,
  );

  static const _base = 'veygo/v1/ride-payments';

  bool get isCurrent => _api.isAuthenticationCurrent(generation);

  void ensureCurrent() {
    if (!isCurrent || accessToken.isEmpty) {
      throw StateError('Authentication session changed.');
    }
  }

  static bool validKey(String value) =>
      RegExp(r'^[a-f0-9]{64}$').hasMatch(value);

  static bool validMethod(String value) => value == 'upi' || value == 'card';

  Map<String, dynamic> _validate(dynamic raw) {
    if (raw is! Map) {
      throw const FormatException('Invalid payment response.');
    }

    final result = Map<String, dynamic>.from(raw);

    if (result['success'] != true || result['test_mode'] != true) {
      throw StateError('Test payment unavailable.');
    }

    return result;
  }

  Future<Map<String, dynamic>> _post(
    String action,
    Map<String, dynamic> data,
  ) async {
    ensureCurrent();

    final response = await _api.post(
      '$_base/$action',
      expectedAccessToken: accessToken,
      data: data,
    );

    ensureCurrent();
    return _validate(response.data);
  }

  Future<Map<String, dynamic>> create({
    required String requestKey,
    required String paymentMethod,
    required Map<String, dynamic> pickup,
    required Map<String, dynamic> drop,
    required String vehicle,
    required int passengers,
    required String rideType,
    String? scheduledAt,
  }) async {
    if (!enabled || !ApiConfig.testPaymentsAllowed) {
      throw StateError('Direct checkout is disabled.');
    }

    if (!validKey(requestKey) || !validMethod(paymentMethod)) {
      throw ArgumentError('Invalid payment request.');
    }

    final result = await _post('create', {
      'request_key': requestKey,
      'payment_method': paymentMethod,
      'pickup': pickup,
      'drop': drop,
      'vehicle': vehicle,
      'passengers': passengers,
      'ride_type': rideType,
      'scheduled_at': scheduledAt,
    });

    final amount = result['amount_paise'];
    final intent = result['intent_id'];
    final order = result['order_id'];
    final key = result['key_id'];

    if (intent is! int ||
        intent <= 0 ||
        amount is! int ||
        amount < 100 ||
        amount > 500000 ||
        result['currency'] != 'INR' ||
        result['payment_method'] != paymentMethod ||
        result['status'] != 'order_created' ||
        order is! String ||
        !RegExp(r'^order_[A-Za-z0-9]+$').hasMatch(order) ||
        key is! String ||
        !key.startsWith('rzp_test_')) {
      throw const FormatException('Invalid test checkout order.');
    }

    return result;
  }

  Future<Map<String, dynamic>> confirm({
    required int intentId,
    required String paymentId,
    required String signature,
  }) async {
    if (intentId <= 0 ||
        !RegExp(r'^pay_[A-Za-z0-9]+$').hasMatch(paymentId) ||
        !validKey(signature)) {
      throw ArgumentError('Invalid payment confirmation.');
    }

    return _post('confirm', {
      'intent_id': intentId,
      'payment_id': paymentId,
      'signature': signature,
    });
  }

  Future<Map<String, dynamic>> recover(int intentId) {
    if (intentId <= 0) {
      throw ArgumentError('Invalid payment intent.');
    }

    return _post('recover', {'intent_id': intentId});
  }

  Future<Map<String, dynamic>> lookup(String requestKey) {
    if (!validKey(requestKey)) {
      throw ArgumentError('Invalid payment request key.');
    }

    return _post('lookup', {'request_key': requestKey});
  }

  Future<Map<String, dynamic>> status(int intentId) async {
    if (intentId <= 0) {
      throw ArgumentError('Invalid payment intent.');
    }

    ensureCurrent();

    final response = await _api.get(
      '$_base/$intentId/status',
      expectedAccessToken: accessToken,
    );

    ensureCurrent();
    return _validate(response.data);
  }
}
