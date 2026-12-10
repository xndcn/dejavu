import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';

import '../features/ai_studio/forum_agent_context.dart';
import '../features/ai_studio/forum_intelligence_source.dart';
import '../features/ai_studio/streaming_markdown.dart';
import '../features/reader/thread_reader_pane.dart';
import 'ai_background_service.dart';
import 'providers.dart';
import 'settings_state.dart';

/// All 9 supported Dejavu AI workflows managed by [AiTaskOrchestrator].
enum AiTaskKind {
  dailyDelta,
  dailyHistorical,
  dossierCreate,
  dossierRefresh,
  artifactQa,
  globalQa,
  threadSummary,
  threadQa,
  threadFollowups,
  memberProfile,
  memberProfileQa;

  bool get isIntelligenceHubTask => switch (this) {
    AiTaskKind.dailyDelta ||
    AiTaskKind.dailyHistorical ||
    AiTaskKind.dossierCreate ||
    AiTaskKind.dossierRefresh ||
    AiTaskKind.artifactQa ||
    AiTaskKind.globalQa => true,
    _ => false,
  };

  bool get isDailyTask =>
      this == AiTaskKind.dailyDelta || this == AiTaskKind.dailyHistorical;

  bool get isDossierTask =>
      this == AiTaskKind.dossierCreate || this == AiTaskKind.dossierRefresh;

  bool get isThreadTask => switch (this) {
    AiTaskKind.threadSummary ||
    AiTaskKind.threadQa ||
    AiTaskKind.threadFollowups => true,
    _ => false,
  };

  bool get isMemberProfileTask =>
      this == AiTaskKind.memberProfile || this == AiTaskKind.memberProfileQa;
}

/// Lifecycle state of an [AiManagedTask].
enum AiTaskStatus {
  running,
  completed,
  failed,
  cancelled,
  interrupted;

  bool get isRunning => this == AiTaskStatus.running;
  bool get isTerminal => !isRunning;
}

/// Logical destination to navigate back to a task's source surface.
@immutable
final class AiTaskTargetRoute {
  const AiTaskTargetRoute({
    this.dateKey,
    this.dossierId,
    this.threadId,
    this.boardId,
    this.threadTitle,
    this.openQaTab = false,
    this.summaryMode,
    this.focusedPostId,
    this.focusedFloor,
    this.userId,
    this.username,
  });

  final String? dateKey;
  final String? dossierId;
  final String? threadId;
  final String? boardId;
  final String? threadTitle;
  final bool openQaTab;
  final SummaryMode? summaryMode;
  final String? focusedPostId;
  final int? focusedFloor;
  final String? userId;
  final String? username;

  Map<String, Object?> toJson() => <String, Object?>{
    if (dateKey != null) 'dateKey': dateKey,
    if (dossierId != null) 'dossierId': dossierId,
    if (threadId != null) 'threadId': threadId,
    if (boardId != null) 'boardId': boardId,
    if (threadTitle != null) 'threadTitle': threadTitle,
    if (openQaTab) 'openQaTab': openQaTab,
    if (summaryMode != null) 'summaryMode': summaryMode!.name,
    if (focusedPostId != null) 'focusedPostId': focusedPostId,
    if (focusedFloor != null) 'focusedFloor': focusedFloor,
    if (userId != null) 'userId': userId,
    if (username != null) 'username': username,
  };

  factory AiTaskTargetRoute.fromJson(Map<String, dynamic> json) {
    final modeName = json['summaryMode']?.toString();
    SummaryMode? mode;
    if (modeName != null && modeName.isNotEmpty) {
      mode = SummaryMode(modeName);
    }
    return AiTaskTargetRoute(
      dateKey: json['dateKey'] as String?,
      dossierId: json['dossierId'] as String?,
      threadId: json['threadId'] as String?,
      boardId: json['boardId'] as String?,
      threadTitle: json['threadTitle'] as String?,
      openQaTab: json['openQaTab'] == true,
      summaryMode: mode,
      focusedPostId: json['focusedPostId'] as String?,
      focusedFloor: (json['focusedFloor'] as num?)?.toInt(),
      userId: json['userId'] as String?,
      username: json['username'] as String?,
    );
  }
}

/// Optional replay descriptor saved in lightweight interrupted-task drafts so
/// users can one-tap re-run after an extreme OS background kill.
@immutable
final class AiTaskReplayPayload {
  const AiTaskReplayPayload({
    this.dateKey,
    this.dossierId,
    this.dossierTitle,
    this.dossierBrief,
    this.dossierPinned = false,
    this.boardScopeIds,
    this.question,
    this.threadId,
    this.threadTitle,
    this.boardId,
    this.summaryMode,
    this.forceRegenerate = false,
    this.effort = LlmReasoningEffort.auto,
    this.userId,
    this.username,
  });

  final String? dateKey;
  final String? dossierId;
  final String? dossierTitle;
  final String? dossierBrief;
  final bool dossierPinned;
  final List<String>? boardScopeIds;
  final String? question;
  final String? threadId;
  final String? threadTitle;
  final String? boardId;
  final SummaryMode? summaryMode;
  final bool forceRegenerate;
  final LlmReasoningEffort effort;
  final String? userId;
  final String? username;

  Map<String, Object?> toJson() => <String, Object?>{
    if (dateKey != null) 'dateKey': dateKey,
    if (dossierId != null) 'dossierId': dossierId,
    if (dossierTitle != null) 'dossierTitle': dossierTitle,
    if (dossierBrief != null) 'dossierBrief': dossierBrief,
    if (dossierPinned) 'dossierPinned': dossierPinned,
    if (boardScopeIds != null) 'boardScopeIds': boardScopeIds,
    if (question != null) 'question': question,
    if (threadId != null) 'threadId': threadId,
    if (threadTitle != null) 'threadTitle': threadTitle,
    if (boardId != null) 'boardId': boardId,
    if (summaryMode != null) 'summaryMode': summaryMode!.name,
    if (forceRegenerate) 'forceRegenerate': forceRegenerate,
    'effort': effort.name,
    if (userId != null) 'userId': userId,
    if (username != null) 'username': username,
  };

  factory AiTaskReplayPayload.fromJson(Map<String, dynamic> json) {
    final modeName = json['summaryMode']?.toString();
    final effortName = json['effort']?.toString();
    return AiTaskReplayPayload(
      dateKey: json['dateKey'] as String?,
      dossierId: json['dossierId'] as String?,
      dossierTitle: json['dossierTitle'] as String?,
      dossierBrief: json['dossierBrief'] as String?,
      dossierPinned: json['dossierPinned'] == true,
      boardScopeIds: (json['boardScopeIds'] as List<Object?>?)
          ?.map((e) => e.toString())
          .toList(),
      question: json['question'] as String?,
      threadId: json['threadId'] as String?,
      threadTitle: json['threadTitle'] as String?,
      boardId: json['boardId'] as String?,
      summaryMode: modeName != null && modeName.isNotEmpty
          ? SummaryMode(modeName)
          : null,
      forceRegenerate: json['forceRegenerate'] == true,
      effort: LlmReasoningEffort.values.firstWhere(
        (e) => e.name == effortName,
        orElse: () => LlmReasoningEffort.auto,
      ),
      userId: json['userId'] as String?,
      username: json['username'] as String?,
    );
  }
}

/// Immutable snapshot of a single managed AI task.
@immutable
final class AiManagedTask {
  const AiManagedTask({
    required this.id,
    required this.kind,
    required this.title,
    required this.shortTitle,
    required this.targetRoute,
    required this.status,
    required this.startedAtMs,
    required this.updatedAtMs,
    this.elapsedMs = 0,
    this.ledger,
    this.stageProgress,
    this.streamedText = '',
    this.skippedTools = const <String>{},
    this.unreadCompleted = false,
    this.error,
    this.outputLimitError,
    this.budgetExceeded = false,
    this.retryFullSummary = false,
    this.activeQuestion = '',
    this.focusedPostId,
    this.focusedFloor,
    this.effort = LlmReasoningEffort.auto,
    this.resultArtifact,
    this.resultSummary,
    this.resultSession,
    this.resultUsage,
    this.resultPostIdsBySequence = const <int, String>{},
    this.resultPostsById = const <String, Post>{},
    this.replayPayload,
  });

  final String id;
  final AiTaskKind kind;
  final String title;
  final String shortTitle;
  final AiTaskTargetRoute targetRoute;
  final AiTaskStatus status;
  final int startedAtMs;
  final int updatedAtMs;
  final int elapsedMs;
  final AiStepLedgerSnapshot? ledger;
  final AiStageProgress? stageProgress;
  final String streamedText;
  final Set<String> skippedTools;
  final bool unreadCompleted;
  final Object? error;
  final LlmOutputLimitException? outputLimitError;
  final bool budgetExceeded;
  final bool retryFullSummary;
  final String activeQuestion;
  final String? focusedPostId;
  final int? focusedFloor;
  final LlmReasoningEffort effort;
  final LivingArtifact? resultArtifact;
  final StoredSummary? resultSummary;
  final StoredThreadQaSession? resultSession;
  final LlmUsage? resultUsage;
  final Map<int, String> resultPostIdsBySequence;
  final Map<String, Post> resultPostsById;
  final AiTaskReplayPayload? replayPayload;

  bool get isRunning => status == AiTaskStatus.running;
  bool get isCompleted => status == AiTaskStatus.completed;
  bool get isFailed => status == AiTaskStatus.failed;
  bool get isCancelled => status == AiTaskStatus.cancelled;
  bool get isInterrupted => status == AiTaskStatus.interrupted;

  /// Compact step ratio such as `7/21` or `2/3` when available.
  String get stepRatioLabel {
    final l = ledger;
    if (l != null && l.steps.length > 1) {
      final active = l.activeStep != null ? 1 : 0;
      final current = (l.completedCount + active).clamp(1, l.steps.length);
      return '$current/${l.steps.length}';
    }
    final p = stageProgress;
    if (p != null && p.totalSteps > 1) {
      return '${p.stepIndex}/${p.totalSteps}';
    }
    return '';
  }

  /// Concise current step headline for pills, cards, and notifications.
  String get currentStepHeadline {
    final l = ledger;
    if (l != null) {
      final running = l.activeStep;
      if (running != null && running.title.trim().isNotEmpty) {
        return running.title.trim();
      }
      if (l.headline != null && l.headline!.trim().isNotEmpty) {
        return l.headline!.trim();
      }
    }
    final p = stageProgress;
    if (p != null && p.title.trim().isNotEmpty) {
      return p.title.trim();
    }
    return switch (kind) {
      AiTaskKind.dailyDelta => '正在采集此刻新增量…',
      AiTaskKind.dailyHistorical => '正在编撰该日社区日报…',
      AiTaskKind.dossierCreate => '正在跨帖调研专题…',
      AiTaskKind.dossierRefresh => '正在检查专题新进展…',
      AiTaskKind.artifactQa || AiTaskKind.globalQa => '正在检索核验回答…',
      AiTaskKind.threadSummary => '正在整理全帖脉络…',
      AiTaskKind.threadQa => '正在整理追问回答…',
      AiTaskKind.threadFollowups => '正在刷新推荐追问…',
      AiTaskKind.memberProfile => '正在统计本地发言与撰写人物志…',
      AiTaskKind.memberProfileQa => '正在检索成员发言并核验回答…',
    };
  }

  String get currentStepDetail {
    final l = ledger;
    if (l != null) {
      final running = l.activeStep;
      if (running?.detail != null && running!.detail!.trim().isNotEmpty) {
        return running.detail!.trim();
      }
    }
    final p = stageProgress;
    if (p != null && (p.detail?.trim().isNotEmpty ?? false)) {
      return p.detail!.trim();
    }
    return '';
  }

  String get errorText {
    final err = error;
    if (err == null) return '';
    if (err is LlmException) return err.message;
    return err.toString();
  }

  int liveElapsedMs(int nowMs) {
    if (!isRunning) return elapsedMs;
    final fromClock = (nowMs - startedAtMs).clamp(0, 86400000);
    final fromLedger = ledger?.elapsedMs ?? 0;
    return fromClock > fromLedger ? fromClock : fromLedger;
  }

  AiManagedTask copyWith({
    String? title,
    String? shortTitle,
    AiTaskTargetRoute? targetRoute,
    AiTaskStatus? status,
    int? updatedAtMs,
    int? elapsedMs,
    AiStepLedgerSnapshot? ledger,
    bool clearLedger = false,
    AiStageProgress? stageProgress,
    bool clearStageProgress = false,
    String? streamedText,
    Set<String>? skippedTools,
    bool? unreadCompleted,
    Object? error,
    bool clearError = false,
    LlmOutputLimitException? outputLimitError,
    bool clearOutputLimitError = false,
    bool? budgetExceeded,
    bool? retryFullSummary,
    String? activeQuestion,
    String? focusedPostId,
    int? focusedFloor,
    LlmReasoningEffort? effort,
    LivingArtifact? resultArtifact,
    StoredSummary? resultSummary,
    StoredThreadQaSession? resultSession,
    LlmUsage? resultUsage,
    Map<int, String>? resultPostIdsBySequence,
    Map<String, Post>? resultPostsById,
    AiTaskReplayPayload? replayPayload,
  }) => AiManagedTask(
    id: id,
    kind: kind,
    title: title ?? this.title,
    shortTitle: shortTitle ?? this.shortTitle,
    targetRoute: targetRoute ?? this.targetRoute,
    status: status ?? this.status,
    startedAtMs: startedAtMs,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    elapsedMs: elapsedMs ?? this.elapsedMs,
    ledger: clearLedger ? null : (ledger ?? this.ledger),
    stageProgress: clearStageProgress
        ? null
        : (stageProgress ?? this.stageProgress),
    streamedText: streamedText ?? this.streamedText,
    skippedTools: skippedTools ?? this.skippedTools,
    unreadCompleted: unreadCompleted ?? this.unreadCompleted,
    error: clearError ? null : (error ?? this.error),
    outputLimitError: clearOutputLimitError
        ? null
        : (outputLimitError ?? this.outputLimitError),
    budgetExceeded: budgetExceeded ?? this.budgetExceeded,
    retryFullSummary: retryFullSummary ?? this.retryFullSummary,
    activeQuestion: activeQuestion ?? this.activeQuestion,
    focusedPostId: focusedPostId ?? this.focusedPostId,
    focusedFloor: focusedFloor ?? this.focusedFloor,
    effort: effort ?? this.effort,
    resultArtifact: resultArtifact ?? this.resultArtifact,
    resultSummary: resultSummary ?? this.resultSummary,
    resultSession: resultSession ?? this.resultSession,
    resultUsage: resultUsage ?? this.resultUsage,
    resultPostIdsBySequence:
        resultPostIdsBySequence ?? this.resultPostIdsBySequence,
    resultPostsById: resultPostsById ?? this.resultPostsById,
    replayPayload: replayPayload ?? this.replayPayload,
  );

  Map<String, Object?> toInterruptedDraftJson() => <String, Object?>{
    'id': id,
    'kind': kind.name,
    'title': title,
    'shortTitle': shortTitle,
    'targetRoute': targetRoute.toJson(),
    'startedAtMs': startedAtMs,
    'updatedAtMs': updatedAtMs,
    'elapsedMs': elapsedMs,
    'completedSteps': ledger?.completedCount ?? stageProgress?.stepIndex ?? 0,
    'totalSteps': ledger?.steps.length ?? stageProgress?.totalSteps ?? 0,
    'headline': currentStepHeadline,
    if (replayPayload != null) 'replay': replayPayload!.toJson(),
  };

  factory AiManagedTask.fromInterruptedDraftJson(Map<String, dynamic> json) {
    final kind = AiTaskKind.values.firstWhere(
      (k) => k.name == json['kind'],
      orElse: () => AiTaskKind.dossierCreate,
    );
    final completedSteps = (json['completedSteps'] as num?)?.toInt() ?? 0;
    final totalSteps = (json['totalSteps'] as num?)?.toInt() ?? 0;
    final headline = json['headline']?.toString() ?? '上次研究意外中断';
    final routeJson = json['targetRoute'] is Map
        ? Map<String, dynamic>.from(json['targetRoute'] as Map)
        : const <String, dynamic>{};
    final replayJson = json['replay'] is Map
        ? Map<String, dynamic>.from(json['replay'] as Map)
        : null;
    final steps = <AiStepEntry>[
      for (var i = 0; i < completedSteps; i++)
        AiStepEntry(
          id: 'restored_$i',
          phase: AiRunPhase.tooling,
          title: '已完成第 ${i + 1} 步',
          status: AiStepStatus.done,
        ),
    ];
    final elapsedMs = (json['elapsedMs'] as num?)?.toInt() ?? 0;
    return AiManagedTask(
      id: json['id']?.toString() ?? '',
      kind: kind,
      title: json['title']?.toString() ?? '未命名 AI 任务',
      shortTitle: json['shortTitle']?.toString() ?? 'AI 任务',
      targetRoute: AiTaskTargetRoute.fromJson(routeJson),
      status: AiTaskStatus.interrupted,
      startedAtMs: (json['startedAtMs'] as num?)?.toInt() ?? 0,
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
      elapsedMs: elapsedMs,
      ledger: AiStepLedgerSnapshot(
        phase: AiRunPhase.cancelled,
        steps: steps,
        elapsedMs: elapsedMs,
        headline: totalSteps > 0
            ? '上次研究意外中断（已执行 $completedSteps/$totalSteps 步）'
            : (completedSteps > 0
                  ? '上次研究意外中断（已执行 $completedSteps 步）'
                  : '上次研究意外中断 · $headline'),
      ),
      replayPayload: replayJson == null
          ? null
          : AiTaskReplayPayload.fromJson(replayJson),
    );
  }
}

/// Result of attempting to launch a new AI task.
enum AiTaskStartStatus { started, deduplicated, concurrencyFull, unconfigured }

@immutable
final class AiTaskStartResult {
  const AiTaskStartResult({required this.status, this.taskId, this.message});

  final AiTaskStartStatus status;
  final String? taskId;
  final String? message;

  bool get accepted =>
      status == AiTaskStartStatus.started ||
      status == AiTaskStartStatus.deduplicated;
}

/// Root state held by [AiTaskOrchestrator].
@immutable
final class AiOrchestratorState {
  const AiOrchestratorState({
    this.tasks = const <String, AiManagedTask>{},
    this.pillCollapsed = false,
    this.maxConcurrency = AiTaskOrchestrator.defaultMaxConcurrency,
    this.lastBlockedNotice,
    this.lastBlockedNonce = 0,
  });

  final Map<String, AiManagedTask> tasks;
  final bool pillCollapsed;
  final int maxConcurrency;
  final String? lastBlockedNotice;
  final int lastBlockedNonce;

  List<AiManagedTask> get runningTasks {
    final out = tasks.values.where((t) => t.isRunning).toList()
      ..sort((a, b) => a.startedAtMs.compareTo(b.startedAtMs));
    return out;
  }

  List<AiManagedTask> get unreadCompletedTasks {
    final out =
        tasks.values.where((t) => t.isCompleted && t.unreadCompleted).toList()
          ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return out;
  }

  List<AiManagedTask> get interruptedTasks {
    final out = tasks.values.where((t) => t.isInterrupted).toList()
      ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return out;
  }

  List<AiManagedTask> get recentTerminalTasks {
    final out = tasks.values.where((t) => t.status.isTerminal).toList()
      ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return out;
  }

  int get activeCount => tasks.values.where((t) => t.isRunning).length;
  bool get hasActiveTasks => activeCount > 0;
  bool get hasUnreadCompleted =>
      tasks.values.any((t) => t.isCompleted && t.unreadCompleted);
  bool get hasAnyAttention => hasActiveTasks || hasUnreadCompleted;

  bool get hasRunningDaily =>
      tasks.values.any((t) => t.isRunning && t.kind.isDailyTask);
  bool get hasUnreadDaily => tasks.values.any(
    (t) => t.isCompleted && t.unreadCompleted && t.kind.isDailyTask,
  );
  bool get hasRunningDossier =>
      tasks.values.any((t) => t.isRunning && t.kind.isDossierTask);
  bool get hasUnreadDossier => tasks.values.any(
    (t) => t.isCompleted && t.unreadCompleted && t.kind.isDossierTask,
  );

  bool get hasRunningHubTask =>
      tasks.values.any((t) => t.isRunning && t.kind.isIntelligenceHubTask);
  bool get hasUnreadHubTask => tasks.values.any(
    (t) => t.isCompleted && t.unreadCompleted && t.kind.isIntelligenceHubTask,
  );

  AiManagedTask? taskById(String taskId) => tasks[taskId];

  AiManagedTask? runningTaskForThread(String threadId) {
    final summary = tasks[AiTaskOrchestrator.threadSummaryKey(threadId)];
    if (summary != null && summary.isRunning) return summary;
    final qa = tasks[AiTaskOrchestrator.threadQaKey(threadId)];
    if (qa != null && qa.isRunning) return qa;
    final followups = tasks[AiTaskOrchestrator.threadFollowupsKey(threadId)];
    if (followups != null && followups.isRunning) return followups;
    return null;
  }

  AiManagedTask? unreadCompletedTaskForThread(String threadId) {
    final summary = tasks[AiTaskOrchestrator.threadSummaryKey(threadId)];
    if (summary != null && summary.isCompleted && summary.unreadCompleted) {
      return summary;
    }
    final qa = tasks[AiTaskOrchestrator.threadQaKey(threadId)];
    if (qa != null && qa.isCompleted && qa.unreadCompleted) {
      return qa;
    }
    return null;
  }

  AiManagedTask? runningTaskForMember(String userId) {
    final profile = tasks[AiTaskOrchestrator.memberProfileKey(userId)];
    if (profile != null && profile.isRunning) return profile;
    final qa = tasks[AiTaskOrchestrator.memberProfileQaKey(userId)];
    if (qa != null && qa.isRunning) return qa;
    return null;
  }

  AiManagedTask? latestTaskForMember(String userId) {
    final profile = tasks[AiTaskOrchestrator.memberProfileKey(userId)];
    final qa = tasks[AiTaskOrchestrator.memberProfileQaKey(userId)];
    if (profile == null) return qa;
    if (qa == null) return profile;
    if (profile.isRunning && !qa.isRunning) return profile;
    if (qa.isRunning && !profile.isRunning) return qa;
    return qa.updatedAtMs >= profile.updatedAtMs ? qa : profile;
  }

  AiOrchestratorState copyWith({
    Map<String, AiManagedTask>? tasks,
    bool? pillCollapsed,
    int? maxConcurrency,
    String? lastBlockedNotice,
    bool clearLastBlockedNotice = false,
    int? lastBlockedNonce,
  }) => AiOrchestratorState(
    tasks: tasks ?? this.tasks,
    pillCollapsed: pillCollapsed ?? this.pillCollapsed,
    maxConcurrency: maxConcurrency ?? this.maxConcurrency,
    lastBlockedNotice: clearLastBlockedNotice
        ? null
        : (lastBlockedNotice ?? this.lastBlockedNotice),
    lastBlockedNonce: lastBlockedNonce ?? this.lastBlockedNonce,
  );
}

/// Active viewing context reported by routes/tabs so the orchestrator knows
/// whether a completed task should be flagged `unreadCompleted`.
@immutable
final class AiActiveViewContext {
  const AiActiveViewContext({
    this.navTab = 0,
    this.onThreadRoute = false,
    this.activeThreadId,
    this.threadStudioOpen = false,
    this.hubDateKey,
    this.hubDossierId,
    this.hubTabIsDossiers = false,
  });

  final int navTab;
  final bool onThreadRoute;
  final String? activeThreadId;
  final bool threadStudioOpen;
  final String? hubDateKey;
  final String? hubDossierId;
  final bool hubTabIsDossiers;

  AiActiveViewContext copyWith({
    int? navTab,
    bool? onThreadRoute,
    String? activeThreadId,
    bool clearActiveThreadId = false,
    bool? threadStudioOpen,
    String? hubDateKey,
    String? hubDossierId,
    bool clearHubDossierId = false,
    bool? hubTabIsDossiers,
  }) => AiActiveViewContext(
    navTab: navTab ?? this.navTab,
    onThreadRoute: onThreadRoute ?? this.onThreadRoute,
    activeThreadId: clearActiveThreadId
        ? null
        : (activeThreadId ?? this.activeThreadId),
    threadStudioOpen: threadStudioOpen ?? this.threadStudioOpen,
    hubDateKey: hubDateKey ?? this.hubDateKey,
    hubDossierId: clearHubDossierId
        ? null
        : (hubDossierId ?? this.hubDossierId),
    hubTabIsDossiers: hubTabIsDossiers ?? this.hubTabIsDossiers,
  );
}

/// Persisted Intelligence Hub navigation memory so switching away and returning
/// lands cleanly on the exact dossier & date being inspected.
class _SelectedHubDateNotifier extends Notifier<String> {
  @override
  String build() => localDateKey(DateTime.now());
  void set(String dateKey) => state = dateKey;
}

final selectedHubDateProvider =
    NotifierProvider<_SelectedHubDateNotifier, String>(
      _SelectedHubDateNotifier.new,
      name: 'selectedHubDateProvider',
    );

class _SelectedHubDossierIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? dossierId) => state = dossierId;
}

final selectedHubDossierIdProvider =
    NotifierProvider<_SelectedHubDossierIdNotifier, String?>(
      _SelectedHubDossierIdNotifier.new,
      name: 'selectedHubDossierIdProvider',
    );

/// Keeps track of whether the mobile thread AI sheet is currently open so
/// reader capsules and unread-completion logic know if the user is looking at it.
class _MobileThreadAiSheetOpenNotifier extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? threadId) => state = threadId;
}

final mobileThreadAiSheetOpenProvider =
    NotifierProvider<_MobileThreadAiSheetOpenNotifier, String?>(
      _MobileThreadAiSheetOpenNotifier.new,
      name: 'mobileThreadAiSheetOpenProvider',
    );

/// Global navigation hook registered by `DejavuApp` so Companion Pill, Queue
/// Sheet/Popover, and Android completion notifications can navigate straight
/// to any task's source surface.
final class AiTaskNavigationHandle {
  void Function(AiManagedTask task)? navigateToTask;
  VoidCallback? openQueueSheet;
}

final aiTaskNavigationHandleProvider = Provider<AiTaskNavigationHandle>(
  (ref) => AiTaskNavigationHandle(),
);

final class _ActiveTaskRuntime {
  _ActiveTaskRuntime({
    required this.cancelToken,
    required this.streamBuffer,
    required this.skippedTools,
  });

  final LlmCancelToken cancelToken;
  final AiTextBuffer streamBuffer;
  final Set<String> skippedTools;
  LlmProvider? provider;

  void dispose() {
    streamBuffer.dispose();
  }
}

/// Application-wide Riverpod `keepAlive` orchestrator owning the lifecycle of
/// all 9 AI workflows, 3-slot concurrency enforcement, stream buffers, Android
/// background FGS coordination, and interrupted-draft recovery.
class AiTaskOrchestrator extends Notifier<AiOrchestratorState> {
  static const int defaultMaxConcurrency = 3;
  static const String _kInterruptedDraftsKey = 'dejavu.ai.active_task_drafts';
  static const String _kNotifPermRequestedKey =
      'dejavu.ai.notif_permission_requested';

  static String dailyKey(String dateKey) => 'daily:$dateKey';
  static String dossierKey(String dossierId) =>
      dossierId.startsWith('dossier:') ? dossierId : 'dossier:$dossierId';
  static String artifactQaKey(String artifactId) => 'artifact_qa:$artifactId';
  static String get globalQaKey => 'global_qa';
  static String threadSummaryKey(String threadId) => 'thread_summary:$threadId';
  static String threadQaKey(String threadId) => 'thread_qa:$threadId';
  static String threadFollowupsKey(String threadId) =>
      'thread_followups:$threadId';
  static String memberProfileKey(String userId) => 'member_profile:$userId';
  static String memberProfileQaKey(String userId) =>
      'member_profile_qa:$userId';

  final Map<String, _ActiveTaskRuntime> _runtimes =
      <String, _ActiveTaskRuntime>{};
  bool _disposed = false;
  bool _isBackgrounded = false;
  bool _fgsActive = false;
  DateTime? _lastProgressPushAt;
  DateTime? _lastDraftSaveAt;
  AiActiveViewContext _viewContext = const AiActiveViewContext();
  String? _openMemberDossierUserId;

  DateTime Function() get _clock => DateTime.now;
  int get _nowMs => _clock().toUtc().millisecondsSinceEpoch;

  @override
  AiOrchestratorState build() {
    final bridge = ref.watch(aiBackgroundBridgeProvider);
    bridge.setCallbacks(
      onStopRequested: _handleNativeStopRequested,
      onNotificationTapped: _handleNativeNotificationTapped,
      onServiceTimedOut: _handleNativeServiceTimedOut,
    );
    ref.listen<int>(activeNavTabProvider, (_, next) {
      if (_disposed || !ref.mounted) return;
      _viewContext = _viewContext.copyWith(navTab: next);
      _clearUnreadMatchingView();
    });
    ref.onDispose(_disposeAllRuntimes);

    final restored = _loadInterruptedDrafts();
    return AiOrchestratorState(tasks: restored);
  }

  /// Exposes the live [AiTextBuffer] for a running task so widgets can attach
  /// directly to [StreamingAiMarkdown] with 40ms batched updates and zero loss
  /// across unmount/remount cycles.
  AiTextBuffer? streamBufferFor(String taskId) =>
      _runtimes[taskId]?.streamBuffer;

  /// Returns the current accumulated streamed text for a running task (including
  /// any pending chunks awaiting the 40ms UI batch timer).
  String currentStreamedTextFor(String taskId) =>
      _runtimes[taskId]?.streamBuffer.latestText ??
      state.tasks[taskId]?.streamedText ??
      '';

  void updateActiveViewContext(AiActiveViewContext context) {
    if (_disposed || !ref.mounted) return;
    _viewContext = AiActiveViewContext(
      navTab: context.navTab,
      onThreadRoute: context.onThreadRoute,
      activeThreadId: context.activeThreadId ?? _viewContext.activeThreadId,
      threadStudioOpen: context.threadStudioOpen,
      hubDateKey: context.hubDateKey ?? _viewContext.hubDateKey,
      hubDossierId: context.hubDossierId ?? _viewContext.hubDossierId,
      hubTabIsDossiers:
          context.hubDateKey != null || context.hubDossierId != null
          ? context.hubTabIsDossiers
          : (context.navTab == 1
                ? context.hubTabIsDossiers
                : _viewContext.hubTabIsDossiers),
    );
    _clearUnreadMatchingView();
  }

  /// Updates only the mobile `/thread/:id` route state without clobbering
  /// Intelligence Hub's remembered tab, date, or dossier selection.
  void setThreadRouteState({
    required bool onThreadRoute,
    String? mobileThreadId,
    bool? sheetOpen,
  }) {
    if (_disposed || !ref.mounted) return;
    _viewContext = _viewContext.copyWith(
      navTab: ref.read(activeNavTabProvider),
      onThreadRoute: onThreadRoute,
      activeThreadId: onThreadRoute ? mobileThreadId : null,
      clearActiveThreadId: !onThreadRoute,
      threadStudioOpen: onThreadRoute
          ? (sheetOpen ?? _viewContext.threadStudioOpen)
          : (ref.read(activeNavTabProvider) == 0 &&
                ref.read(aiSidePaneOpenProvider)),
    );
    _clearUnreadMatchingView();
  }

  void _clearUnreadMatchingView() {
    var changed = false;
    final next = Map<String, AiManagedTask>.of(state.tasks);
    for (final entry in state.tasks.entries) {
      final task = entry.value;
      if (task.isCompleted &&
          task.unreadCompleted &&
          _isUserViewingTask(task)) {
        next[entry.key] = task.copyWith(unreadCompleted: false);
        changed = true;
      }
    }
    if (changed) {
      state = state.copyWith(tasks: next);
    }
  }

  bool _isUserViewingTask(AiManagedTask task) {
    if (_isBackgrounded) return false;
    final v = _viewContext;
    if (task.kind.isMemberProfileTask) {
      return _openMemberDossierUserId != null &&
          _openMemberDossierUserId == task.targetRoute.userId;
    }
    if (task.kind.isThreadTask) {
      return v.activeThreadId == task.targetRoute.threadId &&
          v.threadStudioOpen;
    }
    if (v.onThreadRoute || v.navTab != 1) return false;
    if (task.kind.isDailyTask) {
      final currentDate = v.hubDateKey ?? ref.read(selectedHubDateProvider);
      return !v.hubTabIsDossiers &&
          (task.targetRoute.dateKey == null ||
              currentDate == task.targetRoute.dateKey);
    }
    if (task.kind.isDossierTask) {
      final currentDossier =
          v.hubDossierId ?? ref.read(selectedHubDossierIdProvider);
      return v.hubTabIsDossiers &&
          (task.targetRoute.dossierId == null ||
              currentDossier == task.targetRoute.dossierId);
    }
    if (task.kind == AiTaskKind.artifactQa) {
      if (task.targetRoute.dossierId != null) {
        final currentDossier =
            v.hubDossierId ?? ref.read(selectedHubDossierIdProvider);
        return v.hubTabIsDossiers &&
            currentDossier == task.targetRoute.dossierId;
      }
      if (task.targetRoute.dateKey != null) {
        final currentDate = v.hubDateKey ?? ref.read(selectedHubDateProvider);
        return !v.hubTabIsDossiers && currentDate == task.targetRoute.dateKey;
      }
    }
    return true;
  }

  /// Clears only the thread-studio visibility flag when a [ThreadSummaryPanel]
  /// unmounts, without clobbering `navTab` if the user already navigated to
  /// Intelligence Hub or Settings.
  void notifyThreadStudioClosed(String threadId) {
    if (_disposed || !ref.mounted) return;
    if (_viewContext.activeThreadId != threadId ||
        !_viewContext.threadStudioOpen) {
      return;
    }
    _viewContext = AiActiveViewContext(
      navTab: _viewContext.navTab,
      onThreadRoute: _viewContext.onThreadRoute,
      activeThreadId: _viewContext.activeThreadId,
      threadStudioOpen: false,
      hubDateKey: _viewContext.hubDateKey,
      hubDossierId: _viewContext.hubDossierId,
      hubTabIsDossiers: _viewContext.hubTabIsDossiers,
    );
  }

  void setOpenMemberDossier(String? userId) {
    if (_disposed || !ref.mounted) return;
    _openMemberDossierUserId = userId;
    if (userId != null) {
      _clearUnreadMatchingView();
    }
  }

  void collapsePill() {
    if (!state.pillCollapsed) {
      state = state.copyWith(pillCollapsed: true);
    }
  }

  void expandPill() {
    if (state.pillCollapsed) {
      state = state.copyWith(pillCollapsed: false);
    }
  }

  void clearBlockedNotice() {
    if (state.lastBlockedNotice != null) {
      state = state.copyWith(clearLastBlockedNotice: true);
    }
  }

  void markTaskRead(String taskId) {
    final existing = state.tasks[taskId];
    if (existing == null || !existing.unreadCompleted) return;
    final next = Map<String, AiManagedTask>.of(state.tasks);
    next[taskId] = existing.copyWith(unreadCompleted: false);
    state = state.copyWith(tasks: next);
  }

  void markThreadTasksRead(String threadId) {
    var changed = false;
    final next = Map<String, AiManagedTask>.of(state.tasks);
    for (final key in <String>[
      threadSummaryKey(threadId),
      threadQaKey(threadId),
      threadFollowupsKey(threadId),
    ]) {
      final t = next[key];
      if (t != null && t.unreadCompleted) {
        next[key] = t.copyWith(unreadCompleted: false);
        changed = true;
      }
    }
    if (changed) {
      state = state.copyWith(tasks: next);
    }
  }

  void dismissTask(String taskId) {
    final existing = state.tasks[taskId];
    if (existing == null || existing.isRunning) return;
    final next = Map<String, AiManagedTask>.of(state.tasks)..remove(taskId);
    state = state.copyWith(tasks: next);
    _persistActiveDrafts();
  }

  void clearTaskError(String taskId) {
    final existing = state.tasks[taskId];
    if (existing == null) return;
    final next = Map<String, AiManagedTask>.of(state.tasks);
    next[taskId] = existing.copyWith(
      clearError: true,
      clearOutputLimitError: true,
      budgetExceeded: false,
    );
    state = state.copyWith(tasks: next);
  }

  void requestSkipTool(String taskId, String toolName) {
    final runtime = _runtimes[taskId];
    final task = state.tasks[taskId];
    if (runtime == null || task == null || !task.isRunning) return;
    runtime.skippedTools.add(toolName);
    final next = Map<String, AiManagedTask>.of(state.tasks);
    next[taskId] = task.copyWith(
      skippedTools: Set<String>.unmodifiable(runtime.skippedTools),
    );
    state = state.copyWith(tasks: next);
  }

  void cancel(String taskId) {
    final runtime = _runtimes[taskId];
    if (runtime != null) {
      runtime.cancelToken.cancel();
    }
    final existing = state.tasks[taskId];
    if (existing != null && existing.isRunning) {
      final now = _nowMs;
      final next = Map<String, AiManagedTask>.of(state.tasks);
      next[taskId] = existing.copyWith(
        status: AiTaskStatus.cancelled,
        updatedAtMs: now,
        elapsedMs: existing.liveElapsedMs(now),
      );
      state = state.copyWith(tasks: next);
      _persistActiveDrafts();
      _syncBackgroundServiceAfterTaskTransition();
    }
  }

  void cancelAll() {
    for (final id in _runtimes.keys.toList()) {
      cancel(id);
    }
  }

  /// Called by `DejavuApp`'s `AppLifecycleListener` on `onPause` / `onHide`.
  /// Idempotent across consecutive `onPause` + `onHide` lifecycle callbacks.
  Future<void> onAppBackgrounded() async {
    final alreadyBackgrounded = _isBackgrounded;
    _isBackgrounded = true;
    if (!alreadyBackgrounded) {
      _persistActiveDrafts(force: true);
    }
    if (!state.hasActiveTasks) return;
    final bridge = ref.read(aiBackgroundBridgeProvider);
    if (!bridge.isSupported) return;
    if (_fgsActive) return;
    _fgsActive = true;
    final payload = _buildProgressPayload();
    if (payload != null) {
      await bridge.enterBackgroundKeepAlive(payload);
      _lastProgressPushAt = _clock();
    }
  }

  /// Called by `DejavuApp`'s `AppLifecycleListener` on `onResume`.
  Future<void> onAppResumed() async {
    _isBackgrounded = false;
    final bridge = ref.read(aiBackgroundBridgeProvider);
    if (_fgsActive || bridge.isSupported) {
      _fgsActive = false;
      await bridge.leaveBackgroundKeepAlive();
    }
    _clearUnreadMatchingView();
  }

  void _handleNativeStopRequested(String taskId) {
    if (_disposed || !ref.mounted) return;
    if (taskId.isEmpty) {
      cancelAll();
    } else if (_runtimes.containsKey(taskId)) {
      cancel(taskId);
    } else {
      cancelAll();
    }
  }

  void _handleNativeNotificationTapped(String taskId) {
    if (_disposed || !ref.mounted) return;
    final existing = state.tasks[taskId];
    if (existing != null) {
      markTaskRead(taskId);
      ref.read(aiTaskNavigationHandleProvider).navigateToTask?.call(existing);
      return;
    }
    // Cold-launch fallback: a completed task may no longer be in memory after
    // process death, so reconstruct its deterministic route from `taskId`.
    final fallback = _syntheticTaskFromTaskId(taskId);
    if (fallback != null) {
      ref.read(aiTaskNavigationHandleProvider).navigateToTask?.call(fallback);
    }
  }

  AiManagedTask? _syntheticTaskFromTaskId(String taskId) {
    final trimmed = taskId.trim();
    if (trimmed.isEmpty) return null;
    final now = _nowMs;
    if (trimmed.startsWith('daily:')) {
      final dateKey = trimmed.substring('daily:'.length);
      return AiManagedTask(
        id: trimmed,
        kind: AiTaskKind.dailyDelta,
        title: dateKey.isEmpty ? '社区日报' : '$dateKey 社区日报',
        shortTitle: '社区日报',
        targetRoute: AiTaskTargetRoute(
          dateKey: dateKey.isEmpty ? null : dateKey,
        ),
        status: AiTaskStatus.completed,
        startedAtMs: now,
        updatedAtMs: now,
      );
    }
    if (trimmed.startsWith('dossier:')) {
      return AiManagedTask(
        id: trimmed,
        kind: AiTaskKind.dossierCreate,
        title: '专题活档案',
        shortTitle: '专题活档案',
        targetRoute: AiTaskTargetRoute(dossierId: trimmed),
        status: AiTaskStatus.completed,
        startedAtMs: now,
        updatedAtMs: now,
      );
    }
    if (trimmed.startsWith('thread_summary:')) {
      final tid = trimmed.substring('thread_summary:'.length);
      if (tid.isEmpty) return null;
      return AiManagedTask(
        id: trimmed,
        kind: AiTaskKind.threadSummary,
        title: '帖子 #$tid',
        shortTitle: '帖子 #$tid',
        targetRoute: AiTaskTargetRoute(threadId: tid, openQaTab: false),
        status: AiTaskStatus.completed,
        startedAtMs: now,
        updatedAtMs: now,
      );
    }
    if (trimmed.startsWith('thread_qa:')) {
      final tid = trimmed.substring('thread_qa:'.length);
      if (tid.isEmpty) return null;
      return AiManagedTask(
        id: trimmed,
        kind: AiTaskKind.threadQa,
        title: '追问 · 帖子 #$tid',
        shortTitle: '追问本帖',
        targetRoute: AiTaskTargetRoute(threadId: tid, openQaTab: true),
        status: AiTaskStatus.completed,
        startedAtMs: now,
        updatedAtMs: now,
      );
    }
    if (trimmed.startsWith('artifact_qa:')) {
      final artId = trimmed.substring('artifact_qa:'.length);
      final isDossier = artId.startsWith('dossier:');
      final dateKey = artId.startsWith('daily:')
          ? artId.substring('daily:'.length)
          : null;
      return AiManagedTask(
        id: trimmed,
        kind: AiTaskKind.artifactQa,
        title: '情报追问',
        shortTitle: '情报追问',
        targetRoute: AiTaskTargetRoute(
          dossierId: isDossier ? artId : null,
          dateKey: dateKey,
        ),
        status: AiTaskStatus.completed,
        startedAtMs: now,
        updatedAtMs: now,
      );
    }
    if (trimmed == globalQaKey) {
      return AiManagedTask(
        id: trimmed,
        kind: AiTaskKind.globalQa,
        title: '全站随手问',
        shortTitle: '全站问',
        targetRoute: AiTaskTargetRoute(dateKey: localDateKey(DateTime.now())),
        status: AiTaskStatus.completed,
        startedAtMs: now,
        updatedAtMs: now,
      );
    }
    return null;
  }

  void _handleNativeServiceTimedOut() {
    if (_disposed || !ref.mounted) return;
    _fgsActive = false;
    final now = _nowMs;
    final next = Map<String, AiManagedTask>.of(state.tasks);
    var changed = false;
    for (final entry in _runtimes.entries.toList()) {
      entry.value.cancelToken.cancel();
      final task = next[entry.key];
      if (task != null && task.isRunning) {
        next[entry.key] = task.copyWith(
          status: AiTaskStatus.interrupted,
          updatedAtMs: now,
          elapsedMs: task.liveElapsedMs(now),
          error: 'Android 后台执行超时，任务已安全保存中断状态',
        );
        changed = true;
      }
    }
    if (changed) {
      state = state.copyWith(tasks: next);
      _persistActiveDrafts(force: true);
    }
  }

  void _maybeRequestNotificationPermissionOnce() {
    final bridge = ref.read(aiBackgroundBridgeProvider);
    if (!bridge.isSupported) return;
    final prefs = ref.read(appDependenciesProvider).prefs;
    if (prefs.getBool(_kNotifPermRequestedKey) == true) return;
    unawaited(prefs.setBool(_kNotifPermRequestedKey, true));
    unawaited(bridge.requestNotificationPermission());
  }

  AiTaskStartResult _checkSlotAndDedup(String taskId) {
    final existing = state.tasks[taskId];
    if (existing != null && existing.isRunning) {
      return AiTaskStartResult(
        status: AiTaskStartStatus.deduplicated,
        taskId: taskId,
      );
    }
    if (state.activeCount >= state.maxConcurrency) {
      final msg =
          '并发槽位已满 ${state.activeCount}/${state.maxConcurrency}，请等待或停止一项任务';
      state = state.copyWith(
        lastBlockedNotice: msg,
        lastBlockedNonce: state.lastBlockedNonce + 1,
        pillCollapsed: false,
      );
      return AiTaskStartResult(
        status: AiTaskStartStatus.concurrencyFull,
        taskId: taskId,
        message: msg,
      );
    }
    return AiTaskStartResult(status: AiTaskStartStatus.started, taskId: taskId);
  }

  LlmProvider? _createProvider(
    AppSettings settings, {
    required String featureTag,
    required LlmReasoningEffort effort,
    LlmProviderBuilder? providerBuilder,
  }) {
    if (providerBuilder != null) {
      return providerBuilder(settings.copyWith(llmReasoningEffort: effort));
    }
    return ref
        .read(appDependenciesProvider)
        .createLlmProvider(
          settings,
          featureTag: featureTag,
          reasoningEffortOverride: effort,
          onProtocolNegotiated: (baseUrl, model, protocol) {
            unawaited(
              ref
                  .read(appSettingsProvider.notifier)
                  .recordNegotiatedProtocol(baseUrl, model, protocol),
            );
          },
        );
  }

  PromptRegistry _buildPrompts(AppSettings settings) => ref
      .read(boardIntelligenceProvider)
      .prompts(
        store: ref.read(promptOverrideStoreProvider),
        userInterests: settings.aiUserInterests,
      );

  ForumResearchAgent _buildResearchAgent(
    AppSettings settings, {
    required LlmProvider provider,
  }) {
    final repo = ref.read(forumRepositoryProvider);
    final intelSource = ForumIntelligenceSource(
      repo,
      ref.read(summaryStoreProvider),
      ref.read(hotRadarStoreProvider),
      () => ref.read(boardIntelligenceProvider),
    );
    final prompts = _buildPrompts(settings);
    final forumCtx = ForumAgentContext(
      repository: repo,
      intelligenceSource: intelSource,
      profileStatsStore: ref.read(profileStatsStoreProvider),
    );
    return ForumResearchAgent(
      request: EditorialRequest(
        provider: provider,
        usageLedger: ref.read(usageLedgerProvider),
        model: settings.llmModel.isEmpty ? 'gpt-6.1-terra' : settings.llmModel,
        prompts: prompts,
        budget: settings.toBudgetConfig(),
        webSearchConfig: settings.toWebSearchConfig(),
      ),
      store: ref.read(livingArtifactStoreProvider),
      forum: forumCtx,
      prompts: prompts,
    );
  }

  /// Resolves full posts for [threadId], preferring a mounted matching reader
  /// when present, and falling back seamlessly to [ForumRepository] so tasks
  /// keep running (or start directly from Feed) even when the reader unmounts.
  Future<({String title, String boardId, List<Post> posts})>
  _resolveThreadPostsStandalone({
    required String threadId,
    String? initialTitle,
    String? initialBoardId,
    required LlmCancelToken cancelToken,
    required void Function(AiStageProgress progress) reportProgress,
  }) async {
    cancelToken.check();
    final repo = ref.read(forumRepositoryProvider);
    final readerHandle = ref.read(readerKeyboardHandleProvider);
    final activeReader = readerHandle.currentSnapshot?.call();

    if (readerHandle.loadAllPosts != null &&
        (activeReader == null || activeReader.threadId == threadId)) {
      try {
        final loaded = await readerHandle.loadAllPosts!(
          cancelToken: cancelToken,
          onPage: (p, n) {
            if (!cancelToken.isCancelled) {
              reportProgress(
                AiStageProgress(
                  stepIndex: 1,
                  totalSteps: 2,
                  fraction: 0.5 * (p - 1) / (n <= 0 ? 1 : n),
                  title: '加载全帖楼层',
                  detail: '正在获取第 $p/$n 页',
                ),
              );
            }
          },
        );
        return (
          title: loaded.title.isNotEmpty
              ? loaded.title
              : (initialTitle ?? '未命名帖子'),
          boardId: loaded.boardId.isNotEmpty
              ? loaded.boardId
              : (initialBoardId ?? ''),
          posts: loaded.posts.where((p) => !p.isDeleted).toList(),
        );
      } on LlmCancelledException {
        // If the reader unmounted mid-fetch while our cancelToken is NOT
        // cancelled, fall through cleanly to standalone repository loading!
        if (cancelToken.isCancelled) rethrow;
      }
    }

    // Standalone repository loading with transient network jitter retry.
    final meta = await repo.cachedThread(threadId);
    var title = (initialTitle != null && initialTitle.isNotEmpty)
        ? initialTitle
        : (meta?.title ?? '未命名帖子');
    var boardId = (initialBoardId != null && initialBoardId.isNotEmpty)
        ? initialBoardId
        : (meta?.boardId ?? '');

    final cachedPages = await repo.loadCachedThreadPages(threadId);
    final cachedPosts = await repo.loadCachedThreadPosts(threadId);
    final scope = 'ai_task:$threadId';

    if (cachedPosts.isNotEmpty && cachedPages.isNotEmpty) {
      // Check if we already know totalPages from page 1 or fetch missing pages.
      final firstPage = await repo.cachedFirstPage(threadId);
      final totalPages = firstPage?.totalPages ?? 1;
      if (cachedPages.length >= totalPages) {
        final fpTitle = firstPage?.title;
        final fpBoard = firstPage?.boardId;
        return (
          title: (fpTitle != null && fpTitle.isNotEmpty) ? fpTitle : title,
          boardId: (fpBoard != null && fpBoard.isNotEmpty) ? fpBoard : boardId,
          posts: cachedPosts.where((p) => !p.isDeleted).toList(),
        );
      }
      final byId = <String, Post>{for (final p in cachedPosts) p.id: p};
      var knownTotal = totalPages;
      for (var p = 1; p <= knownTotal; p++) {
        cancelToken.check();
        if (cachedPages.containsKey(p)) continue;
        reportProgress(
          AiStageProgress(
            stepIndex: 1,
            totalSteps: 2,
            fraction: 0.5 * (p - 1) / (knownTotal <= 0 ? 1 : knownTotal),
            title: '加载全帖楼层',
            detail: '正在获取第 $p/$knownTotal 页',
          ),
        );
        try {
          final fetched = await _withTransientRetry(
            cancelToken: cancelToken,
            action: () => repo.refreshThreadPage(
              threadId,
              PageNumber(p),
              cancellation: cancelToken,
              scope: scope,
            ),
          );
          if (fetched.title.isNotEmpty) title = fetched.title;
          final fetchedBoard = fetched.boardId;
          if (fetchedBoard != null && fetchedBoard.isNotEmpty) {
            boardId = fetchedBoard;
          }
          if (fetched.totalPages > knownTotal) knownTotal = fetched.totalPages;
          for (final post in fetched.posts) {
            byId[post.id] = post;
          }
        } catch (e) {
          if (cancelToken.isCancelled || e is LlmCancelledException) rethrow;
          // Fall back to already cached floors when offline.
          break;
        }
      }
      final merged = byId.values.where((p) => !p.isDeleted).toList()
        ..sort((a, b) => a.sortKey.compareTo(b.sortKey));
      return (title: title, boardId: boardId, posts: merged);
    }

    // No cached posts yet: fetch page 1 then remaining pages.
    reportProgress(
      const AiStageProgress(
        stepIndex: 1,
        totalSteps: 2,
        fraction: 0.05,
        title: '加载全帖楼层',
        detail: '正在获取第 1 页',
      ),
    );
    final first = await _withTransientRetry(
      cancelToken: cancelToken,
      action: () => repo.refreshThreadPage(
        threadId,
        const PageNumber(1),
        cancellation: cancelToken,
        scope: scope,
      ),
    );
    if (first.title.isNotEmpty) title = first.title;
    final firstBoard = first.boardId;
    if (firstBoard != null && firstBoard.isNotEmpty) boardId = firstBoard;
    final byId = <String, Post>{for (final p in first.posts) p.id: p};
    var totalPages = first.totalPages;
    for (var p = 2; p <= totalPages; p++) {
      cancelToken.check();
      reportProgress(
        AiStageProgress(
          stepIndex: 1,
          totalSteps: 2,
          fraction: 0.5 * (p - 1) / (totalPages <= 0 ? 1 : totalPages),
          title: '加载全帖楼层',
          detail: '正在获取第 $p/$totalPages 页',
        ),
      );
      final page = await _withTransientRetry(
        cancelToken: cancelToken,
        action: () => repo.refreshThreadPage(
          threadId,
          PageNumber(p),
          cancellation: cancelToken,
          scope: scope,
        ),
      );
      if (page.totalPages > totalPages) totalPages = page.totalPages;
      for (final post in page.posts) {
        byId[post.id] = post;
      }
    }
    final merged = byId.values.where((p) => !p.isDeleted).toList()
      ..sort((a, b) => a.sortKey.compareTo(b.sortKey));
    return (title: title, boardId: boardId, posts: merged);
  }

  Future<T> _withTransientRetry<T>({
    required LlmCancelToken cancelToken,
    required Future<T> Function() action,
    int maxRetries = 2,
  }) async {
    var attempt = 0;
    while (true) {
      cancelToken.check();
      try {
        return await action();
      } catch (e) {
        if (cancelToken.isCancelled || e is LlmCancelledException) rethrow;
        final transient = _isTransientNetworkError(e);
        if (!transient || attempt >= maxRetries) rethrow;
        attempt++;
        await Future<void>.delayed(Duration(milliseconds: 250 * attempt));
      }
    }
  }

  static bool _isTransientNetworkError(Object error) {
    if (error is SocketException || error is TimeoutException) return true;
    final text = error.toString().toLowerCase();
    return text.contains('socketexception') ||
        text.contains('connection reset') ||
        text.contains('connection closed') ||
        text.contains('broken pipe');
  }

  // ── Public Launchers for All 9 Workflows ──────────────────────────────────

  AiTaskStartResult startDailyRun({
    required String dateKey,
    required bool isToday,
    LlmReasoningEffort? effort,
    LlmProviderBuilder? providerBuilder,
  }) {
    final taskId = dailyKey(dateKey);
    final slot = _checkSlotAndDedup(taskId);
    if (slot.status != AiTaskStartStatus.started) return slot;

    final settings = ref.read(appSettingsProvider);
    final effectiveEffort = effort ?? settings.llmReasoningEffort;
    final provider = _createProvider(
      settings,
      featureTag: isToday ? 'dailyChronicle' : 'dailyRecap',
      effort: effectiveEffort,
      providerBuilder: providerBuilder,
    );
    if (provider == null) {
      return const AiTaskStartResult(
        status: AiTaskStartStatus.unconfigured,
        message: '尚未配置 AI 模型密钥，请前往「设置 → AI 引擎」完成配置。',
      );
    }

    final title = isToday ? '今日活版增量' : '$dateKey 社区日报';
    final shortTitle = isToday ? '今日日报' : '${dateKey.substring(5)} 日报';
    final task = _createInitialTask(
      id: taskId,
      kind: isToday ? AiTaskKind.dailyDelta : AiTaskKind.dailyHistorical,
      title: title,
      shortTitle: shortTitle,
      targetRoute: AiTaskTargetRoute(dateKey: dateKey),
      effort: effectiveEffort,
      initialHeadline: '正在规划查阅路径…',
      replayPayload: AiTaskReplayPayload(
        dateKey: dateKey,
        effort: effectiveEffort,
      ),
    );
    _launchTask(
      task: task,
      provider: provider,
      runner: (runtime) async {
        final agent = _buildResearchAgent(settings, provider: provider);
        final webOn = settings.toWebSearchConfig().isEnabled;
        final result = isToday
            ? await agent.runDailyDelta(
                dateKey: dateKey,
                webSearchEnabled: webOn,
                cancelToken: runtime.cancelToken,
                onLedger: (s) => _onLedger(taskId, s, effectiveEffort),
                onDelta: (d) => _onStreamDelta(taskId, d),
                onToolSkipRequested: runtime.skippedTools.contains,
              )
            : await agent.runHistoricalDaily(
                dateKey: dateKey,
                webSearchEnabled: webOn,
                cancelToken: runtime.cancelToken,
                onLedger: (s) => _onLedger(taskId, s, effectiveEffort),
                onDelta: (d) => _onStreamDelta(taskId, d),
                onToolSkipRequested: runtime.skippedTools.contains,
              );
        _completeTask(taskId, resultArtifact: result);
      },
    );
    return slot;
  }

  AiTaskStartResult startDossierResearch({
    required String title,
    required String brief,
    bool pinned = false,
    BoardScope boardScope = const BoardScope.all(),
    String? existingId,
    LlmReasoningEffort? effort,
    LlmProviderBuilder? providerBuilder,
  }) {
    final nowMs = _nowMs;
    final dossierId = existingId ?? 'dossier:$nowMs';
    final taskId = dossierKey(dossierId);
    final slot = _checkSlotAndDedup(taskId);
    if (slot.status != AiTaskStartStatus.started) return slot;

    final settings = ref.read(appSettingsProvider);
    final effectiveEffort = effort ?? settings.llmReasoningEffort;
    final provider = _createProvider(
      settings,
      featureTag: 'livingDossier',
      effort: effectiveEffort,
      providerBuilder: providerBuilder,
    );
    if (provider == null) {
      return const AiTaskStartResult(
        status: AiTaskStartStatus.unconfigured,
        message: '尚未配置 AI 模型密钥，请前往「设置 → AI 引擎」完成配置。',
      );
    }

    final cleanTitle = title.trim().isEmpty ? '专题研究' : title.trim();
    final task = _createInitialTask(
      id: taskId,
      kind: AiTaskKind.dossierCreate,
      title: cleanTitle,
      shortTitle: _clipTitle(cleanTitle, 10),
      targetRoute: AiTaskTargetRoute(dossierId: dossierId),
      effort: effectiveEffort,
      initialHeadline: '正在规划跨帖调研路径…',
      replayPayload: AiTaskReplayPayload(
        dossierId: dossierId,
        dossierTitle: cleanTitle,
        dossierBrief: brief,
        dossierPinned: pinned,
        boardScopeIds: boardScope.ids?.toList(),
        effort: effectiveEffort,
      ),
    );
    _launchTask(
      task: task,
      provider: provider,
      runner: (runtime) async {
        final agent = _buildResearchAgent(settings, provider: provider);
        final webOn = settings.toWebSearchConfig().isEnabled;
        final created = await agent.runDossierResearch(
          title: cleanTitle,
          brief: brief,
          pinned: pinned,
          boardScope: boardScope,
          webSearchEnabled: webOn,
          existingId: dossierId,
          cancelToken: runtime.cancelToken,
          onLedger: (s) => _onLedger(taskId, s, effectiveEffort),
          onDelta: (d) => _onStreamDelta(taskId, d),
          onToolSkipRequested: runtime.skippedTools.contains,
        );
        _completeTask(
          taskId,
          resultArtifact: created,
          updatedRoute: AiTaskTargetRoute(dossierId: created.id),
        );
      },
    );
    return slot;
  }

  AiTaskStartResult startDossierRefresh({
    required LivingArtifact dossier,
    LlmReasoningEffort? effort,
    LlmProviderBuilder? providerBuilder,
  }) {
    final taskId = dossierKey(dossier.id);
    final slot = _checkSlotAndDedup(taskId);
    if (slot.status != AiTaskStartStatus.started) return slot;

    final settings = ref.read(appSettingsProvider);
    final effectiveEffort = effort ?? settings.llmReasoningEffort;
    final provider = _createProvider(
      settings,
      featureTag: 'livingDossier',
      effort: effectiveEffort,
      providerBuilder: providerBuilder,
    );
    if (provider == null) {
      return const AiTaskStartResult(
        status: AiTaskStartStatus.unconfigured,
        message: '尚未配置 AI 模型密钥，请前往「设置 → AI 引擎」完成配置。',
      );
    }

    final task = _createInitialTask(
      id: taskId,
      kind: AiTaskKind.dossierRefresh,
      title: dossier.title,
      shortTitle: _clipTitle(dossier.title, 10),
      targetRoute: AiTaskTargetRoute(dossierId: dossier.id),
      effort: effectiveEffort,
      initialHeadline: '正在检查专题新进展…',
      replayPayload: AiTaskReplayPayload(
        dossierId: dossier.id,
        dossierTitle: dossier.title,
        dossierBrief: dossier.brief,
        dossierPinned: dossier.pinned,
        effort: effectiveEffort,
      ),
    );
    _launchTask(
      task: task,
      provider: provider,
      runner: (runtime) async {
        final agent = _buildResearchAgent(settings, provider: provider);
        final webOn = settings.toWebSearchConfig().isEnabled;
        final updated = await agent.refreshLivingDossier(
          dossier,
          webSearchEnabled: webOn,
          cancelToken: runtime.cancelToken,
          onLedger: (s) => _onLedger(taskId, s, effectiveEffort),
          onDelta: (d) => _onStreamDelta(taskId, d),
          onToolSkipRequested: runtime.skippedTools.contains,
        );
        _completeTask(taskId, resultArtifact: updated);
      },
    );
    return slot;
  }

  AiTaskStartResult startHubQuestion({
    required String question,
    LivingArtifact? targetArtifact,
    bool forceGlobal = false,
    String? currentDateKey,
    LlmReasoningEffort? effort,
    LlmProviderBuilder? providerBuilder,
  }) {
    final q = question.trim();
    if (q.isEmpty) {
      return const AiTaskStartResult(status: AiTaskStartStatus.unconfigured);
    }
    final useGlobal = forceGlobal || targetArtifact == null;
    final taskId = useGlobal ? globalQaKey : artifactQaKey(targetArtifact.id);
    final slot = _checkSlotAndDedup(taskId);
    if (slot.status != AiTaskStartStatus.started) return slot;

    final settings = ref.read(appSettingsProvider);
    final effectiveEffort = effort ?? settings.llmReasoningEffort;
    final provider = _createProvider(
      settings,
      featureTag: 'forumGlobalQa',
      effort: effectiveEffort,
      providerBuilder: providerBuilder,
    );
    if (provider == null) {
      return const AiTaskStartResult(
        status: AiTaskStartStatus.unconfigured,
        message: '尚未配置 AI 模型密钥，请前往「设置 → AI 引擎」完成配置。',
      );
    }

    final route = targetArtifact != null
        ? (targetArtifact.kind == LivingArtifactKind.dossier
              ? AiTaskTargetRoute(dossierId: targetArtifact.id)
              : AiTaskTargetRoute(
                  dateKey: targetArtifact.dateKey ?? currentDateKey,
                ))
        : AiTaskTargetRoute(dateKey: currentDateKey);

    final task = _createInitialTask(
      id: taskId,
      kind: useGlobal ? AiTaskKind.globalQa : AiTaskKind.artifactQa,
      title: useGlobal ? '全站问：${_clipTitle(q, 16)}' : '追问：${_clipTitle(q, 16)}',
      shortTitle: useGlobal ? '全站问' : _clipTitle(targetArtifact.title, 10),
      targetRoute: route,
      effort: effectiveEffort,
      initialHeadline: '正在检索论坛与核验回答…',
      activeQuestion: q,
      replayPayload: AiTaskReplayPayload(
        question: q,
        dateKey: route.dateKey,
        dossierId: route.dossierId,
        effort: effectiveEffort,
      ),
    );
    _launchTask(
      task: task,
      provider: provider,
      runner: (runtime) async {
        final agent = _buildResearchAgent(settings, provider: provider);
        final webOn = settings.toWebSearchConfig().isEnabled;
        final updated = useGlobal
            ? await agent.askForumGlobal(
                question: q,
                attachToArtifact: targetArtifact,
                webSearchEnabled: webOn,
                cancelToken: runtime.cancelToken,
                onLedger: (s) => _onLedger(taskId, s, effectiveEffort),
                onDelta: (d) => _onStreamDelta(taskId, d),
                onToolSkipRequested: runtime.skippedTools.contains,
              )
            : await agent.askArtifact(
                artifact: targetArtifact,
                question: q,
                webSearchEnabled: webOn,
                cancelToken: runtime.cancelToken,
                onLedger: (s) => _onLedger(taskId, s, effectiveEffort),
                onDelta: (d) => _onStreamDelta(taskId, d),
                onToolSkipRequested: runtime.skippedTools.contains,
              );
        _completeTask(taskId, resultArtifact: updated);
      },
    );
    return slot;
  }

  AiTaskStartResult startThreadSummary({
    required String threadId,
    String? threadTitle,
    String? boardId,
    SummaryMode? mode,
    bool forceRegenerate = false,
    LlmReasoningEffort? effort,
    LlmProviderBuilder? providerBuilder,
  }) {
    final taskId = threadSummaryKey(threadId);
    final slot = _checkSlotAndDedup(taskId);
    if (slot.status != AiTaskStartStatus.started) return slot;

    final settings = ref.read(appSettingsProvider);
    final effectiveEffort = effort ?? settings.llmReasoningEffort;
    final provider = _createProvider(
      settings,
      featureTag: 'thread_summary',
      effort: effectiveEffort,
      providerBuilder: providerBuilder,
    );
    if (provider == null) {
      return const AiTaskStartResult(
        status: AiTaskStartStatus.unconfigured,
        message: '请先在设置中配置兼容 OpenAI 的模型端点与模型名',
      );
    }

    final resolvedMode =
        mode ?? ref.read(boardIntelligenceProvider).defaultLens(boardId);
    final displayTitle = (threadTitle != null && threadTitle.trim().isNotEmpty)
        ? threadTitle.trim()
        : '帖子 #$threadId';
    final initialProgress = AiStageProgress(
      stepIndex: 1,
      totalSteps: 2,
      fraction: 0,
      title: '整理全帖楼层',
      detail: effectiveEffort == LlmReasoningEffort.auto
          ? '读取本地缓存'
          : '读取本地缓存 · 思考：${effectiveEffort.shortLabel}',
    );
    final task = _createInitialTask(
      id: taskId,
      kind: AiTaskKind.threadSummary,
      title: displayTitle,
      shortTitle: _clipTitle(displayTitle, 10),
      targetRoute: AiTaskTargetRoute(
        threadId: threadId,
        boardId: boardId,
        threadTitle: displayTitle,
        openQaTab: false,
        summaryMode: resolvedMode,
      ),
      effort: effectiveEffort,
      initialHeadline: '整理全帖楼层',
      initialStageProgress: initialProgress,
      retryFullSummary: forceRegenerate,
      replayPayload: AiTaskReplayPayload(
        threadId: threadId,
        threadTitle: displayTitle,
        boardId: boardId,
        summaryMode: resolvedMode,
        forceRegenerate: forceRegenerate,
        effort: effectiveEffort,
      ),
    );

    _launchTask(
      task: task,
      provider: provider,
      runner: (runtime) async {
        final repo = ref.read(forumRepositoryProvider);
        final webConfig = settings.toWebSearchConfig();
        final loaded = await _resolveThreadPostsStandalone(
          threadId: threadId,
          initialTitle: threadTitle,
          initialBoardId: boardId,
          cancelToken: runtime.cancelToken,
          reportProgress: (p) => _onStageProgress(taskId, p),
        );
        runtime.cancelToken.check();
        if (loaded.posts.isEmpty) {
          throw StateError('当前帖子尚无可用于总结的楼层内容');
        }
        final resolvedBoardId = loaded.boardId.isNotEmpty
            ? loaded.boardId
            : (boardId ?? '');
        final boardName = ref
            .read(boardCatalogProvider)
            .label(resolvedBoardId.isEmpty ? null : resolvedBoardId);
        final seqMap = <int, String>{
          for (var i = 0; i < loaded.posts.length; i++)
            i + 1: loaded.posts[i].id,
        };
        final intelSource = ForumIntelligenceSource(
          repo,
          ref.read(summaryStoreProvider),
          ref.read(hotRadarStoreProvider),
          () => ref.read(boardIntelligenceProvider),
        );
        final agentForum = ForumAgentContext(
          repository: repo,
          intelligenceSource: intelSource,
          profileStatsStore: ref.read(profileStatsStoreProvider),
          currentThreadId: threadId,
          currentThreadPosts: loaded.posts,
          currentPostIdsBySequence: seqMap,
        );
        final service = ThreadSummaryService(
          provider: provider,
          prompts: _buildPrompts(settings),
          summaryStore: ref.read(summaryStoreProvider),
          usageLedger: ref.read(usageLedgerProvider),
          model: settings.llmModel.isEmpty
              ? 'gpt-6.1-terra'
              : settings.llmModel,
          budget: settings.toBudgetConfig(),
          webSearchConfig: webConfig,
          agentForum: agentForum,
        );
        final result = await service.summarize(
          siteId: repo.siteId,
          threadId: threadId,
          threadTitle: loaded.title,
          posts: loaded.posts,
          mode: resolvedMode,
          forceRegenerate: forceRegenerate,
          cancelToken: runtime.cancelToken,
          boardName: boardName,
          webSearchEnabled: webConfig.isEnabled,
          onProgress: (p) => _onStageProgress(taskId, p),
          onStepLedger: (s) => _onLedger(taskId, s, effectiveEffort),
          onToolSkipRequested: runtime.skippedTools.contains,
          onTextDelta: (delta) {
            _ensureStreamingPhase(taskId, '正在撰写脉络总结…', effectiveEffort);
            _onStreamDelta(taskId, delta);
          },
        );
        _completeTask(
          taskId,
          resultSummary: result.summary,
          resultUsage: result.usage,
          resultPostsById: <String, Post>{
            for (final p in loaded.posts) p.id: p,
          },
          updatedTitle: loaded.title,
          updatedRoute: AiTaskTargetRoute(
            threadId: threadId,
            boardId: resolvedBoardId.isEmpty ? boardId : resolvedBoardId,
            threadTitle: loaded.title,
            openQaTab: false,
            summaryMode: resolvedMode,
          ),
        );
      },
    );
    return slot;
  }

  AiTaskStartResult startThreadQa({
    required String threadId,
    required String question,
    String? threadTitle,
    String? boardId,
    int? turnIndex,
    String? focusedPostId,
    int? focusedFloor,
    List<ThreadQaTurn> history = const <ThreadQaTurn>[],
    LlmReasoningEffort? effort,
    LlmProviderBuilder? providerBuilder,
  }) {
    final q = question.trim();
    if (q.isEmpty) {
      return const AiTaskStartResult(status: AiTaskStartStatus.unconfigured);
    }
    final taskId = threadQaKey(threadId);
    final slot = _checkSlotAndDedup(taskId);
    if (slot.status != AiTaskStartStatus.started) return slot;

    final settings = ref.read(appSettingsProvider);
    final effectiveEffort = effort ?? settings.llmReasoningEffort;
    final provider = _createProvider(
      settings,
      featureTag: 'thread_qa',
      effort: effectiveEffort,
      providerBuilder: providerBuilder,
    );
    if (provider == null) {
      return const AiTaskStartResult(
        status: AiTaskStartStatus.unconfigured,
        message: '请先在设置中配置兼容 OpenAI 的模型端点与模型名',
      );
    }

    final displayTitle = (threadTitle != null && threadTitle.trim().isNotEmpty)
        ? threadTitle.trim()
        : '帖子 #$threadId';
    final task = _createInitialTask(
      id: taskId,
      kind: AiTaskKind.threadQa,
      title: '追问 · $displayTitle',
      shortTitle: _clipTitle(displayTitle, 10),
      targetRoute: AiTaskTargetRoute(
        threadId: threadId,
        boardId: boardId,
        threadTitle: displayTitle,
        openQaTab: true,
        focusedPostId: focusedPostId,
        focusedFloor: focusedFloor,
      ),
      effort: effectiveEffort,
      initialHeadline: '整理追问上下文',
      initialStageProgress: const AiStageProgress(
        stepIndex: 1,
        totalSteps: 2,
        fraction: 0,
        title: '加载追问上下文',
        detail: '读取本地缓存',
      ),
      activeQuestion: q,
      focusedPostId: focusedPostId,
      focusedFloor: focusedFloor,
      replayPayload: AiTaskReplayPayload(
        threadId: threadId,
        threadTitle: displayTitle,
        boardId: boardId,
        question: q,
        effort: effectiveEffort,
      ),
    );

    _launchTask(
      task: task,
      provider: provider,
      runner: (runtime) async {
        final repo = ref.read(forumRepositoryProvider);
        final webConfig = settings.toWebSearchConfig();
        final loaded = await _resolveThreadPostsStandalone(
          threadId: threadId,
          initialTitle: threadTitle,
          initialBoardId: boardId,
          cancelToken: runtime.cancelToken,
          reportProgress: (p) => _onStageProgress(taskId, p),
        );
        runtime.cancelToken.check();
        if (loaded.posts.isEmpty) {
          throw StateError('当前帖子尚无可用于问答的楼层内容');
        }
        final resolvedBoardId = loaded.boardId.isNotEmpty
            ? loaded.boardId
            : (boardId ?? '');
        final boardName = ref
            .read(boardCatalogProvider)
            .label(resolvedBoardId.isEmpty ? null : resolvedBoardId);
        final seqMap = <int, String>{
          for (var i = 0; i < loaded.posts.length; i++)
            i + 1: loaded.posts[i].id,
        };
        final intelSource = ForumIntelligenceSource(
          repo,
          ref.read(summaryStoreProvider),
          ref.read(hotRadarStoreProvider),
          () => ref.read(boardIntelligenceProvider),
        );
        final agentForum = ForumAgentContext(
          repository: repo,
          intelligenceSource: intelSource,
          profileStatsStore: ref.read(profileStatsStoreProvider),
          currentThreadId: threadId,
          currentThreadPosts: loaded.posts,
          currentPostIdsBySequence: seqMap,
        );
        final qaService = ThreadQaService(
          provider: provider,
          store: ref.read(threadQaStoreProvider),
          prompts: _buildPrompts(settings),
          usageLedger: ref.read(usageLedgerProvider),
          model: settings.llmModel.isEmpty
              ? 'gpt-6.1-terra'
              : settings.llmModel,
          budget: settings.toBudgetConfig(),
          webSearchConfig: webConfig,
          agentForum: agentForum,
        );
        _onStageProgress(
          taskId,
          AiStageProgress(
            stepIndex: 2,
            totalSteps: 2,
            fraction: 0.5,
            title: '生成追问回答',
            detail: '已整理 ${loaded.posts.length} 楼',
          ),
        );
        final result = await qaService.ask(
          boardName: boardName,
          threadId: threadId,
          turnIndex: turnIndex,
          focusedFloor: focusedFloor,
          siteId: repo.siteId,
          threadTitle: loaded.title,
          posts: loaded.posts,
          question: q,
          history: List<ThreadQaTurn>.of(history),
          focusedPostId: focusedPostId,
          webSearchEnabled: webConfig.isEnabled,
          onStepLedger: (s) => _onLedger(taskId, s, effectiveEffort),
          onToolSkipRequested: runtime.skippedTools.contains,
          onTextDelta: (delta) {
            _ensureStreamingPhase(taskId, '正在撰写回答…', effectiveEffort);
            _onStreamDelta(taskId, delta);
          },
          cancelToken: runtime.cancelToken,
        );
        _completeTask(
          taskId,
          resultSession: result.session,
          resultUsage: result.usage,
          resultPostIdsBySequence: result.postIdsBySequence,
          resultPostsById: <String, Post>{
            for (final p in loaded.posts) p.id: p,
          },
        );
      },
    );
    return slot;
  }

  AiTaskStartResult startThreadFollowupsRefresh({
    required String threadId,
    String? threadTitle,
    String? boardId,
    String summaryMd = '',
    int recentTurnCount = 0,
    LlmProviderBuilder? providerBuilder,
  }) {
    final taskId = threadFollowupsKey(threadId);
    final slot = _checkSlotAndDedup(taskId);
    if (slot.status != AiTaskStartStatus.started) return slot;

    final settings = ref.read(appSettingsProvider);
    // Dedicated 150-token followups refresh must not inherit high/medium
    // reasoning effort or hidden thinking tokens will starve the 3-line answer.
    final followupEffort =
        settings.llmReasoningEffort == LlmReasoningEffort.auto
        ? LlmReasoningEffort.auto
        : LlmReasoningEffort.none;
    final provider = _createProvider(
      settings,
      featureTag: 'thread_qa',
      effort: followupEffort,
      providerBuilder: providerBuilder,
    );
    if (provider == null) {
      return const AiTaskStartResult(
        status: AiTaskStartStatus.unconfigured,
        message: '请先在设置中配置兼容 OpenAI 的模型端点与模型名',
      );
    }

    final displayTitle = (threadTitle != null && threadTitle.trim().isNotEmpty)
        ? threadTitle.trim()
        : '帖子 #$threadId';
    final task = _createInitialTask(
      id: taskId,
      kind: AiTaskKind.threadFollowups,
      title: '换一批追问 · $displayTitle',
      shortTitle: _clipTitle(displayTitle, 10),
      targetRoute: AiTaskTargetRoute(
        threadId: threadId,
        boardId: boardId,
        threadTitle: displayTitle,
        openQaTab: true,
      ),
      effort: followupEffort,
      initialHeadline: '生成新一批追问',
      initialStageProgress: AiStageProgress(
        stepIndex: 1,
        totalSteps: 1,
        fraction: 0,
        title: '生成新一批追问',
        detail: '最近 ${recentTurnCount.clamp(0, 2)} 轮',
      ),
    );

    _launchTask(
      task: task,
      provider: provider,
      runner: (runtime) async {
        final repo = ref.read(forumRepositoryProvider);
        final boardName = ref.read(boardCatalogProvider).label(boardId);
        final qaService = ThreadQaService(
          provider: provider,
          store: ref.read(threadQaStoreProvider),
          prompts: _buildPrompts(settings),
          usageLedger: ref.read(usageLedgerProvider),
          model: settings.llmModel.isEmpty
              ? 'gpt-6.1-terra'
              : settings.llmModel,
          budget: settings.toBudgetConfig(),
          webSearchConfig: settings.toWebSearchConfig(),
        );
        final session = await qaService.refreshFollowups(
          repo.siteId,
          threadId,
          title: threadTitle ?? '',
          summary: summaryMd,
          boardName: boardName,
          cancelToken: runtime.cancelToken,
        );
        _completeTask(taskId, resultSession: session);
      },
    );
    return slot;
  }

  AiTaskStartResult startMemberProfile({
    required String userId,
    required String username,
    LlmReasoningEffort? effort,
    LlmProviderBuilder? providerBuilder,
  }) {
    final taskId = memberProfileKey(userId);
    final slot = _checkSlotAndDedup(taskId);
    if (slot.status != AiTaskStartStatus.started) return slot;

    final settings = ref.read(appSettingsProvider);
    final effectiveEffort = effort ?? settings.llmReasoningEffort;
    final provider = _createProvider(
      settings,
      featureTag: 'memberProfile',
      effort: effectiveEffort,
      providerBuilder: providerBuilder,
    );
    if (provider == null) {
      return const AiTaskStartResult(
        status: AiTaskStartStatus.unconfigured,
        message: '尚未配置 AI 模型密钥，请前往「设置 → AI 引擎」完成配置。',
      );
    }

    final displayName = username.trim().isEmpty
        ? 'UID $userId'
        : username.trim();
    final task = _createInitialTask(
      id: taskId,
      kind: AiTaskKind.memberProfile,
      title: '人物画像 · $displayName',
      shortTitle: _clipTitle(displayName, 10),
      targetRoute: AiTaskTargetRoute(userId: userId, username: displayName),
      effort: effectiveEffort,
      initialHeadline: '正在统计本地发言与抽样分析…',
      replayPayload: AiTaskReplayPayload(
        userId: userId,
        username: displayName,
        effort: effectiveEffort,
      ),
    );
    _launchTask(
      task: task,
      provider: provider,
      runner: (runtime) async {
        final agent = _buildResearchAgent(settings, provider: provider);
        final webOn = settings.toWebSearchConfig().isEnabled;
        final artifact = await agent.runMemberProfile(
          userId: userId,
          username: displayName,
          webSearchEnabled: webOn,
          cancelToken: runtime.cancelToken,
          onLedger: (s) => _onLedger(taskId, s, effectiveEffort),
          onDelta: (d) {
            _ensureStreamingPhase(taskId, '正在撰写人物志…', effectiveEffort);
            _onStreamDelta(taskId, d);
          },
          onToolSkipRequested: runtime.skippedTools.contains,
        );
        _completeTask(taskId, resultArtifact: artifact);
      },
    );
    return slot;
  }

  AiTaskStartResult startMemberProfileQa({
    required String userId,
    required String username,
    required String question,
    LivingArtifact? existingProfile,
    LlmReasoningEffort? effort,
    LlmProviderBuilder? providerBuilder,
  }) {
    final q = question.trim();
    if (q.isEmpty) {
      return const AiTaskStartResult(status: AiTaskStartStatus.unconfigured);
    }
    final taskId = memberProfileQaKey(userId);
    final slot = _checkSlotAndDedup(taskId);
    if (slot.status != AiTaskStartStatus.started) return slot;

    final settings = ref.read(appSettingsProvider);
    final effectiveEffort = effort ?? settings.llmReasoningEffort;
    final provider = _createProvider(
      settings,
      featureTag: 'memberProfileQa',
      effort: effectiveEffort,
      providerBuilder: providerBuilder,
    );
    if (provider == null) {
      return const AiTaskStartResult(
        status: AiTaskStartStatus.unconfigured,
        message: '尚未配置 AI 模型密钥，请前往「设置 → AI 引擎」完成配置。',
      );
    }

    final displayName = username.trim().isEmpty
        ? 'UID $userId'
        : username.trim();
    final task = _createInitialTask(
      id: taskId,
      kind: AiTaskKind.memberProfileQa,
      title: '追问 $displayName：${_clipTitle(q, 14)}',
      shortTitle: _clipTitle(displayName, 10),
      targetRoute: AiTaskTargetRoute(userId: userId, username: displayName),
      effort: effectiveEffort,
      initialHeadline: '正在检索该成员发言并核验回答…',
      activeQuestion: q,
      replayPayload: AiTaskReplayPayload(
        userId: userId,
        username: displayName,
        question: q,
        effort: effectiveEffort,
      ),
    );
    _launchTask(
      task: task,
      provider: provider,
      runner: (runtime) async {
        final agent = _buildResearchAgent(settings, provider: provider);
        final webOn = settings.toWebSearchConfig().isEnabled;
        final updated = await agent.runMemberProfileQa(
          userId: userId,
          username: displayName,
          question: q,
          existingProfile: existingProfile,
          webSearchEnabled: webOn,
          cancelToken: runtime.cancelToken,
          onLedger: (s) => _onLedger(taskId, s, effectiveEffort),
          onDelta: (d) {
            _ensureStreamingPhase(taskId, '正在整理溯源回答…', effectiveEffort);
            _onStreamDelta(taskId, d);
          },
          onToolSkipRequested: runtime.skippedTools.contains,
        );
        _completeTask(taskId, resultArtifact: updated);
      },
    );
    return slot;
  }

  /// Re-runs an interrupted task from its persisted [AiTaskReplayPayload].
  Future<AiTaskStartResult> replayInterruptedTask(
    String taskId, {
    LlmProviderBuilder? providerBuilder,
  }) async {
    final task = state.tasks[taskId];
    if (task == null || !task.isInterrupted) {
      return const AiTaskStartResult(status: AiTaskStartStatus.unconfigured);
    }
    final payload = task.replayPayload;
    if (payload == null) {
      dismissTask(taskId);
      return const AiTaskStartResult(status: AiTaskStartStatus.unconfigured);
    }
    dismissTask(taskId);
    final siteId = ref.read(forumRepositoryProvider).siteId;
    final artifactStore = ref.read(livingArtifactStoreProvider);
    switch (task.kind) {
      case AiTaskKind.dailyDelta:
        return startDailyRun(
          dateKey: payload.dateKey ?? localDateKey(DateTime.now()),
          isToday: true,
          effort: payload.effort,
          providerBuilder: providerBuilder,
        );
      case AiTaskKind.dailyHistorical:
        return startDailyRun(
          dateKey: payload.dateKey ?? localDateKey(DateTime.now()),
          isToday: false,
          effort: payload.effort,
          providerBuilder: providerBuilder,
        );
      case AiTaskKind.dossierCreate:
        return startDossierResearch(
          title: payload.dossierTitle ?? task.title,
          brief: payload.dossierBrief ?? '',
          pinned: payload.dossierPinned,
          boardScope: payload.boardScopeIds == null
              ? const BoardScope.all()
              : BoardScope.only(payload.boardScopeIds!),
          existingId: payload.dossierId,
          effort: payload.effort,
          providerBuilder: providerBuilder,
        );
      case AiTaskKind.dossierRefresh:
        final id = payload.dossierId ?? task.targetRoute.dossierId;
        final existing = id != null && id.isNotEmpty
            ? await artifactStore.load(siteId, id)
            : null;
        if (existing != null) {
          return startDossierRefresh(
            dossier: existing,
            effort: payload.effort,
            providerBuilder: providerBuilder,
          );
        }
        return startDossierResearch(
          title: payload.dossierTitle ?? task.title,
          brief: payload.dossierBrief ?? '',
          pinned: payload.dossierPinned,
          boardScope: payload.boardScopeIds == null
              ? const BoardScope.all()
              : BoardScope.only(payload.boardScopeIds!),
          existingId: id,
          effort: payload.effort,
          providerBuilder: providerBuilder,
        );
      case AiTaskKind.artifactQa:
        LivingArtifact? target;
        if (payload.dossierId != null && payload.dossierId!.isNotEmpty) {
          target = await artifactStore.load(siteId, payload.dossierId!);
        } else if (payload.dateKey != null && payload.dateKey!.isNotEmpty) {
          target = await artifactStore.loadDaily(siteId, payload.dateKey!);
        }
        return startHubQuestion(
          question: payload.question ?? '',
          targetArtifact: target,
          forceGlobal: target == null,
          currentDateKey: payload.dateKey,
          effort: payload.effort,
          providerBuilder: providerBuilder,
        );
      case AiTaskKind.globalQa:
        return startHubQuestion(
          question: payload.question ?? '',
          forceGlobal: true,
          currentDateKey: payload.dateKey,
          effort: payload.effort,
          providerBuilder: providerBuilder,
        );
      case AiTaskKind.threadSummary:
        return startThreadSummary(
          threadId: payload.threadId ?? task.targetRoute.threadId ?? '',
          threadTitle: payload.threadTitle ?? task.title,
          boardId: payload.boardId ?? task.targetRoute.boardId,
          mode: payload.summaryMode,
          forceRegenerate: payload.forceRegenerate,
          effort: payload.effort,
          providerBuilder: providerBuilder,
        );
      case AiTaskKind.threadQa:
        return startThreadQa(
          threadId: payload.threadId ?? task.targetRoute.threadId ?? '',
          question: payload.question ?? '',
          threadTitle: payload.threadTitle ?? task.title,
          boardId: payload.boardId ?? task.targetRoute.boardId,
          effort: payload.effort,
          providerBuilder: providerBuilder,
        );
      case AiTaskKind.threadFollowups:
        return startThreadFollowupsRefresh(
          threadId: payload.threadId ?? task.targetRoute.threadId ?? '',
          threadTitle: payload.threadTitle ?? task.title,
          boardId: payload.boardId ?? task.targetRoute.boardId,
          providerBuilder: providerBuilder,
        );
      case AiTaskKind.memberProfile:
        return startMemberProfile(
          userId: payload.userId ?? task.targetRoute.userId ?? '',
          username: payload.username ?? task.targetRoute.username ?? '',
          effort: payload.effort,
          providerBuilder: providerBuilder,
        );
      case AiTaskKind.memberProfileQa:
        return startMemberProfileQa(
          userId: payload.userId ?? task.targetRoute.userId ?? '',
          username: payload.username ?? task.targetRoute.username ?? '',
          question: payload.question ?? '',
          effort: payload.effort,
          providerBuilder: providerBuilder,
        );
    }
  }

  // ── Internal Execution & State Transitions ────────────────────────────────

  AiManagedTask _createInitialTask({
    required String id,
    required AiTaskKind kind,
    required String title,
    required String shortTitle,
    required AiTaskTargetRoute targetRoute,
    required LlmReasoningEffort effort,
    required String initialHeadline,
    AiStageProgress? initialStageProgress,
    bool retryFullSummary = false,
    String activeQuestion = '',
    String? focusedPostId,
    int? focusedFloor,
    AiTaskReplayPayload? replayPayload,
  }) {
    final now = _nowMs;
    return AiManagedTask(
      id: id,
      kind: kind,
      title: title,
      shortTitle: shortTitle,
      targetRoute: targetRoute,
      status: AiTaskStatus.running,
      startedAtMs: now,
      updatedAtMs: now,
      effort: effort,
      ledger: AiStepLedgerSnapshot(
        phase: AiRunPhase.tooling,
        steps: const <AiStepEntry>[],
        elapsedMs: 0,
        headline: initialHeadline,
        effortLabel: effort == LlmReasoningEffort.auto
            ? null
            : effort.shortLabel,
      ),
      stageProgress: initialStageProgress,
      retryFullSummary: retryFullSummary,
      activeQuestion: activeQuestion,
      focusedPostId: focusedPostId,
      focusedFloor: focusedFloor,
      replayPayload: replayPayload,
    );
  }

  void _launchTask({
    required AiManagedTask task,
    required LlmProvider provider,
    required Future<void> Function(_ActiveTaskRuntime runtime) runner,
  }) {
    _maybeRequestNotificationPermissionOnce();
    final oldRuntime = _runtimes.remove(task.id);
    oldRuntime?.dispose();

    final runtime = _ActiveTaskRuntime(
      cancelToken: LlmCancelToken(),
      streamBuffer: AiTextBuffer(),
      skippedTools: <String>{},
    )..provider = provider;
    _runtimes[task.id] = runtime;

    final next = Map<String, AiManagedTask>.of(state.tasks);
    next[task.id] = task;
    state = state.copyWith(
      tasks: next,
      pillCollapsed: false,
      clearLastBlockedNotice: true,
    );
    _persistActiveDrafts(force: true);
    _pushBackgroundProgressIfNeeded(force: true);

    unawaited(_executeTask(task.id, runtime, provider, runner));
  }

  Future<void> _executeTask(
    String taskId,
    _ActiveTaskRuntime runtime,
    LlmProvider provider,
    Future<void> Function(_ActiveTaskRuntime runtime) runner,
  ) async {
    try {
      await runner(runtime);
    } on LlmCancelledException {
      _markTerminal(taskId, AiTaskStatus.cancelled);
    } on LlmOutputLimitException catch (error) {
      _markTerminal(
        taskId,
        AiTaskStatus.failed,
        outputLimitError: error,
        error: error,
      );
    } on LlmBudgetExceededException catch (error) {
      _markTerminal(
        taskId,
        AiTaskStatus.failed,
        budgetExceeded: true,
        error: error.message,
      );
    } catch (error) {
      if (runtime.cancelToken.isCancelled) {
        _markTerminal(taskId, AiTaskStatus.cancelled);
      } else {
        _markTerminal(taskId, AiTaskStatus.failed, error: error);
      }
    } finally {
      provider.close();
      if (identical(_runtimes[taskId], runtime)) {
        _runtimes.remove(taskId);
        runtime.dispose();
      }
      if (!_disposed && ref.mounted) {
        _persistActiveDrafts(force: true);
        _syncBackgroundServiceAfterTaskTransition();
      }
    }
  }

  void _onLedger(
    String taskId,
    AiStepLedgerSnapshot snapshot,
    LlmReasoningEffort effort,
  ) {
    if (_disposed || !ref.mounted) return;
    final existing = state.tasks[taskId];
    if (existing == null || !existing.isRunning) return;
    final resolvedEffort =
        snapshot.effortLabel ??
        (effort == LlmReasoningEffort.auto ? null : effort.shortLabel);
    final normalized = resolvedEffort == snapshot.effortLabel
        ? snapshot
        : AiStepLedgerSnapshot(
            phase: snapshot.phase,
            steps: snapshot.steps,
            elapsedMs: snapshot.elapsedMs,
            headline: snapshot.headline,
            receiptSummary: snapshot.receiptSummary,
            effortLabel: resolvedEffort,
            fraction: snapshot.fraction,
          );
    final now = _nowMs;
    final next = Map<String, AiManagedTask>.of(state.tasks);
    next[taskId] = existing.copyWith(
      ledger: normalized,
      updatedAtMs: now,
      elapsedMs: existing.liveElapsedMs(now),
    );
    state = state.copyWith(tasks: next);
    _persistActiveDrafts();
    _pushBackgroundProgressIfNeeded();
  }

  void _onStageProgress(String taskId, AiStageProgress progress) {
    if (_disposed || !ref.mounted) return;
    final existing = state.tasks[taskId];
    if (existing == null || !existing.isRunning) return;
    final now = _nowMs;
    final next = Map<String, AiManagedTask>.of(state.tasks);
    next[taskId] = existing.copyWith(
      stageProgress: progress,
      updatedAtMs: now,
      elapsedMs: existing.liveElapsedMs(now),
    );
    state = state.copyWith(tasks: next);
    _pushBackgroundProgressIfNeeded();
  }

  void _ensureStreamingPhase(
    String taskId,
    String headline,
    LlmReasoningEffort effort,
  ) {
    if (_disposed || !ref.mounted) return;
    final existing = state.tasks[taskId];
    if (existing == null || !existing.isRunning) return;
    if (existing.ledger?.phase == AiRunPhase.streaming) return;
    final now = _nowMs;
    final next = Map<String, AiManagedTask>.of(state.tasks);
    next[taskId] = existing.copyWith(
      ledger: AiStepLedgerSnapshot(
        phase: AiRunPhase.streaming,
        headline: headline,
        steps: existing.ledger?.steps ?? const <AiStepEntry>[],
        elapsedMs: existing.liveElapsedMs(now),
        effortLabel: effort == LlmReasoningEffort.auto
            ? null
            : effort.shortLabel,
        fraction: 0.9,
      ),
      updatedAtMs: now,
      elapsedMs: existing.liveElapsedMs(now),
    );
    state = state.copyWith(tasks: next);
    _pushBackgroundProgressIfNeeded();
  }

  void _onStreamDelta(String taskId, String delta) {
    final runtime = _runtimes[taskId];
    if (runtime == null || runtime.cancelToken.isCancelled) return;
    // Append directly to the task's orchestrator-owned AiTextBuffer (40ms
    // batched ValueNotifier). Because the buffer lives in the orchestrator,
    // remounted widgets immediately recover all streamed text WITHOUT forcing
    // Riverpod state rebuilds of surrounding chrome/footers on every delta!
    runtime.streamBuffer.append(delta);
  }

  void _completeTask(
    String taskId, {
    LivingArtifact? resultArtifact,
    StoredSummary? resultSummary,
    StoredThreadQaSession? resultSession,
    LlmUsage? resultUsage,
    Map<int, String>? resultPostIdsBySequence,
    Map<String, Post>? resultPostsById,
    String? updatedTitle,
    AiTaskTargetRoute? updatedRoute,
  }) {
    if (_disposed || !ref.mounted) return;
    final existing = state.tasks[taskId];
    if (existing == null) return;
    final now = _nowMs;
    final finalRoute = updatedRoute ?? existing.targetRoute;
    final completedTask = existing.copyWith(
      title: updatedTitle ?? existing.title,
      shortTitle: updatedTitle != null
          ? _clipTitle(updatedTitle, 10)
          : existing.shortTitle,
      targetRoute: finalRoute,
      status: AiTaskStatus.completed,
      updatedAtMs: now,
      elapsedMs: existing.liveElapsedMs(now),
      streamedText: '',
      resultArtifact: resultArtifact,
      resultSummary: resultSummary,
      resultSession: resultSession,
      resultUsage: resultUsage,
      resultPostIdsBySequence: resultPostIdsBySequence,
      resultPostsById: resultPostsById,
      clearError: true,
      clearOutputLimitError: true,
      budgetExceeded: false,
    );
    final unread =
        completedTask.kind != AiTaskKind.threadFollowups &&
        !_isUserViewingTask(completedTask);
    final finalized = completedTask.copyWith(unreadCompleted: unread);

    final next = Map<String, AiManagedTask>.of(state.tasks);
    next[taskId] = finalized;
    state = state.copyWith(
      tasks: next,
      pillCollapsed: unread ? false : state.pillCollapsed,
    );

    if (_isBackgrounded && completedTask.kind != AiTaskKind.threadFollowups) {
      final bridge = ref.read(aiBackgroundBridgeProvider);
      if (bridge.isSupported) {
        unawaited(
          bridge.notifyCompleted(
            AiBackgroundCompletionPayload(
              taskId: taskId,
              title: '${finalized.shortTitle}已成稿',
              summary: '研究已成稿 · 点击查看「${finalized.title}」',
            ),
          ),
        );
      }
    }
  }

  void _markTerminal(
    String taskId,
    AiTaskStatus status, {
    Object? error,
    LlmOutputLimitException? outputLimitError,
    bool budgetExceeded = false,
  }) {
    if (_disposed || !ref.mounted) return;
    final existing = state.tasks[taskId];
    if (existing == null || existing.status.isTerminal) return;
    final now = _nowMs;
    final next = Map<String, AiManagedTask>.of(state.tasks);
    next[taskId] = existing.copyWith(
      status: status,
      updatedAtMs: now,
      elapsedMs: existing.liveElapsedMs(now),
      error: error,
      outputLimitError: outputLimitError,
      budgetExceeded: budgetExceeded,
    );
    state = state.copyWith(tasks: next);
  }

  void _syncBackgroundServiceAfterTaskTransition() {
    if (_disposed || !ref.mounted) return;
    final bridge = ref.read(aiBackgroundBridgeProvider);
    if (!bridge.isSupported) return;
    if (!state.hasActiveTasks) {
      if (_fgsActive) {
        _fgsActive = false;
        unawaited(bridge.leaveBackgroundKeepAlive());
      }
      return;
    }
    if (_isBackgrounded && _fgsActive) {
      _pushBackgroundProgressIfNeeded(force: true);
    }
  }

  void _pushBackgroundProgressIfNeeded({bool force = false}) {
    if (_disposed || !ref.mounted) return;
    if (!_isBackgrounded || !_fgsActive) return;
    final bridge = ref.read(aiBackgroundBridgeProvider);
    if (!bridge.isSupported) return;
    final now = _clock();
    if (!force &&
        _lastProgressPushAt != null &&
        now.difference(_lastProgressPushAt!) < const Duration(seconds: 1)) {
      return;
    }
    final payload = _buildProgressPayload();
    if (payload == null) return;
    _lastProgressPushAt = now;
    unawaited(bridge.updateProgress(payload));
  }

  AiBackgroundProgressPayload? _buildProgressPayload() {
    final running = state.runningTasks;
    if (running.isEmpty) return null;
    final primary = running.first;
    final nowMs = _nowMs;
    final completedSteps =
        primary.ledger?.completedCount ?? primary.stageProgress?.stepIndex ?? 0;
    final totalSteps =
        primary.ledger?.steps.length ?? primary.stageProgress?.totalSteps ?? 0;
    final elapsedSec = (primary.liveElapsedMs(nowMs) / 1000).round();
    final stepPart = primary.stepRatioLabel.isNotEmpty
        ? ' · ${primary.stepRatioLabel}'
        : '';
    final detail = running.length > 1
        ? '${running.length} 项任务并行 · ${primary.currentStepHeadline}$stepPart · ${elapsedSec}s'
        : '${primary.currentStepHeadline}$stepPart · ${elapsedSec}s';
    return AiBackgroundProgressPayload(
      taskId: primary.id,
      title: running.length > 1
          ? 'Dejavu AI · ${running.length} 项任务运行中'
          : 'Dejavu AI · ${primary.shortTitle}',
      detail: detail,
      activeCount: running.length,
      completedSteps: completedSteps,
      totalSteps: totalSteps,
      elapsedSeconds: elapsedSec,
      indeterminate: totalSteps <= 0,
    );
  }

  Map<String, AiManagedTask> _loadInterruptedDrafts() {
    try {
      final prefs = ref.read(appDependenciesProvider).prefs;
      final raw = prefs.getString(_kInterruptedDraftsKey);
      if (raw == null || raw.trim().isEmpty) {
        return const <String, AiManagedTask>{};
      }
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <String, AiManagedTask>{};
      final out = <String, AiManagedTask>{};
      for (final item in decoded) {
        if (item is Map) {
          final task = AiManagedTask.fromInterruptedDraftJson(
            Map<String, dynamic>.from(item),
          );
          if (task.id.isNotEmpty) {
            out[task.id] = task;
          }
        }
      }
      return out;
    } catch (_) {
      return const <String, AiManagedTask>{};
    }
  }

  void _persistActiveDrafts({bool force = false}) {
    if (_disposed || !ref.mounted) return;
    final now = _clock();
    if (!force &&
        _lastDraftSaveAt != null &&
        now.difference(_lastDraftSaveAt!) < const Duration(seconds: 2)) {
      return;
    }
    _lastDraftSaveAt = now;
    try {
      final prefs = ref.read(appDependenciesProvider).prefs;
      final persistable = state.tasks.values
          .where((t) => t.isRunning || t.isInterrupted)
          .map((t) => t.toInterruptedDraftJson())
          .toList();
      if (persistable.isEmpty) {
        unawaited(prefs.remove(_kInterruptedDraftsKey));
      } else {
        unawaited(
          prefs.setString(_kInterruptedDraftsKey, jsonEncode(persistable)),
        );
      }
    } catch (_) {}
  }

  void _disposeAllRuntimes() {
    _disposed = true;
    for (final runtime in _runtimes.values) {
      runtime.cancelToken.cancel();
      runtime.provider?.close();
      runtime.dispose();
    }
    _runtimes.clear();
  }

  static String _clipTitle(String raw, int maxChars) {
    final trimmed = raw.trim();
    if (trimmed.length <= maxChars) return trimmed;
    return '${trimmed.substring(0, maxChars - 1)}…';
  }
}

final aiTaskOrchestratorProvider =
    NotifierProvider<AiTaskOrchestrator, AiOrchestratorState>(
      AiTaskOrchestrator.new,
      name: 'aiTaskOrchestratorProvider',
    );
