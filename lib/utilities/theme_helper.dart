import 'dart:math' show max, min;

import 'package:flutter/material.dart';
import 'constants.dart';

/// [accent] shifted toward [toward] until it reaches the 4.5:1 contrast
/// WCAG asks of normal text on [background].
Color readableAccent(Color accent, Color background, Color toward) {
  final b = background.computeLuminance();
  for (var t = 0.0; t < 1; t += 0.05) {
    final color = Color.lerp(accent, toward, t)!;
    final c = color.computeLuminance();
    if ((max(b, c) + 0.05) / (min(b, c) + 0.05) >= 4.5) return color;
  }
  return toward;
}

/// Extension to provide theme-aware colors that adapt to light/dark mode
extension ThemeColors on BuildContext {
  /// Returns true if current theme is dark
  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  /// Current user-selected accent color.
  Color get appAccent => Theme.of(this).colorScheme.primary;

  /// The accent for words: moved toward black (or white in dark mode) until
  /// it is readable on a tinted card. The raw accent is for fills and icons.
  Color get appAccentText => readableAccent(
      appAccent,
      Color.alphaBlend(appAccent.withValues(alpha: 0.15), appSurface),
      isDark ? Colors.white : Colors.black);

  /// Primary text color - adapts to theme
  Color get textPrimary => isDark
      ? AppColors.textPrimary // White in dark
      : const Color(0xFF1F2937); // Softer, warmer dark in light

  /// Secondary text color - adapts to theme
  Color get textSecondary => isDark
      ? AppColors.textSecondary // Gray in dark
      : const Color(0xFF6B7280); // Warmer gray in light

  /// Page background: the accent washed toward white/black (main.dart).
  Color get appBackground => Theme.of(this).scaffoldBackgroundColor;

  /// Card fill: a tonal shade of the accent, never plain white (main.dart).
  Color get appSurface => Theme.of(this).colorScheme.surface;

  /// Secondary panels: a step off the card surface.
  Color get appSurfaceLight => isDark
      ? Color.alphaBlend(Colors.white.withValues(alpha: 0.05), appSurface)
      : Color.lerp(appBackground, appSurface, 0.5)!;

  /// Opaque tonal fill: a small accent tint without a compositing layer.
  Color get appAccentSurface => Color.alphaBlend(
        appAccent.withValues(alpha: isDark ? 0.13 : 0.09),
        appSurface,
      );

  /// Border color: the scheme's tinted outline, softened onto the card.
  Color get appBorder => Color.alphaBlend(
        Theme.of(this).colorScheme.outlineVariant.withValues(alpha: 0.5),
        appSurface,
      );

  /// Cards separate from the page by tone, not outline, in both themes.
  BoxBorder? get cardBorder => null;

  /// Divider color - adapts to theme
  Color get appDivider => appBorder;
}
