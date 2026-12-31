import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../models/ride_model.dart';

class RidePaymentBreakdown extends StatelessWidget {
  final RideModel ride;

  const RidePaymentBreakdown({super.key, required this.ride});

  String get _status => ride.status.trim().toLowerCase();

  String get _paymentStatus => ride.paymentStatus.trim().toLowerCase();

  bool _validFare(double? value) {
    return value != null && value.isFinite && value >= 0;
  }

  String _money(double? value) {
    if (!_validFare(value)) {
      return 'Unavailable';
    }

    return '\u20B9${value!.toStringAsFixed(2)}';
  }

  String _paise(int value) {
    if (value < 0) {
      return 'Unavailable';
    }

    final rupees = value ~/ 100;
    final remainder = (value % 100).toString().padLeft(2, '0');

    return '\u20B9$rupees.$remainder';
  }

  double? get _displayFare {
    if (_validFare(ride.finalFare)) {
      return ride.finalFare;
    }

    if (_status == 'completed') {
      return null;
    }

    if (_validFare(ride.estimatedFare) && ride.estimatedFare > 0) {
      return ride.estimatedFare;
    }

    return null;
  }

  String get _fareLabel {
    if (_validFare(ride.finalFare)) {
      return 'Final fare';
    }

    if (_displayFare != null) {
      return 'Estimated fare';
    }

    return 'Fare';
  }

  String get _methodLabel {
    switch (ride.paymentMethod) {
      case 'cash':
        return 'Cash';
      case 'wallet':
        return 'Wallet';
      default:
        return 'Unavailable';
    }
  }

  String get _statusLabel {
    if (ride.isWalletPayment) {
      return ride.paymentLabel;
    }

    if (ride.paymentMethod == 'cash') {
      switch (_paymentStatus) {
        case 'paid':
          return 'Recorded as paid';
        case 'unpaid':
          return 'Recorded as unpaid';
        default:
          return 'Collection not confirmed';
      }
    }

    return 'Unavailable';
  }

  String get _notice {
    if (ride.isWalletPayment) {
      switch (_paymentStatus) {
        case 'paid':
          return 'Payment recorded by wallet.';
        case 'reserved':
          return 'Wallet funds are reserved. '
              'Do not pay cash for this ride.';
        case 'released':
          return 'The wallet reservation has been released.';
        default:
          return 'Wallet payment status requires verification.';
      }
    }

    if (ride.paymentMethod == 'cash') {
      return 'Cash collection is separate from wallet '
          'payment. Check the recorded payment status.';
    }

    return 'Payment information is currently unavailable.';
  }

  Color get _noticeColor {
    if (ride.isWalletPayment &&
        (_paymentStatus == 'paid' ||
            _paymentStatus == 'reserved' ||
            _paymentStatus == 'released')) {
      return const Color(0xFF00863A);
    }

    return AppTheme.secondaryText;
  }

  Widget _detail(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppTheme.secondaryText,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: valueColor ?? AppTheme.heading,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _divider() {
    return const Divider(height: 1, color: AppTheme.border);
  }

  @override
  Widget build(BuildContext context) {
    final wallet = ride.isWalletPayment;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: const Color(0xFFE8F8EE),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.receipt_long_outlined,
                  color: AppTheme.greenDark,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Payment details',
                      style: TextStyle(
                        color: AppTheme.heading,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Trip payment breakdown',
                      style: TextStyle(
                        color: AppTheme.secondaryText,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFF2FAF5),
              borderRadius: BorderRadius.circular(15),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _fareLabel,
                  style: const TextStyle(
                    color: AppTheme.secondaryText,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _money(_displayFare),
                  style: const TextStyle(
                    color: AppTheme.greenDark,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 8),

          _detail('Payment method', _methodLabel),

          _divider(),

          _detail('Payment status', _statusLabel, valueColor: _noticeColor),

          if (wallet && _paymentStatus == 'reserved') ...[
            _divider(),
            _detail(
              'Wallet amount reserved',
              ride.reservedFarePaise > 0
                  ? _paise(ride.reservedFarePaise)
                  : 'Unavailable',
            ),
          ],

          if (wallet && _paymentStatus == 'paid') ...[
            _divider(),
            _detail(
              'Wallet amount charged',
              ride.paidFarePaise > 0
                  ? _paise(ride.paidFarePaise)
                  : 'Unavailable',
            ),
          ],

          const SizedBox(height: 12),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: _noticeColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded, color: _noticeColor, size: 19),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    _notice,
                    style: TextStyle(
                      color: _noticeColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
