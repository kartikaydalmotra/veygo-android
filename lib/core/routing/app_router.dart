import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'app_route_observer.dart';

// Models
import '../../models/ride_model.dart';

// Authentication screens
import '../../features/authentication/welcome_screen.dart';
import '../../features/authentication/role_selection_screen.dart';
import '../../features/authentication/passenger_login_screen.dart';
import '../../features/authentication/passenger_register_screen.dart';
import '../../features/authentication/driver_login_screen.dart';
import '../../features/authentication/driver_register_screen.dart';

// Passenger screens
import '../../features/authentication/passenger/account/passenger_account_screen.dart';
import '../../features/authentication/passenger/home/passenger_home_screen.dart';
import '../../features/authentication/passenger/booking/booking_screen.dart';
import '../../features/authentication/passenger/my_rides/my_rides_screen.dart';

// Driver screens
import '../../features/authentication/driver/dashboard/driver_dashboard_screen.dart';
import '../../features/authentication/driver/available_rides/available_rides_screen.dart';
import '../../features/authentication/driver/active_ride/active_ride_screen.dart';
import '../../features/authentication/driver/earnings/earnings_screen.dart';

CustomTransitionPage<void> _authPage(
  GoRouterState state,
  Widget child, {
  bool welcome = false,
}) => CustomTransitionPage<void>(
  key: state.pageKey,
  child: child,
  transitionDuration: const Duration(milliseconds: 280),
  reverseTransitionDuration: const Duration(milliseconds: 220),
  transitionsBuilder: (context, animation, secondaryAnimation, child) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final curved = animation.drive(CurveTween(curve: Curves.easeOutCubic));
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: curved.drive(
          Tween<Offset>(
            begin: welcome ? const Offset(0, 0.025) : const Offset(0.045, 0),
            end: Offset.zero,
          ),
        ),
        child: child,
      ),
    );
  },
);

final GoRouter appRouter = GoRouter(
  initialLocation: '/',
  observers: [appRouteObserver],

  routes: [
    // Welcome screen
    GoRoute(
      path: '/',
      pageBuilder: (context, state) => _authPage(state, const WelcomeScreen()),
    ),

    // Role selection
    GoRoute(
      path: '/role-selection',
      pageBuilder: (context, state) =>
          _authPage(state, const RoleSelectionScreen(), welcome: true),
    ),

    // Passenger authentication
    GoRoute(
      path: '/passenger-login',
      pageBuilder: (context, state) =>
          _authPage(state, const PassengerLoginScreen()),
    ),
    GoRoute(
      path: '/passenger-register',
      pageBuilder: (context, state) =>
          _authPage(state, const PassengerRegisterScreen()),
    ),

    // Driver authentication
    GoRoute(
      path: '/driver-login',
      pageBuilder: (context, state) =>
          _authPage(state, const DriverLoginScreen()),
    ),
    GoRoute(
      path: '/driver-register',
      pageBuilder: (context, state) =>
          _authPage(state, const DriverRegisterScreen()),
    ),

    GoRoute(
      path: '/passenger-account',
      builder: (context, state) => const PassengerAccountScreen(),
    ),
    // Passenger section
    GoRoute(
      path: '/passenger-home',
      builder: (context, state) => const PassengerHomeScreen(),
    ),
    GoRoute(
      path: '/passenger-booking',
      builder: (context, state) => BookingScreen(
        initialVehicle: state.uri.queryParameters['vehicle'] ?? 'bike',
        scheduled: state.uri.queryParameters['scheduled'] == 'true',
        choosePickup: state.uri.queryParameters['location'] == 'pickup'
            ? true
            : state.uri.queryParameters['location'] == 'drop'
            ? false
            : null,
      ),
    ),
    GoRoute(
      path: '/passenger-rides',
      builder: (context, state) => const MyRidesScreen(),
    ),

    // Driver section
    GoRoute(
      path: '/driver-dashboard',
      builder: (context, state) => const DriverDashboardScreen(),
    ),
    GoRoute(
      path: '/driver-available-rides',
      builder: (context, state) => const AvailableRidesScreen(),
    ),
    GoRoute(
      path: '/driver-active-ride',
      builder: (context, state) {
        final extra = state.extra;

        if (extra is! RideModel) {
          return const Scaffold(
            body: Center(child: Text('Ride information is missing.')),
          );
        }

        return ActiveRideScreen(ride: extra);
      },
    ),
    GoRoute(
      path: '/driver-earnings',
      builder: (context, state) => const EarningsScreen(),
    ),
  ],
);
