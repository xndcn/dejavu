import 'dart:math' as math;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai_task_orchestrator.dart';
import '../reader/image_reading_widgets.dart';
import 'ai_studio_ui_bridge.dart';

const _timelineHeight = 280.0;

EditorialStepStatus _mapAiStepStatus(AiStepStatus status) => switch (status) {
  AiStepStatus.pending => EditorialStepStatus.pending,
  AiStepStatus.running => EditorialStepStatus.running,
  AiStepStatus.done => EditorialStepStatus.done,
  AiStepStatus.skipped => EditorialStepStatus.skipped,
  AiStepStatus.failed => EditorialStepStatus.failed,
};

List<EditorialLiveStep> _mapAiStepEntries(List<AiStepEntry> entries) => entries
    .map(
      (e) => EditorialLiveStep(
        id: e.id,
        title: e.title,
        status: _mapAiStepStatus(e.status),
        toolName: e.toolName,
        detail: e.detail,
        durationMs: e.durationMs,
        artifacts: e.artifacts,
        canSkip: e.canSkip,
      ),
    )
    .toList(growable: false);

/// Single adapter for the short, fractional progress indicator in tight docks.
Widget inlineAiStage(AiStageProgress stage) => aiStageCard(stage, inline: true);

Widget aiStageCard(
  AiStageProgress stage, {
  Key? key,
  bool inline = false,
  VoidCallback? onStop,
}) => EditorialStageProgressCard(
  key: key,
  inline: inline,
  title: stage.title,
  detail: stage.detail,
  stepIndex: stage.stepIndex,
  totalSteps: stage.totalSteps,
  fraction: stage.fraction,
  onStop: onStop,
);

/// Bind controls and the clock to the same task that supplied the snapshot.
Widget managedAiTrajectory(
  AiManagedTask task,
  AiTaskOrchestrator orchestrator, {
  Key? key,
  VoidCallback? onStop,
  bool externalStop = false,
  double maxTimelineHeight = _timelineHeight,
}) => liveAiTrajectory(
  key: key ?? ValueKey((task.id, task.startedAtMs)),
  ledger: task.ledger,
  progress: task.stageProgress,
  fallbackTitle: task.currentStepHeadline,
  elapsedMs: task.liveElapsedMs(DateTime.now().millisecondsSinceEpoch),
  maxTimelineHeight: maxTimelineHeight,
  onStop: externalStop ? null : onStop ?? () => orchestrator.cancel(task.id),
  onSkipTool: (tool) => orchestrator.requestSkipTool(task.id, tool),
);

/// A real tool snapshot is authoritative. A coarse progress event may arrive
/// before the first step, or after a newer tool has already started.
Widget liveAiTrajectory({
  Key? key,
  AiStepLedgerSnapshot? ledger,
  AiStageProgress? progress,
  String fallbackTitle = '正在分析整理…',
  int elapsedMs = 0,
  bool streaming = false,
  double maxTimelineHeight = _timelineHeight,
  VoidCallback? onStop,
  ValueChanged<String>? onSkipTool,
}) {
  final title = ledger.currentTitle(progress, fallbackTitle);
  final steps = ledger?.steps ?? const <AiStepEntry>[];
  return _trajectory(
    key: key,
    phase: streaming ? EditorialAiProgressPhase.streaming : liveAiPhase(ledger),
    headline: title,
    steps: steps.isNotEmpty
        ? _mapAiStepEntries(steps)
        : [
            EditorialLiveStep(
              id: 'stage_${progress?.stepIndex ?? 1}',
              title: title,
              detail: ledger.currentDetail(progress),
              status: EditorialStepStatus.running,
            ),
          ],
    elapsedMs: math.max(elapsedMs, ledger?.elapsedMs ?? 0),
    effortLabel: ledger?.effortLabel,
    onStop: onStop,
    onSkipTool: onSkipTool,
    maxTimelineHeight: maxTimelineHeight,
  );
}

/// One disclosure per archived result, including legacy summary-only records.
/// Never borrow another run's steps, timer or controls.
Widget aiTrajectoryReceipt(
  AiRunReceipt receipt, {
  Key? key,
  EdgeInsets padding = EdgeInsets.zero,
}) {
  final summary = receipt.auditSummary.trim();
  if (summary.isEmpty && receipt.steps.isEmpty && receipt.elapsedMs <= 0) {
    return const SizedBox.shrink();
  }
  final label = summary.isNotEmpty
      ? summary
      : [
          '执行轨迹',
          if (receipt.steps.isNotEmpty) '${receipt.steps.length} 步',
          if (receipt.elapsedMs > 0)
            '${(receipt.elapsedMs / 1000).toStringAsFixed(1)}s',
        ].join(' · ');
  return Padding(
    padding: padding,
    child: _trajectory(
      key: key,
      phase: EditorialAiProgressPhase.completed,
      headline: label,
      steps: _mapAiStepEntries(receipt.steps),
      elapsedMs: receipt.elapsedMs,
    ),
  );
}

Widget _trajectory({
  required Key? key,
  required EditorialAiProgressPhase phase,
  required String headline,
  required List<EditorialLiveStep> steps,
  required int elapsedMs,
  String? effortLabel,
  VoidCallback? onStop,
  ValueChanged<String>? onSkipTool,
  double maxTimelineHeight = _timelineHeight,
}) {
  final archived = phase == EditorialAiProgressPhase.completed;
  return EditorialLiveStepLedger(
    key: key,
    phase: phase,
    headline: headline,
    steps: steps,
    elapsedMs: elapsedMs,
    effortLabel: effortLabel,
    receiptSummary: archived ? headline : '',
    initiallyExpanded: archived ? false : null,
    onStop: onStop,
    onSkipTool: onSkipTool,
    thumbnailBuilder: ReadingThumbnail.new,
    wrapText: true,
    maxTimelineHeight: maxTimelineHeight,
  );
}
