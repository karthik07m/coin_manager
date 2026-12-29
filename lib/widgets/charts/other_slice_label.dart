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
