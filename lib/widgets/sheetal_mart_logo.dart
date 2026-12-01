import 'package:flutter/material.dart';

/// Sheetal Mart brand mark shown inside screens (not the launcher icon).
class SheetalMartLogo extends StatelessWidget {
  const SheetalMartLogo({super.key, this.size = 48, this.framed = true});

  static const asset = 'assets/images/sheetal_mart_logo.jpg';

  final double size;

  /// Adds a soft white frame so the pink mark stands out on pink gradients.
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final radius = size * 0.24;
    final image = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.asset(
        asset,
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      ),
    );
    if (!framed) return image;
    return Container(
      padding: EdgeInsets.all(size * 0.05),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(radius + size * 0.05),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: size * 0.3,
            offset: Offset(0, size * 0.08),
          ),
        ],
      ),
      child: image,
    );
  }
}
