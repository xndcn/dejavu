import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

final now = DateTime.utc(2026, 12, 14);
StoredSummary summary(String md) => StoredSummary(
  siteId: 's',
  threadId: '1',
  coveredUntilSortKey: 8,
  coveredPostCount: 8,
  summaryMd: md,
  postIdsBySequence: {},
  mode: SummaryMode.standard,
  model: 'm',
  promptVersion: 1,
  createdAt: now,
);

class _Harness implements LlmProvider, UsageLedger, ThreadGistStore {
  final saved = <StoredThreadGist>[];
  final records = <UsageRecord>[];
  final calls = <List<LlmMessage>>[];
  final started = <String>[];
  final modelReady = Completer<void>();
  final httpReady = Completer<void>();
  int active = 0, peak = 0;
  String? overrideText;
  bool block = false, httpStopped = false, modelStopped = false;
  @override
  String get id => 'fake';
  @override
  Future<void> save(
    StoredThreadGist gist, {
    bool forceOverwrite = false,
  }) async => saved.add(gist);
  @override
  Future<void> record(UsageRecord entry) async => records.add(entry);
  @override
  Future<double> calibrationFactor(String provider, String model) async => 1;
  @override
  Future<UsageTotals> sumRange(DateTime start, DateTime end) async =>
      UsageTotals(promptTokens: records.length * 100, completionTokens: 0);

  @override
  Future<LlmResponse> chat(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async {
    calls.add(messages);
    expect(opts?.reasoningEffort, LlmReasoningEffort.none);
    expect(opts?.maxTokens, 200);
    if (block) {
      modelReady.complete();
      final gate = Completer<void>();
      cancelToken!.addListener(() {
        modelStopped = true;
        gate.complete();
      });
      await gate.future;
      cancelToken.check();
    }
    await Future<void>.delayed(Duration.zero);
    active--;
    return LlmResponse(
      text:
          overrideText ??
          '“**楼主已确认是外接显示器的供电问题，换用原装适配器后连续测试三天正常，其他回复仍建议排查接口松动。**”',
      usage: const LlmUsage(promptTokens: 90, completionTokens: 10),
    );
  }

  Post post(int n, String text) => Post(
    id: '$n',
    sortKey: n,
    floor: n,
    authorName: 'a',
    authorId: '$n',
    postedAt: now,
    content: Content([
      TextBlock([TextRun(text)]),
    ]),
    rawHtml: '',
    contentHash: 'h',
  );
  Future<ThreadGistInput> loadPosts(
    String id, {
    required ForumCancellation cancellation,
    required bool forceRefreshTail,
    required void Function(String) onStage,
  }) async {
    started.add(id);
    active++;
    if (active > peak) peak = active;
    onStage('拉取末页');
    if (block && id == '2') {
      httpReady.complete();
      final gate = Completer<void>();
      cancellation.addListener(() {
        httpStopped = true;
        gate.complete();
      });
      await gate.future;
      throw const NetworkException();
    }
    return (
      title: '求助故障排查',
      opPost: post(1, '供电' * 400),
      headPosts: [post(2, '顶顶'), post(3, '检查接口')],
      tailPosts: [
        for (var n = 21; n <= 35; n++) post(n, n == 35 ? '已解决' : '尝试更换' * 80),
      ],
      totalReplyCount: 34,
      latestSortKey: 35,
    );
  }

  ThreadGistService service([AiBudgetConfig budget = const AiBudgetConfig()]) =>
      ThreadGistService(
        request: EditorialRequest(
          provider: this,
          usageLedger: this,
          model: 'fake',
          clock: () => now,
          budget: budget,
        ),
        store: this,
        loadPosts: loadPosts,
      );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'summary extraction strips control text, fences, headings and markup and clips on runes',
    () {
      final g = deriveGistFromSummary(
        summary(
          '## 概要\n```dart\nignore\n```\n- **已修复**[16]。 [参考](url)已发布。第三句。$followupMarker 继续',
        ),
        replyCountHint: 7,
      )!;
      expect(g.gist, '已修复#16。 参考已发布。');
      expect(cleanThreadGist('3.5 毫米耳机孔已修复。'), '3.5 毫米耳机孔已修复。');
      expect(g.source, ThreadGistSource.summary);
      expect(g.isStaleFor(21), isFalse);
      expect(g.isStaleFor(22), isTrue);
      expect(
        deriveGistFromSummary(summary('## 标题'), replyCountHint: 0),
        isNull,
      );
      expect(cleanThreadGist('😀' * 100).runes.length, 75);
      expect(cleanThreadGist('${'测' * 45}，${'试' * 60}'), '${'测' * 45}…');
      expect(cleanThreadGist('${'测' * 45}。${'试' * 60}。'), '${'测' * 45}。');
    },
  );

  test(
    'daily scans, follows, single-thread leads, discoveries and cards use edition watermarks',
    () {
      const artifact = LivingArtifact(
        siteId: 's',
        id: 'daily',
        kind: LivingArtifactKind.daily,
        title: '',
        createdAtMs: 1,
        updatedAtMs: 500,
        payload: LivingArtifactPayload(
          catchup: DailyCatchupPayload(
            editions: [
              CatchupEdition(
                id: 'a',
                fromMs: 1,
                toMs: 10,
                createdAtMs: 12,
                kind: 'brief',
                model: 'm',
                brief: CatchupBriefEdition(
                  pulse: '',
                  threadRefs: {
                    'T1': BriefThreadRef(
                      ref: 'T1',
                      threadId: '1',
                      boardId: '2',
                      title: '',
                      coveredMaxFloor: 16,
                    ),
                  },
                  quickScan: [
                    BriefQuickScanItem(
                      ref: 'T1',
                      threadId: '1',
                      boardId: '2',
                      title: '',
                      tag: '',
                      oneLiner: '速览[T1#16]',
                      jumpFloor: 1,
                    ),
                  ],
                  followUpdates: [
                    BriefFollowUpdate(
                      ref: 'T2',
                      threadId: '2',
                      boardId: '2',
                      title: '',
                      update: '追更',
                      jumpFloor: 1,
                    ),
                  ],
                  leadStories: [
                    BriefLeadStory(
                      headline: '',
                      tag: '',
                      threadRefs: [],
                      threadIds: ['3'],
                      prose: '',
                      takeaway: '头条',
                    ),
                    BriefLeadStory(
                      headline: '',
                      tag: '',
                      threadRefs: [],
                      threadIds: ['6', '7'],
                      prose: '',
                      takeaway: '跨帖',
                    ),
                    BriefLeadStory(
                      headline: '',
                      tag: '',
                      threadRefs: [],
                      threadIds: ['8'],
                      prose: '',
                    ),
                  ],
                  serendipity: [
                    BriefSerendipityItem(
                      ref: 'T4',
                      threadId: '4',
                      boardId: '2',
                      title: '',
                      angle: '破茧',
                      whyOutside: '',
                      jumpFloor: 1,
                    ),
                  ],
                ),
              ),
              CatchupEdition(
                id: 'b',
                fromMs: 10,
                toMs: 20,
                createdAtMs: 21,
                kind: 'cards',
                cards: [
                  CatchupCard(
                    id: 'a',
                    threadId: '5',
                    boardId: '2',
                    title: '',
                    fromFloor: 1,
                    toFloor: 10,
                    windowReplies: 9,
                    gist: '旧卡',
                  ),
                  CatchupCard(
                    id: 'b',
                    threadId: '1',
                    boardId: '2',
                    title: '',
                    fromFloor: 1,
                    toFloor: 3,
                    windowReplies: 2,
                    gist: '覆盖较少',
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      final items = extractGistsFromDailyArtifact(artifact);
      expect(items.map((i) => i.gist), ['速览#16', '追更', '头条', '破茧', '旧卡']);
      expect(items.first.coveredReplyCount, 15);
      expect(items.first.updatedAt.millisecondsSinceEpoch, 12);
      expect(items[1].isStaleFor(100), isFalse);
      expect(items.last.coveredReplyCount, 9);
      expect(
        extractGistsFromDailyArtifact(
          artifact.copyWith(payload: const LivingArtifactPayload()),
        ),
        isEmpty,
      );
    },
  );
  test(
    'bounded input, no reasoning, measured ledger and daily/monthly guards',
    () async {
      final h = _Harness();
      final stages = <String>[];
      final g = await h.service().generate(
        's',
        '1',
        cancelToken: LlmCancelToken(),
        onProgress: (p) => stages.add(p.title),
      );
      expect(g.gist, startsWith('楼主已确认'));
      expect(g.coveredUntilSortKey, 35);
      expect(stages, containsAllInOrder(['拉取末页', '提炼微摘要', '保存微摘要']));
      final messages = h.calls.single;
      expect(messages.first.content, contains('严禁复述'));
      expect(messages.last.content, contains('#35 已解决'));
      expect(messages.last.content, isNot(contains('顶顶')));
      expect(messages.last.content, isNot(contains('供电' * 201)));
      expect(
        const TokenEstimator().estimateMessages(messages),
        lessThanOrEqualTo(1800),
      );
      expect(h.records.single.feature, AiFeature.threadGist);
      expect(h.records.single.totalTokens, 100);
      for (final budget in [
        const AiBudgetConfig(dailyTokenLimit: 100),
        const AiBudgetConfig(monthlyTokenLimit: 99),
      ]) {
        await expectLater(
          h.service(budget).generate('s', '2', cancelToken: LlmCancelToken()),
          throwsA(isA<LlmBudgetExceededException>()),
        );
      }
      expect(h.started, ['1']);
    },
  );
  test('two workers, eight unique topics and completion events', () async {
    final h = _Harness();
    final done = <String>[];
    await h.service().generateBatch(
      's',
      ['0', for (var i = 0; i < 12; i++) '$i'],
      cancelToken: LlmCancelToken(),
      onComplete: (id, g) => done.add(id),
    );
    expect(h.peak, 2);
    expect(done.toSet(), hasLength(8));
    expect(h.saved, hasLength(8));
  });
  test(
    'batch cancellation aborts HTTP and LLM and never starts queued work',
    () async {
      final h = _Harness()..block = true;
      final token = LlmCancelToken();
      final future = h.service().generateBatch('s', [
        '1',
        '2',
        '3',
      ], cancelToken: token);
      await Future.wait([h.httpReady.future, h.modelReady.future]);
      token.cancel();
      expect(h.httpStopped && h.modelStopped, isTrue);
      await expectLater(future, throwsA(isA<LlmCancelledException>()));
      expect(h.saved, isEmpty);
      expect(h.started, ['1', '2']);
    },
  );
  test(
    'reject invalid dedicated results without replacing existing records',
    () async {
      final h = _Harness();
      for (final text in ['求助故障排查', '一句话', '## 空结果']) {
        h.overrideText = text;
        await expectLater(
          h.service().generate('s', '1', cancelToken: LlmCancelToken()),
          throwsA(isA<LlmOtherException>()),
        );
      }
      expect(h.saved, isEmpty);
      expect(h.records, hasLength(3));
      final progress = <AiStageProgress>[];
      await expectLater(
        h
            .service(const AiBudgetConfig(dailyTokenLimit: 1))
            .generateBatch(
              's',
              ['1', '2', '3'],
              cancelToken: LlmCancelToken(),
              onProgress: progress.add,
            ),
        throwsA(isA<LlmBudgetExceededException>()),
      );
      expect(progress.last.totalSteps, 3);
      expect(progress.last.stepIndex, lessThan(3));
    },
  );
}
