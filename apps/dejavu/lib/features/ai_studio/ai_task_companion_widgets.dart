import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai_task_orchestrator.dart';
import 'ai_studio_ui_bridge.dart';

/// Reusable breathing status indicator dot obeying `disableAnimations`:
/// - running -> `accentAi` gentle pulse
/// - unread completed -> calm solid `semanticPositive`
class AiStatusBreathingDot extends StatefulWidget {
  const AiStatusBreathingDot({
    required this.running,
    this.size = 6.0,
    this.color,
    super.key,
  });

  final bool running;
  final double size;
  final Color? color;

  @override
  State<AiStatusBreathingDot> createState() => _AiStatusBreathingDotState();
}

class _AiStatusBreathingDotState extends State<AiStatusBreathingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant AiStatusBreathingDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.running != widget.running) {
      _sync();
    }
  }

  void _sync() {
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (widget.running && !reduce) {
      if (!_controller.isAnimating) {
        unawaited(_controller.repeat(reverse: true));
      }
    } else {
      _controller.stop();
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final baseColor =
        widget.color ??
        (widget.running ? tokens.accentAi : tokens.semanticPositive);

    if (!widget.running || reduce) {
      return Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(color: baseColor, shape: BoxShape.circle),
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = Curves.easeInOutSine.transform(_controller.value);
        final alpha = 0.42 + 0.58 * t;
        return Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            color: baseColor.withValues(alpha: alpha),
            shape: BoxShape.circle,
          ),
        );
      },
    );
  }
}

/// Editorial Companion Pill ("印记底囊" · Plan A) rendered:
/// - on Compact mobile Feed / Me tabs (`8px` above the floating bottom bar,
///   maxWidth `320px`, height `36px`, `rPill`), sliding in sync with bottom nav;
/// - on Compact mobile Reader bottom-left (compact mode, showing only tasks
///   other than the current thread so it never duplicates the reader capsule).
class AiCompanionPill extends ConsumerStatefulWidget {
  const AiCompanionPill({
    required this.onNavigateTask,
    required this.onOpenQueue,
    this.excludeThreadId,
    this.compactReaderDock = false,
    this.maxWidth = 320,
    super.key,
  });

  final ValueChanged<AiManagedTask> onNavigateTask;
  final VoidCallback onOpenQueue;
  final String? excludeThreadId;
  final bool compactReaderDock;
  final double maxWidth;

  @override
  ConsumerState<AiCompanionPill> createState() => _AiCompanionPillState();
}

class _AiCompanionPillState extends ConsumerState<AiCompanionPill> {
  Timer? _ticker;

  void _syncTicker(bool hasRunning) {
    final reduce = mounted && MediaQuery.disableAnimationsOf(context);
    if (hasRunning && !reduce) {
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  List<AiManagedTask> _filterTasks(List<AiManagedTask> source) {
    final exclude = widget.excludeThreadId;
    if (exclude == null || exclude.isEmpty) return source;
    return source
        .where(
          (t) => !(t.kind.isThreadTask && t.targetRoute.threadId == exclude),
        )
        .toList();
  }

  String _formatSeconds(int ms) {
    final sec = (ms / 1000).floor().clamp(0, 9999);
    return '${sec}s';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final state = ref.watch(aiTaskOrchestratorProvider);

    if (state.pillCollapsed) {
      _syncTicker(false);
      return const SizedBox.shrink();
    }

    final running = _filterTasks(state.runningTasks);
    final unread = _filterTasks(state.unreadCompletedTasks);
    _syncTicker(running.isNotEmpty);

    if (running.isEmpty && unread.isEmpty) {
      return const SizedBox.shrink();
    }

    final isRunningMode = running.isNotEmpty;
    final primary = isRunningMode ? running.first : unread.first;
    final multiRunning = running.length >= 2;
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final elapsedStr = _formatSeconds(primary.liveElapsedMs(nowMs));
    final stepRatio = primary.stepRatioLabel;

    final String labelText;
    final String actionText;
    if (isRunningMode) {
      if (multiRunning) {
        final ratioPart = stepRatio.isNotEmpty ? ' $stepRatio' : '';
        labelText = widget.compactReaderDock
            ? '${running.length} 项进行中'
            : '${running.length} 项任务 · ${primary.shortTitle}$ratioPart';
        actionText = '队列 ▾';
      } else {
        final parts = <String>[
          primary.shortTitle,
          if (stepRatio.isNotEmpty) stepRatio,
          if (!widget.compactReaderDock) elapsedStr,
        ];
        labelText = parts.join(' · ');
        actionText = '查看 ›';
      }
    } else {
      labelText = unread.length > 1
          ? '${unread.length} 项研究已成稿'
          : primary.kind == AiTaskKind.memoryDream
          ? _memoryCompletion(primary)
          : '${primary.shortTitle}已成稿';
      actionText = unread.length > 1
          ? '队列 ▾'
          : primary.kind == AiTaskKind.memoryDream
          ? '查看 ›'
          : '阅读 ↗';
    }

    final borderColor = isRunningMode
        ? tokens.accentAiBorder
        : tokens.semanticPositiveBorder;
    final actionColor = isRunningMode
        ? tokens.accentAi
        : tokens.semanticPositive;
    final hairlinePhase = isRunningMode
        ? liveAiPhase(primary.ledger)
        : EditorialAiProgressPhase.idle;

    void handlePrimaryTap() {
      unawaited(HapticFeedback.selectionClick());
      if (multiRunning || (!isRunningMode && unread.length > 1)) {
        widget.onOpenQueue();
      } else {
        ref.read(aiTaskOrchestratorProvider.notifier).markTaskRead(primary.id);
        widget.onNavigateTask(primary);
      }
    }

    void handleDismiss() {
      unawaited(HapticFeedback.selectionClick());
      ref.read(aiTaskOrchestratorProvider.notifier).collapsePill();
    }

    return Dismissible(
      key: ValueKey<String>(
        'ai_companion_pill_dismiss_${isRunningMode ? 'run' : 'done'}_${primary.id}',
      ),
      direction: DismissDirection.horizontal,
      onDismissed: (_) => handleDismiss(),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: widget.maxWidth,
          minHeight: 36,
          maxHeight: 36,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          child: DecoratedBox(
            key: const Key('ai_companion_pill'),
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
              border: Border.all(color: borderColor),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: tokens.floatingShadowColor,
                  blurRadius: tokens.isDark ? 16 : 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Stack(
              children: <Widget>[
                if (tokens.isDark)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 1,
                    child: ColoredBox(color: tokens.floatingTopHighlight),
                  ),
                if (isRunningMode)
                  Positioned(
                    top: 0,
                    left: 12,
                    right: 12,
                    height: 2,
                    child: EditorialAiHairline(phase: hairlinePhase),
                  ),
                Material(
                  type: MaterialType.transparency,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Flexible(
                        child: InkWell(
                          key: const Key('ai_companion_pill_body'),
                          onTap: handlePrimaryTap,
                          borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(DejavuThemeTokens.rPill),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
                            child: SizedBox(
                              height: 36,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  if (isRunningMode)
                                    const AiStatusBreathingDot(
                                      running: true,
                                      size: 6,
                                    )
                                  else
                                    Icon(
                                      FLucideIcons.check,
                                      size: 13,
                                      color: tokens.semanticPositive,
                                    ),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: Text(
                                      labelText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: type.metaMono.copyWith(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: tokens.inkPrimary,
                                      ),
                                    ),
                                  ),
                                  if (!widget.compactReaderDock ||
                                      widget.maxWidth >= 148) ...<Widget>[
                                    const SizedBox(width: 8),
                                    Text(
                                      actionText,
                                      maxLines: 1,
                                      softWrap: false,
                                      style: type.uiLabel.copyWith(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: actionColor,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 14,
                        color: tokens.borderSubtle,
                      ),
                      InkWell(
                        key: const Key('ai_companion_pill_close'),
                        onTap: handleDismiss,
                        borderRadius: const BorderRadius.horizontal(
                          right: Radius.circular(DejavuThemeTokens.rPill),
                        ),
                        child: SizedBox(
                          width: 32,
                          height: 36,
                          child: Icon(
                            FLucideIcons.x,
                            size: 13,
                            color: tokens.inkMuted,
                          ),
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
}

/// 26px desktop title-bar companion capsule matching the `Ctrl+K` search pill
/// height inside `DejavuDesktopTitleBar`. Clicking opens a 360px anchored
/// top-right task queue popover that obeys strict `Esc`-first dismissal.
class DesktopTitleBarAiPill extends ConsumerStatefulWidget {
  const DesktopTitleBarAiPill({required this.onNavigateTask, super.key});

  final ValueChanged<AiManagedTask> onNavigateTask;

  static bool get hasActivePopover =>
      _DesktopTitleBarAiPillState.hasActivePopover;

  static bool dismissActivePopover() =>
      _DesktopTitleBarAiPillState.dismissActivePopover();

  @override
  ConsumerState<DesktopTitleBarAiPill> createState() =>
      _DesktopTitleBarAiPillState();
}

class _DesktopTitleBarAiPillState extends ConsumerState<DesktopTitleBarAiPill> {
  static final List<VoidCallback> _activeDismissers = <VoidCallback>[];
  static bool get hasActivePopover => _activeDismissers.isNotEmpty;
  static bool dismissActivePopover() {
    if (_activeDismissers.isEmpty) return false;
    _activeDismissers.last();
    return true;
  }

  final LayerLink _layerLink = LayerLink();
  OverlayEntry? _popoverEntry;
  Timer? _ticker;
  bool _hovered = false;

  void _syncTicker(bool hasRunning) {
    final reduce = mounted && MediaQuery.disableAnimationsOf(context);
    if (hasRunning && !reduce) {
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  void _closePopover({bool notify = true}) {
    final entry = _popoverEntry;
    if (entry == null) return;
    _popoverEntry = null;
    _activeDismissers.remove(_closePopover);
    entry.remove();
    if (notify && mounted) setState(() {});
  }

  void _togglePopover() {
    if (_popoverEntry != null) {
      _closePopover();
      return;
    }
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final entry = OverlayEntry(
      builder: (overlayCtx) => Stack(
        children: <Widget>[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _closePopover,
              child: const SizedBox.expand(),
            ),
          ),
          Positioned(
            top: 46,
            right: 14,
            width: 360,
            child: Material(
              type: MaterialType.transparency,
              child: _DesktopTaskQueuePopoverCard(
                onNavigateTask: (task) {
                  _closePopover();
                  widget.onNavigateTask(task);
                },
                onClose: _closePopover,
              ),
            ),
          ),
        ],
      ),
    );

    _popoverEntry = entry;
    _activeDismissers.add(_closePopover);
    overlay.insert(entry);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _closePopover(notify: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final state = ref.watch(aiTaskOrchestratorProvider);

    final running = state.runningTasks;
    final unread = state.unreadCompletedTasks;
    final interrupted = state.interruptedTasks;
    _syncTicker(running.isNotEmpty);

    if (running.isEmpty && unread.isEmpty && interrupted.isEmpty) {
      if (_popoverEntry != null && state.tasks.isEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _closePopover());
      }
      return const SizedBox.shrink();
    }

    final isRunning = running.isNotEmpty;
    final isUnread = !isRunning && unread.isNotEmpty;
    final primary = isRunning
        ? running.first
        : isUnread
        ? unread.first
        : interrupted.first;

    final String label;
    if (isRunning) {
      if (running.length > 1) {
        final ratio = primary.stepRatioLabel;
        label =
            '${running.length} 项 AI · ${primary.shortTitle}${ratio.isNotEmpty ? ' $ratio' : ''}';
      } else {
        final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
        final sec = (primary.liveElapsedMs(nowMs) / 1000).floor();
        final ratio = primary.stepRatioLabel;
        label = ratio.isNotEmpty
            ? '${primary.shortTitle} · $ratio · ${sec}s'
            : '${primary.shortTitle} · ${sec}s';
      }
    } else if (isUnread) {
      label = unread.length > 1
          ? '${unread.length} 项已成稿'
          : primary.kind == AiTaskKind.memoryDream
          ? _memoryCompletion(primary)
          : '${primary.shortTitle}已成稿';
    } else {
      label = interrupted.length > 1
          ? '${interrupted.length} 项中断待续'
          : '1 项中断待续';
    }

    final bgColor = isRunning
        ? tokens.accentAiSoft
        : isUnread
        ? tokens.semanticPositiveSoft
        : tokens.semanticDangerSoft;
    final borderColor = isRunning
        ? tokens.accentAiBorder
        : isUnread
        ? tokens.semanticPositiveBorder
        : tokens.semanticDangerBorder;
    final fgColor = isRunning
        ? tokens.accentAi
        : isUnread
        ? tokens.semanticPositive
        : tokens.semanticDanger;
    final hairlinePhase = isRunning
        ? liveAiPhase(primary.ledger)
        : EditorialAiProgressPhase.idle;

    return CompositedTransformTarget(
      link: _layerLink,
      child: Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Tooltip(
          message:
              '查看 AI 后台任务队列 (${state.activeCount}/${state.maxConcurrency})',
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: GestureDetector(
              key: const Key('desktop_titlebar_ai_pill'),
              onTap: _togglePopover,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                child: AnimatedContainer(
                  duration: DejavuMotion.micro(context),
                  height: 26,
                  constraints: const BoxConstraints(maxWidth: 230),
                  decoration: BoxDecoration(
                    color: _hovered || _popoverEntry != null
                        ? Color.alphaBlend(
                            fgColor.withValues(alpha: 0.08),
                            bgColor,
                          )
                        : bgColor,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    border: Border.all(color: borderColor),
                  ),
                  child: Stack(
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (isRunning)
                                AiStatusBreathingDot(
                                  running: true,
                                  size: 5.5,
                                  color: fgColor,
                                )
                              else
                                Icon(
                                  isUnread
                                      ? FLucideIcons.check
                                      : FLucideIcons.circleAlert,
                                  size: 11.5,
                                  color: fgColor,
                                ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: type.metaMono.copyWith(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.inkPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                _popoverEntry != null
                                    ? FLucideIcons.chevronUp
                                    : FLucideIcons.chevronDown,
                                size: 11,
                                color: fgColor,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (isRunning)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: 2,
                          child: EditorialAiHairline(phase: hairlinePhase),
                        ),
                    ],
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

class _DesktopTaskQueuePopoverCard extends StatelessWidget {
  const _DesktopTaskQueuePopoverCard({
    required this.onNavigateTask,
    required this.onClose,
  });

  final ValueChanged<AiManagedTask> onNavigateTask;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return ClipRRect(
      key: const Key('desktop_ai_queue_popover'),
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
          border: Border.all(
            color: tokens.isDark ? tokens.borderStrong : tokens.borderSubtle,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: tokens.floatingShadowColor,
              blurRadius: tokens.isDark ? 28 : 20,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Stack(
          children: <Widget>[
            if (tokens.isDark)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 1,
                child: ColoredBox(color: tokens.floatingTopHighlight),
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 460),
              child: AiTaskQueuePanel(
                isPopover: true,
                onNavigateTask: onNavigateTask,
                onClose: onClose,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Presents the adaptive AI Task Queue Sheet (mobile bottom sheet / wide dialog).
Future<void> showAiTaskQueueSheet(
  BuildContext context, {
  required ValueChanged<AiManagedTask> onNavigateTask,
}) {
  return showEditorialAdaptiveSheet<void>(
    context: context,
    desktopMaxWidth: 440,
    builder: (ctx, isDialog) => EditorialSheetContainer(
      title: 'AI 任务队列',
      subtitle: '切页或后台续跑 · 最多 3 项并发',
      isDialog: isDialog,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.65,
        ),
        child: AiTaskQueuePanel(
          isPopover: false,
          onNavigateTask: (task) {
            Navigator.of(ctx).pop();
            onNavigateTask(task);
          },
          onClose: () => Navigator.of(ctx).pop(),
        ),
      ),
    ),
  );
}

/// Shared body for both the mobile queue sheet and desktop 360px popover.
class AiTaskQueuePanel extends ConsumerStatefulWidget {
  const AiTaskQueuePanel({
    required this.onNavigateTask,
    required this.onClose,
    this.isPopover = false,
    super.key,
  });

  final ValueChanged<AiManagedTask> onNavigateTask;
  final VoidCallback onClose;
  final bool isPopover;

  @override
  ConsumerState<AiTaskQueuePanel> createState() => _AiTaskQueuePanelState();
}

class _AiTaskQueuePanelState extends ConsumerState<AiTaskQueuePanel> {
  Timer? _ticker;

  void _syncTicker(bool hasRunning) {
    final reduce = mounted && MediaQuery.disableAnimationsOf(context);
    if (hasRunning && !reduce) {
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final state = ref.watch(aiTaskOrchestratorProvider);
    final orchestrator = ref.read(aiTaskOrchestratorProvider.notifier);

    final running = state.runningTasks;
    final unread = state.unreadCompletedTasks;
    final interrupted = state.interruptedTasks;
    final otherRecent = state.recentTerminalTasks
        .where((t) => !t.isInterrupted && !(t.isCompleted && t.unreadCompleted))
        .take(4)
        .toList();
    _syncTicker(running.isNotEmpty);

    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    return Column(
      key: const Key('ai_task_queue_panel'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (widget.isPopover) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
            child: Row(
              children: <Widget>[
                Icon(FLucideIcons.sparkles, size: 14, color: tokens.accentAi),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'AI 任务队列',
                    style: type.uiLabel.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _SlotBadge(
                  active: state.activeCount,
                  max: state.maxConcurrency,
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: '关闭 (Esc)',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onClose,
                  icon: Icon(FLucideIcons.x, size: 14, color: tokens.inkMuted),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: tokens.borderSubtle),
        ] else ...<Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: <Widget>[
                Text('活跃并发槽位', style: type.microCaps),
                const Spacer(),
                _SlotBadge(
                  active: state.activeCount,
                  max: state.maxConcurrency,
                ),
              ],
            ),
          ),
        ],
        if (running.isEmpty &&
            unread.isEmpty &&
            interrupted.isEmpty &&
            otherRecent.isEmpty)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              '当前暂无运行中或待查看的 AI 任务。发起 AI 日报、AI 搜索或单帖脉络总结后，可自由切页并在后台续跑。',
              style: type.quoteBody.copyWith(color: tokens.inkMuted),
            ),
          )
        else
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.fromLTRB(
                widget.isPopover ? 12 : 0,
                widget.isPopover ? 10 : 0,
                widget.isPopover ? 12 : 0,
                widget.isPopover ? 12 : 4,
              ),
              children: <Widget>[
                if (running.isNotEmpty) ...<Widget>[
                  Text('运行中（${running.length}）', style: type.microCaps),
                  const SizedBox(height: 6),
                  for (final task in running)
                    _QueueTaskRow(
                      task: task,
                      nowMs: nowMs,
                      onOpen: () {
                        orchestrator.markTaskRead(task.id);
                        widget.onNavigateTask(task);
                      },
                      onStop: () => orchestrator.cancel(task.id),
                    ),
                ],
                if (unread.isNotEmpty) ...<Widget>[
                  if (running.isNotEmpty) const SizedBox(height: 10),
                  Text('已成稿待看（${unread.length}）', style: type.microCaps),
                  const SizedBox(height: 6),
                  for (final task in unread)
                    _QueueTaskRow(
                      task: task,
                      nowMs: nowMs,
                      onOpen: () {
                        orchestrator.markTaskRead(task.id);
                        widget.onNavigateTask(task);
                      },
                      onDismiss: () => orchestrator.markTaskRead(task.id),
                    ),
                ],
                if (interrupted.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  Text('意外中断（可重跑）', style: type.microCaps),
                  const SizedBox(height: 6),
                  for (final task in interrupted)
                    _QueueTaskRow(
                      task: task,
                      nowMs: nowMs,
                      onOpen: () => widget.onNavigateTask(task),
                      onReplay: task.kind == AiTaskKind.memoryDream
                          ? null
                          : () => unawaited(
                              orchestrator.replayInterruptedTask(task.id),
                            ),
                      onDismiss: () => orchestrator.dismissTask(task.id),
                    ),
                ],
                if (otherRecent.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  Text('近期记录', style: type.microCaps),
                  const SizedBox(height: 6),
                  for (final task in otherRecent)
                    _QueueTaskRow(
                      task: task,
                      nowMs: nowMs,
                      onOpen: () => widget.onNavigateTask(task),
                      onDismiss: () => orchestrator.dismissTask(task.id),
                    ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _SlotBadge extends StatelessWidget {
  const _SlotBadge({required this.active, required this.max});

  final int active;
  final int max;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final full = active >= max;
    final fg = full
        ? tokens.semanticWarning
        : active > 0
        ? tokens.accentAi
        : tokens.inkMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: tokens.softTint(fg),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
        border: Border.all(color: tokens.softBorder(fg)),
      ),
      child: Text(
        '$active / $max',
        style: type.metaMono.copyWith(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

class _QueueTaskRow extends StatelessWidget {
  const _QueueTaskRow({
    required this.task,
    required this.nowMs,
    required this.onOpen,
    this.onStop,
    this.onReplay,
    this.onDismiss,
  });

  final AiManagedTask task;
  final int nowMs;
  final VoidCallback onOpen;
  final VoidCallback? onStop;
  final VoidCallback? onReplay;
  final VoidCallback? onDismiss;

  String _kindBadge(AiTaskKind kind) => switch (kind) {
    AiTaskKind.dailyDelta || AiTaskKind.dailyHistorical => '日报',
    AiTaskKind.artifactQa => '日报追问',
    AiTaskKind.globalQa => 'AI 搜索',
    AiTaskKind.threadSummary => '单帖总结',
    AiTaskKind.threadQa => '追问本帖',
    AiTaskKind.threadFollowups => '推荐追问',
    AiTaskKind.memberProfile => '人物画像',
    AiTaskKind.imageReading => 'AI 读图',
    AiTaskKind.memberProfileQa => '画像追问',
    AiTaskKind.memoryDream => '阅读记忆',
  };

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final sec = (task.liveElapsedMs(nowMs) / 1000).toStringAsFixed(1);
    final ratio = task.stepRatioLabel;

    final statusColor = switch (task.status) {
      AiTaskStatus.running => tokens.accentAi,
      AiTaskStatus.completed => tokens.semanticPositive,
      AiTaskStatus.failed || AiTaskStatus.interrupted => tokens.semanticDanger,
      AiTaskStatus.cancelled => tokens.inkMuted,
    };

    final subtitle = switch (task.status) {
      AiTaskStatus.running =>
        '${task.currentStepHeadline}${ratio.isNotEmpty ? ' · $ratio' : ''} · ${sec}s',
      AiTaskStatus.completed =>
        task.kind == AiTaskKind.memoryDream
            ? _memoryCompletion(task)
            : '已成稿 · 用时 ${sec}s',
      AiTaskStatus.interrupted => task.currentStepHeadline,
      AiTaskStatus.failed =>
        task.errorText.isNotEmpty ? task.errorText : '执行失败',
      AiTaskStatus.cancelled => '已手动停止 · ${sec}s',
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        child: Container(
          key: Key('ai_queue_row_${task.id}'),
          decoration: BoxDecoration(
            color: tokens.bgCanvas,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            border: Border.all(
              color: task.isRunning
                  ? tokens.accentAiBorder
                  : (task.isCompleted && task.unreadCompleted)
                  ? tokens.semanticPositiveBorder
                  : tokens.borderSubtle,
            ),
          ),
          child: Stack(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(11, 9, 10, 9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        if (task.isRunning)
                          const AiStatusBreathingDot(running: true, size: 6)
                        else
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: statusColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.softTint(statusColor),
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                          ),
                          child: Text(
                            _kindBadge(task.kind),
                            style: type.metaMono.copyWith(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: statusColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            task.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.uiLabel.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      alignment: WrapAlignment.end,
                      children: <Widget>[
                        EditorialButton(
                          label: task.isRunning ? '查看进度' : '打开源页',
                          compact: true,
                          variant: EditorialButtonVariant.subtle,
                          onPressed: onOpen,
                        ),
                        if (onStop != null)
                          EditorialButton(
                            key: Key('ai_queue_stop_${task.id}'),
                            label: '停止',
                            icon: FLucideIcons.square,
                            compact: true,
                            variant: EditorialButtonVariant.ghost,
                            onPressed: onStop,
                          ),
                        if (onReplay != null)
                          EditorialButton(
                            key: Key('ai_queue_replay_${task.id}'),
                            label: '一键重跑',
                            icon: FLucideIcons.refreshCw,
                            compact: true,
                            variant: EditorialButtonVariant.ai,
                            onPressed: onReplay,
                          ),
                        if (onDismiss != null)
                          EditorialButton(
                            label: task.isInterrupted ? '丢弃' : '忽略',
                            compact: true,
                            variant: EditorialButtonVariant.ghost,
                            onPressed: onDismiss,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (task.isRunning)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 2,
                  child: EditorialAiHairline(phase: liveAiPhase(task.ledger)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Restrained inline banner displayed when the user attempts to start a 4th
/// concurrent AI task while all 3 slots are occupied.
class AiConcurrencyLimitBanner extends StatelessWidget {
  const AiConcurrencyLimitBanner({
    required this.message,
    required this.onManageQueue,
    this.onDismiss,
    super.key,
  });

  final String message;
  final VoidCallback onManageQueue;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    return EditorialStatusBanner(
      key: const Key('ai_concurrency_full_banner'),
      message: message,
      tone: EditorialBannerTone.warn,
      actionLabel: '管理队列',
      wrapActionOnNarrow: true,
      onAction: () {
        onDismiss?.call();
        onManageQueue();
      },
    );
  }
}

String _memoryCompletion(AiManagedTask task) =>
    ['阅读记忆已整理', ?task.stageProgress?.detail].join(' · ');
