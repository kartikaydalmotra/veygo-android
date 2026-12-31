import 'rating_history_screen.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';
import '../../services/rating_service.dart';

class ProfileRatingCard extends StatefulWidget {
  const ProfileRatingCard({super.key});

  @override
  State<ProfileRatingCard> createState() => _ProfileRatingCardState();
}

class _ProfileRatingCardState extends State<ProfileRatingCard>
    with WidgetsBindingObserver {
  final _api = ApiClient.instance;
  final _service = RatingService();

  late final int _generation;
  Timer? _timer;

  bool _loading = true;
  bool _busy = false;
  bool _foreground = true;
  bool _failed = false;

  double? _average;
  int? _count;

  bool get _current => _api.isAuthenticationCurrent(_generation);

  @override
  void initState() {
    super.initState();

    _generation = _api.authenticationGeneration;

    WidgetsBinding.instance.addObserver(this);

    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_current && mounted) {
        setState(() {
          _average = null;
          _count = null;
          _loading = false;
        });

        _timer?.cancel();
      }
    });

    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;

    if (_foreground) {
      _load();
    }
  }

  Future<void> _load() async {
    if (!mounted || !_current || !_foreground || _busy) {
      return;
    }

    _busy = true;

    setState(() {
      _loading = true;
      _failed = false;
    });

    try {
      final result = await _service.getMyRating();

      if (!mounted || !_current || !_foreground) {
        return;
      }

      final rating = result['rating'];

      if (rating is! Map) {
        throw const FormatException('Invalid rating');
      }

      final count = rating['review_count'];
      final average = rating['average_rating'];

      if (count is! int ||
          count < 0 ||
          (count == 0 && average != null) ||
          (count > 0 &&
              (average is! num ||
                  !average.isFinite ||
                  average < 1 ||
                  average > 5))) {
        throw const FormatException('Invalid rating');
      }

      setState(() {
        _count = count;
        _average = (average as num?)?.toDouble();
      });
    } catch (_) {
      if (mounted && _current) {
        setState(() {
          _failed = true;
          _average = null;
          _count = null;
        });
      }
    } finally {
      _busy = false;

      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();

    final title = _loading
        ? 'Loading rating...'
        : _failed || _count == null
        ? 'Rating unavailable'
        : _count == 0
        ? 'Not rated yet'
        : '${_average!.toStringAsFixed(2)} / 5';

    final subtitle = _loading
        ? 'Checking your rating'
        : _count == null
        ? 'Tap refresh to retry'
        : '$_count ${_count == 1 ? 'rating' : 'ratings'} received';

    return Card(
      color: const Color(0xFFF2FAF5),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        onTap: () {
          if (!_current) return;

          Navigator.of(context)
              .push(
                MaterialPageRoute<void>(
                  builder: (_) => const RatingHistoryScreen(),
                ),
              )
              .then((_) {
                if (mounted && _current) _load();
              });
        },
        leading: const Icon(
          Icons.star_rounded,
          color: Color(0xFFFFB800),
          size: 32,
        ),
        title: Text(
          title,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        subtitle: Text(subtitle),
        trailing: _loading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFF02CA51),
                ),
              )
            : IconButton(
                tooltip: 'Refresh rating',
                onPressed: _load,
                icon: const Icon(Icons.refresh, color: Color(0xFF00A943)),
              ),
      ),
    );
  }
}
