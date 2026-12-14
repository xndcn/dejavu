import 'dart:convert';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/core/debug/debug_hub.dart';
import 'package:dejavu/core/debug/regression_export.dart';
import 'package:dejavu/features/debug/debug_ai_run_inspector.dart';
import 'package:dejavu/features/debug/debug_regression_sheet.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../../tool/eval_driver.dart' as driver;
import '../tool/simulated_forum/simulated_forum.dart';

void main() {
  final snapshot = driver.syntheticForum([]);
  final now = snapshot.lastInstant;
  final run = AiRunTrace(
    runId: 'testing',
    feature: 'threadSummary',
    title: '单帖总结 #9101',
    status: 'completed',
    startedAt: now,
    spans: [
      AiTraceSpan(
        id: 'read',
        kind: AiTraceSpanKind.toolCall,
        name: 'sh',
        startedAt: now,
        inputJson: '{"command":"cat /threads/9101/posts.md"}',
        outputJson: 'Cookie: fixture-cookie',
        metrics: const {'apiKey': 'fixture-secret'},
      ),
    ],
    finalOutputPreview: 'fixture-credential 样本701',
  );
  final hub = DebugHub()..configuredSecret = 'fixture-credential';

  test(
    'private writer preserves only touched data and both modes replay without credentials',
    () async {
      final tmp = await Directory.systemTemp.createTemp('dejavu-case-');
      addTearDown(() => tmp.delete(recursive: true));
      final probes = <Map<String, dynamic>>[];
      await SimulatedForum.run(
        (w) async {
          final export = RegressionExporter(w.repository, hub, root: tmp);
          final calls = w.remote.calls.length;
          for (final scrub in [true, false]) {
            final out = await export.save(
              run,
              note: '应标明改变决定 fixture-credential',
              scrub: scrub,
            );
            expect(w.remote.calls.length, calls);
            final meta = await ForumSnapshot.read(
              File('${out.path}/forum.snapshot.json.gz'),
            );
            final only = meta.at(now).values.single;
            expect(only.posts, hasLength(4));
            expect(only.summary.id == '9101', !scrub);
            final serialized =
                (await out
                        .list()
                        .where((e) => e is File)
                        .cast<File>()
                        .asyncMap(
                          (f) async => f.path.endsWith('.gz')
                              ? utf8.decode(gzip.decode(await f.readAsBytes()))
                              : f.readAsString(),
                        )
                        .toList())
                    .join('\n');
            for (final secret in [
              'fixture-credential',
              'fixture-cookie',
              'fixture-secret',
              'rawHtml',
              'Q17 报价',
            ]) {
              expect(serialized, isNot(contains(secret)));
            }
            expect(serialized.contains('样本701'), !scrub);
            expect(serialized.contains('四盘位'), !scrub);
            final spec =
                jsonDecode(await File('${out.path}/case.yaml').readAsString())
                    as Map<String, dynamic>;
            expect(spec['workflow'], 'summary');
            expect(spec['tier'], 'private');
            expect(spec['expect'], contains('应标明改变决定'));
            final probe =
                jsonDecode(await File('${out.path}/probe.json').readAsString())
                    as Map<String, dynamic>;
            probe['steps'] = [
              ...(probe['steps'] as List),
              {
                'sql': {
                  'query':
                      'SELECT * FROM v_reading_log WHERE active_seconds=144',
                  'rows': 1,
                },
              },
              {
                'sql': {'query': 'SELECT * FROM v_favorites', 'rows': 1},
              },
              {
                'sql': {'query': 'SELECT * FROM v_notes', 'rows': 1},
              },
              {
                'sql': {'query': 'SELECT * FROM v_highlights', 'rows': 1},
              },
            ];
            probes.add(probe);
          }
          final earlier = AiRunTrace(
            runId: 'early',
            title: '单帖总结 #9101',
            feature: 'threadSummary',
            startedAt: now.subtract(const Duration(hours: 3)),
          );
          final early = await export.save(earlier, note: '', scrub: false);
          expect(
            (await ForumSnapshot.read(
              File('${early.path}/forum.snapshot.json.gz'),
            )).at(now).values.single.posts,
            hasLength(3),
          );
          final probe = AiRunTrace(
            runId: 'single',
            title: '单楼',
            feature: 'debugProbe',
            startedAt: now,
            spans: [
              AiTraceSpan(
                id: 'one',
                kind: AiTraceSpanKind.toolCall,
                name: 'sql',
                startedAt: now,
                outputJson: '{"post_id":"9101102"}',
              ),
            ],
          );
          final one = await export.save(probe, note: '', scrub: false);
          expect(
            (await ForumSnapshot.read(
              File('${one.path}/forum.snapshot.json.gz'),
            )).at(now).values.single.posts.single.floor,
            3,
          );
          final blank = AiRunTrace(
            runId: 'empty',
            title: '无材料',
            feature: 'debugProbe',
            startedAt: now,
          );
          await expectLater(
            export.save(blank, note: '', scrub: true),
            throwsFormatException,
          );
          expect(await tmp.list().length, 4);
        },
        snapshot: snapshot,
        persona: const PersonaSeed({
          'reads': [
            {'tid': '9101', 'activeSeconds': 144, 'floor': 1},
            {'tid': '9102', 'activeSeconds': 32},
          ],
          'favorites': ['9101', '9102'],
          'notes': [
            {
              'tid': '9101',
              'floor': 1,
              'text': 'fixture-credential',
              'highlights': ['四盘位'],
            },
          ],
        }),
      );
      for (final probe in probes) {
        final b = await driver.runTrial(probe, logDir: tmp.path);
        expect((b['codeChecks'] as Map).values, everyElement(true));
        expect(b['remoteCalls'], isEmpty);
        expect(b['llmEvents'], isEmpty);
      }
    },
  );

  testWidgets(
    'Run inspector opens a local-only, scrubbed-by-default export sheet',
    (tester) async {
      final db = DejavuDatabase(NativeDatabase.memory());
      final remote = SimulatedRemote(snapshot);
      final scheduler = RequestScheduler();
      final repo = ForumRepository(
        adapter: remote,
        db: db,
        scheduler: scheduler,
      );
      addTearDown(() async {
        scheduler.close();
        await remote.close();
        await db.close();
      });
      await tester.binding.setSurfaceSize(const Size(320, 920));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            regressionExporterProvider.overrideWithValue(
              RegressionExporter(repo, hub),
            ),
          ],
          child: MaterialApp(
            theme: DejavuThemeFactory.materialTheme(
              DejavuThemeTokens.xuanPaper,
            ),
            home: Scaffold(
              body: SingleChildScrollView(child: AiRunTimelineBody(run: run)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final export = find.text('导出评测用例');
      await tester.ensureVisible(export);
      await tester.tap(export);
      await tester.pumpAndSettle();
      expect(find.text('保存用例'), findsOneWidget);
      expect(
        tester.widget<EditorialSwitch>(find.byType(EditorialSwitch)).value,
        true,
      );
      await tester.enterText(find.byType(TextField).first, '保留原楼');
      await tester.tap(find.byType(EditorialSwitch));
      await tester.pumpAndSettle();
      expect(find.textContaining('包含缓存原文'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('保存用例'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
