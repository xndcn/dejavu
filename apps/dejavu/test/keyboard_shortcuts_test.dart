import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/keyboard_shortcuts.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/command_palette/command_palette_dialog.dart';
import 'package:dejavu/features/command_palette/shortcuts_cheatsheet_dialog.dart';
import 'package:dejavu/features/reader/thread_reader_pane.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'Global shortcuts switch boards/theme/unread, Ctrl+K opens Command Palette, and EditableText suppresses single-key shortcuts',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'themePreference': 'paper',
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          boardCatalogProvider.overrideWithValue(
            BoardCatalog('demo', const [
              Board(id: 'news', name: '新闻'),
              Board(id: 'garden', name: '园艺'),
              Board(id: 'photo', name: '摄影'),
            ]),
          ),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final textController = TextEditingController();
      addTearDown(textController.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Builder(
              builder: (context) => DejavuKeyboardShortcutsLayer(
                onOpenCommandPalette: () => CommandPaletteDialog.open(context),
                onOpenShortcutsCheatsheet: () =>
                    ShortcutsCheatsheetDialog.open(context),
                child: Scaffold(
                  body: Column(
                    children: <Widget>[
                      const Text('Workspace'),
                      TextField(
                        key: const Key('sample_input'),
                        controller: textController,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      // Single-key shortcuts work when no EditableText is focused:
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.pump();
      expect(container.read(activeParentBoardProvider), 'garden');

      await tester.sendKeyEvent(LogicalKeyboardKey.keyU);
      await tester.pump();
      expect(container.read(unreadOnlyProvider), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
      await tester.pump();
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.songYan,
      );

      expect(container.read(appSettingsProvider).feedGistEnabled, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.pump();
      expect(prefs.getBool('dejavu_feed_gist_enabled'), isTrue);
      container.invalidate(appSettingsProvider);
      expect(container.read(appSettingsProvider).feedGistEnabled, isTrue);
      var first = 0, last = 0;
      container.read(readerKeyboardHandleProvider)
        ..jumpFirstFloor = () {
          first++;
        }
        ..jumpLastPage = () => last++;
      await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect((first, last), (1, 1));
      container.read(activeNavTabProvider.notifier).set(1);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      expect(container.read(appSettingsProvider).feedGistEnabled, isTrue);
      container.read(activeNavTabProvider.notifier).set(0);
      // Focus EditableText -> single-key shortcuts MUST stay silent!
      await tester.tap(find.byKey(const Key('sample_input')));
      await tester.pump();
      expect(isEditableTextFocused(), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyU);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      expect(container.read(appSettingsProvider).feedGistEnabled, isTrue);
      // State unchanged while typing in EditableText!
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.songYan,
      );
      expect(container.read(unreadOnlyProvider), isTrue);
      expect(container.read(activeParentBoardProvider), 'garden');

      // Ctrl+K opens Command Palette even from EditableText!
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('command_palette_input')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('command_palette_input')),
        '速览',
      );
      await tester.pump();
      expect(find.text('开关列表速览'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('command_palette_input')),
        '摄影',
      );
      await tester.pump();
      expect(find.text('前往 摄影 版块'), findsOneWidget);
      for (final query in ['debug', '调试', 'HUD']) {
        await tester.enterText(
          find.byKey(const Key('command_palette_input')),
          query,
        );
        await tester.pump();
        expect(find.text('打开开发者调试工作台'), findsOneWidget);
        expect(find.text('切换实时悬浮 HUD'), findsOneWidget);
      }
      // Fuzzy filter for "素宣" and execute via Enter -> switches directly to xuanPaper
      await tester.enterText(
        find.byKey(const Key('command_palette_input')),
        '素宣（',
      );
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('command_palette_input')), findsNothing);
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.xuanPaper,
      );

      // Unfocus input and press `?` (Shift + /) -> opens Shortcuts Cheatsheet modal!
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('快捷键速查'), findsOneWidget);
      Navigator.of(tester.element(find.text('快捷键速查'))).pop();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'Modal overlay blocks background single-key shortcuts and Esc closes modal before AI side pane',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'themePreference': 'paper',
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          boardCatalogProvider.overrideWithValue(
            BoardCatalog('demo', const [
              Board(id: 'news', name: '新闻'),
              Board(id: 'garden', name: '园艺'),
              Board(id: 'photo', name: '摄影'),
            ]),
          ),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.read(aiSidePaneOpenProvider.notifier).set(true);
      var modalOpen = false;
      final navKey = GlobalKey<NavigatorState>();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: navKey,
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Builder(
              builder: (context) => DejavuKeyboardShortcutsLayer(
                hasModalOverlay: () =>
                    modalOpen || (navKey.currentState?.canPop() ?? false),
                onDismissModal: () => navKey.currentState?.maybePop(),
                isCheatsheetOpen: () => modalOpen,
                onOpenCommandPalette: () {},
                onOpenShortcutsCheatsheet: () {
                  if (modalOpen) {
                    navKey.currentState?.maybePop();
                    return;
                  }
                  modalOpen = true;
                  ShortcutsCheatsheetDialog.open(context).whenComplete(() {
                    modalOpen = false;
                  });
                },
                child: const Scaffold(body: Text('Workspace')),
              ),
            ),
          ),
        ),
      );

      await container.read(appSettingsProvider.notifier).setDebugHud(true);
      container.read(hudExpandedProvider.notifier).set(true);
      // Open cheatsheet via `?` while AI pane is open.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(find.text('快捷键速查'), findsOneWidget);

      // Background single-key shortcuts (`t`, `2`) MUST NOT fire behind the modal!
      await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.pump();
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.xuanPaper,
      );
      expect(container.read(activeParentBoardProvider), 'news');

      // Pressing Esc while cheatsheet is open closes cheatsheet FIRST without closing AI pane!
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('快捷键速查'), findsNothing);
      expect(container.read(aiSidePaneOpenProvider), isTrue);

      expect(container.read(hudExpandedProvider), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(container.read(hudExpandedProvider), isFalse);
      expect(container.read(aiSidePaneOpenProvider), isTrue);
      // The following Esc now closes the AI pane.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(container.read(aiSidePaneOpenProvider), isFalse);
    },
  );

  testWidgets(
    'Desktop Esc dismisses open EditorialEffortSelector popover before closing AI side pane and blocks background shortcuts',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      SharedPreferences.setMockInitialValues(<String, Object>{
        'themePreference': 'xuanPaper',
        'llmModel': 'gpt-6.1-terra',
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          boardCatalogProvider.overrideWithValue(
            BoardCatalog('demo', const [
              Board(id: 'news', name: 'News'),
              Board(id: 'trade', name: 'Trade'),
            ]),
          ),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(aiSidePaneOpenProvider.notifier).set(true);

      var selectedEffort = LlmReasoningEffort.auto;
      var cheatsheetOpened = false;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: StatefulBuilder(
              builder: (context, setState) => DejavuKeyboardShortcutsLayer(
                onOpenCommandPalette: () {},
                onOpenShortcutsCheatsheet: () => cheatsheetOpened = true,
                child: Scaffold(
                  body: Center(
                    child: EditorialEffortSelector<LlmReasoningEffort>(
                      key: const Key('esc_test_effort_selector'),
                      selected: selectedEffort,
                      options:
                          const <EditorialEffortOption<LlmReasoningEffort>>[
                            EditorialEffortOption(
                              value: LlmReasoningEffort.auto,
                              label: '默认',
                              description: '遵循模型出厂默认',
                              speedHint: '模型自定',
                              level: EditorialEffortLevel.auto,
                            ),
                            EditorialEffortOption(
                              value: LlmReasoningEffort.high,
                              label: '深度',
                              description: '深度推理',
                              speedHint: '较慢',
                              level: EditorialEffortLevel.high,
                            ),
                          ],
                      onChanged: (next) =>
                          setState(() => selectedEffort = next),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open desktop popover.
      await tester.tap(find.byKey(const Key('esc_test_effort_selector')));
      await tester.pumpAndSettle();
      expect(find.text('仅作用于当前面板'), findsOneWidget);
      expect(EditorialEffortSelector.hasActivePopover, isTrue);

      // Single-key shortcuts (e.g. `t` theme toggle & `?` cheatsheet) stay blocked while popover is open.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.xuanPaper,
      );
      expect(cheatsheetOpened, isFalse);

      // First Esc closes ONLY the effort popover, keeping the AI side pane open!
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('仅作用于当前面板'), findsNothing);
      expect(EditorialEffortSelector.hasActivePopover, isFalse);
      expect(container.read(aiSidePaneOpenProvider), isTrue);

      // Second Esc now closes the AI side pane.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(container.read(aiSidePaneOpenProvider), isFalse);
    },
  );

  testWidgets(
    'CommandPalette omits legacy dossier command and routes AI Search command directly to AI track',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      var openedAi = false;
      final launcher = GlobalSearchLauncher()
        ..openSearch =
            ({
              String initialQuery = '',
              bool startInRemote = false,
              bool startInAi = false,
              bool? initialIncludeRemote,
              String? initialAiArtifactId,
              LocalSearchCategory initialCategory = LocalSearchCategory.all,
              String? boardId,
            }) {
              openedAi = startInAi;
            };
      final container = ProviderContainer(
        overrides: [
          globalSearchLauncherProvider.overrideWithValue(launcher),
          boardCatalogProvider.overrideWithValue(
            BoardCatalog('demo', const [Board(id: '2', name: 'Discovery')]),
          ),
          appSettingsProvider.overrideWith(
            () => AppSettingsController(
              prefs: prefs,
              initialSecretStore: MemorySecretStore(),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: const Scaffold(body: CommandPaletteDialog()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('专题（活档案与持续追踪）'), findsNothing);
      expect(find.text('AI 情报 · 日报（追平与回顾）'), findsOneWidget);
      final aiSearchCmd = find.text('AI 搜索 · 查本地知识库与全站论坛');
      await tester.ensureVisible(aiSearchCmd);
      await tester.tap(aiSearchCmd);
      await tester.pumpAndSettle();
      expect(openedAi, isTrue);
    },
  );
}
