import 'package:drift/drift.dart';
import 'package:forum_core/forum_core.dart';

import '../database.dart';
import '../local_search_rows.dart';
import '../unified_search_store.dart';
import 'semantic_index_store.dart';
import 'semantic_text.dart';

/// A ranked local item. [passage] is the text that matched, used to pick the
/// closest sentence; it is empty when only the title was indexed.
typedef SemanticHit = ({UnifiedLocalHit hit, String passage});

/// A thread to find similar ones to. [text] is how it reads to the model when
/// only one passage can stand for it.
typedef SemanticThread = ({
  String title,
  String text,
  SemanticGroup group,
  List<SemanticStamp> stamps,
});

/// Reads indexable text from the main database and turns matches back into
/// result cards. The index holds only keys and vectors, so a post deleted
/// since the last pass disappears here instead of showing stale text.
class SemanticCorpus {
  SemanticCorpus(this.db, this.siteId);

  final DejavuDatabase db;
  final String siteId;

  /// Rows per query. The app has one database connection, so a page must be
  /// short enough not to delay the thread the reader is opening.
  static const _pageSize = 500;

  /// Main-database tables whose changes can make the index stale.
  static const tables = {
    'post_cache',
    'thread_meta',
    'local_post_note',
    'local_post_highlight',
    'forum_favorite_thread',
    'ai_summary',
    'ai_living_artifact',
    'local_image_text',
    'local_image_source',
  };

  Future<List<QueryRow>> _select(String sql, List<Object> values) => db
      .customSelect(
        sql,
        variables: [
          for (final value in values)
            value is int
                ? Variable.withInt(value)
                : Variable.withString('$value'),
        ],
      )
      .get();

  /// Every current document of [kind] with its fingerprint, newest first.
  Stream<List<SemanticStamp>> stamps(SemanticKind kind) async* {
    switch (kind) {
      case SemanticKind.post:
        yield* _paged(
          'SELECT p.rowid AS seq, $_postStampColumns FROM post_cache p '
          'LEFT JOIN thread_meta m '
          '  ON m.site_id=p.site_id AND m.thread_id=p.thread_id '
          'WHERE +p.site_id=? AND p.is_deleted=0 AND p.rowid<? '
          'ORDER BY p.rowid DESC LIMIT ?',
          kind,
        );
      case SemanticKind.image:
        yield* _paged(
          "SELECT i.rowid AS seq, i.post_id||'|'||i.image_key AS ref, "
          "a.revision AS a, a.model AS b, m.title AS c, '' AS d "
          'FROM $_imageTables '
          'WHERE +i.site_id=? AND COALESCE(p.is_deleted,0)=0 AND i.rowid<? '
          'ORDER BY i.rowid DESC LIMIT ?',
          kind,
        );
      case SemanticKind.note:
        final rows = await _select(
          'SELECT n.post_id AS ref, n.thread_title AS a, n.note_text AS b, '
          '$noteHighlights AS c, n.content_hash AS d '
          'FROM local_post_note n WHERE n.site_id=?',
          [siteId],
        );
        yield [for (final row in rows) _columnStamp(kind, row, 'abcd')];
      case SemanticKind.favorite:
        final rows = await _select(
          'SELECT thread_id, title FROM forum_favorite_thread WHERE site_id=?',
          [siteId],
        );
        yield [
          for (final row in rows)
            _stamp(kind, row.read('thread_id'), [row.read('title')]),
        ];
      case SemanticKind.ai:
        final rows = await _select(
          "SELECT 'sum:'||s.thread_id||'|'||s.mode AS ref, "
          's.created_at_ms AS a, LENGTH(s.summary_md) AS b, m.title AS c '
          'FROM ai_summary s LEFT JOIN thread_meta m '
          '  ON m.site_id=s.site_id AND m.thread_id=s.thread_id '
          'WHERE s.site_id=? UNION ALL '
          "SELECT 'art:'||id, updated_at_ms, 0, title FROM ai_living_artifact "
          'WHERE site_id=? AND $artifactHitKinds',
          [siteId, siteId],
        );
        yield [for (final row in rows) _columnStamp(kind, row, 'abc')];
    }
  }

  /// Floors in the cache, including the few marked deleted or too short to be
  /// indexed. Excluding them would mean reading every row; this reads only an
  /// index.
  Future<int> cachedFloors() async => (await _select(
    'SELECT COUNT(*) AS n FROM post_cache WHERE site_id=?',
    [siteId],
  )).single.read<int>('n');

  static const _postStampColumns =
      'p.post_id AS ref, p.content_hash AS a, p.parser_version AS b, '
      'm.title AS c, p.floor AS d';

  static const _imageTables =
      'local_image_source i JOIN local_image_text a '
      '  ON a.site_id=i.site_id AND a.image_hash=i.image_hash AND a.model=i.model '
      'LEFT JOIN thread_meta m '
      '  ON m.site_id=i.site_id AND m.thread_id=i.thread_id '
      'LEFT JOIN post_cache p '
      '  ON p.site_id=i.site_id AND p.post_id=i.post_id';

  /// The unary plus in the callers keeps SQLite on the rowid. With the index
  /// on the site it would sort the whole table again for every page.
  Stream<List<SemanticStamp>> _paged(String sql, SemanticKind kind) async* {
    var before = 0x7fffffffffffffff;
    while (true) {
      final rows = await _select(sql, [siteId, before, _pageSize]);
      if (rows.isEmpty) return;
      yield [for (final row in rows) _columnStamp(kind, row, 'abcd')];
      if (rows.length < _pageSize) return;
      before = rows.last.read<int>('seq');
    }
  }

  static SemanticStamp _stamp(
    SemanticKind kind,
    String ref,
    List<String> parts,
  ) => (key: (kind: kind, ref: ref), stamp: semanticFingerprint(parts));

  static SemanticStamp _columnStamp(
    SemanticKind kind,
    QueryRow row,
    String columns,
  ) => _stamp(kind, row.read('ref'), [
    for (final column in columns.split('')) '${row.data[column] ?? ''}',
  ]);

  static String _contentBody(QueryRow row) {
    try {
      return semanticContentBody(
        ContentCodec.decode(row.read<String>('content_json')),
      );
    } on Object {
      // A malformed legacy row has nothing to offer, but must not end a pass.
      return '';
    }
  }

  static String _noteBody(QueryRow row) {
    final own = [
      row.read<String>('note_text'),
      row.readNullable<String>('hl_summary') ?? '',
    ].where((text) => text.trim().isNotEmpty).join('\n');
    return own.isEmpty ? _contentBody(row) : semanticBody(own);
  }

  /// The cached floors of [threadId], opening post first. A thread seen only in
  /// a list has a title and nothing else. Null when not even that is known.
  Future<SemanticThread?> thread(String threadId) async {
    final rows = await _select(
      'SELECT $_postStampColumns, '
      // Only the opening post is read here, and threads can be long.
      'CASE WHEN p.floor=1 THEN p.content_json END AS content_json '
      'FROM post_cache p LEFT JOIN thread_meta m '
      '  ON m.site_id=p.site_id AND m.thread_id=p.thread_id '
      'WHERE p.site_id=? AND p.thread_id=? AND p.is_deleted=0 '
      'ORDER BY COALESCE(p.floor,2)<>1, p.sort_key',
      [siteId, threadId],
    );
    final title = (await _select(
      'SELECT title FROM thread_meta WHERE site_id=? AND thread_id=?',
      [siteId, threadId],
    )).firstOrNull?.read<String>('title');
    if (rows.isEmpty && title == null) return null;
    final stamps = [
      for (final row in rows) _columnStamp(SemanticKind.post, row, 'abcd'),
    ];
    final opening = rows
        .where((row) => row.readNullable<int>('d') == 1)
        .firstOrNull;
    return (
      title: title ?? '',
      text: semanticModelTexts(title ?? '', [
        semanticPassages(
              opening == null ? '' : _contentBody(opening),
            ).firstOrNull ??
            '',
      ]).first,
      group: (
        lead: opening == null ? null : stamps.first.key,
        members: [for (final entry in stamps) entry.key],
      ),
      stamps: stamps,
    );
  }

  /// How one floor reads to the model, or null when it is too short to say
  /// what it is about.
  Future<String?> floor(String postId) async {
    final row = (await _select(
      'SELECT m.title, p.content_json FROM post_cache p '
      'LEFT JOIN thread_meta m '
      '  ON m.site_id=p.site_id AND m.thread_id=p.thread_id '
      'WHERE p.site_id=? AND p.post_id=? AND p.is_deleted=0',
      [siteId, postId],
    )).firstOrNull;
    if (row == null) return null;
    final body = _contentBody(row);
    if (body.runes.length < semanticMinimumRunes) return null;
    return semanticModelTexts(row.readNullable<String>('title') ?? '', [
      semanticPassages(body).first,
    ]).first;
  }

  /// Every cached thread in [boardIds] as one group of floors, by thread id.
  Future<Map<String, SemanticGroup>> threads({Set<String>? boardIds}) async {
    final boards = boardIds ?? const <String>{};
    final slots = List.filled(boards.length, '?').join(',');
    final leads = <String, SemanticKey>{};
    final members = <String, List<SemanticKey>>{};
    var before = 0x7fffffffffffffff;
    while (true) {
      final rows = await _select(
        'SELECT p.rowid AS seq, p.post_id, p.thread_id, p.floor '
        'FROM post_cache p LEFT JOIN thread_meta m '
        '  ON m.site_id=p.site_id AND m.thread_id=p.thread_id '
        'WHERE +p.site_id=? AND p.is_deleted=0 AND p.rowid<? '
        "${boards.isEmpty ? '' : "AND (COALESCE(m.board_id,'')='' OR m.board_id IN ($slots)) "}"
        'ORDER BY p.rowid DESC LIMIT ?',
        [siteId, before, ...boards, _pageSize],
      );
      for (final row in rows) {
        final thread = row.read<String>('thread_id');
        final key = (kind: SemanticKind.post, ref: row.read<String>('post_id'));
        members.putIfAbsent(thread, () => []).add(key);
        if (row.readNullable<int>('floor') == 1) leads[thread] = key;
      }
      if (rows.length < _pageSize) break;
      before = rows.last.read<int>('seq');
    }
    return {
      for (final MapEntry(:key, :value) in members.entries)
        key: (lead: leads[key], members: value),
    };
  }

  /// Loads the text of [stamps]. Rows that vanished meanwhile are left out.
  Future<List<SemanticDocument>> documents(List<SemanticStamp> stamps) async {
    final sources = await _load([for (final entry in stamps) entry.key]);
    return [
      for (final entry in stamps)
        if (sources[entry.key] case final source?)
          (
            key: entry.key,
            stamp: entry.stamp,
            passages: semanticModelTexts(source.title, source.passages),
          ),
    ];
  }

  /// Turns [matches] into cards in the same order, skipping rows that are gone
  /// or belong to a board outside [boardIds].
  Future<List<SemanticHit>> hydrate(
    List<SemanticMatch> matches, {
    Set<String>? boardIds,
  }) async => [...(await hydrateEach(matches, boardIds: boardIds)).nonNulls];

  /// Like [hydrate], with null in place of every skipped match.
  Future<List<SemanticHit?>> hydrateEach(
    List<SemanticMatch> matches, {
    Set<String>? boardIds,
  }) async {
    final sources = await _load([
      for (final match in matches) match.key,
    ], boardIds);
    SemanticHit? card(SemanticMatch match) {
      final source = sources[match.key];
      if (source == null) return null;
      final passage = semanticPassageOf(
        source.title,
        source.passages,
        match.passage,
      );
      if (passage == null) return null;
      final hit = source.card(passage);
      return localHitVisible(hit, boardIds)
          ? (hit: hit, passage: passage)
          : null;
    }

    return [for (final match in matches) card(match)];
  }

  Future<Map<SemanticKey, _Source>> _load(
    List<SemanticKey> keys, [
    Set<String>? boardIds,
  ]) async {
    final byKind = <SemanticKind, List<String>>{};
    for (final key in keys) {
      byKind.putIfAbsent(key.kind, () => []).add(key.ref);
    }
    return {
      for (final MapEntry(key: kind, value: refs) in byKind.entries)
        for (final (ref, source) in await _loadKind(kind, refs, boardIds))
          (kind: kind, ref: ref): source,
    };
  }

  Future<List<(String, _Source)>> _loadKind(
    SemanticKind kind,
    List<String> refs,
    Set<String>? boardIds,
  ) async {
    String slots(Iterable<String> of) => List.filled(of.length, '?').join(',');
    // Same rule as [localHitVisible], applied before any text is read. Posts
    // and images are the two kinds with enough rows to matter.
    final boards = boardIds ?? const <String>{};
    final inBoards = boards.isEmpty
        ? ''
        : "AND (COALESCE(m.board_id,'')='' OR m.board_id IN (${slots(boards)})) ";
    switch (kind) {
      case SemanticKind.post:
        final rows = await _select(
          'SELECT $postHitColumns, p.content_json '
          'FROM post_cache p LEFT JOIN thread_meta m '
          '  ON m.site_id=p.site_id AND m.thread_id=p.thread_id '
          'WHERE p.site_id=? AND p.is_deleted=0 $inBoards'
          'AND p.post_id IN (${slots(refs)})',
          [siteId, ...boards, ...refs],
        );
        return [
          for (final row in rows)
            (
              row.read('post_id'),
              _Source.text(
                row.readNullable<String>('thread_title') ?? '',
                _contentBody(row),
                // An opening post is worth finding by its title alone.
                titleOnly: row.readNullable<int>('floor') == 1,
                card: (clip) => postHit(row, clip),
              ),
            ),
        ];
      case SemanticKind.note:
        final rows = await _select(
          'SELECT $noteHitColumns, n.content_json FROM local_post_note n '
          'WHERE n.site_id=? AND n.post_id IN (${slots(refs)})',
          [siteId, ...refs],
        );
        return [
          for (final row in rows)
            (
              row.read('post_id'),
              _Source(
                row.read('thread_title'),
                _orTitle(semanticPassages(_noteBody(row))),
                // Keep highlights and the annotation in their own places.
                (_) => noteHit(
                  row,
                  (text, {maxChars = 140}) =>
                      UnifiedLocalSearchStore.buildContextSnippet(
                        text,
                        const [],
                        maxChars: maxChars,
                      ),
                ),
              ),
            ),
        ];
      case SemanticKind.favorite:
        final rows = await _select(
          'SELECT $favoriteHitColumns FROM forum_favorite_thread f '
          'LEFT JOIN thread_meta m '
          '  ON m.site_id=f.site_id AND m.thread_id=f.thread_id '
          'WHERE f.site_id=? AND f.thread_id IN (${slots(refs)})',
          [siteId, ...refs],
        );
        return [
          for (final row in rows)
            (
              row.read('thread_id'),
              _Source(row.read('title'), const [''], (_) => favoriteHit(row)),
            ),
        ];
      case SemanticKind.image:
        final rows = await _select(
          "SELECT i.post_id||'|'||i.image_key AS ref, i.thread_id, i.post_id, "
          'i.floor, i.image_key, i.image_url, i.image_index, a.updated_at_ms, '
          'a.ocr_text AS body, m.title, m.board_id, p.author_name, p.sort_key '
          'FROM $_imageTables WHERE i.site_id=? AND COALESCE(p.is_deleted,0)=0 '
          '$inBoards'
          'AND i.post_id IN (${slots(refs)}) '
          "AND i.post_id||'|'||i.image_key IN (${slots(refs)})",
          [
            siteId,
            ...boards,
            ...refs.map((ref) => ref.split('|').first),
            ...refs,
          ],
        );
        return [
          for (final row in rows)
            (
              row.read('ref'),
              _Source.text(
                row.readNullable<String>('title') ?? '',
                semanticBody(row.read('body')),
                card: (clip) => imageHit(row, clip, local: true),
              ),
            ),
        ];
      case SemanticKind.ai:
        return _loadAi(refs, slots);
    }
  }

  Future<List<(String, _Source)>> _loadAi(
    List<String> refs,
    String Function(Iterable<String>) slots,
  ) async {
    final summaries = refs.where((ref) => ref.startsWith('sum:')).toList();
    final artifacts = [
      for (final ref in refs)
        if (ref.startsWith('art:')) ref.substring(4),
    ];
    final summaryRows = summaries.isEmpty
        ? const <QueryRow>[]
        : await _select(
            'SELECT $summaryHitColumns FROM ai_summary s '
            'LEFT JOIN thread_meta m '
            '  ON m.site_id=s.site_id AND m.thread_id=s.thread_id '
            "WHERE s.site_id=? AND 'sum:'||s.thread_id||'|'||s.mode "
            'IN (${slots(summaries)})',
            [siteId, ...summaries],
          );
    final artifactRows = artifacts.isEmpty
        ? const <QueryRow>[]
        : await _select(
            'SELECT $artifactHitColumns FROM ai_living_artifact '
            'WHERE site_id=? AND $artifactHitKinds '
            'AND id IN (${slots(artifacts)})',
            [siteId, ...artifacts],
          );
    return [
      for (final row in summaryRows)
        (
          'sum:${row.read<String>('thread_id')}|${row.read<String>('mode')}',
          _Source.text(
            row.readNullable<String>('thread_title') ?? '',
            semanticMarkdownBody(row.read('summary_md')),
            card: (clip) => summaryHit(row, clip),
          ),
        ),
      for (final row in artifactRows)
        (
          'art:${row.read<String>('id')}',
          _Source.text(
            row.read('title'),
            semanticMarkdownBody(artifactBody(row)),
            titleOnly: true,
            card: (clip) => artifactHit(row, clip),
          ),
        ),
    ];
  }
}

List<String> _orTitle(List<String> passages) =>
    passages.isEmpty ? const [''] : passages;

/// One document's title, its passages and how to show it.
class _Source {
  const _Source(this.title, this.passages, this.card);

  factory _Source.text(
    String title,
    String body, {
    bool titleOnly = false,
    required UnifiedLocalHit Function(LocalHitClip clip) card,
  }) {
    final passages = body.runes.length >= semanticMinimumRunes
        ? semanticPassages(body)
        : titleOnly && title.trim().isNotEmpty
        ? [body]
        : const <String>[];
    return _Source(
      title,
      passages,
      (passage) => card(
        (_, {maxChars = 140}) => UnifiedLocalSearchStore.buildContextSnippet(
          passage,
          const [],
          maxChars: maxChars,
        ),
      ),
    );
  }

  final String title;
  final List<String> passages;
  final UnifiedLocalHit Function(String passage) card;
}
