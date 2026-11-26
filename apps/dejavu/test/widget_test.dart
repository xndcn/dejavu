import 'package:dejavu/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders Dejavu bootstrap placeholder', (tester) async {
    await tester.pumpWidget(const DejavuPlaceholderApp());
    expect(find.text('DÉJÀ VU'), findsOneWidget);
  });
}
