import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:forum_core/forum_core.dart';

import 'post_compressor.dart';
import 'prompt_registry.dart';
import 'stores.dart';

/// Threshold (in characters) separating Android `ACTION_SEND` inline text from
/// temporary `.md` FileProvider attachment transport to avoid Binder
/// `TransactionTooLargeException`.
const int kExternalHandoffTextCharLimit = 10000;

/// Active window during which returning to Dejavu checks the clipboard once for
/// an external AI reply.
const Duration kExternalHandoffWindow = Duration(minutes: 15);

enum ExternalHandoffKind { threadSummary, singleFloor }

enum ExternalHandoffTransportMode { inlineText, markdownFile }

/// Packaged prompt + thread payload ready to send to an external AI app or
/// desktop clipboard/export flow.
final class ExternalHandoffPayload {
  ExternalHandoffPayload({
    required this.kind,
    required this.transportMode,
    required this.inlineText,
    required this.markdownFileContent,
    required this.suggestedFileName,
    required this.clipboardText,
    required this.outboundHash,
    required this.charCount,
    required this.floorCount,
    required this.coveredUntilSortKey,
    required this.promptHash,
    required Map<int, String> postIdsBySequence,
    this.mode,
    this.focusedFloor,
    this.focusedPostId,
    this.question,
  }) : postIdsBySequence = Map<int, String>.unmodifiable(postIdsBySequence);

  final ExternalHandoffKind kind;
  final ExternalHandoffTransportMode transportMode;

  /// Complete prompt + compressed body (used directly when
  /// [transportMode] == [ExternalHandoffTransportMode.inlineText]).
  final String inlineText;

  /// Markdown document content written to temporary `.md` file when
  /// [transportMode] == [ExternalHandoffTransportMode.markdownFile].
  final String markdownFileContent;

  /// Sanitized `.md` file name without path separators or illegal chars.
  final String suggestedFileName;

  /// Text written to the system clipboard on outbound handoff:
  /// - Short posts: full [inlineText] (backup in case target app truncates).
  /// - Long posts: concise analysis instruction (so user can paste alongside
  ///   the `.md` attachment if the target app ignores `EXTRA_TEXT`).
  final String clipboardText;

  /// SHA-256 hex digest of [clipboardText] (normalized) used on resume to
  /// ignore unchanged clipboard snapshots.
  final String outboundHash;

  final int charCount;
  final int floorCount;
  final int coveredUntilSortKey;
  final String promptHash;
  final Map<int, String> postIdsBySequence;
  final SummaryMode? mode;
  final int? focusedFloor;
  final String? focusedPostId;
  final String? question;

  bool get usesMarkdownFile =>
      transportMode == ExternalHandoffTransportMode.markdownFile;
}

/// Session-scoped record representing an in-flight external AI handoff waiting
/// for a clipboard reply within [kExternalHandoffWindow].
final class PendingExternalHandoff {
  PendingExternalHandoff({
    required this.siteId,
    required this.threadId,
    required this.kind,
    required this.outboundHash,
    required this.promptHash,
    required this.coveredUntilSortKey,
    required this.coveredPostCount,
    required this.sentAt,
    required Map<int, String> postIdsBySequence,
    this.mode,
    this.focusedFloor,
    this.focusedPostId,
    this.question,
    this.targetAppName = '',
    this.targetPackageName,
  }) : postIdsBySequence = Map<int, String>.unmodifiable(postIdsBySequence);

  final String siteId;
  final String threadId;
  final ExternalHandoffKind kind;
  final SummaryMode? mode;
  final int? focusedFloor;
  final String? focusedPostId;
  final String? question;
  final String targetAppName;
  final String? targetPackageName;
  final String outboundHash;
  final String promptHash;
  final int coveredUntilSortKey;
  final int coveredPostCount;
  final Map<int, String> postIdsBySequence;
  final DateTime sentAt;

  String get displayAppLabel =>
      targetAppName.trim().isEmpty ? '外部 AI' : targetAppName.trim();

  String get archiveModelLabel =>
      targetAppName.trim().isEmpty ? '外部归档' : '外部归档 · ${targetAppName.trim()}';

  bool isExpiredAt(DateTime now, {Duration window = kExternalHandoffWindow}) {
    final diff = now.difference(sentAt);
    return diff.isNegative || diff > window;
  }
}

/// High-confidence external AI reply parsed from the clipboard, with floor
/// citations normalized to Dejavu's `[n]` chip syntax.
final class DetectedExternalReply {
  const DetectedExternalReply({
    required this.normalizedMarkdown,
    required this.matchedCitationCount,
    required this.charCount,
    required this.replyHash,
  });

  final String normalizedMarkdown;
  final int matchedCitationCount;
  final int charCount;
  final String replyHash;
}

/// Builds structured external AI handoff packages for thread summaries and
/// single-floor explanations using production [PostCompressor] and
/// [PromptRegistry].
abstract final class ExternalHandoffBuilder {
  static Future<ExternalHandoffPayload> buildThreadSummary({
    required String threadId,
    required String threadTitle,
    required List<Post> posts,
    required SummaryMode mode,
    PromptRegistry prompts = const PromptRegistry(),
    String boardName = '',
    int textCharLimit = kExternalHandoffTextCharLimit,
  }) async {
    final activePosts = posts.where((p) => !p.isDeleted).toList();
    if (activePosts.isEmpty) {
      throw ArgumentError.value(
        posts,
        'posts',
        'must contain non-deleted posts',
      );
    }

    final resolved = await prompts.resolveMode(
      mode,
      variables: {'board_name': boardName},
    );
    final modeLabel = prompts.labelFor(mode);
    final taskInstruction = _stripInternalFollowupProtocol(resolved.text);
    final compressed = PostCompressor.compress(activePosts);
    final body = compressed.joinUnits();
    final safeTitle = threadTitle.trim().isEmpty ? '未命名帖子' : threadTitle.trim();
    final boardSuffix = boardName.trim().isEmpty ? '' : '（${boardName.trim()}）';

    final inlineBuf = StringBuffer()
      ..writeln('请作为专业编辑，按「$modeLabel」视角分析以下论坛帖子$boardSuffix：')
      ..writeln('帖子标题：$safeTitle')
      ..writeln()
      ..writeln('任务要求：')
      ..writeln(taskInstruction)
      ..writeln()
      ..writeln('输出格式要求：')
      ..writeln('- 使用清晰简洁的中文 Markdown 分点输出；')
      ..writeln('- 每个关键事实、观点或报价出处请用方括号楼层序号标注，例如 [1]、[14]（对应正文每楼开头的 [n] 编号）。')
      ..writeln()
      ..writeln('---')
      ..writeln('帖子正文（共 ${activePosts.length} 楼）：')
      ..writeln()
      ..write(body);
    final inlineText = inlineBuf.toString();

    final markdownDoc = StringBuffer()
      ..writeln('# $safeTitle')
      ..writeln()
      ..writeln('- 视角：$modeLabel')
      ..ifNonEmptyLine('- 版块：', boardName)
      ..writeln('- 楼层数：${activePosts.length} 楼')
      ..writeln()
      ..writeln('## 分析指令')
      ..writeln(taskInstruction)
      ..writeln()
      ..writeln('请使用中文 Markdown 分点回答，并用 `[楼层序号]`（如 `[14]`）标注关键出处。')
      ..writeln()
      ..writeln('## 帖子正文')
      ..writeln()
      ..write(body);

    final charCount = inlineText.length;
    final transportMode = charCount > textCharLimit
        ? ExternalHandoffTransportMode.markdownFile
        : ExternalHandoffTransportMode.inlineText;

    final shortClipboardBuf = StringBuffer()
      ..writeln(
        '请阅读附件中的论坛帖子《$safeTitle》（共 ${activePosts.length} 楼），按「$modeLabel」视角用中文 Markdown 分点总结；并在关键事实和观点处用 [楼层序号]（如 [14]）标注出处。',
      )
      ..write('补充要求：$taskInstruction');
    final shortClipboardPrompt = shortClipboardBuf.toString();

    final clipboardText =
        transportMode == ExternalHandoffTransportMode.markdownFile
        ? shortClipboardPrompt
        : inlineText;

    return ExternalHandoffPayload(
      kind: ExternalHandoffKind.threadSummary,
      transportMode: transportMode,
      inlineText: inlineText,
      markdownFileContent: markdownDoc.toString().trimRight(),
      suggestedFileName: sanitizeFileName('dejavu_${threadId}_$safeTitle'),
      clipboardText: clipboardText,
      outboundHash: contentHash(clipboardText),
      charCount: charCount,
      floorCount: activePosts.length,
      coveredUntilSortKey: activePosts.last.sortKey,
      promptHash: resolved.promptHash,
      postIdsBySequence: compressed.postIdsBySequence,
      mode: mode,
    );
  }

  static Future<ExternalHandoffPayload> buildSingleFloor({
    required String threadId,
    required String threadTitle,
    required List<Post> posts,
    required String focusedPostId,
    int? focusedFloor,
    String? question,
    Map<int, String> existingPostIdsBySequence = const <int, String>{},
    PromptRegistry prompts = const PromptRegistry(),
    String boardName = '',
    int textCharLimit = kExternalHandoffTextCharLimit,
  }) async {
    final activePosts = posts.where((p) => !p.isDeleted).toList();
    if (activePosts.isEmpty) {
      throw ArgumentError.value(
        posts,
        'posts',
        'must contain non-deleted posts',
      );
    }

    final existingSeqByPostId = <String, int>{
      for (final entry in existingPostIdsBySequence.entries)
        entry.value: entry.key,
    };
    final compressedAll = PostCompressor.compress(
      activePosts,
      reuseSequences: existingSeqByPostId.isNotEmpty,
      existingSeqByPostId: existingSeqByPostId,
    );

    final targetIndex = activePosts.indexWhere((p) => p.id == focusedPostId);
    if (targetIndex < 0) {
      throw ArgumentError.value(
        focusedPostId,
        'focusedPostId',
        'target post not found in posts',
      );
    }
    final targetPost = activePosts[targetIndex];
    final targetUnit = compressedAll.units[targetIndex];
    final effectiveFloor =
        focusedFloor ?? targetPost.floor ?? targetUnit.sequence;

    final selectedPostIds = <String>{targetPost.id};
    selectedPostIds.add(activePosts.first.id);
    for (final refId in _extractReferencedPostIds(targetPost.content)) {
      selectedPostIds.add(refId);
    }
    if (targetIndex > 0) selectedPostIds.add(activePosts[targetIndex - 1].id);
    if (targetIndex + 1 < activePosts.length) {
      selectedPostIds.add(activePosts[targetIndex + 1].id);
    }

    final contextUnits = <CompressedPostUnit>[
      for (final unit in compressedAll.units)
        if (selectedPostIds.contains(unit.postId)) unit,
    ];
    final contextMap = <int, String>{
      for (final unit in contextUnits) unit.sequence: unit.postId,
    };

    final resolvedQuestion = (question ?? '').trim().isNotEmpty
        ? question!.trim()
        : await prompts.resolveInstruction(
            AiPromptKey.floorExplainQuestion,
            variables: {
              'board_name': boardName,
              'floor': '#$effectiveFloor',
              'author_name': targetPost.authorName,
            },
          );
    final finalQuestion = resolvedQuestion.trim().isEmpty
        ? '请解读该楼层的核心观点与事实依据'
        : resolvedQuestion.trim();

    final safeTitle = threadTitle.trim().isEmpty ? '未命名帖子' : threadTitle.trim();
    final boardSuffix = boardName.trim().isEmpty ? '' : '（${boardName.trim()}）';
    final contextBody = _joinDoubleNewline(contextUnits.map((u) => u.text));
    final secondaryExample = contextUnits.first.sequence == targetUnit.sequence
        ? '[1]'
        : '[${contextUnits.first.sequence}]';

    final inlineBuf = StringBuffer()
      ..writeln(
        '请结合以下论坛帖子上下文$boardSuffix，重点解读 [${targetUnit.sequence}] 楼（#$effectiveFloor · ${targetPost.authorName}）：',
      )
      ..writeln('帖子标题：$safeTitle')
      ..writeln('具体问题：$finalQuestion')
      ..writeln()
      ..writeln('输出格式要求：')
      ..writeln('- 使用清晰简洁的中文 Markdown 分点解读，说明该楼核心观点、上下文关联与事实依据；')
      ..writeln(
        '- 引用任意楼层时请用方括号楼层序号标注，例如 [${targetUnit.sequence}]、$secondaryExample。',
      )
      ..writeln()
      ..writeln('---')
      ..writeln('相关楼层摘录（共 ${contextUnits.length} 楼）：')
      ..writeln()
      ..write(contextBody);
    final inlineStr = inlineBuf.toString();

    final markdownDoc = StringBuffer()
      ..writeln('# $safeTitle · #$effectiveFloor 楼解读')
      ..writeln()
      ..writeln(
        '- 目标楼层：[${targetUnit.sequence}] #$effectiveFloor · ${targetPost.authorName}',
      )
      ..ifNonEmptyLine('- 版块：', boardName)
      ..writeln('- 问题：$finalQuestion')
      ..writeln()
      ..writeln('请使用中文 Markdown 分点解读，并用 `[楼层序号]` 标注出处。')
      ..writeln()
      ..writeln('## 相关楼层正文')
      ..writeln()
      ..write(contextBody);

    final charCount = inlineStr.length;
    final transportMode = charCount > textCharLimit
        ? ExternalHandoffTransportMode.markdownFile
        : ExternalHandoffTransportMode.inlineText;

    final shortClipboardPrompt =
        '请阅读附件中的帖子《$safeTitle》上下文，重点解读 [${targetUnit.sequence}] 楼（#$effectiveFloor · ${targetPost.authorName}）：$finalQuestion。'
        '请用中文 Markdown 分点回答，并用 [楼层序号] 标注引用。';

    final clipboardText =
        transportMode == ExternalHandoffTransportMode.markdownFile
        ? shortClipboardPrompt
        : inlineStr;

    return ExternalHandoffPayload(
      kind: ExternalHandoffKind.singleFloor,
      transportMode: transportMode,
      inlineText: inlineStr,
      markdownFileContent: markdownDoc.toString().trimRight(),
      suggestedFileName: sanitizeFileName(
        'dejavu_${threadId}_f${effectiveFloor}_$safeTitle',
      ),
      clipboardText: clipboardText,
      outboundHash: contentHash(clipboardText),
      charCount: charCount,
      floorCount: contextUnits.length,
      coveredUntilSortKey: activePosts.last.sortKey,
      promptHash: '',
      postIdsBySequence: contextMap,
      focusedFloor: effectiveFloor,
      focusedPostId: targetPost.id,
      question: finalQuestion,
    );
  }

  /// Computes a stable SHA-256 digest over trimmed LF-normalized text.
  static String contentHash(String text) {
    final normalized = _normalizeLineEndings(text).trim();
    return sha256.convert(utf8.encode(normalized)).toString();
  }

  /// Produces a safe `.md` filename suitable for Android FileProvider and Linux
  /// file pickers (strips path separators, control chars, and OS-reserved chars).
  static String sanitizeFileName(String rawBase, {int maxStemRunes = 48}) {
    final cleaned = rawBase
        .replaceAll(RegExp(r'[/:*?"<>|\x00-\x1F\x7F]+'), '_')
        .replaceAll(String.fromCharCode(92), '_')
        .replaceAll(RegExp(r'\.{2,}'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^[_\.\-]+|[_\.\-]+$'), '');
    final stem = cleaned.isEmpty ? 'dejavu_thread' : cleaned;
    final runes = stem.runes.toList();
    final truncated = runes.length <= maxStemRunes
        ? stem
        : String.fromCharCodes(
            runes.take(maxStemRunes),
          ).replaceAll(RegExp(r'[_\.\-]+$'), '');
    final finalStem = truncated.isEmpty ? 'dejavu_thread' : truncated;
    return '$finalStem.md';
  }

  static String _stripInternalFollowupProtocol(String prompt) {
    final idx = prompt.indexOf(followupMarker);
    if (idx >= 0) {
      final before = _normalizeLineEndings(
        prompt.substring(0, idx),
      ).trimRight();
      final lines = LineSplitter.split(before).toList();
      if (lines.isNotEmpty && lines.last.contains('追问')) {
        lines.removeLast();
      }
      return _joinLines(lines).trim();
    }
    return prompt.trim();
  }

  static Set<String> _extractReferencedPostIds(Content content) {
    final ids = <String>{};
    void visitBlocks(List<Block> blocks) {
      for (final block in blocks) {
        switch (block) {
          case QuoteBlock(:final postId, :final blocks):
            if (postId != null && postId.isNotEmpty) ids.add(postId);
            visitBlocks(blocks);
          case TextBlock(:final inlines):
            for (final inline in inlines) {
              if (inline is PostRefInline && inline.postId.isNotEmpty) {
                ids.add(inline.postId);
              }
            }
          default:
            break;
        }
      }
    }

    visitBlocks(content.blocks);
    return ids;
  }
}

/// High-precision detector for clipboard content copied back from an external
/// AI app within the active handoff window, plus syntax-aware floor citation
/// normalization (`[#14]` / `#14` / `14楼` / `第14楼` -> `[14]`).
abstract final class ExternalReplyDetector {
  static final RegExp _urlOnlyRegex = RegExp(
    r'^\s*https?://\S+\s*$',
    caseSensitive: false,
  );
  static final RegExp _punctuationRegex = RegExp(r'[。！？；，：、.!?;:\-\*#]');

  /// Evaluates [clipboardText] against [pending]. Returns `null` when expired,
  /// empty, identical to outbound prompt, or too low-confidence (short / URL /
  /// single sentence fragment).
  static DetectedExternalReply? detect({
    required String? clipboardText,
    required PendingExternalHandoff pending,
    DateTime? now,
    Duration window = kExternalHandoffWindow,
  }) {
    if (clipboardText == null) return null;
    final currentTime = now ?? DateTime.now().toUtc();
    if (pending.isExpiredAt(currentTime, window: window)) return null;

    final trimmed = _normalizeLineEndings(clipboardText).trim();
    if (trimmed.isEmpty) return null;

    final replyHash = ExternalHandoffBuilder.contentHash(trimmed);
    if (replyHash == pending.outboundHash) return null;

    if (_urlOnlyRegex.hasMatch(trimmed)) return null;

    final compactLen = trimmed.replaceAll(RegExp(r'\s+'), '').length;
    final minLen = pending.kind == ExternalHandoffKind.threadSummary ? 60 : 40;
    if (compactLen < minLen) return null;

    // Reject single-line fragments without sentence punctuation or structure.
    final isSingleLine = !trimmed.contains(_lf);
    if (isSingleLine && !_punctuationRegex.hasMatch(trimmed)) {
      return null;
    }

    final normalized = normalizeFloorCitations(
      trimmed,
      validSequences: pending.postIdsBySequence.keys.toSet(),
    );

    return DetectedExternalReply(
      normalizedMarkdown: normalized.markdown,
      matchedCitationCount: normalized.matchedCount,
      charCount: normalized.markdown.replaceAll(RegExp(r'\s+'), '').length,
      replyHash: replyHash,
    );
  }

  /// Normalizes common external-AI floor citation notations (`[#14]`, `#14`,
  /// `第14楼`, `14楼`) into Dejavu's native `[14]` citation chip syntax when
  /// the referenced floor number exists in [validSequences].
  ///
  /// Strictly skips fenced code blocks (`` ```...``` ``), inline code spans
  /// (`` `...` ``), Markdown link URLs (`[label](url)`), bare URLs, and
  /// existing `[14]` tokens.
  static ({String markdown, int matchedCount}) normalizeFloorCitations(
    String markdown, {
    required Set<int> validSequences,
  }) {
    if (markdown.isEmpty || validSequences.isEmpty) {
      return (markdown: markdown, matchedCount: 0);
    }

    final lines = _normalizeLineEndings(markdown).split(_lf);
    final outLines = <String>[];
    var inFence = false;
    var fenceChar = '';
    var totalMatched = 0;

    for (final line in lines) {
      final fenceMatch = RegExp(r'^\s*(```+|~~~+)').firstMatch(line);
      if (fenceMatch != null) {
        final marker = fenceMatch.group(1)!;
        if (!inFence) {
          inFence = true;
          fenceChar = marker[0];
        } else if (marker[0] == fenceChar) {
          inFence = false;
          fenceChar = '';
        }
        outLines.add(line);
        continue;
      }
      if (inFence) {
        outLines.add(line);
        continue;
      }
      final res = _normalizeLine(line, validSequences);
      outLines.add(res.line);
      totalMatched += res.matched;
    }

    return (markdown: _joinLines(outLines), matchedCount: totalMatched);
  }

  // Matches protected regions (inline code, markdown link, bare URL, existing
  // `[n]` citation) so they are emitted verbatim without rewriting.
  static final RegExp _protectedSpanRegex = RegExp(
    r'(`+[^`]*`+|\[[^\]]*\]\([^)]*\)|https?://[^\s\)\]>]+|\[(\d+)\])',
  );

  // Matches external-AI floor citation patterns in unprotected prose:
  // 1. `[#14]` or `[#14楼]` or `[第14楼]` or `[14楼]`
  // 2. `#14` or `#14楼` (not preceded by word/hex-ish char or `/`, not followed by digit)
  // 3. `第14楼` or `14楼` (not preceded by digit)
  static final RegExp _citationPattern = RegExp(
    r'\[\s*(?:#|第)?(\d+)\s*楼?\s*\]'
    r'|(?<![A-Za-z0-9_/#])#(\d+)(?:\s*楼)?(?!\d)'
    r'|(?<![0-9A-Za-z_])第\s*(\d+)\s*楼'
    r'|(?<![0-9A-Za-z_])(\d+)\s*楼',
  );

  static ({String line, int matched}) _normalizeLine(
    String line,
    Set<int> validSequences,
  ) {
    final buffer = StringBuffer();
    var cursor = 0;
    var matched = 0;

    for (final span in _protectedSpanRegex.allMatches(line)) {
      if (span.start > cursor) {
        final prose = line.substring(cursor, span.start);
        final res = _normalizeProse(prose, validSequences);
        buffer.write(res.text);
        matched += res.matched;
      }
      final existingNumStr = span.group(2);
      if (existingNumStr != null) {
        final n = int.tryParse(existingNumStr);
        if (n != null && validSequences.contains(n)) {
          matched++;
        }
      }
      buffer.write(span.group(0));
      cursor = span.end;
    }

    if (cursor < line.length) {
      final prose = line.substring(cursor);
      final res = _normalizeProse(prose, validSequences);
      buffer.write(res.text);
      matched += res.matched;
    }

    return (line: buffer.toString(), matched: matched);
  }

  static ({String text, int matched}) _normalizeProse(
    String prose,
    Set<int> validSequences,
  ) {
    var matched = 0;
    final replaced = prose.replaceAllMapped(_citationPattern, (m) {
      final numStr = m.group(1) ?? m.group(2) ?? m.group(3) ?? m.group(4);
      if (numStr == null) return m.group(0)!;
      final n = int.tryParse(numStr);
      if (n == null || !validSequences.contains(n)) {
        return m.group(0)!;
      }
      matched++;
      return '[$n]';
    });
    return (text: replaced, matched: matched);
  }
}

final String _lf = String.fromCharCode(10);
final String _crlf = '${String.fromCharCode(13)}$_lf';

String _normalizeLineEndings(String text) => text.replaceAll(_crlf, _lf);
String _joinLines(Iterable<String> lines) => lines.join(_lf);
String _joinDoubleNewline(Iterable<String> parts) => parts.join('$_lf$_lf');

extension on StringBuffer {
  void ifNonEmptyLine(String prefix, String value) {
    final trimmed = value.trim();
    if (trimmed.isNotEmpty) {
      writeln('$prefix$trimmed');
    }
  }
}
