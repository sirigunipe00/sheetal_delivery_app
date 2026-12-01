import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sheetal_driver_app/core/format.dart';
import 'package:sheetal_driver_app/models/delivery_order.dart';
import 'package:sheetal_driver_app/models/delivery_store.dart';
import 'package:sheetal_driver_app/state/driver_session.dart';

void main() {
  test('reads a customer order from the shared Supabase shape', () {
    final order = DeliveryOrder.fromMap({
      'id': 'abc',
      'order_number': 'SHT100001',
      'status': 'placed',
      'store_status': 'accepted',
      'payment_method': 'online',
      'payment_status': 'paid',
      'total': 240,
      'subtotal': 200,
      'delivery_fee': 30,
      'handling_fee': 10,
      'customer_name': 'Asha',
      'customer_phone': '9876543210',
      'delivery_address': '12, Indiranagar, Bengaluru',
      'delivery_lat': 12.97,
      'delivery_lng': 77.64,
      'created_at': '2026-11-13T05:00:00Z',
      'items': [
        {
          'product_name': 'Chocolate Chips',
          'unit_label': '120 ml',
          'unit_price': 40,
          'quantity': 2,
          'line_total': 80,
        }
      ],
    });

    expect(order.customerName, 'Asha');
    expect(order.items, hasLength(1));
    expect(order.items.first.name, 'Chocolate Chips');
    expect(order.latitude, 12.97);
    expect(order.longitude, 77.64);
    expect(order.isAvailable, isTrue);
    expect(order.itemSummary, '2 × Chocolate Chips');
    expect(rupees(order.total), '₹240');
  });

  test('prefers order items over an empty relation', () {
    final order = DeliveryOrder.fromMap({
      'id': 'def',
      'status': 'preparing',
      'driver_id': 'partner-1',
      'order_items': [],
      'items': [
        {
          'product_name': 'Kulfi',
          'quantity': 1,
          'unit_price': 50,
          'line_total': 50,
        }
      ],
    });

    expect(order.isAvailable, isFalse);
    expect(order.items.single.name, 'Kulfi');
    expect(order.isPacked, isFalse);
    expect(order.statusLabel, 'Store is packing');
  });

  test('unlocks pickup once the store marks the order packed', () {
    final order = DeliveryOrder.fromMap({
      'id': 'ghi',
      'status': 'preparing',
      'driver_id': 'partner-1',
      'store_status': 'accepted',
      'store_packed_at': '2026-11-30T11:20:00+00:00',
    });

    expect(order.isPacked, isTrue);
    expect(order.statusLabel, 'Packed · ready for pickup');
  });

  test('computes ₹10 per km earnings and store zone status', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final session = DriverSession();
    session.assignedStore = const DeliveryStore(
      name: 'Sheetal Mart · Labbipet',
      phone: '9000000000',
      address: 'Tikkle Road, Labbipet, Vijayawada',
      latitude: 16.5062,
      longitude: 80.6480,
    );

    // Driver 5 km away -> outside store zone
    session.position = Position(
      latitude: 16.5511,
      longitude: 80.6480,
      timestamp: DateTime.now(),
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
    expect(session.isInStoreZone, isFalse);

    // Driver at store -> inside store zone
    session.position = Position(
      latitude: 16.5065,
      longitude: 80.6482,
      timestamp: DateTime.now(),
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
    expect(session.isInStoreZone, isTrue);

    // Order ~5 km from store -> ₹50 earned at ₹10/km
    final order = DeliveryOrder.fromMap({
      'id': 'ord-5km',
      'order_number': 'SHT008128',
      'status': 'delivered',
      'delivery_lat': 16.5511,
      'delivery_lng': 80.6480,
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    });
    expect(session.earningForOrder(order), 50);

    session.history = [order];
    expect(session.deliveriesToday, 1);
    expect(session.earningsToday, 50);

    session.dispose();
  });
}
