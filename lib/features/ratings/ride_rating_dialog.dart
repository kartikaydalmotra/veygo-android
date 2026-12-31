import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';
import '../../services/rating_service.dart';

Future<bool?> showRideRatingDialog(
  BuildContext context, {
  required int rideId,
  required bool ratingDriver,
}) async {
  final api = ApiClient.instance;
  final generation = api.authenticationGeneration;
  final token = await api.getToken();

  if (!context.mounted ||
      token == null ||
      token.isEmpty ||
      !api.isAuthenticationCurrent(generation)) {
    return false;
  }

  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => RideRatingDialog(
      rideId: rideId,
      ratingDriver: ratingDriver,
      token: token,
      generation: generation,
    ),
  );
}

class RideRatingDialog extends StatefulWidget {
  final int rideId;
  final bool ratingDriver;
  final String token;
  final int generation;

  const RideRatingDialog({
    super.key,
    required this.rideId,
    required this.ratingDriver,
    required this.token,
    required this.generation,
  });

  @override
  State<RideRatingDialog> createState() => _RideRatingDialogState();
}

class _RideRatingDialogState extends State<RideRatingDialog> {
  final RatingService _service = RatingService();
  final ApiClient _api = ApiClient.instance;
  final TextEditingController _feedback = TextEditingController();

  int _stars = 0;
  bool _loading = true;
  bool _submitting = false;
  bool _alreadyRated = false;
  bool _canRate = false;
  String? _error;

  bool get _sessionValid => _api.isAuthenticationCurrent(widget.generation);

  static const _green = Color(0xFF02CA51);

  static const _labels = [
    'Select your rating',
    'Very poor',
    'Poor',
    'Average',
    'Good',
    'Excellent',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_sessionValid) {
      if (mounted) Navigator.pop(context, false);
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _canRate = false;
    });

    try {
      final result = await _service.getRideRating(
        widget.rideId,
        expectedAccessToken: widget.token,
      );

      if (!mounted) return;

      if (!_sessionValid) {
        Navigator.pop(context, false);
        return;
      }

      final existing = result['my_rating'];

      setState(() {
        _alreadyRated = result['already_rated'] == true;
        _canRate = result['can_rate'] == true;

        if (existing is Map) {
          final stars = existing['stars'];

          if (stars is int && stars >= 1 && stars <= 5) {
            _stars = stars;
          }

          _feedback.text = existing['feedback']?.toString() ?? '';
        }

        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = 'Unable to load rating. Please retry.';
      });
    }
  }

  Future<void> _submit() async {
    if (_stars == 0 ||
        _loading ||
        _submitting ||
        _alreadyRated ||
        !_canRate ||
        !_sessionValid) {
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      await _service.submitRating(
        rideId: widget.rideId,
        stars: _stars,
        feedback: _feedback.text,
        expectedAccessToken: widget.token,
      );

      if (!mounted) return;

      Navigator.pop(context, _sessionValid);
    } catch (_) {
      if (!mounted) return;

      if (!_sessionValid) {
        Navigator.pop(context, false);
        return;
      }

      setState(() {
        _submitting = false;
        _error = 'Unable to confirm rating. Please retry.';
      });
    }
  }

  @override
  void dispose() {
    _feedback.dispose();
    super.dispose();
  }

  Widget _buildRatingStars(bool editable) {
    return Row(
      children: List.generate(5, (index) {
        final value = index + 1;
        final selected = value <= _stars;

        return Expanded(
          child: Semantics(
            selected: selected,
            child: IconButton(
              padding: EdgeInsets.zero,
              tooltip: value == 1 ? '1 star' : '$value stars',
              onPressed: editable ? () => setState(() => _stars = value) : null,
              icon: FittedBox(
                fit: BoxFit.scaleDown,
                child: Icon(
                  selected ? Icons.star_rounded : Icons.star_border_rounded,
                  color: selected
                      ? const Color(0xFFFFB800)
                      : const Color(0xFFCBD5E1),
                  size: 40,
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildHeader() {
    final completed = _alreadyRated;

    return Column(
      children: [
        Container(
          width: 78,
          height: 78,
          decoration: BoxDecoration(
            color: completed
                ? const Color(0xFFE0F7E9)
                : const Color(0xFFFFF5D9),
            shape: BoxShape.circle,
          ),
          child: Icon(
            completed ? Icons.check_circle_rounded : Icons.star_rounded,
            size: 44,
            color: completed
                ? const Color(0xFF00A943)
                : const Color(0xFFFFB800),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          completed
              ? 'Your rating'
              : widget.ratingDriver
              ? 'How was your ride?'
              : 'Rate your passenger',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xFF111820),
            fontSize: 23,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          completed
              ? 'Thank you for sharing your experience.'
              : 'Your feedback helps us improve every ride.',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xFF64748B),
            fontSize: 13,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildNotice(String message, {bool error = false}) {
    final color = error ? const Color(0xFFB91C1C) : const Color(0xFF64748B);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: error ? const Color(0xFFFEF2F2) : const Color(0xFFF2FAF5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            error ? Icons.error_outline_rounded : Icons.info_outline_rounded,
            color: color,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: color, fontSize: 12, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editable =
        !_loading &&
        !_submitting &&
        !_alreadyRated &&
        _canRate &&
        _sessionValid;

    final showRating =
        !_loading && _sessionValid && (_alreadyRated || _canRate);

    return PopScope(
      canPop: !_submitting,
      child: AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        titlePadding: const EdgeInsets.fromLTRB(22, 28, 22, 0),
        contentPadding: const EdgeInsets.fromLTRB(22, 22, 22, 8),
        actionsPadding: const EdgeInsets.fromLTRB(22, 8, 22, 14),
        title: _buildHeader(),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!_sessionValid)
                  _buildNotice('Your sign-in session has changed.', error: true)
                else if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(28),
                    child: Center(
                      child: CircularProgressIndicator(
                        color: _green,
                        strokeWidth: 3,
                      ),
                    ),
                  )
                else if (showRating) ...[
                  _buildRatingStars(editable),

                  const SizedBox(height: 12),

                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF2FAF5),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _stars == 0 ? 'Tap a star to rate' : _labels[_stars],
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF008B38),
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),

                  const SizedBox(height: 22),

                  Text(
                    _alreadyRated ? 'Your feedback' : 'Share your feedback',
                    style: const TextStyle(
                      color: Color(0xFF111820),
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),

                  const SizedBox(height: 10),

                  if (_alreadyRated)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE5EEE8)),
                      ),
                      child: Text(
                        _feedback.text.trim().isEmpty
                            ? 'No written feedback provided.'
                            : _feedback.text,
                        style: const TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 14,
                          height: 1.5,
                        ),
                      ),
                    )
                  else
                    TextField(
                      controller: _feedback,
                      enabled: editable,
                      maxLength: 500,
                      minLines: 3,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      style: const TextStyle(
                        color: Color(0xFF111820),
                        fontSize: 14,
                      ),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: const Color(0xFFF8FAFC),
                        hintText: 'Tell us about your experience (optional)',
                        hintStyle: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 13,
                        ),
                        contentPadding: const EdgeInsets.all(14),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: Color(0xFFE5EEE8),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: Color(0xFFE5EEE8),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: _green,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                ] else if (_error == null)
                  _buildNotice('Rating is not available for this ride.'),

                if (_error != null && _sessionValid) ...[
                  const SizedBox(height: 12),
                  _buildNotice(_error!, error: true),
                  const SizedBox(height: 6),
                  TextButton.icon(
                    onPressed: _loading || _submitting ? null : _load,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Refresh rating status'),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: _green,
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFE5EEE8),
                disabledForegroundColor: const Color(0xFF94A3B8),
                minimumSize: const Size(0, 54),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
              ),
              onPressed: !_sessionValid || _alreadyRated
                  ? () => Navigator.pop(context, false)
                  : editable && _stars > 0
                  ? _submit
                  : null,
              child: _submitting
                  ? const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        SizedBox(width: 10),
                        Text('Submitting...'),
                      ],
                    )
                  : Text(
                      !_sessionValid || _alreadyRated
                          ? 'Done'
                          : 'Submit rating',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
          ),
          if (!_alreadyRated && _sessionValid)
            Center(
              child: TextButton(
                onPressed: _submitting
                    ? null
                    : () => Navigator.pop(context, false),
                child: const Text(
                  'Maybe later',
                  style: TextStyle(
                    color: Color(0xFF64748B),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
