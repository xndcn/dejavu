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

/// 2px optical-B feather-sweep AI progress hairline designed to be overlaid
/// directly on top of a header's 1px `borderSubtle` bottom edge (via `Stack` +
/// `Positioned(left: 0, right: 0, bottom: 0, height: 2)`), taking zero extra
/// vertical space and never displaying fake percentage bars:
///
/// - [EditorialAiProgressPhase.tooling]: subtle 1px tinted track (`softTint`)
///   with a 32%-wide feathered `LinearGradient` filament sweeping cleanly across
///   over `1650ms` (`Cubic(0.42, 0.0, 0.22, 1.0)`).
/// - [EditorialAiProgressPhase.streaming]: full 100% solid `accentAi` line
///   with gentle `2200ms` breathing (`0.42 <-> 1.0`).
/// - [EditorialAiProgressPhase.completed]: when transitioning out of an active
///   run, plays a brief `semanticPositive` finishing glow (`320ms`) followed by
///   a `260ms` `easeOutQuart` fade-out. Never flashes on initial mount of
///   already-cached content.
/// - [EditorialAiProgressPhase.failed] / [EditorialAiProgressPhase.cancelled]:
///   brief `semanticDanger` (`420ms`) or `inkMuted` (`360ms`) hold then fades
///   out over `260ms`.
/// - Under `MediaQuery.disableAnimationsOf(context)`, active phases render a
///   calm static `accentAi` hairline without sweep or breathing motion.
class EditorialAiHairline extends StatefulWidget {
  const EditorialAiHairline({
    required this.phase,
    this.progress = 0.0,
    super.key,
  });

  final EditorialAiProgressPhase phase;

  /// Retained for backward compatibility; Optical B intentionally renders an
  /// unbounded feather filament rather than an estimated percentage bar.
  final double progress;

  @override
  State<EditorialAiHairline> createState() => _EditorialAiHairlineState();
}

class _EditorialAiHairlineState extends State<EditorialAiHairline>
    with SingleTickerProviderStateMixin {
  static const Curve _sweepCurve = Cubic(0.42, 0.0, 0.22, 1.0);

  late final AnimationController _controller;
  Timer? _finishTimer;
  EditorialAiProgressPhase? _terminalFlashPhase;

  bool _isActivePhase(EditorialAiProgressPhase phase) =>
      phase == EditorialAiProgressPhase.tooling ||
      phase == EditorialAiProgressPhase.streaming;

  bool get _isActive => _isActivePhase(widget.phase);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1650),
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
      _handlePhaseTransition(oldWidget.phase, widget.phase);
      _syncAnimation();
    }
  }

  void _handlePhaseTransition(
    EditorialAiProgressPhase previous,
    EditorialAiProgressPhase next,
  ) {
    _finishTimer?.cancel();
    _finishTimer = null;

    if (_isActivePhase(next)) {
      _terminalFlashPhase = null;
      return;
    }

    // Only flash a finishing stroke when leaving an active run — never when
    // opening already-cached content.
    if (_isActivePhase(previous) &&
        (next == EditorialAiProgressPhase.completed ||
            next == EditorialAiProgressPhase.failed ||
            next == EditorialAiProgressPhase.cancelled)) {
      final reduce = MediaQuery.disableAnimationsOf(context);
      if (reduce) {
        _terminalFlashPhase = null;
        return;
      }
      _terminalFlashPhase = next;
      final holdDuration = switch (next) {
        EditorialAiProgressPhase.completed => const Duration(milliseconds: 320),
        EditorialAiProgressPhase.failed => const Duration(milliseconds: 420),
        EditorialAiProgressPhase.cancelled => const Duration(milliseconds: 360),
        _ => Duration.zero,
      };
      _finishTimer = Timer(holdDuration, () {
        if (!mounted) return;
        setState(() => _terminalFlashPhase = null);
      });
    } else {
      _terminalFlashPhase = null;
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
      _controller.duration = const Duration(milliseconds: 2200);
      unawaited(_controller.repeat(reverse: true));
    } else {
      _controller.duration = const Duration(milliseconds: 1650);
      unawaited(_controller.repeat());
    }
  }

  @override
  void dispose() {
    _finishTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final active = _isActive;
    final flashPhase = _terminalFlashPhase;
    final visible = active || flashPhase != null;

    Color resolveTerminalColor(EditorialAiProgressPhase? phase) =>
        switch (phase) {
          EditorialAiProgressPhase.completed => tokens.semanticPositive,
          EditorialAiProgressPhase.failed => tokens.semanticDanger,
          EditorialAiProgressPhase.cancelled => tokens.inkMuted,
          _ => tokens.accentAi,
        };

    Widget buildBody() {
      if (!active) {
        return ColoredBox(color: resolveTerminalColor(flashPhase));
      }
      if (reduce) {
        return ColoredBox(color: tokens.accentAi);
      }
      if (widget.phase == EditorialAiProgressPhase.streaming) {
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = Curves.easeInOutSine.transform(_controller.value);
            final alpha = 0.42 + 0.58 * t;
            return ColoredBox(color: tokens.accentAi.withValues(alpha: alpha));
          },
        );
      }
      // Tooling phase: 1px subtle tinted track + 32% feathered filament sweep.
      return LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 0.0;
          final filamentWidth = width * 0.32;
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: <Widget>[
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 1,
                child: ColoredBox(color: tokens.accentAiSoft),
              ),
              if (width > 0)
                AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    final t = _sweepCurve.transform(_controller.value);
                    final dx = -filamentWidth + (width + filamentWidth) * t;
                    return Positioned(
                      left: dx,
                      top: 0,
                      bottom: 0,
                      width: filamentWidth,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: <Color>[
                              tokens.accentAi.withValues(alpha: 0.0),
                              tokens.accentAi,
                              tokens.accentAi.withValues(alpha: 0.0),
                            ],
                            stops: const <double>[0.0, 0.5, 1.0],
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          );
        },
      );
    }

    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible ? 1.0 : 0.0,
        duration: reduce ? Duration.zero : const Duration(milliseconds: 260),
        curve: DejavuMotion.standardCurve,
        child: SizedBox(height: 2, width: double.infinity, child: buildBody()),
      ),
    );
  }
}

/// Frameless Editorial Live Step Ledger (Plan A + A1 cadence):
///
/// - **Frameless typographic rail**: zero outer box, card border, or heavy
///   background block. Active runs anchor into the prose flow with a `2px`
///   vertical `accentAi` rail (`10px` left inset); completed receipts recede
///   into a calm `1px borderSubtle` collation margin note; failed/cancelled
///   states switch the rail to `semanticDanger` / `inkMuted`.
/// - **A1 collapse cadence**: expands automatically during `tooling`, then
///   smoothly collapses with `AnimatedSize` (`240ms`, `standardCurve`) +
///   `AnimatedOpacity` as soon as streaming begins or completes (unless the
///   user manually toggled it).
/// - **Live stopwatch**: runs a lightweight `200ms` periodic ticker during
///   active runs so elapsed seconds stay alive even during multi-second LLM or
///   tool waits; stops cleanly when inactive or disposed.
class EditorialLiveStepLedger extends StatefulWidget {
  const EditorialLiveStepLedger({
    required this.phase,
    required this.headline,
    required this.steps,
    this.elapsedMs = 0,
    this.receiptSummary = '',
    this.effortLabel,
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

  /// Optional explicit reasoning effort short label (e.g. `'深度'`, `'均衡'`,
  /// `'极速'`) surfaced continuously in the live running header so long
  /// tool/reasoning turns keep the active effort tier visible.
  final String? effortLabel;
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
  Timer? _stopwatchTimer;
  DateTime? _runOrigin;
  int _liveElapsedMs = 0;

  bool get _isRunning =>
      widget.phase == EditorialAiProgressPhase.tooling ||
      widget.phase == EditorialAiProgressPhase.streaming;

  @override
  void initState() {
    super.initState();
    _expanded =
        widget.initiallyExpanded ??
        (widget.phase == EditorialAiProgressPhase.tooling);
    _liveElapsedMs = widget.elapsedMs;
    if (_isRunning) {
      _runOrigin = DateTime.now().subtract(
        Duration(milliseconds: widget.elapsedMs.clamp(0, 3600000)),
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncStopwatch();
  }

  @override
  void didUpdateWidget(covariant EditorialLiveStepLedger oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase) {
      if (widget.phase == EditorialAiProgressPhase.tooling) {
        _userToggled = false;
        _expanded = true;
        if (oldWidget.phase != EditorialAiProgressPhase.streaming) {
          _runOrigin = DateTime.now().subtract(
            Duration(milliseconds: widget.elapsedMs.clamp(0, 3600000)),
          );
          _liveElapsedMs = widget.elapsedMs;
        }
      } else if (widget.phase == EditorialAiProgressPhase.streaming &&
          !_userToggled) {
        // A1 cadence: smoothly collapse to a single line on first token.
        _expanded = false;
      } else if (widget.phase == EditorialAiProgressPhase.completed &&
          !_userToggled) {
        _expanded = false;
      }
      _syncStopwatch();
    }

    if (!_isRunning) {
      _liveElapsedMs = widget.elapsedMs;
    } else if (widget.elapsedMs > _liveElapsedMs) {
      _liveElapsedMs = widget.elapsedMs;
      _runOrigin = DateTime.now().subtract(
        Duration(milliseconds: widget.elapsedMs.clamp(0, 3600000)),
      );
    }
  }

  void _syncStopwatch() {
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (!_isRunning) {
      _stopwatchTimer?.cancel();
      _stopwatchTimer = null;
      _runOrigin = null;
      _liveElapsedMs = widget.elapsedMs;
      return;
    }
    _runOrigin ??= DateTime.now().subtract(
      Duration(milliseconds: widget.elapsedMs.clamp(0, 3600000)),
    );
    if (reduce) {
      _stopwatchTimer?.cancel();
      _stopwatchTimer = null;
      return;
    }
    _stopwatchTimer ??= Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted || !_isRunning) {
        _stopwatchTimer?.cancel();
        _stopwatchTimer = null;
        return;
      }
      final origin = _runOrigin;
      if (origin == null) return;
      final measured = DateTime.now().difference(origin).inMilliseconds;
      final next = measured > widget.elapsedMs ? measured : widget.elapsedMs;
      if (next != _liveElapsedMs) {
        setState(() => _liveElapsedMs = next);
      }
    });
  }

  @override
  void dispose() {
    _stopwatchTimer?.cancel();
    super.dispose();
  }

  String _formatElapsed(int ms, {required bool running}) {
    if (ms <= 0) return running ? '0.0s' : '';
    if (!running && ms < 1000) return '${ms}ms';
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
    final elapsedText = _formatElapsed(
      running ? _liveElapsedMs : widget.elapsedMs,
      running: running,
    );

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

    final trimmedEffort = widget.effortLabel?.trim();
    final metaParts = <String>[
      if (running && trimmedEffort != null && trimmedEffort.isNotEmpty)
        '思考：$trimmedEffort',
      if (running && totalSteps > 0) '$completedSteps/$totalSteps',
      if (running && elapsedText.isNotEmpty) elapsedText,
    ];
    final metaText = metaParts.join(' · ');

    final Color railColor = switch (widget.phase) {
      EditorialAiProgressPhase.tooling ||
      EditorialAiProgressPhase.streaming => tokens.accentAi,
      EditorialAiProgressPhase.completed => tokens.borderSubtle,
      EditorialAiProgressPhase.failed => tokens.semanticDanger,
      EditorialAiProgressPhase.cancelled => tokens.inkMuted,
      EditorialAiProgressPhase.idle => tokens.borderSubtle,
    };
    final double railWidth = running ? 2.0 : 1.0;

    return AnimatedContainer(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 220),
      curve: DejavuMotion.standardCurve,
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: railColor, width: railWidth),
        ),
      ),
      padding: const EdgeInsets.only(left: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          InkWell(
            key: const Key('editorial_step_ledger_header'),
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
            onTap: hasTimeline
                ? () => setState(() {
                    _userToggled = true;
                    _expanded = !_expanded;
                  })
                : null,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: running ? 3 : 2),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 260;
                  final toggleHint = hasTimeline
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            if (!running) ...<Widget>[
                              Text(
                                '轨迹',
                                style: type.metaMono.copyWith(
                                  fontSize: 10.5,
                                  color: tokens.inkMuted,
                                ),
                              ),
                              const SizedBox(width: 2),
                            ],
                            Icon(
                              _expanded
                                  ? FLucideIcons.chevronUp
                                  : FLucideIcons.chevronDown,
                              size: 13,
                              color: tokens.inkMuted,
                            ),
                          ],
                        )
                      : null;

                  final leadingRow = Row(
                    children: <Widget>[
                      _LedgerStatusIndicator(
                        phase: widget.phase,
                        reduceMotion: reduce,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          activeTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: running
                              ? type.uiLabel.copyWith(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.inkPrimary,
                                )
                              : type.metaMono.copyWith(
                                  fontSize: 11.5,
                                  color: tokens.inkMuted,
                                  fontWeight: FontWeight.w400,
                                ),
                        ),
                      ),
                      if (!compact && metaText.isNotEmpty) ...<Widget>[
                        const SizedBox(width: 8),
                        Text(
                          metaText,
                          key: const Key('editorial_step_ledger_elapsed'),
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: tokens.accentAi,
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
                      if (toggleHint != null) ...<Widget>[
                        const SizedBox(width: 6),
                        toggleHint,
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
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          if (metaText.isNotEmpty)
                            Text(
                              metaText,
                              key: const Key('editorial_step_ledger_elapsed'),
                              style: type.metaMono.copyWith(
                                fontSize: 11,
                                color: tokens.accentAi,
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
          if (reduce)
            if (_expanded && hasTimeline)
              Padding(
                key: const Key('editorial_step_ledger_timeline'),
                padding: const EdgeInsets.only(top: 6, bottom: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (var i = 0; i < widget.steps.length; i++)
                      _StepTimelineRow(
                        step: widget.steps[i],
                        isLast: i == widget.steps.length - 1,
                        reduceMotion: true,
                        onSkip:
                            widget.steps[i].canSkip &&
                                widget.steps[i].status ==
                                    EditorialStepStatus.running &&
                                widget.steps[i].toolName != null &&
                                widget.onSkipTool != null
                            ? () =>
                                  widget.onSkipTool!(widget.steps[i].toolName!)
                            : null,
                      ),
                  ],
                ),
              )
            else
              const SizedBox.shrink()
          else
            AnimatedSize(
              duration: const Duration(milliseconds: 240),
              curve: DejavuMotion.standardCurve,
              alignment: Alignment.topCenter,
              child: AnimatedOpacity(
                opacity: (_expanded && hasTimeline) ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 200),
                curve: DejavuMotion.standardCurve,
                child: (_expanded && hasTimeline)
                    ? Padding(
                        key: const Key('editorial_step_ledger_timeline'),
                        padding: const EdgeInsets.only(top: 6, bottom: 2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            for (var i = 0; i < widget.steps.length; i++)
                              _StepTimelineRow(
                                step: widget.steps[i],
                                isLast: i == widget.steps.length - 1,
                                reduceMotion: false,
                                onSkip:
                                    widget.steps[i].canSkip &&
                                        widget.steps[i].status ==
                                            EditorialStepStatus.running &&
                                        widget.steps[i].toolName != null &&
                                        widget.onSkipTool != null
                                    ? () => widget.onSkipTool!(
                                        widget.steps[i].toolName!,
                                      )
                                    : null,
                              ),
                          ],
                        ),
                      )
                    : const SizedBox.shrink(),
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
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: tokens.bgSubtle,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(FLucideIcons.square, size: 9.5, color: tokens.inkSecondary),
              const SizedBox(width: 4),
              Text(
                '停止',
                style: type.uiLabel.copyWith(
                  fontSize: 10.5,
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
        FLucideIcons.check,
        size: 12.5,
        color: tokens.semanticPositive,
      );
    }
    if (widget.phase == EditorialAiProgressPhase.failed) {
      return Icon(
        FLucideIcons.circleAlert,
        size: 12.5,
        color: tokens.semanticDanger,
      );
    }
    if (widget.phase == EditorialAiProgressPhase.cancelled) {
      return Icon(FLucideIcons.minus, size: 12.5, color: tokens.inkMuted);
    }
    if (widget.reduceMotion) {
      return Container(
        width: 7,
        height: 7,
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
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: tokens.accentAi.withValues(alpha: alpha),
            shape: BoxShape.circle,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: tokens.accentAi.withValues(alpha: 0.25 * _pulse.value),
                blurRadius: 4,
                spreadRadius: 1,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Single step node on the 1px vertical architectural axis.
class _StepTimelineRow extends StatelessWidget {
  const _StepTimelineRow({
    required this.step,
    required this.isLast,
    required this.reduceMotion,
    this.onSkip,
  });

  final EditorialLiveStep step;
  final bool isLast;
  final bool reduceMotion;
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final dur = step.durationMs;
    final durationLabel = dur == null || dur <= 0
        ? null
        : (dur < 1000 ? '${dur}ms' : '${(dur / 1000).toStringAsFixed(1)}s');

    Widget buildNodeDot() {
      switch (step.status) {
        case EditorialStepStatus.done:
          return Container(
            width: 6.5,
            height: 6.5,
            decoration: BoxDecoration(
              color: tokens.semanticPositive,
              shape: BoxShape.circle,
            ),
          );
        case EditorialStepStatus.running:
          return Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: tokens.accentAi,
              shape: BoxShape.circle,
              boxShadow: reduceMotion
                  ? null
                  : <BoxShadow>[
                      BoxShadow(
                        color: tokens.accentAi.withValues(alpha: 0.34),
                        blurRadius: 4,
                        spreadRadius: 1.5,
                      ),
                    ],
            ),
          );
        case EditorialStepStatus.skipped:
          return Container(
            width: 6.5,
            height: 6.5,
            decoration: BoxDecoration(
              color: Colors.transparent,
              shape: BoxShape.circle,
              border: Border.all(color: tokens.inkMuted, width: 1.25),
            ),
          );
        case EditorialStepStatus.failed:
          return Container(
            width: 6.5,
            height: 6.5,
            decoration: BoxDecoration(
              color: tokens.semanticDanger,
              shape: BoxShape.circle,
            ),
          );
        case EditorialStepStatus.pending:
          return Container(
            width: 6.5,
            height: 6.5,
            decoration: BoxDecoration(
              color: Colors.transparent,
              shape: BoxShape.circle,
              border: Border.all(color: tokens.borderStrong, width: 1.2),
            ),
          );
      }
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            width: 14,
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: buildNodeDot(),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1,
                      margin: const EdgeInsets.only(top: 3),
                      color: tokens.borderSubtle,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          step.title,
                          style: type.uiLabel.copyWith(
                            fontSize: 12,
                            fontWeight:
                                step.status == EditorialStepStatus.running
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: step.status == EditorialStepStatus.skipped
                                ? tokens.inkMuted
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
                            color: tokens.inkMuted,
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
                              border: Border.all(color: tokens.accentAiBorder),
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
                              horizontal: 5.5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.bgSubtle,
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rXs,
                              ),
                              border: Border.all(color: tokens.borderSubtle),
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
          ),
        ],
      ),
    );
  }
}
