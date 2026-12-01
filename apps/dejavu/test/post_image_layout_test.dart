import 'package:dejavu/features/reader/post_image_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('segmentImageRun', () {
    test(
      'separates ultra-tall and ultra-wide images while preserving order',
      () {
        final segments = segmentImageRun(const <ImageLayoutInput>[
          ImageLayoutInput(index: 0, aspectRatio: 4 / 3),
          ImageLayoutInput(index: 1, aspectRatio: 3 / 4),
          // Ultra-tall: h/w = 2.5 > 2.1
          ImageLayoutInput(index: 2, aspectRatio: 0.4),
          // Single normal image between two extremes stays standalone
          ImageLayoutInput(index: 3, aspectRatio: 1.0),
          // Ultra-wide: w/h = 3.0 > 2.4
          ImageLayoutInput(index: 4, aspectRatio: 3.0),
          ImageLayoutInput(index: 5, aspectRatio: 16 / 9),
          // Standard 9:16 portrait (h/w = 1.78 <= 2.1) stays in normal group
          ImageLayoutInput(index: 6, aspectRatio: 9 / 16),
        ]);

        expect(segments, hasLength(5));
        expect(segments[0], isA<GroupedImageSegment>());
        expect((segments[0] as GroupedImageSegment).indices, <int>[0, 1]);

        expect(segments[1], isA<StandaloneImageSegment>());
        expect((segments[1] as StandaloneImageSegment).index, 2);
        expect(
          (segments[1] as StandaloneImageSegment).kind,
          StandaloneImageKind.ultraTall,
        );

        expect(segments[2], isA<StandaloneImageSegment>());
        expect((segments[2] as StandaloneImageSegment).index, 3);
        expect(
          (segments[2] as StandaloneImageSegment).kind,
          StandaloneImageKind.normal,
        );

        expect(segments[3], isA<StandaloneImageSegment>());
        expect((segments[3] as StandaloneImageSegment).index, 4);
        expect(
          (segments[3] as StandaloneImageSegment).kind,
          StandaloneImageKind.ultraWide,
        );

        expect(segments[4], isA<GroupedImageSegment>());
        expect((segments[4] as GroupedImageSegment).indices, <int>[5, 6]);
      },
    );

    test('handles pure extreme runs without creating empty groups', () {
      final segments = segmentImageRun(const <ImageLayoutInput>[
        ImageLayoutInput(index: 0, aspectRatio: 0.35),
        ImageLayoutInput(index: 1, aspectRatio: 3.2),
        ImageLayoutInput(index: 2, aspectRatio: 0.25),
      ]);

      expect(segments, hasLength(3));
      expect(
        segments.map((s) => (s as StandaloneImageSegment).kind).toList(),
        <StandaloneImageKind>[
          StandaloneImageKind.ultraTall,
          StandaloneImageKind.ultraWide,
          StandaloneImageKind.ultraTall,
        ],
      );
    });

    test(
      'treats unknown aspectRatio as normal until decoded dimensions arrive',
      () {
        final before = segmentImageRun(const <ImageLayoutInput>[
          ImageLayoutInput(index: 0, aspectRatio: null),
          ImageLayoutInput(index: 1, aspectRatio: null),
          ImageLayoutInput(index: 2, aspectRatio: null),
        ]);
        expect(before, hasLength(1));
        expect((before.single as GroupedImageSegment).indices, <int>[0, 1, 2]);

        // Once middle image decodes as ultra-tall, run re-segments cleanly.
        final after = segmentImageRun(const <ImageLayoutInput>[
          ImageLayoutInput(index: 0, aspectRatio: 4 / 3),
          ImageLayoutInput(index: 1, aspectRatio: 0.3),
          ImageLayoutInput(index: 2, aspectRatio: 4 / 3),
        ]);
        expect(after, hasLength(3));
        expect(
          (after[0] as StandaloneImageSegment).kind,
          StandaloneImageKind.normal,
        );
        expect(
          (after[1] as StandaloneImageSegment).kind,
          StandaloneImageKind.ultraTall,
        );
        expect(
          (after[2] as StandaloneImageSegment).kind,
          StandaloneImageKind.normal,
        );
      },
    );
  });

  group('solveThreeUpLayout', () {
    final cases = <String, List<double>>{
      '1 landscape + portrait + square': <double>[1.6, 0.75, 1.0],
      '1 portrait + 2 landscape': <double>[0.75, 1.5, 1.6],
      '2 landscape + 1 portrait': <double>[1.5, 1.4, 0.72],
      '3 landscape': <double>[1.6, 1.5, 1.77],
      '3 portrait': <double>[0.75, 0.67, 0.8],
      '3 square': <double>[1.0, 1.0, 1.0],
    };

    for (final width in <double>[640.0, 350.0]) {
      for (final entry in cases.entries) {
        test('${entry.key} at width=$width', () {
          final inputs = List<ImageLayoutInput>.generate(
            3,
            (i) => ImageLayoutInput(index: i, aspectRatio: entry.value[i]),
          );
          final layout = solveThreeUpLayout(inputs, containerWidth: width);

          expect(layout.width, closeTo(width, 0.01));
          expect(layout.height, greaterThan(100));
          expect(layout.tiles, hasLength(3));
          expect(layout.tiles.map((t) => t.index).toList(), <int>[0, 1, 2]);

          _assertValidPlateGeometry(layout, inputs);
        });
      }
    }

    test('applies all four structural rules distinctly', () {
      // Rule 1: 3 portraits -> single row (all top == 0, same height)
      final threePortraits = solveThreeUpLayout(const <ImageLayoutInput>[
        ImageLayoutInput(index: 0, aspectRatio: 0.7),
        ImageLayoutInput(index: 1, aspectRatio: 0.75),
        ImageLayoutInput(index: 2, aspectRatio: 0.8),
      ], containerWidth: 640);
      expect(threePortraits.tiles.every((t) => t.top == 0), isTrue);
      expect(
        threePortraits.tiles[0].height,
        closeTo(threePortraits.tiles[2].height, 0.01),
      );

      // Rule 2: Portrait hero left + 2 stacked right
      final leftHero = solveThreeUpLayout(const <ImageLayoutInput>[
        ImageLayoutInput(index: 0, aspectRatio: 0.75),
        ImageLayoutInput(index: 1, aspectRatio: 1.5),
        ImageLayoutInput(index: 2, aspectRatio: 1.5),
      ], containerWidth: 640);
      expect(leftHero.tiles[0].left, 0);
      expect(leftHero.tiles[0].height, closeTo(leftHero.height, 0.01));
      expect(leftHero.tiles[1].left, closeTo(leftHero.tiles[2].left, 0.01));
      expect(leftHero.tiles[1].top, 0);
      expect(leftHero.tiles[2].top, greaterThan(leftHero.tiles[1].bottom));

      // Rule 3: 2 stacked left + Portrait hero right
      final rightHero = solveThreeUpLayout(const <ImageLayoutInput>[
        ImageLayoutInput(index: 0, aspectRatio: 1.5),
        ImageLayoutInput(index: 1, aspectRatio: 1.4),
        ImageLayoutInput(index: 2, aspectRatio: 0.75),
      ], containerWidth: 640);
      expect(rightHero.tiles[0].left, 0);
      expect(rightHero.tiles[1].left, 0);
      expect(rightHero.tiles[2].top, 0);
      expect(rightHero.tiles[2].height, closeTo(rightHero.height, 0.01));
      expect(rightHero.tiles[2].right, closeTo(640, 0.01));

      // Rule 4: Landscape hero top + 2 side-by-side bottom (e.g. 1 landscape + portrait + square)
      final topHero = solveThreeUpLayout(const <ImageLayoutInput>[
        ImageLayoutInput(index: 0, aspectRatio: 1.6),
        ImageLayoutInput(index: 1, aspectRatio: 0.75),
        ImageLayoutInput(index: 2, aspectRatio: 1.0),
      ], containerWidth: 640);
      expect(topHero.tiles[0].width, closeTo(640, 0.01));
      expect(topHero.tiles[1].top, closeTo(topHero.tiles[2].top, 0.01));
      expect(topHero.tiles[1].top, greaterThan(topHero.tiles[0].bottom));
      expect(topHero.tiles[2].right, closeTo(640, 0.01));
    });
  });

  group('solveJustifiedLayout & solvePostImageGroupLayout', () {
    final counts = <int>[2, 4, 5, 6, 7, 8, 9, 12];
    const ratioCycle = <double>[1.5, 0.75, 1.33, 1.0, 1.77, 0.8, 1.4, 0.72];

    for (final width in <double>[640.0, 350.0]) {
      final isCompact = width < kCompactImageLayoutWidth;
      final minBound = (isCompact ? 96.0 : 132.0) * 0.88 - 0.01;
      final maxBound = (isCompact ? 245.0 : 335.0) * 1.12 + 0.01;

      for (final n in counts) {
        test('packs $n images cleanly at width=$width with no orphan rows', () {
          final inputs = List<ImageLayoutInput>.generate(
            n,
            (i) => ImageLayoutInput(
              index: i,
              aspectRatio: ratioCycle[i % ratioCycle.length],
            ),
          );
          final layout = solvePostImageGroupLayout(
            inputs,
            containerWidth: width,
          );

          expect(layout.tiles, hasLength(n));
          expect(
            layout.tiles.map((t) => t.index).toList(),
            List<int>.generate(n, (i) => i),
          );

          _assertValidPlateGeometry(layout, inputs);

          // Group tiles by row (same top coordinate) and validate row invariants.
          final rows = _groupRows(layout.tiles);
          for (final row in rows) {
            expect(row.length, greaterThanOrEqualTo(2));
            expect(row.first.left, closeTo(0, 0.01));
            expect(row.last.right, closeTo(width, 0.01));
            for (final tile in row) {
              expect(tile.height, closeTo(row.first.height, 0.01));
              expect(tile.height, greaterThanOrEqualTo(minBound));
              expect(tile.height, lessThanOrEqualTo(maxBound));
            }
          }

          if (n == 4) {
            // 4 images should prefer 2+2 rather than a cramped 4-up single row.
            expect(rows, hasLength(2));
            expect(rows[0], hasLength(2));
            expect(rows[1], hasLength(2));
          }
        });
      }
    }
  });
}

List<List<ImageTileRect>> _groupRows(List<ImageTileRect> tiles) {
  final rows = <List<ImageTileRect>>[];
  for (final tile in tiles) {
    if (rows.isEmpty || (tile.top - rows.last.first.top).abs() > 0.5) {
      rows.add(<ImageTileRect>[tile]);
    } else {
      rows.last.add(tile);
    }
  }
  return rows;
}

void _assertValidPlateGeometry(
  PostImageGroupLayout layout,
  List<ImageLayoutInput> inputs,
) {
  final tiles = layout.tiles;
  var maxRight = 0.0;
  var maxBottom = 0.0;

  for (var i = 0; i < tiles.length; i++) {
    final a = tiles[i];
    expect(a.width, greaterThan(0));
    expect(a.height, greaterThan(0));
    expect(a.left, greaterThanOrEqualTo(-0.01));
    expect(a.top, greaterThanOrEqualTo(-0.01));
    expect(a.right, lessThanOrEqualTo(layout.width + 0.01));
    expect(a.bottom, lessThanOrEqualTo(layout.height + 0.01));
    if (a.right > maxRight) maxRight = a.right;
    if (a.bottom > maxBottom) maxBottom = a.bottom;

    // Ensure no overlap between any pair of tiles.
    for (var j = i + 1; j < tiles.length; j++) {
      final b = tiles[j];
      final overlapsX = a.left < b.right - 0.5 && b.left < a.right - 0.5;
      final overlapsY = a.top < b.bottom - 0.5 && b.top < a.bottom - 0.5;
      expect(overlapsX && overlapsY, isFalse);
    }

    // Check reasonable aspect ratio distortion (crop bound) for each tile.
    final natural = inputs[i].aspectRatio ?? kDefaultPlaceholderAspectRatio;
    final rendered = a.width / a.height;
    final distortion = rendered > natural
        ? rendered / natural
        : natural / rendered;
    expect(distortion, lessThan(2.6));
  }

  expect(maxRight, closeTo(layout.width, 0.01));
  expect(maxBottom, closeTo(layout.height, 0.01));
}
