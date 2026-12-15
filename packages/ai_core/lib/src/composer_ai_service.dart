import 'dart:convert';

import 'package:enough_convert/enough_convert.dart';

import 'editorial_request.dart';
import 'llm_provider.dart';
import 'progress.dart';
import 'prompt_registry.dart';
import 'stores.dart';
import 'structured_schemas.dart';

export 'editorial_inline_diff.dart';

/// Offsets are UTF-16 code units, matching the editor. Only the selected text
/// is sent for revisions. Title suggestions always use the complete draft.
final class ComposerAiInput {
  const ComposerAiInput({
    required this.siteId,
    required this.body,
    this.boardName = '',
    this.typeName,
    this.threadTitle = '',
    this.replyExcerpt,
    this.selectionStart,
    this.selectionEnd,
  });

  final String siteId, body, boardName, threadTitle;
  final String? typeName, replyExcerpt;
  final int? selectionStart, selectionEnd;

  bool get hasSelection {
    final start = selectionStart, end = selectionEnd;
    return start != null &&
        end != null &&
        start >= 0 &&
        end <= body.length &&
        end > start &&
        body.substring(start, end).trim().isNotEmpty;
  }

  int get start => hasSelection ? selectionStart! : 0;
  int get end => hasSelection ? selectionEnd! : body.length;
  String get text => body.substring(start, end);
}

final class ComposerRevision {
  const ComposerRevision(this.input, this.revised);
  final ComposerAiInput input;
  final String revised;
  String get original => input.text;
  bool get noChanges => original == revised;
  String get replacement =>
      input.body.replaceRange(input.start, input.end, revised);
}

typedef ComposerTitle = ({String style, String title});

final class ComposerAiService {
  const ComposerAiService({
    required this.request,
    this.effort = LlmReasoningEffort.none,
  });
  final EditorialRequest request;
  final LlmReasoningEffort effort;

  Future<ComposerRevision> proofread(
    ComposerAiInput input, {
    LlmCancelToken? cancelToken,
    ProgressCallback? onProgress,
    void Function(String)? onDelta,
  }) => _revise(input, cancelToken, onProgress, onDelta);

  Future<ComposerRevision> runCustomInstruction(
    ComposerAiInput input, {
    required String instruction,
    LlmCancelToken? cancelToken,
    ProgressCallback? onProgress,
    void Function(String)? onDelta,
  }) {
    if (instruction.trim().isEmpty) {
      throw const LlmOtherException('请先输入指令');
    }
    return _revise(input, cancelToken, onProgress, onDelta, instruction.trim());
  }

  Future<ComposerRevision> _revise(
    ComposerAiInput input,
    LlmCancelToken? cancelToken,
    ProgressCallback? onProgress,
    void Function(String)? onDelta, [
    String? instruction,
  ]) async {
    final proof = instruction == null;
    // Keep a possible JSON envelope out of the incremental preview, even
    // when a gateway streams the leading whitespace or fence separately.
    bool? buffered;
    final leading = StringBuffer();
    void stream(String chunk) {
      if (buffered == null) {
        leading.write(chunk);
        if (chunk.trimLeft().isEmpty) return;
        buffered = _mayBeStructured(chunk.trimLeft());
        if (!buffered!) onDelta!(leading.toString());
      } else if (!buffered!) {
        onDelta!(chunk);
      }
    }

    final raw = await _generate(
      input,
      proof ? AiPromptKey.composerProofread : AiPromptKey.composerCustomAssist,
      proof ? '正在逐句校对' : '正在按指令处理',
      instruction: instruction,
      cancelToken: cancelToken,
      onProgress: onProgress,
      onDelta: onDelta == null ? null : stream,
    );
    final text = _revisionText(raw, input, instruction);
    final revision = ComposerRevision(input, text);
    if (!revision.noChanges) {
      final candidate = revision.replacement;
      // Validate the recomposed document, even when an edit spans part of
      // a link, fenced block or placeholder that wasn't sent in full.
      if (!preservesComposerAttachments(input.body, candidate)) {
        throw const LlmOtherException('附件引用发生变化，已保留原文，请缩小选区再试');
      }
      if (proof &&
          (!_sameMatches(_protectedMarkdown, input.body, candidate) ||
              !_sameMatches(_forumExpressions, input.body, candidate) ||
              _stockPhrases.any(
                (phrase) =>
                    candidate.contains(phrase) && !input.body.contains(phrase),
              ))) {
        throw const LlmOtherException('校样改变了原有格式或添加了套话，已保留原文');
      }
    }
    if (buffered == true) onDelta?.call(text);
    cancelToken?.check();
    return revision;
  }

  Future<List<ComposerTitle>> suggestTitles(
    ComposerAiInput input, {
    LlmCancelToken? cancelToken,
    ProgressCallback? onProgress,
  }) async {
    final text = await _generate(
      input,
      AiPromptKey.composerSuggestTitles,
      '正在拟定标题',
      cancelToken: cancelToken,
      onProgress: onProgress,
      responseFormat: LlmResponseFormat.jsonSchema(
        name: 'composer_titles',
        schema: kComposerTitlesJsonSchema,
      ),
    );
    final titles = <ComposerTitle>[];
    final seen = <String>{};
    try {
      if (jsonDecode(text) case {'titles': final List<Object?> rows}) {
        for (final row in rows) {
          if (row case {
            'style': final String label,
            'title': final String value,
          }) {
            final title = value.trim(), style = label.trim();
            if (title.isEmpty ||
                style.isEmpty ||
                title.runes.length > 80 ||
                RegExp(r'[!！\x00-\x1f]').hasMatch(title) ||
                gbk.decode(gbk.encode(title), allowInvalid: true) != title ||
                !seen.add(title.toLowerCase())) {
              continue;
            }
            titles.add((style: style, title: title));
            if (titles.length == 3) return titles;
          }
        }
      }
    } on FormatException {
      throw const LlmOtherException('标题格式不完整，请重试');
    }
    throw const LlmOtherException('未收到三个不同且符合论坛要求的标题，请重试');
  }

  Future<String> _generate(
    ComposerAiInput input,
    AiPromptKey key,
    String stage, {
    String? instruction,
    LlmCancelToken? cancelToken,
    ProgressCallback? onProgress,
    void Function(String)? onDelta,
    LlmResponseFormat? responseFormat,
  }) async {
    cancelToken?.check();
    final titles = key == AiPromptKey.composerSuggestTitles;
    final text = titles ? input.body : input.text;
    if (text.trim().isEmpty && instruction == null) {
      throw const LlmOtherException('请先写下正文');
    }
    onProgress?.call(
      const AiStageProgress(
        stepIndex: 1,
        totalSteps: 2,
        fraction: 0,
        title: '整理草稿',
      ),
    );
    final prompt = await request.prompts.resolve(
      key,
      variables: {'board_name': input.boardName},
    );
    // Proofreading is text in, text out. Do not encourage the model to
    // reproduce metadata by wrapping the passage in a JSON object.
    final data = key == AiPromptKey.composerProofread
        ? text
        : jsonEncode({
            'board': input.boardName,
            if (input.typeName != null) 'type': input.typeName,
            if (instruction != null) ...{
              'instruction': instruction,
              'thread_title': input.threadTitle,
              if (input.replyExcerpt != null)
                'reply_target': input.replyExcerpt,
            },
            if (!titles && input.hasSelection)
              'selection': [input.start, input.end],
            'text': text,
          });
    onProgress?.call(
      AiStageProgress(
        stepIndex: 2,
        totalSteps: 2,
        fraction: .5,
        title: stage,
        detail: '共 ${text.runes.length} 字',
      ),
    );
    final result = await request.stream(
      input.siteId,
      AiFeature.composerAssist,
      [LlmMessage.system(prompt.text), LlmMessage.user(data)],
      cancelToken: cancelToken,
      onDelta: onDelta,
      responseFormat: responseFormat,
      reasoningEffort: effort,
      temperature: key == AiPromptKey.composerProofread ? 0 : null,
    );
    return result.text;
  }
}

bool _mayBeStructured(String text) =>
    text.startsWith('{') || text.startsWith('\x60') || text.startsWith('[');

final _jsonFence = RegExp(
  r'^\x60{3}(?:json)?\s*(\{[\s\S]*\})\s*\x60{3}$',
  caseSensitive: false,
);
final _echoedField = RegExp(
  r'\{\s*"(?:board|text|selection|instruction|reply_target|thread_title|type)"\s*:',
);

/// Some endpoints mirror the request shape despite the plain-text contract.
/// Accept one text field with optional, matching context. Never search for
/// an arbitrary nested string or remove braces belonging to the author.
String _revisionText(String raw, ComposerAiInput input, String? instruction) {
  const invalid = LlmOtherException('返回格式异常，已保留原文，请重试');
  final original = input.text;
  if (raw == original) return raw;
  final trimmed = raw.trim();
  final candidate = _jsonFence.firstMatch(trimmed)?[1] ?? trimmed;
  if (!candidate.startsWith('{')) {
    if (_echoedField.hasMatch(candidate) && !_echoedField.hasMatch(original)) {
      throw invalid;
    }
    return raw;
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(candidate);
  } on FormatException {
    throw invalid;
  }
  if (decoded is! Map<String, dynamic>) throw invalid;
  final source = original.trim();
  final requestedJson = instruction?.toLowerCase().contains('json') ?? false;
  if (source.startsWith('{') || _jsonFence.hasMatch(source) || requestedJson) {
    // Never silently strip a JSON draft. Reject a new envelope around an
    // already structured document instead of replacing the author's keys.
    if (decoded.containsKey('text') &&
        ((decoded.containsKey('board') && !source.contains('"board"')) ||
            (!requestedJson && !source.contains('"text"')))) {
      throw invalid;
    }
    return raw;
  }
  final text = decoded['text'];
  if (text is! String || text.trim().isEmpty || _echoedField.hasMatch(text)) {
    throw invalid;
  }
  final context = <String, Object?>{
    'board': input.boardName,
    if (input.typeName != null) 'type': input.typeName,
    if (input.hasSelection) 'selection': [input.start, input.end],
    if (instruction != null) ...{
      'instruction': instruction,
      'thread_title': input.threadTitle,
      if (input.replyExcerpt != null) 'reply_target': input.replyExcerpt,
    },
  };
  for (final field in decoded.entries) {
    if (field.key == 'text') continue;
    if (!context.containsKey(field.key) ||
        jsonEncode(context[field.key]) != jsonEncode(field.value)) {
      throw invalid;
    }
  }
  return text;
}

final _forumExpressions = RegExp(r'手贱|老哥|看不懂');
const _stockPhrases = ['综上所述', '值得注意的是'];
final _attachments = RegExp(
  r'!\[[^\]\n]*\]\(attach:[^)\n]*\)|attach:[^\s)]+|\[(attach(?:img)?)(?:=[^\]]*)?\].*?\[/\1\]',
  caseSensitive: false,
);
final _protectedMarkdown = RegExp(
  r'^ {0,3}(\x60{3,}|~{3,})[^\n]*\n[\s\S]*?(?:^ {0,3}\1[ \t]*$|$(?![\s\S]))'
  r'|(\x60+)[^\n]*?\2|!?\[[^\]\n]*\]\([^)\n]*\)|https?://[^\s<>]+'
  r'|\[/?[a-zA-Z]+(?:=[^\]]*)?\]|^\[[^\]\n]+\]:[^\n]*'
  r'|^[ \t]*(?:#{1,6} |[-+*] |[0-9]+[.)] |>+| {4}|\t)|\r?\n|[*_~\x60|\[\]\\]+',
  multiLine: true,
);

bool preservesComposerAttachments(String original, String revised) =>
    _sameMatches(_attachments, original, revised);

bool _sameMatches(RegExp pattern, String original, String revised) {
  final before = pattern.allMatches(original).iterator;
  for (final match in pattern.allMatches(revised)) {
    if (!before.moveNext() || before.current[0] != match[0]) return false;
  }
  return !before.moveNext();
}
