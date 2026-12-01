import 'dart:async';
import 'dart:math' as math;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/forum_image_store.dart';
import '../../core/image_save_service.dart';
import '../../core/network_policy_monitor.dart';
import '../gallery/image_actions.dart';
import '../gallery/image_progress.dart';
import '../gallery/photo_hero_flight.dart';
import 'content_view.dart' show ContentImageWidgetBuilder;
import 'post_image_menu.dart';

typedef ReaderImageEnvironment = ({
  ForumImageStore store,
  ImageSaveService saver,
  NetworkPolicyMonitor network,
  AutoFullImageMode mode,
  Uri? referer,
});

/// The reader sliver can correct image reflow during the same layout pass.
abstract interface class ImageReflowAnchorHost {
  void preserveImageAnchor(RenderBox marker);
}

class PostImage extends StatefulWidget {
  const PostImage({
    required super.key,
    required this.block,
    required this.heroTag,
    required this.postId,
    required this.onTap,
    required this.dimImagesInDarkMode,
    this.environment,
    this.builder,
    this.floor,
    this.gridHeight,
    this.borderRadius,
    this.fillAvailableWidth = false,
    this.topLeftBadge,
    this.topRightBadge,
    this.semanticsLabel,
    this.manageReflowAnchor = true,
  });

  static const maxInlineHeight = 480.0;

  final ImageBlock block;
  final String heroTag, postId;
  final VoidCallback onTap;
  final bool dimImagesInDarkMode;
  final ReaderImageEnvironment? environment;
  final ContentImageWidgetBuilder? builder;
  final ImageFloorActions? floor;
  final double? gridHeight;
  final BorderRadius? borderRadius;
  final bool fillAvailableWidth;
  final String? topLeftBadge;
  final String? topRightBadge;
  final String? semanticsLabel;
  final bool manageReflowAnchor;

  @override
  State<PostImage> createState() => _PostImageState();
}

class _PostImageState extends State<PostImage> {
  final _slot = GlobalKey();
  final _end = GlobalKey();
  final _previewPixels = GlobalKey();
  final _originalPixels = GlobalKey();
  late ForumImageSource _source;
  ValueListenable<ImageTransfer>? _full, _thumb;
  ScrollPosition? _position;
  CachedForumImage? _baseImage, _fullImage, _decodedPreview, _decodedFull;
  ForumImageInfo? _info;
  ImageTransfer? _lastPreviewProgress, _lastFullProgress;
  bool _expanded = false, _saving = false, _visible = false;
  bool _visibilityScheduled = false, _attemptedPreview = false;
  bool _decodeFailed = false, _animateExpansion = false;
  double _expandedHeight = 0;
  double _width = 0;

  ForumImageStore? get _store => widget.environment?.store;
  ImageTransfer? get _transfer => _full?.value;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  void _bind() {
    _source = ForumImageSource(
      widget.block.url,
      thumbUrl: widget.block.thumbUrl,
      referer: widget.environment?.referer,
    );
    final store = _store;
    if (store == null || widget.builder != null) return;
    store.register(_source);
    _full = store.watch(_source.fullUrl)..addListener(_imagesChanged);
    final thumb = store.thumbnailUrl(_source);
    if (thumb != null) _thumb = store.watch(thumb)..addListener(_imagesChanged);
    _fullImage = _full?.value.image;
    _baseImage = _fullImage == null ? _thumb?.value.image : null;
    _info = store.imageInfo(_source) ?? _baseImage?.info;
    if (_fullImage case final full?) store.touch(full);
    if (_baseImage case final preview?) store.touch(preview);
    widget.environment?.network.unmetered.addListener(_scheduleVisibility);
  }

  void _unbind(ReaderImageEnvironment? environment) {
    _full?.removeListener(_imagesChanged);
    _thumb?.removeListener(_imagesChanged);
    environment?.network.unmetered.removeListener(_scheduleVisibility);
    final source = _source;
    final store = environment?.store;
    if (store != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _source != source || _store != store) {
          store.setVisible(source, this, false);
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_scheduleVisibility);
      _position = position?..addListener(_scheduleVisibility);
    }
    _scheduleVisibility();
  }

  @override
  void didUpdateWidget(PostImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.block != widget.block ||
        oldWidget.environment?.store != _store ||
        oldWidget.environment?.network != widget.environment?.network ||
        oldWidget.environment?.referer != widget.environment?.referer ||
        (oldWidget.builder == null) != (widget.builder == null)) {
      _unbind(oldWidget.environment);
      _full = _thumb = null;
      _baseImage = _fullImage = _decodedPreview = _decodedFull = null;
      _lastPreviewProgress = _lastFullProgress = null;
      _info = null;
      _attemptedPreview = _decodeFailed = _expanded = _visible = false;
      _bind();
    }
    _scheduleVisibility();
  }

  @override
  void dispose() {
    _unbind(widget.environment);
    _position?.removeListener(_scheduleVisibility);
    super.dispose();
  }

  void _scheduleVisibility() {
    if (_visibilityScheduled || widget.builder != null || _store == null) {
      return;
    }
    _visibilityScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityScheduled = false;
      if (!mounted) return;
      _checkVisibility();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _checkVisibility() {
    final environment = widget.environment!;
    final box = _slot.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final viewport = RenderAbstractViewport.maybeOf(box);
    final visible = viewport == null || _intersectsViewport(box, viewport);
    if (_visible != visible) setState(() => _visible = visible);
    if (visible && !_attemptedPreview) {
      _attemptedPreview = true;
      if (_thumb != null && _fullImage == null) {
        unawaited(environment.store.ensureThumbnail(_source));
      }
    }
    environment.store.setVisible(
      _source,
      this,
      visible &&
          !_decodeFailed &&
          (_thumb == null || environment.network.allows(environment.mode)),
    );
  }

  bool _intersectsViewport(RenderBox box, RenderAbstractViewport viewport) {
    final transformed = MatrixUtils.transformRect(
      box.getTransformTo(viewport),
      Offset.zero & box.size,
    );
    if (!viewport.paintBounds.overlaps(transformed)) return false;
    // Quoted images can be laid out beyond a collapsed quote's paint clip.
    RenderObject child = box;
    for (
      var parent = child.parent;
      parent != null && parent != viewport;
      parent = child.parent
    ) {
      final clip = parent.describeApproximatePaintClip(child);
      if (clip != null &&
          !clip.overlaps(
            MatrixUtils.transformRect(
              box.getTransformTo(parent),
              Offset.zero & box.size,
            ),
          )) {
        return false;
      }
      child = parent;
    }
    return true;
  }

  void _imagesChanged() {
    final nextFull = _full?.value.image;
    final nextBase = _thumb?.value.image;
    final nextInfo = nextFull?.info ?? nextBase?.info ?? _info;
    if (_info?.dimensions != nextInfo?.dimensions) _preserveAboveViewport();
    final full = _transfer;
    final preview = _thumb?.value;
    setState(() {
      if (full?.pending == true) {
        _lastFullProgress = full;
      } else if (nextFull == null) {
        _lastFullProgress = null;
      }
      if (preview?.pending == true) {
        _lastPreviewProgress = preview;
      } else if (nextBase == null) {
        _lastPreviewProgress = null;
      }
      if (_info?.dimensions != nextInfo?.dimensions) _animateExpansion = false;
      _info = nextInfo;
      if (nextFull != null && _fullImage != nextFull) _store?.touch(nextFull);
      if (nextBase != null && _baseImage != nextBase) _store?.touch(nextBase);
      _fullImage = nextFull ?? _fullImage;
      _baseImage = nextBase ?? _baseImage;
      if (nextFull == null &&
          nextBase == null &&
          _transfer?.phase == ImageTransferPhase.idle &&
          (_fullImage != null || _decodedFull != null)) {
        _fullImage = _decodedFull = null;
        _baseImage = _decodedPreview = null;
      }
    });
    _scheduleVisibility();
  }

  void _preserveAboveViewport() {
    if (!widget.manageReflowAnchor || widget.gridHeight != null) return;
    final position = _position;
    final box = _slot.currentContext?.findRenderObject();
    final end = _end.currentContext?.findRenderObject();
    if (position == null ||
        box is! RenderBox ||
        end is! RenderBox ||
        !box.hasSize ||
        !end.hasSize) {
      return;
    }
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return;
    final before = end.localToGlobal(Offset.zero, ancestor: viewport).dy;
    if (before > 0) return;
    for (
      RenderObject? parent = end.parent;
      parent != null && parent != viewport;
      parent = parent.parent
    ) {
      if (parent case final ImageReflowAnchorHost host) {
        host.preserveImageAnchor(end);
        return;
      }
    }
    final pixels = position.pixels;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !end.attached || !position.hasContentDimensions) return;
      final after = end.localToGlobal(Offset.zero, ancestor: viewport).dy;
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

  void _toggle() {
    if (_expanded) {
      final position = _position;
      final box = _slot.currentContext?.findRenderObject();
      if (position != null && box is RenderBox) {
        final viewport = RenderAbstractViewport.maybeOf(box);
        final top = viewport?.getOffsetToReveal(box, 0).offset;
        if (top != null && position.pixels > top) {
          final footer = _end.currentContext?.findRenderObject() as RenderBox?;
          final shrink =
              _expandedHeight -
              PostImage.maxInlineHeight +
              (footer?.size.height ?? 0);
          unawaited(
            position.moveTo(
              position.pixels - shrink,
              duration: imageTransitionDuration(context),
              curve: DejavuMotion.standardCurve,
            ),
          );
        }
      }
    }
    setState(() {
      _animateExpansion = true;
      _expanded = !_expanded;
    });
  }

  void _loadFull() {
    setState(() => _decodeFailed = false);
    unawaited(_store?.ensureFullImage(_source));
  }

  void _retry() {
    _loadFull();
    if (_baseImage == null) unawaited(_store?.ensureThumbnail(_source));
  }

  Future<void> _save() async {
    final saver = widget.environment?.saver;
    if (saver == null || _saving) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final tokens = DejavuThemeTokens.of(context);
    setState(() => _saving = true);
    final result = await saver.save(
      _source,
      postId: widget.postId,
      attachmentId: widget.block.attachmentId,
    );
    if (mounted) setState(() => _saving = false);
    showImageSaveFeedback(messenger, result, tokens);
  }

  void _menu([Offset? position]) {
    final floor = widget.floor;
    if (floor == null) return;
    unawaited(
      showPostImageMenu(
        context,
        floor: floor,
        image: _source,
        transfer: _transfer,
        info: _info,
        position: position,
        onSave: _save,
        onLoad: _loadFull,
        onGallery: widget.onTap,
      ),
    );
  }

  void _frame(CachedForumImage image, {required bool full}) {
    if ((full ? _decodedFull : _decodedPreview) == image) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (full && _fullImage == image && _decodedFull != image) {
        setState(() {
          _decodedFull = image;
          _decodeFailed = false;
          _lastPreviewProgress = null;
        });
      } else if (!full && _baseImage == image && _decodedPreview != image) {
        setState(() => _decodedPreview = image);
      }
    });
  }

  void _decodeError(CachedForumImage image) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || (_fullImage != image && _baseImage != image)) return;
      setState(() {
        if (_fullImage == image) _fullImage = _decodedFull = null;
        if (_baseImage == image) _baseImage = _decodedPreview = null;
        // A preview can be evicted while a reader slot is still resolving it.
        _decodeFailed = _fullImage == null && _transfer?.pending != true;
      });
      unawaited(_store?.invalidate(image));
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final maxWidth = constraints.maxWidth.isFinite
          ? constraints.maxWidth
          : DejavuThemeTokens.maxReadingWidth;
      final dimensions = _info?.dimensions;
      final htmlW = widget.block.width, htmlH = widget.block.height;
      final knownHtml =
          htmlW != null && htmlH != null && htmlW > 0 && htmlH > 0;
      final naturalW = knownHtml ? htmlW : dimensions?.width;
      final naturalH = dimensions?.height ?? (knownHtml ? htmlH : null);
      // A forum width is a display hint. A small thumbnail supplies aspect
      // ratio, while the original can later supply the intrinsic display width.
      final intrinsicWidth = htmlW != null && htmlW > 0
          ? htmlW.toDouble()
          : _fullImage?.info.dimensions.width.toDouble() ?? maxWidth;
      _width = widget.gridHeight != null || widget.fillAvailableWidth
          ? maxWidth
          : math.min(intrinsicWidth, maxWidth);
      final ratio = dimensions != null
          ? dimensions.height / dimensions.width
          : naturalW != null && naturalH != null
          ? naturalH / naturalW
          : 10 / 16;
      _expandedHeight = _width * ratio;
      final long =
          widget.gridHeight == null &&
          _expandedHeight > PostImage.maxInlineHeight &&
          ratio > 1.35;
      final collapsed = long && !_expanded;
      final height =
          widget.gridHeight ??
          (collapsed ? PostImage.maxInlineHeight : _expandedHeight);
      final desktop = DejavuMotion.isDesktopPlatform();
      final tokens = DejavuThemeTokens.of(context);
      final ready = widget.builder != null || _decodedFull != null;
      final state = _transfer;
      final thumb = _thumb?.value;
      final previewDecoded =
          _decodedPreview != null && _decodedPreview == _baseImage;
      final originalActive =
          state?.pending == true ||
          (_lastFullProgress != null && _fullImage != null && !ready);
      final previewActive =
          !ready &&
          !previewDecoded &&
          (thumb?.pending == true ||
              (_lastPreviewProgress != null && _baseImage != null));
      // Keep the first preview's byte count steady when requests overlap.
      // A save action gives the original priority in the feedback slot.
      final showPreview =
          (previewActive && !_saving) ||
          (!originalActive && _lastFullProgress == null && !ready);
      final active = showPreview ? previewActive : originalActive;
      final lastProgress = showPreview
          ? _lastPreviewProgress
          : _lastFullProgress;
      final transfer = showPreview ? thumb : state;
      final progress = transfer?.fraction ?? lastProgress?.fraction;
      final showProgress =
          active ||
          (lastProgress != null && (showPreview ? previewDecoded : ready));
      final failed =
          _decodeFailed ||
          state?.phase == ImageTransferPhase.failed ||
          (_fullImage == null &&
              _baseImage == null &&
              _thumb?.value.phase == ImageTransferPhase.failed);
      final showOriginal =
          !showProgress &&
          _fullImage == null &&
          !ready &&
          !failed &&
          _thumb != null;
      final percent = imagePercent(progress);
      final badge = showPreview
          ? (percent == null ? '缩略图加载中' : '缩略图 $percent')
          : _saving
          ? (percent == null ? '保存中' : '保存中 $percent')
          : percent ?? '加载中';
      final duration = imageTransitionDuration(context);
      final fit = dimensions == null && !knownHtml && widget.gridHeight == null
          ? BoxFit.contain
          : BoxFit.cover;
      final radius =
          widget.borderRadius ??
          BorderRadius.vertical(
            top: const Radius.circular(DejavuThemeTokens.rSm),
            bottom: Radius.circular(
              long && _expanded ? 0 : DejavuThemeTokens.rSm,
            ),
          );
      final showGifBadge =
          !ready &&
          (_info?.animated == true ||
              state?.animated == true ||
              Uri.tryParse(
                    _source.fullUrl,
                  )?.path.toLowerCase().endsWith('.gif') ==
                  true);
      final topLeftBadge = widget.topLeftBadge;
      final topRightBadge = widget.topRightBadge;

      return Align(
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: _width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnimatedContainer(
                key: _slot,
                duration: _animateExpansion ? duration : Duration.zero,
                curve: DejavuMotion.standardCurve,
                height: height,
                child: ClipRRect(
                  borderRadius: radius,
                  child: _ImageVisibilityProbe(
                    onPaint: _scheduleVisibility,
                    child: ColoredBox(
                      color: tokens.bgSubtle,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onSecondaryTapDown: desktop && widget.floor != null
                            ? (details) => _menu(details.globalPosition)
                            : null,
                        onLongPress: !desktop && widget.floor != null
                            ? _menu
                            : null,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Semantics(
                              button: true,
                              image: true,
                              label: widget.semanticsLabel,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: widget.onTap,
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: _hero(
                                    context,
                                    height,
                                    fit,
                                    long,
                                    radius,
                                  ),
                                ),
                              ),
                            ),
                            if (collapsed) ...[
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                height: 72,
                                child: IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          tokens.photoOverlayBackground
                                              .withValues(alpha: 0),
                                          tokens.photoOverlayBackground,
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                left: 8,
                                right: 8,
                                bottom:
                                    (_saving && showProgress) ||
                                        _width <
                                            MediaQuery.textScalerOf(
                                              context,
                                            ).scale(320)
                                    ? 40
                                    : 9,
                                child: Center(
                                  child: PhotoBadge(
                                    '展开长图 · ${(_expandedHeight / height).toStringAsFixed(1)}×',
                                    icon: FLucideIcons.chevronsDown,
                                    onTap: _toggle,
                                  ),
                                ),
                              ),
                            ],
                            if (failed)
                              Center(
                                child: PhotoBadge(
                                  '重试',
                                  icon: FLucideIcons.imageOff,
                                  onTap: _retry,
                                ),
                              ),
                            if (topLeftBadge != null || showGifBadge)
                              Positioned(
                                left: 8,
                                top: 8,
                                child: IgnorePointer(
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (topLeftBadge != null)
                                        PhotoBadge(topLeftBadge),
                                      if (topLeftBadge != null && showGifBadge)
                                        const SizedBox(width: 4),
                                      if (showGifBadge) const PhotoBadge('GIF'),
                                    ],
                                  ),
                                ),
                              ),
                            if (topRightBadge != null)
                              Positioned(
                                right: 8,
                                top: 8,
                                child: IgnorePointer(
                                  child: PhotoBadge(topRightBadge),
                                ),
                              ),
                            if (showOriginal)
                              Positioned(
                                right: 8,
                                bottom: 9,
                                child: PhotoBadge('加载原图', onTap: _loadFull),
                              ),
                            if (showProgress)
                              Positioned(
                                right: 8,
                                bottom: 9,
                                child: IgnorePointer(
                                  child: AnimatedOpacity(
                                    opacity: active ? 1 : 0,
                                    duration: duration,
                                    child: PhotoBadge(badge),
                                  ),
                                ),
                              ),
                            if (showProgress)
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                child: IgnorePointer(
                                  child: AnimatedOpacity(
                                    opacity: active ? 1 : 0,
                                    duration: duration,
                                    onEnd: () {
                                      if (!mounted || active) return;
                                      if (showPreview &&
                                          _lastPreviewProgress ==
                                              lastProgress) {
                                        setState(
                                          () => _lastPreviewProgress = null,
                                        );
                                      } else if (!showPreview &&
                                          _lastFullProgress == lastProgress) {
                                        setState(
                                          () => _lastFullProgress = null,
                                        );
                                      }
                                    },
                                    child: ImageProgress(
                                      key: const Key('reader_image_progress'),
                                      fraction: progress,
                                      animating:
                                          _visible &&
                                          transfer?.phase ==
                                              ImageTransferPhase.loading,
                                    ),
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
              SizedBox(
                key: _end,
                child: long && _expanded
                    ? Material(
                        color: tokens.bgSubtle,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border(
                              top: BorderSide(color: tokens.borderHairline),
                            ),
                          ),
                          child: InkWell(
                            onTap: _toggle,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 44),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '收起长图',
                                    style: DejavuTypography.of(context).metaMono
                                        .copyWith(
                                          color: tokens.accentEditorial,
                                        ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    FLucideIcons.chevronUp,
                                    size: 14,
                                    color: tokens.accentEditorial,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      )
                    : null,
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _hero(
    BuildContext context,
    double height,
    BoxFit fit,
    bool long,
    BorderRadius radius,
  ) {
    final tokens = DejavuThemeTokens.of(context);
    final dim = widget.dimImagesInDarkMode && tokens.isDark;
    Widget filter(Widget pixels) => dim
        ? ColorFiltered(
            colorFilter: DejavuThemeTokens.darkPhotoFilter,
            child: pixels,
          )
        : pixels;
    final builder = widget.builder;
    final child = builder == null
        ? Stack(
            fit: StackFit.expand,
            children: [
              if (_baseImage case final image?)
                _pixels(image, fit, long, filter),
              if (_fullImage case final image?)
                _pixels(image, fit, long, filter, full: true),
            ],
          )
        : filter(builder(context, widget.block, _width, height));
    return HeroMode(
      enabled:
          (_decodedFull != null || _decodedPreview != null) &&
          !MediaQuery.disableAnimationsOf(context),
      child: Hero(
        tag: widget.heroTag,
        curve: Curves.easeInOutCubic,
        createRectTween: (begin, end) => RectTween(begin: begin, end: end),
        placeholderBuilder: (_, size, child) => SizedBox.fromSize(
          size: size,
          child: Offstage(child: child),
        ),
        flightShuttleBuilder: (_, animation, direction, from, to) {
          final gallery = direction == HeroFlightDirection.push ? to : from;
          final viewport = gallery.findRenderObject();
          final key = _decodedFull != null ? _originalPixels : _previewPixels;
          final render = key.currentContext?.findRenderObject();
          final pixels = render is RenderSemanticsAnnotations
              ? render.child
              : render;
          if (viewport is! RenderBox ||
              !viewport.hasSize ||
              pixels is! RenderImage ||
              !pixels.hasSize ||
              pixels.size.isEmpty ||
              pixels.image == null) {
            return const SizedBox.expand();
          }
          final gallerySize = MatrixUtils.transformRect(
            viewport.getTransformTo(null),
            Offset.zero & viewport.size,
          ).size;
          if (gallerySize.isEmpty || !gallerySize.isFinite) {
            return const SizedBox.expand();
          }
          return PhotoHeroFlight(
            image: pixels.image!,
            animation: animation,
            readerSize: pixels.size,
            gallerySize: gallerySize,
            fit: fit,
            alignment: long ? Alignment.topCenter : Alignment.center,
            readerRadius: radius,
            dimmed: dim,
          );
        },
        child: child,
      ),
    );
  }

  Widget _pixels(
    CachedForumImage image,
    BoxFit fit,
    bool long,
    Widget Function(Widget) filter, {
    bool full = false,
  }) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final width = ((_width * dpr / 64).ceil() * 64).clamp(160, 2048);
    final dimensions = image.info.dimensions;
    final limit = math.min(
      width,
      (4096 * dimensions.width / dimensions.height).floor(),
    );
    final provider = _store!.provider(image, width: math.max(1, limit));
    return Image(
      key: ValueKey((image, full)),
      image: provider,
      gaplessPlayback: true,
      fit: fit,
      alignment: long ? Alignment.topCenter : Alignment.center,
      errorBuilder: (_, error, stack) {
        _decodeError(image);
        return const SizedBox.shrink();
      },
      frameBuilder: (context, child, frame, synchronouslyLoaded) {
        if (frame == null) return const SizedBox.shrink();
        _frame(image, full: full);
        final pixels = filter(
          KeyedSubtree(
            key: full ? _originalPixels : _previewPixels,
            child: child,
          ),
        );
        if (!full || _baseImage == null) return pixels;
        return AnimatedOpacity(
          duration: imageTransitionDuration(context),
          opacity: _decodedFull == image ? 1 : 0,
          onEnd: () {
            if (mounted && _decodedFull == image && _baseImage != null) {
              setState(() => _baseImage = _decodedPreview = null);
            }
          },
          child: pixels,
        );
      },
    );
  }
}

/// A slot can scroll into view when preceding content reflows without a
/// ScrollPosition notification. Paint catches that change as well.
class _ImageVisibilityProbe extends SingleChildRenderObjectWidget {
  const _ImageVisibilityProbe({required this.onPaint, required super.child});
  final VoidCallback onPaint;

  @override
  RenderProxyBox createRenderObject(BuildContext context) =>
      _RenderImageVisibility(onPaint);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderImageVisibility renderObject,
  ) {
    renderObject.onPaint = onPaint;
  }
}

class _RenderImageVisibility extends RenderProxyBox {
  _RenderImageVisibility(this.onPaint);
  VoidCallback onPaint;

  @override
  void paint(PaintingContext context, Offset offset) {
    onPaint();
    super.paint(context, offset);
  }
}
