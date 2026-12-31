import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../models/ride_model.dart';
import '../../../services/campus_location_service.dart';

class RideHistoryCard extends StatelessWidget {
  final RideModel ride;
  final VoidCallback onViewDetails;
  final Widget? livePreview;
  final VoidCallback? onTrackDriver;

  const RideHistoryCard({
    super.key,
    required this.ride,
    required this.onViewDetails,
    this.livePreview,
    this.onTrackDriver,
  });

  String get _status => ride.status.trim().toLowerCase();

  String get _statusLabel {
    switch (_status) {
      case 'completed':
        return 'Completed';
      case 'cancelled':
        return 'Cancelled';
      case 'declined':
        return 'Declined';
      case 'accepted':
        return 'Accepted';
      case 'arriving':
        return 'Driver arriving';
      case 'in_progress':
      case 'ongoing':
      case 'started':
        return 'In progress';
      case 'confirmed':
        return 'Confirmed';
      case 'pending':
        return 'Pending';
      default:
        return _status.isEmpty ? 'Unknown' : _status.replaceAll('_', ' ');
    }
  }

  Color get _statusColor {
    switch (_status) {
      case 'completed':
        return const Color(0xFF00863A);
      case 'cancelled':
      case 'declined':
        return const Color(0xFFB91C1C);
      case 'accepted':
      case 'arriving':
      case 'in_progress':
      case 'ongoing':
      case 'started':
      case 'confirmed':
        return const Color(0xFF1D4ED8);
      case 'pending':
        return const Color(0xFF92400E);
      default:
        return AppTheme.secondaryText;
    }
  }

  IconData get _statusIcon {
    switch (_status) {
      case 'completed':
        return Icons.check_circle_outline_rounded;
      case 'cancelled':
      case 'declined':
        return Icons.cancel_outlined;
      case 'in_progress':
      case 'ongoing':
      case 'started':
        return Icons.route_rounded;
      default:
        return Icons.schedule_rounded;
    }
  }

  String? get _vehicleAsset {
    switch (ride.vehicle.trim().toLowerCase()) {
      case 'bike':
        return 'assets/images/passenger_bike.png';
      case 'auto':
        return 'assets/images/passenger_auto.png';
      case 'car':
        return 'assets/images/passenger_car.png';
      default:
        return null;
    }
  }

  String get _vehicleLabel {
    final vehicle = ride.vehicle.trim();
    if (vehicle.isEmpty) {
      return 'Vehicle unavailable';
    }
    return vehicle[0].toUpperCase() + vehicle.substring(1).toLowerCase();
  }

  bool _validAmount(double? value) {
    return value != null && value.isFinite && value >= 0;
  }

  double? get _fare {
    if (_validAmount(ride.finalFare)) {
      return ride.finalFare;
    }

    if (_status == 'completed') {
      return null;
    }

    if (_validAmount(ride.estimatedFare) && ride.estimatedFare > 0) {
      return ride.estimatedFare;
    }

    return null;
  }

  String get _fareLabel {
    if (_validAmount(ride.finalFare)) {
      return 'Final fare';
    }

    if (_fare != null) {
      return 'Estimated fare';
    }

    return 'Fare';
  }

  String get _fareText {
    final amount = _fare;
    return amount == null
        ? 'Unavailable'
        : '\u20B9${amount.toStringAsFixed(2)}';
  }

  Widget _statusBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: _statusColor.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_statusIcon, size: 14, color: _statusColor),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              _statusLabel,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: _statusColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _vehicleImage() {
    final asset = _vehicleAsset;

    return Container(
      width: 66,
      height: 62,
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: const Color(0xFFF2FAF5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: asset == null
          ? const Icon(Icons.directions_car_outlined, color: AppTheme.greenDark)
          : Image.asset(
              asset,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
              errorBuilder: (_, error, stackTrace) {
                return const Icon(
                  Icons.directions_car_outlined,
                  color: AppTheme.greenDark,
                );
              },
            ),
    );
  }

  Widget _header() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _vehicleImage(),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _vehicleLabel,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.heading,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                ride.displayId,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.secondaryText,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              _statusBadge(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _location({
    required String label,
    required String location,
    required IconData icon,
    required Color color,
  }) {
    final cleaned = CampusLocationService.cleanLabel(location);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Icon(icon, size: 19, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppTheme.secondaryText,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                cleaned.trim().isEmpty ? 'Location unavailable' : cleaned,
                style: const TextStyle(
                  fontSize: 14,
                  color: AppTheme.heading,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _route() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF7FAF8),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          _location(
            label: 'Pickup',
            location: ride.pickup,
            icon: Icons.radio_button_checked,
            color: AppTheme.greenDark,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 9),
              child: Container(height: 18, width: 1.5, color: AppTheme.border),
            ),
          ),
          _location(
            label: 'Destination',
            location: ride.drop,
            icon: Icons.location_on_rounded,
            color: AppTheme.heading,
          ),
        ],
      ),
    );
  }

  Widget _metadata(IconData icon, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: AppTheme.secondaryText),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              color: AppTheme.secondaryText,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  Widget _paymentSummary() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF2FAF5),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _fareLabel,
            style: const TextStyle(fontSize: 12, color: AppTheme.secondaryText),
          ),
          const SizedBox(height: 4),
          Text(
            _fareText,
            style: const TextStyle(
              fontSize: 22,
              color: AppTheme.greenDark,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 9),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                ride.isWalletPayment
                    ? Icons.account_balance_wallet_outlined
                    : Icons.payments_outlined,
                size: 17,
                color: AppTheme.greenDark,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  ride.paymentLabel,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.heading,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final distance = ride.distanceKm;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _header(),
          const SizedBox(height: 16),

          if (livePreview != null) ...[
            livePreview!,
            const SizedBox(height: 14),
          ],

          _route(),
          const SizedBox(height: 14),

          if (ride.bookingTime.trim().isNotEmpty) ...[
            _metadata(
              Icons.calendar_today_outlined,
              'Booked: ${ride.bookingTime}',
            ),
            const SizedBox(height: 8),
          ],

          if (ride.scheduledTime?.trim().isNotEmpty == true) ...[
            _metadata(
              Icons.schedule_rounded,
              'Scheduled: ${ride.scheduledTime}',
            ),
            const SizedBox(height: 8),
          ],

          if (distance != null && distance.isFinite && distance >= 0) ...[
            _metadata(
              Icons.route_outlined,
              '${distance.toStringAsFixed(2)} km',
            ),
            const SizedBox(height: 8),
          ],

          _metadata(
            Icons.people_outline_rounded,
            '${ride.passengers} '
            '${ride.passengers == 1 ? 'passenger' : 'passengers'}',
          ),

          if (ride.driverName?.trim().isNotEmpty == true) ...[
            const SizedBox(height: 8),
            _metadata(
              Icons.person_outline_rounded,
              'Driver: ${ride.driverName}',
            ),
          ],

          const SizedBox(height: 14),
          _paymentSummary(),
          const SizedBox(height: 14),

          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: onViewDetails,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.greenDark,
                side: const BorderSide(color: AppTheme.border),
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              child: const Text(
                'View ride details',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),

          if (onTrackDriver != null) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onTrackDriver,
                icon: const Icon(Icons.location_searching_rounded),
                label: const Text('Track driver'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
