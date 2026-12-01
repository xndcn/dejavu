import 'dart:math' as math;

/// Height-to-width ratio above which an image is classified as ultra-tall
/// (e.g., long screenshots / comics) and rendered standalone instead of inside
/// a merged contact-sheet group. Regular 9:16 portrait photos are 1.78.
const double kUltraTallHeightToWidth = 2.1;

/// Width-to-height ratio above which an image is classified as ultra-wide
/// (e.g., panoramas / ultrawide screenshots) and rendered standalone.
const double kUltraWideWidthToHeight = 2.4;

/// Default aspect ratio (`width / height`) assumed while an image's true
/// dimensions are not yet known.
const double kDefaultPlaceholderAspectRatio = 4 / 3;

/// Maximum number of tiles shown before a merged group folds behind a `+N`
/// overlay on the 9th tile.
const int kMaxFoldedGroupItems = 9;

/// Hairline gap between tiles inside a merged contact-sheet plate.
const double kPlateGap = 3.0;

/// Compact container width threshold (in logical pixels) separating mobile and
/// desktop contact-sheet sizing parameters.
const double kCompactImageLayoutWidth = 460.0;

/// Minimum and maximum clamped aspect ratios (`w / h`) used by the plate
/// geometry solvers so extreme values cannot collapse or blow up a tile.
const double _kMinSolvedAspectRatio = 0.50;
const double _kMaxSolvedAspectRatio = 2.35;

/// Input descriptor for one image in a consecutive run of `ImageBlock`s.
final class ImageLayoutInput {
  const ImageLayoutInput({required this.index, required this.aspectRatio});

  /// Zero-based index inside the original consecutive run.
  final int index;

  /// Natural `width / height` ratio, or `null` when dimensions are unknown.
  final double? aspectRatio;
}

/// Classification for a standalone image segment.
enum StandaloneImageKind { normal, ultraTall, ultraWide }

/// Sealed result of order-preserving segmentation over a consecutive image run.
sealed class ImageRunSegment {
  const ImageRunSegment();
}

/// A single image rendered full-width on its own.
final class StandaloneImageSegment extends ImageRunSegment {
  const StandaloneImageSegment({required this.index, required this.kind});

  final int index;
  final StandaloneImageKind kind;
}

/// Two or more regular images merged into an adaptive contact-sheet group.
final class GroupedImageSegment extends ImageRunSegment {
  const GroupedImageSegment({required this.indices})
    : assert(indices.length >= 2);

  final List<int> indices;
}

/// Returns whether a known `width / height` ratio qualifies as ultra-tall.
bool isUltraTallAspectRatio(double? aspectRatio) {
  if (aspectRatio == null || !aspectRatio.isFinite || aspectRatio <= 0) {
    return false;
  }
  return (1.0 / aspectRatio) > kUltraTallHeightToWidth;
}

/// Returns whether a known `width / height` ratio qualifies as ultra-wide.
bool isUltraWideAspectRatio(double? aspectRatio) {
  if (aspectRatio == null || !aspectRatio.isFinite || aspectRatio <= 0) {
    return false;
  }
  return aspectRatio > kUltraWideWidthToHeight;
}

/// Splits a consecutive run of images into standalone and grouped segments
/// while strictly preserving original posting order.
///
/// Images with unknown dimensions (`aspectRatio == null`) participate as
/// normal images until their real geometry arrives.
List<ImageRunSegment> segmentImageRun(List<ImageLayoutInput> items) {
  if (items.isEmpty) return const <ImageRunSegment>[];

  final segments = <ImageRunSegment>[];
  final buffer = <int>[];

  void flushBuffer() {
    if (buffer.isEmpty) return;
    if (buffer.length == 1) {
      segments.add(
        StandaloneImageSegment(
          index: buffer.first,
          kind: StandaloneImageKind.normal,
        ),
      );
    } else {
      segments.add(
        GroupedImageSegment(indices: List<int>.unmodifiable(buffer)),
      );
    }
    buffer.clear();
  }

  for (final item in items) {
    final ratio = item.aspectRatio;
    if (isUltraTallAspectRatio(ratio)) {
      flushBuffer();
      segments.add(
        StandaloneImageSegment(
          index: item.index,
          kind: StandaloneImageKind.ultraTall,
        ),
      );
    } else if (isUltraWideAspectRatio(ratio)) {
      flushBuffer();
      segments.add(
        StandaloneImageSegment(
          index: item.index,
          kind: StandaloneImageKind.ultraWide,
        ),
      );
    } else {
      buffer.add(item.index);
    }
  }

  flushBuffer();
  return List<ImageRunSegment>.unmodifiable(segments);
}

/// A single positioned tile within a solved contact-sheet plate.
final class ImageTileRect {
  const ImageTileRect({
    required this.index,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  /// Original index from the input descriptor.
  final int index;
  final double left;
  final double top;
  final double width;
  final double height;

  double get right => left + width;
  double get bottom => top + height;
}

/// Solved geometry for a merged image plate.
final class PostImageGroupLayout {
  const PostImageGroupLayout({
    required this.tiles,
    required this.width,
    required this.height,
  });

  final List<ImageTileRect> tiles;
  final double width;
  final double height;
}

double _effectiveRatio(double? aspectRatio) {
  if (aspectRatio == null || !aspectRatio.isFinite || aspectRatio <= 0) {
    return kDefaultPlaceholderAspectRatio;
  }
  return aspectRatio.clamp(_kMinSolvedAspectRatio, _kMaxSolvedAspectRatio);
}

bool _isPortrait(double r) => r <= 0.90;
bool _isLandscape(double r) => r >= 1.12;

/// Closed-form zero-crop asymmetric 3-up contact-sheet solver.
///
/// Covers all combinations of portrait, landscape, and square photos while
/// preserving strict `0 -> 1 -> 2` reading order.
PostImageGroupLayout solveThreeUpLayout(
  List<ImageLayoutInput> items, {
  required double containerWidth,
  double gap = kPlateGap,
}) {
  assert(items.length == 3);
  final w = math.max(containerWidth, gap * 2 + 3.0);
  final isCompact = w < kCompactImageLayoutWidth;

  final r0 = _effectiveRatio(items[0].aspectRatio);
  final r1 = _effectiveRatio(items[1].aspectRatio);
  final r2 = _effectiveRatio(items[2].aspectRatio);

  // Rule 1: Three portrait images -> single justified 3-column row [0 | 1 | 2].
  if (_isPortrait(r0) && _isPortrait(r1) && _isPortrait(r2)) {
    final availableW = w - 2 * gap;
    final sumR = r0 + r1 + r2;
    final h = (availableW / sumR).clamp(
      isCompact ? 130.0 : 210.0,
      isCompact ? 225.0 : 340.0,
    );
    final w0 = availableW * (r0 / sumR);
    final w1 = availableW * (r1 / sumR);
    final w2 = w - w0 - w1 - 2 * gap;
    return PostImageGroupLayout(
      width: w,
      height: h,
      tiles: List<ImageTileRect>.unmodifiable(<ImageTileRect>[
        ImageTileRect(
          index: items[0].index,
          left: 0,
          top: 0,
          width: w0,
          height: h,
        ),
        ImageTileRect(
          index: items[1].index,
          left: w0 + gap,
          top: 0,
          width: w1,
          height: h,
        ),
        ImageTileRect(
          index: items[2].index,
          left: w0 + gap + w1 + gap,
          top: 0,
          width: w2,
          height: h,
        ),
      ]),
    );
  }

  // Rule 2: First image is non-landscape & last two are not both portrait ->
  // Left hero [0] + Right stacked [1 / 2].
  if (!_isLandscape(r0) && !(_isPortrait(r1) && _isPortrait(r2))) {
    final k = (1.0 / r1) + (1.0 / r2);
    final wExact = ((w - gap) * k + gap) / ((1.0 / r0) + k);
    final wLeft = wExact.clamp(0.42 * w, 0.667 * w);
    final wRight = w - gap - wLeft;
    final hIdeal = ((wLeft / r0) + (wRight * k + gap)) / 2.0;
    final h = hIdeal.clamp(
      isCompact ? 190.0 : 250.0,
      isCompact ? 290.0 : 410.0,
    );
    final stackH = h - gap;
    final inv1 = 1.0 / r1;
    final inv2 = 1.0 / r2;
    final h1 = stackH * (inv1 / (inv1 + inv2));
    final h2 = stackH - h1;

    return PostImageGroupLayout(
      width: w,
      height: h,
      tiles: List<ImageTileRect>.unmodifiable(<ImageTileRect>[
        ImageTileRect(
          index: items[0].index,
          left: 0,
          top: 0,
          width: wLeft,
          height: h,
        ),
        ImageTileRect(
          index: items[1].index,
          left: wLeft + gap,
          top: 0,
          width: wRight,
          height: h1,
        ),
        ImageTileRect(
          index: items[2].index,
          left: wLeft + gap,
          top: h1 + gap,
          width: wRight,
          height: h2,
        ),
      ]),
    );
  }

  // Rule 3: First two are non-portrait & last is portrait ->
  // Left stacked [0 / 1] + Right tall hero [2].
  if (!_isPortrait(r0) && !_isPortrait(r1) && _isPortrait(r2)) {
    final k = (1.0 / r0) + (1.0 / r1);
    final wExact = ((w - gap) * k + gap) / ((1.0 / r2) + k);
    final wRight = wExact.clamp(0.42 * w, 0.667 * w);
    final wLeft = w - gap - wRight;
    final hIdeal = ((wRight / r2) + (wLeft * k + gap)) / 2.0;
    final h = hIdeal.clamp(
      isCompact ? 190.0 : 250.0,
      isCompact ? 290.0 : 410.0,
    );
    final stackH = h - gap;
    final inv0 = 1.0 / r0;
    final inv1 = 1.0 / r1;
    final h0 = stackH * (inv0 / (inv0 + inv1));
    final h1 = stackH - h0;

    return PostImageGroupLayout(
      width: w,
      height: h,
      tiles: List<ImageTileRect>.unmodifiable(<ImageTileRect>[
        ImageTileRect(
          index: items[0].index,
          left: 0,
          top: 0,
          width: wLeft,
          height: h0,
        ),
        ImageTileRect(
          index: items[1].index,
          left: 0,
          top: h0 + gap,
          width: wLeft,
          height: h1,
        ),
        ImageTileRect(
          index: items[2].index,
          left: wLeft + gap,
          top: 0,
          width: wRight,
          height: h,
        ),
      ]),
    );
  }

  // Rule 4: All other combinations -> Top hero [0] + Bottom justified pair [1 | 2].
  final hTop = (w / math.max(1.2, r0)).clamp(
    isCompact ? 148.0 : 215.0,
    isCompact ? 220.0 : 320.0,
  );
  final bottomAvailableW = w - gap;
  final sumBottomR = r1 + r2;
  final hBottom = (bottomAvailableW / sumBottomR).clamp(
    isCompact ? 115.0 : 165.0,
    isCompact ? 205.0 : 295.0,
  );
  final w1 = bottomAvailableW * (r1 / sumBottomR);
  final w2 = w - gap - w1;
  final totalH = hTop + gap + hBottom;

  return PostImageGroupLayout(
    width: w,
    height: totalH,
    tiles: List<ImageTileRect>.unmodifiable(<ImageTileRect>[
      ImageTileRect(
        index: items[0].index,
        left: 0,
        top: 0,
        width: w,
        height: hTop,
      ),
      ImageTileRect(
        index: items[1].index,
        left: 0,
        top: hTop + gap,
        width: w1,
        height: hBottom,
      ),
      ImageTileRect(
        index: items[2].index,
        left: w1 + gap,
        top: hTop + gap,
        width: w2,
        height: hBottom,
      ),
    ]),
  );
}

/// Knuth-Plass dynamic programming justified contact-sheet solver.
///
/// Packs N images into full-width equal-height rows while avoiding orphan
/// single-tile rows and preserving natural aspect ratios.
PostImageGroupLayout solveJustifiedLayout(
  List<ImageLayoutInput> items, {
  required double containerWidth,
  double gap = kPlateGap,
}) {
  final n = items.length;
  if (n == 0) {
    return PostImageGroupLayout(
      tiles: const <ImageTileRect>[],
      width: containerWidth,
      height: 0,
    );
  }

  final isCompact = containerWidth < kCompactImageLayoutWidth;
  final targetH = isCompact ? 142.0 : 212.0;
  final minH = isCompact ? 96.0 : 132.0;
  final maxH = isCompact ? 245.0 : 335.0;
  final maxPerRow = isCompact ? 3 : 4;
  final w = math.max(
    containerWidth,
    gap * (maxPerRow - 1) + maxPerRow.toDouble(),
  );

  final ratios = List<double>.generate(
    n,
    (i) => _effectiveRatio(items[i].aspectRatio),
    growable: false,
  );
  final prefixSum = List<double>.filled(n + 1, 0.0);
  for (var i = 0; i < n; i++) {
    prefixSum[i + 1] = prefixSum[i] + ratios[i];
  }

  final dp = List<double>.filled(n + 1, double.infinity);
  final prev = List<int>.filled(n + 1, 0);
  dp[0] = 0.0;

  for (var i = 1; i <= n; i++) {
    final startMin = math.max(0, i - maxPerRow);
    for (var j = startMin; j < i; j++) {
      final count = i - j;
      final sumR = prefixSum[i] - prefixSum[j];
      final availableW = w - gap * (count - 1);
      final rowH = availableW / sumR;

      final diff = rowH - targetH;
      var penalty = 0.0;

      if (count == 1 && n > 1) {
        penalty += ratios[j] < 1.45 ? 14000.0 : 2800.0;
      }
      if (n == 4 && count == 4) {
        penalty += 6000.0;
      }
      if (rowH < minH) {
        final under = (minH - rowH) * 2.4;
        penalty += under * under;
      }
      if (rowH > maxH) {
        final over = (rowH - maxH) * 1.9;
        penalty += over * over;
      }

      final cost = dp[j] + diff * diff + penalty;
      if (cost < dp[i]) {
        dp[i] = cost;
        prev[i] = j;
      }
    }
  }

  // Backtrack row intervals [start, end).
  final rows = <({int start, int end})>[];
  var cursor = n;
  while (cursor > 0) {
    final start = prev[cursor];
    rows.add((start: start, end: cursor));
    cursor = start;
  }

  final tiles = <ImageTileRect>[];
  var y = 0.0;
  final rowMinClamp = minH * 0.88;
  final rowMaxClamp = maxH * 1.12;

  for (var rowIndex = rows.length - 1; rowIndex >= 0; rowIndex--) {
    final row = rows[rowIndex];
    final count = row.end - row.start;
    final sumR = prefixSum[row.end] - prefixSum[row.start];
    final availableW = w - gap * (count - 1);
    final rawH = availableW / sumR;
    final rowH = rawH.clamp(rowMinClamp, rowMaxClamp);

    var x = 0.0;
    for (var m = row.start; m < row.end; m++) {
      final isLast = m == row.end - 1;
      final tileW = isLast ? (w - x) : availableW * (ratios[m] / sumR);
      tiles.add(
        ImageTileRect(
          index: items[m].index,
          left: x,
          top: y,
          width: tileW,
          height: rowH,
        ),
      );
      x += tileW + gap;
    }

    y += rowH;
    if (rowIndex > 0) {
      y += gap;
    }
  }

  return PostImageGroupLayout(
    tiles: List<ImageTileRect>.unmodifiable(tiles),
    width: w,
    height: y,
  );
}

/// Unified A+B contact-sheet solver for a merged image group.
///
/// - 3 images -> closed-form asymmetric 3-up solver ([solveThreeUpLayout]).
/// - 2, 4, 5, 6, 7, 8, 9+ images -> Knuth-Plass DP justified solver
///   ([solveJustifiedLayout]).
PostImageGroupLayout solvePostImageGroupLayout(
  List<ImageLayoutInput> items, {
  required double containerWidth,
  double gap = kPlateGap,
}) {
  if (items.length == 3) {
    return solveThreeUpLayout(items, containerWidth: containerWidth, gap: gap);
  }
  return solveJustifiedLayout(items, containerWidth: containerWidth, gap: gap);
}
