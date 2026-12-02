import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';
import 'typography.dart';
import 'typography_fonts.dart';

/// Generates synchronized Material [ThemeData] and Forui [FThemeData] from [DejavuThemeTokens].
abstract final class DejavuThemeFactory {
  static ThemeData materialTheme(
    DejavuThemeTokens tokens, {
    double bodyFontSize = 15.5,
    bool useSerifHeadings = true,
    DejavuReadingRhythm readingRhythm = DejavuReadingRhythm.standard,
    bool compactDesktop = false,
  }) {
    final typography = DejavuTypography.fromTokens(
      tokens,
      bodyFontSize: bodyFontSize,
      useSerifHeadings: useSerifHeadings,
      readingRhythm: readingRhythm,
      compactDesktop: compactDesktop,
    );

    final colorScheme = ColorScheme(
      brightness: tokens.brightness,
      primary: tokens.accentPrimary,
      onPrimary: tokens.inkOnAccent,
      secondary: tokens.accentAi,
      onSecondary: tokens.inkOnAccent,
      error: tokens.semanticDanger,
      onError: tokens.inkOnAccent,
      surface: tokens.bgSurface,
      onSurface: tokens.inkPrimary,
      surfaceContainerLowest: tokens.bgCanvas,
      surfaceContainerLow: tokens.bgSurface,
      surfaceContainer: tokens.bgSubtle,
      surfaceContainerHigh: tokens.bgActive,
      outline: tokens.borderSubtle,
      outlineVariant: tokens.borderStrong,
    );

    return ThemeData(
      useMaterial3: true,
      splashFactory: InkRipple.splashFactory,
      brightness: tokens.brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: tokens.bgCanvas,
      fontFamily: DejavuFonts.sans,
      fontFamilyFallback: DejavuFonts.sansFallback,
      dividerColor: tokens.borderSubtle,
      dividerTheme: DividerThemeData(
        color: tokens.borderSubtle,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: tokens.bgCanvas,
        foregroundColor: tokens.inkPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: tokens.inkPrimary,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        ),
        textStyle: typography.metaMono.copyWith(color: tokens.bgCanvas),
      ),
      extensions: <ThemeExtension<dynamic>>[tokens, typography],
    );
  }

  /// Material text-field focus, caret and selection inside a Studio editor.
  static ThemeData studioEditorTheme(BuildContext context) {
    final base = Theme.of(context);
    final accent = DejavuThemeTokens.of(context).accentAi;
    return base.copyWith(
      colorScheme: base.colorScheme.copyWith(primary: accent),
      textSelectionTheme: base.textSelectionTheme.copyWith(
        cursorColor: accent,
        selectionHandleColor: accent,
        selectionColor: accent.withValues(alpha: .24),
      ),
    );
  }

  /// Syncs Forui controls (`FDialog`, `FTextFormField`, `FSwitch`, `FSelect`, `FContextMenu`)
  /// seamlessly with Xuan Paper, Song Yan, or Xuan Qi.
  static FThemeData foruiTheme(
    DejavuThemeTokens tokens, {
    required bool isTouch,
  }) {
    final base = tokens.isDark
        ? (isTouch ? FTheme.neutral.dark.touch : FTheme.neutral.dark.desktop)
        : (isTouch ? FTheme.neutral.light.touch : FTheme.neutral.light.desktop);

    final customColors = base.colors.copyWith(
      background: tokens.bgSurface,
      foreground: tokens.inkPrimary,
      primary: tokens.accentPrimary,
      primaryForeground: tokens.inkOnAccent,
      secondary: tokens.bgSubtle,
      secondaryForeground: tokens.inkPrimary,
      muted: tokens.bgSubtle,
      mutedForeground: tokens.inkSecondary,
      border: tokens.borderSubtle,
      destructive: tokens.semanticDanger,
      destructiveForeground: tokens.inkOnAccent,
    );

    return FThemeData(touch: isTouch, colors: customColors);
  }
}
