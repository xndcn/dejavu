import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import 'inbox_controller.dart';
import 'member_dossier_sheet.dart';
import 'reply_history.dart';
import 'reply_notices.dart';
import 'system_notices.dart';

/// Stands in for a uid. Forum uids are numeric.
const _system = 'system';

String _previewOf(Content content) {
  final text = content.plainText();
  return text.isEmpty && !content.isEmpty ? '[表情]' : text;
}

class InboxPageView extends ConsumerStatefulWidget {
  const InboxPageView({super.key, this.onBack, this.openThread});
  final VoidCallback? onBack;
  final ValueChanged<ThreadSelection>? openThread;
  @override
  ConsumerState<InboxPageView> createState() => _Inbox();
}

class _Inbox extends ConsumerState<InboxPageView> {
  bool pm = true;
  String? selected;
  bool profile = false;
  bool pinned = false;
  // Keeps the marks when a resize moves the pane between columns.
  final systemPane = GlobalKey();
  final list = ScrollController();
  late final InboxState state;
  void closeConversation() {
    state.closeConversation = null;
    if (mounted) {
      setState(() {
        selected = null;
        pinned = false;
      });
    }
  }

  InboxState get box => ref.read(inboxProvider);
  @override
  void initState() {
    super.initState();
    state = box;
    pm =
        state.resumeSystem ||
        !state.resumeReplies && (box.messageCount > 0 || box.replies == 0);
    if (state.resumeSystem) {
      selected = _system;
      state.closeConversation = closeConversation;
    }
    if (!state.resumeReplies) {
      state.history = null;
      state.selectedNotice = null;
      state.noticeOffset = 0;
    } else if (state.history != null) {
      state.closeConversation = _closeHistory;
    }
    // Returning from the desktop reader restores this account's local cursor.
    // Do not issue another read-sensitive notice.php GET on a round trip.
    if (!state.resumeReplies && !state.resumeSystem) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(state.load(pm));
      });
    }
    state.resumeReplies = false;
    state.resumeSystem = false;
  }

  @override
  void dispose() {
    if (state.closeConversation == closeConversation ||
        state.closeConversation == _closeHistory) {
      state.closeConversation = null;
    }
    list.dispose();
    repliesList.dispose();
    super.dispose();
  }

  void thread(ThreadSelection value) {
    if (widget.openThread != null) {
      widget.openThread!(value);
    } else {
      ref.read(selectedThreadProvider.notifier).select(value);
      ref.read(activeNavTabProvider.notifier).set(0);
    }
  }

  Widget dossier(String id, VoidCallback close, bool overview) =>
      MemberDossierView(
        key: ValueKey('member-$id-$overview'),
        userId: id,
        username: state.names[id] ?? 'UID $id',
        initialTab: overview
            ? MemberDossierTab.overview
            : MemberDossierTab.messages,
        onClose: close,
        onOpenThread: (value) {
          close();
          thread(value);
        },
      );
  void open(String id, bool split, {bool overview = false}) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (split || id == _system) {
      state.closeConversation = closeConversation;
      setState(() {
        selected = id;
        profile = overview;
        pinned = id == _system && (pinned || state.systems > 0);
        pm = true;
      });
      return;
    }
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (ctx) => Scaffold(
            backgroundColor: DejavuThemeTokens.of(ctx).bgCanvas,
            body: SafeArea(
              child: dossier(id, () => Navigator.pop(ctx), overview),
            ),
          ),
        ),
      ),
    );
  }

  late final repliesList = ScrollController(
    initialScrollOffset: state.noticeOffset,
    keepScrollOffset: false,
  )..addListener(_storeNoticeOffset);
  void _storeNoticeOffset() {
    if (repliesList.hasClients) state.noticeOffset = repliesList.offset;
  }

  void _closeHistory() {
    FocusManager.instance.primaryFocus?.unfocus();
    state.closeConversation = null;
    if (mounted) setState(() => state.history = null);
  }

  void _openNotice(ThreadNotice notice, {bool topic = false}) {
    FocusManager.instance.primaryFocus?.unfocus();
    final pid = topic ? null : notice.postId;
    state.resumeReplies = DejavuLayoutProfile.of(context).usesMasterDetail;
    thread(
      ThreadSelection(
        threadId: notice.threadId,
        initialTitle: notice.title,
        locator: pid == null ? const PageNumber(1) : ContainingPost(pid),
        spotlightOnEnter: pid != null,
      ),
    );
  }

  void _openSystemNotice(SystemNotice notice) {
    state.resumeSystem = DejavuLayoutProfile.of(context).usesMasterDetail;
    thread(
      ThreadSelection(
        threadId: notice.threadId!,
        initialTitle: notice.title,
        locator: const PageNumber(1),
      ),
    );
  }

  Widget _systemPane(bool split) => SystemNoticesPane(
    key: systemPane,
    box: state,
    split: split,
    onClose: closeConversation,
    onOpen: _openSystemNotice,
  );

  Widget _preview(NoticeGroup group, bool split) => ReplyPreview(
    split: split,
    group: group,
    privacy: state.privacy,
    onlyNew: state.onlyNewReplies,
    onOpen: _openNotice,
    onTopic: () => _openNotice(group.latest, topic: true),
    onHistory: (filter) {
      state.closeConversation = _closeHistory;
      setState(() {
        state.selectedNotice = group.latest.threadId;
        state.history = NoticeHistoryCursor(group.latest.threadId, filter);
      });
    },
  );

  List<NoticeGroup>? _source;
  final _dayHeaders = <int, ({String label, int count})>{};
  DateTime? _today;
  void _updateDays(List<NoticeGroup> groups) {
    final today = DateTime.now();
    if (identical(groups, _source) && DateUtils.isSameDay(_today, today)) {
      return;
    }
    _today = today;
    _source = groups;
    _dayHeaders.clear();
    int start = 0;
    for (var i = 0; i < groups.length; i++) {
      final day = noticeDay(groups[i].latest, today);
      if (_dayHeaders[start]?.label != day) start = i;
      _dayHeaders[start] = (label: day, count: i - start + 1);
    }
  }

  Widget _topicList(bool split, String? active) {
    final groups = state.noticeGroups;
    _updateDays(groups);
    return ListView.builder(
      controller: repliesList,
      key: const Key('reply-topic-list'),
      itemCount: groups.length + (state.more.contains(false) ? 1 : 0),
      itemBuilder: (_, i) {
        if (i == groups.length) return _moreButton(false);
        final group = groups[i];
        final id = group.latest.threadId;
        final direct =
            !split &&
            group.total == 1 &&
            (state.privacy || group.preview.first.excerpt.isEmpty);
        final expanded = active == id && !direct;
        final header = _dayHeaders[i];
        return Builder(
          builder: (rowContext) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (header != null)
                ReplyDayHeader(header.label, count: header.count),
              ReplyTopicRow(
                key: ValueKey('reply-topic-$id'),
                group: group,
                selected: expanded,
                split: split,
                privacy: state.privacy,
                direct: direct,
                onTap: () {
                  if (direct) {
                    _openNotice(group.latest);
                    return;
                  }
                  FocusManager.instance.primaryFocus?.unfocus();
                  setState(() {
                    state.history = null;
                    state.closeConversation = null;
                    state.selectedNotice = !split && expanded ? '' : id;
                  });
                  if (!split && !expanded) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted ||
                          !rowContext.mounted ||
                          state.selectedNotice != id) {
                        return;
                      }
                      // Closing an earlier preview can move the tapped header
                      // above the viewport. Reveal this row, not the sliver.
                      final row = rowContext.findRenderObject();
                      if (row == null ||
                          !row.attached ||
                          !repliesList.hasClients) {
                        return;
                      }
                      final viewport = RenderAbstractViewport.of(row);
                      final position = repliesList.position;
                      final top = viewport.getOffsetToReveal(row, 0).offset;
                      final alignTop =
                          top < position.pixels ||
                          row.paintBounds.height > position.viewportDimension;
                      unawaited(
                        Scrollable.ensureVisible(
                          rowContext,
                          alignmentPolicy: alignTop
                              ? ScrollPositionAlignmentPolicy.explicit
                              : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : DejavuMotion.standard(context),
                          curve: DejavuMotion.standardCurve,
                        ),
                      );
                    });
                  }
                },
              ),
              if (!split && expanded) _preview(group, false),
            ],
          ),
        );
      },
    );
  }

  Widget _moreButton(bool messages) => TextButton(
    onPressed: state.loading.contains(messages)
        ? null
        : () => state.load(messages, next: true),
    child: const Text('加载更多'),
  );

  Widget _items(
    bool pm,
    List<String> ids,
    Widget Function(String) line,
    Widget Function(
      String,
      String,
      IconData, {
      String? action,
      VoidCallback? tap,
    })
    empty,
    bool split,
    String? active,
    InboxState m,
  ) {
    if (!m.available) return empty('暂不可用', '请登录支持私信的论坛账号。', FLucideIcons.mail);
    if (pm ? ids.isEmpty : m.noticeGroups.isEmpty) {
      if (m.failed.contains(pm)) {
        return empty(
          '加载失败',
          '请检查网络或登录状态后重试。',
          FLucideIcons.refreshCw,
          action: '重新加载',
          tap: () => m.load(pm, refresh: true),
        );
      }
      if (m.loading.contains(pm)) {
        return const Center(child: CircularProgressIndicator());
      }
      if (!pm && m.onlyNewReplies) {
        return empty(
          '新回复已读完',
          '已读的回复仍保存在本机。',
          FLucideIcons.reply,
          action: '查看全部回复',
          tap: () => unawaited(m.toggleNewReplies()),
        );
      }
      if (!pm) return empty('暂无回复提醒', '论坛的帖子提醒会显示在这里。', FLucideIcons.reply);
      if (!m.more.contains(pm)) {
        return empty(
          m.onlyNew ? '未读已清空' : '暂无消息',
          m.onlyNew ? '所有来信都已查看。' : '从成员档案的「消息」开始对话。',
          FLucideIcons.mailOpen,
          action: m.onlyNew ? '显示全部会话' : null,
          tap: () {
            m.onlyNew = false;
            m.touch();
          },
        );
      }
    }
    if (!pm) return _topicList(split, active);
    return ListView.builder(
      key: const ValueKey(true),
      controller: list,
      itemCount: ids.length + (m.more.contains(true) ? 1 : 0),
      itemBuilder: (_, i) => i == ids.length ? _moreButton(true) : line(ids[i]),
    );
  }

  Widget menu() {
    final c = DejavuThemeTokens.of(context);
    return PopupMenuButton<String>(
      tooltip: '提醒选项',
      color: c.bgSurface,
      icon: Icon(FLucideIcons.ellipsis, size: 19, color: c.inkSecondary),
      onSelected: (value) {
        if (value == 'refresh') {
          unawaited(box.load(pm, refresh: true));
        } else {
          box.togglePrivacy();
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'refresh', child: Text('刷新')),
        PopupMenuItem(
          value: 'privacy',
          child: Text(box.privacy ? '显示消息预览' : '隐藏消息预览'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(inboxProvider);
    final t = DejavuTypography.of(context);
    final c = DejavuThemeTokens.of(context);
    final m = box;
    return LayoutBuilder(
      builder: (ctx, b) {
        final split = b.maxWidth >= 724;
        Widget tab(bool isPm, String label, int n) {
          final on = pm == isPm;
          return InkWell(
            onTap: () {
              setState(() {
                state.closeConversation = null;
                state.history = null;
                pm = isPm;
                selected = null;
                pinned = false;
              });
              unawaited(m.load(pm, refresh: true));
            },
            child: Container(
              alignment: Alignment.center,
              height: 45,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    width: 2,
                    color: on ? c.accentPrimary : Colors.transparent,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Text(
                    label,
                    style: t.uiLabel.copyWith(
                      fontSize: 14,
                      color: on ? c.accentPrimary : c.inkSecondary,
                      fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  if (n > 0) ...[
                    const SizedBox(width: 6),
                    Text(
                      '$n',
                      style: t.metaMono.copyWith(
                        color: c.accentPrimary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }

        Widget line(String id) {
          if (id == _system) {
            return SystemConversationRow(
              key: const ValueKey('chat-system'),
              box: m,
              selected: split && selected == _system,
              onTap: () => open(_system, split),
            );
          }
          final name = state.names[id] ?? 'UID $id';
          final latest = m.threads[id]?.lastOrNull;
          final summary = m.summaries[id];
          final unread = m.unread.contains(id);
          final draft = m.drafts[id]?.trim() ?? '';
          final fromList = unread || latest == null;
          final time = fromList ? summary?.time ?? '' : latest.time;
          final preview = m.pending.contains(id)
              ? '发送结果待核对'
              : draft.isNotEmpty
              ? '草稿 · $draft'
              : fromList
              ? summary?.preview ?? ''
              : "${latest.mine ? '我：' : ''}${_previewOf(latest.content)}";
          return Semantics(
            label: unread ? '未读消息' : '消息',
            child: Material(
              color: split && selected == id ? c.bgActive : c.bgSurface,
              child: InkWell(
                key: ValueKey('chat-$id'),
                onTap: () => open(id, split),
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
                      const SizedBox(width: 7),
                      Tooltip(
                        message: '查看$name的档案',
                        child: InkWell(
                          onTap: () => open(id, split, overview: true),
                          child: Center(
                            child: SizedBox(
                              width: 42,
                              height: 44,
                              child: Center(
                                child: MonogramAvatar(
                                  name: name,
                                  seed: id,
                                  size: 36,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.uiLabel.copyWith(
                                      fontSize: 15,
                                      color: c.inkPrimary,
                                      fontWeight: unread
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  time.length > 12
                                      ? time.split(' ').first
                                      : time,
                                  style: t.metaMono.copyWith(
                                    fontSize: 10.5,
                                    color: unread
                                        ? c.accentPrimary
                                        : c.inkMuted,
                                  ),
                                ),
                              ],
                            ),
                            if (!m.privacy ||
                                draft.isNotEmpty ||
                                m.pending.contains(id)) ...[
                              const SizedBox(height: 5),
                              Text(
                                m.privacy
                                    ? (m.pending.contains(id) ? '待核对' : '草稿')
                                    : preview,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.uiLabel.copyWith(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w400,
                                  color: draft.isNotEmpty
                                      ? c.accentPrimary
                                      : unread
                                      ? c.inkSecondary
                                      : c.inkMuted,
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

        Widget empty(
          String title,
          String sub,
          IconData icon, {
          String? action,
          VoidCallback? tap,
        }) => Center(
          child: SingleChildScrollView(
            child: EditorialEmptyState(
              title: title,
              subtitle: sub,
              icon: icon,
              actionLabel: action,
              onAction: tap,
            ),
          ),
        );
        final ids = m.order
            .where((id) => !m.onlyNew || m.unread.contains(id))
            .toList();
        if (m.hasSystem && (!m.onlyNew || m.systems > 0)) {
          ids.insert(
            systemRowIndex(m, ids, DateTime.now(), pinned: pinned),
            _system,
          );
        }
        final unreadChats = m.unread.length + (m.systems > 0 ? 1 : 0);
        final groups = m.noticeGroups;
        final first = groups.firstOrNull;
        final current =
            groups
                .where((g) => g.latest.threadId == m.selectedNotice)
                .firstOrNull ??
            first;
        final active = !split && m.selectedNotice == ''
            ? null
            : current?.latest.threadId;
        final cursor = m.history;
        final history =
            !pm &&
                cursor != null &&
                current != null &&
                cursor.threadId == current.latest.threadId
            ? ReplyHistoryPane(
                key: GlobalObjectKey(cursor),
                box: m,
                group: current,
                cursor: cursor,
                split: split,
                onClose: _closeHistory,
                onOpen: _openNotice,
                onTopic: () => _openNotice(current.latest, topic: true),
              )
            : null;
        final listPane = Material(
          color: c.bgSurface,
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  widget.onBack == null ? 20 : 3,
                  12,
                  6,
                  3,
                ),
                child: Row(
                  children: [
                    if (widget.onBack != null)
                      IconButton(
                        tooltip: '返回我的',
                        onPressed: widget.onBack,
                        icon: Icon(
                          FLucideIcons.arrowLeft,
                          size: 19,
                          color: c.inkSecondary,
                        ),
                      ),
                    Expanded(
                      child: Text(
                        '提醒',
                        style: t.masthead.copyWith(fontSize: 23),
                      ),
                    ),
                    menu(),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 13),
                child: Row(
                  children: [
                    tab(false, '回复', m.replies),
                    const SizedBox(width: 10),
                    tab(true, '消息', m.messageCount),
                    const Spacer(),
                    if (!pm)
                      IconButton(
                        tooltip: m.onlyNewReplies ? '全部回复' : '只看新回复',
                        onPressed: () {
                          if (repliesList.hasClients) repliesList.jumpTo(0);
                          state.closeConversation = null;
                          unawaited(m.toggleNewReplies());
                        },
                        icon: Icon(
                          m.onlyNewReplies
                              ? FLucideIcons.inbox
                              : FLucideIcons.listFilter,
                          size: 17,
                          color: m.onlyNewReplies
                              ? c.accentPrimary
                              : c.inkMuted,
                        ),
                      )
                    else
                      IconButton(
                        tooltip: m.onlyNew ? '全部会话' : '只看未读',
                        onPressed: () {
                          m.onlyNew = !m.onlyNew;
                          m.touch();
                        },
                        icon: Icon(
                          m.onlyNew
                              ? FLucideIcons.mail
                              : FLucideIcons.listFilter,
                          size: 17,
                          color: m.onlyNew ? c.accentPrimary : c.inkMuted,
                        ),
                      ),
                  ],
                ),
              ),
              Divider(color: c.borderSubtle, height: 1),
              Expanded(child: _items(pm, ids, line, empty, split, active, m)),
              Divider(height: 1, color: c.borderSubtle),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 10, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          m.failed.contains(pm)
                              ? '刷新失败，保留原记录'
                              : m.loading.contains(pm)
                              ? '正在更新…'
                              : !pm && m.noticeSaveFailed
                              ? '回复未能保存到本机'
                              : !pm
                              ? m.onlyNewReplies
                                    ? '仅未读 · ${m.replies} 条'
                                    : '本机记录 · ${groups.length}${m.hasMoreLocalTopics ? '+' : ''} 个主题'
                              : m.onlyNew
                              ? '仅未读 · ${ids.length}'
                              : '$unreadChats 个未读会话',
                          style: t.uiLabel.copyWith(
                            fontSize: 11.5,
                            color: c.inkMuted,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '刷新提醒',
                        icon: Icon(
                          FLucideIcons.refreshCw,
                          size: 15,
                          color: c.inkMuted,
                        ),
                        visualDensity: VisualDensity.compact,
                        onPressed: m.loading.contains(pm)
                            ? null
                            : () => m.load(pm, refresh: true),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
        if (!split) {
          final covering =
              history ??
              (pm && selected == _system ? _systemPane(false) : null);
          return Stack(
            fit: StackFit.expand,
            children: [
              Offstage(offstage: covering != null, child: listPane),
              ?covering,
            ],
          );
        }
        final uid = m.systems > 0 ? _system : m.unread.firstOrNull;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: (b.maxWidth * .38).clamp(302, 358),
              child: listPane,
            ),
            VerticalDivider(width: 1, color: c.borderSubtle),
            Expanded(
              child: selected == null
                  ? (!pm
                        ? history ??
                              (current == null
                                  ? empty(
                                      '主题回复',
                                      '点击回复，回到原帖的对应楼层。',
                                      FLucideIcons.reply,
                                    )
                                  : ColoredBox(
                                      color: c.bgCanvas,
                                      child: SingleChildScrollView(
                                        key: ValueKey(
                                          'timeline-${current.latest.threadId}',
                                        ),
                                        child: _preview(current, true),
                                      ),
                                    ))
                        : empty(
                            uid == null
                                ? m.loading.contains(pm)
                                      ? '正在更新…'
                                      : '选择会话'
                                : '有 $unreadChats 个未读会话',
                            uid == null
                                ? '选一位联系人，继续上次的对话。'
                                : '选择左侧会话查看，或从第一封未读开始。',
                            FLucideIcons.mailOpen,
                            action: uid == null ? null : '查看第一封',
                            tap: uid == null ? null : () => open(uid, split),
                          ))
                  : selected == _system
                  ? _systemPane(true)
                  : dossier(selected!, closeConversation, profile),
            ),
          ],
        );
      },
    );
  }
}
