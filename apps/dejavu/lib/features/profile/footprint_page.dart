import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import 'profile_widgets.dart';

/// Full local reading footprint page with search, Discovery/Buy&Sell filter, and resume-at-floor.
class FootprintPage extends ConsumerStatefulWidget {
  const FootprintPage({required this.onOpenThread, super.key});

  final ValueChanged<ThreadSelection> onOpenThread;

  @override
  ConsumerState<FootprintPage> createState() => _FootprintPageState();
}

class _FootprintPageState extends ConsumerState<FootprintPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String? _boardFilter;
  List<FootprintItem> _items = const <FootprintItem>[];
  bool _loading = true;
  static const _pageSize = 100;
  int _limit = _pageSize;
  bool _loadingMore = false;
  int _generation = 0;
  bool _hasMore = false;
  StreamSubscription<void>? _readSub;

  @override
  void initState() {
    super.initState();
    _readSub = ref.read(profileStatsStoreProvider).readingChanges.listen((_) {
      if (mounted) unawaited(_load());
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_readSub?.cancel());
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false, bool more = false}) async {
    final generation = ++_generation;
    if (reset) {
      setState(() {
        _limit = _pageSize;
        _loading = true;
      });
    }
    final offset = more ? _items.length : 0;
    final limit = more ? _pageSize : _limit;
    if (more) setState(() => _loadingMore = true);
    final siteId = ref.read(forumRepositoryProvider).siteId;
    final items = await ref
        .read(profileStatsStoreProvider)
        .loadFootprint(
          siteId,
          limit: limit + 1,
          offset: offset,
          boardGroupFilter: _boardFilter,
          searchQuery: _searchCtrl.text,
        );
    if (mounted && generation == _generation) {
      setState(() {
        _hasMore = items.length > limit;
        _items = [if (more) ..._items, ...items.take(limit)];
        _limit = offset + limit;
        _loadingMore = false;
        _loading = false;
      });
    }
  }

  Future<void> _deleteItem(FootprintItem item) async {
    final siteId = ref.read(forumRepositoryProvider).siteId;
    await ref
        .read(profileStatsStoreProvider)
        .deleteFootprintEntry(siteId, item.threadId);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Scaffold(
      backgroundColor: tokens.bgCanvas,
      appBar: AppBar(
        backgroundColor: tokens.bgCanvas,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(
            FLucideIcons.arrowLeft,
            size: 18,
            color: tokens.inkPrimary,
          ),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text('全部阅读足迹', style: type.sectionHeading),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: DejavuThemeTokens.maxReadingWidth,
          ),
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    TextField(
                      controller: _searchCtrl,
                      onChanged: (_) => unawaited(_load(reset: true)),
                      style: type.uiLabel,
                      decoration: InputDecoration(
                        hintText: '搜索读过的标题或作者…',
                        hintStyle: type.uiLabel.copyWith(
                          color: tokens.inkTertiary,
                        ),
                        prefixIcon: Icon(
                          FLucideIcons.search,
                          size: 16,
                          color: tokens.inkTertiary,
                        ),
                        filled: true,
                        fillColor: tokens.bgSurface,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rSm,
                          ),
                          borderSide: BorderSide(color: tokens.borderHairline),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rSm,
                          ),
                          borderSide: BorderSide(color: tokens.borderHairline),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: <Widget>[
                        for (final entry in const <(String?, String)>[
                          (null, '全部版块'),
                          ('2', 'Discovery'),
                          ('6', 'Buy & Sell'),
                        ])
                          _FilterPill(
                            label: entry.$2,
                            selected: _boardFilter == entry.$1,
                            onTap: () {
                              setState(() => _boardFilter = entry.$1);
                              unawaited(_load(reset: true));
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: tokens.borderHairline),
              Expanded(
                child: _loading
                    ? const Center(
                        child: EditorialPulseSkeleton(width: 160, height: 14),
                      )
                    : _items.isEmpty
                    ? const EditorialEmptyState(
                        icon: FLucideIcons.clock,
                        title: '暂无阅读足迹',
                        subtitle: '浏览任意帖子后，这里会自动记录你的阅读断点与时间线。',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                        itemCount: _items.length + (_hasMore ? 1 : 0),
                        separatorBuilder: (_, _) =>
                            Divider(height: 1, color: tokens.borderHairline),
                        itemBuilder: (context, idx) {
                          if (idx == _items.length) {
                            return EditorialButton(
                              label: '加载更多足迹',
                              compact: true,
                              variant: EditorialButtonVariant.subtle,
                              onPressed: _loadingMore
                                  ? null
                                  : () => unawaited(_load(more: true)),
                            );
                          }
                          final item = _items[idx];
                          final isBuySell =
                              item.boardId == '6' || item.boardId == '63';
                          return FootprintThreadRow(
                            title: item.title,
                            boardLabel: boardDisplayLabel(item.boardId),
                            isBuySell: isBuySell,
                            tradeSignal: item.tradeSignal,
                            subtitle:
                                '${item.authorName} · ${formatRelativeMoment(item.lastOpenedAt)} · ${item.replyCount} 回复',
                            onTap: () {
                              FocusScope.of(context).unfocus();
                              widget.onOpenThread(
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
                            trailing: IconButton(
                              tooltip: '移除该条足迹',
                              icon: Icon(
                                FLucideIcons.x,
                                size: 15,
                                color: tokens.inkTertiary,
                              ),
                              onPressed: () => unawaited(_deleteItem(item)),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? tokens.accentEditorialSoft : tokens.bgSurface,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          border: Border.all(
            color: selected
                ? tokens.accentEditorial.withValues(alpha: 0.4)
                : tokens.borderHairline,
          ),
        ),
        child: Text(
          label,
          style: type.uiLabel.copyWith(
            fontSize: 12,
            color: selected ? tokens.accentEditorial : tokens.inkSecondary,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}
