import 'safety_privacy.dart';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:share_plus/share_plus.dart';

class EmergencyShareButton extends StatefulWidget {
  final String? rideReference;

  const EmergencyShareButton({super.key, this.rideReference});

  @override
  State<EmergencyShareButton> createState() => _EmergencyShareButtonState();
}

class _EmergencyShareButtonState extends State<EmergencyShareButton> {
  static const green = Color(0xFF02CA51);

  bool _sharing = false;

  final _privacy = SafetyPrivacySession();

  bool get _canShare =>
      mounted &&
      _privacy.valid &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _message(String message) {
    if (!_canShare) return;

    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _share() async {
    if (_sharing || !_canShare) return;

    setState(() => _sharing = true);

    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Share current location?'),
          content: const Text(
            'Your current GPS location will be included '
            'in a message. You can choose who receives it '
            'using your phone\'s share menu.\n\n'
            'This is a one-time location snapshot, '
            'not continuous live tracking.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Continue'),
            ),
          ],
        ),
      );

      if (!_canShare || confirmed != true) return;

      if (!await Geolocator.isLocationServiceEnabled()) {
        _message('Enable GPS to share your location.');
        return;
      }

      var permission = await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        _message('Location permission is required.');
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );

      if (!_canShare) return;

      final age = DateTime.now().difference(position.timestamp);

      if (!position.latitude.isFinite ||
          !position.longitude.isFinite ||
          position.latitude.abs() > 90 ||
          position.longitude.abs() > 180 ||
          !position.accuracy.isFinite ||
          position.accuracy < 0 ||
          position.accuracy > 100 ||
          age.inSeconds > 30 ||
          age.inSeconds < -5) {
        _message(
          'A reliable current location is unavailable. '
          'Please try again.',
        );
        return;
      }

      final latitude = position.latitude.toStringAsFixed(6);
      final longitude = position.longitude.toStringAsFixed(6);

      final mapUrl =
          'https://www.google.com/maps/search/?api=1'
          '&query=$latitude,$longitude';

      final reference = widget.rideReference?.trim();

      final rideDetails = reference != null && reference.isNotEmpty
          ? 'Ride reference: $reference\n'
          : '';

      final message =
          '''
My current location - Veygo Ride

I am sharing my current location for safety.

${rideDetails}Location: $mapUrl
Approximate GPS accuracy: ${position.accuracy.round()} metres
Recorded at: ${position.timestamp.toLocal()}

This is a one-time location snapshot, not live tracking.
''';

      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;

      if (!_canShare) return;

      await SharePlus.instance.share(
        ShareParams(
          text: message,
          subject: 'My location - Veygo Ride',
          sharePositionOrigin: box != null && box.hasSize
              ? box.localToGlobal(Offset.zero) & box.size
              : const Rect.fromLTWH(0, 0, 1, 1),
        ),
      );
    } catch (_) {
      _message('Unable to share location. Please try again.');
    } finally {
      if (mounted) {
        setState(() => _sharing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      elevation: 0,
      child: ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFE8FAEF),
          child: Icon(Icons.share_location, color: green),
        ),
        title: Text(
          _sharing ? 'Getting location...' : 'Share my location',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: const Text('Send your current location to someone you trust'),
        trailing: _sharing
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(color: green, strokeWidth: 2),
              )
            : const Icon(Icons.chevron_right),
        onTap: _sharing ? null : _share,
      ),
    );
  }
}
