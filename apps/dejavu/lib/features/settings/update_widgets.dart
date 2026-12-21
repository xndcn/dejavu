import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

class UpdateStamp extends StatelessWidget {
  const UpdateStamp(this.text, {this.color, super.key});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final ink = color ?? t.semanticPositive;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: t.softTint(ink),
        border: Border.all(color: t.softBorder(ink)),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
      ),
      child: Text(
        text,
        style: DejavuTypography.of(context).metaMono.copyWith(
          fontWeight: FontWeight.w700,
          color: ink,
          fontSize: 11,
        ),
      ),
    );
  }
}

/// Allow multi-line action labels without shrinking the hit target.
class UpdateButton extends StatelessWidget {
  const UpdateButton({
    required this.label,
    required this.onTap,
    this.icon,
    this.pill = false,
    this.textOnly = false,
    super.key,
  });
  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool pill, textOnly;

  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final color = textOnly ? t.semanticPositive : t.inkOnAccent;
    final radius = BorderRadius.circular(
      pill ? DejavuThemeTokens.rPill : DejavuThemeTokens.rSm,
    );
    final face = Container(
      constraints: BoxConstraints(minHeight: pill ? 28 : 40, minWidth: 40),
      decoration: pill
          ? BoxDecoration(color: t.semanticPositive, borderRadius: radius)
          : null,
      padding: EdgeInsets.symmetric(
        horizontal: textOnly ? 0 : 11,
        vertical: pill ? 2 : 6,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null && !textOnly) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              style: DejavuTypography.of(context).metaMono.copyWith(
                fontSize: pill || textOnly ? 12 : 13,
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (icon != null && textOnly) ...[
            const SizedBox(width: 5),
            Icon(icon, size: 14, color: color),
          ],
        ],
      ),
    );
    return TactilePress(
      child: Material(
        color: textOnly || pill ? Colors.transparent : t.semanticPositive,
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: pill
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: face,
                )
              : face,
        ),
      ),
    );
  }
}

class ReleaseNotes extends StatefulWidget {
  const ReleaseNotes(this.body, {super.key});
  final String body;
  @override
  State<ReleaseNotes> createState() => _ReleaseNotesState();
}

class _ReleaseNotesState extends State<ReleaseNotes> {
  bool expanded = false;
  late List<md.Element> lines;
  late List<md.Element> preview;

  @override
  void initState() {
    super.initState();
    _parse();
  }

  @override
  void didUpdateWidget(ReleaseNotes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.body != widget.body) _parse();
  }

  void _parse() {
    expanded = false;
    final blocks = md.Document(
      encodeHtml: false,
    ).parseLines(widget.body.split('\n')).whereType<md.Element>();
    lines = [
      for (final block in blocks)
        if (block.tag == 'ul' || block.tag == 'ol')
          ...?block.children?.whereType<md.Element>()
        else
          block,
    ];
    final bullets = lines.where((line) => line.tag == 'li').toList();
    final paragraphs = lines.where((line) => line.tag == 'p').toList();
    preview = bullets.isNotEmpty
        ? bullets
        : paragraphs.isNotEmpty
        ? paragraphs
        : lines;
  }

  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final canExpand = preview.length > 2 || preview.length < lines.length;
    final collapsed = canExpand && !expanded;
    InlineSpan span(md.Node node) {
      if (node is! md.Element) return TextSpan(text: node.textContent);
      return TextSpan(
        style: switch (node.tag) {
          'code' => type.metaMono.copyWith(backgroundColor: t.bgSubtle),
          'strong' => const TextStyle(fontWeight: FontWeight.w700),
          'em' => const TextStyle(fontStyle: FontStyle.italic),
          _ => null,
        },
        children: node.children?.map(span).toList(),
      );
    }

    Widget line(md.Element e) {
      final heading = e.tag.startsWith('h');
      return Padding(
        padding: EdgeInsets.only(top: heading ? 8 : 3),
        child: Text.rich(
          TextSpan(
            children: [
              if (e.tag == 'li')
                TextSpan(
                  text: '•  ',
                  style: TextStyle(color: t.semanticPositive),
                ),
              span(e),
            ],
          ),
          style: heading
              ? type.sectionHeading.copyWith(fontSize: 15)
              : type.uiLabel.copyWith(
                  fontSize: 13,
                  height: 1.48,
                  color: t.inkSecondary,
                ),
          maxLines: collapsed ? 2 : null,
          overflow: collapsed ? TextOverflow.ellipsis : TextOverflow.visible,
        ),
      );
    }

    if (preview.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final item in collapsed ? preview.take(2) : lines) line(item),
        if (canExpand)
          UpdateButton(
            textOnly: true,
            label: expanded ? '收起说明' : '展开完整说明 (${preview.length} 项)',
            icon: expanded ? FLucideIcons.chevronUp : FLucideIcons.chevronDown,
            onTap: () => setState(() => expanded = !expanded),
          ),
      ],
    );
  }
}
