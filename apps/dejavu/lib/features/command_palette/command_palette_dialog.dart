import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';

import '../../core/board_visibility_sheet.dart';
import '../../core/forum_link_router.dart';
import '../../core/providers.dart';
import '../feed/feed_page.dart';
import '../feedback/quick_feedback_popover.dart';
import '../reader/thread_reader_pane.dart';
import 'shortcuts_cheatsheet_dialog.dart';

final class PaletteCommand {
  const PaletteCommand({
    required this.id,
    required this.group,
    required this.title,
    required this.keywords,
    required this.icon,
    required this.onRun,
    this.shortcutHint,
  });

  final String id;
  final String group;
  final String title;
  final String keywords;
  final IconData icon;
  final VoidCallback onRun;
  final String? shortcutHint;

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final haystack = '$group $title $keywords'.toLowerCase();
    // Substring or subsequence fuzzy match.
    if (haystack.contains(q)) return true;
    var qi = 0;
    for (var i = 0; i < haystack.length && qi < q.length; i++) {
      if (haystack[i] == q[qi]) qi++;
    }
    return qi == q.length;
  }
}

/// Linear-grade Command Palette (`Ctrl+K`) with instant fuzzy filter and full
/// keyboard arrow/Enter/Esc navigation.
class CommandPaletteDialog extends ConsumerStatefulWidget {
  const CommandPaletteDialog({super.key});

  static Future<void> open(BuildContext context) {
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (_) => const CommandPaletteDialog(),
    );
  }

  @override
  ConsumerState<CommandPaletteDialog> createState() =>
      _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends ConsumerState<CommandPaletteDialog> {
  final TextEditingController _queryController = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  int _selectedIndex = 0;
  ForumLinkTarget? _pastedForumLink;
  CachedThreadLinkMeta? _pastedLinkMeta;
  int _pastedLinkGen = 0;

  @override
  void initState() {
    super.initState();
    _queryController.addListener(() {
      _syncPastedForumLink(_queryController.text);
      setState(() => _selectedIndex = 0);
    });
  }

  @override
  void dispose() {
    _queryController.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  void _syncPastedForumLink(String raw) {
    final target = resolveActiveForumLink(ref, raw, allowEmbeddedUrl: true);
    if (target == _pastedForumLink) return;
    final gen = ++_pastedLinkGen;
    _pastedForumLink = target;
    _pastedLinkMeta = null;
    if (target is ThreadLinkTarget) {
      unawaited(
        ref
            .read(forumRepositoryProvider)
            .loadCachedThreadLinkMetas(<String>[target.threadId])
            .then((map) {
              if (!mounted || gen != _pastedLinkGen) return;
              final meta = map[target.threadId];
              if (meta != null) {
                setState(() => _pastedLinkMeta = meta);
              }
            })
            .catchError((Object _) {}),
      );
    }
  }

  Future<void> _openPastedLink(ForumLinkOpenMode mode) async {
    final target = _pastedForumLink;
    if (target == null) return;
    final meta = _pastedLinkMeta;
    final container = ProviderScope.containerOf(context, listen: false);
    final nav = Navigator.of(context);
    final parentContext = nav.context;
    nav.pop();
    await openResolvedForumLinkWithContainer(
      parentContext,
      container,
      target,
      mode: mode,
      sourceLabel: '命令面板',
      cachedMeta: meta,
    );
  }

  List<PaletteCommand> _buildCommands() {
    final hasSelection = ref.read(selectedThreadProvider) != null;
    final feedHandle = ref.read(feedKeyboardHandleProvider);
    final readerHandle = ref.read(readerKeyboardHandleProvider);
    final catalog = ref.read(boardCatalogProvider);
    final siteId = catalog.siteId;
    final visibleRoots = ref.read(visibleRootBoardsProvider);
    final visibleRootIds = <String>{for (final b in visibleRoots) b.id};
    final hiddenRoots = <Board>[
      for (final b in catalog.roots)
        if (!visibleRootIds.contains(b.id)) b,
    ];
    return <PaletteCommand>[
      PaletteCommand(
        id: 'act_unified_search',
        group: '检索',
        title: '打开全站统一搜索（本地全文 / 4D4Y）',
        keywords: 'search 统一搜索 搜索 全文 search.php 找帖 查正文',
        icon: FLucideIcons.search,
        shortcutHint: 'Ctrl+Shift+F',
        onRun: () => ref.read(globalSearchLauncherProvider).openSearch?.call(),
      ),
      for (final (index, board) in visibleRoots.indexed)
        PaletteCommand(
          id: 'nav_board_${board.id}',
          group: '导航',
          title: '前往 ${board.name} 版块',
          keywords: '${board.name} fid${board.id} ${board.subtitle ?? ''}',
          icon: FLucideIcons.newspaper,
          shortcutHint: index < 2 ? '${index + 1}' : null,
          onRun: () => openWorkspaceBoard(ref, board.id),
        ),
      PaletteCommand(
        id: 'act_manage_boards',
        group: '导航',
        title: '管理可见版块与默认首版',
        keywords: 'board 版块 隐藏 订阅 顺序 默认 首版 discovery buysell',
        icon: FLucideIcons.slidersHorizontal,
        onRun: () {
          final navContext = Navigator.of(context).context;
          unawaited(BoardVisibilityManager.open(navContext));
        },
      ),
      PaletteCommand(
        id: 'nav_daily',
        group: 'AI 情报',
        title: 'AI 情报 · 日报（追平与回顾）',
        keywords: 'ai daily catchup recap digest brief 日报 追平 昨日回顾 早报',
        icon: FLucideIcons.newspaper,
        shortcutHint: '3',
        onRun: () {
          ref.read(activeNavTabProvider.notifier).set(1);
        },
      ),
      PaletteCommand(
        id: 'act_ask_forum',
        group: 'AI 情报',
        title: 'AI 搜索 · 查本地知识库与全站论坛',
        keywords: 'ai search ask forum global qa question AI 搜索 问社区 全站随手问 发问',
        icon: FLucideIcons.sparkles,
        onRun: () {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            ref
                .read(globalSearchLauncherProvider)
                .openSearch
                ?.call(startInAi: true);
          });
        },
      ),
      if (ref.read(debugVisibleProvider)) ...[
        PaletteCommand(
          id: 'nav_debug',
          group: '开发者',
          title: '打开开发者调试工作台',
          keywords: 'debug 调试 HUD',
          icon: FLucideIcons.activity,
          onRun: () {
            ref
                .read(meWorkspaceSectionProvider.notifier)
                .set(MeWorkspaceSection.debug);
            ref.read(activeNavTabProvider.notifier).set(2);
          },
        ),
        PaletteCommand(
          id: 'toggle_debug_hud',
          group: '开发者',
          title: '切换实时悬浮 HUD',
          keywords: 'debug 调试 hud',
          icon: FLucideIcons.activity,
          onRun: () {
            ref.read(hudExpandedProvider.notifier).set(false);
            ref
                .read(appSettingsProvider.notifier)
                .setDebugHud(!ref.read(appSettingsProvider).debugHudEnabled);
          },
        ),
      ],
      PaletteCommand(
        id: 'nav_collections',
        group: '导航',
        title: '打开收藏与读书笔记',
        keywords: 'collections favorites bookmarks notes 收藏 主题收藏 楼层笔记 书签 批注 快照',
        icon: FLucideIcons.bookmark,
        onRun: () {
          ref
              .read(meWorkspaceSectionProvider.notifier)
              .set(MeWorkspaceSection.collections);
          ref.read(activeNavTabProvider.notifier).set(2);
        },
      ),
      PaletteCommand(
        id: 'nav_my_activity',
        group: '导航',
        title: '打开我的发言（主题 / 回帖 / 草稿）',
        keywords: 'activity my threads posts 发言 我的发帖 我的回帖 主题 回帖',
        icon: FLucideIcons.penLine,
        onRun: () {
          ref
              .read(activityLaunchIntentProvider.notifier)
              .set(const ActivityLaunchIntent(initialTabIndex: 0));
          ref
              .read(meWorkspaceSectionProvider.notifier)
              .set(MeWorkspaceSection.activity);
          ref.read(activeNavTabProvider.notifier).set(2);
        },
      ),
      PaletteCommand(
        id: 'nav_local_drafts',
        group: '导航',
        title: '打开本地草稿箱',
        keywords: 'draft drafts compose 草稿 本地草稿箱 发帖 回帖 发言',
        icon: FLucideIcons.fileEdit,
        onRun: () {
          ref
              .read(activityLaunchIntentProvider.notifier)
              .set(const ActivityLaunchIntent(initialTabIndex: 2));
          ref
              .read(meWorkspaceSectionProvider.notifier)
              .set(MeWorkspaceSection.activity);
          ref.read(activeNavTabProvider.notifier).set(2);
        },
      ),
      if (feedHandle.openNewThread != null)
        PaletteCommand(
          id: 'act_new_thread',
          group: '发帖',
          title: '在当前版块发布新主题',
          keywords: 'new thread post compose 发帖 发新帖 新主题',
          icon: FLucideIcons.penLine,
          shortcutHint: 'Shift+N',
          onRun: () {
            ref.read(activeNavTabProvider.notifier).set(0);
            feedHandle.openNewThread?.call();
          },
        ),
      if (hasSelection && readerHandle.openReplyComposer != null)
        PaletteCommand(
          id: 'act_quick_reply',
          group: '阅读',
          title: '打开当前主题快速回复',
          keywords: 'reply compose comment 回复 写回复 回帖',
          icon: FLucideIcons.reply,
          shortcutHint: 'Shift+R',
          onRun: () => readerHandle.openReplyComposer?.call(),
        ),
      PaletteCommand(
        id: 'nav_settings',
        group: '导航',
        title: '打开偏好设置与 Token 账本',
        keywords: 'settings preferences llm token csv 预算 设置',
        icon: FLucideIcons.slidersHorizontal,
        onRun: () => ref.read(activeNavTabProvider.notifier).set(2),
      ),
      PaletteCommand(
        id: 'act_theme',
        group: '视图',
        title: '轮切中国传统色主题：素宣 → 松烟 → 玄漆',
        keywords:
            'theme dark light xuan paper songyan xuanqi 素宣 松烟 玄漆 暗色 亮色 主题',
        icon: FLucideIcons.contrast,
        shortcutHint: 'T',
        onRun: () {
          final isDark = DejavuThemeTokens.of(context).isDark;
          ref
              .read(appSettingsProvider.notifier)
              .toggleThemeQuick(currentlyDark: isDark);
        },
      ),
      PaletteCommand(
        id: 'act_theme_xuan_paper',
        group: '视图',
        title: '切换主题：素宣（暖纸朱砂）',
        keywords: 'theme light xuan paper 素宣 亮色 暖纸 朱砂 主题',
        icon: FLucideIcons.sun,
        onRun: () => ref
            .read(appSettingsProvider.notifier)
            .updateAppearance(themePreference: DejavuThemePreference.xuanPaper),
      ),
      PaletteCommand(
        id: 'act_theme_song_yan',
        group: '视图',
        title: '切换主题：松烟（暖墨琥珀）',
        keywords: 'theme dark songyan 松烟 暗色 暖墨 琥珀 护眼 主题',
        icon: FLucideIcons.moon,
        onRun: () => ref
            .read(appSettingsProvider.notifier)
            .updateAppearance(themePreference: DejavuThemePreference.songYan),
      ),
      PaletteCommand(
        id: 'act_theme_xuan_qi',
        group: '视图',
        title: '切换主题：玄漆（汉漆丹砂）',
        keywords: 'theme dark xuanqi oled 玄漆 暗色 汉漆 丹砂 主题',
        icon: FLucideIcons.moon,
        onRun: () => ref
            .read(appSettingsProvider.notifier)
            .updateAppearance(themePreference: DejavuThemePreference.xuanQi),
      ),
      PaletteCommand(
        id: 'act_theme_system',
        group: '视图',
        title: '切换主题：跟随系统（素宣 / 玄漆）',
        keywords: 'theme system auto 跟随系统 自动 主题',
        icon: FLucideIcons.monitor,
        onRun: () => ref
            .read(appSettingsProvider.notifier)
            .updateAppearance(themePreference: DejavuThemePreference.system),
      ),
      PaletteCommand(
        id: 'act_cheatsheet',
        group: '帮助',
        title: '查看快捷键速查表',
        keywords: 'shortcuts help keys hotkeys 快捷键 帮助',
        icon: FLucideIcons.keyboard,
        shortcutHint: '?',
        onRun: () {
          final navContext = Navigator.of(context).context;
          ShortcutsCheatsheetDialog.open(navContext);
        },
      ),
      PaletteCommand(
        id: 'act_feed_gist',
        group: '视图',
        title: '开关列表速览',
        keywords: 'gist 速览 微摘要',
        icon: FLucideIcons.sparkles,
        shortcutHint: 'V',
        onRun: () =>
            ref.read(appSettingsProvider.notifier).toggleFeedGistEnabled(),
      ),
      PaletteCommand(
        id: 'act_unread',
        group: '视图',
        title: '开关「只看未读」筛选',
        keywords: 'unread filter 未读 筛选',
        icon: FLucideIcons.filter,
        shortcutHint: 'U',
        onRun: () {
          final toggle = feedHandle.toggleUnread;
          if (toggle != null) {
            toggle();
          } else {
            ref.read(unreadOnlyProvider.notifier).toggle();
          }
        },
      ),
      PaletteCommand(
        id: 'act_refresh',
        group: '视图',
        title: '强制刷新当前视图',
        keywords: 'refresh reload 刷新',
        icon: FLucideIcons.refreshCw,
        shortcutHint: 'R',
        onRun: () {
          feedHandle.refresh?.call();
          readerHandle.refresh?.call();
        },
      ),
      if (hasSelection) ...<PaletteCommand>[
        PaletteCommand(
          id: 'act_ai_pane',
          group: '阅读',
          title: '展开 / 折叠 AI 摘要侧边栏',
          keywords: 'ai summary studio 摘要 侧栏',
          icon: FLucideIcons.sparkles,
          shortcutHint: 'S',
          onRun: () => ref.read(aiSidePaneOpenProvider.notifier).toggle(),
        ),
        PaletteCommand(
          id: 'act_first_floor',
          group: '阅读',
          title: '跳至首楼（第 1 页）',
          keywords: 'top first floor 首楼 第一页',
          icon: FLucideIcons.arrowUpToLine,
          shortcutHint: 'G G',
          onRun: () => readerHandle.jumpFirstFloor?.call(),
        ),
        PaletteCommand(
          id: 'act_last_page',
          group: '阅读',
          title: '跳至最新末页',
          keywords: 'bottom last page 末页 最新回复',
          icon: FLucideIcons.arrowDownToLine,
          shortcutHint: 'Shift+G',
          onRun: () => readerHandle.jumpLastPage?.call(),
        ),
      ],
      PaletteCommand(
        id: 'act_quick_feedback',
        group: '支持',
        title: '反馈当前页问题（复制脱敏诊断 / 导出 JSON）',
        keywords: 'feedback bug report 反馈 报错 崩溃 诊断 白屏 灰屏',
        icon: FLucideIcons.flag,
        onRun: () {
          final snapshot = readerHandle.currentSnapshot?.call();
          final navCtx = Navigator.of(context, rootNavigator: true).context;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!navCtx.mounted) return;
            unawaited(
              showEditorialQuickFeedback(
                navCtx,
                launch: FeedbackLaunchContext(
                  loadedPosts: snapshot?.loadedPosts ?? const <Post>[],
                ),
              ),
            );
          });
        },
      ),
      for (final board in hiddenRoots)
        PaletteCommand(
          id: 'restore_board_${board.id}',
          group: '已隐藏版块',
          title: '重新启用 ${board.name}（已隐藏）',
          keywords:
              '${board.name} fid${board.id} ${board.subtitle ?? ''} 隐藏 恢复 启用 hidden restore',
          icon: FLucideIcons.eyeOff,
          onRun: () {
            unawaited(() async {
              await ref
                  .read(appSettingsProvider.notifier)
                  .setBoardEnabled(siteId, board.id, true, catalog);
              openWorkspaceBoard(ref, board.id);
            }());
          },
        ),
    ];
  }

  List<PaletteCommand> get _matches =>
      _buildCommands().where((c) => c.matches(_queryController.text)).toList();

  void _submit() {
    if (_pastedForumLink != null) {
      unawaited(_openPastedLink(ForumLinkOpenMode.direct));
      return;
    }
    final matches = _matches;
    if (matches.isEmpty) return;
    _execute(matches[_selectedIndex.clamp(0, matches.length - 1)]);
  }

  void _execute(PaletteCommand cmd) {
    Navigator.of(context).pop();
    cmd.onRun();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final filtered = _matches;
    final safeIdx = filtered.isEmpty
        ? 0
        : _selectedIndex.clamp(0, filtered.length - 1);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 64),
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 492),
        child: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.arrowDown): () {
              if (filtered.isEmpty) return;
              setState(() => _selectedIndex = (safeIdx + 1) % filtered.length);
            },
            const SingleActivator(LogicalKeyboardKey.arrowUp): () {
              if (filtered.isEmpty) return;
              setState(
                () => _selectedIndex =
                    (safeIdx - 1 + filtered.length) % filtered.length,
              );
            },
            const SingleActivator(LogicalKeyboardKey.enter): _submit,
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.of(context).pop(),
          },
          child: DejavuSurface(
            elevated: true,
            borderRadius: DejavuThemeTokens.rMd,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        FLucideIcons.search,
                        size: 16,
                        color: tokens.inkMuted,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          key: const Key('command_palette_input'),
                          controller: _queryController,
                          focusNode: _inputFocus,
                          autofocus: true,
                          style: type.uiLabel.copyWith(fontSize: 14.5),
                          decoration: InputDecoration(
                            hintText: '输入指令、版块名，或粘贴 4D4Y 链接…',
                            hintStyle: TextStyle(color: tokens.inkMuted),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                          onSubmitted: (_) => _submit(),
                        ),
                      ),
                      const KeyCapBadge('Esc'),
                    ],
                  ),
                ),
                Divider(height: 1, color: tokens.borderSubtle),
                if (_pastedForumLink != null)
                  _buildPastedLinkCard(tokens, type, _pastedForumLink!),
                Flexible(
                  child: filtered.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            '未找到匹配指令',
                            style: type.uiLabel.copyWith(
                              color: tokens.inkMuted,
                            ),
                          ),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final cmd = filtered[index];
                            final active = index == safeIdx;
                            return InkWell(
                              onTap: () => _execute(cmd),
                              onHover: (hovered) {
                                if (hovered && _selectedIndex != index) {
                                  setState(() => _selectedIndex = index);
                                }
                              },
                              child: Container(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: active
                                      ? tokens.bgActive
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rSm,
                                  ),
                                ),
                                child: Row(
                                  children: <Widget>[
                                    Icon(
                                      cmd.icon,
                                      size: 15,
                                      color: active
                                          ? tokens.accentPrimary
                                          : tokens.inkSecondary,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        cmd.title,
                                        style: type.uiLabel.copyWith(
                                          fontWeight: active
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      cmd.group,
                                      style: type.metaMono.copyWith(
                                        fontSize: 10.5,
                                        color: tokens.inkMuted,
                                      ),
                                    ),
                                    if (cmd.shortcutHint != null) ...<Widget>[
                                      const SizedBox(width: 8),
                                      KeyCapBadge(cmd.shortcutHint!),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
                Divider(height: 1, color: tokens.borderSubtle),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  color: tokens.bgSubtle.withValues(alpha: 0.55),
                  child: Row(
                    children: <Widget>[
                      const KeyCapBadge('↑↓'),
                      const SizedBox(width: 5),
                      Text(
                        '选择',
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const KeyCapBadge('Enter'),
                      const SizedBox(width: 5),
                      Text(
                        '执行',
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '共 ${filtered.length} 项',
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkMuted,
                        ),
                      ),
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

  Widget _buildPastedLinkCard(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    ForumLinkTarget target,
  ) {
    final info = describeForumLinkTarget(
      target,
      catalog: ref.watch(boardCatalogProvider),
      cachedMeta: _pastedLinkMeta,
    );
    final media = MediaQuery.of(context);
    final stackActions =
        media.size.width < 400 || media.textScaler.scale(14) > 17;
    final infoSection = InkWell(
      onTap: () => unawaited(_openPastedLink(ForumLinkOpenMode.direct)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 6,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                info.badge,
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.accentPrimary,
                ),
              ),
              Text(
                'Enter 直达',
                style: type.metaMono.copyWith(
                  fontSize: 10,
                  color: tokens.inkMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            info.title,
            style: type.uiLabel.copyWith(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: tokens.inkPrimary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            info.subtitle,
            style: type.metaMono.copyWith(
              fontSize: 10.5,
              color: tokens.inkSecondary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (target is ThreadLinkTarget) ...<Widget>[
          EditorialButton(
            key: const Key('command_palette_forum_link_peek_btn'),
            label: '速览',
            variant: EditorialButtonVariant.subtle,
            compact: true,
            onPressed: () => unawaited(_openPastedLink(ForumLinkOpenMode.peek)),
          ),
          const SizedBox(width: 6),
        ],
        FilledButton(
          key: const Key('command_palette_forum_link_open_btn'),
          style: FilledButton.styleFrom(
            backgroundColor: tokens.accentPrimary,
            foregroundColor: tokens.inkOnAccent,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            ),
            elevation: 0,
          ),
          onPressed: () => unawaited(_openPastedLink(ForumLinkOpenMode.direct)),
          child: Text(
            '直达 ↵',
            style: type.uiLabel.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: tokens.inkOnAccent,
            ),
          ),
        ),
      ],
    );
    return Container(
      key: const Key('command_palette_forum_link_card'),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: tokens.accentPrimarySoft,
        border: Border(bottom: BorderSide(color: tokens.accentPrimaryBorder)),
      ),
      child: stackActions
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                infoSection,
                const SizedBox(height: 8),
                Align(alignment: Alignment.centerRight, child: actions),
              ],
            )
          : Row(
              children: <Widget>[
                Expanded(child: infoSection),
                const SizedBox(width: 8),
                actions,
              ],
            ),
    );
  }
}
