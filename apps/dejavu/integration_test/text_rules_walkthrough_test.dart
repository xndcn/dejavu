// Native walk of underlines and washes with the fonts of the real device:
// highlights, notes, AI annotations and links under mixed Latin and Chinese.
// Every ruled line is checked pixel by pixel. All text is synthetic.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/reader/content_view.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

const _capture = bool.fromEnvironment('RULES_CAPTURE');
const _out = String.fromEnvironment(
  'RULES_OUT',
  defaultValue: '/tmp/dejavu_rules_walk',
);

const _pure = 'Ng版有个导航栏着色的选项';
const _ai = 'IBIS 能抵消手抖，却不能让 moving subject 停下来，快门还得到 1/250s';
const _heading = 'Typography 与中文标题 (gypq)';

final _content = Content([
  TextBlock([const TextRun('$_pure，在主题里，可以设置最顶上横梁有颜色，而不是全白')]),
  TextBlock([
    const TextRun('实测：MSVC构建\\亮度'),
    const TextRun('音量控制_msvc_48128.exe', marks: Marks.code),
    const TextRun(' 可以'),
    const TextRun('直接拷去 replace', marks: Marks.bold),
    const TextRun('替换，启动、热键 7/7、OSD 全部正常（时钟也对）'),
  ]),
  TextBlock([const TextRun('楼上说的 $_ai。')]),
  TextBlock([
    const TextRun('详见 '),
    const TextRun('GitHub 上的 README 说明页', href: 'https://example.org/readme'),
    const TextRun('，'),
    const TextRun('代码 link', href: 'https://example.org/c', marks: Marks.code),
    const TextRun('，'),
    const TextRun('下划线 underline 文字', marks: Marks.underline),
    const TextRun('，'),
    const TextRun('改价 was 3299 已出', marks: Marks.underline | Marks.strike),
    const EmojiInline(code: 'smile'),
  ]),
  TextBlock([const TextRun(_heading)], heading: 2, align: BlockAlign.center),
  QuoteBlock([
    TextBlock([
      const TextRun('引用里的 '),
      const TextRun('Xiaomi 17 Ultra 影像样张', href: 'https://example.org/x'),
      const TextRun(' 也要对齐'),
    ]),
  ]),
]);

LocalPostHighlight _highlight(
  String id,
  int block,
  String from,
  String to, {
  HighlightColor color = HighlightColor.c2,
  String note = '',
  bool ai = false,
}) {
  final text = [
    for (final inline in (_content.blocks[block] as TextBlock).inlines)
      if (inline is TextRun) inline.text,
  ].join();
  final start = text.indexOf(from);
  final end = text.indexOf(to, start) + to.length;
  final at = DateTime.utc(2026, 12, 24);
  return LocalPostHighlight(
    id: id,
    siteId: '4d4y',
    threadId: 't',
    postId: 'p',
    blockIndex: block,
    startOffset: start,
    endOffset: end,
    exactText: text.substring(start, end),
    color: color,
    noteText: note,
    origin: ai ? HighlightOrigin.ai : HighlightOrigin.user,
    aiMode: ai ? 'explain' : '',
    createdAt: at,
    updatedAt: at,
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('every rule is one straight line on this device', (tester) async {
    final capture = GlobalKey();
    final tapped = <String>[];
    final run = DateTime.now().microsecondsSinceEpoch;
    final highlights = [
      _highlight('pure', 0, 'Ng', '选项'),
      _highlight('note', 1, 'MSVC', '正常', note: '留个底'),
      _highlight('ai', 2, 'IBIS', '1/250s', note: '**解释**', ai: true),
      _highlight('heading', 4, 'Typography', 'gypq)', color: HighlightColor.c3),
    ];

    Future<int> check(String name) async {
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      const ratio = 3.0;
      final image = await boundary.toImage(pixelRatio: ratio);
      final raw = (await image.toByteData())!;
      if (_capture) {
        final dir = Directory(
          Platform.isAndroid ? '/sdcard/Download/dejavu_rules_$run' : _out,
        );
        await dir.create(recursive: true);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '${dir.path}/$name.png',
        ).writeAsBytes(png!.buffer.asUint8List());
      }
      final width = image.width, height = image.height;
      image.dispose();
      var checked = 0;
      for (final paragraph in tester.renderObjectList<RenderParagraph>(
        find.descendant(
          of: find.byType(EditorialTextRules),
          matching: find.byType(RichText),
        ),
      )) {
        final toPage = paragraph.getTransformTo(boundary);
        for (final line in editorialRuledLines(paragraph)) {
          // Links are translucent; their colour depends on the surface.
          if (line.rule.color!.a < 1) continue;
          final from = MatrixUtils.transformPoint(
            toPage,
            Offset(line.left, line.top + line.rule.thickness / 2),
          );
          final y = (from.dy * ratio).floor();
          if (y >= height) continue;
          final share = _share(
            raw,
            width,
            y,
            ((from.dx + 1) * ratio).ceil(),
            ((from.dx + line.right - line.left - 1) * ratio).floor(),
            line.rule.color!,
          );
          // Dashes are 4.5 of 7 pixels; glyphs that hang below the baseline
          // cover a little of any line.
          final least = line.rule.style == TextDecorationStyle.dashed
              ? .45
              : .8;
          expect(share, greaterThan(least), reason: '$name y=$y');
          checked++;
        }
      }
      debugPrint('RULES WALK $name · $checked lines');
      return checked;
    }

    for (final (name, theme, width, scale) in [
      ('01-xuan', DejavuThemeTokens.xuanPaper, 390.0, 1.0),
      ('02-song', DejavuThemeTokens.songYan, 390.0, 1.0),
      ('03-qi', DejavuThemeTokens.xuanQi, 390.0, 1.0),
      ('04-qi-narrow-large', DejavuThemeTokens.xuanQi, 320.0, 1.5),
      ('05-xuan-wide', DejavuThemeTokens.xuanPaper, 680.0, 1.0),
    ]) {
      for (final search in [false, if (name == '01-xuan') true]) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('$name$search'),
            debugShowCheckedModeBanner: false,
            theme: DejavuThemeFactory.materialTheme(theme),
            home: Scaffold(
              body: SingleChildScrollView(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: RepaintBoundary(
                    key: capture,
                    child: Container(
                      width: width,
                      color: theme.bgCanvas,
                      padding: const EdgeInsets.all(16),
                      child: MediaQuery(
                        data: MediaQueryData(
                          size: Size(width, 900),
                          textScaler: TextScaler.linear(scale),
                        ),
                        child: SelectionArea(
                          child: PostContentView(
                            content: _content,
                            postId: 'p',
                            highlights: highlights,
                            inlineNoteDisplayMode:
                                ReaderInlineNoteDisplayMode.hidden,
                            searchHighlightQuery: search ? 'osd 版有' : null,
                            onTapHighlight: (hit) => tapped.add(hit.id),
                            onLocatePost: (_) {},
                            onOpenImage: (_, _) {},
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));
        final checked = await check('$name${search ? '-search' : ''}');
        expect(checked, greaterThanOrEqualTo(4));
        expect(tester.takeException(), isNull);
      }
    }

    // The proxy leaves taps on a highlight alone.
    final first = tester.renderObject<RenderParagraph>(
      find
          .descendant(
            of: find.byType(EditorialTextRules),
            matching: find.byType(RichText),
          )
          .first,
    );
    final line = editorialRuledLines(first).first;
    await tester.tapAt(
      first.localToGlobal(Offset(line.left + 30, line.baseline - 5)),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(tapped, ['pure']);
  });
}

/// How much of a pixel row has [color].
double _share(
  ByteData raw,
  int width,
  int y,
  int from,
  int to,
  ui.Color color,
) {
  var same = 0, all = 0;
  for (var x = from; x < to; x++, all++) {
    final at = (y * width + x) * 4;
    final off = [
      raw.getUint8(at) - color.r * 255,
      raw.getUint8(at + 1) - color.g * 255,
      raw.getUint8(at + 2) - color.b * 255,
    ].map((d) => d.abs()).reduce((a, b) => a > b ? a : b);
    if (off < 12) same++;
  }
  return all == 0 ? 0 : same / all;
}
