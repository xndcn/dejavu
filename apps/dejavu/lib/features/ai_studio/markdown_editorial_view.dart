import 'dart:async';

import 'package:ai_core/ai_core.dart' show extractWebDomain;
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/forum_link_router.dart';
import 'ai_studio_ui_bridge.dart';

/// Renders structured AI Markdown (headings `##`, bullet items, bold/italic/code,
/// clickable semantic `[n]` floor pills, `[T#]` related thread pills, and `[W#]`
/// web/external link pills) in Dejavu's Studio Indigo / Editorial Vermilion /
/// Editorial Teal voices.
class AiEditorialMarkdownView extends StatefulWidget {
  const AiEditorialMarkdownView({
    required this.markdown,
    super.key,
    this.onTapFloorCitation,
    this.citationPreviewBuilder,
    this.onTapThreadTag,
    this.onTapMemberPostTag,
    this.onTapWebCitation,
    this.citationsByKey = const <String, EditorialCitationData>{},
    this.isStreaming = false,
    this.enableHoverPopover = true,
    this.onSelectCitation,
  });

  final String markdown;
  final void Function(int sequenceNumber)? onTapFloorCitation;
  final String? Function(int sequenceNumber)? citationPreviewBuilder;
  final void Function(String tag)? onTapThreadTag;
  final void Function(String tag)? onTapMemberPostTag;
  final void Function(String key, EditorialCitationData? citation)?
  onTapWebCitation;

  /// Optional structured citation map keyed by `'14'`, `'T3'`, `'W1'`.
  /// When present, renders semantic inline context pills with desktop rich
  /// hover popovers (when [enableHoverPopover] is true) and mobile bottom-sheet
  /// evidence pager (`‹ 1 / N ›`), or invokes [onSelectCitation] when provided
  /// (e.g., for docked click-to-lock evidence bars inside narrow sidebars).
  final Map<String, EditorialCitationData> citationsByKey;
  final bool isStreaming;
  final bool enableHoverPopover;
  final ValueChanged<EditorialCitationData>? onSelectCitation;

  @override
  State<AiEditorialMarkdownView> createState() =>
      _AiEditorialMarkdownViewState();
}

class _AiEditorialMarkdownViewState extends State<AiEditorialMarkdownView> {
  final _completedLines = <Widget>[];
  int _tailStart = 0;

  bool get _canReuseLines =>
      widget.isStreaming &&
      widget.onTapFloorCitation == null &&
      widget.onTapThreadTag == null &&
      widget.onTapMemberPostTag == null &&
      widget.onTapWebCitation == null &&
      widget.citationPreviewBuilder == null &&
      widget.onSelectCitation == null &&
      widget.citationsByKey.isEmpty;

  void _clearLines() {
    _completedLines.clear();
    _tailStart = 0;
  }

  @override
  void didUpdateWidget(AiEditorialMarkdownView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_canReuseLines || !widget.markdown.startsWith(oldWidget.markdown)) {
      _clearLines();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _clearLines();
  }

  static final RegExp _tokenRegex = RegExp(
    r'(\*\*[^*]+\*\*|`[^`]+`|\[([^\]]+)\]\((https?://[^\s)]+)\)|\[(\d+)\]|\[(T\d+)\]|\[(W\d+)\]|\[(P\d+)\])',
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
    final isWide =
        MediaQuery.sizeOf(context).width >= DejavuThemeTokens.mediumBreakpoint;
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

  List<EditorialCitationData> _collectOrderedCitations() {
    if (widget.citationsByKey.isEmpty) return const <EditorialCitationData>[];
    final seen = <String>{};
    final ordered = <EditorialCitationData>[];
    for (final match in _tokenRegex.allMatches(widget.markdown)) {
      final key =
          match.group(4) ?? match.group(5) ?? match.group(6) ?? match.group(7);
      if (key != null) {
        if (!seen.add(key)) continue;
        final data = widget.citationsByKey[key];
        if (data != null) ordered.add(data);
        continue;
      }
      final url = match.group(3);
      if (url != null) {
        final data = _findCitationByUrl(url);
        if (data != null && seen.add(data.key)) ordered.add(data);
      }
    }
    for (final entry in widget.citationsByKey.entries) {
      if (seen.add(entry.key)) ordered.add(entry.value);
    }
    return ordered;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final markdown = widget.markdown;
    final orderedCitations = _collectOrderedCitations();
    final useDesktopPopover =
        widget.enableHoverPopover && shouldUseDesktopCitationPopover(context);
    final widgets = <Widget>[];
    if (_canReuseLines) {
      var newline = markdown.indexOf('\n', _tailStart);
      while (newline >= 0) {
        _appendLine(
          markdown.substring(_tailStart, newline),
          _completedLines,
          tokens,
          type,
          orderedCitations,
          useDesktopPopover,
        );
        _tailStart = newline + 1;
        newline = markdown.indexOf('\n', _tailStart);
      }
      widgets.addAll(_completedLines);
      _appendLine(
        markdown.substring(_tailStart),
        widgets,
        tokens,
        type,
        orderedCitations,
        useDesktopPopover,
      );
    } else {
      for (final line in markdown.split('\n')) {
        _appendLine(
          line,
          widgets,
          tokens,
          type,
          orderedCitations,
          useDesktopPopover,
        );
      }
    }

    if (widget.isStreaming) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: <Widget>[
              const EditorialPulseSkeleton(width: 8, height: 14),
              const SizedBox(width: 6),
              Text(
                '正在撰写…',
                style: type.metaMono.copyWith(color: tokens.accentAi),
              ),
            ],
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

  void _appendLine(
    String raw,
    List<Widget> widgets,
    DejavuThemeTokens tokens,
    DejavuTypography type,
    List<EditorialCitationData> orderedCitations,
    bool useDesktopPopover,
  ) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      if (widgets.isNotEmpty) widgets.add(const SizedBox(height: 8));
      return;
    }

    if (trimmed.startsWith('### ')) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Text(
            trimmed.substring(4).trim(),
            style: type.uiLabel.copyWith(
              fontWeight: FontWeight.w700,
              color: tokens.inkPrimary,
            ),
          ),
        ),
      );
      return;
    }

    if (trimmed.startsWith('## ')) {
      widgets.add(
        Padding(
          padding: EdgeInsets.only(top: widgets.isEmpty ? 2 : 16, bottom: 6),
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
              Expanded(
                child: Text(
                  trimmed.substring(3).trim(),
                  style: type.sectionHeading.copyWith(fontSize: 15),
                ),
              ),
            ],
          ),
        ),
      );
      return;
    }

    if (trimmed.startsWith('# ')) {
      widgets.add(
        Padding(
          padding: EdgeInsets.only(top: widgets.isEmpty ? 0 : 14, bottom: 6),
          child: Text(
            trimmed.substring(2).trim(),
            style: type.sectionHeading.copyWith(fontSize: 16.5),
          ),
        ),
      );
      return;
    }

    if (trimmed.startsWith('- ') || trimmed.startsWith('* ')) {
      final content = trimmed.substring(2).trim();
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 7, left: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 7, right: 8),
                child: Container(
                  width: 4.5,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: tokens.accentAi.withValues(alpha: 0.72),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    style: type.readingBody.copyWith(
                      fontSize: (type.bodyFontSize - 1.0).clamp(13.0, 17.0),
                      height: 1.62,
                    ),
                    children: _parseInlines(
                      content,
                      tokens,
                      type,
                      orderedCitations,
                      useDesktopPopover,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      return;
    }
    if (trimmed.startsWith('> ')) {
      final quoteContent = trimmed.substring(2).trim();
      widgets.add(
        Container(
          margin: const EdgeInsets.only(top: 4, bottom: 10),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: tokens.accentAiSoft,
            border: Border(
              left: BorderSide(color: tokens.accentAi, width: 2.5),
            ),
          ),
          child: Text.rich(
            TextSpan(
              style: type.readingBody.copyWith(
                fontSize: (type.bodyFontSize - 0.5).clamp(13.5, 17.5),
                height: 1.65,
                color: tokens.inkPrimary,
              ),
              children: _parseInlines(
                quoteContent,
                tokens,
                type,
                orderedCitations,
                useDesktopPopover,
              ),
            ),
          ),
        ),
      );
      return;
    }

    widgets.add(
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text.rich(
          TextSpan(
            style: type.readingBody.copyWith(
              fontSize: (type.bodyFontSize - 1.0).clamp(13.0, 17.0),
              height: 1.62,
            ),
            children: _parseInlines(
              trimmed,
              tokens,
              type,
              orderedCitations,
              useDesktopPopover,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCitationChip({
    required String keyId,
    required String fallbackLabel,
    required EditorialCitationVoice fallbackVoice,
    required VoidCallback directAction,
    String? fallbackTooltip,
    required List<EditorialCitationData> orderedCitations,
    required bool useDesktopPopover,
  }) {
    final data = widget.citationsByKey[keyId];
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

    final chip = AiCitationChip(
      label: fallbackLabel,
      voice: data.voice,
      code: data.code,
      contextLabel: data.contextLabel,
      onTap: handleTap,
    );

    if (!useDesktopPopover) return chip;
    return EditorialCitationPopover(citation: data, child: chip);
  }

  List<InlineSpan> _parseInlines(
    String text,
    DejavuThemeTokens tokens,
    DejavuTypography type,
    List<EditorialCitationData> orderedCitations,
    bool useDesktopPopover,
  ) {
    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final match in _tokenRegex.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      final full = match.group(0)!;
      final linkLabel = match.group(2);
      final linkUrl = match.group(3);
      final floorSeqStr = match.group(4);
      final threadTag = match.group(5);
      final webTag = match.group(6);
      final memberPostTag = match.group(7);

      if (linkLabel != null && linkUrl != null) {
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
                    contextLabel: linkLabel.trim().isNotEmpty
                        ? linkLabel.trim()
                        : '站内链接',
                    title: linkLabel.trim().isNotEmpty
                        ? linkLabel.trim()
                        : domain,
                    meta: linkUrl,
                    primaryActionLabel: '应用内速览',
                    onPrimaryAction: () => _openForumTarget(forumTarget),
                  )
                : EditorialCitationData(
                    key: linkUrl,
                    voice: EditorialCitationVoice.web,
                    code: '↗',
                    contextLabel: linkLabel.trim().isNotEmpty
                        ? linkLabel.trim()
                        : domain,
                    title: linkLabel.trim().isNotEmpty
                        ? linkLabel.trim()
                        : domain,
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
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: useDesktopPopover
                  ? EditorialCitationPopover(citation: chipData, child: chip)
                  : chip,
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
                  keyId: floorSeqStr,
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
      } else if (threadTag != null &&
          (widget.onTapThreadTag != null ||
              widget.citationsByKey.containsKey(threadTag))) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: _buildCitationChip(
                keyId: threadTag,
                fallbackLabel: '[$threadTag]',
                fallbackVoice: EditorialCitationVoice.thread,
                directAction: () => widget.onTapThreadTag?.call(threadTag),
                orderedCitations: orderedCitations,
                useDesktopPopover: useDesktopPopover,
              ),
            ),
          ),
        );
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
                keyId: webTag,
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
                keyId: memberPostTag,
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
      } else if (full.startsWith('**') &&
          full.endsWith('**') &&
          full.length > 4) {
        spans.add(
          TextSpan(
            children: _parseInlines(
              full.substring(2, full.length - 2),
              tokens,
              type,
              orderedCitations,
              useDesktopPopover,
            ),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        );
      } else if (full.startsWith('`') &&
          full.endsWith('`') &&
          full.length > 2) {
        spans.add(
          TextSpan(
            text: full.substring(1, full.length - 1),
            style: type.metaMono.copyWith(
              backgroundColor: tokens.bgSubtle,
              color: tokens.inkPrimary,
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
