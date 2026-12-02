import 'dart:async';

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';
import 'typography.dart';

/// Phase for [EditorialAiHairline] and [EditorialLiveStepLedger].
enum EditorialAiProgressPhase {
  idle,
  tooling,
  streaming,
  completed,
  failed,
  cancelled,
}

/// Status of an individual step inside [EditorialLiveStepLedger].
enum EditorialStepStatus { pending, running, done, skipped, failed }

/// Pure UI view-model for a single live agent/pipeline step.
@immutable
class EditorialLiveStep {
  const EditorialLiveStep({
    required this.id,
    required this.title,
    required this.status,
    this.toolName,
    this.detail,
    this.durationMs,
    this.artifacts = const <String>[],
    this.canSkip = false,
  });

  final String id;
  final String title;
  final EditorialStepStatus status;
  final String? toolName;
  final String? detail;
  final int? durationMs;
  final List<String> artifacts;
  final bool canSkip;
}

/// 2px AI progress hairline attached to the bottom edge of the AI Studio or
/// Intelligence Hub header.
///
/// - [EditorialAiProgressPhase.tooling]: advances with [progress] and subtle
///   Studio Indigo horizontal shimmer sweep.
/// - [EditorialAiProgressPhase.streaming]: full 100% hairline with gentle
///   opacity breathing (`0.42 <-> 1.0`).
/// - [EditorialAiProgressPhase.idle] / [EditorialAiProgressPhase.completed]:
///   smoothly fades out over 260ms.
/// - Under `MediaQuery.disableAnimationsOf(context)`, renders as a calm static
///   Studio Indigo line without shimmer or breathing motion.
class EditorialAiHairline extends StatefulWidget {
  const EditorialAiHairline({
    required this.phase,
    this.progress = 0.0,
    super.key,
  });

  final EditorialAiProgressPhase phase;
  final double progress;

  @override
  State<EditorialAiHairline> createState() => _EditorialAiHairlineState();
}

class _EditorialAiHairlineState extends State<EditorialAiHairline>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  bool get _isActive =>
      widget.phase == EditorialAiProgressPhase.tooling ||
      widget.phase == EditorialAiProgressPhase.streaming;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant EditorialAiHairline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (!_isActive || reduce) {
      _controller.stop();
      _controller.value = 0;
      return;
    }
    if (widget.phase == EditorialAiProgressPhase.streaming) {
      _controller.duration = const Duration(milliseconds: 1600);
      unawaited(_controller.repeat(reverse: true));
    } else {
      _controller.duration = const Duration(milliseconds: 1300);
      unawaited(_controller.repeat());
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
    final active = _isActive;
    final targetFraction = switch (widget.phase) {
      EditorialAiProgressPhase.streaming => 1.0,
      EditorialAiProgressPhase.tooling => widget.progress.clamp(0.08, 0.92),
      EditorialAiProgressPhase.completed => 1.0,
      EditorialAiProgressPhase.idle ||
      EditorialAiProgressPhase.failed ||
      EditorialAiProgressPhase.cancelled => 0.0,
    };

    return AnimatedOpacity(
      opacity: active ? 1.0 : 0.0,
      duration: reduce ? Duration.zero : const Duration(milliseconds: 260),
      curve: DejavuMotion.standardCurve,
      child: SizedBox(
        height: 2,
        width: double.infinity,
        child: ColoredBox(
          color: active
              ? tokens.accentAi.withValues(alpha: tokens.isDark ? 0.18 : 0.12)
              : Colors.transparent,
          child: Align(
            alignment: Alignment.centerLeft,
            child: AnimatedFractionallySizedBox(
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: DejavuMotion.standardCurve,
              widthFactor: targetFraction,
              child: reduce || !active
                  ? ColoredBox(color: tokens.accentAi)
                  : AnimatedBuilder(
                      animation: _controller,
                      builder: (context, _) {
                        if (widget.phase ==
                            EditorialAiProgressPhase.streaming) {
                          final alpha = 0.42 + 0.58 * _controller.value;
                          return ColoredBox(
                            color: tokens.accentAi.withValues(alpha: alpha),
                          );
                        }
                        final sweep = _controller.value * 2.0 - 0.5;
                        return DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment(sweep - 0.5, 0),
                              end: Alignment(sweep + 0.5, 0),
                              colors: <Color>[
                                tokens.accentAi.withValues(alpha: 0.72),
                                tokens.accentAi,
                                Color.lerp(
                                      tokens.accentAi,
                                      tokens.bgSurface,
                                      tokens.isDark ? 0.35 : 0.52,
                                    ) ??
                                    tokens.accentAi,
                                tokens.accentAi,
                                tokens.accentAi.withValues(alpha: 0.72),
                              ],
                              stops: const <double>[0.0, 0.3, 0.5, 0.7, 1.0],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Editorial Live Step Ledger — inline collapsible step timeline that narrates
/// multi-turn Genkit tool calls, auto-collapses smoothly to a single line when
/// streaming begins, and rests as a subtle expandable audit receipt afterward.
class EditorialLiveStepLedger extends StatefulWidget {
  const EditorialLiveStepLedger({
    required this.phase,
    required this.headline,
    required this.steps,
    this.elapsedMs = 0,
    this.receiptSummary = '',
    this.onStop,
    this.onSkipTool,
    this.initiallyExpanded,
    super.key,
  });

  final EditorialAiProgressPhase phase;
  final String headline;
  final List<EditorialLiveStep> steps;
  final int elapsedMs;
  final String receiptSummary;
  final VoidCallback? onStop;
  final void Function(String toolName)? onSkipTool;
  final bool? initiallyExpanded;

  @override
  State<EditorialLiveStepLedger> createState() =>
      _EditorialLiveStepLedgerState();
}

class _EditorialLiveStepLedgerState extends State<EditorialLiveStepLedger> {
  late bool _expanded;
  bool _userToggled = false;

  bool get _isRunning =>
      widget.phase == EditorialAiProgressPhase.tooling ||
      widget.phase == EditorialAiProgressPhase.streaming;

  @override
  void initState() {
    super.initState();
    _expanded =
        widget.initiallyExpanded ??
        (widget.phase == EditorialAiProgressPhase.tooling);
  }

  @override
  void didUpdateWidget(covariant EditorialLiveStepLedger oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase) {
      if (widget.phase == EditorialAiProgressPhase.tooling) {
        _userToggled = false;
        _expanded = true;
      } else if (widget.phase == EditorialAiProgressPhase.streaming &&
          !_userToggled) {
        // Auto-collapse smoothly to a single line once streaming starts.
        _expanded = false;
      } else if (widget.phase == EditorialAiProgressPhase.completed &&
          !_userToggled) {
        _expanded = false;
      }
    }
  }

  String _formatElapsed(int ms) {
    if (ms <= 0) return '';
    if (ms < 1000) return '${ms}ms';
    return '${(ms / 1000).toStringAsFixed(1)}s';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final running = _isRunning;
    final hasTimeline = widget.steps.isNotEmpty;

    final completedSteps = widget.steps
        .where(
          (s) =>
              s.status == EditorialStepStatus.done ||
              s.status == EditorialStepStatus.skipped,
        )
        .length;
    final totalSteps = widget.steps.length;
    final elapsedText = _formatElapsed(widget.elapsedMs);

    final activeTitle = () {
      if (!running && widget.receiptSummary.trim().isNotEmpty) {
        return widget.receiptSummary.trim();
      }
      for (final s in widget.steps.reversed) {
        if (s.status == EditorialStepStatus.running) return s.title;
      }
      if (widget.headline.trim().isNotEmpty) return widget.headline.trim();
      return running ? '正在分析整理…' : '已完成分析';
    }();

    final metaParts = <String>[
      if (running && totalSteps > 0) '$completedSteps/$totalSteps',
      if (elapsedText.isNotEmpty && running) elapsedText,
    ];
    final metaText = metaParts.join(' · ');

    final bgColor = running
        ? Color.alphaBlend(
            tokens.accentAi.withValues(alpha: tokens.isDark ? 0.08 : 0.035),
            tokens.bgSurface,
          )
        : tokens.bgSubtle.withValues(alpha: tokens.isDark ? 0.65 : 0.6);
    final borderColor = running
        ? tokens.accentAi.withValues(alpha: tokens.isDark ? 0.42 : 0.34)
        : tokens.borderHairline;

    return AnimatedContainer(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 220),
      curve: DejavuMotion.standardCurve,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          InkWell(
            key: const Key('editorial_step_ledger_header'),
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
            onTap: hasTimeline
                ? () => setState(() {
                    _userToggled = true;
                    _expanded = !_expanded;
                  })
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 300;
                  final leadingRow = Row(
                    children: <Widget>[
                      _LedgerStatusIndicator(
                        phase: widget.phase,
                        reduceMotion: reduce,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          activeTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.uiLabel.copyWith(
                            fontSize: 12.5,
                            fontWeight: running
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: running
                                ? tokens.inkPrimary
                                : tokens.inkSecondary,
                          ),
                        ),
                      ),
                      if (!compact && metaText.isNotEmpty) ...<Widget>[
                        const SizedBox(width: 8),
                        Text(
                          metaText,
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: running
                                ? tokens.accentAi
                                : tokens.inkTertiary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (!compact &&
                          running &&
                          widget.onStop != null) ...<Widget>[
                        const SizedBox(width: 8),
                        _StopPillButton(onStop: widget.onStop!),
                      ],
                      if (hasTimeline) ...<Widget>[
                        const SizedBox(width: 6),
                        Icon(
                          _expanded
                              ? FLucideIcons.chevronUp
                              : FLucideIcons.chevronDown,
                          size: 14,
                          color: tokens.inkTertiary,
                        ),
                      ],
                    ],
                  );
                  if (!compact ||
                      (metaText.isEmpty &&
                          (!running || widget.onStop == null))) {
                    return leadingRow;
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      leadingRow,
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          if (metaText.isNotEmpty)
                            Text(
                              metaText,
                              style: type.metaMono.copyWith(
                                fontSize: 11,
                                color: running
                                    ? tokens.accentAi
                                    : tokens.inkTertiary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          if (running && widget.onStop != null)
                            _StopPillButton(onStop: widget.onStop!),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          if (_expanded && hasTimeline)
            Container(
              key: const Key('editorial_step_ledger_timeline'),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: tokens.borderHairline)),
              ),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (var i = 0; i < widget.steps.length; i++)
                    _StepTimelineRow(
                      step: widget.steps[i],
                      isLast: i == widget.steps.length - 1,
                      onSkip:
                          widget.steps[i].canSkip &&
                              widget.steps[i].status ==
                                  EditorialStepStatus.running &&
                              widget.steps[i].toolName != null &&
                              widget.onSkipTool != null
                          ? () => widget.onSkipTool!(widget.steps[i].toolName!)
                          : null,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _StopPillButton extends StatelessWidget {
  const _StopPillButton({required this.onStop});

  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Tooltip(
      message: '停止生成',
      child: InkWell(
        key: const Key('editorial_step_ledger_stop'),
        onTap: onStop,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: tokens.bgSubtle,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
            border: Border.all(color: tokens.borderHairline),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(FLucideIcons.square, size: 10, color: tokens.inkSecondary),
              const SizedBox(width: 4),
              Text(
                '停止',
                style: type.uiLabel.copyWith(
                  fontSize: 11,
                  color: tokens.inkSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LedgerStatusIndicator extends StatefulWidget {
  const _LedgerStatusIndicator({
    required this.phase,
    required this.reduceMotion,
  });

  final EditorialAiProgressPhase phase;
  final bool reduceMotion;

  @override
  State<_LedgerStatusIndicator> createState() => _LedgerStatusIndicatorState();
}

class _LedgerStatusIndicatorState extends State<_LedgerStatusIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  bool get _running =>
      widget.phase == EditorialAiProgressPhase.tooling ||
      widget.phase == EditorialAiProgressPhase.streaming;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    if (_running && !widget.reduceMotion) {
      unawaited(_pulse.repeat(reverse: true));
    }
  }

  @override
  void didUpdateWidget(covariant _LedgerStatusIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_running && !widget.reduceMotion) {
      if (!_pulse.isAnimating) {
        unawaited(_pulse.repeat(reverse: true));
      }
    } else {
      _pulse.stop();
      _pulse.value = 1;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    if (widget.phase == EditorialAiProgressPhase.completed) {
      return Icon(
        FLucideIcons.circleCheck,
        size: 13.5,
        color: tokens.semanticTrade,
      );
    }
    if (widget.phase == EditorialAiProgressPhase.failed) {
      return Icon(
        FLucideIcons.circleAlert,
        size: 13.5,
        color: tokens.semanticDanger,
      );
    }
    if (widget.phase == EditorialAiProgressPhase.cancelled) {
      return Icon(FLucideIcons.minus, size: 13.5, color: tokens.inkTertiary);
    }
    if (widget.reduceMotion) {
      return Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: tokens.accentAi,
          shape: BoxShape.circle,
        ),
      );
    }
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        final alpha = 0.38 + 0.62 * _pulse.value;
        return Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: tokens.accentAi.withValues(alpha: alpha),
            shape: BoxShape.circle,
          ),
        );
      },
    );
  }
}

class _StepTimelineRow extends StatelessWidget {
  const _StepTimelineRow({
    required this.step,
    required this.isLast,
    this.onSkip,
  });

  final EditorialLiveStep step;
  final bool isLast;
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final (IconData icon, Color color) = switch (step.status) {
      EditorialStepStatus.done => (FLucideIcons.check, tokens.semanticTrade),
      EditorialStepStatus.running => (FLucideIcons.sparkles, tokens.accentAi),
      EditorialStepStatus.skipped => (FLucideIcons.minus, tokens.inkTertiary),
      EditorialStepStatus.failed => (
        FLucideIcons.triangleAlert,
        tokens.semanticDanger,
      ),
      EditorialStepStatus.pending => (FLucideIcons.circle, tokens.inkTertiary),
    };

    final dur = step.durationMs;
    final durationLabel = dur == null || dur <= 0
        ? null
        : (dur < 1000 ? '${dur}ms' : '${(dur / 1000).toStringAsFixed(1)}s');

    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 12.5, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        step.title,
                        style: type.uiLabel.copyWith(
                          fontSize: 12,
                          fontWeight: step.status == EditorialStepStatus.running
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: step.status == EditorialStepStatus.skipped
                              ? tokens.inkTertiary
                              : tokens.inkPrimary,
                        ),
                      ),
                    ),
                    if (durationLabel != null) ...<Widget>[
                      const SizedBox(width: 6),
                      Text(
                        durationLabel,
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkTertiary,
                        ),
                      ),
                    ],
                    if (onSkip != null) ...<Widget>[
                      const SizedBox(width: 6),
                      InkWell(
                        key: Key('editorial_step_skip_${step.toolName}'),
                        onTap: onSkip,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rXs,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.accentAiSoft,
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                            border: Border.all(
                              color: tokens.accentAi.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Text(
                            '跳过',
                            style: type.uiLabel.copyWith(
                              fontSize: 10.5,
                              color: tokens.accentAi,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (step.detail != null &&
                    step.detail!.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    step.detail!.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type.metaMono.copyWith(
                      fontSize: 11,
                      color: tokens.inkSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
                if (step.artifacts.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: <Widget>[
                      for (final art in step.artifacts.take(4))
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.bgSurface,
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                            border: Border.all(color: tokens.borderHairline),
                          ),
                          child: Text(
                            art,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.metaMono.copyWith(
                              fontSize: 10,
                              color: tokens.inkSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
