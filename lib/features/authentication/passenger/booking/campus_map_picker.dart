import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../../../../core/config/app_config.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../services/current_location_service.dart';
import '../../../../services/campus_location_service.dart';

class CampusMapPicker extends StatefulWidget {
  final String title;
  final LatLng? initialLocation;
  final bool allowCurrentLocation;

  const CampusMapPicker({
    super.key,
    required this.title,
    this.initialLocation,
    this.allowCurrentLocation = false,
  });

  @override
  State<CampusMapPicker> createState() => _CampusMapPickerState();
}

class _CampusMapPickerState extends State<CampusMapPicker> {
  final MapController _mapController = MapController();

  late LatLng _selectedLocation;

  bool _mapReady = false;
  bool _locating = false;
  bool _searching = false;
  bool _closing = false;

  String? _locationError;

  int _locationGeneration = 0;

  static const LatLng _campusCenter = LatLng(
    AppConfig.campusLatitude,
    AppConfig.campusLongitude,
  );

  static const double _minLatitude = 31.625;
  static const double _maxLatitude = 31.650;
  static const double _minLongitude = 74.805;
  static const double _maxLongitude = 74.840;

  bool _isInsideCampus(LatLng point) {
    return point.latitude.isFinite &&
        point.longitude.isFinite &&
        point.latitude >= _minLatitude &&
        point.latitude <= _maxLatitude &&
        point.longitude >= _minLongitude &&
        point.longitude <= _maxLongitude;
  }

  bool get _validLocation => _isInsideCampus(_selectedLocation);

  bool get _canConfirm =>
      _mapReady && _validLocation && !_locating && !_searching && !_closing;

  @override
  void initState() {
    super.initState();

    final initial = widget.initialLocation;

    _selectedLocation = initial != null && _isInsideCampus(initial)
        ? initial
        : _campusCenter;
  }

  @override
  void dispose() {
    _locationGeneration++;
    _mapController.dispose();
    super.dispose();
  }

  // ============================================
  // MAP MOVEMENT
  // ============================================

  void _onMapReady() {
    if (!mounted) return;

    setState(() {
      _mapReady = true;
    });
  }

  void _onPositionChanged(MapCamera camera, bool hasGesture) {
    if (!mounted || _closing) return;

    final center = camera.center;

    if (hasGesture) {
      _locationGeneration++;
    }

    setState(() {
      _selectedLocation = center;

      if (hasGesture) {
        _locating = false;
        _locationError = null;
      }
    });
  }

  void _moveTo(LatLng point, {double zoom = 17}) {
    if (!_mapReady || !mounted || _closing) return;

    if (!_isInsideCampus(point)) {
      setState(() {
        _locationError = 'Please select a location inside GNDU campus.';
      });

      return;
    }

    _mapController.move(point, zoom);

    setState(() {
      _selectedLocation = _mapController.camera.center;

      _locationError = null;
    });
  }

  void _resetToCampus() {
    _locationGeneration++;

    setState(() {
      _locating = false;
    });

    _moveTo(_campusCenter, zoom: 16);
  }

  void _changeZoom(double difference) {
    if (!_mapReady || _closing) return;

    final camera = _mapController.camera;

    final zoom = (camera.zoom + difference).clamp(14.0, 19.0).toDouble();

    _mapController.move(camera.center, zoom);
  }

  // ============================================
  // CURRENT GPS LOCATION
  // ============================================

  Future<void> _useCurrentLocation() async {
    if (!widget.allowCurrentLocation ||
        !_mapReady ||
        _locating ||
        _searching ||
        _closing) {
      return;
    }

    final generation = ++_locationGeneration;

    setState(() {
      _locating = true;
      _locationError = null;
    });

    try {
      final point = await CurrentLocationService.getCurrentCampusLocation();

      if (!mounted || generation != _locationGeneration || _closing) {
        return;
      }

      if (!_isInsideCampus(point)) {
        setState(() {
          _locationError = 'Your current location is outside GNDU campus.';
        });

        return;
      }

      _moveTo(point, zoom: 18);
    } catch (error) {
      if (!mounted || generation != _locationGeneration) {
        return;
      }

      setState(() {
        _locationError = error.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted && generation == _locationGeneration) {
        setState(() {
          _locating = false;
        });
      }
    }
  }

  // ============================================
  // CAMPUS LANDMARK SEARCH
  // ============================================

  Future<void> _showLocationSearch() async {
    if (_searching || _closing || !_mapReady) {
      return;
    }

    _locationGeneration++;

    setState(() {
      _searching = true;
      _locating = false;
    });

    try {
      final selected = await showModalBottomSheet<CampusLocation>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        builder: (sheetContext) {
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
            ),
            child: const FractionallySizedBox(
              heightFactor: 0.85,
              child: _CampusLandmarkSearch(),
            ),
          );
        },
      );

      if (!mounted || selected == null) return;

      _moveTo(selected.point, zoom: 18);
    } finally {
      if (mounted) {
        setState(() {
          _searching = false;
        });
      }
    }
  }

  // ============================================
  // CONFIRM LOCATION
  // ============================================

  void _confirmLocation() {
    if (!_canConfirm) return;

    final point = _mapController.camera.center;

    if (!_isInsideCampus(point)) {
      setState(() {
        _selectedLocation = point;
        _locationError = 'Please move the pin inside GNDU campus.';
      });

      return;
    }

    _closing = true;
    _locationGeneration++;

    Navigator.pop(context, point);
  }

  void _closePicker() {
    if (_closing) return;

    _closing = true;
    _locationGeneration++;

    Navigator.pop(context);
  }

  // ============================================
  // MAIN SCREEN
  // ============================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),

            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: _buildSearchButton(),
            ),

            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: _buildMap(),
              ),
            ),

            _buildConfirmationPanel(),
          ],
        ),
      ),
    );
  }

  // ============================================
  // HEADER
  // ============================================

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Go back',
                onPressed: _closePicker,
                icon: const Icon(Icons.arrow_back_rounded),
              ),

              const Expanded(
                child: Center(
                  child: Text.rich(
                    TextSpan(
                      style: TextStyle(
                        fontSize: 29,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1.5,
                      ),
                      children: [
                        TextSpan(
                          text: 'VEY',
                          style: TextStyle(color: AppTheme.black),
                        ),
                        TextSpan(
                          text: 'GO',
                          style: TextStyle(color: AppTheme.green),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              IconButton(
                tooltip: 'Close map',
                onPressed: _closePicker,
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                widget.allowCurrentLocation
                    ? 'Set pickup location'
                    : 'Set destination',
                style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.5,
                  color: AppTheme.heading,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchButton() {
    return Material(
      color: AppTheme.background,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: _mapReady && !_searching ? _showLocationSearch : null,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.border),
          ),
          child: const Row(
            children: [
              Icon(Icons.search_rounded, color: AppTheme.greenDark),

              SizedBox(width: 10),

              Expanded(
                child: Text(
                  'Search campus landmarks',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppTheme.secondaryText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),

              Icon(Icons.chevron_right_rounded, color: AppTheme.greenDark),
            ],
          ),
        ),
      ),
    );
  }

  // ============================================
  // INTERACTIVE MAP
  // ============================================

  Widget _buildMap() {
    const boundary = <LatLng>[
      LatLng(_minLatitude, _minLongitude),
      LatLng(_minLatitude, _maxLongitude),
      LatLng(_maxLatitude, _maxLongitude),
      LatLng(_maxLatitude, _minLongitude),
    ];

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Stack(
        fit: StackFit.expand,
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _selectedLocation,
              initialZoom: 17,
              minZoom: 14,
              maxZoom: 19,
              onMapReady: _onMapReady,
              onPositionChanged: _onPositionChanged,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'in.myveygo.ride',
                maxNativeZoom: 19,
              ),

              PolygonLayer(
                polygons: [
                  Polygon(
                    points: boundary,
                    color: AppTheme.green.withValues(alpha: 0.05),
                    borderColor: AppTheme.greenDark,
                    borderStrokeWidth: 2,
                  ),
                ],
              ),
            ],
          ),

          // The bottom tip of this pin is aligned
          // with the exact centre of the map.
          IgnorePointer(
            child: Center(
              child: Transform.translate(
                offset: const Offset(0, -28),
                child: SizedBox(
                  width: 46,
                  height: 56,
                  child: CustomPaint(
                    painter: _LocationPinPainter(
                      color: _validLocation
                          ? AppTheme.green
                          : Colors.red.shade600,
                    ),
                  ),
                ),
              ),
            ),
          ),

          Positioned(top: 10, left: 10, right: 10, child: _buildMapStatus()),

          Positioned(right: 10, bottom: 28, child: _buildMapControls()),

          const Positioned(
            left: 5,
            bottom: 4,
            child: ColoredBox(
              color: Colors.white70,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Text(
                  '© OpenStreetMap contributors',
                  style: TextStyle(fontSize: 9, color: Colors.black87),
                ),
              ),
            ),
          ),

          if (!_mapReady)
            const Center(
              child: CircularProgressIndicator(color: AppTheme.green),
            ),
        ],
      ),
    );
  }

  Widget _buildMapStatus() {
    final valid = _validLocation;

    return Align(
      alignment: Alignment.topLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [
            BoxShadow(color: Color(0x14000000), blurRadius: 10),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              valid ? Icons.check_circle_outline : Icons.warning_amber_rounded,
              size: 17,
              color: valid ? AppTheme.greenDark : Colors.red.shade700,
            ),

            const SizedBox(width: 7),

            Flexible(
              child: Text(
                valid ? 'Inside service area' : 'Outside service area',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: valid ? AppTheme.greenDark : Colors.red.shade700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMapControls() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.allowCurrentLocation) ...[
          _mapControl(
            icon: Icons.my_location_rounded,
            tooltip: 'Use current location',
            loading: _locating,
            onPressed: _locating || !_mapReady ? null : _useCurrentLocation,
          ),

          const SizedBox(height: 7),
        ],

        _mapControl(
          icon: Icons.center_focus_strong_rounded,
          tooltip: 'Recenter campus',
          onPressed: _mapReady ? _resetToCampus : null,
        ),

        const SizedBox(height: 7),

        _mapControl(
          icon: Icons.add_rounded,
          tooltip: 'Zoom in',
          onPressed: _mapReady ? () => _changeZoom(1) : null,
        ),

        const SizedBox(height: 7),

        _mapControl(
          icon: Icons.remove_rounded,
          tooltip: 'Zoom out',
          onPressed: _mapReady ? () => _changeZoom(-1) : null,
        ),
      ],
    );
  }

  Widget _mapControl({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
    bool loading = false,
  }) {
    return Material(
      color: Colors.white,
      elevation: 2,
      borderRadius: BorderRadius.circular(13),
      child: SizedBox(
        width: 48,
        height: 48,
        child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          color: AppTheme.greenDark,
          icon: loading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.green,
                  ),
                )
              : Icon(icon, size: 22),
        ),
      ),
    );
  }

  // ============================================
  // LOCATION CONFIRMATION PANEL
  // ============================================

  Widget _buildConfirmationPanel() {
    final valid = _validLocation;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Move the map to adjust your location',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: AppTheme.secondaryText,
              fontWeight: FontWeight.w500,
            ),
          ),

          const SizedBox(height: 12),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: valid ? AppTheme.background : const Color(0xFFFFF1F1),
              borderRadius: BorderRadius.circular(17),
              border: Border.all(
                color: valid ? AppTheme.border : const Color(0xFFFFCCCC),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    Icons.location_on_rounded,
                    color: valid ? AppTheme.greenDark : Colors.red.shade700,
                    size: 25,
                  ),
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.allowCurrentLocation
                            ? 'Selected pickup location'
                            : 'Selected destination',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppTheme.secondaryText,
                        ),
                      ),

                      const SizedBox(height: 5),

                      Text(
                        valid
                            ? CampusLocationService.resolve(_selectedLocation)
                            : 'Move pin inside GNDU campus',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.heading,
                        ),
                      ),
                    ],
                  ),
                ),

                if (valid)
                  const Icon(
                    Icons.check_circle_rounded,
                    color: AppTheme.greenDark,
                    size: 22,
                  ),
              ],
            ),
          ),

          if (_locationError != null) ...[
            const SizedBox(height: 8),

            Text(
              _locationError!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Colors.red.shade700, fontSize: 12),
            ),
          ],

          const SizedBox(height: 12),

          SizedBox(
            width: double.infinity,
            height: 54,
            child: ElevatedButton(
              onPressed: _canConfirm ? _confirmLocation : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.green,
                foregroundColor: AppTheme.black,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              child: Text(
                _locating
                    ? 'Detecting your location...'
                    : widget.allowCurrentLocation
                    ? 'Confirm pickup location'
                    : 'Confirm destination',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================
// FIXED CENTRE PIN
// ============================================

class _LocationPinPainter extends CustomPainter {
  final Color color;

  const _LocationPinPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();

    canvas.scale(size.width / 46, size.height / 56);

    final path = Path()
      ..moveTo(23, 56)
      ..cubicTo(17, 46, 2, 34, 2, 22)
      ..cubicTo(2, 10, 11, 1, 23, 1)
      ..cubicTo(35, 1, 44, 10, 44, 22)
      ..cubicTo(44, 34, 29, 46, 23, 56)
      ..close();

    canvas.drawShadow(path, Colors.black, 4, true);

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );

    canvas.drawCircle(const Offset(23, 21), 7, Paint()..color = Colors.white);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LocationPinPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}

// ============================================
// LANDMARK SEARCH POPUP
// ============================================

class _CampusLandmarkSearch extends StatefulWidget {
  const _CampusLandmarkSearch();

  @override
  State<_CampusLandmarkSearch> createState() => _CampusLandmarkSearchState();
}

class _CampusLandmarkSearchState extends State<_CampusLandmarkSearch> {
  final TextEditingController _controller = TextEditingController();

  String _query = '';
  bool _closing = false;

  List<CampusLocation> get _results {
    final words = _query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty);

    return CampusLocationService.locations.where((location) {
      final searchable = '${location.name} ${location.category}'.toLowerCase();

      return words.every(searchable.contains);
    }).toList();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
        child: Column(
          children: [
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.border,
                borderRadius: BorderRadius.circular(10),
              ),
            ),

            const SizedBox(height: 10),

            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Search campus locations',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.heading,
                    ),
                  ),
                ),

                IconButton(
                  tooltip: 'Close search',
                  onPressed: () {
                    if (_closing) return;

                    _closing = true;
                    Navigator.pop(context);
                  },
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),

            const SizedBox(height: 10),

            TextField(
              controller: _controller,
              onChanged: (value) {
                setState(() {
                  _query = value;
                });
              },
              decoration: InputDecoration(
                hintText: 'Search GNDU landmarks',
                prefixIcon: const Icon(Icons.search, color: AppTheme.greenDark),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _controller.clear();

                          setState(() {
                            _query = '';
                          });
                        },
                        icon: const Icon(Icons.close),
                      ),
                filled: true,
                fillColor: AppTheme.background,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(15),
                  borderSide: const BorderSide(color: AppTheme.border),
                ),
              ),
            ),

            const SizedBox(height: 12),

            Expanded(
              child: results.isEmpty
                  ? const Center(
                      child: Text(
                        'No matching campus locations.',
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView.separated(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: results.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final location = results[index];

                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const CircleAvatar(
                            backgroundColor: AppTheme.background,
                            child: Icon(
                              Icons.location_on_outlined,
                              color: AppTheme.greenDark,
                            ),
                          ),
                          title: Text(
                            location.name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            location.category,
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () {
                            if (_closing) return;

                            _closing = true;

                            FocusScope.of(context).unfocus();

                            Navigator.pop(context, location);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
