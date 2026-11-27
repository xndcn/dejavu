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
  double _dragOffsetY = 0;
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
    super.dispose();
  }

  double get _dismissProgress => (_dragOffsetY.abs() / 240).clamp(0.0, 1.0);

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

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (_currentScale > 1.02) return;
    setState(() {
      _dragOffsetY += details.delta.dy;
    });
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (_currentScale > 1.02) return;
    final velocity = details.primaryVelocity ?? 0;
    if (_dragOffsetY.abs() > 100 || velocity.abs() > 600) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() => _dragOffsetY = 0);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final current = widget.items[_currentIndex];
    final scrimOpacity = (0.96 - _dismissProgress * 0.76).clamp(0.20, 0.96);
    final dragScale = (1.0 - _dismissProgress * 0.14).clamp(0.86, 1.0);

    final topHideOffset = -(MediaQuery.paddingOf(context).top + 96);
    final showDesktopArrows =
        DejavuMotion.isDesktopPlatform() &&
        widget.items.length > 1 &&
        _chromeVisible &&
        _dragOffsetY == 0;

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Scaffold(
        backgroundColor: tokens.scrimGallery.withValues(alpha: scrimOpacity),
        body: Stack(
          children: <Widget>[
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => setState(() => _chromeVisible = !_chromeVisible),
              onVerticalDragUpdate: _onVerticalDragUpdate,
              onVerticalDragEnd: _onVerticalDragEnd,
              child: Transform.translate(
                offset: Offset(0, _dragOffsetY),
                child: Transform.scale(
                  scale: dragScale,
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
            ),
            if (showDesktopArrows && _currentIndex > 0)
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
            if (showDesktopArrows && _currentIndex < widget.items.length - 1)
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
              top: _chromeVisible && _dragOffsetY == 0 ? 0 : topHideOffset,
              left: 0,
              right: 0,
              child: Container(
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
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rPill,
                        ),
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
                          unawaited(
                            launchUrl(
                              uri,
                              mode: LaunchMode.externalApplication,
                            ),
                          );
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
                      icon: const Icon(
                        FLucideIcons.x,
                        size: 20,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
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
                  return null;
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
