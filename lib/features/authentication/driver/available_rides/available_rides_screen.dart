import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../models/ride_model.dart';
import '../../../../services/driver_service.dart';
import '../../../../services/campus_location_service.dart';

class AvailableRidesScreen extends StatefulWidget {
  const AvailableRidesScreen({super.key});

  @override
  State<AvailableRidesScreen> createState() => _AvailableRidesScreenState();
}

class _AvailableRidesScreenState extends State<AvailableRidesScreen> {
  final _driverService = DriverService();

  late Future<List<RideModel>> _ridesFuture;

  int? _acceptingRideId;

  @override
  void initState() {
    super.initState();
    _loadRides();
  }

  // LOAD AVAILABLE RIDES

  void _loadRides() {
    _ridesFuture = _driverService.getAvailableRides();
  }

  // REFRESH AVAILABLE RIDES

  Future<void> _refresh() async {
    setState(_loadRides);
    await _ridesFuture;
  }

  // ACCEPT A RIDE

  Future<void> _acceptRide(RideModel ride) async {
    if (_acceptingRideId != null) return;

    setState(() {
      _acceptingRideId = ride.id;
    });

    try {
      // Use the original numeric ID for API requests.

      await _driverService.acceptRide(ride.id);

      if (!mounted) return;

      final acceptedRide = RideModel(
        id: ride.id,
        pickup: CampusLocationService.cleanLabel(ride.pickup),
        drop: CampusLocationService.cleanLabel(ride.drop),
        vehicle: ride.vehicle,
        passengers: ride.passengers,
        status: 'accepted',
        estimatedFare: ride.estimatedFare,
        finalFare: ride.finalFare,
        distanceKm: ride.distanceKm,
        bookingTime: ride.bookingTime,
        scheduledTime: ride.scheduledTime,
        driverId: ride.driverId,
        driverName: ride.driverName,
      );

      await context.push('/driver-active-ride', extra: acceptedRide);

      if (!mounted) return;

      await _refresh();
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _acceptingRideId = null;
        });
      }
    }
  }

  // AVAILABLE RIDES SCREEN

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Available Rides'),
        actions: [
          IconButton(
            tooltip: 'Refresh rides',
            onPressed: _acceptingRideId != null ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<List<RideModel>>(
          future: _ridesFuture,
          builder: (context, snapshot) {
            // LOADING STATE

            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(
                child: CircularProgressIndicator(color: AppTheme.green),
              );
            }

            // ERROR STATE

            if (snapshot.hasError) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const SizedBox(height: 130),

                  const Center(
                    child: Icon(
                      Icons.cloud_off_outlined,
                      size: 50,
                      color: AppTheme.secondaryText,
                    ),
                  ),

                  const SizedBox(height: 16),

                  const Center(child: Text('Unable to load available rides.')),

                  Center(
                    child: TextButton(
                      onPressed: _refresh,
                      child: const Text('Try again'),
                    ),
                  ),
                ],
              );
            }

            final rides = snapshot.data ?? [];

            // NO AVAILABLE RIDES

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
                      'No rides available',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.heading,
                      ),
                    ),
                  ),

                  SizedBox(height: 8),

                  Center(
                    child: Text(
                      'Pull down to refresh and check again.',
                      style: TextStyle(color: AppTheme.secondaryText),
                    ),
                  ),
                ],
              );
            }

            // AVAILABLE RIDES LIST

            return ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(18),
              itemCount: rides.length,
              separatorBuilder: (_, index) => const SizedBox(height: 14),
              itemBuilder: (context, index) {
                final ride = rides[index];

                final isAccepting = _acceptingRideId == ride.id;

                return Container(
                  padding: const EdgeInsets.all(17),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // BRANDED RIDE ID AND VEHICLE

                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Ride ${ride.displayId}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: AppTheme.heading,
                              ),
                            ),
                          ),

                          Text(
                            ride.vehicle.toUpperCase(),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: AppTheme.greenDark,
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 17),

                      // PICKUP PLACE NAME
                      _RidePoint(
                        icon: Icons.radio_button_checked,
                        label: 'Pickup',
                        value: CampusLocationService.cleanLabel(ride.pickup),
                      ),

                      const SizedBox(height: 12),

                      // DESTINATION PLACE NAME
                      _RidePoint(
                        icon: Icons.location_on_outlined,
                        label: 'Destination',
                        value: CampusLocationService.cleanLabel(ride.drop),
                      ),

                      // SCHEDULED PICKUP INFORMATION
                      if (ride.scheduledTime != null &&
                          ride.scheduledTime!.trim().isNotEmpty) ...[
                        const SizedBox(height: 12),

                        _RidePoint(
                          icon: Icons.schedule,
                          label: 'Scheduled pickup',
                          value: ride.scheduledTime!,
                        ),
                      ],

                      const Divider(height: 26),

                      // PASSENGER COUNT AND FARE
                      Row(
                        children: [
                          const Icon(
                            Icons.people_outline,
                            color: AppTheme.secondaryText,
                            size: 18,
                          ),

                          const SizedBox(width: 6),

                          Text('${ride.passengers} passenger(s)'),

                          const Spacer(),

                          Text(
                            '₹${ride.estimatedFare.toStringAsFixed(0)}',
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                              color: AppTheme.greenDark,
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 16),

                      // ACCEPT RIDE BUTTON
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: _acceptingRideId != null
                              ? null
                              : () => _acceptRide(ride),
                          child: isAccepting
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text('Accept Ride'),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

// PICKUP AND DESTINATION DETAIL WIDGET

class _RidePoint extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _RidePoint({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 19, color: AppTheme.greenDark),

        const SizedBox(width: 10),

        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: AppTheme.secondaryText,
                  fontSize: 12,
                ),
              ),

              const SizedBox(height: 3),

              Text(
                value,
                style: const TextStyle(
                  color: AppTheme.heading,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
