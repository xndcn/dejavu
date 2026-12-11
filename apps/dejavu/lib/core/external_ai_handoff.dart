import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';
import 'settings_state.dart';

/// Installed external AI application target discovered on Android.
final class ExternalAiAppTarget {
  const ExternalAiAppTarget({
    required this.packageName,
    required this.displayName,
  });

  final String packageName;
  final String displayName;

  @override
  bool operator ==(Object other) =>
      other is ExternalAiAppTarget &&
      other.packageName == packageName &&
      other.displayName == displayName;

  @override
  int get hashCode => Object.hash(packageName, displayName);
}

/// Platform bridge abstraction for external AI handoff so Android MethodChannel
/// and desktop clipboard/file-export can be tested deterministically.
abstract interface class ExternalAiHandoffBridge {
  bool get supportsAndroidIntentShare;

  Future<List<ExternalAiAppTarget>> listInstalledAiTargets();

  Future<void> shareTextToApp({
    required String text,
    String? packageName,
    String chooserTitle = '发送给外部 AI',
  });

  Future<void> shareMarkdownFileToApp({
    required String content,
    required String fileName,
    String? packageName,
    String chooserTitle = '发送帖子文档给外部 AI',
    String? promptText,
  });

  /// Desktop fallback for exporting a `.md` file via native save dialog.
  /// Returns the chosen path or `null` if cancelled.
  Future<String?> exportMarkdownFileDesktop({
    required String content,
    required String suggestedFileName,
  });

  Future<void> writeClipboardText(String text);

  Future<String?> readClipboardText();
}

/// Production implementation combining Android `dejavu/external_ai_handoff`
/// channel, Flutter system clipboard, and `file_selector` desktop export.
final class PlatformExternalAiHandoffBridge implements ExternalAiHandoffBridge {
  PlatformExternalAiHandoffBridge({
    bool? android,
    MethodChannel channel = const MethodChannel('dejavu/external_ai_handoff'),
  }) : _android = android ?? Platform.isAndroid,
       _channel = channel;

  final bool _android;
  final MethodChannel _channel;

  @override
  bool get supportsAndroidIntentShare => _android;

  @override
  Future<List<ExternalAiAppTarget>> listInstalledAiTargets() async {
    if (!_android) return const <ExternalAiAppTarget>[];
    try {
      final raw = await _channel.invokeMethod<List<Object?>>(
        'listInstalledAiTargets',
      );
      if (raw == null) return const <ExternalAiAppTarget>[];
      final out = <ExternalAiAppTarget>[];
      for (final item in raw) {
        if (item is Map<Object?, Object?>) {
          final pkg = item['packageName']?.toString().trim() ?? '';
          final name = item['displayName']?.toString().trim() ?? '';
          if (pkg.isNotEmpty && name.isNotEmpty) {
            out.add(ExternalAiAppTarget(packageName: pkg, displayName: name));
          }
        }
      }
      return List<ExternalAiAppTarget>.unmodifiable(out);
    } catch (_) {
      return const <ExternalAiAppTarget>[];
    }
  }

  @override
  Future<void> shareTextToApp({
    required String text,
    String? packageName,
    String chooserTitle = '发送给外部 AI',
  }) async {
    if (!_android) return;
    await _channel.invokeMethod<void>('shareTextToApp', <String, Object?>{
      'text': text,
      if (packageName != null && packageName.isNotEmpty)
        'packageName': packageName,
      'chooserTitle': chooserTitle,
    });
  }

  @override
  Future<void> shareMarkdownFileToApp({
    required String content,
    required String fileName,
    String? packageName,
    String chooserTitle = '发送帖子文档给外部 AI',
    String? promptText,
  }) async {
    if (!_android) return;
    await _channel
        .invokeMethod<void>('shareMarkdownFileToApp', <String, Object?>{
          'content': content,
          'fileName': fileName,
          if (packageName != null && packageName.isNotEmpty)
            'packageName': packageName,
          'chooserTitle': chooserTitle,
          if (promptText != null && promptText.isNotEmpty)
            'promptText': promptText,
        });
  }

  @override
  Future<String?> exportMarkdownFileDesktop({
    required String content,
    required String suggestedFileName,
  }) async {
    final location = await getSaveLocation(
      suggestedName: suggestedFileName,
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(label: 'Markdown', extensions: <String>['md']),
      ],
    );
    if (location == null) return null;
    final file = File(location.path);
    await file.writeAsString(content, flush: true);
    return file.path;
  }

  @override
  Future<void> writeClipboardText(String text) =>
      Clipboard.setData(ClipboardData(text: text));

  @override
  Future<String?> readClipboardText() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    return data?.text;
  }
}

/// Undo receipt created after an automatic direct-archive (C1-C) so the user
/// can roll back with a single tap on `[撤销]`.
final class AutoArchivedExternalReply {
  const AutoArchivedExternalReply({
    required this.siteId,
    required this.threadId,
    required this.kind,
    required this.appLabel,
    required this.matchedCitationCount,
    required this.replyHash,
    this.summaryMode,
    this.previousSummary,
    this.qaTurnId,
    this.previousQaSession,
    this.focusedFloor,
  });

  final String siteId;
  final String threadId;
  final ExternalHandoffKind kind;
  final String appLabel;
  final int matchedCitationCount;
  final String replyHash;
  final SummaryMode? summaryMode;
  final StoredSummary? previousSummary;
  final String? qaTurnId;
  final StoredThreadQaSession? previousQaSession;
  final int? focusedFloor;

  String get bannerMessage {
    final citePart = matchedCitationCount > 0
        ? ' · 命中 $matchedCitationCount 处引用'
        : '';
    return '已自动归档 $appLabel 回答$citePart';
  }
}

/// Confirmation record created when an external summary arrives for a thread
/// that already has a cached summary (strict preserve-old guarantee).
final class PendingReplaceExternalReply {
  const PendingReplaceExternalReply({
    required this.handoff,
    required this.reply,
  });

  final PendingExternalHandoff handoff;
  final DetectedExternalReply reply;

  String get bannerMessage {
    final citePart = reply.matchedCitationCount > 0
        ? '（${reply.matchedCitationCount} 处引用）'
        : '';
    return '识别到 ${handoff.displayAppLabel} 新回答$citePart，是否替换当前摘要？';
  }
}

/// Session-level Riverpod state for C1-B / C1-C external AI handoff & return.
final class ExternalAiHandoffState {
  const ExternalAiHandoffState({
    this.pending,
    this.autoArchived,
    this.pendingReplace,
    this.checkedHashes = const <String>{},
    this.archiveRevision = 0,
  });

  final PendingExternalHandoff? pending;
  final AutoArchivedExternalReply? autoArchived;
  final PendingReplaceExternalReply? pendingReplace;

  /// Reply hashes already processed or dismissed in this session so repeated
  /// `AppLifecycleState.resumed` events never re-trigger on the same snapshot.
  final Set<String> checkedHashes;

  /// Monotonically incremented whenever external archive / undo mutates local
  /// stores so mounted panels refresh immediately.
  final int archiveRevision;

  bool hasAttentionForThread(String threadId) {
    if (autoArchived?.threadId == threadId) return true;
    if (pendingReplace?.handoff.threadId == threadId) return true;
    return false;
  }

  String? collapsedHintForThread(String threadId) {
    if (autoArchived?.threadId == threadId) {
      return '已归档 ${autoArchived!.appLabel} 回答 · 点击查看';
    }
    if (pendingReplace?.handoff.threadId == threadId) {
      return '检测到 ${pendingReplace!.handoff.displayAppLabel} 回答 · 点击处理';
    }
    return null;
  }

  ExternalAiHandoffState copyWith({
    PendingExternalHandoff? pending,
    bool clearPending = false,
    AutoArchivedExternalReply? autoArchived,
    bool clearAutoArchived = false,
    PendingReplaceExternalReply? pendingReplace,
    bool clearPendingReplace = false,
    Set<String>? checkedHashes,
    int? archiveRevision,
  }) {
    return ExternalAiHandoffState(
      pending: clearPending ? null : (pending ?? this.pending),
      autoArchived: clearAutoArchived
          ? null
          : (autoArchived ?? this.autoArchived),
      pendingReplace: clearPendingReplace
          ? null
          : (pendingReplace ?? this.pendingReplace),
      checkedHashes: checkedHashes ?? this.checkedHashes,
      archiveRevision: archiveRevision ?? this.archiveRevision,
    );
  }
}

enum ExternalHandoffDispatchMode {
  androidShare,
  copyOnly,
  desktopExportMarkdown,
}

final class ExternalHandoffDispatchResult {
  const ExternalHandoffDispatchResult({
    required this.payload,
    required this.dispatched,
    this.exportedPath,
    this.notice,
  });

  final ExternalHandoffPayload payload;
  final bool dispatched;
  final String? exportedPath;
  final String? notice;
}

class ExternalAiHandoffController extends Notifier<ExternalAiHandoffState> {
  ExternalAiHandoffController({DateTime Function()? clock})
    : _clock = clock ?? _defaultUtcClock;

  static DateTime _defaultUtcClock() => DateTime.now().toUtc();
  final DateTime Function() _clock;
  bool _checkingClipboard = false;

  @override
  ExternalAiHandoffState build() => const ExternalAiHandoffState();

  /// Dispatches [payload] via Android Intent, clipboard-only copy, or desktop
  /// `.md` export, records a 15-minute active handoff window, and remembers
  /// the chosen Android target in [AppSettings].
  Future<ExternalHandoffDispatchResult> dispatch({
    required String siteId,
    required String threadId,
    required ExternalHandoffPayload payload,
    required ExternalHandoffDispatchMode dispatchMode,
    ExternalAiAppTarget? targetApp,
  }) async {
    final bridge = ref.read(externalAiHandoffBridgeProvider);
    final now = _clock();

    // Always put clipboardText on clipboard (full text for short posts as
    // anti-truncation backup; short instruction for >10k .md posts).
    await bridge.writeClipboardText(payload.clipboardText);

    String? exportedPath;
    String? notice;
    var dispatched = true;

    switch (dispatchMode) {
      case ExternalHandoffDispatchMode.androidShare:
        if (bridge.supportsAndroidIntentShare) {
          if (payload.usesMarkdownFile) {
            await bridge.shareMarkdownFileToApp(
              content: payload.markdownFileContent,
              fileName: payload.suggestedFileName,
              packageName: targetApp?.packageName,
              promptText: payload.clipboardText,
            );
            notice = '已生成 .md 文档发送，分析指令已同步复制';
          } else {
            await bridge.shareTextToApp(
              text: payload.inlineText,
              packageName: targetApp?.packageName,
            );
          }
          if (targetApp != null) {
            await ref
                .read(appSettingsProvider.notifier)
                .setLastExternalAiTarget(
                  packageName: targetApp.packageName,
                  displayName: targetApp.displayName,
                );
          }
        } else {
          notice = '已复制结构化 Prompt，切回 Dejavu 将自动识别回答';
        }
      case ExternalHandoffDispatchMode.copyOnly:
        notice = payload.usesMarkdownFile
            ? '已复制分析指令；长帖建议使用导出 .md 文档'
            : '已复制结构化 Prompt，复制外部 AI 回答后切回将自动归档';
      case ExternalHandoffDispatchMode.desktopExportMarkdown:
        exportedPath = await bridge.exportMarkdownFileDesktop(
          content: payload.markdownFileContent,
          suggestedFileName: payload.suggestedFileName,
        );
        if (exportedPath == null) {
          dispatched = false;
        } else {
          notice = '已导出 .md 文档并复制分析指令，复制回答后切回将自动归档';
        }
    }

    if (!dispatched) {
      return ExternalHandoffDispatchResult(payload: payload, dispatched: false);
    }

    final targetLabel = targetApp?.displayName ?? '';

    final pending = PendingExternalHandoff(
      siteId: siteId,
      threadId: threadId,
      kind: payload.kind,
      mode: payload.mode,
      focusedFloor: payload.focusedFloor,
      focusedPostId: payload.focusedPostId,
      question: payload.question,
      targetAppName: targetLabel,
      targetPackageName: targetApp?.packageName,
      outboundHash: payload.outboundHash,
      promptHash: payload.promptHash,
      coveredUntilSortKey: payload.coveredUntilSortKey,
      coveredPostCount: payload.floorCount,
      postIdsBySequence: payload.postIdsBySequence,
      sentAt: now,
    );

    state = state.copyWith(
      pending: pending,
      clearAutoArchived: true,
      clearPendingReplace: true,
    );

    return ExternalHandoffDispatchResult(
      payload: payload,
      dispatched: true,
      exportedPath: exportedPath,
      notice: notice,
    );
  }

  /// Called strictly on `AppLifecycleState.resumed`. Reads the system clipboard
  /// **only** when a non-expired [PendingExternalHandoff] exists so idle users
  /// never see Android 12+ clipboard-access toasts.
  Future<void> onAppResumed() async {
    final pending = state.pending;
    if (pending == null || _checkingClipboard) return;

    final now = _clock();
    if (pending.isExpiredAt(now)) {
      state = state.copyWith(clearPending: true);
      return;
    }

    _checkingClipboard = true;
    try {
      final bridge = ref.read(externalAiHandoffBridgeProvider);
      final clip = await bridge.readClipboardText();
      final detected = ExternalReplyDetector.detect(
        clipboardText: clip,
        pending: pending,
        now: now,
      );
      if (detected == null) return;
      if (state.checkedHashes.contains(detected.replyHash)) return;

      final nextChecked = Set<String>.unmodifiable(<String>{
        ...state.checkedHashes,
        detected.replyHash,
      });

      if (pending.kind == ExternalHandoffKind.threadSummary) {
        final summaryStore = ref.read(summaryStoreProvider);
        final targetMode = pending.mode ?? SummaryMode.standard;
        final existing = await summaryStore.load(
          pending.siteId,
          pending.threadId,
          mode: targetMode,
        );
        if (existing != null) {
          // Strict preserve-old policy: never overwrite an existing summary.
          state = state.copyWith(
            clearPending: true,
            clearAutoArchived: true,
            pendingReplace: PendingReplaceExternalReply(
              handoff: pending,
              reply: detected,
            ),
            checkedHashes: nextChecked,
          );
          return;
        }
        await _saveSummaryArchive(pending, detected, now);
        state = state.copyWith(
          clearPending: true,
          clearPendingReplace: true,
          autoArchived: AutoArchivedExternalReply(
            siteId: pending.siteId,
            threadId: pending.threadId,
            kind: ExternalHandoffKind.threadSummary,
            appLabel: pending.displayAppLabel,
            matchedCitationCount: detected.matchedCitationCount,
            replyHash: detected.replyHash,
            summaryMode: targetMode,
          ),
          checkedHashes: nextChecked,
          archiveRevision: state.archiveRevision + 1,
        );
      } else {
        final qaStore = ref.read(threadQaStoreProvider);
        final previous = await qaStore.load(pending.siteId, pending.threadId);
        final turnId = 'ext_${now.millisecondsSinceEpoch}';
        final turn = ThreadQaTurn(
          id: turnId,
          question:
              pending.question ??
              (pending.focusedFloor != null
                  ? '请解读 #${pending.focusedFloor} 楼的核心观点与事实依据'
                  : '请解读该楼层的核心观点与事实依据'),
          answer: detected.normalizedMarkdown,
          focusedFloor: pending.focusedFloor,
          auditSummary: pending.archiveModelLabel,
          model: pending.archiveModelLabel,
          createdAt: now,
        );
        final mergedSeqMap = <int, String>{
          ...?previous?.postIdsBySequence,
          ...pending.postIdsBySequence,
        };
        final nextSession = StoredThreadQaSession(
          siteId: pending.siteId,
          threadId: pending.threadId,
          turns: <ThreadQaTurn>[...?previous?.turns, turn],
          postIdsBySequence: mergedSeqMap,
          suggestedFollowups: previous?.suggestedFollowups ?? const <String>[],
          coveredUntilSortKey:
              previous != null &&
                  previous.coveredUntilSortKey > pending.coveredUntilSortKey
              ? previous.coveredUntilSortKey
              : pending.coveredUntilSortKey,
          model: previous?.model.isNotEmpty == true
              ? previous!.model
              : pending.archiveModelLabel,
          promptHash: previous?.promptHash ?? '',
          updatedAt: now,
        );
        await qaStore.save(nextSession, previousUpdate: previous?.updatedAt);
        state = state.copyWith(
          clearPending: true,
          clearPendingReplace: true,
          autoArchived: AutoArchivedExternalReply(
            siteId: pending.siteId,
            threadId: pending.threadId,
            kind: ExternalHandoffKind.singleFloor,
            appLabel: pending.displayAppLabel,
            matchedCitationCount: detected.matchedCitationCount,
            replyHash: detected.replyHash,
            qaTurnId: turnId,
            previousQaSession: previous,
            focusedFloor: pending.focusedFloor,
          ),
          checkedHashes: nextChecked,
          archiveRevision: state.archiveRevision + 1,
        );
      }
    } catch (_) {
      // Never disrupt foreground resume if clipboard or storage throws.
    } finally {
      _checkingClipboard = false;
    }
  }

  Future<void> _saveSummaryArchive(
    PendingExternalHandoff handoff,
    DetectedExternalReply reply,
    DateTime now,
  ) async {
    final summaryStore = ref.read(summaryStoreProvider);
    await summaryStore.save(
      StoredSummary(
        siteId: handoff.siteId,
        threadId: handoff.threadId,
        coveredUntilSortKey: handoff.coveredUntilSortKey,
        coveredPostCount: handoff.coveredPostCount,
        summaryMd: reply.normalizedMarkdown,
        postIdsBySequence: handoff.postIdsBySequence,
        auditSummary: '来自外部 AI 归档',
        mode: handoff.mode ?? SummaryMode.standard,
        model: handoff.archiveModelLabel,
        promptVersion: ThreadSummaryService.currentPromptVersion,
        promptHash: handoff.promptHash,
        createdAt: now,
      ),
    );
  }

  /// User confirmed `[替换归档]` on a thread that already had an existing summary.
  Future<void> confirmReplaceSummary() async {
    final pendingReplace = state.pendingReplace;
    if (pendingReplace == null) return;
    final now = _clock();
    final targetMode = pendingReplace.handoff.mode ?? SummaryMode.standard;
    final previousSummary = await ref
        .read(summaryStoreProvider)
        .load(
          pendingReplace.handoff.siteId,
          pendingReplace.handoff.threadId,
          mode: targetMode,
        );
    await _saveSummaryArchive(
      pendingReplace.handoff,
      pendingReplace.reply,
      now,
    );
    state = state.copyWith(
      clearPendingReplace: true,
      autoArchived: AutoArchivedExternalReply(
        siteId: pendingReplace.handoff.siteId,
        threadId: pendingReplace.handoff.threadId,
        kind: ExternalHandoffKind.threadSummary,
        appLabel: pendingReplace.handoff.displayAppLabel,
        matchedCitationCount: pendingReplace.reply.matchedCitationCount,
        replyHash: pendingReplace.reply.replyHash,
        summaryMode: targetMode,
        previousSummary: previousSummary,
      ),
      archiveRevision: state.archiveRevision + 1,
    );
  }

  /// User chose `[忽略]` on a pending summary replacement.
  void dismissPendingReplace() {
    if (state.pendingReplace == null) return;
    state = state.copyWith(clearPendingReplace: true);
  }

  /// User tapped `[撤销]` after C1-C auto-archive.
  Future<void> undoAutoArchived() async {
    final archived = state.autoArchived;
    if (archived == null) return;
    if (archived.kind == ExternalHandoffKind.threadSummary) {
      final summaryStore = ref.read(summaryStoreProvider);
      if (archived.previousSummary != null) {
        await summaryStore.save(archived.previousSummary!);
      } else {
        await summaryStore.delete(
          archived.siteId,
          archived.threadId,
          mode: archived.summaryMode,
        );
      }
    } else {
      final qaStore = ref.read(threadQaStoreProvider);
      final current = await qaStore.load(archived.siteId, archived.threadId);
      if (current != null) {
        final remaining = current.turns
            .where((t) => t.id != archived.qaTurnId)
            .toList();
        if (remaining.isEmpty && archived.previousQaSession == null) {
          await qaStore.clear(archived.siteId, archived.threadId);
        } else {
          final restored = StoredThreadQaSession(
            siteId: current.siteId,
            threadId: current.threadId,
            turns: remaining,
            postIdsBySequence:
                archived.previousQaSession?.postIdsBySequence ??
                current.postIdsBySequence,
            suggestedFollowups:
                archived.previousQaSession?.suggestedFollowups ??
                current.suggestedFollowups,
            coveredUntilSortKey:
                archived.previousQaSession?.coveredUntilSortKey ??
                current.coveredUntilSortKey,
            model: archived.previousQaSession?.model ?? current.model,
            promptHash:
                archived.previousQaSession?.promptHash ?? current.promptHash,
            updatedAt: _clock(),
          );
          await qaStore.save(restored, previousUpdate: current.updatedAt);
        }
      }
    }
    state = state.copyWith(
      clearAutoArchived: true,
      archiveRevision: state.archiveRevision + 1,
    );
  }

  void clearAutoArchivedBanner() {
    if (state.autoArchived == null) return;
    state = state.copyWith(clearAutoArchived: true);
  }
}

final externalAiHandoffBridgeProvider = Provider<ExternalAiHandoffBridge>(
  (ref) => PlatformExternalAiHandoffBridge(),
);

final installedExternalAiTargetsProvider =
    FutureProvider<List<ExternalAiAppTarget>>((ref) async {
      final bridge = ref.watch(externalAiHandoffBridgeProvider);
      return bridge.listInstalledAiTargets();
    });

final externalAiHandoffProvider =
    NotifierProvider<ExternalAiHandoffController, ExternalAiHandoffState>(
      ExternalAiHandoffController.new,
      name: 'externalAiHandoffProvider',
    );
