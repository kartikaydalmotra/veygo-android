import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

class LocationPermissionGate extends StatefulWidget {
  final Widget child;

  const LocationPermissionGate({super.key, required this.child});

  @override
  State<LocationPermissionGate> createState() => _LocationPermissionGateState();
}

class _LocationPermissionGateState extends State<LocationPermissionGate>
    with WidgetsBindingObserver {
  bool _checking = true;
  bool _locationAllowed = false;
  bool _openingSettings = false;
  String _message =
      'Veygo Ride requires location access to provide safe campus rides.';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkLocation();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkLocation();
    }
  }

  Future<void> _checkLocation() async {
    if (!mounted) return;

    setState(() => _checking = true);

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();

      final permission = await Geolocator.checkPermission();

      final permissionGranted =
          permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always;

      if (!mounted) return;

      setState(() {
        _locationAllowed = serviceEnabled && permissionGranted;

        if (!serviceEnabled) {
          _message = 'Please turn on Location Services on your device to use Veygo Ride.';
        } else if (permission == LocationPermission.deniedForever) {
          _message = 'Location permission is permanently denied. Enable it in your app settings to continue.';
        } else if (!permissionGranted) {
          _message = 'Location permission is required for both passengers and drivers.';
        } else {
          _message = 'Location access is enabled.';
        }
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _locationAllowed = false;
        _message = 'Unable to verify location access. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _checking = false);
      }
    }
  }

  Future<void> _enableLocation() async {
    if (_openingSettings) return;

    setState(() => _openingSettings = true);

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) {
        await Geolocator.openLocationSettings();
      } else {
        LocationPermission permission = await Geolocator.checkPermission();

        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }

        if (permission == LocationPermission.deniedForever) {
          await Geolocator.openAppSettings();
        }
      }

      await Future<void>.delayed(const Duration(milliseconds: 500));

      await _checkLocation();
    } catch (error) {
      if (mounted) {
        setState(() {
          _message = 'Could not open location settings. Please enable location manually.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _openingSettings = false);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_locationAllowed) {
      return widget.child;
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF7FAF8),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(26),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  height: 110,
                  width: 110,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE4F8EC),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: const Icon(
                    Icons.location_on_rounded,
                    size: 58,
                    color: Color(0xFF02CA51),
                  ),
                ),
                const SizedBox(height: 30),
                const Text(
                  'Location Access Required',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF15251B),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Veygo Ride is a campus ride-booking app. '
                  'Location access is required for passengers '
                  'to select nearby pickup points and for drivers '
                  'to share their live ride location.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.6,
                    color: Color(0xFF647067),
                  ),
                ),
                const SizedBox(height: 22),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _LocationReason(
                        icon: Icons.person_pin_circle,
                        text: 'Passenger pickup location',
                      ),
                      SizedBox(height: 14),
                      _LocationReason(
                        icon: Icons.directions_car,
                        text: 'Driver live location sharing',
                      ),
                      SizedBox(height: 14),
                      _LocationReason(
                        icon: Icons.map_outlined,
                        text: 'Campus ride navigation',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  _message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFF647067),
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton(
                    onPressed: _checking || _openingSettings
                        ? null
                        : _enableLocation,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF02CA51),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15),
                      ),
                    ),
                    child: _checking || _openingSettings
                        ? const SizedBox(
                            height: 22,
                            width: 22,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : const Text(
                            'Enable Location',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: _checking ? null : _checkLocation,
                  child: const Text('Check Again'),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Location access is required to continue using Veygo Ride.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: Color(0xFF89948D)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LocationReason extends StatelessWidget {
  final IconData icon;
  final String text;

  const _LocationReason({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: const Color(0xFF02CA51), size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Color(0xFF26372D),
            ),
          ),
        ),
      ],
    );
  }
}
