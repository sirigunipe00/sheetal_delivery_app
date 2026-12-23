import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';

class LocationDisclosure {
  LocationDisclosure._();

  static final navigatorKey = GlobalKey<NavigatorState>();
  static const _consentKey = 'background_location_disclosure_accepted';

  static bool? _accepted;
  static Future<bool>? _pending;

  static Future<bool> hasConsent() async {
    if (_accepted != null) return _accepted!;
    try {
      final prefs = await SharedPreferences.getInstance();
      _accepted = prefs.getBool(_consentKey) ?? false;
    } catch (_) {
      _accepted = false;
    }
    return _accepted!;
  }

  static Future<bool> ensureAccepted() {
    final pending = _pending;
    if (pending != null) return pending;
    final request = _ensureAccepted();
    _pending = request;
    return request.whenComplete(() {
      if (identical(_pending, request)) _pending = null;
    });
  }

  static Future<bool> _ensureAccepted() async {
    if (await hasConsent()) return true;
    final context = navigatorKey.currentContext;
    if (context == null || !context.mounted) return false;

    final agreed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return PopScope(
          canPop: false,
          child: AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            icon: const Icon(
              Icons.location_on_rounded,
              color: AppColors.primary,
              size: 36,
            ),
            title: const Text(
              'Allow location access',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: AppColors.plum,
              ),
            ),
            content: const Text(
              'Sheetal Delivery Partner collects location data to share your '
              'live location with the customer during an active delivery, '
              'including when the app is closed or not in use.\n\n'
              'This lets the customer see you moving on the order tracking map. '
              'Location is also used while you are online to send nearby '
              'delivery requests.\n\n'
              'Background location is used only while a delivery is in progress '
              'and stops when the delivery is completed or cancelled.',
              style: TextStyle(
                color: AppColors.plum,
                height: 1.4,
                fontSize: 14.5,
              ),
            ),
            actionsAlignment: MainAxisAlignment.spaceBetween,
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Not now'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                ),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Agree and continue'),
              ),
            ],
          ),
        );
      },
    );

    if (agreed == true) {
      _accepted = true;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_consentKey, true);
      } catch (_) {}
      return true;
    }
    return false;
  }
}
