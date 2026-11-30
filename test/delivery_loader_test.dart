import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sheetal_driver_app/widgets/delivery_loader.dart';

void main() {
  testWidgets('DeliveryLoader renders delivery icon, label, and cycles icons',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: DeliveryLoader(label: 'Finding route...'),
          ),
        ),
      ),
    );

    expect(find.text('Finding route...'), findsOneWidget);
    expect(find.byIcon(Icons.two_wheeler_rounded), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // Advance past one 850ms cycle so it transitions to the next delivery icon.
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.delivery_dining_rounded), findsOneWidget);
  });

  testWidgets('DeliveryLoader.compact renders without overflow at small size',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: DeliveryLoader.compact(size: 18, color: Colors.white),
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.two_wheeler_rounded), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
