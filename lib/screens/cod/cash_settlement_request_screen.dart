import 'package:flutter/material.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';
import 'package:sheetal_driver_app/core/format.dart';
import 'package:sheetal_driver_app/state/driver_scope.dart';
import 'package:sheetal_driver_app/widgets/delivery_loader.dart';
import 'package:sheetal_driver_app/widgets/gradient_app_bar.dart';

class CashSettlementRequestScreen extends StatefulWidget {
  const CashSettlementRequestScreen({super.key});

  @override
  State<CashSettlementRequestScreen> createState() =>
      _CashSettlementRequestScreenState();
}

class _CashSettlementRequestScreenState
    extends State<CashSettlementRequestScreen> {
  final _amountCtrl = TextEditingController();
  final _referenceCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String _mode = 'store_cash';
  late final String _idempotencyKey =
      'settle:${DateTime.now().microsecondsSinceEpoch}';
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final availablePaise =
          DriverScope.of(context).codWallet.balance.availableToSettlePaise;
      if (availablePaise > 0) {
        _amountCtrl.text = (availablePaise / 100).toStringAsFixed(
          availablePaise % 100 == 0 ? 0 : 2,
        );
      }
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _referenceCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final session = DriverScope.of(context);
    final availablePaise = session.codWallet.balance.availableToSettlePaise;
    final parsedRupees = double.tryParse(_amountCtrl.text.trim());
    if (parsedRupees == null || parsedRupees <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid amount greater than ₹0.')),
      );
      return;
    }
    final amountPaise = (parsedRupees * 100).round();
    if (amountPaise > availablePaise) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Amount cannot exceed available cash (${paiseToRupees(availablePaise)}).',
          ),
        ),
      );
      return;
    }

    try {
      await session.submitCashSettlement(
        amountPaise: amountPaise,
        handoverMode: _mode,
        idempotencyKey: _idempotencyKey,
        referenceNote: _referenceCtrl.text.trim(),
        driverNote: _noteCtrl.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cash settlement request submitted for admin verification.'),
        ),
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(explainError(e))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = DriverScope.of(context);
    final bal = session.codWallet.balance;
    final available = bal.availableToSettlePaise;

    return Scaffold(
      appBar: const GradientAppBar(title: Text('Request Cash Settlement')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Available cash to settle',
                  style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(
                      paiseToRupees(available),
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                    const Spacer(),
                    if (available > 0)
                      TextButton(
                        onPressed: () {
                          _amountCtrl.text = (available / 100).toStringAsFixed(
                            available % 100 == 0 ? 0 : 2,
                          );
                        },
                        child: const Text('Use Full Amount'),
                      ),
                  ],
                ),
                Text(
                  'Outstanding: ${paiseToRupees(bal.cashOutstandingPaise)} · Pending approval: ${paiseToRupees(bal.pendingSettlementPaise)}',
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Settlement amount (₹)',
                  style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.plum),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    prefixText: '₹ ',
                    hintText: '0',
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Handover method',
                  style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.plum),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _ModeChip(
                      label: 'Store Cash Handover',
                      selected: _mode == 'store_cash',
                      onTap: () => setState(() => _mode = 'store_cash'),
                    ),
                    _ModeChip(
                      label: 'Bank Deposit',
                      selected: _mode == 'bank_deposit',
                      onTap: () => setState(() => _mode = 'bank_deposit'),
                    ),
                    _ModeChip(
                      label: 'UPI Transfer',
                      selected: _mode == 'upi_transfer',
                      onTap: () => setState(() => _mode = 'upi_transfer'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  'Receipt / UTR / Handover reference (optional)',
                  style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.plum),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _referenceCtrl,
                  decoration: const InputDecoration(
                    hintText: 'e.g. Store supervisor name or UTR number',
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Notes (optional)',
                  style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.plum),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _noteCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    hintText: 'Any extra handover details',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Your cash outstanding decreases only after Admin verifies and approves the handover.',
            style: TextStyle(color: AppColors.muted, fontSize: 12.5),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: (session.codBusy || available <= 0) ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              minimumSize: const Size.fromHeight(54),
            ),
            child: session.codBusy
                ? const DeliveryLoader.compact()
                : const Text(
                    'Submit Settlement Request',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
          ),
        ),
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: const Color(0xFFFFE8F3),
      labelStyle: TextStyle(
        color: selected ? AppColors.primaryDark : AppColors.plum,
        fontWeight: FontWeight.w700,
      ),
      onSelected: (_) => onTap(),
    );
  }
}
