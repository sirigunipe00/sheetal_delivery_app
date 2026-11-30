import 'package:flutter/material.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';
import 'package:sheetal_driver_app/core/format.dart';
import 'package:sheetal_driver_app/models/delivery_order.dart';
import 'package:sheetal_driver_app/screens/cod/payment_result_screen.dart';
import 'package:sheetal_driver_app/state/driver_scope.dart';
import 'package:sheetal_driver_app/widgets/delivery_loader.dart';
import 'package:sheetal_driver_app/widgets/gradient_app_bar.dart';

class CashCollectionScreen extends StatefulWidget {
  const CashCollectionScreen({super.key, required this.order});

  final DeliveryOrder order;

  @override
  State<CashCollectionScreen> createState() => _CashCollectionScreenState();
}

class _CashCollectionScreenState extends State<CashCollectionScreen> {
  final _notesCtrl = TextEditingController();
  late final String _idempotencyKey =
      'cash:${widget.order.id}:${DateTime.now().millisecondsSinceEpoch}';
  bool _confirmedCounted = false;
  bool _submitting = false;

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_confirmedCounted || _submitting) return;
    setState(() => _submitting = true);
    final session = DriverScope.of(context);
    try {
      final record = await session.recordCashCollection(
        orderId: widget.order.id,
        idempotencyKey: _idempotencyKey,
        notes: _notesCtrl.text.trim(),
      );
      if (!mounted) return;
      final refreshed = session.active?.id == widget.order.id
          ? session.active!
          : widget.order.copyWith(
              paymentStatus: 'paid',
              codPaymentMethod: 'cash',
            );
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => PaymentResultScreen(
            order: refreshed,
            isSuccess: true,
            collectionMethod: 'cash',
            amountPaise: record.amountPaise,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(explainError(e))),
      );
      setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = DriverScope.of(context);
    final currentCash = session.codWallet.balance.cashOutstandingPaise;
    final addedPaise = widget.order.total * 100;
    final afterCash = currentCash + addedPaise;

    return Scaffold(
      appBar: GradientAppBar(
        title: Text('Cash Collection · #${widget.order.orderNumber}'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: AppColors.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'COLLECT PHYSICAL CASH',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppColors.muted,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  rupees(widget.order.total),
                  style: const TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.w800,
                    color: AppColors.online,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Customer: ${widget.order.customerName}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.plum,
                  ),
                ),
                const SizedBox(height: 14),
                const Divider(),
                const SizedBox(height: 10),
                _BalancePreviewRow(
                  label: 'Current cash in hand',
                  value: paiseToRupees(currentCash),
                ),
                _BalancePreviewRow(
                  label: 'This order cash',
                  value: '+${paiseToRupees(addedPaise)}',
                  color: AppColors.online,
                ),
                _BalancePreviewRow(
                  label: 'Updated cash outstanding',
                  value: paiseToRupees(afterCash),
                  strong: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Collection note (optional)',
                  style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.plum),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    hintText: 'e.g. Received exact cash at door',
                  ),
                ),
                const SizedBox(height: 10),
                CheckboxListTile(
                  value: _confirmedCounted,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: AppColors.online,
                  title: Text(
                    'I have physically counted and received ${rupees(widget.order.total)} cash from ${widget.order.customerName}.',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                  onChanged: (v) => setState(() => _confirmedCounted = v == true),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF7ED),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Text(
              'If the customer paid via UPI QR instead, do NOT confirm cash here — return and verify the UPI QR payment so cash is not added to your balance.',
              style: TextStyle(
                color: AppColors.warning,
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: (!_confirmedCounted || _submitting) ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.online,
              minimumSize: const Size.fromHeight(54),
            ),
            child: _submitting
                ? const DeliveryLoader.compact()
                : Text(
                    'Confirm ${rupees(widget.order.total)} Cash Received',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
          ),
        ),
      ),
    );
  }
}

class _BalancePreviewRow extends StatelessWidget {
  const _BalancePreviewRow({
    required this.label,
    required this.value,
    this.color,
    this.strong = false,
  });

  final String label;
  final String value;
  final Color? color;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: strong ? AppColors.plum : AppColors.muted,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: color ?? (strong ? AppColors.primary : AppColors.plum),
              fontWeight: FontWeight.w800,
              fontSize: strong ? 16 : 14,
            ),
          ),
        ],
      ),
    );
  }
}
