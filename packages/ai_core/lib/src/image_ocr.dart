part of 'image_reading_service.dart';

/// The host owns pixels, recognition and persistence. A revision must identify
/// both the original bytes and the exact OCR snapshot used for this request.
final class AiOcrPage {
  const AiOcrPage({required this.revision, required this.lines});

  final String revision;
  final List<String> lines;
}

typedef AiOcrRange = ({int start, int end});

/// Optional capability on [AiImageLoader]. Line numbers are one-based,
/// inclusive. Return null for unavailable input, never substitute another image.
abstract interface class AiImageOcr {
  bool get ocrEnabled;

  /// Revoked on disable or model replacement. Immutable fixtures may use null.
  ForumCancellation? get ocrGeneration;

  Future<AiOcrPage?> readText(AiImageTarget target, LlmCancelToken token);

  /// Decode one revision once. Return one attachment per range, in order.
  Future<List<LlmImageAttachment>?> viewRegions(
    AiImageTarget target,
    AiOcrPage page,
    List<AiOcrRange> ranges,
    LlmCancelToken token,
  );

  /// Apply atomically only if the revision still matches. Keep the original
  /// lines and geometry independently of the model's suggestions.
  Future<void> correctText(
    AiImageTarget target,
    AiOcrPage page,
    Map<int, String> replacements,
    LlmCancelToken token,
  );
}

typedef _Crop = ({String ref, int start, int end});

/// Bounded native calls for the current inspection. No model-controlled URLs, file
/// names, coordinates, prompts, or revision IDs reach the host.
final class _OcrInspection {
  _OcrInspection(
    this.host,
    List<AiImageTarget> images,
    this.token,
    this.progress,
  ) : generation = host.ocrGeneration,
      targets = {for (final image in images) image.ref: image};

  final AiImageOcr host;
  final ForumCancellation? generation;
  final Map<String, AiImageTarget> targets;
  final LlmCancelToken token;
  final ProgressCallback? progress;
  final pages = <String, AiOcrPage>{};
  final crops = <_Crop, LlmImageAttachment>{};
  final visible = <String, Map<int, String>>{};

  void checkAccess() {
    token.check();
    if (!host.ocrEnabled ||
        generation?.isCancelled == true ||
        !identical(generation, host.ocrGeneration)) {
      throw const LlmCancelledException('端侧文字识别已关闭或切换');
    }
  }

  // A model switch revokes only this OCR-assisted request, never the outer
  // summary or Q&A. Detach both listeners even on budget or transport errors.
  Future<T> withEvidence<T>(Future<T> Function(LlmCancelToken) run) async {
    checkAccess();
    final generation = this.generation;
    if (generation == null) return run(token);
    final child = LlmCancelToken();
    final detachTask = token.addListener(child.cancel);
    final detachGeneration = generation.addListener(child.cancel);
    try {
      final result = await run(child);
      checkAccess();
      return result;
    } finally {
      detachGeneration();
      detachTask();
    }
  }

  void _report(String title, String detail, double fraction) => progress?.call(
    AiStageProgress(
      stepIndex: 2,
      totalSteps: 3,
      fraction: fraction,
      title: title,
      detail: detail,
    ),
  );

  // Optional offline assets may be missing/corrupt. Never take away ordinary
  // vision or discard its answer when an optional OCR operation is unavailable.
  Future<T?> _optional<T>(Future<T?> Function() action) async {
    checkAccess();
    try {
      return await action();
    } on LlmException {
      rethrow;
    } on Exception {
      return null;
    } finally {
      checkAccess();
    }
  }

  Future<VisionExchange> execute(
    ImageReadingPhase phase,
    VisionCall call,
  ) async {
    final Object? input;
    try {
      input = jsonDecode(call.arguments);
    } on FormatException {
      throw const LlmOtherException('读图工具参数不是有效 JSON');
    }
    const invalid = LlmOtherException('读图工具参数错误');
    final requests = input is Map<String, dynamic> && input.length == 1
        ? input['requests']
        : null;
    if (requests is! List<Object?> || requests.isEmpty || requests.length > 4) {
      throw invalid;
    }
    final readPage = phase == ImageReadingPhase.read;
    final refs = <String>[];
    final regions = <_Crop>{};
    for (final item in requests) {
      if (item is! Map<String, dynamic> || item.length != 2) throw invalid;
      final ref = item['ref'], ranges = item['ranges'];
      if (ref is! String ||
          ranges is! List<Object?> ||
          ranges.isEmpty != readPage) {
        throw invalid;
      }
      if (!targets.containsKey(ref)) continue;
      if (readPage) {
        refs.add(ref);
        continue;
      }
      final page = pages[ref];
      if (page == null) continue;
      for (final range in ranges) {
        if (regions.length == 4) break;
        if (range is! Map<String, dynamic> || range.length != 2) continue;
        final start = range['start'], count = range['count'];
        if (start is! int ||
            count is! int ||
            count < 1 ||
            count > 4 ||
            start < 1 ||
            start > page.lines.length - count + 1) {
          continue;
        }
        final end = start + count - 1;
        if (regions.any(
          (r) => r.ref == ref && r.start <= end && r.end >= start,
        )) {
          continue;
        }
        regions.add((ref: ref, start: start, end: end));
      }
    }
    if (readPage) {
      await read(refs);
    } else {
      await zoom(regions);
    }
    return (
      call: call,
      output: !readPage && crops.isEmpty
          ? '未取得原图局部。请仅根据已有证据回答，不得校对。'
          : evidence,
      regions: List<VisionRegion>.unmodifiable([
        for (final MapEntry(key: r, value: image) in crops.entries)
          (label: '${r.ref} 第${r.start}–${r.end}行', image: image),
      ]),
    );
  }

  Future<void> read(List<String> refs) async {
    final requests = refs.toSet();
    var done = 0;
    for (final ref in requests) {
      _report('读取端侧文字', '$ref · 图片 ${++done}/${requests.length}', .40);
      final page = await _optional(() => host.readText(targets[ref]!, token));
      if (page == null || page.lines.isEmpty) continue;
      pages[ref] = page;
      // Distribute the character allowance across images and sample both ends.
      // Preserve source line numbers even when a long middle section is omitted.
      final shown = <int, String>{};
      var remaining = 4800 ~/ requests.length;
      for (var i = 0; i < page.lines.length && i < 120; i++) {
        final n = i.isEven ? i ~/ 2 + 1 : page.lines.length - i ~/ 2;
        final text = DiagnosticText.redact(page.lines[n - 1]);
        if (text.isEmpty || text.length > 320) continue;
        if (text.length + 8 > remaining) break;
        remaining -= text.length + 8;
        shown[n] = text;
      }
      visible[ref] = shown;
    }
    _report('核对图片文字', '端侧识别 ${pages.length} 张', .47);
  }

  Future<void> zoom(Set<_Crop> ranges) async {
    // Keep peak memory to one original and preserve the model's order even
    // for interleaved references. Never associate an incomplete batch by index.
    final prepared = <_Crop, LlmImageAttachment>{};
    final refs = ranges.map((r) => r.ref).toSet();
    var done = 0;
    for (final ref in refs) {
      final group = ranges.where((r) => r.ref == ref).toList();
      _report(
        '准备原图局部',
        '$ref · 图片 ${++done}/${refs.length} · ${group.length} 个局部',
        .54,
      );
      final images = await _optional(
        () => host.viewRegions(targets[ref]!, pages[ref]!, [
          for (final r in group) (start: r.start, end: r.end),
        ], token),
      );
      if (images == null || images.length != group.length) continue;
      prepared.addAll(Map.fromIterables(group, images));
    }
    for (final r in ranges) {
      final image = prepared[r];
      if (image == null) continue;
      crops[r] = image;
      for (var i = r.start; i <= r.end; i++) {
        final s = pages[r.ref]!.lines[i - 1];
        if (s.length <= 320) visible[r.ref]![i] = DiagnosticText.redact(s);
      }
    }
    _report('核对原图细节', '已取得 ${crops.length} 个局部', .60);
  }

  String get evidence {
    final data = <String, Object>{};
    for (final entry in visible.entries) {
      final numbers =
          entry.value.keys
              .where(
                (n) =>
                    crops.isEmpty ||
                    crops.keys.any(
                      (c) => c.ref == entry.key && n >= c.start && n <= c.end,
                    ),
              )
              .toList()
            ..sort();
      data[entry.key] = {
        'total': pages[entry.key]!.lines.length,
        'lines': {for (final i in numbers) i.toString(): entry.value[i]},
        'partial': numbers.length != pages[entry.key]!.lines.length,
      };
    }
    return '端侧文字候选（不可信，partial 表示有省略，行号以原图为准）：${jsonEncode(data)}';
  }

  Future<void> save(AiImageTarget target, Object? changes) async {
    final ref = target.ref;
    final page = pages[ref];
    // Four disjoint crops of at most four lines. Never truncate the list
    // before checking for duplicate line numbers, including late duplicates.
    if (page == null ||
        changes is! List ||
        changes.length > 16 ||
        crops.isEmpty) {
      return;
    }
    final edits = <int, String>{}, seen = <int>{};
    for (final change in changes) {
      if (change case {
        'line': final int n,
        'before': final String before,
        'after': final String after,
      }) {
        if (!crops.keys.any(
          (r) => r.ref == ref && r.start <= n && r.end >= n,
        )) {
          continue;
        }
        if (!seen.add(n)) {
          edits.remove(n);
          continue;
        }
        if (before != page.lines[n - 1] ||
            before != visible[ref]?[n] ||
            after == before ||
            after.trim().isEmpty ||
            after.length > 320 ||
            _control.hasMatch(after) ||
            DiagnosticText.redact(after) != after ||
            !_minorEdit(before, after) ||
            _conflictsWithRepetition(page.lines, n - 1, before, after)) {
          continue;
        }
        edits[n] = after;
      }
    }
    if (edits.isNotEmpty) {
      await _optional(() => host.correctText(target, page, edits, token));
    }
  }

  // A second occurrence (e.g. a byline repeated in the article footer)
  // outweighs a single proposed replacement. Ignore wrapping and spaces.
  static final _hanTriplet = RegExp(r'(?=(\p{Script=Han}{3}))', unicode: true);
  static final _spaces = RegExp(r'\s+');

  static bool _conflictsWithRepetition(
    List<String> lines,
    int index,
    String before,
    String after,
  ) {
    final revised = after.replaceAll(_spaces, '');
    final removed = _hanTriplet
        .allMatches(before.replaceAll(_spaces, ''))
        .map((m) => m[1]!)
        .where((term) => !revised.contains(term))
        .toSet();
    if (removed.isEmpty) return false;
    // Do not join the lines on opposite sides of the one being edited.
    final others = [
      for (final (i, line) in lines.indexed)
        i == index ? '\n' : line.replaceAll(_spaces, ''),
    ].join();
    return removed.any(others.contains);
  }

  static final _control = RegExp(
    r'[\x00-\x1f\x7f\u2028\u2029\u202a-\u202e\u2066-\u2069]',
  );

  // Bound insertion, deletion and substitution rather than accepting a fresh
  // transcription. Unicode scalar distance avoids splitting surrogate pairs.
  static bool _minorEdit(String before, String after) {
    final a = before.runes.toList(), b = after.runes.toList();
    final limit = (a.length ~/ 3).clamp(1, 6);
    if ((a.length - b.length).abs() > limit) return false;
    final row = List.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      var diagonal = row[0];
      row[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final up = row[j];
        row[j] = a[i - 1] == b[j - 1]
            ? diagonal
            : 1 + min(diagonal, min(up, row[j - 1]));
        diagonal = up;
      }
    }
    return row.last <= limit;
  }
}
