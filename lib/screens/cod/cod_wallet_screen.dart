import 'package:flutter/material.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';
import 'package:sheetal_driver_app/core/format.dart';
import 'package:sheetal_driver_app/models/cod_payment.dart';
import 'package:sheetal_driver_app/screens/cod/cash_settlement_request_screen.dart';
import 'package:sheetal_driver_app/screens/cod/settlement_history_screen.dart';
import 'package:sheetal_driver_app/state/driver_scope.dart';

class CodWalletScreen extends StatelessWidget {
  const CodWalletScreen({super.key, this.embedded = true});

  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final session = DriverScope.of(context);
    final wallet = session.codWallet;
    final bal = wallet.balance;

    final body = Column(
      children: [
        Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(
            20,
            embedded ? MediaQuery.paddingOf(context).top + 18 : 18,
            20,
            22,
          ),
          decoration: const BoxDecoration(
            gradient: AppColors.headerGradient,
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (!embedded) ...[
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                    ),
                    const SizedBox(width: 4),
                  ],
                  const Expanded(
                    child: Text(
                      'COD Wallet',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh wallet',
                    onPressed: session.refreshCodWallet,
                    icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                'Cash in Hand (Outstanding)',
                style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                paiseToRupees(bal.cashOutstandingPaise),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 38,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _HeaderPill(
                    label: 'Available to Settle',
                    value: paiseToRupees(bal.availableToSettlePaise),
                  ),
                  const SizedBox(width: 10),
                  _HeaderPill(
                    label: 'Pending Approval',
                    value: paiseToRupees(bal.pendingSettlementPaise),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: AppColors.primary,
            onRefresh: session.refreshCodWallet,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: bal.availableToSettlePaise > 0
                            ? () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const CashSettlementRequestScreen(),
                                  ),
                                );
                              }
                            : null,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          minimumSize: const Size.fromHeight(48),
                        ),
                        icon: const Icon(Icons.outbox_rounded, size: 18),
                        label: const Text(
                          'Settle Cash',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const SettlementHistoryScreen(),
                            ),
                          );
                        },
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                        ),
                        icon: const Icon(Icons.history_rounded, size: 18),
                        label: const Text(
                          'Settlements',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _MetricCard(
                        label: 'Cash Collected',
                        value: paiseToRupees(bal.totalCashCollectedPaise),
                        sub: 'Increases cash liability',
                        accent: AppColors.warning,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _MetricCard(
                        label: 'UPI QR Collected',
                        value: paiseToRupees(bal.totalUpiQrCollectedPaise),
                        sub: 'Direct to Sheetal (₹0 due)',
                        accent: AppColors.online,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _MetricCard(
                  label: 'Verified Cash Settled',
                  value: paiseToRupees(bal.totalSettledPaise),
                  sub: 'Approved handovers deducted from outstanding cash',
                  accent: AppColors.purple,
                ),
                const SizedBox(height: 20),
                const Text(
                  'Financial Audit Ledger',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.plum,
                  ),
                ),
                const SizedBox(height: 8),
                if (wallet.ledger.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Text(
                      'No COD collection or settlement ledger entries yet.',
                      style: TextStyle(color: AppColors.muted),
                    ),
                  )
                else
                  for (final entry in wallet.ledger) _LedgerTile(entry: entry),
              ],
            ),
          ),
        ),
      ],
    );

    return embedded ? body : Scaffold(body: body);
  }
}

class _HeaderPill extends StatelessWidget {
  const _HeaderPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0x22FFFFFF),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
            const SizedBox(height: 2),
            Text(
              value,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.sub,
    required this.accent,
  });

  final String label;
  final String value;
  final String sub;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              color: accent,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(sub, style: const TextStyle(color: AppColors.muted, fontSize: 11.5)),
        ],
      ),
    );
  }
}

class _LedgerTile extends StatelessWidget {
  const _LedgerTile({required this.entry});

  final FinancialLedgerEntry entry;

  @override
  Widget build(BuildContext context) {
    final isCashIn = entry.cashDeltaPaise > 0;
    final isSettled = entry.cashDeltaPaise < 0;
    final color = isCashIn
        ? AppColors.warning
        : isSettled
            ? AppColors.purple
            : AppColors.online;

    final deltaLabel = entry.cashDeltaPaise == 0
        ? '₹0 cash due'
        : (entry.cashDeltaPaise > 0
            ? '+${paiseToRupees(entry.cashDeltaPaise)}'
            : paiseToRupees(entry.cashDeltaPaise));

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              isCashIn
                  ? Icons.payments_outlined
                  : isSettled
                      ? Icons.verified_outlined
                      : Icons.qr_code_2_rounded,
              color: color,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.typeLabel,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppColors.plum,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  entry.description,
                  style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
                ),
                const SizedBox(height: 4),
                Text(
                  '${formatWhen(entry.createdAt)} · Bal: ${paiseToRupees(entry.balanceAfterPaise)}',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                paiseToRupees(entry.amountPaise),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
              const SizedBox(height: 2),
              Text(
                deltaLabel,
                style: TextStyle(
                  color: color,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
