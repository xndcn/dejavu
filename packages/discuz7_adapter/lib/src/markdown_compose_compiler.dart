import 'package:forum_core/forum_core.dart';
import 'package:markdown/markdown.dart' as md;

import 'smilies.dart';
import 'video_link_recognizer.dart';

/// Output of compiling Markdown to Canonical [Content] IR for previewing.
final class CompiledPreviewContent {
  const CompiledPreviewContent({
    required this.content,
    required this.referencedAttachmentIds,
  });

  final Content content;
  final Set<String> referencedAttachmentIds;
}

/// Output of compiling Markdown to Discuz! 7.2 BBCode (`wysiwyg=0`).
final class CompiledBbcode {
  const CompiledBbcode({
    required this.bbcode,
    required this.referencedAttachmentIds,
    required this.unresolvedAttachmentIds,
  });

  final String bbcode;
  final Set<String> referencedAttachmentIds;
  final Set<String> unresolvedAttachmentIds;
}

/// Single-source-of-truth compiler from Markdown (CommonMark + GFM) to both:
/// 1. Dejavu Canonical [Content] IR (for 1:1 preview via `ContentView`), and
/// 2. Discuz! 7.2 BBCode (`wysiwyg=0`) for forum submission.
abstract final class MarkdownComposeCompiler {
  static const String attachSchemePrefix = 'attach:';

  static final RegExp _bareUrlPattern = RegExp(
    r'https?://[^\s<>\[\]()]+',
    caseSensitive: false,
  );

  static md.Document _createDocument() => md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  );

  /// Extracts all `attach:<localId>` identifiers referenced inside [markdown].
  static Set<String> extractReferencedAttachmentIds(String markdown) {
    final ids = <String>{};
    final doc = _createDocument();
    final nodes = doc.parseLines(markdown.replaceAll('\r\n', '\n').split('\n'));
    void visit(md.Node node) {
      if (node is md.Element) {
        if (node.tag == 'img') {
          final src = (node.attributes['src'] ?? '').trim();
          if (src.startsWith(attachSchemePrefix)) {
            final id = src.substring(attachSchemePrefix.length).trim();
            if (id.isNotEmpty) ids.add(id);
          }
        }
        final children = node.children;
        if (children != null) {
          for (final child in children) {
            visit(child);
          }
        }
      }
    }

    for (final n in nodes) {
      visit(n);
    }
    return ids;
  }

  /// Compiles [markdown] into canonical [Content] IR that passes [Content.validate]
  /// and renders identically to parsed Discuz! posts in `ContentView`.
  static CompiledPreviewContent compileToContent(
    String markdown, {
    ComposeTarget? target,
    ReplyTargetMode mode = ReplyTargetMode.reply,
    List<ComposeAttachment> attachments = const <ComposeAttachment>[],
    String? threadId,
    bool smilies = true,
  }) {
    final blocks = <Block>[];
    final referencedIds = <String>{};
    final attachmentById = <String, ComposeAttachment>{
      for (final att in attachments) att.localId: att,
    };

    final contentVisitor = _ContentIrBuilder(
      attachmentById: attachmentById,
      referencedIds: referencedIds,
      smilies: smilies,
    );

    // 1. Prepend structured reply ribbon or quote block when targeting a post.
    if (target != null) {
      if (mode == ReplyTargetMode.reply) {
        final label = target.floor != null ? '${target.floor}#' : '#';
        blocks.add(
          TextBlock(<Inline>[
            PostRefInline(
              postId: target.postId,
              label: label,
              authorName: target.authorName,
              threadId: threadId,
            ),
          ]),
        );
      } else {
        final excerpt = target.excerpt.trim();
        final quoteBlocks = <Block>[
          if (excerpt.isNotEmpty)
            ...excerpt
                .split('\n')
                .map((line) => line.trim())
                .where((line) => line.isNotEmpty)
                .map(
                  (line) => TextBlock(
                    contentVisitor._finishInlines(<Inline>[TextRun(line)]),
                  ),
                ),
          if (excerpt.isEmpty) TextBlock(const <Inline>[TextRun('…')]),
        ];
        blocks.add(
          QuoteBlock(
            quoteBlocks,
            authorName: target.authorName,
            postId: target.postId,
            postedAt: target.postedAt,
            threadId: threadId,
          ),
        );
      }
    }

    // 2. Parse Markdown AST once.
    final normalized = markdown.replaceAll('\r\n', '\n');
    final doc = _createDocument();
    final ast = doc.parseLines(normalized.split('\n'));

    blocks.addAll(contentVisitor.buildBlocks(ast));

    // 3. Append any unreferenced staged attachments at the tail of the post
    //    (matching Discuz! 7.2 postattachlist layout, which ContentView groups
    //    automatically into A+B contact-sheet grids when >= 2 images).
    for (final att in attachments) {
      if (referencedIds.contains(att.localId)) continue;
      final previewUrl = _previewImageUrl(att);
      if (previewUrl.isNotEmpty) {
        blocks.add(
          ImageBlock(
            url: previewUrl,
            attachmentId: att.remoteAid ?? att.localId,
            width: att.width,
            height: att.height,
          ),
        );
      }
    }

    return CompiledPreviewContent(
      content: Content(blocks),
      referencedAttachmentIds: Set<String>.unmodifiable(referencedIds),
    );
  }

  /// Compiles [markdown] into Discuz! 7.2 BBCode suitable for `wysiwyg=0`.
  ///
  /// Inline code `` `code` `` is preserved verbatim (without BBCode wrapping)
  /// per the Dejavu E1+ specification.
  static CompiledBbcode compileToBbcode(
    String markdown, {
    Map<String, String> localIdToAid = const <String, String>{},
  }) {
    final normalized = markdown.replaceAll('\r\n', '\n');
    final doc = _createDocument();
    final ast = doc.parseLines(normalized.split('\n'));

    final referencedIds = <String>{};
    final unresolvedIds = <String>{};
    final builder = _BbcodeBuilder(
      localIdToAid: localIdToAid,
      referencedIds: referencedIds,
      unresolvedIds: unresolvedIds,
    );
    final raw = builder.buildDocument(ast).trim();
    return CompiledBbcode(
      bbcode: raw,
      referencedAttachmentIds: Set<String>.unmodifiable(referencedIds),
      unresolvedAttachmentIds: Set<String>.unmodifiable(unresolvedIds),
    );
  }

  /// Safely replaces the quoted excerpt body inside a Discuz! `noticetrimstr`
  /// (`[quote]...[/quote]`) while preserving the author/timestamp metadata and
  /// `redirect.php` + `back.gif` footer verbatim.
  static String buildNoticePrefix({
    required ReplyTargetMode mode,
    String? serverNoticeTrimStr,
    ComposeTarget? target,
    String? threadId,
    Uri? baseUri,
  }) {
    final resolvedBase = baseUri ?? Uri.parse('https://www.4d4y.com/forum/');
    final trimStr = serverNoticeTrimStr?.trimRight() ?? '';

    if (mode == ReplyTargetMode.reply) {
      if (trimStr.isNotEmpty) {
        return '${trimStr.trim()}\n\n';
      }
      if (target != null) {
        final floorLabel = target.floor != null ? '${target.floor}#' : '#';
        final url = resolvedBase
            .resolve(
              'redirect.php?goto=findpost&pid=${target.postId}'
              '${threadId != null && threadId.isNotEmpty ? '&ptid=$threadId' : ''}',
            )
            .toString();
        return '[b]回复 [url=$url]$floorLabel[/url] [i]${target.authorName}[/i] [/b]\n\n';
      }
      return '';
    }

    // Quote mode.
    final customExcerpt = target?.excerpt.trim();
    if (trimStr.isNotEmpty) {
      if (customExcerpt != null && customExcerpt.isNotEmpty) {
        final replaced = replaceQuoteExcerpt(trimStr, customExcerpt);
        return '${replaced.trim()}\n\n';
      }
      return '${trimStr.trim()}\n\n';
    }
    if (target != null) {
      final excerpt = (customExcerpt != null && customExcerpt.isNotEmpty)
          ? customExcerpt
          : '…';
      final url = resolvedBase
          .resolve(
            'redirect.php?goto=findpost&pid=${target.postId}'
            '${threadId != null && threadId.isNotEmpty ? '&ptid=$threadId' : ''}',
          )
          .toString();
      final backGif = resolvedBase.resolve('images/common/back.gif').toString();
      final timePart = (target.timeText != null && target.timeText!.isNotEmpty)
          ? ' 发表于 ${target.timeText}'
          : '';
      return '[quote]$excerpt\n'
          '[size=2][color=#999999]${target.authorName}$timePart[/color] '
          '[url=$url][img]$backGif[/img][/url][/size][/quote]\n\n';
    }
    return '';
  }

  /// Replaces only the excerpt body inside Discuz!'s `[quote]...[/quote]`
  /// while keeping `[size=2][color=#999999]...[/size][/quote]` intact.
  static String replaceQuoteExcerpt(String noticeTrimStr, String newExcerpt) {
    final cleaned = newExcerpt.trim();
    if (cleaned.isEmpty) return noticeTrimStr;
    final quoteMatch = RegExp(
      r'\[quote\]([\s\S]*?)(\[size=2\][\s\S]*?\[/size\]\[/quote\])',
      caseSensitive: false,
    ).firstMatch(noticeTrimStr);
    if (quoteMatch != null) {
      final footer = quoteMatch.group(2)!;
      final before = noticeTrimStr.substring(0, quoteMatch.start);
      final after = noticeTrimStr.substring(quoteMatch.end);
      return '$before[quote]$cleaned\n$footer$after';
    }
    return noticeTrimStr;
  }

  static String _previewImageUrl(ComposeAttachment att) {
    final path = att.filePath.trim();
    if (path.isEmpty) return '';
    if (path.startsWith('http://') ||
        path.startsWith('https://') ||
        path.startsWith('file://')) {
      return path;
    }
    return Uri.file(path).toString();
  }
}

class _ContentIrBuilder {
  _ContentIrBuilder({
    required this.attachmentById,
    required this.referencedIds,
    required this.smilies,
  });

  final Map<String, ComposeAttachment> attachmentById;
  final Set<String> referencedIds;
  final bool smilies;
  final _smileyCounts = <String, int>{};

  List<Block> buildBlocks(
    List<md.Node> nodes, {
    int listLevel = 0,
    int quoteDepth = 0,
  }) {
    final out = <Block>[];
    for (final node in nodes) {
      if (node is md.Text) {
        final text = _normalizeInlineText(node.text).trim();
        if (text.isNotEmpty) {
          out.add(
            TextBlock(
              _finishInlines(_parsePlainTextWithUrls(text, Marks.none)),
            ),
          );
        }
        continue;
      }
      if (node is! md.Element) continue;
      switch (node.tag) {
        case 'h1':
        case 'h2':
        case 'h3':
        case 'h4':
        case 'h5':
        case 'h6':
          final level = (int.tryParse(node.tag.substring(1)) ?? 1).clamp(1, 3);
          final inlines = _finishInlines(
            _collectInlines(node.children ?? const <md.Node>[]),
          );
          if (inlines.isNotEmpty) {
            out.add(TextBlock(inlines, heading: level));
          }
        case 'p':
          out.addAll(_buildParagraph(node));
        case 'blockquote':
          final children = buildBlocks(
            node.children ?? const <md.Node>[],
            listLevel: listLevel,
            quoteDepth: quoteDepth + 1,
          );
          if (children.isNotEmpty) {
            if (quoteDepth < 2) {
              out.add(QuoteBlock(children));
            } else {
              out.addAll(children);
            }
          }
        case 'pre':
          final codeInfo = _extractPreCode(node);
          out.add(CodeBlock(code: codeInfo.code, language: codeInfo.language));
        case 'ul':
        case 'ol':
          final ordered = node.tag == 'ol';
          out.addAll(
            _buildList(
              node.children ?? const <md.Node>[],
              ordered: ordered,
              level: listLevel,
              quoteDepth: quoteDepth,
            ),
          );
        case 'hr':
          out.add(TextBlock(const <Inline>[TextRun('────────')]));
        case 'table':
          out.addAll(_buildTableAsTextBlocks(node));
        default:
          final children = node.children;
          if (children != null && children.isNotEmpty) {
            out.addAll(
              buildBlocks(
                children,
                listLevel: listLevel,
                quoteDepth: quoteDepth,
              ),
            );
          }
      }
    }
    return out;
  }

  List<Block> _buildParagraph(md.Element p) {
    final children = p.children ?? const <md.Node>[];
    final blocks = <Block>[];
    var pendingInlines = <Inline>[];

    void flushText() {
      final merged = _finishInlines(pendingInlines);
      if (merged.isEmpty) {
        pendingInlines = <Inline>[];
        return;
      }
      // If paragraph contains a single video link, elevate to EmbedBlock.
      final soleEmbed = _trySoleVideoEmbed(merged);
      if (soleEmbed != null) {
        blocks.add(soleEmbed);
      } else {
        blocks.add(TextBlock(merged));
      }
      pendingInlines = <Inline>[];
    }

    for (final child in children) {
      if (child is md.Element && child.tag == 'img') {
        flushText();
        final img = _buildImageBlock(child);
        if (img != null) blocks.add(img);
        continue;
      }
      if (child is md.Element &&
          child.tag == 'a' &&
          child.children != null &&
          child.children!.length == 1 &&
          child.children!.first is md.Element &&
          (child.children!.first as md.Element).tag == 'img') {
        flushText();
        final img = _buildImageBlock(child.children!.first as md.Element);
        if (img != null) blocks.add(img);
        continue;
      }
      pendingInlines.addAll(_collectInlines(<md.Node>[child]));
    }
    flushText();
    return blocks;
  }

  EmbedBlock? _trySoleVideoEmbed(List<Inline> inlines) {
    final nonBlank = inlines
        .where((i) => i is! TextRun || i.text.trim().isNotEmpty)
        .toList();
    if (nonBlank.length != 1) return null;
    final only = nonBlank.first;
    if (only is TextRun) {
      final candidateUrl = (only.href ?? only.text).trim();
      final title = only.href != null && only.text.trim() != only.href
          ? only.text.trim()
          : null;
      return VideoLinkRecognizer.recognize(candidateUrl, title: title);
    }
    return null;
  }

  ImageBlock? _buildImageBlock(md.Element img) {
    final src = (img.attributes['src'] ?? '').trim();
    if (src.isEmpty) return null;
    if (src.startsWith(MarkdownComposeCompiler.attachSchemePrefix)) {
      final localId = src
          .substring(MarkdownComposeCompiler.attachSchemePrefix.length)
          .trim();
      if (localId.isEmpty) return null;
      referencedIds.add(localId);
      final att = attachmentById[localId];
      if (att == null) {
        return null;
      }
      final url = MarkdownComposeCompiler._previewImageUrl(att);
      if (url.isEmpty) return null;
      return ImageBlock(
        url: url,
        attachmentId: att.remoteAid ?? att.localId,
        width: att.width,
        height: att.height,
      );
    }
    final uri = Uri.tryParse(src);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }
    return ImageBlock(url: src);
  }

  List<Block> _buildList(
    List<md.Node> items, {
    required bool ordered,
    required int level,
    required int quoteDepth,
  }) {
    final blocks = <Block>[];
    final clampedLevel = level.clamp(0, 3);
    for (final item in items) {
      if (item is! md.Element || item.tag != 'li') continue;
      final children = item.children ?? const <md.Node>[];
      final inlineNodes = <md.Node>[];
      final nestedBlockNodes = <md.Node>[];
      for (final child in children) {
        if (child is md.Element &&
            (child.tag == 'ul' ||
                child.tag == 'ol' ||
                child.tag == 'blockquote' ||
                child.tag == 'pre')) {
          nestedBlockNodes.add(child);
        } else if (child is md.Element && child.tag == 'p') {
          inlineNodes.addAll(child.children ?? const <md.Node>[]);
        } else {
          inlineNodes.add(child);
        }
      }
      final inlines = _finishInlines(_collectInlines(inlineNodes));
      if (inlines.isNotEmpty) {
        blocks.add(
          TextBlock(
            inlines,
            list: ListMark(ordered: ordered, level: clampedLevel),
          ),
        );
      }
      if (nestedBlockNodes.isNotEmpty) {
        blocks.addAll(
          buildBlocks(
            nestedBlockNodes,
            listLevel: level + 1,
            quoteDepth: quoteDepth,
          ),
        );
      }
    }
    return blocks;
  }

  List<Block> _buildTableAsTextBlocks(md.Element table) {
    final blocks = <Block>[];
    void visitRows(md.Element parent) {
      for (final child in parent.children ?? const <md.Node>[]) {
        if (child is! md.Element) continue;
        if (child.tag == 'thead' || child.tag == 'tbody') {
          visitRows(child);
          continue;
        }
        if (child.tag == 'tr') {
          final isHeader = (child.children ?? const <md.Node>[]).any(
            (c) => c is md.Element && c.tag == 'th',
          );
          final cells = <String>[];
          for (final cell in child.children ?? const <md.Node>[]) {
            if (cell is md.Element && (cell.tag == 'th' || cell.tag == 'td')) {
              final cleaned = _normalizeInlineText(cell.textContent).trim();
              if (cleaned.isNotEmpty) cells.add(cleaned);
            }
          }
          if (cells.isNotEmpty) {
            blocks.add(
              TextBlock(
                _finishInlines(<Inline>[
                  TextRun(
                    cells.join(' | '),
                    marks: isHeader ? Marks.bold : Marks.none,
                  ),
                ]),
              ),
            );
          }
        }
      }
    }

    visitRows(table);
    return blocks;
  }

  List<Inline> _collectInlines(
    List<md.Node> nodes, {
    int marks = Marks.none,
    String? href,
  }) {
    final out = <Inline>[];
    for (final node in nodes) {
      if (node is md.Text) {
        if (node.text.isEmpty) continue;
        if (href != null) {
          out.add(TextRun(node.text, marks: marks, href: href));
        } else if ((marks & Marks.code) != 0) {
          out.add(TextRun(node.text, marks: marks));
        } else {
          out.addAll(_parsePlainTextWithUrls(node.text, marks));
        }
        continue;
      }
      if (node is! md.Element) continue;
      switch (node.tag) {
        case 'strong':
        case 'b':
          out.addAll(
            _collectInlines(
              node.children ?? const <md.Node>[],
              marks: marks | Marks.bold,
              href: href,
            ),
          );
        case 'em':
        case 'i':
          out.addAll(
            _collectInlines(
              node.children ?? const <md.Node>[],
              marks: marks | Marks.italic,
              href: href,
            ),
          );
        case 'del':
        case 's':
          out.addAll(
            _collectInlines(
              node.children ?? const <md.Node>[],
              marks: marks | Marks.strike,
              href: href,
            ),
          );
        case 'code':
          final codeText = node.textContent;
          if (codeText.isNotEmpty) {
            out.add(TextRun(codeText, marks: marks | Marks.code, href: href));
          }
        case 'a':
          final linkHref = _sanitizeHref(node.attributes['href']);
          final children = node.children ?? const <md.Node>[];
          if (children.isEmpty && linkHref != null) {
            out.add(TextRun(linkHref, marks: marks, href: linkHref));
          } else {
            out.addAll(
              _collectInlines(children, marks: marks, href: linkHref ?? href),
            );
          }
        case 'br':
          out.add(const TextRun('\n'));
        case 'img':
          final alt = (node.attributes['alt'] ?? '').trim();
          final src = (node.attributes['src'] ?? '').trim();
          if (src.startsWith(MarkdownComposeCompiler.attachSchemePrefix)) {
            final id = src
                .substring(MarkdownComposeCompiler.attachSchemePrefix.length)
                .trim();
            if (id.isNotEmpty) referencedIds.add(id);
          }
          if (alt.isNotEmpty) {
            out.add(TextRun('[$alt]', marks: marks, href: href));
          }
        default:
          out.addAll(
            _collectInlines(
              node.children ?? const <md.Node>[],
              marks: marks,
              href: href,
            ),
          );
      }
    }
    return out;
  }

  List<Inline> _parsePlainTextWithUrls(String text, int marks) {
    final matches = MarkdownComposeCompiler._bareUrlPattern.allMatches(text);
    if (matches.isEmpty) {
      return <Inline>[TextRun(text, marks: marks)];
    }
    final out = <Inline>[];
    var cursor = 0;
    for (final m in matches) {
      if (m.start > cursor) {
        out.add(TextRun(text.substring(cursor, m.start), marks: marks));
      }
      final rawUrl = m.group(0)!;
      final trimmedUrl = _trimTrailingPunctuation(rawUrl);
      final suffix = rawUrl.substring(trimmedUrl.length);
      final safeHref = _sanitizeHref(trimmedUrl);
      if (safeHref != null) {
        out.add(TextRun(trimmedUrl, marks: marks, href: safeHref));
      } else {
        out.add(TextRun(trimmedUrl, marks: marks));
      }
      if (suffix.isNotEmpty) {
        out.add(TextRun(suffix, marks: marks));
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      out.add(TextRun(text.substring(cursor), marks: marks));
    }
    return out;
  }

  /// Merges first: Markdown splits `{:2_43:}` at the underscore. Copies beyond
  /// the forum's limit stay as codes, as they will in the post.
  List<Inline> _finishInlines(List<Inline> inlines) {
    final merged = _mergeRuns(inlines);
    if (!smilies) return merged;
    return [
      for (final inline in merged)
        if (inline is TextRun &&
            inline.href == null &&
            inline.marks & Marks.code == 0)
          ..._parseSmilies(inline)
        else
          inline,
    ];
  }

  Iterable<Inline> _parseSmilies(TextRun run) sync* {
    var cursor = 0;
    for (final match in DiscuzSmilies.pattern.allMatches(run.text)) {
      final smiley = DiscuzSmilies.byCode(match[0]!)!;
      final count = _smileyCounts.update(
        smiley.code,
        (n) => n + 1,
        ifAbsent: () => 1,
      );
      if (count > DiscuzSmilies.maxPerSmiley) continue;
      if (match.start > cursor) {
        yield TextRun(
          run.text.substring(cursor, match.start),
          marks: run.marks,
        );
      }
      yield EmojiInline(code: smiley.id, url: smiley.url);
      cursor = match.end;
    }
    if (cursor == 0) {
      yield run;
    } else if (cursor < run.text.length) {
      yield TextRun(run.text.substring(cursor), marks: run.marks);
    }
  }

  static String _trimTrailingPunctuation(String url) {
    var end = url.length;
    while (end > 0) {
      final ch = url[end - 1];
      if (ch == '.' ||
          ch == ',' ||
          ch == ';' ||
          ch == '!' ||
          ch == '?' ||
          ch == '。' ||
          ch == '，' ||
          ch == '）' ||
          ch == ')') {
        end--;
      } else {
        break;
      }
    }
    return url.substring(0, end);
  }

  static String? _sanitizeHref(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;
    if (uri.scheme == 'http' ||
        uri.scheme == 'https' ||
        uri.scheme == 'mailto') {
      return trimmed;
    }
    return null;
  }

  static String _normalizeInlineText(String raw) {
    return raw
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\u00A0', ' ')
        .replaceAll('\t', ' ')
        .replaceAll(RegExp(r' {2,}'), ' ')
        .replaceAll(RegExp(r'\n{2,}'), '\n');
  }

  static List<Inline> _mergeRuns(List<Inline> inlines) {
    final merged = <Inline>[];
    for (final inline in inlines) {
      if (inline is TextRun) {
        final normalized = _normalizeInlineText(inline.text);
        if (normalized.isEmpty) continue;
        final cleaned = TextRun(
          normalized,
          marks: inline.marks,
          size: inline.size,
          color: inline.color,
          href: inline.href,
        );
        if (merged.isNotEmpty &&
            merged.last is TextRun &&
            (merged.last as TextRun).hasSameStyleAs(cleaned)) {
          final prev = merged.removeLast() as TextRun;
          final combined = _normalizeInlineText('${prev.text}${cleaned.text}');
          if (combined.isNotEmpty) {
            merged.add(
              TextRun(
                combined,
                marks: prev.marks,
                size: prev.size,
                color: prev.color,
                href: prev.href,
              ),
            );
          }
        } else {
          merged.add(cleaned);
        }
      } else {
        merged.add(inline);
      }
    }
    // Trim leading/trailing whitespace on boundary TextRuns per Content IR invariants.
    while (merged.isNotEmpty && merged.first is TextRun) {
      final first = merged.first as TextRun;
      final trimmed = first.text.trimLeft();
      if (trimmed.isEmpty) {
        merged.removeAt(0);
      } else {
        merged[0] = TextRun(
          trimmed,
          marks: first.marks,
          size: first.size,
          color: first.color,
          href: first.href,
        );
        break;
      }
    }
    while (merged.isNotEmpty && merged.last is TextRun) {
      final last = merged.last as TextRun;
      final trimmed = last.text.trimRight();
      if (trimmed.isEmpty) {
        merged.removeLast();
      } else {
        merged[merged.length - 1] = TextRun(
          trimmed,
          marks: last.marks,
          size: last.size,
          color: last.color,
          href: last.href,
        );
        break;
      }
    }
    return merged;
  }

  static ({String code, String? language}) _extractPreCode(md.Element pre) {
    final children = pre.children ?? const <md.Node>[];
    if (children.length == 1 &&
        children.first is md.Element &&
        (children.first as md.Element).tag == 'code') {
      final codeEl = children.first as md.Element;
      final cls = codeEl.attributes['class'] ?? '';
      String? lang;
      if (cls.startsWith('language-')) {
        lang = cls.substring('language-'.length).trim();
        if (lang.isEmpty) lang = null;
      }
      var text = codeEl.textContent;
      if (text.endsWith('\n')) {
        text = text.substring(0, text.length - 1);
      }
      return (code: text, language: lang);
    }
    var text = pre.textContent;
    if (text.endsWith('\n')) {
      text = text.substring(0, text.length - 1);
    }
    return (code: text, language: null);
  }
}

class _BbcodeBuilder {
  _BbcodeBuilder({
    required this.localIdToAid,
    required this.referencedIds,
    required this.unresolvedIds,
  });

  final Map<String, String> localIdToAid;
  final Set<String> referencedIds;
  final Set<String> unresolvedIds;

  String buildDocument(List<md.Node> nodes) {
    final parts = <String>[];
    for (final node in nodes) {
      final rendered = _renderBlock(node);
      if (rendered.isNotEmpty) {
        parts.add(rendered);
      }
    }
    return parts.join('\n\n');
  }

  String _renderBlock(md.Node node) {
    if (node is md.Text) {
      return node.text;
    }
    if (node is! md.Element) return '';
    switch (node.tag) {
      case 'h1':
        return '[size=5][b]${_renderInlines(node.children)}[/b][/size]';
      case 'h2':
        return '[size=4][b]${_renderInlines(node.children)}[/b][/size]';
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        return '[size=3][b]${_renderInlines(node.children)}[/b][/size]';
      case 'p':
        return _renderInlines(node.children);
      case 'blockquote':
        final inner = buildDocument(node.children ?? const <md.Node>[]).trim();
        return inner.isEmpty ? '' : '[quote]$inner[/quote]';
      case 'pre':
        final code = _ContentIrBuilder._extractPreCode(node).code;
        return '[code]\n$code\n[/code]';
      case 'ul':
        return _renderList(node.children ?? const <md.Node>[], ordered: false);
      case 'ol':
        return _renderList(node.children ?? const <md.Node>[], ordered: true);
      case 'hr':
        return '[hr]';
      case 'table':
        return _renderTable(node);
      default:
        return _renderInlines(node.children);
    }
  }

  String _renderList(List<md.Node> items, {required bool ordered}) {
    final buffer = StringBuffer()..writeln(ordered ? '[list=1]' : '[list]');
    for (final item in items) {
      if (item is! md.Element || item.tag != 'li') continue;
      final children = item.children ?? const <md.Node>[];
      final itemParts = <String>[];
      for (final child in children) {
        if (child is md.Element &&
            (child.tag == 'ul' ||
                child.tag == 'ol' ||
                child.tag == 'blockquote' ||
                child.tag == 'pre')) {
          final nested = _renderBlock(child);
          if (nested.isNotEmpty) itemParts.add('\n$nested');
        } else if (child is md.Element && child.tag == 'p') {
          itemParts.add(_renderInlines(child.children));
        } else {
          itemParts.add(_renderInline(child));
        }
      }
      buffer.writeln('[*]${itemParts.join('')}');
    }
    buffer.write('[/list]');
    return buffer.toString();
  }

  String _renderTable(md.Element table) {
    final buffer = StringBuffer()..write('[table]');
    void visitRows(md.Element parent) {
      for (final child in parent.children ?? const <md.Node>[]) {
        if (child is! md.Element) continue;
        if (child.tag == 'thead' || child.tag == 'tbody') {
          visitRows(child);
          continue;
        }
        if (child.tag == 'tr') {
          buffer.write('[tr]');
          for (final cell in child.children ?? const <md.Node>[]) {
            if (cell is md.Element && (cell.tag == 'th' || cell.tag == 'td')) {
              final inner = _renderInlines(cell.children);
              if (cell.tag == 'th') {
                buffer.write('[td][b]$inner[/b][/td]');
              } else {
                buffer.write('[td]$inner[/td]');
              }
            }
          }
          buffer.write('[/tr]');
        }
      }
    }

    visitRows(table);
    buffer.write('[/table]');
    return buffer.toString();
  }

  String _renderInlines(List<md.Node>? nodes) {
    if (nodes == null || nodes.isEmpty) return '';
    final buffer = StringBuffer();
    for (final node in nodes) {
      buffer.write(_renderInline(node));
    }
    return buffer.toString();
  }

  String _renderInline(md.Node node) {
    if (node is md.Text) {
      return node.text;
    }
    if (node is! md.Element) return '';
    switch (node.tag) {
      case 'strong':
      case 'b':
        return '[b]${_renderInlines(node.children)}[/b]';
      case 'em':
      case 'i':
        return '[i]${_renderInlines(node.children)}[/i]';
      case 'del':
      case 's':
        return '[s]${_renderInlines(node.children)}[/s]';
      case 'code':
        // E1+ contract: preserve inline code verbatim with backticks,
        // without wrapping in crude BBCode `[font=monospace]`.
        return '`${node.textContent}`';
      case 'a':
        final href = (node.attributes['href'] ?? '').trim();
        final label = _renderInlines(node.children);
        if (href.isEmpty) return label;
        if (label.isEmpty || label == href) {
          return '[url=$href]$href[/url]';
        }
        return '[url=$href]$label[/url]';
      case 'img':
        final src = (node.attributes['src'] ?? '').trim();
        if (src.isEmpty) return '';
        if (src.startsWith(MarkdownComposeCompiler.attachSchemePrefix)) {
          final localId = src
              .substring(MarkdownComposeCompiler.attachSchemePrefix.length)
              .trim();
          if (localId.isEmpty) return '';
          referencedIds.add(localId);
          final aid = localIdToAid[localId];
          if (aid == null || aid.isEmpty) {
            unresolvedIds.add(localId);
            return '';
          }
          return '[attachimg]$aid[/attachimg]';
        }
        return '[img]$src[/img]';
      case 'br':
        return '\n';
      default:
        return _renderInlines(node.children);
    }
  }
}
