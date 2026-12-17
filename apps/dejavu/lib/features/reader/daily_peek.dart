part of 'thread_peek_sheet.dart';

class _PeekVisit {
  _PeekVisit(this.daily);
  final DailyPeekContext? daily;
  bool ready = false,
      caught = false,
      suppressed = false,
      automatic = false,
      busy = false,
      closed = false,
      transferred = false,
      hit = false,
      offered = false;
  bool gesture = false, bottom = false, interrupted = false;
  int ticks = 0;
  double? offset;
  int? count, activity;
  String? error, location;
  int get threshold => bottom ? 60 : 120;
  int get remaining => ((threshold - ticks) / 20).ceil().clamp(1, 6);
  Post? tail;
  ThreadPage? page;
  PeekReadReceipt? receipt;
  void Function(PeekReadReceipt, String)? onUndo;
  void offer() {
    if (closed &&
        !transferred &&
        !offered &&
        automatic &&
        !busy &&
        receipt != null) {
      offered = true;
      scheduleMicrotask(
        () => onUndo?.call(receipt!, page?.title ?? daily!.title),
      );
    }
  }
}

/// Proof uses server floor numbers, not list indices or the number of widgets.
Post? coveredPeekTail(
  ThreadPage page,
  List<Post> displayed,
  int replies,
  ReadProgress? checkpoint, {
  int limit = 5,
}) {
  if (replies < 0 ||
      page.page != page.totalPages ||
      page.page < 1 ||
      displayed.isEmpty ||
      displayed.length > limit ||
      page.posts.any((p) => p.isDeleted || p.floor == null || p.id.isEmpty)) {
    return null;
  }
  final all = page.posts;
  if (all.isEmpty ||
      all.last.floor != replies + 1 ||
      all.map((p) => p.id).toSet().length != all.length) {
    return null;
  }
  for (var i = 1; i < all.length; i++) {
    if (all[i].floor != all[i - 1].floor! + 1 ||
        all[i].sortKey <= all[i - 1].sortKey) {
      return null;
    }
  }
  final visible = displayed.where((p) => !p.isDeleted).map((p) => p.id).toSet();
  if (page.page == 1 &&
      all.first.floor == 1 &&
      all.length <= limit &&
      all.every((p) => visible.contains(p.id))) {
    return all.last;
  }
  if (checkpoint?.lastReadPostId == null) return null;
  final pos = all.indexWhere(
    (p) =>
        p.id == checkpoint!.lastReadPostId &&
        p.sortKey == checkpoint.lastReadSortKey,
  );
  if (pos < 0 || pos == all.length - 1) return null;
  return all.skip(pos + 1).every((p) => visible.contains(p.id))
      ? all.last
      : null;
}

extension _DailyPeek on _ThreadPeekBodyState {
  Future<void> _ready(ThreadPage page, int generation) async {
    _tick?.cancel();
    final v = _visit;
    final daily = v.daily!;
    final repo = ref.read(forumRepositoryProvider);
    v.ready = false;
    if (daily.transient ||
        page.threadId != daily.tid ||
        page.posts.isEmpty ||
        page.posts.every((p) => p.isDeleted)) {
      return;
    }
    ThreadSummary? meta;
    try {
      meta = await repo.cachedThread(page.threadId);
    } catch (_) {
      return;
    }
    if (!mounted ||
        generation != _loadGen ||
        !identical(_page, page) ||
        _error != null ||
        _entering) {
      return;
    }
    final count = math.max(daily.replies ?? -1, meta?.replyCount ?? -1);
    final activity = math.max(
      daily.activity ?? 0,
      meta?.lastPostAt.millisecondsSinceEpoch ?? 0,
    );
    final shown = _selectPreviewPosts(page);
    if (shown.isEmpty ||
        count < 0 ||
        activity <= 0 ||
        page.totalPages < page.page ||
        page.page < 1) {
      return;
    }
    if (_activeTargetFloor != null || _activeTarget.postId != null) {
      final target = _resolveExplicitFocusPostId(page);
      if (target == null || !shown.any((p) => p.id == target)) return;
    }
    if (v.page != page || v.count != count || v.activity != activity) {
      v.ticks = 0;
      v.bottom = false;
      v.gesture = false;
    }
    v.onUndo = widget.onPeekUndo;
    v.page = page;
    v.count = count;
    v.activity = activity;
    if (v.receipt != null && v.receipt!.after.lastOpenedAtMs < activity) {
      v.receipt = null;
      v.automatic = false;
      v.suppressed = true;
      final latest = await repo.loadReadProgress(daily.tid);
      if (!mounted ||
          _visit != v ||
          generation != _loadGen ||
          !identical(_page, page)) {
        return;
      }
      _readProgress = latest;
    }
    // A manually saved reminder survives cursory reopens until an explicit
    // mark or a real reader visit. A normal snapshot undo is visit-local.
    if (_readProgress?.markedUnread == true) v.suppressed = true;
    v.caught =
        v.receipt != null || (_readProgress?.caughtUpAt(activity) ?? false);
    v.tail = _activeTarget.authorId != null
        ? null
        : coveredPeekTail(
            page,
            shown,
            count,
            _readProgress,
            limit: _ThreadPeekBodyState._maxPreviewFloors,
          );
    final focus = _resolveFocusPostId(
      page,
      ref.read(appSettingsProvider).resumeReadingPosition,
    );
    final floor =
        shown.where((e) => e.id == focus).firstOrNull?.floor ??
        _activeTargetFloor ??
        shown.first.floor;
    if (v.tail != null && page.page == 1 && shown.length == count + 1) {
      v.location = count == 0 ? '全帖仅主楼' : '全帖 ${count + 1} 楼';
    } else if (v.tail != null) {
      final previous = page.posts.indexWhere(
        (e) => e.id == _readProgress?.lastReadPostId,
      );
      v.location = '新增 ${page.posts.length - previous - 1} 楼';
    } else {
      v.location = [
        if (floor != null) '定位 #$floor',
        '第 ${page.page}/${page.totalPages} 页',
      ].join(' · ');
    }
    _remaining.value = v.remaining;
    v.ready = true;
    _refreshVisit(v);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          generation != _loadGen ||
          !identical(page, _page) ||
          _visit != v ||
          _entering ||
          !v.ready) {
        return;
      }
      final ctrl = _effectiveScrollController;
      if (v.offset != null && ctrl.hasClients) {
        ctrl.jumpTo(v.offset!.clamp(0, ctrl.position.maxScrollExtent));
        v.offset = null;
      }
      final route = ModalRoute.of(context);
      if (route == null || !route.isActive) return;
      var previous = 0;
      _tick = Timer.periodic(const Duration(milliseconds: 50), (timer) {
        final elapsed = timer.tick - previous;
        previous = timer.tick;
        if (!mounted ||
            v != _visit ||
            !v.ready ||
            _entering ||
            !route.isActive) {
          timer.cancel();
          return;
        }
        if (!_foreground ||
            _pushing ||
            !route.isCurrent ||
            route.animation?.status != AnimationStatus.completed ||
            !ctrl.hasClients ||
            ctrl.position.viewportDimension <= 0) {
          return;
        }
        // A suspended isolate can resume with a periodic timer whose tick
        // jumped over the entire background interval.
        v.ticks += v.interrupted ? 1 : elapsed;
        v.interrupted = false;
        if (daily.origin == ReadOrigin.dailySerendipity &&
            !v.hit &&
            v.ticks >= 400 &&
            classifyRead(
              origin: daily.origin,
              previewSeconds: v.ticks ~/ 20,
            ).serendipityHit) {
          v.hit = true;
          final hit = SerendipityRead(
            localDateKey(repo.now.toLocal()),
            daily.tid,
            daily.board.isNotEmpty ? daily.board : page.boardId ?? '',
            daily.direction,
            '速览满 20 秒',
          );
          unawaited(
            editDailyMemory(ref, (p) => p.recordDiscovery(hit)).catchError((
              Object _,
            ) {
              v.hit = false;
            }),
          );
        }
        if (v.tail != null &&
            !v.caught &&
            !v.suppressed &&
            !v.busy &&
            v.receipt == null) {
          final threshold = v.threshold;
          _remaining.value = v.remaining;
          _progress.value = (v.ticks / threshold).clamp(0, 1);
          if (v.ticks >= threshold) unawaited(_mark(v, true));
        } else if (daily.origin != ReadOrigin.dailySerendipity || v.hit) {
          timer.cancel();
        }
      });
    });
  }

  bool _onPreviewScroll(ScrollNotification n) {
    if (_visit.daily == null ||
        n.depth != 0 ||
        n.metrics.axis != Axis.vertical) {
      return false;
    }
    if (n is ScrollStartNotification) _visit.gesture = n.dragDetails != null;
    if (n is UserScrollNotification && n.direction != ScrollDirection.idle) {
      _visit.gesture = true;
    }
    if (n is ScrollUpdateNotification &&
        (n.dragDetails != null || _visit.gesture) &&
        (n.scrollDelta ?? 0) > 0 &&
        n.metrics.maxScrollExtent > 0 &&
        n.metrics.extentAfter <= 0.5) {
      _visit.bottom = true;
      if (_foreground &&
          _visit.ticks >= 60 &&
          _visit.tail != null &&
          !_visit.suppressed) {
        unawaited(_mark(_visit, true));
      }
    }
    if (n is ScrollEndNotification) _visit.gesture = false;
    return false;
  }

  Future<void> _mark(_PeekVisit v, bool auto) async {
    if (!v.ready ||
        v.busy ||
        v.caught ||
        v.receipt != null ||
        v != _visit ||
        _entering) {
      return;
    }
    v.busy = true;
    v.error = null;
    _refreshVisit(v);
    final daily = v.daily!;
    try {
      final result = await ref
          .read(forumRepositoryProvider)
          .markPeekRead(
            threadId: daily.tid,
            expected: _readProgress,
            replyCount: v.count!,
            origin: daily.origin,
            lastActivityMs: v.activity,
            coveredTail: v.tail,
          );
      if (result == null) {
        v.ready = false;
        v.error = '进度已更新';
        v.suppressed = true;
        return;
      }
      v.receipt = result;
      v.automatic = auto;
      v.caught = true;
    } catch (_) {
      v.error = '标记失败';
      v.suppressed = true;
    } finally {
      v.busy = false;
      v.offer();
      _refreshVisit(v);
    }
  }

  Future<void> _undoVisit(_PeekVisit v) async {
    if (v.busy || !v.ready || !v.caught || v != _visit || _entering) return;
    final receipt = v.receipt;
    final expected = _readProgress;
    v.busy = true;
    v.error = null;
    _refreshVisit(v);
    final repo = ref.read(forumRepositoryProvider);
    try {
      final ok = receipt != null
          ? await repo.restoreReadSnapshot(receipt)
          : expected != null && await repo.markThreadUnread(expected);
      v.suppressed = true;
      v.automatic = false;
      v.receipt = null;
      if (ok) {
        v.caught = false;
        final progress = await repo.loadReadProgress(v.daily!.tid);
        if (mounted && _visit == v) _readProgress = progress;
      } else {
        v.ready = false;
        v.error = '已有新的阅读进度';
      }
    } catch (_) {
      v.error = '撤销失败，请重试';
    } finally {
      v.busy = false;
      v.offer();
      _refreshVisit(v);
    }
  }

  Widget _dailyBar(bool resume) {
    final v = _visit;
    final daily = v.daily!;
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final auto = v.ready && !v.caught && !v.suppressed && v.tail != null;
    final tracking = daily.follow && v.ready;
    final now = ref.read(forumRepositoryProvider).now.millisecondsSinceEpoch;
    final muted =
        tracking &&
        (ref.watch(dailyMemoryProvider).asData?.value.muted(daily.tid, now) ??
            false);
    final enabled = v.ready && !v.busy && !_entering;
    final mark = DailyAction(
      v.automatic
          ? '自动已读'
          : v.caught
          ? '已读'
          : '标已读',
      !enabled
          ? null
          : v.caught
          ? () => _undoVisit(v)
          : () => _mark(v, false),
      key: const Key('daily_peek_read'),
      confirmed: v.caught,
      undo: v.caught,
      description: v.caught
          ? (v.receipt == null ? '已读，恢复未读并保留阅读位置' : '撤销本次已读')
          : '标已读',
      icon: FLucideIcons.check,
    );
    final extra = v.ready && daily.origin == ReadOrigin.dailySerendipity
        ? EditorialSerendipityFootBar(daily, compact: true)
        : tracking
        ? DailyAction(
            muted ? '恢复追踪' : '不再追',
            () => editDailyMemory(
              ref,
              (p) => p.setMuted(daily.tid, daily.title, now, !muted),
            ),
            icon: FLucideIcons.bellOff,
          )
        : null;
    final style = type.uiLabel.copyWith(
      fontSize: 11.5,
      color: t.inkSecondary,
      height: 1.35,
    );
    final mono = type.metaMono.copyWith(
      fontSize: 11.5,
      color: t.inkSecondary,
      height: 1.35,
    );
    final location = Row(
      key: const Key('daily_peek_location'),
      children: [
        Icon(FLucideIcons.compass, size: 13, color: t.accentPrimary),
        const SizedBox(width: 5),
        Flexible(
          child: ValueListenableBuilder<int>(
            valueListenable: _remaining,
            builder: (_, seconds, _) => Text.rich(
              TextSpan(
                text: v.error ?? v.location ?? _landingSummary(resume),
                children: [
                  if (auto && v.error == null) ...[
                    TextSpan(text: ' · ${seconds}s', style: mono),
                    const TextSpan(text: ' 自动已读'),
                  ] else if (v.suppressed && v.error == null && !v.caught)
                    const TextSpan(text: ' · 本次不再自动已读'),
                ],
              ),
              style: style,
            ),
          ),
        ),
      ],
    );
    return Stack(
      children: [
        Container(
          key: const Key('daily_peek_strip'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: t.bgSubtle,
            border: Border(bottom: BorderSide(color: t.borderSubtle)),
          ),
          child: LayoutBuilder(
            builder: (context, c) {
              // Reserve the longest read action even while counting down, so
              // confirming a read never moves a feedback button onto a new line.
              final em = MediaQuery.textScalerOf(context).scale(11.5);
              final stackExtra =
                  extra != null &&
                  c.maxWidth < (tracking ? 82 + 23 * em : 112 + 24 * em);
              // The countdown and undo notice can wrap while the confirmed
              // location fits on one line. Keep the body anchored in all three states.
              final reserveTwoLines =
                  v.tail != null && c.maxWidth < 56 + 16 * em;
              final primary = ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: reserveTwoLines
                      ? 2 * (em * style.height!).ceilToDouble()
                      : 0,
                ),
                child: Row(
                  children: [
                    Expanded(child: location),
                    const SizedBox(width: 6),
                    mark,
                    if (extra != null && !stackExtra) ...[
                      const SizedBox(width: 5),
                      extra,
                    ],
                  ],
                ),
              );
              if (!stackExtra) return primary;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [primary, extra],
              );
            },
          ),
        ),
        if (auto && !MediaQuery.disableAnimationsOf(context))
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: 2,
            child: ValueListenableBuilder<double>(
              valueListenable: _progress,
              builder: (context, value, _) => FractionallySizedBox(
                widthFactor: value,
                alignment: Alignment.centerLeft,
                child: ColoredBox(color: t.semanticPositive),
              ),
            ),
          ),
      ],
    );
  }
}
