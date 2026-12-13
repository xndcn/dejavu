import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/avatar_cache.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/reader/thread_minimap_model.dart';
import 'package:dejavu/features/reader/thread_minimap_scrubber.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Post _buildPost({
  required int floor,
  required String authorId,
  required String authorName,
  required DateTime postedAt,
  String text = '这是一条用于测试微图导航的长帖回复内容。',
  int imageCount = 0,
  String? quoteAuthor,
}) {
  final blocks = <Block>[
    if (quoteAuthor != null)
      QuoteBlock(<Block>[
        TextBlock(<Inline>[const TextRun('被引用的原始讨论观点内容')]),
      ], authorName: quoteAuthor),
    TextBlock(<Inline>[TextRun(text)]),
    for (var i = 0; i < imageCount; i++)
      ImageBlock(url: 'https://example.com/img_${floor}_$i.jpg'),
  ];
  return Post(
    id: 'p$floor',
    sortKey: floor * 10,
    floor: floor,
    authorName: authorName,
    authorId: authorId,
    postedAt: postedAt.toUtc(),
    content: Content(blocks),
    rawHtml: '<p>$text</p>',
    contentHash: 'h_$floor',
  );
}

Map<int, List<Post>> _buildMultiDayCachedPages({
  required DateTime now,
  bool includeUncachedGap = true,
}) {
  final day1 = DateTime(now.year, now.month, now.day - 2, 9, 15);
  final day2 = DateTime(now.year, now.month, now.day - 1, 10, 0);
  final day3 = DateTime(now.year, now.month, now.day, 14, 30);

  List<Post> makePage(int page, DateTime startAt, {int count = 20}) {
    final baseFloor = (page - 1) * 20 + 1;
    return List<Post>.generate(count, (i) {
      final floor = baseFloor + i;
      final isOp = floor == 1 || i % 7 == 0;
      return _buildPost(
        floor: floor,
        authorId: isOp ? 'op_uid' : 'u_${(floor % 6) + 1}',
        authorName: isOp ? '楼主阿明' : '坛友${(floor % 6) + 1}',
        postedAt: startAt.add(Duration(hours: i ~/ 2, minutes: (i % 2) * 25)),
        text: '第$floor楼讨论记录：${'详实内容' * ((i % 4) + 1)}',
        imageCount: i % 5 == 0 ? 2 : 0,
        quoteAuthor: i == 5 ? '楼主阿明' : null,
      );
    });
  }

  return <int, List<Post>>{
    1: makePage(1, day1),
    2: makePage(2, day2),
    if (!includeUncachedGap) 3: makePage(3, day2.add(const Duration(hours: 6))),
    4: makePage(4, day3),
  };
}

Widget _wrapMinimap({
  required ThreadMinimapSnapshot snapshot,
  required bool isWide,
  required ValueNotifier<int> scrollPulse,
  required MinimapJumpCallback onJump,
  required MinimapDwellPrefetchCallback onDwellPrefetch,
  ReaderMinimapDesktopMode desktopMode = ReaderMinimapDesktopMode.always,
  bool dwellPrefetchEnabled = true,
  double viewportStart = 0.05,
  double viewportEnd = 0.22,
  int currentPage = 1,
  DejavuThemeTokens tokens = DejavuThemeTokens.xuanPaper,
  DateTime? now,
  Duration dwellDuration = const Duration(milliseconds: 500),
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: DejavuThemeFactory.materialTheme(tokens),
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        backgroundColor: tokens.bgCanvas,
        body: SizedBox.expand(
          child: ThreadMinimapOverlay(
            snapshot: snapshot,
            isWide: isWide,
            desktopMode: desktopMode,
            dwellPrefetchEnabled: dwellPrefetchEnabled,
            viewportStartProgress: viewportStart,
            viewportEndProgress: viewportEnd,
            currentPage: currentPage,
            scrollingPulse: scrollPulse,
            onJump: onJump,
            onDwellPrefetchPage: onDwellPrefetch,
            now: now,
            dwellDuration: dwellDuration,
          ),
        ),
      ),
    ),
  );
}

void main() {
  final fixedNow = DateTime(2026, 12, 2, 16, 0);

  group('ThreadMinimapSnapshot & coordinate engine', () {
    test(
      'builds AI citations, author filter flags, macro date markers, and B3 lens ticks',
      () {
        final cachedPages = _buildMultiDayCachedPages(now: fixedNow);
        final summary = StoredSummary(
          siteId: '4d4y',
          threadId: '100',
          coveredUntilSortKey: 800,
          coveredPostCount: 60,
          summaryMd: '总结要点 [1] 与 [5]',
          postIdsBySequence: const <int, String>{1: 'p1', 5: 'p5'},
          citations: const <AiCitationSource>[
            AiCitationSource(
              kind: AiCitationKind.floor,
              key: '21',
              label: '#21',
              title: '21楼',
              postId: 'p21',
            ),
          ],
          mode: SummaryMode.standard,
          model: 'test-model',
          promptVersion: 1,
          createdAt: fixedNow.toUtc(),
        );

        final snapshot = ThreadMinimapSnapshot.build(
          totalPages: 4,
          cachedPages: cachedPages,
          opAuthorId: 'op_uid',
          filterAuthorId: 'op_uid',
          summary: summary,
          now: fixedNow,
        );

        expect(snapshot.totalPages, 4);
        expect(snapshot.isSinglePage, isFalse);
        expect(snapshot.slots[2].isCached, isFalse);
        expect(snapshot.slots[2].estimatedFloorRange, (start: 41, end: 60));

        // AI citations extracted from both markdown [n] and structured citations.
        final p1 = snapshot.allCachedEntries.firstWhere(
          (e) => e.post.id == 'p1',
        );
        final p5 = snapshot.allCachedEntries.firstWhere(
          (e) => e.post.id == 'p5',
        );
        final p21 = snapshot.allCachedEntries.firstWhere(
          (e) => e.post.id == 'p21',
        );
        final p2 = snapshot.allCachedEntries.firstWhere(
          (e) => e.post.id == 'p2',
        );
        expect(p1.isAiCited, isTrue);
        expect(p5.isAiCited, isTrue);
        expect(p21.isAiCited, isTrue);
        expect(p2.isAiCited, isFalse);

        // Author filter preserves OP rows and dims non-OP rows.
        expect(p1.matchesFilter, isTrue);
        expect(p2.matchesFilter, isFalse);

        // Macro date markers span cached days without inventing dates for uncached P3.
        expect(snapshot.dateMarkers.any((m) => m.page == 3), isFalse);
        expect(snapshot.dateMarkers.map((m) => m.label), contains('昨天'));
        expect(snapshot.dateMarkers.map((m) => m.label), contains('今天'));

        // Lens slice builds ~15 floors with day + 3-hour ticks.
        final target = snapshot.resolveProgress(0.32);
        final slice = snapshot.buildLensSlice(
          target,
          maxRows: 15,
          now: fixedNow,
        );
        expect(slice, isNotNull);
        expect(slice!.entries.length, 15);
        expect(slice.ticks.any((t) => t.isDayBoundary), isTrue);
        expect(
          slice.ticks.any((t) => !t.isDayBoundary && t.label.endsWith(':00')),
          isTrue,
        );
      },
    );

    test(
      'MinimapReleaseStabilizer ignores last-frame touch lift jerk within 60ms',
      () {
        final stabilizer = MinimapReleaseStabilizer();
        final t0 = DateTime(2026, 12, 2, 16, 0, 0, 0);
        stabilizer.record(200, t0);
        stabilizer.record(202, t0.add(const Duration(milliseconds: 20)));
        stabilizer.record(245, t0.add(const Duration(milliseconds: 50)));
        expect(
          stabilizer.stabilizedY(245, t0.add(const Duration(milliseconds: 55))),
          200,
        );
      },
    );

    test(
      'allocates weighted vertical spans to hero OP, long/image posts, short replies, and short last pages continuously across [0, 1]',
      () {
        // Page 1 & 2 have 50 posts each; last page (Page 3) only has 5 posts
        // (105 total posts). Every post's span is proportional to heightWeight:
        // - floor 1 (OP): 2.35
        // - normal posts: 0.58 + textWeight * 1.05 + (imageCount > 0 ? 0.85 : 0)
        final p1 = List<Post>.generate(
          50,
          (i) => _buildPost(
            floor: i + 1,
            authorId: i == 0 ? 'op_uid' : 'u_${i + 1}',
            authorName: '用户${i + 1}',
            postedAt: fixedNow.subtract(Duration(hours: 20 - i ~/ 5)),
          ),
        );
        final p2 = List<Post>.generate(
          50,
          (i) => _buildPost(
            floor: 51 + i,
            authorId: 'u_${51 + i}',
            authorName: '用户${51 + i}',
            postedAt: fixedNow.subtract(Duration(hours: 10 - i ~/ 6)),
          ),
        );
        final p3 = List<Post>.generate(
          5,
          (i) => _buildPost(
            floor: 101 + i,
            authorId: 'u_${101 + i}',
            authorName: '用户${101 + i}',
            postedAt: fixedNow.subtract(Duration(minutes: 50 - i * 10)),
          ),
        );

        final snapshot = ThreadMinimapSnapshot.build(
          totalPages: 3,
          cachedPages: <int, List<Post>>{1: p1, 2: p2, 3: p3},
          opAuthorId: 'op_uid',
          now: fixedNow,
        );

        final e1 = snapshot.allCachedEntries.first;
        final e2 = snapshot.allCachedEntries[1];
        final e105 = snapshot.allCachedEntries.last;
        expect(e1.heightWeight, closeTo(2.35, 1e-6));
        expect(e1.heightWeight, greaterThan(e2.heightWeight * 2.0));

        // Total visual weight equals exact sum of all floors' heightWeight.
        final expectedTotalWeight = snapshot.allCachedEntries.fold<double>(
          0.0,
          (sum, e) => sum + e.heightWeight,
        );
        expect(snapshot.totalVisualWeight, closeTo(expectedTotalWeight, 1e-6));

        // Continuous coverage across [0, 1] without gaps or overlaps.
        expect(snapshot.allCachedEntries.first.startProgress, 0.0);
        for (var i = 1; i < snapshot.allCachedEntries.length; i++) {
          expect(
            snapshot.allCachedEntries[i].startProgress,
            closeTo(snapshot.allCachedEntries[i - 1].endProgress, 1e-9),
          );
        }
        expect(e105.endProgress, closeTo(1.0, 1e-9));

        // Page 1 gets slightly more weight than Page 2 due to OP hero floor 1,
        // while Page 3 (5 posts) stays tightly proportional (~4.7%) rather than 1/3.
        final s1 = snapshot.slots[0];
        final s2 = snapshot.slots[1];
        final s3 = snapshot.slots[2];
        expect(
          s1.endProgress - s1.startProgress,
          greaterThan(s2.endProgress - s2.startProgress),
        );
        expect(s3.endProgress - s3.startProgress, lessThan(0.06));
        expect(s3.endProgress - s3.startProgress, greaterThan(0.04));

        // Equal-weight floors across P1/P2/P3 have identical progress height.
        final bandP2 = snapshot.postProgressRange('p2')!;
        final bandP105 = snapshot.postProgressRange('p105')!;
        expect(
          bandP105.end - bandP105.start,
          closeTo(bandP2.end - bandP2.start, 1e-6),
        );
        expect(bandP105.end, closeTo(1.0, 1e-6));

        // Binary search resolveProgress lands on exact weighted floor.
        for (final entry in <MinimapPostEntry>[
          e1,
          e2,
          snapshot.allCachedEntries[60],
          e105,
        ]) {
          final hit = snapshot.resolveProgress(entry.globalProgress);
          expect(hit.post?.post.id, entry.post.id);
        }

        // Uncached short last page with knownReplyCount allocates `remaining * 1.0`.
        final uncachedTail = ThreadMinimapSnapshot.build(
          totalPages: 3,
          cachedPages: <int, List<Post>>{1: p1},
          opAuthorId: 'op_uid',
          knownReplyCount: 104, // 105 total floors -> P3 has 5 uncached floors
          now: fixedNow,
        );
        final p1Weight = p1.fold<double>(0.0, (sum, post) {
          final e = snapshot.allCachedEntries[post.floor! - 1];
          return sum + e.heightWeight;
        });
        expect(
          uncachedTail.totalVisualWeight,
          closeTo(p1Weight + 50.0 + 5.0, 1e-6),
        );
        expect(
          uncachedTail.slots[2].endProgress -
              uncachedTail.slots[2].startProgress,
          closeTo(5.0 / (p1Weight + 55.0), 1e-6),
        );
      },
    );

    test(
      'heightWeight differentiates hero OP, long multi-image posts, and short replies, and lens slice keeps soft-weighted rowStarts/rowEnds',
      () {
        final posts = <Post>[
          _buildPost(
            floor: 1,
            authorId: 'op_uid',
            authorName: '楼主',
            postedAt: fixedNow.subtract(const Duration(hours: 10)),
            text: '首楼标题与正文',
          ),
          _buildPost(
            floor: 2,
            authorId: 'u2',
            authorName: '短评',
            postedAt: fixedNow.subtract(const Duration(hours: 9)),
            text: '顶',
          ),
          _buildPost(
            floor: 3,
            authorId: 'u3',
            authorName: '长图评',
            postedAt: fixedNow.subtract(const Duration(hours: 8)),
            text: '这是一段非常详实的深度评测正文内容，涵盖了多维度实测体验与长期使用结论。' * 10,
            imageCount: 3,
          ),
        ];
        final snapshot = ThreadMinimapSnapshot.build(
          totalPages: 1,
          cachedPages: <int, List<Post>>{1: posts},
          opAuthorId: 'op_uid',
          now: fixedNow,
        );

        final eOp = snapshot.allCachedEntries[0];
        final eShort = snapshot.allCachedEntries[1];
        final eLongImg = snapshot.allCachedEntries[2];

        expect(eOp.heightWeight, closeTo(2.35, 1e-6));
        expect(eLongImg.heightWeight, greaterThan(0.58 + 1.0 * 1.05 + 0.85));
        expect(eShort.heightWeight, closeTo(0.58 + 0.16 * 1.05, 1e-6));
        expect(eLongImg.heightWeight, greaterThan(eShort.heightWeight * 4.0));
        final slice = snapshot.buildLensSlice(
          snapshot.resolveProgress(eShort.globalProgress),
          maxRows: 6,
          now: fixedNow,
        )!;
        expect(slice.entries.length, 3);
        expect(slice.rowStarts.length, 3);
        expect(slice.rowEnds.length, 3);
        expect(slice.rowStarts.first, 0.0);
        expect(slice.rowEnds.last, 1.0);
        // Soft weighting keeps short reply generous (> 18% of 3-row slice)
        // while still giving hero OP & long image post larger shares.
        final opSpan = slice.rowEnds[0] - slice.rowStarts[0];
        final shortSpan = slice.rowEnds[1] - slice.rowStarts[1];
        final longImgSpan = slice.rowEnds[2] - slice.rowStarts[2];
        expect(shortSpan, greaterThan(0.18));
        expect(opSpan, greaterThan(shortSpan));
        expect(longImgSpan, greaterThan(shortSpan));
      },
    );
  });

  group('ThreadMinimapOverlay widget interactions', () {
    testWidgets(
      'mobile handle uses unified 22x32 capsule width with P1/P2 for multi-page and 3-line dial for single-page, and scrubbing starts from current position without jumping to top',
      (tester) async {
        final pulse = ValueNotifier<int>(0);
        addTearDown(pulse.dispose);

        // Multi-page thread -> unified 22x32 capsule showing "P2"
        final multiSnapshot = ThreadMinimapSnapshot.build(
          totalPages: 4,
          cachedPages: _buildMultiDayCachedPages(now: fixedNow),
          opAuthorId: 'op_uid',
          now: fixedNow,
        );
        await tester.binding.setSurfaceSize(const Size(390, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        int? jumpedPage;
        double? jumpedProgress;
        await tester.pumpWidget(
          _wrapMinimap(
            snapshot: multiSnapshot,
            isWide: false,
            viewportStart: 0.82,
            viewportEnd: 0.92,
            currentPage: 4,
            scrollPulse: pulse,
            onJump:
                ({
                  required page,
                  postId,
                  floor,
                  required progress,
                  withinPostFraction,
                }) {
                  jumpedPage = page;
                  jumpedProgress = progress;
                },
            onDwellPrefetch: (page, token) async {},
            now: fixedNow,
          ),
        );
        pulse.value++;
        await tester.pump(const Duration(milliseconds: 200));

        final multiPill = find.byKey(const Key('minimap_multipage_pill'));
        expect(multiPill, findsOneWidget);
        expect(find.text('P4'), findsOneWidget);
        expect(find.byKey(const Key('minimap_single_page_dial')), findsNothing);
        final multiSize = tester.getSize(multiPill);
        expect(multiSize, const Size(22, 32));

        // Grabbing the handle at viewportStart=0.82 and dragging slightly down
        // must start on P4 (~0.82+) rather than resetting to top (P1).
        final handleCenter = tester.getCenter(
          find.byKey(const Key('reader_minimap_mobile_handle')),
        );
        final drag = await tester.startGesture(handleCenter);
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('第 4 / 4 页'), findsOneWidget);
        await drag.moveTo(Offset(handleCenter.dx, handleCenter.dy + 20));
        await tester.pump(const Duration(milliseconds: 80));
        await drag.up();
        await tester.pump();
        expect(jumpedPage, 4);
        expect(jumpedProgress, greaterThan(0.80));

        // Single-page thread -> degrades to 3-line dial capsule with exact same 22x32 size
        final singleSnapshot = ThreadMinimapSnapshot.build(
          totalPages: 1,
          cachedPages: <int, List<Post>>{
            1: _buildMultiDayCachedPages(now: fixedNow)[1]!,
          },
          opAuthorId: 'op_uid',
          now: fixedNow,
        );
        await tester.pumpWidget(
          _wrapMinimap(
            snapshot: singleSnapshot,
            isWide: false,
            currentPage: 1,
            scrollPulse: pulse,
            onJump:
                ({
                  required page,
                  postId,
                  floor,
                  required progress,
                  withinPostFraction,
                }) {},
            onDwellPrefetch: (page, token) async {},
            now: fixedNow,
          ),
        );
        pulse.value++;
        await tester.pump(const Duration(milliseconds: 200));

        final singleDial = find.byKey(const Key('minimap_single_page_dial'));
        expect(singleDial, findsOneWidget);
        expect(find.byKey(const Key('minimap_multipage_pill')), findsNothing);
        expect(find.text('P1'), findsNothing);
        expect(tester.getSize(singleDial), multiSize);
        // Short thread scrolled to the bottom (viewportStart=0.35, viewportEnd=1.0):
        // handle travels all the way to the bottom of the track (overlayHeight - bottomMargin = 724).
        await tester.pumpWidget(
          _wrapMinimap(
            snapshot: singleSnapshot,
            isWide: false,
            viewportStart: 0.35,
            viewportEnd: 1.0,
            currentPage: 1,
            scrollPulse: pulse,
            onJump:
                ({
                  required page,
                  postId,
                  floor,
                  required progress,
                  withinPostFraction,
                }) {},
            onDwellPrefetch: (page, token) async {},
            now: fixedNow,
          ),
        );
        pulse.value++;
        await tester.pump(const Duration(milliseconds: 200));
        final bottomHandleRect = tester.getRect(
          find.byKey(const Key('reader_minimap_mobile_handle')),
        );
        expect(bottomHandleRect.bottom, closeTo(800 - 76, 1.0));
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        await tester.pumpWidget(
          _wrapMinimap(
            snapshot: singleSnapshot,
            isWide: true,
            desktopMode: ReaderMinimapDesktopMode.hover,
            viewportStart: 0.35,
            viewportEnd: 1.0,
            currentPage: 1,
            scrollPulse: pulse,
            onJump:
                ({
                  required page,
                  postId,
                  floor,
                  required progress,
                  withinPostFraction,
                }) {},
            onDwellPrefetch: (page, token) async {},
            now: fixedNow,
          ),
        );
        await tester.pump();
        final desktopCollapsedHandle = find.byKey(
          const Key('minimap_desktop_collapsed_handle'),
        );
        final desktopCollapsedDial = tester.getRect(
          find.descendant(
            of: desktopCollapsedHandle,
            matching: find.byWidgetPredicate(
              (w) => w is Container && w.constraints?.maxWidth == 22.0,
            ),
          ),
        );
        // Track bottom is 800 - 14 = 786; handle bottom sits within 6px of track bottom.
        expect(desktopCollapsedDial.bottom, greaterThan(770));

        // Settle fade timer cleanly.
        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets(
      'desktop fast/slow switch preserves fixed 62px width, shrinks frosted date rail, shifts slow card left, and hides occluded macro dates',
      (tester) async {
        final pulse = ValueNotifier<int>(0);
        addTearDown(pulse.dispose);
        final cached = _buildMultiDayCachedPages(now: fixedNow);
        final snapshot = ThreadMinimapSnapshot.build(
          totalPages: 4,
          cachedPages: cached,
          opAuthorId: 'op_uid',
          now: fixedNow,
        );

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        int? jumpedPage;
        await tester.pumpWidget(
          _wrapMinimap(
            snapshot: snapshot,
            isWide: true,
            scrollPulse: pulse,
            onJump:
                ({
                  required page,
                  postId,
                  floor,
                  required progress,
                  withinPostFraction,
                }) {
                  jumpedPage = page;
                },
            onDwellPrefetch: (page, token) async {},
            now: fixedNow,
          ),
        );
        await tester.pump();

        // Always mode shows 62px fixed-width track at rest, without BackdropFilter.
        final trackFinder = find.byKey(const Key('reader_minimap_track'));
        expect(trackFinder, findsOneWidget);
        expect(tester.getSize(trackFinder).width, 62.0);
        expect(
          find.byKey(const Key('minimap_frosted_date_rail')),
          findsNothing,
        );

        // Start drag in page 2 region (around y = 260).
        final trackRect = tester.getRect(trackFinder);
        final dragStart = Offset(trackRect.center.dx, trackRect.top + 220);
        final gesture = await tester.startGesture(
          dragStart,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(milliseconds: 180));

        // Fast mode: track still 62px, frosted date rail is full body height,
        // fast multi-floor card hugs minimap (~8px gap), occluded dates have opacity 0.
        expect(tester.getSize(trackFinder).width, 62.0);
        final railFinder = find.byKey(const Key('minimap_frosted_date_rail'));
        expect(railFinder, findsOneWidget);
        final fastRailHeight = tester.getSize(railFinder).height;
        final fastCardFinder = find.byKey(const Key('minimap_fast_card'));
        expect(fastCardFinder, findsOneWidget);
        final fastCardRight = tester.getRect(fastCardFinder).right;
        expect(trackRect.left - fastCardRight, closeTo(8.0, 2.0));

        // At least one macro date label is occluded by the fast card (opacity == 0)
        // while distant ones remain visible (opacity == 1).
        final macroOpacities = tester
            .widgetList<AnimatedOpacity>(
              find.descendant(
                of: railFinder,
                matching: find.byType(AnimatedOpacity),
              ),
            )
            .map((w) => w.opacity)
            .toList();
        expect(macroOpacities, contains(0.0));
        expect(macroOpacities, contains(1.0));

        // Pull left past 42px threshold -> switches to slow magnifier mode.
        await gesture.moveTo(Offset(trackRect.left - 56, dragStart.dy));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));

        // Track width MUST remain strictly 62px (zero width jump).
        expect(tester.getSize(trackFinder).width, 62.0);
        expect(find.text('放大镜'), findsOneWidget);

        // Slow single-floor card shifts left (~53px from track left) and
        // frosted date rail shrinks vertically to match the B3 lens (~222px).
        final slowCardFinder = find.byKey(const Key('minimap_slow_card'));
        expect(slowCardFinder, findsOneWidget);
        final slowCardRight = tester.getRect(slowCardFinder).right;
        expect(slowCardRight, lessThan(fastCardRight - 36));

        final slowRailHeight = tester.getSize(railFinder).height;
        expect(slowRailHeight, lessThan(fastRailHeight - 100));
        expect(slowRailHeight, inInclusiveRange(168.0, 236.0));

        // Shrunken frosted rail displays lens-local day / 3-hour ticks.
        expect(
          find.descendant(of: railFinder, matching: find.textContaining(':00')),
          findsWidgets,
        );

        // Release commits jump.
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 100));
        expect(jumpedPage, isNotNull);
        expect(
          find.byKey(const Key('minimap_frosted_date_rail')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Shift activates slow magnifier on desktop and Esc cancels scrub without jumping',
      (tester) async {
        final pulse = ValueNotifier<int>(0);
        addTearDown(pulse.dispose);
        final snapshot = ThreadMinimapSnapshot.build(
          totalPages: 4,
          cachedPages: _buildMultiDayCachedPages(now: fixedNow),
          opAuthorId: 'op_uid',
          now: fixedNow,
        );
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var jumped = false;
        await tester.pumpWidget(
          _wrapMinimap(
            snapshot: snapshot,
            isWide: true,
            scrollPulse: pulse,
            onJump:
                ({
                  required page,
                  postId,
                  floor,
                  required progress,
                  withinPostFraction,
                }) {
                  jumped = true;
                },
            onDwellPrefetch: (page, token) async {},
            now: fixedNow,
          ),
        );
        await tester.pump();

        final trackRect = tester.getRect(
          find.byKey(const Key('reader_minimap_track')),
        );
        final gesture = await tester.startGesture(
          Offset(trackRect.center.dx, trackRect.top + 180),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const Key('minimap_fast_card')), findsOneWidget);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump(const Duration(milliseconds: 180));
        expect(find.byKey(const Key('minimap_slow_card')), findsOneWidget);
        expect(find.text('放大镜'), findsOneWidget);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump(const Duration(milliseconds: 100));

        await gesture.up();
        await tester.pump();
        expect(jumped, isFalse);
      },
    );

    testWidgets(
      'uncached page triggers zero requests in fast mode, prefetches after 500ms dwell in slow mode, and cancels when dragged away',
      (tester) async {
        final pulse = ValueNotifier<int>(0);
        addTearDown(pulse.dispose);
        final snapshot = ThreadMinimapSnapshot.build(
          totalPages: 4,
          cachedPages: _buildMultiDayCachedPages(
            now: fixedNow,
            includeUncachedGap: true,
          ),
          opAuthorId: 'op_uid',
          now: fixedNow,
        );
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final requestedPages = <int>[];
        final tokens = <LlmCancelToken>[];
        final completer = Completer<void>();

        await tester.pumpWidget(
          _wrapMinimap(
            snapshot: snapshot,
            isWide: true,
            scrollPulse: pulse,
            onJump:
                ({
                  required page,
                  postId,
                  floor,
                  required progress,
                  withinPostFraction,
                }) {},
            onDwellPrefetch: (page, token) {
              requestedPages.add(page);
              tokens.add(token);
              return completer.future;
            },
            now: fixedNow,
          ),
        );
        await tester.pump();

        final trackRect = tester.getRect(
          find.byKey(const Key('reader_minimap_track')),
        );
        // Page 3 sits around 62% down the track body.
        final page3Y = trackRect.top + 19 + (trackRect.height - 19) * 0.62;
        final gesture = await tester.startGesture(
          Offset(trackRect.center.dx, page3Y),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(milliseconds: 700));

        // Fast mode NEVER sends network requests even if held over an uncached page.
        expect(find.text('第 3 页尚未缓存'), findsOneWidget);
        expect(requestedPages, isEmpty);

        // Pull left into slow mode over uncached page 3.
        await gesture.moveTo(Offset(trackRect.left - 56, page3Y));
        await tester.pump(const Duration(milliseconds: 300));
        expect(requestedPages, isEmpty);

        // Cross 500ms dwell threshold -> triggers single cancellable prefetch for page 3.
        await tester.pump(const Duration(milliseconds: 250));
        expect(requestedPages, <int>[3]);
        expect(tokens.single.isCancelled, isFalse);

        // Pull right back to fast mode -> immediately cancels in-flight prefetch.
        await gesture.moveTo(Offset(trackRect.center.dx, page3Y));
        await tester.pump();
        expect(tokens.single.isCancelled, isTrue);

        await gesture.up();
        await tester.pump();
      },
    );

    testWidgets(
      'renders cleanly across xuanPaper, songYan, and xuanQi at 320dp with 1.5x text scale (zero overflow)',
      (tester) async {
        final pulse = ValueNotifier<int>(0);
        addTearDown(pulse.dispose);
        final snapshot = ThreadMinimapSnapshot.build(
          totalPages: 4,
          cachedPages: _buildMultiDayCachedPages(now: fixedNow),
          opAuthorId: 'op_uid',
          now: fixedNow,
        );
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final tokens in DejavuThemeTokens.builtInThemes) {
          await tester.pumpWidget(
            _wrapMinimap(
              snapshot: snapshot,
              isWide: false,
              currentPage: 2,
              scrollPulse: pulse,
              tokens: tokens,
              textScale: 1.5,
              onJump:
                  ({
                    required page,
                    postId,
                    floor,
                    required progress,
                    withinPostFraction,
                  }) {},
              onDwellPrefetch: (page, token) async {},
              now: fixedNow,
            ),
          );
          pulse.value++;
          await tester.pump(const Duration(milliseconds: 180));

          final handleCenter = tester.getCenter(
            find.byKey(const Key('reader_minimap_mobile_handle')),
          );
          final gesture = await tester.startGesture(handleCenter);
          await tester.pump(const Duration(milliseconds: 180));
          expect(tester.takeException(), isNull);

          // Pull left to trigger slow single-floor card at 320dp + 1.5x scale.
          await gesture.moveTo(Offset(handleCenter.dx - 70, handleCenter.dy));
          await tester.pump(const Duration(milliseconds: 200));
          expect(find.byKey(const Key('minimap_slow_card')), findsOneWidget);
          expect(tester.takeException(), isNull);

          await gesture.up();
          await tester.pump(const Duration(seconds: 2));
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'desktop hover mode collapses to edge handle at rest and expands on hover',
      (tester) async {
        final pulse = ValueNotifier<int>(0);
        addTearDown(pulse.dispose);
        final snapshot = ThreadMinimapSnapshot.build(
          totalPages: 4,
          cachedPages: _buildMultiDayCachedPages(now: fixedNow),
          opAuthorId: 'op_uid',
          now: fixedNow,
        );
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapMinimap(
            snapshot: snapshot,
            isWide: true,
            desktopMode: ReaderMinimapDesktopMode.hover,
            currentPage: 2,
            scrollPulse: pulse,
            onJump:
                ({
                  required page,
                  postId,
                  floor,
                  required progress,
                  withinPostFraction,
                }) {},
            onDwellPrefetch: (page, token) async {},
            now: fixedNow,
          ),
        );
        await tester.pump();

        expect(
          find.byKey(const Key('minimap_desktop_collapsed_handle')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('reader_minimap_track')), findsNothing);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(1260, 260));
        await tester.pump(const Duration(milliseconds: 180));

        expect(find.byKey(const Key('reader_minimap_track')), findsOneWidget);
        expect(find.byKey(const Key('minimap_fast_card')), findsOneWidget);

        // Move away and wait for 220ms auto-collapse.
        await mouse.moveTo(const Offset(400, 260));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('reader_minimap_track')), findsNothing);
        expect(
          find.byKey(const Key('minimap_desktop_collapsed_handle')),
          findsOneWidget,
        );
        await mouse.removePointer();
      },
    );

    testWidgets(
      'mobile quick tap pins minimap open until outside tap, long press collapses on release, and slow-to-fast return preserves position without snapping',
      (tester) async {
        final pulse = ValueNotifier<int>(0);
        addTearDown(pulse.dispose);
        final snapshot = ThreadMinimapSnapshot.build(
          totalPages: 4,
          cachedPages: _buildMultiDayCachedPages(
            now: fixedNow,
            includeUncachedGap: false,
          ),
          opAuthorId: 'op_uid',
          now: fixedNow,
        );
        await tester.binding.setSurfaceSize(const Size(390, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var jumps = 0;
        double? lastProgress;
        await tester.pumpWidget(
          _wrapMinimap(
            snapshot: snapshot,
            isWide: false,
            viewportStart: 0.50,
            viewportEnd: 0.62,
            currentPage: 3,
            scrollPulse: pulse,
            onJump:
                ({
                  required page,
                  postId,
                  floor,
                  required progress,
                  withinPostFraction,
                }) {
                  jumps++;
                  lastProgress = progress;
                },
            onDwellPrefetch: (page, token) async {},
            now: fixedNow,
          ),
        );
        pulse.value++;
        await tester.pump(const Duration(milliseconds: 180));

        // 1. Quick tap on the mobile handle pins the 50px minimap open without
        //    jumping, hides transient preview chrome, and stays open even after
        //    the handle auto-hide delay elapses.
        final handleCenter = tester.getCenter(
          find.byKey(const Key('reader_minimap_mobile_handle')),
        );
        await tester.tapAt(handleCenter);
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const Key('reader_minimap_track')), findsOneWidget);
        expect(
          tester.getSize(find.byKey(const Key('reader_minimap_track'))).width,
          50.0,
        );
        expect(find.byKey(const Key('minimap_fast_card')), findsNothing);
        expect(
          find.byKey(const Key('minimap_frosted_date_rail')),
          findsNothing,
        );
        expect(jumps, 0);

        // Stays pinned after auto-hide timer duration.
        await tester.pump(const Duration(seconds: 2));
        expect(find.byKey(const Key('reader_minimap_track')), findsOneWidget);

        // Tapping directly on the pinned track jumps to that position and keeps
        // the minimap pinned open for follow-up navigation.
        final pinnedTrackRect = tester.getRect(
          find.byKey(const Key('reader_minimap_track')),
        );
        await tester.tapAt(
          Offset(pinnedTrackRect.center.dx, pinnedTrackRect.top + 80),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(jumps, 1);
        expect(lastProgress, lessThan(0.25));
        expect(find.byKey(const Key('reader_minimap_track')), findsOneWidget);

        // Tapping outside the minimap dismisses the pinned track cleanly.
        await tester.tapAt(const Offset(120, 400));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const Key('reader_minimap_track')), findsNothing);

        // 2. Long press (without moving) expands while held and auto-hides on
        //    release without jumping.
        final longPress = await tester.startGesture(handleCenter);
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('reader_minimap_track')), findsOneWidget);
        expect(find.byKey(const Key('minimap_fast_card')), findsOneWidget);
        await longPress.up();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const Key('reader_minimap_track')), findsNothing);
        expect(jumps, 1);

        // 3. Grab, pull left into slow mode, scrub down 60px, then pull right back
        //    to fast mode without vertical motion: position must NOT snap away!
        final drag = await tester.startGesture(handleCenter);
        await tester.pump(const Duration(milliseconds: 100));
        await drag.moveTo(Offset(handleCenter.dx - 75, handleCenter.dy));
        await tester.pump(const Duration(milliseconds: 180));
        expect(find.byKey(const Key('minimap_slow_card')), findsOneWidget);

        await drag.moveTo(Offset(handleCenter.dx - 75, handleCenter.dy + 60));
        await tester.pump(const Duration(milliseconds: 80));

        // Pull right back to fast mode at the same Y.
        await drag.moveTo(Offset(handleCenter.dx, handleCenter.dy + 60));
        await tester.pump(const Duration(milliseconds: 180));
        expect(find.byKey(const Key('minimap_fast_card')), findsOneWidget);

        await drag.up();
        await tester.pump();
        expect(jumps, 2);
        // Should stay close to the slow-mode stepped position (~0.50..0.68),
        // not jump downward by an extra un-damped 60px fast delta.
        expect(lastProgress, inInclusiveRange(0.50, 0.72));

        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets(
      'mobile pinned minimap supports dragging, slow magnifier, and bookmark footer actions before outside-tap dismiss',
      (tester) async {
        final pulse = ValueNotifier<int>(0);
        addTearDown(pulse.dispose);
        final cached = _buildMultiDayCachedPages(
          now: fixedNow,
          includeUncachedGap: false,
        );
        final p5 = cached[1]![4];
        final note = LocalPostNote(
          siteId: '4d4y',
          threadId: 't_pin',
          postId: p5.id,
          floor: p5.floor,
          page: 1,
          boardId: '2',
          boardName: 'Discovery',
          threadTitle: '移动端长显微图测试',
          authorId: p5.authorId,
          authorName: p5.authorName,
          isOp: false,
          postedAt: p5.postedAt,
          savedAt: fixedNow.toUtc(),
          updatedAt: fixedNow.toUtc(),
          content: p5.content,
          plainText: '第 5 楼收藏内容',
          contentHash: p5.contentHash,
          noteText: '关键记录',
        );
        final snapshot = ThreadMinimapSnapshot.build(
          totalPages: 4,
          cachedPages: cached,
          opAuthorId: 'op_uid',
          savedNotes: <LocalPostNote>[note],
          now: fixedNow,
        );
        await tester.binding.setSurfaceSize(const Size(390, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        String? lastPostId;
        double? lastProgress;
        await tester.pumpWidget(
          _wrapMinimap(
            snapshot: snapshot,
            isWide: false,
            viewportStart: 0.10,
            viewportEnd: 0.22,
            currentPage: 1,
            scrollPulse: pulse,
            onJump:
                ({
                  required page,
                  postId,
                  floor,
                  required progress,
                  withinPostFraction,
                }) {
                  lastPostId = postId;
                  lastProgress = progress;
                },
            onDwellPrefetch: (page, token) async {},
            now: fixedNow,
          ),
        );
        pulse.value++;
        await tester.pump(const Duration(milliseconds: 180));

        // Quick tap handle -> pins minimap open with bookmark footer visible.
        final handleCenter = tester.getCenter(
          find.byKey(const Key('reader_minimap_mobile_handle')),
        );
        await tester.tapAt(handleCenter);
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const Key('reader_minimap_track')), findsOneWidget);
        expect(
          find.byKey(const Key('minimap_bookmark_footer')),
          findsOneWidget,
        );

        // Tapping the bookmark cycle button inside pinned minimap jumps to #5
        // without being swallowed by the scrub recognizer.
        await tester.tap(find.byKey(const Key('minimap_bookmark_cycle_btn')));
        await tester.pump(const Duration(milliseconds: 100));
        expect(lastPostId, 'p5');
        expect(find.byKey(const Key('reader_minimap_track')), findsOneWidget);

        // Opening and closing bookmark directory keeps pinned minimap intact.
        await tester.tap(find.byKey(const Key('minimap_bookmark_dir_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('minimap_bookmark_directory')),
          findsOneWidget,
        );
        await tester.tapAt(const Offset(100, 200));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('minimap_bookmark_directory')),
          findsNothing,
        );
        expect(find.byKey(const Key('reader_minimap_track')), findsOneWidget);

        // Dragging on the pinned track enters scrub + slow magnifier, commits
        // jump on release, and returns to pinned state.
        final trackRect = tester.getRect(
          find.byKey(const Key('reader_minimap_track')),
        );
        final startY = trackRect.top + trackRect.height * 0.65;
        final drag = await tester.startGesture(
          Offset(trackRect.center.dx, startY),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const Key('minimap_fast_card')), findsOneWidget);
        await drag.moveTo(Offset(trackRect.left - 50, startY + 20));
        await tester.pump(const Duration(milliseconds: 180));
        expect(find.byKey(const Key('minimap_slow_card')), findsOneWidget);
        await drag.up();
        await tester.pump(const Duration(milliseconds: 100));
        expect(lastProgress, greaterThan(0.55));
        expect(find.byKey(const Key('reader_minimap_track')), findsOneWidget);
        expect(find.byKey(const Key('minimap_slow_card')), findsNothing);

        // Tapping outside dismisses the pinned minimap.
        await tester.tapAt(const Offset(100, 300));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const Key('reader_minimap_track')), findsNothing);

        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets(
      'short threads (12 & 25 floors) converge into centered floating islands and guarantee strict >= 1.5x true magnification with tick alignment',
      (tester) async {
        final pulse = ValueNotifier<int>(0);
        addTearDown(pulse.dispose);
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final floorCount in <int>[12, 25]) {
          final posts = List<Post>.generate(
            floorCount,
            (i) => _buildPost(
              floor: i + 1,
              authorId: i == 0 ? 'op_uid' : 'u_${(i % 5) + 1}',
              authorName: i == 0 ? '楼主' : '坛友${(i % 5) + 1}',
              postedAt: DateTime(
                fixedNow.year,
                fixedNow.month,
                fixedNow.day - (i < floorCount ~/ 2 ? 1 : 0),
                9 + (i % 12),
                15,
              ),
              text: i == 0
                  ? '首楼报刊长文正文' * 12
                  : (i % 3 == 0 ? '短评' : '中等长度的回复内容记录' * 4),
              imageCount: i % 4 == 0 ? 2 : 0,
            ),
          );
          final snapshot = ThreadMinimapSnapshot.build(
            totalPages: 1,
            cachedPages: <int, List<Post>>{1: posts},
            opAuthorId: 'op_uid',
            now: fixedNow,
          );

          await tester.pumpWidget(
            _wrapMinimap(
              snapshot: snapshot,
              isWide: true,
              scrollPulse: pulse,
              onJump:
                  ({
                    required page,
                    postId,
                    floor,
                    required progress,
                    withinPostFraction,
                  }) {},
              onDwellPrefetch: (page, token) async {},
              now: fixedNow,
            ),
          );
          await tester.pumpAndSettle();

          const topMargin = 14.0;
          const bottomMargin = 14.0;
          const availHeight = 800.0 - topMargin - bottomMargin;
          final trackRect = tester.getRect(
            find.byKey(const Key('reader_minimap_track')),
          );

          // 1. Floating island height converges strictly below availHeight and
          //    is vertically centered in the right rail area.
          expect(trackRect.height, lessThan(availHeight - 100.0));
          expect(trackRect.height, greaterThanOrEqualTo(168.0));
          expect(trackRect.center.dy, closeTo(400.0, 2.0));

          final bodyHeight = trackRect.height - 19.0;
          final mainRowH = bodyHeight / floorCount;

          // 2. Pull left into slow magnifier and verify true magnification
          //    (lensRowH >= mainRowH * 1.5, never a shrinking glass!).
          final optical = MinimapOpticalLayout.compute(
            snapshot: snapshot,
            topMargin: topMargin,
            availHeight: availHeight,
            headerHeight: 19.0,
          );
          final bodyCenterY = trackRect.top + 19.0 + bodyHeight * 0.5;
          final drag = await tester.startGesture(
            Offset(trackRect.center.dx, bodyCenterY),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump(const Duration(milliseconds: 120));
          await drag.moveTo(Offset(trackRect.left - 56, bodyCenterY));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 220));

          final railFinder = find.byKey(const Key('minimap_frosted_date_rail'));
          expect(railFinder, findsOneWidget);
          final railRect = tester.getRect(railFinder);
          final target = snapshot.resolveProgress(0.5);
          final slice = snapshot.buildLensSlice(
            target,
            maxRows: optical.dynamicMaxRows,
            now: fixedNow,
          )!;
          final actualLensRowH =
              (railRect.height - 10.0) / slice.entries.length;
          expect(
            actualLensRowH,
            greaterThanOrEqualTo(mainRowH * 1.5),
            reason:
                'Short thread ($floorCount floors) magnifier must magnify '
                '(lensRowH=$actualLensRowH vs mainRowH=$mainRowH)',
          );

          // 3. Every tick inside _buildLensTicksLayer aligns vertically with
          //    the corresponding weighted slice.rowStarts/rowEnds row center.
          const padV = 5.0;
          final usableH = railRect.height - padV * 2;
          for (final tick in slice.ticks) {
            final tickFinder = find.byKey(
              ValueKey<String>(
                'minimap_lens_tick_${tick.rowIndex}_${tick.label}',
              ),
            );
            expect(tickFinder, findsOneWidget);
            final tickRect = tester.getRect(tickFinder);
            final expectedY =
                railRect.top +
                padV +
                slice.rowCenterFraction(tick.rowIndex) * usableH;
            expect(tickRect.center.dy, closeTo(expectedY, 6.0));
          }

          await drag.up();
          await tester.pumpAndSettle();
        }
      },
    );

    testWidgets(
      'mobile short thread (12 floors) expands into centered floating island and preserves true magnification without collapsing',
      (tester) async {
        final pulse = ValueNotifier<int>(0);
        addTearDown(pulse.dispose);
        await tester.binding.setSurfaceSize(const Size(390, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final posts = List<Post>.generate(
          12,
          (i) => _buildPost(
            floor: i + 1,
            authorId: i == 0 ? 'op_uid' : 'u_${(i % 4) + 1}',
            authorName: i == 0 ? '楼主' : '坛友${(i % 4) + 1}',
            postedAt: DateTime(
              fixedNow.year,
              fixedNow.month,
              fixedNow.day - (i < 6 ? 1 : 0),
              9 + i,
              15,
            ),
            text: i == 0 ? '首楼长文正文内容' * 10 : '回复内容记录' * ((i % 3) + 1),
            imageCount: i == 0 || i == 4 ? 2 : 0,
          ),
        );
        final snapshot = ThreadMinimapSnapshot.build(
          totalPages: 1,
          cachedPages: <int, List<Post>>{1: posts},
          opAuthorId: 'op_uid',
          now: fixedNow,
        );

        await tester.pumpWidget(
          _wrapMinimap(
            snapshot: snapshot,
            isWide: false,
            viewportStart: 0.25,
            viewportEnd: 0.65,
            currentPage: 1,
            scrollPulse: pulse,
            tokens: DejavuThemeTokens.songYan,
            onJump:
                ({
                  required page,
                  postId,
                  floor,
                  required progress,
                  withinPostFraction,
                }) {},
            onDwellPrefetch: (page, token) async {},
            now: fixedNow,
          ),
        );
        pulse.value++;
        await tester.pump(const Duration(milliseconds: 200));

        // Collapsed single-page mobile handle shows 3-line dial capsule.
        expect(
          find.byKey(const Key('minimap_single_page_dial')),
          findsOneWidget,
        );
        final handleCenter = tester.getCenter(
          find.byKey(const Key('reader_minimap_mobile_handle')),
        );
        final drag = await tester.startGesture(handleCenter);
        await tester.pump(const Duration(milliseconds: 140));

        // Expands to fixed 50px centered floating island (< availHeight).
        const availHeight = 800.0 - 12.0 - 76.0;
        final trackRect = tester.getRect(
          find.byKey(const Key('reader_minimap_track')),
        );
        expect(trackRect.width, 50.0);
        expect(trackRect.height, lessThan(availHeight - 100.0));
        expect(trackRect.center.dy, closeTo(12.0 + availHeight / 2, 2.0));

        // Pull left into slow magnifier -> lens rail shrinks to match lens height
        // and maintains strict true magnification over main minimap density.
        await drag.moveTo(Offset(handleCenter.dx - 70, handleCenter.dy + 12));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        expect(find.byKey(const Key('minimap_slow_card')), findsOneWidget);
        final railRect = tester.getRect(
          find.byKey(const Key('minimap_frosted_date_rail')),
        );
        expect(railRect.top, greaterThanOrEqualTo(trackRect.top + 19.0));
        expect(railRect.bottom, lessThanOrEqualTo(trackRect.bottom));

        final bodyH = trackRect.height - 19.0;
        final mainRowH = bodyH / 12.0;
        final optical = MinimapOpticalLayout.compute(
          snapshot: snapshot,
          topMargin: 12.0,
          availHeight: availHeight,
          headerHeight: 19.0,
        );
        final slice = snapshot.buildLensSlice(
          snapshot.resolveProgress(0.45),
          maxRows: optical.dynamicMaxRows,
          now: fixedNow,
        )!;
        final lensRowH = (railRect.height - 10.0) / slice.entries.length;
        expect(lensRowH, greaterThanOrEqualTo(mainRowH * 1.5));

        await drag.up();
        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets(
      'long thread (500 floors / 10 pages with uncached gap) fills full height, preserves S1 occlusion, slow lens shrinkage, and 500ms dwell prefetch',
      (tester) async {
        final pulse = ValueNotifier<int>(0);
        addTearDown(pulse.dispose);
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        List<Post> makePage(int page) {
          final baseFloor = (page - 1) * 50 + 1;
          final dayOffset = 10 - page;
          final baseTime = DateTime(
            fixedNow.year,
            fixedNow.month,
            fixedNow.day - dayOffset,
            9,
            0,
          );
          return List<Post>.generate(50, (i) {
            final floor = baseFloor + i;
            return _buildPost(
              floor: floor,
              authorId: floor == 1 || i % 10 == 0
                  ? 'op_uid'
                  : 'u_${floor % 12}',
              authorName: floor == 1 || i % 10 == 0 ? '楼主' : '坛友${floor % 12}',
              postedAt: baseTime.add(Duration(minutes: i * 15)),
              text: '第 $floor 楼长帖高密度讨论内容。' * ((i % 4) + 1),
              imageCount: i % 8 == 0 ? 1 : 0,
            );
          });
        }

        // Pages 1, 2, 10 cached; pages 3..9 uncached (500 floors total).
        final snapshot = ThreadMinimapSnapshot.build(
          totalPages: 10,
          cachedPages: <int, List<Post>>{
            1: makePage(1),
            2: makePage(2),
            10: makePage(10),
          },
          opAuthorId: 'op_uid',
          knownReplyCount: 499,
          now: fixedNow,
        );

        final prefetched = <int>[];
        await tester.pumpWidget(
          _wrapMinimap(
            snapshot: snapshot,
            isWide: true,
            scrollPulse: pulse,
            onJump:
                ({
                  required page,
                  postId,
                  floor,
                  required progress,
                  withinPostFraction,
                }) {},
            onDwellPrefetch: (page, token) async {
              prefetched.add(page);
            },
            now: fixedNow,
          ),
        );
        await tester.pumpAndSettle();

        const availHeight = 800.0 - 28.0;
        final trackRect = tester.getRect(
          find.byKey(const Key('reader_minimap_track')),
        );
        // Full 500-floor thread fills 100% of available height cleanly.
        expect(trackRect.height, closeTo(availHeight, 0.5));
        expect(trackRect.top, closeTo(14.0, 0.5));
        expect(trackRect.width, 62.0);

        // Fast drag in P1/P2 shows full-height frosted rail & slow pull shrinks it.
        final p1Y = trackRect.top + 19.0 + (trackRect.height - 19.0) * 0.08;
        final g1 = await tester.startGesture(
          Offset(trackRect.center.dx, p1Y),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(milliseconds: 180));
        final railFinder = find.byKey(const Key('minimap_frosted_date_rail'));
        final fastRailH = tester.getSize(railFinder).height;
        expect(fastRailH, closeTo(availHeight - 19.0, 1.0));

        await g1.moveTo(Offset(trackRect.left - 56, p1Y));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        final slowRailH = tester.getSize(railFinder).height;
        expect(slowRailH, lessThan(fastRailH - 300.0));
        expect(find.byKey(const Key('minimap_slow_card')), findsOneWidget);
        await g1.up();
        await tester.pumpAndSettle();

        // Dwell 500ms in slow mode over uncached page 5 (~48% down).
        final p5Y = trackRect.top + 19.0 + (trackRect.height - 19.0) * 0.48;
        final g2 = await tester.startGesture(
          Offset(trackRect.center.dx, p5Y),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(milliseconds: 120));
        await g2.moveTo(Offset(trackRect.left - 56, p5Y));
        await tester.pump(const Duration(milliseconds: 550));
        expect(prefetched, isNotEmpty);
        await g2.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'single-floor long essay moves collapsed handle on scroll, renders multi-paragraph segments, and previews live section text when scrubbing',
      (tester) async {
        final pulse = ValueNotifier<int>(0);
        addTearDown(pulse.dispose);
        await tester.binding.setSurfaceSize(const Size(390, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final longBlocks = <Block>[
          TextBlock(<Inline>[TextRun('开篇序言：这是第一段长文开篇内容。' * 16)]),
          TextBlock(<Inline>[TextRun('中段核心分析：这里讨论机械表游丝与发条动力学细节。' * 18)]),
          const ImageBlock(url: 'https://example.com/essay_mid.jpg'),
          TextBlock(<Inline>[TextRun('终章总结：最后的实测对比与购买建议在这里。' * 16)]),
        ];
        final essayPost = Post(
          id: 'p1',
          sortKey: 10,
          floor: 1,
          authorName: '长文作者',
          authorId: 'op_uid',
          postedAt: fixedNow.toUtc(),
          content: Content(longBlocks),
          rawHtml: '<p>essay</p>',
          contentHash: 'h_essay',
        );
        final snapshot = ThreadMinimapSnapshot.build(
          totalPages: 1,
          cachedPages: <int, List<Post>>{
            1: <Post>[essayPost],
          },
          opAuthorId: 'op_uid',
          now: fixedNow,
        );

        expect(snapshot.allCachedEntries.single.isLongPost, isTrue);
        expect(
          snapshot.allCachedEntries.single.segments.length,
          greaterThanOrEqualTo(4),
        );
        expect(snapshot.allCachedEntries.single.heightWeight, greaterThan(5.0));

        // 1. Collapsed handle moves with within-post scroll progress even when
        //    there is only 1 floor in the entire thread.
        await tester.pumpWidget(
          _wrapMinimap(
            snapshot: snapshot,
            isWide: false,
            viewportStart: 0.0,
            viewportEnd: 0.25,
            currentPage: 1,
            scrollPulse: pulse,
            onJump:
                ({
                  required page,
                  postId,
                  floor,
                  required progress,
                  withinPostFraction,
                }) {},
            onDwellPrefetch: (page, token) async {},
            now: fixedNow,
          ),
        );
        pulse.value++;
        await tester.pump(const Duration(milliseconds: 150));
        final topHandleRect = tester.getRect(
          find.byKey(const Key('reader_minimap_mobile_handle')),
        );

        double? jumpedWithinFraction;
        await tester.pumpWidget(
          _wrapMinimap(
            snapshot: snapshot,
            isWide: false,
            viewportStart: 0.60,
            viewportEnd: 0.85,
            currentPage: 1,
            scrollPulse: pulse,
            onJump:
                ({
                  required page,
                  postId,
                  floor,
                  required progress,
                  withinPostFraction,
                }) {
                  jumpedWithinFraction = withinPostFraction;
                },
            onDwellPrefetch: (page, token) async {},
            now: fixedNow,
          ),
        );
        pulse.value++;
        await tester.pump(const Duration(milliseconds: 150));
        final midHandleRect = tester.getRect(
          find.byKey(const Key('reader_minimap_mobile_handle')),
        );
        expect(midHandleRect.top, greaterThan(topHandleRect.top + 300.0));

        // 2. Grabbing the single-floor handle at 60%–85% starts scrubbing near
        //    the tail section instead of resetting to 0%, stretches the dock
        //    beyond minDockHeight (168px), previews the tail section text,
        //    and left-pull opens segment-mode magnification with % ticks.
        final drag = await tester.startGesture(midHandleRect.center);
        await tester.pump(const Duration(milliseconds: 120));
        final trackRect = tester.getRect(
          find.byKey(const Key('reader_minimap_track')),
        );
        expect(trackRect.height, greaterThan(200.0));
        expect(find.byKey(const Key('minimap_fast_card')), findsOneWidget);
        expect(find.textContaining('终章总结'), findsOneWidget);
        expect(find.textContaining('开篇序言'), findsNothing);

        // Pull left into slow mode -> segment-level magnifier with % ticks.
        await drag.moveTo(
          Offset(midHandleRect.center.dx - 70, midHandleRect.center.dy - 10),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        expect(find.byKey(const Key('minimap_slow_card')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('minimap_frosted_date_rail')),
            matching: find.textContaining('%'),
          ),
          findsWidgets,
        );

        await drag.up();
        await tester.pump(const Duration(milliseconds: 100));
        expect(jumpedWithinFraction, isNotNull);
        expect(jumpedWithinFraction, greaterThan(0.50));
        await tester.pump(const Duration(seconds: 2));
      },
    );

    test(
      '2–3 floor threads weight long replies above short OP and balance mixed long/short posts faithfully',
      () {
        final shortOp = _buildPost(
          floor: 1,
          authorId: 'op_uid',
          authorName: '楼主',
          postedAt: fixedNow.subtract(const Duration(hours: 3)),
          text: '求问大家推荐哪款镜头？',
        );
        final longReply = _buildPost(
          floor: 2,
          authorId: 'u2',
          authorName: '资深回复',
          postedAt: fixedNow.subtract(const Duration(hours: 2)),
          text: '第一部分：光学素质与焦外表现实测记录，包含全开与收一档对比。' * 50,
          imageCount: 4,
        );
        final shortReply = _buildPost(
          floor: 3,
          authorId: 'u3',
          authorName: '路人',
          postedAt: fixedNow.subtract(const Duration(hours: 1)),
          text: '同意二楼。',
        );

        final snap = ThreadMinimapSnapshot.build(
          totalPages: 1,
          cachedPages: <int, List<Post>>{
            1: <Post>[shortOp, longReply, shortReply],
          },
          opAuthorId: 'op_uid',
          now: fixedNow,
        );

        final e1 = snap.allCachedEntries[0];
        final e2 = snap.allCachedEntries[1];
        final e3 = snap.allCachedEntries[2];
        // Long #2 reply MUST outweigh short #1 OP and short #3 reply.
        expect(e2.heightWeight, greaterThan(e1.heightWeight * 2.0));
        expect(e2.heightWeight, greaterThan(e3.heightWeight * 6.0));
        expect(e2.endProgress - e2.startProgress, greaterThan(0.60));
        // Target inside #2 resolves withinPostFraction smoothly.
        final mid2 = snap.resolveProgress(
          e2.startProgress + (e2.endProgress - e2.startProgress) * 0.75,
        );
        expect(mid2.post?.post.id, 'p2');
        expect(mid2.withinPostFraction, closeTo(0.75, 0.02));
        expect(mid2.supportsWithinPostPositioning, isTrue);

        // Un-paragraphed single-block wall of text still chunks into multiple
        // segments and supports segment-mode magnification without blank gaps.
        final wallPost = _buildPost(
          floor: 1,
          authorId: 'op_uid',
          authorName: '整段长文',
          postedAt: fixedNow,
          text: '这是一整段完全没有换行的长文测试内容，用于验证自动分块铺排。' * 40,
        );
        final wallSnap = ThreadMinimapSnapshot.build(
          totalPages: 1,
          cachedPages: <int, List<Post>>{
            1: <Post>[wallPost],
          },
          opAuthorId: 'op_uid',
          now: fixedNow,
        );
        final wallEntry = wallSnap.allCachedEntries.single;
        expect(wallEntry.segments.length, greaterThanOrEqualTo(4));
        final segSlice = wallSnap.buildLensSlice(
          wallSnap.resolveProgress(0.5),
          maxRows: 6,
          bodyHeight: 240.0,
          now: fixedNow,
        )!;
        expect(segSlice.isSegmentMode, isTrue);
        expect(segSlice.rowCount, greaterThanOrEqualTo(4));
        expect(segSlice.ticks.any((t) => t.label.endsWith('%')), isTrue);

        // Quote-heavy reply with short body text still receives proportional
        // weight from quote content instead of collapsing to a tiny sliver.
        final quoteHeavy = Post(
          id: 'pq',
          sortKey: 20,
          floor: 2,
          authorName: '引用回复',
          authorId: 'uq',
          postedAt: fixedNow.toUtc(),
          content: Content(<Block>[
            QuoteBlock(<Block>[
              TextBlock(<Inline>[TextRun('被引用的超长原始论述内容，包含多段细节与分析。' * 35)]),
            ], authorName: '楼主'),
            TextBlock(<Inline>[const TextRun('同感。')]),
          ]),
          rawHtml: '<blockquote>...</blockquote><p>同感。</p>',
          contentHash: 'hq',
        );
        final quoteSnap = ThreadMinimapSnapshot.build(
          totalPages: 1,
          cachedPages: <int, List<Post>>{
            1: <Post>[shortOp, quoteHeavy],
          },
          opAuthorId: 'op_uid',
          now: fixedNow,
        );
        expect(quoteSnap.allCachedEntries[1].heightWeight, greaterThan(2.5));
        expect(quoteSnap.allCachedEntries[1].isLongPost, isTrue);
      },
    );

    test(
      'recognizes offline VOD & live shares, excludes cached imageNote, builds video segments & weights, and supports videoOnlyFilter / videoFocusFilter',
      () {
        final p1 = _buildPost(
          floor: 1,
          authorId: 'op_uid',
          authorName: '楼主',
          postedAt: fixedNow,
          text: '普通纯文字开场贴，没有任何视频链接。',
        );
        final p2 = _buildPost(
          floor: 2,
          authorId: 'u2',
          authorName: 'alice',
          postedAt: fixedNow.add(const Duration(minutes: 5)),
          text:
              '推荐这个暗房教程\n6.43 复制打开抖音，看看【晓春哥的作品】路由器横评 https://v.douyin.com/DEMO004/ 05/19',
        );
        final p3 = _buildPost(
          floor: 3,
          authorId: 'u3',
          authorName: 'bob',
          postedAt: fixedNow.add(const Duration(minutes: 10)),
          text: '今晚现场直播 https://live.bilibili.com/21452505',
        );
        final p4 = _buildPost(
          floor: 4,
          authorId: 'u4',
          authorName: 'carol',
          postedAt: fixedNow.add(const Duration(minutes: 15)),
          text: '胶片图集 https://xhslink.com/o/DEMO008 复制后打开【小红书】查看笔记~',
        );
        final resolvedCache = <String, ResolvedVideoMedia>{
          'https://v.douyin.com/DEMO004/': ResolvedVideoMedia(
            sourceUrl: 'https://v.douyin.com/DEMO004/',
            canonicalUrl: 'https://www.douyin.com/video/7718041669135863075',
            platform: ResolvedVideoPlatform.douyin,
            kind: ResolvedMediaKind.video,
            resolvedAt: fixedNow,
            title: '路由器横评实测',
            durationSeconds: 95,
          ),
          'https://xhslink.com/o/DEMO008': ResolvedVideoMedia(
            sourceUrl: 'https://xhslink.com/o/DEMO008',
            canonicalUrl:
                'https://www.xiaohongshu.com/discovery/item/6ac88169000000001b01c4d1',
            platform: ResolvedVideoPlatform.xiaohongshu,
            kind: ResolvedMediaKind.imageNote,
            resolvedAt: fixedNow,
            title: '纯图文笔记',
          ),
        };

        final snap = ThreadMinimapSnapshot.build(
          totalPages: 1,
          cachedPages: <int, List<Post>>{
            1: <Post>[p1, p2, p3, p4],
          },
          opAuthorId: 'op_uid',
          videoFocusFilter: true,
          peekResolvedVideo: (url) => resolvedCache[url],
          now: fixedNow,
        );

        expect(snap.videoPostCount, 2);
        expect(snap.totalVideoCount, 2);
        expect(snap.hasAuthorFilter, isTrue);
        expect(snap.videoFocusFilter, isTrue);

        final e1 = snap.allCachedEntries[0];
        final e2 = snap.allCachedEntries[1];
        final e3 = snap.allCachedEntries[2];
        final e4 = snap.allCachedEntries[3];

        expect(e1.videoCount, 0);
        expect(e1.matchesFilter, isFalse);

        expect(e2.videoCount, 1);
        expect(e2.hasLiveVideo, isFalse);
        expect(e2.matchesFilter, isTrue);
        expect(e2.videoBadges.single.platformLabel, '抖音');
        expect(e2.videoBadges.single.durationSeconds, 95);
        expect(e2.excerpt, contains('推荐这个暗房教程'));
        expect(e2.excerpt, isNot(contains('复制打开抖音')));
        expect(
          e2.segments.any((s) => s.kind == MinimapContentBlockKind.video),
          isTrue,
        );

        expect(e3.videoCount, 1);
        expect(e3.hasLiveVideo, isTrue);
        expect(e3.matchesFilter, isTrue);
        expect(e3.videoBadges.single.platformLabel, 'B站');

        // Cached Xiaohongshu photo note is excluded from video counts!
        expect(e4.videoCount, 0);
        expect(e4.matchesFilter, isFalse);
      },
    );

    testWidgets(
      'Minimap Scheme A paints video/live frames, renders fast/slow preview chips, and toggles directory video focus',
      (tester) async {
        final p1 = _buildPost(
          floor: 1,
          authorId: 'op_uid',
          authorName: '楼主',
          postedAt: fixedNow,
          text: '视频评测分享 https://www.bilibili.com/video/BV1xx411c7mD',
        );
        final p2 = _buildPost(
          floor: 2,
          authorId: 'u2',
          authorName: '主播粉',
          postedAt: fixedNow.add(const Duration(minutes: 5)),
          text: '正在直播 https://live.bilibili.com/21452505',
        );
        final p3 = _buildPost(
          floor: 3,
          authorId: 'u3',
          authorName: '路人',
          postedAt: fixedNow.add(const Duration(minutes: 10)),
          text: '纯文字围观楼层。',
        );
        final savedNote = LocalPostNote(
          siteId: '4d4y',
          threadId: 't_vid',
          postId: p1.id,
          threadTitle: '视频微图测试帖',
          boardId: '2',
          boardName: 'Discovery',
          isOp: true,
          plainText: p1.content.plainText(),
          floor: 1,
          page: 1,
          authorId: p1.authorId,
          authorName: p1.authorName,
          postedAt: p1.postedAt,
          content: p1.content,
          contentHash: p1.contentHash,
          savedAt: fixedNow.toUtc(),
          updatedAt: fixedNow.toUtc(),
        );
        var videoFocus = false;
        final snap = ThreadMinimapSnapshot.build(
          totalPages: 1,
          cachedPages: <int, List<Post>>{
            1: <Post>[p1, p2, p3],
          },
          opAuthorId: 'op_uid',
          savedNotes: <LocalPostNote>[savedNote],
          now: fixedNow,
        );
        final pulse = ValueNotifier<int>(0);
        addTearDown(pulse.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: SizedBox(
                width: 720,
                height: 520,
                child: Stack(
                  children: <Widget>[
                    ThreadMinimapOverlay(
                      snapshot: snap,
                      isWide: true,
                      desktopMode: ReaderMinimapDesktopMode.always,
                      dwellPrefetchEnabled: false,
                      viewportStartProgress: 0.0,
                      viewportEndProgress: 0.4,
                      currentPage: 1,
                      scrollingPulse: pulse,
                      videoFocusActive: videoFocus,
                      onToggleVideoFocus: () => videoFocus = !videoFocus,
                      onJump:
                          ({
                            required page,
                            postId,
                            floor,
                            required progress,
                            withinPostFraction,
                          }) {},
                      onDwellPrefetchPage: (_, _) async {},
                      now: fixedNow,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Hover minimap track -> fast preview shows ▶视 and ●直播 tags
        final trackCenter = tester.getCenter(
          find.byKey(const Key('reader_minimap_track')),
        );
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: trackCenter);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('minimap_fast_video_p1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('minimap_fast_video_p2')),
          findsOneWidget,
        );
        await mouse.removePointer();

        // Open directory -> video focus button is present and toggles cleanly
        await tester.tap(find.byKey(const Key('minimap_bookmark_dir_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('minimap_directory_focus_video_btn')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('minimap_directory_focus_video_btn')),
        );
        await tester.pumpAndSettle();
        expect(videoFocus, isTrue);
      },
    );
  });

  group('ThreadReaderPane end-to-end minimap walkthrough (desktop & mobile)', () {
    testWidgets(
      'desktop and mobile reader wire sparse cache, dwell prefetch refresh, floor jump with jump-back pill, and master toggle',
      (tester) async {
        final db = DejavuDatabase(NativeDatabase.memory());
        final scheduler = RequestScheduler(
          minSpacing: Duration.zero,
          maxSpacing: Duration.zero,
        );
        final adapter = _WalkthroughAdapter(now: fixedNow);
        final repo = ForumRepository(
          adapter: adapter,
          db: db,
          scheduler: scheduler,
        );
        final prefetcher = Prefetcher(repo);
        final summaryStore = DriftSummaryStore(db);
        final profileStats = ProfileStatsStore(db);
        final avatarCache = AvatarDiskCache(null);

        // Pre-populate sparse local cache: P1 and P4 cached, P2 and P3 uncached.
        await tester.runAsync(() async {
          await repo.refreshThreadPage('t_long', const PageNumber(1));
          await repo.refreshThreadPage('t_long', const PageNumber(4));
        });
        adapter.fetchedPages.clear();

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final deps = AppDependencies(
          adapter: adapter,
          database: db,
          scheduler: scheduler,
          repository: repo,
          prefetcher: prefetcher,
          summaryStore: summaryStore,
          hotRadarStore: DriftHotRadarStore(db),
          dailyDigestStore: DriftDailyDigestStore(db),
          usageLedger: DriftUsageLedger(db),
          cacheEvictor: CacheEvictor(db),
          historyPruner: HistoryPruner(db),
          avatarCache: avatarCache,
          prefs: prefs,
          secretStore: MemorySecretStore(),
        );
        final container = ProviderContainer(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            profileStatsStoreProvider.overrideWithValue(profileStats),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
                initialSecretStore: deps.secretStore,
              ),
            ),
          ],
        );
        addTearDown(() {
          container.dispose();
          scheduler.close();
        });

        try {
          // 1. Desktop walkthrough (Expanded 1280x800).
          await tester.binding.setSurfaceSize(const Size(1280, 800));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: DejavuThemeFactory.materialTheme(
                  DejavuThemeTokens.xuanPaper,
                ),
                home: const Scaffold(
                  body: ThreadReaderPane(
                    selection: ThreadSelection(
                      threadId: 't_long',
                      boardId: '2',
                      initialTitle: '长帖双端走查验证',
                      replyCount: 79,
                      locator: PageNumber(1),
                    ),
                    isWide: true,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Minimap rail is visible at fixed 62px width and has loaded sparse P4 from Drift.
          // Native Scrollbar is suppressed while minimap is enabled to avoid right-edge
          // overlap and scale mismatch.
          final trackFinder = find.byKey(const Key('reader_minimap_track'));
          expect(trackFinder, findsOneWidget);
          expect(tester.getSize(trackFinder).width, 62.0);
          expect(find.byType(Scrollbar), findsNothing);
          expect(find.byType(RawScrollbar), findsNothing);
          final trackRect = tester.getRect(trackFinder);

          // Verify initial viewport box accurately tracks visible posts at top of P1,
          // and advances smoothly when scrolling within P1.
          final overlayBefore = tester.widget<ThreadMinimapOverlay>(
            find.byType(ThreadMinimapOverlay),
          );
          expect(overlayBefore.viewportStartProgress, closeTo(0.0, 0.03));
          expect(
            overlayBefore.viewportEndProgress,
            greaterThan(overlayBefore.viewportStartProgress),
          );
          expect(overlayBefore.viewportEndProgress, lessThan(0.28));

          await tester.drag(
            find.byType(CustomScrollView),
            const Offset(0, -450),
          );
          await tester.pumpAndSettle();
          final overlayAfterScroll = tester.widget<ThreadMinimapOverlay>(
            find.byType(ThreadMinimapOverlay),
          );
          expect(
            overlayAfterScroll.viewportStartProgress,
            greaterThan(overlayBefore.viewportStartProgress + 0.01),
          );
          expect(
            overlayAfterScroll.viewportEndProgress,
            greaterThan(overlayBefore.viewportEndProgress + 0.01),
          );

          // Drag over uncached P3 (~62% down) and pull left into slow mode for 550ms ->
          // triggers dwell prefetch for P3 and updates card in place without releasing!
          final p3Y = trackRect.top + 19 + (trackRect.height - 19) * 0.62;
          final gesture = await tester.startGesture(
            Offset(trackRect.center.dx, p3Y),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump(const Duration(milliseconds: 100));
          expect(find.text('第 3 页尚未缓存'), findsOneWidget);
          expect(adapter.fetchedPages, isNot(contains(3)));

          await gesture.moveTo(Offset(trackRect.left - 56, p3Y));
          await tester.pump(const Duration(milliseconds: 550));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 100));
          expect(adapter.fetchedPages, contains(3));
          // In-place refresh turned P3 into a live single-floor detail card!
          expect(find.byKey(const Key('minimap_slow_card')), findsOneWidget);
          expect(find.text('第 3 页尚未缓存'), findsNothing);

          // Release -> jumps to P3 and reveals `← 返回 #1 楼` jump-back pill.
          await gesture.up();
          await tester.pump();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('reader_jump_back_pill')),
            findsOneWidget,
          );
          expect(find.text('第 3 / 4 页'), findsOneWidget);

          // 2. Disable minimap via settings -> track disappears, native Scrollbar
          // and top bar page scrubber are restored.
          await container
              .read(appSettingsProvider.notifier)
              .updateAppearance(readerMinimapEnabled: false);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('reader_minimap_track')), findsNothing);
          expect(find.byType(Scrollbar), findsOneWidget);
          expect(
            find.byKey(const Key('reader_page_scrubber_trigger')),
            findsOneWidget,
          );

          // 3. Re-enable and switch to Mobile compact (390x800).
          await container
              .read(appSettingsProvider.notifier)
              .updateAppearance(readerMinimapEnabled: true);
          await tester.binding.setSurfaceSize(const Size(390, 800));
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: DejavuThemeFactory.materialTheme(
                  DejavuThemeTokens.songYan,
                ),
                home: const Scaffold(
                  body: ThreadReaderPane(
                    selection: ThreadSelection(
                      threadId: 't_long',
                      boardId: '2',
                      initialTitle: '长帖双端走查验证',
                      replyCount: 79,
                      locator: PageNumber(1),
                    ),
                    isWide: false,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Mobile hides track at rest; scrolling reveals the pure-number handle ("P1")
          // and moves the handle down along the track while keeping the expanded
          // minimap dock frame fixed across downward/upward header chrome toggles.
          expect(find.byKey(const Key('reader_minimap_track')), findsNothing);
          await tester.drag(
            find.byType(CustomScrollView),
            const Offset(0, -240),
          );
          await tester.pump(const Duration(milliseconds: 120));
          expect(
            find.byKey(const Key('minimap_multipage_pill')),
            findsOneWidget,
          );
          final handleRectAfterFirstScroll = tester.getRect(
            find.byKey(const Key('reader_minimap_mobile_handle')),
          );
          // Quick-tap to pin the expanded minimap and record its outer frame Y.
          await tester.tapAt(handleRectAfterFirstScroll.center);
          await tester.pump(const Duration(milliseconds: 120));
          final pinnedTrackRectBefore = tester.getRect(
            find.byKey(const Key('reader_minimap_track')),
          );
          // Dismiss pinned minimap, scroll deeper (hiding header chrome), then
          // re-pin and verify the expanded dock outer frame stayed fixed while
          // the collapsed handle moved down with reading progress.
          await tester.tapAt(const Offset(120, 400));
          await tester.pump(const Duration(milliseconds: 120));
          await tester.drag(
            find.byType(CustomScrollView),
            const Offset(0, -320),
          );
          await tester.pumpAndSettle();
          final handleRectAfterDeepScroll = tester.getRect(
            find.byKey(const Key('reader_minimap_mobile_handle')),
          );
          expect(
            handleRectAfterDeepScroll.top,
            greaterThan(handleRectAfterFirstScroll.top + 1.0),
          );
          await tester.tapAt(handleRectAfterDeepScroll.center);
          await tester.pump(const Duration(milliseconds: 120));
          final pinnedTrackRectAfterDeepScroll = tester.getRect(
            find.byKey(const Key('reader_minimap_track')),
          );
          expect(
            pinnedTrackRectAfterDeepScroll.top,
            closeTo(pinnedTrackRectBefore.top, 0.5),
          );
          expect(
            pinnedTrackRectAfterDeepScroll.height,
            closeTo(pinnedTrackRectBefore.height, 0.5),
          );
          await tester.tapAt(const Offset(120, 400));
          await tester.pump(const Duration(milliseconds: 120));

          // Grab handle -> expands 50px mobile track; pull left -> slow single-floor card.
          final handleCenter = tester.getCenter(
            find.byKey(const Key('reader_minimap_mobile_handle')),
          );
          final mobileDrag = await tester.startGesture(handleCenter);
          await tester.pump(const Duration(milliseconds: 120));
          expect(find.byKey(const Key('reader_minimap_track')), findsOneWidget);
          expect(
            tester.getSize(find.byKey(const Key('reader_minimap_track'))).width,
            50.0,
          );

          await mobileDrag.moveTo(
            Offset(handleCenter.dx - 75, handleCenter.dy + 40),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 220));
          expect(
            tester.getSize(find.byKey(const Key('reader_minimap_track'))).width,
            50.0,
          );
          expect(find.byKey(const Key('minimap_slow_card')), findsOneWidget);

          await mobileDrag.up();
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('reader_minimap_track')), findsNothing);
          // Settle the 1.8s handle auto-hide timer.
          await tester.pump(const Duration(seconds: 2));
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          await tester.runAsync(db.close);
        }
      },
    );

    testWidgets(
      'ThreadReaderPane supports 仅看视频楼层 filter and minimap video focus banner + Esc clear',
      (tester) async {
        final db = DejavuDatabase(NativeDatabase.memory());
        final scheduler = RequestScheduler(
          minSpacing: Duration.zero,
          maxSpacing: Duration.zero,
        );
        final adapter = _VideoWalkthroughAdapter(now: fixedNow);
        final repo = ForumRepository(
          adapter: adapter,
          db: db,
          scheduler: scheduler,
        );
        final prefetcher = Prefetcher(repo);
        final summaryStore = DriftSummaryStore(db);
        final profileStats = ProfileStatsStore(db);
        final avatarCache = AvatarDiskCache(null);

        await tester.runAsync(() async {
          await repo.refreshThreadPage('t_vid_e2e', const PageNumber(1));
        });

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final deps = AppDependencies(
          adapter: adapter,
          database: db,
          scheduler: scheduler,
          repository: repo,
          prefetcher: prefetcher,
          summaryStore: summaryStore,
          hotRadarStore: DriftHotRadarStore(db),
          dailyDigestStore: DriftDailyDigestStore(db),
          usageLedger: DriftUsageLedger(db),
          cacheEvictor: CacheEvictor(db),
          historyPruner: HistoryPruner(db),
          avatarCache: avatarCache,
          prefs: prefs,
          secretStore: MemorySecretStore(),
        );
        final container = ProviderContainer(
          overrides: [
            appDependenciesProvider.overrideWithValue(deps),
            profileStatsStoreProvider.overrideWithValue(profileStats),
            appSettingsProvider.overrideWith(
              () => AppSettingsController(
                prefs: prefs,
                initialSecretStore: deps.secretStore,
              ),
            ),
          ],
        );
        addTearDown(() {
          container.dispose();
          scheduler.close();
        });

        try {
          await tester.binding.setSurfaceSize(const Size(1280, 800));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: DejavuThemeFactory.materialTheme(
                  DejavuThemeTokens.xuanPaper,
                ),
                home: const Scaffold(
                  body: ThreadReaderPane(
                    selection: ThreadSelection(
                      threadId: 't_vid_e2e',
                      boardId: '2',
                      initialTitle: '视频楼层联动测试',
                      replyCount: 3,
                      locator: PageNumber(1),
                    ),
                    isWide: true,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // 1. Open top view filter dropdown and select 仅看视频楼层
          await tester.tap(find.byKey(const Key('reader_view_filter_button')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('reader_view_filter_option_video')),
            findsOneWidget,
          );
          await tester.tap(
            find.byKey(const Key('reader_view_filter_option_video')),
          );
          await tester.pumpAndSettle();
          expect(find.text('仅看视频楼层（2 楼）'), findsOneWidget);
          // Non-video floor #1 is filtered out; video floors #2 & #3 remain
          expect(find.textContaining('纯文字主楼内容'), findsNothing);

          // 2. Clear view filter back to all
          await tester.tap(
            find.byKey(const Key('reader_view_filter_clear_btn')),
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('纯文字主楼内容'), findsOneWidget);

          // 3. Toggle 按视频聚焦（微图） directly from view filter menu -> verify banner & Esc clear
          await tester.tap(find.byKey(const Key('reader_view_filter_button')));
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const Key('reader_view_filter_option_directory')),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('reader_video_focus_banner')),
            findsOneWidget,
          );
          // Esc clears video focus banner first
          expect(
            container
                .read(readerKeyboardHandleProvider)
                .handleHighlightEscape
                ?.call(),
            isTrue,
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('reader_video_focus_banner')),
            findsNothing,
          );

          // 4. Async video cache update (e.g. XHS short link resolved as photo note)
          // triggers debounced minimap refresh without extra network IO.
          await tester.pump(const Duration(milliseconds: 160));
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
          await tester.runAsync(db.close);
        }
      },
    );
  });
}

class _WalkthroughAdapter implements ForumAdapter {
  _WalkthroughAdapter({required this.now});

  final DateTime now;
  final List<int> fetchedPages = <int>[];

  @override
  String get siteId => '4d4y';
  @override
  String get displayName => '4D4Y';
  @override
  Set<ForumCapability> get capabilities => const <ForumCapability>{};
  @override
  Stream<SessionState> get sessionChanges => const Stream<SessionState>.empty();
  @override
  Future<Session> login(LoginRequest request) => throw UnimplementedError();
  @override
  Future<Session?> restoreSession() async => null;
  @override
  Future<void> logout() async {}
  @override
  Future<List<Board>> fetchBoards() async => const <Board>[];
  @override
  Future<ThreadListPage> fetchThreadList(
    String boardId, {
    int page = 1,
    ThreadListMode mode = ThreadListMode.latest,
    ThreadListTimeQuery? timeQuery,
    ForumCancellation? cancellation,
    TransferProgressCallback? onProgress,
  }) => throw UnimplementedError();

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    final page = switch (at) {
      PageNumber(:final page) => page,
      LastPage() => 4,
      ContainingPost(:final postId) =>
        ((int.tryParse(postId.replaceFirst('p', '')) ?? 1) - 1) ~/ 20 + 1,
    };
    fetchedPages.add(page);
    final baseTime = DateTime(now.year, now.month, now.day - (4 - page), 9, 0);
    return ThreadPage(
      threadId: threadId,
      boardId: '2',
      title: '长帖双端走查验证',
      page: page,
      totalPages: 4,
      posts: List<Post>.generate(20, (i) {
        final floor = (page - 1) * 20 + i + 1;
        return _buildPost(
          floor: floor,
          authorId: floor == 1 || i % 6 == 0 ? 'op_uid' : 'u_$floor',
          authorName: floor == 1 || i % 6 == 0 ? '楼主阿明' : '坛友$floor',
          postedAt: baseTime.add(Duration(hours: i ~/ 2)),
          text: '第 $floor 楼端到端走查正文，用于验证微图导航与跳楼体验。',
        );
      }),
    );
  }

  @override
  Uri threadWebUri(String threadId, {String? postId}) =>
      Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=$threadId');
  @override
  Uri? avatarUri(String userId) => null;
  @override
  Future<void> close() async {}
}

class _VideoWalkthroughAdapter extends _WalkthroughAdapter {
  _VideoWalkthroughAdapter({required super.now});

  @override
  Future<ThreadPage> fetchThreadPage(
    String threadId,
    PageLocator at, {
    ForumCancellation? cancellation,
  }) async {
    return ThreadPage(
      threadId: threadId,
      boardId: '2',
      title: '视频楼层联动测试',
      page: 1,
      totalPages: 1,
      posts: <Post>[
        _buildPost(
          floor: 1,
          authorId: 'op_uid',
          authorName: '楼主',
          postedAt: now,
          text: '纯文字主楼内容，欢迎大家发视频链接。',
        ),
        _buildPost(
          floor: 2,
          authorId: 'u2',
          authorName: '剪辑师',
          postedAt: now.add(const Duration(minutes: 4)),
          text: '精彩演示 https://www.bilibili.com/video/BV1xx411c7mD',
        ),
        _buildPost(
          floor: 3,
          authorId: 'u3',
          authorName: '前线直播',
          postedAt: now.add(const Duration(minutes: 9)),
          text: '现场直播间 https://live.bilibili.com/21452505',
        ),
      ],
    );
  }
}
