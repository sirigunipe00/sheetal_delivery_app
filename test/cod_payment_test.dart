import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sheetal_driver_app/core/format.dart';
import 'package:sheetal_driver_app/models/cod_payment.dart';
import 'package:sheetal_driver_app/models/delivery_order.dart';
import 'package:sheetal_driver_app/screens/cod/cod_wallet_screen.dart';
import 'package:sheetal_driver_app/screens/cod/order_payment_collection_screen.dart';
import 'package:sheetal_driver_app/services/driver_repository.dart';
import 'package:sheetal_driver_app/state/driver_scope.dart';
import 'package:sheetal_driver_app/state/driver_session.dart';

void main() {
  test('COD order enforces payment before delivery completion', () {
    final unpaidCod = DeliveryOrder.fromMap({
      'id': 'ord-1',
      'order_number': 'SHT101',
      'status': 'out_for_delivery',
      'payment_method': 'cod',
      'payment_status': 'pending',
      'total': 350,
      'customer_name': 'Riya',
      'delivery_address': 'Indiranagar',
      'created_at': '2026-11-26T05:00:00Z',
    });

    expect(unpaidCod.isCod, isTrue);
    expect(unpaidCod.isPaid, isFalse);
    expect(unpaidCod.needsCodCollection, isTrue);
    expect(unpaidCod.paymentLabel, 'Cash on delivery');

    final paidQr = unpaidCod.copyWith(
      paymentStatus: 'paid',
      codPaymentMethod: 'upi_qr',
      razorpayPaymentId: 'pay_123',
    );
    expect(paidQr.isPaid, isTrue);
    expect(paidQr.isPaidViaQr, isTrue);
    expect(paidQr.needsCodCollection, isFalse);
    expect(paidQr.paymentLabel, 'Paid via UPI QR');

    final paidCash = unpaidCod.copyWith(
      paymentStatus: 'paid',
      codPaymentMethod: 'cash',
    );
    expect(paidCash.isPaidViaCash, isTrue);
    expect(paidCash.paymentLabel, 'Cash collected');
  });

  test('DriverCodBalance computes availableToSettlePaise safely', () {
    final balance = DriverCodBalance.fromMap({
      'driver_id': 'drv-1',
      'total_cash_collected_paise': 150000,
      'total_upi_qr_collected_paise': 90000,
      'total_settled_paise': 50000,
      'pending_settlement_paise': 30000,
      'cash_outstanding_paise': 100000,
    });

    expect(balance.availableToSettlePaise, 70000);
    expect(paiseToRupees(balance.cashOutstandingPaise), '₹1000');
    expect(paiseToRupees(12550), '₹125.50');
  });

  test('CodQrSession parses expiration and active status accurately', () {
    final future = DateTime.now().add(const Duration(minutes: 10)).toUtc();
    final activeQr = CodQrSession.fromMap({
      'id': 'qr-row-1',
      'order_id': 'ord-1',
      'driver_id': 'drv-1',
      'razorpay_qr_id': 'qr_HMsVL8HOpbMcjU',
      'image_url': 'https://rzp.io/i/BWcUVrLp',
      'amount_paise': 35000,
      'status': 'active',
      'expires_at': future.toIso8601String(),
    });

    expect(activeQr.isActive, isTrue);
    expect(activeQr.isExpired, isFalse);
    expect(activeQr.isPaid, isFalse);
    expect(activeQr.remainingTime.inSeconds, greaterThan(0));
  });

  testWidgets('OrderPaymentCollectionScreen renders UPI QR and Cash methods', (
    tester,
  ) async {
    final session = DriverSession(repository: DriverRepository());
    addTearDown(session.dispose);

    final order = DeliveryOrder.fromMap({
      'id': 'ord-ui-1',
      'order_number': 'SHT999',
      'status': 'out_for_delivery',
      'payment_method': 'cod',
      'payment_status': 'pending',
      'total': 280,
      'customer_name': 'Kiran',
      'delivery_address': 'Koramangala',
      'created_at': '2026-11-26T05:00:00Z',
    });

    await tester.pumpWidget(
      DriverScope(
        session: session,
        child: MaterialApp(
          home: OrderPaymentCollectionScreen(order: order),
        ),
      ),
    );

    expect(find.text('₹280'), findsOneWidget);
    expect(find.text('Pay via UPI QR'), findsOneWidget);
    expect(find.text('Cash Payment'), findsOneWidget);
  });

  testWidgets('CodWalletScreen displays outstanding cash and ledger summary', (
    tester,
  ) async {
    final session = DriverSession(repository: DriverRepository());
    addTearDown(session.dispose);
    session.codWallet = CodWalletSummary(
      balance: const DriverCodBalance(
        driverId: 'd-1',
        totalCashCollectedPaise: 100000,
        totalUpiQrCollectedPaise: 45000,
        totalSettledPaise: 40000,
        pendingSettlementPaise: 20000,
        cashOutstandingPaise: 60000,
      ),
      collections: const [],
      settlements: const [],
      ledger: [
        FinancialLedgerEntry(
          id: 'l-1',
          driverId: 'd-1',
          entryType: 'cod_cash_collected',
          amountPaise: 25000,
          cashDeltaPaise: 25000,
          balanceAfterPaise: 60000,
          description: 'Physical cash collected for Order #SHT101',
          createdAt: DateTime(2026, 11, 26, 10, 30),
        ),
      ],
    );

    await tester.pumpWidget(
      DriverScope(
        session: session,
        child: const MaterialApp(
          home: CodWalletScreen(embedded: false),
        ),
      ),
    );

    expect(find.text('COD Wallet'), findsOneWidget);
    expect(find.text('₹600'), findsOneWidget);
    expect(find.text('₹450'), findsOneWidget);
    expect(find.text('Settle Cash'), findsOneWidget);
    expect(find.text('Physical cash collected for Order #SHT101'), findsOneWidget);
  });
}
