import 'package:flutter/material.dart';

import '../../core/design/veygo_responsive.dart';

import '../../core/theme/app_theme.dart';
import 'role_selection_screen.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Scaffold(
      backgroundColor: AppTheme.white,
      body: VeygoResponsiveSafeArea(
        maxWidth: VeygoResponsive.formMaxWidth,
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 25),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 30),

                // VEYGO LOGO
                Image.asset(
                  'assets/images/veygo_wordmark.png',
                  width: 155,
                  height: 55,
                  fit: BoxFit.contain,
                  alignment: Alignment.centerLeft,
                ),

                const SizedBox(height: 35),

                // CAMPUS LABEL
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAF9EF),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: const Text(
                    'GNDU CAMPUS MOBILITY',
                    style: TextStyle(
                      color: AppTheme.greenDark,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),

                const SizedBox(height: 23),

                // MAIN HEADING
                const Text(
                  'Move freely.\nRide with Veygo.',
                  style: TextStyle(
                    color: AppTheme.heading,
                    fontSize: 34,
                    height: 1.13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.2,
                  ),
                ),

                const SizedBox(height: 17),

                const Text(
                  'Move around GNDU campus with ease. '
                  'Book a bike, auto or car in just a few taps.',
                  style: TextStyle(
                    color: AppTheme.secondaryText,
                    fontSize: 15,
                    height: 1.65,
                  ),
                ),

                const SizedBox(height: 25),

                // CAMPUS BOOKING IMAGE
                Container(
                  width: double.infinity,
                  height: (size.height * 0.29).clamp(160.0, 300.0).toDouble(),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF2FAF5),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image.asset(
                    'assets/images/veygo_campus_booking.png',
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) {
                      return const Center(
                        child: Icon(
                          Icons.directions_car_rounded,
                          size: 95,
                          color: AppTheme.green,
                        ),
                      );
                    },
                  ),
                ),

                const SizedBox(height: 25),

                // VEHICLE OPTIONS
                Row(
                  children: [
                    _vehicleOption(Icons.two_wheeler_rounded, 'Bike'),
                    const SizedBox(width: 10),
                    _vehicleOption(Icons.electric_rickshaw_rounded, 'Auto'),
                    const SizedBox(width: 10),
                    _vehicleOption(Icons.directions_car_rounded, 'Car'),
                  ],
                ),

                const SizedBox(height: 28),

                // GET STARTED BUTTON
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const RoleSelectionScreen(),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.green,
                      foregroundColor: AppTheme.black,
                      minimumSize: const Size(0, 56),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 16,
                      ),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            'Get Started',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        SizedBox(width: 10),
                        Icon(Icons.arrow_forward_rounded),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 19),

                // FOOTER
                const Center(
                  child: Text(
                    'Designed for the GNDU campus community.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppTheme.secondaryText,
                      fontSize: 11,
                    ),
                  ),
                ),

                const SizedBox(height: 25),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _vehicleOption(IconData icon, String label) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          color: const Color(0xFFF4F8F5),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.border),
        ),
        child: Column(
          children: [
            Icon(icon, color: AppTheme.greenDark, size: 25),
            const SizedBox(height: 5),
            Text(
              label,
              style: const TextStyle(
                color: AppTheme.heading,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
