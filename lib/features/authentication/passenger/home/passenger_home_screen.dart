import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../../../core/design/veygo_responsive.dart';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/network/api_client.dart';
import '../../../../models/user_model.dart';
import '../../../../models/ride_model.dart';
import '../../../../services/auth_service.dart';
import '../../../../services/booking_service.dart';

import '../widgets/nearby_drivers_map.dart';
import '../my_rides/ride_status_screen.dart';

class PassengerHomeScreen extends StatefulWidget {
  const PassengerHomeScreen({super.key});

  @override
  State<PassengerHomeScreen> createState() => _PassengerHomeScreenState();
}

class _PassengerHomeScreenState extends State<PassengerHomeScreen>
    with WidgetsBindingObserver {
  final AuthService _authService = AuthService();
  final BookingService _bookingService = BookingService();
  final ApiClient _api = ApiClient.instance;

  UserModel? _user;
  RideModel? _activeRide;

  bool _loading = true;
  bool _refreshing = false;
  bool _navigating = false;
  bool _foreground = true;

  String? _error;

  int _requestGeneration = 0;
  late final int _authenticationGeneration;

  static const _activeStatuses = {
    'pending',
    'accepted',
    'arriving',
    'in_progress',
    'confirmed',
    'scheduled',
  };

  // ============================================
  // INITIALIZATION
  // ============================================

  @override
  void initState() {
    super.initState();

    _authenticationGeneration = _api.authenticationGeneration;

    final lifecycle = WidgetsBinding.instance.lifecycleState;

    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;

    WidgetsBinding.instance.addObserver(this);

    _loadDashboard();
  }

  @override
  void dispose() {
    _requestGeneration++;

    WidgetsBinding.instance.removeObserver(this);

    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;

    setState(() {
      _foreground = state == AppLifecycleState.resumed;
    });

    if (_foreground && !_navigating) {
      _loadDashboard();
    }
  }

  // ============================================
  // AUTHENTICATION
  // ============================================

  bool get _hasCurrentAuthentication =>
      _api.isAuthenticationCurrent(_authenticationGeneration);

  bool get _canNavigate =>
      mounted && _hasCurrentAuthentication && _user != null && !_navigating;

  bool get _mapEnabled =>
      _hasCurrentAuthentication && _user != null && _foreground && !_navigating;

  bool _isCurrentRequest(int request) {
    return mounted &&
        request == _requestGeneration &&
        _hasCurrentAuthentication;
  }

  // ============================================
  // LOAD DASHBOARD
  // ============================================

  Future<void> _loadDashboard() async {
    if (!mounted || _refreshing) return;

    if (!_hasCurrentAuthentication) {
      context.go('/role-selection');
      return;
    }

    final request = ++_requestGeneration;

    setState(() {
      _refreshing = true;
      _error = null;
      _activeRide = null;
    });

    try {
      final user = await _authService.getCurrentUser();

      if (!_isCurrentRequest(request)) return;

      if (user.role.trim().toLowerCase() != 'passenger') {
        if (!mounted) return;

        context.go('/role-selection');
        return;
      }

      setState(() {
        _user = user;
      });

      final rides = await _bookingService.getMyBookings();

      if (!_isCurrentRequest(request)) return;

      final activeRides = rides.where((ride) {
        return ride.id > 0 &&
            _activeStatuses.contains(ride.status.trim().toLowerCase());
      }).toList();

      activeRides.sort((a, b) {
        final aAssigned = a.driverId != null && a.driverId! > 0;

        final bAssigned = b.driverId != null && b.driverId! > 0;

        if (aAssigned != bAssigned) {
          return aAssigned ? -1 : 1;
        }

        return b.id.compareTo(a.id);
      });

      setState(() {
        _activeRide = activeRides.isEmpty ? null : activeRides.first;
      });
    } catch (_) {
      if (_isCurrentRequest(request)) {
        setState(() {
          _error = 'Unable to refresh your dashboard.';
        });
      }
    } finally {
      if (mounted && request == _requestGeneration) {
        setState(() {
          _loading = false;
          _refreshing = false;

          if (!_hasCurrentAuthentication) {
            _user = null;
            _activeRide = null;
          }
        });

        if (!_hasCurrentAuthentication) {
          context.go('/role-selection');
        }
      }
    }
  }

  // ============================================
  // PASSENGER INFORMATION
  // ============================================

  String get _firstName {
    final name = _user?.name.trim() ?? '';

    if (name.isEmpty) return 'there';

    return name.split(RegExp(r'\s+')).first;
  }

  String get _initial {
    final name = _user?.name.trim() ?? '';

    if (name.isEmpty) return 'V';

    return String.fromCharCode(name.runes.first).toUpperCase();
  }

  String get _greeting {
    final hour = DateTime.now().hour;

    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';

    return 'Good evening';
  }

  // ============================================
  // SAFE NAVIGATION
  // ============================================

  Future<void> _navigate(Future<void> Function() action) async {
    if (!_canNavigate) return;

    setState(() {
      _navigating = true;
    });

    try {
      await action();
    } catch (_) {
      if (mounted && _hasCurrentAuthentication) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to open this page. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _navigating = false;
        });

        if (!_hasCurrentAuthentication) {
          context.go('/role-selection');
        } else {
          await _loadDashboard();
        }
      }
    }
  }

  Future<void> _openBooking({
    String vehicle = 'bike',
    bool scheduled = false,
    String? location,
  }) async {
    await _navigate(() async {
      final route = Uri(
        path: '/passenger-booking',
        queryParameters: {
          'vehicle': vehicle,
          'scheduled': '$scheduled',
          'location': ?location,
        },
      ).toString();

      await context.push(route);
    });
  }

  Future<void> _openRides() async {
    await _navigate(() async {
      await context.push('/passenger-rides');
    });
  }

  Future<void> _openAccount() async {
    await _navigate(() async {
      await context.push('/passenger-account');
    });
  }

  Future<void> _openRideDetails(RideModel ride) async {
    await _navigate(() async {
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(builder: (_) => RideStatusScreen(ride: ride)),
      );
    });
  }

  // ============================================
  // MAIN SCREEN
  // ============================================

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: AppTheme.white,
        body: SafeArea(
          top: false,
          bottom: false,
          child: RefreshIndicator(
            color: AppTheme.green,
            onRefresh: _loadDashboard,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(child: _buildMapAndBooking()),

                if (_loading || _refreshing)
                  const SliverToBoxAdapter(
                    child: LinearProgressIndicator(
                      minHeight: 2,
                      color: AppTheme.green,
                      backgroundColor: AppTheme.border,
                    ),
                  ),

                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_error != null) ...[
                          _buildErrorCard(),
                          const SizedBox(height: 10),
                        ],

                        if (_activeRide != null &&
                            _hasCurrentAuthentication) ...[
                          _buildActiveRide(_activeRide!),
                          const SizedBox(height: 12),
                        ],

                        Expanded(child: _buildBookingCard()),
                      ],
                    ),
                  ),
                ),

                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 24, 12, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _sectionHeading(
                          'Choose your ride',
                          'Travel your way around campus',
                        ),

                        const SizedBox(height: 12),

                        _buildVehicles(),

                        const SizedBox(height: 20),

                        _buildBookingActions(),

                        const SizedBox(height: 24),

                        _buildCampusCard(),

                        const SizedBox(height: 24),

                        _sectionHeading('Quick access', null),

                        const SizedBox(height: 12),

                        _buildActionTile(
                          icon: Icons.receipt_long_outlined,
                          title: 'My rides',
                          subtitle: 'Current and previous bookings',
                          onTap: _canNavigate ? _openRides : null,
                        ),

                        const SizedBox(height: 10),

                        _buildActionTile(
                          icon: Icons.person_outline,
                          title: 'My account',
                          subtitle: 'Profile, preferences and support',
                          onTap: _canNavigate ? _openAccount : null,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: _buildNavigation(),
      ),
    );
  }

  // ============================================
  // HEADER
  // ============================================

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 5),
      child: Row(
        children: [
          const SizedBox(width: 44, height: 44),

          const Spacer(),

          const Text.rich(
            TextSpan(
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
            style: TextStyle(
              fontSize: 29,
              fontWeight: FontWeight.w900,
              letterSpacing: -1.5,
            ),
          ),

          const Spacer(),

          Material(
            color: AppTheme.background,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _canNavigate ? _openAccount : null,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: Text(
                    _hasCurrentAuthentication ? _initial : 'V',
                    semanticsLabel: 'Open account',
                    style: const TextStyle(
                      color: AppTheme.greenDark,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================
  // GREETING
  // ============================================

  Widget _buildGreeting() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$_greeting, ${_hasCurrentAuthentication ? _firstName : 'there'}.',
          style: const TextStyle(
            color: AppTheme.heading,
            fontSize: 22,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 2),
        const Text(
          'Your campus. Your ride.',
          style: TextStyle(color: AppTheme.secondaryText, fontSize: 14),
        ),
      ],
    );
  }

  // ============================================
  // LIVE MAP
  // ============================================

  Widget _buildMapAndBooking() {
    final topInset = MediaQuery.viewPaddingOf(context).top;
    final largeText = VeygoResponsive.hasLargeText(context);
    final screenHeight = MediaQuery.sizeOf(context).height;
    final shortScreen = screenHeight < 600;
    final mapHeight = (screenHeight * (largeText || shortScreen ? 0.48 : 0.60))
        .clamp(shortScreen ? 200.0 : (largeText ? 260.0 : 350.0), 640.0)
        .toDouble();

    final header = Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0xEFFFFFFF),
                        Color(0xCCFFFFFF),
                        Color(0x00FFFFFF),
                      ],
                      stops: [0, 0.55, 1],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(top: topInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: _buildGreeting(),
              ),
            ],
          ),
        ),
      ],
    );

    if (_user != null && _hasCurrentAuthentication) {
      return NearbyDriversMap(
        height: mapHeight,
        showFilters: true,
        enabled: _mapEnabled,
        headerOverlay: header,
      );
    }

    return SizedBox(
      height: mapHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _buildMapPlaceholder(),
          Positioned(top: 0, left: 0, right: 0, child: header),
        ],
      ),
    );
  }

  Widget _buildMapPlaceholder() {
    return Container(
      height: 350,
      color: AppTheme.background,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_loading)
              const CircularProgressIndicator(color: AppTheme.green)
            else
              const Icon(
                Icons.map_outlined,
                color: AppTheme.greenDark,
                size: 38,
              ),

            const SizedBox(height: 12),

            Text(
              _loading
                  ? 'Preparing your campus map...'
                  : 'Refresh to load your campus map.',
              style: const TextStyle(
                color: AppTheme.secondaryText,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================
  // PICKUP AND DESTINATION PANEL
  // ============================================

  Widget _buildBookingCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: _cardDecoration(radius: 16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(6, 3, 6, 5),
            child: Text(
              'Where to?',
              style: TextStyle(
                color: AppTheme.heading,
                fontSize: 24,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.4,
              ),
            ),
          ),
          _locationTile(
            icon: Icons.my_location_rounded,
            iconColor: AppTheme.greenDark,
            title: 'PICKUP',
            subtitle: 'Choose pickup location',
            onTap: _canNavigate ? () => _openBooking(location: 'pickup') : null,
          ),
          const Padding(
            padding: EdgeInsets.only(left: 44),
            child: Divider(height: 1, color: AppTheme.border),
          ),
          _locationTile(
            icon: Icons.location_on_rounded,
            iconColor: AppTheme.heading,
            title: 'DESTINATION',
            subtitle: 'Where are you going?',
            onTap: _canNavigate ? () => _openBooking(location: 'drop') : null,
          ),
        ],
      ),
    );
  }

  Widget _locationTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
  }) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppTheme.background,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(icon, size: 22, color: iconColor),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: AppTheme.secondaryText,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: AppTheme.heading,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppTheme.secondaryText,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ============================================
  // VEHICLE OPTIONS
  // ============================================

  Widget _buildVehicles() {
    return Row(
      children: [
        Expanded(
          child: _vehicleCard(
            name: 'Bike',
            vehicle: 'bike',
            fallbackIcon: Icons.two_wheeler,
            description: 'Quick rides',
          ),
        ),

        const SizedBox(width: 9),

        Expanded(
          child: _vehicleCard(
            name: 'Auto',
            vehicle: 'auto',
            fallbackIcon: Icons.electric_rickshaw,
            description: 'Everyday',
          ),
        ),

        const SizedBox(width: 9),

        Expanded(
          child: _vehicleCard(
            name: 'Car',
            vehicle: 'car',
            fallbackIcon: Icons.directions_car,
            description: 'Comfort',
          ),
        ),
      ],
    );
  }

  Widget _vehicleCard({
    required String name,
    required String vehicle,
    required IconData fallbackIcon,
    required String description,
  }) {
    return Material(
      color: AppTheme.background,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: _canNavigate ? () => _openBooking(vehicle: vehicle) : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppTheme.border),
          ),
          child: Column(
            children: [
              SizedBox(
                height: 52,
                width: 72,
                child: Image.asset(
                  'assets/images/passenger_$vehicle.png',
                  fit: BoxFit.contain,
                  semanticLabel: '$name vehicle',
                  errorBuilder: (context, error, stackTrace) {
                    return Icon(
                      fallbackIcon,
                      color: AppTheme.greenDark,
                      size: 34,
                    );
                  },
                ),
              ),

              const SizedBox(height: 6),

              Text(
                name,
                style: const TextStyle(
                  color: AppTheme.heading,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),

              const SizedBox(height: 3),

              Text(
                description,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppTheme.secondaryText,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ============================================
  // BOOKING ACTIONS
  // ============================================

  Widget _buildBookingActions() {
    return Row(
      children: [
        Expanded(
          flex: 3,
          child: ElevatedButton(
            onPressed: _canNavigate ? _openBooking : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.green,
              foregroundColor: AppTheme.black,
              elevation: 0,
              minimumSize: const Size(0, 54),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(17),
              ),
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    'Find a ride',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                ),
                SizedBox(width: 8),
                Icon(Icons.arrow_forward_rounded, size: 20),
              ],
            ),
          ),
        ),

        const SizedBox(width: 10),

        Expanded(
          flex: 2,
          child: OutlinedButton(
            onPressed: _canNavigate
                ? () => _openBooking(scheduled: true)
                : null,
            style: OutlinedButton.styleFrom(
              backgroundColor: AppTheme.background,
              foregroundColor: AppTheme.heading,
              minimumSize: const Size(0, 54),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              side: const BorderSide(color: AppTheme.border),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(17),
              ),
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.calendar_month_outlined, size: 18),
                SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Schedule',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ============================================
  // CURRENT RIDE
  // ============================================

  Widget _buildActiveRide(RideModel ride) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.background,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.green),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: AppTheme.green,
                  shape: BoxShape.circle,
                ),
              ),

              const SizedBox(width: 7),

              const Expanded(
                child: Text(
                  'CURRENT RIDE',
                  style: TextStyle(
                    color: AppTheme.greenDark,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
              ),

              Text(
                ride.displayId,
                style: const TextStyle(
                  color: AppTheme.secondaryText,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          Text(
            _rideStatus(ride.status),
            style: const TextStyle(
              color: AppTheme.heading,
              fontSize: 19,
              fontWeight: FontWeight.w800,
            ),
          ),

          const SizedBox(height: 14),

          _rideLocation(Icons.my_location, ride.pickup, AppTheme.greenDark),

          const SizedBox(height: 9),

          _rideLocation(
            Icons.location_on_outlined,
            ride.drop,
            AppTheme.heading,
          ),

          if (ride.driverName != null &&
              ride.driverName!.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Driver: ${ride.driverName}',
              style: const TextStyle(
                color: AppTheme.secondaryText,
                fontSize: 12,
              ),
            ),
          ],

          const SizedBox(height: 14),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _canNavigate ? () => _openRideDetails(ride) : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.green,
                foregroundColor: AppTheme.black,
                elevation: 0,
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              child: const Text(
                'View ride details',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _rideLocation(IconData icon, String location, Color color) {
    return Row(
      children: [
        Icon(icon, color: color, size: 17),

        const SizedBox(width: 10),

        Expanded(
          child: Text(
            location.trim().isEmpty ? 'Location unavailable' : location,
            style: const TextStyle(
              color: AppTheme.heading,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  String _rideStatus(String status) {
    switch (status.trim().toLowerCase()) {
      case 'pending':
        return 'Waiting for a driver';

      case 'accepted':
        return 'Driver assigned';

      case 'confirmed':
        return 'Booking confirmed';

      case 'arriving':
        return 'Your driver is arriving';

      case 'in_progress':
        return 'Ride in progress';

      case 'scheduled':
        return 'Upcoming scheduled ride';

      default:
        return 'View your ride';
    }
  }

  // ============================================
  // CAMPUS CARD
  // ============================================

  Widget _buildCampusCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.background,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppTheme.white,
              borderRadius: BorderRadius.circular(15),
            ),
            child: const Icon(
              Icons.bolt_rounded,
              color: AppTheme.greenDark,
              size: 26,
            ),
          ),

          const SizedBox(width: 14),

          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Less walking. More living.',
                  style: TextStyle(
                    color: AppTheme.heading,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),

                SizedBox(height: 5),

                Text(
                  'From early lectures to late-night plans. Your campus, just a ride away.',
                  style: TextStyle(
                    color: AppTheme.secondaryText,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================
  // QUICK ACCESS
  // ============================================

  Widget _buildActionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
  }) {
    return Material(
      color: AppTheme.white,
      borderRadius: BorderRadius.circular(16),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppTheme.border),
        ),
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: AppTheme.background,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: AppTheme.greenDark),
        ),
        title: Text(
          title,
          style: const TextStyle(
            color: AppTheme.heading,
            fontSize: 14,
            fontWeight: FontWeight.w800,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(color: AppTheme.secondaryText, fontSize: 11),
        ),
        trailing: const Icon(
          Icons.chevron_right_rounded,
          color: AppTheme.secondaryText,
        ),
      ),
    );
  }

  // ============================================
  // BOTTOM NAVIGATION
  // ============================================

  Widget _buildNavigation() {
    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.white,
        border: Border(top: BorderSide(color: AppTheme.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: MediaQuery.sizeOf(context).width < 360 ? 4 : 8,
            vertical: 7,
          ),
          child: Row(
            children: [
              _navigationItem(
                icon: Icons.home_rounded,
                label: 'Home',
                selected: true,
                onTap: _navigating ? null : _loadDashboard,
              ),

              _navigationItem(
                icon: Icons.local_taxi_outlined,
                label: 'Book',
                onTap: _canNavigate ? _openBooking : null,
              ),

              _navigationItem(
                icon: Icons.receipt_long_outlined,
                label: 'My Rides',
                onTap: _canNavigate ? _openRides : null,
              ),

              _navigationItem(
                icon: Icons.person_outline_rounded,
                label: 'Account',
                onTap: _canNavigate ? _openAccount : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navigationItem({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool selected = false,
  }) {
    final color = selected ? AppTheme.greenDark : AppTheme.secondaryText;

    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: selected ? AppTheme.background : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(icon, color: color, size: 23),
              ),

              const SizedBox(height: 4),

              Text(
                label,
                semanticsLabel: label,
                style: TextStyle(
                  color: color,
                  fontSize: 10,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ============================================
  // ERROR CARD
  // ============================================

  Widget _buildErrorCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: _cardDecoration(radius: 14),
      child: Row(
        children: [
          const Icon(Icons.info_outline, color: AppTheme.secondaryText),

          const SizedBox(width: 10),

          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error ?? '',
                style: const TextStyle(
                  color: AppTheme.secondaryText,
                  fontSize: 12,
                ),
              ),
            ),
          ),

          TextButton(
            onPressed: _refreshing ? null : _loadDashboard,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  // ============================================
  // DESIGN HELPERS
  // ============================================

  Widget _sectionHeading(String title, String? subtitle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: AppTheme.heading,
            fontSize: 19,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.4,
          ),
        ),

        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(color: AppTheme.secondaryText, fontSize: 12),
          ),
        ],
      ],
    );
  }

  BoxDecoration _cardDecoration({double radius = 18}) {
    return BoxDecoration(
      color: AppTheme.white,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: AppTheme.border),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0D000000),
          blurRadius: 18,
          offset: Offset(0, 5),
        ),
      ],
    );
  }
}
