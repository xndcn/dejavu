import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_controller.dart';

/// Shortens only the one sentence shape seen on the forum. Anything else keeps
/// the original wording.
String systemHeadline(SystemNotice notice) =>
    notice.title != null &&
        notice.action.isNotEmpty &&
        notice.message.endsWith('被 ${notice.actor} ${notice.action}')
    ? '主题被${notice.action}'
    : notice.message;

IconData systemNoticeIcon(SystemNotice notice) => notice.action.contains('高亮')
    ? FLucideIcons.highlighter
    : FLucideIcons.shield;

/// Conversation rows carry the forum's own label, such as `今天 10:10`.
DateTime? conversationTime(String label, DateTime now) {
  final full = DiscuzDates.tryParseDateTime(label);
  if (full != null) return full;
  final match = RegExp(r'^(今天|昨天|前天)\s*(\d{1,2}):(\d{2})').firstMatch(label);
  if (match == null) return null;
  const offset = Duration(hours: 8);
  final today = now.toUtc().add(offset);
  return DateTime.utc(
    today.year,
    today.month,
    today.day - const ['今天', '昨天', '前天'].indexOf(match[1]!),
    int.parse(match[2]!),
    int.parse(match[3]!),
  ).subtract(offset);
}

/// Unread goes first. Once read, the row takes its place by time among the
/// conversations. Labels without a readable time never decide.
///
/// [pinned] keeps an unread row in place while it is being read on desktop.
int systemRowIndex(
  InboxState box,
  List<String> ids,
  DateTime now, {
  bool pinned = false,
}) {
  if (pinned || box.systems > 0) return 0;
  final at = box.systemNotices.firstOrNull?.notice.postedAtMs;
  if (at == null) return ids.length;
  final index = ids.indexWhere((id) {
    final label =
        box.threads[id]?.lastOrNull?.time ?? box.summaries[id]?.time ?? '';
    final time = conversationTime(label, now);
    return time != null && time.millisecondsSinceEpoch < at;
  });
  return index < 0 ? ids.length : index;
}

class SystemConversationRow extends StatelessWidget {
  const SystemConversationRow({
    super.key,
    required this.box,
    required this.selected,
    required this.onTap,
  });
  final InboxState box;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = DejavuThemeTokens.of(context);
    final t = DejavuTypography.of(context);
    final unread = box.systems > 0;
    final latest = box.systemNotices.firstOrNull?.notice;
    final preview = latest == null
        ? '${box.systems} 条新消息'
        : [
            systemHeadline(latest),
            if (systemHeadline(latest) != latest.message) latest.title,
          ].join('：');
    return Semantics(
      label: unread ? '未读系统消息' : '系统消息',
      child: Material(
        color: selected ? c.bgActive : c.bgSurface,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 74),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.borderSubtle)),
            ),
            padding: const EdgeInsets.fromLTRB(6, 12, 15, 12),
            child: Row(
              children: [
                Container(
                  width: 3,
                  height: 24,
                  color: unread ? c.accentPrimary : Colors.transparent,
                ),
                const SizedBox(width: 10),
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: unread ? c.accentPrimarySoft : c.bgSubtle,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: unread ? c.accentPrimaryBorder : c.borderSubtle,
                    ),
                  ),
                  child: Icon(
                    FLucideIcons.shield,
                    size: 17,
                    color: unread ? c.accentPrimary : c.inkSecondary,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '系统消息',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.uiLabel.copyWith(
                                fontSize: 15,
                                fontWeight: unread
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            latest?.time.split(' ').first ?? '',
                            style: t.metaMono.copyWith(
                              fontSize: 10.5,
                              color: unread ? c.accentPrimary : c.inkMuted,
                            ),
                          ),
                        ],
                      ),
                      if (!box.privacy) ...[
                        const SizedBox(height: 5),
                        Text(
                          preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.uiLabel.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w400,
                            color: unread ? c.inkSecondary : c.inkMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SystemNoticesPane extends StatefulWidget {
  const SystemNoticesPane({
    super.key,
    required this.box,
    required this.split,
    required this.onClose,
    required this.onOpen,
  });
  final InboxState box;
  final bool split;
  final VoidCallback onClose;
  final ValueChanged<SystemNotice> onOpen;

  @override
  State<SystemNoticesPane> createState() => _SystemNoticesPaneState();
}

class _SystemNoticesPaneState extends State<SystemNoticesPane> {
  /// Reading retires the count at once, the rows stay marked until closed.
  final _fresh = <String>{};

  int? _pending;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(SystemNoticesPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  /// A reader route may cover the pane. Nothing is fetched or read until it is
  /// visible again. A count is tried once, so a failure does not repeat.
  void _sync() {
    if (!TickerMode.valuesOf(context).enabled) return;
    _displayed();
    final pending = widget.box.systemPending;
    if (pending == _pending) return;
    final first = _pending == null;
    _pending = pending;
    if (pending == 0 && !(first && widget.box.systemStale)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.box.loadSystem());
    });
  }

  void _displayed() {
    final keys = [
      for (final entry in widget.box.systemNotices)
        if (entry.isNew) entry.notice.noticeKey,
    ];
    if (keys.isEmpty) return;
    _fresh.addAll(keys);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.box.systemDisplayed());
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = DejavuThemeTokens.of(context);
    final t = DejavuTypography.of(context);
    final box = widget.box;
    final rows = box.systemNotices;
    final loading = box.loading.contains(InboxState.systemKey);
    final failed = box.failed.contains(InboxState.systemKey);
    final more = box.more.contains(InboxState.systemKey);
    final inset = widget.split ? 28.0 : 20.0;
    return Material(
      color: c.bgCanvas,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(widget.split ? 28 : 3, 12, 6, 3),
            child: Row(
              children: [
                if (!widget.split)
                  IconButton(
                    tooltip: '返回消息',
                    onPressed: widget.onClose,
                    icon: Icon(
                      FLucideIcons.arrowLeft,
                      size: 19,
                      color: c.inkSecondary,
                    ),
                  ),
                Expanded(
                  child: Text(
                    '系统消息',
                    style: t.masthead.copyWith(
                      fontSize: widget.split ? 22 : 20,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '刷新系统消息',
                  onPressed: loading ? null : () => box.loadSystem(),
                  icon: Icon(
                    FLucideIcons.refreshCw,
                    size: 15,
                    color: c.inkMuted,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: rows.isEmpty
                ? loading || box.systemStale && !failed
                      ? const Center(child: CircularProgressIndicator())
                      : Center(
                          child: SingleChildScrollView(
                            child: EditorialEmptyState(
                              icon: FLucideIcons.shield,
                              title: failed ? '加载失败' : '暂无系统消息',
                              subtitle: failed ? '请检查网络或登录状态后重试。' : null,
                              actionLabel: failed ? '重新加载' : null,
                              onAction: failed ? () => box.loadSystem() : null,
                            ),
                          ),
                        )
                : ListView.builder(
                    key: const Key('system-notice-list'),
                    padding: EdgeInsets.symmetric(horizontal: inset),
                    itemCount: rows.length + (more ? 1 : 0),
                    itemBuilder: (_, i) => i == rows.length
                        ? TextButton(
                            onPressed: loading
                                ? null
                                : () => box.loadSystem(next: true),
                            child: const Text('加载更多'),
                          )
                        : Align(
                            alignment: Alignment.centerLeft,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                maxWidth: DejavuThemeTokens.maxReadingWidth,
                              ),
                              child: _SystemNoticeTile(
                                notice: rows[i].notice,
                                fresh: _fresh.contains(
                                  rows[i].notice.noticeKey,
                                ),
                                onOpen: widget.onOpen,
                              ),
                            ),
                          ),
                  ),
          ),
          Divider(height: 1, color: c.borderSubtle),
          SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: inset, vertical: 13),
              child: Text(
                failed
                    ? '刷新失败，保留原记录'
                    : loading
                    ? '正在更新…'
                    : '论坛通知，不能回复',
                style: t.uiLabel.copyWith(fontSize: 11.5, color: c.inkMuted),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SystemNoticeTile extends StatelessWidget {
  const _SystemNoticeTile({
    required this.notice,
    required this.fresh,
    required this.onOpen,
  });
  final SystemNotice notice;
  final bool fresh;
  final ValueChanged<SystemNotice> onOpen;

  @override
  Widget build(BuildContext context) {
    final c = DejavuThemeTokens.of(context);
    final t = DejavuTypography.of(context);
    final title = notice.title;
    final meta = t.uiLabel.copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w400,
      color: c.inkMuted,
    );
    return Semantics(
      label: fresh ? '新消息' : null,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.borderSubtle)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 9),
                  child: Icon(
                    systemNoticeIcon(notice),
                    size: 15,
                    color: fresh ? c.accentPrimary : c.inkMuted,
                  ),
                ),
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      Text(
                        systemHeadline(notice),
                        style: t.uiLabel.copyWith(
                          fontSize: 14.5,
                          height: 1.45,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (notice.time.isNotEmpty)
                        Text(
                          notice.time,
                          style: t.metaMono.copyWith(
                            fontSize: 11,
                            color: fresh ? c.accentPrimary : c.inkMuted,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (title != null && notice.threadId != null) ...[
              const SizedBox(height: 10),
              Semantics(
                button: true,
                hint: '打开原帖',
                child: Material(
                  color: c.bgSurface,
                  shape: RoundedRectangleBorder(
                    side: BorderSide(color: c.borderSubtle),
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onOpen(notice),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: t.uiLabel.copyWith(
                                  fontSize: 13.5,
                                  height: 1.5,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Icon(
                              FLucideIcons.arrowUpRight,
                              size: 15,
                              color: c.inkMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (notice.actor.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('操作者 ${notice.actor}', style: meta),
            ],
            if (notice.reason.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('理由 ${notice.reason}', style: meta),
            ],
          ],
        ),
      ),
    );
  }
}
