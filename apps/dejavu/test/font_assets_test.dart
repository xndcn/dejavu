import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const bundledFontAssets = <String>[
    'assets/fonts/Inter-Regular.otf',
    'assets/fonts/Inter-Italic.otf',
    'assets/fonts/Inter-SemiBold.otf',
    'assets/fonts/Inter-SemiBoldItalic.otf',
    'assets/fonts/LiberationSerif-Regular.ttf',
    'assets/fonts/LiberationSerif-Italic.ttf',
    'assets/fonts/LiberationSerif-Bold.ttf',
    'assets/fonts/NotoSerifSC-SemiBold.otf',
    'assets/fonts/JetBrainsMono-Regular.ttf',
    'assets/fonts/JetBrainsMono-Medium.ttf',
    'assets/fonts/JetBrainsMono-SemiBold.ttf',
    'assets/fonts/JetBrainsMono-Bold.ttf',
  ];

  test('all declared OFL font assets are bundled and non-empty', () async {
    for (final asset in bundledFontAssets) {
      final data = await rootBundle.load(asset);
      expect(data.lengthInBytes, greaterThan(1024), reason: 'Empty $asset');
    }
  });
}
