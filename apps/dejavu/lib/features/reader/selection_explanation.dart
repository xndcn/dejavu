import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart' show HighlightConflictException;

import '../../core/providers.dart';
import '../ai_studio/streaming_markdown.dart';
import 'highlight_widgets.dart';

/// One in-flight explanation per reading surface. A preview shadows the stored
/// row until Drift publishes the committed text, including for a mode change.
mixin SelectionExplanation<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  LlmCancelToken? _token;
  AiTextBuffer? _buffer;
  LocalPostHighlight? _preview;
  LocalPostHighlight? _original;
  bool get explanationActive => _token != null;
  HighlightStream? _stream;
  bool _committing = false;

  String? get previewId => _preview?.id;
  HighlightStream? streamFor(String postId) =>
      _preview?.postId == postId ? _stream : null;

  List<LocalPostHighlight> withPreview(
    String postId,
    List<LocalPostHighlight> rows,
  ) {
    final preview = _preview;
    if (preview == null || preview.postId != postId) return rows;
    return [...rows.where((h) => h.id != preview.id), preview];
  }

  void reconcileExplanation(List<LocalPostHighlight> items) {
    final preview = _preview;
    if (preview != null &&
        _stream == null &&
        items.any(
          (h) =>
              h.id == preview.id &&
              h.isAi &&
              h.noteText == preview.noteText &&
              h.aiMode == preview.aiMode,
        )) {
      _preview = null;
    }
  }

  void cancelExplanation() {
    _token?.cancel();
    _token = null;
    _buffer?.dispose();
    _buffer = null;
    _stream = null;
    _preview = null;
    _original = null;
    _committing = false;
  }

  @override
  void dispose() {
    cancelExplanation();
    super.dispose();
  }

  void displayExplanation(String? id);
  void explanationMessage(String message);

  Future<void> copyHighlight(LocalPostHighlight hl) async {
    final text = hl.hasNote
        ? '${hl.exactText}\n\n${hl.noteText}'
        : hl.exactText;
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } on PlatformException {
      if (mounted) explanationMessage('复制失败，请重试');
      return;
    }
    if (!mounted) return;
    unawaited(HapticFeedback.lightImpact());
    explanationMessage(hl.hasNote ? '已复制划线原句与批注' : '已复制划线原句');
  }

  Future<void> explainSelection({
    required String threadId,
    required String threadTitle,
    required String boardId,
    required String boardName,
    Post? post,
    LocalPostNote? snapshot,
    int? page,
    bool? isOp,
    String? opExcerpt,
    ResolvedHighlightSelection? selection,
    LocalPostHighlight? existing,
    SelectionExplainMode mode = SelectionExplainMode.explain,
  }) async {
    assert((snapshot == null) != (post == null));
    if (_committing) return;
    final service = ref.read(selectionExplainServiceProvider);
    if (service == null) {
      explanationMessage('请先在 AI 引擎设置中启用 AI 并配置模型和 API Key');
      return;
    }
    if (selection == null && existing == null) return;
    final store = ref.read(collectionsStoreProvider);
    final postId = post?.id ?? snapshot!.postId;
    final content = post?.content ?? snapshot!.content;
    // A mode switch during the first stream still owns a temporary id.
    final switching =
        existing != null && existing.id == previewId && _stream != null;
    final previous = switching ? _original : existing;
    if (_preview != null && !switching) {
      setState(() => displayExplanation(null));
    }
    cancelExplanation();
    final token = _token = LlmCancelToken();
    bool current() => mounted && identical(_token, token);
    void discard() {
      if (!current()) return;
      setState(() {
        final id = _original?.hasNote == true ? _original?.id : null;
        cancelExplanation();
        displayExplanation(id);
      });
    }

    try {
      if (selection != null) {
        existing = await store.highlightAt(
          postId: postId,
          content: content,
          exactText: selection.exactText,
          blockIndex: selection.blockIndex,
          startOffset: selection.startOffset,
          endOffset: selection.endOffset,
        );
        if (!current()) return;
      }
      _original = selection == null ? previous : existing;
      final now = DateTime.now().toUtc();
      final target =
          existing ??
          LocalPostHighlight(
            id: generateLocalHighlightId(postId),
            siteId: store.siteId,
            threadId: threadId,
            postId: postId,
            color: HighlightColor.c4,
            blockIndex: selection!.blockIndex,
            startOffset: selection.startOffset,
            endOffset: selection.endOffset,
            exactText: selection.exactText,
            prefix: selection.prefix,
            suffix: selection.suffix,
            createdAt: now,
            updatedAt: now,
          );
      final preview = target.copyWith(
        origin: HighlightOrigin.ai,
        aiMode: mode.name,
        color: HighlightColor.c4,
        noteText: '',
      );
      final buffer = _buffer = AiTextBuffer();
      var stopped = false;
      void stop() {
        if (!current() || _committing) return;
        stopped = true;
        token.cancel();
        if (buffer.latestText.trim().isEmpty) discard();
      }

      String text;
      try {
        text = await service.explain(
          SelectionExplainRequest(
            siteId: store.siteId,
            threadId: threadId,
            threadTitle: threadTitle,
            boardName: boardName,
            postId: postId,
            floor: post?.floor ?? snapshot?.floor,
            authorName: post?.authorName ?? snapshot!.authorName,
            exactText: target.exactText,
            prefix: selection?.prefix ?? target.prefix,
            suffix: selection?.suffix ?? target.suffix,
            containingPostText: content.plainText(),
            opExcerpt: opExcerpt,
            mode: mode,
          ),
          cancelToken: token,
          onDelta: (delta) {
            if (current() && !token.isCancelled) buffer.append(delta);
          },
          onProgress: (stage) {
            if (!current()) return;
            setState(() {
              _preview = preview;
              _stream = (text: buffer, stage: stage, stop: stop);
              displayExplanation(target.id);
            });
          },
        );
      } on LlmCancelledException {
        if (!current() || !stopped) {
          discard();
          return;
        }
        text = buffer.latestText.trim();
      }
      if (!current()) return;
      if (text.isEmpty) {
        discard();
        return;
      }
      _committing = true;
      // A handwritten annotation on the exact range must survive conversion.
      final original = _original;
      if (original != null) {
        const marker = '\n\n我的批注：';
        final split = original.noteText.indexOf(marker);
        if (!original.isAi && original.hasNote) {
          text += marker + original.noteText;
        } else if (split >= 0) {
          text += original.noteText.substring(split);
        }
      }
      if (original != null) {
        await store.updateHighlightAiContent(
          target.id,
          expected: original,
          noteText: text,
          aiMode: mode.name,
        );
      } else if (snapshot != null) {
        await store.upsertHighlightOnSnapshot(
          id: target.id,
          note: snapshot,
          color: HighlightColor.c4,
          origin: HighlightOrigin.ai,
          aiMode: mode.name,
          blockIndex: target.blockIndex,
          startOffset: target.startOffset,
          endOffset: target.endOffset,
          exactText: target.exactText,
          prefix: target.prefix,
          suffix: target.suffix,
          noteText: text,
        );
      } else {
        await store.upsertHighlight(
          id: target.id,
          threadId: threadId,
          threadTitle: threadTitle,
          boardId: boardId,
          boardName: boardName,
          post: post!,
          page: page,
          isOp: isOp,
          color: HighlightColor.c4,
          origin: HighlightOrigin.ai,
          aiMode: mode.name,
          blockIndex: target.blockIndex,
          startOffset: target.startOffset,
          endOffset: target.endOffset,
          exactText: target.exactText,
          prefix: target.prefix,
          suffix: target.suffix,
          noteText: text,
        );
      }
      if (!current()) return;
      setState(() {
        _token = null;
        cancelExplanation();
        _preview = preview.copyWith(noteText: text, updatedAt: now);
        reconcileExplanation(savedExplanationRows);
      });
    } catch (error) {
      if (!current()) return;
      discard();
      explanationMessage(switch (error) {
        LlmBudgetExceededException() => '${error.message}，请查看用量与预算',
        HighlightConflictException() => '划线已变更，本次解读未保存',
        LlmAuthException() => '请检查 AI 引擎设置中的 API Key',
        _ => '解读未保存，请稍后重试',
      });
    }
  }

  List<LocalPostHighlight> get savedExplanationRows;

  void prepareStudio(LocalPostHighlight hl, int? floor) {
    ref
        .read(aiStudioLaunchIntentProvider.notifier)
        .set(
          AiStudioLaunchIntent(
            threadId: hl.threadId,
            startInQa: true,
            focusedPostId: hl.postId,
            focusedFloor: floor,
            prefilledQuestion:
                '选区原文：${hl.exactText}\n原位解读：${hl.noteText}\n请结合全帖其他楼层进一步分析，区分实测与推测，必要时联网核查并标明依据。',
          ),
        );
  }
}
