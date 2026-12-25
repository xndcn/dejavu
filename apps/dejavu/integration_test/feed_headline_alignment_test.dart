import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/features/feed/feed_row.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

const _rowBoundary = ValueKey('feed row boundary');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('feed headline ink aligns with the avatar and reply badge', (
    tester,
  ) async {
    const titles = [
      'ddr4内存条的价格什么时候才能降下来？',
      '输给他的请举手，我先来',
      'DDR4 Memory Prices',
      'ddr4 tips for gaming',
      'DDR4 Memory Price Update 考虑购买吗',
      '［自用］相机镜头出手',
      '中文标题',
    ];
    final now = DateTime.utc(2026, 1, 1);
    final avatarCache = AvatarDiskCache(null);

    for (final tokens in [
      DejavuThemeTokens.xuanQi,
      DejavuThemeTokens.xuanPaper,
    ]) {
      for (final (width, scale) in [(380.0, 1.0), (320.0, 1.5)]) {
        for (final (index, title) in titles.indexed) {
          final row = EditorialFeedRow(
            thread: ThreadSummary(
              id: '1',
              boardId: '2',
              title: title,
              authorName: 'Author',
              authorId: '1',
              createdDate: now,
              replyCount: 20,
              viewCount: 100,
              lastPostAt: now,
              lastPosterName: 'Last',
              isDigest: index == titles.length - 1,
              isRated: index == titles.length - 1,
              titleStyle: index == titles.length - 1
                  ? const ThreadTitleStyle(color: 0x3C9D40)
                  : null,
            ),
            readState: index == 0
                ? ThreadReadVisualState.hasNewReplies
                : ThreadReadVisualState.neverRead,
            hasAiSummary: false,
            selected: false,
            avatarCache: avatarCache,
            avatarUri: null,
            now: now,
            onOpenThread: () {},
            onOpenReplies: () {},
            onPrefetchIntent: () {},
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: DejavuThemeFactory.materialTheme(tokens),
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: width,
                    child: RepaintBoundary(
                      key: _rowBoundary,
                      child: Material(color: tokens.bgSurface, child: row),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final avatarTop = tester.getTopLeft(find.byType(MonogramAvatar)).dy;
          final badge = find
              .ancestor(
                of: find.text('20'),
                matching: find.byType(DecoratedBox),
              )
              .first;
          expect(tester.getTopLeft(badge).dy, avatarTop);

          final headline = find.textContaining(title);
          final paragraph = tester.renderObject<RenderParagraph>(headline);
          final titleStart = paragraph.text.toPlainText().indexOf(title);
          final firstGlyph = paragraph
              .getBoxesForSelection(
                TextSelection(
                  baseOffset: titleStart,
                  extentOffset: titleStart + 1,
                ),
              )
              .first;
          final bounds = tester.getRect(headline);
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(_rowBoundary),
          );
          final origin = boundary.localToGlobal(Offset.zero);
          // Sample the real title ink and leave any inline tag outside the crop.
          final area = Rect.fromLTRB(
            bounds.left + firstGlyph.left,
            avatarTop - 8,
            bounds.right,
            avatarTop + 8,
          ).shift(-origin);
          final inkTop = await _firstPaintedY(boundary, area, tokens);
          expect(
            inkTop,
            closeTo(avatarTop - origin.dy, 1),
            reason: '$title at $scale× in ${tokens.brightness.name}',
          );
        }
      }
    }
  });
}

Future<double> _firstPaintedY(
  RenderRepaintBoundary boundary,
  Rect area,
  DejavuThemeTokens tokens,
) async {
  const pixelRatio = 3.0;
  final image = await boundary.toImage(pixelRatio: pixelRatio);
  try {
    final pixels = (await image.toByteData())!.buffer.asUint8List();
    final threshold = (tokens.bgSurface.r + tokens.inkPrimary.r) * 255 / 2;
    final left = (area.left * pixelRatio).floor();
    final right = (area.right * pixelRatio).floor();
    final top = (area.top * pixelRatio).floor();
    final bottom = (area.bottom * pixelRatio).ceil();
    for (var y = top; y < bottom; y++) {
      for (var x = left; x < right; x++) {
        final red = pixels[(y * image.width + x) * 4];
        if (tokens.isDark ? red > threshold : red < threshold) {
          return y / pixelRatio;
        }
      }
    }
    fail('No title ink was painted in the sample area.');
  } finally {
    image.dispose();
  }
}
