import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Descriptor for an image shown inside [ImageGalleryPage].
final class GalleryImageItem {
  const GalleryImageItem({
    required this.url,
    required this.heroTag,
    this.thumbUrl,
    this.postId,
    this.floor,
    this.authorName,
  });

  final String url;
  final String? thumbUrl;
  final String heroTag;
  final String? postId;
  final int? floor;
  final String? authorName;
}

typedef GalleryImageWidgetBuilder =
    Widget Function(BuildContext context, GalleryImageItem item);

/// Full-screen edge-to-edge darkroom image gallery with Hero transitions,
/// adjacent-page prebuilding (`allowImplicitScrolling`), zoom/pan, and
/// vertical drag-to-dismiss physics.
class ImageGalleryPage extends StatefulWidget {
  const ImageGalleryPage({
    required this.items,
    super.key,
    this.initialIndex = 0,
    this.imageBuilder,
  });

  final List<GalleryImageItem> items;
  final int initialIndex;
  final GalleryImageWidgetBuilder? imageBuilder;

  static Future<void> open(
    BuildContext context, {
    required List<GalleryImageItem> items,
    int initialIndex = 0,
    GalleryImageWidgetBuilder? imageBuilder,
  }) {
    if (items.isEmpty) return Future<void>.value();
    return Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: DejavuMotion.expressive(context),
        reverseTransitionDuration: DejavuMotion.standard(context),
        pageBuilder: (context, animation, secondaryAnimation) {
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            child: ImageGalleryPage(
              items: items,
              initialIndex: initialIndex.clamp(0, items.length - 1),
              imageBuilder: imageBuilder,
            ),
          );
        },
      ),
    );
  }

  @override
  State<ImageGalleryPage> createState() => _ImageGalleryPageState();
}

class _ImageGalleryPageState extends State<ImageGalleryPage> {
  late final ExtendedPageController _pageController;
  final FocusNode _focusNode = FocusNode();
  late int _currentIndex;
  bool _chromeVisible = true;
  final _slideKey = GlobalKey<ExtendedImageSlidePageState>();
  final _dragging = ValueNotifier<bool>(false);
  bool _cancelledDrag = false;
  double _currentScale = 1.0;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, widget.items.length - 1);
    _pageController = ExtendedPageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    _focusNode.dispose();
    _dragging.dispose();
    super.dispose();
  }

  void _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent) return;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).maybePop();
    } else if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
        _currentIndex < widget.items.length - 1) {
      unawaited(
        _pageController.nextPage(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        ),
      );
    } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
        _currentIndex > 0) {
      unawaited(
        _pageController.previousPage(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  // Loading indicators, custom slides and the area outside the image use
  // the same page motion as the loaded image's pan/zoom recognizer.
  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (_currentScale <= 1.02) {
      _slideKey.currentState?.slide(Offset(0, details.delta.dy));
    }
  }

  void _endDrag([DragEndDetails? details]) {
    _cancelledDrag = details == null;
    _slideKey.currentState?.endSlide(
      ScaleEndDetails(velocity: details?.velocity ?? Velocity.zero),
    );
    _cancelledDrag = false;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final current = widget.items[_currentIndex];

    final topHideOffset = -(MediaQuery.paddingOf(context).top + 96);
    final showDesktopArrows =
        DejavuMotion.isDesktopPlatform() &&
        widget.items.length > 1 &&
        _chromeVisible;

    final topBar = Container(
      padding: EdgeInsets.only(
        top: MediaQuery.paddingOf(context).top + 8,
        left: 14,
        right: 14,
        bottom: 12,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Colors.black.withValues(alpha: 0.72),
            Colors.transparent,
          ],
        ),
      ),
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            ),
            child: Text(
              '图 ${_currentIndex + 1} / ${widget.items.length}',
              style: type.metaMono.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              <String>[
                if (current.floor != null) '#${current.floor}',
                if (current.authorName != null) current.authorName!,
              ].join(' · '),
              style: type.metaMono.copyWith(
                color: Colors.white.withValues(alpha: 0.78),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            tooltip: '在浏览器中打开原图',
            onPressed: () {
              final uri = Uri.tryParse(current.url);
              if (uri != null) {
                unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
              }
            },
            icon: const Icon(
              FLucideIcons.externalLink,
              size: 18,
              color: Colors.white,
            ),
          ),
          IconButton(
            tooltip: '关闭 (Esc)',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(FLucideIcons.x, size: 20, color: Colors.white),
          ),
        ],
      ),
    );
    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          fit: StackFit.expand,
          children: [
            ExtendedImageSlidePage(
              key: _slideKey,
              slideType: SlideType.wholePage,
              slideAxis: SlideAxis.vertical,
              resetPageDuration: DejavuMotion.standard(context),
              slidePageBackgroundHandler: (offset, _) =>
                  tokens.scrimGallery.withValues(
                    alpha:
                        0.96 - (offset.dy.abs() / 240).clamp(0.0, 1.0) * 0.76,
                  ),
              slideScaleHandler:
                  (offset, {ExtendedImageSlidePageState? state}) =>
                      1 - (offset.dy.abs() / 240).clamp(0.0, 1.0) * 0.14,
              slideEndHandler:
                  (
                    offset, {
                    ExtendedImageSlidePageState? state,
                    ScaleEndDetails? details,
                  }) =>
                      !_cancelledDrag &&
                      (offset.dy.abs() > 100 ||
                          (details?.velocity.pixelsPerSecond.dy.abs() ?? 0) >
                              600),
              onSlidingPage: (slide) => _dragging.value = slide.offset.dy != 0,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => setState(() => _chromeVisible = !_chromeVisible),
                onVerticalDragUpdate: _onVerticalDragUpdate,
                onVerticalDragEnd: _endDrag,
                onVerticalDragCancel: _endDrag,
                child: ExtendedImageGesturePageView.builder(
                  controller: _pageController,
                  itemCount: widget.items.length,
                  scrollDirection: Axis.horizontal,
                  allowImplicitScrolling: true,
                  physics: const BouncingScrollPhysics(),
                  onPageChanged: (index) {
                    setState(() {
                      _currentIndex = index;
                      _currentScale = 1.0;
                    });
                    unawaited(HapticFeedback.selectionClick());
                  },
                  itemBuilder: (context, index) {
                    final item = widget.items[index];
                    return _GallerySlide(
                      item: item,
                      imageBuilder: widget.imageBuilder,
                      onScaleChanged: (scale) {
                        if (index == _currentIndex) {
                          _currentScale = scale;
                        }
                      },
                    );
                  },
                ),
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: _dragging,
              child: topBar,
              builder: (context, dragging, bar) => Stack(
                children: [
                  if (!dragging && showDesktopArrows && _currentIndex > 0)
                    Positioned(
                      left: 20,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: _GalleryNavArrow(
                          icon: FLucideIcons.chevronLeft,
                          tooltip: '上一张 (←)',
                          onTap: () => unawaited(
                            _pageController.previousPage(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (!dragging &&
                      showDesktopArrows &&
                      _currentIndex < widget.items.length - 1)
                    Positioned(
                      right: 20,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: _GalleryNavArrow(
                          icon: FLucideIcons.chevronRight,
                          tooltip: '下一张 (→)',
                          onTap: () => unawaited(
                            _pageController.nextPage(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                            ),
                          ),
                        ),
                      ),
                    ),
                  // Minimal darkroom top overlay bar
                  AnimatedPositioned(
                    duration: DejavuMotion.micro(context),
                    curve: DejavuMotion.microCurve,
                    top: _chromeVisible && !dragging ? 0 : topHideOffset,
                    left: 0,
                    right: 0,
                    child: bar!,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The image's scale recognizer can win a one-finger pan before the pager.
/// Hand horizontal motion directly to the pager at the original zoom level.
class _GalleryImageGesture extends ExtendedImageGesture {
  const _GalleryImageGesture(super.extendedImageState);

  @override
  ExtendedImageGestureState createState() => _GalleryImageGestureState();
}

class _GalleryImageGestureState extends ExtendedImageGestureState {
  ExtendedImageGesturePageViewState? _pager;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pager = context
        .findAncestorStateOfType<ExtendedImageGesturePageViewState>();
  }

  @override
  void handleScaleUpdate(ScaleUpdateDetails details) {
    final delta = details.focalPointDelta;
    // A Hero in flight is temporarily outside the pager.
    final pager = _pager;
    if (pager != null &&
        details.pointerCount == 1 &&
        details.scale == 1 &&
        (gestureDetails?.totalScale ?? 1) <= 1 &&
        extendedImageSlidePageState?.isSliding != true) {
      if (pager.isDraging || delta.dx.abs() > delta.dy.abs()) {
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
    }
    super.handleScaleUpdate(details);
  }
}

class _GallerySlide extends StatelessWidget {
  const _GallerySlide({
    required this.item,
    required this.onScaleChanged,
    this.imageBuilder,
  });

  final GalleryImageItem item;
  final ValueChanged<double> onScaleChanged;
  final GalleryImageWidgetBuilder? imageBuilder;

  @override
  Widget build(BuildContext context) {
    final child = imageBuilder != null
        ? imageBuilder!(context, item)
        : ExtendedImage.network(
            item.url,
            fit: BoxFit.contain,
            cache: true,
            mode: ExtendedImageMode.gesture,
            enableSlideOutPage: true,
            initGestureConfigHandler: (state) {
              return GestureConfig(
                minScale: 0.8,
                maxScale: 4.0,
                speed: 1.0,
                inertialSpeed: 100.0,
                initialScale: 1.0,
                inPageView: true,
                gestureDetailsIsChanged: (details) {
                  if (details?.totalScale != null) {
                    onScaleChanged(details!.totalScale!);
                  }
                },
              );
            },
            onDoubleTap: (state) {
              final next = (state.gestureDetails?.totalScale ?? 1.0) > 1.5
                  ? 1.0
                  : 2.2;
              state.handleDoubleTap(
                scale: next,
                doubleTapPosition: state.pointerDownPosition,
              );
            },
            loadStateChanged: (state) {
              switch (state.extendedImageLoadState) {
                case LoadState.loading:
                  return const Center(
                    child: EditorialPulseSkeleton(
                      width: 240,
                      height: 180,
                      borderRadius: DejavuThemeTokens.rMd,
                    ),
                  );
                case LoadState.failed:
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(
                          FLucideIcons.imageOff,
                          size: 28,
                          color: Colors.white70,
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          '原图加载失败',
                          style: TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                        const SizedBox(height: 10),
                        EditorialButton(
                          label: '重试',
                          compact: true,
                          variant: EditorialButtonVariant.subtle,
                          onPressed: state.reLoadImage,
                        ),
                      ],
                    ),
                  );
                case LoadState.completed:
                  return _GalleryImageGesture(state);
              }
            },
          );

    return Center(
      child: Hero(tag: item.heroTag, child: child),
    );
  }
}

class _GalleryNavArrow extends StatelessWidget {
  const _GalleryNavArrow({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.45),
        shape: CircleBorder(
          side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(icon, size: 22, color: Colors.white),
          ),
        ),
      ),
    );
  }
}
