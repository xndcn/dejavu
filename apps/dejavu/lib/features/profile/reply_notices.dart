import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

String noticeDay(ThreadNotice item, DateTime today) {
  final ms = item.postedAtMs;
  if (ms == null) return '日期未知';
  final at = DateTime.fromMillisecondsSinceEpoch(ms);
  if (DateUtils.isSameDay(at, today)) return '今天';
  if (DateUtils.isSameDay(
    at,
    DateTime(today.year, today.month, today.day - 1),
  )) {
    return '昨天';
  }
  final year = at.year == today.year ? '' : '${at.year} 年 ';
  return '$year${at.month} 月 ${at.day} 日';
}

String _clock(ThreadNotice item) {
  final ms = item.postedAtMs;
  if (ms == null) return item.time;
  final at = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
}

class ReplyTopicRow extends StatelessWidget {
  const ReplyTopicRow({
    super.key,
    required this.group,
    required this.selected,
    required this.split,
    required this.privacy,
    required this.direct,
    required this.onTap,
  });
  final NoticeGroup group;
  final bool selected, split, privacy, direct;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = DejavuThemeTokens.of(context);
    final t = DejavuTypography.of(context);
    final fresh = group.unread > 0;
    final expanded = selected && !split;
    final authors = group.preview
        .map((e) => e.notice.author)
        .where((s) => s.isNotEmpty)
        .toSet();
    final names = privacy ? '关注的主题' : authors.join('、');
    final clock = _clock(group.latest);
    final label = fresh
        ? '${group.unread} 未读'
        : group.total > 1
        ? '${group.total} 条'
        : '';
    final badge = Text(
      label,
      style: t.metaMono.copyWith(
        fontSize: 11.5,
        color: fresh ? c.accentPrimary : c.inkMuted,
        fontWeight: fresh ? FontWeight.w600 : FontWeight.w400,
      ),
    );
    final arrow = Icon(
      direct
          ? FLucideIcons.arrowUpRight
          : expanded
          ? FLucideIcons.chevronUp
          : FLucideIcons.chevronDown,
      size: 15,
      color: c.inkMuted,
    );
    return Semantics(
      button: true,
      selected: split && selected,
      expanded: split || direct ? null : expanded,
      hint: direct
          ? '打开原帖'
          : split
          ? '查看主题回复'
          : expanded
          ? '收起回复'
          : '展开回复',
      child: Material(
        color: selected ? c.bgSubtle : c.bgSurface,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: BoxConstraints(minHeight: expanded ? 54 : 74),
            padding: const EdgeInsets.fromLTRB(6, 13, 14, 13),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: c.borderSubtle),
                right: BorderSide(
                  color: split && selected
                      ? c.accentPrimary
                      : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            child: Row(
              crossAxisAlignment: split
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [
                Container(
                  width: 3,
                  height: 24,
                  color: fresh ? c.accentPrimary : Colors.transparent,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        group.latest.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.feedTitle.copyWith(
                          fontWeight: fresh || selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                      if (!expanded) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                names,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.uiLabel.copyWith(
                                  fontSize: 12,
                                  color: fresh ? c.inkSecondary : c.inkMuted,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ),
                            if (clock.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 95),
                                child: Text(
                                  clock,
                                  textAlign: TextAlign.end,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.metaMono.copyWith(
                                    fontSize: 11,
                                    color: fresh ? c.accentPrimary : c.inkMuted,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                if (label.isNotEmpty || !split) ...[
                  const SizedBox(width: 9),
                  if (expanded)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (label.isNotEmpty) badge,
                        const SizedBox(width: 6),
                        arrow,
                      ],
                    )
                  else
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (label.isNotEmpty) badge,
                        if (!split) ...[const SizedBox(height: 6), arrow],
                      ],
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ReplyDayHeader extends StatelessWidget {
  const ReplyDayHeader(this.label, {super.key, this.count});
  final String label;
  final int? count;
  @override
  Widget build(BuildContext context) {
    final c = DejavuThemeTokens.of(context);
    final style = DejavuTypography.of(
      context,
    ).metaMono.copyWith(fontSize: 11, color: c.inkMuted);
    return Container(
      padding: EdgeInsets.symmetric(
        vertical: 7,
        horizontal: count == null ? 0 : 18,
      ),
      decoration: BoxDecoration(
        color: c.bgCanvas,
        border: count == null
            ? null
            : Border(bottom: BorderSide(color: c.borderSubtle)),
      ),
      child: Row(
        children: [
          Text(label, style: style.copyWith(color: c.inkSecondary)),
          const SizedBox(width: 12),
          if (count == null)
            Expanded(child: Divider(height: 1, color: c.borderSubtle))
          else ...[
            Expanded(
              child: Text('$count 个主题', textAlign: TextAlign.end, style: style),
            ),
          ],
        ],
      ),
    );
  }
}

class ReplyTimelineEntry extends StatelessWidget {
  const ReplyTimelineEntry({
    super.key,
    required this.entry,
    required this.split,
    required this.privacy,
    required this.first,
    required this.last,
    required this.onOpen,
    this.shortDay,
    this.compact = false,
  });
  final NoticeEntry entry;
  final bool split, privacy, first, last, compact;
  final String? shortDay;
  final ValueChanged<ThreadNotice> onOpen;

  @override
  Widget build(BuildContext context) {
    final n = entry.notice;
    final c = DejavuThemeTokens.of(context);
    final t = DejavuTypography.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final large = scale >= 1.3;
    final meta = t.metaMono.copyWith(
      fontSize: split ? 11.8 : 11,
      color: c.inkMuted,
    );
    final author = privacy || n.author.isEmpty ? '回复' : n.author;
    final hasText = !privacy && entry.excerpt.isNotEmpty;
    final tag = privacy
        ? ''
        : entry.floor != null
        ? '#${entry.floor}'
        : n.postId == null
        ? '主题首页'
        : hasText
        ? ''
        : '仅提醒';
    final timeWidth = (split ? 46.0 : 39.0) * scale.clamp(1.0, 1.6);
    final track = split ? 30.0 : 13.0;
    final gap = split ? 13.0 : 8.0;
    final top = split ? 16.0 : 12.0;
    final center = top + 10 * scale;
    final radius = split && !privacy ? 15.0 : 3.5;
    final x = timeWidth + gap + (track - 1) / 2;
    return Semantics(
      button: true,
      label: n.isNew ? '新回复' : null,
      hint: n.postId == null ? '查看主题' : '定位回复',
      child: InkWell(
        onTap: () => onOpen(n),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (!first)
              Positioned(
                left: x,
                top: 0,
                height: center - radius,
                child: ColoredBox(
                  color: c.borderSubtle,
                  child: const SizedBox(width: 1),
                ),
              ),
            if (!last)
              Positioned(
                left: x,
                top: center + radius,
                bottom: 0,
                child: ColoredBox(
                  color: c.borderSubtle,
                  child: const SizedBox(width: 1),
                ),
              ),
            if (split && n.isNew)
              Positioned(
                left: -14,
                top: center - 10,
                child: Container(width: 3, height: 20, color: c.accentPrimary),
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: timeWidth,
                    child: Padding(
                      padding: EdgeInsets.only(
                        top: shortDay == null ? top + 2 : 6,
                        bottom: 6,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (shortDay != null)
                            Text(
                              shortDay!,
                              style: meta.copyWith(fontSize: 10),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          Text(
                            _clock(n),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: meta.copyWith(
                              color: n.isNew ? c.accentPrimary : c.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(width: gap),
                  SizedBox(
                    width: track,
                    child: Padding(
                      padding: EdgeInsets.only(top: center - radius),
                      child: Center(
                        child: split && !privacy
                            ? MonogramAvatar(
                                name: author,
                                seed: author,
                                size: 30,
                              )
                            : Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: n.isNew ? c.accentPrimary : c.bgCanvas,
                                  border: Border.all(
                                    color: n.isNew
                                        ? c.accentPrimary
                                        : c.inkMuted,
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ),
                  SizedBox(width: gap),
                  Expanded(
                    child: Container(
                      padding: EdgeInsets.symmetric(vertical: top),
                      decoration: last
                          ? null
                          : BoxDecoration(
                              border: Border(
                                bottom: BorderSide(color: c.borderSubtle),
                              ),
                            ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  author,
                                  style: t.uiLabel.copyWith(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (tag.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Text(tag, style: meta),
                              ],
                            ],
                          ),
                          if (hasText) ...[
                            const SizedBox(height: 4),
                            Text(
                              entry.excerpt,
                              style: t.readingBody.copyWith(
                                fontSize: split ? 14.2 : 13.2,
                                color: c.inkSecondary,
                                height: 1.72,
                              ),
                              maxLines: large && compact
                                  ? 1
                                  : split
                                  ? 3
                                  : 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  SizedBox(width: gap),
                  Padding(
                    padding: EdgeInsets.only(top: top + 2),
                    child: Icon(
                      FLucideIcons.arrowUpRight,
                      size: 15,
                      color: c.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ReplyPreview extends StatelessWidget {
  const ReplyPreview({
    super.key,
    required this.group,
    required this.split,
    required this.privacy,
    required this.onlyNew,
    required this.onOpen,
    required this.onTopic,
    required this.onHistory,
  });
  final NoticeGroup group;
  final bool split, privacy, onlyNew;
  final ValueChanged<ThreadNotice> onOpen;
  final VoidCallback onTopic;
  final ValueChanged<NoticeFilter> onHistory;

  @override
  Widget build(BuildContext context) {
    final c = DejavuThemeTokens.of(context);
    final t = DejavuTypography.of(context);
    final limit = MediaQuery.textScalerOf(context).scale(14) >= 18.2 ? 1 : 2;
    final fresh = group.unread > 0;
    final items = group.preview
        .take(
          fresh
              ? limit
              : group.total > limit
              ? 1
              : limit,
        )
        .toList();
    final now = DateTime.now();
    final days = items.map((e) => noticeDay(e.notice, now)).toList();
    final headingDay = noticeDay(group.latest, now);
    Widget more(NoticeFilter filter, String label, IconData icon) {
      final ink = filter == NoticeFilter.unread
          ? c.accentPrimary
          : c.inkSecondary;
      return InkWell(
        key: ValueKey('notice-more-${filter.name}'),
        onTap: () => onHistory(filter),
        child: Container(
          constraints: const BoxConstraints(minHeight: 46),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.borderSubtle)),
          ),
          child: Row(
            children: [
              Icon(icon, size: 15, color: ink),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  style: t.uiLabel.copyWith(color: ink, fontSize: 12.8),
                ),
              ),
              Icon(FLucideIcons.chevronRight, size: 15, color: ink),
            ],
          ),
        ),
      );
    }

    return Material(
      color: c.bgCanvas,
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: split ? 28 : 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (split) ...[
                  const SizedBox(height: 17),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(FLucideIcons.reply, size: 16, color: c.inkMuted),
                          const SizedBox(width: 10),
                          Text(
                            '回复记录',
                            style: t.uiLabel.copyWith(
                              color: c.inkMuted,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            fresh ? '${group.unread} 条未读' : '全部已读',
                            style: t.uiLabel.copyWith(
                              color: fresh ? c.accentPrimary : c.inkMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                      OpenNoticeTopic(onTap: onTopic),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    group.latest.title,
                    style: t.sectionHeading.copyWith(
                      fontSize: 22,
                      height: 1.44,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const EditorialDatelineRule(),
                  const SizedBox(height: 12),
                ],
                for (var i = 0; i < items.length; i++) ...[
                  if (split && (i == 0 || days[i] != days[i - 1]))
                    ReplyDayHeader(days[i]),
                  ReplyTimelineEntry(
                    key: ValueKey('reply-${items[i].notice.noticeKey}'),
                    entry: items[i],
                    split: split,
                    privacy: privacy,
                    compact: true,
                    onOpen: onOpen,
                    first: i == 0 || days[i] != days[i - 1],
                    last: i == items.length - 1 || days[i] != days[i + 1],
                    shortDay: !split && days[i] != headingDay ? days[i] : null,
                  ),
                ],
                if (group.unread > limit)
                  more(
                    NoticeFilter.unread,
                    '查看全部 ${group.unread} 条未读',
                    FLucideIcons.list,
                  ),
                if (!onlyNew && group.read > 0 && (fresh || group.read > limit))
                  more(
                    NoticeFilter.read,
                    fresh ? '查看 ${group.read} 条已读回复' : '查看全部 ${group.read} 条回复',
                    FLucideIcons.history,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class OpenNoticeTopic extends StatelessWidget {
  const OpenNoticeTopic({super.key, required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = DejavuThemeTokens.of(context);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '打开原帖',
              style: DejavuTypography.of(
                context,
              ).uiLabel.copyWith(color: c.inkSecondary, fontSize: 12.5),
            ),
            const SizedBox(width: 6),
            Icon(FLucideIcons.arrowUpRight, size: 15, color: c.inkSecondary),
          ],
        ),
      ),
    );
  }
}
