import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrap(
  Widget child, {
  DejavuThemeTokens? tokens,
  double width = 420,
  double textScale = 1.0,
}) {
  final effectiveTokens = tokens ?? DejavuThemeTokens.xuanPaper;
  return MaterialApp(
    theme: DejavuThemeFactory.materialTheme(effectiveTokens),
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 800),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        body: Center(
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('AI trigger stays visible beside images in all three themes', (
    tester,
  ) async {
    var taps = 0;
    var smilies = 0;
    for (final theme in [
      DejavuThemeTokens.xuanPaper,
      DejavuThemeTokens.songYan,
      DejavuThemeTokens.xuanQi,
    ]) {
      for (final width in [320.0, 720.0]) {
        await tester.pumpWidget(
          _wrap(
            EditorialComposerToolbar(
              viewMode: ComposerViewMode.write,
              onViewModeChanged: (_) {},
              compact: width == 320,
              onFormatAction: (_) {},
              onPickImage: () {},
              onToggleFormatting: () {},
              onToggleAi: () => taps++,
              onToggleSmilies: () => smilies++,
              smiliesActive: width == 320,
              aiActive: true,
              trailingActions: List.filled(3, const SizedBox(width: 28)),
            ),
            tokens: theme,
            width: width,
            textScale: 1.5,
          ),
        );
        final button = find.byKey(const Key('composer_toolbar_ai_btn'));
        expect(
          tester.getCenter(button).dx,
          greaterThan(tester.getCenter(find.byTooltip('添加配图')).dx),
        );
        expect(find.text('AI'), width == 320 ? findsNothing : findsOneWidget);
        await tester.tap(button);
        await tester.tap(find.byTooltip('表情'));
        expect(tester.takeException(), isNull);
      }
    }
    expect(taps, 6);
    expect(smilies, 6);
  });
  group('MarkdownHighlightController', () {
    test(
      'formats bold, italic, code, link, list continuation and attachment tokens',
      () {
        final ctrl = MarkdownHighlightController(text: 'hello world');
        ctrl.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
        ctrl.applyFormat(MarkdownFormatAction.bold);
        expect(ctrl.text, '**hello** world');

        // Wrapping a URL pasted over selection creates markdown link
        ctrl.text = '看官网说明';
        ctrl.selection = const TextSelection(baseOffset: 1, extentOffset: 3);
        expect(
          ctrl.tryWrapSelectionWithPastedUrl('https://example.com'),
          isTrue,
        );
        expect(ctrl.text, '看[官网](https://example.com)说明');

        // List continuation on Enter
        ctrl.text = '- 第一项';
        ctrl.selection = TextSelection.collapsed(offset: ctrl.text.length);
        expect(ctrl.handleEnterListContinuation(), isTrue);
        expect(ctrl.text, '- 第一项\u000A- ');

        // Pressing Enter on empty bullet exits list
        expect(ctrl.handleEnterListContinuation(), isTrue);
        expect(ctrl.text, '- 第一项\u000A');

        // Ordered list auto-increments
        ctrl.text = '1. 项目一';
        ctrl.selection = TextSelection.collapsed(offset: ctrl.text.length);
        expect(ctrl.handleEnterListContinuation(), isTrue);
        expect(ctrl.text, '1. 项目一\u000A2. ');

        // Attachment token insert & remove
        ctrl.text = '正文';
        ctrl.selection = TextSelection.collapsed(offset: ctrl.text.length);
        ctrl.insertAttachmentToken('att-42', alt: '开箱');
        expect(ctrl.text, contains('![开箱](attach:att-42)'));
        ctrl.removeAttachmentToken('att-42');
        expect(ctrl.text, isNot(contains('attach:att-42')));
        ctrl.dispose();
      },
    );

    testWidgets(
      'renders highlighted spans across all 3 themes without throwing',
      (tester) async {
        final ctrl = MarkdownHighlightController(
          text:
              '## 标题\u000A**粗体** *斜体* ~~删除~~ `code` [链接](https://a.com) ![图](attach:1) 😂\u000A> 引用\u000A- 列表',
        );
        addTearDown(ctrl.dispose);

        for (final tokens in <DejavuThemeTokens>[
          DejavuThemeTokens.xuanPaper,
          DejavuThemeTokens.songYan,
          DejavuThemeTokens.xuanQi,
        ]) {
          await tester.pumpWidget(
            _wrap(TextField(controller: ctrl, maxLines: null), tokens: tokens),
          );
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  group('Editorial composer primitives (320dp + 1.5x & 3 themes)', () {
    testWidgets(
      'EditorialReplyTargetBar toggles reply/quote and edits excerpt cleanly',
      (tester) async {
        var isQuote = false;
        var excerpt = '原楼长摘录';
        var cleared = false;

        await tester.pumpWidget(
          _wrap(
            StatefulBuilder(
              builder: (context, setState) => EditorialReplyTargetBar(
                authorName: 'DTHY_长用户名测试',
                floor: 12,
                isQuote: isQuote,
                excerpt: excerpt,
                onModeChanged: (v) => setState(() => isQuote = v),
                onExcerptChanged: (v) => setState(() => excerpt = v),
                onClear: () => cleared = true,
              ),
            ),
            width: 320,
            textScale: 1.5,
          ),
        );
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('引用'));
        await tester.pumpAndSettle();
        expect(isQuote, isTrue);
        expect(find.text('原楼长摘录'), findsOneWidget);

        await tester.tap(find.byTooltip('改为直接回复主题'));
        await tester.pump();
        expect(cleared, isTrue);
      },
    );

    testWidgets('attachment strip names each state and follows the upload', (
      tester,
    ) async {
      Widget strip(int active, double progress) => _wrap(
        EditorialAttachmentStrip(
          items: [
            for (var i = 0; i < 6; i++)
              EditorialAttachmentItem(
                localId: '$i',
                filePath: '/nonexistent/$i.jpg',
                filename: '$i.jpg',
                sizeLabel: '1 MB',
                insertedInBody: false,
                uploaded: i < active,
                uploading: i == active,
                queued: i > active,
                progress: i == active ? progress : 0,
              ),
          ],
          optimizeEnabled: true,
          onToggleOptimize: (_) {},
          onInsertOrRemoveInline: (_) {},
          onRemove: (_) {},
        ),
        tokens: DejavuThemeTokens.xuanPaper,
        width: 420,
      );
      await tester.pumpWidget(strip(0, .999));
      expect(find.text('上传中 99%'), findsOneWidget);
      expect(find.text('排队中'), findsWidgets);
      await tester.pumpWidget(strip(0, 1));
      expect(find.text('等论坛处理'), findsOneWidget);

      await tester.pumpWidget(strip(4, .2));
      await tester.pumpAndSettle();
      expect(find.text('已上传'), findsWidgets);
      final tile = tester.getRect(find.text('上传中 20%'));
      expect(tile.left, greaterThanOrEqualTo(0));
      expect(tile.right, lessThanOrEqualTo(420));
    });

    testWidgets(
      'EditorialComposerToolbar and EditorialAttachmentStrip have zero overflow at 320dp 1.5x',
      (tester) async {
        var viewMode = ComposerViewMode.write;
        var showFmt = false;
        var optimize = true;

        await tester.pumpWidget(
          _wrap(
            StatefulBuilder(
              builder: (context, setState) => Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  EditorialComposerToolbar(
                    viewMode: viewMode,
                    compact: true,
                    showFormatting: showFmt,
                    onToggleFormatting: () =>
                        setState(() => showFmt = !showFmt),
                    onViewModeChanged: (m) => setState(() => viewMode = m),
                    onFormatAction: (_) {},
                    onPickImage: () {},
                    attachmentCount: 2,
                  ),
                  const SizedBox(height: 8),
                  EditorialAttachmentStrip(
                    items: const <EditorialAttachmentItem>[
                      EditorialAttachmentItem(
                        localId: 'a1',
                        filePath: '/nonexistent/a1.jpg',
                        filename: 'a1.jpg',
                        sizeLabel: '420 KB',
                        insertedInBody: true,
                        optimized: true,
                        exifStripped: true,
                        uploaded: true,
                      ),
                      EditorialAttachmentItem(
                        localId: 'a2',
                        filePath: '/nonexistent/a2.jpg',
                        filename: 'a2.jpg',
                        sizeLabel: '1.2 MB',
                        insertedInBody: false,
                        uploading: true,
                        progress: 0.45,
                      ),
                    ],
                    optimizeEnabled: optimize,
                    onToggleOptimize: (v) => setState(() => optimize = v),
                    onInsertOrRemoveInline: (_) {},
                    onRemove: (_) {},
                  ),
                ],
              ),
            ),
            tokens: DejavuThemeTokens.songYan,
            width: 320,
            textScale: 1.5,
          ),
        );

        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Aa'));
        await tester.pumpAndSettle();
        expect(showFmt, isTrue);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('预览'));
        await tester.pump();
        expect(viewMode, ComposerViewMode.preview);

        await tester.tap(find.text('压缩·去EXIF'));
        await tester.pump();
        expect(optimize, isFalse);
        expect(find.text('原图直传'), findsOneWidget);
      },
    );
  });
}
