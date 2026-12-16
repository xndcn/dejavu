import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import 'daily_streaming.dart';
import 'daily_reading.dart';
import 'daily_window_catalog.dart';

final RegExp _briefInlineTokenRegex = RegExp(r'\[(T\d+|I\d+)(?:#(\d+)楼?)?\]');

/// Renders a v6.0 hybrid front-page [CatchupBriefEdition]:
/// 1. Pulse ("一句气象", Plan A)
/// 2. Follow strip ("追更条", Plan B — concise updates + quiet follows cleanly separated)
/// 3. Narrative Lead Stories ("跨帖短报 × 头条深读", Plan A + C, showing explicit source thread context)
/// 4. Single-line Quick Scan ("单行速览", Plan A)
/// 5. Serendipity ("破茧一隅", Plan A — anti-filter-bubble slot)
class DailyBriefEditionView extends StatelessWidget {
  const DailyBriefEditionView({
    required this.brief,
    this.edition,
    this.unfeaturedFresh = 0,
    this.onShowFresh,
    this.isStreaming = false,
    this.activeStreamingSection,
    required this.boardLabel,
    required this.onOpenThreadFloor,
    super.key,
  });

  final CatchupBriefEdition brief;
  final CatchupEdition? edition;

  void Function(String, String, String, int?, String?) _column(
    BuildContext context,
    String tid, {
    bool surprise = false,
    bool follow = false,
  }) {
    final reads = DailyReads.of(context);
    final issue = edition;
    if (isStreaming || issue == null || reads == null) return onOpenThreadFloor;
    return (target, title, board, floor, pid) {
      if (target != tid) {
        onOpenThreadFloor(target, title, board, floor, pid);
        return;
      }
      reads.open(
        DailyPeekContext.issue(
          issue,
          target,
          title,
          board,
          surprise: surprise,
          follow: follow,
        ),
        floor,
        pid,
      );
    };
  }

  final int unfeaturedFresh;
  final VoidCallback? onShowFresh;
  final bool isStreaming;
  final String? activeStreamingSection;
  bool _writing(String key) => isStreaming && activeStreamingSection == key;
  final String Function(String boardId) boardLabel;
  final void Function(
    String threadId,
    String title,
    String boardId,
    int? floor,
    String? postId,
  )
  onOpenThreadFloor;

  static String _shortTitle(String title, {int maxRunes = 14}) {
    final clean = title.replaceAll(RegExp(r'\s+'), ' ').trim();
    final runes = clean.runes.toList();
    if (runes.length <= maxRunes) return clean;
    return '${String.fromCharCodes(runes.take(maxRunes))}…';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final showFreshLink = unfeaturedFresh > 0 && onShowFresh != null;
    Widget band(String text, bool fresh) => ColoredBox(
      color: tokens.bgSubtle,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            SizedBox(height: 14, child: DailySpine(fresh)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: type.metaMono.copyWith(
                  fontWeight: FontWeight.w700,
                  color: fresh ? tokens.accentPrimary : tokens.inkSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Column(
      key: const Key('daily_brief_edition_view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 1. Pulse ("今日气象" for first edition of day, "本窗变化" for same-day delta editions)
        if (brief.pulse.trim().isNotEmpty) ...<Widget>[
          DailyInk(
            active: _writing('pulse'),
            child: Container(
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
                    brief.isDelta ? '✦ 本窗变化' : '✦ 今日气象',
                    style: type.metaMono.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: tokens.accentAi,
                    ),
                  ),
                  const SizedBox(height: 6),
                  _BriefCitedText(
                    text: brief.pulse,
                    caret: _writing('pulse'),
                    baseStyle: type.readingBody,
                    threadRefs: brief.threadRefs,
                    imageRefs: brief.imageRefs,
                    showThreadContext: brief.threadRefs.length > 1,
                    onOpenThreadFloor: onOpenThreadFloor,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
        ],

        // 2. Follow strip (Plan B concise updates + quiet follows)
        if (brief.followUpdates.isNotEmpty ||
            brief.quietFollowRefs.isNotEmpty) ...<Widget>[
          _BriefHeading(
            '你在追的',
            count: brief.followUpdates.length + brief.quietFollowRefs.length,
          ),
          DailyInk(
            active: _writing('follow_updates') || _writing('quiet_follows'),
            child: Material(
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
                    _buildFollowRow(
                      context,
                      tokens,
                      type,
                      brief.followUpdates[i],
                    ),
                  ],
                  if (brief.quietFollowRefs.isNotEmpty) ...<Widget>[
                    if (brief.followUpdates.isNotEmpty)
                      Divider(height: 1, color: tokens.borderSubtle),
                    Material(
                      key: const Key('daily_brief_quiet_follows'),
                      color: tokens.bgSubtle.withValues(alpha: 0.65),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Text(
                              '暂无实质更新 (${brief.quietFollowRefs.length})',
                              style: type.metaMono.copyWith(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: tokens.inkMuted,
                              ),
                            ),
                            const SizedBox(height: 6),
                            for (
                              var qi = 0;
                              qi < brief.quietFollowRefs.length;
                              qi++
                            ) ...<Widget>[
                              if (qi > 0)
                                Divider(
                                  height: 1,
                                  color: tokens.borderSubtle.withValues(
                                    alpha: 0.7,
                                  ),
                                ),
                              InkWell(
                                key: Key(
                                  'brief_quiet_follow_${brief.quietFollowRefs[qi].threadId}',
                                ),
                                onTap: () => onOpenThreadFloor(
                                  brief.quietFollowRefs[qi].threadId,
                                  brief.quietFollowRefs[qi].title,
                                  brief.quietFollowRefs[qi].boardId,
                                  null,
                                  null,
                                ),
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rXs,
                                ),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: 40,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      children: <Widget>[
                                        Container(
                                          width: 4,
                                          height: 4,
                                          decoration: BoxDecoration(
                                            color: tokens.inkMuted.withValues(
                                              alpha: 0.65,
                                            ),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            brief.quietFollowRefs[qi].title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: type.uiLabel.copyWith(
                                              fontSize: 12.5,
                                              height: 1.35,
                                              color: tokens.inkSecondary,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        if (DailyReads.caught(
                                          context,
                                          brief.quietFollowRefs[qi].threadId,
                                        ))
                                          const ReadCheck()
                                        else
                                          Icon(
                                            FLucideIcons.chevronRight,
                                            size: 13,
                                            color: tokens.inkMuted,
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],

        // 3. Lead Stories (Plan A + C hybrid: cross-thread narrative + takeaway + sides + picks)
        if (brief.leadStories.isNotEmpty) ...<Widget>[
          _BriefHeading('头条深读', count: brief.leadStories.length),
          for (var i = 0; i < brief.leadStories.length; i++) ...<Widget>[
            if (i > 0) Divider(height: 32, color: tokens.borderSubtle),
            DailyInk(
              active:
                  _writing('lead_stories') && i == brief.leadStories.length - 1,
              child: _buildLeadStoryCard(
                context,
                tokens,
                type,
                brief.leadStories[i],
                i,
              ),
            ),
          ],
          const SizedBox(height: 24),
        ],

        // 4. Both tracks share one section and a single card.
        if (brief.scanCount > 0) ...<Widget>[
          _BriefHeading('速览电报', count: brief.scanCount),
          DailyInk(
            active: _writing('quick_scan') || _writing('fresh_threads'),
            child: Material(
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
                  if (brief.freshThreads.isNotEmpty)
                    band('本窗新帖首发 (${brief.freshThreads.length})', true),
                  for (final item in brief.freshThreads) ...[
                    if (item != brief.freshThreads.first)
                      Divider(
                        height: 1,
                        indent: 31,
                        endIndent: 16,
                        color: tokens.borderSubtle,
                      ),
                    _buildFreshRow(context, type, item),
                  ],
                  if (brief.quickScan.isNotEmpty)
                    band('既有帖新回复 (${brief.quickScan.length})', false),
                  for (var i = 0; i < brief.quickScan.length; i++) ...<Widget>[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: 31,
                        endIndent: 16,
                        color: tokens.borderSubtle,
                      ),
                    _buildQuickScanRow(context, type, brief.quickScan[i]),
                  ],
                  if (showFreshLink)
                    _freshLink(tokens, type, standalone: false),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
        ] else if (showFreshLink) ...[
          _freshLink(tokens, type, standalone: true),
          const SizedBox(height: 24),
        ],

        // 5. Serendipity ("破茧一隅", Plan A)
        if (brief.serendipity.isNotEmpty) ...<Widget>[
          _BriefHeading('破茧一隅', count: brief.serendipity.length),
          for (var i = 0; i < brief.serendipity.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 9),
            DailyInk(
              active:
                  _writing('serendipity') && i == brief.serendipity.length - 1,
              child: _buildSerendipityCard(
                context,
                tokens,
                type,
                brief.serendipity[i],
              ),
            ),
          ],
          const SizedBox(height: 12),
        ],
        if (isStreaming) const DailyContinuation(),
        if (!isStreaming &&
            !showFreshLink &&
            brief.isDelta &&
            brief.followUpdates.isEmpty &&
            brief.quietFollowRefs.isEmpty &&
            brief.leadStories.isEmpty &&
            brief.scanCount == 0 &&
            brief.serendipity.isEmpty) ...<Widget>[
          Container(
            key: const Key('daily_brief_delta_quiet_note'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: tokens.bgSubtle,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Text(
              '本时段暂无新增头条或实质反转，已避开重复复述今日前期内容。',
              style: type.uiLabel.copyWith(
                fontSize: 12.5,
                color: tokens.inkMuted,
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _freshLink(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required bool standalone,
  }) {
    final label = type.uiLabel.copyWith(fontSize: 12);
    final link = InkWell(
      onTap: onShowFresh,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            if (standalone) ...[
              const DailySpine(true),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final compact =
                      box.maxWidth <
                      MediaQuery.textScalerOf(context).scale(12) * 16;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 5,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Text(
                        compact
                            ? '本窗还有 $unfeaturedFresh 篇新帖未入选'
                            : '还有 $unfeaturedFresh 篇本窗新发表未入选简报',
                        style: label.copyWith(color: tokens.inkSecondary),
                      ),
                      Text(
                        '切至「窗内全貌」查看 →',
                        style: label.copyWith(color: tokens.accentPrimary),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    final border = BorderSide(color: tokens.borderSubtle);
    if (!standalone) {
      return Ink(
        decoration: BoxDecoration(
          color: tokens.bgSubtle,
          border: Border(top: border),
        ),
        child: link,
      );
    }
    return Material(
      key: const Key('daily_brief_fresh_link'),
      color: tokens.bgSurface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        side: border,
      ),
      child: link,
    );
  }

  Widget _buildFollowRow(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type,
    BriefFollowUpdate item,
  ) {
    final read = DailyReads.caught(context, item.threadId);
    final row = InkWell(
      key: Key('brief_follow_${item.threadId}'),
      onTap: () => _column(context, item.threadId, follow: true)(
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
                      fontWeight: read ? FontWeight.w500 : FontWeight.w600,
                      color: read ? tokens.inkSecondary : tokens.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  _BriefCitedText(
                    text: item.update,
                    baseStyle: type.uiLabel.copyWith(
                      fontSize: 12.8,
                      height: 1.48,
                      color: read ? tokens.inkMuted : tokens.inkSecondary,
                    ),
                    threadRefs: brief.threadRefs,
                    imageRefs: brief.imageRefs,
                    onOpenThreadFloor: _column(
                      context,
                      item.threadId,
                      follow: true,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '#${item.jumpFloor}',
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: tokens.accentPrimary,
                  ),
                ),
                const SizedBox(width: 3),
                if (read)
                  const ReadCheck()
                else
                  Icon(FLucideIcons.eye, size: 12, color: tokens.accentPrimary),
              ],
            ),
          ],
        ),
      ),
    );
    if (isStreaming || DailyReads.of(context) == null) return row;
    return DailyFollowActions(item: item, child: row);
  }

  Widget _buildLeadStoryCard(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type,
    BriefLeadStory story,
    int index,
  ) {
    final isMultiThread =
        story.threadIds.length > 1 || story.threadRefs.length > 1;
    final seenSourceIds = <String>{};
    final sourceRefs = <BriefThreadRef>[
      for (final ref in story.threadRefs)
        if (brief.threadRefs[ref] case final m?
            when seenSourceIds.add(m.threadId))
          m,
      for (final tid in story.threadIds)
        for (final m in brief.threadRefs.values)
          if (m.threadId == tid && seenSourceIds.add(m.threadId)) m,
    ];
    final ids = DailyReads.of(context)?.read ?? const <String>{};
    final allRead =
        sourceRefs.isNotEmpty &&
        sourceRefs.every((r) => ids.contains(r.threadId)) &&
        story.threadIds.every(ids.contains) &&
        story.threadRefs.every(brief.threadRefs.containsKey);
    return Column(
      key: Key('brief_lead_$index'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              (index + 1).toString().padLeft(2, '0'),
              style: type.masthead.copyWith(
                fontSize: 22,
                color: tokens.inkMuted,
              ),
            ),
            if (story.kicker.isNotEmpty)
              Text(
                story.kicker,
                style: type.metaMono.copyWith(
                  fontWeight: FontWeight.w700,
                  color: tokens.accentAi,
                ),
              ),
            if (isMultiThread ||
                story.tag.isNotEmpty && story.tag != story.kicker)
              Text(
                [
                  if (story.tag.isNotEmpty && story.tag != story.kicker)
                    story.tag,
                  if (isMultiThread)
                    '${story.threadIds.length > 1 ? story.threadIds.length : story.threadRefs.length}帖',
                ].join(' · '),
                style: type.metaMono.copyWith(color: tokens.inkSecondary),
              ),
            if (story.isUpdate)
              DailyStamp(
                '续报',
                key: Key('brief_lead_update_badge_$index'),
                emphasis: false,
              ),
            if (sourceRefs.any((r) => r.isNewInWindow))
              DailyStamp('本窗新发', muted: allRead, emphasis: !allRead)
            else if (!story.isUpdate &&
                sourceRefs.isNotEmpty &&
                sourceRefs.every((r) => r.createdDateKey != null))
              const DailyStamp('旧帖续议', emphasis: false, muted: true),
          ],
        ),
        const SizedBox(height: 4),
        _BriefCitedText(
          text: story.headline,
          threadRefs: brief.threadRefs,
          imageRefs: brief.imageRefs,
          onOpenThreadFloor: onOpenThreadFloor,
          baseStyle: allRead
              ? type.threadHeroTitle.copyWith(color: tokens.inkSecondary)
              : type.threadHeroTitle,
        ),
        if (sourceRefs.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 5,
            children: <Widget>[
              for (final src in sourceRefs)
                Material(
                  color: tokens.bgSurface,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    side: BorderSide(color: tokens.borderSubtle),
                  ),
                  child: InkWell(
                    key: Key('brief_lead_source_${index}_${src.threadId}'),
                    onTap: () => _column(context, src.threadId)(
                      src.threadId,
                      src.title,
                      src.boardId,
                      null,
                      null,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 40),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            if (ids.contains(src.threadId)) ...[
                              const ReadCheck(),
                              const SizedBox(width: 4),
                            ],
                            Text(
                              ids.contains(src.threadId)
                                  ? src.ref
                                  : '¶ ${src.ref}',
                              style: type.metaMono.copyWith(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: ids.contains(src.threadId)
                                    ? tokens.inkMuted
                                    : tokens.accentPrimary,
                              ),
                            ),
                            const SizedBox(width: 5),
                            if (src.isNewInWindow ||
                                src.windowReplies != null) ...[
                              if (src.isNewInWindow)
                                DailyStamp(
                                  '新发',
                                  muted: ids.contains(src.threadId),
                                  emphasis: !ids.contains(src.threadId),
                                )
                              else
                                Text(
                                  '+${src.windowReplies}回',
                                  style: type.metaMono.copyWith(
                                    fontSize: 10,
                                    color: tokens.inkSecondary,
                                  ),
                                ),
                              const SizedBox(width: 5),
                            ],
                            Flexible(
                              child: Text(
                                src.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.uiLabel.copyWith(
                                  fontSize: 11.5,
                                  color: ids.contains(src.threadId)
                                      ? tokens.inkMuted
                                      : tokens.inkSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        _BriefCitedText(
          text: story.prose,
          caret:
              _writing('lead_stories') &&
              index == brief.leadStories.length - 1 &&
              story.prose.isNotEmpty &&
              story.takeaway.isEmpty &&
              story.sides.isEmpty &&
              story.picks.isEmpty,
          baseStyle: type.readingBody,
          threadRefs: brief.threadRefs,
          imageRefs: brief.imageRefs,
          showThreadContext: isMultiThread,
          onOpenThreadFloor: onOpenThreadFloor,
        ),
        if (story.takeaway.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 3, right: 12),
                child: Text(
                  '要点',
                  style: type.metaMono.copyWith(
                    color: tokens.accentAi,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Expanded(
                child: _BriefCitedText(
                  text: story.takeaway,
                  threadRefs: brief.threadRefs,
                  imageRefs: brief.imageRefs,
                  onOpenThreadFloor: onOpenThreadFloor,
                  baseStyle: type.uiLabel.copyWith(
                    fontSize: 14,
                    height: 1.58,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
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
                    imageRefs: brief.imageRefs,
                    showThreadContext: isMultiThread,
                    onOpenThreadFloor: onOpenThreadFloor,
                  ),
                ],
              ],
            ),
          ),
        ],
        if (story.picks.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (var pi = 0; pi < story.picks.length; pi++) ...<Widget>[
                if (pi > 0) const SizedBox(height: 6),
                () {
                  final pk = story.picks[pi];
                  final read = ids.contains(pk.threadId);
                  final showDistinctTitle =
                      pk.title.trim().isNotEmpty &&
                      pk.title.trim() != pk.label.trim();
                  return Material(
                    color: tokens.bgSurface,
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                      side: BorderSide(color: tokens.borderSubtle),
                    ),
                    child: InkWell(
                      key: Key(
                        'brief_lead_pick_${pk.threadId}_${pk.jumpFloor}',
                      ),
                      onTap: () => _column(context, pk.threadId)(
                        pk.threadId,
                        pk.title,
                        pk.boardId,
                        pk.jumpFloor,
                        pk.jumpPostId,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: <Widget>[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5.5,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: read
                                    ? tokens.bgSubtle
                                    : tokens.accentPrimarySoft,
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rXs,
                                ),
                              ),
                              child: Text(
                                '${pk.ref} #${pk.jumpFloor}',
                                style: type.metaMono.copyWith(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: read
                                      ? tokens.inkMuted
                                      : tokens.accentPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    pk.title.trim().isNotEmpty
                                        ? pk.title
                                        : pk.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: type.uiLabel.copyWith(
                                      fontSize: 13,
                                      fontWeight: read
                                          ? FontWeight.w500
                                          : FontWeight.w600,
                                      color: read
                                          ? tokens.inkSecondary
                                          : tokens.inkPrimary,
                                    ),
                                  ),
                                  if (showDistinctTitle &&
                                      pk.label.trim().isNotEmpty) ...<Widget>[
                                    const SizedBox(height: 1),
                                    Text(
                                      pk.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: type.metaMono.copyWith(
                                        fontSize: 10.5,
                                        color: tokens.inkMuted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (read)
                              const ReadCheck()
                            else
                              Icon(
                                FLucideIcons.eye,
                                size: 13,
                                color: tokens.accentPrimary,
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                }(),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _sourceRows(BuildContext context, BriefShortSources item) {
    final type = DejavuTypography.of(context);
    final tokens = DejavuThemeTokens.of(context);
    return Column(
      children: [
        for (final p in item.sources)
          InkWell(
            key: Key('brief_short_${item.ref}_${p.ref}'),
            onTap: () => _column(
              context,
              p.threadId,
              surprise: item is BriefSerendipityItem,
            )(p.threadId, p.title, p.boardId, p.jumpFloor, p.jumpPostId),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                children: [
                  Text(
                    '${p.ref} #${p.jumpFloor}',
                    style: type.metaMono.copyWith(
                      color: DailyReads.caught(context, p.threadId)
                          ? tokens.inkMuted
                          : tokens.accentPrimary,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      p.title,
                      style: type.uiLabel.copyWith(
                        color: DailyReads.caught(context, p.threadId)
                            ? tokens.inkMuted
                            : tokens.inkSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  DailyReadSlot(DailyReads.caught(context, p.threadId)),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildFreshRow(
    BuildContext context,
    DejavuTypography type,
    BriefFreshThreadItem item,
  ) {
    final grouped = item.related.isNotEmpty;
    final read = item.threadIds.every((id) => DailyReads.caught(context, id));
    final tokens = DejavuThemeTokens.of(context);
    final source = brief.threadRefs[item.ref];
    final time = source?.lastPostAtMs;
    final info = [
      if (time != null && time > 0)
        item.replyCount == 0
            ? dailyHourMinute(time)
            : '最后活跃 ${dailyHourMinute(time)}',
      if (source?.authorName?.isNotEmpty == true) source!.authorName!,
    ].join(' · ');
    return _scanRow(
      read: read,
      key: Key('brief_fresh_${item.threadId}'),
      fresh: true,
      open: () => _column(context, item.threadId)(
        item.threadId,
        item.title,
        item.boardId,
        item.jumpFloor,
        item.jumpPostId,
      ),
      children: [
        if (grouped)
          Align(
            alignment: Alignment.centerLeft,
            child: DailyStamp(
              '${item.tag} · ${item.threadIds.length}帖',
              muted: read,
              emphasis: !read,
            ),
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: DailyStamp(
                            item.tag,
                            muted: read,
                            emphasis: !read,
                          ),
                        ),
                      ),
                      TextSpan(text: item.title),
                    ],
                  ),
                  style: read
                      ? type.feedTitle.copyWith(
                          color: tokens.inkSecondary,
                          fontWeight: FontWeight.w500,
                        )
                      : type.feedTitle,
                ),
              ),
              const SizedBox(width: 8),
              DailyReplyBadge(item.replyCount, read: read),
            ],
          ),
        const SizedBox(height: 6),
        _BriefCitedText(
          text: item.gist,
          showThreadContext: grouped,
          caret: _writing('fresh_threads') && item == brief.freshThreads.last,
          baseStyle: read
              ? type.quoteBody.copyWith(color: tokens.inkSecondary)
              : type.quoteBody,
          threadRefs: brief.threadRefs,
          imageRefs: brief.imageRefs,
          onOpenThreadFloor: _column(context, item.threadId),
        ),
        if (grouped)
          _sourceRows(context, item)
        else if (info.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            info,
            style: type.metaMono.copyWith(color: tokens.inkMuted, fontSize: 11),
          ),
        ],
      ],
    );
  }

  Widget _buildQuickScanRow(
    BuildContext context,
    DejavuTypography type,
    BriefQuickScanItem item,
  ) {
    final source = brief.threadRefs[item.ref];
    final info = [
      if (source?.createdDateKey != null) source!.createdDateKey!,
      if (source?.windowReplies != null) '本窗 +${source!.windowReplies} 回',
    ].join(' · ');
    final read = DailyReads.caught(context, item.threadId);
    final tokens = DejavuThemeTokens.of(context);
    return _scanRow(
      read: read,
      key: Key('brief_quick_${item.threadId}'),
      fresh: false,
      open: () => _column(context, item.threadId)(
        item.threadId,
        item.title,
        item.boardId,
        item.jumpFloor,
        item.jumpPostId,
      ),
      children: [
        _BriefCitedText(
          text: item.oneLiner,
          caret: _writing('quick_scan') && item == brief.quickScan.last,
          baseStyle: type.readingBody.copyWith(
            fontSize: 14.5,
            color: read ? tokens.inkSecondary : null,
            fontWeight: read ? FontWeight.w500 : null,
          ),
          threadRefs: brief.threadRefs,
          imageRefs: brief.imageRefs,
          onOpenThreadFloor: _column(context, item.threadId),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (item.tag.isNotEmpty)
                    DailyStamp(item.tag, emphasis: false, muted: read),
                  if (info.isNotEmpty)
                    Text(
                      info,
                      style: read
                          ? type.metaMono.copyWith(color: tokens.inkMuted)
                          : type.metaMono,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 5),
            DailyReadSlot(read),
          ],
        ),
      ],
    );
  }

  Widget _scanRow({
    required bool read,
    required Key key,
    required bool fresh,
    required VoidCallback open,
    required List<Widget> children,
  }) {
    return InkWell(
      key: key,
      onTap: open,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DailySpine(fresh, read: read),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSerendipityCard(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type,
    BriefSerendipityItem item,
  ) {
    final grouped = item.related.isNotEmpty;
    final read = item.threadIds.every((id) => DailyReads.caught(context, id));
    final target = DailyPeekContext(
      item.threadId,
      item.title,
      item.boardId,
      origin: ReadOrigin.dailySerendipity,
      topic: item.topic,
    );
    final interactive = !isStreaming && DailyReads.of(context) != null;
    Widget surface({required Widget child}) => interactive
        ? SerendipityPaper(item.threadId, child: child)
        : Material(
            color: tokens.bgSurface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
              side: BorderSide(color: tokens.accentAiBorder),
            ),
            child: child,
          );
    return surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: Key('brief_serendipity_${item.threadId}'),
            onTap: () => _column(context, item.threadId, surprise: true)(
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
                  if (brief.threadRefs[item.ref] case final source?
                      when !grouped && source.isNewInWindow) ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: DailyStamp(
                        source.totalReplies == null
                            ? '新发'
                            : '新发 · ${source.totalReplies}回',
                        muted: read,
                        emphasis: !read,
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          grouped ? item.topic : item.title,
                          style: type.feedTitle.copyWith(
                            fontSize: 14.5,
                            fontWeight: read
                                ? FontWeight.w500
                                : FontWeight.w600,
                            color: read
                                ? tokens.inkSecondary
                                : tokens.inkPrimary,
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
                          grouped ? '破茧 · ${item.threadIds.length}帖' : '破茧',
                          style: type.metaMono.copyWith(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: tokens.accentAi,
                          ),
                        ),
                      ),
                      if (!grouped) ...[
                        const SizedBox(width: 5),
                        DailyReadSlot(read),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  _BriefCitedText(
                    text: item.angle,
                    showThreadContext: grouped,
                    baseStyle: type.uiLabel.copyWith(
                      fontSize: 13.2,
                      height: 1.5,
                      color: tokens.inkSecondary,
                    ),
                    threadRefs: brief.threadRefs,
                    imageRefs: brief.imageRefs,
                    onOpenThreadFloor: _column(
                      context,
                      item.threadId,
                      surprise: true,
                    ),
                  ),
                  if (grouped) _sourceRows(context, item),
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
          if (interactive) EditorialSerendipityFootBar(target),
        ],
      ),
    );
  }
}

// A WidgetSpan is an independent line-break opportunity. Keep closing
// punctuation with the citation so it cannot start the following line.
final _closingPunctuation = RegExp(r'[，。！？、；：）》」』】…,.!?]{1,2}');

/// Renders thread, floor and inspected image references as clickable chips.
class _BriefCitedText extends StatelessWidget {
  const _BriefCitedText({
    required this.text,
    required this.baseStyle,
    required this.threadRefs,
    this.imageRefs = const <String, AiCitationSource>{},
    required this.onOpenThreadFloor,
    this.showThreadContext = false,
    this.caret = false,
  });

  final String text;
  final TextStyle baseStyle;
  final Map<String, BriefThreadRef> threadRefs;
  final Map<String, AiCitationSource> imageRefs;
  final bool showThreadContext;
  final bool caret;
  final void Function(
    String threadId,
    String title,
    String boardId,
    int? floor,
    String? postId,
  )
  onOpenThreadFloor;

  @override
  Widget build(BuildContext context) {
    final text = stripTrailingIncompleteCitation(this.text);
    final matches = _briefInlineTokenRegex.allMatches(text).toList();
    if (matches.isEmpty && !caret) {
      return Text(text, style: baseStyle);
    }

    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in matches) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start)));
      }
      final ref = m[1]!.toUpperCase();
      final chip = ref.startsWith('I')
          ? _imageChip(context, ref)
          : _threadChip(context, ref, int.tryParse(m[2] ?? ''));
      cursor = m.end;
      if (chip == null) continue;
      final suffix = _closingPunctuation.matchAsPrefix(text, cursor);
      if (suffix != null) cursor = suffix.end;
      final padded = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: chip,
      );
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: suffix == null
              ? padded
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: padded),
                    Text(suffix[0]!, style: baseStyle),
                  ],
                ),
        ),
      );
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    if (caret) spans.add(dailyCaret);
    return Text.rich(TextSpan(style: baseStyle, children: spans));
  }

  AiCitationChip? _imageChip(BuildContext context, String ref) {
    final img = imageRefs[ref];
    if (img == null || img.threadId == null || img.threadId!.isEmpty) {
      return null;
    }
    final thread = threadRefs.values
        .where((t) => t.threadId == img.threadId)
        .firstOrNull;
    final floor = img.floor;
    final imageLabel = img.label.trim();
    final hasFloorInLabel =
        floor != null && RegExp('#$floor(?![0-9])').hasMatch(imageLabel);
    final contextLabel = imageLabel.isNotEmpty
        ? imageLabel
        : (img.imageIndex != null ? '图${img.imageIndex}' : null);
    final code = floor != null && !hasFloorInLabel ? '$ref·#$floor' : ref;
    return AiCitationChip(
      label: ref,
      voice: EditorialCitationVoice.thread,
      code: code,
      contextLabel: contextLabel,
      previewTooltip:
          '${thread?.title ?? img.title}${floor != null ? ' · #$floor' : ''}（点击查看原楼配图）',
      muted: DailyReads.caught(context, img.threadId!),
      onTap: () => onOpenThreadFloor(
        img.threadId!,
        thread?.title ?? img.title,
        thread?.boardId ?? '',
        floor,
        img.postId,
      ),
    );
  }

  AiCitationChip? _threadChip(BuildContext context, String ref, int? floor) {
    final meta = threadRefs[ref];
    if (meta == null) return null;
    final code = floor != null ? '$ref#$floor' : '¶ $ref';
    return AiCitationChip(
      label: floor != null ? '#$floor' : ref,
      voice: EditorialCitationVoice.thread,
      code: showThreadContext || floor == null ? code : '#$floor',
      contextLabel: showThreadContext
          ? DailyBriefEditionView._shortTitle(meta.title, maxRunes: 10)
          : null,
      previewTooltip: floor != null
          ? '${meta.title} · #$floor（点击速览）'
          : '${meta.title}（点击速览）',
      muted: DailyReads.caught(context, meta.threadId),
      onTap: () => onOpenThreadFloor(
        meta.threadId,
        meta.title,
        meta.boardId,
        floor,
        floor == null ? null : meta.postIdByFloor[floor],
      ),
    );
  }
}

class _BriefHeading extends StatelessWidget {
  const _BriefHeading(this.title, {required this.count});
  final String title;
  final int count;
  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            Text(title, style: type.sectionHeading),
            if (count > 0) ...[
              const SizedBox(width: 8),
              Text(
                '$count',
                style: type.metaMono.copyWith(color: tokens.inkSecondary),
              ),
            ],
            const SizedBox(width: 12),
            Expanded(child: Divider(height: 1, color: tokens.borderStrong)),
          ],
        ),
      ),
    );
  }
}
