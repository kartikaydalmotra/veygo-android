import 'package:flutter/material.dart';

class PassengerOtpCard extends StatelessWidget {
  const PassengerOtpCard({
    super.key,
    required this.otp,
    required this.loading,
    required this.authorized,
    this.onRetry,
  });

  final String? otp;
  final bool loading;
  final bool authorized;
  final VoidCallback? onRetry;

  static const Color _green = Color(0xFF02CA51);
  static const Color _darkGreen = Color(0xFF00A943);
  static const Color _heading = Color(0xFF111820);
  static const Color _secondary = Color(0xFF64748B);
  static const Color _surface = Color(0xFFF2FAF5);
  static const Color _border = Color(0xFFE5EEE8);

  static final RegExp _otpPattern = RegExp(r'^[0-9]{4}$');

  bool get _hasValidOtp {
    final value = otp;

    return authorized &&
        !loading &&
        value != null &&
        value.length == 4 &&
        _otpPattern.hasMatch(value);
  }

  @override
  Widget build(BuildContext context) {
    if (!authorized) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x08000000),
            blurRadius: 16,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(),
          const SizedBox(height: 20),
          if (loading)
            _buildLoading()
          else if (_hasValidOtp)
            _buildDigits(otp!)
          else
            _buildUnavailable(),
          const SizedBox(height: 18),
          _buildSafetyNotice(),
          const SizedBox(height: 16),
          const Divider(height: 1, color: _border),
          const SizedBox(height: 14),
          _buildFooter(),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: const Color(0xFFE5F9ED),
            borderRadius: BorderRadius.circular(15),
          ),
          child: const Icon(
            Icons.verified_user_outlined,
            color: _darkGreen,
            size: 25,
          ),
        ),
        const SizedBox(width: 12),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your ride OTP',
                style: TextStyle(
                  color: _heading,
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
              SizedBox(height: 4),
              Text(
                'Secure ride verification',
                style: TextStyle(
                  color: _secondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDigits(String value) {
    return Semantics(
      container: true,
      label: 'Ride verification code: ${value.split('').join(' ')}',
      child: ExcludeSemantics(
        child: Row(
          children: List.generate(4, (index) {
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: index == 3 ? 0 : 8),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 68),
                  padding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 4,
                  ),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _surface,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: const Color(0xFFCDEBD8)),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      value[index],
                      style: const TextStyle(
                        color: _heading,
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildLoading() {
    return Semantics(
      liveRegion: true,
      child: const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(color: _green, strokeWidth: 2.5),
            ),
            SizedBox(width: 12),
            Flexible(
              child: Text(
                'Retrieving your ride OTP...',
                style: TextStyle(color: _secondary, fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnavailable() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border),
      ),
      child: Column(
        children: [
          const Icon(Icons.lock_outline_rounded, color: _secondary, size: 26),
          const SizedBox(height: 10),
          const Text(
            'OTP temporarily unavailable',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _heading,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Your verification code could not be retrieved.',
            textAlign: TextAlign.center,
            style: TextStyle(color: _secondary, fontSize: 13, height: 1.5),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Try again'),
              style: TextButton.styleFrom(
                foregroundColor: _darkGreen,
                minimumSize: const Size(48, 48),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSafetyNotice() {
    return const Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(top: 2),
          child: Icon(Icons.lock_outline_rounded, color: _darkGreen, size: 18),
        ),
        SizedBox(width: 10),
        Expanded(
          child: Text(
            'Share this OTP with your assigned driver only '
            'when you are ready to start your ride.',
            style: TextStyle(
              color: _secondary,
              fontSize: 13,
              height: 1.55,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFooter() {
    return const Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.shield_outlined, size: 15, color: _darkGreen),
        SizedBox(width: 6),
        Flexible(
          child: Text(
            'Protected by Veygo',
            style: TextStyle(
              color: _darkGreen,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}
