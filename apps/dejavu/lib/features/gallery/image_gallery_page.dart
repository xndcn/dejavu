import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/forum_image_store.dart';
import '../../core/image_save_service.dart';
import '../ai_studio/ai_trajectory.dart';
import 'image_actions.dart';
import 'package:ai_core/ai_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../reader/image_reading_widgets.dart';
import 'image_progress.dart';

part 'gallery_chrome.dart';
part 'gallery_slide.dart';

final class GalleryImageItem {
  const GalleryImageItem({
    required this.url,
    required this.heroTag,
    this.thumbUrl,
    this.postId,
    this.floor,
    this.authorName,
    this.attachmentId,
    this.target,
    this.askFloor,
    this.referer,
  });

  final AiImageTarget? target;
  final VoidCallback? askFloor;
  final String url, heroTag;
  final String? thumbUrl, postId, authorName, attachmentId;
  final int? floor;
  final Uri? referer;

  ForumImageSource get source =>
      ForumImageSource(url, thumbUrl: thumbUrl, referer: referer);
}

typedef GalleryImageWidgetBuilder =
    Widget Function(BuildContext context, GalleryImageItem item);

class ImageGalleryPage extends StatefulWidget {
  const ImageGalleryPage({
    required this.items,
    super.key,
    this.initialIndex = 0,
    this.imageBuilder,
    this.store,
    this.saver,
  });

  final List<GalleryImageItem> items;
  final int initialIndex;
  final GalleryImageWidgetBuilder? imageBuilder;
  final ForumImageStore? store;
  final ImageSaveService? saver;

  static Future<void> open(
    BuildContext context, {
    required List<GalleryImageItem> items,
    int initialIndex = 0,
    GalleryImageWidgetBuilder? imageBuilder,
    ForumImageStore? store,
    ImageSaveService? saver,
  }) {
    if (items.isEmpty) return Future.value();
    return Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: DejavuMotion.expressive(context),
        reverseTransitionDuration: DejavuMotion.standard(context),
        pageBuilder: (_, animation, _) => FadeTransition(
          opacity: animation.drive(CurveTween(curve: Curves.easeOutCubic)),
          child: ImageGalleryPage(
            items: items,
            initialIndex: initialIndex,
            imageBuilder: imageBuilder,
            store: store,
            saver: saver,
          ),
        ),
      ),
    );
  }

  @override
  State<ImageGalleryPage> createState() => _ImageGalleryPageState();
}

class _ImageGalleryPageState extends State<ImageGalleryPage> {
  late final ExtendedPageController _pager;
  late int _index;
  final _dragging = ValueNotifier(false);
  final _zoom = ValueNotifier(1.0);
  final _galleryMessenger = GlobalKey<ScaffoldMessengerState>();
  final _slideKeys = <int, GlobalKey<_GallerySlideState>>{};
  final _saving = <int>{};
  final _saved = <int>{};
  bool _chrome = true;

  GalleryImageItem get _item => widget.items[_index];
  _GallerySlideState? get _slide => _slideKeys[_index]?.currentState;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.items.length - 1);
    _pager = ExtendedPageController(initialPage: _index);
    _activateCurrent();
  }

  void _activateCurrent() {
    final store = widget.store;
    if (store == null || widget.imageBuilder != null) return;
    unawaited(
      store.ensureThumbnail(_item.source, priority: ImagePriority.urgent),
    );
    store.setGalleryCurrent(_item.source, this, true);
  }

  void _retryCurrent() {
    final store = widget.store;
    if (store == null) return;
    unawaited(store.ensureFullImage(_item.source));
  }

  @override
  void dispose() {
    final source = _item.source;
    final store = widget.store;
    scheduleMicrotask(() => store?.setGalleryCurrent(source, this, false));
    _pager.dispose();
    _dragging.dispose();
    _zoom.dispose();
    super.dispose();
  }

  void _changePage(int index, {bool immediate = false}) {
    if (index < 0 || index >= widget.items.length || !_pager.hasClients) return;
    final duration = imageTransitionDuration(context);
    if (immediate || duration == Duration.zero) {
      _pager.jumpToPage(index);
    } else {
      unawaited(
        _pager.animateToPage(
          index,
          duration: duration,
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  bool _drawer = false;
  void _close() {
    unawaited(Navigator.of(context).maybePop());
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.escape:
        _close();
      case LogicalKeyboardKey.arrowLeft:
        _changePage(_index - 1);
      case LogicalKeyboardKey.arrowRight:
        _changePage(_index + 1);
      case LogicalKeyboardKey.equal:
      case LogicalKeyboardKey.add:
      case LogicalKeyboardKey.numpadAdd:
        _slide?.stepZoom(1.25);
      case LogicalKeyboardKey.minus:
      case LogicalKeyboardKey.numpadSubtract:
        _slide?.stepZoom(.8);
      case LogicalKeyboardKey.digit0:
      case LogicalKeyboardKey.numpad0:
        _slide?.resetZoom();
      case LogicalKeyboardKey.keyS:
        if (!HardwareKeyboard.instance.isControlPressed &&
            !HardwareKeyboard.instance.isMetaPressed) {
          unawaited(_save());
        }
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Future<void> _save() async {
    final saver = widget.saver;
    final index = _index;
    if (saver == null || _saving.contains(index) || _saved.contains(index)) {
      return;
    }
    final item = _item;
    final readerMessenger = ScaffoldMessenger.maybeOf(context);
    final readerTokens = DejavuThemeTokens.of(context);
    setState(() => _saving.add(index));
    final result = await saver.save(
      item.source,
      postId: item.postId,
      attachmentId: item.attachmentId,
    );
    if (mounted) {
      setState(() {
        _saving.remove(index);
        if (result is ImageSaved) _saved.add(index);
      });
    }
    final galleryMessenger =
        mounted && ModalRoute.of(context)?.isCurrent != false
        ? _galleryMessenger.currentState
        : null;
    showImageSaveFeedback(
      galleryMessenger ?? readerMessenger,
      result,
      galleryMessenger == null ? readerTokens : DejavuThemeTokens.xuanQi,
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = DejavuThemeFactory.materialTheme(DejavuThemeTokens.xuanQi);
    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme: dark.colorScheme,
        brightness: Brightness.dark,
        extensions: dark.extensions.values,
      ),
      child: ScaffoldMessenger(
        key: _galleryMessenger,
        child: Builder(builder: _darkroom),
      ),
    );
  }

  Widget _darkroom(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final store = widget.store;
    final desktop = DejavuMotion.isDesktopPlatform();
    final duration = imageTransitionDuration(context);
    final chromeAnimation = ModalRoute.of(context)?.animation?.drive(
      CurveTween(
        curve: MediaQuery.disableAnimationsOf(context)
            ? Curves.linear
            : const Interval(.32, 1, curve: DejavuMotion.standardCurve),
      ),
    );

    return Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: Scaffold(
        backgroundColor: tokens.bgCanvas.withValues(alpha: 0),
        body: Stack(
          fit: StackFit.expand,
          children: [
            ExtendedImageSlidePage(
              slideType: SlideType.wholePage,
              slideAxis: SlideAxis.vertical,
              resetPageDuration: duration,
              slidePageBackgroundHandler: (offset, _) =>
                  tokens.scrimGallery.withValues(
                    alpha:
                        tokens.scrimGallery.a *
                        (1 - (offset.dy.abs() / 240).clamp(0.0, 1.0) * .8),
                  ),
              slideScaleHandler:
                  (offset, {ExtendedImageSlidePageState? state}) =>
                      1 - (offset.dy.abs() / 240).clamp(0.0, 1.0) * .14,
              slideEndHandler:
                  (
                    offset, {
                    ExtendedImageSlidePageState? state,
                    ScaleEndDetails? details,
                  }) =>
                      offset.dy.abs() > 100 ||
                      (offset.dy.abs() > 4 &&
                          (details?.velocity.pixelsPerSecond.dy.abs() ?? 0) >
                              600),
              onSlidingPage: (slide) => _dragging.value = slide.offset.dy != 0,
              child: GestureDetector(
                onTap: () => setState(() => _chrome = !_chrome),
                behavior: HitTestBehavior.opaque,
                child: ExtendedImageGesturePageView.builder(
                  controller: _pager,
                  itemCount: widget.items.length,
                  allowImplicitScrolling: true,
                  physics: const BouncingScrollPhysics(),
                  canScrollPage: (_) => _zoom.value <= 1.02,
                  shouldAccpetHorizontalOrVerticalDrag: (_) =>
                      _zoom.value <= 1.02,
                  onPageChanged: (index) {
                    if (index == _index) return;
                    store?.setGalleryCurrent(_item.source, this, false);
                    setState(() {
                      _drawer = false;
                      _index = index;
                    });
                    _zoom.value = _slide?.scale ?? 1;
                    _activateCurrent();
                    unawaited(HapticFeedback.selectionClick());
                  },
                  itemBuilder: (context, index) => _GallerySlide(
                    key: _slideKeys.putIfAbsent(
                      index,
                      GlobalKey<_GallerySlideState>.new,
                    ),
                    item: widget.items[index],
                    store: store,
                    imageBuilder: widget.imageBuilder,
                    isCurrent: index == _index,
                    onScale: (scale) {
                      if (index == _index) _zoom.value = scale;
                    },
                    reload: _retryCurrent,
                  ),
                ),
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: _dragging,
              builder: (context, dragging, _) {
                final show = _chrome && !dragging;
                final overlays = Stack(
                  children: [
                    if (desktop && show && _index > 0)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: _GalleryIcon(
                          FLucideIcons.chevronLeft,
                          '上一张 (←)',
                          () => _changePage(_index - 1),
                        ),
                      ),
                    if (desktop && show && _index + 1 < widget.items.length)
                      Align(
                        alignment: Alignment.centerRight,
                        child: _GalleryIcon(
                          FLucideIcons.chevronRight,
                          '下一张 (→)',
                          () => _changePage(_index + 1),
                        ),
                      ),
                    Align(
                      alignment: Alignment.topCenter,
                      child: _GalleryFade(
                        show: show,
                        child: _topBar(context, desktop),
                      ),
                    ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: _GalleryFade(
                        show: show,
                        child: _bottomBar(desktop),
                      ),
                    ),
                    if (store != null && widget.imageBuilder == null)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: ValueListenableBuilder<ImageTransfer>(
                          valueListenable: store.watch(_item.url),
                          builder: (context, transfer, _) => _GalleryFade(
                            show: !_chrome && !dragging && transfer.pending,
                            child: ImageProgress(
                              key: const Key('gallery_immersive_progress'),
                              fraction: transfer.fraction,
                              animating:
                                  !_chrome && !dragging && transfer.pending,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
                return chromeAnimation == null
                    ? overlays
                    : FadeTransition(opacity: chromeAnimation, child: overlays);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _topBar(BuildContext context, bool desktop) {
    final type = DejavuTypography.of(context);
    final tokens = DejavuThemeTokens.of(context);
    return _GalleryGradient(
      top: true,
      child: Row(
        children: [
          PhotoBadge('图 ${_index + 1} / ${widget.items.length}'),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              [
                if (_item.floor != null) '#${_item.floor} 楼',
                ?_item.authorName,
              ].join(' · '),
              style: type.metaMono.copyWith(color: tokens.inkPrimary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (desktop) ...[
            _GalleryIcon(
              FLucideIcons.minus,
              '缩小 (-)',
              () => _slide?.stepZoom(.8),
            ),
            _GalleryIcon(
              FLucideIcons.plus,
              '放大 (+)',
              () => _slide?.stepZoom(1.25),
            ),
          ],
          _GalleryIcon(FLucideIcons.x, '关闭 (Esc)', _close),
        ],
      ),
    );
  }

  Widget _bottomBar(bool desktop) {
    final target = _item.target;
    if (target == null) return _controls(desktop, null);
    return Consumer(
      builder: (context, ref, _) {
        final ai = ImageActions(target, ref, _item.askFloor);
        // The shell sends Escape to Navigator.maybePop before the gallery's
        // own Focus handler. System back must peel off the same layer.
        final visible = _drawer && !ai.running && ai.reading != null;
        return PopScope<void>(
          canPop: !visible,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && visible) setState(() => _drawer = false);
          },
          child: _controls(desktop, ai),
        );
      },
    );
  }

  Widget _controls(bool desktop, ImageActions? ai) {
    const tokens = DejavuThemeTokens.xuanQi;
    final buttons = <Widget>[
      if (ai != null) ...[
        _GalleryPill(
          label: ai.running
              ? '取消读图'
              : ai.reading == null
              ? '✦ AI 读图'
              : _drawer
              ? '✦ 图注 ▴'
              : '✦ 图注 ▾',
          foreground: tokens.accentAi,
          background: tokens.accentAiSoft,
          onTap: () {
            if (ai.running) {
              ai.cancel();
              setState(() => _drawer = false);
              return;
            }
            if (ai.reading == null) {
              if (ai.read()) setState(() => _drawer = true);
            } else {
              setState(() => _drawer = !_drawer);
            }
          },
        ),
        _GalleryPill(
          label: '✦ 追问此图',
          foreground: tokens.accentAi,
          background: tokens.accentAiSoft,
          onTap: () {
            Navigator.of(context).pop();
            ai.ask();
          },
        ),
      ],
    ];

    final store = widget.store;
    final source = _item.source;
    final info = store?.imageInfo(source);
    return _GalleryGradient(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (ai != null)
            AnimatedSize(
              duration: DejavuMotion.standard(context),
              alignment: Alignment.bottomCenter,
              child: ai.running
                  ? switch (ai.progress) {
                      final p? => ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: aiStageCard(
                          p,
                          key: const Key('gallery_vision_stage'),
                        ),
                      ),
                      null => const EditorialAiHairline(
                        phase: EditorialAiProgressPhase.tooling,
                      ),
                    }
                  : _drawer && ai.reading != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: BackdropFilter(
                        filter: ui.ImageFilter.blur(sigmaX: 9, sigmaY: 9),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: MediaQuery.sizeOf(context).height * .32,
                            maxWidth: 680,
                          ),
                          child: SingleChildScrollView(
                            child: ImageArchive(
                              ai,
                              gallery: true,
                              onClose: () => setState(() => _drawer = false),
                            ),
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          if (store == null || widget.imageBuilder != null)
            Wrap(spacing: 6, children: buttons),
          if (store != null && widget.imageBuilder == null)
            ValueListenableBuilder<ImageTransfer>(
              valueListenable: store.watch(_item.url),
              builder: (context, transfer, _) {
                final dimensions =
                    transfer.image?.info.dimensions ??
                    store.imageInfo(source)?.dimensions;
                return ValueListenableBuilder<double>(
                  valueListenable: _zoom,
                  builder: (context, scale, _) => _GalleryControls(
                    buttons: buttons,
                    transfer: transfer,
                    dimensions: dimensions,
                    scale: scale,
                    desktop: desktop,
                    saving: _saving.contains(_index),
                    saved: _saved.contains(_index),
                    onSave: () => unawaited(_save()),
                    resetZoom: () => _slide?.resetZoom(),
                    fitWidth: () => _slide?.fitWidth(),
                    openBrowser: () => openImageInBrowser(_item.url),
                  ),
                );
              },
            )
          else if (info != null)
            Text(
              '${info.dimensions.width}×${info.dimensions.height}',
              style: DejavuTypography.of(context).metaMono,
            ),
          if (widget.items.length >= 2) ...[
            const SizedBox(height: 6),
            _Filmstrip(
              items: widget.items,
              selected: _index,
              store: widget.imageBuilder == null ? store : null,
              onSelected: (index) => _changePage(index, immediate: true),
            ),
          ],
        ],
      ),
    );
  }
}
