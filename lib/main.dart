import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:sheetal_driver_app/app.dart';
import 'package:sheetal_driver_app/core/auth_redirect.dart';
import 'package:sheetal_driver_app/core/supabase_config.dart';
import 'package:sheetal_driver_app/firebase_options.dart';
import 'package:sheetal_driver_app/services/offer_alert_service.dart';
import 'package:sheetal_driver_app/services/push_service.dart';
import 'package:sheetal_driver_app/state/driver_session.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final session = DriverSession();

  // Render the branded splash screen immediately while services boot.
  runApp(SheetalDriverApp(session: session));
  unawaited(_bootstrap(session));
}

Future<void> _bootstrap(DriverSession session) async {
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    debugPrint('Firebase initialization notice: $e');
  }
  try {
    await OfferAlertService.instance.init();
    await PushService.instance.init();
  } catch (e) {
    debugPrint('Firebase init notice: $e');
  }

  try {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.anonKey,
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
      ),
    );
  } catch (error) {
    session.failBoot(error);
    return;
  }

  PushService.instance.attach(session);

  // Catch password-recovery deep links as early as possible (cold start).
  Supabase.instance.client.auth.onAuthStateChange.listen((data) {
    if (data.event == AuthChangeEvent.passwordRecovery &&
        PasswordRecoveryGate.shouldOpenReset) {
      PasswordRecoveryGate.activate();
      session.refreshUi();
    }
  });

  // Cold start can restore an expired access token before the refresh finishes.
  // Refresh first so the partner profile query is authenticated.
  final current = Supabase.instance.client.auth.currentSession;
  if (current != null && current.isExpired) {
    try {
      await Supabase.instance.client.auth.refreshSession();
    } catch (_) {}
  }

  await session.restore();
}
