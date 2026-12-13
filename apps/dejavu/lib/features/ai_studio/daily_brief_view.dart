import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

final RegExp _briefInlineTokenRegex = RegExp(r'\[(T\d+)(?:#(\d+)楼?)?\]');

/// Renders a v6.0 hybrid front-page [CatchupBriefEdition]:
/// 1. Pulse ("一句气象", Plan A)
/// 2. Follow strip ("追更条", Plan B — concise updates + quiet follows collapsed)
/// 3. Narrative Lead Stories ("跨帖短报 × 头条深读", Plan A + C)
/// 4. Single-line Quick Scan ("单行速览", Plan A)
/// 5. Serendipity ("破茧一隅", Plan A — anti-filter-bubble slot)
class DailyBriefEditionView extends StatelessWidget {
  const DailyBriefEditionView({
    required this.brief,
    required this.boardLabel,
    required this.onOpenThreadFloor,
    this.onPreviewFloor,
    super.key,
  });

  final CatchupBriefEdition brief;
  final String Function(String boardId) boardLabel;
  final void Function(
    String threadId,
    String title,
    String boardId,
    int? floor,
    String? postId,
  )
  onOpenThreadFloor;
  final Future<String?> Function(String threadId, int floor, String? postId)?
  onPreviewFloor;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Column(
      key: const Key('daily_brief_edition_view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 1. Pulse ("一句气象")
        if (brief.pulse.trim().isNotEmpty) ...<Widget>[
          Container(
            key: const Key('daily_brief_pulse'),
            padding: const EdgeInsets.only(left: 12, top: 3, bottom: 3),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: tokens.accentAi, width: 2.5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '✦ 本期气象',
                  style: type.metaMono.copyWith(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.accentAi,
                  ),
                ),
                const SizedBox(height: 3),
                _BriefCitedText(
                  text: brief.pulse,
                  baseStyle: type.readingBody.copyWith(
                    fontSize: 15,
                    height: 1.55,
                    color: tokens.inkPrimary,
                  ),
                  threadRefs: brief.threadRefs,
                  onOpenThreadFloor: onOpenThreadFloor,
                  onPreviewFloor: onPreviewFloor,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],

        // 2. Follow strip (Plan B concise updates + quiet follows)
        if (brief.followUpdates.isNotEmpty ||
            brief.quietFollowRefs.isNotEmpty) ...<Widget>[
          _BriefSectionRule(
            label:
                '你在追的 (${brief.followUpdates.length}${brief.quietFollowRefs.isNotEmpty ? ' · ${brief.quietFollowRefs.length}帖静默' : ''})',
          ),
          const SizedBox(height: 8),
          Material(
            key: const Key('daily_brief_follows'),
            color: tokens.bgSurface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
              side: BorderSide(color: tokens.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (
                  var i = 0;
                  i < brief.followUpdates.length;
                  i++
                ) ...<Widget>[
                  if (i > 0) Divider(height: 1, color: tokens.borderSubtle),
                  _buildFollowRow(tokens, type, brief.followUpdates[i]),
                ],
                if (brief.quietFollowRefs.isNotEmpty) ...<Widget>[
                  if (brief.followUpdates.isNotEmpty)
                    Divider(height: 1, color: tokens.borderSubtle),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          '暂无实质更新：',
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: tokens.inkMuted,
                          ),
                        ),
                        for (final q in brief.quietFollowRefs)
                          InkWell(
                            onTap: () => onOpenThreadFloor(
                              q.threadId,
                              q.title,
                              q.boardId,
                              null,
                              null,
                            ),
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 5,
                              ),
                              child: Text(
                                q.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.uiLabel.copyWith(
                                  fontSize: 12,
                                  color: tokens.inkSecondary,
                                  decoration: TextDecoration.underline,
                                  decorationColor: tokens.borderSubtle,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],

        // 3. Lead Stories (Plan A + C hybrid: cross-thread narrative + takeaway + sides + picks)
        if (brief.leadStories.isNotEmpty) ...<Widget>[
          _BriefSectionRule(label: '头条深读 · 跨帖聚合 (${brief.leadStories.length})'),
          const SizedBox(height: 8),
          for (var i = 0; i < brief.leadStories.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 10),
            _buildLeadStoryCard(tokens, type, brief.leadStories[i], i),
          ],
          const SizedBox(height: 16),
        ],

        // 4. Quick Scan (Plan A single-line telegraph)
        if (brief.quickScan.isNotEmpty) ...<Widget>[
          _BriefSectionRule(label: '速览电报 · 一行省流 (${brief.quickScan.length})'),
          const SizedBox(height: 8),
          Material(
            key: const Key('daily_brief_quick_scan'),
            color: tokens.bgSurface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
              side: BorderSide(color: tokens.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (var i = 0; i < brief.quickScan.length; i++) ...<Widget>[
                  if (i > 0) Divider(height: 1, color: tokens.borderSubtle),
                  _buildQuickScanRow(tokens, type, brief.quickScan[i]),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],

        // 5. Serendipity ("破茧一隅", Plan A)
        if (brief.serendipity.isNotEmpty) ...<Widget>[
          _BriefSectionRule(
            label: '破茧一隅 · 跳出惯性视野 (${brief.serendipity.length})',
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < brief.serendipity.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 9),
            _buildSerendipityCard(tokens, type, brief.serendipity[i]),
          ],
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _buildFollowRow(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    BriefFollowUpdate item,
  ) {
    return InkWell(
      key: Key('brief_follow_${item.threadId}'),
      onTap: () => onOpenThreadFloor(
        item.threadId,
        item.title,
        item.boardId,
        item.jumpFloor,
        item.jumpPostId,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: tokens.accentPrimarySoft,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              ),
              child: Text(
                '追更',
                style: type.metaMono.copyWith(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: tokens.accentPrimary,
                ),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.uiLabel.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  _BriefCitedText(
                    text: item.update,
                    baseStyle: type.uiLabel.copyWith(
                      fontSize: 12.8,
                      height: 1.48,
                      color: tokens.inkSecondary,
                    ),
                    threadRefs: brief.threadRefs,
                    onOpenThreadFloor: onOpenThreadFloor,
                    onPreviewFloor: onPreviewFloor,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '#${item.jumpFloor} ↗',
              style: type.metaMono.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: tokens.accentPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLeadStoryCard(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    BriefLeadStory story,
    int index,
  ) {
    return Container(
      key: Key('brief_lead_$index'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (story.kicker.isNotEmpty) ...<Widget>[
                      Text(
                        story.kicker,
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.accentAi,
                        ),
                      ),
                      const SizedBox(height: 2),
                    ],
                    Text(
                      story.headline,
                      style: type.feedTitle.copyWith(
                        fontSize: 16,
                        height: 1.35,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: tokens.accentAiSoft,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  border: Border.all(color: tokens.accentAiBorder),
                ),
                child: Text(
                  story.threadIds.length > 1
                      ? '${story.tag} · ${story.threadIds.length}帖'
                      : story.tag,
                  style: type.metaMono.copyWith(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.accentAi,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _BriefCitedText(
            text: story.prose,
            baseStyle: type.readingBody.copyWith(
              fontSize: 14.2,
              height: 1.65,
              color: tokens.inkPrimary,
            ),
            threadRefs: brief.threadRefs,
            onOpenThreadFloor: onOpenThreadFloor,
            onPreviewFloor: onPreviewFloor,
          ),
          if (story.takeaway.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: tokens.bgSubtle,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              ),
              child: Text(
                '要点：${story.takeaway}',
                style: type.uiLabel.copyWith(
                  fontSize: 12.8,
                  height: 1.48,
                  fontWeight: FontWeight.w500,
                  color: tokens.inkPrimary,
                ),
              ),
            ),
          ],
          if (story.sides.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tokens.bgSubtle,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                border: Border.all(color: tokens.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (var i = 0; i < story.sides.length; i++) ...<Widget>[
                    if (i > 0) ...<Widget>[
                      const SizedBox(height: 6),
                      Divider(height: 1, color: tokens.borderSubtle),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      story.sides[i].label,
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: tokens.accentAi,
                      ),
                    ),
                    const SizedBox(height: 2),
                    _BriefCitedText(
                      text: story.sides[i].view,
                      baseStyle: type.uiLabel.copyWith(
                        fontSize: 12.5,
                        height: 1.45,
                        color: tokens.inkSecondary,
                      ),
                      threadRefs: brief.threadRefs,
                      onOpenThreadFloor: onOpenThreadFloor,
                      onPreviewFloor: onPreviewFloor,
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (story.picks.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final pk in story.picks)
                  Material(
                    color: tokens.bgSubtle,
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rPill,
                      ),
                      side: BorderSide(color: tokens.borderSubtle),
                    ),
                    child: InkWell(
                      key: Key(
                        'brief_lead_pick_${pk.threadId}_${pk.jumpFloor}',
                      ),
                      onTap: () => onOpenThreadFloor(
                        pk.threadId,
                        pk.title,
                        pk.boardId,
                        pk.jumpFloor,
                        pk.jumpPostId,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                '${pk.label} · #${pk.jumpFloor}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.metaMono.copyWith(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.accentPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 3),
                            Icon(
                              FLucideIcons.arrowUpRight,
                              size: 11,
                              color: tokens.accentPrimary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildQuickScanRow(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    BriefQuickScanItem item,
  ) {
    return InkWell(
      key: Key('brief_quick_${item.threadId}'),
      onTap: () => onOpenThreadFloor(
        item.threadId,
        item.title,
        item.boardId,
        item.jumpFloor,
        item.jumpPostId,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1),
              decoration: BoxDecoration(
                color: tokens.bgSubtle,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                border: Border.all(color: tokens.borderSubtle),
              ),
              child: Text(
                item.tag,
                style: type.metaMono.copyWith(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkSecondary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _BriefCitedText(
                text: item.oneLiner,
                baseStyle: type.uiLabel.copyWith(
                  fontSize: 13,
                  height: 1.45,
                  color: tokens.inkPrimary,
                ),
                threadRefs: brief.threadRefs,
                onOpenThreadFloor: onOpenThreadFloor,
                onPreviewFloor: onPreviewFloor,
              ),
            ),
            const SizedBox(width: 6),
            Icon(FLucideIcons.chevronRight, size: 14, color: tokens.inkMuted),
          ],
        ),
      ),
    );
  }

  Widget _buildSerendipityCard(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    BriefSerendipityItem item,
  ) {
    return Material(
      color: tokens.bgSurface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        side: BorderSide(color: tokens.accentAiBorder),
      ),
      child: InkWell(
        key: Key('brief_serendipity_${item.threadId}'),
        onTap: () => onOpenThreadFloor(
          item.threadId,
          item.title,
          item.boardId,
          item.jumpFloor,
          item.jumpPostId,
        ),
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      item.title,
                      style: type.feedTitle.copyWith(
                        fontSize: 14.5,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.accentAiSoft,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                    ),
                    child: Text(
                      '破茧',
                      style: type.metaMono.copyWith(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: tokens.accentAi,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              _BriefCitedText(
                text: item.angle,
                baseStyle: type.uiLabel.copyWith(
                  fontSize: 13.2,
                  height: 1.5,
                  color: tokens.inkSecondary,
                ),
                threadRefs: brief.threadRefs,
                onOpenThreadFloor: onOpenThreadFloor,
                onPreviewFloor: onPreviewFloor,
              ),
              if (item.whyOutside.isNotEmpty) ...<Widget>[
                const SizedBox(height: 5),
                Text(
                  '✦ 出圈视角：${item.whyOutside}',
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: tokens.accentAi,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BriefSectionRule extends StatelessWidget {
  const _BriefSectionRule({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Row(
      children: <Widget>[
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: type.metaMono.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: tokens.inkSecondary,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: Divider(height: 1, color: tokens.borderSubtle)),
      ],
    );
  }
}

/// Renders brief prose replacing `[T3#12]` / `[T3]` tokens with compact
/// clickable community-voice floor chips.
class _BriefCitedText extends StatelessWidget {
  const _BriefCitedText({
    required this.text,
    required this.baseStyle,
    required this.threadRefs,
    required this.onOpenThreadFloor,
    this.onPreviewFloor,
  });

  final String text;
  final TextStyle baseStyle;
  final Map<String, BriefThreadRef> threadRefs;
  final void Function(
    String threadId,
    String title,
    String boardId,
    int? floor,
    String? postId,
  )
  onOpenThreadFloor;
  final Future<String?> Function(String threadId, int floor, String? postId)?
  onPreviewFloor;

  @override
  Widget build(BuildContext context) {
    final matches = _briefInlineTokenRegex.allMatches(text).toList();
    if (matches.isEmpty) {
      return Text(text, style: baseStyle);
    }

    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in matches) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start)));
      }
      final ref = m[1]!.toUpperCase();
      final floor = m[2] != null ? int.tryParse(m[2]!) : null;
      final meta = threadRefs[ref];
      if (meta == null) {
        spans.add(TextSpan(text: m[0]!));
      } else {
        final label = floor != null ? '#$floor' : ref;
        final pid = floor != null ? meta.postIdByFloor[floor] : null;
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: _BriefFloorChip(
                label: label,
                threadId: meta.threadId,
                floor: floor,
                postId: pid,
                onJump: () => onOpenThreadFloor(
                  meta.threadId,
                  meta.title,
                  meta.boardId,
                  floor,
                  pid,
                ),
                onPreview: floor != null ? onPreviewFloor : null,
              ),
            ),
          ),
        );
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return Text.rich(TextSpan(style: baseStyle, children: spans));
  }
}

class _BriefFloorChip extends StatelessWidget {
  const _BriefFloorChip({
    required this.label,
    required this.threadId,
    required this.floor,
    required this.postId,
    required this.onJump,
    this.onPreview,
  });

  final String label;
  final String threadId;
  final int? floor;
  final String? postId;
  final VoidCallback onJump;
  final Future<String?> Function(String threadId, int floor, String? postId)?
  onPreview;

  Future<void> _showPreview(BuildContext context) async {
    if (onPreview == null || floor == null) return;
    final previewText = await onPreview!(threadId, floor!, postId);
    if (!context.mounted) return;
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    await showEditorialAdaptiveSheet<void>(
      context: context,
      builder: (ctx, isDialog) => EditorialSheetContainer(
        isDialog: isDialog,
        title: '#$floor 原楼摘录',
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                previewText?.isNotEmpty == true
                    ? previewText!
                    : '原楼未缓存本地正文，点击下方直接前往阅读。',
                style: type.readingBody.copyWith(
                  fontSize: 14,
                  height: 1.6,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: EditorialButton(
                  label: '跳至 #$floor',
                  icon: FLucideIcons.arrowUpRight,
                  variant: EditorialButtonVariant.primary,
                  compact: true,
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    onJump();
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Material(
      color: tokens.accentPrimarySoft,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onJump,
        onLongPress: (onPreview != null && floor != null)
            ? () => unawaited(_showPreview(context))
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Text(
            label,
            style: type.metaMono.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: tokens.accentPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
