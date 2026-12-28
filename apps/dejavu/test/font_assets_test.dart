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

  test('Inter leaves emoji to the colour font', () async {
    // Upstream Inter draws these as flat outlines, which would win over the
    // colour font for ❤️ and ☀️. Drop them again when updating the files.
    for (final asset in bundledFontAssets.where((a) => a.contains('Inter'))) {
      final mapped = _characters(await rootBundle.load(asset));
      expect(mapped, contains('A'.runes.single), reason: asset);
      expect(mapped.intersection('☀♥⚠❤⬆‼⁉'.runes.toSet()), isEmpty);
    }
  });
}

/// The BMP characters in the font's format 4 `cmap`.
Set<int> _characters(ByteData font) {
  final cmap = [
    for (var i = 0; i < font.getUint16(4); i++)
      if (font.getUint32(12 + i * 16) == 0x636D6170)
        font.getUint32(12 + i * 16 + 8),
  ].single;
  final characters = <int>{};
  for (var i = 0; i < font.getUint16(cmap + 2); i++) {
    final table = cmap + font.getUint32(cmap + 4 + i * 8 + 4);
    if (font.getUint16(table) != 4) continue;
    final size = font.getUint16(table + 6);
    for (var at = table + 14; at < table + 14 + size; at += 2) {
      final end = font.getUint16(at);
      final start = font.getUint16(at + size + 2);
      for (var c = start; c <= end && c != 0xFFFF; c++) {
        characters.add(c);
      }
    }
  }
  return characters;
}
