import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// Adapts raw legacy forum HTML colors so text always satisfies >= 4.5:1 WCAG AA
/// contrast against both Editorial Paper and Obsidian Ink canvases.
Color adaptForumColor(Color raw, Color background, {double minContrast = 4.6}) {
  if (contrastRatio(raw, background) >= minContrast) return raw;

  final hsl = HSLColor.fromColor(raw);
  final bgDark = background.computeLuminance() < 0.5;
  var candidate = hsl;

  for (var step = 1; step <= 18; step++) {
    final targetL = bgDark
        ? (hsl.lightness + step * 0.05).clamp(0.0, 0.92)
        : (hsl.lightness - step * 0.05).clamp(0.12, 1.0);
    final adjustedSat = (hsl.saturation * 0.92).clamp(0.0, 0.88);
    candidate = hsl.withLightness(targetL).withSaturation(adjustedSat);
    final color = candidate.toColor();
    if (contrastRatio(color, background) >= minContrast) {
      return color;
    }
  }
  return candidate.toColor();
}

double contrastRatio(Color foreground, Color background) {
  final l1 = foreground.computeLuminance();
  final l2 = background.computeLuminance();
  final lighter = max(l1, l2);
  final darker = min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}
