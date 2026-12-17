import 'dart:async';
import 'dart:math' as math;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart' show FLucideIcons;
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import 'model_price_panel.dart';

/// Fetch lifecycle status for an endpoint's in-memory model catalog.
enum ModelCatalogFetchStatus {
  idle,
  loading,
  ready,
  notSupported,
  error,
  stale,
}

/// Session-scoped cached `/v1/models` result for a single normalized `baseUrl`.
///
/// Kept strictly in memory for the current app session (never persisted to disk
/// and never keyed by raw API keys).
@immutable
class CachedModelCatalog {
  const CachedModelCatalog({
    required this.normalizedBaseUrl,
    required this.models,
    required this.status,
    required this.fetchedAt,
    this.endpointNativePricing = const {},
    this.contextWindows = const {},
    this.errorMessage,
  });

  final String normalizedBaseUrl;
  final List<String> models;
  final ModelCatalogFetchStatus status;
  final DateTime fetchedAt;
  final Map<String, ModelPricing> endpointNativePricing;
  final Map<String, int> contextWindows;
  final String? errorMessage;
}

/// Normalizes a `Base URL` into a stable in-memory cache key (without secrets).
String normalizeModelCatalogBaseUrlKey(String baseUrl) {
  return normalizePricingEndpoint(baseUrl);
}

/// Session-only Riverpod store mapping normalized `baseUrl` -> [CachedModelCatalog].
class LlmModelCatalogCacheNotifier
    extends Notifier<Map<String, CachedModelCatalog>> {
  @override
  Map<String, CachedModelCatalog> build() =>
      const <String, CachedModelCatalog>{};

  void put(CachedModelCatalog entry) {
    if (entry.normalizedBaseUrl.isEmpty) return;
    state = <String, CachedModelCatalog>{
      ...state,
      entry.normalizedBaseUrl: entry,
    };
  }

  CachedModelCatalog? lookup(String baseUrl) {
    final key = normalizeModelCatalogBaseUrlKey(baseUrl);
    if (key.isEmpty) return null;
    return state[key];
  }
}

final NotifierProvider<
  LlmModelCatalogCacheNotifier,
  Map<String, CachedModelCatalog>
>
llmModelCatalogCacheProvider =
    NotifierProvider<
      LlmModelCatalogCacheNotifier,
      Map<String, CachedModelCatalog>
    >(LlmModelCatalogCacheNotifier.new);

/// Inclusive-start, exclusive-end highlight span inside a model ID.
typedef ModelHighlightRange = ({int start, int end});

/// Ranked autocomplete candidate produced by [ModelCatalogMatcher].
@immutable
class ModelMatchResult {
  const ModelMatchResult({
    required this.id,
    required this.isNonChat,
    required this.score,
    required this.highlightRanges,
  });

  final String id;
  final bool isNonChat;
  final double score;
  final List<ModelHighlightRange> highlightRanges;
}

/// Pure Dart multi-token fuzzy matcher & non-chat classifier for `/v1/models`.
abstract final class ModelCatalogMatcher {
  static final RegExp _nonChatPattern = RegExp(
    r'(embedding|embed|whisper|tts|dall-e|moderation|rerank|babbage|davinci|sora|audio-preview|transcribe|speech|image-gen)',
    caseSensitive: false,
  );

  static bool isNonChatModel(String id) => _nonChatPattern.hasMatch(id);

  /// Counts how many models in [models] are classified as non-chat utility IDs.
  static int countNonChat(Iterable<String> models) {
    var count = 0;
    for (final m in models) {
      if (isNonChatModel(m)) count++;
    }
    return count;
  }

  /// Returns the first chat-capable model in [models], falling back to the
  /// first non-empty ID if every returned model looks non-chat.
  static String? firstRecommendedChatModel(List<String> models) {
    String? fallback;
    for (final raw in models) {
      final id = raw.trim();
      if (id.isEmpty) continue;
      fallback ??= id;
      if (!isNonChatModel(id)) return id;
    }
    return fallback;
  }

  /// Filters and ranks [models] against [query].
  ///
  /// Ranking precedence:
  /// 1. Exact case-insensitive match
  /// 2. Multi-token substring match (start > `/ - _ . :` boundary > mid-word)
  /// 3. Subsequence fuzzy match (with consecutive & boundary bonuses)
  ///
  /// Non-chat models are excluded by default unless [includeNonChat] is true or
  /// the user explicitly typed a non-chat keyword (e.g. `embed`, `whisper`).
  static List<ModelMatchResult> filterAndRank({
    required List<String> models,
    required String query,
    String currentModel = '',
    bool includeNonChat = false,
  }) {
    final normalizedQuery = query.trim().toLowerCase();
    final currentTrimmed = currentModel.trim();
    final queryAsksNonChat =
        normalizedQuery.length >= 3 &&
        _nonChatPattern.hasMatch(normalizedQuery);
    final allowNonChat = includeNonChat || queryAsksNonChat;

    final seen = <String>{};
    final ranked = <ModelMatchResult>[];

    for (final raw in models) {
      final id = raw.trim();
      if (id.isEmpty || !seen.add(id)) continue;
      final nonChat = isNonChatModel(id);
      if (nonChat && !allowNonChat) continue;

      final match = _matchSingle(id, normalizedQuery);
      if (match == null) continue;

      var score = match.score;
      if (id == currentTrimmed) score += 15;
      if (nonChat) score -= 200;

      ranked.add(
        ModelMatchResult(
          id: id,
          isNonChat: nonChat,
          score: score,
          highlightRanges: match.ranges,
        ),
      );
    }

    if (normalizedQuery.isNotEmpty) {
      ranked.sort((a, b) {
        final cmp = b.score.compareTo(a.score);
        if (cmp != 0) return cmp;
        return a.id.compareTo(b.id);
      });
    } else {
      // Preserve server order within chat vs non-chat, gently pinning the
      // currently selected model at the top for fast orientation.
      ranked.sort((a, b) {
        if (a.isNonChat != b.isNonChat) return a.isNonChat ? 1 : -1;
        final aCur = a.id == currentTrimmed;
        final bCur = b.id == currentTrimmed;
        if (aCur != bCur) return aCur ? -1 : 1;
        return 0;
      });
    }

    return ranked;
  }

  static ({double score, List<ModelHighlightRange> ranges})? _matchSingle(
    String id,
    String normalizedQuery,
  ) {
    if (normalizedQuery.isEmpty) {
      return (score: 1, ranges: const <ModelHighlightRange>[]);
    }
    final lower = id.toLowerCase();
    if (lower == normalizedQuery) {
      return (
        score: 1000,
        ranges: <ModelHighlightRange>[(start: 0, end: id.length)],
      );
    }

    final tokens = normalizedQuery
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

    final tokenRanges = <ModelHighlightRange>[];
    var tokenScore = 0.0;
    var allFound = true;
    for (final tok in tokens) {
      final idx = lower.indexOf(tok);
      if (idx == -1) {
        allFound = false;
        break;
      }
      tokenRanges.add((start: idx, end: idx + tok.length));
      if (idx == 0) {
        tokenScore += 260;
      } else if (_isBoundary(lower.codeUnitAt(idx - 1))) {
        tokenScore += 190;
      } else {
        tokenScore += 110;
      }
      tokenScore -= idx * 0.4;
    }
    if (allFound) {
      final lengthBonus = (100 - math.min(id.length, 80)) * 0.1;
      return (
        score: tokenScore + lengthBonus,
        ranges: _mergeRanges(tokenRanges),
      );
    }

    // Fallback: compact subsequence fuzzy match (e.g. "cs46" -> claude-sonnet-4.6).
    final compact = normalizedQuery.replaceAll(RegExp(r'\s+'), '');
    var qi = 0;
    var consecutive = 0;
    var fuzzyScore = 0.0;
    final subRanges = <ModelHighlightRange>[];
    for (var i = 0; i < lower.length && qi < compact.length; i++) {
      if (lower.codeUnitAt(i) == compact.codeUnitAt(qi)) {
        subRanges.add((start: i, end: i + 1));
        consecutive++;
        final boundaryBonus = (i == 0 || _isBoundary(lower.codeUnitAt(i - 1)))
            ? 20
            : 0;
        fuzzyScore += 12 + consecutive * 8 + boundaryBonus;
        qi++;
      } else {
        consecutive = 0;
      }
    }
    if (qi == compact.length) {
      return (score: fuzzyScore, ranges: _mergeRanges(subRanges));
    }
    return null;
  }

  static bool _isBoundary(int unit) =>
      unit == 0x2F /* / */ ||
      unit == 0x2D /* - */ ||
      unit == 0x5F /* _ */ ||
      unit == 0x2E /* . */ ||
      unit == 0x3A /* : */ ||
      unit == 0x20 /* space */;

  static List<ModelHighlightRange> _mergeRanges(
    List<ModelHighlightRange> ranges,
  ) {
    if (ranges.length <= 1) {
      return List<ModelHighlightRange>.unmodifiable(ranges);
    }
    final sorted = List<ModelHighlightRange>.of(ranges)
      ..sort((a, b) => a.start.compareTo(b.start));
    final merged = <ModelHighlightRange>[sorted.first];
    for (var i = 1; i < sorted.length; i++) {
      final prev = merged.last;
      final cur = sorted[i];
      if (cur.start <= prev.end) {
        merged[merged.length - 1] = (
          start: prev.start,
          end: math.max(prev.end, cur.end),
        );
      } else {
        merged.add(cur);
      }
    }
    return List<ModelHighlightRange>.unmodifiable(merged);
  }
}

/// Shared root-overlay dismissal registry so global desktop `Esc` peel-back
/// closes an open model autocomplete popover before unfocusing or leaving the
/// page (exact same convention as [EditorialEffortSelector]).
abstract final class _ModelPopoverRegistry {
  static final List<VoidCallback> _dismissers = <VoidCallback>[];

  static bool get hasActivePopover => _dismissers.isNotEmpty;

  static void register(VoidCallback dismiss) {
    if (!_dismissers.contains(dismiss)) _dismissers.add(dismiss);
  }

  static void unregister(VoidCallback dismiss) {
    _dismissers.remove(dismiss);
  }

  static bool dismissTopmost() {
    if (_dismissers.isEmpty) return false;
    _dismissers.last();
    return true;
  }
}

const String _kMobileSheetRefreshSentinel = '__dejavu_model_sheet_refresh__';

/// Proposal A: M1 dual-material editable model combobox with desktop anchored
/// autocomplete popover and mobile adaptive search bottom sheet.
class ModelAutocompleteField extends StatefulWidget {
  const ModelAutocompleteField({
    required this.controller,
    required this.models,
    required this.fetchStatus,
    required this.onFetchModels,
    this.errorMessage,
    this.onModelChanged,
    this.openSignal = 0,
    this.endpoint,
    this.providerId,
    super.key,
  });

  final TextEditingController controller;
  final List<String> models;
  final ModelCatalogFetchStatus fetchStatus;
  final String? errorMessage;
  final VoidCallback onFetchModels;
  final ValueChanged<String>? onModelChanged;

  /// Incremented by the parent when an explicit user fetch succeeds and should
  /// reveal the autocomplete list (desktop popover / mobile bottom sheet).
  final int openSignal;
  final String? endpoint, providerId;

  /// True while any desktop model autocomplete popover is mounted in overlay.
  static bool get hasActivePopover => _ModelPopoverRegistry.hasActivePopover;

  /// Dismisses any currently open desktop model autocomplete popover.
  static bool dismissActivePopover() => _ModelPopoverRegistry.dismissTopmost();
  @override
  State<ModelAutocompleteField> createState() => _ModelAutocompleteFieldState();
}

class _ModelAutocompleteFieldState extends State<ModelAutocompleteField> {
  final LayerLink _layerLink = LayerLink();
  final GlobalKey _anchorKey = GlobalKey();
  final FocusNode _focusNode = FocusNode();
  final Object _tapRegionGroupId = Object();
  final ScrollController _popoverScrollCtrl = ScrollController();

  OverlayEntry? _popoverEntry;
  ScrollPosition? _parentScrollPosition;
  bool _filterByInput = false;
  bool _showNonChat = false;
  int _highlightedIndex = 0;
  bool _mobileSheetOpen = false;
  EditorialAiProgressPhase _hairlinePhase = EditorialAiProgressPhase.idle;
  bool get _isPopoverOpen => _popoverEntry != null;
  bool get _isLoading => widget.fetchStatus == ModelCatalogFetchStatus.loading;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    _focusNode.addListener(_onFocusChanged);
    _focusNode.onKeyEvent = _handleKeyEvent;
  }

  @override
  void didUpdateWidget(covariant ModelAutocompleteField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }

    if (oldWidget.fetchStatus != widget.fetchStatus) {
      _hairlinePhase = switch (widget.fetchStatus) {
        ModelCatalogFetchStatus.loading => EditorialAiProgressPhase.tooling,
        ModelCatalogFetchStatus.ready =>
          oldWidget.fetchStatus == ModelCatalogFetchStatus.loading
              ? EditorialAiProgressPhase.completed
              : EditorialAiProgressPhase.idle,
        ModelCatalogFetchStatus.error =>
          oldWidget.fetchStatus == ModelCatalogFetchStatus.loading
              ? EditorialAiProgressPhase.failed
              : EditorialAiProgressPhase.idle,
        ModelCatalogFetchStatus.idle ||
        ModelCatalogFetchStatus.notSupported ||
        ModelCatalogFetchStatus.stale => EditorialAiProgressPhase.idle,
      };
    }

    // Saving the catalog rebuilds the settings page. The OverlayEntry is
    // outside that subtree and cannot be dirtied during this build.
    if (_isPopoverOpen) {
      final entry = _popoverEntry;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !identical(entry, _popoverEntry)) return;
        if (widget.models.isEmpty) {
          _closePopover();
        } else {
          _rebuildPopover();
        }
      });
    }

    if (widget.openSignal != oldWidget.openSignal &&
        widget.models.isNotEmpty &&
        mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.models.isEmpty) return;
        _openCatalogPresentation(filterByInput: false);
      });
    }
  }

  @override
  void dispose() {
    _closePopover(notify: false);
    widget.controller.removeListener(_onControllerChanged);
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    _popoverScrollCtrl.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {});
    if (_isPopoverOpen) _rebuildPopover();
  }

  void _onFocusChanged() {
    if (!mounted) return;
    if (!_focusNode.hasFocus && _isPopoverOpen) {
      // Allow clicks inside the popover via TapRegion; losing focus externally
      // (e.g. Tab to next input) closes the overlay cleanly.
      _closePopover();
    }
    setState(() {});
  }

  bool _useCompactSheet(BuildContext context) =>
      !DejavuLayoutProfile.of(context).usesMasterDetail;

  List<ModelMatchResult> _currentMatches() {
    final query = _filterByInput ? widget.controller.text : '';
    return ModelCatalogMatcher.filterAndRank(
      models: widget.models,
      query: query,
      currentModel: widget.controller.text,
      includeNonChat: _showNonChat,
    );
  }

  bool _shouldShowCustomRow() {
    final typed = widget.controller.text.trim();
    if (typed.isEmpty) return false;
    return !widget.models.any((m) => m.trim() == typed);
  }

  void _openCatalogPresentation({required bool filterByInput}) {
    if (widget.models.isEmpty) return;
    if (_useCompactSheet(context)) {
      unawaited(_openMobileSheet());
      return;
    }
    _filterByInput = filterByInput;
    _highlightedIndex = 0;
    if (!_focusNode.hasFocus) {
      _focusNode.requestFocus();
    }
    _openPopover();
  }

  void _openPopover() {
    if (_isPopoverOpen) {
      _rebuildPopover();
      return;
    }
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final entry = OverlayEntry(builder: _buildDesktopPopoverOverlay);
    _popoverEntry = entry;
    _ModelPopoverRegistry.register(_dismissFromRegistry);
    _attachParentScrollListener();
    overlay.insert(entry);
    if (mounted) setState(() {});
  }

  void _attachParentScrollListener() {
    _detachParentScrollListener();
    final pos = Scrollable.maybeOf(context)?.position;
    if (pos != null) {
      _parentScrollPosition = pos;
      pos.addListener(_onParentScroll);
    }
  }

  void _detachParentScrollListener() {
    _parentScrollPosition?.removeListener(_onParentScroll);
    _parentScrollPosition = null;
  }

  void _onParentScroll() {
    if (!_isPopoverOpen || !mounted) return;
    final anchorBox =
        _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (anchorBox == null || !anchorBox.hasSize || !anchorBox.attached) {
      _closePopover();
      return;
    }
    final origin = anchorBox.localToGlobal(Offset.zero);
    final mq = MediaQuery.of(context);
    final visibleTop = mq.padding.top;
    final visibleBottom = mq.size.height - mq.viewInsets.bottom;
    if (origin.dy + anchorBox.size.height < visibleTop ||
        origin.dy > visibleBottom) {
      _closePopover();
      return;
    }
    _rebuildPopover();
  }

  void _dismissFromRegistry() {
    _closePopover();
  }

  void _closePopover({bool notify = true}) {
    _detachParentScrollListener();
    final entry = _popoverEntry;
    if (entry == null) return;
    _popoverEntry = null;
    _ModelPopoverRegistry.unregister(_dismissFromRegistry);
    entry.remove();
    if (notify && mounted) setState(() {});
  }

  void _rebuildPopover() {
    _popoverEntry?.markNeedsBuild();
  }

  void _selectModel(String id, {bool closeOverlay = true}) {
    final trimmed = id.trim();
    widget.controller.value = TextEditingValue(
      text: trimmed,
      selection: TextSelection.collapsed(offset: trimmed.length),
    );
    _filterByInput = false;
    _highlightedIndex = 0;
    widget.onModelChanged?.call(trimmed);
    unawaited(HapticFeedback.selectionClick());
    if (closeOverlay) _closePopover();
    if (mounted) setState(() {});
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape && _isPopoverOpen) {
      _closePopover();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.tab && _isPopoverOpen) {
      _closePopover();
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.arrowDown) {
      if (widget.models.isEmpty) return KeyEventResult.ignored;
      if (!_isPopoverOpen && !_useCompactSheet(context)) {
        _filterByInput = false;
        _highlightedIndex = 0;
        _openPopover();
        return KeyEventResult.handled;
      }
      final matches = _currentMatches();
      final totalRows = matches.length + (_shouldShowCustomRow() ? 1 : 0);
      if (totalRows > 0) {
        _highlightedIndex = (_highlightedIndex + 1) % totalRows;
        _rebuildPopover();
        _scrollHighlightedIntoView();
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowUp && _isPopoverOpen) {
      final matches = _currentMatches();
      final totalRows = matches.length + (_shouldShowCustomRow() ? 1 : 0);
      if (totalRows > 0) {
        _highlightedIndex = (_highlightedIndex - 1 + totalRows) % totalRows;
        _rebuildPopover();
        _scrollHighlightedIntoView();
      }
      return KeyEventResult.handled;
    }

    if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        _isPopoverOpen) {
      final matches = _currentMatches();
      if (_highlightedIndex >= 0 && _highlightedIndex < matches.length) {
        _selectModel(matches[_highlightedIndex].id);
      } else {
        final typed = widget.controller.text.trim();
        if (typed.isNotEmpty) {
          _selectModel(typed);
        } else {
          _closePopover();
        }
      }
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  void _scrollHighlightedIntoView() {
    if (!_popoverScrollCtrl.hasClients) return;
    const approxRowHeight = 36.0;
    final targetTop = _highlightedIndex * approxRowHeight;
    final targetBottom = targetTop + approxRowHeight;
    final viewportTop = _popoverScrollCtrl.offset;
    final viewportHeight = _popoverScrollCtrl.position.viewportDimension;
    final viewportBottom = viewportTop + viewportHeight;
    if (targetTop < viewportTop) {
      _popoverScrollCtrl.jumpTo(
        targetTop.clamp(0.0, _popoverScrollCtrl.position.maxScrollExtent),
      );
    } else if (targetBottom > viewportBottom) {
      _popoverScrollCtrl.jumpTo(
        (targetBottom - viewportHeight).clamp(
          0.0,
          _popoverScrollCtrl.position.maxScrollExtent,
        ),
      );
    }
  }

  Future<void> _openMobileSheet() async {
    if (_mobileSheetOpen || !mounted) return;
    _mobileSheetOpen = true;
    var triggerRefreshAfterClose = false;
    try {
      final picked = await showEditorialAdaptiveSheet<String>(
        context: context,
        builder: (sheetCtx, _) => _MobileModelPickerSheet(
          endpoint: widget.endpoint,
          providerId: widget.providerId,
          initialModel: widget.controller.text,
          models: widget.models,
          isLoading: _isLoading,
          initialShowNonChat: _showNonChat,
          onShowNonChatChanged: (v) => _showNonChat = v,
          onRefresh: () =>
              Navigator.of(sheetCtx).pop(_kMobileSheetRefreshSentinel),
        ),
      );
      if (!mounted) return;
      if (picked == _kMobileSheetRefreshSentinel) {
        triggerRefreshAfterClose = true;
      } else if (picked != null) {
        _selectModel(picked, closeOverlay: false);
      }
    } finally {
      _mobileSheetOpen = false;
    }
    if (triggerRefreshAfterClose && mounted) {
      widget.onFetchModels();
    }
  }

  Widget _buildDesktopPopoverOverlay(BuildContext overlayContext) {
    final anchorBox =
        _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (anchorBox == null || !anchorBox.hasSize || !anchorBox.attached) {
      return const SizedBox.shrink();
    }
    final anchorSize = anchorBox.size;
    final anchorOrigin = anchorBox.localToGlobal(Offset.zero);
    final mq = MediaQuery.of(context);
    final viewportHeight = mq.size.height - mq.viewInsets.bottom;
    final spaceBelow = viewportHeight - (anchorOrigin.dy + anchorSize.height);
    final spaceAbove = anchorOrigin.dy - mq.padding.top;
    final openAbove = spaceBelow < 190 && spaceAbove > spaceBelow;
    final rawSpace = math.max(
      0.0,
      (openAbove ? spaceAbove : spaceBelow) - 14.0,
    );
    final availableHeight = rawSpace <= 96.0
        ? rawSpace
        : math.min(300.0, rawSpace);
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final matches = _currentMatches();
    final showCustom = _shouldShowCustomRow();
    final totalRows = matches.length + (showCustom ? 1 : 0);
    if (_highlightedIndex >= totalRows) {
      _highlightedIndex = math.max(0, totalRows - 1);
    }
    final nonChatCount = ModelCatalogMatcher.countNonChat(widget.models);
    final chatCount = widget.models.length - nonChatCount;
    final query = _filterByInput ? widget.controller.text.trim() : '';

    return Positioned.fill(
      child: Stack(
        children: <Widget>[
          CompositedTransformFollower(
            link: _layerLink,
            showWhenUnlinked: false,
            targetAnchor: openAbove ? Alignment.topLeft : Alignment.bottomLeft,
            followerAnchor: openAbove
                ? Alignment.bottomLeft
                : Alignment.topLeft,
            offset: Offset(0, openAbove ? -6 : 6),
            child: ExcludeFocus(
              child: TapRegion(
                groupId: _tapRegionGroupId,
                onTapOutside: (_) => _closePopover(),
                child: Material(
                  type: MaterialType.transparency,
                  child: SizedBox(
                    width: anchorSize.width,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: availableHeight),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rMd,
                        ),
                        child: DecoratedBox(
                          key: const Key('settings_model_popover'),
                          decoration: BoxDecoration(
                            color: tokens.bgSurface,
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rMd,
                            ),
                            border: Border.all(
                              color: tokens.isDark
                                  ? tokens.borderStrong
                                  : tokens.borderSubtle,
                            ),
                            boxShadow: <BoxShadow>[
                              BoxShadow(
                                color: tokens.floatingShadowColor,
                                blurRadius: tokens.isDark ? 24 : 18,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Stack(
                            children: <Widget>[
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  // Compact header bar
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: tokens.bgCanvas,
                                      border: Border(
                                        bottom: BorderSide(
                                          color: tokens.borderSubtle,
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      children: <Widget>[
                                        Expanded(
                                          child: Text(
                                            query.isNotEmpty
                                                ? '匹配 ${matches.length} / ${_showNonChat ? widget.models.length : chatCount} 项'
                                                : '可用对话模型 · $chatCount 项',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: type.metaMono.copyWith(
                                              fontSize: 11,
                                              color: tokens.inkMuted,
                                            ),
                                          ),
                                        ),
                                        if (widget.endpoint != null &&
                                            !isLocalFreeEndpoint(
                                              widget.endpoint!,
                                              providerId: widget.providerId,
                                            ))
                                          const Expanded(
                                            flex: 2,
                                            child: Align(
                                              alignment: Alignment.centerRight,
                                              child: CatalogAction(
                                                header: true,
                                              ),
                                            ),
                                          ),
                                        if (anchorSize.width >=
                                            (widget.endpoint == null
                                                ? 320
                                                : 590)) ...<Widget>[
                                          const SizedBox(width: 8),
                                          const KeyCapBadge('↑↓'),
                                          const SizedBox(width: 4),
                                          const KeyCapBadge('Enter'),
                                          const SizedBox(width: 4),
                                          const KeyCapBadge('Esc'),
                                        ],
                                      ],
                                    ),
                                  ),
                                  // Ranked model list
                                  Flexible(
                                    child: matches.isEmpty && !showCustom
                                        ? Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 14,
                                            ),
                                            child: Text(
                                              '暂无匹配模型',
                                              textAlign: TextAlign.center,
                                              style: type.uiLabel.copyWith(
                                                fontSize: 12,
                                                color: tokens.inkMuted,
                                              ),
                                            ),
                                          )
                                        : ListView.builder(
                                            controller: _popoverScrollCtrl,
                                            primary: false,
                                            shrinkWrap: true,
                                            padding: const EdgeInsets.all(4),
                                            itemCount:
                                                matches.length +
                                                (showCustom ? 1 : 0) +
                                                (matches.isEmpty && showCustom
                                                    ? 1
                                                    : 0),
                                            itemBuilder: (ctx, index) {
                                              if (matches.isEmpty &&
                                                  showCustom) {
                                                if (index == 0) {
                                                  return Padding(
                                                    padding:
                                                        const EdgeInsets.fromLTRB(
                                                          10,
                                                          10,
                                                          10,
                                                          6,
                                                        ),
                                                    child: Text(
                                                      '目录中未找到与 “${widget.controller.text.trim()}” 匹配的模型',
                                                      textAlign:
                                                          TextAlign.center,
                                                      style: type.uiLabel
                                                          .copyWith(
                                                            fontSize: 12,
                                                            color:
                                                                tokens.inkMuted,
                                                          ),
                                                    ),
                                                  );
                                                }
                                                return _buildCustomOptionRow(
                                                  tokens: tokens,
                                                  type: type,
                                                  typed: widget.controller.text
                                                      .trim(),
                                                  highlighted:
                                                      _highlightedIndex == 0,
                                                  onTap: () => _selectModel(
                                                    widget.controller.text
                                                        .trim(),
                                                  ),
                                                );
                                              }
                                              if (index < matches.length) {
                                                final item = matches[index];
                                                return _ModelOptionRow(
                                                  endpoint: widget.endpoint,
                                                  providerId: widget.providerId,
                                                  item: item,
                                                  selected:
                                                      item.id ==
                                                      widget.controller.text
                                                          .trim(),
                                                  highlighted:
                                                      index ==
                                                      _highlightedIndex,
                                                  onTap: () =>
                                                      _selectModel(item.id),
                                                );
                                              }
                                              return _buildCustomOptionRow(
                                                tokens: tokens,
                                                type: type,
                                                typed: widget.controller.text
                                                    .trim(),
                                                highlighted:
                                                    _highlightedIndex ==
                                                    matches.length,
                                                onTap: () => _selectModel(
                                                  widget.controller.text.trim(),
                                                ),
                                              );
                                            },
                                          ),
                                  ),
                                  // Compact footer bar
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: tokens.bgCanvas,
                                      border: Border(
                                        top: BorderSide(
                                          color: tokens.borderSubtle,
                                        ),
                                      ),
                                    ),
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: <Widget>[
                                        if (nonChatCount > 0)
                                          InkWell(
                                            key: const Key(
                                              'settings_model_toggle_nonchat',
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              DejavuThemeTokens.rXs,
                                            ),
                                            onTap: () {
                                              setState(
                                                () => _showNonChat =
                                                    !_showNonChat,
                                              );
                                              _rebuildPopover();
                                            },
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 3,
                                                    vertical: 2,
                                                  ),
                                              child: Text(
                                                _showNonChat
                                                    ? '隐藏非对话模型'
                                                    : '显示 $nonChatCount 个嵌入/语音模型',
                                                style: type.uiLabel.copyWith(
                                                  fontSize: 11,
                                                  color: tokens.inkSecondary,
                                                  decoration:
                                                      TextDecoration.underline,
                                                  decorationColor:
                                                      tokens.borderStrong,
                                                ),
                                              ),
                                            ),
                                          )
                                        else
                                          const SizedBox.shrink(),
                                        Text(
                                          '可随时手填任意自定义 ID',
                                          style: type.metaMono.copyWith(
                                            fontSize: 10.5,
                                            color: tokens.inkMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              if (tokens.isDark)
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  top: 0,
                                  height: 1,
                                  child: IgnorePointer(
                                    child: ColoredBox(
                                      color: tokens.floatingTopHighlight,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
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

  Widget _buildStatusBadge(DejavuThemeTokens tokens, DejavuTypography type) {
    final nonChatCount = ModelCatalogMatcher.countNonChat(widget.models);
    final chatCount = widget.models.length - nonChatCount;
    final typed = widget.controller.text.trim();

    switch (widget.fetchStatus) {
      case ModelCatalogFetchStatus.loading:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            EditorialBreathingDot(color: tokens.accentAi, size: 6),
            const SizedBox(width: 5),
            Text(
              '正在拉取模型…',
              key: const Key('settings_model_status'),
              style: type.metaMono.copyWith(
                fontSize: 11,
                color: tokens.accentAi,
              ),
            ),
          ],
        );
      case ModelCatalogFetchStatus.notSupported:
        return Text(
          '端点未开放 /models · 支持手动填写',
          key: const Key('settings_model_status'),
          style: type.metaMono.copyWith(
            fontSize: 11,
            color: tokens.semanticWarning,
          ),
        );
      case ModelCatalogFetchStatus.stale:
        return Text(
          '地址已变更 · 请重新拉取',
          key: const Key('settings_model_status'),
          style: type.metaMono.copyWith(
            fontSize: 11,
            color: tokens.semanticWarning,
          ),
        );
      case ModelCatalogFetchStatus.error:
        return Text(
          widget.errorMessage ?? '拉取失败（可手动填写）',
          key: const Key('settings_model_status'),
          style: type.metaMono.copyWith(
            fontSize: 11,
            color: tokens.semanticDanger,
          ),
        );
      case ModelCatalogFetchStatus.ready:
        if (widget.models.isEmpty) {
          return Text(
            '端点未返回模型 · 支持手动填写',
            key: const Key('settings_model_status'),
            style: type.metaMono.copyWith(
              fontSize: 11,
              color: tokens.semanticWarning,
            ),
          );
        }
        final isCustom =
            typed.isNotEmpty && !widget.models.any((m) => m.trim() == typed);
        final filteredNote = nonChatCount > 0 ? '（已滤 $nonChatCount 非对话）' : '';
        return Text.rich(
          key: const Key('settings_model_status'),
          TextSpan(
            style: type.metaMono.copyWith(
              fontSize: 11,
              color: tokens.semanticPositive,
            ),
            children: <InlineSpan>[
              TextSpan(text: '已同步 $chatCount 模型$filteredNote'),
              if (isCustom)
                TextSpan(
                  text: ' · 自定义ID',
                  style: TextStyle(
                    color: tokens.accentPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        );
      case ModelCatalogFetchStatus.idle:
        return Text(
          '支持手动填写或拉取目录',
          key: const Key('settings_model_status'),
          style: type.metaMono.copyWith(fontSize: 11, color: tokens.inkMuted),
        );
    }
  }

  Widget _buildFetchButton({
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required bool inlineSplit,
    required bool showCountPill,
  }) {
    final hasModels = widget.models.isNotEmpty;
    final nonChatCount = ModelCatalogMatcher.countNonChat(widget.models);
    final chatCount = widget.models.length - nonChatCount;
    final fgColor = _isLoading
        ? tokens.inkMuted
        : (hasModels ? tokens.accentAi : tokens.inkPrimary);
    final label = _isLoading ? '拉取中' : (hasModels ? '刷新' : '拉取模型');

    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: inlineSplit ? 10 : 12,
        vertical: inlineSplit ? 0 : 9,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(FLucideIcons.refreshCw, size: 13, color: fgColor),
          const SizedBox(width: 5),
          Text(
            label,
            style: type.uiLabel.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: fgColor,
            ),
          ),
          if (showCountPill && hasModels && !_isLoading) ...<Widget>[
            const SizedBox(width: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: tokens.accentAiSoft,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              ),
              child: Text(
                '$chatCount',
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.accentAi,
                ),
              ),
            ),
          ],
        ],
      ),
    );

    if (inlineSplit) {
      return Semantics(
        button: true,
        enabled: !_isLoading,
        label: hasModels ? '刷新模型列表' : '拉取模型',
        child: Material(
          color: tokens.bgSurface,
          child: InkWell(
            key: const Key('settings_list_models'),
            canRequestFocus: false,
            onTap: _isLoading ? null : widget.onFetchModels,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Center(child: content),
            ),
          ),
        ),
      );
    }

    return Semantics(
      button: true,
      enabled: !_isLoading,
      label: hasModels ? '刷新模型列表' : '拉取模型',
      child: Material(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        child: InkWell(
          key: const Key('settings_list_models'),
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          onTap: _isLoading ? null : widget.onFetchModels,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(
                color: hasModels ? tokens.accentAiBorder : tokens.borderSubtle,
              ),
            ),
            child: content,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final hasModels = widget.models.isNotEmpty;
    final hasText = widget.controller.text.isNotEmpty;
    final isFocused = _focusNode.hasFocus || _isPopoverOpen;
    final iconHitExtent = _useCompactSheet(context) ? 40.0 : 32.0;

    return TapRegion(
      groupId: _tapRegionGroupId,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // On ultra-narrow / large-text viewports (e.g. 320dp + 1.5x), stack
          // the fetch button cleanly below the input so typing never cramps.
          final stackFetchBelow =
              constraints.maxWidth < (290 * textScale).clamp(270, 360);
          final showCountPill = constraints.maxWidth >= 340 * textScale;

          final inputRow = Row(
            children: <Widget>[
              Expanded(
                child: Theme(
                  data: DejavuThemeFactory.studioEditorTheme(context),
                  child: TextField(
                    key: const Key('settings_model'),
                    groupId: _tapRegionGroupId,
                    controller: widget.controller,
                    focusNode: _focusNode,
                    autocorrect: false,
                    enableSuggestions: false,
                    style: type.metaMono.copyWith(
                      fontSize: 13,
                      color: tokens.inkPrimary,
                    ),
                    onTap: () {
                      if (hasModels &&
                          !_useCompactSheet(context) &&
                          !_isPopoverOpen) {
                        _filterByInput = false;
                        _highlightedIndex = 0;
                        _openPopover();
                      }
                    },
                    onChanged: (value) {
                      _filterByInput = true;
                      _highlightedIndex = 0;
                      widget.onModelChanged?.call(value);
                      if (hasModels && !_useCompactSheet(context)) {
                        if (!_isPopoverOpen) {
                          _openPopover();
                        } else {
                          _rebuildPopover();
                        }
                      }
                    },
                    decoration: InputDecoration(
                      hintText: '例如 gpt-6.1-terra / deepseek-chat',
                      hintStyle: type.uiLabel.copyWith(
                        fontSize: 12.5,
                        color: tokens.inkMuted,
                      ),
                      isDense: true,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 10,
                      ),
                    ),
                  ),
                ),
              ),
              if (hasText)
                Tooltip(
                  message: '清空模型名',
                  child: InkWell(
                    key: const Key('settings_model_clear'),
                    canRequestFocus: false,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    onTap: () {
                      widget.controller.clear();
                      _filterByInput = true;
                      _highlightedIndex = 0;
                      widget.onModelChanged?.call('');
                      if (hasModels && !_useCompactSheet(context)) {
                        _focusNode.requestFocus();
                        _openPopover();
                      }
                      setState(() {});
                    },
                    child: SizedBox(
                      width: iconHitExtent,
                      height: iconHitExtent,
                      child: Center(
                        child: Icon(
                          FLucideIcons.x,
                          size: 14,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                  ),
                ),
              if (hasModels)
                Tooltip(
                  message: _isPopoverOpen ? '收起模型目录' : '展开模型目录',
                  child: InkWell(
                    key: const Key('settings_model_dropdown'),
                    canRequestFocus: false,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    onTap: () {
                      if (_useCompactSheet(context)) {
                        unawaited(_openMobileSheet());
                      } else if (_isPopoverOpen) {
                        _closePopover();
                      } else {
                        _openCatalogPresentation(filterByInput: false);
                      }
                    },
                    child: SizedBox(
                      width: iconHitExtent,
                      height: iconHitExtent,
                      child: Center(
                        child: Icon(
                          _isPopoverOpen
                              ? FLucideIcons.chevronUp
                              : FLucideIcons.chevronDown,
                          size: 15,
                          color: _isPopoverOpen
                              ? tokens.accentAi
                              : tokens.inkSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 2),
            ],
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 3,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    '模型名',
                    style: type.uiLabel.copyWith(
                      fontSize: 12,
                      color: tokens.inkSecondary,
                    ),
                  ),
                  _buildStatusBadge(tokens, type),
                ],
              ),
              const SizedBox(height: 5),
              CompositedTransformTarget(
                link: _layerLink,
                child: ClipRRect(
                  key: _anchorKey,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  child: Stack(
                    children: <Widget>[
                      ColoredBox(
                        color: tokens.bgSubtle,
                        child: stackFetchBelow
                            ? inputRow
                            : IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: <Widget>[
                                    Expanded(child: inputRow),
                                    VerticalDivider(
                                      width: 1,
                                      thickness: 1,
                                      indent: 6,
                                      endIndent: 6,
                                      color: tokens.borderSubtle,
                                    ),
                                    _buildFetchButton(
                                      tokens: tokens,
                                      type: type,
                                      inlineSplit: true,
                                      showCountPill: showCountPill,
                                    ),
                                  ],
                                ),
                              ),
                      ),
                      Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rSm,
                              ),
                              border: Border.all(
                                color: isFocused
                                    ? tokens.accentAi
                                    : tokens.borderSubtle,
                                width: isFocused ? 1.3 : 1.0,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 2,
                        child: EditorialAiHairline(phase: _hairlinePhase),
                      ),
                    ],
                  ),
                ),
              ),
              if (stackFetchBelow) ...<Widget>[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: _buildFetchButton(
                    tokens: tokens,
                    type: type,
                    inlineSplit: false,
                    showCountPill: true,
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Renders a single model option row with `accentAi` matched-span highlighting,
/// muted `vendor/` prefix, selected left spine, and optional non-chat badge.
class _ModelOptionRow extends StatelessWidget {
  const _ModelOptionRow({
    required this.item,
    required this.selected,
    required this.highlighted,
    required this.onTap,
    this.minHeight = 34,
    this.endpoint,
    this.providerId,
  });

  final ModelMatchResult item;
  final String? endpoint, providerId;
  final bool selected;
  final bool highlighted;
  final VoidCallback onTap;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);

    final bg = selected
        ? tokens.accentAiSoft
        : (highlighted ? tokens.bgSubtle : Colors.transparent);

    if (endpoint == null ||
        isLocalFreeEndpoint(endpoint!, providerId: providerId)) {
      return _row(context, null, bg);
    }
    return Consumer(
      builder: (context, ref, _) => _row(
        context,
        ref
                .watch(appSettingsProvider)
                .pricingFor(endpoint!, item.id, providerId: providerId) ??
            ref
                .watch(modelPricePreviewProvider)
                .asData
                ?.value
                ?.match(
                  baseUrl: endpoint!,
                  modelId: item.id,
                  providerId: providerId,
                ),
        bg,
      ),
    );
  }

  Widget _row(BuildContext context, ModelPricing? price, Color bg) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Stack(
            children: <Widget>[
              if (selected)
                Positioned(
                  left: 0,
                  top: 5,
                  bottom: 5,
                  width: 2.5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.accentAi,
                      borderRadius: const BorderRadius.horizontal(
                        right: Radius.circular(2),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text.rich(
                        _buildHighlightedModelSpan(
                          id: item.id,
                          ranges: item.highlightRanges,
                          tokens: tokens,
                          baseStyle: type.metaMono.copyWith(
                            fontSize: 12.2,
                            color: tokens.inkPrimary,
                          ),
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (price != null)
                      Flexible(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Wrap(
                            spacing: 4,
                            alignment: WrapAlignment.end,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                key: ValueKey('price_dot_${item.id}'),
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: pricingColor(tokens, price),
                                ),
                              ),
                              Text(
                                '${price.currency.formatAmount(price.inputPerMillion)} / ${price.currency.formatAmount(price.outputPerMillion)}',
                                style: type.metaMono.copyWith(
                                  fontSize: 11,
                                  color: tokens.semanticPositive,
                                ),
                              ),
                              Text(
                                '/1M',
                                style: type.metaMono.copyWith(
                                  fontSize: 10,
                                  color: tokens.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (item.isNonChat) ...<Widget>[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rXs,
                          ),
                          border: Border.all(
                            color: tokens.semanticWarningBorder,
                          ),
                        ),
                        child: Text(
                          '非对话',
                          style: type.uiLabel.copyWith(
                            fontSize: 10,
                            color: tokens.semanticWarning,
                          ),
                        ),
                      ),
                    ],
                    if (selected) ...<Widget>[
                      const SizedBox(width: 6),
                      Icon(
                        FLucideIcons.check,
                        size: 13,
                        color: tokens.accentAi,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _buildCustomOptionRow({
  required DejavuThemeTokens tokens,
  required DejavuTypography type,
  required String typed,
  required bool highlighted,
  required VoidCallback onTap,
  bool showKeyCap = true,
  double minHeight = 36,
}) => Container(
  margin: const EdgeInsets.only(top: 4),
  padding: const EdgeInsets.only(top: 4),
  decoration: BoxDecoration(
    border: Border(top: BorderSide(color: tokens.borderSubtle)),
  ),
  child: Material(
    color: highlighted ? tokens.bgSubtle : Colors.transparent,
    borderRadius: BorderRadius.circular(6),
    child: InkWell(
      key: const Key('settings_model_use_custom'),
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text.rich(
                  TextSpan(
                    style: type.uiLabel.copyWith(
                      fontSize: 12,
                      color: tokens.inkSecondary,
                    ),
                    children: <InlineSpan>[
                      const TextSpan(text: '使用自定义模型名 '),
                      TextSpan(
                        text: typed,
                        style: type.metaMono.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: tokens.accentAi,
                        ),
                      ),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (showKeyCap) ...<Widget>[
                const SizedBox(width: 8),
                const KeyCapBadge('Enter'),
              ],
            ],
          ),
        ),
      ),
    ),
  ),
);

TextSpan _buildHighlightedModelSpan({
  required String id,
  required List<ModelHighlightRange> ranges,
  required DejavuThemeTokens tokens,
  required TextStyle baseStyle,
}) {
  final slash = id.indexOf('/');
  final mutedStyle = baseStyle.copyWith(color: tokens.inkMuted);
  final hlStyle = baseStyle.copyWith(
    color: tokens.accentAi,
    fontWeight: FontWeight.w700,
    backgroundColor: tokens.accentAiSoft,
  );

  final children = <InlineSpan>[];
  void appendSlice(int start, int end, {required bool highlighted}) {
    if (start >= end) return;
    if (highlighted) {
      children.add(TextSpan(text: id.substring(start, end), style: hlStyle));
      return;
    }
    if (slash > 0 && start <= slash) {
      if (end <= slash + 1) {
        children.add(
          TextSpan(text: id.substring(start, end), style: mutedStyle),
        );
      } else {
        children.add(
          TextSpan(text: id.substring(start, slash + 1), style: mutedStyle),
        );
        children.add(TextSpan(text: id.substring(slash + 1, end)));
      }
      return;
    }
    children.add(TextSpan(text: id.substring(start, end)));
  }

  var cursor = 0;
  for (final r in ranges) {
    appendSlice(cursor, r.start, highlighted: false);
    appendSlice(r.start, r.end, highlighted: true);
    cursor = r.end;
  }
  appendSlice(cursor, id.length, highlighted: false);

  return TextSpan(style: baseStyle, children: children);
}

/// Mobile adaptive bottom sheet (`Compact < 760px`) with keyboard-safe sticky
/// search input, generous 44dp touch targets, and non-chat filter toggle.
class _MobileModelPickerSheet extends StatefulWidget {
  const _MobileModelPickerSheet({
    required this.initialModel,
    this.endpoint,
    this.providerId,
    required this.models,
    required this.isLoading,
    required this.initialShowNonChat,
    required this.onShowNonChatChanged,
    required this.onRefresh,
  });

  final String initialModel;
  final String? endpoint, providerId;
  final List<String> models;
  final bool isLoading;
  final bool initialShowNonChat;
  final ValueChanged<bool> onShowNonChatChanged;
  final VoidCallback onRefresh;

  @override
  State<_MobileModelPickerSheet> createState() =>
      _MobileModelPickerSheetState();
}

class _MobileModelPickerSheetState extends State<_MobileModelPickerSheet> {
  late final TextEditingController _searchCtrl;
  late bool _showNonChat;

  @override
  void initState() {
    super.initState();
    _searchCtrl = TextEditingController();
    _showNonChat = widget.initialShowNonChat;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final mq = MediaQuery.of(context);
    final bottomInset = mq.viewInsets.bottom;
    final nonChatCount = ModelCatalogMatcher.countNonChat(widget.models);
    final chatCount = widget.models.length - nonChatCount;
    final query = _searchCtrl.text.trim();
    final matches = ModelCatalogMatcher.filterAndRank(
      models: widget.models,
      query: query,
      currentModel: widget.initialModel,
      includeNonChat: _showNonChat,
    );
    final showCustom =
        query.isNotEmpty && !widget.models.any((m) => m.trim() == query);

    final sheetMaxHeight = math.max(
      260.0,
      (mq.size.height - bottomInset) * 0.78,
    );
    final listMaxHeight = math.max(120.0, sheetMaxHeight - 144.0);

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: sheetMaxHeight),
        child: EditorialSheetContainer(
          key: const Key('settings_model_mobile_sheet'),
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Sticky search header
              Stack(
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 4, 8, 10),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: tokens.borderSubtle),
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          FLucideIcons.search,
                          size: 15,
                          color: tokens.inkMuted,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Theme(
                            data: DejavuThemeFactory.studioEditorTheme(context),
                            child: TextField(
                              key: const Key('settings_model_sheet_search'),
                              controller: _searchCtrl,
                              autofocus: true,
                              autocorrect: false,
                              enableSuggestions: false,
                              style: type.metaMono.copyWith(
                                fontSize: 13.5,
                                color: tokens.inkPrimary,
                              ),
                              onChanged: (_) => setState(() {}),
                              onSubmitted: (val) {
                                final t = val.trim();
                                if (matches.isNotEmpty) {
                                  Navigator.of(context).pop(matches.first.id);
                                } else if (t.isNotEmpty) {
                                  Navigator.of(context).pop(t);
                                }
                              },
                              decoration: InputDecoration(
                                hintText: '筛选 $chatCount 个模型，或输入自定义 ID…',
                                hintStyle: type.uiLabel.copyWith(
                                  fontSize: 12.5,
                                  color: tokens.inkMuted,
                                ),
                                isDense: true,
                                border: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (_searchCtrl.text.isNotEmpty)
                          IconButton(
                            tooltip: '清空筛选',
                            visualDensity: VisualDensity.compact,
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() {});
                            },
                            icon: Icon(
                              FLucideIcons.x,
                              size: 15,
                              color: tokens.inkMuted,
                            ),
                          ),
                        IconButton(
                          tooltip: '重新拉取模型',
                          visualDensity: VisualDensity.compact,
                          onPressed: widget.isLoading ? null : widget.onRefresh,
                          icon: Icon(
                            FLucideIcons.refreshCw,
                            size: 15,
                            color: tokens.accentAi,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 2,
                    child: EditorialAiHairline(
                      phase: widget.isLoading
                          ? EditorialAiProgressPhase.tooling
                          : EditorialAiProgressPhase.idle,
                    ),
                  ),
                ],
              ),
              if (widget.endpoint != null &&
                  !isLocalFreeEndpoint(
                    widget.endpoint!,
                    providerId: widget.providerId,
                  ))
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: CatalogAction(header: true),
                ),
              // Scrollable options (explicit maxHeight keeps Column bounded
              // inside EditorialSheetContainer's min-size Column).
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: listMaxHeight),
                  child: ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(6),
                    itemCount:
                        matches.length +
                        (showCustom ? 1 : 0) +
                        (matches.isEmpty && !showCustom ? 1 : 0),
                    itemBuilder: (ctx, index) {
                      if (matches.isEmpty && !showCustom) {
                        return Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(
                            '暂无可用模型',
                            textAlign: TextAlign.center,
                            style: type.uiLabel.copyWith(
                              color: tokens.inkMuted,
                            ),
                          ),
                        );
                      }
                      if (index < matches.length) {
                        final item = matches[index];
                        return _ModelOptionRow(
                          endpoint: widget.endpoint,
                          providerId: widget.providerId,
                          item: item,
                          selected: item.id == widget.initialModel.trim(),
                          highlighted: false,
                          minHeight: 44,
                          onTap: () => Navigator.of(context).pop(item.id),
                        );
                      }
                      return _buildCustomOptionRow(
                        tokens: tokens,
                        type: type,
                        typed: query,
                        highlighted: false,
                        showKeyCap: false,
                        minHeight: 44,
                        onTap: () => Navigator.of(context).pop(query),
                      );
                    },
                  ),
                ),
              ),
              // Footer
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: tokens.bgCanvas,
                  border: Border(top: BorderSide(color: tokens.borderSubtle)),
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    if (nonChatCount > 0)
                      InkWell(
                        key: const Key('settings_model_toggle_nonchat'),
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rXs,
                        ),
                        onTap: () {
                          setState(() => _showNonChat = !_showNonChat);
                          widget.onShowNonChatChanged(_showNonChat);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                          child: Text(
                            _showNonChat
                                ? '隐藏非对话模型'
                                : '显示 $nonChatCount 个嵌入/语音模型',
                            style: type.uiLabel.copyWith(
                              fontSize: 12,
                              color: tokens.inkSecondary,
                              decoration: TextDecoration.underline,
                              decorationColor: tokens.borderStrong,
                            ),
                          ),
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          '共 $chatCount 个对话模型',
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ),
                    InkWell(
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      onTap: () => Navigator.of(context).pop(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 6,
                        ),
                        child: Text(
                          '关闭',
                          style: type.uiLabel.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkSecondary,
                          ),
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
    );
  }
}
