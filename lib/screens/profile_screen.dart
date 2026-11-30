import 'package:flutter/material.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';
import 'package:sheetal_driver_app/core/format.dart';
import 'package:sheetal_driver_app/screens/cod/cod_wallet_screen.dart';
import 'package:sheetal_driver_app/state/driver_scope.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  Future<void> _confirmLogout(BuildContext context) async {
    final session = DriverScope.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text(
          'Log out?',
          style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.plum),
        ),
        content: const Text(
          'You will stop receiving new delivery requests until you log back in.',
          style: TextStyle(color: AppColors.muted, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger,
              minimumSize: const Size(96, 42),
            ),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await session.logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = DriverScope.of(context);
    final profile = session.profile;
    final name = profile?.fullName ?? 'Partner';
    final initial = name.trim().isEmpty ? 'P' : name.trim()[0].toUpperCase();
    final isApproved = profile?.isApproved == true;
    final isOnline = session.isOnline;
    final balance = session.codWallet.balance;
    final vehicleLabel = [
      (profile?.vehicleType ?? 'bike').toUpperCase(),
      if ((profile?.vehicleNumber ?? '').trim().isNotEmpty)
        profile!.vehicleNumber.trim(),
    ].join(' · ');

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: _ProfileHeroHeader(
            name: name,
            initial: initial,
            photoUrl: profile?.profilePhotoUrl,
            verificationLabel: profile?.verificationLabel ?? 'Partner',
            isApproved: isApproved,
            isOnline: isOnline,
            deliveriesCount: session.history.length,
            todayEarned: rupees(session.earningsToday),
            cashInHand: paiseToRupees(balance.cashOutstandingPaise),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
          sliver: SliverList.list(
            children: [
              // Highlighted COD Wallet card
              _WalletActionCard(
                cashOutstanding: paiseToRupees(balance.cashOutstandingPaise),
                pendingSettlement:
                    paiseToRupees(balance.pendingSettlementPaise),
                hasPending: balance.pendingSettlementPaise > 0,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const CodWalletScreen(embedded: false),
                    ),
                  );
                },
              ),
              const SizedBox(height: 18),

              // Contact & Personal Details
              const _SectionHeader(
                icon: Icons.person_outline_rounded,
                title: 'Personal & Contact',
              ),
              const SizedBox(height: 8),
              _InfoCard(
                children: [
                  _DetailTile(
                    icon: Icons.phone_rounded,
                    label: 'Phone',
                    value: profile?.phone ?? '',
                    trailing: profile?.phoneVerified == true
                        ? const _MiniTag(
                            label: 'Verified',
                            color: AppColors.online,
                          )
                        : null,
                  ),
                  const _TileDivider(),
                  _DetailTile(
                    icon: Icons.email_outlined,
                    label: 'Email',
                    value: profile?.email ?? '',
                  ),
                  const _TileDivider(),
                  _DetailTile(
                    icon: Icons.location_on_outlined,
                    label: 'Address',
                    value: profile?.address ?? '',
                  ),
                  if ((profile?.emergencyContact ?? '').trim().isNotEmpty) ...[
                    const _TileDivider(),
                    _DetailTile(
                      icon: Icons.emergency_outlined,
                      label: 'Emergency Contact',
                      value: profile!.emergencyContact,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 18),

              // Vehicle & Duty Details
              const _SectionHeader(
                icon: Icons.two_wheeler_rounded,
                title: 'Vehicle & Duty',
              ),
              const SizedBox(height: 8),
              _InfoCard(
                children: [
                  _DetailTile(
                    icon: Icons.two_wheeler_rounded,
                    label: 'Vehicle',
                    value: vehicleLabel,
                  ),
                  const _TileDivider(),
                  _DetailTile(
                    icon: Icons.badge_outlined,
                    label: 'Driving Licence',
                    value: profile?.licenceNumber ?? '',
                  ),
                  const _TileDivider(),
                  _DetailTile(
                    icon: isOnline
                        ? Icons.bolt_rounded
                        : Icons.power_settings_new_rounded,
                    label: 'Duty Status',
                    value: isOnline
                        ? 'Online · Receiving orders'
                        : 'Offline · Alerts paused',
                    trailing: _MiniTag(
                      label: isOnline ? 'ONLINE' : 'OFFLINE',
                      color: isOnline ? AppColors.online : AppColors.muted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // Logout action
              OutlinedButton.icon(
                onPressed: () => _confirmLogout(context),
                icon: const Icon(Icons.logout_rounded, size: 20),
                label: const Text(
                  'Log out',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  backgroundColor: Colors.white.withValues(alpha: 0.85),
                  side: BorderSide(
                    color: AppColors.danger.withValues(alpha: 0.30),
                  ),
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProfileHeroHeader extends StatelessWidget {
  const _ProfileHeroHeader({
    required this.name,
    required this.initial,
    required this.photoUrl,
    required this.verificationLabel,
    required this.isApproved,
    required this.isOnline,
    required this.deliveriesCount,
    required this.todayEarned,
    required this.cashInHand,
  });

  final String name;
  final String initial;
  final String? photoUrl;
  final String verificationLabel;
  final bool isApproved;
  final bool isOnline;
  final int deliveriesCount;
  final String todayEarned;
  final String cashInHand;

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.paddingOf(context).top;
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: AppColors.headerGradient,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -40,
            right: -30,
            child: Container(
              width: 160,
              height: 160,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.10),
              ),
            ),
          ),
          Positioned(
            bottom: -50,
            left: -40,
            child: Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.08),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(20, topPadding + 20, 20, 24),
            child: Column(
              children: [
                // Avatar with frosted ring + live status dot
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.25),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.7),
                          width: 2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.plum.withValues(alpha: 0.26),
                            blurRadius: 20,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: CircleAvatar(
                        radius: 42,
                        backgroundColor: AppColors.plum,
                        backgroundImage:
                            photoUrl == null ? null : NetworkImage(photoUrl!),
                        child: photoUrl == null
                            ? Text(
                                initial,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 32,
                                  fontWeight: FontWeight.w800,
                                ),
                              )
                            : null,
                      ),
                    ),
                    Positioned(
                      right: 2,
                      bottom: 2,
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isOnline
                              ? AppColors.online
                              : const Color(0xFF9E92B2),
                          border: Border.all(color: Colors.white, width: 3),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    _HeroPill(
                      icon: isApproved
                          ? Icons.verified_rounded
                          : Icons.hourglass_top_rounded,
                      label: verificationLabel,
                      accent: isApproved
                          ? const Color(0xFFB7F27B)
                          : const Color(0xFFFFD699),
                    ),
                    _HeroPill(
                      icon: isOnline
                          ? Icons.bolt_rounded
                          : Icons.power_settings_new_rounded,
                      label: isOnline ? 'Online' : 'Offline',
                      accent: isOnline
                          ? const Color(0xFFB7F27B)
                          : Colors.white70,
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    _HeroStat(
                      label: 'Deliveries',
                      value: '$deliveriesCount',
                    ),
                    const SizedBox(width: 10),
                    _HeroStat(
                      label: 'Earned Today',
                      value: todayEarned,
                    ),
                    const SizedBox(width: 10),
                    _HeroStat(
                      label: 'Cash in Hand',
                      value: cashInHand,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroPill extends StatelessWidget {
  const _HeroPill({
    required this.icon,
    required this.label,
    required this.accent,
  });

  final IconData icon;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: accent),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.20)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WalletActionCard extends StatelessWidget {
  const _WalletActionCard({
    required this.cashOutstanding,
    required this.pendingSettlement,
    required this.hasPending,
    required this.onTap,
  });

  final String cashOutstanding;
  final String pendingSettlement;
  final bool hasPending;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: AppColors.cardAccentGradient,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderPink),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    gradient: AppColors.brandGradient,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: const Icon(
                    Icons.account_balance_wallet_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'COD Wallet & Settlements',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                          color: AppColors.plum,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        hasPending
                            ? 'Cash in hand: $cashOutstanding · Pending: $pendingSettlement'
                            : 'Cash in hand: $cashOutstanding',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.primary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppColors.primary),
          const SizedBox(width: 7),
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppColors.plum,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.line),
        boxShadow: [
          BoxShadow(
            color: AppColors.purple.withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(children: children),
    );
  }
}

class _DetailTile extends StatelessWidget {
  const _DetailTile({
    required this.icon,
    required this.label,
    required this.value,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              gradient: AppColors.cardAccentGradient,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 19, color: AppColors.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value.trim().isEmpty ? '—' : value.trim(),
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.plum,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
        ],
      ),
    );
  }
}

class _TileDivider extends StatelessWidget {
  const _TileDivider();

  @override
  Widget build(BuildContext context) {
    return const Divider(
      height: 1,
      indent: 64,
      endIndent: 14,
      color: AppColors.line,
    );
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
