import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';

import 'ride_rating_dialog.dart';

class RatingHistoryScreen extends StatefulWidget {
  const RatingHistoryScreen({super.key});

  @override
  State<RatingHistoryScreen> createState() => _RatingHistoryScreenState();
}

class _RatingHistoryScreenState extends State<RatingHistoryScreen> {
  final _api = ApiClient.instance;

  late final int _generation;
  String? _token;

  List<Map<String, dynamic>> _items = [];

  bool _loading = false;
  bool _opening = false;
  int? _cursor;
  String? _error;

  bool get _current => mounted && _api.isAuthenticationCurrent(_generation);

  @override
  void initState() {
    super.initState();
    _generation = _api.authenticationGeneration;
    _load();
  }

  Future<void> _load({bool more = false}) async {
    if (!_current || _loading || (more && _cursor == null)) {
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      _token ??= await _api.getToken();

      if (!_current || _token == null || _token!.isEmpty) {
        return;
      }

      final response = await _api.get(
        'veygo/v1/ratings/history',
        expectedAccessToken: _token!,
        queryParameters: {if (more) 'before_id': _cursor},
      );

      if (!_current) return;

      final data = response.data;

      if (data is! Map ||
          data['success'] != true ||
          data['items'] is! List ||
          data['has_more'] is! bool) {
        throw const FormatException('Invalid history');
      }

      final rows = <Map<String, dynamic>>[];

      int? previous = more ? _cursor : null;

      for (final raw in data['items'] as List) {
        if (raw is! Map) {
          throw const FormatException('Invalid review');
        }

        final row = Map<String, dynamic>.from(raw);
        final id = row['booking_id'];
        final stars = row['stars'];

        if (id is! int ||
            id <= 0 ||
            (previous != null && id >= previous) ||
            !['driver', 'passenger'].contains(row['rating_target']) ||
            (stars != null && (stars is! int || stars < 1 || stars > 5))) {
          throw const FormatException('Invalid review');
        }

        previous = id;
        rows.add(row);
      }

      final next = data['next_before_id'];

      if (data['has_more'] == true &&
          (rows.isEmpty || next is! int || next != previous)) {
        throw const FormatException('Invalid cursor');
      }

      setState(() {
        _items = more ? [..._items, ...rows] : rows;
        _cursor = data['has_more'] == true ? next as int : null;
      });
    } catch (_) {
      if (_current) {
        setState(() {
          _error = 'Unable to load reviews. Please retry.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _open(Map<String, dynamic> row) async {
    if (!_current || _opening || _loading) return;

    setState(() => _opening = true);

    try {
      final saved = await showRideRatingDialog(
        context,
        rideId: row['booking_id'] as int,
        ratingDriver: row['rating_target'] == 'driver',
      );

      if (_current && saved == true) {
        await _load();
      }
    } finally {
      if (mounted) {
        setState(() => _opening = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) {
      return const Scaffold(body: Center(child: Text('Please sign in again.')));
    }

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: const Text('My Reviews'),
        actions: [
          IconButton(
            onPressed: _loading ? null : () => _load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: const Color(0xFF02CA51),
        onRefresh: () => _load(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Your completed rides',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            if (_loading)
              const LinearProgressIndicator(color: Color(0xFF02CA51)),
            if (_error != null)
              TextButton(onPressed: () => _load(), child: Text(_error!)),
            if (!_loading && _error == null && _items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(30),
                child: Center(child: Text('No completed rides yet.')),
              ),
            ..._items.map((row) {
              final stars = row['stars'] as int?;

              return Card(
                elevation: 0,
                color: const Color(0xFFF2FAF5),
                child: ListTile(
                  leading: const Icon(
                    Icons.star_rounded,
                    color: Color(0xFFFFB800),
                    size: 30,
                  ),
                  title: Text(
                    'Ride #${row['booking_id']}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text(
                    stars == null
                        ? 'Rate your ${row['rating_target']}'
                        : '$stars / 5 stars - Submitted',
                  ),
                  trailing: TextButton(
                    onPressed: _opening || _loading ? null : () => _open(row),
                    child: Text(
                      stars == null ? 'Rate' : 'View',
                      style: const TextStyle(color: Color(0xFF00A943)),
                    ),
                  ),
                ),
              );
            }),
            if (_cursor != null)
              TextButton(
                onPressed: _loading ? null : () => _load(more: true),
                child: const Text('Load more'),
              ),
          ],
        ),
      ),
    );
  }
}
