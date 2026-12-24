import 'dart:io';
import 'dart:ui' as ui;

import 'package:dejavu/features/reader/content_view.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

/// Real fonts: Inter for Latin letters, and a bundled Chinese face with other
/// metrics as its fallback.
void main() {
  const base = TextStyle(
    fontFamily: DejavuFonts.sans,
    fontFamilyFallback: ['DejavuSerifCJK'],
    fontSize: 15.5,
    height: 1.72,
    color: Color(0xFF222222),
  );
  const red = Color(0xFFC03020);
  const rule = EditorialTextRule(
    color: red,
    thickness: 1.8,
    wash: Color(0x14C03020),
  );

  setUpAll(() async {
    Future<ByteData> font(String name) => rootBundle.load('assets/fonts/$name');
    await (FontLoader(
      DejavuFonts.sans,
    )..addFont(font('Inter-Regular.otf'))).load();
    await (FontLoader(
      'DejavuSerifCJK',
    )..addFont(font('NotoSerifSC-SemiBold.otf'))).load();
  });

  Future<RenderParagraph> pump(
    WidgetTester tester,
    List<InlineSpan> children, {
    bool ruled = true,
    double width = 330,
    int? maxLines,
    TextAlign align = TextAlign.start,
  }) async {
    final text = RichText(
      textAlign: align,
      strutStyle: ruled ? EditorialTextRules.strut : null,
      maxLines: maxLines,
      overflow: maxLines == null ? TextOverflow.clip : TextOverflow.ellipsis,
      text: TextSpan(style: base, children: children),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: const Key('page'),
            child: Container(
              width: width,
              color: const Color(0xFFFFFFFF),
              child: ruled ? EditorialTextRules(child: text) : text,
            ),
          ),
        ),
      ),
    );
    return tester.renderObject(find.byType(RichText));
  }

  testWidgets('one line per row across Latin and Chinese', (tester) async {
    const text =
        'Ng版有个导航栏着色的选项，MSVC构建\\亮度音量控制_msvc_48128.exe 可以直接替换，OSD、时钟全部正常';
    final paragraph = await pump(tester, [
      const RuledTextSpan(text: text, style: base, rule: rule),
    ]);
    final painter = TextPainter(
      text: const TextSpan(text: text, style: base),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 330);
    addTearDown(painter.dispose);
    final metrics = painter.computeLineMetrics();
    expect(metrics.length, greaterThan(1));
    final lines = editorialRuledLines(paragraph);
    expect(lines, hasLength(metrics.length));
    for (final (i, line) in lines.indexed) {
      // The reported metrics are rounded, the boxes are not.
      expect(line.baseline, moreOrLessEquals(metrics[i].baseline, epsilon: .5));
      expect(line.top, greaterThan(line.baseline));
      expect(line.right - line.left, greaterThan(20));
    }
    expect(paragraph.size.height, painter.height, reason: '支柱不改变行高');
  });

  testWidgets('the space at a wrap is not underlined', (tester) async {
    final paragraph = await pump(tester, const [
      RuledTextSpan(text: 'alpha beta gamma', style: base, rule: rule),
    ], width: 90);
    final lines = editorialRuledLines(paragraph);
    final [word] = paragraph.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: 10),
    );
    expect(lines, hasLength(2));
    expect(lines.first.right, moreOrLessEquals(word.right, epsilon: .01));

    // The same when the rule ends there and other text goes on below.
    for (final space in [' ', '\u3000']) {
      final ends = await pump(tester, [
        RuledTextSpan(text: 'alpha beta$space', style: base, rule: rule),
        const TextSpan(text: 'gamma'),
      ], width: 90);
      final [line] = editorialRuledLines(ends);
      expect(line.right, moreOrLessEquals(word.right, epsilon: .01));
    }
    // A space with text after it on the row belongs to the rule.
    final within = await pump(tester, const [
      RuledTextSpan(text: 'alpha ', style: base, rule: rule),
      TextSpan(text: 'b'),
    ]);
    final [alpha] = within.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: 5),
    );
    expect(editorialRuledLines(within).single.right, greaterThan(alpha.right));
  });

  testWidgets('right-to-left words keep their line', (tester) async {
    final paragraph = await pump(tester, const [
      RuledTextSpan(
        text: '中文 שלום עולם טוב מאוד כאן ועכשיו שוב ושוב',
        style: base,
        rule: rule,
      ),
    ], width: 120);
    final boxes = paragraph.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: 40),
      boxHeightStyle: ui.BoxHeightStyle.max,
    );
    for (final line in editorialRuledLines(paragraph)) {
      final right = boxes
          .where((b) => b.top < line.baseline && b.bottom > line.baseline)
          .map((b) => b.right)
          .reduce((a, b) => a > b ? a : b);
      expect(line.right, greaterThan(right - 6));
    }
  });

  testWidgets('spans inside a rule do not interrupt it', (tester) async {
    final paragraph = await pump(tester, const [
      TextSpan(text: '前文'),
      RuledTextSpan(text: 'Ng版', style: base, rule: rule),
      RuledTextSpan(
        text: '导航',
        style: base,
        rule: EditorialTextRule(color: red, thickness: 1.8, wash: red),
      ),
      TextSpan(text: '后文'),
      RuledTextSpan(text: '另一处', style: base, rule: rule),
    ]);
    expect(editorialRuledLines(paragraph), hasLength(2));
  });

  testWidgets('a clipped excerpt has no line below its last row', (
    tester,
  ) async {
    final paragraph = await pump(tester, [
      RuledTextSpan(text: 'Ng版导航栏着色 ' * 20, style: base, rule: rule),
    ], maxLines: 2);
    final lines = editorialRuledLines(paragraph);
    expect(lines, hasLength(2));
    expect(lines.last.top, lessThan(paragraph.size.height));
    expect(lines.last.right, lessThanOrEqualTo(paragraph.size.width));
  });

  Future<ui.Color> pixel(WidgetTester tester, double x, double y) async {
    final page = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const Key('page')),
    );
    return (await tester.runAsync(() async {
      final image = await page.toImage();
      final data = (await image.toByteData())!;
      final at = 4 * (image.width * y.floor() + x.floor());
      image.dispose();
      return Color.fromARGB(
        255,
        data.getUint8(at),
        data.getUint8(at + 1),
        data.getUint8(at + 2),
      );
    }))!;
  }

  const blue = Color(0xFF0000FF);
  const thick = EditorialTextRule(color: red, thickness: 3, wash: blue);

  testWidgets('a new wash alone is painted', (tester) async {
    await pump(tester, const [
      RuledTextSpan(text: '版本', style: base, rule: rule),
    ]);
    expect(await pixel(tester, 1, 2), isNot(blue));
    await pump(tester, const [
      RuledTextSpan(text: '版本', style: base, rule: thick),
    ]);
    expect(await pixel(tester, 1, 2), blue);
  });

  testWidgets('rules follow the text to a new place', (tester) async {
    // No glyph hangs down into the line.
    const text = [RuledTextSpan(text: 'HHHHHH', style: base, rule: thick)];
    for (final align in [TextAlign.start, TextAlign.center, TextAlign.end]) {
      final paragraph = await pump(tester, text, align: align);
      final line = editorialRuledLines(paragraph).single;
      expect(await pixel(tester, line.left + 5, line.top + 1.5), red);
      expect(await pixel(tester, line.left + 5, 2), blue);
      if (align != TextAlign.start) {
        expect(
          await pixel(tester, line.left - 5, line.top + 1.5),
          const Color(0xFFFFFFFF),
        );
      }
    }
  });

  testWidgets('highlighted code and found words keep their line', (
    tester,
  ) async {
    const tokens = DejavuThemeTokens.xuanPaper;
    const text = '前文 msvc_48128 命中 text 后文';
    final at = DateTime.utc(2026);
    Future<List<RuledTextSpan>> spans({bool highlighted = false}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(tokens),
          home: Scaffold(
            body: PostContentView(
              content: Content([
                TextBlock(const [
                  TextRun('前文 '),
                  TextRun('msvc_48128', marks: Marks.code),
                  TextRun(' 命中 text 后文', marks: Marks.underline),
                ]),
              ]),
              postId: 'p',
              highlights: [
                if (highlighted)
                  LocalPostHighlight(
                    id: 'h',
                    siteId: 's',
                    threadId: 't',
                    postId: 'p',
                    blockIndex: 0,
                    startOffset: 0,
                    endOffset: text.length,
                    exactText: text,
                    color: HighlightColor.c2,
                    createdAt: at,
                    updatedAt: at,
                  ),
              ],
              searchHighlightQuery: '命中',
              isActiveSearchMatchFloor: true,
              onLocatePost: (_) {},
              onOpenImage: (_, _) {},
            ),
          ),
        ),
      );
      final found = <RuledTextSpan>[];
      tester
          .widget<RichText>(
            find.descendant(
              of: find.byType(EditorialTextRules),
              matching: find.byType(RichText),
            ),
          )
          .text
          .visitChildren((span) {
            expect(span.style?.backgroundColor, isNull, reason: '背景会盖住先画的线');
            if (span is RuledTextSpan) found.add(span);
            return true;
          });
      return found;
    }

    RuledTextSpan of(List<RuledTextSpan> all, String text) =>
        all.firstWhere((span) => span.text!.contains(text));
    final plain = await spans();
    expect(of(plain, 'msvc').rule.wash, tokens.bgSubtle);
    expect(of(plain, '命中').rule.wash, tokens.accentPrimary);
    expect(of(plain, '命中').rule.color, isNotNull, reason: '原文下划线不断开');
    final marked = await spans(highlighted: true);
    expect(of(marked, 'msvc').rule.wash, isNot(tokens.bgSubtle));
    expect(of(marked, 'msvc').rule.color, tokens.accentPrimary);
    expect(tester.takeException(), isNull);
  });

  // Saves a picture to look at: DEJAVU_RULES_OUT=file.png flutter test …
  final out = Platform.environment['DEJAVU_RULES_OUT'] ?? '';
  testWidgets('sample sheet', skip: out.isEmpty, (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const text = 'Ng版有个导航栏着色的选项，在 Typography 主题里，可以设置最顶上横梁有颜色，而不是全白 (gyp) 完';
    TextSpan old(TextDecorationStyle style, double thickness) => TextSpan(
      text: '$text\n',
      style: base.copyWith(
        backgroundColor: rule.wash,
        decoration: TextDecoration.underline,
        decorationColor: red,
        decorationStyle: style,
        decorationThickness: thickness,
      ),
    );
    RuledTextSpan now(TextDecorationStyle style, double thickness) =>
        RuledTextSpan(
          text: '$text\n',
          style: base,
          rule: EditorialTextRule(
            color: red,
            style: style,
            thickness: thickness,
            wash: rule.wash,
          ),
        );
    await pump(tester, [
      for (final (style, width) in const [
        (TextDecorationStyle.solid, 1.8),
        (TextDecorationStyle.double, 1.35),
        (TextDecorationStyle.dashed, 1.6),
        (TextDecorationStyle.solid, 1.0),
      ]) ...[
        old(style, width),
        const TextSpan(text: '\n', style: TextStyle(fontSize: 5)),
        now(style, width),
        const TextSpan(text: '\n', style: TextStyle(fontSize: 5)),
      ],
    ]);
    final page = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const Key('page')),
    );
    await tester.runAsync(() async {
      final image = await page.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(out).writeAsBytes(data!.buffer.asUint8List());
    });
  });
}
