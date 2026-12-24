import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:test/test.dart';

String json(String text, {String quote = ''}) => ContentCodec.encode(
  Content([
    if (quote.isNotEmpty)
      QuoteBlock([
        TextBlock([TextRun(quote)]),
      ]),
    TextBlock([TextRun(text)]),
  ]),
);

class _SelectLog extends QueryInterceptor {
  final statements = <String>[];
  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    statements.add(statement);
    return executor.runSelect(statement, args);
  }
}

void main() {
  late DejavuDatabase db;
  late SemanticCorpus corpus;

  setUp(() {
    db = DejavuDatabase(NativeDatabase.memory());
    corpus = SemanticCorpus(db, 's');
  });
  tearDown(() => db.close());

  Future<void> thread(String id, String title, {String board = '2'}) => db
      .into(db.threadMetaTable)
      .insertOnConflictUpdate(
        ThreadMetaTableCompanion.insert(
          siteId: 's',
          threadId: id,
          boardId: board,
          title: title,
          authorName: 'a',
          authorId: '1',
          createdDateMs: 1,
          lastPostAtMs: 1,
          lastPosterName: 'a',
          fetchedAtMs: 1,
        ),
      );

  Future<void> post(
    String id,
    String text, {
    String thread = 't1',
    int floor = 2,
    String hash = 'h',
    String quote = '',
    bool deleted = false,
    String site = 's',
  }) => db
      .into(db.postCacheTable)
      .insertOnConflictUpdate(
        PostCacheTableCompanion.insert(
          siteId: site,
          postId: id,
          threadId: thread,
          sortKey: floor,
          floor: Value(floor),
          authorName: 'a',
          authorId: '1',
          postedAtMs: 1,
          rawHtml: '',
          contentJson: json(text, quote: quote),
          plainText: Value(text),
          parserVersion: 1,
          contentHash: hash,
          isDeleted: Value(deleted),
          fetchedAtMs: 1,
        ),
      );

  Future<List<SemanticStamp>> stamps(SemanticKind kind) async => [
    await for (final page in corpus.stamps(kind)) ...page,
  ];
  Future<List<SemanticDocument>> documents(SemanticKind kind) async =>
      corpus.documents(await stamps(kind));
  SemanticMatch match(SemanticKind kind, String ref, [int passage = 0]) =>
      (key: (kind: kind, ref: ref), passage: passage, score: 1);

  test('posts are read with their title and without quotes', () async {
    await thread('t1', '夏天睡不好');
    await post('p1', '如题', floor: 1);
    await post('p2', '换了遮光窗帘以后好多了', quote: '引用别人的话');
    await post('p3', '顶');
    await post('p4', '这条已经被删除了所以不该出现', deleted: true);
    await post('p5', '另一个站点的内容不该出现在这里', site: 'other');

    final found = await documents(SemanticKind.post);
    expect(
      {for (final d in found) d.key.ref: d.passages},
      {
        'p1': ['夏天睡不好\n如题'],
        'p2': ['夏天睡不好\n换了遮光窗帘以后好多了'],
        // Recorded as considered, so later passes skip it.
        'p3': <String>[],
      },
    );
    expect(found.map((d) => d.key.ref), ['p3', 'p2', 'p1'], reason: '新内容在前');
  });

  test('a stamp follows the text and the title', () async {
    await thread('t1', '旧标题');
    await post('p1', '换了遮光窗帘以后好多了');
    final first = (await stamps(SemanticKind.post)).single;
    expect((await stamps(SemanticKind.post)).single, first);
    await post('p1', '换了遮光窗帘以后好多了', hash: 'h2');
    final edited = (await stamps(SemanticKind.post)).single;
    await thread('t1', '新标题');
    final renamed = (await stamps(SemanticKind.post)).single;
    expect({first.stamp, edited.stamp, renamed.stamp}, hasLength(3));
  });

  test('listing walks the rowid instead of sorting the table', () async {
    final log = _SelectLog();
    final other = DejavuDatabase(NativeDatabase.memory().interceptWith(log));
    addTearDown(other.close);
    final library = SemanticCorpus(other, 's');
    await library.stamps(SemanticKind.post).drain<void>();
    await library.stamps(SemanticKind.image).drain<void>();
    final paged = log.statements.where((s) => s.contains('rowid<?')).toList();
    expect(paged, hasLength(2));
    for (final sql in paged) {
      final plan = await other
          .customSelect(
            'EXPLAIN QUERY PLAN $sql',
            variables: [
              Variable.withString('s'),
              Variable.withInt(1),
              Variable.withInt(1),
            ],
          )
          .get();
      final steps = plan.map((row) => row.read<String>('detail')).join('\n');
      expect(steps, contains('INTEGER PRIMARY KEY (rowid<?)'));
      expect(steps, isNot(contains('TEMP B-TREE FOR ORDER BY')));
    }
  });

  test('a large cache is listed completely', () async {
    await db.batch((b) {
      b.insertAll(db.postCacheTable, [
        for (var i = 0; i < 4100; i++)
          PostCacheTableCompanion.insert(
            siteId: 's',
            postId: '$i',
            threadId: 't',
            sortKey: i,
            authorName: 'a',
            authorId: '1',
            postedAtMs: 1,
            rawHtml: '',
            contentJson: '{}',
            parserVersion: 1,
            contentHash: 'h',
            fetchedAtMs: 1,
          ),
      ]);
    });
    final all = await stamps(SemanticKind.post);
    expect(all.map((s) => s.key.ref).toSet(), hasLength(4100));
  });

  test('notes use the reader\'s own words before the saved floor', () async {
    Future<void> note(String id, {String text = ''}) => db
        .into(db.localPostNoteTable)
        .insert(
          LocalPostNoteTableCompanion.insert(
            siteId: 's',
            threadId: 't1',
            postId: id,
            boardId: '2',
            boardName: 'B',
            threadTitle: '标题',
            authorId: '1',
            authorName: 'a',
            postedAtMs: 1,
            savedAtMs: 1,
            updatedAtMs: 1,
            contentJson: json('收藏下来的原楼内容'),
            contentHash: 'h',
            plainText: '收藏下来的原楼内容',
            noteText: Value(text),
          ),
        );
    await note('n1', text: '周末试试');
    await note('n2');
    await db
        .into(db.localPostHighlightTable)
        .insert(
          LocalPostHighlightTableCompanion.insert(
            id: 'h',
            siteId: 's',
            threadId: 't1',
            postId: 'n1',
            color: 'c',
            blockIndex: 0,
            startOffset: 0,
            endOffset: 1,
            exactText: '先换窗帘',
            createdAtMs: 1,
            updatedAtMs: 1,
          ),
        );
    expect(
      {
        for (final d in await documents(SemanticKind.note))
          d.key.ref: d.passages,
      },
      {
        'n1': ['标题\n周末试试\n先换窗帘'],
        'n2': ['标题\n收藏下来的原楼内容'],
      },
    );
    final card = (await corpus.hydrate([
      match(SemanticKind.note, 'n1'),
    ])).single;
    expect(card.hit.id, 'note_n1');
    expect(card.hit.snippet, '先换窗帘');
    expect(card.hit.noteExcerpt, '周末试试');
  });

  test('favorites, AI documents and recognised images are covered', () async {
    await thread('t1', '发票整理');
    await db
        .into(db.forumFavoriteThreadTable)
        .insert(
          ForumFavoriteThreadTableCompanion.insert(
            siteId: 's',
            threadId: 't1',
            title: '发票整理',
            boardId: '2',
            boardName: 'B',
            syncedAtMs: 1,
          ),
        );
    await db
        .into(db.aiSummaryTable)
        .insert(
          AiSummaryTableCompanion.insert(
            siteId: 's',
            threadId: 't1',
            coveredUntilSortKey: 1,
            coveredPostCount: 1,
            summaryMd: '## 结论\n**按月归档**最省事',
            postIdsBySequenceJson: '[]',
            model: 'm',
            promptVersion: 1,
            createdAtMs: 1,
          ),
        );
    for (final (id, kind) in [('daily:x', 'daily'), ('old', 'dossier')]) {
      await db
          .into(db.aiLivingArtifactTable)
          .insert(
            AiLivingArtifactTableCompanion.insert(
              siteId: 's',
              id: id,
              kind: kind,
              title: '今日情报',
              payloadJson: const Value('{"summaryMd":"大家在聊报销流程"}'),
              createdAtMs: 1,
              updatedAtMs: 1,
            ),
          );
    }
    await post('p1', '见图', floor: 3);
    await LocalImageTextStore(db, 's').save(
      const LocalImageTextRow(
        siteId: 's',
        imageHash: 'hash',
        model: 'm',
        revision: 'r1',
        originalText: '增值税电子普通发票 合计 128 元',
        metadataJson: '{}',
        updatedAtMs: 1,
        ocrText: '增值税电子普通发票 合计 128 元',
      ),
      [
        (
          url: 'https://example.com/a.png',
          threadId: 't1',
          postId: 'p1',
          floor: 3,
          imageIndex: 1,
        ),
      ],
    );

    expect((await documents(SemanticKind.favorite)).single.passages, ['发票整理']);
    final ai = {
      for (final d in await documents(SemanticKind.ai)) d.key.ref: d.passages,
    };
    expect(ai, {
      'sum:t1|standard': ['发票整理\n结论\n按月归档 最省事'],
      'art:daily:x': ['今日情报\n大家在聊报销流程'],
    });
    final image = (await documents(SemanticKind.image)).single;
    expect(image.passages, ['发票整理\n增值税电子普通发票 合计 128 元']);

    final cards = await corpus.hydrate([
      match(SemanticKind.image, image.key.ref),
      match(SemanticKind.ai, 'art:daily:x'),
      match(SemanticKind.ai, 'sum:t1|standard'),
      match(SemanticKind.favorite, 't1'),
    ]);
    expect(cards.map((c) => c.hit.category), [
      LocalSearchCategory.post,
      LocalSearchCategory.ai,
      LocalSearchCategory.ai,
      LocalSearchCategory.favorite,
    ]);
    expect(cards.first.hit.imageIndex, 1);
    expect(cards.first.passage, '增值税电子普通发票 合计 128 元');
    expect(cards[1].hit.artifactId, 'daily:x');
  });

  test('cards keep the ranking and drop hidden or missing rows', () async {
    await thread('t1', '可见');
    await thread('t2', '隐藏', board: '9');
    await post('p1', '第一条足够长的正文内容');
    await post('p2', '第二条足够长的正文内容', thread: 't2');
    await post('p3', '第三条足够长的正文内容');
    final cards = await corpus.hydrate(
      [
        match(SemanticKind.post, 'p3'),
        match(SemanticKind.post, 'gone'),
        match(SemanticKind.post, 'p2'),
        match(SemanticKind.post, 'p1'),
        // The post became shorter after it was indexed.
        match(SemanticKind.post, 'p1', 4),
      ],
      boardIds: {'2'},
    );
    expect(cards.map((c) => c.hit.postId), ['p3', 'p1']);
    expect(cards.first.hit.snippet, '第三条足够长的正文内容');
  });

  test('one thread fills at most two places and duplicates merge', () async {
    await thread('t1', '热门');
    await thread('t2', '另一个');
    for (var i = 1; i <= 4; i++) {
      await post('p$i', '热门帖里第 $i 条足够长的内容', floor: i);
    }
    await post('q1', '另一个帖子的首楼内容足够长', thread: 't2', floor: 1);
    await db
        .into(db.forumFavoriteThreadTable)
        .insert(
          ForumFavoriteThreadTableCompanion.insert(
            siteId: 's',
            threadId: 't2',
            title: '另一个',
            boardId: '2',
            boardName: 'B',
            syncedAtMs: 1,
          ),
        );
    final matches = [
      for (final id in ['p2', 'p3', 'p4', 'q1']) match(SemanticKind.post, id),
      match(SemanticKind.favorite, 't2'),
      match(SemanticKind.post, 'p1'),
    ];
    Future<List<String>> ids(
      List<SemanticMatch> from, {
      int limit = 9,
      List<UnifiedLocalHit> literal = const [],
    }) async => [
      for (final card in await semanticCards(
        corpus,
        from,
        limit: limit,
        literal: literal,
      ))
        card.hit.id,
    ];
    expect(await ids(matches), ['post_p2', 'post_p3', 'post_q1']);
    expect(await ids(matches, limit: 1), ['post_p2']);
    final shown = (await corpus.hydrate([matches.first])).single.hit;
    expect(await ids(matches, literal: [shown]), [
      'post_p3',
      'post_p4',
      'post_q1',
    ]);
    // A wanted row far down the ranking is still reached.
    expect(
      await ids([
        for (var i = 0; i < 300; i++) match(SemanticKind.post, 'gone$i'),
        match(SemanticKind.post, 'q1'),
      ]),
      ['post_q1'],
    );
  });
}
