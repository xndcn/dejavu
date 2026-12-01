import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/board_scope_picker.dart';
import '../../core/providers.dart';
import 'profile_widgets.dart';

/// Full local reading footprint page with search, Discovery/Buy&Sell filter, and saved reading positions.
class FootprintPage extends ConsumerStatefulWidget {
  const FootprintPage({required this.onOpenThread, super.key});

  final ValueChanged<ThreadSelection> onOpenThread;

  @override
  ConsumerState<FootprintPage> createState() => _FootprintPageState();
}

class _FootprintPageState extends ConsumerState<FootprintPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  BoardScope _scope = const BoardScope.all();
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
          scope: _scope,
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
                    BoardScopePicker(
                      catalog: ref.watch(boardCatalogProvider),
                      scope: _scope,
                      activeVariant: EditorialButtonVariant.primary,
                      onChanged: (next) {
                        setState(() => _scope = next);
                        unawaited(_load(reset: true));
                      },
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
                          final isBuySell = ref
                              .watch(tradeExtensionProvider)
                              .applies(item.boardId);
                          return FootprintThreadRow(
                            title: item.title,
                            boardLabel: ref
                                .read(boardCatalogProvider)
                                .label(item.boardId),
                            isBuySell: isBuySell,
                            tradeSignal: item.tradeSignal,
                            subtitle:
                                '${item.authorName} · ${formatRelativeMoment(item.lastOpenedAt)} · ${item.replyCount} 回复',
                            onTap: () {
                              FocusScope.of(context).unfocus();
                              widget.onOpenThread(
                                ThreadSelection(
                                  threadId: item.threadId,
                                  locator: threadTitleLocator(
                                    ref,
                                    item.lastReadPostId,
                                  ),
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
