import 'package:dejavu/features/auth/challenge_browser.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Linux embedded challenge browser opens, reads cookies and pops',
    (tester) async {
      const channel = MethodChannel('dejavu/challenge_browser');
      final calls = <String>[];
      Map<Object?, Object?>? openArgs;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            if (call.method == 'open') {
              openArgs = call.arguments as Map<Object?, Object?>;
              return null;
            }
            if (call.method == 'cookies') {
              return <String, String>{'cf_clearance': 'token-123'};
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      ChallengeBrowserResult? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanPaper),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await openChallengeBrowser(
                      context,
                      uri: Uri.parse('https://www.4d4y.com/forum/'),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('完成人机校验'), findsOneWidget);
      expect(openArgs?['url'], 'https://www.4d4y.com/forum/');
      expect(openArgs?['top'], 56);
      expect(calls, contains('open'));

      await tester.tap(find.byKey(const Key('challenge_browser_finish')));
      await tester.pumpAndSettle();
      expect(result?.cookies['cf_clearance'], 'token-123');
      expect(calls, contains('cookies'));
      expect(calls, contains('close'));
    },
  );
}
