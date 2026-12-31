import 'package:flutter/material.dart';

class WalletTransactionHeader extends StatelessWidget {
  final String amount;
  final String title;
  final String description;
  final IconData icon;
  final bool dark;

  const WalletTransactionHeader({
    super.key,
    required this.amount,
    required this.title,
    required this.description,
    required this.icon,
    this.dark = true,
  });

  @override
  Widget build(BuildContext context) {
    final primary = dark ? Colors.white : const Color(0xFF111820);

    final secondary = dark ? const Color(0xFFB7C5BD) : const Color(0xFF64748B);

    final accent = dark ? const Color(0xFF02CA51) : const Color(0xFF008A37);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF040403) : Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: dark ? const Color(0xFF26382D) : const Color(0xFFE5EEE8),
        ),
      ),
      child: Column(
        children: [
          Text.rich(
            TextSpan(
              style: TextStyle(
                color: dark ? Colors.white : const Color(0xFF040403),
                fontSize: 27,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.8,
              ),
              children: const [
                TextSpan(text: 'VEY'),
                TextSpan(
                  text: 'GO',
                  style: TextStyle(color: Color(0xFF02CA51)),
                ),
              ],
            ),
            semanticsLabel: 'VEYGO',
          ),
          const SizedBox(height: 22),
          Container(
            width: 66,
            height: 66,
            decoration: BoxDecoration(
              color: dark ? const Color(0xFF193523) : const Color(0xFFE8F8EE),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Icon(icon, color: accent, size: 32),
          ),
          const SizedBox(height: 18),
          Text(
            amount,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: primary,
              fontSize: 36,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.8,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: secondary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            description,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: accent,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
