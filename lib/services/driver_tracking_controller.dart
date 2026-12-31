import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'driver_location_service.dart';

class DriverTrackingController extends ChangeNotifier {
  DriverTrackingController._();

  static final DriverTrackingController instance = DriverTrackingController._();

  final DriverLocationService _locationService = DriverLocationService();

  StreamSubscription<Position>? _positionSubscription;

  Timer? _retryTimer;

  Position? _latestPosition;

  int? _rideId;

  int _generation = 0;

  bool _isTracking = false;
  bool _isStarting = false;
  bool _isUploading = false;

  int _retryAttempt = 0;

  String _message = 'GPS tracking is inactive.';

  static const List<int> _retryDelays = [5, 10, 20, 40, 60];

  int? get rideId => _rideId;

  bool get isTracking => _isTracking;

  bool get isStarting => _isStarting;

  bool get isUploading => _isUploading;

  String get message => _message;

  Position? get latestPosition => _latestPosition;

  bool _isCurrent(int generation) {
    return generation == _generation && _isTracking && _rideId != null;
  }

  // PLATFORM-SPECIFIC GPS SETTINGS

  LocationSettings _buildLocationSettings() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 5),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Veygo Ride',
          notificationText:
              'Your live location is being shared '
              'during an active ride.',
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        activityType: ActivityType.automotiveNavigation,
        distanceFilter: 0,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
        allowBackgroundLocationUpdates: true,
      );
    }

    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 0,
    );
  }

  // START TRACKING

  Future<void> startTracking({required int rideId}) async {
    if (_isStarting) return;

    if (_isTracking && _rideId == rideId) {
      return;
    }

    _isStarting = true;

    final generation = ++_generation;

    try {
      _isTracking = false;

      _cancelRetry();

      final oldSubscription = _positionSubscription;

      _positionSubscription = null;

      await oldSubscription?.cancel();

      if (generation != _generation) return;

      _rideId = rideId;
      _latestPosition = null;
      _retryAttempt = 0;

      _setMessage('Preparing GPS tracking...');

      final serviceEnabled = await Geolocator.isLocationServiceEnabled();

      if (generation != _generation) return;

      if (!serviceEnabled) {
        _rideId = null;

        _setMessage('Please turn on your device location.');

        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();

      if (generation != _generation) return;

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (generation != _generation) return;

      if (permission == LocationPermission.denied) {
        _rideId = null;

        _setMessage('Location permission was denied.');

        return;
      }

      if (permission == LocationPermission.deniedForever) {
        _rideId = null;

        _setMessage('Enable location permission in app settings.');

        return;
      }

      _isTracking = true;

      _setMessage('Waiting for GPS location...');

      _positionSubscription =
          Geolocator.getPositionStream(
            locationSettings: _buildLocationSettings(),
          ).listen(
            (position) {
              if (_isCurrent(generation)) {
                _onPosition(position, generation);
              }
            },
            onError: (Object error) {
              if (!_isCurrent(generation)) return;

              debugPrint('VEYGO TRACKING STREAM ERROR: $error');

              unawaited(
                stopTracking(message: 'Unable to receive GPS location.'),
              );
            },
            onDone: () {
              if (!_isCurrent(generation)) return;

              unawaited(stopTracking(message: 'GPS tracking was interrupted.'));
            },
          );

      debugPrint('VEYGO TRACKING: Started for ride $rideId.');

      // Acquire an initial fresh fix without blocking the live stream.
      unawaited(_acquireInitialPosition(generation));
    } catch (error) {
      if (generation == _generation) {
        await stopTracking(message: 'Unable to start GPS tracking.');

        debugPrint('VEYGO TRACKING START ERROR: $error');
      }
    } finally {
      _isStarting = false;
      notifyListeners();
    }
  }

  // INITIAL GPS ACQUISITION

  Future<void> _acquireInitialPosition(int generation) async {
    if (!_isCurrent(generation)) return;

    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );

      if (!_isCurrent(generation)) return;

      final latest = _latestPosition;

      if (latest != null && !position.timestamp.isAfter(latest.timestamp)) {
        return;
      }

      debugPrint('VEYGO TRACKING: Initial GPS fix received.');

      _onPosition(position, generation);
    } catch (error) {
      if (!_isCurrent(generation)) return;

      debugPrint('VEYGO TRACKING INITIAL GPS ERROR: $error');

      if (_latestPosition == null) {
        _setMessage('Waiting for GPS. Check device location and permissions.');
      }
    }
  }

  // RECEIVE GPS POSITION

  void _onPosition(Position position, int generation) {
    if (!_isCurrent(generation)) return;

    _latestPosition = position;

    if (_isUploading || (_retryTimer?.isActive ?? false)) {
      return;
    }

    unawaited(_uploadLatestPosition(generation));
  }

  // UPLOAD LOCATION

  Future<void> _uploadLatestPosition(int generation) async {
    if (!_isCurrent(generation) || _isUploading || _latestPosition == null) {
      return;
    }

    final position = _latestPosition!;
    final currentRideId = _rideId!;

    final age = DateTime.now().difference(position.timestamp);

    if (age.inMilliseconds < -5000 ||
        age.inMilliseconds > 20000 ||
        !position.accuracy.isFinite ||
        position.accuracy < 0 ||
        position.accuracy > 100 ||
        !position.latitude.isFinite ||
        !position.longitude.isFinite ||
        position.latitude < 31.62 ||
        position.latitude > 31.66 ||
        position.longitude < 74.79 ||
        position.longitude > 74.86) {
      _latestPosition = null;
      if (age.inMilliseconds < -5000 || age.inMilliseconds > 20000) {
        _setMessage('Waiting for a fresh GPS measurement.');
        debugPrint('VEYGO TRACKING: GPS rejected - stale timestamp.');
      } else if (!position.accuracy.isFinite ||
          position.accuracy < 0 ||
          position.accuracy > 100) {
        _setMessage('GPS accuracy is insufficient. Waiting for a better fix.');
        debugPrint('VEYGO TRACKING: GPS rejected - poor accuracy.');
      } else {
        _setMessage('GPS location is invalid or outside the service area.');
        debugPrint('VEYGO TRACKING: GPS rejected - invalid or outside campus.');
      }
      return;
    }

    _isUploading = true;

    try {
      await _locationService.sendLocation(
        rideId: currentRideId,
        latitude: position.latitude,
        longitude: position.longitude,
        accuracy: position.accuracy,
        measuredAtMs: position.timestamp.millisecondsSinceEpoch,
      );

      if (!_isCurrent(generation)) return;

      _cancelRetry();

      _retryAttempt = 0;

      _setMessage('Your location is being shared.');

      debugPrint('VEYGO TRACKING: Location uploaded.');
    } on LocationUploadException catch (error) {
      if (!_isCurrent(generation)) return;

      if (error.retryable) {
        _scheduleRetry(generation);
      } else {
        _cancelRetry();

        _retryAttempt = 0;

        final statusCode = error.statusCode;

        if (statusCode == 401 ||
            statusCode == 403 ||
            statusCode == 404 ||
            statusCode == 409) {
          await stopTracking(message: error.message);
        } else {
          _setMessage(error.message);
        }
      }
    } catch (error) {
      if (!_isCurrent(generation)) return;

      debugPrint('VEYGO TRACKING UPLOAD ERROR: $error');

      _setMessage('Unable to share your location.');
    } finally {
      _isUploading = false;

      if (_isTracking &&
          _rideId != null &&
          !(_retryTimer?.isActive ?? false) &&
          _latestPosition != null &&
          (generation != _generation ||
              !identical(_latestPosition, position))) {
        unawaited(_uploadLatestPosition(_generation));
      }
    }
  }

  // AUTOMATIC RETRY

  void _scheduleRetry(int generation) {
    if (!_isCurrent(generation)) return;

    _cancelRetry();

    final index = _retryAttempt < _retryDelays.length
        ? _retryAttempt
        : _retryDelays.length - 1;

    final delaySeconds = _retryDelays[index];

    if (_retryAttempt < _retryDelays.length - 1) {
      _retryAttempt++;
    }

    _setMessage(
      'Location upload interrupted. '
      'Retrying in $delaySeconds seconds...',
    );

    debugPrint(
      'VEYGO TRACKING: Retrying in '
      '$delaySeconds seconds.',
    );

    _retryTimer = Timer(Duration(seconds: delaySeconds), () {
      _retryTimer = null;

      if (!_isCurrent(generation)) return;

      unawaited(_uploadLatestPosition(generation));
    });
  }

  // CANCEL RETRY TIMER

  void _cancelRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  // UPDATE STATUS MESSAGE

  void _setMessage(String message) {
    _message = message;
    notifyListeners();
  }

  // STOP TRACKING

  Future<void> stopTracking({String message = 'GPS tracking stopped.'}) async {
    final generation = ++_generation;

    _isTracking = false;

    _cancelRetry();

    _retryAttempt = 0;
    _latestPosition = null;
    _rideId = null;

    final subscription = _positionSubscription;

    _positionSubscription = null;

    _setMessage(message);

    try {
      await subscription?.cancel();
    } catch (error) {
      debugPrint('VEYGO TRACKING STOP ERROR: $error');
    }

    if (generation == _generation) {
      debugPrint('VEYGO TRACKING: Stopped.');
    }
  }
}
