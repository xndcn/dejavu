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

/// 2px optical-B feather-sweep progress hairline designed to be overlaid
/// directly on top of a header's 1px `borderSubtle` bottom edge (via `Stack` +
/// `Positioned(left: 0, right: 0, bottom: 0, height: 2)`), taking zero extra
/// vertical space and never displaying fake percentage bars:
///
/// - Defaults to the `accentAi` channel; callers may pass `color` (e.g.
///   `tokens.accentPrimary`) for non-AI editorial loading surfaces (feed sync,
///   search). When `determinateProgress` is non-null (real byte/item ratio in
///   `0..1`), renders a crisp 2px determinate hairline instead of an unbounded
///   sweep.
/// - [EditorialAiProgressPhase.tooling]: subtle 1px tinted track (`softTint`)
///   with a 32%-wide feathered `LinearGradient` filament sweeping cleanly across
///   over `1650ms` (`Cubic(0.42, 0.0, 0.22, 1.0)`).
/// - [EditorialAiProgressPhase.streaming]: full 100% solid line with gentle
///   `2200ms` breathing (`0.42 <-> 1.0`).
/// - [EditorialAiProgressPhase.completed]: when transitioning out of an active
///   run, plays a brief `semanticPositive` finishing glow (`320ms`) followed by
///   a `260ms` `easeOutQuart` fade-out. Never flashes on initial mount of
///   already-cached content.
/// - [EditorialAiProgressPhase.failed] / [EditorialAiProgressPhase.cancelled]:
///   brief `semanticDanger` (`420ms`) or `inkMuted` (`360ms`) hold then fades
///   out over `260ms`.
/// - Under `MediaQuery.disableAnimationsOf(context)`, active phases render a
///   calm static hairline without sweep or breathing motion.
class EditorialAiHairline extends StatefulWidget {
  const EditorialAiHairline({
    required this.phase,
    this.progress = 0.0,
    this.determinateProgress,
    this.color,
    super.key,
  });

  final EditorialAiProgressPhase phase;

  /// Retained for backward compatibility; Optical B intentionally renders an
  /// unbounded feather filament rather than an estimated percentage bar.
  final double progress;

  /// Optional real denominator progress (`0.0..1.0`, e.g. HTTP download bytes).
  /// When non-null during active phases, renders a crisp 2px determinate bar.
  final double? determinateProgress;

  /// Optional voice override; defaults to `tokens.accentAi`.
  final Color? color;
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
    if (oldWidget.phase != widget.phase ||
        (oldWidget.determinateProgress == null) !=
            (widget.determinateProgress == null)) {
      if (oldWidget.phase != widget.phase) {
        _handlePhaseTransition(oldWidget.phase, widget.phase);
      }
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
    if (!_isActive || reduce || widget.determinateProgress != null) {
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
    final activeColor = widget.color ?? tokens.accentAi;
    final trackColor = tokens.softTint(activeColor);

    Color resolveTerminalColor(EditorialAiProgressPhase? phase) =>
        switch (phase) {
          EditorialAiProgressPhase.completed => tokens.semanticPositive,
          EditorialAiProgressPhase.failed => tokens.semanticDanger,
          EditorialAiProgressPhase.cancelled => tokens.inkMuted,
          _ => activeColor,
        };

    Widget buildBody() {
      if (!active) {
        return ColoredBox(color: resolveTerminalColor(flashPhase));
      }
      final det = widget.determinateProgress;
      if (det != null) {
        final clamped = det.clamp(0.0, 1.0);
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 1,
              child: ColoredBox(color: trackColor),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: AnimatedFractionallySizedBox(
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 140),
                curve: DejavuMotion.microCurve,
                widthFactor: clamped,
                child: ColoredBox(color: activeColor),
              ),
            ),
          ],
        );
      }
      if (reduce) {
        return ColoredBox(color: activeColor);
      }
      if (widget.phase == EditorialAiProgressPhase.streaming) {
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = Curves.easeInOutSine.transform(_controller.value);
            final alpha = 0.42 + 0.58 * t;
            return ColoredBox(color: activeColor.withValues(alpha: alpha));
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
                child: ColoredBox(color: trackColor),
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
                              activeColor.withValues(alpha: 0.0),
                              activeColor,
                              activeColor.withValues(alpha: 0.0),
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

/// Frameless Editorial Live Step Ledger (Plan A · Single-Source Deduplicated Rail):
///
/// - **Frameless typographic rail**: zero outer box, card border, or heavy
///   background block. Active runs anchor into the prose flow with a `2px`
///   vertical `accentAi` rail (`10px` left inset); completed receipts recede
///   into a calm `1px borderSubtle` collation margin note; failed/cancelled
///   states switch the rail to `semanticDanger` / `inkMuted`.
/// - **Zero title repetition**:
///   - While running with a single step, never expands a redundant 1-row
///     timeline that echoes the header title; instead renders a single calm
///     mono fact caption (`step.detail`) and optional skip control right below
///     the header.
///   - While running with multiple steps, auto-expands the vertical timeline
///     and deduplicates the active step row so it renders its factual detail
///     (rather than repeating the header title).
/// - **A1 collapse cadence**: smoothly collapses with `AnimatedSize` (`240ms`,
///   `standardCurve`) + `AnimatedOpacity` as soon as streaming begins or
///   completes (unless the user manually toggled it).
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
    this.thumbnailBuilder,
    this.initiallyExpanded,
    this.maxTimelineHeight,
    this.wrapText = false,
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
  final Widget Function(String)? thumbnailBuilder;
  final void Function(String toolName)? onSkipTool;
  final bool? initiallyExpanded;

  /// Optional maximum height for the expanded step timeline. When set, the
  /// timeline wraps itself in a bounded vertical `SingleChildScrollView` so
  /// long multi-turn runs stay scrollable without overflowing sticky headers
  /// or pushing content off-screen.
  final double? maxTimelineHeight;

  /// Allow full titles and details in scrollable articles. Sticky progress
  /// strips keep their bounded text layout.
  final bool wrapText;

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
  final ScrollController _timelineScrollCtrl = ScrollController();
  bool _timelinePinnedToBottom = true;
  bool get _isRunning =>
      widget.phase == EditorialAiProgressPhase.tooling ||
      widget.phase == EditorialAiProgressPhase.streaming;

  bool get _hasMultiSteps => widget.steps.length > 1;

  @override
  void initState() {
    super.initState();
    _expanded =
        widget.initiallyExpanded ??
        (widget.phase == EditorialAiProgressPhase.tooling && _hasMultiSteps);
    _liveElapsedMs = widget.elapsedMs;
    if (_isRunning) {
      _runOrigin = DateTime.now().subtract(
        Duration(milliseconds: widget.elapsedMs.clamp(0, 3600000)),
      );
      if (widget.maxTimelineHeight != null && _expanded && _hasMultiSteps) {
        _scheduleTimelineScrollToBottom();
      }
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
        // Streaming may yield to another tool within the same run.
        if (oldWidget.phase != EditorialAiProgressPhase.streaming) {
          _userToggled = false;
          _runOrigin = DateTime.now().subtract(
            Duration(milliseconds: widget.elapsedMs.clamp(0, 3600000)),
          );
          _liveElapsedMs = widget.elapsedMs;
        }
        if (!_userToggled) _expanded = _hasMultiSteps;
      } else if (widget.phase == EditorialAiProgressPhase.streaming &&
          !_userToggled) {
        // A1 cadence: smoothly collapse to a single line on first token.
        _expanded = false;
      } else if (widget.phase == EditorialAiProgressPhase.completed &&
          !_userToggled) {
        _expanded = false;
      }
      _syncStopwatch();
    } else if (widget.phase == EditorialAiProgressPhase.tooling &&
        !_userToggled &&
        !_expanded &&
        oldWidget.steps.length <= 1 &&
        widget.steps.length > 1) {
      // Automatically reveal the vertical timeline once a 2nd step joins.
      _expanded = true;
    }

    if (!_isRunning) {
      _liveElapsedMs = widget.elapsedMs;
    } else if (widget.elapsedMs > _liveElapsedMs) {
      _liveElapsedMs = widget.elapsedMs;
      _runOrigin = DateTime.now().subtract(
        Duration(milliseconds: widget.elapsedMs.clamp(0, 3600000)),
      );
    }
    final oldTail = oldWidget.steps.lastOrNull;
    final newTail = widget.steps.lastOrNull;
    final tailChanged =
        widget.steps.length != oldWidget.steps.length ||
        oldTail?.id != newTail?.id ||
        oldTail?.title != newTail?.title ||
        oldTail?.detail != newTail?.detail ||
        oldTail?.status != newTail?.status;
    if (_isRunning &&
        widget.maxTimelineHeight != null &&
        _expanded &&
        _timelinePinnedToBottom &&
        tailChanged) {
      _scheduleTimelineScrollToBottom();
    }
  }

  void _scheduleTimelineScrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_timelineScrollCtrl.hasClients) return;
      final maxExtent = _timelineScrollCtrl.position.maxScrollExtent;
      if (maxExtent > 0) {
        _timelineScrollCtrl.jumpTo(maxExtent);
      }
    });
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
    _timelineScrollCtrl.dispose();
    super.dispose();
  }

  String _formatElapsed(int ms, {required bool running}) {
    if (ms <= 0) return running ? '0.0s' : '';
    if (!running && ms < 1000) return '${ms}ms';
    return '${(ms / 1000).toStringAsFixed(1)}s';
  }

  String _normalizeCompare(String s) =>
      s.trim().replaceAll(RegExp(r'[…\.。]+$'), '');

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final running = _isRunning;
    final totalSteps = widget.steps.length;
    final singleRunningStep = running && totalSteps == 1;
    final canToggleTimeline =
        widget.steps.isNotEmpty && (!running || totalSteps > 1);
    final showTimeline = canToggleTimeline && _expanded;

    final completedSteps = widget.steps
        .where(
          (s) =>
              s.status == EditorialStepStatus.done ||
              s.status == EditorialStepStatus.skipped,
        )
        .length;
    final elapsedText = _formatElapsed(
      running ? _liveElapsedMs : widget.elapsedMs,
      running: running,
    );

    EditorialLiveStep? activeRunningStep;
    for (final s in widget.steps.reversed) {
      if (s.status == EditorialStepStatus.running) {
        activeRunningStep = s;
        break;
      }
    }

    final activeTitle = () {
      if (!running && widget.receiptSummary.trim().isNotEmpty) {
        return widget.receiptSummary.trim();
      }
      if (activeRunningStep != null &&
          activeRunningStep.title.trim().isNotEmpty) {
        return activeRunningStep.title.trim();
      }
      if (widget.headline.trim().isNotEmpty) return widget.headline.trim();
      return running ? '正在分析整理…' : '已完成分析';
    }();
    final normalizedActiveTitle = _normalizeCompare(activeTitle);

    final String? inlineCaption = () {
      if (!running || showTimeline) return null;
      final step =
          activeRunningStep ?? (singleRunningStep ? widget.steps.first : null);
      final rawDetail = step?.detail?.trim();
      if (rawDetail == null || rawDetail.isEmpty) return null;
      if (_normalizeCompare(rawDetail) == normalizedActiveTitle) return null;
      return rawDetail;
    }();

    final VoidCallback? inlineSkip = () {
      if (!running || showTimeline || widget.onSkipTool == null) return null;
      final step = activeRunningStep;
      if (step != null &&
          step.canSkip &&
          step.status == EditorialStepStatus.running &&
          step.toolName != null) {
        return () => widget.onSkipTool!(step.toolName!);
      }
      return null;
    }();
    final String? inlineSkipToolName = inlineSkip != null
        ? activeRunningStep?.toolName
        : null;

    final trimmedEffort = widget.effortLabel?.trim();
    final metaParts = <String>[
      if (running && trimmedEffort != null && trimmedEffort.isNotEmpty)
        '思考：$trimmedEffort',
      if (running && totalSteps > 1)
        '${(completedSteps + (activeRunningStep != null ? 1 : 0)).clamp(1, totalSteps)}/$totalSteps',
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

    List<Widget> buildTimelineRows({required bool reduceMotion}) {
      // Collect visible timeline items first so `isLast` is exact even when a
      // header-echo step is omitted.
      final items = <({EditorialLiveStep step, VoidCallback? onSkip})>[];
      for (final step in widget.steps) {
        final canSkipRow =
            step.canSkip &&
            step.status == EditorialStepStatus.running &&
            step.toolName != null &&
            widget.onSkipTool != null;

        // Deduplicate: when running and this active step's title is already
        // displayed as the ledger header, promote its factual detail to the
        // row body (or omit a pure echo row when it carries no detail/actions).
        final isHeaderEcho =
            running &&
            step.status == EditorialStepStatus.running &&
            _normalizeCompare(step.title) == normalizedActiveTitle;
        final trimmedDetail = step.detail?.trim() ?? '';
        if (isHeaderEcho &&
            trimmedDetail.isEmpty &&
            step.artifacts.isEmpty &&
            !canSkipRow) {
          continue;
        }
        final displayStep = isHeaderEcho && trimmedDetail.isNotEmpty
            ? EditorialLiveStep(
                id: step.id,
                title: trimmedDetail,
                status: step.status,
                toolName: step.toolName,
                durationMs: step.durationMs,
                artifacts: step.artifacts,
                canSkip: step.canSkip,
              )
            : step;
        items.add((
          step: displayStep,
          onSkip: canSkipRow ? () => widget.onSkipTool!(step.toolName!) : null,
        ));
      }
      return <Widget>[
        for (var i = 0; i < items.length; i++)
          _StepTimelineRow(
            thumbnailBuilder: widget.thumbnailBuilder,
            step: items[i].step,
            wrapText: widget.wrapText,
            isLast: i == items.length - 1,
            reduceMotion: reduceMotion,
            onSkip: items[i].onSkip,
          ),
      ];
    }

    final timelineRows = showTimeline
        ? buildTimelineRows(reduceMotion: reduce)
        : const <Widget>[];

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
            onTap: canToggleTimeline
                ? () => setState(() {
                    _userToggled = true;
                    _expanded = !_expanded;
                  })
                : null,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: running ? 3 : 2),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final textScale = MediaQuery.textScalerOf(context).scale(1);
                  final compact =
                      (widget.wrapText &&
                          constraints.maxWidth < 480 * textScale) ||
                      constraints.maxWidth < 260 ||
                      (constraints.maxWidth < 360 && textScale > 1.25);
                  final toggleHint = canToggleTimeline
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
                          maxLines: widget.wrapText ? null : 1,
                          overflow: widget.wrapText
                              ? TextOverflow.clip
                              : TextOverflow.ellipsis,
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
                      // Reserve the stop action independently of the clock.
                      // A new digit must not push the article down a line.
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              widget.onStop == null
                                  ? metaText
                                  : metaParts.join('·'),
                              semanticsLabel: metaText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              key: const Key('editorial_step_ledger_elapsed'),
                              style: type.metaMono.copyWith(
                                fontSize: 11,
                                color: tokens.accentAi,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (running && widget.onStop != null) ...[
                            const SizedBox(width: 8),
                            _StopPillButton(onStop: widget.onStop!),
                          ],
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          if (inlineCaption != null || inlineSkip != null)
            Padding(
              key: const Key('editorial_step_ledger_caption'),
              padding: const EdgeInsets.only(left: 14, top: 2, bottom: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  if (inlineCaption != null)
                    Expanded(
                      child: Text(
                        inlineCaption,
                        maxLines: widget.wrapText ? null : 2,
                        overflow: widget.wrapText
                            ? TextOverflow.clip
                            : TextOverflow.ellipsis,
                        style: type.metaMono.copyWith(
                          fontSize: 11,
                          color: tokens.inkSecondary,
                          height: 1.4,
                        ),
                      ),
                    )
                  else
                    const Spacer(),
                  if (inlineSkip != null &&
                      inlineSkipToolName != null) ...<Widget>[
                    const SizedBox(width: 8),
                    _SkipPillButton(
                      toolName: inlineSkipToolName,
                      onSkip: inlineSkip,
                    ),
                  ],
                ],
              ),
            ),
          if (!showTimeline && activeRunningStep?.toolName == 'view_image')
            _ImageStrip(activeRunningStep!, widget.thumbnailBuilder),
          () {
            Widget timelineBody = const SizedBox.shrink();
            if (timelineRows.isNotEmpty) {
              Widget listWidget = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: timelineRows,
              );
              final cap = widget.maxTimelineHeight;
              if (cap != null && cap > 0) {
                listWidget = ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: cap),
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      if (n.metrics.axis == Axis.vertical) {
                        _timelinePinnedToBottom =
                            (n.metrics.maxScrollExtent - n.metrics.pixels) <=
                            24.0;
                      }
                      return true;
                    },
                    // An overflow cue must be visible before the first drag.
                    // Keep it clear of durations and skip buttons.
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(
                        context,
                      ).copyWith(scrollbars: false),
                      child: RawScrollbar(
                        controller: _timelineScrollCtrl,
                        thumbVisibility: true,
                        thickness: 3,
                        radius: const Radius.circular(2),
                        thumbColor: tokens.inkMuted.withValues(alpha: 0.55),
                        child: SingleChildScrollView(
                          key: const Key('editorial_step_ledger_scroll'),
                          controller: _timelineScrollCtrl,
                          primary: false,
                          padding: const EdgeInsetsDirectional.only(end: 7),
                          child: listWidget,
                        ),
                      ),
                    ),
                  ),
                );
              }
              timelineBody = Padding(
                key: const Key('editorial_step_ledger_timeline'),
                padding: const EdgeInsets.only(top: 6, bottom: 2),
                child: listWidget,
              );
            }
            if (reduce) {
              return timelineBody;
            }
            return AnimatedSize(
              duration: const Duration(milliseconds: 240),
              curve: DejavuMotion.standardCurve,
              alignment: Alignment.topCenter,
              child: AnimatedOpacity(
                opacity: timelineRows.isNotEmpty ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 200),
                curve: DejavuMotion.standardCurve,
                child: timelineBody,
              ),
            );
          }(),
        ],
      ),
    );
  }
}

class _SkipPillButton extends StatelessWidget {
  const _SkipPillButton({required this.toolName, required this.onSkip});

  final String toolName;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return InkWell(
      key: Key('editorial_step_skip_$toolName'),
      onTap: onSkip,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
        decoration: BoxDecoration(
          color: tokens.accentAiSoft,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
          border: Border.all(color: tokens.accentAiBorder),
        ),
        child: Text(
          toolName == 'view_image' ? '跳过看图' : '跳过',
          style: type.uiLabel.copyWith(
            fontSize: 10.5,
            color: tokens.accentAi,
            fontWeight: FontWeight.w600,
          ),
        ),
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
  final Widget Function(String)? thumbnailBuilder;
  const _StepTimelineRow({
    this.thumbnailBuilder,
    required this.step,
    required this.wrapText,
    required this.isLast,
    required this.reduceMotion,
    this.onSkip,
  });

  final EditorialLiveStep step;
  final bool wrapText;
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
                      if (onSkip != null && step.toolName != null) ...<Widget>[
                        const SizedBox(width: 6),
                        _SkipPillButton(
                          toolName: step.toolName!,
                          onSkip: onSkip!,
                        ),
                      ],
                    ],
                  ),
                  if (step.detail != null &&
                      step.detail!.trim().isNotEmpty) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      step.detail!.trim(),
                      maxLines: wrapText ? null : 2,
                      overflow: wrapText
                          ? TextOverflow.clip
                          : TextOverflow.ellipsis,
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.inkSecondary,
                        height: 1.4,
                      ),
                    ),
                  ],
                  if (step.toolName == 'view_image')
                    _ImageStrip(step, thumbnailBuilder)
                  else if (step.artifacts.isNotEmpty) ...<Widget>[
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

/// Calm 2px editorial streaming caret rendered at the end of live streaming
/// prose instead of repeating a verbose "正在撰写…" line.
class EditorialStreamingCaret extends StatefulWidget {
  const EditorialStreamingCaret({this.color, this.height = 14, super.key});

  final Color? color;
  final double height;

  @override
  State<EditorialStreamingCaret> createState() =>
      _EditorialStreamingCaretState();
}

class _EditorialStreamingCaretState extends State<EditorialStreamingCaret>
    with SingleTickerProviderStateMixin {
  late final AnimationController _blink;

  @override
  void initState() {
    super.initState();
    _blink = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _sync() {
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce) {
      _blink.stop();
      _blink.value = 1.0;
    } else if (!_blink.isAnimating) {
      unawaited(_blink.repeat(reverse: true));
    }
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final barColor = widget.color ?? tokens.accentAi;
    if (reduce) {
      return Container(
        width: 2,
        height: widget.height,
        decoration: BoxDecoration(
          color: barColor,
          borderRadius: BorderRadius.circular(1),
        ),
      );
    }
    return AnimatedBuilder(
      animation: _blink,
      builder: (context, _) {
        final alpha =
            0.22 + 0.78 * Curves.easeInOutSine.transform(_blink.value);
        return Container(
          width: 2,
          height: widget.height,
          decoration: BoxDecoration(
            color: barColor.withValues(alpha: alpha),
            borderRadius: BorderRadius.circular(1),
          ),
        );
      },
    );
  }
}

/// Calm low-frequency breathing status dot for both community (`accentPrimary`)
/// and AI (`accentAi`) loading surfaces, replacing bare Material spinners.
class EditorialBreathingDot extends StatefulWidget {
  const EditorialBreathingDot({
    this.color,
    this.size = 7.0,
    this.active = true,
    super.key,
  });

  final Color? color;
  final double size;
  final bool active;

  @override
  State<EditorialBreathingDot> createState() => _EditorialBreathingDotState();
}

class _EditorialBreathingDotState extends State<EditorialBreathingDot>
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
  void didUpdateWidget(covariant EditorialBreathingDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _sync();
  }

  void _sync() {
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (widget.active && !reduce) {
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
    final baseColor = widget.color ?? tokens.accentPrimary;
    if (!widget.active || reduce) {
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
        final alpha = 0.40 + 0.60 * t;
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

/// Structured stage progress card for multi-stage AI workflows (e.g. Daily Catchup
/// sync -> triage -> cards, Day Recap). Displays real stage step ratio, detail,
/// 2px determinate/sweep hairline, and an optional Stop action.
class EditorialStageProgressCard extends StatelessWidget {
  const EditorialStageProgressCard({
    required this.stepIndex,
    required this.totalSteps,
    required this.fraction,
    required this.title,
    this.detail,
    this.onStop,
    this.inline = false,
    super.key,
  });

  final bool inline;
  final int stepIndex;
  final int totalSteps;
  final double fraction;
  final String title;
  final String? detail;
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final clamped = fraction.clamp(0.0, 1.0);
    if (inline) {
      return Semantics(
        label: '$stepIndex/$totalSteps',
        child: Text(
          title,
          style: type.metaMono.copyWith(fontSize: 11, color: tokens.accentAi),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        border: Border.all(color: tokens.accentAiBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    EditorialBreathingDot(color: tokens.accentAi, size: 6),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            totalSteps > 1
                                ? '$title · $stepIndex/$totalSteps'
                                : title,
                            style: type.uiLabel.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: tokens.accentAi,
                            ),
                          ),
                          if (detail != null &&
                              detail!.trim().isNotEmpty) ...<Widget>[
                            const SizedBox(height: 2),
                            Text(
                              detail!,
                              style: type.metaMono.copyWith(
                                fontSize: 11,
                                color: tokens.inkSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (onStop != null)
                  InkWell(
                    key: const Key('stage_progress_stop_btn'),
                    onTap: onStop,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.bgSubtle,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rSm,
                        ),
                        border: Border.all(color: tokens.borderSubtle),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            FLucideIcons.square,
                            size: 11,
                            color: tokens.inkPrimary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '停止',
                            style: type.uiLabel.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          EditorialAiHairline(
            phase: EditorialAiProgressPhase.tooling,
            determinateProgress: clamped > 0 ? clamped : null,
          ),
        ],
      ),
    );
  }
}

class _ImageStrip extends StatelessWidget {
  const _ImageStrip(this.step, this.builder);
  final EditorialLiveStep step;
  final Widget Function(String)? builder;
  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context),
        type = DejavuTypography.of(context);
    final items = step.artifacts
        .where((a) => a.startsWith('img:'))
        .map((a) => a.substring(4).split('|'))
        .where((a) => a.length >= 3)
        .take(4)
        .toList();
    if (items.isEmpty) return const SizedBox.shrink();
    final running = step.status == EditorialStepStatus.running;
    return SizedBox(
      key: ValueKey('image_strip_${step.id}'),
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        primary: false,
        children: [
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                child: SizedBox(
                  width: 48,
                  height: 36,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      builder?.call(item.first) ??
                          ColoredBox(
                            color: t.bgSubtle,
                            child: Icon(
                              FLucideIcons.image,
                              size: 14,
                              color: t.inkMuted,
                            ),
                          ),
                      if (running)
                        const RotatedBox(
                          quarterTurns: 1,
                          child: EditorialAiHairline(
                            phase: EditorialAiProgressPhase.tooling,
                          ),
                        ),
                      Positioned(
                        right: 1,
                        bottom: 1,
                        child: ColoredBox(
                          color: t.photoOverlayBackground,
                          child: Text(
                            item[1],
                            textScaler: TextScaler.noScaling,
                            style: type.metaMono.copyWith(
                              color: t.photoOverlayInk,
                              fontSize: 8,
                            ),
                          ),
                        ),
                      ),
                      if (step.status == EditorialStepStatus.done)
                        Positioned(
                          right: 3,
                          top: 3,
                          child: Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: t.semanticPositive,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          if (running)
            Center(
              child: Text(
                '${items.first[2]}px · 子调用',
                style: type.metaMono.copyWith(color: t.inkMuted, fontSize: 10),
              ),
            ),
        ],
      ),
    );
  }
}
