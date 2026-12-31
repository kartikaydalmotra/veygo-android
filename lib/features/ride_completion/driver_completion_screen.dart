import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/design/veygo_responsive.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../models/ride_model.dart';
import '../ratings/ride_rating_dialog.dart';
import 'widgets/ride_completion_summary.dart';

class DriverCompletionScreen extends StatefulWidget {
  final RideModel ride;

  const DriverCompletionScreen({super.key, required this.ride});

  @override
  State<DriverCompletionScreen> createState() => _DriverCompletionScreenState();
}

class _DriverCompletionScreenState extends State<DriverCompletionScreen>
    with WidgetsBindingObserver {
  final _api = ApiClient.instance;

  late final int _generation;

  Timer? _sessionTimer;

  bool _foreground = true;
  bool _loading = true;
  bool _ratingOpen = false;
  bool _ratingSubmitted = false;

  int _request = 0;

  double? _gross;
  double? _net;
  double? _commission;

  String? _reviewStatus;
  String? _error;

  bool get _authorized => _api.isAuthenticationCurrent(_generation);

  bool get _current => mounted && _foreground && _authorized;

  @override
  void initState() {
    super.initState();

    _generation = _api.authenticationGeneration;

    WidgetsBinding.instance.addObserver(this);

    _sessionTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted && !_authorized) {
        _sessionTimer?.cancel();
        _request++;

        setState(() {
          _clearAmounts();
          _loading = false;
        });
      }
    });

    unawaited(_loadEarnings());
  }

  void _clearAmounts() {
    _gross = null;
    _net = null;
    _commission = null;
    _reviewStatus = null;
    _error = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _request++;

    if (!_foreground) {
      if (mounted) {
        setState(() {
          _clearAmounts();
          _loading = false;
        });
      }
    } else if (_authorized) {
      unawaited(_loadEarnings());
    }
  }

  double? _amount(dynamic value) {
    int? paise;

    if (value is int) {
      paise = value;
    } else if (value is String && RegExp(r'^[0-9]+$').hasMatch(value)) {
      paise = int.tryParse(value);
    }

    if (paise == null || paise < 0 || paise > 500000) {
      return null;
    }

    return paise / 100.0;
  }

  Future<void> _loadEarnings() async {
    if (!_current) return;

    final request = ++_request;

    setState(() {
      _loading = true;
      _clearAmounts();
    });

    try {
      final token = await _api.getToken();

      if (!_current || request != _request) return;

      if (token == null || token.isEmpty) {
        throw StateError('Authentication required');
      }

      final response = await _api.get(
        'veygo/v1/driver/earnings',
        expectedAccessToken: token,
      );

      if (!_current || request != _request) return;

      final data = response.data;

      if (data is! Map ||
          data['success'] != true ||
          data['currency'] != 'INR' ||
          data['test_mode'] != true ||
          data['earnings'] is! List) {
        throw const FormatException('Invalid earnings response');
      }

      Map? match;

      for (final row in data['earnings'] as List) {
        if (row is! Map) continue;

        if (row['booking_id'].toString() == widget.ride.id.toString()) {
          if (match != null) {
            throw const FormatException('Duplicate earnings record');
          }

          match = row;
        }
      }

      if (match == null) {
        setState(() {
          _loading = false;
          _error = 'Earnings record not available yet.';
        });
        return;
      }

      final gross = _amount(match['gross_paise']);
      final net = _amount(match['net_paise']);
      final commission = _amount(match['commission_paise']);

      if (gross == null || net == null || commission == null) {
        throw const FormatException('Invalid ride earnings');
      }

      setState(() {
        _gross = gross;
        _net = net;
        _commission = commission;
        _reviewStatus = match?['review_status']?.toString();
        _loading = false;
      });
    } catch (_) {
      if (!_current || request != _request) return;

      setState(() {
        _clearAmounts();
        _loading = false;
        _error = 'Unable to load ride earnings.';
      });
    }
  }

  Future<void> _ratePassenger() async {
    if (!_current || _ratingOpen || _ratingSubmitted) {
      return;
    }

    setState(() => _ratingOpen = true);

    try {
      final submitted = await showRideRatingDialog(
        context,
        rideId: widget.ride.id,
        ratingDriver: false,
      );

      if (!mounted || !_foreground || !_authorized) {
        return;
      }

      if (submitted == true) {
        setState(() => _ratingSubmitted = true);

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Thank you for your rating!'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      if (mounted && _foreground && _authorized) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Rating unavailable. Please retry.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _ratingOpen = false);
      }
    }
  }

  Widget _earningsNotice() {
    final String message;

    if (_loading) {
      message = 'Loading ride earnings...';
    } else if (_error != null) {
      message = _error!;
    } else if (_reviewStatus == 'recorded') {
      message =
          'Development mode. Provisional earnings subject '
          'to reconciliation.';
    } else {
      message =
          'Development mode. Earnings require review '
          'and reconciliation.';
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          if (_loading)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppTheme.greenDark,
              ),
            )
          else
            const Icon(Icons.info_outline, color: AppTheme.greenDark),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.secondaryText,
                height: 1.4,
              ),
            ),
          ),
          if (!_loading && _error != null)
            IconButton(
              tooltip: 'Retry earnings',
              onPressed: _loadEarnings,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
    );
  }

  Widget _ratingPanel() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(
            _ratingSubmitted ? Icons.check_circle_rounded : Icons.star_rounded,
            size: 44,
            color: _ratingSubmitted
                ? AppTheme.greenDark
                : const Color(0xFFFFB800),
          ),
          const SizedBox(height: 12),
          Text(
            _ratingSubmitted
                ? 'Thank you for your feedback!'
                : 'Rate your passenger',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: AppTheme.heading,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _ratingSubmitted
                ? 'Your rating has been submitted.'
                : 'Share your experience with this trip.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.secondaryText, fontSize: 13),
          ),
          if (!_ratingSubmitted) ...[
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _ratingOpen ? null : _ratePassenger,
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.green,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text(
                _ratingOpen ? 'Opening rating...' : 'Rate / view rating',
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_authorized) {
      return Scaffold(
        appBar: AppBar(title: const Text('Session ended')),
        body: const Center(child: Text('Please sign in again.')),
      );
    }

    if (!_foreground) {
      return const Scaffold(backgroundColor: Colors.white);
    }

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppTheme.heading,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          'Ride completed',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh earnings',
            onPressed: _loading ? null : _loadEarnings,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: VeygoResponsiveSafeArea(
        maxWidth: VeygoResponsive.contentMaxWidth,
        top: false,
        child: RefreshIndicator(
          color: AppTheme.greenDark,
          onRefresh: _loadEarnings,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
            children: [
              RideCompletionSummary(
                rideReference: widget.ride.displayId,
                isDriver: true,
                finalFare: _gross ?? widget.ride.finalFare,
                distanceKm: widget.ride.distanceKm,
                paymentLabel: widget.ride.paymentLabel,
                driverEarnings: _net,
                commission: _commission,
              ),
              const SizedBox(height: 12),
              _earningsNotice(),
              const SizedBox(height: 20),
              _ratingPanel(),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: AppTheme.border)),
          ),
          child: FilledButton(
            onPressed: _ratingOpen ? null : () => Navigator.of(context).pop(),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.heading,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 54),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
            ),
            child: const Text(
              'Return to dashboard',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _request++;
    _sessionTimer?.cancel();

    WidgetsBinding.instance.removeObserver(this);

    super.dispose();
  }
}
