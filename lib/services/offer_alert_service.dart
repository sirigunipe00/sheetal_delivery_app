import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:offer_buzzer/offer_buzzer.dart';
import 'package:sheetal_driver_app/models/delivery_order.dart';
import 'package:sheetal_driver_app/models/delivery_store.dart';

/// Payload actions from lock-screen notification buttons.
enum OfferNotifAction { open, accept, reject }

class OfferNotifEvent {
  const OfferNotifEvent(this.orderId, this.action);
  final String orderId;
  final OfferNotifAction action;
}

typedef OfferNotifHandler = Future<void> Function(OfferNotifEvent event);

/// Lock-screen / background notifications + foreground ringing alert.
///
/// Uses the same `store_buzzer.wav` asset as the Store app so every delivery
/// partner hears one consistent order-alert sound.
class OfferAlertService {
  OfferAlertService._();
  static final OfferAlertService instance = OfferAlertService._();

  /// New id required — Android never updates sound on an existing channel.
  static const channelId = 'delivery_offers_buzzer';
  static const _legacyChannelId = 'delivery_offers_alert';
  static const _notifId = 71001;
  static const _buzzerAsset = 'sounds/store_buzzer.wav';
  static const _buzzerSound = RawResourceAndroidNotificationSound('store_buzzer');

  final _plugin = FlutterLocalNotificationsPlugin();
  final AudioPlayer _buzzer = AudioPlayer();
  OfferNotifHandler? onEvent;
  bool _ready = false;
  bool _audioReady = false;
  Timer? _ringTimer;
  bool _ringing = false;
  int _lastNotifId = _notifId;

  Future<void> init({OfferNotifHandler? handler}) async {
    onEvent = handler ?? onEvent;
    if (_ready) return;
    try {
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      const ios = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      await _plugin.initialize(
        const InitializationSettings(android: android, iOS: ios),
        onDidReceiveNotificationResponse: _onResponse,
        onDidReceiveBackgroundNotificationResponse:
            offerNotificationTapBackground,
      );

      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.requestNotificationsPermission();
      await androidPlugin?.requestFullScreenIntentPermission();
      await androidPlugin?.createNotificationChannel(
        AndroidNotificationChannel(
          channelId,
          'Delivery offers',
          description: 'Store buzzer alerts for new nearby delivery requests',
          importance: Importance.max,
          playSound: true,
          sound: _buzzerSound,
          enableVibration: true,
          audioAttributesUsage: AudioAttributesUsage.alarm,
          vibrationPattern: Int64List.fromList([0, 600, 400, 600, 400, 800]),
        ),
      );
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          _legacyChannelId,
          'Delivery offers (alert)',
          description: 'Muted — use Delivery offers instead',
          importance: Importance.none,
          playSound: false,
          enableVibration: false,
        ),
      );
      await _prepareBuzzer();
      _ready = true;
    } catch (e) {
      debugPrint('[OfferAlert] init failed: $e');
    }
  }

  Future<void> _prepareBuzzer() async {
    if (_audioReady) return;
    try {
      await AudioPlayer.global.setAudioContext(
        AudioContext(
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.playback,
            options: {AVAudioSessionOptions.mixWithOthers},
          ),
          android: const AudioContextAndroid(
            isSpeakerphoneOn: true,
            stayAwake: true,
            contentType: AndroidContentType.sonification,
            usageType: AndroidUsageType.alarm,
            audioFocus: AndroidAudioFocus.gain,
          ),
        ),
      );
      await _buzzer.setReleaseMode(ReleaseMode.loop);
      await _buzzer.setVolume(1);
      _audioReady = true;
    } catch (e) {
      debugPrint('[OfferAlert] buzzer prepare failed: $e');
    }
  }

  /// Consume cold-start notification tap (Accept / Reject / open).
  Future<OfferNotifEvent?> takeLaunchEvent() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details?.didNotificationLaunchApp != true) return null;
    return _eventFrom(details!.notificationResponse);
  }

  /// Lock screen / background: single system notification with Accept / Reject.
  Future<void> showLockScreenOffer({
    required DeliveryOrder order,
    required DeliveryStore store,
    String? distanceToStoreKm,
    String? distanceToCustomerKm,
    String? tripDistanceKm,
  }) async {
    if (!_ready) await init();
    final amount = order.total.round();
    final customer = order.customerName.trim().isEmpty
        ? 'Customer'
        : order.customerName.trim();
    final title = amount > 0
        ? 'New Sheetal delivery · ₹$amount'
        : 'New Sheetal delivery';
    final distanceLine = [
      if (distanceToStoreKm != null && distanceToStoreKm.isNotEmpty)
        'Store $distanceToStoreKm',
      if (distanceToCustomerKm != null && distanceToCustomerKm.isNotEmpty)
        'Customer $distanceToCustomerKm',
      if (tripDistanceKm != null && tripDistanceKm.isNotEmpty)
        'Trip $tripDistanceKm',
    ].join(' · ');
    final body = [
      'Pickup: ${store.name}',
      'Drop: $customer',
      if (order.address.isNotEmpty) order.address,
      if (amount > 0) 'Amount: ₹$amount · ${order.paymentLabel}',
      if (distanceLine.isNotEmpty) distanceLine,
    ].join('\n');

    final android = AndroidNotificationDetails(
      channelId,
      'Delivery offers',
      channelDescription: 'Store buzzer alerts for new nearby delivery requests',
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.call,
      fullScreenIntent: true,
      visibility: NotificationVisibility.public,
      playSound: true,
      sound: _buzzerSound,
      enableVibration: true,
      vibrationPattern: Int64List.fromList([0, 600, 400, 600, 400, 800]),
      audioAttributesUsage: AudioAttributesUsage.alarm,
      ticker: 'New delivery offer',
      onlyAlertOnce: true,
      styleInformation: BigTextStyleInformation(
        body,
        contentTitle: title,
        summaryText: order.orderNumber.isEmpty ? null : '#${order.orderNumber}',
      ),
      actions: const [
        AndroidNotificationAction(
          'accept',
          'ACCEPT',
          showsUserInterface: true,
          cancelNotification: true,
        ),
        AndroidNotificationAction(
          'reject',
          'REJECT',
          showsUserInterface: true,
          cancelNotification: true,
        ),
      ],
    );

    // Stable id per order so duplicates replace instead of stacking.
    final notifId = (order.id.hashCode & 0x7fffffff);
    _lastNotifId = notifId == 0 ? _notifId : notifId;
    await _plugin.cancel(_notifId);
    await _plugin.cancel(_lastNotifId);
    await _plugin.show(
      _lastNotifId,
      title,
      body,
      NotificationDetails(
        android: android,
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
      ),
      payload: 'offer:${order.id}',
    );
  }

  Future<void> cancelOfferNotification() async {
    await _plugin.cancel(_lastNotifId);
    await _plugin.cancel(_notifId);
  }

  /// Store manually assigned this rider — inform (no Accept/Reject).
  Future<void> showAssignedOrder({
    required DeliveryOrder order,
    required DeliveryStore store,
  }) async {
    if (!_ready) await init();
    final amount = order.total.round();
    final customer = order.customerName.trim().isEmpty
        ? 'Customer'
        : order.customerName.trim();
    final number = order.orderNumber.trim().isEmpty
        ? ''
        : '#${order.orderNumber.trim()}';
    final title = number.isEmpty
        ? 'Order assigned to you'
        : 'Order $number assigned to you';
    final body = [
      'Pickup: ${store.name}',
      'Drop: $customer',
      if (order.address.isNotEmpty) order.address,
      if (amount > 0) 'Amount: ₹$amount · ${order.paymentLabel}',
      'Open the app and head to the store.',
    ].join('\n');

    final android = AndroidNotificationDetails(
      channelId,
      'Delivery offers',
      channelDescription: 'Store buzzer alerts for new nearby delivery requests',
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.message,
      fullScreenIntent: true,
      visibility: NotificationVisibility.public,
      playSound: true,
      sound: _buzzerSound,
      enableVibration: true,
      vibrationPattern: Int64List.fromList([0, 600, 400, 600]),
      audioAttributesUsage: AudioAttributesUsage.notification,
      ticker: 'Order assigned',
      onlyAlertOnce: true,
      styleInformation: BigTextStyleInformation(
        body,
        contentTitle: title,
        summaryText: number.isEmpty ? null : number,
      ),
    );

    final notifId = (order.id.hashCode & 0x7fffffff);
    _lastNotifId = notifId == 0 ? _notifId : notifId;
    await _plugin.cancel(_notifId);
    await _plugin.cancel(_lastNotifId);
    await _plugin.show(
      _lastNotifId,
      title,
      body,
      NotificationDetails(
        android: android,
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
      ),
      payload: 'assigned:${order.id}',
    );
  }

  /// Foreground: loop the shared store buzzer until accept/reject.
  Future<void> startForegroundRing() async {
    if (_ringing) return;
    _ringing = true;
    await HapticFeedback.heavyImpact();
    await _stopNativeBuzzer();
    try {
      await _prepareBuzzer();
      await _buzzer.stop();
      await _buzzer.setReleaseMode(ReleaseMode.loop);
      await _buzzer.setVolume(1);
      await _buzzer.play(AssetSource(_buzzerAsset));
    } catch (e) {
      debugPrint('[OfferAlert] buzzer play failed: $e');
      _ringTimer?.cancel();
      _ringTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        SystemSound.play(SystemSoundType.alert);
        HapticFeedback.heavyImpact();
      });
    }
  }

  /// Closed / background: keep looping even after the FCM isolate exits.
  Future<void> startBackgroundRing() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await OfferBuzzer.start();
        return;
      } catch (e) {
        debugPrint('[OfferAlert] native buzzer start failed: $e');
      }
    }
    await startForegroundRing();
  }

  Future<void> stopForegroundRing() async {
    _ringing = false;
    _ringTimer?.cancel();
    _ringTimer = null;
    await _stopNativeBuzzer();
    try {
      await _buzzer.stop();
    } catch (_) {}
  }

  Future<void> _stopNativeBuzzer() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await OfferBuzzer.stop();
    } catch (_) {}
  }

  void _onResponse(NotificationResponse response) {
    final event = _eventFrom(response);
    if (event == null || onEvent == null) return;
    unawaited(onEvent!(event));
  }

  static OfferNotifEvent? _eventFrom(NotificationResponse? response) {
    if (response == null) return null;
    final payload = response.payload ?? '';
    String? orderId;
    var assigned = false;
    if (payload.startsWith('offer:')) {
      orderId = payload.substring(6);
    } else if (payload.startsWith('assigned:')) {
      orderId = payload.substring(9);
      assigned = true;
    } else if (payload.isNotEmpty) {
      orderId = payload;
    }
    if (orderId == null || orderId.isEmpty) return null;
    // Store assignment has no Accept/Reject — always open active trip.
    if (assigned) {
      return OfferNotifEvent(orderId, OfferNotifAction.open);
    }
    final actionId = response.actionId;
    if (actionId == 'accept') {
      return OfferNotifEvent(orderId, OfferNotifAction.accept);
    }
    if (actionId == 'reject') {
      return OfferNotifEvent(orderId, OfferNotifAction.reject);
    }
    return OfferNotifEvent(orderId, OfferNotifAction.open);
  }
}

@pragma('vm:entry-point')
void offerNotificationTapBackground(NotificationResponse response) {
  debugPrint(
    '[OfferAlert] background tap ${response.actionId} ${response.payload}',
  );
}
