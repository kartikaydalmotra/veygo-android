import 'package:flutter/material.dart';

class RideCompletionSummary extends StatelessWidget {
  final String rideReference;
  final bool isDriver;
  final double? finalFare;
  final double? distanceKm;
  final String paymentLabel;
  final double? driverEarnings;
  final double? commission;

  const RideCompletionSummary({
    super.key,
    required this.rideReference,
    required this.isDriver,
    required this.paymentLabel,
    this.finalFare,
    this.distanceKm,
    this.driverEarnings,
    this.commission,
  });

  static const _green = Color(0xFF02CA51);
  static const _greenDark = Color(0xFF00A943);
  static const _heading = Color(0xFF111820);
  static const _secondary = Color(0xFF64748B);
  static const _background = Color(0xFFF2FAF5);
  static const _border = Color(0xFFE5EEE8);

  bool _valid(double? value) => value != null && value.isFinite && value >= 0;

  String _money(double? value) {
    if (!_valid(value)) return 'Unavailable';
    return '\u20B9${value!.toStringAsFixed(2)}';
  }

  Widget _detail(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: _secondary, fontSize: 13),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                color: _heading,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _successIcon() {
    return Container(
      width: 108,
      height: 108,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Color(0xFFE0F7E9),
        shape: BoxShape.circle,
      ),
      child: Container(
        width: 84,
        height: 84,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: Color(0xFFC1F1D3),
          shape: BoxShape.circle,
        ),
        child: Container(
          width: 62,
          height: 62,
          decoration: const BoxDecoration(
            color: _green,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.check_rounded, color: Colors.white, size: 38),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showEarnings = isDriver && _valid(driverEarnings);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 26),
          decoration: BoxDecoration(
            color: _background,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            children: [
              _successIcon(),
              const SizedBox(height: 18),
              Text(
                isDriver ? 'Ride completed!' : "You've arrived!",
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: _heading,
                  fontSize: 27,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.7,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                isDriver
                    ? 'Your trip has been successfully completed.'
                    : 'Thank you for riding with Veygo.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: _secondary,
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: _border),
                ),
                child: Text(
                  rideReference,
                  style: const TextStyle(
                    color: _secondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          showEarnings
                              ? 'Your ride earnings'
                              : 'Total ride fare',
                          style: const TextStyle(
                            color: _secondary,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _money(showEarnings ? driverEarnings : finalFare),
                          style: TextStyle(
                            color: showEarnings ? _greenDark : _heading,
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: _background,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.account_balance_wallet_outlined,
                      color: _greenDark,
                      size: 24,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(color: _border),
              if (showEarnings) _detail('Total fare', _money(finalFare)),
              if (isDriver && _valid(commission))
                _detail('Veygo commission', _money(commission)),
              _detail(
                'Payment method',
                paymentLabel.trim().isEmpty ? 'Unavailable' : paymentLabel,
              ),
              if (_valid(distanceKm))
                _detail(
                  'Ride distance',
                  '${distanceKm!.toStringAsFixed(2)} km',
                ),
            ],
          ),
        ),
      ],
    );
  }
}
