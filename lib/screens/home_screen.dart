import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';
import 'package:sheetal_driver_app/core/app_responsive.dart';
import 'package:sheetal_driver_app/core/distance_util.dart';
import 'package:sheetal_driver_app/core/external_links.dart';
import 'package:sheetal_driver_app/core/format.dart';
import 'package:sheetal_driver_app/models/delivery_order.dart';
import 'package:sheetal_driver_app/models/delivery_store.dart';
import 'package:sheetal_driver_app/state/driver_scope.dart';
import 'package:sheetal_driver_app/state/driver_session.dart';
import 'package:sheetal_driver_app/widgets/delivery_loader.dart';
import 'package:sheetal_driver_app/widgets/sheetal_mart_logo.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = DriverScope.of(context);
    final profile = session.profile;
    final store = session.currentStore;
    final rp = AppResponsive.of(context);
    final headerPad = rp.isShort ? 10.0 : 16.0;
    final logoSize = rp.isCompact || rp.isShort ? 40.0 : 46.0;

    return Column(
      children: [
        // ── Brand Header ───────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(
            rp.pageGutter + 4,
            MediaQuery.paddingOf(context).top + headerPad,
            rp.pageGutter + 4,
            rp.isShort ? 14 : 20,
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
                  SheetalMartLogo(size: logoSize),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          greetingForNow(),
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: rp.font(13.5, min: 12, max: 14),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          profile?.firstName ?? 'Partner',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: rp.font(rp.isShort ? 22 : 25, min: 20, max: 26),
                            fontWeight: FontWeight.w800,
                            height: 1.15,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _OnlineToggle(
                    online: session.isOnline,
                    busy: session.busy,
                    enabled: session.isOnline
                        ? session.canGoOffline
                        : session.canGoOnline,
                    lockedReason: session.isOnline && session.hasActiveDelivery
                        ? 'Finish delivery to go offline'
                        : null,
                    onChanged: session.setOnline,
                  ),
                ],
              ),
              SizedBox(height: rp.isShort ? 10 : 14),
              Text(
                session.hasActiveDelivery
                    ? 'Delivery in progress · stay online until done'
                    : session.isOnline
                        ? 'Online · new orders will alert you'
                        : 'Offline · order alerts are paused',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _HeaderStatTile(
                    label: 'Today',
                    value: '${session.deliveriesToday}',
                  ),
                  const SizedBox(width: 10),
                  _HeaderStatTile(
                    label: 'Earned',
                    value: rupees(session.earningsToday),
                  ),
                ],
              ),
            ],
          ),
        ),

        // ── Body ───────────────────────────────────────────────────────
        Expanded(
          child: RefreshIndicator(
            color: AppColors.primary,
            onRefresh: session.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              children: [
                if (session.error != null) _Banner(text: session.error!),

                const Padding(
                  padding: EdgeInsets.only(bottom: 12, left: 2),
                  child: Text(
                    'New orders',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: AppColors.plum,
                    ),
                  ),
                ),

                if (!session.isOnline && session.active == null)
                  const _InfoCard(
                    icon: Icons.power_settings_new,
                    title: 'You are offline',
                    body:
                        'Go online to receive Sheetal delivery requests. Offline partners are not notified.',
                  )
                else if (session.active != null)
                  _ActiveOrderFlowCard(
                    order: session.active!,
                    store: store,
                    session: session,
                  )
                else if (!session.isInStoreZone)
                  _OutsideStoreZoneCard(
                    store: store,
                    distanceKm: session.distanceToAssignedStoreKm,
                  )
                else if (session.available.isEmpty)
                  _SearchingCard(storeName: store.name)
                else
                  for (final order in session.available)
                    _NewOrderRequestCard(
                      order: order,
                      store: store,
                      session: session,
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ── Header Widgets ──────────────────────────────────────────────────────────

class _OnlineToggle extends StatelessWidget {
  const _OnlineToggle({
    required this.online,
    required this.busy,
    required this.onChanged,
    this.enabled = true,
    this.lockedReason,
  });

  final bool online;
  final bool busy;
  final bool enabled;
  final String? lockedReason;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: busy
          ? null
          : !enabled
              ? () {
                  final reason = lockedReason;
                  if (reason == null || reason.isEmpty) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(reason),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              : () => onChanged(!online),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: online ? const Color(0xFF7CB518) : const Color(0x33FFFFFF),
          borderRadius: BorderRadius.circular(30),
          border: online && lockedReason != null
              ? Border.all(color: Colors.white.withValues(alpha: 0.55))
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              const DeliveryLoader.compact(size: 16)
            else
              Icon(
                online
                    ? (lockedReason != null
                        ? Icons.lock_outline_rounded
                        : Icons.bolt_rounded)
                    : Icons.power_settings_new,
                color: Colors.white,
                size: 18,
              ),
            const SizedBox(width: 5),
            Text(
              online ? 'ONLINE' : 'OFFLINE',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 13,
                letterSpacing: 0.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderStatTile extends StatelessWidget {
  const _HeaderStatTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 112),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0x26FFFFFF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x33FFFFFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 19,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

// ── State A: OUTSIDE STORE ZONE Card ────────────────────────────────────────

class _OutsideStoreZoneCard extends StatelessWidget {
  const _OutsideStoreZoneCard({
    required this.store,
    required this.distanceKm,
  });

  final DeliveryStore store;
  final double? distanceKm;

  @override
  Widget build(BuildContext context) {
    final distLabel = DistanceUtil.labelKm(distanceKm);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFF6D9B7), width: 1.3),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A1F1630),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF3E6),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  'OUTSIDE STORE ZONE',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFC25E00),
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              if (distLabel != null) ...[
                const Spacer(),
                Text(
                  '$distLabel away',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFC25E00),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'Go to Store for Next Order',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1E1330),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'You are outside your store zone. Go to ${store.name} to receive the next order.',
            style: const TextStyle(
              fontSize: 14,
              height: 1.45,
              color: Color(0xFF6B627B),
            ),
          ),
          const SizedBox(height: 18),
          _GradientPillButton(
            label: 'Go to Store',
            onPressed: () async {
              final opened = await ExternalLinks.navigateToStore(store);
              if (!opened && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Could not open Maps for store navigation.'),
                  ),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}

// ── State B: NEW ORDER REQUEST Card ─────────────────────────────────────────

class _NewOrderRequestCard extends StatelessWidget {
  const _NewOrderRequestCard({
    required this.order,
    required this.store,
    required this.session,
  });

  final DeliveryOrder order;
  final DeliveryStore store;
  final DriverSession session;

  Future<void> _accept(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final failure = await session.accept(order);
    if (failure != null) {
      messenger.showSnackBar(SnackBar(content: Text(failure)));
      return;
    }
    session.dismissIncoming(orderId: order.id);
  }

  @override
  Widget build(BuildContext context) {
    final earning = session.earningForOrder(order);
    final km = session.deliveryDistanceKm(order);
    final kmLabel = km != null ? '${km.toStringAsFixed(1)} km delivery' : 'Nearby delivery';

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFF3C6DE), width: 1.3),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D1F1630),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _StatusPill(label: 'NEW ORDER REQUEST'),
              const Spacer(),
              Text(
                rupees(earning),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF16A34A),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF6FA),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                _RouteRow(
                  dotColor: AppColors.hotPink,
                  title: 'Store · ${store.name}',
                  subtitle: order.isPacked
                      ? 'Packed · waiting at store'
                      : 'Waiting at store',
                ),
                const SizedBox(height: 12),
                _RouteRow(
                  dotColor: const Color(0xFF16A34A),
                  title: 'Drop · ${order.address}',
                  subtitle: kmLabel,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: OutlinedButton(
                    onPressed: session.acting
                        ? null
                        : () => session.dismissIncoming(orderId: order.id),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(
                        color: Color(0xFFD9C0D2),
                        width: 1.3,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                    ),
                    child: const Text(
                      'Decline',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _GradientPillButton(
                  label: 'Accept Order',
                  busy: session.acting,
                  onPressed: () => _accept(context),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RouteRow extends StatelessWidget {
  const _RouteRow({
    required this.dotColor,
    required this.title,
    required this.subtitle,
  });

  final Color dotColor;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1E1330),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF7B6F8A),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ── States C, D, E: Active Order Step-by-Step Flow Card ─────────────────────

class _ActiveOrderFlowCard extends StatefulWidget {
  const _ActiveOrderFlowCard({
    required this.order,
    required this.store,
    required this.session,
  });

  final DeliveryOrder order;
  final DeliveryStore store;
  final DriverSession session;

  @override
  State<_ActiveOrderFlowCard> createState() => _ActiveOrderFlowCardState();
}

class _ActiveOrderFlowCardState extends State<_ActiveOrderFlowCard> {
  final _deliveryPin = TextEditingController();
  Timer? _preparingPoll;
  bool _refreshingPickupOtp = false;

  DriverSession get session => widget.session;
  DeliveryOrder get order => widget.order;
  DeliveryStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    _syncPreparingPoll();
    _ensurePickupCodeIfNeeded();
  }

  @override
  void didUpdateWidget(covariant _ActiveOrderFlowCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPreparingPoll();
    _ensurePickupCodeIfNeeded();
  }

  void _syncPreparingPoll() {
    final shouldPoll = order.status == 'preparing';
    if (shouldPoll && _preparingPoll == null) {
      _preparingPoll = Timer.periodic(const Duration(seconds: 5), (_) {
        if (!mounted) return;
        final live = session.active;
        if (live?.id == order.id && live!.status == 'preparing') {
          session.refresh();
        }
      });
    } else if (!shouldPoll) {
      _preparingPoll?.cancel();
      _preparingPoll = null;
    }
  }

  void _ensurePickupCodeIfNeeded() {
    if (order.status != 'preparing') return;
    final code = (session.active?.pickupOtp ?? order.pickupOtp)?.trim() ?? '';
    if (code.length == 4 || _refreshingPickupOtp) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _refreshPickupOtp();
    });
  }

  @override
  void dispose() {
    _preparingPoll?.cancel();
    _deliveryPin.dispose();
    super.dispose();
  }

  Future<void> _refreshPickupOtp() async {
    setState(() => _refreshingPickupOtp = true);
    try {
      await session.refreshPickupOtp();
    } finally {
      if (mounted) setState(() => _refreshingPickupOtp = false);
    }
  }

  Future<void> _confirmDeliveryPin(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final pin = _deliveryPin.text.trim();
    if (pin.length != 4) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Enter the 4-digit customer code')),
      );
      return;
    }
    final earning = session.earningForOrder(order);
    final err = await session.confirmDeliveryWithPin(order: order, pin: pin);
    if (err != null) {
      messenger.showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    _deliveryPin.clear();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Order ${order.shortNumber} delivered! ${rupees(earning)} added to today\'s earnings.',
        ),
        backgroundColor: const Color(0xFF16A34A),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final earning = session.earningForOrder(order);

    // Step C: Accepted -> AT STORE ZONE -> Reach Store
    if (order.status == 'preparing' && !session.reachedStore) {
      return _FlowCardShell(
        badgeText: 'AT STORE ZONE',
        earning: earning,
        child: Column(
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => ExternalLinks.navigateToStore(store),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE5DFEC)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            store.name,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF1E1330),
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEAFBF0),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Text(
                            'At store',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF15803D),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      store.address,
                      style: const TextStyle(
                        fontSize: 13.5,
                        height: 1.35,
                        color: Color(0xFF6B627B),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            _GradientPillButton(
              label: 'Reach Store',
              onPressed: session.markReachedStore,
            ),
          ],
        ),
      );
    }

    // Step D: REACHED STORE -> Order Items checklist -> Pickup Order
    if (order.status == 'preparing' && session.reachedStore) {
      final items = order.items;

      return _FlowCardShell(
        badgeText: 'REACHED STORE · ORDER ${order.shortNumber}',
        earning: earning,
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFCFBFD),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFEBE4F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Order Items (${items.length})',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1E1330),
                        ),
                      ),
                      const Spacer(),
                      GestureDetector(
                        onTap: session.markAllItemsReceived,
                        child: const Text(
                          'All Received',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF2563EB),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (items.isEmpty)
                    const Text(
                      'Confirm parcel received from store.',
                      style: TextStyle(color: Color(0xFF6B627B)),
                    )
                  else
                    for (int i = 0; i < items.length; i++) ...[
                      _ChecklistItemRow(
                        name: items[i].unitLabel.isNotEmpty
                            ? '${items[i].name} ${items[i].unitLabel}'
                            : items[i].name,
                        quantity: items[i].quantity,
                        checked: session.checkedItemIndices.contains(i),
                        onTap: () => session.toggleItemReceived(i),
                      ),
                      if (i < items.length - 1) const SizedBox(height: 8),
                    ],
                ],
              ),
            ),
            if (!order.isPacked) ...[
              const SizedBox(height: 10),
              const Row(
                children: [
                  Icon(
                    Icons.hourglass_top_rounded,
                    size: 16,
                    color: Color(0xFFC25E00),
                  ),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Waiting for store to mark order packed.',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFC25E00),
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            _PickupOtpBlock(
              otp: session.active?.pickupOtp ?? order.pickupOtp,
              refreshing: _refreshingPickupOtp,
              onRefresh: _refreshPickupOtp,
            ),
          ],
        ),
      );
    }

    // Step E1: Out for delivery -> Navigating to customer drop
    if (!session.reachedCustomer) {
      return _FlowCardShell(
        badgeText: 'OUT FOR DELIVERY · ORDER ${order.shortNumber}',
        earning: earning,
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE5DFEC)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    order.customerName,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1E1330),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    order.address,
                    style: const TextStyle(
                      fontSize: 13.5,
                      height: 1.35,
                      color: Color(0xFF6B627B),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => ExternalLinks.navigate(
                            order,
                            originLat: session.position?.latitude,
                            originLng: session.position?.longitude,
                          ),
                          icon: const Icon(Icons.navigation_outlined, size: 17),
                          label: const Text('Navigate'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.primary,
                            side: const BorderSide(color: Color(0xFFE5DFEC)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () =>
                              ExternalLinks.call(order.customerPhone),
                          icon: const Icon(Icons.call_outlined, size: 17),
                          label: const Text('Call'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.primary,
                            side: const BorderSide(color: Color(0xFFE5DFEC)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _DistanceHint(
              near: session.isNearCustomer(order),
              distanceLabel: DistanceUtil.labelKm(
                session.distanceToCustomerKm(order),
              ),
            ),
            const SizedBox(height: 12),
            _GradientPillButton(
              label: session.isNearCustomer(order)
                  ? 'Reached Customer Location'
                  : 'Go to customer to unlock',
              enabled: session.isNearCustomer(order),
              onPressed: () => _confirmReachedCustomer(context),
            ),
            if (session.isNearCustomer(order)) ...[
              const SizedBox(height: 16),
              _DeliveryPinBlock(
                controller: _deliveryPin,
                busy: session.acting,
                enabled: true,
                onConfirm: () => _confirmDeliveryPin(context),
              ),
            ],
          ],
        ),
      );
    }

    // Step E2: AT CUSTOMER LOCATION -> delivery PIN
    return _FlowCardShell(
      badgeText: 'AT CUSTOMER LOCATION',
      earning: earning,
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE5DFEC)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Handover Parcel · Order ${order.shortNumber}',
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1E1330),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        order.address,
                        style: const TextStyle(
                          fontSize: 13.5,
                          height: 1.35,
                          color: Color(0xFF6B627B),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Call customer',
                  onPressed: () => ExternalLinks.call(order.customerPhone),
                  icon: const Icon(Icons.call_rounded, color: AppColors.primary),
                ),
                IconButton(
                  tooltip: 'Navigate to drop',
                  onPressed: () => ExternalLinks.navigate(
                    order,
                    originLat: session.position?.latitude,
                    originLng: session.position?.longitude,
                  ),
                  icon: const Icon(
                    Icons.navigation_rounded,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _DistanceHint(
            near: session.isNearCustomer(order),
            distanceLabel: DistanceUtil.labelKm(
              session.distanceToCustomerKm(order),
            ),
          ),
          const SizedBox(height: 16),
          _DeliveryPinBlock(
            controller: _deliveryPin,
            busy: session.acting,
            enabled: session.isNearCustomer(order),
            onConfirm: () => _confirmDeliveryPin(context),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmReachedCustomer(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final err = await session.markReachedCustomer();
    if (err != null) {
      messenger.showSnackBar(SnackBar(content: Text(err)));
    }
  }
}

class _PickupOtpBlock extends StatelessWidget {
  const _PickupOtpBlock({
    required this.otp,
    required this.refreshing,
    required this.onRefresh,
  });

  final String? otp;
  final bool refreshing;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final code = otp?.trim() ?? '';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFFF0F8), Color(0xFFFFE4F3)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFF3C6DE)),
      ),
      child: Column(
        children: [
          const Text(
            'Tell this 4-digit code to the store manager',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Color(0xFF5A4E69),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            code.isEmpty ? '••••' : code,
            style: TextStyle(
              fontSize: 40,
              fontWeight: FontWeight.w900,
              letterSpacing: code.isEmpty ? 4 : 12,
              color: code.isEmpty
                  ? const Color(0xFFD8C4D4)
                  : const Color(0xFFC91E7C),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            code.isEmpty
                ? 'Tap Refresh code to generate your pickup code.'
                : 'After the store verifies this code, pickup is confirmed automatically.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: Color(0xFF6B627B),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: refreshing ? null : onRefresh,
            icon: refreshing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: DeliveryLoader.compact(size: 16),
                  )
                : const Icon(Icons.refresh_rounded, size: 18),
            label: Text(refreshing ? 'Refreshing…' : 'Refresh code'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primary,
              side: const BorderSide(color: Color(0xFFE5B8D4)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeliveryPinBlock extends StatelessWidget {
  const _DeliveryPinBlock({
    required this.controller,
    required this.busy,
    required this.enabled,
    required this.onConfirm,
  });

  final TextEditingController controller;
  final bool busy;
  final bool enabled;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Enter the 4-digit code from the customer',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF5A4E69),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: controller,
          enabled: enabled && !busy,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          maxLength: 4,
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            letterSpacing: 12,
            color: Color(0xFF1E1330),
          ),
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            counterText: '',
            hintText: '••••',
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Color(0xFFE5DFEC)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Color(0xFFE5DFEC)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
            ),
          ),
        ),
        if (!enabled) ...[
          const SizedBox(height: 8),
          const Text(
            'Move within 250 m of the customer to enter the code.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFFC25E00),
            ),
          ),
        ],
        const SizedBox(height: 12),
        _GradientPillButton(
          label: 'Confirm delivery',
          busy: busy,
          enabled: enabled && !busy,
          onPressed: onConfirm,
        ),
      ],
    );
  }
}

class _FlowCardShell extends StatelessWidget {
  const _FlowCardShell({
    required this.badgeText,
    required this.earning,
    required this.child,
  });

  final String badgeText;
  final int earning;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFF3C6DE), width: 1.3),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D1F1630),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(child: _StatusPill(label: badgeText)),
              const SizedBox(width: 8),
              Text(
                rupees(earning),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF16A34A),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFFFDECF6),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          color: AppColors.primary,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

class _ChecklistItemRow extends StatelessWidget {
  const _ChecklistItemRow({
    required this.name,
    required this.quantity,
    required this.checked,
    required this.onTap,
  });

  final String name;
  final int quantity;
  final bool checked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: checked
                  ? AppColors.hotPink.withValues(alpha: 0.45)
                  : const Color(0xFFE7DFEE),
            ),
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: checked ? AppColors.hotPink : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: checked
                        ? AppColors.hotPink
                        : const Color(0xFFC9B9D4),
                    width: 1.6,
                  ),
                ),
                child: checked
                    ? const Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: Colors.white,
                      )
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  name,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1E1330),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'x$quantity',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF6B627B),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DistanceHint extends StatelessWidget {
  const _DistanceHint({
    required this.near,
    required this.distanceLabel,
  });

  final bool near;
  final String? distanceLabel;

  @override
  Widget build(BuildContext context) {
    final text = near
        ? 'You are at the customer location. You can complete delivery.'
        : distanceLabel == null
            ? 'Move closer to the customer drop point to mark delivered.'
            : 'Still $distanceLabel from customer. Mark delivered unlocks within 250 m.';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: near ? const Color(0xFFEAF8E8) : const Color(0xFFFFF4E8),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: near ? const Color(0xFFB7E4B0) : const Color(0xFFF3D2A8),
        ),
      ),
      child: Row(
        children: [
          Icon(
            near ? Icons.location_on_rounded : Icons.near_me_disabled_rounded,
            size: 18,
            color: near ? const Color(0xFF16A34A) : const Color(0xFFC25E00),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.3,
                color: near ? const Color(0xFF166534) : const Color(0xFF9A4B00),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GradientPillButton extends StatelessWidget {
  const _GradientPillButton({
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.enabled = true,
  });

  final String label;
  final VoidCallback onPressed;
  final bool busy;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final active = enabled && !busy;
    return Opacity(
      opacity: active ? 1 : 0.55,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: active ? onPressed : null,
          child: Ink(
            height: 48,
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFE6007A), Color(0xFF7B1678)],
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33D61E88),
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Center(
              child: busy
                  ? const DeliveryLoader.compact(size: 20)
                  : Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Helper Cards ────────────────────────────────────────────────────────────

class _Banner extends StatelessWidget {
  const _Banner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1F0),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: const TextStyle(color: AppColors.danger, height: 1.35),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppColors.muted),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: const TextStyle(color: AppColors.muted, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchingCard extends StatefulWidget {
  const _SearchingCard({required this.storeName});

  final String storeName;

  @override
  State<_SearchingCard> createState() => _SearchingCardState();
}

class _SearchingCardState extends State<_SearchingCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.5, end: 1).animate(_pulse),
      child: _InfoCard(
        icon: Icons.radar,
        title: 'Looking for orders',
        body:
            'You are inside ${widget.storeName} zone. New orders for your store will appear here automatically.',
      ),
    );
  }
}
