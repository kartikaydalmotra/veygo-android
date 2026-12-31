import 'ride_model.dart';

class RideLifecycleModel {
  final int rideId;
  final String displayId;
  final String status;
  final String driverStatus;
  final int assignedDriverId;
  final bool active;
  final bool terminal;
  final bool cancelled;
  final bool completed;
  final String? updatedAt;
  final int serverTime;
  final RideModel? ride;

  const RideLifecycleModel({
    required this.rideId,
    required this.displayId,
    required this.status,
    required this.driverStatus,
    required this.assignedDriverId,
    required this.active,
    required this.terminal,
    required this.cancelled,
    required this.completed,
    required this.updatedAt,
    required this.serverTime,
    required this.ride,
  });

  factory RideLifecycleModel.fromJson(Map<String, dynamic> json) {
    final rideId = _parseInt(json['ride_id']);

    final status = (json['status'] ?? '').toString().trim().toLowerCase();

    if (rideId <= 0 || status.isEmpty) {
      throw const FormatException('Invalid ride lifecycle response.');
    }

    final rawRide = json['ride'];

    final ride = rawRide is Map
        ? RideModel.fromJson(Map<String, dynamic>.from(rawRide))
        : null;

    final active = const {
      'accepted',
      'arriving',
      'in_progress',
    }.contains(status);

    final cancelled = status == 'cancelled';

    final completed = status == 'completed';

    return RideLifecycleModel(
      rideId: rideId,

      displayId: '#VEY${rideId.toString().padLeft(5, '0')}',

      status: status,

      driverStatus: (json['driver_status'] ?? '').toString(),

      assignedDriverId: _parseInt(json['assigned_driver_id']),

      active: active,

      terminal: cancelled || completed,

      cancelled: cancelled,

      completed: completed,

      updatedAt: json['updated_at']?.toString(),

      serverTime: _parseInt(json['server_time']),

      ride: ride,
    );
  }

  static int _parseInt(dynamic value) {
    if (value is int) return value;

    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  bool get isAccepted => status == 'accepted';

  bool get isArriving => status == 'arriving';

  bool get isInProgress => status == 'in_progress';

  bool get isCancelled => cancelled;

  bool get isCompleted => completed;

  bool get isActive => active;

  bool get isTerminal => terminal;

  String get statusLabel {
    switch (status) {
      case 'accepted':
        return 'Ride accepted';

      case 'arriving':
        return 'Heading towards pickup';

      case 'in_progress':
        return 'Ride in progress';

      case 'completed':
        return 'Ride completed';

      case 'cancelled':
        return 'Ride cancelled';

      case 'pending':
        return 'Pending';

      default:
        return status.replaceAll('_', ' ');
    }
  }

  String get statusMessage {
    switch (status) {
      case 'cancelled':
        return 'This ride has been cancelled.';

      case 'completed':
        return 'This ride has been completed successfully.';

      case 'accepted':
        return 'Proceed towards the pickup location.';

      case 'arriving':
        return 'Pick up your passenger.';

      case 'in_progress':
        return 'Your ride is currently in progress.';

      default:
        return 'Ride status: $statusLabel';
    }
  }

  Map<String, dynamic> toJson() {
    return {
      'ride_id': rideId,
      'display_id': displayId,
      'status': status,
      'driver_status': driverStatus,
      'assigned_driver_id': assignedDriverId,
      'active': active,
      'terminal': terminal,
      'cancelled': cancelled,
      'completed': completed,
      'updated_at': updatedAt,
      'server_time': serverTime,
      'ride': ride?.toJson(),
    };
  }
}
