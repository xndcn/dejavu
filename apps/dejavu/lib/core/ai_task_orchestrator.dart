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
import '../features/ai_studio/reader_memory_sheet.dart';
import '../features/ai_studio/streaming_markdown.dart';
import '../features/reader/thread_reader_pane.dart';
import 'ai_background_service.dart';
import 'ai_image_loader_bridge.dart';
import 'providers.dart';
import 'settings_state.dart';

/// All 9 supported Dejavu AI workflows managed by [AiTaskOrchestrator].
enum AiTaskKind {
  dailyDelta,
  dailyHistorical,
  artifactQa,
  globalQa,
  threadSummary,
  threadQa,
  threadFollowups,
  memberProfile,
  imageReading,
  memberProfileQa;

  bool get isIntelligenceHubTask => switch (this) {
    AiTaskKind.dailyDelta ||
    AiTaskKind.dailyHistorical ||
    AiTaskKind.artifactQa => true,
    _ => false,
  };

  bool get isDailyTask =>
      this == AiTaskKind.dailyDelta || this == AiTaskKind.dailyHistorical;

  bool get isAiSearchTask => this == AiTaskKind.globalQa;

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
    this.searchArtifactId,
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
  final String? searchArtifactId;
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
    if (searchArtifactId != null) 'searchArtifactId': searchArtifactId,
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
      searchArtifactId: json['searchArtifactId'] as String?,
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
    this.searchArtifactId,
    this.includeRemoteForum = false,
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
  final String? searchArtifactId;
  final bool includeRemoteForum;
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
    if (searchArtifactId != null) 'searchArtifactId': searchArtifactId,
    if (includeRemoteForum) 'includeRemoteForum': true,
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
      searchArtifactId: json['searchArtifactId'] as String?,
      includeRemoteForum: json['includeRemoteForum'] == true,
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
    this.restoredProgress,
    this.stageProgress,
    this.streamingCatchupEdition,
    this.streamingRecap,
    this.streamingActiveSection,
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
  final ({int completed, int total, String headline})? restoredProgress;
  final AiStageProgress? stageProgress;
  final CatchupEdition? streamingCatchupEdition;
  final DayRecap? streamingRecap;
  final String? streamingActiveSection;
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
    if (restoredProgress case final p?) {
      return p.total > 0 ? '${p.completed}/${p.total}' : '';
    }
    final l = ledger;
    if (l != null && l.steps.length > 1) {
      final active = l.activeStep != null ? 1 : 0;
      final current = (l.completedCount + active).clamp(1, l.steps.length);
      return '$current/$_totalSteps';
    }
    final p = stageProgress;
    if (p != null && p.totalSteps > 1) {
      return '${p.stepIndex}/${p.totalSteps}';
    }
    return '';
  }

  /// Concise current step headline for pills, cards, and notifications.
  String get currentStepHeadline {
    if (restoredProgress case final p?) {
      if (p.total > 0) return '上次研究意外中断（已执行 $stepRatioLabel 步）';
      if (p.completed > 0) return '上次研究意外中断（已执行 ${p.completed} 步）';
      return p.headline.isEmpty ? '上次研究意外中断' : '上次研究意外中断 · ${p.headline}';
    }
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
      AiTaskKind.imageReading => '正在读图…',
      AiTaskKind.dailyDelta => '正在追平社区新讨论…',
      AiTaskKind.dailyHistorical => '正在生成日终回顾…',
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
    CatchupEdition? streamingCatchupEdition,
    DayRecap? streamingRecap,
    String? streamingActiveSection,
    bool clearStreamingCatchupEdition = false,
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
    restoredProgress: restoredProgress,
    ledger: clearLedger ? null : (ledger ?? this.ledger),
    stageProgress: clearStageProgress
        ? null
        : (stageProgress ?? this.stageProgress),
    streamingRecap: clearStreamingCatchupEdition
        ? null
        : streamingRecap ?? this.streamingRecap,
    streamingActiveSection: clearStreamingCatchupEdition
        ? null
        : streamingRecap != null || streamingCatchupEdition != null
        ? streamingActiveSection
        : this.streamingActiveSection,
    streamingCatchupEdition: clearStreamingCatchupEdition
        ? null
        : (streamingCatchupEdition ?? this.streamingCatchupEdition),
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
    'completedSteps':
        restoredProgress?.completed ??
        ledger?.completedCount ??
        stageProgress?.stepIndex ??
        0,
    'totalSteps': restoredProgress?.total ?? _totalSteps,
    'headline': restoredProgress?.headline ?? currentStepHeadline,
    if (replayPayload != null) 'replay': replayPayload!.toJson(),
  };

  // A stage ledger only contains the stages encountered so far.
  int get _totalSteps {
    final steps = ledger?.steps;
    final planned = stageProgress?.totalSteps ?? 0;
    if (steps == null || steps.isEmpty) return planned;
    if (planned > steps.length && steps.last.id.startsWith('stage_')) {
      return planned;
    }
    return steps.length;
  }

  factory AiManagedTask.fromInterruptedDraftJson(Map<String, dynamic> json) {
    final kind = AiTaskKind.values.firstWhere(
      (k) => k.name == json['kind'],
      orElse: () => throw const FormatException('unknown task kind'),
    );
    final completedSteps = (json['completedSteps'] as num?)?.toInt() ?? 0;
    final totalSteps = (json['totalSteps'] as num?)?.toInt() ?? 0;
    if (completedSteps < 0 ||
        totalSteps < 0 ||
        (totalSteps > 0 && completedSteps > totalSteps)) {
      throw const FormatException('invalid task progress');
    }
    final headline = json['headline']?.toString() ?? '';
    final routeJson = json['targetRoute'] is Map
        ? Map<String, dynamic>.from(json['targetRoute'] as Map)
        : const <String, dynamic>{};
    final replayJson = json['replay'] is Map
        ? Map<String, dynamic>.from(json['replay'] as Map)
        : null;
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
      restoredProgress: (
        completed: completedSteps,
        total: totalSteps,
        headline: headline,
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
  bool get hasRunningAiSearch =>
      tasks.values.any((t) => t.isRunning && t.kind.isAiSearchTask);
  bool get hasUnreadAiSearch => tasks.values.any(
    (t) => t.isCompleted && t.unreadCompleted && t.kind.isAiSearchTask,
  );

  bool get hasRunningHubTask =>
      tasks.values.any((t) => t.isRunning && t.kind.isIntelligenceHubTask);
  bool get hasUnreadHubTask => tasks.values.any(
    (t) => t.isCompleted && t.unreadCompleted && t.kind.isIntelligenceHubTask,
  );

  AiManagedTask? taskById(String taskId) => tasks[taskId];

  List<AiManagedTask> summaryTasksForThread(String threadId) {
    final result = tasks.values
        .where(
          (t) =>
              t.kind == AiTaskKind.threadSummary &&
              t.targetRoute.threadId == threadId,
        )
        .toList();
    result.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return result;
  }

  AiManagedTask? summaryTaskForThread(String threadId, SummaryMode mode) {
    final exact =
        tasks[AiTaskOrchestrator.threadSummaryKey(threadId, mode: mode)];
    if (exact != null) return exact;
    final legacy = tasks[AiTaskOrchestrator.threadSummaryKey(threadId)];
    if (legacy != null &&
        (legacy.targetRoute.summaryMode == null ||
            legacy.targetRoute.summaryMode == mode)) {
      return legacy;
    }
    return null;
  }

  AiManagedTask? runningTaskForThread(String threadId) {
    AiManagedTask? runningSummary;
    for (final t in tasks.values) {
      if (t.kind == AiTaskKind.threadSummary &&
          t.targetRoute.threadId == threadId &&
          t.isRunning) {
        if (runningSummary == null ||
            t.updatedAtMs > runningSummary.updatedAtMs) {
          runningSummary = t;
        }
      }
    }
    if (runningSummary != null) return runningSummary;
    final qa = tasks[AiTaskOrchestrator.threadQaKey(threadId)];
    if (qa != null && qa.isRunning) return qa;
    final followups = tasks[AiTaskOrchestrator.threadFollowupsKey(threadId)];
    if (followups != null && followups.isRunning) return followups;
    return null;
  }

  AiManagedTask? unreadCompletedTaskForThread(String threadId) {
    AiManagedTask? unreadSummary;
    for (final t in tasks.values) {
      if (t.kind == AiTaskKind.threadSummary &&
          t.targetRoute.threadId == threadId &&
          t.isCompleted &&
          t.unreadCompleted) {
        if (unreadSummary == null ||
            t.updatedAtMs > unreadSummary.updatedAtMs) {
          unreadSummary = t;
        }
      }
    }
    if (unreadSummary != null) return unreadSummary;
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
    this.hubBoardId,
  });

  final int navTab;
  final bool onThreadRoute;
  final String? activeThreadId;
  final bool threadStudioOpen;
  final String? hubDateKey;
  final String? hubBoardId;

  AiActiveViewContext copyWith({
    int? navTab,
    bool? onThreadRoute,
    String? activeThreadId,
    bool clearActiveThreadId = false,
    bool? threadStudioOpen,
    String? hubDateKey,
    String? hubBoardId,
  }) => AiActiveViewContext(
    navTab: navTab ?? this.navTab,
    onThreadRoute: onThreadRoute ?? this.onThreadRoute,
    activeThreadId: clearActiveThreadId
        ? null
        : (activeThreadId ?? this.activeThreadId),
    threadStudioOpen: threadStudioOpen ?? this.threadStudioOpen,
    hubDateKey: hubDateKey ?? this.hubDateKey,
    hubBoardId: hubBoardId ?? this.hubBoardId,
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

/// Persisted active board tab in AI Daily Intelligence Hub.
/// Defaults to the first visible root board and auto-recovers if the selected
/// board is later hidden by the user.
class _SelectedHubBoardIdNotifier extends Notifier<String> {
  @override
  String build() {
    final visible = ref.read(visibleRootBoardsProvider);
    ref.listen<List<Board>>(visibleRootBoardsProvider, (_, next) {
      if (next.isEmpty) return;
      if (!next.any((b) => b.id == state)) {
        state = next.first.id;
      }
    });
    return visible.firstOrNull?.id ??
        ref.read(boardCatalogProvider).roots.firstOrNull?.id ??
        '';
  }

  void set(String boardId) => state = boardId;
}

final selectedHubBoardIdProvider =
    NotifierProvider<_SelectedHubBoardIdNotifier, String>(
      _SelectedHubBoardIdNotifier.new,
      name: 'selectedHubBoardIdProvider',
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
  final Map<String, int> stepStartedAtMs = <String, int>{};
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
  static const String _kNotifPermRequestedKey =
      'dejavu.ai.notif_permission_requested';

  static String dailyKey(String dateKey, {String? boardId}) =>
      LivingArtifact.dailyId(dateKey, boardId: boardId);
  static String artifactQaKey(String artifactId) => 'artifact_qa:$artifactId';
  static String get globalQaKey => 'global_qa';
  static String threadSummaryKey(String threadId, {SummaryMode? mode}) =>
      mode == null
      ? 'thread_summary:$threadId'
      : 'thread_summary:$threadId:${mode.name}';
  static String threadQaKey(String threadId) => 'thread_qa:$threadId';
  static String threadFollowupsKey(String threadId) =>
      'thread_followups:$threadId';
  static String memberProfileKey(String userId) => 'member_profile:$userId';
  static String memberProfileQaKey(String userId) =>
      'member_profile_qa:$userId';

  final Map<String, _ActiveTaskRuntime> _runtimes =
      <String, _ActiveTaskRuntime>{};
  bool _disposed = false;
  Completer<void>? _pendingResume;
  bool get _isBackgrounded => _pendingResume != null;
  bool _fgsActive = false;
  DateTime? _lastProgressPushAt;
  DateTime? _lastDraftSaveAt;
  AiActiveViewContext _viewContext = const AiActiveViewContext();
  String? _openMemberDossierUserId;
  bool _aiSearchSheetOpen = false;
  String? _openAiSearchArtifactId;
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
      hubBoardId: context.hubBoardId ?? _viewContext.hubBoardId,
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
    if (task.kind.isAiSearchTask) {
      if (!_aiSearchSheetOpen) return false;
      final targetId = task.targetRoute.searchArtifactId;
      return targetId == null ||
          _openAiSearchArtifactId == null ||
          _openAiSearchArtifactId == targetId;
    }
    if (task.kind.isMemberProfileTask) {
      return _openMemberDossierUserId != null &&
          _openMemberDossierUserId == task.targetRoute.userId;
    }
    if (task.kind == AiTaskKind.imageReading) {
      return !task.isRunning && v.activeThreadId == task.targetRoute.threadId;
    }
    if (task.kind.isThreadTask) {
      return v.activeThreadId == task.targetRoute.threadId &&
          v.threadStudioOpen;
    }
    if (v.onThreadRoute || v.navTab != 1) return false;
    if (task.kind.isDailyTask) {
      final currentDate = v.hubDateKey ?? ref.read(selectedHubDateProvider);
      final dateMatches =
          task.targetRoute.dateKey == null ||
          currentDate == task.targetRoute.dateKey;
      final currentBoard = v.hubBoardId ?? ref.read(selectedHubBoardIdProvider);
      final boardMatches =
          task.targetRoute.boardId == null ||
          currentBoard == task.targetRoute.boardId;
      return dateMatches && boardMatches;
    }
    if (task.kind == AiTaskKind.artifactQa) {
      if (task.targetRoute.dateKey != null) {
        final currentDate = v.hubDateKey ?? ref.read(selectedHubDateProvider);
        return currentDate == task.targetRoute.dateKey;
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
    );
  }

  void setOpenMemberDossier(String? userId) {
    if (_disposed || !ref.mounted) return;
    _openMemberDossierUserId = userId;
    if (userId != null) {
      _clearUnreadMatchingView();
    }
  }

  void setAiSearchSheetOpen({required bool open, String? artifactId}) {
    if (_disposed || !ref.mounted) return;
    _aiSearchSheetOpen = open;
    _openAiSearchArtifactId = open ? artifactId : null;
    if (open) {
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
    for (final entry in state.tasks.entries) {
      final t = entry.value;
      if (t.kind.isThreadTask &&
          t.targetRoute.threadId == threadId &&
          t.unreadCompleted) {
        next[entry.key] = t.copyWith(unreadCompleted: false);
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
    unawaited(_persistActiveDrafts(force: true));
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
    if (toolName == 'view_image') runtime.cancelToken.skipImages();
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
        clearStreamingCatchupEdition: true,
        updatedAtMs: now,
        elapsedMs: existing.liveElapsedMs(now),
      );
      state = state.copyWith(tasks: next);
      unawaited(_persistActiveDrafts(force: true));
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
    _pendingResume ??= Completer<void>();
    if (!alreadyBackgrounded) {
      final saved = _persistActiveDrafts(force: true);
      await (_enterBackgroundIfNeeded(), saved).wait;
      return;
    }
    await _enterBackgroundIfNeeded();
  }

  Future<void> _enterBackgroundIfNeeded() async {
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
    _pendingResume?.complete();
    _pendingResume = null;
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
      final parsed = LivingArtifact.parseDailyId(trimmed);
      final dateKey = parsed?.dateKey ?? '';
      final boardId = parsed?.boardId;
      return AiManagedTask(
        id: trimmed,
        kind: AiTaskKind.dailyDelta,
        title: dateKey.isEmpty ? '社区日报' : '$dateKey 社区日报',
        shortTitle: '社区日报',
        targetRoute: AiTaskTargetRoute(
          dateKey: dateKey.isEmpty ? null : dateKey,
          boardId: boardId,
        ),
        status: AiTaskStatus.completed,
        startedAtMs: now,
        updatedAtMs: now,
      );
    }
    if (trimmed.startsWith('thread_summary:')) {
      final rest = trimmed.substring('thread_summary:'.length);
      if (rest.isEmpty) return null;
      final sep = rest.indexOf(':');
      final tid = sep < 0 ? rest : rest.substring(0, sep);
      final modeName = sep < 0 ? '' : rest.substring(sep + 1);
      if (tid.isEmpty) return null;
      return AiManagedTask(
        id: trimmed,
        kind: AiTaskKind.threadSummary,
        title: '帖子 #$tid',
        shortTitle: '帖子 #$tid',
        targetRoute: AiTaskTargetRoute(
          threadId: tid,
          openQaTab: false,
          summaryMode: modeName.isEmpty ? null : SummaryMode(modeName),
        ),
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
      final parsed = LivingArtifact.parseDailyId(artId);
      return AiManagedTask(
        id: trimmed,
        kind: AiTaskKind.artifactQa,
        title: '日报追问',
        shortTitle: '日报追问',
        targetRoute: AiTaskTargetRoute(
          dateKey: parsed?.dateKey,
          boardId: parsed?.boardId,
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
        title: 'AI 搜索',
        shortTitle: 'AI 搜索',
        targetRoute: const AiTaskTargetRoute(),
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
      unawaited(_persistActiveDrafts(force: true));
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
          onVisionNegotiated: (url, model, supported) => unawaited(
            ref
                .read(appSettingsProvider.notifier)
                .recordVision(url, model, supported),
          ),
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
      .prompts(store: ref.read(promptOverrideStoreProvider));

  ForumResearchAgent _buildResearchAgent(
    AppSettings settings, {
    required LlmProvider provider,
    List<String>? visibleBoardIds,
  }) {
    final repo = ref.read(forumRepositoryProvider);
    final effectiveVisible =
        visibleBoardIds ?? ref.read(visibleRootBoardIdsProvider);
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
      visibleBoardIds: effectiveVisible,
    );
    return ForumResearchAgent(
      pendingResume: () => _pendingResume?.future,
      imageService: _images(settings, provider),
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

    // Sparse pages (especially a lone tail) cannot prove completeness.
    // Reuse each cached interior page and revalidate the tail through SWR.
    final pages = Map.of(await repo.loadCachedThreadPages(threadId));
    var total = await repo.cachedThreadPageCount(threadId) ?? 1;
    final scope = 'ai_task:$threadId';
    for (var p = 1; p <= total; p++) {
      cancelToken.check();
      if (p != total && pages.containsKey(p)) continue;
      reportProgress(
        AiStageProgress(
          stepIndex: 1,
          totalSteps: 2,
          fraction: 0.5 * (p - 1) / total,
          title: '加载全帖楼层',
          detail: '正在获取第 $p/$total 页',
        ),
      );
      final page = await _withTransientRetry(
        cancelToken: cancelToken,
        action: () => repo.loadThreadPage(
          threadId,
          PageNumber(p),
          cancellation: cancelToken,
          scope: scope,
          allowStale: true,
        ),
      );
      cancelToken.check();
      if (page.page != p && p <= page.totalPages) {
        throw ParseException('未能取得第 $p 页');
      }
      if (page.title.isNotEmpty) title = page.title;
      if (page.boardId?.isNotEmpty == true) boardId = page.boardId!;
      total = page.totalPages;
      pages[page.page] = page.posts;
    }
    final byId = <String, Post>{
      for (var n = 1; n <= total; n++)
        for (final post in pages[n] ?? const <Post>[])
          if (!post.isDeleted) post.id: post,
    };
    final merged = byId.values.toList()
      ..sort((a, b) => a.sortKey.compareTo(b.sortKey));
    return (title: title, boardId: boardId, posts: merged);
  }

  /// Locate the exact last summarized post. A count is not a page locator:
  /// deletions may have moved it and the preceding pages may have been evicted.
  Future<({String title, String boardId, List<Post> posts})?> _summarySuffix({
    required StoredSummary base,
    required String boardId,
    required String title,
    required LlmCancelToken token,
    required ProgressCallback report,
  }) async {
    final id = base.postIdsBySequence[base.coveredPostCount];
    if (id == null || id.isEmpty) return null;
    final repo = ref.read(forumRepositoryProvider);
    Future<ThreadPage> fetch(PageLocator locator) => _withTransientRetry(
      cancelToken: token,
      action: () => repo.loadThreadPage(
        base.threadId,
        locator,
        force: locator is ContainingPost,
        cancellation: token,
        scope: 'ai_task:${base.threadId}',
        allowStale: true,
      ),
    );
    token.check();
    report(
      AiStageProgress(
        stepIndex: 1,
        totalSteps: 2,
        fraction: 0,
        title: '核对上次总结位置',
        detail: '上次覆盖 ${base.coveredPostCount} 楼',
      ),
    );
    ThreadPage page;
    try {
      page = await fetch(ContainingPost(id));
    } on ForbiddenException {
      return null;
    } on ParseException {
      return null;
    }
    token.check();
    if (!page.posts.any(
      (p) =>
          !p.isDeleted && p.id == id && p.sortKey == base.coveredUntilSortKey,
    )) {
      return null;
    }
    if (page.boardId?.isNotEmpty == true && page.boardId != boardId) {
      return null;
    }
    final start = page.page;
    final updatedTitle = page.title.isNotEmpty ? page.title : title;
    final byId = <String, Post>{};
    while (true) {
      token.check();
      for (final p in page.posts) {
        if (!p.isDeleted && p.sortKey >= base.coveredUntilSortKey) {
          byId[p.id] = p;
        }
      }
      if (page.page >= page.totalPages) break;
      final next = page.page + 1;
      report(
        AiStageProgress(
          stepIndex: 1,
          totalSteps: 2,
          fraction: 0.5 * (next - start) / (page.totalPages - start + 1),
          title: '加载新增楼层',
          detail: '正在获取第 $next/${page.totalPages} 页',
        ),
      );
      page = await fetch(PageNumber(next));
      if (page.page != next) throw ParseException('未能取得第 $next 页');
    }
    final posts = byId.values.toList()
      ..sort((a, b) => a.sortKey.compareTo(b.sortKey));
    return (title: updatedTitle, boardId: boardId, posts: posts);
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
    String? boardId,
    LlmReasoningEffort? effort,
    LlmProviderBuilder? providerBuilder,
  }) {
    final cleanBoardId = boardId?.trim().isNotEmpty == true
        ? boardId!.trim()
        : null;
    final taskId = dailyKey(dateKey, boardId: cleanBoardId);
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

    final catalog = ref.read(boardCatalogProvider);
    final boardLabel = cleanBoardId != null
        ? catalog.label(cleanBoardId)
        : null;
    final title = isToday
        ? (boardLabel != null ? '今日追平 · $boardLabel' : '今日追平')
        : (boardLabel != null
              ? '$dateKey · $boardLabel 日终回顾'
              : '$dateKey 日终回顾');
    final shortTitle = isToday
        ? (boardLabel != null ? '追平 $boardLabel' : '今日追平')
        : '${dateKey.substring(5)} 回顾';
    final targetBoardIds = cleanBoardId != null ? <String>[cleanBoardId] : null;
    final task = _createInitialTask(
      id: taskId,
      kind: isToday ? AiTaskKind.dailyDelta : AiTaskKind.dailyHistorical,
      title: title,
      shortTitle: shortTitle,
      targetRoute: AiTaskTargetRoute(dateKey: dateKey, boardId: cleanBoardId),
      effort: effectiveEffort,
      initialHeadline: isToday
          ? (boardLabel != null ? '正在同步 $boardLabel…' : '正在同步版块…')
          : '正在整理当日足迹…',
      replayPayload: AiTaskReplayPayload(
        dateKey: dateKey,
        boardId: cleanBoardId,
        effort: effectiveEffort,
      ),
    );
    _launchTask(
      task: task,
      provider: provider,
      runner: (runtime) async {
        // A stopped run can still finish unwinding after the user has
        // already started its replacement under the same date/board key.
        bool current() =>
            !runtime.cancelToken.isCancelled &&
            identical(_runtimes[taskId], runtime);
        void progress(AiStageProgress p) {
          if (current()) _onStageProgress(taskId, p, hasLiveLedger: true);
        }

        void ledger(AiStepLedgerSnapshot snap) {
          if (current()) _onLedger(taskId, snap, effectiveEffort);
        }

        final agent = _buildResearchAgent(settings, provider: provider);
        final result = isToday
            ? await agent.runDailyCatchup(
                dateKey: dateKey,
                boardIds: targetBoardIds,
                cancelToken: runtime.cancelToken,
                onProgress: progress,
                onLedger: ledger,
                onToolSkipRequested: runtime.skippedTools.contains,
                onEditionUpdate: (ed) {
                  if (current()) _onCatchupEditionUpdate(taskId, ed);
                },
              )
            : await agent.runDayRecap(
                onRecapUpdate: (recap, section) {
                  if (current()) _onRecapUpdate(taskId, recap, section);
                },
                dateKey: dateKey,
                boardIds: targetBoardIds,
                cancelToken: runtime.cancelToken,
                onProgress: progress,
                onLedger: ledger,
                onToolSkipRequested: runtime.skippedTools.contains,
              );
        if (current()) _completeTask(taskId, resultArtifact: result);
      },
    );
    return slot;
  }

  /// Regenerates a single catchup card inside [editionId].
  Future<LivingArtifact> regenerateCatchupCard({
    required String dateKey,
    required String editionId,
    required String cardId,
    String? boardId,
    LlmCancelToken? cancelToken,
    LlmReasoningEffort? effort,
    LlmProviderBuilder? providerBuilder,
  }) async {
    final settings = ref.read(appSettingsProvider);
    final effectiveEffort = effort ?? settings.llmReasoningEffort;
    final provider = _createProvider(
      settings,
      featureTag: 'dailyChronicle',
      effort: effectiveEffort,
      providerBuilder: providerBuilder,
    );
    if (provider == null) {
      throw StateError('尚未配置 AI 模型密钥，请前往「设置 → AI 引擎」完成配置。');
    }
    try {
      final agent = _buildResearchAgent(settings, provider: provider);
      return await agent.regenerateCatchupCard(
        dateKey: dateKey,
        editionId: editionId,
        cardId: cardId,
        boardId: boardId,
        cancelToken: cancelToken,
      );
    } finally {
      provider.close();
    }
  }

  /// Decision D2: advances `seenUpToMs` ONLY when the Daily page actually renders
  /// an edition with `toMs > seenUpToMs`. Never touches `read_state` or `daily_read_log`.
  Future<LivingArtifact?> markDailySeenUpTo(
    String dateKey,
    int toMs, {
    String? boardId,
  }) async {
    if (toMs <= 0) return null;
    final repo = ref.read(forumRepositoryProvider);
    final store = ref.read(livingArtifactStoreProvider);
    final existing = await store.loadDaily(
      repo.siteId,
      dateKey,
      boardId: boardId,
    );
    final catchup = existing?.payload.catchup;
    if (existing == null || catchup == null) return existing;
    if (toMs <= catchup.seenUpToMs) return existing;
    final updatedCatchup = catchup.copyWith(seenUpToMs: toMs);
    final updated = existing.copyWith(
      unreadDeltaCount: updatedCatchup.editions
          .where((e) => e.toMs > toMs)
          .length,
      payload: existing.payload.copyWith(catchup: updatedCatchup),
    );
    await store.save(updated);
    return updated;
  }

  /// Decision D5: toggles "已追平" on a card without modifying `read_state` or `daily_read_log`.
  Future<LivingArtifact?> toggleCardDismissed(
    String dateKey,
    String cardId, {
    String? boardId,
  }) async {
    final repo = ref.read(forumRepositoryProvider);
    final store = ref.read(livingArtifactStoreProvider);
    final existing = await store.loadDaily(
      repo.siteId,
      dateKey,
      boardId: boardId,
    );
    final catchup = existing?.payload.catchup;
    if (existing == null || catchup == null) return existing;
    final nextDismissed = Set<String>.of(catchup.dismissedCardIds);
    if (!nextDismissed.remove(cardId)) {
      nextDismissed.add(cardId);
    }
    final updated = existing.copyWith(
      payload: existing.payload.copyWith(
        catchup: catchup.copyWith(dismissedCardIds: nextDismissed),
      ),
    );
    await store.save(updated);
    return updated;
  }

  /// Discards a partial edition so `lastEditionToMs` rolls back cleanly (§4.1 step 5).
  Future<LivingArtifact?> discardCatchupEdition(
    String dateKey,
    String editionId, {
    String? boardId,
  }) async {
    final repo = ref.read(forumRepositoryProvider);
    final store = ref.read(livingArtifactStoreProvider);
    final existing = await store.loadDaily(
      repo.siteId,
      dateKey,
      boardId: boardId,
    );
    final catchup = existing?.payload.catchup;
    if (existing == null || catchup == null) return existing;
    final remaining = catchup.editions.where((e) => e.id != editionId).toList();
    final newWatermark = remaining.isEmpty ? 0 : remaining.last.toMs;
    final updated = existing.copyWith(
      watermarkMs: newWatermark,
      payload: existing.payload.copyWith(
        catchup: catchup.copyWith(editions: remaining),
      ),
      updatedAtMs: _nowMs,
    );
    await store.save(updated);
    return updated;
  }

  AiTaskStartResult startAiSearch({
    required String question,
    LivingArtifact? existingSession,
    required bool includeRemoteForum,
    List<String>? scopedBoardIds,
    LlmReasoningEffort? effort,
    LlmProviderBuilder? providerBuilder,
  }) {
    final q = question.trim();
    if (q.isEmpty) {
      return const AiTaskStartResult(status: AiTaskStartStatus.unconfigured);
    }
    const taskId = 'global_qa';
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

    final effectiveScope = (scopedBoardIds != null && scopedBoardIds.isNotEmpty)
        ? scopedBoardIds
        : ref.read(visibleRootBoardIdsProvider);
    final sessionId = existingSession?.id ?? 'qa:$_nowMs';
    final route = AiTaskTargetRoute(
      searchArtifactId: sessionId,
      boardId: effectiveScope.length == 1 ? effectiveScope.first : null,
    );
    final task = _createInitialTask(
      id: taskId,
      kind: AiTaskKind.globalQa,
      title: 'AI 搜索：${_clipTitle(q, 18)}',
      shortTitle: 'AI 搜索',
      targetRoute: route,
      effort: effectiveEffort,
      initialHeadline: includeRemoteForum
          ? '正在检索本地知识库与 4D4Y 全站…'
          : '正在检索本地缓存与个人笔记…',
      activeQuestion: q,
      replayPayload: AiTaskReplayPayload(
        question: q,
        searchArtifactId: sessionId,
        boardId: effectiveScope.length == 1 ? effectiveScope.first : null,
        includeRemoteForum: includeRemoteForum,
        effort: effectiveEffort,
      ),
    );
    _launchTask(
      task: task,
      provider: provider,
      runner: (runtime) async {
        final agent = _buildResearchAgent(
          settings,
          provider: provider,
          visibleBoardIds: effectiveScope,
        );
        final webOn = settings.toWebSearchConfig().isEnabled;
        final updated = await agent.askForumGlobal(
          question: q,
          existingSession: existingSession,
          includeRemoteForum: includeRemoteForum,
          webSearchEnabled: webOn,
          scopedBoardIds: effectiveScope,
          sessionIdOverride: sessionId,
          cancelToken: runtime.cancelToken,
          onLedger: (s) => _onLedger(taskId, s, effectiveEffort),
          onDelta: (d) => _onStreamDelta(taskId, d),
          onToolSkipRequested: runtime.skippedTools.contains,
        );
        _completeTask(
          taskId,
          resultArtifact: updated,
          updatedRoute: AiTaskTargetRoute(
            searchArtifactId: updated.id,
            boardId: effectiveScope.length == 1 ? effectiveScope.first : null,
          ),
        );
      },
    );
    return slot;
  }

  AiTaskStartResult startHubQuestion({
    required String question,
    LivingArtifact? targetArtifact,
    bool forceGlobal = false,
    bool includeRemoteForum = false,
    String? currentDateKey,
    LlmReasoningEffort? effort,
    LlmProviderBuilder? providerBuilder,
  }) {
    if (forceGlobal || targetArtifact == null) {
      return startAiSearch(
        question: question,
        existingSession: targetArtifact?.kind == LivingArtifactKind.adHocQa
            ? targetArtifact
            : null,
        includeRemoteForum: includeRemoteForum,
        effort: effort,
        providerBuilder: providerBuilder,
      );
    }
    final q = question.trim();
    if (q.isEmpty) {
      return const AiTaskStartResult(status: AiTaskStartStatus.unconfigured);
    }
    final taskId = artifactQaKey(targetArtifact.id);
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

    final route = AiTaskTargetRoute(
      dateKey: targetArtifact.dateKey ?? currentDateKey,
    );
    final task = _createInitialTask(
      id: taskId,
      kind: AiTaskKind.artifactQa,
      title: '追问日报：${_clipTitle(q, 16)}',
      shortTitle: _clipTitle(targetArtifact.title, 10),
      targetRoute: route,
      effort: effectiveEffort,
      initialHeadline: '正在检索日报来源与核验回答…',
      activeQuestion: q,
      replayPayload: AiTaskReplayPayload(
        question: q,
        dateKey: route.dateKey,
        effort: effectiveEffort,
      ),
    );
    _launchTask(
      task: task,
      provider: provider,
      runner: (runtime) async {
        final agent = _buildResearchAgent(settings, provider: provider);
        final webOn = settings.toWebSearchConfig().isEnabled;
        final updated = await agent.askArtifact(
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
    final resolvedMode =
        mode ?? ref.read(boardIntelligenceProvider).defaultLens(boardId);
    final taskId = threadSummaryKey(threadId, mode: resolvedMode);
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
        final model = settings.llmModel.isEmpty
            ? 'gpt-6.1-terra'
            : settings.llmModel;
        final prompts = _buildPrompts(settings);
        final archive = forceRegenerate
            ? null
            : await ref
                  .read(summaryStoreProvider)
                  .load(repo.siteId, threadId, mode: resolvedMode);
        StoredSummary? base;
        if (archive != null && boardId != null && boardId.isNotEmpty) {
          final prompt = await prompts.resolveMode(
            resolvedMode,
            variables: {
              'board_name': ref.read(boardCatalogProvider).label(boardId),
            },
          );
          if (ThreadSummaryService.matchesArchive(
            archive,
            mode: resolvedMode,
            model: model,
            promptHash: prompt.promptHash,
          )) {
            base = archive;
          }
        }
        final suffix = base == null
            ? null
            : await _summarySuffix(
                base: base,
                boardId: boardId!,
                title: displayTitle,
                token: runtime.cancelToken,
                report: (p) => _onStageProgress(taskId, p),
              );
        if (suffix == null) base = null;
        final loaded =
            suffix ??
            await _resolveThreadPostsStandalone(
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
        final seqMap = <int, String>{...?base?.postIdsBySequence};
        var sequence = base?.coveredPostCount ?? 0;
        for (final post in loaded.posts) {
          if (base == null || post.sortKey > base.coveredUntilSortKey) {
            seqMap[++sequence] = post.id;
          }
        }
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
          imageService: _images(settings, provider),
          provider: provider,
          prompts: prompts,
          summaryStore: ref.read(summaryStoreProvider),
          usageLedger: ref.read(usageLedgerProvider),
          model: model,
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
          requiredBase: base,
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

  ImageReadingService _images(AppSettings settings, LlmProvider provider) =>
      ImageReadingService(
        request: EditorialRequest(
          provider: provider,
          usageLedger: ref.read(usageLedgerProvider),
          model: settings.llmModel.isEmpty
              ? 'gpt-6.1-terra'
              : settings.llmModel,
          budget: settings.toBudgetConfig(),
          prompts: _buildPrompts(settings),
        ),
        store: ref.read(imageReadingStoreProvider),
        loader: AiImageLoaderBridge(
          ref.read(appDependenciesProvider).imageStore,
          (tid) => ref.read(forumAdapterProvider).threadWebUri(tid),
        ),
      );
  static String imageId(String key) => 'image:$key';
  AiTaskStartResult startImageReading(
    AiImageTarget image, {
    bool forceReread = false,
    LlmProviderBuilder? providerBuilder,
  }) {
    final id = imageId(image.key);
    final slot = _checkSlotAndDedup(id);
    if (!slot.accepted || slot.status == AiTaskStartStatus.deduplicated) {
      return slot;
    }
    final settings = ref.read(appSettingsProvider);
    const effort = LlmReasoningEffort.none;
    final provider = _createProvider(
      settings,
      featureTag: 'imageReading',
      effort: effort,
      providerBuilder: providerBuilder,
    );
    if (provider == null) {
      return const AiTaskStartResult(
        status: AiTaskStartStatus.unconfigured,
        message: '请在设置中启用 AI 并配置主模型。',
      );
    }
    if (provider is LlmVisionProvider &&
        !(provider as LlmVisionProvider).visionSupported) {
      provider.close();
      return const AiTaskStartResult(
        status: AiTaskStartStatus.unconfigured,
        message: '当前主模型仅支持文本，请更换主模型或测试连接后重试。',
      );
    }
    final task = _createInitialTask(
      id: id,
      kind: AiTaskKind.imageReading,
      title: 'AI 读图 · ${image.label}',
      shortTitle: 'AI 读图',
      targetRoute: AiTaskTargetRoute(
        threadId: image.threadId,
        focusedPostId: image.postId,
        focusedFloor: image.floor,
      ),
      effort: effort,
      initialHeadline: '准备图片',
    );
    _launchTask(
      task: task,
      provider: provider,
      runner: (runtime) async {
        final trace = AiRunTraceController(
          observer: provider is GenkitCapableProvider
              ? provider.traceObserver
              : null,
          runId: generateAiRunId(prefix: 'imageReading'),
          feature: AiFeature.imageReading.name,
          title: task.title,
          model: settings.llmModel,
        );
        try {
          await _images(settings, provider).readImage(
            trace: trace,
            siteId: ref.read(forumRepositoryProvider).siteId,
            threadId: image.threadId,
            postId: image.postId,
            floor: image.floor,
            imageIndex: image.imageIndex,
            imageUrl: image.image.url,
            attachmentId: image.image.attachmentId,
            thumbUrl: image.image.thumbUrl,
            forceReread: forceReread,
            cancelToken: runtime.cancelToken,
            onProgress: (progress) => _onStageProgress(id, progress),
          );
          runtime.cancelToken.check();
          trace.finish(status: 'completed');
          _completeTask(id);
        } catch (error) {
          trace.finish(
            status: runtime.cancelToken.isCancelled ? 'cancelled' : 'error',
            error: error,
          );
          rethrow;
        }
      },
    );
    return slot;
  }

  AiTaskStartResult startThreadQa({
    String? focusedImageKey,
    String? focusedImageRef,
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
          imageService: _images(settings, provider),
          provider: provider,
          store: ref.read(threadQaStoreProvider),
          memoryStore: ref.read(livingArtifactStoreProvider),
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
          focusedImageKey: focusedImageKey,
          focusedImageRef: focusedImageRef,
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
          imageService: _images(settings, provider),
          provider: provider,
          store: ref.read(threadQaStoreProvider),
          memoryStore: ref.read(livingArtifactStoreProvider),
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
      case AiTaskKind.imageReading:
        return const AiTaskStartResult(status: AiTaskStartStatus.unconfigured);
      case AiTaskKind.dailyDelta:
        return startDailyRun(
          dateKey: payload.dateKey ?? localDateKey(DateTime.now()),
          isToday: true,
          boardId: payload.boardId ?? task.targetRoute.boardId,
          effort: payload.effort,
          providerBuilder: providerBuilder,
        );
      case AiTaskKind.dailyHistorical:
        return startDailyRun(
          dateKey: payload.dateKey ?? localDateKey(DateTime.now()),
          isToday: false,
          boardId: payload.boardId ?? task.targetRoute.boardId,
          effort: payload.effort,
          providerBuilder: providerBuilder,
        );
      case AiTaskKind.artifactQa:
        LivingArtifact? target;
        if (payload.dateKey != null && payload.dateKey!.isNotEmpty) {
          target = await artifactStore.loadDaily(
            siteId,
            payload.dateKey!,
            boardId: payload.boardId ?? task.targetRoute.boardId,
          );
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
        LivingArtifact? existing;
        final sid =
            payload.searchArtifactId ?? task.targetRoute.searchArtifactId;
        if (sid != null && sid.isNotEmpty) {
          existing = await artifactStore.load(siteId, sid);
        }
        return startAiSearch(
          question: payload.question ?? '',
          existingSession: existing,
          includeRemoteForum: payload.includeRemoteForum,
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
    unawaited(_persistActiveDrafts(force: true));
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
      final settingsCtrl = ref.read(appSettingsProvider.notifier);
      if (settingsCtrl.legacyAiUserInterests.trim().isNotEmpty) {
        await loadReaderMemoryProfileWithMigration(
          store: ref.read(livingArtifactStoreProvider),
          siteId: ref.read(forumRepositoryProvider).siteId,
          settingsController: settingsCtrl,
        );
      }
      await runner(runtime);
    } on LlmCancelledException {
      if (!identical(_runtimes[taskId], runtime)) return;
      _markTerminal(taskId, AiTaskStatus.cancelled);
    } on LlmOutputLimitException catch (error) {
      if (!identical(_runtimes[taskId], runtime)) return;
      _markTerminal(
        taskId,
        AiTaskStatus.failed,
        outputLimitError: error,
        error: error,
      );
    } on LlmBudgetExceededException catch (error) {
      if (!identical(_runtimes[taskId], runtime)) return;
      _markTerminal(
        taskId,
        AiTaskStatus.failed,
        budgetExceeded: true,
        error: error.message,
      );
    } catch (error) {
      if (!identical(_runtimes[taskId], runtime)) return;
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
        unawaited(_persistActiveDrafts(force: true));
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
    unawaited(_persistActiveDrafts());
    _pushBackgroundProgressIfNeeded();
  }

  void _onStageProgress(
    String taskId,
    AiStageProgress progress, {
    bool hasLiveLedger = false,
  }) {
    if (_disposed || !ref.mounted) return;
    final existing = state.tasks[taskId];
    if (existing == null || !existing.isRunning) return;
    final now = _nowMs;
    final elapsedMs = existing.liveElapsedMs(now);
    final runtime = _runtimes[taskId];
    if (hasLiveLedger) {
      state = state.copyWith(
        tasks: {
          ...state.tasks,
          taskId: existing.copyWith(
            stageProgress: progress,
            clearStreamingCatchupEdition: progress.resetPreview,
            updatedAtMs: now,
            elapsedMs: elapsedMs,
          ),
        },
      );
      return;
    }
    final prevSteps = existing.ledger?.steps ?? const <AiStepEntry>[];
    final stepId = 'stage_${progress.stepIndex}';
    final isFinalizing = progress.fraction >= 1.0;
    final updatedSteps = <AiStepEntry>[];
    var matched = false;
    for (final s in prevSteps) {
      if (s.id == stepId) {
        matched = true;
        final startedAt = runtime?.stepStartedAtMs[s.id];
        updatedSteps.add(
          s.copyWith(
            title: progress.title,
            detail: progress.detail,
            status: isFinalizing ? AiStepStatus.done : AiStepStatus.running,
            durationMs: isFinalizing && startedAt != null
                ? (now - startedAt).clamp(0, 3600000)
                : s.durationMs,
          ),
        );
      } else if (s.status == AiStepStatus.running) {
        final startedAt = runtime?.stepStartedAtMs[s.id];
        updatedSteps.add(
          s.copyWith(
            status: AiStepStatus.done,
            durationMs: startedAt != null
                ? (now - startedAt).clamp(0, 3600000)
                : s.durationMs,
          ),
        );
      } else {
        updatedSteps.add(s);
      }
    }
    if (!matched) {
      runtime?.stepStartedAtMs[stepId] = now;
      updatedSteps.add(
        AiStepEntry(
          id: stepId,
          phase: AiRunPhase.tooling,
          title: progress.title,
          detail: progress.detail,
          status: isFinalizing ? AiStepStatus.done : AiStepStatus.running,
          durationMs: isFinalizing ? 0 : null,
        ),
      );
    }
    final nextLedger = AiStepLedgerSnapshot(
      phase: isFinalizing ? AiRunPhase.completed : AiRunPhase.tooling,
      steps: updatedSteps,
      elapsedMs: elapsedMs,
      headline: progress.title,
      effortLabel:
          existing.ledger?.effortLabel ??
          (existing.effort == LlmReasoningEffort.auto
              ? null
              : existing.effort.shortLabel),
      fraction: progress.fraction,
    );
    final next = Map<String, AiManagedTask>.of(state.tasks);
    next[taskId] = existing.copyWith(
      stageProgress: progress,
      ledger: nextLedger,
      updatedAtMs: now,
      elapsedMs: elapsedMs,
    );
    state = state.copyWith(tasks: next);
    unawaited(_persistActiveDrafts());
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

  void _onRecapUpdate(String taskId, DayRecap recap, String? section) =>
      _onDailyPreview(taskId, section, recap: recap);

  void _onCatchupEditionUpdate(String taskId, CatchupEdition partialEdition) =>
      _onDailyPreview(
        taskId,
        partialEdition.streamingActiveSection,
        edition: partialEdition,
      );

  void _onDailyPreview(
    String taskId,
    String? section, {
    DayRecap? recap,
    CatchupEdition? edition,
  }) {
    if (_disposed || !ref.mounted) return;
    final existing = state.tasks[taskId];
    if (existing == null || !existing.isRunning) return;
    final now = _nowMs;
    final next = Map<String, AiManagedTask>.of(state.tasks);
    next[taskId] = existing.copyWith(
      streamingCatchupEdition: edition,
      streamingRecap: recap,
      streamingActiveSection: section,
      updatedAtMs: now,
      elapsedMs: existing.liveElapsedMs(now),
    );
    state = state.copyWith(tasks: next);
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
    final elapsedMs = existing.liveElapsedMs(now);
    final runtime = _runtimes[taskId];
    final finalizedLedger = existing.ledger == null
        ? null
        : AiStepLedgerSnapshot(
            phase: AiRunPhase.completed,
            steps: <AiStepEntry>[
              for (final s in existing.ledger!.steps)
                if (s.status == AiStepStatus.running)
                  s.copyWith(
                    status: AiStepStatus.done,
                    durationMs: runtime?.stepStartedAtMs[s.id] != null
                        ? (now - runtime!.stepStartedAtMs[s.id]!).clamp(
                            0,
                            3600000,
                          )
                        : s.durationMs,
                  )
                else
                  s,
            ],
            elapsedMs: elapsedMs,
            headline: existing.ledger!.headline,
            receiptSummary: existing.ledger!.receiptSummary,
            effortLabel: existing.ledger!.effortLabel,
            fraction: 1.0,
          );
    final finalRoute = updatedRoute ?? existing.targetRoute;
    final completedTask = existing.copyWith(
      title: updatedTitle ?? existing.title,
      shortTitle: updatedTitle != null
          ? _clipTitle(updatedTitle, 10)
          : existing.shortTitle,
      targetRoute: finalRoute,
      status: AiTaskStatus.completed,
      ledger: finalizedLedger,
      updatedAtMs: now,
      elapsedMs: elapsedMs,
      streamedText: '',
      clearStreamingCatchupEdition: true,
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
    final elapsedMs = existing.liveElapsedMs(now);
    final terminalPhase = status == AiTaskStatus.cancelled
        ? AiRunPhase.cancelled
        : AiRunPhase.failed;
    final terminalStepStatus = status == AiTaskStatus.cancelled
        ? AiStepStatus.skipped
        : AiStepStatus.failed;
    final finalizedLedger = existing.ledger == null
        ? null
        : AiStepLedgerSnapshot(
            phase: terminalPhase,
            steps: <AiStepEntry>[
              for (final s in existing.ledger!.steps)
                if (s.status == AiStepStatus.running)
                  s.copyWith(status: terminalStepStatus)
                else
                  s,
            ],
            elapsedMs: elapsedMs,
            headline: existing.ledger!.headline,
            receiptSummary: existing.ledger!.receiptSummary,
            effortLabel: existing.ledger!.effortLabel,
            fraction: existing.ledger!.fraction,
          );
    final next = Map<String, AiManagedTask>.of(state.tasks);
    next[taskId] = existing.copyWith(
      status: status,
      clearStreamingCatchupEdition: true,
      ledger: finalizedLedger,
      updatedAtMs: now,
      elapsedMs: elapsedMs,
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
    final totalSteps = primary._totalSteps;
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
    final drafts = ref.read(appDependenciesProvider).aiRuntimeStore.drafts;
    final restored = <String, AiManagedTask>{};
    for (final entry in drafts.entries) {
      try {
        final task = AiManagedTask.fromInterruptedDraftJson(
          jsonDecode(entry.value) as Map<String, dynamic>,
        );
        if (task.id.isNotEmpty && task.id == entry.key) {
          restored[task.id] = task;
        }
      } catch (_) {
        // A malformed replay descriptor must not hide unrelated tasks.
      }
    }
    return restored;
  }

  Future<void> _persistActiveDrafts({bool force = false}) async {
    if (_disposed || !ref.mounted) return;
    final now = _clock();
    if (!force &&
        _lastDraftSaveAt != null &&
        now.difference(_lastDraftSaveAt!) < const Duration(seconds: 2)) {
      return;
    }
    _lastDraftSaveAt = now;
    try {
      await ref.read(appDependenciesProvider).aiRuntimeStore.saveDrafts({
        for (final task in state.tasks.values)
          if (task.isRunning || task.isInterrupted)
            task.id: jsonEncode(task.toInterruptedDraftJson()),
      });
    } catch (_) {
      // Recovery is best effort and must not interrupt an active stream.
    }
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
