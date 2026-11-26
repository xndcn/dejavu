import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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
  });
}
