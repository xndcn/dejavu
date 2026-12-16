import 'dart:async';
import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/deferred_work.dart';
import '../../core/providers.dart';
import '../feed/feed_row.dart';

final dailyMemoryProvider = StreamProvider.autoDispose<ReaderMemoryProfile>((
  ref,
) {
  ref.watch(readerMemoryRevisionProvider);
  Timer? expiry;
  ref.onDispose(() => expiry?.cancel());
  final repo = ref.watch(forumRepositoryProvider);
  return ref
      .watch(livingArtifactStoreProvider)
      .watchByKind(repo.siteId, LivingArtifactKind.readerMemory)
      .map((rows) {
        final memory =
            rows
                .where((a) => a.id == ReaderMemoryProfile.artifactId)
                .firstOrNull
                ?.payload
                .readerMemory ??
            const ReaderMemoryProfile();
        final now = repo.now.millisecondsSinceEpoch;
        final current = memory.pruneExpired(now);
        expiry?.cancel();
        if (current.mutedFollows.isNotEmpty) {
          final first = current.mutedFollows
              .map((m) => m.expiresAtMs)
              .reduce((a, b) => a < b ? a : b);
          expiry = Timer(
            Duration(milliseconds: first - now),
            ref.invalidateSelf,
          );
        }
        return current;
      });
});

Future<void> editDailyMemory(
  WidgetRef ref,
  ReaderMemoryProfile Function(ReaderMemoryProfile) change,
) async {
  final context = ref.context;
  final repo = ref.read(forumRepositoryProvider);
  await ref
      .read(livingArtifactStoreProvider)
      .editMemory(repo.siteId, repo.now.millisecondsSinceEpoch, change);
  if (context.mounted) ref.read(readerMemoryRevisionProvider.notifier).bump();
}

class DailyPeekContext {
  const DailyPeekContext(
    this.tid,
    this.title,
    this.board, {
    this.origin = ReadOrigin.dailyBrief,
    this.edition,
    this.follow = false,
    this.transient = false,
    this.topic,
    this.replies,
    this.activity,
  });
  final String tid, title, board;
  final int? replies, activity;
  final String? edition, topic;
  final bool follow, transient;
  final ReadOrigin origin;
  String get direction => shortReadTopic(topic, title);

  factory DailyPeekContext.issue(
    CatchupEdition edition,
    String tid,
    String title,
    String board, {
    bool catalog = false,
    bool? surprise,
    bool? follow,
  }) {
    final brief = edition.brief;
    final selected = brief?.featuredByTid.containsKey(tid) ?? false;
    final discover =
        catalog &&
        edition.hasActivityBreakdown &&
        !selected &&
        edition.cards.every((c) => c.threadId != tid);
    final special = brief?.serendipity
        .where((s) => s.threadIds.contains(tid))
        .firstOrNull;
    final tracking =
        (brief?.followUpdates.any((e) => e.threadId == tid) ?? false) ||
        (brief?.quietFollowRefs.any((e) => e.threadId == tid) ?? false);
    final ref = brief?.threadRefs.values
        .where((r) => r.threadId == tid)
        .firstOrNull;
    final row = edition.rest.where((r) => r.threadId == tid).firstOrNull;
    return DailyPeekContext(
      tid,
      title,
      board,
      edition: edition.id,
      topic: special?.topic,
      follow: !discover && (follow ?? tracking),
      activity: row != null && row.lastPostAtMs > 0
          ? row.lastPostAtMs
          : ref?.lastPostAtMs,
      replies:
          row?.totalReplies ??
          ref?.totalReplies ??
          brief?.freshThreads
              .where((e) => e.threadId == tid)
              .firstOrNull
              ?.replyCount,
      origin: discover
          ? ReadOrigin.dailyCatalog
          : (surprise ?? special != null)
          ? ReadOrigin.dailySerendipity
          : ReadOrigin.dailyBrief,
    );
  }
}

typedef OpenDailyPeek =
    void Function(DailyPeekContext target, int? floor, String? pid);

class DailyReads extends InheritedWidget {
  const DailyReads({
    required this.read,
    required this.open,
    required super.child,
    super.key,
  });
  final Set<String> read;
  final OpenDailyPeek open;
  static DailyReads? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DailyReads>();
  static bool caught(BuildContext context, String tid) =>
      of(context)?.read.contains(tid) ?? false;
  @override
  bool updateShouldNotify(DailyReads old) => old.read != read;
}

class DailyReadingLayer extends ConsumerStatefulWidget {
  const DailyReadingLayer({
    required this.payload,
    this.footprints = const [],
    required this.open,
    required this.child,
    super.key,
  });
  final DailyCatchupPayload? payload;
  final List<AgentDailyFootprintDetail> footprints;
  final OpenDailyPeek open;
  final Widget child;
  @override
  ConsumerState<DailyReadingLayer> createState() => DailyReadingLayerState();
}

class DailyReadingLayerState extends ConsumerState<DailyReadingLayer> {
  StreamSubscription<Map<String, ReadProgress>>? _states;
  StreamSubscription<Map<String, int>>? _activity;
  IdleTask? _idle;
  Map<String, int> _frozen = {}, _live = {};
  Map<String, ReadProgress> _progress = {};
  Set<String> _read = {};
  List<String>? _ids;
  final _queue = <PeekReadReceipt, String>{};
  Timer? _timer;
  bool _saving = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(DailyReadingLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.payload, widget.payload) ||
        !identical(oldWidget.footprints, widget.footprints)) {
      _schedule();
    }
  }

  void _schedule() {
    _idle?.cancel();
    _idle = runWhenIdle(() {
      final payload = widget.payload;
      final ids = <String>{};
      _frozen = {};
      void add(String id, [int? ms]) {
        if (id.isEmpty) return;
        ids.add(id);
        if (ms != null && ms > (_frozen[id] ?? 0)) _frozen[id] = ms;
      }

      for (final e in payload?.editions ?? const <CatchupEdition>[]) {
        for (final row in e.rest) {
          add(row.threadId, row.lastPostAtMs);
        }
        for (final c in e.cards) {
          add(c.threadId);
        }
        final b = e.brief;
        if (b == null) continue;
        for (final t in b.threadRefs.values) {
          add(t.threadId, t.lastPostAtMs);
        }
        for (final id in b.featuredByTid.keys) {
          add(id);
        }
        for (final i in b.imageRefs.values) {
          add(i.threadId ?? '');
        }
      }
      for (final fp in widget.footprints) {
        add(fp.threadId);
      }
      final recap = payload?.recap;
      if (recap != null) {
        for (final e in recap.readUpdates) {
          add(e.threadId);
        }
        for (final e in recap.quietReads) {
          add(e.threadId);
        }
        for (final e in recap.missed) {
          add(e.threadId);
        }
        for (final e in recap.tomorrow) {
          add(e.threadId);
        }
      }
      if (_ids?.length == ids.length && ids.containsAll(_ids!)) {
        _update();
        return;
      }
      unawaited(_states?.cancel());
      unawaited(_activity?.cancel());
      final keys = _ids = ids.toList();
      _progress = {};
      _live = {};
      _update();
      if (keys.isEmpty) return;
      final repo = ref.read(forumRepositoryProvider);
      _states = repo.watchReadStates(keys).listen((value) {
        if (mounted && identical(keys, _ids)) {
          _progress = value;
          // A historical unread action invalidates the previous drawer's pill.
          for (final receipt in _queue.keys.toList()) {
            final row = value[receipt.threadId];
            if (row != null &&
                row.markedUnread &&
                row.readVersion > receipt.after.readVersion) {
              invalidate(receipt.threadId);
            }
          }
          _update();
        }
      });
      _activity = repo.watchThreadActivity(keys).listen((value) {
        if (mounted && identical(keys, _ids)) {
          _live = value;
          _update();
        }
      });
    });
  }

  void _update() {
    final next = <String>{};
    for (final e in _progress.entries) {
      final live = _live[e.key] ?? 0;
      final frozen = _frozen[e.key] ?? 0;
      final last = live > frozen ? live : frozen;
      if (last > 0 &&
          readVisualStateAt(last, e.value) == ThreadReadVisualState.caughtUp) {
        next.add(e.key);
      }
    }
    if (next.length != _read.length || !next.containsAll(_read)) {
      setState(() => _read = next);
    }
  }

  void offer(PeekReadReceipt receipt, String title) {
    if (!mounted) return;
    setState(() => _queue[receipt] = title);
    if (_queue.length == 1) _start();
  }

  void invalidate(String id) {
    if (_queue.isEmpty) return;
    final current = _queue.keys.first;
    setState(() => _queue.removeWhere((r, _) => r.threadId == id));
    if (!_queue.containsKey(current)) _start();
  }

  void _start() {
    _timer?.cancel();
    if (_queue.isEmpty && _notice == null) return;
    _timer = Timer(const Duration(milliseconds: 4500), () {
      if (!mounted) return;
      setState(() {
        if (_notice != null) {
          _notice = null;
        } else if (_queue.isNotEmpty) {
          _queue.remove(_queue.keys.first);
        }
      });
      _start();
    });
  }

  Future<void> _undo(PeekReadReceipt receipt) async {
    if (_saving) return;
    _timer?.cancel();
    setState(() => _saving = true);
    try {
      final ok = await ref
          .read(forumRepositoryProvider)
          .restoreReadSnapshot(receipt);
      if (!mounted) return;
      setState(() {
        _queue.remove(receipt);
        if (!ok) _notice = '已有新的阅读进度';
      });
    } catch (_) {
      if (mounted) setState(() => _notice = '撤销失败，请重试');
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        _start();
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _idle?.cancel();
    unawaited(_states?.cancel());
    unawaited(_activity?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entry = _queue.entries.firstOrNull;
    final t = DejavuThemeTokens.of(context);
    return DailyReads(
      read: _read,
      open: widget.open,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (entry != null || _notice != null)
            Positioned(
              left: 12,
              right: 12,
              bottom:
                  MediaQuery.viewInsetsOf(context).bottom +
                  (MediaQuery.sizeOf(context).width < 760 ? 84 : 20),
              child: SafeArea(
                top: false,
                child: Center(
                  child: Material(
                    color: t.bgSurface,
                    shape: StadiumBorder(
                      side: BorderSide(color: t.semanticPositiveBorder),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const ReadCheck(),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Text(
                                _notice ??
                                    '已自动标为已读 · ${_quotedTitle(entry!.value)}',
                                style: DejavuTypography.of(context).uiLabel,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (entry != null)
                            DailyAction(
                              '撤销',
                              _saving ? null : () => _undo(entry.key),
                              description: '撤销自动已读',
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String _quotedTitle(String title) {
  final text = title.trim().replaceAll(RegExp(r'\s+'), ' ').characters;
  return '「${text.take(10)}${text.length > 10 ? '…' : ''}」';
}

/// Reserve the same 12dp on unread rows without an invisible semantic node.
class DailyReadSlot extends StatelessWidget {
  const DailyReadSlot(this.read, {super.key});
  final bool read;
  @override
  Widget build(BuildContext context) =>
      SizedBox.square(dimension: 12, child: read ? const ReadCheck() : null);
}

class ReadCheck extends StatelessWidget {
  const ReadCheck({super.key});
  @override
  Widget build(BuildContext context) => Icon(
    FLucideIcons.check,
    semanticLabel: '已读',
    size: 12,
    color: DejavuThemeTokens.of(context).semanticPositive,
  );
}

/// The painted pill is smaller than its hit target. A state and its undo
/// affordance always share one focus stop and one semantic action.
class DailyAction extends StatelessWidget {
  const DailyAction(
    this.label,
    this.action, {
    this.ai = false,
    this.icon,
    this.confirmed = false,
    this.undo = false,
    this.description,
    super.key,
  });
  final String label;
  final VoidCallback? action;
  final bool ai, confirmed, undo;
  final String? description;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final color = confirmed
        ? t.semanticPositive
        : ai
        ? t.accentAi
        : t.inkSecondary;
    final radius = BorderRadius.circular(5);
    final meaning = description ?? (undo ? '$label，撤销' : label);
    final style = DejavuTypography.of(context).uiLabel.copyWith(
      fontSize: 11.5,
      fontWeight: confirmed || undo ? FontWeight.w600 : FontWeight.w500,
      color: color,
      height: 1.3,
    );
    return Tooltip(
      message: meaning,
      excludeFromSemantics: true,
      child: Semantics(
        label: meaning,
        button: true,
        enabled: action != null,
        onTap: action,
        excludeSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: action,
            borderRadius: radius,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: MediaQuery.sizeOf(context).width >= 760 ? 28 : 36,
              ),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : DejavuMotion.micro(context),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    color: confirmed
                        ? t.semanticPositiveSoft
                        : undo && ai
                        ? t.accentAiSoft
                        : undo
                        ? t.bgActive
                        : t.bgSurface,
                    border: Border.all(
                      color: confirmed
                          ? t.semanticPositiveBorder
                          : ai
                          ? t.accentAiBorder
                          : t.borderSubtle,
                    ),
                  ),
                  child: DefaultTextStyle(
                    style: style,
                    softWrap: false,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (icon != null) ...[
                          Icon(icon, size: 12, color: color),
                          const SizedBox(width: 4),
                        ],
                        Text(label),
                        if (undo) ...[const Text(' · '), const Text('撤销')],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// De-emphasize the paper and rule only. Body and controls retain contrast.
class SerendipityPaper extends ConsumerWidget {
  const SerendipityPaper(this.tid, {required this.child, super.key});
  final String tid;
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reduced = ref.watch(
      dailyMemoryProvider.select((p) => p.asData?.value.feedback(tid) == false),
    );
    final t = DejavuThemeTokens.of(context);
    return Material(
      color: reduced ? t.bgSubtle : t.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        side: BorderSide(color: reduced ? t.borderSubtle : t.accentAiBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class EditorialSerendipityFootBar extends ConsumerWidget {
  const EditorialSerendipityFootBar(
    this.target, {
    this.compact = false,
    super.key,
  });
  final DailyPeekContext target;
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final memory = ref.watch(dailyMemoryProvider).asData?.value;
    final choice = memory?.feedback(target.tid);
    final t = DejavuThemeTokens.of(context);
    final today = localDateKey(ref.read(forumRepositoryProvider).now.toLocal());
    final hit =
        memory?.discoveries.any(
          (e) => e.dateKey == today && e.threadId == target.tid && !e.resolved,
        ) ??
        false;
    void change(bool? value) => unawaited(
      editDailyMemory(
        ref,
        (p) => p.setFeedback(target.tid, target.direction, target.title, value),
      ),
    );
    if (compact && choice != null) {
      return DailyAction(
        choice ? '已对味' : '已少推',
        () => change(null),
        ai: choice,
        undo: true,
        description: choice ? '已对味，撤销破茧反馈' : '已少推，撤销降权',
      );
    }
    final text = switch (choice) {
      true => '✦ 已记入破茧方向 · ${target.direction}',
      false => '已记入降权',
      null =>
        compact
            ? ''
            : hit
            ? '已记破茧阅读 · 次日回顾可确认'
            : '这次跨界选稿合胃口吗？',
    };
    return Container(
      decoration: compact
          ? null
          : BoxDecoration(
              color: choice == true ? t.accentAiSoft : t.bgSubtle,
              border: Border(top: BorderSide(color: t.borderSubtle)),
            ),
      padding: compact
          ? null
          : const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Wrap(
        spacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (text.isNotEmpty)
            Text(
              text,
              style: DejavuTypography.of(context).uiLabel.copyWith(
                fontSize: 11.5,
                color: choice == true ? t.accentAi : t.inkSecondary,
              ),
            ),
          if (choice == null)
            Wrap(
              spacing: 5,
              children: [
                DailyAction(
                  compact ? '✦ 对味' : '✦ 多看这类',
                  () => change(true),
                  ai: true,
                  description: '破茧选稿，多看这类',
                ),
                DailyAction(
                  compact ? '少推' : '少推这类',
                  () => change(false),
                  description: '破茧选稿，少推这类',
                ),
              ],
            )
          else
            DailyAction(
              '撤销',
              () => change(null),
              ai: choice,
              description: '撤销破茧反馈',
            ),
        ],
      ),
    );
  }
}

class DailyFollowActions extends ConsumerStatefulWidget {
  const DailyFollowActions({
    required this.item,
    required this.child,
    super.key,
  });
  final BriefFollowUpdate item;
  final Widget child;
  @override
  ConsumerState<DailyFollowActions> createState() => _DailyFollowActionsState();
}

class _DailyFollowActionsState extends ConsumerState<DailyFollowActions> {
  bool hover = false, focus = false;
  Future<void> mute(bool value) {
    final now = ref.read(forumRepositoryProvider).now.millisecondsSinceEpoch;
    return editDailyMemory(
      ref,
      (p) => p.setMuted(widget.item.threadId, widget.item.title, now, value),
    );
  }

  Future<void> menu() async {
    final item = widget.item;
    final repo = ref.read(forumRepositoryProvider);
    final checkpoint = await repo.loadReadProgress(item.threadId);
    if (!mounted) return;
    final read =
        DailyReads.caught(context, item.threadId) && checkpoint != null;
    final result = await showEditorialAdaptiveSheet<bool>(
      context: context,
      builder: (ctx, _) => EditorialSheetContainer(
        title: item.title,
        child: Wrap(
          children: [
            DailyAction(
              read ? '已读' : '标已读',
              () => Navigator.pop(ctx, true),
              confirmed: read,
              undo: read,
              icon: FLucideIcons.check,
            ),
            DailyAction(
              '不再追此帖',
              () => Navigator.pop(ctx, false),
              icon: FLucideIcons.bellOff,
            ),
          ],
        ),
      ),
    );
    if (!mounted || result == null) return;
    if (!result) {
      await mute(true);
      return;
    }
    if (read) {
      await repo.markThreadUnread(checkpoint);
      return;
    }
    final meta = await repo.cachedThread(item.threadId);
    if (meta != null) {
      if (checkpoint?.caughtUpAt(meta.lastPostAt.millisecondsSinceEpoch) ==
          true) {
        return;
      }
      await repo.markPeekRead(
        threadId: item.threadId,
        expected: checkpoint,
        replyCount: meta.replyCount,
        lastActivityMs: meta.lastPostAt.millisecondsSinceEpoch,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final t = DejavuThemeTokens.of(context);
    final now = ref.read(forumRepositoryProvider).now.millisecondsSinceEpoch;
    final muted =
        ref
            .watch(dailyMemoryProvider)
            .asData
            ?.value
            .muted(item.threadId, now) ??
        false;
    if (muted) {
      return ColoredBox(
        color: t.bgSubtle,
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            InkWell(
              onTap: () => DailyReads.of(context)?.open(
                DailyPeekContext(
                  item.threadId,
                  item.title,
                  item.boardId,
                  follow: true,
                ),
                item.jumpFloor,
                item.jumpPostId,
              ),
              child: Text(
                '已停止追踪『${shortReadTopic(null, item.title)}』 · 14 天内不推',
                style: DejavuTypography.of(
                  context,
                ).uiLabel.copyWith(color: t.inkSecondary),
              ),
            ),
            DailyAction('撤销', () => mute(false), description: '恢复追踪此帖'),
          ],
        ),
      );
    }
    final desktop = MediaQuery.sizeOf(context).width >= 760;
    return Focus(
      onFocusChange: (v) => setState(() => focus = v),
      child: MouseRegion(
        onEnter: (_) => setState(() => hover = true),
        onExit: (_) => setState(() => hover = false),
        child: GestureDetector(
          onLongPress: menu,
          child: Row(
            children: [
              Expanded(child: widget.child),
              if (desktop)
                SizedBox(
                  width: 34,
                  child: Visibility(
                    visible: hover || focus,
                    maintainSize: true,
                    maintainState: true,
                    maintainAnimation: true,
                    child: Tooltip(
                      message: '不再追此帖',
                      child: InkWell(
                        onTap: () => mute(true),
                        child: SizedBox(
                          height: 36,
                          child: Icon(
                            FLucideIcons.bellOff,
                            size: 15,
                            color: t.inkSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
