import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';

/// Delivery & ride themed animated loader that cycles through rider/delivery
/// icons with motion — used across the app instead of `CircularProgressIndicator`.
class DeliveryLoader extends StatefulWidget {
  const DeliveryLoader({
    super.key,
    this.size = 56,
    this.color = AppColors.primary,
    this.onDark = false,
    this.label,
    this.compact = false,
  });

  /// Compact inline/button variant sized for buttons, pills, and status chips.
  const DeliveryLoader.compact({
    super.key,
    this.size = 22,
    this.color = Colors.white,
  })  : onDark = false,
        label = null,
        compact = true;

  final double size;
  final Color color;
  final bool onDark;
  final String? label;
  final bool compact;

  static const List<IconData> _fullIcons = [
    Icons.two_wheeler_rounded,
    Icons.delivery_dining_rounded,
    Icons.icecream_rounded,
    Icons.inventory_2_rounded,
    Icons.local_shipping_rounded,
    Icons.location_on_rounded,
  ];

  static const List<IconData> _compactIcons = [
    Icons.two_wheeler_rounded,
    Icons.delivery_dining_rounded,
    Icons.icecream_rounded,
    Icons.location_on_rounded,
  ];

  @override
  State<DeliveryLoader> createState() => _DeliveryLoaderState();
}

class _DeliveryLoaderState extends State<DeliveryLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  int _iconIndex = 0;

  List<IconData> get _icons =>
      widget.compact ? DeliveryLoader._compactIcons : DeliveryLoader._fullIcons;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() {
            _iconIndex = (_iconIndex + 1) % _icons.length;
          });
          _controller.forward(from: 0);
        }
      })
      ..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.compact) {
      return _buildCompact();
    }
    return _buildFull();
  }

  Widget _buildCompact() {
    final icon = _icons[_iconIndex % _icons.length];
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final t = _controller.value;
          // Gentle ride bounce & horizontal glide.
          final dx = math.sin(t * math.pi * 2) * (widget.size * 0.1);
          final dy = -math.sin(t * math.pi).abs() * (widget.size * 0.08);
          return Transform.translate(
            offset: Offset(dx, dy),
            child: child,
          );
        },
        child: Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.72, end: 1.0).animate(anim),
                child: child,
              ),
            ),
            child: Icon(
              icon,
              key: ValueKey<int>(_iconIndex),
              size: widget.size * 0.88,
              color: widget.color,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFull() {
    final icon = _icons[_iconIndex % _icons.length];
    final fg = widget.onDark ? Colors.white : widget.color;
    final badgeBg = widget.onDark
        ? Colors.white.withValues(alpha: 0.18)
        : widget.color.withValues(alpha: 0.12);
    final ringColor = widget.onDark
        ? Colors.white.withValues(alpha: 0.35)
        : widget.color.withValues(alpha: 0.28);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final t = _controller.value;
            final pulse = 1.0 + math.sin(t * math.pi) * 0.06;
            final dy = -math.sin(t * math.pi) * 4.0;
            return Transform.scale(
              scale: pulse,
              child: Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: badgeBg,
                  border: Border.all(color: ringColor, width: 1.5),
                ),
                child: Transform.translate(
                  offset: Offset(0, dy),
                  child: child,
                ),
              ),
            );
          },
          child: Center(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.65, end: 1.0).animate(
                    CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
                  ),
                  child: child,
                ),
              ),
              child: Icon(
                icon,
                key: ValueKey<int>(_iconIndex),
                size: widget.size * 0.52,
                color: fg,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        _RoadDots(controller: _controller, color: fg),
        if (widget.label != null) ...[
          const SizedBox(height: 12),
          Text(
            widget.label!,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: widget.onDark ? Colors.white : AppColors.plum,
            ),
          ),
        ],
      ],
    );
  }
}

/// Three moving road-dash dots below the rider icon to reinforce motion.
class _RoadDots extends StatelessWidget {
  const _RoadDots({required this.controller, required this.color});

  final AnimationController controller;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final t = controller.value;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            final phase = (t - i * 0.22) % 1.0;
            final active = math.sin(phase.clamp(0.0, 1.0) * math.pi);
            final width = 6.0 + active * 8.0;
            final alpha = 0.28 + active * 0.72;
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: width,
              height: 4,
              decoration: BoxDecoration(
                color: color.withValues(alpha: alpha),
                borderRadius: BorderRadius.circular(4),
              ),
            );
          }),
        );
      },
    );
  }
}
