import 'package:sheetal_driver_app/models/delivery_order.dart';
import 'package:sheetal_driver_app/models/delivery_store.dart';
import 'package:url_launcher/url_launcher.dart';

class ExternalLinks {
  const ExternalLinks._();

  static Future<bool> call(String phone) async {
    final digits = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (digits.isEmpty) return false;
    return launchUrl(Uri.parse('tel:$digits'));
  }

  /// Opens Google Maps directions from the partner's current location to the
  /// **order placement address** (not a default/profile GPS pin).
  static Future<bool> navigate(
    DeliveryOrder order, {
    double? originLat,
    double? originLng,
  }) async {
    final address = order.address.trim();
    // Prefer the human order address so Maps geocodes the drop correctly.
    // Stored lat/lng can be wrong when checkout previously saved device GPS.
    final destination = address.isNotEmpty
        ? Uri.encodeComponent(address)
        : (order.latitude != null && order.longitude != null
            ? '${order.latitude},${order.longitude}'
            : '');
    if (destination.isEmpty) return false;

    final origin = (originLat != null && originLng != null)
        ? '&origin=$originLat,$originLng'
        : '';

    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1$origin&destination=$destination&travelmode=driving',
    );
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Opens turn-by-turn navigation to the store (pickup).
  static Future<bool> navigateToStore(DeliveryStore store) async {
    final uri = store.latitude != null && store.longitude != null
        ? Uri.parse(
            'https://www.google.com/maps/dir/?api=1&destination=${store.latitude},${store.longitude}&travelmode=driving',
          )
        : Uri.parse(
            'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent('${store.name}, ${store.address}')}',
          );
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
