import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu/features/ai_studio/ai_trajectory.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('features cannot build parallel ledger or stage adapters', () {
    final constructors = RegExp(
      r'\b(EditorialLiveStepLedger|EditorialLiveStep|EditorialStageProgressCard)\s*\(',
    );
    final sources = Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>();
    expect([
      for (final file in sources)
        if (file.path.endsWith('.dart') &&
            !file.path.endsWith('/ai_studio/ai_trajectory.dart') &&
            constructors.hasMatch(file.readAsStringSync()))
          file.path,
    ], isEmpty);
  });

  const stage = AiStageProgress(
    stepIndex: 1,
    totalSteps: 2,
    fraction: .1,
    title: '开始准备',
    detail: '正在读取缓存',
  );
  const detail = '正在核对版块里新回复的楼层、原帖与引用，内容较长时窄屏也要完整显示这一行的最后几个字';
  const tool = AiStepEntry(
    id: 'tool',
    phase: AiRunPhase.tooling,
    title: '核验工具的当前步骤',
    detail: detail,
    status: AiStepStatus.running,
    toolName: 'forum_sync',
    canSkip: true,
  );
  const previous = AiStepEntry(
    id: 'prev',
    phase: AiRunPhase.tooling,
    title: '先前检索',
    status: AiStepStatus.skipped,
    durationMs: 123,
    artifacts: ['原帖'],
  );
  for (final mobile in [true, false]) {
    testWidgets(
      'shared live and archived trajectory on ${mobile ? "Android" : "Linux"}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = mobile
            ? const Size(320, 800)
            : const Size(1280, 720);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        Future<void> show(Widget child) async {
          await tester.pumpWidget(
            MaterialApp(
              theme:
                  DejavuThemeFactory.materialTheme(
                    mobile
                        ? DejavuThemeTokens.xuanQi
                        : DejavuThemeTokens.xuanPaper,
                  ).copyWith(
                    platform: mobile
                        ? TargetPlatform.android
                        : TargetPlatform.linux,
                  ),
              home: MediaQuery(
                data: MediaQueryData(
                  textScaler: TextScaler.linear(mobile ? 1.5 : 1),
                  disableAnimations: true,
                ),
                child: Scaffold(body: SingleChildScrollView(child: child)),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
        }

        final header = find.byKey(const Key('editorial_step_ledger_header'));
        final timeline = find.byKey(
          const Key('editorial_step_ledger_timeline'),
        );
        final stop = find.byKey(const Key('editorial_step_ledger_stop'));
        final skip = find.byKey(const Key('editorial_step_skip_forum_sync'));
        await show(
          liveAiTrajectory(ledger: AiStepLedgerSnapshot.empty, progress: stage),
        );
        expect(find.text(stage.title), findsOneWidget);
        expect(find.text(stage.detail!), findsOneWidget);
        expect(timeline, findsNothing);
        var stopped = false;
        String? skipped;
        Future<void> live(AiRunPhase phase) => show(
          liveAiTrajectory(
            ledger: AiStepLedgerSnapshot(
              phase: phase,
              steps: const [previous, tool],
              elapsedMs: 5000,
              effortLabel: '均衡',
            ),
            elapsedMs: 100,
            progress: stage,
            onStop: () => stopped = true,
            onSkipTool: (name) => skipped = name,
          ),
        );
        await live(AiRunPhase.tooling);
        expect(find.text(stage.detail!), findsNothing);
        expect(find.text(detail), findsOneWidget);
        expect(
          tester
              .renderObject<RenderParagraph>(find.text(detail))
              .didExceedMaxLines,
          isFalse,
        );
        final ledger = tester.widget<EditorialLiveStepLedger>(
          find.byType(EditorialLiveStepLedger),
        );
        expect(ledger.elapsedMs, 5000);
        expect(ledger.effortLabel, '均衡');
        expect(ledger.steps.first.artifacts, ['原帖']);
        expect(ledger.steps.first.durationMs, 123);
        expect(ledger.steps.first.status, EditorialStepStatus.skipped);
        expect(ledger.thumbnailBuilder, isNotNull);
        await tester.tap(skip);
        expect(skipped, 'forum_sync');
        await live(AiRunPhase.streaming);
        expect(timeline, findsNothing);
        expect(skip, findsOneWidget);
        await tester.tap(header);
        await tester.pump();
        expect(timeline, findsOneWidget);
        await live(AiRunPhase.tooling);
        await live(AiRunPhase.streaming);
        expect(timeline, findsOneWidget);
        await tester.tap(stop);
        expect(stopped, isTrue);
        final turn = ArtifactQaTurn.fromJson(
          ArtifactQaTurn(
            id: 'x',
            question: '问题',
            answerMd: '回答',
            steps: [
              previous,
              tool.copyWith(status: AiStepStatus.done),
            ],
            elapsedMs: 5000,
          ).toJson(),
        );
        await show(aiTrajectoryReceipt(turn));
        expect(header, findsOneWidget);
        expect(timeline, findsNothing);
        expect(stop, findsNothing);
        expect(find.textContaining('2 步'), findsOneWidget);
        await tester.tap(header);
        await tester.pump();
        expect(find.text(detail), findsOneWidget);
        expect(find.text(previous.title), findsOneWidget);
        expect(skip, findsNothing);
        expect(tester.takeException(), isNull);
        await show(
          aiTrajectoryReceipt(
            const ArtifactQaTurn(
              id: 'y',
              question: '',
              answerMd: '',
              auditSummary: '旧版回执',
            ),
          ),
        );
        expect(find.text('旧版回执'), findsOneWidget);
        expect(tester.widget<InkWell>(header).onTap, isNull);
        await show(
          aiTrajectoryReceipt(
            const ArtifactQaTurn(id: 'z', question: '', answerMd: ''),
          ),
        );
        expect(header, findsNothing);
      },
    );
  }
}
