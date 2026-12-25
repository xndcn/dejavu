import 'dart:convert';

import 'package:ai_core/ai_core.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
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
    await library.threads();
    final paged = log.statements.where((s) => s.contains('rowid<?')).toList();
    expect(paged, hasLength(3));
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
    expect(await corpus.cachedFloors(), 4100);
    expect(await SemanticCorpus(db, 'other').cachedFloors(), 0);
  });

  test('counting the cache reads an index, not the floors', () async {
    final log = _SelectLog();
    final other = DejavuDatabase(NativeDatabase.memory().interceptWith(log));
    addTearDown(other.close);
    await SemanticCorpus(other, 's').cachedFloors();
    final plan = await other
        .customSelect(
          'EXPLAIN QUERY PLAN '
          '${log.statements.singleWhere((s) => s.contains('COUNT(*)'))}',
          variables: [Variable.withString('s')],
        )
        .get();
    expect(plan.single.read<String>('detail'), contains('COVERING INDEX'));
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

  test('a long post shows the passage behind either of its vectors', () async {
    await thread('t1', '读书笔记');
    await post('p1', '${'甲' * 219}。${'乙' * 219}。');
    final texts = (await documents(SemanticKind.post)).single.passages;
    expect(texts, hasLength(4));
    final cards = await corpus.hydrate([
      for (var i = 0; i < 5; i++) match(SemanticKind.post, 'p1', i),
    ]);
    expect(cards.map((c) => c.passage[0]), ['甲', '甲', '乙', '乙']);
  });

  test('a daily is indexed with everything the reader sees in it', () async {
    CatchupEdition edition(String id, CatchupBriefEdition brief) =>
        CatchupEdition(
          id: id,
          fromMs: 1,
          toMs: 2,
          createdAtMs: 2,
          kind: 'brief',
          brief: brief,
        );
    final payload = LivingArtifactPayload(
      catchup: DailyCatchupPayload(
        editions: [
          const CatchupEdition(
            id: '旧',
            fromMs: 1,
            toMs: 2,
            createdAtMs: 2,
            kind: 'cards',
            topics: [
              CatchupTopic(
                id: 'x',
                headline: '供暖',
                reason: '多地降温',
                threadIds: ['9'],
              ),
            ],
            cards: [
              CatchupCard(
                id: 'c',
                threadId: '9',
                boardId: '2',
                title: '暖气不热',
                fromFloor: 1,
                toFloor: 2,
                windowReplies: 2,
                gist: '先放气再报修',
                points: [
                  CardPoint(text: '物业上门免费', floors: [2]),
                ],
              ),
            ],
          ),
          edition('早', const CatchupBriefEdition(pulse: '早间都在聊寒潮')),
          edition(
            '晚',
            const CatchupBriefEdition(
              pulse: '晚间转向年货',
              followUpdates: [
                BriefFollowUpdate(
                  ref: 'T1',
                  threadId: '1',
                  boardId: '2',
                  title: '路由器选购',
                  update: '楼主换了新固件',
                  jumpFloor: 3,
                ),
              ],
              leadStories: [
                BriefLeadStory(
                  headline: '返程票难抢',
                  tag: '出行',
                  threadRefs: ['T2'],
                  threadIds: ['2'],
                  prose: '有人改坐夜车[T2#5楼]。',
                  takeaway: '提前两周候补',
                  sides: [BriefLeadSide(label: '自驾派', view: '高速免费更划算')],
                ),
              ],
            ),
          ),
        ],
        recap: const DayRecap(
          dayLine: '忙碌的一天',
          journalProse: '下午读完了露营装备帖[R1#2]',
          generatedAtMs: 1,
        ),
      ),
    );
    await db
        .into(db.aiLivingArtifactTable)
        .insert(
          AiLivingArtifactTableCompanion.insert(
            siteId: 's',
            id: 'daily:2026-12-10',
            kind: 'daily',
            title: '2026-12-10 日报',
            brief: const Value('忙碌的一天'),
            payloadJson: Value(jsonEncode(payload.toJson())),
            createdAtMs: 1,
            updatedAtMs: 1,
          ),
        );
    final text = (await documents(SemanticKind.ai)).single.passages.single;
    expect(text.split('\n'), [
      '2026-12-10 日报',
      '忙碌的一天',
      '晚间转向年货',
      '路由器选购 楼主换了新固件',
      '返程票难抢 有人改坐夜车。 提前两周候补 自驾派 高速免费更划算',
      '早间都在聊寒潮',
      '供暖 多地降温',
      '暖气不热 先放气再报修 物业上门免费',
      '下午读完了露营装备帖',
    ]);
    // Literal search quotes the matching part instead of the one-line brief.
    final found = await UnifiedLocalSearchStore(
      db,
      siteId: 's',
    ).searchAll('夜车');
    expect(found.hits.single.snippet, contains('有人改坐夜车'));
  });

  test(
    'older daily payloads keep all windows, damaged ones the brief',
    () async {
      for (final (id, payload) in [
        (
          'a',
          '{"timelineEntries":[{"markdown":"## 午间\\n降价"},{"markdown":"晚间补货"}]}',
        ),
        ('b', '{"summaryMd":"结论","minorityMd":"也有人反对"}'),
        ('c', '{broken'),
        ('d', '{"catchup":{"editions":"x"}}'),
      ]) {
        await db
            .into(db.aiLivingArtifactTable)
            .insert(
              AiLivingArtifactTableCompanion.insert(
                siteId: 's',
                id: id,
                kind: 'daily',
                title: '日报',
                brief: const Value('一句话概括当天内容'),
                payloadJson: Value(payload),
                createdAtMs: 1,
                updatedAtMs: 1,
              ),
            );
      }
      expect(
        {
          for (final d in await documents(SemanticKind.ai))
            d.key.ref: d.passages.single,
        },
        {
          'art:a': '日报\n一句话概括当天内容\n午间\n降价\n晚间补货',
          'art:b': '日报\n一句话概括当天内容\n结论\n也有人反对',
          'art:c': '日报\n一句话概括当天内容',
          'art:d': '日报\n一句话概括当天内容',
        },
      );
    },
  );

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
    final verdicts = await semanticVerdicts(corpus, [
      ...matches,
      match(SemanticKind.post, 'gone'),
    ]).toList();
    expect(verdicts.map((v) => v.fate), [
      SemanticFate.shown,
      SemanticFate.shown,
      SemanticFate.threadFull,
      SemanticFate.shown,
      SemanticFate.repeated,
      SemanticFate.threadFull,
      SemanticFate.unavailable,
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

  test('a thread is read as its floors, opening post first', () async {
    await thread('t1', '夏天睡不好');
    await post('p9', '后来停了咖啡，慢慢能睡着了', floor: 3);
    await post('p1', '凌晨两三点还醒着，有什么办法', floor: 1);
    await post('p5', '这条已经被删除了所以不该出现', deleted: true);
    final found = (await corpus.thread('t1'))!;
    expect(found.title, '夏天睡不好');
    expect(found.text, '夏天睡不好\n凌晨两三点还醒着，有什么办法');
    expect(found.group.lead?.ref, 'p1');
    expect(found.group.members.map((k) => k.ref), ['p1', 'p9']);
    expect(
      {for (final s in found.stamps) s.key: s.stamp},
      {for (final s in await stamps(SemanticKind.post)) s.key: s.stamp},
      reason: '与后台整理用同一指纹，否则会反复重算',
    );
  });

  test('a thread known by title only, and one not known at all', () async {
    await thread('t1', '夏天睡不好');
    final found = (await corpus.thread('t1'))!;
    expect((found.text, found.group.lead), ('夏天睡不好', null));
    expect(found.stamps, isEmpty);
    expect(await corpus.thread('t2'), isNull);
    // Opened at a later page, so the opening post is not cached.
    await post('p7', '后来停了咖啡，慢慢能睡着了', floor: 60);
    final late = (await corpus.thread('t1'))!;
    expect(late.group.lead, isNull);
    expect(late.group.members, hasLength(1));
  });

  test('a floor stands for itself unless it is too short', () async {
    await thread('t1', '夏天睡不好');
    await post('p1', '顶一下', quote: '引用别人的话，本身足够长');
    await post('p2', '换了遮光窗帘以后好多了');
    expect(await corpus.floor('p1'), isNull);
    expect(await corpus.floor('p2'), '夏天睡不好\n换了遮光窗帘以后好多了');
    expect(await corpus.floor('gone'), isNull);
  });

  test('threads are grouped without hidden boards', () async {
    await thread('t1', '夏天睡不好');
    await thread('t2', '隐藏版块里的帖子', board: '9');
    for (var i = 1; i <= 501; i++) {
      await post('a$i', '第 $i 楼的内容够长了吧', floor: i);
    }
    await post('b1', '隐藏版块的内容', thread: 't2', floor: 1);
    await post('c1', '版块未知的内容', thread: 't3', floor: 4);
    final found = await corpus.threads(boardIds: {'2'});
    expect(found.keys, unorderedEquals(['t1', 't3']));
    expect(found['t1']!.members, hasLength(501), reason: '跨页不丢楼层');
    expect(found['t1']!.lead?.ref, 'a1');
    expect(found['t3']!.lead, isNull);
    expect(await corpus.threads(), hasLength(3));
  });

  test('cards leave out the thread being read', () async {
    await thread('t1', '夏天睡不好');
    await thread('t2', '换季失眠');
    await post('p1', '凌晨两三点还醒着，有什么办法');
    await post('p2', '停了咖啡以后慢慢能睡着了', thread: 't2');
    final cards = await semanticCards(
      corpus,
      [match(SemanticKind.post, 'p1'), match(SemanticKind.post, 'p2')],
      limit: 5,
      excludeThread: 't1',
    );
    expect(cards.map((c) => c.hit.postId), ['p2']);
  });
}
