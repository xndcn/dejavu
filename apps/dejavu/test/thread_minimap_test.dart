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
      'allocates proportional vertical height to a short last page and keeps floor density uniform',
      () {
        // Page 1 & 2 have 50 posts each; last page (Page 3) only has 5 posts
        // (105 total posts). Page 3 must occupy 5/105 (~4.76%) of the track,
        // NOT 1/3 (33.3%)!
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

        final s1 = snapshot.slots[0];
        final s2 = snapshot.slots[1];
        final s3 = snapshot.slots[2];
        expect(s1.endProgress - s1.startProgress, closeTo(50 / 105, 1e-6));
        expect(s2.endProgress - s2.startProgress, closeTo(50 / 105, 1e-6));
        expect(s3.endProgress - s3.startProgress, closeTo(5 / 105, 1e-6));

        // Per-floor height is identical across P1, P2, and the short P3.
        final bandP1 = snapshot.postProgressRange('p1')!;
        final bandP105 = snapshot.postProgressRange('p105')!;
        expect(
          bandP105.end - bandP105.start,
          closeTo(bandP1.end - bandP1.start, 1e-6),
        );
        expect(bandP105.end, closeTo(1.0, 1e-6));

        // Resolving progress across proportional boundaries lands on the right page & post.
        expect(snapshot.resolveProgress(0.47).page, 1);
        expect(snapshot.resolveProgress(0.50).page, 2);
        expect(snapshot.resolveProgress(0.96).page, 3);
        expect(snapshot.resolveProgress(0.999).post?.post.id, 'p105');

        // Uncached short last page with knownReplyCount also allocates proportional weight.
        final uncachedTail = ThreadMinimapSnapshot.build(
          totalPages: 3,
          cachedPages: <int, List<Post>>{1: p1},
          opAuthorId: 'op_uid',
          knownReplyCount: 104, // 105 total floors -> P3 has 5 floors
          now: fixedNow,
        );
        expect(
          uncachedTail.slots[2].endProgress -
              uncachedTail.slots[2].startProgress,
          closeTo(5 / 105, 1e-6),
        );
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
            onJump: ({required page, postId, floor, required progress}) {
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
            onJump: ({required page, postId, floor, required progress}) {},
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
            onJump: ({required page, postId, floor, required progress}) {},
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

        // Desktop hover-mode collapsed handle also reaches bottom when viewportEnd == 1.0.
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
            onJump: ({required page, postId, floor, required progress}) {},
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
            onJump: ({required page, postId, floor, required progress}) {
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
        expect(slowRailHeight, closeTo(222.0, 4.0));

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
            onJump: ({required page, postId, floor, required progress}) {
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
            onJump: ({required page, postId, floor, required progress}) {},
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
              onJump: ({required page, postId, floor, required progress}) {},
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
            onJump: ({required page, postId, floor, required progress}) {},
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
      'mobile tap without drag collapses cleanly, and slow-to-fast return preserves position without snapping',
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
            onJump: ({required page, postId, floor, required progress}) {
              jumps++;
              lastProgress = progress;
            },
            onDwellPrefetch: (page, token) async {},
            now: fixedNow,
          ),
        );
        pulse.value++;
        await tester.pump(const Duration(milliseconds: 180));

        // 1. Plain tap without dragging must collapse cleanly and NOT jump.
        final handleCenter = tester.getCenter(
          find.byKey(const Key('reader_minimap_mobile_handle')),
        );
        await tester.tapAt(handleCenter);
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const Key('reader_minimap_track')), findsNothing);
        expect(jumps, 0);

        // 2. Grab, pull left into slow mode, scrub down 60px, then pull right back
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
        expect(jumps, 1);
        // Should stay close to the slow-mode stepped position (~0.50..0.68),
        // not jump downward by an extra un-damped 60px fast delta.
        expect(lastProgress, inInclusiveRange(0.50, 0.72));

        await tester.pump(const Duration(seconds: 2));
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

          // Mobile hides track at rest; scrolling reveals the pure-number handle ("1").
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
