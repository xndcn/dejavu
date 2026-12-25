import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind, Tristate;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

double _apcaLc(Color foreground, Color background) {
  double luminanceY(Color c) {
    final y =
        0.2126729 * math.pow(c.r, 2.4) +
        0.7151522 * math.pow(c.g, 2.4) +
        0.0721750 * math.pow(c.b, 2.4);
    if (y < 0.022) {
      return y + math.pow(0.022 - y, 1.414);
    }
    return y;
  }

  final yt = luminanceY(foreground);
  final yb = luminanceY(background);
  if ((yb - yt).abs() < 0.0005) return 0;
  if (yb > yt) {
    final sapc = (math.pow(yb, 0.56) - math.pow(yt, 0.57)) * 1.14;
    return sapc < 0.1 ? 0 : (sapc - 0.027) * 100;
  }
  final sapc = (math.pow(yb, 0.65) - math.pow(yt, 0.62)) * 1.14;
  return sapc > -0.1 ? 0 : (sapc + 0.027) * 100;
}

void main() {
  testWidgets(
    'compact streaming ledger keeps stop beside elapsed across digit boundaries',
    (tester) async {
      final stop = find.byKey(const Key('editorial_step_ledger_stop'));
      final clock = find.byKey(const Key('editorial_step_ledger_elapsed'));
      Offset? anchor;
      for (final ms in [9600, 10700, 100100]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 700),
                textScaler: TextScaler.linear(1.5),
                disableAnimations: true,
              ),
              child: Scaffold(
                body: SizedBox(
                  width: 296,
                  child: EditorialLiveStepLedger(
                    phase: EditorialAiProgressPhase.streaming,
                    headline: '正在编排头条深读',
                    elapsedMs: ms,
                    effortLabel: '深度',
                    onStop: () {},
                    steps: const [
                      EditorialLiveStep(
                        id: '1',
                        title: '查证',
                        status: EditorialStepStatus.done,
                      ),
                      EditorialLiveStep(
                        id: '2',
                        title: '成稿',
                        status: EditorialStepStatus.running,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        expect(
          tester.getCenter(stop).dy,
          closeTo(tester.getCenter(clock).dy, .5),
        );
        anchor ??= tester.getCenter(stop);
        expect(tester.getCenter(stop), anchor);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('image film strip supports skip and reduced motion', (
    tester,
  ) async {
    String? skipped;
    await tester.pumpWidget(
      MaterialApp(
        theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
        home: MediaQuery(
          data: const MediaQueryData(
            disableAnimations: true,
            textScaler: TextScaler.linear(1.5),
          ),
          child: Scaffold(
            body: SizedBox(
              width: 320,
              child: EditorialLiveStepLedger(
                phase: EditorialAiProgressPhase.tooling,
                headline: '读图',
                steps: const [
                  EditorialLiveStep(
                    id: '1',
                    toolName: 'view_image',
                    title: '读图',
                    status: EditorialStepStatus.running,
                    detail: '主模型解析',
                    artifacts: ['img:a|#1·1|768', 'img:b|#1·2|768'],
                    canSkip: true,
                  ),
                ],
                onSkipTool: (tool) => skipped = tool,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      tester.getSize(find.byKey(const ValueKey('image_strip_1'))).height,
      36,
    );
    expect(find.text('#1·2'), findsOneWidget);
    await tester.tap(find.text('跳过看图'));
    expect(skipped, 'view_image');
    expect(tester.takeException(), isNull);
  });

  test('all three traditional themes lerp smoothly across every pair', () {
    final pairs = <(String, DejavuThemeTokens, DejavuThemeTokens)>[
      (
        'xuanPaper->songYan',
        DejavuThemeTokens.xuanPaper,
        DejavuThemeTokens.songYan,
      ),
      ('songYan->xuanQi', DejavuThemeTokens.songYan, DejavuThemeTokens.xuanQi),
      (
        'xuanQi->xuanPaper',
        DejavuThemeTokens.xuanQi,
        DejavuThemeTokens.xuanPaper,
      ),
      (
        'xuanPaper->xuanQi',
        DejavuThemeTokens.xuanPaper,
        DejavuThemeTokens.xuanQi,
      ),
      ('xuanQi->songYan', DejavuThemeTokens.xuanQi, DejavuThemeTokens.songYan),
      (
        'songYan->xuanPaper',
        DejavuThemeTokens.songYan,
        DejavuThemeTokens.xuanPaper,
      ),
    ];
    for (final (label, from, to) in pairs) {
      for (final t in [0.0, 0.25, 0.49, 0.50, 0.51, 0.75, 1.0]) {
        final frame = from.lerp(to, t);
        expect(
          frame.bgCanvas,
          Color.lerp(from.bgCanvas, to.bgCanvas, t),
          reason: '$label@$t',
        );
        expect(
          frame.borderSubtle,
          Color.lerp(from.borderSubtle, to.borderSubtle, t),
          reason: '$label@$t',
        );
        expect(
          frame.inkPrimary,
          Color.lerp(from.inkPrimary, to.inkPrimary, t),
          reason: '$label@$t',
        );
        expect(
          frame.inkOnAccent,
          Color.lerp(from.inkOnAccent, to.inkOnAccent, t),
          reason: '$label@$t',
        );
        expect(
          frame.accentPrimary,
          Color.lerp(from.accentPrimary, to.accentPrimary, t),
          reason: '$label@$t',
        );
        expect(
          frame.accentAi,
          Color.lerp(from.accentAi, to.accentAi, t),
          reason: '$label@$t',
        );
        expect(
          frame.semanticPositive,
          Color.lerp(from.semanticPositive, to.semanticPositive, t),
          reason: '$label@$t',
        );
        expect(
          frame.semanticWarning,
          Color.lerp(from.semanticWarning, to.semanticWarning, t),
          reason: '$label@$t',
        );
        expect(
          frame.semanticDanger,
          Color.lerp(from.semanticDanger, to.semanticDanger, t),
          reason: '$label@$t',
        );
      }
    }
  });

  test('reading rhythm preserves contrast and interpolates every spacing', () {
    List<double?> metrics(DejavuTypography t) => [
      t.readingBody.height,
      t.quoteBody.height,
      t.blockSpacing,
      t.quoteSpacing,
      t.floorBottomPadding,
    ];
    for (final tokens in DejavuThemeTokens.builtInThemes) {
      final standard = DejavuTypography.fromTokens(tokens);
      expect(standard.readingRhythm, DejavuReadingRhythm.standard);
      expect(metrics(standard), [1.72, 1.58, 14, 8, 24]);
      for (final (rhythm, expected) in [
        (DejavuReadingRhythm.compact, [1.55, 1.48, 10, 6, 18]),
        (DejavuReadingRhythm.snug, [1.61, 1.51, 11.5, 6.5, 20]),
        (DejavuReadingRhythm.slightlySnug, [1.66, 1.55, 12.5, 7.5, 22]),
        (DejavuReadingRhythm.standard, [1.72, 1.58, 14, 8, 24]),
        (DejavuReadingRhythm.slightlyLoose, [1.78, 1.61, 16, 8.5, 26]),
        (DejavuReadingRhythm.loose, [1.84, 1.65, 18, 9.5, 28]),
        (DejavuReadingRhythm.airy, [1.90, 1.68, 20, 10, 30]),
      ]) {
        final type = DejavuThemeFactory.materialTheme(
          tokens,
          readingRhythm: rhythm,
        ).extension<DejavuTypography>()!;
        expect(metrics(type.copyWith()), expected);
        expect(metrics(standard.copyWith(readingRhythm: rhythm)), expected);
        expect(type.readingRhythm, rhythm);
        expect(
          contrastRatio(type.readingBody.color!, tokens.bgCanvas),
          greaterThanOrEqualTo(11),
        );
        expect(
          contrastRatio(type.quoteBody.color!, tokens.bgSubtle),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          contrastRatio(tokens.accentPrimary, tokens.bgCanvas),
          greaterThanOrEqualTo(4.5),
        );
      }
      final airy = standard.copyWith(readingRhythm: DejavuReadingRhythm.airy);
      final mid = standard.lerp(airy, .5);
      expect(mid.readingBody.height, closeTo(1.81, .0001));
      expect(mid.quoteBody.height, closeTo(1.63, .0001));
      expect(metrics(mid).skip(2), [17, 9, 27]);
    }
  });

  testWidgets(
    'rhythm ruler snaps to seven stops and disables the endpoint buttons',
    (tester) async {
      var rhythm = DejavuReadingRhythm.standard;
      final changes = <DejavuReadingRhythm>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 280,
                child: StatefulBuilder(
                  builder: (context, setState) => EditorialReadingRhythmControl(
                    selected: rhythm,
                    onChanged: (value) {
                      changes.add(value);
                      setState(() => rhythm = value);
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final rect = tester.getRect(find.byType(EditorialRulerSlider));
      Offset at(double fraction) =>
          Offset(rect.left + fraction * rect.width, rect.center.dy);
      await tester.tapAt(at(.02));
      await tester.pump();
      expect(
        tester
            .widget<EditorialButton>(find.widgetWithText(EditorialButton, '收紧'))
            .onPressed,
        isNull,
      );
      final drag = await tester.startGesture(at(.02));
      for (final fraction in [.18, .34, .51, .67, .83, .98]) {
        await drag.moveTo(at(fraction));
        await tester.pump();
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(changes, DejavuReadingRhythm.values);
      expect(
        tester
            .widget<EditorialButton>(find.widgetWithText(EditorialButton, '放宽'))
            .onPressed,
        isNull,
      );
    },
  );

  group('DejavuThemeTokens contrast & adaptForumColor', () {
    test(
      'Xuan Paper, Song Yan, and Xuan Qi satisfy WCAG AAA + APCA Lc >= 86 body contrast and AA accents/buttons',
      () {
        final namedThemes = <(String, DejavuThemeTokens)>[
          ('xuanPaper', DejavuThemeTokens.xuanPaper),
          ('songYan', DejavuThemeTokens.songYan),
          ('xuanQi', DejavuThemeTokens.xuanQi),
        ];
        for (final (name, tokens) in namedThemes) {
          for (final (bgName, bg) in [
            ('bgCanvas', tokens.bgCanvas),
            ('bgSurface', tokens.bgSurface),
          ]) {
            expect(
              contrastRatio(tokens.inkPrimary, bg),
              greaterThanOrEqualTo(11.0),
              reason: '$name inkPrimary on $bgName WCAG AAA',
            );
            expect(
              _apcaLc(tokens.inkPrimary, bg).abs(),
              greaterThanOrEqualTo(86.0),
              reason: '$name inkPrimary on $bgName APCA Lc',
            );
            expect(
              contrastRatio(tokens.inkSecondary, bg),
              greaterThanOrEqualTo(4.5),
              reason: '$name inkSecondary on $bgName',
            );
            expect(
              contrastRatio(tokens.inkMuted, bg),
              greaterThanOrEqualTo(4.5),
              reason: '$name inkMuted on $bgName',
            );
            expect(
              contrastRatio(tokens.accentPrimary, bg),
              greaterThanOrEqualTo(4.5),
              reason: '$name accentPrimary on $bgName',
            );
            expect(
              contrastRatio(tokens.accentAi, bg),
              greaterThanOrEqualTo(4.5),
              reason: '$name accentAi on $bgName',
            );
            expect(
              contrastRatio(tokens.semanticPositive, bg),
              greaterThanOrEqualTo(4.5),
              reason: '$name semanticPositive on $bgName',
            );
            expect(
              contrastRatio(tokens.semanticWarning, bg),
              greaterThanOrEqualTo(4.5),
              reason: '$name semanticWarning on $bgName',
            );
            expect(
              contrastRatio(tokens.semanticDanger, bg),
              greaterThanOrEqualTo(4.5),
              reason: '$name semanticDanger on $bgName',
            );
          }

          // Filled button foreground contrast (inkOnAccent on solid accents).
          expect(
            contrastRatio(tokens.inkOnAccent, tokens.accentPrimary),
            greaterThanOrEqualTo(4.5),
            reason: '$name inkOnAccent on accentPrimary',
          );
          expect(
            contrastRatio(tokens.inkOnAccent, tokens.accentAi),
            greaterThanOrEqualTo(4.5),
            reason: '$name inkOnAccent on accentAi',
          );
          expect(
            contrastRatio(tokens.inkOnAccent, tokens.semanticDanger),
            greaterThanOrEqualTo(4.5),
            reason: '$name inkOnAccent on semanticDanger',
          );
        }

        // Lerp & copyWith work cleanly.
        final mid = DejavuThemeTokens.xuanPaper.lerp(
          DejavuThemeTokens.xuanQi,
          0.5,
        );
        expect(mid.copyWith(bgCanvas: Colors.black).bgCanvas, Colors.black);
      },
    );

    test(
      'adaptForumColor raises low-contrast forum HTML colors to >= 4.5:1 across all three themes',
      () {
        for (final dark in [
          DejavuThemeTokens.songYan,
          DejavuThemeTokens.xuanQi,
        ]) {
          final adaptedDarkBlueOnDark = adaptForumColor(
            const Color(0xFF0000AA),
            dark.bgCanvas,
          );
          expect(
            contrastRatio(adaptedDarkBlueOnDark, dark.bgCanvas),
            greaterThanOrEqualTo(4.5),
          );
        }

        final adaptedYellowOnPaper = adaptForumColor(
          const Color(0xFFFFFF00),
          DejavuThemeTokens.xuanPaper.bgCanvas,
        );
        expect(
          contrastRatio(
            adaptedYellowOnPaper,
            DejavuThemeTokens.xuanPaper.bgCanvas,
          ),
          greaterThanOrEqualTo(4.5),
        );
      },
    );
  });

  group('Dejavu UI primitives & Forui theme bridge', () {
    for (final tokens in DejavuThemeTokens.builtInThemes) {
      testWidgets(
        'single-step ledger deduplicates title & renders inline caption in ${tokens.bgCanvas.toARGB32().toRadixString(16)} at large type',
        (tester) async {
          var stopped = false;
          String? skippedTool;
          await tester.pumpWidget(
            MaterialApp(
              theme: DejavuThemeFactory.materialTheme(tokens),
              home: MediaQuery(
                data: const MediaQueryData(
                  textScaler: TextScaler.linear(1.5),
                  disableAnimations: true,
                ),
                child: Scaffold(
                  body: SizedBox(
                    width: 320,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        EditorialAiHairline(
                          phase: EditorialAiProgressPhase.tooling,
                          determinateProgress: 0.65,
                          color: tokens.accentPrimary,
                        ),
                        EditorialLiveStepLedger(
                          phase: EditorialAiProgressPhase.tooling,
                          headline: '正在生成总结',
                          elapsedMs: 1200,
                          onStop: () => stopped = true,
                          onSkipTool: (t) => skippedTool = t,
                          steps: const <EditorialLiveStep>[
                            EditorialLiveStep(
                              id: 's1',
                              title: '正在生成总结',
                              detail: '48 楼 · 约 6.2K tok',
                              toolName: 'forum_sync',
                              canSkip: true,
                              status: EditorialStepStatus.running,
                            ),
                          ],
                        ),
                        const EditorialStreamingCaret(),
                        EditorialBreathingDot(color: tokens.accentPrimary),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          // Title must appear once (never echoed in an expanded single-step row).
          expect(find.text('正在生成总结'), findsOneWidget);
          expect(find.text('48 楼 · 约 6.2K tok'), findsOneWidget);
          expect(
            find.byKey(const Key('editorial_step_ledger_caption')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('editorial_step_ledger_timeline')),
            findsNothing,
          );
          expect(
            tester
                .widget<AnimatedFractionallySizedBox>(
                  find.byType(AnimatedFractionallySizedBox),
                )
                .widthFactor,
            0.65,
          );
          await tester.tap(
            find.byKey(const Key('editorial_step_skip_forum_sync')),
          );
          await tester.tap(find.byKey(const Key('editorial_step_ledger_stop')));
          expect(skippedTool, 'forum_sync');
          expect(stopped, isTrue);
          expect(tester.takeException(), isNull);
        },
      );
      testWidgets(
        'renders all core editorial primitives in ${tokens.bgCanvas.toARGB32().toRadixString(16)} theme',
        (tester) async {
          var tapped = 0;
          final materialTheme = DejavuThemeFactory.materialTheme(tokens);
          final fTheme = DejavuThemeFactory.foruiTheme(tokens, isTouch: false);

          await tester.pumpWidget(
            MaterialApp(
              theme: materialTheme,
              home: FTheme(
                data: fTheme,
                child: Scaffold(
                  body: SingleChildScrollView(
                    child: Column(
                      children: <Widget>[
                        const ReadingProgressHairline(progress: 0.45),
                        EditorialStatusBanner(
                          message: '离线模式 · 展示缓存',
                          actionLabel: '重试',
                          onAction: () => tapped++,
                        ),
                        DejavuSurface(
                          elevated: true,
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            children: <Widget>[
                              const MonogramAvatar(name: '张三', seed: '1001'),
                              const SizedBox(height: 8),
                              const EditorialPulseSkeleton(
                                width: 180,
                                height: 14,
                              ),
                              const SizedBox(height: 8),
                              AiCitationChip(
                                label: '[3]',
                                onTap: () => tapped++,
                              ),
                              const SizedBox(height: 8),
                              const KeyCapBadge('⌘K'),
                              const SizedBox(height: 8),
                              EditorialButton(
                                label: '生成 AI 总结',
                                icon: FLucideIcons.sparkles,
                                variant: EditorialButtonVariant.ai,
                                onPressed: () => tapped++,
                              ),
                            ],
                          ),
                        ),
                        EditorialEmptyState(
                          title: '所有新帖均已读毕',
                          subtitle: '享受片刻安静',
                          actionLabel: '刷新',
                          onAction: () => tapped++,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );

          final track = tester.getRect(find.byType(ReadingProgressHairline));
          final fill = find.descendant(
            of: find.byType(ReadingProgressHairline),
            matching: find.byType(ColoredBox),
          );
          expect(tester.getTopLeft(fill), track.topLeft);
          expect(tester.getSize(fill), Size(track.width * 0.45, 2));
          expect(tester.widget<ColoredBox>(fill).color, tokens.accentPrimary);
          expect(find.text('离线模式 · 展示缓存'), findsOneWidget);
          expect(find.text('[3]'), findsOneWidget);
          expect(find.text('⌘K'), findsOneWidget);
          expect(find.text('张'), findsOneWidget);
          expect(find.text('所有新帖均已读毕'), findsOneWidget);

          await tester.tap(find.text('[3]'));
          await tester.tap(find.text('生成 AI 总结'));
          expect(tapped, 2);
        },
      );
    }

    testWidgets('a disabled segment cannot be chosen', (tester) async {
      final chosen = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Scaffold(
            body: EditorialSegmentedControl<String>(
              selected: 'b',
              segments: const [
                EditorialSegment(value: 'a', label: '甲', enabled: false),
                EditorialSegment(value: 'b', label: '乙'),
                EditorialSegment(value: 'c', label: '丙'),
              ],
              onChanged: chosen.add,
            ),
          ),
        ),
      );
      await tester.tap(find.text('甲'));
      await tester.tap(find.text('丙'));
      expect(chosen, ['c']);
      expect(
        tester.getSemantics(find.text('甲')).flagsCollection.isEnabled,
        Tristate.isFalse,
      );
    });

    testWidgets(
      'EditorialSegmentedControl, EditorialSheetContainer, SwipeActionTile, and EditorialFloatingPill interact cleanly',
      (tester) async {
        var selected = 'latest';
        var swipedStart = 0;
        var swipedEnd = 0;
        var pillTapped = 0;
        var pillDismissed = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return Stack(
                    children: <Widget>[
                      Column(
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: EditorialSegmentedControl<String>(
                              selected: selected,
                              segments: const <EditorialSegment<String>>[
                                EditorialSegment<String>(
                                  value: 'latest',
                                  label: '最新',
                                ),
                                EditorialSegment<String>(
                                  value: 'hot',
                                  label: '热门',
                                ),
                                EditorialSegment<String>(
                                  value: 'digest',
                                  label: '精华',
                                ),
                              ],
                              onChanged: (v) => setState(() => selected = v),
                            ),
                          ),
                          SwipeActionTile(
                            startAction: SwipeActionConfig(
                              icon: FLucideIcons.arrowDownToLine,
                              label: '最新回复',
                              accentColor:
                                  DejavuThemeTokens.xuanPaper.accentPrimary,
                              onTriggered: () => swipedStart++,
                            ),
                            endAction: SwipeActionConfig(
                              icon: FLucideIcons.sparkles,
                              label: 'AI 速览',
                              accentColor: DejavuThemeTokens.xuanPaper.accentAi,
                              onTriggered: () => swipedEnd++,
                            ),
                            child: const SizedBox(
                              height: 64,
                              width: double.infinity,
                              child: Center(child: Text('可滑动帖子行')),
                            ),
                          ),
                          EditorialFloatingPill(
                            label: '12 个新主题 · 8 帖有新回复 · 点击更新',
                            icon: FLucideIcons.arrowUp,
                            onTap: () => pillTapped++,
                            onDismiss: () => pillDismissed++,
                          ),
                          const Spacer(),
                          const EditorialSheetContainer(
                            title: '排印工作室',
                            subtitle: '实时生效',
                            child: Text('字号与主题'),
                          ),
                        ],
                      ),
                      const Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: BottomChromeScrim(height: 40),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );

        await tester.tap(find.text('热门'));
        await tester.pumpAndSettle();
        expect(selected, 'hot');

        // A tap that rejects the horizontal recognizer has no offset to animate.
        await tester.tap(find.text('可滑动帖子行'));
        expect(tester.binding.transientCallbackCount, 0);

        await tester.drag(find.text('可滑动帖子行'), const Offset(110, 0));
        await tester.pumpAndSettle();
        expect(swipedStart, 1);

        await tester.drag(find.text('可滑动帖子行'), const Offset(-110, 0));
        await tester.pumpAndSettle();
        expect(swipedEnd, 1);

        await tester.tap(find.text('12 个新主题 · 8 帖有新回复 · 点击更新'));
        await tester.pump();
        expect(pillTapped, 1);

        await tester.tap(
          find.descendant(
            of: find.byType(EditorialFloatingPill),
            matching: find.byIcon(FLucideIcons.x),
          ),
        );
        await tester.pump();
        expect(pillDismissed, 1);

        expect(find.text('排印工作室'), findsOneWidget);
      },
    );

    testWidgets(
      'EditorialSwitch, EditorialRulerSlider, EditorialThemeSwatchRow (320dp 1.5x zero overflow), and EditorialDatelineRule work cleanly',
      (tester) async {
        var toggled = false;
        var sliderVal = 0.5;
        var pref = DejavuThemePreference.xuanPaper;

        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: SizedBox(
                    width: 320,
                    child: StatefulBuilder(
                      builder: (context, setState) => Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: <Widget>[
                            const EditorialDatelineRule(
                              leading: '4D4Y EDITION',
                              trailing: 'VOL. 01',
                            ),
                            EditorialSwitch(
                              value: toggled,
                              onChanged: (v) => setState(() => toggled = v),
                            ),
                            EditorialRulerSlider(
                              value: sliderVal,
                              steps: 10,
                              onChanged: (v) => setState(() => sliderVal = v),
                            ),
                            EditorialThemeSwatchRow(
                              selected: pref,
                              onSelected: (p) => setState(() => pref = p),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        expect(find.text('4D4Y EDITION'), findsOneWidget);
        expect(find.text('素宣'), findsOneWidget);
        expect(find.text('松烟'), findsOneWidget);
        expect(find.text('玄漆'), findsOneWidget);
        expect(find.text('跟随系统'), findsOneWidget);

        await tester.tap(find.byType(EditorialSwitch));
        await tester.pump();
        expect(toggled, isTrue);

        await tester.tap(find.text('松烟'));
        await tester.pump();
        expect(pref, DejavuThemePreference.songYan);

        await tester.tap(find.text('玄漆'));
        await tester.pump();
        expect(pref, DejavuThemePreference.xuanQi);

        await tester.tap(find.text('跟随系统'));
        await tester.pump();
        expect(pref, DejavuThemePreference.system);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'EditorialThemeSwatchDot renders diagonal pigment seal, selected ring, semantics, and tap callback',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();

        var selected = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: Center(
                child: StatefulBuilder(
                  builder: (context, setState) => EditorialThemeSwatchDot(
                    key: const Key('test_swatch_dot'),
                    tooltip: '松烟',
                    bgColor: DejavuThemeTokens.songYan.bgCanvas,
                    accentColor: DejavuThemeTokens.songYan.accentPrimary,
                    selected: selected,
                    size: 22,
                    onTap: () => setState(() => selected = !selected),
                  ),
                ),
              ),
            ),
          ),
        );

        final dotFinder = find.byKey(const Key('test_swatch_dot'));
        expect(dotFinder, findsOneWidget);
        expect(
          tester.getSize(
            find.descendant(
              of: dotFinder,
              matching: find.byType(AnimatedContainer),
            ),
          ),
          const Size(22, 22),
        );
        expect(
          tester.getSemantics(dotFinder),
          matchesSemantics(
            label: '切换主题：松烟',
            isButton: true,
            hasTapAction: true,
            hasSelectedState: true,
            isSelected: false,
          ),
        );

        final unselectedBorder =
            (tester
                        .widget<AnimatedContainer>(
                          find.descendant(
                            of: dotFinder,
                            matching: find.byType(AnimatedContainer),
                          ),
                        )
                        .decoration!
                    as BoxDecoration)
                .border!
                .top;
        expect(
          unselectedBorder.color,
          DejavuThemeTokens.xuanPaper.borderSubtle,
        );
        expect(unselectedBorder.width, 1.0);

        await tester.tap(dotFinder);
        await tester.pumpAndSettle();
        expect(selected, isTrue);
        expect(
          tester.getSemantics(dotFinder),
          matchesSemantics(
            label: '切换主题：松烟',
            isButton: true,
            hasTapAction: true,
            hasSelectedState: true,
            isSelected: true,
          ),
        );

        final selectedBorder =
            (tester
                        .widget<AnimatedContainer>(
                          find.descendant(
                            of: dotFinder,
                            matching: find.byType(AnimatedContainer),
                          ),
                        )
                        .decoration!
                    as BoxDecoration)
                .border!
                .top;
        expect(selectedBorder.color, DejavuThemeTokens.xuanPaper.accentPrimary);
        expect(selectedBorder.width, 2.0);
        expect(tester.takeException(), isNull);
        semanticsHandle.dispose();
      },
    );

    for (final tokens in DejavuThemeTokens.builtInThemes) {
      testWidgets(
        'EditorialAiHairline & EditorialLiveStepLedger work at 320dp 1.5x scale (${tokens.bgCanvas.toARGB32().toRadixString(16)}) and auto-collapse on streaming',
        (tester) async {
          var stopped = false;
          String? skippedTool;
          var phase = EditorialAiProgressPhase.tooling;

          Widget buildHarness({required bool disableAnimations}) {
            return MaterialApp(
              theme: DejavuThemeFactory.materialTheme(tokens),
              home: MediaQuery(
                data: MediaQueryData(
                  textScaler: const TextScaler.linear(1.5),
                  disableAnimations: disableAnimations,
                ),
                child: Scaffold(
                  body: SizedBox(
                    width: 320,
                    child: Column(
                      children: <Widget>[
                        EditorialAiHairline(phase: phase, progress: 0.55),
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: EditorialLiveStepLedger(
                            phase: phase,
                            headline: '正在联网查证…',
                            elapsedMs: 1400,
                            receiptSummary: '查阅 2 处证据 · 2.1s',
                            onStop: () => stopped = true,
                            onSkipTool: (tool) => skippedTool = tool,
                            steps: const <EditorialLiveStep>[
                              EditorialLiveStep(
                                id: 's1',
                                title: '已读取帖子目录',
                                status: EditorialStepStatus.done,
                                toolName: 'list_board_threads',
                                durationMs: 320,
                                artifacts: <String>['12 条帖子'],
                              ),
                              EditorialLiveStep(
                                id: 's2',
                                title: '正在联网检索最新评测',
                                status: EditorialStepStatus.running,
                                toolName: 'web_search',
                                detail: '查询：Sony A7C2 续航实测',
                                canSkip: true,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }

          await tester.pumpWidget(buildHarness(disableAnimations: true));
          expect(find.text('已读取帖子目录'), findsOneWidget);
          expect(find.text('12 条帖子'), findsOneWidget);
          // Active step title is in header once; timeline row promotes detail instead of repeating title.
          expect(find.text('正在联网检索最新评测'), findsOneWidget);
          expect(find.text('查询：Sony A7C2 续航实测'), findsOneWidget);

          await tester.tap(
            find.byKey(const Key('editorial_step_skip_web_search')),
          );
          expect(skippedTool, 'web_search');

          await tester.tap(find.byKey(const Key('editorial_step_ledger_stop')));
          expect(stopped, isTrue);
          // Transition to streaming -> should auto-collapse timeline.
          phase = EditorialAiProgressPhase.streaming;
          await tester.pumpWidget(buildHarness(disableAnimations: false));
          await tester.pump(const Duration(milliseconds: 260));
          expect(
            find.byKey(const Key('editorial_step_ledger_timeline')),
            findsNothing,
          );

          // Completed audit receipt can be expanded again on tap.
          phase = EditorialAiProgressPhase.completed;
          await tester.pumpWidget(buildHarness(disableAnimations: true));
          expect(find.text('查阅 2 处证据 · 2.1s'), findsOneWidget);
          await tester.tap(
            find.byKey(const Key('editorial_step_ledger_header')),
          );
          await tester.pump();
          expect(
            find.byKey(const Key('editorial_step_ledger_timeline')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'EditorialAiHairline Optical B handles all 4 states, finishing glow only after active run, reduced motion, and cleans up timers',
      (tester) async {
        var phase = EditorialAiProgressPhase.completed;

        Widget buildHairline({required bool disableAnimations}) => MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: disableAnimations),
            child: Scaffold(
              body: SizedBox(
                width: 360,
                height: 48,
                child: Stack(
                  children: <Widget>[
                    const Positioned.fill(
                      child: ColoredBox(color: Colors.transparent),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 2,
                      child: EditorialAiHairline(phase: phase),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        // Initial mount with already-completed cached content must NOT flash.
        await tester.pumpWidget(buildHairline(disableAnimations: false));
        expect(
          tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
          0.0,
        );

        // Enter tooling -> visible feather filament.
        phase = EditorialAiProgressPhase.tooling;
        await tester.pumpWidget(buildHairline(disableAnimations: false));
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
          1.0,
        );

        // Transition to streaming -> remains visible with breathing line.
        phase = EditorialAiProgressPhase.streaming;
        await tester.pumpWidget(buildHairline(disableAnimations: false));
        await tester.pump(const Duration(milliseconds: 120));
        expect(
          tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
          1.0,
        );

        // Transition to completed -> brief semanticPositive hold then fade out.
        phase = EditorialAiProgressPhase.completed;
        await tester.pumpWidget(buildHairline(disableAnimations: false));
        expect(
          tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
          1.0,
        );
        await tester.pump(const Duration(milliseconds: 350));
        expect(
          tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
          0.0,
        );
        await tester.pump(const Duration(milliseconds: 300));

        // Transition active -> failed / cancelled hold & fade without timer leak.
        phase = EditorialAiProgressPhase.tooling;
        await tester.pumpWidget(buildHairline(disableAnimations: false));
        await tester.pump(const Duration(milliseconds: 40));
        phase = EditorialAiProgressPhase.failed;
        await tester.pumpWidget(buildHairline(disableAnimations: false));
        expect(
          tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
          1.0,
        );
        await tester.pump(const Duration(milliseconds: 450));
        expect(
          tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
          0.0,
        );

        phase = EditorialAiProgressPhase.tooling;
        await tester.pumpWidget(buildHairline(disableAnimations: false));
        await tester.pump(const Duration(milliseconds: 40));
        phase = EditorialAiProgressPhase.cancelled;
        await tester.pumpWidget(buildHairline(disableAnimations: false));
        expect(
          tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
          1.0,
        );
        // Unmount before timer fires -> dispose must cancel timer cleanly.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'EditorialLiveStepLedger ticks live stopwatch while running and cleans up timer on completion & dispose',
      (tester) async {
        var phase = EditorialAiProgressPhase.tooling;

        Widget buildLedger() => MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
          home: Scaffold(
            body: SizedBox(
              width: 340,
              child: EditorialLiveStepLedger(
                phase: phase,
                headline: '正在检索相关楼层',
                elapsedMs: 100,
                effortLabel: '深度',
                receiptSummary: '已查阅 2 处楼层 · 思考：深度 · 1.2s',
                steps: const <EditorialLiveStep>[
                  EditorialLiveStep(
                    id: 's1',
                    title: '检索关键楼层',
                    status: EditorialStepStatus.running,
                    toolName: 'read_thread_floors',
                    detail: '扫描 #1–#40 楼',
                  ),
                ],
              ),
            ),
          ),
        );

        await tester.pumpWidget(buildLedger());
        expect(
          find.byKey(const Key('editorial_step_ledger_elapsed')),
          findsOneWidget,
        );
        expect(find.textContaining('思考：深度'), findsOneWidget);
        // Single running step displays factual caption directly without a redundant timeline.
        expect(
          find.byKey(const Key('editorial_step_ledger_caption')),
          findsOneWidget,
        );
        expect(find.text('扫描 #1–#40 楼'), findsOneWidget);
        expect(
          find.byKey(const Key('editorial_step_ledger_timeline')),
          findsNothing,
        );
        // Let the 200ms periodic timer tick several times.
        await tester.pump(const Duration(milliseconds: 650));

        // Streaming triggers A1 smooth collapse while keeping explicit effort visible.
        phase = EditorialAiProgressPhase.streaming;
        await tester.pumpWidget(buildLedger());
        await tester.pump(const Duration(milliseconds: 280));
        expect(find.textContaining('思考：深度'), findsOneWidget);
        expect(
          find.byKey(const Key('editorial_step_ledger_timeline')),
          findsNothing,
        );

        // Disposing while still running must cancel the stopwatch with zero pending timers.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'scaled thread floor chips leave room for the title within the parent',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 720),
                  textScaler: TextScaler.linear(1.5),
                ),
                child: SizedBox(
                  width: 248,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: AiCitationChip(
                      label: '[T2#101]',
                      code: '¶ T2#101',
                      voice: EditorialCitationVoice.thread,
                      contextLabel: '另一台路由器的铭牌',
                      onTap: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.getSize(find.text('另一台路由器的铭牌')).width, greaterThan(48));
        expect(
          tester.getSize(find.byType(AiCitationChip)).width,
          lessThanOrEqualTo(248),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Semantic AiCitationChip, desktop EditorialCitationPopover hover, and mobile EditorialCitationEvidenceSheet pager',
      (tester) async {
        var primaryTapped = false;
        var secondaryTapped = false;
        final citations = <EditorialCitationData>[
          EditorialCitationData(
            key: '14',
            voice: EditorialCitationVoice.floor,
            code: '#14',
            contextLabel: '老王',
            title: '#14 · 老王',
            meta: '2026-11-26',
            excerpt: '续航实测 560 张，对焦明显比一代快。',
            secondaryActionLabel: '追问此楼',
            onPrimaryAction: () => primaryTapped = true,
            onSecondaryAction: () => secondaryTapped = true,
          ),
          const EditorialCitationData(
            key: 'W1',
            voice: EditorialCitationVoice.web,
            code: '↗',
            contextLabel: 'dpreview.com',
            title: 'Sony a7C II Review',
            meta: 'https://www.dpreview.com/reviews/a7c2',
            excerpt: 'Compact full-frame body with updated autofocus.',
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      EditorialCitationPopover(
                        citation: citations.first,
                        child: AiCitationChip(
                          key: const Key('semantic_floor_chip'),
                          label: '[14]',
                          voice: EditorialCitationVoice.floor,
                          code: '#14',
                          contextLabel: '老王',
                          onTap: () => primaryTapped = true,
                        ),
                      ),
                      const SizedBox(height: 16),
                      AiCitationChip(
                        key: const Key('semantic_web_chip'),
                        label: '[W1]',
                        voice: EditorialCitationVoice.web,
                        code: '↗',
                        contextLabel: 'dpreview.com',
                        onTap: () => showEditorialCitationEvidenceSheet(
                          context,
                          citations: citations,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        // Hover over desktop popover trigger -> opens after 150ms.
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);
        await gesture.moveTo(
          tester.getCenter(find.byKey(const Key('semantic_floor_chip'))),
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const Key('citation_popover_14')), findsOneWidget);
        expect(find.textContaining('续航实测 560 张'), findsOneWidget);

        // Tap secondary CTA inside popover ("追问此楼").
        await tester.tap(
          find.byKey(const Key('citation_popover_secondary_14')),
        );
        await tester.pumpAndSettle();
        expect(secondaryTapped, isTrue);

        // Open mobile evidence sheet and verify ‹ 1 / 2 › pager.
        await tester.tap(find.byKey(const Key('semantic_web_chip')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('citation_sheet_counter')), findsOneWidget);
        expect(find.text('1 / 2'), findsOneWidget);
        await tester.tap(find.byKey(const Key('citation_sheet_next')));
        await tester.pump();
        expect(find.text('2 / 2'), findsOneWidget);
        expect(find.text('Sony a7C II Review'), findsOneWidget);

        await tester.tap(find.byKey(const Key('citation_sheet_prev')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('citation_sheet_primary')));
        await tester.pumpAndSettle();
        expect(primaryTapped, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'EditorialEffortSelector works across all 3 themes, desktop popover + Esc, compact sheet, disabled state, and 320dp 1.5x text scale',
      (tester) async {
        const options = <EditorialEffortOption<String>>[
          EditorialEffortOption(
            value: 'auto',
            label: '默认',
            description: '遵循模型出厂默认，兼容所有非推理端点',
            speedHint: '模型自定',
            level: EditorialEffortLevel.auto,
          ),
          EditorialEffortOption(
            value: 'none',
            label: '极速',
            description: '关闭深度思考，秒级响应省 Token',
            speedHint: '最快',
            level: EditorialEffortLevel.none,
          ),
          EditorialEffortOption(
            value: 'low',
            label: '轻思',
            description: '轻度推理，适合常规摘要与快速核对',
            speedHint: '较快',
            level: EditorialEffortLevel.low,
          ),
          EditorialEffortOption(
            value: 'medium',
            label: '均衡',
            description: '质量与耗时平衡，适合多楼层脉络与追问',
            speedHint: '适中',
            level: EditorialEffortLevel.medium,
          ),
          EditorialEffortOption(
            value: 'high',
            label: '深度',
            description: '深度推理与交叉验证，适合争议剖析与跨帖专题',
            speedHint: '较慢',
            level: EditorialEffortLevel.high,
          ),
        ];

        // 1. Desktop popover across all 3 traditional themes + Esc & opaque outside-tap dismissal.
        for (final theme in DejavuThemeTokens.builtInThemes) {
          var selected = 'auto';
          var behindTapped = false;
          await tester.binding.setSurfaceSize(const Size(1024, 720));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            MaterialApp(
              theme: DejavuThemeFactory.materialTheme(theme),
              home: StatefulBuilder(
                builder: (ctx, setState) => Scaffold(
                  body: Stack(
                    children: <Widget>[
                      Align(
                        alignment: Alignment.topLeft,
                        child: TextButton(
                          key: const Key('effort_behind_button'),
                          onPressed: () => behindTapped = true,
                          child: const Text('背后按钮'),
                        ),
                      ),
                      Center(
                        child: EditorialEffortSelector<String>(
                          key: const Key('effort_selector_desktop'),
                          selected: selected,
                          options: options,
                          prefixLabel: '思考',
                          onChanged: (next) => setState(() => selected = next),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          expect(find.text('思考 · 默认'), findsOneWidget);

          // Open desktop popover and select '深度'.
          await tester.tap(find.byKey(const Key('effort_selector_desktop')));
          await tester.pumpAndSettle();
          expect(find.text('仅作用于当前面板'), findsOneWidget);
          expect(find.byIcon(FLucideIcons.zap), findsOneWidget);
          await tester.tap(find.text('深度'));
          await tester.pumpAndSettle();
          expect(selected, 'high');
          expect(find.text('思考 · 深度'), findsOneWidget);

          // Outside tap dismisses popover via opaque barrier without leaking tap to underlying button.
          await tester.tap(find.byKey(const Key('effort_selector_desktop')));
          await tester.pumpAndSettle();
          expect(find.text('仅作用于当前面板'), findsOneWidget);
          await tester.tap(
            find.byKey(const Key('effort_behind_button')),
            warnIfMissed: false,
          );
          await tester.pumpAndSettle();
          expect(find.text('仅作用于当前面板'), findsNothing);
          expect(behindTapped, isFalse);

          // Re-open and dismiss with Esc key.
          await tester.tap(find.byKey(const Key('effort_selector_desktop')));
          await tester.pumpAndSettle();
          expect(find.text('仅作用于当前面板'), findsOneWidget);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.text('仅作用于当前面板'), findsNothing);
          expect(tester.takeException(), isNull);
        }

        // 2. Compact 320dp + 1.5x scale -> opens adaptive bottom sheet with zero overflow.
        var compactSelected = 'medium';
        await tester.binding.setSurfaceSize(const Size(320, 720));
        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 720),
                textScaler: TextScaler.linear(1.5),
              ),
              child: StatefulBuilder(
                builder: (ctx, setState) => Scaffold(
                  body: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        EditorialEffortSelector<String>(
                          key: const Key('effort_selector_compact'),
                          selected: compactSelected,
                          options: options,
                          prefixLabel: '思考',
                          compact: true,
                          onChanged: (next) =>
                              setState(() => compactSelected = next),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('effort_selector_compact')));
        await tester.pumpAndSettle();
        expect(find.text('仅影响当前任务面板，不改动全局默认设置'), findsOneWidget);
        await tester.tap(find.text('极速'));
        await tester.pumpAndSettle();
        expect(compactSelected, 'none');
        expect(tester.takeException(), isNull);

        // 3. Disabled selector ignores taps and does not open sheet/popover.
        var disabledTapped = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
            home: Scaffold(
              body: Center(
                child: EditorialEffortSelector<String>(
                  key: const Key('effort_selector_disabled'),
                  selected: 'low',
                  options: options,
                  enabled: false,
                  onChanged: (_) => disabledTapped = true,
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('effort_selector_disabled')));
        await tester.pumpAndSettle();
        expect(disabledTapped, isFalse);
        expect(find.text('仅影响当前任务面板，不改动全局默认设置'), findsNothing);
        expect(find.text('仅作用于当前面板'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'EditorialEffortSplitButton supports M1 ai/subtle variants, independent effort well when action disabled, desktop popover + Esc + opaque barrier, compact sheet, and 320dp 1.5x zero overflow',
      (tester) async {
        const options = <EditorialEffortOption<String>>[
          EditorialEffortOption(
            value: 'auto',
            label: '默认',
            description: '遵循模型出厂默认',
            speedHint: '模型自定',
            level: EditorialEffortLevel.auto,
          ),
          EditorialEffortOption(
            value: 'none',
            label: '极速',
            description: '关闭深度思考，秒级响应',
            speedHint: '最快',
            level: EditorialEffortLevel.none,
          ),
          EditorialEffortOption(
            value: 'low',
            label: '轻思',
            description: '轻度推理',
            speedHint: '较快',
            level: EditorialEffortLevel.low,
          ),
          EditorialEffortOption(
            value: 'medium',
            label: '均衡',
            description: '质量与耗时平衡',
            speedHint: '适中',
            level: EditorialEffortLevel.medium,
          ),
          EditorialEffortOption(
            value: 'high',
            label: '深度',
            description: '深度推理与交叉验证',
            speedHint: '较慢',
            level: EditorialEffortLevel.high,
          ),
        ];

        // 1. Desktop across all 3 traditional themes: ai + subtle variants,
        // left effort well stays left of right execute button, Esc & opaque barrier.
        for (final theme in DejavuThemeTokens.builtInThemes) {
          var selected = 'auto';
          var actionCount = 0;
          var behindTapped = false;
          var subtleActionCount = 0;
          await tester.binding.setSurfaceSize(const Size(1024, 720));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            MaterialApp(
              theme: DejavuThemeFactory.materialTheme(theme),
              home: StatefulBuilder(
                builder: (ctx, setState) => Scaffold(
                  body: Stack(
                    children: <Widget>[
                      Align(
                        alignment: Alignment.topLeft,
                        child: TextButton(
                          key: const Key('split_behind_button'),
                          onPressed: () => behindTapped = true,
                          child: const Text('背后按钮'),
                        ),
                      ),
                      Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            EditorialEffortSplitButton<String>(
                              selected: selected,
                              options: options,
                              effortKey: const Key('split_ai_effort'),
                              actionKey: const Key('split_ai_action'),
                              label: '开始 AI 总结',
                              icon: FLucideIcons.sparkles,
                              variant: EditorialButtonVariant.ai,
                              onEffortChanged: (next) =>
                                  setState(() => selected = next),
                              onPressed: () => actionCount++,
                            ),
                            const SizedBox(height: 12),
                            EditorialEffortSplitButton<String>(
                              selected: selected,
                              options: options,
                              effortKey: const Key('split_subtle_effort'),
                              actionKey: const Key('split_subtle_action'),
                              label: '重新生成',
                              icon: FLucideIcons.refreshCw,
                              compact: true,
                              variant: EditorialButtonVariant.subtle,
                              onEffortChanged: (next) =>
                                  setState(() => selected = next),
                              onPressed: () => subtleActionCount++,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

          // Order: left = effort well, right = execute.
          expect(
            tester.getCenter(find.byKey(const Key('split_ai_effort'))).dx,
            lessThan(
              tester.getCenter(find.byKey(const Key('split_ai_action'))).dx,
            ),
          );

          // Picking an effort option only changes effort, never fires execute.
          await tester.tap(find.byKey(const Key('split_ai_effort')));
          await tester.pumpAndSettle();
          expect(EditorialEffortSelector.hasActivePopover, isTrue);
          expect(find.text('仅作用于当前面板'), findsOneWidget);
          await tester.tap(find.text('深度'));
          await tester.pumpAndSettle();
          expect(selected, 'high');
          expect(actionCount, 0);
          expect(EditorialEffortSelector.hasActivePopover, isFalse);

          // Clicking right execute fires action once.
          await tester.tap(find.byKey(const Key('split_ai_action')));
          await tester.pumpAndSettle();
          expect(actionCount, 1);

          // Subtle variant triggers independently.
          await tester.tap(find.byKey(const Key('split_subtle_action')));
          await tester.pumpAndSettle();
          expect(subtleActionCount, 1);

          // Opaque outside tap closes popover without leaking to behind button.
          await tester.tap(find.byKey(const Key('split_ai_effort')));
          await tester.pumpAndSettle();
          expect(EditorialEffortSelector.hasActivePopover, isTrue);
          await tester.tap(
            find.byKey(const Key('split_behind_button')),
            warnIfMissed: false,
          );
          await tester.pumpAndSettle();
          expect(EditorialEffortSelector.hasActivePopover, isFalse);
          expect(behindTapped, isFalse);

          // Esc dismisses active popover cleanly.
          await tester.tap(find.byKey(const Key('split_ai_effort')));
          await tester.pumpAndSettle();
          expect(EditorialEffortSelector.hasActivePopover, isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(EditorialEffortSelector.hasActivePopover, isFalse);
          expect(tester.takeException(), isNull);
        }

        // 2. Partial disabled state (effortEnabled: true, actionEnabled: false):
        // left effort well remains interactive while right action ignores taps.
        var partialEffort = 'medium';
        var partialActionCount = 0;
        await tester.binding.setSurfaceSize(const Size(1024, 720));
        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.songYan),
            home: StatefulBuilder(
              builder: (ctx, setState) => Scaffold(
                body: Center(
                  child: EditorialEffortSplitButton<String>(
                    selected: partialEffort,
                    options: options,
                    effortKey: const Key('split_partial_effort'),
                    actionKey: const Key('split_partial_action'),
                    label: '开始自主研究',
                    icon: FLucideIcons.sparkles,
                    effortEnabled: true,
                    actionEnabled: false,
                    onEffortChanged: (next) =>
                        setState(() => partialEffort = next),
                    onPressed: () => partialActionCount++,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('split_partial_action')));
        await tester.pumpAndSettle();
        expect(partialActionCount, 0);
        await tester.tap(find.byKey(const Key('split_partial_effort')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('极速'));
        await tester.pumpAndSettle();
        expect(partialEffort, 'none');
        expect(partialActionCount, 0);

        // 3. Compact 320dp + 1.5x scale opens adaptive bottom sheet with zero overflow.
        var compactEffort = 'low';
        await tester.binding.setSurfaceSize(const Size(320, 720));
        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 720),
                textScaler: TextScaler.linear(1.5),
              ),
              child: StatefulBuilder(
                builder: (ctx, setState) => Scaffold(
                  body: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        EditorialEffortSplitButton<String>(
                          selected: compactEffort,
                          options: options,
                          effortKey: const Key('split_compact_effort'),
                          actionKey: const Key('split_compact_action'),
                          label: '检查此刻新增量',
                          icon: FLucideIcons.sparkles,
                          compact: true,
                          onEffortChanged: (next) =>
                              setState(() => compactEffort = next),
                          onPressed: () {},
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('split_compact_effort')));
        await tester.pumpAndSettle();
        expect(find.text('仅影响当前任务面板，不改动全局默认设置'), findsOneWidget);
        await tester.tap(find.text('深度'));
        await tester.pumpAndSettle();
        expect(compactEffort, 'high');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'EditorialEffortSplitSendButton keeps left effort interactive when idle, lights up right arrow when ready, and morphs into Stop pill while generating',
      (tester) async {
        const options = <EditorialEffortOption<String>>[
          EditorialEffortOption(
            value: 'auto',
            label: '默认',
            description: '遵循模型出厂默认',
            speedHint: '模型自定',
            level: EditorialEffortLevel.auto,
          ),
          EditorialEffortOption(
            value: 'none',
            label: '极速',
            description: '关闭深度思考',
            speedHint: '最快',
            level: EditorialEffortLevel.none,
          ),
          EditorialEffortOption(
            value: 'high',
            label: '深度',
            description: '深度推理',
            speedHint: '较慢',
            level: EditorialEffortLevel.high,
          ),
        ];

        var selected = 'auto';
        var canSend = false;
        var generating = false;
        var sendCount = 0;
        var stopCount = 0;
        late StateSetter rebuild;

        await tester.binding.setSurfaceSize(const Size(1024, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: StatefulBuilder(
              builder: (ctx, setState) {
                rebuild = setState;
                return Scaffold(
                  body: Center(
                    child: EditorialEffortSplitSendButton<String>(
                      selected: selected,
                      options: options,
                      canSend: canSend,
                      generating: generating,
                      effortKey: const Key('split_send_effort'),
                      sendKey: const Key('split_send_go'),
                      stopKey: const Key('split_send_stop'),
                      onEffortChanged: (next) =>
                          setState(() => selected = next),
                      onSend: () => sendCount++,
                      onStop: () => stopCount++,
                    ),
                  ),
                );
              },
            ),
          ),
        );

        // Idle state: left effort is clickable, right send arrow is disabled and icon-only.
        expect(
          tester.getCenter(find.byKey(const Key('split_send_effort'))).dx,
          lessThan(tester.getCenter(find.byKey(const Key('split_send_go'))).dx),
        );
        expect(find.text('发送'), findsNothing);
        await tester.tap(find.byKey(const Key('split_send_go')));
        await tester.pumpAndSettle();
        expect(sendCount, 0);

        await tester.tap(find.byKey(const Key('split_send_effort')));
        await tester.pumpAndSettle();
        expect(EditorialEffortSelector.hasActivePopover, isTrue);
        await tester.tap(find.text('深度'));
        await tester.pumpAndSettle();
        expect(selected, 'high');
        expect(sendCount, 0);

        // Ready state: send arrow lights up and triggers onSend.
        rebuild(() => canSend = true);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('split_send_go')));
        await tester.pumpAndSettle();
        expect(sendCount, 1);

        // Generating state: morphs into compact Stop pill and triggers onStop.
        rebuild(() => generating = true);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('split_send_stop')), findsOneWidget);
        expect(find.byKey(const Key('split_send_go')), findsNothing);
        expect(find.byKey(const Key('split_send_effort')), findsNothing);
        await tester.tap(find.byKey(const Key('split_send_stop')));
        await tester.pumpAndSettle();
        expect(stopCount, 1);
        expect(tester.takeException(), isNull);

        // 320dp + 1.5x text scale: pill grows cleanly with text instead of clipping at 31px.
        await tester.binding.setSurfaceSize(const Size(320, 720));
        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 720),
                textScaler: TextScaler.linear(1.5),
              ),
              child: Scaffold(
                body: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      EditorialEffortSplitSendButton<String>(
                        selected: 'high',
                        options: options,
                        canSend: true,
                        generating: false,
                        effortKey: const Key('split_send_scaled_effort'),
                        sendKey: const Key('split_send_scaled_go'),
                        onEffortChanged: (_) {},
                        onSend: () {},
                        onStop: () {},
                      ),
                      const SizedBox(height: 8),
                      EditorialEffortSplitSendButton<String>(
                        selected: 'high',
                        options: options,
                        canSend: true,
                        generating: true,
                        stopKey: const Key('split_send_scaled_stop'),
                        onEffortChanged: (_) {},
                        onSend: () {},
                        onStop: () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final scaledButtons = find.byType(
          EditorialEffortSplitSendButton<String>,
        );
        expect(scaledButtons, findsNWidgets(2));
        expect(tester.getSize(scaledButtons.first).height, greaterThan(31));
        expect(
          tester.getSize(scaledButtons.last).height,
          greaterThanOrEqualTo(31),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'EditorialBookmarkGlyph & EditorialBookmarkIconButton render all four states across Xuan Paper, Song Yan, and Xuan Qi with AA contrast',
      (tester) async {
        for (final tokens in DejavuThemeTokens.builtInThemes) {
          expect(
            contrastRatio(tokens.accentPrimary, tokens.bgSurface),
            greaterThanOrEqualTo(4.5),
          );
          expect(
            contrastRatio(tokens.inkPrimary, tokens.bgSurface),
            greaterThanOrEqualTo(11.0),
          );
          var tapped = 0;
          await tester.pumpWidget(
            MaterialApp(
              theme: DejavuThemeFactory.materialTheme(tokens),
              home: Scaffold(
                body: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    const EditorialBookmarkGlyph(saved: false),
                    const EditorialBookmarkGlyph(saved: false, hovered: true),
                    const EditorialBookmarkGlyph(saved: true),
                    const EditorialBookmarkGlyph(saved: true, hasNote: true),
                    const EditorialBookmarkGlyph(saved: true, busy: true),
                    EditorialBookmarkIconButton(
                      key: const Key('test_bookmark_btn'),
                      saved: false,
                      tooltip: '收藏此主题',
                      semanticsLabel: '收藏此主题',
                      onPressed: () => tapped++,
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pump();
          expect(find.byType(EditorialBookmarkGlyph), findsNWidgets(6));
          // Icon-only contract: no visible text inside the icon button.
          expect(
            find.descendant(
              of: find.byKey(const Key('test_bookmark_btn')),
              matching: find.byType(Text),
            ),
            findsNothing,
          );
          await tester.tap(find.byKey(const Key('test_bookmark_btn')));
          await tester.pump();
          expect(tapped, 1);
          expect(tester.takeException(), isNull);
        }
      },
    );

    test(
      'all 3 themes × 4 pure highlight brushes keep inkPrimary >= 11:1 (WCAG 2.2 AAA) over resting wash',
      () {
        for (final tokens in DejavuThemeTokens.builtInThemes) {
          for (final slot in EditorialHighlightSlot.values) {
            final wash = EditorialHighlightStyle.washColor(tokens, slot);
            final blendedCanvas = Color.alphaBlend(wash, tokens.bgCanvas);
            final blendedSurface = Color.alphaBlend(wash, tokens.bgSurface);
            final ratioCanvas = contrastRatio(tokens.inkPrimary, blendedCanvas);
            final ratioSurface = contrastRatio(
              tokens.inkPrimary,
              blendedSurface,
            );
            expect(
              ratioCanvas,
              greaterThanOrEqualTo(11.0),
              reason: '${tokens.brightness} $slot on bgCanvas ($ratioCanvas)',
            );
            expect(
              ratioSurface,
              greaterThanOrEqualTo(11.0),
              reason: '${tokens.brightness} $slot on bgSurface ($ratioSurface)',
            );
            expect(
              EditorialHighlightStyle.traditionalColorName(tokens, slot),
              isNotEmpty,
            );
          }
        }
      },
    );

    test('titles stay readable over every forum highlight color', () {
      // The eight colors in Discuz's moderation form.
      const forumColors = [
        0xEE1B2E, 0xEE5023, 0x996600, 0x3C9D40, //
        0x2897C5, 0x2B65B7, 0x8F2A90, 0xEC1282,
      ];
      for (final tokens in DejavuThemeTokens.builtInThemes) {
        for (final rgb in forumColors) {
          for (final surface in [
            tokens.bgCanvas,
            tokens.bgSurface,
            tokens.bgSubtle,
            tokens.bgActive,
          ]) {
            for (final (ink, muted) in [
              (tokens.inkPrimary, false),
              (tokens.inkSecondary, true),
            ]) {
              final wash = ForumTitleWash.resolve(rgb, tokens, muted: muted);
              expect(
                contrastRatio(ink, Color.alphaBlend(wash, surface)),
                greaterThanOrEqualTo(4.5),
                reason: '${rgb.toRadixString(16)} on $surface, muted: $muted',
              );
            }
          }
        }
      }
    });

    testWidgets('a title wash ends at the last letter of a wrapped line', (
      tester,
    ) async {
      const size = 16.0;
      for (final (title, lineEnd) in const [
        ('Folder Player for Android', 6),
        ('Folder   Player for Android', 6),
        ('Folder', 6),
      ]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: size * 9.5,
                child: ForumTitleWash(
                  color: const Color(0x30FF0000),
                  fontSize: size,
                  child: Text(title, style: const TextStyle(fontSize: size)),
                ),
              ),
            ),
          ),
        );
        final wash = tester.renderObject<RenderForumTitleWash>(
          find.byType(ForumTitleWash),
        );
        expect(
          wash.strips.first.right,
          closeTo(size * (lineEnd + ForumTitleWash.bleed), 0.1),
          reason: title,
        );
      }
    });

    test(
      'expanded AI text and soft action labels retain contrast on both reading surfaces',
      () {
        for (final tokens in DejavuThemeTokens.builtInThemes) {
          final ink = EditorialHighlightStyle.expandedAiInk(tokens);
          final wash = EditorialHighlightStyle.washColor(
            tokens,
            EditorialHighlightSlot.c4,
            expanded: true,
          );
          expect(wash.a, 0.16);
          for (final surface in [tokens.bgCanvas, tokens.bgSurface]) {
            expect(
              contrastRatio(ink, Color.alphaBlend(wash, surface)),
              greaterThanOrEqualTo(11),
            );
            expect(
              contrastRatio(
                tokens.accentAi,
                Color.alphaBlend(tokens.accentAiSoft, surface),
              ),
              greaterThanOrEqualTo(4.5),
            );
          }
        }
      },
    );

    test(
      'EditorialHighlightStyle uses single solid underline for pure highlights and double underline for annotated highlights',
      () {
        final ai = EditorialHighlightStyle.underlineMetrics(
          hasNote: true,
          isAi: true,
        );
        expect(ai.style, TextDecorationStyle.dashed);
        expect(ai.thickness, 1.6);
        final pure = EditorialHighlightStyle.underlineMetrics(hasNote: false);
        expect(pure.style, TextDecorationStyle.solid);
        expect(pure.thickness, EditorialHighlightStyle.underlineThickness);

        final annotated = EditorialHighlightStyle.underlineMetrics(
          hasNote: true,
        );
        expect(annotated.style, TextDecorationStyle.double);
        expect(
          annotated.thickness,
          EditorialHighlightStyle.annotatedUnderlineThickness,
        );
      },
    );

    testWidgets(
      'EditorialLiveStepLedger with maxTimelineHeight scrolls long running trajectories cleanly without overflow',
      (tester) async {
        final steps = <EditorialLiveStep>[
          for (var i = 1; i <= 14; i++)
            EditorialLiveStep(
              id: 's_$i',
              title: '步骤 $i · 检索论坛与验证引用',
              detail: '执行命令 $i 查验楼层详情',
              status: i == 14
                  ? EditorialStepStatus.running
                  : EditorialStepStatus.done,
              durationMs: i == 14 ? null : 300 + i * 20,
            ),
        ];
        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: SizedBox(
                width: 340,
                child: EditorialLiveStepLedger(
                  phase: EditorialAiProgressPhase.tooling,
                  headline: '正在检索与成稿',
                  steps: steps,
                  elapsedMs: 4200,
                  maxTimelineHeight: 160,
                  onStop: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        final scrollFinder = find.byKey(
          const Key('editorial_step_ledger_scroll'),
        );
        expect(scrollFinder, findsOneWidget);
        final scrollView = tester.widget<SingleChildScrollView>(scrollFinder);
        final controller = scrollView.controller!;
        final thumb = tester.widget<RawScrollbar>(
          find.ancestor(of: scrollFinder, matching: find.byType(RawScrollbar)),
        );
        expect(thumb.thumbVisibility, isTrue);
        expect(thumb.controller, same(controller));
        expect(controller.position.maxScrollExtent, greaterThan(0));
        // Running multi-step ledger auto-scrolls to the newest bottom step on mount.
        expect(
          controller.position.pixels,
          closeTo(controller.position.maxScrollExtent, 1.0),
        );
        // User can drag down (scroll up) to inspect earlier steps.
        await tester.drag(scrollFinder, const Offset(0, 120));
        await tester.pump();
        expect(
          controller.position.pixels,
          lessThan(controller.position.maxScrollExtent),
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('DejavuLayoutProfile 2D form factor matrix', () {
    test(
      'classifies Android phone portrait, landscape, ultra-narrow, and tablets accurately',
      () {
        final phonePortrait = DejavuLayoutProfile.fromSize(
          const Size(393, 851),
          platform: TargetPlatform.android,
        );
        expect(phonePortrait.formFactor, DejavuFormFactor.phonePortrait);
        expect(phonePortrait.isDesktopPlatform, isFalse);
        expect(phonePortrait.showDesktopTitleBar, isFalse);
        expect(phonePortrait.showKeyboardHints, isFalse);
        expect(phonePortrait.isPhonePortrait, isTrue);
        expect(phonePortrait.isPhoneLandscape, isFalse);
        expect(phonePortrait.isTouchWide, isFalse);
        expect(phonePortrait.usesMasterDetail, isFalse);
        expect(phonePortrait.usesThreePaneDock, isFalse);
        expect(phonePortrait.isShortViewport, isFalse);
        expect(phonePortrait.usesSideDrawerPanels, isFalse);
        expect(phonePortrait.prefersFullscreenCompactModals, isTrue);

        for (final landscapeSize in const <Size>[
          Size(851, 393),
          Size(915, 412),
          Size(800, 360),
        ]) {
          final p = DejavuLayoutProfile.fromSize(
            landscapeSize,
            platform: TargetPlatform.android,
          );
          expect(p.formFactor, DejavuFormFactor.phoneLandscape);
          expect(p.isDesktopPlatform, isFalse);
          expect(p.showDesktopTitleBar, isFalse);
          expect(p.showKeyboardHints, isFalse);
          expect(p.isPhoneLandscape, isTrue);
          expect(p.isTouchWide, isTrue);
          expect(p.usesMasterDetail, isTrue);
          expect(p.usesThreePaneDock, isFalse);
          expect(p.isShortViewport, isTrue);
          expect(p.usesSideDrawerPanels, isTrue);
          expect(p.prefersFullscreenCompactModals, isTrue);
        }

        // Ultra-small phone landscape (< 640dp) gracefully falls back to single pane.
        final tinyLandscape = DejavuLayoutProfile.fromSize(
          const Size(600, 340),
          platform: TargetPlatform.android,
        );
        expect(tinyLandscape.formFactor, DejavuFormFactor.phoneLandscape);
        expect(tinyLandscape.usesMasterDetail, isFalse);
        expect(tinyLandscape.usesSideDrawerPanels, isTrue);
        expect(tinyLandscape.prefersFullscreenCompactModals, isTrue);

        // Tablet medium (shortestSide >= 600, width < 1200)
        final tabletMedium = DejavuLayoutProfile.fromSize(
          const Size(1024, 768),
          platform: TargetPlatform.android,
        );
        expect(tabletMedium.formFactor, DejavuFormFactor.tabletMedium);
        expect(tabletMedium.isTablet, isTrue);
        expect(tabletMedium.isTouchWide, isTrue);
        expect(tabletMedium.showDesktopTitleBar, isFalse);
        expect(tabletMedium.showKeyboardHints, isFalse);
        expect(tabletMedium.usesMasterDetail, isTrue);
        expect(tabletMedium.usesThreePaneDock, isFalse);
        expect(tabletMedium.isShortViewport, isFalse);
        expect(tabletMedium.prefersFullscreenCompactModals, isFalse);

        // Tablet / foldable expanded (shortestSide >= 600, width >= 1200)
        final tabletExpanded = DejavuLayoutProfile.fromSize(
          const Size(1280, 800),
          platform: TargetPlatform.android,
        );
        expect(tabletExpanded.formFactor, DejavuFormFactor.tabletExpanded);
        expect(tabletExpanded.showDesktopTitleBar, isFalse);
        expect(tabletExpanded.usesMasterDetail, isTrue);
        expect(tabletExpanded.usesThreePaneDock, isTrue);
      },
    );

    test(
      'preserves Linux desktop 760 / 1200 breakpoints with zero regression',
      () {
        final desktopCompact = DejavuLayoutProfile.fromSize(
          const Size(700, 600),
          platform: TargetPlatform.linux,
        );
        expect(desktopCompact.formFactor, DejavuFormFactor.desktopCompact);
        expect(desktopCompact.isDesktopPlatform, isTrue);
        expect(desktopCompact.showDesktopTitleBar, isFalse);
        expect(desktopCompact.showKeyboardHints, isTrue);
        expect(desktopCompact.usesMasterDetail, isFalse);
        expect(desktopCompact.usesThreePaneDock, isFalse);
        expect(desktopCompact.prefersFullscreenCompactModals, isFalse);

        final desktopMedium = DejavuLayoutProfile.fromSize(
          const Size(900, 700),
          platform: TargetPlatform.linux,
        );
        expect(desktopMedium.formFactor, DejavuFormFactor.desktopMedium);
        expect(desktopMedium.showDesktopTitleBar, isTrue);
        expect(desktopMedium.usesMasterDetail, isTrue);
        expect(desktopMedium.usesThreePaneDock, isFalse);

        final desktopExpanded = DejavuLayoutProfile.fromSize(
          const Size(1360, 860),
          platform: TargetPlatform.linux,
        );
        expect(desktopExpanded.formFactor, DejavuFormFactor.desktopExpanded);
        expect(desktopExpanded.showDesktopTitleBar, isTrue);
        expect(desktopExpanded.usesMasterDetail, isTrue);
        expect(desktopExpanded.usesThreePaneDock, isTrue);
        expect(desktopExpanded.isShortViewport, isFalse);
      },
    );

    testWidgets('DejavuLayoutProfile.of honors Theme.of(context).platform', (
      tester,
    ) async {
      late DejavuLayoutProfile captured;
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(851, 393);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(
            DejavuThemeTokens.xuanPaper,
          ).copyWith(platform: TargetPlatform.android),
          home: Builder(
            builder: (ctx) {
              captured = DejavuLayoutProfile.of(ctx);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(captured.formFactor, DejavuFormFactor.phoneLandscape);
      expect(captured.usesMasterDetail, isTrue);
      expect(captured.showDesktopTitleBar, isFalse);
    });
  });
  testWidgets(
    'EditorialAiHairline determinateProgress renders a full-height smooth bar',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: SizedBox(
                width: 360,
                child: EditorialAiHairline(
                  phase: EditorialAiProgressPhase.tooling,
                  determinateProgress: 0.65,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final fill = tester.getSize(find.byType(AnimatedFractionallySizedBox));
      expect(fill.height, 2);
      expect(fill.width, closeTo(360 * 0.65, 0.01));
      final track = tester.getSize(
        find.descendant(
          of: find.byType(EditorialAiHairline),
          matching: find.byType(Stack),
        ),
      );
      expect(track.height, 2);
    },
  );

  group('DejavuLayoutProfile equality', () {
    test('equality and hashCode reflect size and platform', () {
      final a = DejavuLayoutProfile.fromSize(
        const Size(851, 393),
        platform: TargetPlatform.android,
      );
      final b = DejavuLayoutProfile.fromSize(
        const Size(851, 393),
        platform: TargetPlatform.android,
      );
      final c = DejavuLayoutProfile.fromSize(
        const Size(851, 393),
        platform: TargetPlatform.linux,
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });

  testWidgets('ruled text follows the system text size', (tester) async {
    Future<double> height(double scale) async {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: const Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              child: EditorialRuledText(
                TextSpan(text: '摘录', style: TextStyle(fontSize: 20, height: 1)),
              ),
            ),
          ),
        ),
      );
      return tester.getSize(find.byType(EditorialRuledText)).height;
    }

    expect(await height(1), 20);
    expect(await height(1.5), 30);
  });
}
