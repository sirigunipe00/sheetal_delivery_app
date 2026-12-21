import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sheetal_driver_app/core/supabase_config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Keeps publishing partner GPS while a delivery is active, even if the
/// partner leaves the app. Android uses a native foreground location service.
class LiveLocationPublisher {
  LiveLocationPublisher._();

  static const _channel = MethodChannel(
    'in.easycloud.sheetal_partner/live_location',
  );

  static Future<void> start(String driverId) async {
    if (kIsWeb || !Platform.isAndroid || driverId.isEmpty) return;
    final session = Supabase.instance.client.auth.currentSession;
    final refresh = session?.refreshToken;
    if (session == null || refresh == null || refresh.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('start', {
        'driverId': driverId,
        'accessToken': session.accessToken,
        'refreshToken': refresh,
        'supabaseUrl': SupabaseConfig.url,
        'anonKey': SupabaseConfig.anonKey,
      });
    } catch (e) {
      debugPrint('[LiveLocation] start failed: $e');
    }
  }

  static Future<void> stop() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (e) {
      debugPrint('[LiveLocation] stop failed: $e');
    }
  }
}
