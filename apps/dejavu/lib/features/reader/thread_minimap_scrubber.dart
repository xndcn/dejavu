import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter, PointerDeviceKind;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart'
    show DragStartBehavior, GestureDisposition, PanGestureRecognizer;
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/settings_state.dart';
import 'thread_minimap_model.dart';

/// Callback triggered when the user finishes scrubbing or clicks on the minimap.
typedef MinimapJumpCallback =
    void Function({
      required int page,
      String? postId,
      int? floor,
      required double progress,
    });

/// Callback triggered after dwelling 500ms on an uncached page in slow mode.
typedef MinimapDwellPrefetchCallback =
    Future<void> Function(int page, LlmCancelToken cancelToken);

/// Fixed-width macro-spine + B3 inline magnifier minimap navigator (`S1 + 随镜收缩`).
///
/// - Desktop (`isWide`): fixed `62px` track (`10px` macro spine + `52px` canvas),
///   supporting `always` and `hover` visibility modes, hover live preview,
///   click-to-jump, drag-to-scrub, left-pull or `Shift` slow magnifier, and `Esc` cancel.
/// - Mobile (`!isWide`): hidden while reading; reveals a compact right-edge handle
///   while scrolling (pure page number for multi-page threads, 3-line dial capsule
///   for single-page threads), expands to a fixed `50px` track (`8px` macro spine +
///   `42px` canvas) on touch drag with left-pull slow magnifier and 60ms lift stabilizer.
class ThreadMinimapOverlay extends StatefulWidget {
  const ThreadMinimapOverlay({
    required this.snapshot,
    required this.isWide,
    required this.desktopMode,
    required this.dwellPrefetchEnabled,
    required this.viewportStartProgress,
    required this.viewportEndProgress,
    required this.currentPage,
    required this.scrollingPulse,
    required this.onJump,
    required this.onDwellPrefetchPage,
    super.key,
    this.now,
    this.dwellDuration = const Duration(milliseconds: 500),
    this.mobileHandleHideDelay = const Duration(milliseconds: 1800),
  });

  final ThreadMinimapSnapshot snapshot;
  final bool isWide;
  final ReaderMinimapDesktopMode desktopMode;
  final bool dwellPrefetchEnabled;
  final double viewportStartProgress;
  final double viewportEndProgress;
  final int currentPage;

  /// Incremented by the host reader whenever the user scrolls so the mobile
  /// compact handle reveals and then softly fades after [mobileHandleHideDelay].
  final ValueListenable<int> scrollingPulse;
  final MinimapJumpCallback onJump;
  final MinimapDwellPrefetchCallback onDwellPrefetchPage;
  final DateTime? now;
  final Duration dwellDuration;
  final Duration mobileHandleHideDelay;

  @override
  State<ThreadMinimapOverlay> createState() => ThreadMinimapOverlayState();
}

class ThreadMinimapOverlayState extends State<ThreadMinimapOverlay>
    with TickerProviderStateMixin {
  static const double _desktopTrackWidth = 62;
  static const double _desktopSpineWidth = 10;
  static const double _mobileTrackWidth = 50;
  static const double _mobileSpineWidth = 8;
  static const double _topBadgeHeight = 19;
  static const double _dateRailWidth = 45;
  static const double _fastCardGap = 8;
  static const double _slowCardGap = _dateRailWidth + 8;

  late final AnimationController _dwellProgressController;
  final MinimapReleaseStabilizer _releaseStabilizer =
      MinimapReleaseStabilizer();

  bool _desktopHoveringRail = false;
  bool _desktopHoverExpanded = false;
  Timer? _hoverCollapseTimer;

  bool _mobileHandleVisible = false;
  Timer? _mobileHandleTimer;

  bool _dragging = false;
  bool _slowMode = false;
  bool _shiftHeld = false;
  bool _cancelledByEsc = false;

  // Coordinates relative to the overlay box.
  double _trackTop = 12;
  double _trackHeight = 320;
  double _activeProgress = 0;
  double _pointerY = 0;
  double _slowAnchorY = 0;
  double _slowAnchorProgress = 0;
  // On mobile, anchor fast-scrubbing from the handle's grab point so grabbing
  // the handle never jumps the pointer to the top when the track expands.
  double _mobileGrabAnchorY = 0;
  double _mobileGrabAnchorProgress = 0;
  bool _mobileHasMoved = false;

  // Measured height of the active side preview card for exact occlusion fading.
  final GlobalKey _sideCardKey = GlobalKey();
  double? _measuredCardHeight;
  bool _cardMeasureScheduled = false;

  // Active B3 inline lens height animation (`~160ms`, instant under reduceMotion).
  late final AnimationController _lensAnimController;

  // Haptic throttling state.
  String? _lastHapticPostId;
  int? _lastHapticPage;
  DateTime _lastFloorHapticAt = DateTime.fromMillisecondsSinceEpoch(0);

  // Dwell prefetch state (slow mode on uncached page for 500ms).
  int? _dwellPendingPage;
  int? _prefetchingPage;
  Timer? _dwellTimer;
  LlmCancelToken? _prefetchCancel;

  /// Whether a scrub drag is currently active (used by keyboard Esc handling).
  bool get isDragging => _dragging;

  double get _trackWidth =>
      widget.isWide ? _desktopTrackWidth : _mobileTrackWidth;
  double get _spineWidth =>
      widget.isWide ? _desktopSpineWidth : _mobileSpineWidth;
  double get _leftPullThreshold => widget.isWide ? 42.0 : 30.0;
  double get _bodyHeight => math.max(120.0, _trackHeight - _topBadgeHeight);

  bool get _isInteractiveVisible => _dragging || _desktopHoveringRail;

  bool get _trackExpanded {
    if (!widget.isWide) return _dragging;
    if (widget.desktopMode == ReaderMinimapDesktopMode.always) return true;
    return _dragging || _desktopHoverExpanded;
  }

  /// Cancels an active scrub drag (e.g. on desktop `Esc`) without jumping.
  bool cancelActiveScrub() {
    if (!_dragging) return false;
    _cancelDwellPrefetch();
    _lensAnimController.value = 0.0;
    setState(() {
      _dragging = false;
      _slowMode = false;
      _cancelledByEsc = true;
      _releaseStabilizer.clear();
    });
    return true;
  }

  @override
  void initState() {
    super.initState();
    _dwellProgressController = AnimationController(
      vsync: this,
      duration: widget.dwellDuration,
    );
    _lensAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
    );
    _activeProgress = widget.viewportStartProgress.clamp(0.0, 1.0);
    widget.scrollingPulse.addListener(_onReaderScrolled);
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
  }

  @override
  void didUpdateWidget(covariant ThreadMinimapOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollingPulse != widget.scrollingPulse) {
      oldWidget.scrollingPulse.removeListener(_onReaderScrolled);
      widget.scrollingPulse.addListener(_onReaderScrolled);
    }
    if (oldWidget.dwellDuration != widget.dwellDuration) {
      _dwellProgressController.duration = widget.dwellDuration;
    }
    if (!widget.dwellPrefetchEnabled && _dwellPendingPage != null) {
      _cancelDwellPrefetch();
    }
    if (_dragging && _slowMode) {
      // If a prefetched page just arrived, refresh the dwell state cleanly
      // and re-anchor the slow-mode floor cursor so subsequent steps walk
      // floor-by-floor inside the newly arrived page rather than damping.
      final target = widget.snapshot.resolveProgress(_activeProgress);
      if (target.isCached && _prefetchingPage == target.page) {
        _prefetchingPage = null;
        _dwellPendingPage = null;
        _dwellProgressController.reset();
        _slowAnchorY = _pointerY;
        _slowAnchorProgress = target.progress;
      }
    }
    if (oldWidget.desktopMode != widget.desktopMode &&
        widget.desktopMode == ReaderMinimapDesktopMode.hover &&
        !_dragging &&
        !_desktopHoveringRail) {
      _desktopHoverExpanded = false;
    }
  }

  @override
  void dispose() {
    widget.scrollingPulse.removeListener(_onReaderScrolled);
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    _hoverCollapseTimer?.cancel();
    _mobileHandleTimer?.cancel();
    _cancelDwellPrefetch();
    _dwellProgressController.dispose();
    _lensAnimController.dispose();
    super.dispose();
  }

  void _onReaderScrolled() {
    if (widget.isWide) return;
    _mobileHandleTimer?.cancel();
    if (!_mobileHandleVisible && mounted) {
      setState(() => _mobileHandleVisible = true);
    }
    _mobileHandleTimer = Timer(widget.mobileHandleHideDelay, () {
      if (mounted && !_dragging) {
        setState(() => _mobileHandleVisible = false);
      }
    });
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (!mounted) return false;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape && _dragging) {
      cancelActiveScrub();
      return true;
    }
    if (key == LogicalKeyboardKey.shiftLeft ||
        key == LogicalKeyboardKey.shiftRight ||
        key == LogicalKeyboardKey.shift) {
      final pressed = HardwareKeyboard.instance.isShiftPressed;
      if (pressed != _shiftHeld) {
        _shiftHeld = pressed;
        if (_dragging) {
          _applySlowModeTransition(pressed);
        }
      }
    }
    return false;
  }

  void _applySlowModeTransition(bool nextSlow) {
    if (_slowMode == nextSlow) return;
    unawaited(HapticFeedback.selectionClick());
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (nextSlow) {
      _slowAnchorY = _pointerY;
      _slowAnchorProgress = _activeProgress;
      if (reduceMotion) {
        _lensAnimController.value = 1.0;
      } else {
        unawaited(_lensAnimController.forward());
      }
    } else {
      _cancelDwellPrefetch();
      // On mobile, re-anchor fast scrubbing at the current pointer & progress
      // so returning right from slow mode stays seamlessly continuous without
      // snapping back to the pre-slow vertical offset.
      if (!widget.isWide) {
        _mobileGrabAnchorY = _pointerY;
        _mobileGrabAnchorProgress = _activeProgress;
      }
      if (reduceMotion) {
        _lensAnimController.value = 0.0;
      } else {
        unawaited(_lensAnimController.reverse());
      }
    }
    setState(() {
      _slowMode = nextSlow;
    });
    if (nextSlow) {
      _evaluateDwellPrefetch();
    }
  }

  double _bodyYFromOverlayY(double overlayY) =>
      (overlayY - _trackTop - _topBadgeHeight).clamp(0.0, _bodyHeight);

  double _progressFromOverlayY(double overlayY) =>
      (_bodyYFromOverlayY(overlayY) / _bodyHeight).clamp(0.0, 1.0);

  void _startScrub(
    Offset localPos,
    double overlayWidth, {
    double? initialProgressOverride,
  }) {
    _cancelledByEsc = false;
    _hoverCollapseTimer?.cancel();
    _mobileHandleTimer?.cancel();
    _releaseStabilizer.clear();
    final now = DateTime.now();
    _pointerY = localPos.dy;
    _releaseStabilizer.record(_pointerY, now);
    final progress =
        (initialProgressOverride ?? _progressFromOverlayY(localPos.dy)).clamp(
          0.0,
          1.0,
        );
    _mobileGrabAnchorY = _pointerY;
    _mobileGrabAnchorProgress = progress;
    _mobileHasMoved = false;
    final initialShift =
        widget.isWide && HardwareKeyboard.instance.isShiftPressed;
    _shiftHeld = initialShift;
    final target = widget.snapshot.resolveProgress(progress);
    _lastHapticPage = target.page;
    _lastHapticPostId = target.post?.post.id;

    setState(() {
      _dragging = true;
      _desktopHoverExpanded = true;
      _activeProgress = progress;
      _slowMode = initialShift;
      if (initialShift) {
        _slowAnchorY = _pointerY;
        _slowAnchorProgress = progress;
        _lensAnimController.value = 1.0;
      } else {
        _lensAnimController.value = 0.0;
      }
    });
    unawaited(HapticFeedback.selectionClick());
    if (_slowMode) {
      _evaluateDwellPrefetch();
    }
  }

  double _fastProgressForY(double overlayY) {
    if (!widget.isWide) {
      return (_mobileGrabAnchorProgress +
              (overlayY - _mobileGrabAnchorY) / _bodyHeight)
          .clamp(0.0, 1.0);
    }
    return _progressFromOverlayY(overlayY);
  }

  void _updateScrub(Offset localPos, double overlayWidth) {
    if (!_dragging || _cancelledByEsc) return;
    final now = DateTime.now();
    _pointerY = localPos.dy;
    if (!widget.isWide &&
        ((_pointerY - _mobileGrabAnchorY).abs() > 2.0 ||
            (overlayWidth - _trackWidth - localPos.dx) >= _leftPullThreshold)) {
      _mobileHasMoved = true;
    }
    _releaseStabilizer.record(_pointerY, now);

    final trackLeftEdge = overlayWidth - _trackWidth;
    final pulledLeft = (trackLeftEdge - localPos.dx) >= _leftPullThreshold;
    final shouldSlow =
        pulledLeft ||
        (widget.isWide && HardwareKeyboard.instance.isShiftPressed);

    if (shouldSlow != _slowMode) {
      _applySlowModeTransition(shouldSlow);
    }

    final MinimapPointerTarget target;
    if (_slowMode) {
      target = widget.snapshot.resolveSlowStep(
        anchorProgress: _slowAnchorProgress,
        deltaY: _pointerY - _slowAnchorY,
        trackHeight: _bodyHeight,
      );
    } else {
      final p = _fastProgressForY(_pointerY);
      target = widget.snapshot.resolveProgress(p);
    }

    _emitScrubHaptics(target, now);
    setState(() {
      _activeProgress = target.progress;
    });
    if (_slowMode) {
      _evaluateDwellPrefetch();
    } else {
      _cancelDwellPrefetch();
    }
  }

  void _endScrub(double overlayWidth, {required bool commit}) {
    if (!_dragging) return;
    final wasSlow = _slowMode;
    final shouldCommit =
        commit && !_cancelledByEsc && (widget.isWide || _mobileHasMoved);
    final now = DateTime.now();
    MinimapPointerTarget finalTarget;
    if (!widget.isWide) {
      final stableY = _releaseStabilizer.stabilizedY(_pointerY, now);
      if (wasSlow) {
        finalTarget = widget.snapshot.resolveSlowStep(
          anchorProgress: _slowAnchorProgress,
          deltaY: stableY - _slowAnchorY,
          trackHeight: _bodyHeight,
        );
      } else {
        finalTarget = widget.snapshot.resolveProgress(
          _fastProgressForY(stableY),
        );
      }
    } else {
      finalTarget = widget.snapshot.resolveProgress(_activeProgress);
    }

    _cancelDwellPrefetch();
    _releaseStabilizer.clear();
    _lensAnimController.value = 0.0;

    setState(() {
      _dragging = false;
      _slowMode = false;
    });

    if (widget.isWide &&
        widget.desktopMode == ReaderMinimapDesktopMode.hover &&
        !_desktopHoveringRail) {
      _hoverCollapseTimer?.cancel();
      _hoverCollapseTimer = Timer(const Duration(milliseconds: 220), () {
        if (mounted && !_desktopHoveringRail && !_dragging) {
          setState(() => _desktopHoverExpanded = false);
        }
      });
    }

    if (shouldCommit) {
      widget.onJump(
        page: finalTarget.page,
        postId: finalTarget.post?.post.id,
        floor: finalTarget.post?.displayFloor,
        progress: finalTarget.progress,
      );
    }
    _cancelledByEsc = false;

    if (!widget.isWide) {
      _onReaderScrolled();
    }
  }

  void _emitScrubHaptics(MinimapPointerTarget target, DateTime now) {
    if (target.page != _lastHapticPage) {
      _lastHapticPage = target.page;
      _lastHapticPostId = target.post?.post.id;
      _lastFloorHapticAt = now;
      unawaited(HapticFeedback.lightImpact());
      return;
    }
    if (_slowMode &&
        target.post != null &&
        target.post!.post.id != _lastHapticPostId) {
      _lastHapticPostId = target.post!.post.id;
      // Throttle floor-level haptics on mobile so fast slow-mode sweeps stay crisp.
      if (now.difference(_lastFloorHapticAt).inMilliseconds >= 36) {
        _lastFloorHapticAt = now;
        unawaited(HapticFeedback.selectionClick());
      }
    }
  }

  void _evaluateDwellPrefetch() {
    if (!_dragging || !_slowMode || !widget.dwellPrefetchEnabled) {
      _cancelDwellPrefetch();
      return;
    }
    final target = widget.snapshot.resolveProgress(_activeProgress);
    if (target.isCached) {
      _cancelDwellPrefetch();
      return;
    }
    if (_dwellPendingPage == target.page || _prefetchingPage == target.page) {
      return;
    }

    _cancelDwellPrefetch();
    final page = target.page;
    _dwellPendingPage = page;
    unawaited(_dwellProgressController.forward(from: 0));
    _dwellTimer = Timer(widget.dwellDuration, () {
      if (!mounted || !_dragging || !_slowMode || _dwellPendingPage != page) {
        return;
      }
      final current = widget.snapshot.resolveProgress(_activeProgress);
      if (current.isCached || current.page != page) return;
      final token = LlmCancelToken();
      _prefetchCancel = token;
      setState(() {
        _prefetchingPage = page;
      });
      unawaited(
        widget.onDwellPrefetchPage(page, token).whenComplete(() {
          if (!mounted) return;
          if (_prefetchCancel == token) {
            setState(() {
              _prefetchCancel = null;
              if (_prefetchingPage == page) _prefetchingPage = null;
              if (_dwellPendingPage == page) _dwellPendingPage = null;
            });
            _dwellProgressController.reset();
          }
        }),
      );
    });
  }

  void _cancelDwellPrefetch() {
    _dwellTimer?.cancel();
    _dwellTimer = null;
    _prefetchCancel?.cancel();
    _prefetchCancel = null;
    _dwellPendingPage = null;
    _prefetchingPage = null;
    _dwellProgressController.stop();
    _dwellProgressController.reset();
  }

  void _onDesktopEnterRail(PointerEnterEvent event) {
    _hoverCollapseTimer?.cancel();
    if (_dragging) {
      setState(() {
        _desktopHoveringRail = true;
        _desktopHoverExpanded = true;
      });
      return;
    }
    final overlayPos = _globalToOverlayLocal(event.position);
    setState(() {
      _desktopHoveringRail = true;
      _desktopHoverExpanded = true;
      _activeProgress = _progressFromOverlayY(overlayPos.dy);
    });
  }

  void _onDesktopHoverRail(PointerHoverEvent event) {
    if (_dragging) return;
    _hoverCollapseTimer?.cancel();
    final overlayPos = _globalToOverlayLocal(event.position);
    final nextProgress = _progressFromOverlayY(overlayPos.dy);
    if (!_desktopHoveringRail ||
        (nextProgress - _activeProgress).abs() > 0.001) {
      setState(() {
        _desktopHoveringRail = true;
        _desktopHoverExpanded = true;
        _activeProgress = nextProgress;
      });
    }
  }

  void _onDesktopExitRail(PointerExitEvent event) {
    setState(() {
      _desktopHoveringRail = false;
    });
    if (_dragging) return;
    if (widget.desktopMode == ReaderMinimapDesktopMode.hover) {
      _hoverCollapseTimer?.cancel();
      _hoverCollapseTimer = Timer(const Duration(milliseconds: 220), () {
        if (mounted && !_desktopHoveringRail && !_dragging) {
          setState(() => _desktopHoverExpanded = false);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final now = widget.now ?? DateTime.now();

    return LayoutBuilder(
      builder: (context, constraints) {
        final overlayWidth = constraints.maxWidth;
        final overlayHeight = constraints.maxHeight;
        if (overlayWidth < 120 || overlayHeight < 140) {
          return const SizedBox.shrink();
        }

        // Always keep `viewportStartProgress` clamped cleanly in [0, 1].
        final liveStart = widget.viewportStartProgress.clamp(0.0, 1.0);
        final liveEnd = widget.viewportEndProgress.clamp(liveStart, 1.0);
        final topMargin = widget.isWide ? 14.0 : 12.0;
        final bottomMargin = widget.isWide ? 14.0 : 76.0;
        _trackTop = topMargin;
        _trackHeight = math.max(
          140.0,
          overlayHeight - topMargin - bottomMargin,
        );
        final bodyTop = _trackTop + _topBadgeHeight;
        final bodyHeight = _bodyHeight;

        final target = widget.snapshot.resolveProgress(_activeProgress);
        final lensSlice = _slowMode
            ? widget.snapshot.buildLensSlice(target, maxRows: 15, now: now)
            : null;

        // Compute B3 inline magnifier vertical geometry.
        final lensDesiredHeight = math.min(
          widget.isWide ? 222.0 : 210.0,
          math.max(120.0, bodyHeight * 0.72),
        );
        final pointerBodyY = (_activeProgress * bodyHeight).clamp(
          0.0,
          bodyHeight,
        );
        final lensTopInBody = (pointerBodyY - lensDesiredHeight / 2)
            .clamp(0.0, math.max<double>(0.0, bodyHeight - lensDesiredHeight))
            .toDouble();
        final lensBottomInBody = lensTopInBody + lensDesiredHeight;

        // Compute side preview card vertical bounds (using live measured height
        // when available so date occlusion stays exact under 1.5x text scale).
        final fallbackCardHeight = _slowMode
            ? (target.isCached ? 168.0 : 108.0)
            : (target.isCached ? 164.0 : 96.0);
        final cardHeight = _measuredCardHeight ?? fallbackCardHeight;
        final desiredCardTop = bodyTop + pointerBodyY - cardHeight / 2;
        final cardTop = desiredCardTop
            .clamp(
              topMargin,
              math.max<double>(
                topMargin,
                overlayHeight - bottomMargin - cardHeight,
              ),
            )
            .toDouble();
        final cardBottom = cardTop + cardHeight;

        if (_isInteractiveVisible && !_cardMeasureScheduled) {
          _cardMeasureScheduled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _cardMeasureScheduled = false;
            if (!mounted || !_isInteractiveVisible) return;
            final box =
                _sideCardKey.currentContext?.findRenderObject() as RenderBox?;
            if (box != null && box.hasSize) {
              final measured = box.size.height;
              if (_measuredCardHeight == null ||
                  (measured - _measuredCardHeight!).abs() > 2.0) {
                setState(() => _measuredCardHeight = measured);
              }
            }
          });
        } else if (!_isInteractiveVisible && _measuredCardHeight != null) {
          _measuredCardHeight = null;
        }

        final maxCardWidth = math.max(
          160.0,
          overlayWidth -
              _trackWidth -
              (_slowMode ? _slowCardGap : _fastCardGap) -
              12,
        );
        final cardWidth = math.min(
          maxCardWidth,
          _slowMode
              ? (widget.isWide ? 290.0 : 238.0)
              : (widget.isWide ? 286.0 : 262.0),
        );

        final macroMarkers = widget.snapshot.layoutMacroDateMarkers(
          trackHeight: bodyHeight,
          minSpacingPx: 24,
        );

        final animDuration = reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 170);

        return Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            // 1. Frosted date column (`S1 + 随镜收缩`): mounted ONLY when active.
            if (_isInteractiveVisible)
              _buildFrostedDateRail(
                tokens: tokens,
                type: type,
                reduceMotion: reduceMotion,
                bodyTop: bodyTop,
                bodyHeight: bodyHeight,
                lensTopInBody: lensTopInBody,
                lensHeight: lensDesiredHeight,
                cardTop: cardTop,
                cardBottom: cardBottom,
                macroMarkers: macroMarkers,
                activeTarget: target,
                lensSlice: lensSlice,
              ),

            // 2. Subtle left-pull guidance dashed line during initial fast drag.
            if (_dragging && !_slowMode)
              Positioned(
                top: _trackTop,
                right: _trackWidth + _leftPullThreshold,
                height: _trackHeight,
                child: IgnorePointer(
                  child: CustomPaint(
                    size: Size(1, _trackHeight),
                    painter: _LeftPullGuidePainter(
                      color: tokens.borderStrong.withValues(alpha: 0.42),
                    ),
                  ),
                ),
              ),

            // 3. S1 Side Preview Card (fast multi-floor / slow single-floor / uncached dwell).
            if (_isInteractiveVisible)
              AnimatedPositioned(
                duration: animDuration,
                curve: Curves.easeOutQuart,
                top: cardTop,
                right: _trackWidth + (_slowMode ? _slowCardGap : _fastCardGap),
                width: cardWidth,
                child: IgnorePointer(
                  child: KeyedSubtree(
                    key: _sideCardKey,
                    child: _MinimapSidePreviewCard(
                      key: ValueKey<String>(
                        _slowMode ? 'minimap_slow_card' : 'minimap_fast_card',
                      ),
                      snapshot: widget.snapshot,
                      target: target,
                      slowMode: _slowMode,
                      isWide: widget.isWide,
                      dwellPrefetchEnabled: widget.dwellPrefetchEnabled,
                      prefetching: _prefetchingPage == target.page,
                      dwellAnimation: _dwellProgressController,
                      now: now,
                    ),
                  ),
                ),
              ),

            // 4. Right-edge minimap track or collapsed handle.
            if (widget.isWide)
              _buildDesktopRailOrHandle(
                tokens: tokens,
                type: type,
                overlayWidth: overlayWidth,
                bodyHeight: bodyHeight,
                lensTopInBody: lensTopInBody,
                lensBottomInBody: lensBottomInBody,
                lensSlice: lensSlice,
                animDuration: animDuration,
                viewportStart: liveStart,
                viewportEnd: liveEnd,
              )
            else
              _buildMobileHandleAndRail(
                tokens: tokens,
                type: type,
                overlayWidth: overlayWidth,
                bodyHeight: bodyHeight,
                lensTopInBody: lensTopInBody,
                lensBottomInBody: lensBottomInBody,
                lensSlice: lensSlice,
                animDuration: animDuration,
                viewportStart: liveStart,
                viewportEnd: liveEnd,
              ),
          ],
        );
      },
    );
  }

  Widget _buildFrostedDateRail({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required bool reduceMotion,
    required double bodyTop,
    required double bodyHeight,
    required double lensTopInBody,
    required double lensHeight,
    required double cardTop,
    required double cardBottom,
    required List<({MinimapDateMarker marker, double y})> macroMarkers,
    required MinimapPointerTarget activeTarget,
    required MinimapLensSlice? lensSlice,
  }) {
    final isShrunk = _slowMode && lensSlice != null;
    final railTop = isShrunk ? bodyTop + lensTopInBody : bodyTop;
    final railHeight = isShrunk ? lensHeight : bodyHeight;
    final surfaceTint = tokens.bgSurface.withValues(
      alpha: tokens.isDark ? 0.80 : 0.84,
    );
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 165);

    return AnimatedPositioned(
      key: const Key('minimap_frosted_date_rail'),
      duration: duration,
      curve: Curves.easeOutQuart,
      top: railTop,
      right: _trackWidth,
      width: _dateRailWidth,
      height: railHeight,
      child: IgnorePointer(
        child: ClipRRect(
          borderRadius: BorderRadius.horizontal(
            left: Radius.circular(
              isShrunk ? DejavuThemeTokens.rSm : DejavuThemeTokens.rXs,
            ),
          ),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 11, sigmaY: 11),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: surfaceTint,
                borderRadius: BorderRadius.horizontal(
                  left: Radius.circular(
                    isShrunk ? DejavuThemeTokens.rSm : DejavuThemeTokens.rXs,
                  ),
                ),
                border: Border(
                  left: BorderSide(
                    color: isShrunk
                        ? tokens.accentPrimary
                        : tokens.borderSubtle,
                  ),
                  top: BorderSide(
                    color: isShrunk
                        ? tokens.accentPrimary
                        : tokens.borderSubtle,
                  ),
                  bottom: BorderSide(
                    color: isShrunk
                        ? tokens.accentPrimary
                        : tokens.borderSubtle,
                  ),
                ),
              ),
              child: isShrunk
                  ? _buildLensTicksLayer(
                      tokens: tokens,
                      type: type,
                      lensSlice: lensSlice,
                      lensHeight: lensHeight,
                    )
                  : _buildMacroDateLabelsLayer(
                      tokens: tokens,
                      type: type,
                      bodyTop: bodyTop,
                      cardTop: cardTop,
                      cardBottom: cardBottom,
                      macroMarkers: macroMarkers,
                      activeDayKey: activeTarget.post?.dayKey,
                      reduceMotion: reduceMotion,
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMacroDateLabelsLayer({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required double bodyTop,
    required double cardTop,
    required double cardBottom,
    required List<({MinimapDateMarker marker, double y})> macroMarkers,
    required String? activeDayKey,
    required bool reduceMotion,
  }) {
    final occludeMin = cardTop - 10;
    final occludeMax = cardBottom + 10;
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 110);

    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        for (final item in macroMarkers)
          Positioned(
            top: (item.y - 7)
                .clamp(0.0, math.max<double>(0.0, _bodyHeight - 14))
                .toDouble(),
            left: 2,
            right: 4,
            child: AnimatedOpacity(
              key: ValueKey<String>(
                'minimap_macro_date_${item.marker.dayKey}_${item.marker.page}',
              ),
              duration: duration,
              opacity:
                  (bodyTop + item.y) >= occludeMin &&
                      (bodyTop + item.y) <= occludeMax
                  ? 0.0
                  : 1.0,
              child: Text(
                item.marker.label,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: type.metaMono.copyWith(
                  fontSize: 9.5,
                  height: 1.15,
                  fontWeight: item.marker.dayKey == activeDayKey
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: item.marker.dayKey == activeDayKey
                      ? tokens.accentPrimary
                      : tokens.inkSecondary,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildLensTicksLayer({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required MinimapLensSlice lensSlice,
    required double lensHeight,
  }) {
    final count = math.max(1, lensSlice.entries.length);
    const padV = 6.0;
    final usableH = math.max(20.0, lensHeight - padV * 2);
    final rowH = usableH / count;

    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        for (final tick in lensSlice.ticks)
          Positioned(
            top: (padV + (tick.rowIndex + 0.5) * rowH - 7)
                .clamp(2.0, math.max<double>(2.0, lensHeight - 15))
                .toDouble(),
            left: 2,
            right: 0,
            child: Row(
              key: ValueKey<String>(
                'minimap_lens_tick_${tick.rowIndex}_${tick.label}',
              ),
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                Flexible(
                  child: Text(
                    tick.label,
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: type.metaMono.copyWith(
                      fontSize: 9.0,
                      height: 1.1,
                      fontWeight: tick.isDayBoundary
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: tick.isDayBoundary
                          ? tokens.accentPrimary
                          : tokens.inkSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                Container(
                  width: 6,
                  height: 1,
                  color: tick.isDayBoundary
                      ? tokens.accentPrimary
                      : tokens.borderStrong,
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildDesktopRailOrHandle({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required double overlayWidth,
    required double bodyHeight,
    required double lensTopInBody,
    required double lensBottomInBody,
    required MinimapLensSlice? lensSlice,
    required Duration animDuration,
    required double viewportStart,
    required double viewportEnd,
  }) {
    final isHoverMode = widget.desktopMode == ReaderMinimapDesktopMode.hover;
    final expanded = _trackExpanded;
    final hitWidth = expanded ? _trackWidth : 44.0;

    return Positioned(
      top: _trackTop,
      right: 0,
      width: hitWidth,
      height: _trackHeight,
      child: MouseRegion(
        onEnter: _onDesktopEnterRail,
        onHover: _onDesktopHoverRail,
        onExit: _onDesktopExitRail,
        cursor: _dragging
            ? SystemMouseCursors.grabbing
            : SystemMouseCursors.grab,
        child: Listener(
          key: const Key('reader_minimap_gesture_area'),
          behavior: HitTestBehavior.translucent,
          onPointerDown: (event) {
            if (!expanded && !isHoverMode) return;
            if (event.buttons != 1 && event.kind == PointerDeviceKind.mouse) {
              return;
            }
            final overlayPos = _globalToOverlayLocal(event.position);
            _startScrub(overlayPos, overlayWidth);
          },
          onPointerMove: (event) {
            if (!_dragging) return;
            final overlayPos = _globalToOverlayLocal(event.position);
            _updateScrub(overlayPos, overlayWidth);
          },
          onPointerUp: (_) => _endScrub(overlayWidth, commit: true),
          onPointerCancel: (_) => _endScrub(overlayWidth, commit: false),
          child: Stack(
            alignment: Alignment.topRight,
            children: <Widget>[
              if (isHoverMode && !expanded)
                _buildDesktopCollapsedHandle(
                  tokens,
                  type,
                  viewportStart: viewportStart,
                  viewportEnd: viewportEnd,
                ),
              if (expanded)
                AnimatedOpacity(
                  duration: animDuration,
                  opacity: 1.0,
                  child: _buildTrackSurface(
                    tokens: tokens,
                    type: type,
                    bodyHeight: bodyHeight,
                    lensTopInBody: lensTopInBody,
                    lensBottomInBody: lensBottomInBody,
                    lensSlice: lensSlice,
                    elevated: _isInteractiveVisible,
                    viewportStart: viewportStart,
                    viewportEnd: viewportEnd,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopCollapsedHandle(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required double viewportStart,
    required double viewportEnd,
  }) {
    final span = (viewportEnd - viewportStart).clamp(0.0, 1.0);
    final scrollable = 1.0 - span;
    final handleProgress = scrollable <= 0.001
        ? 0.0
        : (viewportStart / scrollable).clamp(0.0, 1.0).toDouble();
    final handleTop =
        (6.0 + handleProgress * math.max<double>(0.0, _trackHeight - 42))
            .clamp(6.0, math.max<double>(6.0, _trackHeight - 36))
            .toDouble();
    return SizedBox(
      key: const Key('minimap_desktop_collapsed_handle'),
      width: _EdgeHandleCapsule.unifiedWidth + 2,
      height: _trackHeight,
      child: Stack(
        alignment: Alignment.topRight,
        children: <Widget>[
          Positioned(
            top: 4,
            bottom: 4,
            right: 2,
            width: 2,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: tokens.borderSubtle,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ),
          Positioned(
            top: handleTop,
            right: 0,
            child: _EdgeHandleCapsule(
              isSinglePage: widget.snapshot.isSinglePage,
              currentPage: widget.currentPage,
              useDesktopKey: true,
            ),
          ),
        ],
      ),
    );
  }

  Offset _globalToOverlayLocal(Offset globalPosition) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return globalPosition;
    return box.globalToLocal(globalPosition);
  }

  Widget _buildMobileHandleAndRail({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required double overlayWidth,
    required double bodyHeight,
    required double lensTopInBody,
    required double lensBottomInBody,
    required MinimapLensSlice? lensSlice,
    required Duration animDuration,
    required double viewportStart,
    required double viewportEnd,
  }) {
    // Map the scroll thumb position across the full track height using
    // `viewportStart / (1 - viewportSpan)` (standard scrollbar thumb mapping),
    // so reaching the bottom of the thread brings the edge handle all the way
    // down to the track bottom — even on short threads with only a few floors
    // where `viewportEnd == 1.0` while `viewportStart` is small.
    // Meanwhile, dragging still starts from `initialGrabProgress` interpolated
    // smoothly between `viewportStart` (at top) and `viewportEnd` (at bottom)
    // so scrubbing feels 1:1 from where the finger lands.
    final isSingleFloor =
        widget.snapshot.isSinglePage &&
        widget.snapshot.allCachedEntries.length <= 1;
    final span = (viewportEnd - viewportStart).clamp(0.0, 1.0);
    final scrollable = 1.0 - span;
    final handleProgress = isSingleFloor || scrollable <= 0.001
        ? 0.0
        : (viewportStart / scrollable).clamp(0.0, 1.0).toDouble();
    final maxTopOffset = math.max<double>(0.0, _trackHeight - 54);
    final topPos = (_trackTop + handleProgress * maxTopOffset).toDouble();
    final grabProgress = isSingleFloor
        ? 0.0
        : (viewportStart + span * handleProgress).clamp(0.0, 1.0).toDouble();

    final boxTop = _dragging ? _trackTop : topPos;
    final boxWidth = _dragging ? _trackWidth : 44.0;
    final boxHeight = _dragging ? _trackHeight : 54.0;

    return Positioned(
      top: boxTop,
      right: 0,
      width: boxWidth,
      height: boxHeight,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerUp: (_) {
          if (_dragging) _endScrub(overlayWidth, commit: true);
        },
        onPointerCancel: (_) {
          if (_dragging) _endScrub(overlayWidth, commit: false);
        },
        child: RawGestureDetector(
          key: const Key('reader_minimap_mobile_handle'),
          behavior: _dragging
              ? HitTestBehavior.opaque
              : HitTestBehavior.translucent,
          gestures: <Type, GestureRecognizerFactory>{
            _EagerScrubPanRecognizer:
                GestureRecognizerFactoryWithHandlers<_EagerScrubPanRecognizer>(
                  () =>
                      _EagerScrubPanRecognizer()
                        ..dragStartBehavior = DragStartBehavior.down,
                  (_EagerScrubPanRecognizer instance) {
                    instance
                      ..onDown = (details) {
                        final overlayPos = _globalToOverlayLocal(
                          details.globalPosition,
                        );
                        _startScrub(
                          overlayPos,
                          overlayWidth,
                          initialProgressOverride: grabProgress,
                        );
                      }
                      ..onStart = (_) {}
                      ..onUpdate = (details) {
                        final overlayPos = _globalToOverlayLocal(
                          details.globalPosition,
                        );
                        _updateScrub(overlayPos, overlayWidth);
                      }
                      ..onEnd = (_) {
                        _endScrub(overlayWidth, commit: true);
                      }
                      ..onCancel = () {
                        _endScrub(overlayWidth, commit: false);
                      };
                  },
                ),
          },
          child: _dragging
              ? _buildTrackSurface(
                  tokens: tokens,
                  type: type,
                  bodyHeight: bodyHeight,
                  lensTopInBody: lensTopInBody,
                  lensBottomInBody: lensBottomInBody,
                  lensSlice: lensSlice,
                  elevated: true,
                  viewportStart: viewportStart,
                  viewportEnd: viewportEnd,
                )
              : Align(
                  alignment: Alignment.centerRight,
                  child: AnimatedOpacity(
                    duration: animDuration,
                    opacity: _mobileHandleVisible ? 1.0 : 0.0,
                    child: _EdgeHandleCapsule(
                      isSinglePage: widget.snapshot.isSinglePage,
                      currentPage: widget.currentPage,
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildTrackSurface({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required double bodyHeight,
    required double lensTopInBody,
    required double lensBottomInBody,
    required MinimapLensSlice? lensSlice,
    required bool elevated,
    required double viewportStart,
    required double viewportEnd,
  }) {
    final bgColor = elevated
        ? tokens.bgSurface
        : tokens.bgSurface.withValues(alpha: tokens.isDark ? 0.72 : 0.78);
    final totalCount = widget.snapshot.totalFloorsLabelCount;
    final topLabel = _slowMode
        ? '放大镜'
        : (totalCount > 0 ? '$totalCount楼' : '${widget.snapshot.totalPages}页');

    return Container(
      key: const Key('reader_minimap_track'),
      width: _trackWidth,
      height: _trackHeight,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: const BorderRadius.horizontal(
          left: Radius.circular(DejavuThemeTokens.rSm),
        ),
        border: Border(
          left: BorderSide(
            color: elevated ? tokens.borderStrong : tokens.borderSubtle,
          ),
          top: BorderSide(
            color: elevated ? tokens.borderStrong : tokens.borderSubtle,
          ),
          bottom: BorderSide(
            color: elevated ? tokens.borderStrong : tokens.borderSubtle,
          ),
        ),
        boxShadow: elevated && !tokens.isDark
            ? <BoxShadow>[
                BoxShadow(
                  color: tokens.floatingShadowColor,
                  blurRadius: 16,
                  offset: const Offset(-2, 4),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.horizontal(
          left: Radius.circular(DejavuThemeTokens.rSm),
        ),
        child: Stack(
          children: <Widget>[
            if (elevated && tokens.isDark)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 1,
                child: ColoredBox(color: tokens.floatingTopHighlight),
              ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // 19px Top micro-header badge
                Container(
                  key: const Key('minimap_top_badge'),
                  height: _topBadgeHeight,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _slowMode
                        ? tokens.accentPrimarySoft
                        : Colors.transparent,
                    border: Border(
                      bottom: BorderSide(
                        color: _slowMode
                            ? tokens.accentPrimaryBorder
                            : tokens.borderSubtle,
                      ),
                    ),
                  ),
                  child: Text(
                    topLabel,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: type.metaMono.copyWith(
                      fontSize: 9.0,
                      fontWeight: FontWeight.w600,
                      color: _slowMode ? tokens.accentPrimary : tokens.inkMuted,
                    ),
                  ),
                ),
                // CustomPainter body: macro spine + semantic minimap + B3 inline magnifier
                Expanded(
                  child: RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: _lensAnimController,
                      builder: (context, _) {
                        final lensT = Curves.easeOutQuart.transform(
                          _lensAnimController.value,
                        );
                        return CustomPaint(
                          size: Size(_trackWidth, bodyHeight),
                          painter: _ThreadMinimapPainter(
                            snapshot: widget.snapshot,
                            tokens: tokens,
                            spineWidth: _spineWidth,
                            viewportStart: viewportStart,
                            viewportEnd: viewportEnd,
                            activeProgress: _activeProgress,
                            showPointer: _isInteractiveVisible,
                            slowMode: _slowMode,
                            lensFactor: lensT,
                            lensTop: lensTopInBody,
                            lensBottom: lensBottomInBody,
                            lensSlice: lensSlice,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A [PanGestureRecognizer] that eagerly claims the gesture arena on pointer
/// down so grabbing the mobile minimap edge handle immediately preempts the
/// underlying vertical `CustomScrollView` (and receives both vertical scrub and
/// horizontal left-pull movements cleanly).
class _EagerScrubPanRecognizer extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

/// Unified right-edge handle capsule (`22×32px` fixed width & height across
/// single-page and multi-page threads, both mobile collapsed and desktop hover):
/// - Multi-page (`!isSinglePage`): `P1`/`P2` tabular mono badge (`FittedBox`
///   scales gracefully for `P10`/`P99` without widening the capsule).
/// - Single-page (`isSinglePage`): precision 3-line editorial dial inside the
///   exact same `22×32px` architectural capsule.
class _EdgeHandleCapsule extends StatelessWidget {
  const _EdgeHandleCapsule({
    required this.isSinglePage,
    required this.currentPage,
    this.useDesktopKey = false,
  });

  static const double unifiedWidth = 22;
  static const double unifiedHeight = 32;

  final bool isSinglePage;
  final int currentPage;
  final bool useDesktopKey;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final capsuleKey = useDesktopKey
        ? null
        : Key(
            isSinglePage
                ? 'minimap_single_page_dial'
                : 'minimap_multipage_pill',
          );

    return Container(
      key: capsuleKey,
      width: unifiedWidth,
      height: unifiedHeight,
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: const BorderRadius.horizontal(left: Radius.circular(8)),
        border: Border(
          left: BorderSide(color: tokens.borderStrong),
          top: BorderSide(color: tokens.borderStrong),
          bottom: BorderSide(color: tokens.borderStrong),
        ),
        boxShadow: tokens.isDark
            ? null
            : <BoxShadow>[
                BoxShadow(
                  color: tokens.floatingShadowColor,
                  blurRadius: 8,
                  offset: const Offset(-1, 2),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.horizontal(left: Radius.circular(7)),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            if (tokens.isDark)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 1,
                child: ColoredBox(color: tokens.floatingTopHighlight),
              ),
            if (isSinglePage)
              Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 8,
                    height: 1,
                    color: tokens.inkMuted.withValues(alpha: 0.72),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    width: 11,
                    height: 1.5,
                    decoration: BoxDecoration(
                      color: tokens.inkSecondary,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    width: 8,
                    height: 1,
                    color: tokens.inkMuted.withValues(alpha: 0.72),
                  ),
                ],
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2.5),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'P$currentPage',
                    maxLines: 1,
                    textScaler: TextScaler.noScaling,
                    style: type.metaMono.copyWith(
                      fontSize: 9.5,
                      height: 1.0,
                      letterSpacing: -0.35,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// High-performance `CustomPainter` rendering:
/// 1. Left permanent macro spine (`8–10px`) with 1:1 full-thread OP marks, AI dots,
///    page dividers, uncached diagonal hatches, and slow-mode bracket indicator.
/// 2. Right semantic minimap (`42–52px`) with author swatches, text density bars,
///    image chips, AI citation micro-dots, author-filter ink attenuation, and
///    reading anchor lines.
/// 3. In-place B3 magnifier lens (`~210–222px`, 15–16 rows) in slow mode.
class _ThreadMinimapPainter extends CustomPainter {
  const _ThreadMinimapPainter({
    required this.snapshot,
    required this.tokens,
    required this.spineWidth,
    required this.viewportStart,
    required this.viewportEnd,
    required this.activeProgress,
    required this.showPointer,
    required this.slowMode,
    required this.lensFactor,
    required this.lensTop,
    required this.lensBottom,
    required this.lensSlice,
  });

  final ThreadMinimapSnapshot snapshot;
  final DejavuThemeTokens tokens;
  final double spineWidth;
  final double viewportStart;
  final double viewportEnd;
  final double activeProgress;
  final bool showPointer;
  final bool slowMode;
  final double lensFactor;
  final double lensTop;
  final double lensBottom;
  final MinimapLensSlice? lensSlice;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final spineRect = Rect.fromLTWH(0, 0, spineWidth, size.height);
    final mapRect = Rect.fromLTWH(
      spineWidth,
      0,
      math.max(0.0, size.width - spineWidth),
      size.height,
    );

    _paintMacroSpine(canvas, spineRect);

    // 1px architectural divider between macro spine and main minimap.
    final dividerPaint = Paint()
      ..color = tokens.borderSubtle
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(spineWidth, 0),
      Offset(spineWidth, size.height),
      dividerPaint,
    );

    _paintMainMinimap(canvas, mapRect);

    if (slowMode && lensSlice != null) {
      _paintInlineLens(canvas, mapRect, lensSlice!);
    } else if (showPointer) {
      final pointerY = (activeProgress * size.height).clamp(
        1.0,
        size.height - 1,
      );
      final pointerPaint = Paint()
        ..color = tokens.accentPrimary
        ..strokeWidth = 2;
      canvas.drawLine(
        Offset(spineWidth + 1, pointerY),
        Offset(size.width, pointerY),
        pointerPaint,
      );
    }
  }

  void _paintMacroSpine(Canvas canvas, Rect rect) {
    final bgPaint = Paint()
      ..color = tokens.bgSubtle.withValues(alpha: tokens.isDark ? 0.55 : 0.48);
    canvas.drawRect(rect, bgPaint);

    final hatchPaint = Paint()
      ..color = tokens.inkMuted.withValues(alpha: 0.16)
      ..strokeWidth = 0.8;
    final pageLinePaint = Paint()
      ..color = tokens.borderSubtle.withValues(alpha: 0.75)
      ..strokeWidth = 0.75;
    final opPaint = Paint()..color = tokens.accentPrimary;
    final aiPaint = Paint()..color = tokens.accentAi;

    for (final slot in snapshot.slots) {
      final y0 = slot.startProgress * rect.height;
      final y1 = slot.endProgress * rect.height;
      final slotRect = Rect.fromLTRB(rect.left, y0, rect.right, y1);
      if (!slot.isCached) {
        _paintHatch(canvas, slotRect, hatchPaint, step: 5);
      } else {
        for (final entry in slot.posts) {
          final y = entry.globalProgress * rect.height;
          final alpha = (!snapshot.hasAuthorFilter || entry.matchesFilter)
              ? 1.0
              : 0.16;
          if (entry.isOp) {
            opPaint.color = tokens.accentPrimary.withValues(alpha: alpha);
            canvas.drawRect(
              Rect.fromLTWH(rect.left + 1.5, y - 0.9, rect.width - 4.0, 1.8),
              opPaint,
            );
          }
          if (entry.isAiCited) {
            aiPaint.color = tokens.accentAi.withValues(alpha: alpha);
            canvas.drawCircle(Offset(rect.right - 2.0, y), 1.3, aiPaint);
          }
        }
      }
      if (slot.page > 1) {
        canvas.drawLine(
          Offset(rect.left, y0),
          Offset(rect.right, y0),
          pageLinePaint,
        );
      }
    }

    // Cross-day micro-notches on macro spine.
    final dayTickPaint = Paint()
      ..color = tokens.borderStrong
      ..strokeWidth = 1.0;
    for (final marker in snapshot.dateMarkers) {
      final y = marker.progress * rect.height;
      canvas.drawLine(
        Offset(rect.left, y),
        Offset(rect.left + 3.5, y),
        dayTickPaint,
      );
    }

    // Slow-mode bracket highlighting the active magnifier window's global span.
    if (slowMode && lensSlice != null) {
      final bTop = lensSlice!.startProgress * rect.height;
      final bBottom = math.max(bTop + 6, lensSlice!.endProgress * rect.height);
      final bracketRect = Rect.fromLTRB(rect.left, bTop, rect.right, bBottom);
      canvas.drawRect(bracketRect, Paint()..color = tokens.accentPrimarySoft);
      canvas.drawRect(
        Rect.fromLTRB(rect.left, bTop, rect.left + 2.5, bBottom),
        Paint()..color = tokens.accentPrimary,
      );
    }
  }

  void _paintMainMinimap(Canvas canvas, Rect rect) {
    final dimFactor = (slowMode && lensSlice != null)
        ? 1.0 - 0.58 * lensFactor.clamp(0.0, 1.0)
        : 1.0;
    final uncachedBg = Paint()
      ..color = tokens.bgSubtle.withValues(alpha: 0.85 * dimFactor);
    final hatchPaint = Paint()
      ..color = tokens.inkMuted.withValues(alpha: 0.16 * dimFactor)
      ..strokeWidth = 0.85;
    final imageColor = Color.lerp(
      tokens.borderStrong,
      tokens.semanticPositive,
      0.35,
    )!;
    final pageRulePaint = Paint()
      ..color = tokens.borderSubtle.withValues(alpha: 0.75 * dimFactor)
      ..strokeWidth = 0.75;

    for (final slot in snapshot.slots) {
      final y0 = slot.startProgress * rect.height;
      final y1 = slot.endProgress * rect.height;
      final slotRect = Rect.fromLTRB(rect.left + 1, y0, rect.right, y1);
      final slotH = y1 - y0;

      if (!slot.isCached) {
        canvas.drawRect(slotRect, uncachedBg);
        _paintHatch(canvas, slotRect, hatchPaint, step: 7);
        if (slotH >= 18) {
          _drawCenteredMicroLabel(
            canvas,
            slotRect,
            slotH >= 32 ? 'P${slot.page}\n未缓存' : 'P${slot.page}',
            tokens.inkMuted.withValues(alpha: 0.75 * dimFactor),
          );
        }
      } else {
        final rowH = slotH / math.max(1, slot.posts.length);
        final barH = rowH.clamp(1.2, 4.0);
        for (var i = 0; i < slot.posts.length; i++) {
          final entry = slot.posts[i];
          final y = y0 + (i + 0.5) * rowH;
          final filterAlpha = (!snapshot.hasAuthorFilter || entry.matchesFilter)
              ? 1.0
              : 0.14;
          final alpha = filterAlpha * dimFactor;

          // Left OP bar or author swatch.
          if (entry.isOp) {
            canvas.drawRect(
              Rect.fromLTWH(rect.left + 3, y - barH / 2, 3.0, barH),
              Paint()..color = tokens.accentPrimary.withValues(alpha: alpha),
            );
          } else {
            final swatch = minimapAuthorSwatchColor(
              tokens,
              entry.post.authorId,
            );
            canvas.drawRect(
              Rect.fromLTWH(rect.left + 3, y - barH / 2, 3.0, barH),
              Paint()..color = swatch.withValues(alpha: alpha),
            );
          }

          // Text length bar.
          final textStartX = rect.left + 8.0;
          final reservedRight =
              (entry.imageCount > 0 ? 9.0 : 0.0) +
              (entry.isAiCited ? 4.5 : 0.0) +
              3.0;
          final maxTextW = math.max(
            4.0,
            rect.right - textStartX - reservedRight,
          );
          final textW = maxTextW * entry.textWeight;
          final textColor = entry.isOp
              ? tokens.accentPrimary.withValues(alpha: 0.42 * alpha)
              : tokens.inkMuted.withValues(alpha: 0.28 * alpha);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(textStartX, y - barH * 0.36, textW, barH * 0.72),
              const Radius.circular(0.8),
            ),
            Paint()..color = textColor,
          );

          // Image badge bar on the right.
          if (entry.imageCount > 0) {
            final imgW = (3.5 + math.min(entry.imageCount, 4) * 1.1).clamp(
              4.0,
              8.0,
            );
            final imgRight = rect.right - (entry.isAiCited ? 5.5 : 2.5);
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(
                  imgRight - imgW,
                  y - barH * 0.42,
                  imgW,
                  barH * 0.84,
                ),
                const Radius.circular(1.0),
              ),
              Paint()..color = imageColor.withValues(alpha: 0.85 * alpha),
            );
          }

          // AI citation micro-dot on the far right edge (two-voice AI grammar).
          if (entry.isAiCited) {
            canvas.drawCircle(
              Offset(rect.right - 2.2, y),
              1.4,
              Paint()..color = tokens.accentAi.withValues(alpha: alpha),
            );
          }
        }
      }

      if (slot.page > 1) {
        canvas.drawLine(
          Offset(rect.left + 1, y0),
          Offset(rect.right, y0),
          pageRulePaint,
        );
      }
    }

    // Reading anchors: last read here + new replies start.
    if (snapshot.lastReadProgress case final p?) {
      final y = p * rect.height;
      canvas.drawLine(
        Offset(rect.left + 1, y),
        Offset(rect.right, y),
        Paint()
          ..color = tokens.accentPrimary.withValues(alpha: 0.85 * dimFactor)
          ..strokeWidth = 1.2,
      );
    }
    if (snapshot.newRepliesProgress case final p?) {
      final y = p * rect.height;
      canvas.drawLine(
        Offset(rect.left + 1, y),
        Offset(rect.right, y),
        Paint()
          ..color = tokens.semanticPositive.withValues(alpha: 0.85 * dimFactor)
          ..strokeWidth = 1.1,
      );
    }

    // Current reading viewport frame.
    if (!slowMode || lensSlice == null) {
      final rawTop = viewportStart.clamp(0.0, 1.0) * rect.height;
      final rawBottom = viewportEnd.clamp(0.0, 1.0) * rect.height;
      final rawH = math.max(0.0, rawBottom - rawTop);
      const minFrameH = 6.0;
      double vpTop;
      double vpBottom;
      if (rawH < minFrameH) {
        final center = ((rawTop + rawBottom) / 2).clamp(
          minFrameH / 2 + 0.5,
          math.max<double>(
            minFrameH / 2 + 0.5,
            rect.height - minFrameH / 2 - 0.5,
          ),
        );
        vpTop = center - minFrameH / 2;
        vpBottom = center + minFrameH / 2;
      } else {
        vpTop = rawTop
            .clamp(0.5, math.max<double>(0.5, rect.height - 1.5))
            .toDouble();
        vpBottom = rawBottom.clamp(vpTop + 1.0, rect.height - 0.5).toDouble();
      }
      final vpRect = Rect.fromLTRB(
        rect.left + 1.5,
        vpTop,
        rect.right - 1.0,
        vpBottom,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(vpRect, const Radius.circular(2.5)),
        Paint()..color = tokens.accentPrimarySoft.withValues(alpha: 0.55),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(vpRect, const Radius.circular(2.5)),
        Paint()
          ..color = tokens.accentPrimary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  void _paintInlineLens(Canvas canvas, Rect mapRect, MinimapLensSlice slice) {
    final fullTop = lensTop
        .clamp(0.5, math.max<double>(0.5, mapRect.height - 40))
        .toDouble();
    final fullBottom = lensBottom.clamp(40.5, mapRect.height - 0.5).toDouble();
    final centerY = (fullTop + fullBottom) / 2;
    final scaleY = 0.25 + 0.75 * lensFactor.clamp(0.0, 1.0);
    final halfH = ((fullBottom - fullTop) / 2) * scaleY;
    final lensRect = Rect.fromLTRB(
      mapRect.left + 1.0,
      (centerY - halfH)
          .clamp(0.5, math.max<double>(0.5, mapRect.height - 20))
          .toDouble(),
      mapRect.right - 0.5,
      (centerY + halfH)
          .clamp(20.5, math.max<double>(20.5, mapRect.height - 0.5))
          .toDouble(),
    );
    final rrect = RRect.fromRectAndRadius(lensRect, const Radius.circular(4));

    canvas.drawRRect(rrect, Paint()..color = tokens.bgSurface);

    const padV = 6.0;
    final usableH = math.max(20.0, lensRect.height - padV * 2);
    final rowH = usableH / math.max(1, slice.entries.length);
    final imageColor = Color.lerp(
      tokens.borderStrong,
      tokens.semanticPositive,
      0.35,
    )!;

    canvas.save();
    canvas.clipRRect(rrect);

    for (var i = 0; i < slice.entries.length; i++) {
      final entry = slice.entries[i];
      final y0 = lensRect.top + padV + i * rowH;
      final isFocused = i == slice.focusedIndex;
      final filterAlpha = (!snapshot.hasAuthorFilter || entry.matchesFilter)
          ? 1.0
          : 0.16;

      if (slice.daySeparatorIndices.contains(i)) {
        canvas.drawLine(
          Offset(lensRect.left + 2, y0),
          Offset(lensRect.right - 2, y0),
          Paint()
            ..color = tokens.accentPrimary.withValues(alpha: 0.55)
            ..strokeWidth = 0.85,
        );
      }

      if (isFocused) {
        canvas.drawRect(
          Rect.fromLTWH(lensRect.left, y0, lensRect.width, rowH),
          Paint()..color = tokens.accentPrimarySoft,
        );
        canvas.drawRect(
          Rect.fromLTWH(lensRect.left, y0, 2.0, rowH),
          Paint()..color = tokens.accentPrimary,
        );
      }

      final cy = y0 + rowH / 2;
      final swatchSize = (rowH * 0.48).clamp(4.0, 6.0);
      final swatchLeft = lensRect.left + 4.0;
      final swatchColor = entry.isOp
          ? tokens.accentPrimary
          : minimapAuthorSwatchColor(tokens, entry.post.authorId);

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            swatchLeft,
            cy - swatchSize / 2,
            swatchSize,
            swatchSize,
          ),
          const Radius.circular(1.4),
        ),
        Paint()..color = swatchColor.withValues(alpha: filterAlpha),
      );

      // Two-line micro text texture inside the lens.
      final textLeft = swatchLeft + swatchSize + 3.0;
      final rightReserve =
          (entry.imageCount > 0 ? 9.0 : 0.0) +
          (entry.isAiCited ? 5.0 : 0.0) +
          3.0;
      final maxW = math.max(4.0, lensRect.right - textLeft - rightReserve);
      final line1W = maxW * (0.45 + 0.55 * entry.textWeight);
      final line2W = maxW * (0.25 + 0.55 * entry.textWeight);
      final lineColor = isFocused
          ? tokens.inkPrimary.withValues(alpha: 0.68 * filterAlpha)
          : entry.isOp
          ? tokens.accentPrimary.withValues(alpha: 0.46 * filterAlpha)
          : tokens.inkMuted.withValues(alpha: 0.34 * filterAlpha);
      final linePaint = Paint()..color = lineColor;

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(textLeft, cy - 2.6, line1W, 2.0),
          const Radius.circular(0.8),
        ),
        linePaint,
      );
      if (rowH >= 10) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(textLeft, cy + 0.8, line2W, 1.8),
            const Radius.circular(0.8),
          ),
          linePaint,
        );
      }

      if (entry.imageCount > 0) {
        final imgW = (4.5 + math.min(entry.imageCount, 3) * 1.1).clamp(
          4.5,
          7.8,
        );
        final imgRight = lensRect.right - (entry.isAiCited ? 6.0 : 3.0);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(imgRight - imgW, cy - 3.0, imgW, 6.0),
            const Radius.circular(1.2),
          ),
          Paint()..color = imageColor.withValues(alpha: 0.90 * filterAlpha),
        );
      }

      if (entry.isAiCited) {
        canvas.drawCircle(
          Offset(lensRect.right - 2.6, cy),
          1.7,
          Paint()..color = tokens.accentAi.withValues(alpha: filterAlpha),
        );
      }
    }

    canvas.restore();

    // Precision 1.5px accentPrimary lens border.
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = tokens.accentPrimary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  void _paintHatch(
    Canvas canvas,
    Rect rect,
    Paint paint, {
    required double step,
  }) {
    canvas.save();
    canvas.clipRect(rect);
    final diag = rect.width + rect.height;
    for (var d = -rect.height; d <= diag; d += step) {
      canvas.drawLine(
        Offset(rect.left + d, rect.top),
        Offset(rect.left + d - rect.height, rect.bottom),
        paint,
      );
    }
    canvas.restore();
  }

  void _drawCenteredMicroLabel(
    Canvas canvas,
    Rect rect,
    String text,
    Color color,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: DejavuFonts.mono,
          fontSize: 7.5,
          height: 1.15,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: math.max(1.0, rect.width - 2));
    tp.paint(
      canvas,
      Offset(
        rect.left + (rect.width - tp.width) / 2,
        rect.top + (rect.height - tp.height) / 2,
      ),
    );
  }

  @override
  bool shouldRepaint(covariant _ThreadMinimapPainter oldDelegate) {
    return oldDelegate.snapshot != snapshot ||
        oldDelegate.tokens != tokens ||
        oldDelegate.viewportStart != viewportStart ||
        oldDelegate.viewportEnd != viewportEnd ||
        oldDelegate.activeProgress != activeProgress ||
        oldDelegate.showPointer != showPointer ||
        oldDelegate.slowMode != slowMode ||
        oldDelegate.lensFactor != lensFactor ||
        oldDelegate.lensTop != lensTop ||
        oldDelegate.lensBottom != lensBottom ||
        oldDelegate.lensSlice != lensSlice;
  }
}

class _LeftPullGuidePainter extends CustomPainter {
  const _LeftPullGuidePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.0;
    const dash = 3.0;
    const gap = 4.0;
    for (var y = 0.0; y < size.height; y += dash + gap) {
      canvas.drawLine(
        Offset(0.5, y),
        Offset(0.5, math.min(size.height, y + dash)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LeftPullGuidePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// S1 dual-mode side preview card:
/// - Fast mode (cached): 5-floor neighborhood summary hugging the minimap edge.
/// - Slow mode (cached): single-floor editorial detail card offset left of the
///   shrunken frosted lens date rail.
/// - Uncached page: architectural dashed placeholder with 500ms dwell-prefetch
///   charge bar in slow mode.
class _MinimapSidePreviewCard extends StatelessWidget {
  const _MinimapSidePreviewCard({
    required this.snapshot,
    required this.target,
    required this.slowMode,
    required this.isWide,
    required this.dwellPrefetchEnabled,
    required this.prefetching,
    required this.dwellAnimation,
    required this.now,
    super.key,
  });

  final ThreadMinimapSnapshot snapshot;
  final MinimapPointerTarget target;
  final bool slowMode;
  final bool isWide;
  final bool dwellPrefetchEnabled;
  final bool prefetching;
  final Animation<double> dwellAnimation;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        border: Border.all(
          color: slowMode ? tokens.accentPrimaryBorder : tokens.borderStrong,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: tokens.floatingShadowColor,
            blurRadius: tokens.isDark ? 24 : 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: !target.isCached
                  ? _buildUncachedContent(tokens, type)
                  : (slowMode
                        ? _buildSlowSingleFloorContent(tokens, type)
                        : _buildFastNeighborhoodContent(tokens, type)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUncachedContent(
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final range = target.slot.estimatedFloorRange;
    final rangeLabel = range != null
        ? '约 #${range.start}–#${range.end}'
        : '楼层待加载';
    final hint = slowMode
        ? (prefetching
              ? '正在预窥第 ${target.page} 页…'
              : (dwellPrefetchEnabled
                    ? '停留 0.5s 自动预窥，滑离即取消'
                    : '松手加载并跳转至第 ${target.page} 页'))
        : '松手加载，或左拉停顿 0.5s 预窥';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(FLucideIcons.cloudDownload, size: 13, color: tokens.inkMuted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '第 ${target.page} 页尚未缓存',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.uiLabel.copyWith(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                rangeLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: tokens.inkMuted,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          hint,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: type.metaMono.copyWith(
            fontSize: 11,
            color: tokens.inkSecondary,
          ),
        ),
        if (slowMode && dwellPrefetchEnabled) ...<Widget>[
          const SizedBox(height: 8),
          AnimatedBuilder(
            animation: dwellAnimation,
            builder: (context, _) {
              final value = prefetching ? 1.0 : dwellAnimation.value;
              return Container(
                height: 2.5,
                decoration: BoxDecoration(
                  color: tokens.bgSubtle,
                  borderRadius: BorderRadius.circular(2),
                ),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: value.clamp(0.0, 1.0),
                  child: Container(
                    decoration: BoxDecoration(
                      color: prefetching
                          ? tokens.accentAi
                          : tokens.accentPrimary,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _buildFastNeighborhoodContent(
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final window = snapshot.fastPreviewWindow(target, windowSize: 5);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Flexible(
              child: Text(
                '第 ${target.page} / ${snapshot.totalPages} 页',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.accentPrimary,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                isWide ? '左拉 / Shift 精细放大' : '左拉精细放大',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: type.metaMono.copyWith(
                  fontSize: 10,
                  color: tokens.inkMuted,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        for (var i = 0; i < window.entries.length; i++)
          _FastFloorRow(
            entry: window.entries[i],
            focused: i == window.focusedIndex,
            dimmed:
                snapshot.hasAuthorFilter && !window.entries[i].matchesFilter,
          ),
      ],
    );
  }

  Widget _buildSlowSingleFloorContent(
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final entry = target.post!;
    final timeStr = entry.localPostedAt.millisecondsSinceEpoch > 0
        ? _formatDetailedTime(entry.localPostedAt, now)
        : '';
    final imageColor = Color.lerp(
      tokens.borderStrong,
      tokens.semanticPositive,
      0.35,
    )!;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            MonogramAvatar(
              name: entry.post.authorName,
              seed: entry.post.authorId,
              size: 24,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Row(
                children: <Widget>[
                  Flexible(
                    child: Text(
                      entry.post.authorName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.uiLabel.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (entry.isOp) ...<Widget>[
                    const SizedBox(width: 4),
                    _MicroStamp(
                      label: 'OP',
                      fg: tokens.accentPrimary,
                      bg: tokens.accentPrimarySoft,
                      border: tokens.accentPrimaryBorder,
                    ),
                  ],
                  if (entry.isAiCited) ...<Widget>[
                    const SizedBox(width: 4),
                    _MicroStamp(
                      label: '✦ AI',
                      fg: tokens.accentAi,
                      bg: tokens.accentAiSoft,
                      border: tokens.accentAiBorder,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '#${entry.displayFloor}',
              style: type.metaMono.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: tokens.accentPrimary,
              ),
            ),
          ],
        ),
        if (timeStr.isNotEmpty) ...<Widget>[
          const SizedBox(height: 3),
          Text(
            '第 ${entry.page} 页 · $timeStr',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: type.metaMono.copyWith(
              fontSize: 10.5,
              color: tokens.inkMuted,
            ),
          ),
        ],
        if (entry.quoteHeader != null) ...<Widget>[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.only(left: 7),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: tokens.borderStrong, width: 2),
              ),
            ),
            child: Text(
              entry.quoteHeader!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.quoteBody.copyWith(
                fontSize: 11.5,
                height: 1.3,
                color: tokens.inkMuted,
              ),
            ),
          ),
        ],
        const SizedBox(height: 6),
        Text(
          entry.excerpt.isEmpty ? '（无纯文本正文）' : entry.excerpt,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: type.uiLabel.copyWith(
            fontSize: 12.5,
            height: 1.45,
            fontWeight: FontWeight.w400,
            color: tokens.inkPrimary,
          ),
        ),
        if (entry.imageCount > 0) ...<Widget>[
          const SizedBox(height: 7),
          Row(
            children: <Widget>[
              for (
                var i = 0;
                i < math.min(3, entry.imageCount);
                i++
              ) ...<Widget>[
                Container(
                  width: 24,
                  height: 16,
                  decoration: BoxDecoration(
                    color: imageColor.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(3),
                    border: Border.all(
                      color: imageColor.withValues(alpha: 0.55),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    FLucideIcons.image,
                    size: 9,
                    color: tokens.inkSecondary,
                  ),
                ),
                const SizedBox(width: 4),
              ],
              if (entry.imageCount > 3)
                Text(
                  '+${entry.imageCount - 3}',
                  style: type.metaMono.copyWith(
                    fontSize: 10,
                    color: tokens.inkMuted,
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  static String _formatDetailedTime(DateTime local, DateTime now) {
    String p2(int n) => n.toString().padLeft(2, '0');
    final datePart = ThreadMinimapSnapshot.formatCompactDate(local, now);
    return '$datePart ${p2(local.hour)}:${p2(local.minute)}';
  }
}

class _FastFloorRow extends StatelessWidget {
  const _FastFloorRow({
    required this.entry,
    required this.focused,
    required this.dimmed,
  });

  final MinimapPostEntry entry;
  final bool focused;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final swatch = entry.isOp
        ? tokens.accentPrimary
        : minimapAuthorSwatchColor(tokens, entry.post.authorId);

    return Opacity(
      opacity: dimmed ? 0.35 : 1.0,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: focused ? tokens.bgActive : Colors.transparent,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: swatch,
                borderRadius: BorderRadius.circular(1.5),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '#${entry.displayFloor}',
              style: type.metaMono.copyWith(
                fontSize: 10.5,
                fontWeight: focused ? FontWeight.w700 : FontWeight.w500,
                color: focused ? tokens.accentPrimary : tokens.inkMuted,
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                '${entry.post.authorName} · ${entry.excerpt}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.uiLabel.copyWith(
                  fontSize: 11.5,
                  fontWeight: focused ? FontWeight.w600 : FontWeight.w400,
                  color: focused ? tokens.inkPrimary : tokens.inkSecondary,
                ),
              ),
            ),
            if (entry.isOp) ...<Widget>[
              const SizedBox(width: 4),
              Text(
                'OP',
                style: type.metaMono.copyWith(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.accentPrimary,
                ),
              ),
            ],
            if (entry.imageCount > 0) ...<Widget>[
              const SizedBox(width: 4),
              Text(
                '图${entry.imageCount}',
                style: type.metaMono.copyWith(
                  fontSize: 9.5,
                  color: tokens.semanticPositive,
                ),
              ),
            ],
            if (entry.isAiCited) ...<Widget>[
              const SizedBox(width: 4),
              Text(
                '✦',
                style: type.metaMono.copyWith(
                  fontSize: 10,
                  color: tokens.accentAi,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MicroStamp extends StatelessWidget {
  const _MicroStamp({
    required this.label,
    required this.fg,
    required this.bg,
    required this.border,
  });

  final String label;
  final Color fg;
  final Color bg;
  final Color border;

  @override
  Widget build(BuildContext context) {
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: type.metaMono.copyWith(
          fontSize: 9.5,
          height: 1.1,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}
