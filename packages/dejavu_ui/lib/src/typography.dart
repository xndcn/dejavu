import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'tokens.dart';
import 'typography_fonts.dart';

enum DejavuReadingRhythm {
  compact('紧凑', 1.55, 1.48, 10, 6, 18),
  snug('较紧', 1.61, 1.51, 11.5, 6.5, 20),
  slightlySnug('稍紧', 1.66, 1.55, 12.5, 7.5, 22),
  standard('标准', 1.72, 1.58, 14, 8, 24),
  slightlyLoose('稍松', 1.78, 1.61, 16, 8.5, 26),
  loose('较松', 1.84, 1.65, 18, 9.5, 28),
  airy('舒展', 1.90, 1.68, 20, 10, 30);

  const DejavuReadingRhythm(
    this.label,
    this.bodyHeight,
    this.quoteHeight,
    this.blockSpacing,
    this.quoteSpacing,
    this.floorBottomPadding,
  );

  final String label;
  final double bodyHeight,
      quoteHeight,
      blockSpacing,
      quoteSpacing,
      floorBottomPadding;
}

/// Live-customizable editorial typography scale bound to [DejavuThemeTokens].
@immutable
class DejavuTypography extends ThemeExtension<DejavuTypography> {
  const DejavuTypography({
    this.readingRhythm = DejavuReadingRhythm.standard,
    double? blockSpacing,
    double? quoteSpacing,
    double? floorBottomPadding,
    required this.masthead,
    required this.threadHeroTitle,
    required this.sectionHeading,
    required this.feedTitle,
    required this.readingBody,
    required this.quoteBody,
    required this.uiLabel,
    required this.metaMono,
    required this.microCaps,
    required this.bodyFontSize,
    required this.useSerifHeadings,
  }) : _blockSpacing = blockSpacing,
       _quoteSpacing = quoteSpacing,
       _floorBottomPadding = floorBottomPadding;

  final DejavuReadingRhythm readingRhythm;
  final double? _blockSpacing, _quoteSpacing, _floorBottomPadding;
  double get blockSpacing => _blockSpacing ?? readingRhythm.blockSpacing;
  double get quoteSpacing => _quoteSpacing ?? readingRhythm.quoteSpacing;
  double get floorBottomPadding =>
      _floorBottomPadding ?? readingRhythm.floorBottomPadding;
  final TextStyle masthead;
  final TextStyle threadHeroTitle;
  final TextStyle sectionHeading;
  final TextStyle feedTitle;
  final TextStyle readingBody;
  final TextStyle quoteBody;
  final TextStyle uiLabel;
  final TextStyle metaMono;
  final TextStyle microCaps;
  final double bodyFontSize;
  final bool useSerifHeadings;

  factory DejavuTypography.fromTokens(
    DejavuThemeTokens tokens, {
    double bodyFontSize = 15.5,
    bool useSerifHeadings = true,
    DejavuReadingRhythm readingRhythm = DejavuReadingRhythm.standard,
    bool compactDesktop = false,
  }) {
    final headingFamily = useSerifHeadings
        ? DejavuFonts.serif
        : DejavuFonts.sans;
    final headingFallback = useSerifHeadings
        ? DejavuFonts.serifFallback
        : DejavuFonts.sansFallback;

    return DejavuTypography(
      readingRhythm: readingRhythm,
      bodyFontSize: bodyFontSize,
      useSerifHeadings: useSerifHeadings,
      masthead: TextStyle(
        fontFamily: headingFamily,
        fontFamilyFallback: headingFallback,
        fontSize: compactDesktop ? 28 : 26,
        fontWeight: FontWeight.w700,
        height: 1.20,
        letterSpacing: -0.6,
        color: tokens.inkPrimary,
      ),
      threadHeroTitle: TextStyle(
        fontFamily: headingFamily,
        fontFamilyFallback: headingFallback,
        fontSize: compactDesktop ? 23 : 21,
        fontWeight: FontWeight.w700,
        height: 1.34,
        letterSpacing: -0.3,
        color: tokens.inkPrimary,
      ),
      sectionHeading: TextStyle(
        fontFamily: headingFamily,
        fontFamilyFallback: headingFallback,
        fontSize: 16.5,
        fontWeight: FontWeight.w600,
        height: 1.35,
        letterSpacing: -0.2,
        color: tokens.inkPrimary,
      ),
      feedTitle: TextStyle(
        fontFamily: DejavuFonts.sans,
        fontFamilyFallback: DejavuFonts.sansFallback,
        fontSize: compactDesktop ? 14.8 : 15.5,
        fontWeight: FontWeight.w600,
        height: 1.42,
        letterSpacing: -0.1,
        color: tokens.inkPrimary,
      ),
      readingBody: TextStyle(
        fontFamily: DejavuFonts.sans,
        fontFamilyFallback: DejavuFonts.sansFallback,
        fontSize: bodyFontSize,
        fontWeight: FontWeight.w400,
        height: readingRhythm.bodyHeight,
        letterSpacing: 0.15,
        color: tokens.inkPrimary,
      ),
      quoteBody: TextStyle(
        fontFamily: DejavuFonts.sans,
        fontFamilyFallback: DejavuFonts.sansFallback,
        fontSize: (bodyFontSize - 1.5).clamp(12.5, 17.0),
        fontWeight: FontWeight.w400,
        height: readingRhythm.quoteHeight,
        letterSpacing: 0.1,
        color: tokens.inkSecondary,
      ),
      uiLabel: TextStyle(
        fontFamily: DejavuFonts.sans,
        fontFamilyFallback: DejavuFonts.sansFallback,
        fontSize: compactDesktop ? 13 : 13.5,
        fontWeight: FontWeight.w500,
        height: 1.30,
        color: tokens.inkPrimary,
      ),
      metaMono: TextStyle(
        fontFamily: DejavuFonts.mono,
        fontFamilyFallback: DejavuFonts.monoFallback,
        fontSize: compactDesktop ? 11.5 : 12,
        fontWeight: FontWeight.w400,
        height: 1.25,
        color: tokens.inkTertiary,
        fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
      ),
      microCaps: TextStyle(
        fontFamily: DejavuFonts.sans,
        fontFamilyFallback: DejavuFonts.sansFallback,
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
        height: 1.20,
        letterSpacing: 0.9,
        color: tokens.inkTertiary,
      ),
    );
  }

  static DejavuTypography of(BuildContext context) {
    return Theme.of(context).extension<DejavuTypography>() ??
        DejavuTypography.fromTokens(DejavuThemeTokens.of(context));
  }

  @override
  DejavuTypography copyWith({
    DejavuReadingRhythm? readingRhythm,
    double? blockSpacing,
    double? quoteSpacing,
    double? floorBottomPadding,
    TextStyle? masthead,
    TextStyle? threadHeroTitle,
    TextStyle? sectionHeading,
    TextStyle? feedTitle,
    TextStyle? readingBody,
    TextStyle? quoteBody,
    TextStyle? uiLabel,
    TextStyle? metaMono,
    TextStyle? microCaps,
    double? bodyFontSize,
    bool? useSerifHeadings,
  }) {
    return DejavuTypography(
      readingRhythm: readingRhythm ?? this.readingRhythm,
      blockSpacing:
          blockSpacing ?? readingRhythm?.blockSpacing ?? this.blockSpacing,
      quoteSpacing:
          quoteSpacing ?? readingRhythm?.quoteSpacing ?? this.quoteSpacing,
      floorBottomPadding:
          floorBottomPadding ??
          readingRhythm?.floorBottomPadding ??
          this.floorBottomPadding,
      masthead: masthead ?? this.masthead,
      threadHeroTitle: threadHeroTitle ?? this.threadHeroTitle,
      sectionHeading: sectionHeading ?? this.sectionHeading,
      feedTitle: feedTitle ?? this.feedTitle,
      readingBody:
          readingBody ??
          this.readingBody.copyWith(height: readingRhythm?.bodyHeight),
      quoteBody:
          quoteBody ??
          this.quoteBody.copyWith(height: readingRhythm?.quoteHeight),
      uiLabel: uiLabel ?? this.uiLabel,
      metaMono: metaMono ?? this.metaMono,
      microCaps: microCaps ?? this.microCaps,
      bodyFontSize: bodyFontSize ?? this.bodyFontSize,
      useSerifHeadings: useSerifHeadings ?? this.useSerifHeadings,
    );
  }

  @override
  DejavuTypography lerp(ThemeExtension<DejavuTypography>? other, double t) {
    if (other is! DejavuTypography) return this;
    return DejavuTypography(
      readingRhythm: t < .5 ? readingRhythm : other.readingRhythm,
      blockSpacing: lerpDouble(blockSpacing, other.blockSpacing, t)!,
      quoteSpacing: lerpDouble(quoteSpacing, other.quoteSpacing, t)!,
      floorBottomPadding: lerpDouble(
        floorBottomPadding,
        other.floorBottomPadding,
        t,
      )!,
      masthead: TextStyle.lerp(masthead, other.masthead, t)!,
      threadHeroTitle: TextStyle.lerp(
        threadHeroTitle,
        other.threadHeroTitle,
        t,
      )!,
      sectionHeading: TextStyle.lerp(sectionHeading, other.sectionHeading, t)!,
      feedTitle: TextStyle.lerp(feedTitle, other.feedTitle, t)!,
      readingBody: TextStyle.lerp(readingBody, other.readingBody, t)!,
      quoteBody: TextStyle.lerp(quoteBody, other.quoteBody, t)!,
      uiLabel: TextStyle.lerp(uiLabel, other.uiLabel, t)!,
      metaMono: TextStyle.lerp(metaMono, other.metaMono, t)!,
      microCaps: TextStyle.lerp(microCaps, other.microCaps, t)!,
      bodyFontSize: lerpDouble(bodyFontSize, other.bodyFontSize, t)!,
      useSerifHeadings: t < 0.5 ? useSerifHeadings : other.useSerifHeadings,
    );
  }
}
