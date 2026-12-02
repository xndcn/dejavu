import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Dejavu Material theme and wordmark render cleanly', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
        home: const Scaffold(body: Center(child: Text('DÉJÀ VU'))),
      ),
    );
    expect(find.text('DÉJÀ VU'), findsOneWidget);
  });
}
