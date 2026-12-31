import 'package:veygo_ride/core/design/veygo_theme.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'firebase_options.dart';

import 'core/config/app_config.dart';
import 'core/network/api_config.dart';
import 'core/location/location_permission_gate.dart';
import 'core/routing/app_router.dart';
import 'core/widgets/veygo_startup_splash.dart';
import 'core/theme/app_theme.dart';

import 'services/push_notification_service.dart';
import 'services/driver_discovery_lifecycle_service.dart';

// ==============================================
// APPLICATION INITIALIZATION
// ==============================================

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Reject invalid environment configuration before initialization.
  ApiConfig.validate();

  // Initialize Firebase.

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Register background notification handler.

  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

  // Initialize notifications.

  try {
    await PushNotificationService.instance.initialize();
  } catch (error) {
    debugPrint('VEYGO NOTIFICATION INITIALIZATION ERROR: $error');
  }

  // Initialize global driver discovery lifecycle.

  DriverDiscoveryLifecycleService.instance.attach();

  // Start the application.

  runApp(const ProviderScope(child: VeygoApp()));
}

// ==============================================
// VEYGO APPLICATION
// ==============================================

class VeygoApp extends StatelessWidget {
  const VeygoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: AppConfig.appName,

      debugShowCheckedModeBanner: false,

      theme: VeygoTheme.light(base: AppTheme.lightTheme),

      routerConfig: appRouter,

      builder: (context, child) {
        return VeygoStartupSplash(
          child: LocationPermissionGate(
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
    );
  }
}
