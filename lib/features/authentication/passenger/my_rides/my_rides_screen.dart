import 'package:veygo_ride/core/widgets/veygo_states.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../models/ride_model.dart';
import '../../../../services/booking_service.dart';
import '../../../ride_history/widgets/ride_history_card.dart';
import '../live_tracking/live_tracking_screen.dart';
import 'ride_status_screen.dart';
import '../passenger_footer.dart';
import 'driver_map_preview.dart';

import 'package:go_router/go_router.dart';

class MyRidesScreen extends StatefulWidget {
  const MyRidesScreen({super.key});

  @override
  State<MyRidesScreen> createState() => _MyRidesScreenState();
}

class _MyRidesScreenState extends State<MyRidesScreen> {
  final BookingService _bookingService = BookingService();

  late Future<List<RideModel>> _ridesFuture;
  String _filter = 'All';

  @override
  void initState() {
    super.initState();
    _loadRides();
  }

  // LOAD PASSENGER BOOKINGS

  void _loadRides() {
    _ridesFuture = _bookingService.getMyBookings();
  }

  Future<void> _refresh() async {
    setState(_loadRides);
    try {
      await _ridesFuture;
    } catch (_) {}
  }

  // CHECK WHETHER LIVE TRACKING IS AVAILABLE

  bool _isTrackable(String status) {
    return {
      'accepted',
      'arriving',
      'in_progress',
      'ongoing',
      'started',
    }.contains(status.toLowerCase().trim());
  }

  // OPEN PASSENGER LIVE TRACKING

  void _openTracking(RideModel ride) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => LiveTrackingScreen(rideId: ride.id)),
    );
  }

  // MAIN SCREEN

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      bottomNavigationBar: const PassengerFooter(index: 2),
      appBar: AppBar(
        title: const Text('My Rides'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/passenger-home');
            }
          },
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'All', label: Text('All')),
                ButtonSegment(value: 'Active', label: Text('Active')),
                ButtonSegment(value: 'History', label: Text('History')),
              ],
              selected: {_filter},
              onSelectionChanged: (v) => setState(() => _filter = v.first),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: FutureBuilder<List<RideModel>>(
                future: _ridesFuture,
                builder: (context, snapshot) {
                  // LOADING STATE

                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const VeygoLoadingState();
                  }

                  // ERROR STATE

                  if (snapshot.hasError) {
                    return ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        const SizedBox(height: 130),

                        const Icon(
                          Icons.cloud_off_outlined,
                          size: 55,
                          color: AppTheme.secondaryText,
                        ),

                        const SizedBox(height: 15),

                        const Center(child: Text('Unable to load your rides.')),

                        Center(
                          child: TextButton(
                            onPressed: _refresh,
                            child: const Text('Try again'),
                          ),
                        ),
                      ],
                    );
                  }

                  final all = [...?snapshot.data]
                    ..sort((a, b) => b.id.compareTo(a.id));
                  final rides = all.where((r) {
                    final terminal = [
                      'completed',
                      'cancelled',
                      'declined',
                    ].contains(r.status.toLowerCase().trim());
                    return _filter == 'All' ||
                        (_filter == 'History' ? terminal : !terminal);
                  }).toList();

                  // EMPTY BOOKING STATE

                  if (rides.isEmpty) {
                    return ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [
                        SizedBox(height: 140),

                        Icon(
                          Icons.directions_car_outlined,
                          size: 60,
                          color: AppTheme.secondaryText,
                        ),

                        SizedBox(height: 16),

                        Center(
                          child: Text(
                            'No rides yet',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.heading,
                            ),
                          ),
                        ),

                        SizedBox(height: 7),

                        Center(
                          child: Text(
                            'Your bookings will appear here.',
                            style: TextStyle(color: AppTheme.secondaryText),
                          ),
                        ),
                      ],
                    );
                  }

                  // PASSENGER RIDE LIST

                  return ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(18),
                    itemCount: rides.length,
                    separatorBuilder: (_, index) => const SizedBox(height: 13),
                    itemBuilder: (context, index) {
                      final ride = rides[index];

                      final status = ride.status.toLowerCase().trim();

                      final canTrack = _isTrackable(status);

                      return RideHistoryCard(
                        key: ValueKey(ride.id),
                        ride: ride,
                        livePreview: canTrack
                            ? DriverMapPreview(
                                key: ValueKey(ride.id),
                                rideId: ride.id,
                              )
                            : null,
                        onViewDetails: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => RideStatusScreen(ride: ride),
                            ),
                          );

                          if (mounted) {
                            await _refresh();
                          }
                        },
                        onTrackDriver: canTrack
                            ? () => _openTracking(ride)
                            : null,
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
