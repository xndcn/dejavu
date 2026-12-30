import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final guarded in [true, false]) {
    testWidgets('a hidden caret handle blocks the button below: ${!guarded}', (
      tester,
    ) async {
      var sent = 0;
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  focusNode: focus,
                  selectionControls: guarded
                      ? composerSelectionControls()
                      : null,
                  decoration: const InputDecoration.collapsed(hintText: ''),
                ),
                const SizedBox(height: 4),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => sent++,
                  child: const SizedBox(width: 400, height: 40),
                ),
              ],
            ),
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();
      await tester.enterText(find.byType(TextField), '结论怎么演变的');
      await tester.pumpAndSettle();
      final editable = tester.state<EditableTextState>(
        find.byType(EditableText),
      );
      final box = editable.renderEditable;
      final caret = box.localToGlobal(
        box.getLocalRectForCaret(const TextPosition(offset: 7)).bottomCenter,
      );
      await tester.tapAt(caret + const Offset(0, 14));
      await tester.pumpAndSettle();
      expect(sent, guarded ? 1 : 0);

      // Once the reader taps the text, the handle shows and works again.
      await tester.tapAt(caret - const Offset(20, 8));
      await tester.pumpAndSettle();
      final before = sent;
      final shown = box.localToGlobal(
        box
            .getLocalRectForCaret(editable.textEditingValue.selection.extent)
            .bottomCenter,
      );
      await tester.tapAt(shown + const Offset(0, 14));
      await tester.pumpAndSettle();
      expect(sent, before);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }
}
