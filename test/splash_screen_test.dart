import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sheetal_driver_app/screens/splash_screen.dart';
import 'package:sheetal_driver_app/widgets/delivery_loader.dart';

void main() {
  testWidgets('SplashScreen renders branding, partner badge, and DeliveryLoader',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SplashScreen(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Sheetal Mart'), findsOneWidget);
    expect(find.text('DELIVERY PARTNER'), findsOneWidget);
    expect(find.text('Fast • Fresh • On-Time Deliveries'), findsOneWidget);
    expect(find.byType(DeliveryLoader), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
