import 'package:dio/dio.dart';

import '../core/network/api_client.dart';
import '../models/tracking_model.dart';

class TrackingService {
  TrackingService({ApiClient? apiClient})
    : _api = apiClient ?? ApiClient.instance;

  final ApiClient _api;

  Future<TrackingModel> getRideLocation(int rideId) async {
    try {
      final response = await _api.get('veygo/v1/tracking/$rideId');

      dynamic body = response.data;

      if (body is Map && body['data'] != null) {
        body = body['data'];
      }

      if (body is! Map) {
        throw Exception('Invalid tracking response.');
      }

      final json = Map<String, dynamic>.from(body);

      final tracking = TrackingModel.fromJson(json, fallbackRideId: rideId);
      final distance = json['eta_distance_km'];
      final minutes = json['eta_minutes'];
      final target = json['eta_target'];

      if (tracking.hasCoordinates &&
          distance is num &&
          distance.isFinite &&
          distance >= 0 &&
          minutes is int &&
          minutes > 0 &&
          (target == 'pickup' || target == 'destination')) {
        tracking.etaDistanceKm = distance.toDouble();
        tracking.etaMinutes = minutes;
        tracking.etaTarget = target.toString();
      }

      return tracking;
    } on DioException catch (error) {
      final data = error.response?.data;

      if (data is Map && data['message'] != null) {
        throw Exception(data['message'].toString());
      }

      throw Exception(error.message ?? 'Unable to retrieve ride location.');
    }
  }
}
