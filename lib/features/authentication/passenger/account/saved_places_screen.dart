import 'package:flutter/material.dart';

import 'package:latlong2/latlong.dart';
import 'package:veygo_ride/features/authentication/passenger/booking/campus_location_picker.dart';
import 'package:veygo_ride/services/campus_location_service.dart';

import '../../../../services/account_service.dart';
import '../../../account/widgets/account_components.dart';

class SavedPlacesScreen extends StatefulWidget {
  final bool selectMode;

  const SavedPlacesScreen({super.key, this.selectMode = false});

  @override
  State<SavedPlacesScreen> createState() => _SavedPlacesScreenState();
}

class _SavedPlacesScreenState extends State<SavedPlacesScreen> {
  final _service = AccountService();

  List<Map<String, dynamic>> _places = [];

  bool _loading = true;
  bool _busy = false;
  String? _error;
  int? _owner;

  bool get _current => mounted && _service.isCurrent;

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<Map<String, dynamic>> _parsePlaces(dynamic raw) {
    if (raw is! List || raw.length > 10) {
      throw const FormatException('Invalid saved places.');
    }

    final result = <Map<String, dynamic>>[];

    for (final item in raw) {
      if (item is! Map) {
        throw const FormatException('Invalid saved place.');
      }

      final label = item['label'];
      final name = item['name'];
      final lat = item['lat'];
      final lng = item['lng'];

      if (label is! String ||
          label.trim().isEmpty ||
          name is! String ||
          name.trim().isEmpty ||
          lat is! num ||
          lng is! num ||
          !lat.isFinite ||
          !lng.isFinite ||
          lat < -90 ||
          lat > 90 ||
          lng < -180 ||
          lng > 180) {
        throw const FormatException('Invalid saved coordinates.');
      }

      result.add({
        'label': label,
        'name': name,
        'lat': lat.toDouble(),
        'lng': lng.toDouble(),
      });
    }

    return result;
  }

  void _apply(Map<String, dynamic> response) {
    final account = response['account'] as Map;

    if (account['role'] != 'passenger' ||
        account['id'] is! int ||
        (_owner != null && _owner != account['id'])) {
      throw StateError('Account identity mismatch.');
    }

    final preferences = response['preferences'] as Map;
    final places = _parsePlaces(preferences['saved_places']);

    if (!_current) return;

    setState(() {
      _owner = account['id'] as int;
      _places = places;
      _error = null;
    });
  }

  Future<void> _load() async {
    if (!_current || _busy) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final response = await _service.getProfile();

      if (_current) _apply(response);
    } catch (_) {
      if (_current) {
        setState(() {
          _places = [];
          _error = 'Unable to load saved places.';
        });
      }
    } finally {
      if (_current) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _save(List<Map<String, dynamic>> next) async {
    if (!_current || _busy || _owner == null) return;

    setState(() => _busy = true);

    try {
      final response = await _service.updateProfile(savedPlaces: next);

      if (!_current) return;

      _apply(response);

      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Saved places updated.')));
    } catch (_) {
      if (_current) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to save changes. Please retry.'),
          ),
        );
      }
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    if (!_current ||
        _busy ||
        _loading ||
        _error != null ||
        _places.length >= 10) {
      return;
    }

    final point = await showModalBottomSheet<LatLng>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      backgroundColor: Colors.white,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.94,
        child: CampusLocationPicker(
          title: 'Choose a saved place',
          initialLocation: null,
          allowCurrentLocation: true,
        ),
      ),
    );

    if (!_current || point == null) return;

    var label = '';

    final name = CampusLocationService.resolve(point);

    if (!mounted) return;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Name this place'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(name),
            const SizedBox(height: 14),
            TextField(
              maxLength: 40,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Place name',
                hintText: 'Home, Hostel, College',
              ),
              onChanged: (value) => label = value.trim(),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (label.isNotEmpty) {
                Navigator.pop(ctx, label);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (!_current || result == null) return;

    if (_places.any(
      (place) =>
          place['label'].toString().toLowerCase() == result.toLowerCase(),
    )) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('A place with this name already exists.')),
      );
      return;
    }

    await _save([
      ..._places,
      {
        'label': result,
        'name': name,
        'lat': point.latitude,
        'lng': point.longitude,
      },
    ]);
  }

  Future<void> _remove(int index) async {
    if (!_current || _busy) return;

    final selected = _places[index];

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove saved place?'),
        content: Text(selected['label'].toString()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (!_current || confirmed != true) return;

    await _save(_places.where((place) => place != selected).toList());
  }

  void _select(Map<String, dynamic> place) {
    if (!_current || _busy || !widget.selectMode) return;

    Navigator.pop(
      context,
      LatLng(
        (place['lat'] as num).toDouble(),
        (place['lng'] as num).toDouble(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AccountColors.background,
      appBar: AppBar(
        title: const Text('Saved places'),
        backgroundColor: AccountColors.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: !_current
          ? const Center(child: Text('Session unavailable.'))
          : _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: TextButton(onPressed: _load, child: Text('$_error Retry')),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  if (_busy) const LinearProgressIndicator(),
                  AccountPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Your favourite locations',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${_places.length}/10 saved places',
                          style: const TextStyle(
                            color: AccountColors.secondary,
                          ),
                        ),
                        const SizedBox(height: 16),
                        AccountPrimaryButton(
                          label: '+ Add saved place',
                          onPressed: _busy || _places.length >= 10
                              ? null
                              : _add,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_places.isEmpty)
                    const AccountPanel(
                      child: Column(
                        children: [
                          Icon(
                            Icons.bookmark_border,
                            size: 44,
                            color: AccountColors.greenDark,
                          ),
                          SizedBox(height: 12),
                          Text('No saved places yet'),
                          SizedBox(height: 6),
                          Text(
                            'Save frequently visited locations '
                            'for faster booking.',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  for (var i = 0; i < _places.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AccountPanel(
                        padding: const EdgeInsets.all(6),
                        child: ListTile(
                          leading: const Icon(
                            Icons.place_outlined,
                            color: AccountColors.greenDark,
                          ),
                          title: Text(
                            _places[i]['label'].toString(),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(_places[i]['name'].toString()),
                          onTap: widget.selectMode && !_busy
                              ? () => _select(_places[i])
                              : null,
                          trailing: IconButton(
                            tooltip: 'Remove saved place',
                            onPressed: _busy ? null : () => _remove(i),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
