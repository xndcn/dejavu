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
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/settings_state.dart';
import 'highlight_widgets.dart';
import 'thread_minimap_model.dart';

/// Callback triggered when the user finishes scrubbing or clicks on the minimap.
typedef MinimapJumpCallback =
    void Function({
      required int page,
      String? postId,
      int? floor,
      required double progress,
      double? withinPostFraction,
    });

/// Callback triggered after dwelling 500ms on an uncached page in slow mode.
typedef MinimapDwellPrefetchCallback =
    Future<void> Function(int page, LlmCancelToken cancelToken);

/// Callback triggered when clicking an uncached bookmark pin or selecting an
/// uncached saved note from the minimap bookmark directory (opens B1 offline sheet).
typedef MinimapOpenSnapshotCallback = void Function(LocalPostNote note);

/// Callback triggered when selecting a specific sentence highlight inside the
/// minimap directory (jumps to floor + expands that highlight's inline drawer,
/// or opens the offline snapshot sheet if uncached).
typedef MinimapOpenHighlightCallback =
    void Function(LocalPostNote note, LocalPostHighlight highlight);

/// Fixed-width macro-spine + B3 inline magnifier minimap navigator (`S1 + 随镜收缩`).
///
/// - Desktop (`isWide`): fixed `62px` track (`10px` macro spine + `52px` canvas),
///   supporting `always` and `hover` visibility modes, hover live preview,
///   click-to-jump, drag-to-scrub, left-pull or `Shift` slow magnifier, and `Esc` cancel.
/// - Mobile (`!isWide`): hidden while reading; reveals a compact right-edge handle
///   that tracks reading progress along the full rail height while scrolling (pure
///   page number for multi-page threads, 3-line dial capsule for single-page threads),
///   expands to a fixed `50px` track (`8px` macro spine + `42px` canvas) anchored at
///   a stable vertical dock frame on hold/drag (auto-collapses on release) or pins
///   open on a quick tap until tapping outside, with direct tap/drag scrubbing,
///   left-pull slow magnifier, and 60ms lift stabilizer.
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
    this.onOpenSnapshot,
    this.onOpenThreadCollections,
    this.savedOnlyFilterActive = false,
    this.onToggleSavedOnlyFilter,
    this.videoFocusActive = false,
    this.onToggleVideoFocus,
    this.highlightColorFilter,
    this.onSelectHighlightColorFilter,
    this.onSelectHighlight,
    this.now,
    this.dwellDuration = const Duration(milliseconds: 500),
    this.mobileHandleHideDelay = const Duration(milliseconds: 1800),
    this.mobileLongPressThreshold = const Duration(milliseconds: 240),
    this.mobileTopInset = 0.0,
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
  final MinimapOpenSnapshotCallback? onOpenSnapshot;
  final VoidCallback? onOpenThreadCollections;
  final bool savedOnlyFilterActive;
  final VoidCallback? onToggleSavedOnlyFilter;
  final bool videoFocusActive;
  final VoidCallback? onToggleVideoFocus;
  final HighlightColor? highlightColorFilter;
  final ValueChanged<HighlightColor?>? onSelectHighlightColorFilter;
  final MinimapOpenHighlightCallback? onSelectHighlight;
  final DateTime? now;
  final Duration dwellDuration;
  final Duration mobileHandleHideDelay;

  /// Maximum press duration (without dragging) on the collapsed mobile handle
  /// that is treated as a quick tap to pin the minimap open instead of a
  /// press-and-hold that collapses on release.
  final Duration mobileLongPressThreshold;

  /// Reserved top inset on mobile (e.g. SafeArea top + reader header height)
  /// when the minimap overlay is mounted at the full reader frame height so
  /// hiding/showing the auto-hiding header never shifts the minimap's Y bounds.
  final double mobileTopInset;
  @override
  State<ThreadMinimapOverlay> createState() => ThreadMinimapOverlayState();
}

class ThreadMinimapOverlayState extends State<ThreadMinimapOverlay>
    with TickerProviderStateMixin {
  static const double _desktopTrackWidth = 62;
  static const double _desktopSpineWidth = 14;
  static const double _mobileTrackWidth = 50;
  static const double _mobileSpineWidth = 11;
  static const double _headerHeight = 19;
  static const double _bookmarkFooterHeight = 22;
  static const double _dateRailWidth = 45;
  static const double _fastCardGap = 8;
  static const double _slowCardGap = _dateRailWidth + 8;

  late final AnimationController _dwellProgressController;
  final MinimapReleaseStabilizer _releaseStabilizer =
      MinimapReleaseStabilizer();

  bool _desktopHoveringRail = false;
  bool _desktopHoverExpanded = false;
  bool? _wasDesktopExpanded;
  Timer? _hoverCollapseTimer;

  bool _mobileHandleVisible = false;
  bool _mobilePinned = false;
  Timer? _mobileHandleTimer;
  Timer? _mobileHoldTimer;
  bool _mobileHoldElapsed = false;
  bool _mobileScrubStartedFromPinned = false;

  bool _dragging = false;
  bool _slowMode = false;
  bool _shiftHeld = false;
  bool _cancelledByEsc = false;
  // Coordinates relative to the overlay box (dock floating island & full rail).
  double _dockTop = 12;
  double _dockHeight = 320;
  double _fullRailTop = 12;
  double _fullRailHeight = 320;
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

  // Bookmark quick-jump & directory popover state.
  int _lastBookmarkJumpIndex = -1;
  bool _bookmarkDirectoryOpen = false;
  double _rightSafeInset = 0;

  /// Whether a scrub drag is currently active (used by keyboard Esc handling).
  bool get isDragging => _dragging;

  /// Whether the mobile minimap is currently pinned open after a quick tap.
  bool get isMobilePinned => _mobilePinned;

  double get _trackWidth =>
      widget.isWide ? _desktopTrackWidth : _mobileTrackWidth;
  double get _spineWidth =>
      widget.isWide ? _desktopSpineWidth : _mobileSpineWidth;
  double get _leftPullThreshold => widget.isWide ? 42.0 : 30.0;
  double get _footerHeight =>
      widget.snapshot.savedCount > 0 ? _bookmarkFooterHeight : 0.0;
  double get _bodyHeight =>
      math.max(40.0, _dockHeight - _headerHeight - _footerHeight);

  bool get _isInteractiveVisible => _dragging || _desktopHoveringRail;

  bool get _trackExpanded {
    if (!widget.isWide) return _dragging || _mobilePinned;
    if (widget.desktopMode == ReaderMinimapDesktopMode.always) return true;
    return _dragging || _desktopHoverExpanded;
  }

  /// Opens the minimap bookmark / highlight / video-focus directory overlay
  /// programmatically (used from the reader view-perspective menu).
  void openBookmarkDirectory() {
    if (widget.snapshot.savedCount <= 0 &&
        widget.snapshot.videoPostCount <= 0) {
      return;
    }
    setState(() => _bookmarkDirectoryOpen = true);
  }

  /// Cancels an active scrub drag, closes open bookmark directory, or dismisses
  /// a pinned mobile minimap (on `Esc`).
  bool cancelActiveScrub() {
    if (_bookmarkDirectoryOpen) {
      setState(() => _bookmarkDirectoryOpen = false);
      return true;
    }
    if (_dragging) {
      _mobileHoldTimer?.cancel();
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
    if (_mobilePinned) {
      _dismissMobilePinned();
      return true;
    }
    return false;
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
    if (widget.isWide && _mobilePinned) {
      _mobilePinned = false;
    }
  }

  @override
  void dispose() {
    widget.scrollingPulse.removeListener(_onReaderScrolled);
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    _hoverCollapseTimer?.cancel();
    _mobileHandleTimer?.cancel();
    _mobileHoldTimer?.cancel();
    _cancelDwellPrefetch();
    _dwellProgressController.dispose();
    _lensAnimController.dispose();
    super.dispose();
  }

  void _dismissMobilePinned() {
    if (!_mobilePinned) return;
    _mobileHoldTimer?.cancel();
    setState(() {
      _mobilePinned = false;
      _bookmarkDirectoryOpen = false;
    });
    _onReaderScrolled();
  }

  void _onReaderScrolled() {
    if (widget.isWide) return;
    _mobileHandleTimer?.cancel();
    if (!_mobileHandleVisible && mounted) {
      setState(() => _mobileHandleVisible = true);
    }
    _mobileHandleTimer = Timer(widget.mobileHandleHideDelay, () {
      if (mounted && !_dragging && !_mobilePinned) {
        setState(() => _mobileHandleVisible = false);
      }
    });
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (!mounted) return false;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape &&
        (_dragging || _bookmarkDirectoryOpen || _mobilePinned)) {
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
      // On mobile handle-drag, re-anchor fast scrubbing at the current pointer
      // & progress so returning right from slow mode stays seamlessly continuous
      // without snapping back to the pre-slow vertical offset.
      if (!widget.isWide && !_mobileScrubStartedFromPinned) {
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
      (overlayY - _dockTop - _headerHeight).clamp(0.0, _bodyHeight);

  double _progressFromOverlayY(double overlayY) =>
      (_bodyYFromOverlayY(overlayY) / _bodyHeight).clamp(0.0, 1.0);

  void _startScrub(
    Offset localPos,
    double overlayWidth, {
    double? initialProgressOverride,
    bool fromMobilePinned = false,
  }) {
    _cancelledByEsc = false;
    _hoverCollapseTimer?.cancel();
    _mobileHandleTimer?.cancel();
    _mobileHoldTimer?.cancel();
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
    _mobileScrubStartedFromPinned = !widget.isWide && fromMobilePinned;
    _mobileHoldElapsed = false;
    if (!widget.isWide && !fromMobilePinned) {
      _mobileHoldTimer = Timer(widget.mobileLongPressThreshold, () {
        if (mounted && _dragging) {
          _mobileHoldElapsed = true;
        }
      });
    }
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
    if (!widget.isWide && !_mobileScrubStartedFromPinned) {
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
    _mobileHoldTimer?.cancel();
    final wasSlow = _slowMode;
    final fromMobilePinned = _mobileScrubStartedFromPinned;
    final pinOnQuickHandleTap =
        !widget.isWide &&
        !fromMobilePinned &&
        commit &&
        !_cancelledByEsc &&
        !_mobileHasMoved &&
        !_mobileHoldElapsed;
    final shouldCommit =
        commit &&
        !_cancelledByEsc &&
        (widget.isWide || fromMobilePinned || _mobileHasMoved);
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
      if (pinOnQuickHandleTap) {
        _mobilePinned = true;
        _mobileHandleVisible = true;
      }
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
      if (finalTarget.uncachedBookmark != null &&
          widget.onOpenSnapshot != null) {
        widget.onOpenSnapshot!(finalTarget.uncachedBookmark!.note);
      } else {
        widget.onJump(
          page: finalTarget.page,
          postId: finalTarget.post?.post.id,
          floor: finalTarget.post?.displayFloor,
          progress: finalTarget.progress,
          withinPostFraction: finalTarget.supportsWithinPostPositioning
              ? finalTarget.withinPostFraction
              : null,
        );
      }
    }
    _cancelledByEsc = false;
    _mobileScrubStartedFromPinned = false;
    _mobileHoldElapsed = false;

    if (!widget.isWide && !_mobilePinned) {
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

  void _cycleNextBookmark() {
    final colorFilter = widget.highlightColorFilter;
    final notes = colorFilter == null
        ? widget.snapshot.savedNotes
        : widget.snapshot.savedNotes.where((n) {
            final hls = widget.snapshot.highlightsByPostId[n.postId];
            return hls != null && hls.any((h) => h.color == colorFilter);
          }).toList();
    if (notes.isEmpty) return;
    unawaited(HapticFeedback.selectionClick());
    final nextIdx = (_lastBookmarkJumpIndex + 1) % notes.length;
    _lastBookmarkJumpIndex = nextIdx;
    _jumpToSavedNote(notes[nextIdx]);
  }

  void _jumpToSavedNote(LocalPostNote note, {LocalPostHighlight? highlight}) {
    setState(() => _bookmarkDirectoryOpen = false);
    if (highlight != null && widget.onSelectHighlight != null) {
      widget.onSelectHighlight!(note, highlight);
      return;
    }
    final cachedIdx = widget.snapshot.entryIndexByPostId[note.postId];
    if (cachedIdx != null) {
      final entry = widget.snapshot.allCachedEntries[cachedIdx];
      widget.onJump(
        page: entry.page,
        postId: entry.post.id,
        floor: entry.displayFloor,
        progress: entry.globalProgress,
      );
      return;
    }
    if (widget.onOpenSnapshot != null) {
      widget.onOpenSnapshot!(note);
    } else if (note.page != null && note.page! >= 1) {
      widget.onJump(
        page: note.page!,
        postId: note.postId,
        floor: note.floor,
        progress: _activeProgress,
      );
    }
  }

  Widget _buildBookmarkDirectoryOverlay({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required double overlayWidth,
    required double overlayHeight,
  }) {
    final activeColor = widget.highlightColorFilter;
    final allNotes = widget.snapshot.savedNotes;
    final hasAnyHighlights = widget.snapshot.totalHighlightsCount > 0;
    final notes = activeColor == null
        ? allNotes
        : allNotes.where((n) {
            final hls = widget.snapshot.highlightsByPostId[n.postId];
            return hls != null && hls.any((h) => h.color == activeColor);
          }).toList();

    final panelWidth = math.min(
      284.0,
      math.max(196.0, overlayWidth - _trackWidth - 20),
    );
    final maxPanelH = math.min(340.0, math.max(140.0, overlayHeight - 36));
    final panelBottom = math.max(
      14.0,
      overlayHeight - (_dockTop + _dockHeight),
    );
    final titleText = allNotes.isEmpty && widget.snapshot.videoPostCount > 0
        ? '本帖视频聚焦 (${widget.snapshot.videoPostCount} 楼)'
        : hasAnyHighlights
        ? '本帖划线与书签 (${notes.length})'
        : '本帖书签目录 (${notes.length})';
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => setState(() => _bookmarkDirectoryOpen = false),
            child: const SizedBox.expand(),
          ),
        ),
        Positioned(
          key: const Key('minimap_bookmark_directory'),
          right: _rightSafeInset + (widget.isWide ? _trackWidth + 8 : 12),
          bottom: widget.isWide
              ? panelBottom
              : math.min(74.0, math.max(12.0, overlayHeight * 0.14)),
          width: panelWidth,
          child: DejavuSurface(
            elevated: true,
            borderColor: tokens.borderStrong,
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxPanelH),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      if (allNotes.isEmpty &&
                          widget.snapshot.videoPostCount > 0)
                        Icon(
                          FLucideIcons.play,
                          size: 12.5,
                          color: tokens.semanticWarning,
                        )
                      else
                        EditorialBookmarkGlyph(
                          saved: true,
                          size: 12.5,
                          cutoutColor: tokens.bgSurface,
                        ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          titleText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.uiLabel.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (widget.onOpenThreadCollections != null &&
                          allNotes.isNotEmpty)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            setState(() => _bookmarkDirectoryOpen = false);
                            widget.onOpenThreadCollections!();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 2,
                            ),
                            child: Text(
                              '书册 ↗',
                              style: type.metaMono.copyWith(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.accentPrimary,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  // 4 pure color quick-filter dots (`全色` + 4 color count pills, zero semantic labels)
                  if (hasAnyHighlights &&
                      widget.onSelectHighlightColorFilter != null) ...<Widget>[
                    const SizedBox(height: 6),
                    Wrap(
                      key: const Key('minimap_directory_color_filter_bar'),
                      spacing: 4,
                      runSpacing: 4,
                      children: <Widget>[
                        _MinimapColorFilterChip(
                          key: const Key('minimap_dir_color_all'),
                          label: '全色',
                          count: widget.snapshot.totalHighlightsCount,
                          dotColor: null,
                          selected: activeColor == null,
                          onTap: () =>
                              widget.onSelectHighlightColorFilter!(null),
                        ),
                        for (final color in HighlightColor.values)
                          if ((widget.snapshot.highlightCountsByColor[color] ??
                                  0) >
                              0)
                            _MinimapColorFilterChip(
                              key: Key('minimap_dir_color_${color.key}'),
                              tooltip: resolveHighlightTraditionalName(
                                tokens,
                                color,
                              ),
                              count:
                                  widget
                                      .snapshot
                                      .highlightCountsByColor[color] ??
                                  0,
                              dotColor: resolveHighlightBrushColor(
                                tokens,
                                color,
                              ),
                              selected: activeColor == color,
                              onTap: () => widget.onSelectHighlightColorFilter!(
                                activeColor == color ? null : color,
                              ),
                            ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 6),
                  if (widget.snapshot.videoPostCount > 0 &&
                      widget.onToggleVideoFocus != null) ...<Widget>[
                    InkWell(
                      key: const Key('minimap_directory_focus_video_btn'),
                      onTap: () {
                        setState(() {
                          _bookmarkDirectoryOpen = false;
                          if (!widget.isWide) _mobilePinned = false;
                        });
                        widget.onToggleVideoFocus!();
                      },
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: widget.videoFocusActive
                              ? tokens.semanticWarningSoft
                              : tokens.bgSubtle,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rXs,
                          ),
                          border: Border.all(
                            color: widget.videoFocusActive
                                ? tokens.semanticWarningBorder
                                : tokens.borderSubtle,
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              widget.videoFocusActive
                                  ? FLucideIcons.check
                                  : FLucideIcons.play,
                              size: 11.5,
                              color: widget.videoFocusActive
                                  ? tokens.semanticWarning
                                  : tokens.inkSecondary,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                widget.videoFocusActive
                                    ? '正在聚焦视频楼（点此恢复全显）'
                                    : '按视频聚焦退墨（${widget.snapshot.videoPostCount} 楼 · ${widget.snapshot.totalVideoCount} 条）',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.uiLabel.copyWith(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: widget.videoFocusActive
                                      ? tokens.semanticWarning
                                      : tokens.inkPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                  if (allNotes.isNotEmpty &&
                      widget.onToggleSavedOnlyFilter != null) ...<Widget>[
                    InkWell(
                      key: const Key('minimap_directory_filter_saved_btn'),
                      onTap: () {
                        setState(() {
                          _bookmarkDirectoryOpen = false;
                          if (!widget.isWide) _mobilePinned = false;
                        });
                        widget.onToggleSavedOnlyFilter!();
                      },
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: widget.savedOnlyFilterActive
                              ? tokens.accentPrimarySoft
                              : tokens.bgSubtle,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rXs,
                          ),
                          border: Border.all(
                            color: widget.savedOnlyFilterActive
                                ? tokens.accentPrimaryBorder
                                : tokens.borderSubtle,
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              widget.savedOnlyFilterActive
                                  ? FLucideIcons.check
                                  : FLucideIcons.listFilter,
                              size: 11.5,
                              color: widget.savedOnlyFilterActive
                                  ? tokens.accentPrimary
                                  : tokens.inkSecondary,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                widget.savedOnlyFilterActive
                                    ? '正在仅看收楼（点此恢复）'
                                    : '在正文中仅看这 ${allNotes.length} 楼',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.uiLabel.copyWith(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: widget.savedOnlyFilterActive
                                      ? tokens.accentPrimary
                                      : tokens.inkPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                  if (allNotes.isNotEmpty) ...<Widget>[
                    Divider(height: 1, color: tokens.borderSubtle),
                    const SizedBox(height: 4),
                  ],
                  if (allNotes.isEmpty)
                    const SizedBox.shrink()
                  else if (notes.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        '当前筛选无匹配划线',
                        textAlign: TextAlign.center,
                        style: type.metaMono.copyWith(
                          fontSize: 11,
                          color: tokens.inkMuted,
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: notes.length,
                        separatorBuilder: (_, _) =>
                            Divider(height: 1, color: tokens.borderSubtle),
                        itemBuilder: (context, index) {
                          final note = notes[index];
                          final cached = widget.snapshot.entryIndexByPostId
                              .containsKey(note.postId);
                          final floorLabel = note.floor != null
                              ? '#${note.floor}'
                              : '#?';
                          final allFloorHls =
                              widget.snapshot.highlightsByPostId[note.postId] ??
                              const <LocalPostHighlight>[];
                          final visibleHls = activeColor == null
                              ? allFloorHls
                              : allFloorHls
                                    .where((h) => h.color == activeColor)
                                    .toList();
                          final snippet = note.hasNote
                              ? note.noteText.trim()
                              : note.plainText
                                    .replaceAll(RegExp(r'\s+'), ' ')
                                    .trim();
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              InkWell(
                                onTap: () => _jumpToSavedNote(note),
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rXs,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 5,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        floorLabel,
                                        style: type.metaMono.copyWith(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: tokens.accentPrimary,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            Row(
                                              children: <Widget>[
                                                Flexible(
                                                  child: Text(
                                                    note.authorName,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: type.uiLabel
                                                        .copyWith(
                                                          fontSize: 11.5,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                  ),
                                                ),
                                                if (!cached) ...<Widget>[
                                                  const SizedBox(width: 4),
                                                  Text(
                                                    '快照',
                                                    style: type.metaMono
                                                        .copyWith(
                                                          fontSize: 9.5,
                                                          color:
                                                              tokens.inkMuted,
                                                        ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            if (visibleHls.isEmpty &&
                                                snippet.isNotEmpty) ...<Widget>[
                                              const SizedBox(height: 2),
                                              Text(
                                                note.hasNote
                                                    ? '✎ $snippet'
                                                    : snippet,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: type.uiLabel.copyWith(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w400,
                                                  color: note.hasNote
                                                      ? tokens.inkPrimary
                                                      : tokens.inkSecondary,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              for (final hl in visibleHls)
                                InkWell(
                                  key: Key('minimap_dir_hl_${hl.id}'),
                                  onTap: () =>
                                      _jumpToSavedNote(note, highlight: hl),
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rXs,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      14,
                                      3,
                                      4,
                                      4,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.only(left: 6),
                                      decoration: BoxDecoration(
                                        border: Border(
                                          left: BorderSide(
                                            color: resolveHighlightBrushColor(
                                              tokens,
                                              hl.color,
                                            ),
                                            width: 2,
                                          ),
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Text(
                                            hl.exactText
                                                .replaceAll(RegExp(r'\s+'), ' ')
                                                .trim(),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: type.uiLabel.copyWith(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w400,
                                              color: tokens.inkPrimary,
                                            ),
                                          ),
                                          if (hl.hasNote) ...<Widget>[
                                            const SizedBox(height: 1),
                                            Text(
                                              hl.noteText
                                                  .replaceAll(
                                                    RegExp(r'\s+'),
                                                    ' ',
                                                  )
                                                  .trim(),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: type.uiLabel.copyWith(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w400,
                                                color: tokens.inkMuted,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final now = widget.now ?? DateTime.now();

    final rightSafe = MediaQuery.paddingOf(context).right;
    _rightSafeInset = rightSafe;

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
        final isShort = overlayHeight < 360;
        final topMargin = isShort
            ? (widget.isWide ? 6.0 : 6.0 + widget.mobileTopInset)
            : (widget.isWide ? 14.0 : 12.0 + widget.mobileTopInset);
        final bottomMargin = isShort
            ? (widget.isWide ? 8.0 : 48.0)
            : (widget.isWide ? 14.0 : 76.0);
        final availHeight = math.max(
          isShort ? 96.0 : 140.0,
          overlayHeight - topMargin - bottomMargin,
        );
        _fullRailTop = topMargin;
        _fullRailHeight = availHeight;

        // H1 centered weighted floating island + monotonic magnifier optics.
        final footerHeight = _footerHeight;
        final optical = MinimapOpticalLayout.compute(
          snapshot: widget.snapshot,
          topMargin: topMargin,
          availHeight: availHeight,
          headerHeight: _headerHeight + footerHeight,
        );
        _dockTop = optical.dockTop;
        _dockHeight = optical.dockHeight;
        final bodyTop = _dockTop + _headerHeight;
        final bodyHeight = math.max(
          40.0,
          _dockHeight - _headerHeight - footerHeight,
        );
        final target = widget.snapshot.resolveProgress(_activeProgress);
        final lensSlice = _slowMode
            ? widget.snapshot.buildLensSlice(
                target,
                maxRows: optical.dynamicMaxRows,
                bodyHeight: bodyHeight,
                now: now,
              )
            : null;

        // Compute B3 inline magnifier vertical geometry (strictly >= 1.85x).
        final lensHeight = lensSlice != null
            ? optical.computeLensHeight(lensSlice.rowCount)
            : optical.maxLoupeHeight;
        final pointerBodyY = (_activeProgress * bodyHeight).clamp(
          0.0,
          bodyHeight,
        );
        // Clamp symmetrically inside `[0.5, bodyHeight - 0.5]` so the frosted
        // lens rail and CustomPainter lens border stay pixel-locked even on
        // ultra-short docks where `lensHeight ≈ bodyHeight - 6px`.
        final effectiveLensHeight = math.min(
          lensHeight,
          math.max(24.0, bodyHeight - 1.0),
        );
        final lensTopInBody = (pointerBodyY - effectiveLensHeight / 2)
            .clamp(
              0.5,
              math.max<double>(0.5, bodyHeight - effectiveLensHeight - 0.5),
            )
            .toDouble();
        final lensBottomInBody = lensTopInBody + effectiveLensHeight;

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
        final dockAnimDuration = reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 180);

        return Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            // 0. Outside-tap backdrop while mobile minimap is pinned open.
            if (!widget.isWide && _mobilePinned && !_dragging)
              Positioned.fill(
                child: GestureDetector(
                  key: const Key('minimap_mobile_pinned_backdrop'),
                  behavior: HitTestBehavior.translucent,
                  onTap: _dismissMobilePinned,
                  child: const SizedBox.expand(),
                ),
              ),

            // 1. Frosted date column (`S1 + 随镜收缩`): mounted ONLY when active.
            if (_isInteractiveVisible)
              _buildFrostedDateRail(
                tokens: tokens,
                type: type,
                reduceMotion: reduceMotion,
                bodyTop: bodyTop,
                bodyHeight: bodyHeight,
                lensTopInBody: lensTopInBody,
                lensHeight: effectiveLensHeight,
                cardTop: cardTop,
                cardBottom: cardBottom,
                macroMarkers: macroMarkers,
                activeTarget: target,
                lensSlice: lensSlice,
              ),

            // 2. Subtle left-pull guidance dashed line during initial fast drag.
            if (_dragging && !_slowMode)
              AnimatedPositioned(
                duration: dockAnimDuration,
                curve: Curves.easeOutQuart,
                top: _dockTop,
                right: _rightSafeInset + _trackWidth + _leftPullThreshold,
                height: _dockHeight,
                child: IgnorePointer(
                  child: CustomPaint(
                    size: Size(1, _dockHeight),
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
                right:
                    _rightSafeInset +
                    _trackWidth +
                    (_slowMode ? _slowCardGap : _fastCardGap),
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

            // 4. Right-edge minimap floating dock or collapsed handle.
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
                dockAnimDuration: dockAnimDuration,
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
                dockAnimDuration: dockAnimDuration,
                viewportStart: liveStart,
                viewportEnd: liveEnd,
              ),

            // 5. Lightweight bookmark directory popover (`≡`) when toggled.
            if (_bookmarkDirectoryOpen &&
                (widget.snapshot.savedCount > 0 ||
                    widget.snapshot.videoPostCount > 0))
              _buildBookmarkDirectoryOverlay(
                tokens: tokens,
                type: type,
                overlayWidth: overlayWidth,
                overlayHeight: overlayHeight,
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
      right: _rightSafeInset + _trackWidth,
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
    const padV = 5.0;
    final usableH = math.max(20.0, lensHeight - padV * 2);

    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        for (final tick in lensSlice.ticks)
          Positioned(
            top:
                (padV +
                        lensSlice.rowCenterFraction(tick.rowIndex) * usableH -
                        6.5)
                    .clamp(1.0, math.max<double>(1.0, lensHeight - 13.0))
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
    required Duration dockAnimDuration,
    required double viewportStart,
    required double viewportEnd,
  }) {
    final isHoverMode = widget.desktopMode == ReaderMinimapDesktopMode.hover;
    final expanded = _trackExpanded;
    final hitWidth = expanded ? _trackWidth : 44.0;
    final railTop = expanded ? _dockTop : _fullRailTop;
    final railHeight = expanded ? _dockHeight : _fullRailHeight;

    // Animate dock height smoothly when already expanded (e.g. newly fetched
    // pages arriving or viewport resizing), while snapping open/close so fixed
    // 62px width is preserved immediately without transient 44->62 interpolation.
    final effectiveDockDuration = _wasDesktopExpanded == expanded
        ? dockAnimDuration
        : Duration.zero;
    _wasDesktopExpanded = expanded;

    return AnimatedPositioned(
      duration: effectiveDockDuration,
      curve: Curves.easeOutQuart,
      top: railTop,
      right: _rightSafeInset,
      width: hitWidth,
      height: railHeight,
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
            // Let bottom bookmark bar buttons handle their own taps without starting scrub.
            if (_footerHeight > 0 &&
                overlayPos.dy >= _dockTop + _dockHeight - _footerHeight) {
              return;
            }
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
        (6.0 + handleProgress * math.max<double>(0.0, _fullRailHeight - 42))
            .clamp(6.0, math.max<double>(6.0, _fullRailHeight - 36))
            .toDouble();
    return SizedBox(
      key: const Key('minimap_desktop_collapsed_handle'),
      width: _EdgeHandleCapsule.unifiedWidth + 2,
      height: _fullRailHeight,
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
              hasBookmarks: widget.snapshot.savedCount > 0,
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
    required Duration dockAnimDuration,
    required double viewportStart,
    required double viewportEnd,
  }) {
    // Collapsed edge handle tracks live reading progress along the full rail
    // height (including within a single long post), while the expanded track
    // dock stays anchored at a fixed vertical frame regardless of header chrome.
    final span = (viewportEnd - viewportStart).clamp(0.0, 1.0);
    final scrollable = 1.0 - span;
    final handleProgress = scrollable <= 0.001
        ? 0.0
        : (viewportStart / scrollable).clamp(0.0, 1.0).toDouble();
    final maxTopOffset = math.max<double>(0.0, _fullRailHeight - 54);
    final topPos = (_fullRailTop + handleProgress * maxTopOffset).toDouble();
    final grabProgress = scrollable <= 0.001
        ? viewportStart.clamp(0.0, 1.0).toDouble()
        : (viewportStart + span * handleProgress).clamp(0.0, 1.0).toDouble();

    final showTrack = _dragging || _mobilePinned;
    final boxTop = showTrack ? _dockTop : topPos;
    final boxWidth = showTrack ? _trackWidth : 44.0;
    final boxHeight = showTrack ? _dockHeight : 54.0;

    return Positioned(
      top: boxTop,
      right: _rightSafeInset,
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
          behavior: showTrack
              ? HitTestBehavior.opaque
              : HitTestBehavior.translucent,
          gestures: <Type, GestureRecognizerFactory>{
            _EagerScrubPanRecognizer:
                GestureRecognizerFactoryWithHandlers<_EagerScrubPanRecognizer>(
                  () => _EagerScrubPanRecognizer(
                    shouldClaimPointer: (globalPosition) {
                      if (!_mobilePinned || _footerHeight <= 0) {
                        return true;
                      }
                      final overlayPos = _globalToOverlayLocal(globalPosition);
                      return overlayPos.dy <
                          _dockTop + _dockHeight - _footerHeight;
                    },
                  )..dragStartBehavior = DragStartBehavior.down,
                  (_EagerScrubPanRecognizer instance) {
                    instance
                      ..shouldClaimPointer = (globalPosition) {
                        if (!_mobilePinned || _footerHeight <= 0) {
                          return true;
                        }
                        final overlayPos = _globalToOverlayLocal(
                          globalPosition,
                        );
                        return overlayPos.dy <
                            _dockTop + _dockHeight - _footerHeight;
                      }
                      ..onDown = (details) {
                        final overlayPos = _globalToOverlayLocal(
                          details.globalPosition,
                        );
                        _startScrub(
                          overlayPos,
                          overlayWidth,
                          initialProgressOverride: _mobilePinned
                              ? null
                              : grabProgress,
                          fromMobilePinned: _mobilePinned,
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
          child: showTrack
              ? AnimatedContainer(
                  duration: dockAnimDuration,
                  curve: Curves.easeOutQuart,
                  width: _trackWidth,
                  height: _dockHeight,
                  child: _buildTrackSurface(
                    tokens: tokens,
                    type: type,
                    bodyHeight: bodyHeight,
                    lensTopInBody: lensTopInBody,
                    lensBottomInBody: lensBottomInBody,
                    lensSlice: lensSlice,
                    elevated: _dragging,
                    viewportStart: viewportStart,
                    viewportEnd: viewportEnd,
                  ),
                )
              : Align(
                  alignment: Alignment.centerRight,
                  child: AnimatedOpacity(
                    duration: animDuration,
                    opacity: _mobileHandleVisible ? 1.0 : 0.0,
                    child: _EdgeHandleCapsule(
                      isSinglePage: widget.snapshot.isSinglePage,
                      currentPage: widget.currentPage,
                      hasBookmarks: widget.snapshot.savedCount > 0,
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
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final borderColor = _slowMode
        ? tokens.accentPrimary
        : (elevated ? tokens.borderStrong : tokens.borderSubtle);

    return AnimatedContainer(
      key: const Key('reader_minimap_track'),
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 160),
      curve: Curves.easeOutQuart,
      width: _trackWidth,
      height: _dockHeight,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: const BorderRadius.horizontal(
          left: Radius.circular(DejavuThemeTokens.rSm),
        ),
        border: Border(
          left: BorderSide(color: borderColor),
          top: BorderSide(color: borderColor),
          bottom: BorderSide(color: borderColor),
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
                  height: _headerHeight,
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
                // Compact bookmark quick-jump footer (`🔖 N` + `≡`), strictly within fixed track width.
                if (widget.snapshot.savedCount > 0)
                  Container(
                    key: const Key('minimap_bookmark_footer'),
                    height: _bookmarkFooterHeight,
                    decoration: BoxDecoration(
                      color: tokens.accentPrimarySoft,
                      border: Border(
                        top: BorderSide(color: tokens.accentPrimaryBorder),
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Tooltip(
                            message:
                                '循环跳至下一条已收楼 (${widget.snapshot.savedCount})',
                            child: GestureDetector(
                              key: const Key('minimap_bookmark_cycle_btn'),
                              behavior: HitTestBehavior.opaque,
                              onTap: _cycleNextBookmark,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: <Widget>[
                                  EditorialBookmarkGlyph(
                                    saved: true,
                                    size: 10.5,
                                    cutoutColor: tokens.bgSurface,
                                  ),
                                  const SizedBox(width: 2),
                                  Text(
                                    '${widget.snapshot.savedCount}',
                                    maxLines: 1,
                                    style: type.metaMono.copyWith(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.accentPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 12,
                          color: tokens.accentPrimaryBorder,
                        ),
                        Tooltip(
                          message: '展开本帖书签目录',
                          child: GestureDetector(
                            key: const Key('minimap_bookmark_dir_btn'),
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(
                              () => _bookmarkDirectoryOpen =
                                  !_bookmarkDirectoryOpen,
                            ),
                            child: SizedBox(
                              width: 18,
                              height: _bookmarkFooterHeight,
                              child: Center(
                                child: Icon(
                                  FLucideIcons.list,
                                  size: 11,
                                  color: _bookmarkDirectoryOpen
                                      ? tokens.accentPrimary
                                      : tokens.inkSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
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
  _EagerScrubPanRecognizer({this.shouldClaimPointer});

  bool Function(Offset globalPosition)? shouldClaimPointer;

  @override
  bool isPointerAllowed(PointerEvent event) {
    if (shouldClaimPointer != null && !shouldClaimPointer!(event.position)) {
      return false;
    }
    return super.isPointerAllowed(event);
  }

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
    this.hasBookmarks = false,
    this.useDesktopKey = false,
  });

  static const double unifiedWidth = 22;
  static const double unifiedHeight = 32;

  final bool isSinglePage;
  final int currentPage;
  final bool hasBookmarks;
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
            if (hasBookmarks)
              Positioned(
                key: const Key('minimap_handle_bookmark_dot'),
                top: 3,
                left: 3,
                child: Container(
                  width: 4.5,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: tokens.accentPrimary,
                    shape: BoxShape.circle,
                  ),
                ),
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
        for (final pin in slot.uncachedBookmarks) {
          final py = (pin.progress * rect.height).clamp(y0 + 3.0, y1 - 3.0);
          final pinAlpha = pin.matchesColorFilter ? 1.0 : 0.20;
          final clipColor = pin.highlightColors.length == 1
              ? resolveHighlightBrushColor(tokens, pin.highlightColors.first)
              : tokens.accentPrimary;
          _paintLeftBookmarkClip(
            canvas: canvas,
            leftX: rect.left,
            centerY: py,
            clipColor: clipColor,
            hasNote: pin.hasNote,
            alpha: pinAlpha,
            maxHeight: 5.0,
          );
          if (pin.highlightColors.length >= 2) {
            _paintMultiColorSpineDots(
              canvas: canvas,
              leftX: rect.left + 1.2,
              topY: py + 3.8,
              maxBottomY: math.min(rect.bottom - 1.0, y1 - 1.0),
              colors: pin.highlightColors,
              alpha: pinAlpha,
            );
          }
        }
      } else {
        for (final entry in slot.posts) {
          final rowTop = entry.startProgress * rect.height;
          final rowH = (entry.endProgress - entry.startProgress) * rect.height;
          // For tall floor cards (e.g. a single-floor essay or a long post in a
          // 2–3 floor thread), anchor floor-level OP/AI markers near the top of
          // the floor rather than floating at 50% mid-article; place highlight
          // clips at the actual highlighted segment's vertical position.
          final floorAnchorY = rowH >= 36.0
              ? math.min(rowTop + 7.0, rect.bottom - 3.0)
              : entry.globalProgress * rect.height;
          final alpha = (!snapshot.hasAuthorFilter || entry.matchesFilter)
              ? 1.0
              : 0.24;
          if (entry.hasSavedOrHighlighted) {
            final clipColor = entry.highlightColors.length == 1
                ? resolveHighlightBrushColor(
                    tokens,
                    entry.highlightColors.first,
                  )
                : tokens.accentPrimary;
            var bookmarkY = floorAnchorY;
            if (rowH >= 36.0 && entry.segments.isNotEmpty) {
              for (final seg in entry.segments) {
                if (seg.highlightColor != null) {
                  final mid = (seg.startFraction + seg.endFraction) * 0.5;
                  bookmarkY = (rowTop + mid * rowH).clamp(
                    rowTop + 3.0,
                    math.max(rowTop + 3.0, rowTop + rowH - 3.0),
                  );
                  break;
                }
              }
            }
            final clipH = math.max(2.6, math.min(rowH * 0.82, 5.0));
            _paintLeftBookmarkClip(
              canvas: canvas,
              leftX: rect.left,
              centerY: bookmarkY,
              clipColor: clipColor,
              hasNote: entry.hasAnyNote,
              alpha: alpha,
              maxHeight: clipH,
            );
            if (entry.highlightColors.length >= 2) {
              _paintMultiColorSpineDots(
                canvas: canvas,
                leftX: rect.left + 1.2,
                topY: bookmarkY + clipH * 0.5 + 1.6,
                maxBottomY: rect.bottom - 1.0,
                colors: entry.highlightColors,
                alpha: alpha,
              );
            }
          }
          if (entry.isOp) {
            opPaint.color = tokens.accentPrimary.withValues(
              alpha: (entry.isBookmarked ? 0.72 : 1.0) * alpha,
            );
            final opLeft = entry.isBookmarked
                ? rect.left + 7.2
                : rect.left + 3.8;
            final opRight = entry.isAiCited
                ? rect.right - 3.6
                : rect.right - 1.5;
            final opW = math.max(2.0, opRight - opLeft);
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(opLeft, floorAnchorY - 0.9, opW, 1.8),
                const Radius.circular(0.8),
              ),
              opPaint,
            );
          }
          if (entry.isAiCited) {
            aiPaint.color = tokens.accentAi.withValues(alpha: alpha);
            canvas.drawCircle(
              Offset(rect.right - 2.1, floorAnchorY),
              1.4,
              aiPaint,
            );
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

    // Cross-day micro-notches on macro spine (middle lane, light so bookmarks stay prominent).
    final dayTickPaint = Paint()
      ..color = tokens.borderStrong.withValues(alpha: 0.72)
      ..strokeWidth = 0.9;
    for (final marker in snapshot.dateMarkers) {
      final y = marker.progress * rect.height;
      canvas.drawLine(
        Offset(rect.left + 3.0, y),
        Offset(rect.left + 6.5, y),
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
    final fillPaint = Paint();
    final hairlinePaint = Paint()..strokeWidth = 0.75;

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
        // Uncached page bookmark pins: faint dashed leader across hatched slot
        // pointing from the unified left-spine swallowtail clip.
        for (final pin in slot.uncachedBookmarks) {
          final py = (pin.progress * rect.height).clamp(y0 + 3.0, y1 - 3.0);
          final dashPaint = Paint()
            ..color = tokens.accentPrimary.withValues(alpha: 0.45 * dimFactor)
            ..strokeWidth = 0.85;
          for (
            var dx = slotRect.left + 2.5;
            dx < slotRect.right - 3.0;
            dx += 4.0
          ) {
            canvas.drawLine(
              Offset(dx, py),
              Offset(math.min(slotRect.right - 3.0, dx + 2.0), py),
              dashPaint,
            );
          }
        }
      } else {
        for (var i = 0; i < slot.posts.length; i++) {
          final entry = slot.posts[i];
          final rowTop = entry.startProgress * rect.height;
          final rowBottom = entry.endProgress * rect.height;
          final rowH = math.max(0.5, rowBottom - rowTop);
          final filterAlpha = (!snapshot.hasAuthorFilter || entry.matchesFilter)
              ? 1.0
              : 0.26;
          final alpha = filterAlpha * dimFactor;
          _paintFloorBlock(
            canvas: canvas,
            rowRect: Rect.fromLTWH(
              rect.left + 1.0,
              rowTop,
              math.max(0.0, rect.width - 1.0),
              rowH,
            ),
            entry: entry,
            alpha: alpha,
            imageColor: imageColor,
            fillPaint: fillPaint,
            hairlinePaint: hairlinePaint,
            isFocused: false,
            drawBottomRule: i < slot.posts.length - 1,
          );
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

  /// Unified 3-tier adaptive editorial miniature painter shared by both the
  /// main minimap and the B3 inline magnifier with a consistent typographic
  /// grid (fixed avatar/swatch column width and uniform stroke thickness across
  /// floors of different heights):
  /// - Tier 1 (`rowH >= 15.5px`): Broadsheet miniature card (OP spine / uniform
  ///   `5.5×5.5` squircle avatar, uniform `1.8px` paragraph lines, up to 3 mini
  ///   photo tiles, and subtle `0.75px` bottom hairline).
  /// - Tier 2 (`6.5px <= rowH < 15.5px`): Weighted 1–2 line micro-block sharing
  ///   the same left column alignment, uniform avatar/swatch cap (`<= 5.5px`),
  ///   and uniform `1.8px` text strokes.
  /// - Tier 3 (`rowH < 6.5px`): High-density semantic ribbon (`>= 1.2px`) for
  ///   150–500+ floor threads.
  void _paintFloorBlock({
    required Canvas canvas,
    required Rect rowRect,
    required MinimapPostEntry entry,
    required double alpha,
    required Color imageColor,
    required Paint fillPaint,
    required Paint hairlinePaint,
    required bool isFocused,
    required bool drawBottomRule,
  }) {
    final rowH = rowRect.height;
    final swatchColor = entry.isOp
        ? tokens.accentPrimary
        : minimapAuthorSwatchColor(tokens, entry.post.authorId);

    // Shared typographic rhythm constants across Tiers 1–2 so mixed short/long
    // floors align on one vertical column with uniform avatar & text stroke
    // weight instead of swelling/shrinking per floor height.
    const padL = 3.0;
    const padR = 3.0;
    const uniformAvatarSize = 5.5;
    const uniformLineH = 1.8;
    const uniformLineStep = 3.4;
    const uniformTextLeft = padL + uniformAvatarSize + 2.5; // +11.0px column

    // Tier 1: Editorial miniature card (`rowH >= 15.5px`).
    if (rowH >= 15.5) {
      if (entry.isBookmarked) {
        fillPaint.color = tokens.accentPrimarySoft.withValues(
          alpha: (tokens.isDark ? 0.55 : 0.65) * alpha,
        );
        canvas.drawRect(rowRect, fillPaint);
      }
      if (drawBottomRule) {
        hairlinePaint.color = tokens.borderSubtle.withValues(
          alpha: 0.55 * alpha,
        );
        canvas.drawLine(
          Offset(rowRect.left + 2.5, rowRect.bottom - 0.375),
          Offset(rowRect.right - 2.5, rowRect.bottom - 0.375),
          hairlinePaint,
        );
      }

      const padV = 2.6;
      final contentTop = rowRect.top + padV;
      final contentBottom = math.max(
        contentTop + 6.0,
        rowRect.bottom - padV - (drawBottomRule ? 0.8 : 0.0),
      );
      final contentH = contentBottom - contentTop;

      // Left visual anchor: full-height 2.6px OP spine or uniform 5.5×5.5
      // rounded square avatar aligned on the shared left column.
      double textLeft;
      if (entry.isOp) {
        fillPaint.color = tokens.accentPrimary.withValues(alpha: alpha);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(rowRect.left + padL, contentTop, 2.6, contentH),
            const Radius.circular(1.0),
          ),
          fillPaint,
        );
        textLeft = rowRect.left + padL + 5.2;
      } else {
        fillPaint.color = swatchColor.withValues(alpha: alpha);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              rowRect.left + padL,
              contentTop + 0.4,
              uniformAvatarSize,
              uniformAvatarSize,
            ),
            const Radius.circular(1.5),
          ),
          fillPaint,
        );
        textLeft = rowRect.left + uniformTextLeft;
      }
      final availTextW = math.max(4.0, rowRect.right - padR - textLeft);
      final baseLineColor = isFocused
          ? tokens.inkPrimary.withValues(alpha: 0.68 * alpha)
          : entry.isOp
          ? tokens.accentPrimary.withValues(alpha: 0.46 * alpha)
          : tokens.borderStrong.withValues(alpha: 0.56 * alpha);

      // When a floor occupies generous vertical height (e.g. single-floor essay
      // or a 2–3 floor thread with long posts), render faithful multi-paragraph
      // miniature typesetting from `entry.segments` across the full card height
      // instead of stranding 2–4 tiny bars in empty space.
      if (contentH >= 34.0 &&
          (entry.segments.length >= 2 ||
              entry.isLongPost ||
              contentH >= 56.0)) {
        _paintTallFloorContent(
          canvas: canvas,
          entry: entry,
          textLeft: textLeft,
          availTextW: availTextW,
          contentTop: contentTop,
          contentBottom: contentBottom,
          baseLineColor: baseLineColor,
          imageColor: imageColor,
          alpha: alpha,
          fillPaint: fillPaint,
        );
        if (entry.isBookmarked && entry.hasNote) {
          fillPaint.color = tokens.accentPrimary.withValues(
            alpha: 0.85 * alpha,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(
                textLeft,
                contentBottom - 1.5,
                math.min(availTextW * 0.55, 16.0),
                1.4,
              ),
              const Radius.circular(0.7),
            ),
            fillPaint,
          );
        }
        return;
      }

      final hasImages = entry.imageCount > 0;
      final hasVideos = entry.videoCount > 0;
      final hasMediaStrip = hasImages || hasVideos;
      final mediaStripH = hasMediaStrip
          ? (contentH * (hasVideos ? 0.34 : 0.30)).clamp(
              hasVideos ? 4.6 : 3.6,
              hasVideos ? 7.0 : 5.6,
            )
          : 0.0;
      final mediaGap = hasMediaStrip ? 2.4 : 0.0;
      final textAreaH = math.max(3.5, contentH - mediaStripH - mediaGap);

      // Draw 2–4 staggered miniature paragraph lines (shortened final line)
      // using the shared uniform stroke height and tight editorial leading.
      final desiredLines = (2 + (entry.textWeight * 2.2).floor()).clamp(2, 4);
      final maxFitLines = math.max(
        1,
        ((textAreaH + 1.6) / uniformLineStep).floor(),
      );
      final lineCount = math.min(desiredLines, maxFitLines);
      const lineH = uniformLineH;
      final lineStep = lineCount <= 1
          ? 0.0
          : math.min(3.8, math.max(2.8, (textAreaH - lineH) / (lineCount - 1)));
      final linesBlockH = lineH + (lineCount - 1) * lineStep;
      final totalVisualH =
          linesBlockH + (hasMediaStrip ? mediaGap + mediaStripH : 0.0);
      final blockStartY =
          contentTop + math.max(0.0, (contentH - totalVisualH) * 0.25);
      // typesetting rather than identical mechanical bars; lines containing
      // highlights take a crisp ~0.90 tint of their highlight brush color.
      final seed = entry.displayFloor;
      for (var l = 0; l < lineCount; l++) {
        final isLast = l == lineCount - 1;
        double ratio;
        if (isLast && lineCount > 1) {
          ratio = (0.34 + 0.34 * entry.textWeight + ((seed + l) % 3) * 0.05)
              .clamp(0.32, 0.74);
        } else {
          final jitter = ((seed * 7 + l * 13) % 5) * 0.025;
          ratio = (0.70 + 0.24 * entry.textWeight - jitter).clamp(0.56, 0.98);
        }
        final y = blockStartY + l * lineStep;
        if (y + lineH > contentBottom + 0.2) break;
        final hlColor = entry.paragraphHighlightColors[l];
        fillPaint.color = hlColor != null
            ? resolveHighlightBrushColor(
                tokens,
                hlColor,
              ).withValues(alpha: 0.90 * alpha)
            : baseLineColor;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(textLeft, y, availTextW * ratio, lineH),
            const Radius.circular(0.8),
          ),
          fillPaint,
        );
      }

      // Mini video / photo tile strip directly below paragraphs.
      if (hasMediaStrip) {
        final tileY = math.min(
          contentBottom - mediaStripH,
          blockStartY + linesBlockH + mediaGap,
        );
        if (hasVideos) {
          final vidTiles = math.min(3, entry.videoCount);
          const tileGap = 1.6;
          final totalGap = (vidTiles - 1) * tileGap;
          final maxStripW = math.min(
            availTextW,
            vidTiles == 1
                ? math.max(12.0, availTextW * (hasImages ? 0.60 : 0.78))
                : availTextW,
          );
          final tileW = math.max(3.5, (maxStripW - totalGap) / vidTiles);
          for (var t = 0; t < vidTiles; t++) {
            final tx = textLeft + t * (tileW + tileGap);
            final badgeIsLive = t < entry.videoBadges.length
                ? entry.videoBadges[t].isLive
                : (entry.hasLiveVideo && t == 0);
            _paintMiniatureVideoFrame(
              canvas: canvas,
              rect: Rect.fromLTWH(tx, tileY, tileW, mediaStripH),
              isLive: badgeIsLive,
              alpha: alpha,
              fillPaint: fillPaint,
            );
          }
          if (hasImages && vidTiles < 3) {
            final imgSlots = math.min(3 - vidTiles, entry.imageCount);
            final usedW = vidTiles * tileW + (vidTiles - 1) * tileGap;
            final remLeft = textLeft + usedW + tileGap;
            final remW = availTextW - usedW - tileGap;
            if (remW >= 4.0) {
              const imgGap = 1.4;
              final imgW = math.max(
                3.0,
                (remW - (imgSlots - 1) * imgGap) / imgSlots,
              );
              fillPaint.color = imageColor.withValues(alpha: 0.86 * alpha);
              for (var k = 0; k < imgSlots; k++) {
                final ix = remLeft + k * (imgW + imgGap);
                if (ix + imgW > textLeft + availTextW + 0.5) break;
                canvas.drawRRect(
                  RRect.fromRectAndRadius(
                    Rect.fromLTWH(ix, tileY, imgW, mediaStripH),
                    const Radius.circular(1.1),
                  ),
                  fillPaint,
                );
              }
            }
          }
        } else if (hasImages) {
          final tileCount = math.min(3, entry.imageCount);
          const tileGap = 1.6;
          final totalGap = (tileCount - 1) * tileGap;
          final maxStripW = math.min(availTextW, tileCount * 9.5 + totalGap);
          final tileW = math.max(3.0, (maxStripW - totalGap) / tileCount);
          fillPaint.color = imageColor.withValues(alpha: 0.88 * alpha);
          for (var t = 0; t < tileCount; t++) {
            final tx = textLeft + t * (tileW + tileGap);
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(tx, tileY, tileW, mediaStripH),
                const Radius.circular(1.1),
              ),
              fillPaint,
            );
          }
        }
      }
      if (entry.isBookmarked && entry.hasNote) {
        // Short vermilion annotation stroke along bottom of miniature card.
        fillPaint.color = tokens.accentPrimary.withValues(alpha: 0.85 * alpha);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              textLeft,
              contentBottom - 1.5,
              math.min(availTextW * 0.55, 16.0),
              1.4,
            ),
            const Radius.circular(0.7),
          ),
          fillPaint,
        );
      }
      return;
    }

    // Tier 2: Weighted 1–2 line micro-block (`6.5px <= rowH < 15.5px`).
    if (rowH >= 6.5) {
      if (entry.isBookmarked) {
        fillPaint.color = tokens.accentPrimarySoft.withValues(
          alpha: (tokens.isDark ? 0.52 : 0.62) * alpha,
        );
        canvas.drawRect(rowRect, fillPaint);
      }
      final padV = math.min(2.2, rowH * 0.16);
      final innerTop = rowRect.top + padV;
      final innerH = math.max(3.2, rowH - padV * 2);
      final cy = rowRect.top + rowH * 0.5;

      // Share the exact same left column & avatar geometry as Tier 1 so
      // medium/short floors next to tall floors never jump horizontally or
      // vary wildly in avatar dimensions.
      double textLeft;
      if (entry.isOp) {
        fillPaint.color = tokens.accentPrimary.withValues(alpha: alpha);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(rowRect.left + padL, innerTop, 2.6, innerH),
            const Radius.circular(1.0),
          ),
          fillPaint,
        );
        textLeft = rowRect.left + padL + 5.2;
      } else {
        final avatarSize = math.min(uniformAvatarSize, innerH);
        final avatarTop = rowH >= 10.5 ? innerTop + 0.3 : cy - avatarSize * 0.5;
        final avatarLeft =
            rowRect.left + padL + (uniformAvatarSize - avatarSize) * 0.5;
        fillPaint.color = swatchColor.withValues(alpha: alpha);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(avatarLeft, avatarTop, avatarSize, avatarSize),
            const Radius.circular(1.4),
          ),
          fillPaint,
        );
        textLeft = rowRect.left + uniformTextLeft;
      }

      final hasImages = entry.imageCount > 0;
      final hasVideos = entry.videoCount > 0;
      final vidW = hasVideos
          ? (6.4 + math.min(entry.videoCount - 1, 2) * 1.4).clamp(6.4, 9.2)
          : 0.0;
      final imgW = hasImages
          ? (hasVideos
                ? 3.8
                : (4.2 + math.min(entry.imageCount, 3) * 1.15).clamp(4.5, 8.2))
          : 0.0;
      final mediaTotalW =
          (hasVideos ? vidW : 0.0) +
          (hasImages ? imgW : 0.0) +
          (hasVideos && hasImages ? 1.6 : 0.0);
      final reservedRight = (mediaTotalW > 0 ? mediaTotalW + 3.0 : 0.0) + padR;
      final maxTextW = math.max(4.0, rowRect.right - textLeft - reservedRight);
      final tier2BaseColor = isFocused
          ? tokens.inkPrimary.withValues(alpha: 0.66 * alpha)
          : entry.isOp
          ? tokens.accentPrimary.withValues(alpha: 0.44 * alpha)
          : tokens.borderStrong.withValues(alpha: 0.52 * alpha);
      final primaryHl = entry.highlightColors.isNotEmpty
          ? resolveHighlightBrushColor(
              tokens,
              entry.highlightColors.first,
            ).withValues(alpha: 0.90 * alpha)
          : null;

      const lineH = uniformLineH;
      if (rowH >= 9.0) {
        final lineGap = math.min(1.8, math.max(1.2, innerH - lineH * 2));
        final totalLinesH = lineH * 2 + lineGap;
        final startY = cy - totalLinesH * 0.5;
        final line1W = maxTextW * (0.48 + 0.52 * entry.textWeight);
        final line2W = maxTextW * (0.28 + 0.46 * entry.textWeight);
        final line0Hl = entry.paragraphHighlightColors[0];
        final line1Hl =
            entry.paragraphHighlightColors[1] ??
            entry.paragraphHighlightColors[2] ??
            entry.paragraphHighlightColors[3];
        fillPaint.color = line0Hl != null
            ? resolveHighlightBrushColor(
                tokens,
                line0Hl,
              ).withValues(alpha: 0.90 * alpha)
            : (primaryHl ?? tier2BaseColor);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(textLeft, startY, line1W, lineH),
            const Radius.circular(0.8),
          ),
          fillPaint,
        );
        fillPaint.color = line1Hl != null
            ? resolveHighlightBrushColor(
                tokens,
                line1Hl,
              ).withValues(alpha: 0.90 * alpha)
            : tier2BaseColor;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(textLeft, startY + lineH + lineGap, line2W, lineH),
            const Radius.circular(0.8),
          ),
          fillPaint,
        );
      } else {
        final singleLineH = math.min(lineH, math.max(1.4, innerH * 0.65));
        final lineW = maxTextW * (0.36 + 0.64 * entry.textWeight);
        fillPaint.color = primaryHl ?? tier2BaseColor;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(textLeft, cy - singleLineH * 0.5, lineW, singleLineH),
            const Radius.circular(0.8),
          ),
          fillPaint,
        );
      }
      if (hasVideos) {
        var cursorRight = rowRect.right - 2.5;
        if (hasImages) {
          final imgH = math.min(innerH, 6.2);
          fillPaint.color = imageColor.withValues(alpha: 0.88 * alpha);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(cursorRight - imgW, cy - imgH * 0.5, imgW, imgH),
              const Radius.circular(1.1),
            ),
            fillPaint,
          );
          cursorRight -= imgW + 1.6;
        }
        final vidH = math.min(innerH, 6.8);
        _paintMiniatureVideoFrame(
          canvas: canvas,
          rect: Rect.fromLTWH(cursorRight - vidW, cy - vidH * 0.5, vidW, vidH),
          isLive: entry.hasLiveVideo,
          alpha: alpha,
          fillPaint: fillPaint,
        );
      } else if (hasImages) {
        final imgRight = rowRect.right - 2.5;
        final imgH = math.min(innerH, 6.2);
        fillPaint.color = imageColor.withValues(alpha: 0.88 * alpha);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(imgRight - imgW, cy - imgH * 0.5, imgW, imgH),
            const Radius.circular(1.1),
          ),
          fillPaint,
        );
      }
      return;
    }

    // Tier 3: High-density semantic ribbon (`rowH < 6.5px`).
    if (entry.isBookmarked) {
      fillPaint.color = tokens.accentPrimarySoft.withValues(
        alpha: (tokens.isDark ? 0.50 : 0.60) * alpha,
      );
      canvas.drawRect(rowRect, fillPaint);
    }
    final barH = math.max(1.2, math.min(2.6, rowH * 0.78));
    final cy = rowRect.top + rowH * 0.5;

    fillPaint.color = swatchColor.withValues(alpha: alpha);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          rowRect.left + padL,
          cy - barH * 0.5,
          entry.isOp ? 2.6 : 3.2,
          barH,
        ),
        const Radius.circular(0.6),
      ),
      fillPaint,
    );

    final textStartX = rowRect.left + padL + 5.2;
    final hasImages = entry.imageCount > 0;
    final hasVideos = entry.videoCount > 0;
    final reservedRight = ((hasImages || hasVideos) ? 9.0 : 0.0) + padR;
    final maxTextW = math.max(4.0, rowRect.right - textStartX - reservedRight);
    final textW = maxTextW * entry.textWeight;
    final textH = math.min(uniformLineH, math.max(1.1, barH * 0.78));
    fillPaint.color = entry.highlightColors.isNotEmpty
        ? resolveHighlightBrushColor(
            tokens,
            entry.highlightColors.first,
          ).withValues(alpha: 0.90 * alpha)
        : (entry.isOp
              ? tokens.accentPrimary.withValues(alpha: 0.42 * alpha)
              : tokens.borderStrong.withValues(alpha: 0.45 * alpha));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(textStartX, cy - textH * 0.5, textW, textH),
        const Radius.circular(0.7),
      ),
      fillPaint,
    );
    if (hasVideos) {
      final vidW = (5.0 + math.min(entry.videoCount, 3) * 1.1).clamp(5.4, 8.4);
      final vidRight = rowRect.right - 2.5;
      final vidColor = entry.hasLiveVideo
          ? tokens.accentPrimary
          : tokens.semanticWarning;
      fillPaint.color = vidColor.withValues(alpha: 0.90 * alpha);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(vidRight - vidW, cy - barH * 0.46, vidW, barH * 0.92),
          const Radius.circular(1.0),
        ),
        fillPaint,
      );
    } else if (hasImages) {
      final imgW = (3.5 + math.min(entry.imageCount, 4) * 1.1).clamp(4.0, 8.0);
      final imgRight = rowRect.right - 2.5;
      fillPaint.color = imageColor.withValues(alpha: 0.85 * alpha);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(imgRight - imgW, cy - barH * 0.42, imgW, barH * 0.84),
          const Radius.circular(1.0),
        ),
        fillPaint,
      );
    }
  }

  /// Draws an editorial miniature video frame with a crisp outline and center
  /// play triangle (`▶`) so video segments read distinctly from photo tiles
  /// across all 3 traditional palettes (`semanticWarning` for VOD,
  /// `accentPrimary` for live streams).
  void _paintMiniatureVideoFrame({
    required Canvas canvas,
    required Rect rect,
    required bool isLive,
    required double alpha,
    required Paint fillPaint,
  }) {
    final strokeColor = isLive ? tokens.accentPrimary : tokens.semanticWarning;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(1.4));
    fillPaint.color = strokeColor.withValues(
      alpha: (tokens.isDark ? 0.28 : 0.18) * alpha,
    );
    canvas.drawRRect(rrect, fillPaint);
    final borderPaint = Paint()
      ..color = strokeColor.withValues(alpha: 0.86 * alpha)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    canvas.drawRRect(rrect, borderPaint);

    if (rect.width >= 5.0 && rect.height >= 4.0) {
      final triH = math.min(rect.height * 0.56, 4.2);
      final triW = triH * 0.85;
      final cx = rect.center.dx + 0.3;
      final cy = rect.center.dy;
      final path = Path()
        ..moveTo(cx - triW * 0.45, cy - triH * 0.5)
        ..lineTo(cx + triW * 0.55, cy)
        ..lineTo(cx - triW * 0.45, cy + triH * 0.5)
        ..close();
      fillPaint.color = strokeColor.withValues(alpha: 0.96 * alpha);
      canvas.drawPath(path, fillPaint);
    }
  }

  /// Paints faithful multi-paragraph / quote / inline-image miniature columns
  /// across the full vertical span of a tall floor block (`contentH >= 34px`).
  void _paintTallFloorContent({
    required Canvas canvas,
    required MinimapPostEntry entry,
    required double textLeft,
    required double availTextW,
    required double contentTop,
    required double contentBottom,
    required Color baseLineColor,
    required Color imageColor,
    required double alpha,
    required Paint fillPaint,
  }) {
    final usableBottom = entry.isBookmarked && entry.hasNote
        ? contentBottom - 3.0
        : contentBottom;
    final usableH = math.max(6.0, usableBottom - contentTop);
    final segments = entry.segments;
    final seed = entry.displayFloor;

    if (segments.isEmpty) {
      const lineH = 1.8;
      const step = 3.4;
      final maxLines = math.max(2, (usableH / step).floor());
      final desired = math.min(
        maxLines,
        math.max(3, (entry.plainText.length / 45.0).ceil()),
      );
      for (var l = 0; l < desired; l++) {
        final y = contentTop + l * step;
        if (y + lineH > usableBottom) break;
        final isLast = l == desired - 1;
        final jitter = ((seed * 7 + l * 13) % 5) * 0.025;
        final ratio = isLast
            ? (0.38 + ((seed + l) % 4) * 0.08).clamp(0.35, 0.72)
            : (0.88 - jitter).clamp(0.68, 0.98);
        fillPaint.color = baseLineColor;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(textLeft, y, availTextW * ratio, lineH),
            const Radius.circular(0.8),
          ),
          fillPaint,
        );
      }
      return;
    }

    const lineH = 1.8;
    const lineStep = 3.4;
    const paraGap = 2.4;
    var cursorY = contentTop;
    for (var sIdx = 0; sIdx < segments.length; sIdx++) {
      final seg = segments[sIdx];
      final segTop = math.max(
        cursorY,
        contentTop + seg.startFraction * usableH,
      );
      final segBottom = math.min(
        usableBottom,
        contentTop +
            seg.endFraction * usableH -
            (sIdx < segments.length - 1 ? paraGap : 0.0),
      );
      final segH = segBottom - segTop;
      if (segH < 1.6) continue;

      final segColor = seg.highlightColor != null
          ? resolveHighlightBrushColor(
              tokens,
              seg.highlightColor!,
            ).withValues(alpha: 0.90 * alpha)
          : baseLineColor;

      if (seg.kind == MinimapContentBlockKind.image) {
        final stripH = segH.clamp(3.6, 8.5).toDouble();
        final tileCount = math.min(3, math.max(1, seg.imageCount));
        const tileGap = 1.6;
        final totalGap = (tileCount - 1) * tileGap;
        final tileW = math.max(3.0, (availTextW - totalGap) / tileCount);
        fillPaint.color = imageColor.withValues(alpha: 0.86 * alpha);
        for (var t = 0; t < tileCount; t++) {
          final tx = textLeft + t * (tileW + tileGap);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(tx, segTop, tileW, stripH),
              const Radius.circular(1.1),
            ),
            fillPaint,
          );
        }
        cursorY = segTop + stripH + paraGap;
        continue;
      }

      if (seg.kind == MinimapContentBlockKind.video) {
        final stripH = math.min(segH, 10.5).clamp(4.0, 10.5).toDouble();
        final tileCount = math.min(3, math.max(1, seg.videoCount));
        const tileGap = 1.6;
        final totalGap = (tileCount - 1) * tileGap;
        final maxW = tileCount == 1
            ? math.min(availTextW, math.max(12.0, availTextW * 0.82))
            : availTextW;
        final tileW = math.max(3.5, (maxW - totalGap) / tileCount);
        for (var t = 0; t < tileCount; t++) {
          final tx = textLeft + t * (tileW + tileGap);
          _paintMiniatureVideoFrame(
            canvas: canvas,
            rect: Rect.fromLTWH(tx, segTop, tileW, stripH),
            isLive: seg.hasLiveVideo && t == 0,
            alpha: alpha,
            fillPaint: fillPaint,
          );
        }
        cursorY = segTop + stripH + paraGap;
        continue;
      }

      final isQuote = seg.kind == MinimapContentBlockKind.quote;
      final isCode = seg.kind == MinimapContentBlockKind.code;
      final leftInset = isQuote ? 3.5 : (isCode ? 2.0 : 0.0);
      final drawLeft = textLeft + leftInset;
      final drawW = math.max(4.0, availTextW - leftInset);
      final maxFit = math.max(1, ((segH + 1.2) / lineStep).floor());
      // Fill the segment's allocated vertical share proportionally (never cap
      // lines arbitrarily short when a long paragraph spans a tall slot).
      final minFillLines = segH >= 10.0 ? math.max(2, (segH / 4.4).floor()) : 1;
      final lines = math.min(
        maxFit,
        math.max(minFillLines, math.max(1, seg.lineUnits)),
      );
      final actualStep = lines <= 1
          ? 0.0
          : math.min(4.2, math.max(2.6, (segH - lineH) / (lines - 1)));
      final blockH = lineH + (lines - 1) * actualStep;

      if (isQuote) {
        fillPaint.color = tokens.borderStrong.withValues(alpha: 0.72 * alpha);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(textLeft + 0.5, segTop, 1.4, blockH),
            const Radius.circular(0.7),
          ),
          fillPaint,
        );
      }

      fillPaint.color = isQuote
          ? tokens.inkMuted.withValues(alpha: 0.52 * alpha)
          : segColor;
      for (var l = 0; l < lines; l++) {
        final y = segTop + l * actualStep;
        if (y + lineH > usableBottom + 0.2) break;
        final isLast = l == lines - 1;
        double ratio;
        if (lines == 1) {
          ratio = (0.36 + (seg.text.length / 44.0) * 0.56).clamp(0.32, 0.94);
        } else if (isLast) {
          ratio = (0.36 + ((seed + sIdx * 5 + l * 3) % 5) * 0.08).clamp(
            0.34,
            0.76,
          );
        } else {
          final jitter = ((seed * 7 + sIdx * 11 + l * 13) % 5) * 0.025;
          ratio = (0.94 - jitter).clamp(0.76, 0.98);
        }
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(drawLeft, y, drawW * ratio, lineH),
            const Radius.circular(0.75),
          ),
          fillPaint,
        );
      }
      cursorY = segTop + blockH + paraGap;
    }
  }

  /// Draws a left-edge vermilion swallowtail bookmark clip (`accentPrimary`)
  /// pointing inward toward the main canvas, with an inverted `inkOnAccent`
  /// micro-dot inside when `hasNote == true`.
  void _paintLeftBookmarkClip({
    required Canvas canvas,
    required double leftX,
    required double centerY,
    required Color clipColor,
    required bool hasNote,
    required double alpha,
    double maxHeight = 5.0,
  }) {
    final w = 6.4;
    final h = maxHeight.clamp(2.6, 5.0);
    final top = centerY - h * 0.5;
    final right = leftX + w;
    final notchX = right - 1.8;
    final path = Path()
      ..moveTo(leftX, top)
      ..lineTo(right, top)
      ..lineTo(notchX, centerY)
      ..lineTo(right, top + h)
      ..lineTo(leftX, top + h)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = clipColor.withValues(alpha: alpha)
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
    if (hasNote && h >= 3.2) {
      canvas.drawCircle(
        Offset(leftX + 2.0, centerY),
        h >= 4.2 ? 1.05 : 0.8,
        Paint()
          ..color = tokens.inkOnAccent.withValues(alpha: alpha)
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
    }
  }

  /// Draws up to 4 compact multi-color micro-dots (`3.3px` diameter, arranged
  /// inside the fixed macro-spine width without widening the track) directly
  /// below the swallowtail clip when a floor has 2+ highlight colors.
  void _paintMultiColorSpineDots({
    required Canvas canvas,
    required double leftX,
    required double topY,
    required double maxBottomY,
    required List<HighlightColor> colors,
    required double alpha,
  }) {
    const dotDiameter = 3.3;
    const radius = dotDiameter * 0.5;
    final colGap = spineWidth >= 12.0 ? 4.2 : 3.7;
    const rowGap = 4.0;
    final paint = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    final count = math.min(4, colors.length);
    for (var i = 0; i < count; i++) {
      final col = i % 2;
      final row = i ~/ 2;
      final cx = leftX + radius + col * colGap;
      final cy = topY + radius + row * rowGap;
      if (cy + radius > maxBottomY) break;
      paint.color = resolveHighlightBrushColor(
        tokens,
        colors[i],
      ).withValues(alpha: alpha);
      canvas.drawCircle(Offset(cx, cy), radius, paint);
    }
  }

  void _paintInlineLens(Canvas canvas, Rect mapRect, MinimapLensSlice slice) {
    // Guard against zero-height / ultra-short lenses where `lensTop == lensBottom`.
    final desiredH = math.max(24.0, lensBottom - lensTop);
    final clampedH = math.min(desiredH, math.max(24.0, mapRect.height - 1.0));
    final fullTop = lensTop
        .clamp(0.5, math.max<double>(0.5, mapRect.height - clampedH - 0.5))
        .toDouble();
    final fullBottom = (fullTop + clampedH).clamp(
      fullTop + 20.0,
      mapRect.height - 0.5,
    );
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

    const padV = 5.0;
    final usableH = math.max(20.0, lensRect.height - padV * 2);
    final imageColor = Color.lerp(
      tokens.borderStrong,
      tokens.semanticPositive,
      0.35,
    )!;
    final fillPaint = Paint();
    final hairlinePaint = Paint()..strokeWidth = 0.75;
    final daySepPaint = Paint()
      ..color = tokens.accentPrimary.withValues(alpha: 0.55)
      ..strokeWidth = 0.85;
    final focusBgPaint = Paint()..color = tokens.accentPrimarySoft;
    final focusBarPaint = Paint()..color = tokens.accentPrimary;

    canvas.save();
    canvas.clipRRect(rrect);
    if (slice.isSegmentMode) {
      final host = slice.segmentHostEntry!;
      final seed = host.displayFloor;
      for (var i = 0; i < slice.segments.length; i++) {
        final seg = slice.segments[i];
        final y0 = lensRect.top + padV + slice.rowStarts[i] * usableH;
        final y1 = lensRect.top + padV + slice.rowEnds[i] * usableH;
        final rowH = math.max(4.0, y1 - y0);
        final isFocused = i == slice.focusedIndex;
        if (isFocused) {
          canvas.drawRect(
            Rect.fromLTWH(lensRect.left, y0, lensRect.width, rowH),
            focusBgPaint,
          );
          canvas.drawRect(
            Rect.fromLTWH(lensRect.left, y0, 2.0, rowH),
            focusBarPaint,
          );
        }
        if (i < slice.segments.length - 1) {
          hairlinePaint.color = tokens.borderSubtle.withValues(alpha: 0.45);
          canvas.drawLine(
            Offset(lensRect.left + 3.0, y1 - 0.375),
            Offset(lensRect.right - 2.5, y1 - 0.375),
            hairlinePaint,
          );
        }
        final contentLeft = lensRect.left + (isFocused ? 4.5 : 3.5);
        final availW = math.max(4.0, lensRect.right - 3.0 - contentLeft);
        final innerH = math.max(3.0, rowH - 5.0);

        if (seg.kind == MinimapContentBlockKind.image) {
          final stripH = innerH.clamp(4.0, 10.0).toDouble();
          final tileCount = math.min(3, math.max(1, seg.imageCount));
          const tileGap = 1.6;
          final totalGap = (tileCount - 1) * tileGap;
          final tileW = math.max(3.0, (availW - totalGap) / tileCount);
          fillPaint.color = imageColor.withValues(alpha: 0.90);
          for (var t = 0; t < tileCount; t++) {
            final tx = contentLeft + t * (tileW + tileGap);
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(tx, y0 + (rowH - stripH) * 0.5, tileW, stripH),
                const Radius.circular(1.2),
              ),
              fillPaint,
            );
          }
          continue;
        }

        if (seg.kind == MinimapContentBlockKind.video) {
          final stripH = math.min(innerH, 11.0).clamp(4.0, 11.0).toDouble();
          final tileCount = math.min(3, math.max(1, seg.videoCount));
          const tileGap = 1.6;
          final totalGap = (tileCount - 1) * tileGap;
          final maxW = tileCount == 1
              ? math.min(availW, math.max(12.0, availW * 0.82))
              : availW;
          final tileW = math.max(3.5, (maxW - totalGap) / tileCount);
          for (var t = 0; t < tileCount; t++) {
            final tx = contentLeft + t * (tileW + tileGap);
            _paintMiniatureVideoFrame(
              canvas: canvas,
              rect: Rect.fromLTWH(
                tx,
                y0 + (rowH - stripH) * 0.5,
                tileW,
                stripH,
              ),
              isLive: seg.hasLiveVideo && t == 0,
              alpha: 1.0,
              fillPaint: fillPaint,
            );
          }
          continue;
        }

        final isQuote = seg.kind == MinimapContentBlockKind.quote;
        final leftInset = isQuote ? 3.5 : 0.0;
        final drawLeft = contentLeft + leftInset;
        final drawW = math.max(4.0, availW - leftInset);
        const lineH = 1.8;
        final maxFit = math.max(1, ((innerH + 1.5) / 3.4).floor());
        final lines = math.min(maxFit, math.max(1, seg.lineUnits));
        final step = lines <= 1
            ? 0.0
            : math.min(4.4, math.max(2.8, (innerH - lineH) / (lines - 1)));
        final blockH = lineH + (lines - 1) * step;
        final startY = y0 + (rowH - blockH) * 0.5;
        if (isQuote) {
          fillPaint.color = tokens.borderStrong.withValues(alpha: 0.78);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(contentLeft + 0.5, startY, 1.4, blockH),
              const Radius.circular(0.7),
            ),
            fillPaint,
          );
        }
        fillPaint.color = seg.highlightColor != null
            ? resolveHighlightBrushColor(
                tokens,
                seg.highlightColor!,
              ).withValues(alpha: 0.92)
            : (isQuote
                  ? tokens.inkMuted.withValues(alpha: 0.58)
                  : (isFocused
                        ? tokens.inkPrimary.withValues(alpha: 0.72)
                        : (host.isOp
                              ? tokens.accentPrimary.withValues(alpha: 0.52)
                              : tokens.borderStrong.withValues(alpha: 0.62))));
        for (var l = 0; l < lines; l++) {
          final isLast = l == lines - 1;
          final ratio = lines == 1
              ? (0.42 + (seg.text.length / 44.0) * 0.52).clamp(0.36, 0.94)
              : (isLast
                    ? (0.40 + ((seed + i * 5 + l * 3) % 4) * 0.09).clamp(
                        0.38,
                        0.76,
                      )
                    : (0.94 - ((seed + i * 7 + l * 11) % 4) * 0.03).clamp(
                        0.76,
                        0.98,
                      ));
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(drawLeft, startY + l * step, drawW * ratio, lineH),
              const Radius.circular(0.8),
            ),
            fillPaint,
          );
        }
      }
    } else {
      for (var i = 0; i < slice.entries.length; i++) {
        final entry = slice.entries[i];
        final y0 = lensRect.top + padV + slice.rowStarts[i] * usableH;
        final y1 = lensRect.top + padV + slice.rowEnds[i] * usableH;
        final rowH = math.max(1.0, y1 - y0);
        final isFocused = i == slice.focusedIndex;
        final filterAlpha = (!snapshot.hasAuthorFilter || entry.matchesFilter)
            ? 1.0
            : 0.16;

        if (slice.daySeparatorIndices.contains(i)) {
          canvas.drawLine(
            Offset(lensRect.left + 2, y0),
            Offset(lensRect.right - 2, y0),
            daySepPaint,
          );
        }

        if (isFocused) {
          canvas.drawRect(
            Rect.fromLTWH(lensRect.left, y0, lensRect.width, rowH),
            focusBgPaint,
          );
          canvas.drawRect(
            Rect.fromLTWH(lensRect.left, y0, 2.0, rowH),
            focusBarPaint,
          );
        }

        final leftSymbolLane = (entry.isBookmarked || entry.isAiCited)
            ? 7.5
            : 0.0;
        if (entry.hasSavedOrHighlighted) {
          final clipColor = entry.highlightColors.length == 1
              ? resolveHighlightBrushColor(tokens, entry.highlightColors.first)
              : tokens.accentPrimary;
          _paintLeftBookmarkClip(
            canvas: canvas,
            leftX: lensRect.left + (isFocused ? 2.0 : 0.5),
            centerY: y0 + rowH * (entry.isAiCited ? 0.36 : 0.5),
            clipColor: clipColor,
            hasNote: entry.hasAnyNote,
            alpha: filterAlpha,
            maxHeight: math.max(2.8, math.min(rowH * 0.45, 4.8)),
          );
        }
        if (entry.isAiCited) {
          fillPaint.color = tokens.accentAi.withValues(alpha: filterAlpha);
          canvas.drawCircle(
            Offset(
              lensRect.left + (isFocused ? 4.5 : 3.5),
              y0 + rowH * (entry.isBookmarked ? 0.72 : 0.5),
            ),
            1.4,
            fillPaint,
          );
        }

        final blockLeft =
            lensRect.left + (isFocused ? 1.5 : 0.0) + leftSymbolLane;
        _paintFloorBlock(
          canvas: canvas,
          rowRect: Rect.fromLTWH(
            blockLeft,
            y0,
            math.max(0.0, lensRect.right - blockLeft),
            rowH,
          ),
          entry: entry,
          alpha: filterAlpha,
          imageColor: imageColor,
          fillPaint: fillPaint,
          hairlinePaint: hairlinePaint,
          isFocused: isFocused,
          drawBottomRule:
              i < slice.entries.length - 1 &&
              !slice.daySeparatorIndices.contains(i + 1),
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
    final pin = target.uncachedBookmark;
    if (pin != null) {
      final note = pin.note;
      final floorLabel = note.floor != null ? '#${note.floor}' : '#?';
      final excerpt = note.plainText.replaceAll(RegExp(r'\s+'), ' ').trim();
      final notePreview = note.noteText.trim();
      return Column(
        key: const Key('minimap_uncached_snapshot_card'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              EditorialBookmarkGlyph(
                saved: true,
                hasNote: note.hasNote,
                size: 13,
                cutoutColor: tokens.bgSurface,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '第 ${target.page} 页未缓存 · 本机快照',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.metaMono.copyWith(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.accentPrimary,
                  ),
                ),
              ),
              Text(
                floorLabel,
                style: type.metaMono.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: tokens.accentPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Row(
            children: <Widget>[
              MonogramAvatar(
                name: note.authorName,
                seed: note.authorId,
                size: 20,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  note.authorName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (note.isOp)
                _MicroStamp(
                  label: 'OP',
                  fg: tokens.accentPrimary,
                  bg: tokens.accentPrimarySoft,
                  border: tokens.accentPrimaryBorder,
                ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            excerpt.isEmpty ? '（无纯文本正文）' : excerpt,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: type.uiLabel.copyWith(
              fontSize: 12,
              height: 1.4,
              fontWeight: FontWeight.w400,
              color: tokens.inkPrimary,
            ),
          ),
          if (notePreview.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
              decoration: BoxDecoration(
                color: tokens.bgSubtle,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                border: Border(
                  left: BorderSide(color: tokens.accentPrimary, width: 2),
                ),
              ),
              child: Text(
                '✎ $notePreview',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: type.uiLabel.copyWith(
                  fontSize: 11.5,
                  height: 1.35,
                  fontWeight: FontWeight.w400,
                  color: tokens.inkPrimary,
                ),
              ),
            ),
          ],
          if (pin.highlightPreviews.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            _MinimapHighlightPreviewBlock(
              previews: pin.highlightPreviews,
              totalCount: pin.totalHighlightCount,
            ),
          ],
          const SizedBox(height: 5),
          Text(
            '单击打开本机快照离线精读',
            style: type.metaMono.copyWith(fontSize: 10, color: tokens.inkMuted),
          ),
        ],
      );
    }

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
    final focused = target.post;
    final showWithinPost =
        focused != null && target.supportsWithinPostPositioning;
    final pct = (target.withinPostFraction * 100).round().clamp(0, 100);

    // Single-floor long post (or single-post thread): show an editorial
    // section preview card that updates live as the user scrubs through the
    // article instead of a cramped 1-line truncated row.
    if (window.entries.length == 1 && focused != null) {
      final liveExcerpt = focused.excerptAtFraction(
        target.withinPostFraction,
        maxChars: 160,
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Flexible(
                child: Text(
                  '#${focused.displayFloor} · ${focused.post.authorName}',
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
              Text(
                '$pct%',
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.inkSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            liveExcerpt.isEmpty ? '（无纯文本正文）' : liveExcerpt,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: type.uiLabel.copyWith(
              fontSize: 12,
              height: 1.45,
              fontWeight: FontWeight.w400,
              color: tokens.inkPrimary,
            ),
          ),
        ],
      );
    }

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
                showWithinPost
                    ? '#${focused.displayFloor} · $pct%'
                    : (isWide ? '左拉 / Shift 精细放大' : '左拉精细放大'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: type.metaMono.copyWith(
                  fontSize: 10,
                  color: showWithinPost ? tokens.inkSecondary : tokens.inkMuted,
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
            excerptOverride: i == window.focusedIndex && showWithinPost
                ? focused.excerptAtFraction(
                    target.withinPostFraction,
                    maxChars: 96,
                  )
                : null,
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
                  if (entry.isBookmarked) ...<Widget>[
                    const SizedBox(width: 5),
                    EditorialBookmarkGlyph(
                      saved: true,
                      hasNote: entry.hasNote,
                      size: 12.5,
                      cutoutColor: tokens.bgSurface,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            Text(
              target.supportsWithinPostPositioning
                  ? '#${entry.displayFloor} · ${(target.withinPostFraction * 100).round().clamp(0, 100)}%'
                  : '#${entry.displayFloor}',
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
        if (entry.quoteHeader != null &&
            (!target.supportsWithinPostPositioning ||
                target.withinPostFraction <= 0.15)) ...<Widget>[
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
          () {
            final body = target.supportsWithinPostPositioning
                ? entry.excerptAtFraction(
                    target.withinPostFraction,
                    maxChars: 180,
                  )
                : entry.excerpt;
            return body.isEmpty ? '（无纯文本正文）' : body;
          }(),
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: type.uiLabel.copyWith(
            fontSize: 12.5,
            height: 1.45,
            fontWeight: FontWeight.w400,
            color: tokens.inkPrimary,
          ),
        ),
        if (entry.notePreview != null &&
            entry.notePreview!.isNotEmpty) ...<Widget>[
          const SizedBox(height: 7),
          Container(
            key: const Key('minimap_slow_card_note_preview'),
            padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
            decoration: BoxDecoration(
              color: tokens.bgSubtle,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              border: Border(
                left: BorderSide(color: tokens.accentPrimary, width: 2),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '✎ 我的批注',
                  style: type.metaMono.copyWith(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.accentPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  entry.notePreview!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    fontSize: 11.5,
                    height: 1.35,
                    fontWeight: FontWeight.w400,
                    color: tokens.inkPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
        if (entry.highlightPreviews.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          _MinimapHighlightPreviewBlock(
            key: const Key('minimap_slow_card_highlight_previews'),
            previews: entry.highlightPreviews,
            totalCount: entry.totalHighlightCount,
          ),
        ],
        if (entry.imageCount > 0 || entry.videoCount > 0) ...<Widget>[
          const SizedBox(height: 7),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              if (entry.videoCount > 0)
                _MinimapSlowVideoChip(
                  badges: entry.videoBadges,
                  videoCount: entry.videoCount,
                  hasLiveVideo: entry.hasLiveVideo,
                ),
              for (var i = 0; i < math.min(3, entry.imageCount); i++)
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
    this.excerptOverride,
  });

  final MinimapPostEntry entry;
  final bool focused;
  final bool dimmed;
  final String? excerptOverride;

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
                '${entry.post.authorName} · ${excerptOverride ?? entry.excerpt}',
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
            if (entry.videoCount > 0) ...<Widget>[
              const SizedBox(width: 4),
              Text(
                entry.hasLiveVideo
                    ? '●直播'
                    : (entry.videoCount > 1 ? '▶${entry.videoCount}' : '▶视'),
                key: ValueKey<String>('minimap_fast_video_${entry.post.id}'),
                style: type.metaMono.copyWith(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  color: entry.hasLiveVideo
                      ? tokens.accentPrimary
                      : tokens.semanticWarning,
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
            if (entry.isBookmarked) ...<Widget>[
              const SizedBox(width: 4),
              EditorialBookmarkGlyph(
                saved: true,
                hasNote: entry.hasNote,
                size: 11,
                cutoutColor: focused ? tokens.bgActive : tokens.bgSurface,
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

class _MinimapSlowVideoChip extends StatelessWidget {
  const _MinimapSlowVideoChip({
    required this.badges,
    required this.videoCount,
    required this.hasLiveVideo,
  });

  final List<MinimapVideoBadge> badges;
  final int videoCount;
  final bool hasLiveVideo;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final platforms = <String>[];
    for (final b in badges) {
      if (!platforms.contains(b.platformLabel)) {
        platforms.add(b.platformLabel);
      }
    }
    final platformText = platforms.isEmpty ? '视频' : platforms.take(2).join('/');
    final first = badges.isNotEmpty ? badges.first : null;
    final allLiveOffline =
        badges.isNotEmpty && badges.every((b) => b.isLiveOffline);
    final dur = first?.durationSeconds;
    String? durText;
    if (dur != null && dur > 0) {
      final d = Duration(seconds: dur);
      final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
      final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
      durText = d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
    }
    final label = hasLiveVideo
        ? 'LIVE · $platformText${videoCount > 1 ? ' ×$videoCount' : ''}'
        : allLiveOffline
        ? '$platformText · 未开播'
        : videoCount > 1
        ? '$platformText ×$videoCount'
        : (durText != null ? '$platformText · $durText' : platformText);
    final fg = hasLiveVideo
        ? tokens.accentPrimary
        : allLiveOffline
        ? tokens.inkSecondary
        : tokens.semanticWarning;
    final bg = hasLiveVideo
        ? tokens.accentPrimarySoft
        : allLiveOffline
        ? tokens.bgSubtle
        : tokens.semanticWarningSoft;
    final border = hasLiveVideo
        ? tokens.accentPrimaryBorder
        : allLiveOffline
        ? tokens.borderSubtle
        : tokens.semanticWarningBorder;
    return Container(
      key: const Key('minimap_slow_card_video_chip'),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (hasLiveVideo)
            Container(
              width: 5,
              height: 5,
              margin: const EdgeInsets.only(right: 4),
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: 3),
              child: Icon(FLucideIcons.play, size: 9, color: fg),
            ),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.metaMono.copyWith(
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                color: fg,
                height: 1.15,
              ),
            ),
          ),
        ],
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

class _MinimapColorFilterChip extends StatelessWidget {
  const _MinimapColorFilterChip({
    super.key,
    this.label,
    this.tooltip,
    required this.count,
    required this.dotColor,
    required this.selected,
    required this.onTap,
  });

  final String? label;
  final String? tooltip;
  final int count;
  final Color? dotColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final borderColor = selected
        ? (dotColor ?? tokens.accentPrimary)
        : tokens.borderSubtle;
    final bgColor = selected
        ? (dotColor != null
              ? dotColor!.withValues(alpha: tokens.isDark ? 0.22 : 0.14)
              : tokens.accentPrimarySoft)
        : tokens.bgSubtle;

    final chip = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (dotColor != null) ...<Widget>[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 4),
            ],
            if (label != null) ...<Widget>[
              Text(
                label!,
                style: type.uiLabel.copyWith(
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? tokens.accentPrimary : tokens.inkSecondary,
                ),
              ),
              const SizedBox(width: 3),
            ],
            Text(
              '$count',
              style: type.metaMono.copyWith(
                fontSize: 10,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? tokens.inkPrimary : tokens.inkMuted,
              ),
            ),
          ],
        ),
      ),
    );

    if (tooltip == null) return chip;
    return Tooltip(message: tooltip!, child: chip);
  }
}

class _MinimapHighlightPreviewBlock extends StatelessWidget {
  const _MinimapHighlightPreviewBlock({
    super.key,
    required this.previews,
    required this.totalCount,
  });

  final List<({HighlightColor color, String excerpt, String? note})> previews;
  final int totalCount;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final extra = totalCount - previews.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final item in previews) ...<Widget>[
          Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.fromLTRB(7, 4, 6, 4),
            decoration: BoxDecoration(
              color: tokens.bgSubtle,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              border: Border(
                left: BorderSide(
                  color: resolveHighlightBrushColor(tokens, item.color),
                  width: 2,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  item.excerpt,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    fontSize: 11,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                    color: tokens.inkPrimary,
                  ),
                ),
                if (item.note != null && item.note!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 1),
                  Text(
                    item.note!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.uiLabel.copyWith(
                      fontSize: 10.5,
                      height: 1.3,
                      fontWeight: FontWeight.w400,
                      color: tokens.inkMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (extra > 0)
          Text(
            '另有 $extra 条划线',
            style: type.metaMono.copyWith(
              fontSize: 9.5,
              color: tokens.inkMuted,
            ),
          ),
      ],
    );
  }
}
