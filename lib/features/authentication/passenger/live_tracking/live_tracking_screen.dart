import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/ride_id_formatter.dart';
import '../../../../models/tracking_model.dart';
import '../../../../services/tracking_service.dart';
import '../../../../services/campus_location_service.dart';
import '../../../../shared/widgets/veygo_empty_state.dart';
import '../../../../shared/widgets/veygo_loading.dart';

class LiveTrackingScreen extends StatefulWidget {
  final int rideId;

  const LiveTrackingScreen({super.key, required this.rideId});

  @override
  State<LiveTrackingScreen> createState() => _LiveTrackingScreenState();
}

class _LiveTrackingScreenState extends State<LiveTrackingScreen> {
  final TrackingService _trackingService = TrackingService();

  final MapController _mapController = MapController();

  late Future<TrackingModel> _trackingFuture;

  Timer? _refreshTimer;

  bool _refreshing = false;

  // INITIALIZE LIVE TRACKING

  @override
  void initState() {
    super.initState();

    _trackingFuture = _fetchTracking();

    // Automatically refresh driver location
    // every 10 seconds.

    _refreshTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _refreshTracking(),
    );
  }

  // FETCH DRIVER LOCATION FROM WORDPRESS

  Future<TrackingModel> _fetchTracking() {
    // Use the original numeric ride ID
    // for backend API requests.

    return _trackingService.getRideLocation(widget.rideId);
  }

  // AUTOMATIC LOCATION REFRESH

  Future<void> _refreshTracking() async {
    if (_refreshing || !mounted) return;

    _refreshing = true;

    final newFuture = _fetchTracking();

    setState(() {
      _trackingFuture = newFuture;
    });

    try {
      await newFuture;
    } catch (_) {
      // FutureBuilder handles request errors.
    } finally {
      _refreshing = false;
    }
  }

  // MANUAL LOCATION REFRESH

  Future<void> _manualRefresh() async {
    await _refreshTracking();
  }

  // VALIDATE GPS COORDINATES

  bool _hasValidCoordinates(TrackingModel tracking) {
    return tracking.hasCoordinates &&
        tracking.latitude.isFinite &&
        tracking.longitude.isFinite &&
        tracking.latitude >= -90 &&
        tracking.latitude <= 90 &&
        tracking.longitude >= -180 &&
        tracking.longitude <= 180 &&
        !(tracking.latitude == 0 && tracking.longitude == 0);
  }

  // CONVERT DRIVER GPS POSITION INTO PLACE NAME

  String _driverLocationName(TrackingModel tracking) {
    if (!_hasValidCoordinates(tracking)) {
      return 'Location unavailable';
    }

    return CampusLocationService.resolve(
      LatLng(tracking.latitude, tracking.longitude),
    );
  }

  // CLEAN UP SCREEN RESOURCES

  @override
  void dispose() {
    _refreshTimer?.cancel();

    _mapController.dispose();

    super.dispose();
  }

  // LIVE TRACKING SCREEN UI

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Track Ride '
          '${RideIdFormatter.format(widget.rideId)}',
        ),

        actions: [
          IconButton(
            tooltip: 'Refresh location',
            onPressed: _manualRefresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),

      body: FutureBuilder<TrackingModel>(
        future: _trackingFuture,

        builder: (context, snapshot) {
          // KEEP PREVIOUS MAP VISIBLE
          // WHILE NEW LOCATION IS LOADING

          if (snapshot.connectionState == ConnectionState.done &&
              snapshot.hasData &&
              !snapshot.hasError) {
            final tracking = snapshot.data!;

            // NO VALID DRIVER LOCATION

            if (!_hasValidCoordinates(tracking)) {
              return VeygoEmptyState(
                icon: Icons.location_searching,

                title: 'Waiting for driver location',

                message: tracking.active
                    ? 'The driver has not shared a location yet. '
                          'The app will check again automatically.'
                    : 'A driver location is not currently available for this ride.',

                onAction: _manualRefresh,
              );
            }

            // GPS COORDINATES ARE USED INTERNALLY
            // FOR THE LIVE MAP MARKER

            final driverPosition = LatLng(
              tracking.latitude,
              tracking.longitude,
            );

            final driverLocationName = _driverLocationName(tracking);

            return Column(
              children: [
                // LIVE DRIVER LOCATION MAP

                Expanded(
                  child: FlutterMap(
                    mapController: _mapController,

                    options: MapOptions(
                      initialCenter: driverPosition,
                      initialZoom: 17,
                      minZoom: 14,
                      maxZoom: 19,
                    ),

                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',

                        userAgentPackageName: 'in.myveygo.ride',
                      ),

                      // DRIVER VEHICLE MARKER
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: driverPosition,

                            width: 58,
                            height: 58,

                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.white,

                                shape: BoxShape.circle,

                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.15),

                                    blurRadius: 8,
                                  ),
                                ],
                              ),

                              child: const Icon(
                                Icons.directions_car_filled,

                                color: AppTheme.greenDark,

                                size: 36,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // DRIVER LOCATION INFORMATION PANEL
                Container(
                  width: double.infinity,

                  padding: const EdgeInsets.all(20),

                  decoration: const BoxDecoration(
                    color: Colors.white,

                    border: Border(top: BorderSide(color: AppTheme.border)),
                  ),

                  child: SafeArea(
                    top: false,

                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,

                      mainAxisSize: MainAxisSize.min,

                      children: [
                        const Text(
                          'Driver location',

                          style: TextStyle(
                            fontSize: 18,

                            fontWeight: FontWeight.w800,

                            color: AppTheme.heading,
                          ),
                        ),

                        const SizedBox(height: 14),

                        // DISPLAY READABLE PLACE NAME
                        // INSTEAD OF RAW COORDINATES
                        Container(
                          width: double.infinity,

                          padding: const EdgeInsets.all(14),

                          decoration: BoxDecoration(
                            color: const Color(0xFFEFFAF3),

                            borderRadius: BorderRadius.circular(12),
                          ),

                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,

                            children: [
                              const Icon(
                                Icons.location_on,

                                color: AppTheme.greenDark,

                                size: 27,
                              ),

                              const SizedBox(width: 10),

                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,

                                  children: [
                                    Text(
                                      tracking.active && !tracking.stale
                                          ? 'Current location'
                                          : 'Last known location',

                                      style: const TextStyle(
                                        fontSize: 12,

                                        color: AppTheme.secondaryText,
                                      ),
                                    ),

                                    const SizedBox(height: 5),

                                    Text(
                                      driverLocationName,

                                      style: const TextStyle(
                                        fontSize: 16,

                                        fontWeight: FontWeight.w800,

                                        color: AppTheme.heading,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 12),

                        // LOCATION TIMESTAMP
                        Text(
                          tracking.updatedAt == null
                              ? 'Location timestamp not provided'
                              : 'Last updated: ${tracking.updatedAt}',

                          style: const TextStyle(
                            fontSize: 12,

                            color: AppTheme.secondaryText,
                          ),
                        ),

                        const SizedBox(height: 10),

                        // TRACKING STATUS
                        if (!tracking.active)
                          const Row(
                            crossAxisAlignment: CrossAxisAlignment.start,

                            children: [
                              Icon(
                                Icons.location_off_outlined,

                                color: AppTheme.secondaryText,

                                size: 19,
                              ),

                              SizedBox(width: 7),

                              Expanded(
                                child: Text(
                                  'Live tracking is no longer active for this ride.',

                                  style: TextStyle(
                                    color: AppTheme.secondaryText,

                                    fontSize: 12,

                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          )
                        // STALE LOCATION WARNING
                        else if (tracking.stale ||
                            snapshot.connectionState == ConnectionState.waiting)
                          const Row(
                            crossAxisAlignment: CrossAxisAlignment.start,

                            children: [
                              Icon(
                                Icons.warning_amber_rounded,

                                color: Colors.orange,

                                size: 19,
                              ),

                              SizedBox(width: 7),

                              Expanded(
                                child: Text(
                                  'This location may be outdated. '
                                  'Waiting for the next driver update.',

                                  style: TextStyle(
                                    color: Colors.orange,

                                    fontSize: 12,

                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          )
                        // LOCATION IS UP TO DATE
                        else
                          const Row(
                            children: [
                              Icon(
                                Icons.check_circle,

                                color: AppTheme.greenDark,

                                size: 18,
                              ),

                              SizedBox(width: 7),

                              Expanded(
                                child: Text(
                                  'Location is up to date',

                                  style: TextStyle(
                                    color: AppTheme.greenDark,

                                    fontSize: 12,

                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),

                        const SizedBox(height: 14),

                        // MANUAL REFRESH BUTTON
                        SizedBox(
                          width: double.infinity,

                          child: OutlinedButton.icon(
                            onPressed: _manualRefresh,

                            icon: const Icon(Icons.refresh),

                            label: const Text('Refresh location'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          }

          // API OR CONNECTION ERROR

          if (snapshot.hasError) {
            return VeygoEmptyState(
              icon: Icons.location_off_outlined,

              title: 'Location unavailable',

              message: snapshot.error.toString(),

              onAction: _manualRefresh,
            );
          }

          // INITIAL LOADING STATE

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const VeygoLoading(
              message: 'Getting latest ride location...',
            );
          }

          // WAITING FOR FIRST DRIVER LOCATION

          return VeygoEmptyState(
            icon: Icons.location_searching,

            title: 'Waiting for driver location',

            message: 'No location information has been received yet.',

            onAction: _manualRefresh,
          );
        },
      ),
    );
  }
}
