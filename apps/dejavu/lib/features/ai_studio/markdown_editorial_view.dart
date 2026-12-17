import 'dart:async';
import 'dart:math' as math;

import 'package:ai_core/ai_core.dart' show extractWebDomain;
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';
import '../../core/forum_link_router.dart';
import '../../core/providers.dart';
import 'ai_studio_ui_bridge.dart';

/// Renders structured AI Markdown using Dart's official CommonMark + GitHub
/// Flavored Markdown AST parser (`package:markdown`), styled in Dejavu's
/// Digital Broadsheet editorial typography and 15-token traditional color themes:
///
/// - Full GFM blocks: headings (`h1`–`h6`), tables (with alignment, alternating
///   paper rules, responsive horizontal scroll, and inline citation chips inside
///   cells), fenced/indented code blocks, nested ordered/unordered/task lists,
///   multi-line blockquotes, and horizontal rules.
/// - Rich inlines: bold, italic, strikethrough, inline code, links (with 4D4Y
///   in-app peek routing), `<br>` line breaks, and clickable semantic `[n]`,
///   `[T#]`, `[T1#4]`, `[P#]`, `[W#]`, `[I#]` citation chips.
/// - Incremental streaming block reuse when [isStreaming] is true.
class AiEditorialMarkdownView extends StatefulWidget {
  const AiEditorialMarkdownView({
    required this.markdown,
    super.key,
    this.onTapFloorCitation,
    this.citationPreviewBuilder,
    this.onTapThreadTag,
    this.onTapThreadFloorTag,
    this.onTapMemberPostTag,
    this.onTapWebCitation,
    this.citationsByKey = const <String, EditorialCitationData>{},
    this.isStreaming = false,
    this.enableHoverPopover = true,
    this.compactFloorCitations = false,
    this.onSelectCitation,
  });

  final String markdown;
  final void Function(int sequenceNumber)? onTapFloorCitation;
  final String? Function(int sequenceNumber)? citationPreviewBuilder;
  final void Function(String tag)? onTapThreadTag;
  final void Function(String tag, int floor)? onTapThreadFloorTag;
  final void Function(String tag)? onTapMemberPostTag;
  final void Function(String key, EditorialCitationData? citation)?
  onTapWebCitation;

  /// Optional structured citation map keyed by `'14'`, `'T3'`, `'T3#4'`, `'P2'`, `'W1'`.
  /// When present, renders semantic inline context pills with desktop rich
  /// hover popovers (when [enableHoverPopover] is true) and mobile bottom-sheet
  /// evidence pager (`‹ 1 / N ›`), or invokes [onSelectCitation] when provided
  /// (e.g., for docked click-to-lock evidence bars inside narrow sidebars).
  final Map<String, EditorialCitationData> citationsByKey;
  final bool isStreaming;
  final bool enableHoverPopover;

  /// When true, renders in-thread floor citations (`[n]`) as compact `#n`
  /// chips without inline author suffixes so narrow mobile/sidebar prose
  /// stays readable; full author & excerpt remain available on tap.
  final bool compactFloorCitations;
  final ValueChanged<EditorialCitationData>? onSelectCitation;

  @override
  State<AiEditorialMarkdownView> createState() =>
      _AiEditorialMarkdownViewState();
}

class _AiEditorialMarkdownViewState extends State<AiEditorialMarkdownView> {
  final _completedBlocks = <Widget>[];
  int _tailStart = 0;

  bool get _canReuseBlocks =>
      widget.isStreaming &&
      widget.onTapFloorCitation == null &&
      widget.onTapThreadTag == null &&
      widget.onTapThreadFloorTag == null &&
      widget.onTapMemberPostTag == null &&
      widget.onTapWebCitation == null &&
      widget.citationPreviewBuilder == null &&
      widget.onSelectCitation == null &&
      widget.citationsByKey.isEmpty;

  void _clearBlocks() {
    _completedBlocks.clear();
    _tailStart = 0;
  }

  @override
  void didUpdateWidget(AiEditorialMarkdownView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_canReuseBlocks || !widget.markdown.startsWith(oldWidget.markdown)) {
      _clearBlocks();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _clearBlocks();
  }

  // Keep the pager scan and inline rendering on the same token grammar.
  static const _citationPattern =
      r'\[(?:(?<thread>T\d+)(?:#(?<threadFloor>\d+)楼?)?|'
      r'(?<other>(?<floor>\d+)|(?<web>W\d+)|(?<member>P\d+)|(?<image>I\d+|图\d+·#\d+)))\]';
  static final RegExp _citationScanRegex = RegExp(
    r'\[[^\]]+\]\((?<url>https?://[^\s)]+)\)|' + _citationPattern,
  );
  static final RegExp _inlineCitationRegex = RegExp(_citationPattern);

  static final RegExp _brTagRegex = RegExp(r'<br\s*/?>', caseSensitive: false);

  static final RegExp _orderedListLineRegex = RegExp(r'^\d+[.)]\s');

  /// Preprocessing fix for CommonMark §6.2's well-known CJK flanking edge case:
  /// When `**` is adjacent to CJK punctuation (`：`, `）`, `”`, `》`, `】`, `？`,
  /// `！`, etc.) and immediately followed/preceded by a non-whitespace CJK word
  /// character (e.g. `**怎么选：**折叠屏`, `看**“有2只梨”**不错`), strict
  /// CommonMark refuses to treat `**` as right/left-flanking.
  /// We also keep a `md.Text`-level fallback in [_parseTextWithCjkEmphasisFallback]
  /// for any remaining literal `**...**` spans.
  static final RegExp _cjkBoldFallbackRegex = RegExp(r'\*\*([^*\n]+?)\*\*');

  /// Matches CJK / full-width punctuation immediately inside `**...**` that
  /// breaks CommonMark right-flanking when followed by non-whitespace/non-punct.
  static final RegExp _cjkPunctBeforeCloseBold = RegExp(
    r'([：；，。！？、）］】》」』”’…—~～])\*\*(?=[^\s\p{P}])',
    unicode: true,
  );

  /// Matches CJK / full-width opening punctuation right after opening `**`
  /// when preceded by a non-whitespace/non-punctuation character.
  static final RegExp _cjkPunctAfterOpenBold = RegExp(
    r'(?<=[^\s\p{P}])\*\*(?=[（［【《「『“‘])',
    unicode: true,
  );

  /// Zero-width space injected strictly outside code blocks/inline code so
  /// CommonMark treats CJK-punctuation-bounded `**` as valid flanking runs,
  /// then stripped from rendered text nodes.
  static const String _cjkFlankSentinel = '\u200B';

  static String _normalizeCjkEmphasisForCommonMark(String raw) {
    if (!raw.contains('**')) return raw;
    final lines = raw.split('\n');
    var inFence = false;
    var fenceMarker = '';
    final out = StringBuffer();
    for (var i = 0; i < lines.length; i++) {
      if (i > 0) out.write('\n');
      final line = lines[i];
      final trimmed = line.trimLeft();
      if (trimmed.startsWith('```') || trimmed.startsWith('~~~')) {
        final marker = trimmed.substring(0, 3);
        if (!inFence) {
          inFence = true;
          fenceMarker = marker;
        } else if (marker == fenceMarker) {
          inFence = false;
          fenceMarker = '';
        }
        out.write(line);
        continue;
      }
      if (inFence || !line.contains('**')) {
        out.write(line);
        continue;
      }
      // Preserve inline code spans (`...`) verbatim.
      var cursor = 0;
      while (cursor < line.length) {
        final tick = line.indexOf('`', cursor);
        if (tick < 0) {
          out.write(_patchCjkFlankingSegment(line.substring(cursor)));
          break;
        }
        if (tick > cursor) {
          out.write(_patchCjkFlankingSegment(line.substring(cursor, tick)));
        }
        var ticksEnd = tick;
        while (ticksEnd < line.length && line.codeUnitAt(ticksEnd) == 0x60) {
          ticksEnd++;
        }
        final delim = line.substring(tick, ticksEnd);
        final closeTick = line.indexOf(delim, ticksEnd);
        if (closeTick < 0) {
          out.write(line.substring(tick));
          break;
        }
        out.write(line.substring(tick, closeTick + delim.length));
        cursor = closeTick + delim.length;
      }
    }
    return out.toString();
  }

  static String _patchCjkFlankingSegment(String segment) {
    if (!segment.contains('**')) return segment;
    return segment
        .replaceAllMapped(
          _cjkPunctBeforeCloseBold,
          (m) => '${m.group(1)}**$_cjkFlankSentinel',
        )
        .replaceAllMapped(
          _cjkPunctAfterOpenBold,
          (_) => '$_cjkFlankSentinel**',
        );
  }

  static md.Document _createDocument() => md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  );
  ProviderContainer? _maybeContainer() {
    try {
      return ProviderScope.containerOf(context, listen: false);
    } catch (_) {
      return null;
    }
  }

  ForumLinkTarget? _tryResolveForumLink(String rawUrl) {
    final container = _maybeContainer();
    if (container == null) return null;
    try {
      final adapter = container.read(forumAdapterProvider);
      if (adapter is ForumLinkResolver) {
        return (adapter as ForumLinkResolver).resolveForumLink(rawUrl);
      }
    } catch (_) {}
    return null;
  }

  void _openForumTarget(ForumLinkTarget target) {
    final container = _maybeContainer();
    if (container == null) return;
    final activeSelection = container.read(selectedThreadProvider);
    final isWide = DejavuLayoutProfile.of(context).usesMasterDetail;
    final pushOrigin = (isWide && activeSelection != null)
        ? ReaderHistoryEntry(
            selection: activeSelection,
            title:
                activeSelection.initialTitle ?? '#${activeSelection.threadId}',
          )
        : null;
    unawaited(
      openResolvedForumLinkWithContainer(
        context,
        container,
        target,
        mode: ForumLinkOpenMode.peek,
        currentThreadId: activeSelection?.threadId,
        pushOrigin: pushOrigin,
        sourceLabel: 'AI 引用链接',
      ),
    );
  }

  EditorialCitationData? _findCitationByUrl(String url) {
    final trimmed = url.trim();
    for (final data in widget.citationsByKey.values) {
      if (data.voice == EditorialCitationVoice.web &&
          data.meta.trim() == trimmed) {
        return data;
      }
    }
    return null;
  }

  static ({String tag, int? floor})? _threadReference(RegExpMatch match) {
    final tag = match.namedGroup('thread');
    if (tag == null) return null;
    final raw = match.namedGroup('threadFloor');
    if (raw == null) return (tag: tag, floor: null);
    final floor = int.tryParse(raw);
    if (floor == null || floor < 1) return null;
    return (tag: tag, floor: floor);
  }

  EditorialCitationData? _threadCitation(String tag, int? floor) {
    final base = widget.citationsByKey[tag];
    if (floor == null) return base;
    final key = '$tag#$floor';
    final exact = widget.citationsByKey[key];
    if (exact != null || base == null) return exact;

    final openFloor = widget.onTapThreadFloorTag;
    return EditorialCitationData(
      key: key,
      voice: base.voice,
      code: '¶ $key',
      title: base.title,
      contextLabel: base.contextLabel,
      excerpt: base.excerpt,
      meta: base.meta,
      primaryActionLabel: '前往 #$floor 楼 →',
      onPrimaryAction: openFloor == null
          ? base.onPrimaryAction
          : () => openFloor(tag, floor),
      secondaryActionLabel: base.secondaryActionLabel,
      onSecondaryAction: base.onSecondaryAction,
    );
  }

  List<EditorialCitationData> _collectOrderedCitations() {
    if (widget.citationsByKey.isEmpty) return const <EditorialCitationData>[];
    final ordered = <String, EditorialCitationData>{};
    final citedThreads = <String>{};
    for (final match in _citationScanRegex.allMatches(widget.markdown)) {
      final url = match.namedGroup('url');
      final EditorialCitationData? data;
      if (url != null) {
        data = _findCitationByUrl(url);
      } else if (_threadReference(match) case final thread?) {
        data = _threadCitation(thread.tag, thread.floor);
        citedThreads.add(thread.tag);
      } else {
        final key = match.namedGroup('other');
        if (key == null) continue;
        data = widget.citationsByKey[key];
      }
      if (data != null) ordered[data.key] = data;
    }
    // Don't append a second, thread-only page for a floor-only reference.
    for (final entry in widget.citationsByKey.entries) {
      if (!citedThreads.contains(entry.key)) {
        ordered.putIfAbsent(entry.value.key, () => entry.value);
      }
    }
    return ordered.values.toList();
  }

  /// Advances [_tailStart] over completed top-level Markdown blocks that will
  /// not change as more streaming tokens arrive, keeping multi-line constructs
  /// (tables, fenced code blocks, lists, blockquotes) intact in the active tail
  /// until safely terminated.
  void _flushCompletedStreamingBlocks(
    String markdown,
    DejavuThemeTokens tokens,
    DejavuTypography type,
    List<EditorialCitationData> orderedCitations,
    bool useDesktopPopover,
  ) {
    final normalized = markdown.replaceAll('\r\n', '\n');
    while (_tailStart < normalized.length) {
      final nl = normalized.indexOf('\n', _tailStart);
      if (nl < 0) break;
      final line = normalized.substring(_tailStart, nl);
      final trimmed = line.trim();

      // Skip leading blank lines between committed blocks.
      if (trimmed.isEmpty) {
        _tailStart = nl + 1;
        continue;
      }

      // Fenced code blocks (` ``` ` or `~~~`) must wait for their closing fence.
      if (trimmed.startsWith('```') || trimmed.startsWith('~~~')) {
        final fenceChar = trimmed.startsWith('```') ? '```' : '~~~';
        var search = nl + 1;
        var closeEnd = -1;
        while (search < normalized.length) {
          final nextNl = normalized.indexOf('\n', search);
          if (nextNl < 0) break;
          final cand = normalized.substring(search, nextNl).trim();
          if (cand.startsWith(fenceChar)) {
            closeEnd = nextNl + 1;
            break;
          }
          search = nextNl + 1;
        }
        if (closeEnd < 0) break;
        _appendParsedChunk(
          normalized.substring(_tailStart, closeEnd),
          _completedBlocks,
          tokens,
          type,
          orderedCitations,
          useDesktopPopover,
        );
        _tailStart = closeEnd;
        continue;
      }

      // Multi-line block constructs (tables, quotes, lists): flush once a
      // blank line terminates the block.
      final isMultiLineConstruct =
          trimmed.startsWith('|') ||
          trimmed.startsWith('>') ||
          trimmed.startsWith('- ') ||
          trimmed.startsWith('* ') ||
          trimmed.startsWith('+ ') ||
          _orderedListLineRegex.hasMatch(trimmed);
      if (isMultiLineConstruct) {
        final blankIdx = normalized.indexOf('\n\n', _tailStart);
        if (blankIdx < 0) break;
        final end = blankIdx + 2;
        _appendParsedChunk(
          normalized.substring(_tailStart, end),
          _completedBlocks,
          tokens,
          type,
          orderedCitations,
          useDesktopPopover,
        );
        _tailStart = end;
        continue;
      }

      // Standalone ATX headings (`# ...`) flush immediately.
      final isHeading =
          trimmed.startsWith('# ') ||
          trimmed.startsWith('## ') ||
          trimmed.startsWith('### ') ||
          trimmed.startsWith('#### ');
      if (isHeading) {
        _appendParsedChunk(
          normalized.substring(_tailStart, nl + 1),
          _completedBlocks,
          tokens,
          type,
          orderedCitations,
          useDesktopPopover,
        );
        _tailStart = nl + 1;
        continue;
      }

      // Plain prose line: wait until a non-empty following line arrives and
      // verify it is not a setext underline (`---`/`===`) or pipe table.
      final rest = normalized.substring(nl + 1);
      final nextTrimmed = rest.trimLeft();
      if (nextTrimmed.isEmpty ||
          nextTrimmed.startsWith('---') ||
          nextTrimmed.startsWith('===') ||
          nextTrimmed.startsWith('|')) {
        break;
      }
      _appendParsedChunk(
        normalized.substring(_tailStart, nl + 1),
        _completedBlocks,
        tokens,
        type,
        orderedCitations,
        useDesktopPopover,
      );
      _tailStart = nl + 1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final markdown = widget.markdown.replaceAll('\r\n', '\n');
    final orderedCitations = _collectOrderedCitations();
    final useDesktopPopover =
        widget.enableHoverPopover && shouldUseDesktopCitationPopover(context);
    final widgets = <Widget>[];

    if (_canReuseBlocks) {
      _flushCompletedStreamingBlocks(
        markdown,
        tokens,
        type,
        orderedCitations,
        useDesktopPopover,
      );
      widgets.addAll(_completedBlocks);
      if (_tailStart < markdown.length) {
        _appendParsedChunk(
          markdown.substring(_tailStart),
          widgets,
          tokens,
          type,
          orderedCitations,
          useDesktopPopover,
        );
      }
    } else {
      _appendParsedChunk(
        markdown,
        widgets,
        tokens,
        type,
        orderedCitations,
        useDesktopPopover,
      );
    }

    if (widget.isStreaming) {
      widgets.add(
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: EditorialStreamingCaret(),
          ),
        ),
      );
    }

    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: widgets,
      ),
    );
  }

  void _appendParsedChunk(
    String raw,
    List<Widget> out,
    DejavuThemeTokens tokens,
    DejavuTypography type,
    List<EditorialCitationData> orderedCitations,
    bool useDesktopPopover,
  ) {
    if (raw.trim().isEmpty) return;
    final doc = _createDocument();
    final preprocessed = _normalizeCjkEmphasisForCommonMark(raw);
    final nodes = doc.parseLines(preprocessed.split('\n'));
    for (final node in nodes) {
      final built = _buildBlockNode(
        node,
        tokens: tokens,
        type: type,
        orderedCitations: orderedCitations,
        useDesktopPopover: useDesktopPopover,
        isFirst: out.isEmpty,
      );
      if (built != null) out.add(built);
    }
  }

  TextStyle _bodyStyle(DejavuTypography type, DejavuThemeTokens tokens) =>
      type.readingBody.copyWith(
        fontSize: (type.bodyFontSize - 1.0).clamp(13.0, 17.0),
        height: 1.62,
        color: tokens.inkPrimary,
      );

  Widget? _buildBlockNode(
    md.Node node, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required List<EditorialCitationData> orderedCitations,
    required bool useDesktopPopover,
    required bool isFirst,
    int listDepth = 0,
  }) {
    if (node is md.Text) {
      final text = node.text.trim();
      if (text.isEmpty) return null;
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text.rich(
          TextSpan(
            style: _bodyStyle(type, tokens),
            children: _parseCitationTokens(
              text,
              tokens: tokens,
              type: type,
              orderedCitations: orderedCitations,
              useDesktopPopover: useDesktopPopover,
            ),
          ),
        ),
      );
    }
    if (node is! md.Element) return null;

    switch (node.tag) {
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        return _buildHeading(
          node,
          tokens: tokens,
          type: type,
          orderedCitations: orderedCitations,
          useDesktopPopover: useDesktopPopover,
          isFirst: isFirst,
        );
      case 'p':
        return _buildParagraph(
          node,
          tokens: tokens,
          type: type,
          orderedCitations: orderedCitations,
          useDesktopPopover: useDesktopPopover,
        );
      case 'ul':
      case 'ol':
        return _buildList(
          node,
          tokens: tokens,
          type: type,
          orderedCitations: orderedCitations,
          useDesktopPopover: useDesktopPopover,
          depth: listDepth,
        );
      case 'blockquote':
        return _buildBlockquote(
          node,
          tokens: tokens,
          type: type,
          orderedCitations: orderedCitations,
          useDesktopPopover: useDesktopPopover,
        );
      case 'pre':
        return _buildCodeBlock(node, tokens: tokens, type: type);
      case 'table':
        return _buildTable(
          node,
          tokens: tokens,
          type: type,
          orderedCitations: orderedCitations,
          useDesktopPopover: useDesktopPopover,
        );
      case 'hr':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
        );
      default:
        final children = node.children ?? const <md.Node>[];
        if (children.isEmpty) return null;
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text.rich(
            TextSpan(
              style: _bodyStyle(type, tokens),
              children: _buildInlineNodes(
                children,
                tokens: tokens,
                type: type,
                orderedCitations: orderedCitations,
                useDesktopPopover: useDesktopPopover,
              ),
            ),
          ),
        );
    }
  }

  Widget _buildHeading(
    md.Element element, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required List<EditorialCitationData> orderedCitations,
    required bool useDesktopPopover,
    required bool isFirst,
  }) {
    final children = element.children ?? const <md.Node>[];
    final isPlainText =
        children.length == 1 &&
        children.first is md.Text &&
        !_inlineCitationRegex.hasMatch((children.first as md.Text).text);

    TextStyle headingStyle;
    EdgeInsets padding;
    switch (element.tag) {
      case 'h1':
        headingStyle = type.sectionHeading.copyWith(fontSize: 16.5);
        padding = EdgeInsets.only(top: isFirst ? 0 : 14, bottom: 6);
      case 'h2':
        headingStyle = type.sectionHeading.copyWith(fontSize: 15);
        padding = EdgeInsets.only(top: isFirst ? 2 : 16, bottom: 6);
      case 'h3':
        headingStyle = type.uiLabel.copyWith(
          fontWeight: FontWeight.w700,
          color: tokens.inkPrimary,
        );
        padding = const EdgeInsets.only(top: 12, bottom: 4);
      default:
        headingStyle = type.uiLabel.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: tokens.inkSecondary,
        );
        padding = const EdgeInsets.only(top: 10, bottom: 4);
    }

    final Widget textWidget = isPlainText
        ? Text((children.first as md.Text).text.trim(), style: headingStyle)
        : Text.rich(
            TextSpan(
              style: headingStyle,
              children: _buildInlineNodes(
                children,
                tokens: tokens,
                type: type,
                orderedCitations: orderedCitations,
                useDesktopPopover: useDesktopPopover,
              ),
            ),
          );

    if (element.tag == 'h2') {
      return Padding(
        padding: padding,
        child: Row(
          children: <Widget>[
            Container(
              width: 3,
              height: 14,
              decoration: BoxDecoration(
                color: tokens.accentAi,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: textWidget),
          ],
        ),
      );
    }

    return Padding(padding: padding, child: textWidget);
  }

  Widget _buildParagraph(
    md.Element element, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required List<EditorialCitationData> orderedCitations,
    required bool useDesktopPopover,
  }) {
    final children = element.children ?? const <md.Node>[];
    final spans = _buildInlineNodes(
      children,
      tokens: tokens,
      type: type,
      orderedCitations: orderedCitations,
      useDesktopPopover: useDesktopPopover,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Text.rich(
        TextSpan(style: _bodyStyle(type, tokens), children: spans),
      ),
    );
  }

  Widget _buildList(
    md.Element listEl, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required List<EditorialCitationData> orderedCitations,
    required bool useDesktopPopover,
    required int depth,
  }) {
    final ordered = listEl.tag == 'ol';
    final start = int.tryParse(listEl.attributes['start'] ?? '') ?? 1;
    final items = (listEl.children ?? const <md.Node>[])
        .whereType<md.Element>()
        .where((e) => e.tag == 'li')
        .toList();

    return Padding(
      padding: EdgeInsets.only(
        left: depth == 0 ? 2 : 14,
        bottom: depth == 0 ? 4 : 0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < items.length; i++)
            _buildListItem(
              items[i],
              ordered: ordered,
              indexNumber: start + i,
              depth: depth,
              tokens: tokens,
              type: type,
              orderedCitations: orderedCitations,
              useDesktopPopover: useDesktopPopover,
            ),
        ],
      ),
    );
  }

  Widget _buildListItem(
    md.Element li, {
    required bool ordered,
    required int indexNumber,
    required int depth,
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required List<EditorialCitationData> orderedCitations,
    required bool useDesktopPopover,
  }) {
    final rawChildren = li.children ?? const <md.Node>[];
    bool? taskChecked;
    final contentNodes = <md.Node>[];
    for (final child in rawChildren) {
      if (child is md.Element &&
          child.tag == 'input' &&
          child.attributes['type'] == 'checkbox') {
        taskChecked = child.attributes.containsKey('checked');
        continue;
      }
      contentNodes.add(child);
    }

    // Separate inline content from nested block nodes (sublists, quotes, code, tables).
    final blockWidgets = <Widget>[];
    final pendingInlines = <md.Node>[];

    void flushInlines() {
      if (pendingInlines.isEmpty) return;
      final spans = _buildInlineNodes(
        pendingInlines,
        tokens: tokens,
        type: type,
        orderedCitations: orderedCitations,
        useDesktopPopover: useDesktopPopover,
      );
      if (spans.isNotEmpty) {
        blockWidgets.add(
          Text.rich(TextSpan(style: _bodyStyle(type, tokens), children: spans)),
        );
      }
      pendingInlines.clear();
    }

    for (final child in contentNodes) {
      if (child is md.Element &&
          const <String>{
            'p',
            'ul',
            'ol',
            'blockquote',
            'pre',
            'table',
            'hr',
            'h1',
            'h2',
            'h3',
            'h4',
            'h5',
            'h6',
          }.contains(child.tag)) {
        flushInlines();
        if (child.tag == 'p') {
          final spans = _buildInlineNodes(
            child.children ?? const <md.Node>[],
            tokens: tokens,
            type: type,
            orderedCitations: orderedCitations,
            useDesktopPopover: useDesktopPopover,
          );
          blockWidgets.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text.rich(
                TextSpan(style: _bodyStyle(type, tokens), children: spans),
              ),
            ),
          );
        } else {
          final built = _buildBlockNode(
            child,
            tokens: tokens,
            type: type,
            orderedCitations: orderedCitations,
            useDesktopPopover: useDesktopPopover,
            isFirst: blockWidgets.isEmpty,
            listDepth: depth + 1,
          );
          if (built != null) blockWidgets.add(built);
        }
      } else {
        pendingInlines.add(child);
      }
    }
    flushInlines();

    Widget marker;
    if (taskChecked != null) {
      marker = Padding(
        padding: const EdgeInsets.only(top: 4, right: 8),
        child: Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: taskChecked ? tokens.accentAi : Colors.transparent,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(
              color: taskChecked ? tokens.accentAi : tokens.borderStrong,
              width: 1.3,
            ),
          ),
          child: taskChecked
              ? Icon(FLucideIcons.check, size: 10, color: tokens.inkOnAccent)
              : null,
        ),
      );
    } else if (ordered) {
      marker = Padding(
        padding: const EdgeInsets.only(top: 1.5, right: 7),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 18),
          child: Text(
            '$indexNumber.',
            style: type.metaMono.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: tokens.accentAi,
              height: 1.62,
            ),
          ),
        ),
      );
    } else {
      marker = Padding(
        padding: const EdgeInsets.only(top: 8, right: 8),
        child: Container(
          width: 4.5,
          height: 4.5,
          decoration: BoxDecoration(
            color: depth == 0
                ? tokens.accentAi.withValues(alpha: 0.72)
                : Colors.transparent,
            border: depth == 0
                ? null
                : Border.all(
                    color: tokens.accentAi.withValues(alpha: 0.72),
                    width: 1.1,
                  ),
            shape: BoxShape.circle,
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          marker,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: blockWidgets,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBlockquote(
    md.Element element, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required List<EditorialCitationData> orderedCitations,
    required bool useDesktopPopover,
  }) {
    final inner = <Widget>[];
    for (final child in element.children ?? const <md.Node>[]) {
      if (child is md.Element && child.tag == 'p') {
        inner.add(
          Padding(
            padding: EdgeInsets.only(top: inner.isEmpty ? 0 : 4),
            child: Text.rich(
              TextSpan(
                style: type.readingBody.copyWith(
                  fontSize: (type.bodyFontSize - 0.5).clamp(13.5, 17.5),
                  height: 1.65,
                  color: tokens.inkPrimary,
                ),
                children: _buildInlineNodes(
                  child.children ?? const <md.Node>[],
                  tokens: tokens,
                  type: type,
                  orderedCitations: orderedCitations,
                  useDesktopPopover: useDesktopPopover,
                ),
              ),
            ),
          ),
        );
      } else {
        final built = _buildBlockNode(
          child,
          tokens: tokens,
          type: type,
          orderedCitations: orderedCitations,
          useDesktopPopover: useDesktopPopover,
          isFirst: inner.isEmpty,
        );
        if (built != null) inner.add(built);
      }
    }
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: tokens.accentAiSoft,
        border: Border(left: BorderSide(color: tokens.accentAi, width: 2.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: inner,
      ),
    );
  }

  Widget _buildCodeBlock(
    md.Element pre, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
  }) {
    String? lang;
    final codeEl = (pre.children ?? const <md.Node>[])
        .whereType<md.Element>()
        .where((e) => e.tag == 'code')
        .firstOrNull;
    if (codeEl != null) {
      final cls = codeEl.attributes['class'] ?? '';
      if (cls.startsWith('language-')) {
        lang = cls.substring('language-'.length).trim();
      }
    }
    final codeText = _plainTextOf(
      codeEl ?? pre,
    ).replaceFirst(RegExp(r'\n$'), '');

    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 10),
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (lang != null && lang.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
              ),
              child: Text(
                lang,
                style: type.metaMono.copyWith(
                  fontSize: 10,
                  color: tokens.inkMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(10),
            child: Text(
              codeText,
              style: type.metaMono.copyWith(
                fontSize: 12,
                height: 1.5,
                color: tokens.inkPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTable(
    md.Element tableEl, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required List<EditorialCitationData> orderedCitations,
    required bool useDesktopPopover,
  }) {
    final headerRows = <List<_TableCellData>>[];
    final bodyRows = <List<_TableCellData>>[];

    void collectRows(md.Element section, List<List<_TableCellData>> target) {
      for (final tr
          in (section.children ?? const <md.Node>[])
              .whereType<md.Element>()
              .where((e) => e.tag == 'tr')) {
        final cells = <_TableCellData>[];
        for (final cell
            in (tr.children ?? const <md.Node>[]).whereType<md.Element>().where(
              (e) => e.tag == 'th' || e.tag == 'td',
            )) {
          final nodes = cell.children ?? const <md.Node>[];
          cells.add(
            _TableCellData(
              nodes: nodes,
              plainText: _plainTextOfNodes(nodes).replaceAll(_brTagRegex, '\n'),
              align: _parseCellAlign(cell),
              isHeader: cell.tag == 'th',
            ),
          );
        }
        if (cells.isNotEmpty) target.add(cells);
      }
    }

    for (final child
        in (tableEl.children ?? const <md.Node>[]).whereType<md.Element>()) {
      if (child.tag == 'thead') {
        collectRows(child, headerRows);
      } else if (child.tag == 'tbody') {
        collectRows(child, bodyRows);
      } else if (child.tag == 'tr') {
        collectRows(tableEl, bodyRows);
        break;
      }
    }

    final allRows = <List<_TableCellData>>[...headerRows, ...bodyRows];
    if (allRows.isEmpty) return const SizedBox.shrink();

    final colCount = allRows.fold<int>(
      0,
      (prev, row) => math.max(prev, row.length),
    );
    if (colCount == 0) return const SizedBox.shrink();

    return _EditorialMarkdownTable(
      headerRows: headerRows,
      bodyRows: bodyRows,
      colCount: colCount,
      buildCellInlines: (nodes) => _buildInlineNodes(
        nodes,
        tokens: tokens,
        type: type,
        orderedCitations: orderedCitations,
        useDesktopPopover: useDesktopPopover,
      ),
    );
  }

  static TextAlign _parseCellAlign(md.Element cell) {
    final style = (cell.attributes['style'] ?? '').toLowerCase();
    final align = (cell.attributes['align'] ?? '').toLowerCase();
    if (style.contains('text-align: right') ||
        style.contains('text-align:right') ||
        align == 'right') {
      return TextAlign.right;
    }
    if (style.contains('text-align: center') ||
        style.contains('text-align:center') ||
        align == 'center') {
      return TextAlign.center;
    }
    return TextAlign.left;
  }

  static String _plainTextOf(md.Node node) {
    if (node is md.Text) return node.text.replaceAll(_cjkFlankSentinel, '');
    if (node is md.Element) {
      if (node.tag == 'br') return '\n';
      return _plainTextOfNodes(node.children ?? const <md.Node>[]);
    }
    return '';
  }

  static String _plainTextOfNodes(List<md.Node> nodes) {
    final buf = StringBuffer();
    for (final n in nodes) {
      buf.write(_plainTextOf(n));
    }
    return buf.toString();
  }

  static double _displayUnitsOf(String text) {
    var maxLine = 0.0;
    for (final line in text.replaceAll(_brTagRegex, '\n').split('\n')) {
      var units = 0.0;
      for (final rune in line.runes) {
        units += rune > 0x7F ? 1.85 : 1.0;
      }
      if (units > maxLine) maxLine = units;
    }
    return maxLine;
  }

  List<InlineSpan> _buildInlineNodes(
    List<md.Node> nodes, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required List<EditorialCitationData> orderedCitations,
    required bool useDesktopPopover,
  }) {
    final spans = <InlineSpan>[];
    for (final node in nodes) {
      if (node is md.Text) {
        final normalized = node.text
            .replaceAll(_cjkFlankSentinel, '')
            .replaceAll(_brTagRegex, '\n');
        spans.addAll(
          _parseTextWithCjkEmphasisFallback(
            normalized,
            tokens: tokens,
            type: type,
            orderedCitations: orderedCitations,
            useDesktopPopover: useDesktopPopover,
          ),
        );
        continue;
      }
      if (node is! md.Element) continue;
      final children = node.children ?? const <md.Node>[];
      switch (node.tag) {
        case 'strong':
          spans.add(
            TextSpan(
              style: const TextStyle(fontWeight: FontWeight.w600),
              children: _buildInlineNodes(
                children,
                tokens: tokens,
                type: type,
                orderedCitations: orderedCitations,
                useDesktopPopover: useDesktopPopover,
              ),
            ),
          );
        case 'em':
          spans.add(
            TextSpan(
              style: const TextStyle(fontStyle: FontStyle.italic),
              children: _buildInlineNodes(
                children,
                tokens: tokens,
                type: type,
                orderedCitations: orderedCitations,
                useDesktopPopover: useDesktopPopover,
              ),
            ),
          );
        case 'del':
          spans.add(
            TextSpan(
              style: TextStyle(
                decoration: TextDecoration.lineThrough,
                color: tokens.inkMuted,
              ),
              children: _buildInlineNodes(
                children,
                tokens: tokens,
                type: type,
                orderedCitations: orderedCitations,
                useDesktopPopover: useDesktopPopover,
              ),
            ),
          );
        case 'code':
          spans.add(
            TextSpan(
              text: _plainTextOf(node),
              style: type.metaMono.copyWith(
                backgroundColor: tokens.bgSubtle,
                color: tokens.inkPrimary,
              ),
            ),
          );
        case 'br':
          spans.add(const TextSpan(text: '\n'));
        case 'a':
          final href = (node.attributes['href'] ?? '').trim();
          final rawLabel = _plainTextOf(node).trim();
          if (href.startsWith('http://') || href.startsWith('https://')) {
            spans.add(
              _buildLinkChipSpan(
                linkLabel: rawLabel == href ? '' : rawLabel,
                linkUrl: href,
                orderedCitations: orderedCitations,
                useDesktopPopover: useDesktopPopover,
              ),
            );
          } else {
            spans.addAll(
              _buildInlineNodes(
                children,
                tokens: tokens,
                type: type,
                orderedCitations: orderedCitations,
                useDesktopPopover: useDesktopPopover,
              ),
            );
          }
        default:
          spans.addAll(
            _buildInlineNodes(
              children,
              tokens: tokens,
              type: type,
              orderedCitations: orderedCitations,
              useDesktopPopover: useDesktopPopover,
            ),
          );
      }
    }
    return spans;
  }

  List<InlineSpan> _parseTextWithCjkEmphasisFallback(
    String text, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required List<EditorialCitationData> orderedCitations,
    required bool useDesktopPopover,
  }) {
    if (!text.contains('**')) {
      return _parseCitationTokens(
        text,
        tokens: tokens,
        type: type,
        orderedCitations: orderedCitations,
        useDesktopPopover: useDesktopPopover,
      );
    }
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in _cjkBoldFallbackRegex.allMatches(text)) {
      final inner = match.group(1) ?? '';
      // Preserve literal `**` if inner is empty or bounded by spaces (`** x **`).
      if (inner.isEmpty || inner.startsWith(' ') || inner.endsWith(' ')) {
        continue;
      }
      if (match.start > cursor) {
        spans.addAll(
          _parseCitationTokens(
            text.substring(cursor, match.start),
            tokens: tokens,
            type: type,
            orderedCitations: orderedCitations,
            useDesktopPopover: useDesktopPopover,
          ),
        );
      }
      spans.add(
        TextSpan(
          style: const TextStyle(fontWeight: FontWeight.w600),
          children: _parseCitationTokens(
            inner,
            tokens: tokens,
            type: type,
            orderedCitations: orderedCitations,
            useDesktopPopover: useDesktopPopover,
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor == 0) {
      return _parseCitationTokens(
        text,
        tokens: tokens,
        type: type,
        orderedCitations: orderedCitations,
        useDesktopPopover: useDesktopPopover,
      );
    }
    if (cursor < text.length) {
      spans.addAll(
        _parseCitationTokens(
          text.substring(cursor),
          tokens: tokens,
          type: type,
          orderedCitations: orderedCitations,
          useDesktopPopover: useDesktopPopover,
        ),
      );
    }
    return spans;
  }

  InlineSpan _buildLinkChipSpan({
    required String linkLabel,
    required String linkUrl,
    required List<EditorialCitationData> orderedCitations,
    required bool useDesktopPopover,
  }) {
    final matched = _findCitationByUrl(linkUrl);
    final forumTarget = _tryResolveForumLink(linkUrl);
    final domain = extractWebDomain(linkUrl);
    final chipData =
        matched ??
        (forumTarget != null
            ? EditorialCitationData(
                key: linkUrl,
                voice: EditorialCitationVoice.thread,
                code: '¶',
                contextLabel: linkLabel.isNotEmpty ? linkLabel : '站内链接',
                title: linkLabel.isNotEmpty ? linkLabel : domain,
                meta: linkUrl,
                primaryActionLabel: '应用内速览',
                onPrimaryAction: () => _openForumTarget(forumTarget),
              )
            : EditorialCitationData(
                key: linkUrl,
                voice: EditorialCitationVoice.web,
                code: '↗',
                contextLabel: linkLabel.isNotEmpty ? linkLabel : domain,
                title: linkLabel.isNotEmpty ? linkLabel : domain,
                meta: linkUrl,
                primaryActionLabel: '在浏览器打开 ↗',
                onPrimaryAction: () =>
                    unawaited(launchExternalCitationUrl(linkUrl)),
              ));

    void handleTap() {
      if (forumTarget != null) {
        _openForumTarget(forumTarget);
        return;
      }
      if (widget.onSelectCitation != null) {
        widget.onSelectCitation!(chipData);
        return;
      }
      if (useDesktopPopover) {
        if (widget.onTapWebCitation != null) {
          widget.onTapWebCitation!(chipData.key, chipData);
        } else {
          chipData.onPrimaryAction?.call();
        }
        return;
      }
      final all = orderedCitations.any((c) => c.key == chipData.key)
          ? orderedCitations
          : <EditorialCitationData>[...orderedCitations, chipData];
      final idx = all.indexWhere((c) => c.key == chipData.key);
      showEditorialCitationEvidenceSheet(
        context,
        citations: all,
        initialIndex: idx < 0 ? 0 : idx,
      );
    }

    final chip = AiCitationChip(
      label: chipData.contextLabel,
      voice: forumTarget != null
          ? EditorialCitationVoice.thread
          : EditorialCitationVoice.web,
      code: forumTarget != null ? '¶' : '↗',
      contextLabel: chipData.contextLabel,
      onTap: handleTap,
    );

    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: useDesktopPopover
            ? EditorialCitationPopover(citation: chipData, child: chip)
            : chip,
      ),
    );
  }

  Widget _buildCitationChip({
    required EditorialCitationData? data,
    required String fallbackLabel,
    required EditorialCitationVoice fallbackVoice,
    required VoidCallback directAction,
    String? fallbackTooltip,
    required List<EditorialCitationData> orderedCitations,
    required bool useDesktopPopover,
  }) {
    if (data == null) {
      return AiCitationChip(
        label: fallbackLabel,
        voice: fallbackVoice,
        previewTooltip: fallbackTooltip,
        onTap: directAction,
      );
    }

    void handleTap() {
      if (widget.onSelectCitation != null) {
        widget.onSelectCitation!(data);
        return;
      }
      if (useDesktopPopover) {
        if (data.onPrimaryAction != null) {
          data.onPrimaryAction!.call();
        } else {
          directAction();
        }
        return;
      }
      final idx = orderedCitations.indexWhere((c) => c.key == data.key);
      showEditorialCitationEvidenceSheet(
        context,
        citations: orderedCitations.isEmpty
            ? <EditorialCitationData>[data]
            : orderedCitations,
        initialIndex: idx < 0 ? 0 : idx,
      );
    }

    final compactFloor =
        widget.compactFloorCitations &&
        data.voice == EditorialCitationVoice.floor;
    final chip = AiCitationChip(
      label: fallbackLabel,
      voice: data.voice,
      code: data.code,
      contextLabel: compactFloor ? null : data.contextLabel,
      onTap: handleTap,
    );

    // WidgetSpan scales the whole inline widget with its surrounding text.
    // A second text scale inside the chip can squeeze out the thread title.
    final inline = data.voice == EditorialCitationVoice.thread
        ? MediaQuery.withNoTextScaling(child: chip)
        : chip;
    if (!useDesktopPopover) return inline;
    return EditorialCitationPopover(citation: data, child: inline);
  }

  List<InlineSpan> _parseCitationTokens(
    String text, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required List<EditorialCitationData> orderedCitations,
    required bool useDesktopPopover,
  }) {
    if (!_inlineCitationRegex.hasMatch(text)) {
      return <InlineSpan>[TextSpan(text: text)];
    }
    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final match in _inlineCitationRegex.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      final full = match.group(0)!;
      final floorSeqStr = match.namedGroup('floor');
      final webTag = match.namedGroup('web');
      final memberPostTag = match.namedGroup('member');
      final imageTag = match.namedGroup('image');
      if (imageTag != null && widget.citationsByKey[imageTag] != null) {
        final data = widget.citationsByKey[imageTag]!;
        final t = DejavuThemeTokens.of(context);
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Material(
              color: t.accentAiSoft,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
                side: BorderSide(color: t.accentAiBorder),
              ),
              child: InkWell(
                onTap: () {
                  if (widget.onSelectCitation != null) {
                    widget.onSelectCitation!(data);
                  } else {
                    data.onPrimaryAction?.call();
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 1,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(FLucideIcons.eye, size: 10, color: t.accentAi),
                      const SizedBox(width: 3),
                      Text(
                        '[${data.code}]',
                        style: type.metaMono.copyWith(
                          color: t.accentAi,
                          fontSize: 10.5,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      } else if (floorSeqStr != null &&
          (widget.onTapFloorCitation != null ||
              widget.citationsByKey.containsKey(floorSeqStr))) {
        final seq = int.tryParse(floorSeqStr);
        if (seq != null) {
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: _buildCitationChip(
                  data: widget.citationsByKey[floorSeqStr],
                  fallbackLabel: '[$seq]',
                  fallbackVoice: EditorialCitationVoice.floor,
                  fallbackTooltip: widget.citationPreviewBuilder?.call(seq),
                  directAction: () => widget.onTapFloorCitation?.call(seq),
                  orderedCitations: orderedCitations,
                  useDesktopPopover: useDesktopPopover,
                ),
              ),
            ),
          );
        } else {
          spans.add(TextSpan(text: full));
        }
      } else if (_threadReference(match) case final thread?) {
        final (:tag, :floor) = thread;
        final data = _threadCitation(tag, floor);
        final openFloor = widget.onTapThreadFloorTag;
        final openThread = widget.onTapThreadTag;
        if (data == null &&
            openThread == null &&
            (floor == null || openFloor == null)) {
          spans.add(TextSpan(text: full));
        } else {
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: _buildCitationChip(
                  data: data,
                  fallbackLabel: full,
                  fallbackVoice: EditorialCitationVoice.thread,
                  directAction: floor != null && openFloor != null
                      ? () => openFloor(tag, floor)
                      : () => openThread?.call(tag),
                  orderedCitations: orderedCitations,
                  useDesktopPopover: useDesktopPopover,
                ),
              ),
            ),
          );
        }
      } else if (webTag != null &&
          (widget.onTapWebCitation != null ||
              widget.citationsByKey.containsKey(webTag))) {
        final data = widget.citationsByKey[webTag];
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: _buildCitationChip(
                data: data,
                fallbackLabel: '[$webTag]',
                fallbackVoice: EditorialCitationVoice.web,
                directAction: () => widget.onTapWebCitation?.call(webTag, data),
                orderedCitations: orderedCitations,
                useDesktopPopover: useDesktopPopover,
              ),
            ),
          ),
        );
      } else if (memberPostTag != null &&
          (widget.onTapMemberPostTag != null ||
              widget.onSelectCitation != null ||
              widget.citationsByKey.containsKey(memberPostTag))) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: _buildCitationChip(
                data: widget.citationsByKey[memberPostTag],
                fallbackLabel: '[$memberPostTag]',
                fallbackVoice: EditorialCitationVoice.floor,
                directAction: () =>
                    widget.onTapMemberPostTag?.call(memberPostTag),
                orderedCitations: orderedCitations,
                useDesktopPopover: useDesktopPopover,
              ),
            ),
          ),
        );
      } else {
        spans.add(TextSpan(text: full));
      }
      cursor = match.end;
    }

    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return spans;
  }
}

final class _TableCellData {
  const _TableCellData({
    required this.nodes,
    required this.plainText,
    required this.align,
    required this.isHeader,
  });

  final List<md.Node> nodes;
  final String plainText;
  final TextAlign align;
  final bool isHeader;
}

enum _TableColumnKind { rankIndex, numeric, shortLabel, prose }

final class _TableColumnStats {
  const _TableColumnStats({
    required this.kind,
    required this.headerUnits,
    required this.p75Units,
    required this.maxUnits,
  });

  final _TableColumnKind kind;
  final double headerUnits;
  final double p75Units;
  final double maxUnits;
}

/// Plan A Smart 3-Tier Responsive Editorial Table:
/// 1. Wide viewports (`>= 520dp` effective width): P75 semantic Fit-Before-Scroll
///    table (index / numeric / shortLabel / prose) that prevents a single long
///    cell from hijacking column width; scrolls horizontally only when truly wide
///    with a dynamic right-edge fade scrim.
/// 2. Narrow viewports + compact tables (2–3 short cols): Fit-Before-Scroll
///    renders the full table on screen with zero horizontal scrolling.
/// 3. Narrow viewports + multi-column prose or wide tables: defaults to clean
///    Digital Broadsheet Stacked Editorial Cards (Column 0 as card title,
///    remaining columns as labeled vertical fields with full inline citation
///    chips) with a one-tap `表格 ⇄ 卡片` toggle + TSV copy.
class _EditorialMarkdownTable extends StatefulWidget {
  const _EditorialMarkdownTable({
    required this.headerRows,
    required this.bodyRows,
    required this.colCount,
    required this.buildCellInlines,
  });

  final List<List<_TableCellData>> headerRows;
  final List<List<_TableCellData>> bodyRows;
  final int colCount;
  final List<InlineSpan> Function(List<md.Node> nodes) buildCellInlines;

  @override
  State<_EditorialMarkdownTable> createState() =>
      _EditorialMarkdownTableState();
}

class _EditorialMarkdownTableState extends State<_EditorialMarkdownTable> {
  final ScrollController _hScrollCtrl = ScrollController();
  bool? _userPrefersCards;
  bool _canScrollLeft = false;
  bool _canScrollRight = false;
  bool _copied = false;
  Timer? _copiedTimer;

  static final RegExp _indexCellRegex = RegExp(r'^\d{1,3}\.?$');
  static final RegExp _numericCellRegex = RegExp(
    r'^[+-]?[\d,.$¥€£%/:~～\-]+(?:\s*(?:元|万|k|K|M|G|GB|TB|ms|s|分钟|小时|天|年|%|楼|帖|条|次))?$',
  );
  static final RegExp _prosePunctRegex = RegExp(
    r'([，。；]|\[(?:T|P|W)\d+\]|\[\d+\])',
  );

  @override
  void initState() {
    super.initState();
    _hScrollCtrl.addListener(_updateScrollEdges);
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    _hScrollCtrl.removeListener(_updateScrollEdges);
    _hScrollCtrl.dispose();
    super.dispose();
  }

  void _updateScrollEdges() {
    if (!_hScrollCtrl.hasClients) return;
    final pos = _hScrollCtrl.position;
    final left = pos.pixels > 2.0;
    final right = pos.pixels < pos.maxScrollExtent - 2.0;
    if (left != _canScrollLeft || right != _canScrollRight) {
      setState(() {
        _canScrollLeft = left;
        _canScrollRight = right;
      });
    }
  }

  void _copyAsTsv() {
    final buf = StringBuffer();
    for (final row in <List<_TableCellData>>[
      ...widget.headerRows,
      ...widget.bodyRows,
    ]) {
      for (var c = 0; c < widget.colCount; c++) {
        if (c > 0) buf.write('\t');
        if (c < row.length) {
          buf.write(
            row[c].plainText.replaceAll('\n', ' ').replaceAll('\t', ' ').trim(),
          );
        }
      }
      buf.writeln();
    }
    unawaited(Clipboard.setData(ClipboardData(text: buf.toString().trim())));
    unawaited(HapticFeedback.lightImpact());
    _copiedTimer?.cancel();
    setState(() => _copied = true);
    _copiedTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  List<_TableColumnStats> _analyzeColumns() {
    final stats = <_TableColumnStats>[];
    for (var c = 0; c < widget.colCount; c++) {
      final headerText =
          widget.headerRows.isNotEmpty && c < widget.headerRows.first.length
          ? widget.headerRows.first[c].plainText.trim()
          : '';
      final headerU = _AiEditorialMarkdownViewState._displayUnitsOf(headerText);
      final bodyUnits = <double>[];
      var indexHits = 0;
      var numericHits = 0;
      var proseHits = 0;
      var nonEmpty = 0;

      for (final row in widget.bodyRows) {
        if (c >= row.length) continue;
        final t = row[c].plainText.trim();
        if (t.isEmpty) continue;
        nonEmpty++;
        final u = _AiEditorialMarkdownViewState._displayUnitsOf(t);
        bodyUnits.add(u);
        if (_indexCellRegex.hasMatch(t)) indexHits++;
        if (_numericCellRegex.hasMatch(t) && u <= 14.0) numericHits++;
        if (u > 18.0 || _prosePunctRegex.hasMatch(t)) proseHits++;
      }

      bodyUnits.sort();
      final p75 = bodyUnits.isEmpty
          ? headerU
          : bodyUnits[((bodyUnits.length - 1) * 0.75).round()];
      final maxU = bodyUnits.isEmpty ? headerU : bodyUnits.last;

      final _TableColumnKind kind;
      if (c == 0 &&
          nonEmpty > 0 &&
          indexHits == nonEmpty &&
          (headerText.isEmpty ||
              headerText == '#' ||
              headerText == '序号' ||
              headerText == '排名' ||
              headerText.toLowerCase() == 'no.')) {
        kind = _TableColumnKind.rankIndex;
      } else if (nonEmpty > 0 && numericHits / nonEmpty >= 0.8) {
        kind = _TableColumnKind.numeric;
      } else if (p75 > 16.0 ||
          maxU > 28.0 ||
          (nonEmpty > 0 && proseHits / nonEmpty >= 0.35)) {
        kind = _TableColumnKind.prose;
      } else {
        kind = _TableColumnKind.shortLabel;
      }

      stats.add(
        _TableColumnStats(
          kind: kind,
          headerUnits: headerU,
          p75Units: p75,
          maxUnits: maxU,
        ),
      );
    }
    return stats;
  }

  ({List<double> widths, bool needsScroll}) _solveColumnWidths({
    required List<_TableColumnStats> cols,
    required double availWidth,
    required double textScale,
    required bool isNarrow,
  }) {
    final charW = 6.9 * textScale;
    const pad = 20.0;
    final mins = <double>[];
    final prefs = <double>[];

    for (final col in cols) {
      switch (col.kind) {
        case _TableColumnKind.rankIndex:
          final w = (40.0 * textScale).clamp(36.0, 56.0);
          mins.add(w);
          prefs.add(w);
        case _TableColumnKind.numeric:
          final lo = (math.max(col.p75Units, col.headerUnits) * charW + pad)
              .clamp(56.0 * textScale, 108.0 * textScale);
          final hi = (math.max(col.maxUnits, col.headerUnits) * charW + pad)
              .clamp(lo, 132.0 * textScale);
          mins.add(lo);
          prefs.add(hi);
        case _TableColumnKind.shortLabel:
          final cap = isNarrow
              ? math.min(availWidth * 0.35, 142.0 * textScale)
              : math.min(availWidth * 0.30, 190.0 * textScale);
          final weighted = col.p75Units * 0.72 + col.maxUnits * 0.28;
          final lo = math.min(
            cap,
            math.max(
              68.0 * textScale,
              math.min(col.headerUnits, 10.0) * charW + pad,
            ),
          );
          final hi = (math.max(weighted, col.headerUnits) * charW + pad).clamp(
            lo,
            cap,
          );
          mins.add(lo);
          prefs.add(hi);
        case _TableColumnKind.prose:
          final cap = isNarrow
              ? math.max(availWidth * 0.62, 184.0)
              : math.min(availWidth * 0.54, 268.0 * textScale);
          final lo = math.min(cap, (isNarrow ? 104.0 : 128.0) * textScale);
          final weighted = col.p75Units * 0.80 + col.maxUnits * 0.20;
          final hi = (math.max(weighted, col.headerUnits) * charW + pad).clamp(
            lo,
            cap,
          );
          mins.add(lo);
          prefs.add(hi);
      }
    }

    final sumPref = prefs.fold<double>(0, (a, b) => a + b);
    final sumMin = mins.fold<double>(0, (a, b) => a + b);

    // Case 1: Fits comfortably -> fill availWidth by expanding prose columns first.
    if (sumPref <= availWidth) {
      final widths = List<double>.of(prefs);
      final extra = availWidth - sumPref;
      if (extra > 0.5) {
        final proseIdx = <int>[
          for (var i = 0; i < cols.length; i++)
            if (cols[i].kind == _TableColumnKind.prose) i,
        ];
        final targets = proseIdx.isNotEmpty
            ? proseIdx
            : <int>[
                for (var i = 0; i < cols.length; i++)
                  if (cols[i].kind != _TableColumnKind.rankIndex) i,
              ];
        final targetSum = targets.fold<double>(0, (a, i) => a + prefs[i]);
        if (targetSum > 0) {
          for (final i in targets) {
            widths[i] += extra * (prefs[i] / targetSum);
          }
        }
      }
      return (widths: widths, needsScroll: false);
    }

    // Case 2: Fit-Before-Scroll -> shrink prose first, then shortLabel, down to mins.
    if (sumMin <= availWidth) {
      final widths = List<double>.of(prefs);
      var deficit = sumPref - availWidth;
      for (final targetKind in const <_TableColumnKind>[
        _TableColumnKind.prose,
        _TableColumnKind.shortLabel,
        _TableColumnKind.numeric,
      ]) {
        if (deficit <= 0.5) break;
        var slackSum = 0.0;
        for (var i = 0; i < cols.length; i++) {
          if (cols[i].kind == targetKind) {
            slackSum += math.max(0.0, widths[i] - mins[i]);
          }
        }
        if (slackSum <= 0) continue;
        final take = math.min(deficit, slackSum);
        for (var i = 0; i < cols.length; i++) {
          if (cols[i].kind == targetKind) {
            final slack = math.max(0.0, widths[i] - mins[i]);
            widths[i] -= take * (slack / slackSum);
          }
        }
        deficit -= take;
      }
      return (widths: widths, needsScroll: false);
    }

    // Case 3: Truly wider than viewport -> comfortable scrollable column widths.
    final widths = <double>[
      for (var i = 0; i < cols.length; i++)
        cols[i].kind == _TableColumnKind.prose
            ? mins[i] + (prefs[i] - mins[i]) * 0.45
            : mins[i] + (prefs[i] - mins[i]) * 0.25,
    ];
    return (widths: widths, needsScroll: true);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final cols = _analyzeColumns();
    final canRenderCards =
        widget.headerRows.isNotEmpty &&
        widget.bodyRows.isNotEmpty &&
        widget.colCount >= 2;

    return Padding(
      key: const Key('editorial_markdown_table'),
      padding: const EdgeInsets.only(top: 6, bottom: 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availWidth = constraints.maxWidth.isFinite
              ? math.max(180.0, constraints.maxWidth - 2.0)
              : 620.0;
          final textScale = (MediaQuery.textScalerOf(context).scale(13) / 13.0)
              .clamp(1.0, 1.45);
          final effectiveWidth = availWidth / textScale;
          final isNarrow = effectiveWidth < 520.0;

          final solved = _solveColumnWidths(
            cols: cols,
            availWidth: availWidth,
            textScale: textScale,
            isNarrow: isNarrow,
          );
          final hasLongProse = cols.any(
            (c) => c.kind == _TableColumnKind.prose && c.maxUnits >= 18.0,
          );
          final autoCards =
              canRenderCards &&
              isNarrow &&
              (solved.needsScroll || (widget.colCount >= 3 && hasLongProse));
          final showCards = canRenderCards && (_userPrefersCards ?? autoCards);
          final showModeToggle = canRenderCards && (isNarrow || showCards);

          if (!showCards && solved.needsScroll) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _updateScrollEdges();
            });
          }

          return Container(
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _buildHeaderBar(
                    tokens: tokens,
                    type: type,
                    showCards: showCards,
                    showModeToggle: showModeToggle,
                  ),
                  if (showCards)
                    _buildStackedCards(tokens: tokens, type: type, cols: cols)
                  else
                    _buildHorizontalTable(
                      tokens: tokens,
                      type: type,
                      widths: solved.widths,
                      needsScroll: solved.needsScroll,
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeaderBar({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required bool showCards,
    required bool showModeToggle,
  }) {
    final rowCount = widget.bodyRows.length;
    final metaText = showCards
        ? '$rowCount 条 · ${widget.colCount} 项'
        : '$rowCount 行 × ${widget.colCount} 列';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: tokens.bgSubtle.withValues(alpha: 0.65),
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            showCards ? FLucideIcons.layoutList : FLucideIcons.table,
            size: 12,
            color: tokens.inkMuted,
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              metaText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.metaMono.copyWith(
                fontSize: 10.5,
                color: tokens.inkMuted,
              ),
            ),
          ),
          if (showModeToggle) ...<Widget>[
            const SizedBox(width: 6),
            InkWell(
              key: const Key('editorial_table_mode_toggle'),
              onTap: () {
                unawaited(HapticFeedback.selectionClick());
                setState(() => _userPrefersCards = !showCards);
              },
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: tokens.accentAiSoft,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  border: Border.all(color: tokens.accentAiBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      showCards ? FLucideIcons.table : FLucideIcons.layoutList,
                      size: 11,
                      color: tokens.accentAi,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      showCards ? '表格' : '卡片',
                      style: type.metaMono.copyWith(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.accentAi,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(width: 6),
          InkWell(
            key: const Key('editorial_table_copy_btn'),
            onTap: _copyAsTsv,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    _copied ? FLucideIcons.check : FLucideIcons.copy,
                    size: 11.5,
                    color: _copied ? tokens.semanticPositive : tokens.inkMuted,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    _copied ? '已复制' : '复制',
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: _copied
                          ? tokens.semanticPositive
                          : tokens.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStackedCards({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required List<_TableColumnStats> cols,
  }) {
    final headers = widget.headerRows.first;
    final titleCol =
        cols.isNotEmpty &&
            cols.first.kind == _TableColumnKind.rankIndex &&
            widget.colCount >= 2
        ? 1
        : 0;
    final titleStyle = type.uiLabel.copyWith(
      fontSize: (type.bodyFontSize - 1.0).clamp(13.0, 16.0),
      fontWeight: FontWeight.w700,
      color: tokens.inkPrimary,
      height: 1.4,
    );
    final fieldStyle = type.readingBody.copyWith(
      fontSize: (type.bodyFontSize - 1.5).clamp(12.5, 15.5),
      height: 1.55,
      color: tokens.inkPrimary,
    );

    return Column(
      key: const Key('editorial_markdown_table_cards'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (var r = 0; r < widget.bodyRows.length; r++) ...<Widget>[
          if (r > 0)
            Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
          Container(
            color: r.isOdd
                ? tokens.bgCanvas.withValues(alpha: 0.35)
                : Colors.transparent,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: titleCol < widget.bodyRows[r].length
                          ? Text.rich(
                              TextSpan(
                                style: titleStyle,
                                children: widget.buildCellInlines(
                                  widget.bodyRows[r][titleCol].nodes,
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      (r + 1).toString().padLeft(2, '0'),
                      style: type.metaMono.copyWith(
                        fontSize: 10.5,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                ),
                for (var c = 0; c < widget.colCount; c++)
                  if (c != titleCol &&
                      !(c == 0 && titleCol == 1) &&
                      c < widget.bodyRows[r].length &&
                      widget.bodyRows[r][c].plainText
                          .trim()
                          .isNotEmpty) ...<Widget>[
                    const SizedBox(height: 7),
                    if (c < headers.length &&
                        headers[c].plainText.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          headers[c].plainText.trim(),
                          style: type.metaMono.copyWith(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ),
                    Text.rich(
                      TextSpan(
                        style: fieldStyle,
                        children: widget.buildCellInlines(
                          widget.bodyRows[r][c].nodes,
                        ),
                      ),
                    ),
                  ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildHorizontalTable({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required List<double> widths,
    required bool needsScroll,
  }) {
    final headerStyle = type.uiLabel.copyWith(
      fontSize: (type.bodyFontSize - 2.0).clamp(11.5, 14.5),
      fontWeight: FontWeight.w700,
      color: tokens.inkPrimary,
      height: 1.45,
    );
    final cellStyle = type.readingBody.copyWith(
      fontSize: (type.bodyFontSize - 1.5).clamp(12.0, 15.5),
      height: 1.52,
      color: tokens.inkPrimary,
    );

    Widget renderCell(_TableCellData? cell, {required bool isHeader}) {
      final style = isHeader ? headerStyle : cellStyle;
      if (cell == null || cell.nodes.isEmpty) {
        return const Padding(
          padding: EdgeInsets.symmetric(horizontal: 9, vertical: 7.5),
          child: SizedBox.shrink(),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7.5),
        child: Text.rich(
          TextSpan(style: style, children: widget.buildCellInlines(cell.nodes)),
          textAlign: cell.align,
        ),
      );
    }

    final colWidths = <int, TableColumnWidth>{
      for (var c = 0; c < widths.length; c++) c: FixedColumnWidth(widths[c]),
    };

    final tableWidget = Table(
      columnWidths: colWidths,
      defaultVerticalAlignment: TableCellVerticalAlignment.top,
      border: TableBorder(
        horizontalInside: BorderSide(color: tokens.borderSubtle),
        verticalInside: BorderSide(
          color: tokens.borderSubtle.withValues(alpha: 0.45),
        ),
      ),
      children: <TableRow>[
        for (final row in widget.headerRows)
          TableRow(
            decoration: BoxDecoration(
              color: tokens.bgSubtle.withValues(alpha: 0.72),
              border: Border(bottom: BorderSide(color: tokens.borderStrong)),
            ),
            children: <Widget>[
              for (var c = 0; c < widget.colCount; c++)
                renderCell(c < row.length ? row[c] : null, isHeader: true),
            ],
          ),
        for (var r = 0; r < widget.bodyRows.length; r++)
          TableRow(
            decoration: BoxDecoration(
              color: r.isOdd
                  ? tokens.bgCanvas.withValues(alpha: 0.42)
                  : Colors.transparent,
            ),
            children: <Widget>[
              for (var c = 0; c < widget.colCount; c++)
                renderCell(
                  c < widget.bodyRows[r].length ? widget.bodyRows[r][c] : null,
                  isHeader: false,
                ),
            ],
          ),
      ],
    );

    if (!needsScroll) return tableWidget;

    return Stack(
      children: <Widget>[
        SingleChildScrollView(
          controller: _hScrollCtrl,
          scrollDirection: Axis.horizontal,
          child: tableWidget,
        ),
        if (_canScrollLeft)
          Positioned(
            top: 0,
            bottom: 0,
            left: 0,
            width: 20,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: <Color>[
                      tokens.bgSurface.withValues(alpha: 0.92),
                      tokens.bgSurface.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (_canScrollRight)
          Positioned(
            top: 0,
            bottom: 0,
            right: 0,
            width: 24,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: <Color>[
                      tokens.bgSurface.withValues(alpha: 0.0),
                      tokens.bgSurface.withValues(alpha: 0.94),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
