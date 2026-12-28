import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

MarkdownHighlightController _controller(String text) =>
    MarkdownHighlightController(
      text: text,
      inlineTokens: (text) => [
        for (final m in RegExp(r'\{:\d_\d+:\}|:lol:|:\)|:D').allMatches(text))
          TextRange(start: m.start, end: m.end),
      ],
      inlineTokenBuilder: (_, token) =>
          SizedBox(key: Key(token), width: 24, height: 24),
    );

Future<void> _pump(
  WidgetTester tester,
  MarkdownHighlightController controller,
) => tester.pumpWidget(
  MaterialApp(
    theme: ThemeData(
      extensions: const <ThemeExtension<dynamic>>[DejavuThemeTokens.xuanPaper],
    ),
    home: Scaffold(
      body: InlineTokenEditing(
        controller: controller,
        child: TextField(
          controller: controller,
          autofocus: true,
          maxLines: null,
          style: const TextStyle(fontSize: 16, height: 1.72),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('codes are drawn while the text keeps them', (tester) async {
    final controller = _controller(
      '好:lol:\n> 引 {:2_43:}\n## 题 :)\n**粗 :lol:**\n尾',
    );
    addTearDown(controller.dispose);
    await _pump(tester, controller);
    await tester.pump();
    expect(find.byKey(const Key(':lol:')), findsNWidgets(2));
    expect(find.byKey(const Key('{:2_43:}')), findsOneWidget);
    expect(find.byKey(const Key(':)')), findsOneWidget);

    // Every character keeps its offset, so the caret and selection line up.
    final editable = tester.state<EditableTextState>(find.byType(EditableText));
    expect(
      editable.renderEditable.text!.toPlainText(includePlaceholders: true),
      hasLength(controller.text.length),
    );
    expect(tester.takeException(), isNull);

    controller.showInlineTokens = false;
    await tester.pump();
    expect(find.byKey(const Key(':lol:')), findsNothing);
    controller.showInlineTokens = true;
    await tester.pump();
    expect(find.byKey(const Key(':lol:')), findsNWidgets(2));
  });

  testWidgets('the caret stays full height beside a drawn code', (
    tester,
  ) async {
    final controller = _controller(':lol::lol:后');
    addTearDown(controller.dispose);
    await _pump(tester, controller);
    final render = tester
        .state<EditableTextState>(find.byType(EditableText))
        .renderEditable;
    Rect caret(int offset) =>
        render.getLocalRectForCaret(TextPosition(offset: offset));
    for (final offset in [0, 5, 10, 11]) {
      expect(caret(offset).height, greaterThan(14), reason: '$offset');
    }
    expect(caret(5).left - caret(0).left, closeTo(24, 1));
    expect(caret(10).left - caret(5).left, closeTo(24, 1));
  });

  testWidgets('keys step over and delete a drawn code as one character', (
    tester,
  ) async {
    final controller = _controller('a:lol:b');
    addTearDown(controller.dispose);
    await _pump(tester, controller);
    await tester.pump();
    controller.selection = const TextSelection.collapsed(offset: 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(controller.selection.baseOffset, 6);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(controller.selection.baseOffset, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    expect(controller.text, 'ab');
    controller.insertText('{:2_43:}');
    expect(controller.text, 'a{:2_43:}b');
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    expect(controller.text, 'ab');
    expect(controller.selection.baseOffset, 1);
  });

  testWidgets('a soft keyboard deleting one character removes the code', (
    tester,
  ) async {
    final controller = _controller('a:lol:');
    addTearDown(controller.dispose);
    await _pump(tester, controller);
    await tester.showKeyboard(find.byType(TextField));
    controller.selection = const TextSelection.collapsed(offset: 6);
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'a:lol',
        selection: TextSelection.collapsed(offset: 5),
      ),
    );
    await tester.pump();
    expect(controller.text, 'a');
    // The keyboard is told, or its next edit would bring the rest back.
    expect(tester.testTextInput.editingState!['text'], 'a');
  });

  /// Types like a keyboard: at the caret, one character at a time.
  Future<void> type(
    WidgetTester tester,
    MarkdownHighlightController controller,
    String text,
  ) async {
    for (final char in text.characters) {
      final at = controller.selection.start;
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: controller.text.replaceRange(at, at, char),
          selection: TextSelection.collapsed(offset: at + char.length),
        ),
      );
      await tester.pump();
    }
  }

  testWidgets('typing in front of a letter or bracket keeps the caret', (
    tester,
  ) async {
    final controller = _controller('NoteDetails (注)');
    addTearDown(controller.dispose);
    await _pump(tester, controller);
    await tester.showKeyboard(find.byType(TextField));
    controller.selection = const TextSelection.collapsed(offset: 4);
    await type(tester, controller, ':');
    expect(find.byKey(const Key(':D')), findsNothing);
    await type(tester, controller, ' ');
    expect(controller.text, 'Note: Details (注)');
    controller.selection = const TextSelection.collapsed(offset: 16);
    await type(tester, controller, ':a');
    expect(controller.text, 'Note: Details (注:a)');

    // Left as it is, the code turns into its picture.
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    expect(controller.text, 'Note: Details (注:)');
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pump();
    expect(find.byKey(const Key(':)')), findsOneWidget);
  });

  for (final code in [':lol:', ':)']) {
    testWidgets('pointers reach both sides of $code', (tester) async {
      final controller = _controller('甲$code');
      addTearDown(controller.dispose);
      await _pump(tester, controller);
      await tester.pump();
      final end = controller.text.length;
      final picture = tester.getRect(find.byKey(Key(code)));
      final left = picture.centerLeft + const Offset(5, 0);
      final right = picture.centerRight - const Offset(5, 0);
      for (final from in [0, 1, end]) {
        for (final (at, offset) in [(right, end), (left, 1)]) {
          controller.selection = TextSelection.collapsed(offset: from);
          await tester.tapAt(at, kind: PointerDeviceKind.mouse);
          await tester.pump(const Duration(milliseconds: 500));
          expect(controller.selection.baseOffset, offset, reason: '$from');
        }
      }

      // Dragging across the right half does not flicker.
      final line = tester.getTopLeft(find.byType(EditableText));
      final drag = await tester.startGesture(
        Offset(line.dx + 1, picture.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 50));
      for (var x = picture.center.dx + 2; x < picture.right - 1; x += 2) {
        await drag.moveTo(Offset(x, picture.center.dy));
        await tester.pump();
        expect(controller.selection.end, end, reason: '$x');
      }
      await drag.up();
      await tester.pump(const Duration(milliseconds: 500));
      expect(controller.selection.textInside(controller.text), '甲$code');

      // A double click takes the picture, not a part of its code.
      await tester.tapAt(left, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(left, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 500));
      expect(controller.selection.textInside(controller.text), code);

      controller.selection = TextSelection.collapsed(offset: end);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      expect(controller.selection.baseOffset, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      expect(controller.selection.baseOffset, end);
    });
  }

  testWidgets('undo and redo bring back exactly what was typed', (
    tester,
  ) async {
    final controller = _controller('');
    addTearDown(controller.dispose);
    await _pump(tester, controller);
    await tester.showKeyboard(find.byType(TextField));
    controller.selection = const TextSelection.collapsed(offset: 0);
    await tester.pump(const Duration(milliseconds: 600));
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    await type(tester, controller, '价格:');
    await tester.pump(const Duration(milliseconds: 600));
    await type(tester, controller, 'Dell');
    await tester.pump(const Duration(milliseconds: 600));
    await press(LogicalKeyboardKey.keyZ);
    expect(controller.text, '价格:');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await press(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(controller.text, '价格:Dell');
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('a keyboard marking the last letter keeps the picture', (
    tester,
  ) async {
    final controller = _controller('好:D');
    addTearDown(controller.dispose);
    await _pump(tester, controller);
    controller.value = const TextEditingValue(
      text: '好:D',
      selection: TextSelection.collapsed(offset: 3),
      composing: TextRange(start: 2, end: 3),
    );
    await tester.pump();
    expect(find.byKey(const Key(':D')), findsOneWidget);
  });

  test('composing text is left alone', () {
    final controller = _controller('');
    addTearDown(controller.dispose);
    const composing = TextEditingValue(
      text: ':lol:',
      selection: TextSelection.collapsed(offset: 4),
      composing: TextRange(start: 1, end: 4),
    );
    controller.value = composing;
    expect(controller.value, composing);
  });

  test('inserting and deleting from a panel', () {
    final controller = _controller('');
    addTearDown(controller.dispose);
    controller
      ..insertText(':lol:')
      ..insertText('👍🏻')
      ..deleteBackward();
    expect(controller.text, ':lol:');
    controller.deleteBackward();
    expect(controller.text, '');
    controller.deleteBackward();
    expect(controller.text, '');
    controller
      ..text = '甲乙丙'
      ..selection = const TextSelection(baseOffset: 1, extentOffset: 2)
      ..insertText(':)');
    expect(controller.text, '甲:)丙');
    expect(controller.selection.baseOffset, 3);
    controller
      ..selection = const TextSelection(baseOffset: 0, extentOffset: 3)
      ..deleteBackward();
    expect(controller.text, '丙');
  });
}
