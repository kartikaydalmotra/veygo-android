import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';

class DriverNavigationMap extends StatefulWidget {
  final int rideId;
  final String status;
  final double height;
  final double topControlsInset;

  const DriverNavigationMap({
    super.key,
    required this.rideId,
    required this.status,
    this.height = 350,
    this.topControlsInset = 0,
  });

  @override
  State<DriverNavigationMap> createState() => _DriverNavigationMapState();
}

class _DriverNavigationMapState extends State<DriverNavigationMap> {
  final ApiClient _api = ApiClient.instance;
  final MapController _mapController = MapController();

  Timer? _timer;

  bool _loading = true;
  bool _mapReady = false;
  bool _following = true;
  bool _requesting = false;

  String? _reason;
  String? _target;

  List<LatLng> _route = [];

  LatLng? _driver;
  LatLng? _destination;

  double? _distance;
  double? _duration;

  int _generation = 0;

  @override
  void initState() {
    super.initState();

    _generation = _api.authenticationGeneration;

    _refresh();

    _timer = Timer.periodic(const Duration(seconds: 12), (_) => _refresh());
  }

  @override
  void didUpdateWidget(covariant DriverNavigationMap oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.rideId != widget.rideId ||
        oldWidget.status != widget.status) {
      _route = [];
      _distance = null;
      _duration = null;
      _refresh();
    }
  }

  bool get _authorized => _api.isAuthenticationCurrent(_generation);

  String _friendlyReason(String? reason) {
    switch (reason) {
      case 'start_pickup_required':
        return 'Start towards pickup to activate navigation.';
      case 'waiting_for_gps':
        return 'Waiting for your current GPS location.';
      case 'routing_disabled':
        return 'Navigation provider is not enabled.';
      case 'routing_unavailable':
      case 'retry_shortly':
        return 'Route temporarily unavailable. Retrying.';
      case 'route_not_found':
        return 'No road route found for this location.';
      case 'ride_changed':
      case 'ride_inactive':
        return 'Ride status changed. Refreshing navigation.';
      case 'invalid_target':
      case 'invalid_route':
      case 'invalid_route_geometry':
      case 'route_endpoint_mismatch':
        return 'Unable to validate the road route.';
      default:
        return 'Waiting for navigation data.';
    }
  }

  Future<void> _refresh() async {
    if (!mounted || _requesting || !_authorized) return;

    _requesting = true;

    try {
      final token = await _api.getToken();

      if (!mounted || !_authorized || token == null || token.isEmpty) {
        return;
      }

      final response = await _api.get(
        'veygo/v1/tracking/${widget.rideId}/navigation',
        expectedAccessToken: token,
      );

      if (!mounted || !_authorized) return;

      final data = response.data;

      if (data is! Map) {
        throw const FormatException('Invalid navigation response.');
      }

      final available = data['available'] == true;

      if (!available) {
        setState(() {
          _loading = false;
          _reason = _friendlyReason(data['reason']?.toString());
          _route = [];
          _distance = null;
          _duration = null;
        });
        return;
      }

      final geometry = data['geometry'];

      if (geometry is! List || geometry.length < 2) {
        throw const FormatException('Invalid route geometry.');
      }

      final points = <LatLng>[];

      for (final point in geometry) {
        if (point is! Map) {
          throw const FormatException('Invalid route coordinate.');
        }

        final lat = point['latitude'];
        final lng = point['longitude'];

        if (lat is! num ||
            lng is! num ||
            !lat.toDouble().isFinite ||
            !lng.toDouble().isFinite ||
            lat < 31.62 ||
            lat > 31.66 ||
            lng < 74.79 ||
            lng > 74.86) {
          throw const FormatException('Route coordinate outside service area.');
        }

        points.add(LatLng(lat.toDouble(), lng.toDouble()));
      }

      final driver = data['driver'];
      final destination = data['destination'];

      if (driver is! Map || destination is! Map) {
        throw const FormatException('Navigation endpoints missing.');
      }

      final driverLat = driver['latitude'];
      final driverLng = driver['longitude'];
      final destLat = destination['latitude'];
      final destLng = destination['longitude'];

      if (driverLat is! num ||
          driverLng is! num ||
          destLat is! num ||
          destLng is! num) {
        throw const FormatException('Invalid navigation endpoints.');
      }

      final distance = data['distance_meters'];
      final duration = data['duration_seconds'];

      if (distance is! num ||
          duration is! num ||
          !distance.toDouble().isFinite ||
          !duration.toDouble().isFinite ||
          distance < 0 ||
          duration < 0) {
        throw const FormatException('Invalid navigation metrics.');
      }

      final newDriver = LatLng(driverLat.toDouble(), driverLng.toDouble());

      setState(() {
        _loading = false;
        _reason = null;
        _target = data['target']?.toString();
        _route = points;
        _driver = newDriver;
        _destination = LatLng(destLat.toDouble(), destLng.toDouble());
        _distance = distance.toDouble();
        _duration = duration.toDouble();
      });

      if (_mapReady && _following) {
        _mapController.move(newDriver, 16);
      }
    } catch (error) {
      if (!mounted || !_authorized) return;

      setState(() {
        _loading = false;
        _reason = 'Navigation connection unavailable. Retrying.';
      });
    } finally {
      _requesting = false;
    }
  }

  void _recenter() {
    if (_driver == null || !_mapReady) return;

    setState(() => _following = true);

    _mapController.move(_driver!, 16);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final targetLabel = _target == 'destination'
        ? 'Destination'
        : 'Passenger pickup';

    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: const LatLng(31.63798, 74.82344),
              initialZoom: 15,
              onMapReady: () {
                _mapReady = true;
                if (_driver != null && _following) {
                  _mapController.move(_driver!, 16);
                }
              },
              onPositionChanged: (_, hasGesture) {
                if (hasGesture && _following) {
                  setState(() => _following = false);
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.veygo_ride',
              ),
              if (_route.length >= 2)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: _route,
                      strokeWidth: 10,
                      color: Colors.white,
                    ),
                    Polyline(
                      points: _route,
                      strokeWidth: 6,
                      color: AppTheme.green,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  if (_driver != null)
                    Marker(
                      point: _driver!,
                      width: 54,
                      height: 54,
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppTheme.green.withValues(alpha: 0.18),
                          shape: BoxShape.circle,
                        ),
                        child: const Center(
                          child: Icon(
                            Icons.navigation_rounded,
                            size: 32,
                            color: AppTheme.greenDark,
                          ),
                        ),
                      ),
                    ),
                  if (_destination != null)
                    Marker(
                      point: _destination!,
                      width: 42,
                      height: 42,
                      child: const Icon(
                        Icons.location_on,
                        color: AppTheme.heading,
                        size: 38,
                      ),
                    ),
                ],
              ),
            ],
          ),

          Positioned(
            top: widget.topControlsInset + 12,
            left: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                boxShadow: const [
                  BoxShadow(color: Color(0x18000000), blurRadius: 10),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.navigation, size: 18, color: AppTheme.greenDark),
                  const SizedBox(width: 8),
                  Text(
                    targetLabel,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppTheme.heading,
                    ),
                  ),
                ],
              ),
            ),
          ),

          Positioned(
            right: 12,
            top: 12,
            child: FloatingActionButton.small(
              heroTag: 'driver-navigation-recenter-${widget.rideId}',
              backgroundColor: Colors.white,
              foregroundColor: AppTheme.heading,
              onPressed: _recenter,
              child: const Icon(Icons.my_location),
            ),
          ),

          if (_reason != null)
            Positioned(
              left: 12,
              right: 12,
              top: 62,
              child: Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline,
                      color: AppTheme.greenDark,
                      size: 18,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        _reason!,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    IconButton(
                      onPressed: _refresh,
                      icon: const Icon(Icons.refresh, size: 19),
                    ),
                  ],
                ),
              ),
            ),

          if (_loading && _reason == null)
            const Center(
              child: CircularProgressIndicator(color: AppTheme.green),
            ),

          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'REMAINING DISTANCE',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.secondaryText,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _distance == null
                              ? '--'
                              : _distance! >= 1000
                              ? '${(_distance! / 1000).toStringAsFixed(2)} km'
                              : '${_distance!.round()} m',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: AppTheme.heading,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(width: 1, height: 38, color: AppTheme.border),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'ESTIMATED ARRIVAL',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.secondaryText,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _duration == null
                              ? '--'
                              : '${(_duration! / 60).ceil()} min',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: AppTheme.greenDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
