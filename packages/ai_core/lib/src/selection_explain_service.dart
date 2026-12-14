import 'editorial_request.dart';
import 'llm_provider.dart';
import 'progress.dart';
import 'prompt_registry.dart';
import 'stores.dart';

enum SelectionExplainMode {
  explain('语境解读', '短术语、黑话、型号给定义与本帖含义。长句拆解逻辑，技术报错拆解故障链路，外文按语境翻译。80–180 字。'),
  simplify('大白话', '零术语，用 1–2 句生活化白话解释，不超过 90 字。'),
  check(
    '核查提示',
    '辨析一手实测、转述传闻或推测，指出前提和盲区。需要最新外部事实或后楼进展时明确说「建议点击下方转入 AI 工作室联网/全帖核查」。',
  );

  const SelectionExplainMode(this.label, this.instruction);
  final String label;
  final String instruction;
}

final class SelectionExplainRequest {
  const SelectionExplainRequest({
    required this.siteId,
    required this.threadId,
    required this.boardName,
    required this.threadTitle,
    required this.postId,
    required this.floor,
    required this.authorName,
    required this.exactText,
    required this.prefix,
    required this.suffix,
    required this.containingPostText,
    this.opExcerpt,
    this.mode = SelectionExplainMode.explain,
  });

  final String siteId, threadId, boardName, threadTitle, postId, authorName;
  final int? floor;
  final String exactText, prefix, suffix, containingPostText;
  final String? opExcerpt;
  final SelectionExplainMode mode;

  String _context() {
    String clip(String s, int n) => String.fromCharCodes(s.runes.take(n));
    final quote = clip(exactText, 380);
    final post = clip(containingPostText, 300);
    final op = clip(opExcerpt ?? '', 500);
    // Share the excerpt budget. Short selections leave room for more OP context.
    final remaining = 810 - quote.runes.length - post.runes.length;
    return [
      '版块：${clip(boardName, 24)} · 标题：${clip(threadTitle, 72)}',
      if (op.isNotEmpty && floor != 1) '首楼前情：${clip(op, remaining)}',
      '所在楼层：${floor == null ? postId : '#$floor'} · ${clip(authorName, 32)}',
      '本楼摘录：$post',
      '前文：${clip(prefix, 32)}',
      '划词原句：$quote${quote.length < exactText.length ? '…（节选）' : ''}',
      '后文：${clip(suffix, 32)}',
    ].join('\n');
  }
}

/// One local-context turn. No forum, web or agent dependencies.
final class SelectionExplainService {
  const SelectionExplainService({required this.request});
  final EditorialRequest request;

  Future<String> explain(
    SelectionExplainRequest input, {
    required LlmCancelToken cancelToken,
    void Function(String)? onDelta,
    ProgressCallback? onProgress,
  }) async {
    cancelToken.check();
    onProgress?.call(
      const AiStageProgress(
        stepIndex: 1,
        totalSteps: 2,
        fraction: 0,
        title: '整理本地语境',
      ),
    );
    final prompt = await request.prompts.resolve(AiPromptKey.selectionExplain);
    cancelToken.check();
    final messages = [
      LlmMessage.system(
        '${prompt.text}\n模式：${input.mode.label}。${input.mode.instruction}',
      ),
      LlmMessage.user(input._context()),
    ];
    onProgress?.call(
      const AiStageProgress(
        stepIndex: 2,
        totalSteps: 2,
        fraction: .5,
        title: '极速生成中…',
      ),
    );
    final answer = await request.stream(
      input.siteId,
      AiFeature.selectionExplain,
      messages,
      cancelToken: cancelToken,
      onDelta: onDelta,
      outputLimit: 320,
      reasoningEffort: LlmReasoningEffort.none,
      stageLabel: '划词原位解读',
    );
    return answer.text.trim();
  }
}
