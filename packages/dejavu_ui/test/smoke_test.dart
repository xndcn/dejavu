import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('package version and font constants are defined', () {
    expect(dejavuUiPackageVersion(), isNotEmpty);
    expect(DejavuFonts.sans, 'DejavuSans');
    expect(DejavuFonts.serif, 'DejavuSerif');
    expect(DejavuFonts.serifCjk, 'DejavuSerifCJK');
    expect(DejavuFonts.mono, 'DejavuMono');
    expect(DejavuFonts.sansFallback, isNotEmpty);
    expect(DejavuFonts.serifFallback, isNotEmpty);
    expect(DejavuFonts.serifFallback.first, DejavuFonts.serifCjk);
    expect(DejavuFonts.monoFallback, isNotEmpty);
  });

  test(
    'useSerifHeadings switches masthead, threadHeroTitle, and sectionHeading',
    () {
      final serifType = DejavuTypography.fromTokens(
        DejavuThemeTokens.xuanPaper,
        useSerifHeadings: true,
      );
      final sansType = DejavuTypography.fromTokens(
        DejavuThemeTokens.xuanPaper,
        useSerifHeadings: false,
      );

      for (final style in [
        serifType.masthead,
        serifType.threadHeroTitle,
        serifType.sectionHeading,
      ]) {
        expect(style.fontFamily, DejavuFonts.serif);
        expect(style.fontFamilyFallback, contains(DejavuFonts.serifCjk));
      }

      for (final style in [
        sansType.masthead,
        sansType.threadHeroTitle,
        sansType.sectionHeading,
      ]) {
        expect(style.fontFamily, DejavuFonts.sans);
        expect(style.fontFamilyFallback, DejavuFonts.sansFallback);
      }
    },
  );
}
