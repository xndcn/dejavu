import 'dart:math' as math;

import 'package:forum_core/forum_core.dart';

import 'editorial_request.dart';
import 'llm_provider.dart';
import 'post_compressor.dart';
import 'progress.dart';
import 'prompt_registry.dart';
import 'stores.dart';
import 'thread_gist_derivation.dart';
import 'token_estimator.dart';

const kThreadGistBatchLimit = 8;
typedef ThreadGistInput = ({
  String title,
  Post opPost,
  List<Post> headPosts,
  List<Post> tailPosts,
  int totalReplyCount,
  int latestSortKey,
});
typedef ThreadGistLoader =
    Future<ThreadGistInput> Function(
      String threadId, {
      required ForumCancellation cancellation,
      required bool forceRefreshTail,
      required void Function(String) onStage,
    });

final class ThreadGistService {
  const ThreadGistService({
    required this.request,
    required this.store,
    required this.loadPosts,
  });
  final EditorialRequest request;
  final ThreadGistStore store;
  final ThreadGistLoader loadPosts;

  Future<StoredThreadGist> generate(
    String siteId,
    String threadId, {
    required LlmCancelToken cancelToken,
    bool forceRefreshTail = false,
    ProgressCallback? onProgress,
  }) async {
    void stage(int step, String title) => onProgress?.call(
      AiStageProgress(
        stepIndex: step,
        totalSteps: 3,
        fraction: (step - 1) / 3,
        title: title,
      ),
    );
    cancelToken.check();
    stage(1, '检查预算');
    await request.checkBudget(request.clock().toUtc());
    cancelToken.check();
    stage(1, '读取首末页');
    final input = await loadPosts(
      threadId,
      cancellation: cancelToken,
      forceRefreshTail: forceRefreshTail,
      onStage: (label) => stage(1, label),
    );
    cancelToken.check();
    final prompt = await request.prompts.resolve(AiPromptKey.threadGist);
    final messages = _messages(input, prompt.text);
    stage(2, '提炼微摘要');
    final answer = await request.stream(
      siteId,
      AiFeature.threadGist,
      messages,
      streaming: false,
      outputLimit: 200,
      reasoningEffort: LlmReasoningEffort.none,
      cancelToken: cancelToken,
      stageLabel: '列表速览微摘要',
    );
    final text = cleanThreadGist(answer.text, maxSentences: 1);
    final title = input.title.trim();
    // Do not pad sparse evidence or silently accept a headline as a gist.
    final sparse =
        messages.last.content.split('\n').skip(1).join().runes.length < 80;
    if (text.isEmpty ||
        (!sparse && text.runes.length < 40) ||
        (title.isNotEmpty &&
            (text == title || (title.length >= 6 && text.startsWith(title))))) {
      throw const LlmOtherException('未得到有效速览，请重试');
    }
    final now = request.clock().toUtc();
    final gist = StoredThreadGist(
      siteId: siteId,
      threadId: threadId,
      gist: text,
      source: ThreadGistSource.dedicated,
      coveredReplyCount: input.totalReplyCount,
      coveredUntilSortKey: input.latestSortKey,
      model: request.model,
      promptHash: prompt.promptHash,
      createdAt: now,
      updatedAt: now,
    );
    stage(3, '保存微摘要');
    cancelToken.check();
    await store.save(gist);
    return gist;
  }

  List<LlmMessage> _messages(ThreadGistInput input, String prompt) {
    final op = input.opPost;
    final seen = {op.id};
    final replies = [
      ...input.tailPosts.reversed
          .where((p) => !p.isDeleted && seen.add(p.id))
          .take(15),
      ...input.headPosts.where((p) => !p.isDeleted && seen.add(p.id)).take(3),
    ];
    final title = String.fromCharCodes(input.title.runes.take(90));
    final header = '标题（仅作背景，禁止复述）：$title';
    const estimator = TokenEstimator();
    final limit = math.min(
      1800,
      TokenEstimator.availableInputBudget(
        contextWindow: request.budget.contextWindow,
        maxOutputTokens: 200,
      ),
    );
    var remaining =
        limit -
        estimator.estimateMessages([
          LlmMessage.system(prompt),
          LlmMessage.user(header),
        ]);
    final lines = <int, String>{};
    for (final p in [op, ...replies]) {
      if (remaining < 20) break;
      final unit = PostCompressor.compress([
        p,
      ], startingSequence: p.floor ?? 1).units.single.text;
      final body = unit.split('\n').skip(1).join(' ').trim();
      if (body.isEmpty ||
          RegExp(
            r'^(顶+|帮顶|路过|马克|同问|沙发|围观|mark)[。.!！ ]*$',
            caseSensitive: false,
          ).hasMatch(body)) {
        continue;
      }
      final label = p.floor == null ? '回帖' : '#${p.floor}';
      final prefix =
          '$label${p.authorId.isNotEmpty && p.authorId == op.authorId ? " 楼主" : ""} ';
      final maxChars = identical(p, op) ? 400 : 80;
      final line =
          prefix +
          String.fromCharCodes(
            body.runes.take(math.min(maxChars, remaining - prefix.length - 1)),
          );
      remaining -= estimator.estimateText(line) + 1;
      lines[p.sortKey] = line;
    }
    if (lines.isEmpty) throw const LlmOtherException('首末页缺少可用正文');
    final ordered = lines.keys.toList()..sort();
    return [
      LlmMessage.system(prompt),
      LlmMessage.user(
        [header, for (final key in ordered) lines[key]!].join('\n'),
      ),
    ];
  }

  Future<void> generateBatch(
    String siteId,
    Iterable<String> ids, {
    required LlmCancelToken cancelToken,
    Set<String> refreshIds = const {},
    ProgressCallback? onProgress,
    void Function(String, LlmCancelToken)? onStart,
    void Function(String, AiStageProgress)? onThreadProgress,
    void Function(String, StoredThreadGist?)? onComplete,
    void Function(String, Object)? onError,
  }) async {
    final queue = ids.toSet().take(kThreadGistBatchLimit).toList();
    var next = 0, completed = 0;
    Object? failure;
    var exhausted = false;
    void report(String stage) => onProgress?.call(
      AiStageProgress(
        stepIndex: completed,
        totalSteps: queue.length,
        fraction: completed / queue.length,
        title: stage,
        detail: '$completed/${queue.length} 篇',
      ),
    );
    Future<void> worker() async {
      while (!cancelToken.isCancelled && !exhausted && next < queue.length) {
        final id = queue[next++];
        final child = LlmCancelToken();
        final detach = cancelToken.addListener(child.cancel);
        StoredThreadGist? result;
        try {
          onStart?.call(id, child);
          result = await generate(
            siteId,
            id,
            cancelToken: child,
            forceRefreshTail: refreshIds.contains(id),
            onProgress: (progress) {
              onThreadProgress?.call(id, progress);
              report(progress.title);
            },
          );
        } catch (e) {
          if (!child.isCancelled) {
            if (e is LlmBudgetExceededException || e is LlmAuthException) {
              exhausted = true;
              failure = e;
            }
            failure ??= e;
            onError?.call(id, e);
          }
        } finally {
          detach();
          completed++;
          onComplete?.call(id, result);
          report(
            result != null
                ? '已保存'
                : child.isCancelled
                ? '已停止'
                : '未生成',
          );
        }
      }
    }

    await Future.wait([worker(), worker()]);
    cancelToken.check();
    if (failure != null && onError == null) throw failure!;
  }
}
