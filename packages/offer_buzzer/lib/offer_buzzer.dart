import 'package:flutter/services.dart';

/// Starts and stops the Android foreground buzzer that keeps looping
/// `store_buzzer.wav` while a delivery offer is waiting.
class OfferBuzzer {
  OfferBuzzer._();

  static const _channel = MethodChannel(
    'in.easycloud.sheetal_partner/offer_buzzer',
  );

  static Future<void> start() => _channel.invokeMethod<void>('start');

  static Future<void> stop() => _channel.invokeMethod<void>('stop');
}
