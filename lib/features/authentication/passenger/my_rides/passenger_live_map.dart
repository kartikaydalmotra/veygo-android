import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../services/tracking_service.dart';

class PassengerLiveMap extends StatefulWidget {
  final int rideId;
  final String status;
  final LatLng? pickup;
  final LatLng? destination;
  final String vehicle;
  final double topInset;

  const PassengerLiveMap({
    super.key,
    required this.rideId,
    required this.status,
    required this.pickup,
    required this.destination,
    required this.vehicle,
    required this.topInset,
  });

  @override
  State<PassengerLiveMap> createState() => _PassengerLiveMapState();
}

class _PassengerLiveMapState extends State<PassengerLiveMap>
    with WidgetsBindingObserver {
  final _api = ApiClient.instance;
  final _tracking = TrackingService();
  final _controller = MapController();

  Timer? _gpsTimer;
  Timer? _routeTimer;

  late final int _generation;

  bool _gpsBusy = false;
  bool _routeBusy = false;
  bool _foreground = true;
  bool _mapReady = false;
  bool _follow = true;

  int _epoch = 0;

  LatLng? _driver;
  List<LatLng> _route = [];

  double? _distance;
  double? _duration;

  DateTime? _routeReceived;

  bool get _authorized => _api.isAuthenticationCurrent(_generation);

  bool get _toDestination =>
      const ['in_progress', 'ongoing', 'started'].contains(widget.status);

  LatLng? get _target => _toDestination ? widget.destination : widget.pickup;

  String get _expectedStatus => _toDestination ? 'in_progress' : widget.status;

  bool _validPoint(LatLng? p) {
    return p != null &&
        p.latitude.isFinite &&
        p.longitude.isFinite &&
        p.latitude >= 31.62 &&
        p.latitude <= 31.66 &&
        p.longitude >= 74.79 &&
        p.longitude <= 74.86;
  }

  LatLng? _parsePoint(dynamic value) {
    if (value is! Map) return null;

    final lat = value['latitude'];
    final lng = value['longitude'];

    if (lat is! num || lng is! num) return null;

    final p = LatLng(lat.toDouble(), lng.toDouble());

    return _validPoint(p) ? p : null;
  }

  bool _current(int epoch) =>
      mounted && _authorized && _foreground && epoch == _epoch;

  @override
  void initState() {
    super.initState();

    _generation = _api.authenticationGeneration;

    WidgetsBinding.instance.addObserver(this);

    _gpsTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _refreshGps(),
    );

    _routeTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _refreshRoute(),
    );

    unawaited(_refreshGps());
    unawaited(_refreshRoute());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _epoch++;

    if (mounted) {
      setState(() {
        _driver = null;
        _clearRoute();
      });
    }

    if (_foreground) {
      unawaited(_refreshGps());
      unawaited(_refreshRoute());
    }
  }

  void _clearRoute() {
    _route = [];
    _distance = null;
    _duration = null;
    _routeReceived = null;
  }

  Future<void> _refreshGps() async {
    if (!mounted || !_foreground || _gpsBusy) return;

    if (!_authorized) {
      setState(() {
        _driver = null;
        _clearRoute();
      });
      return;
    }

    _gpsBusy = true;
    final epoch = _epoch;

    try {
      final d = await _tracking.getRideLocation(widget.rideId);

      if (!_current(epoch)) return;

      final p = LatLng(d.latitude, d.longitude);

      final valid =
          d.rideId == widget.rideId &&
          d.active &&
          d.available &&
          !d.stale &&
          d.hasCoordinates &&
          _validPoint(p);

      setState(() {
        _driver = valid ? p : null;

        if (!valid) {
          _clearRoute();
        } else if (_routeReceived != null &&
            DateTime.now().difference(_routeReceived!).inSeconds > 30) {
          _clearRoute();
        }
      });

      if (valid) _fitMap();
    } catch (_) {
      if (_current(epoch)) {
        setState(() {
          _driver = null;
          _clearRoute();
        });
      }
    } finally {
      _gpsBusy = false;
    }
  }

  Future<void> _refreshRoute() async {
    if (!mounted ||
        !_foreground ||
        !_authorized ||
        _routeBusy ||
        widget.status == 'accepted') {
      return;
    }

    _routeBusy = true;
    final epoch = _epoch;

    try {
      final token = await _api.getToken();

      if (!_current(epoch) || token == null || token.isEmpty) {
        return;
      }

      final response = await _api.get(
        'veygo/v1/tracking/${widget.rideId}/passenger-navigation',
        expectedAccessToken: token,
      );

      if (!_current(epoch)) return;

      final data = response.data;

      if (data is! Map ||
          data['ride_id'] != widget.rideId ||
          data['status'] != _expectedStatus ||
          data['active'] != true ||
          data['available'] != true ||
          data['target'] != (_toDestination ? 'destination' : 'pickup') ||
          data['provider'] != 'osrm') {
        setState(_clearRoute);
        return;
      }

      final geometry = data['geometry'];
      final distance = data['distance_meters'];
      final duration = data['duration_seconds'];
      final generated = data['generated_at'];

      if (geometry is! List ||
          geometry.length < 2 ||
          geometry.length > 10000 ||
          distance is! num ||
          duration is! num ||
          generated is! num ||
          !distance.isFinite ||
          !duration.isFinite ||
          !generated.isFinite ||
          distance < 0 ||
          distance > 30000 ||
          duration < 0 ||
          duration > 14400) {
        setState(_clearRoute);
        return;
      }

      final age =
          DateTime.now().millisecondsSinceEpoch ~/ 1000 - generated.toInt();

      if (age > 45 || age < -10) {
        setState(_clearRoute);
        return;
      }

      final points = <LatLng>[];

      for (final item in geometry) {
        final point = _parsePoint(item);

        if (point == null) {
          setState(_clearRoute);
          return;
        }

        points.add(point);
      }

      if (_parsePoint(data['driver']) == null ||
          _parsePoint(data['destination']) == null ||
          _driver == null) {
        setState(_clearRoute);
        return;
      }

      setState(() {
        _route = points;
        _distance = distance.toDouble();
        _duration = duration.toDouble();
        _routeReceived = DateTime.now();
      });

      _fitMap();
    } catch (_) {
      if (_current(epoch)) {
        setState(_clearRoute);
      }
    } finally {
      _routeBusy = false;
    }
  }

  void _fitMap() {
    if (!_mapReady || !_follow || !mounted || !_authorized) {
      return;
    }

    final points = <LatLng>[
      if (_validPoint(_target)) _target!,
      if (_validPoint(_driver)) _driver!,
      ..._route,
    ];

    if (points.isEmpty) return;

    try {
      if (points.length == 1) {
        _controller.move(points.first, 16);
      } else {
        _controller.fitCamera(
          CameraFit.coordinates(
            coordinates: points,
            padding: EdgeInsets.fromLTRB(45, widget.topInset + 55, 45, 65),
            maxZoom: 17,
          ),
        );
      }
    } catch (_) {
      // The map may be rebuilding or not yet attached.
    }
  }

  IconData get _vehicleIcon {
    switch (widget.vehicle.toLowerCase()) {
      case 'bike':
        return Icons.two_wheeler;
      case 'auto':
        return Icons.local_taxi;
      default:
        return Icons.directions_car_filled;
    }
  }

  Widget _pin(IconData icon, Color color) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 2),
        boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 8)],
      ),
      child: Icon(icon, color: color, size: 27),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authorized = _authorized && _foreground;

    final driver = authorized ? _driver : null;

    final hasRoute =
        driver != null &&
        _route.length >= 2 &&
        _duration != null &&
        _distance != null;

    final target = _validPoint(_target) ? _target : null;

    final String message;

    if (driver == null) {
      message = 'Waiting for driver location';
    } else if (hasRoute) {
      final mins = (_duration! / 60).ceil().clamp(1, 999);

      message =
          '$mins min \u2022 '
          '${(_distance! / 1000).toStringAsFixed(2)} km'
          ' to ${_toDestination ? "destination" : "pickup"}';
    } else {
      message = widget.status == 'accepted'
          ? 'Driver location live'
          : 'Driver live \u2022 waiting for road route';
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        FlutterMap(
          mapController: _controller,
          options: MapOptions(
            initialCenter: target ?? const LatLng(31.63798, 74.82344),
            initialZoom: 16,
            minZoom: 13,
            maxZoom: 19,
            onMapReady: () {
              _mapReady = true;
              _fitMap();
            },
            onPositionChanged: (_, gesture) {
              if (gesture) _follow = false;
            },
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'in.myveygo.ride',
            ),
            if (hasRoute)
              PolylineLayer(
                polylines: [
                  Polyline(points: _route, strokeWidth: 9, color: Colors.white),
                  Polyline(
                    points: _route,
                    strokeWidth: 5,
                    color: AppTheme.greenDark,
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                if (target != null)
                  Marker(
                    point: target,
                    width: 43,
                    height: 43,
                    child: _pin(
                      _toDestination ? Icons.location_on : Icons.my_location,
                      AppTheme.greenDark,
                    ),
                  ),
                if (driver != null)
                  Marker(
                    point: driver,
                    width: 48,
                    height: 48,
                    child: _pin(_vehicleIcon, AppTheme.greenDark),
                  ),
              ],
            ),
          ],
        ),
        Positioned(
          top: widget.topInset,
          left: 14,
          right: 14,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppTheme.heading,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                  if (hasRoute)
                    const Text(
                      'Road estimate - not traffic aware',
                      style: TextStyle(
                        fontSize: 10,
                        color: AppTheme.secondaryText,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: 14,
          bottom: 16,
          child: Material(
            color: Colors.white,
            shape: const CircleBorder(),
            elevation: 2,
            child: IconButton(
              tooltip: 'Fit driver and trip location',
              icon: const Icon(Icons.my_location, color: AppTheme.greenDark),
              onPressed: () {
                _follow = true;
                _fitMap();
                unawaited(_refreshGps());
                unawaited(_refreshRoute());
              },
            ),
          ),
        ),
        const Positioned(
          bottom: 0,
          right: 0,
          child: ColoredBox(
            color: Colors.white70,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '\u00A9 OpenStreetMap contributors',
                style: TextStyle(fontSize: 9),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _epoch++;
    _gpsTimer?.cancel();
    _routeTimer?.cancel();

    WidgetsBinding.instance.removeObserver(this);

    _controller.dispose();

    super.dispose();
  }
}
