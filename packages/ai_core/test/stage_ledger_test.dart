import 'package:ai_core/ai_core.dart';
import 'package:test/test.dart';

void main() {
  AiStageProgress stage(int index, {String? detail, bool done = false}) =>
      AiStageProgress(
        stepIndex: index,
        totalSteps: 3,
        fraction: done ? 1 : .3,
        title: '阶段 $index',
        detail: detail,
      );

  test(
    'repeated stages refresh in place and retain timing, not stale detail',
    () {
      final stages = AiStageLedger();
      final first = stages.report(
        stage(1, detail: '读取中'),
        elapsedMs: 10,
        effortLabel: '均衡',
      );
      final updated = stages.report(stage(1), elapsedMs: 20);
      expect(updated.steps.single.detail, isNull);
      expect(first.steps.single.detail, '读取中');
      final second = stages.report(stage(2), elapsedMs: 50);
      expect(second.steps.first.durationMs, 40);
      expect(second.steps.first.status, AiStepStatus.done);
      expect(second.activeStep?.title, '阶段 2');
      expect(stages.durationOf(second.activeStep!, 80), 30);
      final done = stages.report(stage(2, done: true), elapsedMs: 100);
      expect(done.steps.last.durationMs, 50);
      expect(done.effortLabel, '均衡');
      expect(done.completedCount, 2);
      expect(done.activeStep, isNull);
      expect(done.phase, AiRunPhase.completed);
      expect(done.steps.clear, throwsUnsupportedError);
    },
  );

  test(
    'coarse callbacks cannot finish an active tool or replace its receipt',
    () {
      final stages = AiStageLedger();
      stages.report(stage(1), elapsedMs: 0);
      final tools = AiStepLedgerController(onSnapshot: stages.accept);
      final id = tools.startStep(
        phase: AiRunPhase.tooling,
        title: '同步',
        toolName: 'forum_sync',
        canSkip: true,
      );
      final live = stages.snapshot;
      expect(stages.report(stage(2), elapsedMs: 10), same(live));
      expect(live.activeStep?.canSkip, isTrue);
      final stale = stage(1, detail: '旧详情');
      expect(live.currentTitle(stale, '回退标题'), '同步');
      expect(live.currentDetail(stale), isEmpty);
      expect(
        stages.report(stage(3), elapsedMs: 15, afterTools: true),
        same(live),
      );
      tools.updateStep(id, status: AiStepStatus.skipped, durationMs: 5);
      tools.complete(receiptSummary: '已跳过');
      final receipt = stages.snapshot;
      expect(stages.report(stage(3, done: true), elapsedMs: 20), same(receipt));
      final verify = stages.report(stage(3), elapsedMs: 30, afterTools: true);
      expect(verify.steps.first.status, AiStepStatus.skipped);
      expect(verify.steps.first.durationMs, 5);
      expect(verify.activeStep?.title, '阶段 3');
      expect(receipt.steps.length, 1);
      expect(AiStageLedger().snapshot.steps, isEmpty);
    },
  );
}
