import '../account/saved_places_screen.dart';
import '../wallet/wallet_screen.dart';
import '../../../../core/network/api_config.dart';

import 'package:flutter/material.dart';

import '../../../../core/design/veygo_responsive.dart';

import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../services/location_service.dart';

import 'dart:math';
import 'dart:convert';
import 'dart:async';

import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../../../../services/ride_payment_service.dart';

import '../../../../services/auth_service.dart';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../../services/booking_service.dart';
import '../../../../services/wallet_service.dart';
import '../../../../models/wallet_model.dart';
import '../../../../core/network/api_client.dart';
import '../../../../services/campus_location_service.dart';
import 'campus_location_picker.dart';
import '../passenger_footer.dart';
import '../my_rides/ride_status_screen.dart';

class BookingScreen extends StatefulWidget {
  final String initialVehicle;
  final bool scheduled;
  final bool? choosePickup;
  const BookingScreen({
    super.key,
    this.initialVehicle = 'bike',
    this.scheduled = false,
    this.choosePickup,
  });

  @override
  State<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends State<BookingScreen> {
  final BookingService _bookingService = BookingService();

  LatLng? _pickup;
  LatLng? _drop;

  String _vehicle = 'bike';
  String _pickupType = 'now';

  int _passengers = 1;

  DateTime? _scheduledAt;

  bool _loading = false;
  bool _confirmingPayment = false;
  String? _walletRequestKey;
  String? _walletRequestFingerprint;
  int? _walletRequestGeneration;

  static const _retryStorage = FlutterSecureStorage();

  Future<String> _persistentWalletKey(
    String fingerprint,
    int generation,
  ) async {
    final api = ApiClient.instance;
    final token = await api.getToken();

    if (token == null || !api.isAuthenticationCurrent(generation)) {
      throw Exception('Please sign in again.');
    }

    final user = await AuthService().getCurrentUser();

    if (!api.isAuthenticationCurrent(generation)) {
      throw Exception('Authentication session changed.');
    }

    final storageKey = 'veygo_pending_wallet_booking_v2_${user.id}';

    final raw = await _retryStorage.read(key: storageKey);

    if (!api.isAuthenticationCurrent(generation)) {
      throw Exception('Authentication session changed.');
    }

    if (raw != null) {
      final saved = jsonDecode(raw);

      if (saved is! Map) {
        throw Exception('Pending booking requires verification.');
      }

      if (saved['account'] != user.id || saved['fingerprint'] != fingerprint) {
        throw Exception(
          'An earlier wallet booking is unresolved. '
          'Check My Rides before continuing.',
        );
      }

      final key = saved['key'];

      if (key is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(key)) {
        return key;
      }

      throw Exception('Pending booking requires verification.');
    }

    final key = _newWalletRequestKey();

    await _retryStorage.write(
      key: storageKey,
      value: jsonEncode({
        'account': user.id,
        'fingerprint': fingerprint,
        'key': key,
      }),
    );

    if (!api.isAuthenticationCurrent(generation)) {
      throw Exception('Authentication session changed.');
    }

    return key;
  }

  Future<void> _directPayment({required int generation, String? method}) async {
    final api = ApiClient.instance;
    Razorpay? checkout;

    try {
      final token = await api.getToken();
      final user = await AuthService().getCurrentUser();

      if (token == null ||
          !mounted ||
          !api.isAuthenticationCurrent(generation)) {
        throw StateError('Please sign in again.');
      }

      final service = RidePaymentService(
        generation: generation,
        accessToken: token,
      );

      final storageKey = 'veygo_pending_direct_ride_v1_${user.id}';

      final raw = await _retryStorage.read(key: storageKey);
      service.ensureCurrent();

      Map<String, dynamic> pending;
      Map<String, dynamic> result;

      if (raw != null) {
        final decoded = jsonDecode(raw);

        if (decoded is! Map ||
            decoded['account'] != user.id ||
            decoded['request_key'] is! String ||
            !RidePaymentService.validKey(decoded['request_key'] as String)) {
          throw StateError('Pending payment requires review.');
        }

        pending = Map<String, dynamic>.from(decoded);

        final lookup = await service.lookup(pending['request_key'] as String);

        final intent = lookup['intent_id'];

        if (intent is! int || intent <= 0) {
          throw StateError('Payment lookup incomplete.');
        }

        if (pending['intent_id'] != null && pending['intent_id'] != intent) {
          throw StateError('Payment identity mismatch.');
        }

        result = await service.recover(intent);
      } else {
        if (method == null) {
          if (mounted) {
            _showMessage('No pending direct ride payment.');
          }
          return;
        }

        if (!RidePaymentService.enabled ||
            !RidePaymentService.validMethod(method)) {
          throw StateError('Direct payment unavailable.');
        }

        final walletPending = await _retryStorage.read(
          key: 'veygo_pending_wallet_booking_v2_${user.id}',
        );

        if (walletPending != null) {
          throw StateError('Recover your pending wallet booking first.');
        }

        service.ensureCurrent();

        final requestKey = _newWalletRequestKey();

        pending = {
          'account': user.id,
          'request_key': requestKey,
          'payment_method': method,
        };

        await _retryStorage.write(key: storageKey, value: jsonEncode(pending));

        service.ensureCurrent();

        final order = await service.create(
          requestKey: requestKey,
          paymentMethod: method,
          pickup: _locationPayload(_pickup!),
          drop: _locationPayload(_drop!),
          vehicle: _vehicle,
          passengers: _passengers,
          rideType: _pickupType,
          scheduledAt: _pickupType == 'scheduled'
              ? _scheduledAt!.toIso8601String()
              : null,
        );

        pending['intent_id'] = order['intent_id'];
        pending['order_id'] = order['order_id'];
        pending['amount_paise'] = order['amount_paise'];

        await _retryStorage.write(key: storageKey, value: jsonEncode(pending));

        service.ensureCurrent();

        if (!mounted ||
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) {
          return;
        }

        final amount = order['amount_paise'] as int;
        final money =
            '${amount ~/ 100}.${(amount % 100).toString().padLeft(2, '0')}';

        final approved = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Confirm test payment'),
            content: Text(
              'Server-calculated fare: \u20B9$money\n\n'
              'Payment method: ${method.toUpperCase()}\n\n'
              'Test payment only. No real money.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Continue'),
              ),
            ],
          ),
        );

        if (approved != true) {
          if (mounted && service.isCurrent) {
            _showMessage('Checkout not opened. Pending order retained.');
          }
          return;
        }

        service.ensureCurrent();

        if (!mounted ||
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) {
          return;
        }

        final completer = Completer<PaymentSuccessResponse?>();
        checkout = Razorpay();

        checkout.on(Razorpay.EVENT_PAYMENT_SUCCESS, (
          PaymentSuccessResponse response,
        ) {
          if (!completer.isCompleted) {
            completer.complete(response);
          }
        });

        checkout.on(Razorpay.EVENT_PAYMENT_ERROR, (
          PaymentFailureResponse response,
        ) {
          if (!completer.isCompleted) {
            completer.complete(null);
          }
        });

        checkout.on(Razorpay.EVENT_EXTERNAL_WALLET, (
          ExternalWalletResponse response,
        ) {
          if (!completer.isCompleted) {
            completer.complete(null);
          }
        });

        checkout.open({
          'key': order['key_id'],
          'amount': amount,
          'currency': 'INR',
          'order_id': order['order_id'],
          'name': 'VEYGO',
          'description': 'Test ride payment',
          'method': method,
          'theme': {'color': '#02CA51'},
          'retry': {'enabled': false},
        });

        final payment = await completer.future.timeout(
          const Duration(minutes: 10),
          onTimeout: () => null,
        );

        if (payment == null) {
          if (mounted && service.isCurrent) {
            _showMessage('Checkout incomplete. Use Recover pending booking.');
          }
          return;
        }

        if (payment.orderId != pending['order_id'] ||
            payment.paymentId == null ||
            payment.signature == null) {
          throw StateError('Payment response mismatch.');
        }

        service.ensureCurrent();

        result = await service.confirm(
          intentId: order['intent_id'] as int,
          paymentId: payment.paymentId!,
          signature: payment.signature!,
        );
      }

      service.ensureCurrent();

      if (!mounted) return;

      final intentId = result['intent_id'] ?? pending['intent_id'];

      if (intentId is! int || intentId <= 0) {
        throw StateError('Payment confirmation incomplete.');
      }

      final status = await service.status(intentId);

      service.ensureCurrent();

      if (!mounted) return;

      if (status['intent_id'] != intentId ||
          status['payment_method'] != pending['payment_method']) {
        throw StateError('Payment status mismatch.');
      }

      if (status['status'] == 'booking_confirmed' &&
          status['booking_id'] is int &&
          (status['booking_id'] as int) > 0) {
        await _retryStorage.delete(key: storageKey);

        if (mounted && service.isCurrent) {
          _showMessage('Test payment verified. Ride confirmed.');
          context.go('/passenger-rides');
        }
        return;
      }

      if (status['status'] == 'refund_finalized') {
        await _retryStorage.delete(key: storageKey);

        if (mounted && service.isCurrent) {
          _showMessage('Test payment refund completed.');
        }
        return;
      }

      _showMessage('Payment pending or under review. Do not pay again.');
    } catch (_) {
      if (mounted && api.isAuthenticationCurrent(generation)) {
        _showMessage('Payment unresolved. Use Recover pending booking.');
      }
    } finally {
      checkout?.clear();
    }
  }

  Future<void> _recoverPendingBooking() async {
    if (_loading || _confirmingPayment) return;

    final api = ApiClient.instance;
    final generation = api.authenticationGeneration;

    setState(() => _loading = true);

    try {
      final token = await api.getToken();
      final user = await AuthService().getCurrentUser();

      if (token == null || !api.isAuthenticationCurrent(generation)) {
        throw Exception('Please sign in again.');
      }

      final directPending = await _retryStorage.read(
        key: 'veygo_pending_direct_ride_v1_${user.id}',
      );

      if (directPending != null) {
        await _directPayment(generation: generation);
        return;
      }

      final storageKey = 'veygo_pending_wallet_booking_v2_${user.id}';

      final raw = await _retryStorage.read(key: storageKey);

      if (raw == null) {
        if (mounted) _showMessage('No pending wallet booking.');
        return;
      }

      final saved = jsonDecode(raw);

      if (saved is! Map ||
          saved['account'] != user.id ||
          saved['key'] is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(saved['key'])) {
        throw Exception('Invalid pending booking record.');
      }

      if (!api.isAuthenticationCurrent(generation)) {
        throw Exception('Authentication session changed.');
      }

      final response = await api.post(
        '${ApiConfig.bookings}/recover',
        expectedAccessToken: token,
        data: {'booking_request_key': saved['key']},
      );

      if (!mounted || !api.isAuthenticationCurrent(generation)) {
        return;
      }

      final body = response.data;

      if (body is! Map || body['success'] != true) {
        throw Exception('Booking recovery unavailable.');
      }

      if (body['found'] != true) {
        _showMessage('Booking not found yet. Pending request retained.');
        return;
      }

      final booking = body['booking'];

      if (booking is! Map ||
          booking['payment_method'] != 'wallet' ||
          (int.tryParse('${booking['id']}') ?? 0) <= 0) {
        throw Exception('Invalid recovery response.');
      }

      await _retryStorage.delete(key: storageKey);

      if (!mounted || !api.isAuthenticationCurrent(generation)) {
        return;
      }

      _walletRequestKey = null;
      _walletRequestFingerprint = null;
      _walletRequestGeneration = null;

      _showMessage('Wallet booking recovered successfully.');

      context.go('/passenger-rides');
    } catch (error) {
      if (mounted) {
        _showMessage(error.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  String _newWalletRequestKey() {
    final random = Random.secure();

    return List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  @override
  void initState() {
    super.initState();
    if (['bike', 'auto', 'car'].contains(widget.initialVehicle)) {
      _vehicle = widget.initialVehicle;
    }
    _pickupType = widget.scheduled ? 'scheduled' : 'now';
    if (widget.choosePickup != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _chooseLocation(isPickup: widget.choosePickup!);
      });
    }
  }

  // CALCULATE RIDE DISTANCE

  double get _distanceKm {
    if (_pickup == null || _drop == null) return 0;

    return LocationService.distanceBetween(
      startLatitude: _pickup!.latitude,
      startLongitude: _pickup!.longitude,
      endLatitude: _drop!.latitude,
      endLongitude: _drop!.longitude,
    );
  }

  // CALCULATE ESTIMATED FARE

  double get _estimatedFare {
    if (_pickup == null || _drop == null) return 0;

    switch (_vehicle) {
      case 'bike':
        return 13 + (5 * _distanceKm);

      case 'auto':
        return 15 + (5 * _distanceKm);

      case 'car':
        return 40 + (10 * _distanceKm);

      default:
        return 0;
    }
  }

  // SELECT PICKUP OR DESTINATION

  bool _choosingLocation = false;

  Future<void> _chooseLocation({required bool isPickup}) async {
    if (!mounted || _choosingLocation || _loading) {
      return;
    }

    _choosingLocation = true;

    try {
      final generation = ApiClient.instance.authenticationGeneration;

      final selected = await showModalBottomSheet<LatLng>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        enableDrag: false,
        isDismissible: true,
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
            child: FractionallySizedBox(
              heightFactor: 0.94,
              child: CampusLocationPicker(
                title: isPickup
                    ? 'Choose pickup location'
                    : 'Choose destination',
                initialLocation: isPickup ? _pickup : _drop,
                allowCurrentLocation: isPickup,
                onChooseSavedPlace: () async {
                  if (!mounted ||
                      !sheetContext.mounted ||
                      !ApiClient.instance.isAuthenticationCurrent(generation)) {
                    return null;
                  }

                  final saved = await Navigator.of(sheetContext).push<LatLng>(
                    MaterialPageRoute<LatLng>(
                      builder: (_) => const SavedPlacesScreen(selectMode: true),
                    ),
                  );

                  if (!mounted ||
                      !sheetContext.mounted ||
                      !ApiClient.instance.isAuthenticationCurrent(generation)) {
                    return null;
                  }
                  return saved;
                },
              ),
            ),
          );
        },
      );

      if (!mounted ||
          selected == null ||
          !ApiClient.instance.isAuthenticationCurrent(generation)) {
        return;
      }

      setState(() {
        if (isPickup) {
          _pickup = selected;
        } else {
          _drop = selected;
        }
      });
    } finally {
      _choosingLocation = false;
    }
  }

  // DISPLAY PLACE NAME INSTEAD OF COORDINATES

  String _locationLabel(LatLng? point) {
    if (point == null) {
      return 'Select a location on the map';
    }

    return CampusLocationService.resolve(point);
  }

  // SEND PLACE NAME AND INTERNAL GPS COORDINATES

  Map<String, dynamic> _locationPayload(LatLng point) {
    return {
      'name': CampusLocationService.resolve(point),
      'lat': point.latitude,
      'lng': point.longitude,
    };
  }

  // SELECT SCHEDULED PICKUP DATE AND TIME

  Future<void> _chooseSchedule() async {
    final now = DateTime.now();

    final date = await showDatePicker(
      context: context,
      initialDate: _scheduledAt ?? now.add(const Duration(hours: 1)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 30)),
    );

    if (date == null || !mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: _scheduledAt != null
          ? TimeOfDay.fromDateTime(_scheduledAt!)
          : TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))),
    );

    if (time == null || !mounted) return;

    final selected = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );

    if (!selected.isAfter(DateTime.now())) {
      _showMessage('Please select a future pickup time.');

      return;
    }

    setState(() {
      _scheduledAt = selected;
    });
  }

  // FORMAT SCHEDULED PICKUP TIME

  String _scheduleLabel() {
    if (_scheduledAt == null) {
      return 'Choose date and time';
    }

    final date = MaterialLocalizations.of(context)
        .formatMediumDate(_scheduledAt!);

    final time = TimeOfDay.fromDateTime(_scheduledAt!).format(context);

    return '$date at $time';
  }

  // CONFIRM AND SUBMIT BOOKING

  Future<void> _confirmBooking() async {
    if (_loading || _confirmingPayment) return;

    if (_pickup == null || _drop == null) {
      _showMessage('Please select pickup and destination.');

      return;
    }

    if (_distanceKm < 0.01) {
      _showMessage('Pickup and destination must be different.');

      return;
    }

    if (_pickupType == 'scheduled') {
      if (_scheduledAt == null) {
        _showMessage('Please choose your scheduled pickup date and time.');

        return;
      }

      if (!_scheduledAt!.isAfter(DateTime.now())) {
        _showMessage('Scheduled pickup time must be in the future.');

        return;
      }
    }

    final api = ApiClient.instance;
    final generation = api.authenticationGeneration;

    setState(() => _confirmingPayment = true);

    WalletModel? wallet;

    try {
      wallet = await WalletService(generation: generation).balance();
    } catch (_) {
      // Cash remains available if wallet lookup fails.
    }

    if (!mounted) return;

    if (!api.isAuthenticationCurrent(generation)) {
      setState(() => _confirmingPayment = false);
      _showMessage('Please sign in again.');
      return;
    }

    final canUseWallet =
        wallet != null &&
        wallet.ridePaymentEnabled &&
        wallet.status == 'active' &&
        wallet.availablePaise >= (_estimatedFare * 100).round();

    String selectedPayment = 'cash';

    // VEYGO_BOOKING_WALLET_TOPUP
    bool openWalletForTopUp = false;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updatePayment) {
          const green = Color(0xFF02CA51);
          const darkGreen = Color(0xFF00A943);
          const ink = Color(0xFF111820);
          const muted = Color(0xFF64748B);
          const mint = Color(0xFFF2FAF5);
          const border = Color(0xFFE5EEE8);

          final fare = '\u20B9${_estimatedFare.toStringAsFixed(2)}';

          final vehicleName = _vehicle.isEmpty
              ? 'Ride'
              : '${_vehicle[0].toUpperCase()}${_vehicle.substring(1)}';

          final pickupTime = _pickupType == 'scheduled'
              ? _scheduleLabel()
              : 'Ride Now';

          Widget sectionTitle(String title) {
            return Text(
              title,
              style: const TextStyle(
                color: ink,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            );
          }

          Widget locationRow({
            required IconData icon,
            required String label,
            required String value,
            required bool pickup,
          }) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: pickup ? mint : const Color(0xFFF3F5F6),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(icon, color: pickup ? darkGreen : ink, size: 23),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: const TextStyle(
                          color: muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        value,
                        style: const TextStyle(
                          color: ink,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          }

          Widget metric({
            required IconData icon,
            required String value,
            required String label,
          }) {
            return Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, color: darkGreen, size: 21),
                  const SizedBox(height: 8),
                  Text(
                    value,
                    style: const TextStyle(
                      color: ink,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    style: const TextStyle(
                      color: muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            );
          }

          Widget paymentOption({
            required String id,
            required String title,
            required String subtitle,
            required IconData icon,
            required bool enabled,
          }) {
            final selected = enabled && selectedPayment == id;

            return Semantics(
              label: '$title. $subtitle',
              selected: selected,
              enabled: enabled,
              button: true,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: enabled
                      ? () => updatePayment(() => selectedPayment = id)
                      : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: selected
                          ? mint
                          : enabled
                          ? Colors.white
                          : const Color(0xFFF8F9FA),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: selected ? green : border,
                        width: selected ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: enabled
                                ? const Color(0xFFE4F6EA)
                                : const Color(0xFFEDEFF1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            icon,
                            color: enabled ? darkGreen : muted,
                            size: 23,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: TextStyle(
                                  color: enabled ? ink : muted,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                subtitle,
                                style: const TextStyle(
                                  color: muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          selected
                              ? Icons.check_circle
                              : enabled
                              ? Icons.radio_button_unchecked
                              : Icons.lock_outline,
                          color: selected ? darkGreen : const Color(0xFFCBD5E1),
                          size: 22,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }

          Widget walletBalancePreview(WalletModel currentWallet) {
            final estimatedPaise = (_estimatedFare * 100).round();

            final coversEstimate =
                currentWallet.availablePaise >= estimatedPaise;

            final statusColor = coversEstimate
                ? green
                : const Color(0xFFFBBF24);

            return Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF040403),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: const Color(0xFF26382D)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text.rich(
                          TextSpan(
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 23,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.7,
                            ),
                            children: [
                              TextSpan(text: 'VEY'),
                              TextSpan(
                                text: 'GO',
                                style: TextStyle(color: green),
                              ),
                            ],
                          ),
                          semanticsLabel: 'VEYGO',
                        ),
                      ),
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: const Color(0xFF193523),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: const Icon(
                          Icons.account_balance_wallet_outlined,
                          color: green,
                          size: 24,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Available balance',
                    style: TextStyle(color: Color(0xFFB7C5BD), fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    walletMoney(currentWallet.availablePaise),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.6,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Divider(color: Color(0xFF344039)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'Estimated ride fare',
                        style: TextStyle(
                          color: Color(0xFFB7C5BD),
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        fare,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        coversEstimate
                            ? Icons.check_circle_outline
                            : Icons.info_outline,
                        color: statusColor,
                        size: 19,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          coversEstimate
                              ? 'Balance covers estimated fare'
                              : 'Balance is below the estimated fare',
                          style: TextStyle(
                            color: statusColor,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Final reservation amount is calculated '
                    'and validated by the server.',
                    style: TextStyle(
                      color: Color(0xFFB7C5BD),
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            );
          }

          return FractionallySizedBox(
            heightFactor: 0.94,
            child: SafeArea(
              top: false,
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFD1D5DB),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Confirm your ride',
                            style: TextStyle(
                              color: ink,
                              fontSize: 25,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.6,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Edit trip',
                          onPressed: () => Navigator.pop(dialogContext, false),
                          icon: const Icon(Icons.close, color: muted),
                        ),
                      ],
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 0, 20, 12),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Review your trip before booking.',
                        style: TextStyle(color: muted, fontSize: 14),
                      ),
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(15),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: border),
                            ),
                            child: Column(
                              children: [
                                locationRow(
                                  icon: Icons.my_location,
                                  label: 'Pickup location',
                                  value: _locationLabel(_pickup),
                                  pickup: true,
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(left: 20),
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: Column(
                                      children: List.generate(
                                        3,
                                        (_) => Container(
                                          width: 2,
                                          height: 4,
                                          margin: const EdgeInsets.symmetric(
                                            vertical: 2,
                                          ),
                                          color: const Color(0xFFCBD5E1),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                locationRow(
                                  icon: Icons.location_on_outlined,
                                  label: 'Destination',
                                  value: _locationLabel(_drop),
                                  pickup: false,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(15),
                            decoration: BoxDecoration(
                              color: mint,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    Image.asset(
                                      'assets/images/passenger_$_vehicle.png',
                                      width: 78,
                                      height: 60,
                                      fit: BoxFit.contain,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Veygo $vehicleName',
                                            style: const TextStyle(
                                              color: ink,
                                              fontSize: 19,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          const SizedBox(height: 5),
                                          Text(
                                            '$_passengers ${_passengers == 1 ? 'passenger' : 'passengers'}',
                                            style: const TextStyle(
                                              color: muted,
                                              fontSize: 13,
                                            ),
                                          ),
                                          Text(
                                            pickupTime,
                                            style: const TextStyle(
                                              color: muted,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                const Divider(color: Color(0xFFDCEBE1)),
                                const SizedBox(height: 8),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    metric(
                                      icon: Icons.schedule_outlined,
                                      value: '\u2014',
                                      label: 'Pickup ETA',
                                    ),
                                    metric(
                                      icon: Icons.route_outlined,
                                      value:
                                          '${_distanceKm.toStringAsFixed(1)} km',
                                      label: 'Trip distance',
                                    ),
                                    metric(
                                      icon: Icons.timer_outlined,
                                      value: '\u2014',
                                      label: 'Trip duration',
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  'Distance is estimated. Live travel times are not available yet.',
                                  style: TextStyle(color: muted, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 24),
                          sectionTitle('Fare summary'),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Estimated ride fare',
                                  style: TextStyle(color: muted, fontSize: 14),
                                ),
                              ),
                              Text(
                                fare,
                                style: const TextStyle(
                                  color: ink,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          const Divider(color: border),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Estimated total payable',
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Text(
                                fare,
                                style: const TextStyle(
                                  color: darkGreen,
                                  fontSize: 26,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Final fare is calculated by the server using road distance.',
                            style: TextStyle(color: muted, fontSize: 12),
                          ),
                          const SizedBox(height: 24),
                          sectionTitle('Payment method'),
                          const SizedBox(height: 12),
                          paymentOption(
                            id: 'cash',
                            title: 'Cash',
                            subtitle: 'Pay your driver after the ride',
                            icon: Icons.payments_outlined,
                            enabled: true,
                          ),
                          const SizedBox(height: 10),
                          paymentOption(
                            id: 'wallet',
                            title: 'Veygo Wallet',
                            subtitle: wallet == null
                                ? 'Wallet unavailable'
                                : !wallet.ridePaymentEnabled
                                ? 'Wallet payments disabled'
                                : wallet.status != 'active'
                                ? 'Wallet restricted'
                                : '${walletMoney(wallet.availablePaise)} available'
                                      '${canUseWallet ? '' : ' - insufficient balance'}',
                            icon: Icons.account_balance_wallet_outlined,
                            enabled: canUseWallet,
                          ),
                          if (wallet != null &&
                              wallet.status == 'active' &&
                              wallet.topUpEnabled) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: darkGreen,
                                  minimumSize: const Size(48, 48),
                                ),
                                onPressed: () {
                                  if (!mounted ||
                                      !api.isAuthenticationCurrent(
                                        generation,
                                      )) {
                                    Navigator.pop(dialogContext, false);
                                    return;
                                  }

                                  openWalletForTopUp = true;
                                  Navigator.pop(dialogContext, false);
                                },
                                icon: const Icon(Icons.add_circle_outline),
                                label: const Text('Add Money'),
                              ),
                            ),
                          ],
                          if (selectedPayment == 'wallet' &&
                              wallet != null &&
                              canUseWallet) ...[
                            const SizedBox(height: 12),
                            walletBalancePreview(wallet),
                            const Padding(
                              padding: EdgeInsets.fromLTRB(4, 12, 4, 4),
                              child: Text(
                                'Test wallet funds only. The server reserves '
                                'the ride fare at booking. It is deducted on '
                                'completion or released on eligible cancellation.',
                                style: TextStyle(
                                  color: muted,
                                  fontSize: 12,
                                  height: 1.5,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          paymentOption(
                            id: 'upi',
                            title: 'UPI',
                            subtitle: RidePaymentService.enabled
                                ? 'Pay securely using UPI - test mode'
                                : 'Coming soon',
                            icon: Icons.phone_android_outlined,
                            enabled: RidePaymentService.enabled,
                          ),
                          const SizedBox(height: 10),
                          paymentOption(
                            id: 'card',
                            title: 'Credit / Debit Card',
                            subtitle: RidePaymentService.enabled
                                ? 'Secure card payment - test mode'
                                : 'Coming soon',
                            icon: Icons.credit_card_outlined,
                            enabled: RidePaymentService.enabled,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(top: BorderSide(color: border)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: 56,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: green,
                              foregroundColor: const Color(0xFF040403),
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            onPressed:
                                selectedPayment == 'cash' ||
                                    (selectedPayment == 'wallet' &&
                                        canUseWallet) ||
                                    (RidePaymentService.enabled &&
                                        RidePaymentService.validMethod(
                                          selectedPayment,
                                        ))
                                ? () {
                                    if (!mounted ||
                                        !api.isAuthenticationCurrent(
                                          generation,
                                        )) {
                                      Navigator.pop(dialogContext, false);
                                      return;
                                    }

                                    Navigator.pop(dialogContext, true);
                                  }
                                : null,
                            child: Text(
                              'Confirm Ride \u00B7 $fare',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.verified_user_outlined,
                              color: muted,
                              size: 15,
                            ),
                            SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Safe and secure campus rides',
                                style: TextStyle(color: muted, fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (!mounted) return;

    setState(() => _confirmingPayment = false);

    if (openWalletForTopUp) {
      if (!api.isAuthenticationCurrent(generation)) {
        _showMessage('Please sign in again.');
        return;
      }

      setState(() => _confirmingPayment = true);

      try {
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(builder: (_) => const WalletScreen()),
        );
      } finally {
        if (mounted) {
          setState(() => _confirmingPayment = false);
        }
      }

      if (!mounted) return;

      if (!api.isAuthenticationCurrent(generation)) {
        _showMessage('Please sign in again.');
        return;
      }

      // Reopen the selector using a fresh authenticated wallet balance.
      await _confirmBooking();
      return;
    }

    if (confirmed != true) return;

    if (!api.isAuthenticationCurrent(generation)) {
      _showMessage('Please sign in again.');
      return;
    }

    final fingerprint = [
      _locationPayload(_pickup!),
      _locationPayload(_drop!),
      _vehicle,
      _passengers,
      _pickupType,
      _scheduledAt?.toIso8601String(),
    ].toString();

    if (selectedPayment == 'wallet') {
      if (_walletRequestKey == null ||
          _walletRequestFingerprint != fingerprint ||
          _walletRequestGeneration != generation) {
        _walletRequestKey = _newWalletRequestKey();
        _walletRequestFingerprint = fingerprint;
        _walletRequestGeneration = generation;
      }
    }

    setState(() {
      _loading = true;
    });

    try {
      final currentUser = await AuthService().getCurrentUser();

      if (!mounted || !api.isAuthenticationCurrent(generation)) {
        return;
      }

      final directPending = await _retryStorage.read(
        key: 'veygo_pending_direct_ride_v1_${currentUser.id}',
      );

      if (directPending != null) {
        _showMessage(
          'Recover your pending direct payment before booking again.',
        );
        return;
      }

      if (RidePaymentService.validMethod(selectedPayment)) {
        await _directPayment(generation: generation, method: selectedPayment);
        return;
      }

      if (selectedPayment == 'wallet') {
        _walletRequestKey = await _persistentWalletKey(fingerprint, generation);
      } else {
        final user = await AuthService().getCurrentUser();

        final pending = await _retryStorage.read(
          key: 'veygo_pending_wallet_booking_v2_${user.id}',
        );

        if (pending != null) {
          throw Exception(
            'An earlier wallet booking is unresolved. '
            'Check My Rides before creating another ride.',
          );
        }
      }

      if (!mounted || !api.isAuthenticationCurrent(generation)) {
        throw Exception('Authentication session changed.');
      }

      final ride = await _bookingService.createBooking(
        pickup: _locationPayload(_pickup!),
        drop: _locationPayload(_drop!),
        vehicle: _vehicle,
        passengers: _passengers,
        rideType: _pickupType,
        paymentMethod: selectedPayment,
        bookingRequestKey: selectedPayment == 'wallet'
            ? _walletRequestKey
            : null,
        scheduledAt: _pickupType == 'scheduled'
            ? _scheduledAt!.toIso8601String()
            : null,
      );

      if (!mounted) return;

      if (selectedPayment == 'wallet' &&
          api.isAuthenticationCurrent(generation)) {
        final user = await AuthService().getCurrentUser();

        if (api.isAuthenticationCurrent(generation)) {
          await _retryStorage.delete(
            key: 'veygo_pending_wallet_booking_v2_${user.id}',
          );
        }
      }

      if (!mounted) return;

      _walletRequestKey = null;
      _walletRequestFingerprint = null;
      _walletRequestGeneration = null;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Booking request submitted.')),
      );

      if (ride.id <= 0) {
        context.go('/passenger-rides');
      } else {
        await Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => RideStatusScreen(ride: ride)),
        );
        if (mounted) context.go('/passenger-rides');
      }
    } catch (error) {
      if (!mounted) return;

      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  // DISPLAY MESSAGE

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Semantics(liveRegion: true, child: Text(message))),
    );
  }

  // BOOKING SCREEN UI

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,

      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Book a Ride',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: AppTheme.heading,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Recover pending booking',
            icon: const Icon(Icons.restore),
            onPressed: _loading || _confirmingPayment
                ? null
                : _recoverPendingBooking,
          ),
        ],
      ),

      body: VeygoResponsiveSafeArea(
        maxWidth: VeygoResponsive.contentMaxWidth,
        bottom: false,
        child: AbsorbPointer(
          absorbing: _loading || _confirmingPayment,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              VeygoResponsive.isCompact(context) ||
                      VeygoResponsive.hasLargeText(context)
                  ? 12
                  : 16,
              12,
              VeygoResponsive.isCompact(context) ||
                      VeygoResponsive.hasLargeText(context)
                  ? 12
                  : 16,
              20 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Where are you going?',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.heading,
                    letterSpacing: -0.5,
                  ),
                ),

                const SizedBox(height: 5),

                const Text(
                  'Choose locations within GNDU campus.',
                  style: TextStyle(fontSize: 13, color: AppTheme.secondaryText),
                ),

                const SizedBox(height: 16),

                // PICKUP AND DESTINATION
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: AppTheme.border),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            _LocationTile(
                              title: 'Pickup location',
                              value: _locationLabel(_pickup),
                              icon: Icons.my_location,
                              onTap: () => _chooseLocation(isPickup: true),
                              embedded: true,
                            ),

                            const Divider(height: 1, indent: 44, endIndent: 12),

                            _LocationTile(
                              title: 'Destination',
                              value: _locationLabel(_drop),
                              icon: Icons.location_on_outlined,
                              onTap: () => _chooseLocation(isPickup: false),
                              embedded: true,
                            ),
                          ],
                        ),
                      ),

                      IconButton(
                        tooltip: 'Swap locations',
                        style: IconButton.styleFrom(
                          backgroundColor: AppTheme.background,
                          foregroundColor: AppTheme.greenDark,
                          minimumSize: const Size(48, 48),
                          shape: const CircleBorder(),
                        ),
                        icon: const Icon(
                          Icons.swap_vert,
                          color: AppTheme.greenDark,
                        ),
                        onPressed:
                            _loading || (_pickup == null && _drop == null)
                            ? null
                            : () {
                                setState(() {
                                  final previous = _pickup;
                                  _pickup = _drop;
                                  _drop = previous;
                                });
                              },
                      ),

                      const SizedBox(width: 6),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // VEHICLE SELECTION
                const Text(
                  'Choose vehicle',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.heading,
                  ),
                ),

                const SizedBox(height: 12),

                Row(
                  children: [
                    for (final vehicle in ['bike', 'auto', 'car'])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Semantics(
                            label: vehicle == 'bike'
                                ? 'Bike'
                                : vehicle == 'auto'
                                ? 'Auto rickshaw'
                                : 'Car',
                            selected: _vehicle == vehicle,
                            button: true,
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () {
                                  setState(() => _vehicle = vehicle);
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: _vehicle == vehicle
                                        ? AppTheme.background
                                        : AppTheme.white,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: _vehicle == vehicle
                                          ? AppTheme.green
                                          : AppTheme.border,
                                      width: 2,
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      Image.asset(
                                        'assets/images/passenger_$vehicle.png',
                                        height: 44,
                                        fit: BoxFit.contain,
                                      ),

                                      const SizedBox(height: 4),

                                      Text(
                                        vehicle.toUpperCase(),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: AppTheme.heading,
                                          fontSize: 13,
                                        ),
                                      ),

                                      const SizedBox(height: 3),

                                      Text(
                                        vehicle == 'bike'
                                            ? 'From \u20B913'
                                            : vehicle == 'auto'
                                            ? 'From \u20B915'
                                            : 'From \u20B940',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: AppTheme.secondaryText,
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
                  ],
                ),

                const SizedBox(height: 20),

                // PASSENGER COUNT
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Number of passengers',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.heading,
                        ),
                      ),
                    ),

                    Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: AppTheme.border),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Remove passenger',
                            onPressed: _passengers > 1
                                ? () => setState(() => _passengers--)
                                : null,
                            icon: const Icon(Icons.remove),
                          ),

                          Text(
                            '$_passengers',
                            semanticsLabel: '$_passengers passengers',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),

                          IconButton(
                            tooltip: 'Add passenger',
                            onPressed: _passengers < 6
                                ? () => setState(() => _passengers++)
                                : null,
                            icon: const Icon(Icons.add),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                // PICKUP TIME
                const Text(
                  'Pickup time',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.heading,
                  ),
                ),

                const SizedBox(height: 10),

                Row(
                  children: [
                    for (final option in const ['now', 'scheduled'])
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                            right: option == 'now' ? 5 : 0,
                            left: option == 'scheduled' ? 5 : 0,
                          ),
                          child: Builder(
                            builder: (context) {
                              final selected = _pickupType == option;
                              final isNow = option == 'now';

                              return Semantics(
                                label: isNow ? 'Pickup now' : 'Schedule pickup',
                                button: true,
                                selected: selected,
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(18),
                                    onTap: () {
                                      final values = <String>{option};

                                      setState(() {
                                        _pickupType = values.first;
                                      });
                                    },
                                    child: AnimatedContainer(
                                      duration: const Duration(
                                        milliseconds: 180,
                                      ),
                                      curve: Curves.easeOut,
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? AppTheme.background
                                            : Colors.white,
                                        borderRadius: BorderRadius.circular(18),
                                        border: Border.all(
                                          color: selected
                                              ? AppTheme.green
                                              : AppTheme.border,
                                          width: selected ? 1.6 : 1,
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Container(
                                                width: 38,
                                                height: 38,
                                                decoration: BoxDecoration(
                                                  color: selected
                                                      ? const Color(0xFFDDF7E6)
                                                      : const Color(0xFFF3F5F6),
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                ),
                                                child: Icon(
                                                  isNow
                                                      ? Icons.bolt_rounded
                                                      : Icons
                                                            .calendar_month_outlined,
                                                  size: 23,
                                                  color: selected
                                                      ? AppTheme.greenDark
                                                      : AppTheme.secondaryText,
                                                ),
                                              ),
                                              const Spacer(),
                                              Icon(
                                                selected
                                                    ? Icons.check_circle_rounded
                                                    : Icons
                                                          .radio_button_unchecked,
                                                size: 19,
                                                color: selected
                                                    ? AppTheme.greenDark
                                                    : const Color(0xFFCBD5E1),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 10),
                                          Text(
                                            isNow ? 'Ride Now' : 'Schedule',
                                            style: const TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w800,
                                              color: AppTheme.heading,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            isNow
                                                ? 'Leave immediately'
                                                : 'Plan for later',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: AppTheme.secondaryText,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                  ],
                ),

                if (_pickupType == 'scheduled') ...[
                  const SizedBox(height: 12),

                  _LocationTile(
                    title: 'Scheduled pickup',
                    value: _scheduleLabel(),
                    icon: Icons.calendar_month_outlined,
                    onTap: _chooseSchedule,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),

      // FIXED FARE AND CONFIRMATION PANEL
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SafeArea(
            top: false,
            bottom: _loading || _confirmingPayment,
            child: Container(
              padding: EdgeInsets.fromLTRB(
                MediaQuery.sizeOf(context).width < 360 ? 12 : 16,
                10,
                MediaQuery.sizeOf(context).width < 360 ? 12 : 16,
                10,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: AppTheme.border)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Estimated fare',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.heading,
                          ),
                        ),
                      ),

                      Text(
                        _pickup == null || _drop == null
                            ? '\u2014'
                            : '\u20B9${_estimatedFare.toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.greenDark,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 3),

                  Text(
                    _pickup == null || _drop == null
                        ? 'Select both locations to calculate your fare.'
                        : 'Approx. ${_distanceKm.toStringAsFixed(2)} km. Final fare calculated by server.',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.secondaryText,
                    ),
                  ),

                  const SizedBox(height: 10),

                  SizedBox(
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.green,
                        foregroundColor: AppTheme.heading,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _loading || _confirmingPayment
                          ? null
                          : _confirmBooking,
                      child: _loading || _confirmingPayment
                          ? const SizedBox(
                              height: 22,
                              width: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text(
                              'Confirm Booking',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          if (!_loading && !_confirmingPayment)
            const PassengerFooter(index: 1, compact: true),
        ],
      ),
    );
  }
}

// LOCATION SELECTION TILE

class _LocationTile extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final VoidCallback onTap;
  final bool embedded;

  const _LocationTile({
    required this.title,
    required this.value,
    required this.icon,
    required this.onTap,
    this.embedded = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 76),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
          decoration: BoxDecoration(
            border: embedded ? null : Border.all(color: AppTheme.border),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppTheme.background,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 23, color: AppTheme.greenDark),
              ),

              const SizedBox(width: 10),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.heading,
                      ),
                    ),

                    const SizedBox(height: 6),

                    Text(
                      value,
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppTheme.secondaryText,
                      ),
                    ),
                  ],
                ),
              ),

              if (!embedded)
                const Icon(
                  Icons.map_outlined,
                  size: 20,
                  color: AppTheme.greenDark,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
