import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('package version and font constants are defined', () {
    expect(dejavuUiPackageVersion(), isNotEmpty);
    expect(DejavuFonts.sans, 'DejavuSans');
    expect(DejavuFonts.serif, 'DejavuSerif');
    expect(DejavuFonts.mono, 'DejavuMono');
    expect(DejavuFonts.sansFallback, isNotEmpty);
    expect(DejavuFonts.serifFallback, isNotEmpty);
    expect(DejavuFonts.monoFallback, isNotEmpty);
  });
}
