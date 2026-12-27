import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../core/forum_image_regions.dart';
import '../../core/forum_image_store.dart';

/// Paints sharp strips of a long picture over its reduced overview.
///
/// The overview is one texture whose height is capped, so the longer the
/// picture, the blurrier it gets. This layer decodes only the strips near the
/// visible part, one at a time, and releases the rest. Wherever a strip is
/// missing the overview shows through.
class TallImageDetail extends StatefulWidget {
  const TallImageDetail({
    required this.image,
    required this.sample,
    required this.background,
    this.picture,
    this.slotKey,
    this.updates,
    this.colorFilter,
    super.key,
  });

  final CachedForumImage image;
  final int sample;

  /// Painted behind each strip, so the blurry overview does not show through a
  /// transparent picture.
  final Color background;

  /// Where the whole picture lies within this layer. Defaults to all of it.
  final Rect? picture;

  /// The clipped window this layer is seen through. Defaults to its own box.
  final GlobalKey? slotKey;

  /// Fires when the picture may have moved without this widget rebuilding.
  final Listenable? updates;

  final ColorFilter? colorFilter;

  @override
  State<TallImageDetail> createState() => TallImageDetailState();
}

class TallImageDetailState extends State<TallImageDetail> {
  /// Decoded rows per strip, below the smallest common texture limit.
  static const _stripRows = 1024;

  final _strips = _Strips();
  late ForumImageRegions _regions = ForumImageRegions(widget.image);
  bool _scheduled = false, _loading = false, _failed = false;

  int get _height => widget.image.info.dimensions.height;
  int get _span => _stripRows * widget.sample;

  @visibleForTesting
  Iterable<int> get loadedRows => _strips.images.keys.map((i) => i * _span);

  @visibleForTesting
  bool get settled => !_scheduled && !_loading;

  @override
  void initState() {
    super.initState();
    widget.updates?.addListener(_schedule);
    _schedule();
  }

  @override
  void didUpdateWidget(TallImageDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.updates != widget.updates) {
      oldWidget.updates?.removeListener(_schedule);
      widget.updates?.addListener(_schedule);
    }
    if (oldWidget.image != widget.image) {
      _regions = ForumImageRegions(widget.image);
      _failed = false;
    }
    if (oldWidget.image != widget.image || oldWidget.sample != widget.sample) {
      _strips.retain((_) => false);
    }
    _schedule();
  }

  @override
  void dispose() {
    widget.updates?.removeListener(_schedule);
    _strips.dispose();
    super.dispose();
  }

  // Positions are only final once the frame has been painted.
  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) _refresh();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// The visible part of the picture in source rows, or null when offscreen.
  ({double top, double bottom})? _visibleRows() {
    final box = context.findRenderObject();
    final slot = widget.slotKey == null
        ? box
        : widget.slotKey!.currentContext?.findRenderObject();
    if (box is! RenderBox ||
        slot is! RenderBox ||
        !box.attached ||
        !box.hasSize ||
        !slot.hasSize) {
      return null;
    }
    final picture = widget.picture ?? Offset.zero & box.size;
    if (picture.isEmpty) return null;
    final viewport = RenderAbstractViewport.maybeOf(slot);
    var window = MatrixUtils.transformRect(
      slot.getTransformTo(viewport),
      Offset.zero & slot.size,
    );
    if (viewport != null) window = window.intersect(viewport.paintBounds);
    final top = box.localToGlobal(picture.topLeft, ancestor: viewport).dy;
    final rows = _height / picture.height;
    final from = math.max(0.0, (window.top - top) * rows);
    final to = math.min(_height.toDouble(), (window.bottom - top) * rows);
    return to > from ? (top: from, bottom: to) : null;
  }

  void _refresh() {
    final visible = _visibleRows();
    if (visible == null) {
      _strips.retain((_) => false);
      _regions.release();
      // A picture that comes back into view gets another chance.
      _failed = false;
      return;
    }
    final last = (_height - 1) ~/ _span;
    // Start on the next strip half a strip early, and let go one later than
    // that, so scrolling back and forth over an edge does not decode again.
    final from = math.max(0, ((visible.top - _span / 2) / _span).floor());
    final to = math.min(last, ((visible.bottom + _span / 2) / _span).floor());
    _strips.retain((index) => index >= from - 1 && index <= to + 1);
    if (_loading || _failed) return;
    final centre = (visible.top + visible.bottom) / 2 / _span - .5;
    int? next;
    for (var index = from; index <= to; index++) {
      if (_strips.images.containsKey(index)) continue;
      if (next == null || (index - centre).abs() < (next - centre).abs()) {
        next = index;
      }
    }
    if (next != null) unawaited(_load(next));
  }

  Future<void> _load(int index) async {
    final regions = _regions, sample = widget.sample, span = _span;
    _loading = true;
    ui.Image? strip;
    var failed = false;
    try {
      strip = await regions.decode(
        index * span,
        math.min(_height, (index + 1) * span),
        sample: sample,
      );
    } catch (error) {
      // The overview stays on screen, so a failed strip costs only sharpness.
      failed = true;
      debugPrint('long image strip failed: ${error.runtimeType}');
    }
    _loading = false;
    if (!mounted || regions != _regions || sample != widget.sample) {
      strip?.dispose();
      if (mounted) _schedule();
      return;
    }
    _failed = failed;
    if (strip != null) _strips.add(index, strip);
    // Drops this strip again if the reader has scrolled past it meanwhile.
    _schedule();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.infinite,
    painter: _StripPainter(
      _strips,
      _span / _height,
      widget.picture,
      widget.background,
      widget.colorFilter,
    ),
  );
}

class _Strips extends ChangeNotifier {
  final images = <int, ui.Image>{};

  void add(int index, ui.Image image) {
    images.remove(index)?.dispose();
    images[index] = image;
    notifyListeners();
  }

  void retain(bool Function(int index) keep) {
    final dropped = images.keys.where((index) => !keep(index)).toList();
    if (dropped.isEmpty) return;
    for (final index in dropped) {
      images.remove(index)?.dispose();
    }
    notifyListeners();
  }

  @override
  void dispose() {
    for (final image in images.values) {
      image.dispose();
    }
    images.clear();
    super.dispose();
  }
}

class _StripPainter extends CustomPainter {
  _StripPainter(
    this.strips,
    this.fraction,
    this.picture,
    this.background,
    this.colorFilter,
  ) : super(repaint: strips);

  final _Strips strips;

  /// Height of one strip relative to the whole picture.
  final double fraction;
  final Rect? picture;
  final Color background;
  final ColorFilter? colorFilter;

  @override
  void paint(Canvas canvas, Size size) {
    if (strips.images.isEmpty) return;
    final picture = this.picture ?? Offset.zero & size;
    final backdrop = Paint()
      ..color = background
      ..isAntiAlias = false;
    // Hard edges: a soft one would let the overview tint every joint.
    final paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = colorFilter
      ..isAntiAlias = false;
    final height = picture.height * fraction;
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    for (final MapEntry(key: index, value: image) in strips.images.entries) {
      final target = Rect.fromLTRB(
        picture.left,
        picture.top + index * height,
        picture.right,
        math.min(picture.bottom, picture.top + (index + 1) * height),
      );
      canvas
        ..drawRect(target, backdrop)
        ..drawImageRect(
          image,
          Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
          target,
          paint,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StripPainter oldDelegate) =>
      strips != oldDelegate.strips ||
      fraction != oldDelegate.fraction ||
      picture != oldDelegate.picture ||
      background != oldDelegate.background ||
      colorFilter != oldDelegate.colorFilter;
}
