import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import 'inbox_controller.dart';
import 'member_dossier_sheet.dart';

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
  final list = ScrollController();
  late final InboxState state;
  void closeConversation() {
    state.closeConversation = null;
    if (mounted) setState(() => selected = null);
  }

  InboxState get box => ref.read(inboxProvider);
  @override
  void initState() {
    super.initState();
    state = box;
    pm = box.messageCount > 0 || box.replies == 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(state.load(pm));
    });
  }

  @override
  void dispose() {
    if (state.closeConversation == closeConversation) {
      state.closeConversation = null;
    }
    list.dispose();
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
    if (split) {
      state.closeConversation = closeConversation;
      setState(() {
        selected = id;
        profile = overview;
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
    DejavuTypography t,
    InboxState m,
  ) {
    if (!m.available) return empty('暂不可用', '请登录支持私信的论坛账号。', FLucideIcons.mail);
    if (pm ? ids.isEmpty : m.notices.isEmpty) {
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
    final length = pm ? ids.length : m.notices.length;
    return ListView.builder(
      key: ValueKey(pm),
      controller: list,
      itemCount: length + (m.more.contains(pm) ? 1 : 0),
      itemBuilder: (_, i) {
        if (i == length) {
          return TextButton(
            onPressed: m.loading.contains(pm)
                ? null
                : () => m.load(pm, next: true),
            child: const Text('加载更多'),
          );
        }
        if (pm) return line(ids[i]);
        final notice = m.notices[i];
        return InkWell(
          onTap: () => thread(
            ThreadSelection(
              threadId: notice.threadId,
              initialTitle: notice.title,
              locator: notice.postId == null
                  ? const PageNumber(1)
                  : ContainingPost(notice.postId!),
              spotlightOnEnter: notice.postId != null,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(notice.title, style: t.feedTitle),
                if (notice.text != notice.title && !m.privacy)
                  Text(notice.text, style: t.uiLabel),
                Text(
                  notice.postId == null ? '查看主题 →' : '定位回复 →',
                  style: t.metaMono,
                ),
              ],
            ),
          ),
        );
      },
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
                pm = isPm;
                selected = null;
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
              : "${latest.mine ? '我：' : ''}${latest.content.plainText()}";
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
                    if (pm)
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
              Expanded(child: _items(pm, ids, line, empty, t, m)),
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
                              : !pm
                              ? '${m.notices.length} 条帖子提醒'
                              : m.onlyNew
                              ? '仅未读 · ${ids.length}'
                              : '${m.unread.length} 个未读会话',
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
        if (!split) return listPane;
        final uid = m.unread.firstOrNull;
        return Row(
          children: [
            SizedBox(
              width: (b.maxWidth * .38).clamp(302, 358),
              child: listPane,
            ),
            VerticalDivider(width: 1, color: c.borderSubtle),
            Expanded(
              child: selected == null
                  ? (!pm
                        ? empty('主题回复', '点击回复，回到原帖的对应楼层。', FLucideIcons.reply)
                        : empty(
                            uid == null
                                ? m.loading.contains(pm)
                                      ? '正在更新…'
                                      : '选择会话'
                                : '有 ${m.unread.length} 个未读会话',
                            uid == null
                                ? '选一位联系人，继续上次的对话。'
                                : '选择左侧会话查看，或从第一封未读开始。',
                            FLucideIcons.mailOpen,
                            action: uid == null ? null : '查看第一封',
                            tap: uid == null ? null : () => open(uid, split),
                          ))
                  : dossier(selected!, closeConversation, profile),
            ),
          ],
        );
      },
    );
  }
}
