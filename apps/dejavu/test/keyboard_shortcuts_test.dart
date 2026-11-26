import 'package:dejavu/core/keyboard_shortcuts.dart';
import 'package:dejavu/core/providers.dart';
import 'package:dejavu/core/settings_state.dart';
import 'package:dejavu/features/command_palette/command_palette_dialog.dart';
import 'package:dejavu/features/command_palette/shortcuts_cheatsheet_dialog.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
            theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.paper),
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
      expect(container.read(activeParentBoardProvider), '6');

      await tester.sendKeyEvent(LogicalKeyboardKey.keyU);
      await tester.pump();
      expect(container.read(unreadOnlyProvider), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
      await tester.pump();
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.obsidian,
      );

      // Focus EditableText -> single-key shortcuts MUST stay silent!
      await tester.tap(find.byKey(const Key('sample_input')));
      await tester.pump();
      expect(isEditableTextFocused(), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyU);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.pump();

      // State unchanged while typing in EditableText!
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.obsidian,
      );
      expect(container.read(unreadOnlyProvider), isTrue);
      expect(container.read(activeParentBoardProvider), '6');

      // Ctrl+K opens Command Palette even from EditableText!
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('command_palette_input')), findsOneWidget);

      // Fuzzy filter for "Paper" and execute via Enter -> toggles back to paper
      await tester.enterText(
        find.byKey(const Key('command_palette_input')),
        'paper',
      );
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('command_palette_input')), findsNothing);
      expect(
        container.read(appSettingsProvider).themePreference,
        DejavuThemePreference.paper,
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
}
