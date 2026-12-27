part of 'image_gallery_page.dart';

class _GallerySlide extends StatefulWidget {
  const _GallerySlide({
    required super.key,
    required this.item,
    required this.store,
    required this.imageBuilder,
    required this.isCurrent,
    required this.ocr,
    required this.onSelection,
    required this.onScale,
    required this.reload,
  });

  final GalleryImageItem item;
  final ForumImageStore? store;
  final GalleryImageWidgetBuilder? imageBuilder;
  final bool isCurrent;
  final OcrService? ocr;
  final ValueChanged<bool> onSelection;
  final ValueChanged<double> onScale;
  final VoidCallback reload;

  @override
  State<_GallerySlide> createState() => _GallerySlideState();
}

class _GallerySlideState extends State<_GallerySlide>
    with TickerProviderStateMixin {
  final selectionKey = GlobalKey<_OcrOverlayState>();
  (OcrService, OcrModel?, CachedForumImage)? _requested;
  final _gestureKey = GlobalKey<_DarkroomGestureState>();
  late final AnimationController _fade = AnimationController(
    vsync: this,
    value: 1,
  );
  late final AnimationController _zoomAnimation = AnimationController(
    vsync: this,
  );
  ValueListenable<ImageTransfer>? _full, _thumb;
  CachedForumImage? _candidate, _failed;
  ImageProvider<Object>? _provider;
  bool _isOriginal = false, _fadeStarted = false, _fadeScheduled = false;
  ImageTransferPhase? _phase;
  ui.Image? _previewFrame;
  Size _viewport = Size.zero;

  _DarkroomGestureState? get _gesture => _gestureKey.currentState;
  double get scale => _gesture?.gestureDetails?.totalScale ?? 1;
  ImageDimensions? get _dimensions => _candidate?.info.dimensions;
  double get _fitWidth {
    final dimensions = _dimensions;
    if (dimensions == null || _viewport.isEmpty) return 1;
    final fit = math.min(
      _viewport.width,
      _viewport.height * dimensions.width / dimensions.height,
    );
    return (_viewport.width / fit).clamp(1, _maxScale);
  }

  double get _maxScale {
    final dimensions = _dimensions;
    if (dimensions == null || _viewport.isEmpty) return 4;
    final fit = math.min(
      _viewport.width,
      _viewport.height * dimensions.width / dimensions.height,
    );
    return (dimensions.width / fit * 2).clamp(4, 12);
  }

  @override
  void initState() {
    super.initState();
    final store = widget.store;
    if (store == null || widget.imageBuilder != null) return;
    final source = widget.item.source;
    store.register(source);
    _full = store.watch(source.fullUrl)..addListener(_updated);
    final thumb = store.thumbnailUrl(source);
    if (thumb != null) _thumb = store.watch(thumb)..addListener(_updated);
    _selectImage();
  }

  void _updated() {
    final next = _full?.value.image ?? _thumb?.value.image;
    final phase = _full?.value.phase;
    if ((next == null || next == _candidate) && _phase == phase) return;
    _phase = phase;
    setState(_selectImage);
  }

  void _selectImage() {
    final original = _full?.value.image;
    final preview = _thumb?.value.image;
    final next = original ?? preview;
    if (next == null || next == _candidate || next == _failed) return;
    _candidate = next;
    _isOriginal = original != null;
    final store = widget.store!;
    store.touch(next);
    _provider = _isOriginal
        ? _originalProvider(store, next)
        : store.previewProvider(next);
    if (_isOriginal && _previewFrame != null) {
      _fadeStarted = false;
      _fade.value = 0;
    }
  }

  /// Longest side most GPUs hold in one texture. The engine clamps each side
  /// on its own beyond the real limit, which would squash the picture.
  static const _maxTextureSide = 8192;

  static bool _exceedsTexture(CachedForumImage image) {
    final (:width, :height) = image.info.dimensions;
    return math.max(width, height) > _maxTextureSide;
  }

  static ImageProvider<Object> _originalProvider(
    ForumImageStore store,
    CachedForumImage image,
  ) {
    if (!_exceedsTexture(image)) return store.provider(image);
    // Sharp strips cover for the smaller overview of a tall picture.
    final (:width, :height) = image.info.dimensions;
    return height > width
        ? store.provider(image, height: ForumImageRegions.overviewHeight)
        : store.provider(image, width: _maxTextureSide);
  }

  /// Covers a reduced overview with strips as sharp as the current zoom needs.
  Widget _withDetail(
    BuildContext context,
    Widget child,
    ExtendedImageGestureState? gesture,
  ) {
    final image = _candidate;
    if (!_isOriginal ||
        image == null ||
        gesture == null ||
        _viewport.isEmpty ||
        !_exceedsTexture(image)) {
      return child;
    }
    final picture = GestureWidgetDelegateFromState.getRectFormState(
      Offset.zero & _viewport,
      gesture,
      copy: true,
    );
    final sample = ForumImageRegions.sampleFor(
      image,
      picture.width * MediaQuery.devicePixelRatioOf(context),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (sample != null)
          IgnorePointer(
            child: TallImageDetail(
              image: image,
              sample: sample,
              picture: picture,
              background: DejavuThemeTokens.of(
                context,
              ).scrimGallery.withValues(alpha: 1),
            ),
          ),
      ],
    );
  }

  void _releasePreview() {
    final preview = _previewFrame;
    _previewFrame = null;
    preview?.dispose();
  }

  // Only the visible slide may start recognition. Wait for its original,
  // including the cached path, to have decoded and painted successfully.
  void _recognize() {
    final service = widget.ocr;
    final original = _candidate;
    if (service == null || original == null || !widget.isCurrent) return;
    final request = (service, service.selected, original);
    if (_requested == request) return;
    _requested = request;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _requested != request ||
          widget.ocr != service ||
          !widget.isCurrent ||
          !service.enabled ||
          service.selected != request.$2 ||
          !_isOriginal ||
          _candidate != original ||
          _full?.value.image != original ||
          _failed == original) {
        if (_requested == request) _requested = null;
        return;
      }
      unawaited(
        service.recognize(
          widget.item.url,
          original,
          origin: widget.item.ocrOrigin ?? widget.item.target?.ocrOrigin,
        ),
      );
    });
  }

  @override
  void didUpdateWidget(_GallerySlide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ocr != widget.ocr) _requested = null;
  }

  void _decoded(ExtendedImageState state) {
    final frame = state.extendedImageInfo?.image;
    if (!_isOriginal) {
      _previewFrame ??= frame?.clone();
      return;
    }
    if (frame != null && state.frameNumber != null) _recognize();
    if (_previewFrame == null ||
        _fadeStarted ||
        _fadeScheduled ||
        state.frameNumber == null) {
      return;
    }
    _fadeScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _fadeScheduled = false;
      _fadeStarted = true;
      final duration = imageTransitionDuration(context);
      if (duration == Duration.zero) {
        _fade.value = 1;
        _releasePreview();
      } else {
        _fade
            .animateTo(1, duration: duration, curve: Curves.easeOutCubic)
            .whenCompleteOrCancel(_releasePreview);
      }
    });
  }

  void _animateZoom(double target, {Offset? position, bool fromWheel = false}) {
    final gesture = _gesture;
    final geometry = context.findRenderObject();
    if (gesture == null || geometry is! RenderBox || !geometry.hasSize) return;
    if (!fromWheel) gesture._wheelTarget = null;
    final focal =
        position ?? geometry.localToGlobal(geometry.size.center(Offset.zero));
    target = target.clamp(1, _maxScale);
    final from = scale;
    _zoomAnimation.stop();
    final duration = imageTransitionDuration(context);
    void apply(double value) {
      if (gesture.mounted) gesture.applyZoom(value, focal);
    }

    if (duration == Duration.zero || (from - target).abs() < .001) {
      apply(target);
      return;
    }
    _zoomAnimation
      ..duration = duration
      ..value = 0;
    void tick() => apply(
      ui.lerpDouble(
        from,
        target,
        Curves.easeOutCubic.transform(_zoomAnimation.value),
      )!,
    );
    _zoomAnimation.addListener(tick);
    _zoomAnimation.forward().whenCompleteOrCancel(
      () => _zoomAnimation.removeListener(tick),
    );
  }

  void stepZoom(double factor) => _animateZoom(scale * factor);
  void resetZoom() => _animateZoom(1);
  void fitWidth() => _animateZoom(_fitWidth);

  Widget _hero(Widget child) => HeroMode(
    enabled:
        widget.isCurrent &&
        scale <= 1.02 &&
        !MediaQuery.disableAnimationsOf(context),
    child: Hero(
      tag: widget.item.heroTag,
      curve: Curves.easeInOutCubic,
      createRectTween: (begin, end) => RectTween(begin: begin, end: end),
      child: child,
    ),
  );

  Widget _empty({bool failed = false}) {
    final tokens = DejavuThemeTokens.of(context);
    return Center(
      child: failed
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  FLucideIcons.imageOff,
                  color: tokens.inkSecondary,
                  size: 22,
                ),
                const SizedBox(height: 10),
                EditorialButton(
                  label: '重试原图',
                  compact: true,
                  variant: EditorialButtonVariant.subtle,
                  onPressed: widget.reload,
                ),
              ],
            )
          : const SizedBox.expand(),
    );
  }

  @override
  void dispose() {
    _full?.removeListener(_updated);
    _thumb?.removeListener(_updated);
    _fade.dispose();
    _zoomAnimation.dispose();
    _releasePreview();
    super.dispose();
  }

  Widget _pendingSurface(Widget child) {
    final pager = context
        .findAncestorStateOfType<ExtendedImageGesturePageViewState>();
    return ExtendedImageSlidePageHandler(
      heroBuilderForSlidingPage: _hero,
      child: pager == null
          ? child
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragDown: pager.onDragDown,
              onHorizontalDragStart: pager.onDragStart,
              onHorizontalDragUpdate: pager.onDragUpdate,
              onHorizontalDragEnd: pager.onDragEnd,
              onHorizontalDragCancel: pager.onDragCancel,
              child: child,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final builder = widget.imageBuilder;
    if (builder != null) {
      return _pendingSurface(builder(context, widget.item));
    }
    final provider = _provider;
    if (provider == null) {
      return _pendingSurface(
        _empty(failed: _full?.value.phase == ImageTransferPhase.failed),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewport = constraints.biggest;
        return ExtendedImage(
          image: provider,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          mode: ExtendedImageMode.gesture,
          enableSlideOutPage: true,
          heroBuilderForSlidingPage: _hero,
          initGestureConfigHandler: (_) => GestureConfig(
            minScale: .8,
            maxScale: _maxScale,
            animationMinScale: .8,
            hitTestBehavior: HitTestBehavior.opaque,
            reverseMousePointerScrollDirection: true,
            gestureDetailsIsChanged: (details) =>
                widget.onScale(details?.totalScale ?? 1),
          ),
          onDoubleTap: (state) {
            final long =
                (_dimensions?.height ?? 0) > (_dimensions?.width ?? 1) * 1.35;
            final target = scale > 1.02
                ? 1.0
                : long && _fitWidth > 1.05
                ? _fitWidth
                : 2.2;
            _animateZoom(target, position: state.pointerDownPosition);
          },
          loadStateChanged: (state) {
            switch (state.extendedImageLoadState) {
              case LoadState.loading:
                state.returnLoadStateChangedWidget = true;
                return _pendingSurface(_empty());
              case LoadState.failed:
                final candidate = _candidate;
                if (candidate != null && _failed != candidate) {
                  _failed = candidate;
                  unawaited(widget.store?.invalidate(candidate));
                }
                state.returnLoadStateChangedWidget = true;
                return _pendingSurface(
                  Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_previewFrame != null)
                        RawImage(image: _previewFrame, fit: BoxFit.contain),
                      _empty(failed: _full?.value.pending != true),
                    ],
                  ),
                );
              case LoadState.completed:
                _decoded(state);
                return _DarkroomGesture(
                  state,
                  key: _gestureKey,
                  zoom: _animateZoom,
                  stopZoom: _zoomAnimation.stop,
                  selecting: () => selectionKey.currentState?._active ?? false,
                  imageBuilder: (image, {imageGestureState}) {
                    image = _withDetail(context, image, imageGestureState);
                    final service = widget.ocr;
                    if (service != null &&
                        _isOriginal &&
                        imageGestureState != null) {
                      image = ValueListenableBuilder<OcrState>(
                        valueListenable: service.watch(widget.item.url),
                        child: image,
                        builder: (_, state, child) {
                          final document = state.document;
                          if (document == null || document.lines.isEmpty) {
                            return child!;
                          }
                          return _OcrOverlay(
                            key: selectionKey,
                            document: document,
                            gesture: imageGestureState,
                            viewport: _viewport,
                            onSelection: widget.onSelection,
                            child: child!,
                          );
                        },
                      );
                    }
                    final preview = _previewFrame;
                    if (preview == null ||
                        !_isOriginal ||
                        (_fade.value == 0 && state.frameNumber == null)) {
                      return image;
                    }
                    return AnimatedBuilder(
                      animation: _fade,
                      child: image,
                      builder: (context, child) => _fade.isCompleted
                          ? child!
                          : Stack(
                              fit: StackFit.expand,
                              children: [
                                ExtendedRawImage(
                                  image: preview,
                                  fit: BoxFit.contain,
                                  gestureDetails: GestureDetails(
                                    totalScale:
                                        imageGestureState
                                            ?.gestureDetails
                                            ?.totalScale ??
                                        1,
                                    offset:
                                        imageGestureState
                                            ?.gestureDetails
                                            ?.offset ??
                                        Offset.zero,
                                    gestureDetails:
                                        imageGestureState?.gestureDetails,
                                  ),
                                ),
                                Opacity(opacity: _fade.value, child: child),
                              ],
                            ),
                    );
                  },
                );
            }
          },
        );
      },
    );
  }
}

class _DarkroomGesture extends ExtendedImageGesture {
  const _DarkroomGesture(
    super.extendedImageState, {
    required super.key,
    required super.imageBuilder,
    required this.zoom,
    required this.stopZoom,
    required this.selecting,
  });

  final void Function(double scale, {Offset? position, bool fromWheel}) zoom;
  final VoidCallback stopZoom;
  final bool Function() selecting;

  @override
  ExtendedImageGestureState createState() => _DarkroomGestureState();
}

class _DarkroomGestureState extends ExtendedImageGestureState {
  ExtendedImageGesturePageViewState? _pager;
  bool _applyingZoom = false, _wheel = false, _pinch = false;
  Axis? _axis;
  double? _wheelTarget;

  _DarkroomGesture get _controls => widget as _DarkroomGesture;
  double get _scale => gestureDetails?.totalScale ?? 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pager = context
        .findAncestorStateOfType<ExtendedImageGesturePageViewState>();
  }

  void applyZoom(double scale, Offset focal) {
    _applyingZoom = true;
    try {
      handleDoubleTap(scale: scale, doubleTapPosition: focal);
      if (scale == 1 && gestureDetails?.offset != Offset.zero) {
        gestureDetails = GestureDetails(
          totalScale: 1,
          offset: Offset.zero,
          gestureDetails: gestureDetails,
        );
      }
    } finally {
      _applyingZoom = false;
    }
  }

  @override
  void handleScaleStart(ScaleStartDetails details) {
    if (!_applyingZoom && details.pointerCount > 0) {
      _controls.stopZoom();
      _wheelTarget = null;
      _axis = null;
      _pinch = details.pointerCount > 1;
    }
    super.handleScaleStart(details);
  }

  @override
  void handleScaleUpdate(ScaleUpdateDetails details) {
    if (_applyingZoom) {
      super.handleScaleUpdate(details);
      return;
    }
    if (details.pointerCount == 0 && details.scale != 1) {
      // extended_image routes mouse wheel events through this method.
      _wheel = true;
      _wheelTarget = ((_wheelTarget ?? _scale) * details.scale).clamp(
        1.0,
        imageGestureConfig?.maxScale ?? 4,
      );
      _controls.zoom(
        _wheelTarget!,
        position: details.focalPoint,
        fromWheel: true,
      );
      return;
    }
    final pager = _pager;
    final slide = extendedImageSlidePageState;
    final delta = details.focalPointDelta;
    if (details.pointerCount > 1 || details.scale != 1) {
      _pinch = true;
      if (pager?.isDraging ?? false) pager?.onDragCancel();
    }
    // At fit, selection owns the page. Never forward a stray drag to
    // slide-to-dismiss, including the remaining finger after a pinch.
    if (_controls.selecting() && _scale <= 1.02 && details.scale == 1) return;
    if (!_pinch && _scale <= 1.02 && details.pointerCount == 1) {
      if (delta != Offset.zero) {
        _axis ??= delta.dx.abs() > delta.dy.abs()
            ? Axis.horizontal
            : Axis.vertical;
      }
      if (_axis == Axis.horizontal && pager != null) {
        if (!pager.isDraging) {
          pager.onDragDown(DragDownDetails(globalPosition: details.focalPoint));
          pager.onDragStart(
            DragStartDetails(globalPosition: details.focalPoint),
          );
        }
        pager.onDragUpdate(
          DragUpdateDetails(
            globalPosition: details.focalPoint,
            delta: Offset(delta.dx, 0),
            primaryDelta: delta.dx,
          ),
        );
        return;
      }
      if (_axis == Axis.vertical && slide != null) {
        slide.slide(Offset(0, delta.dy), extendedImageGestureState: this);
        return;
      }
    }
    super.handleScaleUpdate(details);
  }

  @override
  void handleScaleEnd(ScaleEndDetails details) {
    if (_wheel) {
      _wheel = false;
      return;
    }
    final pager = _pager;
    if (pager?.isDraging ?? false) {
      final dx = details.velocity.pixelsPerSecond.dx;
      pager!.onDragEnd(
        DragEndDetails(
          velocity: Velocity(pixelsPerSecond: Offset(dx, 0)),
          primaryVelocity: dx,
        ),
      );
      return;
    }
    if (_scale < 1 && extendedImageSlidePageState?.isSliding != true) {
      _controls.zoom(1);
      return;
    }
    super.handleScaleEnd(details);
  }
}
