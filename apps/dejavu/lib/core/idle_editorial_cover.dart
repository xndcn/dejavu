import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import 'providers.dart';
import 'wordmark.dart';

/// Quiet magazine cover displayed in the desktop Reading Canvas when no thread is selected.
class IdleEditorialCover extends ConsumerStatefulWidget {
  const IdleEditorialCover({
    required this.onSelectThread,
    required this.onOpenIntelligence,
    super.key,
    this.onOpenShortcutsCheatsheet,
  });

  final void Function(ThreadSelection selection) onSelectThread;
  final VoidCallback onOpenIntelligence;
  final VoidCallback? onOpenShortcutsCheatsheet;

  @override
  ConsumerState<IdleEditorialCover> createState() => _IdleEditorialCoverState();
}

class _IdleEditorialCoverState extends ConsumerState<IdleEditorialCover> {
  List<RecentReadEntry> _recent = const <RecentReadEntry>[];
  String? _recapLead;
  String _coverKicker = 'TODAY LIVE CHRONICLE';

  @override
  void initState() {
    super.initState();
    _loadCoverData();
  }

  Future<void> _loadCoverData() async {
    final repo = ref.read(forumRepositoryProvider);
    final catalog = ref.read(boardCatalogProvider);
    final visibleIds = ref.read(visibleRootBoardIdsProvider);
    final visibleSet = visibleIds.toSet();
    final primaryBoardId = visibleIds.firstOrNull;
    final livingStore = ref.read(livingArtifactStoreProvider);
    final recapStore = ref.read(dailyRecapStoreProvider);
    final rawRecent = await repo.loadRecentReadEntries(limit: 12);
    final recent = rawRecent
        .where(
          (e) =>
              visibleSet.isEmpty ||
              e.boardId.isEmpty ||
              visibleSet.contains(catalog.rootOf(e.boardId)),
        )
        .take(3)
        .toList(growable: false);
    final now = DateTime.now();
    final todayKey = localDateKey(now);
    final yesterdayKey = localDateKey(
      DateTime(now.year, now.month, now.day - 1),
    );

    Future<LivingArtifact?> loadScopedDaily(String dateKey) async {
      if (primaryBoardId != null && primaryBoardId.isNotEmpty) {
        final scoped = await livingStore.loadDaily(
          repo.siteId,
          dateKey,
          boardId: primaryBoardId,
        );
        if (scoped != null) return scoped;
      }
      for (final bid in visibleIds.skip(1)) {
        final scoped = await livingStore.loadDaily(
          repo.siteId,
          dateKey,
          boardId: bid,
        );
        if (scoped != null) return scoped;
      }
      final legacy = await livingStore.loadDaily(repo.siteId, dateKey);
      if (legacy != null &&
          primaryBoardId != null &&
          primaryBoardId.isNotEmpty) {
        return legacy.filterLegacyDailyForBoard(primaryBoardId, catalog);
      }
      return legacy;
    }

    String? lead;
    var kicker = 'TODAY LIVE CHRONICLE';
    final todayDaily = await loadScopedDaily(todayKey);
    final todayCatchup = todayDaily?.payload.catchup;
    if (todayCatchup != null && todayCatchup.editions.isNotEmpty) {
      final latest = todayCatchup.editions.last;
      final latestPulse = latest.brief?.pulse
          .replaceAll(RegExp(r'\[T\d+(?:#\d+楼?)?\]'), '')
          .replaceAll(RegExp(r'\s{2,}'), ' ')
          .trim();
      lead = latest.isQuiet
          ? latest.statusLine
          : (latestPulse != null && latestPulse.isNotEmpty
                ? latestPulse
                : (latest.cards.firstOrNull?.gist ??
                      '今日已追平 ${latest.cards.length} 篇讨论'));
      kicker = latest.brief?.isDelta == true ? 'TODAY DELTA' : 'TODAY CATCHUP';
    } else if (todayDaily != null &&
        todayDaily.payload.timelineEntries.isNotEmpty) {
      lead = ThreadSummaryService.extractLeadBrief(
        todayDaily.payload.timelineEntries.first.markdown,
      );
      kicker = 'TODAY LIVE CHRONICLE';
    } else {
      final yDaily = await loadScopedDaily(yesterdayKey);
      final yDayRecap = yDaily?.payload.catchup?.recap;
      if (yDayRecap != null && yDayRecap.dayLine.isNotEmpty) {
        lead = yDayRecap.dayLine;
        kicker = 'YESTERDAY’S RECAP';
      } else if (yDaily != null &&
          (yDaily.payload.recap?.summaryMd.isNotEmpty == true ||
              yDaily.payload.timelineEntries.isNotEmpty)) {
        lead = ThreadSummaryService.extractLeadBrief(
          yDaily.payload.recap?.summaryMd.isNotEmpty == true
              ? yDaily.payload.recap!.summaryMd
              : yDaily.payload.timelineEntries.first.markdown,
        );
        kicker = 'YESTERDAY’S RECAP';
      } else {
        final legacyRecap = await recapStore.load(repo.siteId, yesterdayKey);
        if (legacyRecap != null) {
          lead = ThreadSummaryService.extractLeadBrief(legacyRecap.markdown);
          kicker = 'YESTERDAY’S RECAP';
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _recent = recent;
      _recapLead = lead;
      _coverKicker = kicker;
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<List<String>>(visibleRootBoardIdsProvider, (prev, next) {
      if (prev == null ||
          prev.length != next.length ||
          !Iterable<int>.generate(
            prev.length,
          ).every((i) => prev[i] == next[i])) {
        _loadCoverData();
      }
    });
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final profile = DejavuLayoutProfile.of(context);
    final short = profile.isShortViewport;
    final now = DateTime.now();
    final dateStr =
        '${now.year}年${now.month}月${now.day}日 · ${_weekdayZh(now.weekday)}';
    return ColoredBox(
      color: tokens.bgCanvas,
      child: SafeArea(
        top: !profile.showDesktopTitleBar,
        left: false,
        right: !profile.isDesktopPlatform,
        bottom: !profile.isDesktopPlatform,
        child: Center(
          child: SingleChildScrollView(
            padding: short
                ? const EdgeInsets.symmetric(horizontal: 24, vertical: 18)
                : const EdgeInsets.symmetric(horizontal: 40, vertical: 48),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  EditorialDatelineRule(
                    leading: dateStr.toUpperCase(),
                    trailing:
                        '${ref.watch(forumAdapterProvider).displayName} EDITION',
                  ),
                  SizedBox(height: short ? 8 : 14),
                  DejavuWordmark(
                    size: short ? 34 : 44,
                    style: type.masthead.copyWith(fontSize: short ? 26 : 34),
                  ),
                  SizedBox(height: short ? 4 : 6),
                  Text(
                    '从左侧选择一篇帖子开始沉浸阅读，或翻阅今日活版时间轴与历史回顾。',
                    style: type.quoteBody.copyWith(color: tokens.inkSecondary),
                  ),
                  SizedBox(height: short ? 14 : 26),
                  // Daily Digest teaser card
                  DejavuSurface(
                    padding: EdgeInsets.all(short ? 14 : 18),
                    color: tokens.accentAi.withValues(
                      alpha: tokens.isDark ? 0.11 : 0.055,
                    ),
                    borderColor: tokens.accentAi.withValues(alpha: 0.25),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          FLucideIcons.sparkles,
                          size: 18,
                          color: tokens.accentAi,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                _coverKicker,
                                style: type.microCaps.copyWith(
                                  color: tokens.accentAi,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _recapLead ?? '查看今日活版时间轴与个人回顾',
                                style: type.uiLabel.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        EditorialButton(
                          label: '进入情报中心',
                          compact: true,
                          variant: EditorialButtonVariant.ai,
                          onPressed: widget.onOpenIntelligence,
                        ),
                      ],
                    ),
                  ),
                  if (_recent.isNotEmpty) ...<Widget>[
                    SizedBox(height: short ? 16 : 28),
                    Text('继续上次阅读', style: type.microCaps),
                    SizedBox(height: short ? 6 : 10),
                    DejavuSurface(
                      child: Column(
                        children: <Widget>[
                          for (var i = 0; i < _recent.length; i++) ...<Widget>[
                            if (i > 0)
                              Divider(height: 1, color: tokens.borderSubtle),
                            InkWell(
                              onTap: () {
                                final item = _recent[i];
                                widget.onSelectThread(
                                  ThreadSelection(
                                    threadId: item.threadId,
                                    locator: item.lastReadPostId != null
                                        ? ContainingPost(item.lastReadPostId!)
                                        : const PageNumber(1),
                                    initialTitle: item.title,
                                    boardId: item.boardId,
                                    authorName: item.authorName,
                                    replyCount: item.replyCount,
                                  ),
                                );
                              },
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: short ? 9 : 12,
                                ),
                                child: Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Text(
                                            _recent[i].title,
                                            style: type.uiLabel.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            '${_recent[i].authorName} · ${_recent[i].replyCount} 回复',
                                            style: type.metaMono,
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      FLucideIcons.arrowRight,
                                      size: 14,
                                      color: tokens.inkMuted,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (profile.showKeyboardHints) ...<Widget>[
                    const SizedBox(height: 32),
                    Wrap(
                      spacing: 14,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        const _ShortcutHint('J / K', '切帖'),
                        const _ShortcutHint('Enter', '打开'),
                        const _ShortcutHint('S', 'AI 侧栏'),
                        const _ShortcutHint('T', '切主题'),
                        const _ShortcutHint('Ctrl+K', '指令面板'),
                        InkWell(
                          onTap: widget.onOpenShortcutsCheatsheet,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rXs,
                          ),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 2,
                              vertical: 1,
                            ),
                            child: _ShortcutHint('?', '全部快捷键'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _weekdayZh(int weekday) {
    const names = <String>['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
    return names[(weekday - 1).clamp(0, 6)];
  }
}

class _ShortcutHint extends StatelessWidget {
  const _ShortcutHint(this.keys, this.label);

  final String keys;
  final String label;

  @override
  Widget build(BuildContext context) {
    final type = DejavuTypography.of(context);
    final tokens = DejavuThemeTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        KeyCapBadge(keys),
        const SizedBox(width: 5),
        Text(label, style: type.metaMono.copyWith(color: tokens.inkMuted)),
      ],
    );
  }
}
