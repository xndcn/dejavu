part of 'image_gallery_page.dart';

/// Pixel edges come from the recognizer. Keep line ranges in reading order
/// even when the image moves, zooms, or contains supplementary Unicode.
class _GlyphLine {
  _GlyphLine(this.line, this.start) : runes = line.text.runes.toList();
  final OcrLine line;
  final int start;
  final List<int> runes;
  int get end => start + runes.length - 1;
  late final List<double> _edges = _alignedEdges();
  Rect get rect =>
      Rect.fromLTRB(_edges.first, line.rect.top, _edges.last, line.rect.bottom);

  // A correction often deletes a leading or trailing icon. Do not stretch
  // the remaining text across that icon or shift the unaffected characters.
  List<double> _alignedEdges() {
    final x = line.edges, n = runes.length;
    if (n == x.length - 1) return x;
    final original = line.original.runes.toList();
    var prefix = 0, suffix = 0;
    final common = math.min(n, original.length);
    while (prefix < common && runes[prefix] == original[prefix]) {
      prefix++;
    }
    while (suffix + prefix < common &&
        runes[n - 1 - suffix] == original[original.length - 1 - suffix]) {
      suffix++;
    }
    if (suffix == n) return x.sublist(original.length - n);
    if (prefix == n) return x.sublist(0, n + 1);
    // A pure insertion has no source area. Borrow one neighbouring span.
    if (prefix + suffix == original.length) {
      if (prefix > 0) {
        prefix--;
      } else if (suffix > 0) {
        suffix--;
      }
    }
    final from = x[prefix], to = x[original.length - suffix];
    return [
      ...x.take(prefix + 1),
      for (var j = 1; j < n - prefix - suffix; j++)
        ui.lerpDouble(from, to, j / (n - prefix - suffix))!,
      if (prefix + suffix < n) to,
      ...x.skip(original.length - suffix + 1),
    ];
  }

  double edge(int index) => _edges[index];

  int hit(double x) {
    var lo = 0, hi = runes.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (x < edge(mid + 1)) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return start + lo;
  }

  Rect selection(int lo, int hi) => Rect.fromLTRB(
    edge(math.max(lo - start, 0)),
    rect.top,
    edge(math.min(hi - start + 1, runes.length)),
    rect.bottom,
  );
}

class _OcrOverlay extends StatefulWidget {
  const _OcrOverlay({
    required super.key,
    required this.document,
    required this.gesture,
    required this.viewport,
    required this.onSelection,
    required this.child,
  });
  final OcrDocument document;
  final ExtendedImageGestureState gesture;
  final Size viewport;
  final ValueChanged<bool> onSelection;
  final Widget child;

  @override
  State<_OcrOverlay> createState() => _OcrOverlayState();
}

class _OcrOverlayState extends State<_OcrOverlay>
    with SingleTickerProviderStateMixin {
  final _lines = <_GlyphLine>[];
  int _anchor = -1, _extent = -1;
  int get _lo => math.min(_anchor, _extent);
  int get _hi => math.max(_anchor, _extent);
  bool get _active => _anchor >= 0;
  Offset _dragBias = Offset.zero;
  Offset? _lastDrag;
  bool _ownsDrag = false;
  late final Ticker _scroll = createTicker(_scrollEdge);

  Rect get _image => GestureWidgetDelegateFromState.getRectFormState(
    Offset.zero & widget.viewport,
    widget.gesture,
    copy: true,
  );

  @override
  void initState() {
    super.initState();
    _indexLines();
  }

  @override
  void didUpdateWidget(_OcrOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.document != oldWidget.document) {
      _resetSelection();
      _indexLines();
    }
  }

  void _indexLines() {
    _lines.clear();
    var offset = 0;
    for (final line in widget.document.lines) {
      if (line.text.isEmpty) continue;
      final row = _GlyphLine(line, offset);
      _lines.add(row);
      offset += row.runes.length;
    }
  }

  void _resetSelection() {
    _endDrag();
    if (!_active) return;
    _anchor = _extent = -1;
    final notify = widget.onSelection;
    WidgetsBinding.instance.addPostFrameCallback((_) => notify(false));
  }

  @override
  void dispose() {
    _resetSelection();
    _scroll.dispose();
    super.dispose();
  }

  int _hit(Offset local, {bool nearest = false}) {
    final rect = _image;
    if (rect.isEmpty || _lines.isEmpty) return -1;
    final doc = widget.document;
    final x = (local.dx - rect.left) * doc.width / rect.width;
    final y = (local.dy - rect.top) * doc.height / rect.height;
    _GlyphLine? best;
    double score = double.infinity;
    for (final row in _lines) {
      final r = row.rect;
      final dx = x - x.clamp(r.left, r.right);
      final dy = y - y.clamp(r.top, r.bottom);
      if (!nearest && (dx.abs() > r.height * .4 || dy.abs() > r.height * .4)) {
        continue;
      }
      final distance = dy * dy + dx * dx * (nearest ? .02 : 1);
      if (distance < score) {
        best = row;
        score = distance;
      }
    }
    return best?.hit(x) ?? -1;
  }

  void _select(int anchor, int extent) {
    if (anchor == _anchor && extent == _extent) return;
    final before = _active;
    setState(() {
      _anchor = anchor;
      _extent = extent;
    });
    if (before != _active) widget.onSelection(_active);
  }

  void _clear() {
    _endDrag();
    _select(-1, -1);
  }

  void selectAll() {
    if (_lines.isNotEmpty) _select(0, _lines.last.end);
  }

  Iterable<_GlyphLine> get _selected =>
      _lines.where((r) => r.end >= _lo && r.start <= _hi);

  final _copyKey = GlobalKey<_CopyPillState>();
  void copy() => unawaited(_copyKey.currentState?.copy());

  String _selectedText() {
    final result = StringBuffer();
    Rect? previous;
    for (final row in _selected) {
      if (previous != null) {
        result.write(widget.document.separator(previous, row.line.rect));
      }
      result.write(
        String.fromCharCodes(
          row.runes,
          math.max(_lo - row.start, 0),
          math.min(_hi - row.start + 1, row.runes.length),
        ),
      );
      previous = row.line.rect;
    }
    return result.toString();
  }

  void _start(Offset local) {
    final index = _hit(local);
    _ownsDrag = index >= 0;
    if (!_ownsDrag) return;
    _dragBias = Offset.zero;
    _select(index, index);
  }

  void _move(Offset local) {
    if (!_active || !_ownsDrag) return;
    _lastDrag = local;
    final index = _hit(local + _dragBias, nearest: true);
    if (index >= 0) _select(_anchor, index);
    if (!_scroll.isActive) _scroll.start();
  }

  void _endDrag() {
    _ownsDrag = false;
    _lastDrag = null;
    _scroll.stop();
  }

  void _scrollEdge(Duration _) {
    final p = _lastDrag;
    final gesture = widget.gesture;
    final details = gesture.gestureDetails;
    if (p == null || details == null || (details.totalScale ?? 1) <= 1) {
      _scroll.stop();
      return;
    }
    final r = _image;
    // Scroll from the real finger position. The offset to the glyph
    // centre can exceed the entire hot zone at high magnification.
    final safe = MediaQuery.paddingOf(context);
    double delta(
      double pos,
      double length,
      double low,
      double high,
      double before,
      double after,
    ) {
      if (pos < before + 32 && low < 0) return math.min(7.0, -low);
      if (pos > length - after - 32 && high > length) {
        return -math.min(7.0, high - length);
      }
      return 0;
    }

    final shift = Offset(
      delta(
        p.dx,
        widget.viewport.width,
        r.left,
        r.right,
        safe.left,
        safe.right,
      ),
      delta(
        p.dy,
        widget.viewport.height,
        r.top,
        r.bottom,
        safe.top,
        safe.bottom,
      ),
    );
    if (shift == Offset.zero) {
      _scroll.stop();
      return;
    }
    gesture.gestureDetails = GestureDetails(
      totalScale: details.totalScale,
      offset: (details.offset ?? Offset.zero) + shift,
      gestureDetails: details,
    );
    final index = _hit(p + _dragBias, nearest: true);
    if (index >= 0) _select(_anchor, index);
  }

  Widget _handle(Rect glyph, bool start, Color color) {
    final x = start ? glyph.left : glyph.right;
    final y = start ? glyph.top : glyph.bottom;
    final label = start ? '选区起点' : '选区终点';
    return Positioned(
      left: x - 20,
      top: y - (start ? 34 : 6),
      width: 40,
      height: 40,
      child: Semantics(
        label: label,
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeLeftRight,
          child: RawGestureDetector(
            key: Key(start ? 'ocr_start' : 'ocr_end'),
            behavior: HitTestBehavior.opaque,
            gestures: {
              _HandleDrag: GestureRecognizerFactoryWithHandlers<_HandleDrag>(
                _HandleDrag.new,
                (g) {
                  g.dragStartBehavior = DragStartBehavior.down;
                  g.onStart = (d) {
                    final target = Offset(
                      x + (start ? 1 : -1),
                      glyph.center.dy,
                    );
                    _ownsDrag = true;
                    _dragBias = target - _local(d.globalPosition);
                    if (start) {
                      _select(_hi, _lo);
                    } else {
                      _select(_lo, _hi);
                    }
                  };
                  g.onUpdate = (d) => _move(_local(d.globalPosition));
                  g.onCancel = _endDrag;
                  g.onEnd = (_) => _endDrag();
                },
              ),
            },
            child: Align(
              alignment: Alignment(0, start ? .34 : -.34),
              child: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  border: Border.all(
                    color: DejavuThemeTokens.of(context).bgCanvas,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Offset _local(Offset global) =>
      (context.findRenderObject()! as RenderBox).globalToLocal(global);

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final rects = <Rect>[];
    if (_active) {
      final image = _image;
      final sx = image.width / widget.document.width;
      final sy = image.height / widget.document.height;
      for (final row in _selected) {
        final r = row.selection(_lo, _hi);
        rects.add(
          Rect.fromLTRB(
            image.left + sx * r.left,
            image.top + sy * r.top,
            image.left + sx * r.right,
            image.top + sy * r.bottom,
          ),
        );
      }
    }
    final highlight = tokens.accentPrimary;
    return PopScope<void>(
      canPop: !_active,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _active) _clear();
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          RawGestureDetector(
            gestures: {
              _TextPress: GestureRecognizerFactoryWithHandlers<_TextPress>(
                _TextPress.new,
                (g) {
                  g.onLongPressStart = (d) => _start(d.localPosition);
                  g.onLongPressMoveUpdate = (d) => _move(d.localPosition);
                  g.onLongPressEnd = (_) => _endDrag();
                  g.onLongPressCancel = _endDrag;
                },
              ),
              _MouseTextDrag:
                  GestureRecognizerFactoryWithHandlers<_MouseTextDrag>(
                    _MouseTextDrag.new,
                    (g) {
                      g.accept = (offset) => _hit(offset) >= 0;
                      g.onStart = (d) => _start(d.localPosition);
                      g.onUpdate = (d) => _move(d.localPosition);
                      g.onEnd = (_) => _endDrag();
                      g.onCancel = _endDrag;
                    },
                  ),
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _active ? _clear : null,
              child: RepaintBoundary(child: widget.child),
            ),
          ),
          if (rects.isNotEmpty) ...[
            IgnorePointer(
              child: CustomPaint(painter: _HighlightPainter(rects, highlight)),
            ),
            _handle(rects.first, true, highlight),
            _handle(rects.last, false, highlight),
            SafeArea(
              child: Align(
                alignment:
                    (_extent == _hi ? rects.last : rects.first).center.dy >
                        widget.viewport.height / 2
                    ? Alignment.topCenter
                    : Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Material(
                    color: tokens.bgSurface,
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _CopyPill(
                            key: _copyKey,
                            label: '复制',
                            text: _selectedText,
                          ),
                          _GalleryPill(label: '全选', onTap: selectAll),
                          _GalleryIcon(FLucideIcons.x, '退出选字', _clear),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A fine adjustment can be smaller than the image's pan threshold. A pointer
/// that starts directly on a handle should move it even by a single pixel.
class _HandleDrag extends PanGestureRecognizer {
  @override
  bool hasSufficientGlobalDistanceToAccept(
    ui.PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => globalDistanceMoved != 0;
}

/// A slow pinch must not satisfy the single-finger long press deadline.
class _TextPress extends LongPressGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (state == GestureRecognizerState.possible) {
      resolve(GestureDisposition.rejected);
      return;
    }
    super.addAllowedPointer(event);
  }
}

class _MouseTextDrag extends PanGestureRecognizer {
  @override
  bool hasSufficientGlobalDistanceToAccept(
    ui.PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => globalDistanceMoved.abs() >= 1;

  _MouseTextDrag()
    : super(supportedDevices: const {ui.PointerDeviceKind.mouse}) {
    dragStartBehavior = DragStartBehavior.down;
  }
  late bool Function(Offset) accept;
  @override
  bool isPointerAllowed(PointerEvent event) =>
      super.isPointerAllowed(event) && accept(event.localPosition);
}

class _HighlightPainter extends CustomPainter {
  _HighlightPainter(this.rects, this.color);
  final List<Rect> rects;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color.withValues(alpha: .35);
    final bounds = Offset.zero & size;
    for (final r in rects) {
      if (r.overlaps(bounds)) canvas.drawRect(r, paint);
    }
    paint.color = color;
    paint.strokeWidth = 2;
    final first = rects.first, last = rects.last;
    canvas.drawLine(first.topLeft, first.bottomLeft, paint);
    canvas.drawLine(last.topRight, last.bottomRight, paint);
  }

  @override
  bool shouldRepaint(_HighlightPainter oldDelegate) =>
      !listEquals(rects, oldDelegate.rects) || color != oldDelegate.color;
}
