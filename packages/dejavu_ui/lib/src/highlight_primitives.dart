import 'package:material_ui/material_ui.dart';

import 'color_contrast.dart';
import 'tokens.dart';

/// Four pure highlight brush slots mapped strictly onto Dejavu's 15-Token
/// semantic palette (zero new color tokens, zero preset semantic text).
enum EditorialHighlightSlot { c1, c2, c3, c4 }

/// Derived highlight brush metrics for one [EditorialHighlightSlot] under a
/// given [DejavuThemeTokens] palette.
abstract final class EditorialHighlightStyle {
  /// Light paper-wash resting alpha (`0.075` on light, `0.078` on dark) so
  /// `inkPrimary` remains firmly WCAG 2.2 AAA (`>= 11:1`) on every theme.
  static double restingWashAlpha(DejavuThemeTokens tokens) =>
      tokens.isDark ? 0.078 : 0.075;

  /// Slightly richer wash alpha (`0.16`) ONLY while the highlight's inline
  /// annotation drawer is expanded directly beneath its paragraph.
  static const double expandedWashAlpha = 0.16;

  /// Pure highlight (no note): solid single underline thickness (`1.8px`).
  static const double underlineThickness = 1.8;

  /// Annotated highlight (with note): crisp double-underline stroke thickness
  /// (`1.35px` per line so the two parallel rules stay refined and strictly on
  /// the native text baseline without any vertical displacement).
  static const double annotatedUnderlineThickness = 1.35;

  /// Builds the exact [TextDecorationStyle] and thickness for a highlight span:
  /// - pure highlight (`hasNote == false`): single solid `1.8px` underline;
  /// - annotated highlight (`hasNote == true`): double underline (`1.35px`).
  static ({TextDecorationStyle style, double thickness}) underlineMetrics({
    required bool hasNote,
    bool isAi = false,
  }) {
    if (isAi) return (style: TextDecorationStyle.dashed, thickness: 1.6);
    if (hasNote) {
      return (
        style: TextDecorationStyle.double,
        thickness: annotatedUnderlineThickness,
      );
    }
    return (style: TextDecorationStyle.solid, thickness: underlineThickness);
  }

  /// Keep the prescribed wash even on the lower-contrast of the two reading
  /// surfaces. Only the ink lightness changes, never the AI stroke or fill.
  static Color expandedAiInk(DejavuThemeTokens tokens) {
    final wash = washColor(tokens, EditorialHighlightSlot.c4, expanded: true);
    final background = Color.alphaBlend(
      wash,
      tokens.isDark ? tokens.bgSurface : tokens.bgCanvas,
    );
    final ink = HSLColor.fromColor(tokens.inkPrimary);
    var result = tokens.inkPrimary;
    for (
      var step = 1;
      step <= 10 && contrastRatio(result, background) < 11;
      step++
    ) {
      final change = step * (tokens.isDark ? .01 : -.01);
      result = ink
          .withLightness((ink.lightness + change).clamp(.01, .99))
          .toColor();
    }
    return result;
  }

  /// Resolves the pure brush stroke color strictly from existing 15-Token fields.
  static Color brushColor(
    DejavuThemeTokens tokens,
    EditorialHighlightSlot slot,
  ) {
    return switch (slot) {
      EditorialHighlightSlot.c1 => tokens.semanticWarning,
      EditorialHighlightSlot.c2 => tokens.accentPrimary,
      EditorialHighlightSlot.c3 => tokens.semanticPositive,
      EditorialHighlightSlot.c4 => tokens.accentAi,
    };
  }

  /// Resolves the subtle paper-wash highlight fill color.
  static Color washColor(
    DejavuThemeTokens tokens,
    EditorialHighlightSlot slot, {
    bool expanded = false,
  }) {
    final alpha = expanded ? expandedWashAlpha : restingWashAlpha(tokens);
    return brushColor(tokens, slot).withValues(alpha: alpha);
  }

  /// Traditional Chinese pigment names for accessibility tooltips/Semantics
  /// ONLY — strictly pure color names, never business semantics.
  static String traditionalColorName(
    DejavuThemeTokens tokens,
    EditorialHighlightSlot slot,
  ) {
    if (!tokens.isDark) {
      // 素宣 xuanPaper
      return switch (slot) {
        EditorialHighlightSlot.c1 => '雄黄',
        EditorialHighlightSlot.c2 => '朱砂',
        EditorialHighlightSlot.c3 => '竹青',
        EditorialHighlightSlot.c4 => '花青',
      };
    }
    if (tokens.bgCanvas == DejavuThemeTokens.songYan.bgCanvas) {
      // 松烟 songYan
      return switch (slot) {
        EditorialHighlightSlot.c1 => '鹅黄',
        EditorialHighlightSlot.c2 => '琥珀',
        EditorialHighlightSlot.c3 => '艾绿',
        EditorialHighlightSlot.c4 => '天水碧',
      };
    }
    // 玄漆 xuanQi
    return switch (slot) {
      EditorialHighlightSlot.c1 => '明黄',
      EditorialHighlightSlot.c2 => '银朱',
      EditorialHighlightSlot.c3 => '翡翠',
      EditorialHighlightSlot.c4 => '星蓝',
    };
  }
}
