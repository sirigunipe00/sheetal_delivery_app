import 'package:flutter/material.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';
import 'package:sheetal_driver_app/core/format.dart';
import 'package:sheetal_driver_app/models/delivery_order.dart';
import 'package:sheetal_driver_app/screens/cod/cash_collection_screen.dart';
import 'package:sheetal_driver_app/screens/cod/dynamic_qr_payment_screen.dart';
import 'package:sheetal_driver_app/screens/cod/payment_result_screen.dart';
import 'package:sheetal_driver_app/state/driver_scope.dart';
import 'package:sheetal_driver_app/widgets/gradient_app_bar.dart';

class OrderPaymentCollectionScreen extends StatelessWidget {
  const OrderPaymentCollectionScreen({super.key, required this.order});

  final DeliveryOrder order;

  @override
  Widget build(BuildContext context) {
    final session = DriverScope.of(context);
    final liveOrder = session.active?.id == order.id ? session.active! : order;

    if (liveOrder.isPaid) {
      return PaymentResultScreen(
        order: liveOrder,
        isSuccess: true,
        collectionMethod: liveOrder.codPaymentMethod ?? 'upi_qr',
        amountPaise: liveOrder.total * 100,
        paymentId: liveOrder.razorpayPaymentId,
      );
    }

    return Scaffold(
      appBar: GradientAppBar(
        title: Text('Collect Payment · #${liveOrder.orderNumber}'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: AppColors.headerGradient,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'PAYABLE ON DELIVERY',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  rupees(liveOrder.total),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 40,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${liveOrder.customerName} · ${liveOrder.pieceCount} items',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Ask customer how they want to pay',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.plum,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Order can be marked delivered only after verified payment collection.',
            style: TextStyle(color: AppColors.muted, height: 1.35),
          ),
          const SizedBox(height: 14),
          _PaymentOptionCard(
            icon: Icons.qr_code_2_rounded,
            accent: AppColors.primary,
            badge: 'DIRECT TO MERCHANT',
            title: 'Pay via UPI QR',
            subtitle:
                'Generate a live Razorpay QR for exact ${rupees(liveOrder.total)}. Customer scans with GPay, PhonePe, Paytm or any UPI app.',
            footnote: '₹0 added to your cash-in-hand balance.',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => DynamicQrPaymentScreen(order: liveOrder),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          _PaymentOptionCard(
            icon: Icons.payments_outlined,
            accent: AppColors.online,
            badge: 'CASH IN HAND',
            title: 'Cash Payment',
            subtitle:
                'Collect ${rupees(liveOrder.total)} physical cash from customer and confirm handover.',
            footnote:
                '${rupees(liveOrder.total)} added to your COD cash outstanding until settled with admin.',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => CashCollectionScreen(order: liveOrder),
                ),
              );
            },
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF4FA),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.line),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.verified_user_outlined, color: AppColors.primaryDark, size: 20),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Security rule: Never accept screenshots or manually entered UPI transaction IDs. Always wait for live server confirmation on the QR screen.',
                    style: TextStyle(
                      color: AppColors.plum,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PaymentOptionCard extends StatelessWidget {
  const _PaymentOptionCard({
    required this.icon,
    required this.accent,
    required this.badge,
    required this.title,
    required this.subtitle,
    required this.footnote,
    required this.onTap,
  });

  final IconData icon;
  final Color accent;
  final String badge;
  final String title;
  final String subtitle;
  final String footnote;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.line),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: accent, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        badge,
                        style: TextStyle(
                          color: accent,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppColors.plum,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.muted,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      footnote,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}
