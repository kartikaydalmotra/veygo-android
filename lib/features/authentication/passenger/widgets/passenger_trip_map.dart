import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_theme.dart';

class PassengerTripMap extends StatelessWidget {
  final LatLng? pickup;
  final LatLng? destination;
  final double height;
  final bool edgeToEdge;

  const PassengerTripMap({
    super.key,
    this.pickup,
    this.destination,
    this.height = 260,
    this.edgeToEdge = false,
  });

  @override
  Widget build(BuildContext context) {
    final map = FlutterMap(
      options: MapOptions(
        initialCenter: pickup ?? destination ?? const LatLng(31.638, 74.820),
        initialZoom: 15,
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.example.veygo_ride',
        ),
        MarkerLayer(
          markers: [
            if (pickup != null)
              Marker(
                point: pickup!,
                width: 48,
                height: 48,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppTheme.green, width: 2),
                  ),
                  child: const Icon(
                    Icons.my_location,
                    color: AppTheme.greenDark,
                    size: 28,
                  ),
                ),
              ),
            if (destination != null)
              Marker(
                point: destination!,
                width: 44,
                height: 44,
                child: const CircleAvatar(
                  backgroundColor: AppTheme.heading,
                  child: Icon(Icons.location_on, color: Colors.white, size: 27),
                ),
              ),
          ],
        ),
      ],
    );

    const attribution = Text(
      '\u00A9 OpenStreetMap contributors',
      style: TextStyle(fontSize: 10, color: AppTheme.heading),
    );

    if (edgeToEdge) {
      return SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            map,
            Positioned(
              bottom: 8,
              left: 8,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  color: const Color(0xEFFFFFFF),
                  child: attribution,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: height,
          child: ClipRRect(borderRadius: BorderRadius.circular(20), child: map),
        ),
        attribution,
      ],
    );
  }
}
