import 'dart:async';

import 'package:flutter/widgets.dart';

import 'driver_availability_session_controller.dart';

class AvailabilityLifecycleService with WidgetsBindingObserver {
  AvailabilityLifecycleService._();

  static final AvailabilityLifecycleService instance =
      AvailabilityLifecycleService._();

  final DriverAvailabilitySessionController _controller =
      DriverAvailabilitySessionController.instance;

  bool _attached = false;
  bool _foreground = true;
  bool _transitioning = false;

  bool? _pendingForeground;

  int _generation = 0;

  Future<void>? _transitionFuture;

  AppLifecycleState? _lastState;

  // ==============================================
  // PUBLIC GETTERS
  // ==============================================

  bool get isAttached => _attached;

  bool get isForeground => _foreground;

  bool get isBackground => !_foreground;

  bool get isTransitioning => _transitioning;

  AppLifecycleState? get lifecycleState => _lastState;

  // ==============================================
  // ATTACH LIFECYCLE OBSERVER
  // ==============================================

  void attach() {
    if (_attached) return;

    ++_generation;

    _attached = true;

    final state = WidgetsBinding.instance.lifecycleState;

    _lastState = state;

    _foreground =
        state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;

    WidgetsBinding.instance.addObserver(this);

    if (_controller.initialized) {
      _requestTransition(_foreground);
    }
  }

  // ==============================================
  // APPLICATION LIFECYCLE EVENTS
  // ==============================================

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_attached) return;

    _lastState = state;

    switch (state) {
      case AppLifecycleState.resumed:
        _requestTransition(true);
        break;

      case AppLifecycleState.inactive:
        // Inactive can occur during permission dialogs,
        // notification shade access or system overlays.
        //
        // Do not grant a background lease solely
        // because the application became inactive.
        break;

      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _requestTransition(false);
        break;

      case AppLifecycleState.detached:
        // Lifecycle callbacks are not guaranteed
        // during force-stop or process termination.
        _requestTransition(false);
        break;
    }
  }

  // ==============================================
  // REQUEST LIFECYCLE TRANSITION
  // ==============================================

  void _requestTransition(bool foreground) {
    if (!_attached) return;

    if (_foreground == foreground &&
        _pendingForeground == null &&
        !_transitioning &&
        _controller.isForeground == foreground) {
      return;
    }

    _foreground = foreground;
    _pendingForeground = foreground;

    if (_transitioning) return;

    final generation = _generation;

    final operation = _processTransitions(generation);

    _transitionFuture = operation;

    unawaited(operation);
  }

  // ==============================================
  // PROCESS SERIALIZED TRANSITIONS
  // ==============================================

  Future<void> _processTransitions(int generation) async {
    _transitioning = true;

    try {
      while (_attached &&
          generation == _generation &&
          _pendingForeground != null) {
        final foreground = _pendingForeground!;

        _pendingForeground = null;

        if (!_controller.initialized || _controller.isShuttingDown) {
          continue;
        }

        try {
          if (foreground) {
            await _controller.enterForeground();
          } else {
            await _controller.enterBackground();
          }
        } catch (_) {
          // The availability controller and backend
          // remain responsible for session expiry.
          debugPrint('Veygo availability lifecycle transition failed.');
        }
      }
    } finally {
      _transitioning = false;
      _transitionFuture = null;

      if (_attached && _pendingForeground != null) {
        _requestTransition(_pendingForeground!);
      }
    }
  }

  // ==============================================
  // SYNCHRONIZE CURRENT APPLICATION STATE
  // ==============================================

  Future<void> synchronize() async {
    if (!_attached || !_controller.initialized) {
      return;
    }

    final state = WidgetsBinding.instance.lifecycleState;

    _lastState = state;

    if (state == AppLifecycleState.inactive) {
      return;
    }

    final foreground = state == null || state == AppLifecycleState.resumed;

    _requestTransition(foreground);

    await waitForTransition();
  }

  // ==============================================
  // IOS BACKGROUND AVAILABILITY PREFERENCE
  // ==============================================

  void setIOSBackgroundAvailability(bool enabled) {
    _controller.setBackgroundLeaseAllowed(enabled);
  }

  bool get iosBackgroundAvailabilityEnabled =>
      _controller.backgroundLeaseAllowed;

  // ==============================================
  // WAIT FOR CURRENT TRANSITION
  // ==============================================

  Future<void> waitForTransition() async {
    while (_transitionFuture != null) {
      final operation = _transitionFuture;

      if (operation != null) {
        await operation;
      }
    }
  }

  // ==============================================
  // DETACH LIFECYCLE OBSERVER
  // ==============================================

  Future<void> detach() async {
    if (_attached) {
      _attached = false;

      ++_generation;

      _pendingForeground = null;

      WidgetsBinding.instance.removeObserver(this);
    }

    await waitForTransition();

    _lastState = null;
    _foreground = false;
  }

  // ==============================================
  // LOGOUT CLEANUP
  // ==============================================

  Future<void> shutdown() async {
    // Stop receiving lifecycle events immediately.

    if (_attached) {
      _attached = false;

      ++_generation;

      _pendingForeground = null;

      WidgetsBinding.instance.removeObserver(this);
    }

    // Invalidate the availability session before
    // waiting for outstanding lifecycle operations.

    try {
      await _controller.shutdown();
    } finally {
      await waitForTransition();

      _pendingForeground = null;
      _lastState = null;
      _foreground = false;
    }
  }
}
