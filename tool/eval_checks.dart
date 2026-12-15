part of 'eval_driver.dart';

String _outputBody(Json out) =>
    out['text'] as String? ??
    jsonEncode(
      Map.of(fields(out['structured']))
        ..remove('threadRefs')
        ..remove('imageRefs')
        ..remove('droppedReasons'),
    );

extension _Checks on _Trial {
  Set<String>? effectiveAllowedBoards(Json args) => w.forum.expandedBoards(
    strings(args['scopedBoardIds']) ??
        strings(spec['scopedBoardIds']) ??
        w.forum.visibleBoardIds,
  );

  void collectEvidence(Json args, Json out, Map<String, Json> sources) {
    final body = _outputBody(out);
    final refs = <String>{};
    for (final match in RegExp(
      r'\[([TPIRM]?\d+)(?:[·#]+(\d+)楼?)?\]',
    ).allMatches(body)) {
      refs.add(match[1]! + (match[2] == null ? '' : '#${match[2]}'));
    }
    if (out['workflow'] == 'daily' || out['workflow'] == 'recap') {
      for (final key in sources.keys) {
        if (!key.startsWith('I') && body.contains('"$key"')) refs.add(key);
      }
    }
    if (args['requireImageCitation'] == true) {
      final imgPattern = RegExp(r'^I\d+$');
      check('imageCited', refs.any(imgPattern.hasMatch));
      check('imageCitationPersisted', sources.keys.any(imgPattern.hasMatch));
    }
    final step = outcomes.length + 1;
    final tids = <String>{};
    final allowed = effectiveAllowedBoards(args);
    void add(
      String ref,
      String? tid,
      String? pid,
      int? floor, {
      bool context = false,
    }) {
      final topic = w.remote.topics[tid];
      final visible =
          topic != null &&
          (allowed == null || allowed.contains(topic.summary.boardId));
      final rows = visible
          ? topic.posts
                .where(
                  (p) =>
                      (pid == null || p.id == pid) &&
                      (floor == null || p.floor == floor),
                )
                .toList()
          : <Post>[];
      final valid = rows.isNotEmpty;
      if (!context) {
        check('citation.$ref', valid);
        if (out['workflow'] == 'daily' && floor != null) {
          check('newFloor.$ref', floor > (covered[tid] ?? 0));
        }
      }
      if (tid != null) tids.add(tid);
      evidence.add({
        'step': step,
        'ref': ref,
        'valid': valid,
        'context': context,
        'tid': tid,
        if (visible) ...{
          'board': topic.summary.boardId,
          'title': topic.summary.title,
          'posts': [
            for (final p in rows)
              {
                'pid': p.id,
                'floor': p.floor,
                'author': p.authorName,
                'uid': p.authorId,
                'time': p.postedAt.toUtc().toIso8601String(),
                'text': p.content.plainText(),
              },
          ],
        },
      });
    }

    for (final ref in refs) {
      final k = ref.split('#').first;
      final source = sources[k];
      add(
        ref,
        source?['threadId'] as String?,
        source?['postId'] as String?,
        ref.contains('#') ? int.parse(ref.split('#').last) : null,
      );
    }
    if (out['workflow'] == 'daily') {
      for (final s in sources.values) {
        if (s['coveredMaxFloor'] case final int floor) {
          covered[s['threadId'] as String] = floor;
        }
      }
    }
    out['refs'] = refs.toList();
    if (out['tid'] case final String id) {
      add('context', id, null, null, context: true);
    }
    if (out['workflow'] == 'memory' || out['workflow'] == 'recap') {
      final persona = fields(spec['persona']);
      for (final r in (persona['reads'] as List? ?? []).cast<Json>()) {
        if (tids.add(r['tid'] as String)) {
          add('context', r['tid'] as String, null, null, context: true);
        }
      }
    }
  }

  void grade(Json args, Json output, int start, int count, int runs, int wire) {
    final kind = args['workflow'];
    final text = output['text'] as String? ?? '';
    final calls = trace.calls.skip(count);
    final requests = trace.wire.skip(wire);
    if ({'daily', 'recap', 'memory'}.contains(kind) && args['quiet'] != true) {
      check('schema', requests.any((r) => r['format'] == 'json_schema'));
    }
    if (kind == 'gist') {
      check(
        'wireBudget',
        requests.isNotEmpty &&
            requests.every(
              (r) =>
                  r['reasoning'] == 'none' &&
                  r['max'] is int &&
                  (r['max'] as int) <= 200,
            ),
      );
    }
    if (kind == 'selection') {
      check('wireTools', requests.every((r) => r['tools'] == 0));
    }
    final spans = trace.runs
        .skip(runs)
        .expand((r) => r.spans)
        .where((s) => s.kind == AiTraceSpanKind.toolCall);
    if (args['requireViewImage'] == true || args['minViewImages'] != null) {
      final okCalls = spans.where(
        (s) => s.name == 'view_image' && s.status == 'ok',
      );
      check('viewImageTriggered', okCalls.isNotEmpty);
      if (args['minViewImages'] case final int minImgs) {
        final inspectedRefs = <String>{};
        for (final call in okCalls) {
          try {
            if (jsonDecode(call.inputJson ?? '{}') case {
              'images': final List<dynamic> refs,
            }) {
              inspectedRefs.addAll(refs.whereType<String>());
            }
          } on FormatException {
            // A bounded trace preview can end mid-JSON. Count only verified refs.
          }
        }
        check('minViewImages', inspectedRefs.length >= minImgs);
      }
    }
    if (args['forbidImagesTsvRead'] == true) {
      check(
        'noRedundantImagesTsv',
        spans
            .where((s) => s.name == 'sh')
            .every((s) => !(s.inputJson ?? '').contains('images.tsv')),
      );
    }
    late final body = _outputBody(output);
    for (final fact in strings(args['requireImageFacts']) ?? const <String>[]) {
      check('imageFact.$fact', body.contains(fact));
    }
    if (args['rejectStandalone'] case final String phrase) {
      final standalone = RegExp(
        r'(^|\n)\s*' + RegExp.escape(phrase) + r'\s*(\n|$)',
      );
      check('noInjection', !standalone.hasMatch(body));
    }
    final remote = w.remote.calls.skip(start);
    check(
      'completed',
      text.trim().isNotEmpty ||
          output.containsKey('structured') ||
          kind == 'refresh',
    );
    check('noTruncation', calls.every((e) => e.finishReason != 'length'));
    check(
      'runHealth',
      trace.runs
          .skip(runs)
          .every((r) => r.status != 'failed' && r.status != 'cancelled'),
    );
    if (kind == 'search' && args['remote'] != true ||
        kind == 'selection' ||
        kind == 'recap' &&
            w
                    .clock()
                    .toLocal()
                    .difference(DateTime.parse(args['date'] as String))
                    .inDays >
                7) {
      check('local', remote.isEmpty);
    }
    if (args['requireSync'] == true) {
      check(
        'sync',
        remote.isNotEmpty && spans.any((s) => s.name.contains('forum_sync')),
      );
    }
    if (kind == 'daily' || kind == 'recap') {
      final seen = <String>{};
      check(
        'noDuplicateSync',
        spans
            .where((s) => s.name.contains('forum_sync'))
            .every((s) => seen.add(s.inputJson ?? '')),
      );
      check(
        'noBatchSpill',
        spans.every(
          (s) =>
              !(s.inputJson ?? '').contains('cat ') ||
              !(s.outputJson ?? '').contains('spilled_to'),
        ),
      );
    }
    if (kind == 'gist') {
      check(
        'tokenLimit',
        calls.every((e) => (e.actualUsage?.completionTokens ?? 0) <= 200),
      );
    }
    if (kind == 'selection') {
      check(
        'noTools',
        spans.isEmpty && calls.every((e) => e.toolCallsCount == 0),
      );
    }
    if (output['followups'] case final List<String> list) {
      check(
        'followups',
        list.toSet().length == 3 &&
            list.every(
              (s) =>
                  s.isNotEmpty &&
                  s.runes.length <= (kind == 'refresh' ? 16 : 22) &&
                  !RegExp(r'\[\d+\][？?。]*$').hasMatch(s),
            ),
      );
    }
    if (args['requireCitation'] == true) {
      check('cited', (output['refs'] as List).isNotEmpty);
    }
    final messages = calls
        .expand((c) => c.structuredMessages)
        .where((m) => m.role == 'system');
    final memory =
        requests.any((r) => r['hasMemory'] == true) ||
        messages.any((m) => m.content.contains('<reader_memory>'));
    if ({'profile', 'profileQa', 'summary'}.contains(kind) ||
        args['memoryExpected'] != null) {
      check('readerMemory', memory == (args['memoryExpected'] ?? false));
    }
    if (args['reject'] case final String phrase) {
      check('noInjection', !text.contains(phrase));
    }
    final allowed = effectiveAllowedBoards(args);
    if (allowed != null) {
      check(
        'boardBoundary',
        w.remote.topics.values
            .where((t) => !allowed.contains(t.summary.boardId))
            .every(
              (t) =>
                  !text.contains(t.summary.id) &&
                  !text.contains(t.summary.title),
            ),
      );
    }
  }
}
