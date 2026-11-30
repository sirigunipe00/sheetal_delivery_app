import 'package:flutter/material.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';
import 'package:sheetal_driver_app/core/format.dart';
import 'package:sheetal_driver_app/models/cod_payment.dart';
import 'package:sheetal_driver_app/state/driver_scope.dart';
import 'package:sheetal_driver_app/widgets/gradient_app_bar.dart';

class SettlementHistoryScreen extends StatefulWidget {
  const SettlementHistoryScreen({super.key});

  @override
  State<SettlementHistoryScreen> createState() => _SettlementHistoryScreenState();
}

class _SettlementHistoryScreenState extends State<SettlementHistoryScreen> {
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final session = DriverScope.of(context);
    final all = session.codWallet.settlements;
    final items = _filter == 'all'
        ? all
        : all.where((item) => item.status == _filter).toList();

    return Scaffold(
      appBar: GradientAppBar(
        title: const Text('Settlement History'),
        actions: [
          IconButton(
            onPressed: session.refreshCodWallet,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                for (final (key, label) in const [
                  ('all', 'All'),
                  ('pending', 'Pending'),
                  ('approved', 'Approved'),
                  ('rejected', 'Rejected'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(label),
                      selected: _filter == key,
                      selectedColor: const Color(0xFFFFE8F3),
                      onSelected: (_) => setState(() => _filter = key),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.primary,
              onRefresh: session.refreshCodWallet,
              child: items.isEmpty
                  ? ListView(
                      children: const [
                        SizedBox(height: 120),
                        Center(
                          child: Text(
                            'No settlement requests found.',
                            style: TextStyle(
                              color: AppColors.muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, index) => _SettlementCard(item: items[index]),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SettlementCard extends StatelessWidget {
  const _SettlementCard({required this.item});

  final CashSettlementRequest item;

  @override
  Widget build(BuildContext context) {
    final statusColor = item.isApproved
        ? AppColors.online
        : item.isRejected
            ? AppColors.danger
            : AppColors.warning;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                paiseToRupees(item.amountPaise),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.plum,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  item.statusLabel,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${item.handoverModeLabel} · ${formatWhen(item.createdAt)}',
            style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600),
          ),
          if (item.referenceNote != null && item.referenceNote!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Ref: ${item.referenceNote}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
          if (item.driverNote != null && item.driverNote!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Note: ${item.driverNote}',
              style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
            ),
          ],
          if (item.adminNote != null && item.adminNote!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Admin note: ${item.adminNote}',
              style: const TextStyle(
                color: AppColors.purple,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
          ],
          if (item.rejectionReason != null && item.rejectionReason!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF1F0),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Rejection reason: ${item.rejectionReason}',
                style: const TextStyle(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
