import 'package:flutter/material.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';
import 'package:sheetal_driver_app/core/format.dart';
import 'package:sheetal_driver_app/models/delivery_order.dart';
import 'package:sheetal_driver_app/screens/cod/cash_collection_screen.dart';
import 'package:sheetal_driver_app/screens/cod/dynamic_qr_payment_screen.dart';
import 'package:sheetal_driver_app/state/driver_scope.dart';
import 'package:sheetal_driver_app/widgets/delivery_loader.dart';
import 'package:sheetal_driver_app/widgets/gradient_app_bar.dart';

class PaymentResultScreen extends StatefulWidget {
  const PaymentResultScreen({
    super.key,
    required this.order,
    required this.isSuccess,
    required this.collectionMethod,
    required this.amountPaise,
    this.paymentId,
    this.failureReason,
  });

  final DeliveryOrder order;
  final bool isSuccess;
  final String collectionMethod; // upi_qr | cash
  final int amountPaise;
  final String? paymentId;
  final String? failureReason;

  @override
  State<PaymentResultScreen> createState() => _PaymentResultScreenState();
}

class _PaymentResultScreenState extends State<PaymentResultScreen> {
  bool _completing = false;

  Future<void> _completeDelivery() async {
    if (_completing) return;
    setState(() => _completing = true);
    final session = DriverScope.of(context);
    final live = session.active?.id == widget.order.id
        ? session.active!
        : widget.order.copyWith(
            paymentStatus: 'paid',
            codPaymentMethod: widget.collectionMethod,
          );
    final err = await session.advance(live);
    if (!mounted) return;
    setState(() => _completing = false);

    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      return;
    }

    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final isQr = widget.collectionMethod == 'upi_qr';

    if (!widget.isSuccess) {
      return Scaffold(
        appBar: GradientAppBar(
          title: Text('Payment Failed · #${widget.order.orderNumber}'),
        ),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 84,
                height: 84,
                decoration: const BoxDecoration(
                  color: Color(0xFFFFE4E6),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.close_rounded, color: AppColors.danger, size: 46),
              ),
              const SizedBox(height: 18),
              const Text(
                'Payment Not Completed',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: AppColors.plum,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.failureReason ?? 'The QR payment expired or failed before capture.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.muted, height: 1.4),
              ),
              const SizedBox(height: 28),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute(
                      builder: (_) => DynamicQrPaymentScreen(order: widget.order),
                    ),
                  );
                },
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  minimumSize: const Size.fromHeight(52),
                ),
                icon: const Icon(Icons.qr_code_2_rounded),
                label: const Text(
                  'Generate New UPI QR',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute(
                      builder: (_) => CashCollectionScreen(order: widget.order),
                    ),
                  );
                },
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                icon: const Icon(Icons.payments_outlined),
                label: const Text(
                  'Collect Physical Cash Instead',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: GradientAppBar(
        automaticallyImplyLeading: false,
        title: Text('Payment Verified · #${widget.order.orderNumber}'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const Spacer(),
            Container(
              width: 92,
              height: 92,
              decoration: BoxDecoration(
                color: AppColors.online.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check_circle_rounded,
                color: AppColors.online,
                size: 56,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              paiseToRupees(widget.amountPaise),
              style: const TextStyle(
                fontSize: 42,
                fontWeight: FontWeight.w800,
                color: AppColors.online,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isQr ? 'UPI QR Payment Received' : 'Cash Collection Confirmed',
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppColors.plum,
              ),
            ),
            const SizedBox(height: 18),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(
                children: [
                  _DetailRow(label: 'Order', value: '#${widget.order.orderNumber}'),
                  _DetailRow(label: 'Customer', value: widget.order.customerName),
                  _DetailRow(
                    label: 'Method',
                    value: isQr ? 'UPI QR (Direct to Sheetal)' : 'Physical Cash',
                  ),
                  if (widget.paymentId != null && widget.paymentId!.isNotEmpty)
                    _DetailRow(label: 'Razorpay ID', value: widget.paymentId!),
                  _DetailRow(
                    label: 'Your Cash Balance',
                    value: isQr
                        ? '₹0 added (settled to company)'
                        : '+${paiseToRupees(widget.amountPaise)} added',
                  ),
                ],
              ),
            ),
            const Spacer(),
            if (widget.order.status != 'delivered')
              FilledButton(
                onPressed: _completing ? null : _completeDelivery,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.online,
                  minimumSize: const Size.fromHeight(54),
                ),
                child: _completing
                    ? const DeliveryLoader.compact()
                    : const Text(
                        'Mark Order Delivered',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                      ),
              )
            else
              FilledButton(
                onPressed: () => Navigator.of(context).popUntil((route) => route.isFirst),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  minimumSize: const Size.fromHeight(54),
                ),
                child: const Text(
                  'Done',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label, style: const TextStyle(color: AppColors.muted)),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.plum),
            ),
          ),
        ],
      ),
    );
  }
}
