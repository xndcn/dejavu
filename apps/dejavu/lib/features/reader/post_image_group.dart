import 'dart:math' as math;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/forum_image_store.dart';
import 'content_view.dart' show ContentImageWidgetBuilder;
import 'post_image.dart';
import 'post_image_layout.dart';
import 'post_image_menu.dart';
import 'image_reading_widgets.dart';
import '../../core/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef PostImageRunItem = ({ImageBlock block, String heroTag});

enum _ImageGroupDisplayMode { foldedPlate, unfoldedPlate, expandedColumn }

/// Renders a consecutive run of [ImageBlock]s (length >= 2) using the A+B
/// hybrid contact-sheet algorithm:
///
/// - Ultra-tall (`h / w > 2.1`) and ultra-wide (`w / h > 2.4`) images are
///   separated into standalone full-width blocks while strictly preserving
///   original posting order.
/// - Adjacent regular images (2+) form a contact-sheet plate (3-up closed-form
///   asymmetric solver; 2/4/5/6/7/8/9+ Knuth-Plass DP justified rows) with a
///   persistent editorial header bar pinned at the top of the group.
/// - Groups exceeding 9 images fold at the 9th tile with a `+N` darkroom
///   overlay that unfolds in-place into full justified rows when tapped.
/// - Subscribes to [ForumImageStore] transfers so asynchronous dimension
///   updates re-segment and re-layout immediately while preserving viewport
///   scroll anchoring above the viewport via [ImageReflowAnchorHost].
class PostImageRun extends StatefulWidget {
  const PostImageRun({
    required this.items,
    required this.postId,
    required this.onOpenImage,
    required this.dimImagesInDarkMode,
    required this.mergeConsecutiveImages,
    super.key,
    this.imageEnvironment,
    this.imageWidgetBuilder,
    this.imageFloor,
  }) : assert(items.length >= 2);

  final List<PostImageRunItem> items;
  final String postId;
  final void Function(String heroTag, ImageBlock block) onOpenImage;
  final bool dimImagesInDarkMode;
  final bool mergeConsecutiveImages;
  final ReaderImageEnvironment? imageEnvironment;
  final ContentImageWidgetBuilder? imageWidgetBuilder;
  final ImageFloorActions? imageFloor;

  @override
  State<PostImageRun> createState() => _PostImageRunState();
}

class _PostImageRunState extends State<PostImageRun> {
  final _rootKey = GlobalKey();
  final _endKey = GlobalKey();
  final _listeners =
      <({ValueListenable<ImageTransfer> listenable, VoidCallback callback})>[];
  late List<ForumImageSource> _sources;
  late List<double?> _ratios;
  ScrollPosition? _position;

  /// Session-scoped display mode overrides keyed by segment start heroTag.
  /// Survives re-layout and dimension updates for the lifetime of this run.
  final Map<String, _ImageGroupDisplayMode> _groupModes =
      <String, _ImageGroupDisplayMode>{};

  @override
  void initState() {
    super.initState();
    _bindSources();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position = position;
    }
  }

  @override
  void didUpdateWidget(PostImageRun oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mergeConsecutiveImages != widget.mergeConsecutiveImages) {
      final bucket = PageStorage.maybeOf(context);
      if (bucket != null) {
        for (final key in _groupModes.keys) {
          bucket.writeState(
            context,
            null,
            identifier: 'post_image_group_mode_$key',
          );
        }
      }
      _groupModes.clear();
    }
    if (!_sameSources(oldWidget) ||
        oldWidget.imageEnvironment?.store != widget.imageEnvironment?.store ||
        oldWidget.imageEnvironment?.referer !=
            widget.imageEnvironment?.referer) {
      _unbindSources();
      if (oldWidget.postId != widget.postId ||
          oldWidget.items.first.heroTag != widget.items.first.heroTag) {
        _groupModes.clear();
      }
      _bindSources();
    }
  }

  @override
  void dispose() {
    _unbindSources();
    super.dispose();
  }

  bool _sameSources(PostImageRun oldWidget) {
    if (oldWidget.items.length != widget.items.length) return false;
    for (var i = 0; i < widget.items.length; i++) {
      if (oldWidget.items[i].block != widget.items[i].block ||
          oldWidget.items[i].heroTag != widget.items[i].heroTag) {
        return false;
      }
    }
    return true;
  }

  void _bindSources() {
    final env = widget.imageEnvironment;
    final store = env?.store;
    _sources = <ForumImageSource>[
      for (final item in widget.items)
        ForumImageSource(
          item.block.url,
          thumbUrl: item.block.thumbUrl,
          referer: env?.referer,
        ),
    ];
    _ratios = List<double?>.generate(
      widget.items.length,
      (i) => _resolveRatio(i),
    );
    if (store == null) return;
    for (var i = 0; i < _sources.length; i++) {
      final source = _sources[i];
      store.register(source);
      final fullListenable = store.watch(source.fullUrl);
      void onFullChanged() {
        if (!fullListenable.value.pending) _handleTransferChanged(i);
      }

      fullListenable.addListener(onFullChanged);
      _listeners.add((listenable: fullListenable, callback: onFullChanged));

      final thumbUrl = store.thumbnailUrl(source);
      if (thumbUrl != null) {
        final thumbListenable = store.watch(thumbUrl);
        void onThumbChanged() {
          if (!thumbListenable.value.pending) _handleTransferChanged(i);
        }

        thumbListenable.addListener(onThumbChanged);
        _listeners.add((listenable: thumbListenable, callback: onThumbChanged));
      }
    }
  }

  void _unbindSources() {
    for (final entry in _listeners) {
      entry.listenable.removeListener(entry.callback);
    }
    _listeners.clear();
  }

  double? _resolveRatio(int index) {
    final store = widget.imageEnvironment?.store;
    final source = _sources[index];
    if (store != null) {
      final fullInfo = store.watch(source.fullUrl).value.image?.info;
      if (fullInfo != null &&
          fullInfo.dimensions.width > 0 &&
          fullInfo.dimensions.height > 0) {
        return fullInfo.dimensions.width / fullInfo.dimensions.height;
      }
      final thumbUrl = store.thumbnailUrl(source);
      final thumbInfo = thumbUrl == null
          ? null
          : store.watch(thumbUrl).value.image?.info;
      if (thumbInfo != null &&
          thumbInfo.dimensions.width > 0 &&
          thumbInfo.dimensions.height > 0) {
        return thumbInfo.dimensions.width / thumbInfo.dimensions.height;
      }
      final remembered = store.imageInfo(source);
      if (remembered != null &&
          remembered.dimensions.width > 0 &&
          remembered.dimensions.height > 0) {
        return remembered.dimensions.width / remembered.dimensions.height;
      }
    }
    final block = widget.items[index].block;
    final w = block.width;
    final h = block.height;
    if (w != null && h != null && w > 0 && h > 0) {
      return w / h;
    }
    return null;
  }

  void _handleTransferChanged(int index) {
    if (!mounted || index < 0 || index >= _ratios.length) return;
    final nextRatio = _resolveRatio(index);
    final prevRatio = _ratios[index];
    final changed =
        (prevRatio == null) != (nextRatio == null) ||
        (prevRatio != null &&
            nextRatio != null &&
            (prevRatio - nextRatio).abs() > 0.001);
    if (!changed) return;
    _preserveAboveViewport();
    setState(() {
      _ratios[index] = nextRatio;
    });
  }

  void _preserveAboveViewport() {
    final position = _position;
    final rootBox = _rootKey.currentContext?.findRenderObject();
    final endBox = _endKey.currentContext?.findRenderObject();
    if (position == null ||
        rootBox is! RenderBox ||
        endBox is! RenderBox ||
        !rootBox.hasSize ||
        !endBox.hasSize) {
      return;
    }
    final viewport = RenderAbstractViewport.maybeOf(rootBox);
    if (viewport == null) return;
    final before = endBox.localToGlobal(Offset.zero, ancestor: viewport).dy;
    if (before > 0) return;

    for (
      RenderObject? parent = endBox.parent;
      parent != null && parent != viewport;
      parent = parent.parent
    ) {
      if (parent case final ImageReflowAnchorHost host) {
        host.preserveImageAnchor(endBox);
        return;
      }
    }

    final pixels = position.pixels;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !endBox.attached || !position.hasContentDimensions) {
        return;
      }
      final after = endBox.localToGlobal(Offset.zero, ancestor: viewport).dy;
      final delta = after - before + position.pixels - pixels;
      if (delta.abs() > .01) {
        position.jumpTo(
          (position.pixels + delta).clamp(
            position.minScrollExtent,
            position.maxScrollExtent,
          ),
        );
      }
    });
  }

  _ImageGroupDisplayMode _defaultModeFor(int groupLength) {
    if (!widget.mergeConsecutiveImages) {
      return _ImageGroupDisplayMode.expandedColumn;
    }
    return groupLength > kMaxFoldedGroupItems
        ? _ImageGroupDisplayMode.foldedPlate
        : _ImageGroupDisplayMode.unfoldedPlate;
  }

  _ImageGroupDisplayMode _modeFor(String groupKey, int groupLength) {
    final local = _groupModes[groupKey];
    _ImageGroupDisplayMode? existing = local;
    if (existing == null) {
      final bucket = PageStorage.maybeOf(context);
      final stored = bucket?.readState(
        context,
        identifier: 'post_image_group_mode_$groupKey',
      );
      if (stored case (
        final _ImageGroupDisplayMode savedMode,
        final bool savedDefault,
      ) when savedDefault == widget.mergeConsecutiveImages) {
        existing = savedMode;
        _groupModes[groupKey] = savedMode;
      }
    }
    if (existing == null) return _defaultModeFor(groupLength);
    if (existing == _ImageGroupDisplayMode.foldedPlate &&
        groupLength <= kMaxFoldedGroupItems) {
      return _ImageGroupDisplayMode.unfoldedPlate;
    }
    return existing;
  }

  String? _selectedTag;
  void _select(String? tag) {
    _preserveAboveViewport();
    setState(() => _selectedTag = tag);
  }

  void _setGroupMode(String groupKey, _ImageGroupDisplayMode mode) {
    PageStorage.maybeOf(context)?.writeState(context, (
      mode,
      widget.mergeConsecutiveImages,
    ), identifier: 'post_image_group_mode_$groupKey');
    setState(() {
      _selectedTag = null;
      _groupModes[groupKey] = mode;
    });
  }

  @override
  Widget build(BuildContext context) {
    final type = DejavuTypography.of(context);
    final inputs = List<ImageLayoutInput>.generate(
      widget.items.length,
      (i) => ImageLayoutInput(index: i, aspectRatio: _ratios[i]),
      growable: false,
    );
    final segments = segmentImageRun(inputs);
    final children = <Widget>[];

    for (final segment in segments) {
      if (children.isNotEmpty) {
        children.add(SizedBox(height: type.blockSpacing));
      }
      switch (segment) {
        case StandaloneImageSegment(:final index, :final kind):
          final item = widget.items[index];
          final isUltraWide = kind == StandaloneImageKind.ultraWide;
          children.add(
            PostImage(
              key: ValueKey(item.heroTag),
              block: item.block,
              heroTag: item.heroTag,
              postId: widget.postId,
              onTap: () => widget.onOpenImage(item.heroTag, item.block),
              dimImagesInDarkMode: widget.dimImagesInDarkMode,
              environment: widget.imageEnvironment,
              builder: widget.imageWidgetBuilder,
              floor: widget.imageFloor,
              fillAvailableWidth: isUltraWide,
              manageReflowAnchor: false,
              semanticsLabel: isUltraWide
                  ? '超宽全景图 ${index + 1}'
                  : kind == StandaloneImageKind.ultraTall
                  ? '超长图 ${index + 1}'
                  : '图片 ${index + 1}',
            ),
          );
        case GroupedImageSegment(:final indices):
          final firstTag = widget.items[indices.first].heroTag;
          final groupKey = '${widget.postId}_$firstTag';
          final mode = _modeFor(groupKey, indices.length);
          children.add(
            _ImageGroupSection(
              key: ValueKey('image_group_$groupKey'),
              groupKey: groupKey,
              selectedTag: _selectedTag,
              select: _select,
              postId: widget.postId,
              items: [for (final idx in indices) widget.items[idx]],
              ratios: [for (final idx in indices) _ratios[idx]],
              mode: mode,
              mergeByDefault: widget.mergeConsecutiveImages,
              dimImagesInDarkMode: widget.dimImagesInDarkMode,
              imageEnvironment: widget.imageEnvironment,
              imageWidgetBuilder: widget.imageWidgetBuilder,
              imageFloor: widget.imageFloor,
              onOpenImage: widget.onOpenImage,
              onModeChanged: (next) => _setGroupMode(groupKey, next),
            ),
          );
      }
    }

    return Column(
      key: _rootKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...children,
        SizedBox(key: _endKey, height: 0),
      ],
    );
  }
}

class _ImageGroupSection extends StatelessWidget {
  const _ImageGroupSection({
    required this.selectedTag,
    required this.select,
    required this.groupKey,
    required this.postId,
    required this.items,
    required this.ratios,
    required this.mode,
    required this.mergeByDefault,
    required this.dimImagesInDarkMode,
    required this.onOpenImage,
    required this.onModeChanged,
    super.key,
    this.imageEnvironment,
    this.imageWidgetBuilder,
    this.imageFloor,
  });

  final String? selectedTag;
  final ValueChanged<String?> select;
  final String groupKey;
  final String postId;
  final List<PostImageRunItem> items;
  final List<double?> ratios;
  final _ImageGroupDisplayMode mode;
  final bool mergeByDefault;
  final bool dimImagesInDarkMode;
  final ReaderImageEnvironment? imageEnvironment;
  final ContentImageWidgetBuilder? imageWidgetBuilder;
  final ImageFloorActions? imageFloor;
  final void Function(String heroTag, ImageBlock block) onOpenImage;
  final ValueChanged<_ImageGroupDisplayMode> onModeChanged;

  @override
  Widget build(BuildContext context) {
    final scope = ReadingScope.of(context);
    if (scope == null) return _section(context, 0, null);
    return Consumer(
      builder: (context, ref, _) {
        final count = items
            .where(
              (item) =>
                  ref
                      .watch(
                        imageReadingProvider(forumImageKey(item.block.url)),
                      )
                      .asData
                      ?.value !=
                  null,
            )
            .length;
        final selected = items
            .where((e) => e.heroTag == selectedTag)
            .firstOrNull;
        final a = selected == null
            ? null
            : ImageActions(
                scope.target(
                  postId,
                  imageFloor?.floor,
                  selected.heroTag,
                  selected.block,
                ),
                ref,
                imageFloor?.askAi,
              );
        return _section(context, count, a);
      },
    );
  }

  Widget _section(BuildContext context, int count, ImageActions? a) {
    final total = items.length;
    final canFold = total > kMaxFoldedGroupItems;
    final foldedCount = canFold ? total - kMaxFoldedGroupItems : 0;
    final isExpandedColumn = mode == _ImageGroupDisplayMode.expandedColumn;
    final isFolded = mode == _ImageGroupDisplayMode.foldedPlate && canFold;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final body = isExpandedColumn
        ? _buildExpandedColumn()
        : _buildContactSheet(
            context,
            isFolded: isFolded,
            hiddenCount: foldedCount,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ImageGroupHeaderBar(
          readCount: count,
          groupKey: groupKey,
          totalCount: total,
          foldedCount: isFolded ? foldedCount : 0,
          canRefoldToNine:
              mode == _ImageGroupDisplayMode.unfoldedPlate && canFold,
          isExpandedColumn: isExpandedColumn,
          mergeByDefault: mergeByDefault,
          onExpandOriginal: () =>
              onModeChanged(_ImageGroupDisplayMode.expandedColumn),
          onCollapseToPlate: () => onModeChanged(
            canFold
                ? _ImageGroupDisplayMode.foldedPlate
                : _ImageGroupDisplayMode.unfoldedPlate,
          ),
          onRefoldToNine: () =>
              onModeChanged(_ImageGroupDisplayMode.foldedPlate),
        ),
        const SizedBox(height: 8),
        if (disableAnimations)
          body
        else
          AnimatedSize(
            duration: DejavuMotion.standard(context),
            curve: DejavuMotion.standardCurve,
            alignment: Alignment.topCenter,
            child: body,
          ),
        AnimatedSize(
          duration: DejavuMotion.standard(context),
          alignment: Alignment.topCenter,
          child: a?.reading == null || isExpandedColumn
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: ImageArchive(
                    a!,
                    key: ValueKey(selectedTag),
                    onClose: () => select(null),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildContactSheet(
    BuildContext context, {
    required bool isFolded,
    required int hiddenCount,
  }) {
    final tokens = DejavuThemeTokens.of(context);
    final visibleCount = isFolded ? kMaxFoldedGroupItems : items.length;
    final visibleInputs = List<ImageLayoutInput>.generate(
      visibleCount,
      (i) => ImageLayoutInput(index: i, aspectRatio: ratios[i]),
      growable: false,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final rawWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : DejavuThemeTokens.maxReadingWidth;
        // Account for 1px hairline border on left and right edges.
        const borderWidth = 1.0;
        final innerWidth = math.max(
          1.0,
          math.min(
            rawWidth - borderWidth * 2,
            DejavuThemeTokens.maxReadingWidth,
          ),
        );
        final solved = solvePostImageGroupLayout(
          visibleInputs,
          containerWidth: innerWidth,
          gap: kPlateGap,
        );

        return Container(
          key: ValueKey('image_plate_$groupKey'),
          decoration: BoxDecoration(
            color: tokens.bgCanvas,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            border: Border.all(color: tokens.borderSubtle, width: borderWidth),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm - 1),
            child: ColoredBox(
              color: tokens.bgCanvas,
              child: SizedBox(
                width: innerWidth,
                height: solved.height,
                child: Stack(
                  children: [
                    for (final tile in solved.tiles)
                      _buildPlateTile(
                        context,
                        tile: tile,
                        showFoldOverlay:
                            isFolded && tile.index == visibleCount - 1,
                        hiddenCount: hiddenCount,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPlateTile(
    BuildContext context, {
    required ImageTileRect tile,
    required bool showFoldOverlay,
    required int hiddenCount,
  }) {
    final item = items[tile.index];
    final child = PostImage(
      key: ValueKey(item.heroTag),
      block: item.block,
      heroTag: item.heroTag,
      postId: postId,
      onTap: () => onOpenImage(item.heroTag, item.block),
      dimImagesInDarkMode: dimImagesInDarkMode,
      environment: imageEnvironment,
      builder: imageWidgetBuilder,
      floor: imageFloor,
      gridHeight: tile.height,
      selected: selectedTag == item.heroTag,
      selectCaption: (open) => select(open ? item.heroTag : null),
      borderRadius: BorderRadius.zero,
      manageReflowAnchor: false,
      showLoadOriginalBadge: false,
      semanticsLabel: '图组第 ${tile.index + 1} 张，共 ${items.length} 张',
    );

    return Positioned(
      left: tile.left,
      top: tile.top,
      width: tile.width,
      height: tile.height,
      child: showFoldOverlay
          ? Stack(
              fit: StackFit.expand,
              children: [
                child,
                _FoldOverlayMask(
                  groupKey: groupKey,
                  hiddenCount: hiddenCount,
                  onExpandRemaining: () =>
                      onModeChanged(_ImageGroupDisplayMode.unfoldedPlate),
                ),
              ],
            )
          : _PlateTileHoverWrapper(child: child),
    );
  }

  Widget _buildExpandedColumn() {
    final total = items.length;
    return Column(
      key: ValueKey('image_expanded_$groupKey'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        for (var i = 0; i < total; i++)
          PostImage(
            key: ValueKey(items[i].heroTag),
            block: items[i].block,
            heroTag: items[i].heroTag,
            postId: postId,
            onTap: () => onOpenImage(items[i].heroTag, items[i].block),
            dimImagesInDarkMode: dimImagesInDarkMode,
            environment: imageEnvironment,
            builder: imageWidgetBuilder,
            floor: imageFloor,
            fillAvailableWidth: true,
            manageReflowAnchor: false,
            topLeftBadge: '${i + 1} / $total',
            semanticsLabel: '展开图流第 ${i + 1} 张，共 $total 张',
          ),
      ],
    );
  }
}

class _PlateTileHoverWrapper extends StatefulWidget {
  const _PlateTileHoverWrapper({required this.child});

  final Widget child;

  @override
  State<_PlateTileHoverWrapper> createState() => _PlateTileHoverWrapperState();
}

class _PlateTileHoverWrapperState extends State<_PlateTileHoverWrapper> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          IgnorePointer(
            child: AnimatedContainer(
              duration: disableAnimations
                  ? Duration.zero
                  : DejavuMotion.micro(context),
              color: _hovered
                  ? tokens.inkPrimary.withValues(
                      alpha: tokens.isDark ? 0.06 : 0.04,
                    )
                  : Colors.transparent,
            ),
          ),
        ],
      ),
    );
  }
}

class _FoldOverlayMask extends StatefulWidget {
  const _FoldOverlayMask({
    required this.groupKey,
    required this.hiddenCount,
    required this.onExpandRemaining,
  });

  final String groupKey;
  final int hiddenCount;
  final VoidCallback onExpandRemaining;

  @override
  State<_FoldOverlayMask> createState() => _FoldOverlayMaskState();
}

class _FoldOverlayMaskState extends State<_FoldOverlayMask> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final overlayAlpha = _hovered ? 0.68 : 0.62;
    return SelectionContainer.disabled(
      child: Semantics(
        button: true,
        label: '还有 ${widget.hiddenCount} 张图片，点击展开余下拼版',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            key: ValueKey('image_group_fold_mask_${widget.groupKey}'),
            behavior: HitTestBehavior.opaque,
            onTap: widget.onExpandRemaining,
            child: ColoredBox(
              color: DejavuThemeTokens.xuanQi.bgCanvas.withValues(
                alpha: overlayAlpha,
              ),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '+${widget.hiddenCount}',
                          style: type.metaMono.copyWith(
                            color: tokens.photoOverlayInk,
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '展开余下拼版',
                          style: type.uiLabel.copyWith(
                            color: tokens.photoOverlayInk.withValues(
                              alpha: 0.90,
                            ),
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            height: 1.2,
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
    );
  }
}

class _ImageGroupHeaderBar extends StatelessWidget {
  final int readCount;
  const _ImageGroupHeaderBar({
    required this.readCount,
    required this.groupKey,
    required this.totalCount,
    required this.foldedCount,
    required this.canRefoldToNine,
    required this.isExpandedColumn,
    required this.mergeByDefault,
    required this.onExpandOriginal,
    required this.onCollapseToPlate,
    required this.onRefoldToNine,
  });

  final String groupKey;
  final int totalCount;
  final int foldedCount;
  final bool canRefoldToNine;
  final bool isExpandedColumn;
  final bool mergeByDefault;
  final VoidCallback onExpandOriginal;
  final VoidCallback onCollapseToPlate;
  final VoidCallback onRefoldToNine;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final surfaceBg = tokens.bgSubtle;
    final metaInk = adaptForumColor(
      tokens.inkSecondary,
      surfaceBg,
      minContrast: 4.6,
    );

    final statusText = isExpandedColumn
        ? (mergeByDefault ? '已按原比例展开 · $totalCount 张' : '连续 $totalCount 张图')
        : (foldedCount > 0
              ? '图组 · $totalCount 张 · 已折起 $foldedCount 张'
              : '图组 · $totalCount 张');

    final dotColor = isExpandedColumn
        ? tokens.accentPrimary
        : tokens.borderStrong;

    final statusLead = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: disableAnimations
              ? Duration.zero
              : DejavuMotion.micro(context),
          curve: DejavuMotion.microCurve,
          width: 5,
          height: 5,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            statusText,
            style: type.metaMono.copyWith(
              fontSize: 11,
              color: metaInk,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        if (readCount > 0)
          Flexible(
            child: Text(
              ' · ✦ $readCount 已读',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.metaMono.copyWith(
                color: tokens.accentAi,
                fontSize: 10,
              ),
            ),
          ),
      ],
    );

    final actions = <Widget>[
      if (!isExpandedColumn && canRefoldToNine)
        _HeaderActionChip(
          key: ValueKey('image_group_refold_$groupKey'),
          icon: FLucideIcons.chevronUp,
          label: '折回 9 张',
          semanticsLabel: '折回仅显示前 9 张拼版',
          emphasized: false,
          onTap: onRefoldToNine,
        ),
      if (isExpandedColumn)
        _HeaderActionChip(
          key: ValueKey('image_group_collapse_$groupKey'),
          icon: FLucideIcons.layoutGrid,
          label: mergeByDefault ? '收起为图组' : '合并为图组',
          semanticsLabel: mergeByDefault ? '收起为多图拼版' : '合并为多图拼版',
          emphasized: true,
          onTap: onCollapseToPlate,
        )
      else
        _HeaderActionChip(
          key: ValueKey('image_group_expand_$groupKey'),
          icon: FLucideIcons.rows2,
          label: foldedCount > 0 ? '按原比例展开 ($totalCount)' : '按原比例展开',
          semanticsLabel: '按原比例单列展开全部 $totalCount 张图片',
          emphasized: false,
          onTap: onExpandOriginal,
        ),
    ];

    final content = LayoutBuilder(
      builder: (context, constraints) {
        final tight =
            constraints.maxWidth < 340 ||
            MediaQuery.textScalerOf(context).scale(1.0) > 1.25;
        if (tight) {
          return SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                statusLead,
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actions,
                ),
              ],
            ),
          );
        }
        return Row(
          children: [
            Expanded(child: statusLead),
            const SizedBox(width: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: actions,
            ),
          ],
        );
      },
    );

    return SelectionContainer.disabled(
      child: AnimatedContainer(
        key: ValueKey('image_group_header_$groupKey'),
        duration: disableAnimations
            ? Duration.zero
            : DejavuMotion.micro(context),
        curve: DejavuMotion.microCurve,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: surfaceBg,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          border: Border.all(
            color: isExpandedColumn
                ? tokens.accentPrimary.withValues(
                    alpha: tokens.isDark ? 0.30 : 0.24,
                  )
                : tokens.borderSubtle,
          ),
        ),
        child: content,
      ),
    );
  }
}

class _HeaderActionChip extends StatefulWidget {
  const _HeaderActionChip({
    required this.icon,
    required this.label,
    required this.semanticsLabel,
    required this.emphasized,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final String semanticsLabel;
  final bool emphasized;
  final VoidCallback onTap;

  @override
  State<_HeaderActionChip> createState() => _HeaderActionChipState();
}

class _HeaderActionChipState extends State<_HeaderActionChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final desktop = DejavuMotion.isDesktopPlatform();

    final baseBg = widget.emphasized
        ? (_hovered
              ? Color.alphaBlend(
                  tokens.accentPrimary.withValues(
                    alpha: tokens.isDark ? 0.20 : 0.14,
                  ),
                  tokens.bgSubtle,
                )
              : tokens.accentPrimarySoft)
        : (_hovered ? tokens.bgActive : tokens.bgSurface);
    final effectiveBg = Color.alphaBlend(baseBg, tokens.bgSubtle);
    final fg = widget.emphasized
        ? adaptForumColor(tokens.accentPrimary, effectiveBg, minContrast: 4.6)
        : adaptForumColor(tokens.inkPrimary, effectiveBg, minContrast: 4.6);
    final borderColor = widget.emphasized
        ? tokens.accentPrimary.withValues(alpha: tokens.isDark ? 0.42 : 0.34)
        : (_hovered ? tokens.borderStrong : tokens.borderSubtle);

    return Semantics(
      button: true,
      label: widget.semanticsLabel,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            constraints: BoxConstraints(minHeight: desktop ? 26 : 32),
            padding: EdgeInsets.symmetric(
              horizontal: desktop ? 9 : 10,
              vertical: desktop ? 4 : 6,
            ),
            decoration: BoxDecoration(
              color: baseBg,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.icon, size: 12, color: fg),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.uiLabel.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: fg,
                      height: 1.2,
                    ),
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
