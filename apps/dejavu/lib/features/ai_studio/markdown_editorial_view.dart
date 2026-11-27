import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Renders structured AI Markdown (headings `##`, bullet items, bold/italic/code,
/// clickable `[n]` floor citation chips, and clickable `[T#]` daily digest chips)
/// in Dejavu's Studio Indigo editorial voice.
class AiEditorialMarkdownView extends StatelessWidget {
  const AiEditorialMarkdownView({
    required this.markdown,
    super.key,
    this.onTapFloorCitation,
    this.citationPreviewBuilder,
    this.onTapThreadTag,
    this.isStreaming = false,
  });

  final String markdown;
  final void Function(int sequenceNumber)? onTapFloorCitation;
  final String? Function(int sequenceNumber)? citationPreviewBuilder;
  final void Function(String tag)? onTapThreadTag;
  final bool isStreaming;

  static final RegExp _tokenRegex = RegExp(
    r'(\*\*[^*]+\*\*|`[^`]+`|\[(\d+)\]|\[(T\d+)\])',
  );

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final lines = markdown.split('\n');
    final widgets = <Widget>[];

    for (var i = 0; i < lines.length; i++) {
      final raw = lines[i].trimRight();
      final trimmed = raw.trim();
      if (trimmed.isEmpty) {
        if (widgets.isNotEmpty) widgets.add(const SizedBox(height: 8));
        continue;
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
        continue;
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
        continue;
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
        continue;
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
                      children: _parseInlines(content, tokens, type),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        continue;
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
              children: _parseInlines(trimmed, tokens, type),
            ),
          ),
        ),
      );
    }

    if (isStreaming) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: <Widget>[
              const EditorialPulseSkeleton(width: 8, height: 14),
              const SizedBox(width: 6),
              Text(
                '正在流式推演…',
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

  List<InlineSpan> _parseInlines(
    String text,
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final match in _tokenRegex.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      final full = match.group(0)!;
      final floorSeqStr = match.group(2);
      final threadTag = match.group(3);

      if (floorSeqStr != null && onTapFloorCitation != null) {
        final seq = int.tryParse(floorSeqStr);
        if (seq != null) {
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: AiCitationChip(
                  label: '[$seq]',
                  previewTooltip: citationPreviewBuilder?.call(seq),
                  onTap: () => onTapFloorCitation!(seq),
                ),
              ),
            ),
          );
        } else {
          spans.add(TextSpan(text: full));
        }
      } else if (threadTag != null && onTapThreadTag != null) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: AiCitationChip(
                label: '[$threadTag]',
                onTap: () => onTapThreadTag!(threadTag),
              ),
            ),
          ),
        );
      } else if (full.startsWith('**') &&
          full.endsWith('**') &&
          full.length > 4) {
        spans.add(
          TextSpan(
            text: full.substring(2, full.length - 2),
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
              color: tokens.inkPrimary,
              backgroundColor: tokens.bgSubtle,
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
