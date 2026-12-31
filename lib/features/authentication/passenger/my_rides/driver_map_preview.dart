import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/network/api_client.dart';
import '../../../../models/tracking_model.dart';
import '../../../../services/tracking_service.dart';

class DriverMapPreview extends StatefulWidget {
  final int rideId;
  const DriverMapPreview({super.key, required this.rideId});
  @override
  State<DriverMapPreview> createState() => _DriverMapPreviewState();
}

class _DriverMapPreviewState extends State<DriverMapPreview> {
  final _service = TrackingService();
  final _api = ApiClient.instance;
  Timer? _timer;
  TrackingModel? _data;
  bool _busy = false;
  bool _failed = false;
  late final int _generation;
  @override
  void initState() {
    super.initState();
    _generation = _api.authenticationGeneration;
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  Future<void> _refresh() async {
    if (_busy || !mounted || !_api.isAuthenticationCurrent(_generation)) return;
    _busy = true;
    try {
      final data = await _service.getRideLocation(widget.rideId);
      if (mounted && _api.isAuthenticationCurrent(_generation)) {
        setState(() {
          _data = data;
          _failed = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _data = null;
          _failed = true;
        });
      }
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    if (d == null ||
        d.rideId != widget.rideId ||
        !d.active ||
        !d.available ||
        d.stale ||
        !d.hasCoordinates ||
        !d.latitude.isFinite ||
        !d.longitude.isFinite ||
        d.latitude.abs() > 90 ||
        d.longitude.abs() > 180 ||
        !_api.isAuthenticationCurrent(_generation)) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          _failed
              ? 'Driver location unavailable. Retrying...'
              : 'Waiting for fresh driver location...',
          style: const TextStyle(color: AppTheme.secondaryText),
        ),
      );
    }
    final point = LatLng(d.latitude, d.longitude);
    final etaAvailable =
        d.etaMinutes != null && d.etaDistanceKm != null && d.etaTarget != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Driver location',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        if (etaAvailable)
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 4),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF2FAF5),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE5EEE8)),
            ),
            child: Row(
              children: [
                const Icon(Icons.schedule, color: AppTheme.green),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Approx. ${d.etaMinutes} min to ${d.etaTarget}',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        '${d.etaDistanceKm!.toStringAsFixed(2)} km straight-line distance',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.secondaryText,
                        ),
                      ),
                      const Text(
                        'Campus estimate - not traffic aware',
                        style: TextStyle(fontSize: 10),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        SizedBox(
          height: 170,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: FlutterMap(
              key: ValueKey('${d.latitude}:${d.longitude}'),
              options: MapOptions(
                initialCenter: point,
                initialZoom: 17,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.none,
                ),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.example.veygo_ride',
                ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: point,
                      width: 44,
                      height: 44,
                      child: const CircleAvatar(
                        backgroundColor: AppTheme.green,
                        child: Icon(Icons.directions_car, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const Text(
          '\u00A9 OpenStreetMap contributors',
          style: TextStyle(fontSize: 10),
        ),
        Text(
          d.ageSeconds == null
              ? 'Latest available position'
              : 'Updated ${d.ageSeconds} seconds ago',
          style: const TextStyle(fontSize: 12, color: AppTheme.secondaryText),
        ),
      ],
    );
  }
}
