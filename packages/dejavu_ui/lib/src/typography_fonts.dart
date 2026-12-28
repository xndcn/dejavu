/// Bundled font family names and CJK fallback stacks for Dejavu.
abstract final class DejavuFonts {
  static const String sans = 'DejavuSans';
  static const String serif = 'DejavuSerif';
  static const String serifCjk = 'DejavuSerifCJK';
  static const String mono = 'DejavuMono';

  static const List<String> sansFallback = <String>[
    'Noto Sans CJK SC',
    'Noto Sans SC',
    'Source Han Sans SC',
    'PingFang SC',
    // Linux: `sans-serif` would draw many emoji as monochrome outlines.
    'Noto Color Emoji',
    'sans-serif',
  ];

  static const List<String> serifFallback = <String>[
    serifCjk,
    'Noto Serif CJK SC',
    'Noto Serif SC',
    'Source Han Serif SC',
    'Songti SC',
    'Noto Color Emoji',
    'serif',
  ];

  static const List<String> monoFallback = <String>[
    'Noto Sans Mono CJK SC',
    'Noto Sans CJK SC',
    'monospace',
  ];
}
