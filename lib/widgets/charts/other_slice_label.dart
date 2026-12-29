import 'package:flutter/material.dart';
import '../../utilities/constants.dart';
import '../../utilities/theme_helper.dart';

/// Names the grey "5 others" slice beside the ring. The slice itself is too
/// narrow for words, and nothing in the list below shares its colour.
class OtherSliceLabel extends StatelessWidget {
  final String text;
  final Color color;
  final VoidCallback onTap;

  const OtherSliceLabel({
    super.key,
    required this.text,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: context.appSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color, width: 1.5),
        ),
        child: Text(
          text,
          maxLines: 1,
          style: AppTextStyles.bodySmall.copyWith(
            color: context.textPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 11,
          ),
        ),
      ),
    );
  }
}

/// Icon that floats just outside the ring, ringed and glowing in the slice's
/// colour so it reads as belonging to that slice.
class SliceBadge extends StatelessWidget {
  final Color color;
  final bool large;

  /// Builds the icon at the given size.
  final Widget Function(double size) icon;

  const SliceBadge({
    super.key,
    required this.color,
    required this.icon,
    this.large = false,
  });

  @override
  Widget build(BuildContext context) {
    final double size = large ? 40 : 32;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      width: size,
      height: size,
      padding: EdgeInsets.all(large ? 8 : 6),
      decoration: BoxDecoration(
        color: context.appSurface,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 2),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.4),
            blurRadius: large ? 12 : 7,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: icon(large ? 20 : 16),
    );
  }
}
