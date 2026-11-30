import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('content divider resolves to the structural line in each theme', () {
    const paper = DejavuThemeTokens.paper;
    const obsidian = DejavuThemeTokens.obsidian;
    expect(paper.contentDivider, paper.borderHairline);
    expect(obsidian.contentDivider, obsidian.borderStrong);
    expect(obsidian.contentDivider, const Color(0xFF34343F));
  });

  test('content divider interpolates across a theme transition', () {
    const paper = DejavuThemeTokens.paper;
    const ink = DejavuThemeTokens.obsidian;
    for (final (from, to) in [(paper, ink), (ink, paper)]) {
      for (final t in [0.0, 0.25, 0.49, 0.50, 0.51, 0.75, 1.0]) {
        final frame = from.lerp(to, t);
        final expected = Color.lerp(from.contentDivider, to.contentDivider, t);
        expect(frame.contentDivider, expected, reason: 'at $t');
        expect(
          frame.copyWith(bgSurface: Colors.white).contentDivider,
          expected,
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
    for (final tokens in [
      DejavuThemeTokens.paper,
      DejavuThemeTokens.obsidian,
    ]) {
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
          contrastRatio(tokens.accentEditorial, tokens.bgSubtle),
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
      'Paper and Obsidian body text exceed WCAG AAA (11:1) and secondary/accents exceed AA (4.5:1)',
      () {
        for (final tokens in <DejavuThemeTokens>[
          DejavuThemeTokens.paper,
          DejavuThemeTokens.obsidian,
        ]) {
          expect(
            contrastRatio(tokens.inkPrimary, tokens.bgCanvas),
            greaterThanOrEqualTo(11.0),
          );
          expect(
            contrastRatio(tokens.inkSecondary, tokens.bgCanvas),
            greaterThanOrEqualTo(4.5),
          );
          expect(
            contrastRatio(tokens.accentEditorial, tokens.bgSurface),
            greaterThanOrEqualTo(4.5),
          );
          expect(
            contrastRatio(tokens.accentAi, tokens.bgSurface),
            greaterThanOrEqualTo(4.5),
          );
        }

        // Lerp & copyWith work cleanly.
        final mid = DejavuThemeTokens.paper.lerp(
          DejavuThemeTokens.obsidian,
          0.5,
        );
        expect(mid.copyWith(bgCanvas: Colors.black).bgCanvas, Colors.black);
      },
    );

    test(
      'adaptForumColor raises low-contrast forum HTML colors to >= 4.5:1',
      () {
        final adaptedDarkBlueOnDark = adaptForumColor(
          const Color(0xFF0000AA),
          DejavuThemeTokens.obsidian.bgCanvas,
        );
        expect(
          contrastRatio(
            adaptedDarkBlueOnDark,
            DejavuThemeTokens.obsidian.bgCanvas,
          ),
          greaterThanOrEqualTo(4.5),
        );

        final adaptedYellowOnPaper = adaptForumColor(
          const Color(0xFFFFFF00),
          DejavuThemeTokens.paper.bgCanvas,
        );
        expect(
          contrastRatio(adaptedYellowOnPaper, DejavuThemeTokens.paper.bgCanvas),
          greaterThanOrEqualTo(4.5),
        );
      },
    );
  });

  group('Dejavu UI primitives & Forui theme bridge', () {
    for (final tokens in <DejavuThemeTokens>[
      DejavuThemeTokens.paper,
      DejavuThemeTokens.obsidian,
    ]) {
      testWidgets(
        'stage progress and controls in ${tokens.brightness.name} at large type',
        (tester) async {
          var stopped = false, skipped = false;
          Future<void> show(double fraction) async => tester.pumpWidget(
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
                    child: EditorialStageProgressCard(
                      stepIndex: 3,
                      totalSteps: 4,
                      fraction: fraction,
                      title: '预窥遗珠第 1 页',
                      detail: '正在获取第 3/6 篇',
                      onStop: () => stopped = true,
                      onSkip: () => skipped = true,
                    ),
                  ),
                ),
              ),
            ),
          );
          await show(.40);
          expect(find.text('步骤 3/4 · 40%'), findsOneWidget);
          await show(.65);
          expect(
            tester
                .widget<AnimatedFractionallySizedBox>(
                  find.byType(AnimatedFractionallySizedBox),
                )
                .widthFactor,
            .65,
          );
          expect(
            contrastRatio(tokens.accentAi, tokens.bgSurface),
            greaterThanOrEqualTo(4.5),
          );
          await tester.tap(find.text('跳过此步'));
          await tester.tap(find.text('停止'));
          expect(skipped && stopped, isTrue);
          expect(tester.takeException(), isNull);
        },
      );
      testWidgets(
        'renders all core editorial primitives in ${tokens.brightness.name} theme',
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
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.paper),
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
                                  DejavuThemeTokens.paper.accentEditorial,
                              onTriggered: () => swipedStart++,
                            ),
                            endAction: SwipeActionConfig(
                              icon: FLucideIcons.sparkles,
                              label: 'AI 速览',
                              accentColor: DejavuThemeTokens.paper.accentAi,
                              onTriggered: () => swipedEnd++,
                            ),
                            child: const SizedBox(
                              height: 64,
                              width: double.infinity,
                              child: Center(child: Text('可滑动帖子行')),
                            ),
                          ),
                          EditorialFloatingPill(
                            label: '有 3 条新动态 · 点击更新',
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

        await tester.tap(find.text('有 3 条新动态 · 点击更新'));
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
      'EditorialSwitch, EditorialRulerSlider, EditorialThemeSwatchRow, and EditorialDatelineRule work cleanly',
      (tester) async {
        var toggled = false;
        var sliderVal = 0.5;
        var pref = DejavuThemePreference.paper;

        await tester.pumpWidget(
          MaterialApp(
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.paper),
            home: Scaffold(
              body: StatefulBuilder(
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
        );

        expect(find.text('4D4Y EDITION'), findsOneWidget);
        await tester.tap(find.byType(EditorialSwitch));
        await tester.pump();
        expect(toggled, isTrue);

        await tester.tap(find.text('暗夜墨'));
        await tester.pump();
        expect(pref, DejavuThemePreference.obsidian);
      },
    );
  });
}
