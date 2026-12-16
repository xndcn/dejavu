import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../collections/archive_toolbar_widgets.dart';
import '../reader/reader_sheets.dart';
import 'inbox_controller.dart';
import 'reply_notices.dart';

class ReplyHistoryPane extends StatefulWidget {
  const ReplyHistoryPane({
    super.key,
    required this.box,
    required this.cursor,
    required this.group,
    required this.split,
    required this.onClose,
    required this.onOpen,
    required this.onTopic,
  });
  final InboxState box;
  final NoticeHistoryCursor cursor;
  final NoticeGroup group;
  final bool split;
  final VoidCallback onClose, onTopic;
  final ValueChanged<ThreadNotice> onOpen;
  @override
  State<ReplyHistoryPane> createState() => _ReplyHistoryPaneState();
}

class _ReplyHistoryPaneState extends State<ReplyHistoryPane> {
  NoticeHistoryCursor get cursor => widget.cursor;
  late final _search = TextEditingController(text: cursor.query)
    ..addListener(_onEditingValue);
  late String _pendingQuery = cursor.query;
  late final _scroll = ScrollController(
    initialScrollOffset: cursor.offset,
    keepScrollOffset: false,
  )..addListener(_storeOffset);
  Timer? _debounce;
  int _generation = 0;
  int _revision = -1;
  bool _privacy = false;
  bool _failed = false;
  NoticeHistoryPage? _result;

  void _storeOffset() {
    if (_scroll.hasClients) cursor.offset = _scroll.offset;
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(ReplyHistoryPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_privacy != widget.box.privacy) {
      _debounce?.cancel();
      _pendingQuery = cursor.query = '';
      _search.clear();
      _result = null;
      _reset();
    } else if (_revision != widget.box.noticeRevision) {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _reset({int page = 1}) {
    cursor.page = page;
    cursor.anchorKey = null;
    cursor.offset = 0;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_load());
  }

  Future<void> _load() async {
    final gen = ++_generation;
    final box = widget.box;
    _revision = box.noticeRevision;
    _privacy = box.privacy;
    final anchor = cursor.anchorKey;
    try {
      final result = await box.repo.loadNoticeHistory(
        box.owner,
        cursor.threadId,
        page: cursor.page,
        filter: cursor.filter,
        query: cursor.query,
        oldestFirst: cursor.oldestFirst,
        privacy: _privacy,
        anchorKey: anchor,
      );
      if (!mounted || gen != _generation || box.disposed) return;
      final moved = cursor.page != result.page;
      setState(() {
        cursor.page = result.page;
        cursor.anchorKey = null;
        _result = result;
        _failed = false;
      });
      if (moved) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || gen != _generation || !_scroll.hasClients) return;
          _scroll.jumpTo(
            result.items.lastOrNull?.notice.noticeKey == anchor
                ? _scroll.position.maxScrollExtent
                : 0,
          );
        });
      }
    } catch (_) {
      if (mounted && gen == _generation) setState(() => _failed = true);
    }
  }

  // IMEs can commit by clearing the composing range without changing text.
  // A text-only onChanged callback misses that transition.
  void _onEditingValue() {
    final value = _search.value;
    if (value.isComposingRangeValid && !value.composing.isCollapsed) {
      _debounce?.cancel();
      _pendingQuery = cursor.query;
      return;
    }
    final query = value.text.trim();
    if (query == _pendingQuery) return;
    _pendingQuery = query;
    _debounce?.cancel();
    if (query == cursor.query) return;
    void apply() {
      if (!mounted) return;
      cursor.query = query;
      _reset();
    }

    if (query.isEmpty) {
      apply();
    } else {
      _debounce = Timer(const Duration(milliseconds: 180), apply);
    }
  }

  void _filter(NoticeFilter filter) {
    if (cursor.filter == filter) return;
    setState(() {
      cursor.filter = filter;
      _result = null;
      _reset();
    });
  }

  Widget _filters(DejavuThemeTokens c, DejavuTypography t) {
    final g = widget.group;
    Widget tab(NoticeFilter filter, String label, int count) {
      final on = filter == cursor.filter;
      final ink = on ? c.accentPrimary : c.inkSecondary;
      return Flexible(
        child: Semantics(
          selected: on,
          button: true,
          child: InkWell(
            key: ValueKey('notice-filter-${filter.name}'),
            onTap: () => _filter(filter),
            child: Container(
              height: 45,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: on ? ink : Colors.transparent,
                    width: 2,
                  ),
                ),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: t.uiLabel.copyWith(
                        color: ink,
                        fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '$count',
                      style: t.metaMono.copyWith(color: ink, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          tab(NoticeFilter.all, '全部', g.total),
          const SizedBox(width: 7),
          tab(NoticeFilter.unread, '未读', g.unread),
          const SizedBox(width: 7),
          tab(NoticeFilter.read, '已读', g.read),
        ],
      ),
    );
  }

  Widget _body() {
    final data = _result;
    if (_failed) {
      return SingleChildScrollView(
        child: EditorialEmptyState(
          title: '无法读取本机记录',
          actionLabel: '重试',
          onAction: _load,
        ),
      );
    }
    if (data == null) return const Center(child: CircularProgressIndicator());
    if (data.items.isEmpty) {
      final searching = cursor.query.isNotEmpty;
      return SingleChildScrollView(
        child: EditorialEmptyState(
          icon: FLucideIcons.search,
          title: searching ? '没找到匹配的回复' : '暂无符合条件的回复',
          actionLabel: searching ? '清空搜索' : '查看全部',
          onAction: searching ? _clear : () => _filter(NoticeFilter.all),
        ),
      );
    }
    final now = DateTime.now();
    final items = data.items;
    final days = items.map((e) => noticeDay(e.notice, now)).toList();
    return ListView.builder(
      controller: _scroll,
      key: const Key('notice-history-rows'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
        widget.split ? 28 : 18,
        8,
        widget.split ? 28 : 18,
        16,
      ),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final first = i == 0 || days[i] != days[i - 1];
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (first) ReplyDayHeader(days[i]),
            ReplyTimelineEntry(
              key: ValueKey('history-${items[i].notice.noticeKey}'),
              entry: items[i],
              split: widget.split,
              privacy: widget.box.privacy,
              first: first,
              last: i == items.length - 1 || days[i] != days[i + 1],
              onOpen: (notice) {
                cursor.anchorKey = notice.noticeKey;
                widget.onOpen(notice);
              },
            ),
          ],
        );
      },
    );
  }

  void _clear() {
    _search.clear();
    setState(() {});
  }

  Widget _pager(
    NoticeHistoryPage data,
    DejavuThemeTokens c,
    DejavuTypography t,
  ) {
    final page = data.page;
    final pages =
        (data.total + noticeHistoryPageSize - 1) ~/ noticeHistoryPageSize;
    String range(int index) =>
        '${(index - 1) * noticeHistoryPageSize + 1}–${(index * noticeHistoryPageSize).clamp(1, data.total)} / ${data.total}';
    void go(int value) {
      if (!mounted) return;
      FocusManager.instance.primaryFocus?.unfocus();
      _reset(page: value);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 6, 2),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  range(page),
                  style: t.metaMono.copyWith(color: c.inkSecondary),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: '上一页',
            icon: const Icon(FLucideIcons.chevronLeft, size: 17),
            onPressed: page > 1 ? () => go(page - 1) : null,
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, maxWidth: 110),
            child: InkWell(
              key: const Key('notice-jump-page'),
              onTap: pages <= 1
                  ? null
                  : () => showHapticPageScrubberSheet(
                      context,
                      currentPage: page,
                      totalPages: pages,
                      floorRange: range,
                      onJumpToPage: go,
                      onJumpToLastPage: () => go(pages),
                      firstPageLabel: '首页',
                    ),
              child: SizedBox(
                height: 44,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$page / $pages',
                        style: t.metaMono.copyWith(color: c.inkPrimary),
                      ),
                      if (pages > 1) ...[
                        const SizedBox(width: 5),
                        Icon(
                          FLucideIcons.chevronDown,
                          size: 15,
                          color: c.inkSecondary,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: '下一页',
            icon: const Icon(FLucideIcons.chevronRight, size: 17),
            onPressed: page < pages ? () => go(page + 1) : null,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DejavuThemeTokens.of(context);
    final t = DejavuTypography.of(context);
    final data = _result;
    return Material(
      color: c.bgCanvas,
      child: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: LayoutBuilder(
              builder: (context, b) {
                final short = b.maxHeight < 400;
                final keyboardOnly = b.maxHeight < 230;
                final back = IconButton(
                  tooltip: '返回提醒',
                  onPressed: widget.onClose,
                  icon: Icon(
                    FLucideIcons.arrowLeft,
                    color: c.inkSecondary,
                    size: 19,
                  ),
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Material(
                      color: c.bgSurface,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!short) ...[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 6, 16, 0),
                              child: Row(
                                children: [
                                  back,
                                  Expanded(
                                    child: Text(
                                      '回复记录',
                                      style: t.masthead.copyWith(fontSize: 19),
                                    ),
                                  ),
                                  OpenNoticeTopic(onTap: widget.onTopic),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(20, 8, 18, 8),
                              child: Text(
                                widget.group.latest.title,
                                style: t.feedTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                          if (!keyboardOnly) ...[
                            if (short)
                              Row(
                                children: [
                                  back,
                                  Expanded(child: _filters(c, t)),
                                  IconButton(
                                    tooltip: '打开原帖',
                                    onPressed: widget.onTopic,
                                    icon: Icon(
                                      FLucideIcons.arrowUpRight,
                                      color: c.inkSecondary,
                                      size: 17,
                                    ),
                                  ),
                                ],
                              )
                            else
                              _filters(c, t),
                            Divider(height: 1, color: c.borderSubtle),
                          ],
                          Row(
                            key: const Key('notice-search-toolbar'),
                            children: [
                              if (keyboardOnly) back,
                              Expanded(
                                child: EditorialArchiveSearchBar(
                                  controller: _search,
                                  query: _search.text,
                                  fieldKey: const Key('notice-search'),
                                  hintText: widget.box.privacy
                                      ? '日期、时间'
                                      : '作者、日期、正文',
                                  onChanged: (_) => setState(() {}),
                                  onClear: _clear,
                                ),
                              ),
                              Tooltip(
                                message: cursor.oldestFirst
                                    ? '最早优先，切换到最新优先'
                                    : '最新优先，切换到最早优先',
                                child: InkWell(
                                  key: const Key('notice-sort'),
                                  onTap: () {
                                    setState(() {
                                      cursor.oldestFirst = !cursor.oldestFirst;
                                      _reset();
                                    });
                                  },
                                  child: Container(
                                    constraints: const BoxConstraints(
                                      minHeight: 44,
                                      minWidth: 44,
                                    ),
                                    padding: const EdgeInsets.only(right: 14),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          FLucideIcons.arrowUpDown,
                                          size: 15,
                                          color: c.inkSecondary,
                                        ),
                                        if (!short) ...[
                                          const SizedBox(width: 6),
                                          Text(
                                            cursor.oldestFirst
                                                ? '最早优先'
                                                : '最新优先',
                                            style: t.uiLabel.copyWith(
                                              fontSize: 12,
                                              color: c.inkSecondary,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Divider(height: 1, color: c.borderSubtle),
                        ],
                      ),
                    ),
                    Expanded(child: _body()),
                    if (!keyboardOnly && data != null && data.total > 0)
                      Material(
                        color: c.bgSurface,
                        child: Column(
                          children: [
                            Divider(height: 1, color: c.borderSubtle),
                            _pager(data, c, t),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
