import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/network/api_client.dart';
import '../../../../models/nearby_driver_model.dart';
import '../../../../services/current_location_service.dart';
import '../../../../services/nearby_drivers_controller.dart';

import 'nearby_vehicle_marker.dart';

// ==============================================
// VEYGO LIVE NEARBY DRIVERS MAP
// ==============================================

class NearbyDriversMap extends StatefulWidget {
  final double height;

  final bool showFilters;

  final bool enabled;

  final Widget? headerOverlay;

  const NearbyDriversMap({
    super.key,
    this.height = 320,
    this.showFilters = true,
    this.enabled = true,
    this.headerOverlay,
  });

  @override
  State<NearbyDriversMap> createState() => _NearbyDriversMapState();
}

// ==============================================
// MAP STATE
// ==============================================

class _NearbyDriversMapState extends State<NearbyDriversMap>
    with WidgetsBindingObserver {
  static const LatLng _campusCenter = LatLng(31.638, 74.820);

  static const double _initialZoom = 16;

  final MapController _mapController = MapController();

  final NearbyDriversController _nearby = NearbyDriversController();

  final ApiClient _api = ApiClient.instance;

  late final int _authenticationGeneration;

  LatLng? _passengerPosition;

  bool _mapReady = false;

  bool _foreground = false;

  bool _routeVisible = false;

  bool _discoveryEnabled = false;

  bool _locating = false;

  bool _disposed = false;

  int _locationGeneration = 0;

  String? _locationMessage;

  Timer? _visibilityTimer;

  // ==============================================
  // INITIALIZATION
  // ==============================================

  @override
  void initState() {
    super.initState();

    _authenticationGeneration = _api.authenticationGeneration;

    WidgetsBinding.instance.addObserver(this);

    final lifecycle = WidgetsBinding.instance.lifecycleState;

    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }

      _checkVisibility();
    });

    // Check route visibility and authentication
    // without modifying the existing app router.

    _visibilityTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _checkVisibility(),
    );
  }

  // ==============================================
  // AUTHENTICATION
  // ==============================================

  bool get _hasCurrentAuthentication =>
      _api.isAuthenticationCurrent(_authenticationGeneration);

  bool get _canDiscover =>
      !_disposed &&
      widget.enabled &&
      _foreground &&
      _routeVisible &&
      _hasCurrentAuthentication;

  // ==============================================
  // ROUTE VISIBILITY
  // ==============================================

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    _routeVisible = ModalRoute.of(context)?.isCurrent ?? true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _checkVisibility();
      }
    });
  }

  void _checkVisibility() {
    if (!mounted || _disposed) {
      return;
    }

    _routeVisible = ModalRoute.of(context)?.isCurrent ?? true;

    _synchronizeDiscovery();
  }

  @override
  void didUpdateWidget(covariant NearbyDriversMap oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.enabled != widget.enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _checkVisibility();
        }
      });
    }
  }

  // ==============================================
  // APP LIFECYCLE
  // ==============================================

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) {
      return;
    }

    _foreground = state == AppLifecycleState.resumed;

    _synchronizeDiscovery();
  }

  // ==============================================
  // START OR PAUSE DISCOVERY
  // ==============================================

  void _synchronizeDiscovery() {
    if (!mounted || _disposed) {
      return;
    }

    final shouldRun = _canDiscover;

    if (shouldRun == _discoveryEnabled) {
      return;
    }

    _discoveryEnabled = shouldRun;

    if (shouldRun) {
      unawaited(_nearby.resume());
    } else {
      _locationGeneration++;

      _nearby.pause();

      setState(() {
        _passengerPosition = null;
        _locating = false;
        _locationMessage = null;
      });
    }
  }

  // ==============================================
  // PASSENGER GPS LOCATION
  // ==============================================

  // ignore: unused_element
  Future<void> _locatePassenger() async {
    if (!_canDiscover || _locating) {
      return;
    }

    final generation = ++_locationGeneration;

    setState(() {
      _locating = true;
      _locationMessage = null;
      _passengerPosition = null;
    });

    try {
      final position = await CurrentLocationService.getCurrentCampusLocation();

      if (!mounted ||
          _disposed ||
          generation != _locationGeneration ||
          !_canDiscover) {
        return;
      }

      if (!NearbyDriverModel.isInsideCampus(
        position.latitude,
        position.longitude,
      )) {
        throw Exception('Your location is outside GNDU campus.');
      }

      setState(() {
        _passengerPosition = position;
      });

      _moveMap(position, zoom: 17);
    } catch (error) {
      if (!mounted || _disposed || generation != _locationGeneration) {
        return;
      }

      final message = error.toString().replaceFirst('Exception: ', '');

      setState(() {
        _passengerPosition = null;
        _locationMessage = message;
      });
    } finally {
      if (mounted && !_disposed && generation == _locationGeneration) {
        setState(() {
          _locating = false;
        });
      }
    }
  }

  // ==============================================
  // MAP CAMERA
  // ==============================================

  void _moveMap(LatLng position, {double zoom = _initialZoom}) {
    if (!_mapReady || _disposed) {
      return;
    }

    _mapController.move(position, zoom);
  }

  // ignore: unused_element
  void _resetCampusView() {
    _moveMap(_campusCenter);
  }

  // ignore: unused_element
  void _zoomIn() {
    if (!_mapReady || _disposed) {
      return;
    }

    final camera = _mapController.camera;

    final zoom = (camera.zoom + 1).clamp(13.0, 19.0).toDouble();

    _moveMap(camera.center, zoom: zoom);
  }

  // ignore: unused_element
  void _zoomOut() {
    if (!_mapReady || _disposed) {
      return;
    }

    final camera = _mapController.camera;

    final zoom = (camera.zoom - 1).clamp(13.0, 19.0).toDouble();

    _moveMap(camera.center, zoom: zoom);
  }

  // ==============================================
  // MANUAL REFRESH
  // ==============================================

  Future<void> _refreshVehicles() async {
    if (!_canDiscover || _nearby.isRefreshing) {
      return;
    }

    await _nearby.retry();
  }

  // ==============================================
  // VEHICLE MARKERS
  // ==============================================

  List<Marker> _buildVehicleMarkers() {
    if (!_canDiscover) {
      return const <Marker>[];
    }

    return _nearby.visibleDrivers
        .map((driver) {
          return Marker(
            point: driver.position,

            width: 46,
            height: 46,

            // Align the pointer tip with the
            // approximate vehicle position.
            alignment: const Alignment(0, -0.82),

            child: NearbyVehicleMarker(
              vehicleType: driver.vehicleType,
              size: 46,
            ),
          );
        })
        .toList(growable: false);
  }

  // ==============================================
  // PASSENGER LOCATION MARKER
  // ==============================================

  Widget _buildPassengerMarker() {
    return Semantics(
      label: 'Your last GPS location',
      child: Container(
        width: 42,
        height: 42,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFF4285F4).withValues(alpha: 0.15),
          shape: BoxShape.circle,
        ),
        child: Container(
          width: 17,
          height: 17,
          decoration: BoxDecoration(
            color: const Color(0xFF4285F4),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 5,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==============================================
  // STATUS TEXT
  // ==============================================

  String get _statusText {
    if (!_hasCurrentAuthentication) {
      return 'Sign in to view vehicles';
    }

    if (!_canDiscover) {
      return 'Vehicle updates paused';
    }

    if (_nearby.hasFreshSnapshot) {
      final count = _nearby.visibleCount;

      if (count == 0) {
        return _nearby.selectedVehicle == null
            ? 'No vehicles available'
            : 'No matching vehicles';
      }

      return '$count available';
    }

    switch (_nearby.state) {
      case NearbyDriversState.loading:
        return 'Finding vehicles...';

      case NearbyDriversState.reconnecting:
        return 'Reconnecting...';

      case NearbyDriversState.authenticationRequired:
        return 'Sign in required';

      case NearbyDriversState.failed:
        return 'Vehicles unavailable';

      case NearbyDriversState.paused:
        return 'Updates paused';

      case NearbyDriversState.idle:
        return 'Finding vehicles...';

      case NearbyDriversState.ready:
      case NearbyDriversState.empty:
        return 'Refreshing vehicles...';
    }
  }

  Color get _statusColor {
    if (!_canDiscover) {
      return AppTheme.secondaryText;
    }

    if (_nearby.hasFreshSnapshot) {
      return AppTheme.greenDark;
    }

    if (_nearby.hasError) {
      return Colors.orange.shade800;
    }

    return AppTheme.secondaryText;
  }

  // ==============================================
  // TOP STATUS PANEL
  // ==============================================

  Widget _buildStatusPanel() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: _statusColor,
              shape: BoxShape.circle,
            ),
          ),

          const SizedBox(width: 7),

          const Expanded(
            child: Text(
              'Nearby vehicles',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppTheme.heading,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),

          const SizedBox(width: 6),

          Flexible(
            child: Text(
              _statusText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: _statusColor,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==============================================
  // ROUND MAP CONTROL
  // ==============================================

  Widget _mapButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
    bool loading = false,
  }) {
    return Material(
      color: Colors.white,
      elevation: 3,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
        icon: loading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppTheme.green,
                ),
              )
            : Icon(
                icon,
                size: 16,
                color: onPressed == null
                    ? AppTheme.secondaryText
                    : AppTheme.greenDark,
              ),
      ),
    );
  }

  // ==============================================
  // MAP CONTROLS
  // ==============================================

  Widget _buildMapControls() {
    return _mapButton(
      icon: Icons.refresh_rounded,
      tooltip: 'Refresh vehicles',
      loading: _nearby.isRefreshing,
      onPressed: _canDiscover && !_nearby.isRefreshing
          ? _refreshVehicles
          : null,
    );
  }

  // ==============================================
  // LOADING / EMPTY / ERROR STATE
  // ==============================================

  Widget _buildMapMessage() {
    if (!_canDiscover) {
      return const SizedBox.shrink();
    }

    if (_nearby.hasFreshSnapshot && _nearby.hasVisibleDrivers) {
      return const SizedBox.shrink();
    }

    final loading = _nearby.isLoading || _nearby.isRefreshing;

    final String message;

    final IconData icon;

    if (loading) {
      message = 'Finding available vehicles';
      icon = Icons.location_searching_rounded;
    } else if (_nearby.hasError) {
      message = _nearby.message;
      icon = Icons.cloud_off_outlined;
    } else if (_nearby.hasFreshSnapshot) {
      message = _nearby.selectedVehicle == null
          ? 'No available vehicles right now'
          : 'No vehicles of this type nearby';

      icon = Icons.directions_car_outlined;
    } else {
      message = 'Waiting for vehicle information';
      icon = Icons.location_searching_rounded;
    }

    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 8,
            ),
          ],
        ),
        child: Row(
          children: [
            if (loading)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppTheme.green,
                ),
              )
            else
              Icon(icon, size: 20, color: AppTheme.secondaryText),

            const SizedBox(width: 8),

            Expanded(
              child: Text(
                message,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppTheme.heading,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==============================================
  // VEHICLE FILTER CHIP
  // ==============================================

  Widget _filterChip({
    required String label,
    required IconData icon,
    required NearbyVehicleType? vehicleType,
    required int count,
  }) {
    final selected = _nearby.selectedVehicle == vehicleType;
    final hasCount = _canDiscover && _nearby.hasFreshSnapshot;
    final compact = widget.headerOverlay != null;
    final foregroundColor = selected ? Colors.white : AppTheme.heading;

    return Semantics(
      selected: selected,
      button: true,
      label: '$label, ${hasCount ? count : "unknown"} available',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () {
            _nearby.selectVehicle(vehicleType);
          },
          child: SizedBox(
            height: 48,
            child: Center(
              child: Container(
                height: compact ? 30 : 40,
                padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 5),
                decoration: BoxDecoration(
                  color: selected
                      ? AppTheme.green
                      : compact
                      ? Colors.white
                      : AppTheme.background,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          icon,
                          size: compact ? 12 : 15,
                          color: foregroundColor,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          label,
                          style: TextStyle(
                            color: foregroundColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 3),
                        Text(
                          hasCount ? '$count' : '\u2014',
                          style: TextStyle(
                            color: selected
                                ? Colors.white
                                : AppTheme.secondaryText,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ==============================================
  // VEHICLE FILTER ROW
  // ==============================================

  Widget _buildFilters() {
    final compact = widget.headerOverlay != null;

    return Row(
      children: [
        Expanded(
          child: _filterChip(
            label: 'All',
            icon: Icons.apps_rounded,
            vehicleType: null,
            count: _nearby.totalCount,
          ),
        ),
        SizedBox(width: compact ? 1 : 7),
        Expanded(
          child: _filterChip(
            label: 'Bike',
            icon: Icons.two_wheeler_rounded,
            vehicleType: NearbyVehicleType.bike,
            count: _nearby.bikeCount,
          ),
        ),
        SizedBox(width: compact ? 1 : 7),
        Expanded(
          child: _filterChip(
            label: 'Auto',
            icon: Icons.electric_rickshaw_rounded,
            vehicleType: NearbyVehicleType.auto,
            count: _nearby.autoCount,
          ),
        ),
        SizedBox(width: compact ? 1 : 7),
        Expanded(
          child: _filterChip(
            label: 'Car',
            icon: Icons.directions_car_rounded,
            vehicleType: NearbyVehicleType.car,
            count: _nearby.carCount,
          ),
        ),
      ],
    );
  }

  // ==============================================
  // LOCATION ERROR MESSAGE
  // ==============================================

  Widget _buildLocationMessage() {
    final message = _locationMessage;

    if (message == null) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppTheme.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.border),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.location_off_outlined,
              color: AppTheme.secondaryText,
              size: 20,
            ),

            const SizedBox(width: 8),

            Expanded(
              child: Text(
                message,
                style: const TextStyle(color: AppTheme.heading, fontSize: 12),
              ),
            ),

            IconButton(
              tooltip: 'Dismiss message',
              onPressed: () {
                setState(() {
                  _locationMessage = null;
                });
              },
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
          ],
        ),
      ),
    );
  }

  // ==============================================
  // MAP WIDGET
  // ==============================================

  Widget _buildMap() {
    final markers = _buildVehicleMarkers();

    final passengerPosition = _canDiscover ? _passengerPosition : null;

    return SizedBox(
      height: widget.height < 270 ? 270 : widget.height,
      child: ClipRRect(
        borderRadius: widget.headerOverlay != null
            ? BorderRadius.zero
            : BorderRadius.circular(20),
        child: Stack(
          children: [
            Positioned.fill(
              child: FlutterMap(
                mapController: _mapController,

                options: MapOptions(
                  initialCenter: _campusCenter,
                  initialZoom: widget.headerOverlay != null
                      ? 15.5
                      : _initialZoom,
                  minZoom: 13,
                  maxZoom: 19,

                  onMapReady: () {
                    _mapReady = true;

                    final position = _passengerPosition;

                    if (position != null && _canDiscover) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted && _canDiscover) {
                          _moveMap(position, zoom: 17);
                        }
                      });
                    }
                  },
                ),

                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',

                    userAgentPackageName: 'com.example.veygo_ride',

                    maxNativeZoom: 19,
                  ),

                  MarkerLayer(
                    markers: [
                      ...markers,

                      if (passengerPosition != null)
                        Marker(
                          point: passengerPosition,
                          width: 42,
                          height: 42,
                          child: _buildPassengerMarker(),
                        ),
                    ],
                  ),
                ],
              ),
            ),

            // TOP STATUS AND HOME HEADER
            Positioned(
              top: widget.headerOverlay != null ? 0 : 12,
              left: 0,
              right: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.headerOverlay != null) widget.headerOverlay!,
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: _buildStatusPanel(),
                  ),
                ],
              ),
            ),

            // MAP CONTROL BUTTONS
            Positioned(
              right: 12,
              bottom: widget.headerOverlay != null && widget.showFilters
                  ? 76
                  : 30,
              child: _buildMapControls(),
            ),

            // LOADING AND EMPTY STATES
            Positioned(
              left: 12,
              right: 68,
              bottom: widget.headerOverlay != null && widget.showFilters
                  ? 78
                  : 32,
              child: _buildMapMessage(),
            ),

            // FLOATING VEHICLE FILTERS
            if (widget.headerOverlay != null && widget.showFilters)
              Positioned(
                left: 8,
                right: 8,
                bottom: 20,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: Material(
                      color: Colors.white,
                      elevation: 2,
                      borderRadius: BorderRadius.circular(28),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: _buildFilters(),
                      ),
                    ),
                  ),
                ),
              ),

            // MAP ATTRIBUTION
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                color: Colors.white.withValues(alpha: 0.90),
                child: const Text(
                  '\u00A9 OpenStreetMap contributors',
                  style: TextStyle(color: AppTheme.secondaryText, fontSize: 9),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==============================================
  // MAP PRIVACY INFORMATION
  // ==============================================

  Widget _buildPrivacyInformation() {
    return const Padding(
      padding: EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 15,
            color: AppTheme.secondaryText,
          ),

          SizedBox(width: 6),

          Expanded(
            child: Text(
              'Vehicle locations are approximate '
              'and may change before booking.',
              style: TextStyle(
                color: AppTheme.secondaryText,
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==============================================
  // MAIN BUILD
  // ==============================================

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ListenableBuilder(
          listenable: _nearby,
          builder: (context, child) => _buildMap(),
        ),

        if (widget.showFilters && widget.headerOverlay == null) ...[
          const SizedBox(height: 12),
          ListenableBuilder(
            listenable: _nearby,
            builder: (context, child) => _buildFilters(),
          ),
        ],

        _buildPrivacyInformation(),

        _buildLocationMessage(),
      ],
    );
  }

  // ==============================================
  // CLEANUP
  // ==============================================

  @override
  void dispose() {
    _disposed = true;

    _locationGeneration++;

    _visibilityTimer?.cancel();
    _visibilityTimer = null;

    WidgetsBinding.instance.removeObserver(this);

    _nearby.dispose();

    _mapController.dispose();

    super.dispose();
  }
}
