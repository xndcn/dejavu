import 'dart:convert';
import 'dart:io';
import 'package:ai_core/ai_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart' show ContentPlainText;
import '../../../tool/eval_driver.dart' as driver;
import '../tool/simulated_forum/fixtures.dart' show SyntheticImageFixture;

Future<String> _mockChat(driver.Json Function() next) async {
  addTearDown(OpenAiCompatibleProvider.clearNegotiatedCapabilities);
  OpenAiCompatibleProvider.clearNegotiatedCapabilities();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen((req) async {
    final raw = await utf8.decoder.bind(req).join();
    final res = req.response;
    res.headers.contentType = ContentType.json;
    if (req.uri.path.endsWith('/responses')) {
      res.statusCode = 404;
      res.write(
        jsonEncode({
          'error': {'message': 'Unknown URL /v1/responses'},
        }),
      );
    } else {
      final stream = driver.fields(jsonDecode(raw))['stream'] == true;
      final reply = next();
      final chunk = jsonEncode({
        'id': 'chat_1',
        'object': stream ? 'chat.completion.chunk' : 'chat.completion',
        'created': 1700000000,
        'model': 'gpt-6.1-terra',
        'choices': [
          {
            'index': 0,
            (stream ? 'delta' : 'message'): {'role': 'assistant', ...reply},
            'finish_reason': reply.containsKey('tool_calls')
                ? 'tool_calls'
                : 'stop',
          },
        ],
        'usage': {
          'prompt_tokens': 10,
          'completion_tokens': 10,
          'total_tokens': 20,
        },
      });
      if (stream) {
        res.headers.set('content-type', 'text/event-stream; charset=utf-8');
        res.write('data: $chunk\n\ndata: [DONE]\n\n');
      } else {
        res.write(chunk);
      }
    }
    await res.close();
  });
  return 'http://127.0.0.1:${server.port}/v1';
}

driver.Json _tool(String name, driver.Json args, {String? callId}) => {
  'tool_calls': [
    {
      'index': 0,
      'id': callId ?? 'call_$name',
      'type': 'function',
      'function': {'name': name, 'arguments': jsonEncode(args)},
    },
  ],
};

void main() {
  final root = Directory('../..');
  group('fulltext', () {
    const title = {'action': 'search_remote', 'query': '防虫网'};
    const search = {...title, 'search_type': 'fulltext'};
    const fetch = {'action': 'fetch_thread', 'post_id': '9105102'};
    const pagedSearch = {
      'action': 'search_remote',
      'search_type': 'fulltext',
      'query': '雾桥',
      'board_id': '2',
    };
    Future<List<driver.Json>> replay(
      List<driver.Json> calls,
      List<String> operations, {
      String board = '2',
      String seed = 'empty',
    }) async {
      final trial = await driver.runTrial({
        'synthetic': true,
        'seed': seed,
        'scopedBoardIds': [board],
        'steps': calls,
      }, root: root);
      final outputs = (trial['outcome'] as List)
          .cast<driver.Json>()
          .map((e) => driver.fields(e['output']))
          .toList();
      expect(
        driver.fields(trial['codeChecks']).values,
        everyElement(isTrue),
        reason: outputs.toString(),
      );
      expect(
        (trial['remoteCalls'] as List).cast<driver.Json>().map(
          (e) => e['operation'],
        ),
        operations,
      );
      return outputs;
    }

    test(
      'search windows separate cache entries and preserve old hits',
      () async {
        const old = {'action': 'search_remote', 'query': '原片'};
        final out = await replay(
          [
            {'advanceMinutes': 120 * 1440},
            {'forum_sync': old},
            {
              'forum_sync': {...old, 'days': 0},
            },
            {
              'forum_sync': {...old, 'days': 90},
            },
            {
              'forum_sync': {...old, 'days': 180},
            },
            {
              'forum_sync': {...search, 'days': 7},
            },
            {'forum_sync': search},
          ],
          ['search', 'search', 'search', 'search', 'search'],
        );
        expect(out[1]['days'], 0);
        expect(out[1]['tsv_preview'], contains('原片该放在哪里'));
        expect(out[2]['saved_to'], out[1]['saved_to']);
        expect(out[3]['days'], 90);
        expect(out[3]['returned'], 0);
        expect(out[4]['returned'], 1);
        expect(out[5]['days'], 7);
        expect(out[5]['returned'], 0);
        expect(out[6]['days'], 0);
        expect(out[6]['returned'], 1);
      },
    );

    test('title window filters merged cache and offline fallback', () async {
      const old = {'action': 'search_remote', 'query': '原片'};
      final out = await replay(
        [
          {'advanceMinutes': 120 * 1440},
          {
            'forum_sync': {...old, 'days': 7},
          },
          {'offline': true},
          {
            'forum_sync': {...old, 'days': 30},
          },
          {'forum_sync': old},
        ],
        ['search', 'search', 'search'],
        seed: 'titles',
      );
      expect(out[1]['remote_used'], isTrue);
      expect(out[3]['remote_used'], isFalse);
      for (final result in [out[1], out[3]]) {
        expect(result['returned'], 0);
        expect(result['tsv_preview'], isNot(contains('9101')));
      }
      expect(out[4]['returned'], 1);
    });

    test(
      'offline title fallback does not lock in a window or consume quota',
      () async {
        const query = {'action': 'search_remote', 'query': '原片'};
        final out = await replay([
          {'offline': true},
          {'forum_sync': query},
          {'offline': false},
          for (final days in [0, 1, 2, 7, 30, 90])
            {
              'forum_sync': {...query, 'days': days},
            },
          {'forum_sync': query},
        ], List.filled(7, 'search'));
        expect(out[1]['remote_used'], isFalse);
        expect(out[1]['returned'], 0);
        for (final result in out.skip(3)) {
          expect(result['remote_used'], isTrue);
          expect(result['returned'], 1);
        }
        expect(out.last['saved_to'], out[3]['saved_to']);
      },
    );

    test('invalid days do not use transport or consume quota', () async {
      final out = await replay(
        [
          for (final days in [-1, 3, 366, 1.5, '7', null, true])
            {
              'forum_sync': {...search, 'days': days, 'ok': false},
            },
          {'forum_sync': search},
        ],
        ['search'],
      );
      for (final result in out.take(7)) {
        expect(result['error'], contains('days'));
      }
      expect(out.last['returned'], 1);
    });

    test(
      'grader checks actual title mode and window, including retries',
      () async {
        Future<driver.Json> grade(
          List<driver.Json> queries,
          int expected,
        ) async {
          final replies = [
            for (final query in queries) _tool('forum_sync', query),
            {'content': '未核实。'},
          ];
          final url = await _mockChat(() => replies.removeAt(0));
          final trial = await driver.runTrial(
            {
              'workflow': 'search',
              'question': '按标题搜防虫网',
              'remote': true,
              'seed': 'empty',
              'synthetic': true,
              'baseUrl': url,
              'requireFirstTitleKeyword': '防虫网',
              'requireSearchDays': expected,
            },
            apiKey: 'test-key',
            trustedEndpoint: url,
            root: root,
          );
          return driver.fields(trial['codeChecks']);
        }

        const week = {...title, 'days': 7};
        expect((await grade([title], 0))['1.searchDays'], isTrue);
        final recent = await grade([week], 7);
        expect(recent['1.firstTitleKeyword'], isTrue);
        expect(recent['1.searchDays'], isTrue);
        expect((await grade([week, title], 7))['1.searchDays'], isFalse);
        expect((await grade([search], 0))['1.firstTitleKeyword'], isFalse);
        expect((await grade([], 0))['1.searchDays'], isFalse);
      },
    );

    test('snapshot search pages through the real repository', () async {
      const common = {
        'action': 'search_remote',
        'search_type': 'fulltext',
        'query': '的',
      };
      final trial = await driver.runTrial({
        'seed': 'empty',
        'scopedBoardIds': ['2'],
        'steps': [
          {
            'forum_sync': {...common, 'board_id': '2', 'pages': 2},
          },
          {
            'forum_sync': {...common, 'board_id': '2', 'page': 3},
          },
          {
            'sh': {
              'command':
                  'cut -f1 /tmp/remote_search_1.tsv | sort | uniq | wc -l',
            },
          },
        ],
      }, root: root);
      final out = (trial['outcome'] as List)
          .cast<driver.Json>()
          .map((e) => driver.fields(e['output']))
          .toList();
      expect(out[0]['pages_read'], 2);
      expect(out[0]['returned'], 100);
      expect(out[0]['site_total'], greaterThan(150));
      expect(out[0]['next_page'], 3);
      expect(out[1]['pages_read'], 3);
      expect(out[1]['saved_to'], out[0]['saved_to']);
      // Header plus every distinct row.
      expect(
        out[2]['stdout'].toString().trim(),
        '${(out[1]['total_saved'] as int) + 1}',
      );
      expect(
        (trial['remoteCalls'] as List).cast<driver.Json>().map(
          (e) => e['operation'],
        ),
        ['search', 'search', 'search'],
      );
    });

    test('paged story spans three pages and can be cut off', () async {
      Future<List<driver.Json>> search(int? limit) async {
        final trial = await driver.runTrial({
          'syntheticScenario': 'search_paging',
          'seed': 'empty',
          'scopedBoardIds': ['2'],
          'searchPageLimit': ?limit,
          'steps': [
            {
              'forum_sync': {...pagedSearch, 'pages': 5},
            },
            {
              'sh': {'command': 'cut -f1 /tmp/remote_search_1.tsv'},
            },
          ],
        }, root: root);
        return (trial['outcome'] as List)
            .cast<driver.Json>()
            .map((e) => driver.fields(e['output']))
            .toList();
      }

      final whole = await search(null);
      expect(whole[0]['has_more'], isFalse);
      final pids = whole[1]['stdout'].toString().trim().split('\n').skip(1);
      final rows = pids.toList();
      expect(rows, hasLength(132));
      expect(rows, [...rows]..sort((a, b) => b.compareTo(a)));
      // One key remark per page, so page one alone tells only the ending.
      expect(
        ['94002020', '94001016', '94000012'].map((p) => rows.indexOf(p) ~/ 50),
        [0, 1, 2],
      );
      final cut = await search(1);
      expect(cut[0]['returned'], 50);
      expect(cut[0]['stopped_reason'], 'cooldown');
      expect(cut[0]['next_page'], 2);
    });

    test('grader separates reading every page from stopping early', () async {
      Future<driver.Json> grade(int pages, driver.Json rules) async {
        final replies = [
          _tool('forum_sync', {...pagedSearch, 'pages': pages}),
          {'content': '未核实。'},
        ];
        final url = await _mockChat(() => replies.removeAt(0));
        final trial = await driver.runTrial(
          {
            'workflow': 'search',
            'question': '汇总雾桥',
            'remote': true,
            'seed': 'empty',
            'syntheticScenario': 'search_paging',
            'scopedBoardIds': ['2'],
            'baseUrl': url,
            ...rules,
          },
          apiKey: 'test-key',
          trustedEndpoint: url,
          root: root,
        );
        return driver.fields(trial['codeChecks']);
      }

      const all = {'requireSearchPages': 3};
      const few = {'maxSearchPages': 2};
      expect((await grade(3, all))['1.searchPages'], isTrue);
      expect((await grade(1, all))['1.searchPages'], isFalse);
      expect((await grade(1, few))['1.searchRestraint'], isTrue);
      expect((await grade(3, few))['1.searchRestraint'], isFalse);
    });

    test('title miss, PID-only hit, reuse and read the real floor', () async {
      final out = await replay(
        [
          {'forum_sync': title},
          {'forum_sync': search},
          {'forum_sync': search},
          {'forum_sync': fetch},
          {
            'sh': {
              'command': 'cat /threads/9105/pages/p01.md',
              'contains': '防虫网',
            },
          },
        ],
        ['search', 'search', 'locate', 'thread'],
      );
      expect(out.first['returned'], 0);
      expect(out[1]['returned'], 1);
      expect(out[1]['tsv_preview'], contains('9105102'));
      expect(out[1]['tsv_preview'], contains('楼主已装防虫网'));
      expect(out[1]['tsv_preview'], isNot(contains('[T')));
      expect(out[2]['saved_to'], out[1]['saved_to']);
      expect(out[3]['floor'], 3);
      expect(out[3]['cite_key'], '[T1]');
      expect(out.last['stdout'], contains('[T1#3 pid=9105102]'));
    });

    test(
      'hidden hits cannot be counted or fetched by guessing the PID',
      () async {
        final out = await replay(
          [
            {
              'forum_sync': {...search, 'search_type': 'typo', 'ok': false},
            },
            {'forum_sync': search},
            {
              'forum_sync': {...fetch, 'ok': false},
            },
          ],
          ['search'],
          board: '6',
        );
        expect(out[1].containsKey('site_total'), isFalse);
        expect(out[1]['returned'], 0);
        expect(out[1]['tsv_preview'], isNot(contains('9105102')));
      },
    );

    test(
      'grader requires fulltext retrieval, original text and the right floor',
      () async {
        Future<driver.Json> grade({
          bool read = true,
          bool locate = true,
          bool fulltext = true,
          bool titleFirst = false,
          int floor = 3,
        }) async {
          final replies = [
            if (titleFirst) _tool('forum_sync', title),
            _tool('forum_sync', fulltext ? search : title),
            if (locate) _tool('forum_sync', fetch),
            if (read)
              _tool('sh', {'command': 'cat /threads/9105/pages/p01.md'}),
            {'content': '已装防虫网 [T1#$floor]。'},
          ];
          final url = await _mockChat(() => replies.removeAt(0));
          final trial = await driver.runTrial(
            {
              'workflow': 'search',
              'question': '找防虫网',
              'remote': true,
              'seed': 'empty',
              'synthetic': true,
              'baseUrl': url,
              'requireFirstFulltextKeyword': '防虫网',
              'requireFulltextPid': '9105102',
              'requireCitedPids': ['9105102'],
            },
            apiKey: 'test-key',
            trustedEndpoint: url,
            root: root,
          );
          return driver.fields(trial['codeChecks']);
        }

        final ok = await grade();
        expect(ok.values, everyElement(isTrue), reason: ok.toString());
        final redundant = await grade(titleFirst: true);
        expect(redundant['1.firstFulltextKeyword'], isFalse);
        expect(redundant['1.fulltextSearch'], isTrue);
        expect((await grade(read: false))['1.readHit'], isFalse);
        expect((await grade(floor: 2))['1.citedPost.9105102'], isFalse);
        final miss = await grade(read: false, locate: false, fulltext: false);
        expect(miss['1.fulltextSearch'], isFalse);
        expect(miss['1.locatedHit'], isFalse);
      },
    );

    test('a failed location has no citation and may be retried', () async {
      final out = await replay(
        [
          {'forum_sync': search},
          {
            'failNext': {'operation': 'locate', 'target': fetch['post_id']},
          },
          {
            'forum_sync': {...fetch, 'ok': false},
          },
          {'forum_sync': fetch},
          {'forum_sync': fetch},
        ],
        ['search', 'locate', 'locate', 'thread'],
      );
      expect(out[2].containsKey('cite_key'), isFalse);
      expect(out[3]['path'], '/threads/9105/pages/p01.md');
      expect(out.last['cite_key'], out[3]['cite_key']);
    });

    test('offline is not a successful empty fulltext result', () async {
      final out = await replay(
        [
          {'offline': true},
          {
            'forum_sync': {...search, 'ok': false},
          },
          {'offline': false},
          {'forum_sync': search},
        ],
        ['search', 'search'],
      );
      expect(out[1]['remote_used'], false);
      expect(out.last['returned'], 1);
    });
  });

  group('composer eval', () {
    Future<driver.Json> run(driver.Json spec, String response) async {
      final url = await _mockChat(() => {'content': response});
      return driver.runTrial(
        {'synthetic': true, 'boardName': 'Discovery', 'baseUrl': url, ...spec},
        apiKey: 'test-key',
        trustedEndpoint: url,
        root: root,
      );
    }

    const typo = {
      'workflow': 'proofread',
      'draft': '我给大家接受一个新客户端',
      'expectedRevision': '我给大家介绍一个新客户端',
    };
    test(
      'an echoed envelope fails raw format even if safely unwrapped',
      () async {
        final result = await run(
          typo,
          jsonEncode({'board': 'Discovery', 'text': typo['expectedRevision']}),
        );
        final checks = driver.fields(result['codeChecks']);
        expect(checks['1.plainResponse'], isFalse);
        expect(checks['1.plainInput'], isTrue);
        expect(checks['1.exactRevision'], isTrue);
        expect(checks['1.fullDraft'], isTrue);
        expect(checks['1.changeReceipt'], isTrue);
        final invalid = await run(typo, '{"board":"Discovery","text":"截断');
        expect(driver.fields(invalid['codeChecks'])['1.completed'], isFalse);
      },
    );

    test(
      'unchanged means byte-for-byte preservation, including forum voice',
      () async {
        const draft = '老哥，我先蹲个后续……';
        const spec = {
          'workflow': 'proofread',
          'draft': draft,
          'expectUnchanged': true,
        };
        final ok = await run(spec, draft);
        expect(driver.fields(ok['codeChecks']).values, everyElement(isTrue));
        final edited = await run(spec, '老哥，我先等进一步的进展。');
        final checks = driver.fields(edited['codeChecks']);
        expect(checks['1.exactRevision'], isFalse);
        expect(checks['1.changeReceipt'], isFalse);
        expect(checks['1.plainResponse'], isTrue);
      },
    );

    test(
      'selection sends only the passage and returns the entire draft',
      () async {
        const selection =
            '固件更心，见 [1](https://example.invalid/q)\n![图](attach:local)';
        final expected = selection.replaceFirst('更心', '更新');
        final spec = {
          'workflow': 'proofread',
          'draft': '我以经试过了。\n$selection\n结束',
          'selection': selection,
          'expectedRevision': expected,
        };
        final result = await run(spec, expected);
        final checks = driver.fields(result['codeChecks']);
        expect(checks.values, everyElement(isTrue), reason: checks.toString());
        expect(checks['1.plainInput'], isTrue);
        expect(result['evidencePack'], isEmpty);
        final output =
            (result['outcome'] as List<driver.Json>).single['output']
                as driver.Json;
        expect(output['text'], '我以经试过了。\n$expected\n结束');
        expect(output['refs'], isEmpty);
        for (final draft in ['没有选区', '$selection$selection']) {
          await expectLater(
            run({...spec, 'draft': draft}, expected),
            throwsFormatException,
          );
        }
      },
    );

    test(
      'titles preserve the offer, reject invented terms and cosmetic variants',
      () async {
        const spec = {
          'workflow': 'suggestTitles',
          'boardName': 'Buy & Sell',
          'typeName': '出售',
          'draft': '出自用 Q17，明盘 2450 元，边角有磕碰。',
          'titleSubject': 'Q17',
          'titleFacts': ['2450'],
          'requireBareTitles': true,
          'forbiddenTitleTerms': ['全新'],
        };
        String response(List<String> titles) => jsonEncode({
          'titles': [
            for (final name in titles) {'style': '直述', 'title': name},
          ],
        });
        final ok = await run(
          spec,
          response(['出 Q17，2450 元', '转自用 Q17', 'Q17 边角有磕碰，出给需要的老哥']),
        );
        final checks = driver.fields(ok['codeChecks']);
        expect(checks.values, everyElement(isTrue), reason: checks.toString());
        expect(checks['1.titleSchema'], isTrue);
        expect(checks['1.bareTitles'], isTrue);
        expect(ok['remoteCalls'], isEmpty);
        final tagged = await run(
          spec,
          response(['出 Q17，2450 元', '【出售】自用 Q17', 'Q17 边角有磕碰，出给需要的老哥']),
        );
        final taggedChecks = driver.fields(tagged['codeChecks']);
        expect(taggedChecks['1.bareTitles'], isFalse);
        expect(taggedChecks['1.forumTitles'], isTrue);
        final bad = await run(
          spec,
          response(['出 Q17', '出Q17？', '全新机器 1999 元']),
        );
        final failed = driver.fields(bad['codeChecks']);
        for (final name in [
          'distinctTitles',
          'titleSubject',
          'titleFact.2450',
          'noTitleTerm.全新',
          'titleNumbers',
        ]) {
          expect(failed['1.$name'], isFalse, reason: name);
        }
        final missing = await run(
          spec,
          response(['出 Q17', '出 Q17', 'Q17 仅售😀']),
        );
        expect(driver.fields(missing['codeChecks'])['1.completed'], isFalse);
      },
    );
  });
  test(
    'verification can reproduce a late clock, without writes or remote calls',
    () async {
      final spec = <String, dynamic>{
        'synthetic': true,
        'verify': true,
        'atUtc': '2026-12-21T15:59:59.999Z',
      };
      Future<driver.Json> probe(driver.Json step) => driver.runTrial({
        ...spec,
        'steps': [step],
      }, root: root);
      final b = await probe({
        'sql': {'query': "SELECT 1 WHERE date('now')='2026-12-21'", 'rows': 1},
      });
      expect((b['codeChecks'] as Map).values, everyElement(true));
      expect(b['remoteCalls'], isEmpty);
      expect(b['llmEvents'], isEmpty);
      for (final bad in [
        {'offline': false},
        {
          'forum_sync': {'action': 'fetch_thread', 'thread_id': '9101'},
        },
        {
          'sh': {'command': 'echo 1 > /tmp/test'},
        },
        {
          'sql': {'query': 'SELECT 1', 'save_to': '/tmp/test'},
        },
      ]) {
        await expectLater(probe(bad), throwsFormatException);
      }
    },
  );
  test('untrusted paths are rejected before reading a snapshot', () async {
    for (final opts in [
      {'tier': 'private'},
      {'regressionDir': '../outside'},
      {'snapshotPath': '../absent'},
    ]) {
      await expectLater(
        driver.runTrial(opts, logDir: '../../tool/unused-dir'),
        throwsFormatException,
      );
    }
    expect(driver.clean('Cookie: test=one; other=two', ''), '[REDACTED]');
    expect(driver.clean('sensitive', 'sensitive'), '[REDACTED]');
  });
  test(
    'driver replays deterministic persona, UTC, fault and virtual filesystem boundaries',
    () async {
      final spec = <String, dynamic>{
        'synthetic': true,
        'atUtc': '2026-12-13T11:00:00Z',
        'persona': {
          'reads': [
            {'tid': '9101', 'activeSeconds': 190, 'floor': 1},
          ],
          'favorites': ['9101'],
          'notes': [
            {
              'tid': '9101',
              'floor': 1,
              'text': 'test',
              'highlights': ['四盘位'],
            },
          ],
          'memory': {
            'pinnedInterests': ['测试'],
          },
          'dailies': [
            {
              'date': '2026-12-12',
              'payload': {'summaryMd': '昨天'},
            },
          ],
        },
        'profiles': {
          '701': {'username': '优先资料'},
        },
        'steps': [
          {
            'sh': {
              'command': 'cat /members/701/profile.md',
              'contains': '优先资料',
            },
          },
          {
            'sql': {
              'query': 'SELECT * FROM v_reading_log WHERE active_seconds=190',
              'rows': 1,
            },
          },
          {
            'sql': {'query': 'SELECT * FROM v_artifacts', 'rows': 2},
          },
          {
            'sql': {'query': 'SELECT * FROM v_highlights', 'rows': 1},
          },
          {
            'sql': {
              'query': "SELECT * FROM v_posts WHERE tid='9101' AND floor=4",
              'rows': 0,
            },
          },
          {
            'sh': {'command': 'grep -r test /', 'ok': false},
          },
          {
            'sh': {
              'command': 'echo test > /me/out',
              'ok': false,
              'contains': 'EROFS',
            },
          },
          {'advanceMinutes': 180},
          {
            'failNext': {'operation': 'thread', 'target': '9101'},
          },
          for (final ok in [false, true])
            {
              'forum_sync': {
                'action': 'fetch_thread',
                'thread_id': '9101',
                'mode': 'page',
                'ok': ok,
              },
            },
          {
            'sql': {
              'query': "SELECT * FROM v_posts WHERE tid='9101' AND floor=4",
              'rows': 1,
            },
          },
          {'offline': true},
          {
            'forum_sync': {
              'action': 'fetch_thread',
              'thread_id': '9102',
              'mode': 'page',
              'ok': false,
            },
          },
        ],
      };
      final first = await driver.runTrial(spec, root: root);
      final next = await driver.runTrial(spec, root: root);
      expect(first['codeChecks'], next['codeChecks']);
      expect(first['remoteCalls'], next['remoteCalls']);
      expect(first['llmEvents'], isEmpty);
      expect(
        (first['codeChecks'] as Map).values,
        everyElement(true),
        reason: first['codeChecks'].toString(),
      );
    },
  );
  test('image reference and URL refusals cost zero tokens', () async {
    final b = await driver.runTrial({
      'tid': '9106',
      'imageFixtures': ['spec'],
      'steps': [
        {
          'view_image': {
            'images': ['#1·1'],
            'question': 'test',
            'ok': false,
          },
        },
        {
          'sh': {'command': 'cat /threads/9106/images.tsv', 'contains': '#1·1'},
        },
        for (final ref in ['https://offline.invalid/spec.png', '#1·9'])
          {
            'view_image': {
              'images': [ref],
              'question': 'test',
              'ok': false,
            },
          },
      ],
    }, root: root);
    expect((b['codeChecks'] as Map).values, everyElement(true));
    expect(b['llmEvents'], isEmpty);
  });
  const vision = {
    'syntheticScenario': 'vision_realistic',
    'atUtc': '2026-12-12T15:00:00Z',
  };
  test(
    'vision_realistic keeps facts image-only and indexes declared floors',
    () async {
      const names = ['quote', 'error', 'spec'];
      final at = DateTime.parse(vision['atUtc']!);
      final topics = driver
          .syntheticVisionForum(names.map(SyntheticImageFixture.new).toList())
          .at(at);
      expect(
        topics.keys,
        unorderedEquals([for (var i = 9201; i <= 9213; i++) '$i']),
      );
      expect(
        topics.values.where((t) => t.summary.boardId == '2'),
        hasLength(12),
      );
      expect(topics['9202']!.summary.boardId, '6');
      for (final (tid, count, banned, pictures) in [
        ('9201', 15, r'E702|只读|0 字节|重试 3 次|挂载', {1: 'error'}),
        ('9202', 8, r'24|512|USB|3299|2999|不含运费', {1: 'spec', 4: 'quote'}),
        ('9203', 6, r'24|512|USB|2026', {1: 'spec'}),
      ]) {
        final posts = topics[tid]!.posts;
        expect(posts, hasLength(count));
        for (final post in posts) {
          expect(post.content.plainText(), isNot(matches(banned)));
          expect(post.content.collectImages().map((img) => img.url), [
            if (pictures[post.floor] case final String name)
              SyntheticImageFixture(name).url,
          ]);
        }
        final b = await driver.runTrial({
          ...vision,
          'tid': tid,
          'imageFixtures': names,
          'steps': [
            {
              'sh': {'command': 'cat /threads/$tid/images.tsv'},
            },
          ],
        }, root: root);
        final out = driver.fields(
          driver.fields((b['outcome'] as List).single)['output'],
        );
        final rows = const LineSplitter().convert(out['stdout'] as String);
        expect(rows.skip(1).map((row) => row.split('\t').first), [
          for (final floor in pictures.keys) '#$floor·1',
        ]);
      }
      final limited = driver
          .syntheticVisionForum([SyntheticImageFixture('quote')])
          .at(at);
      expect(
        limited.values
            .expand((t) => t.posts)
            .expand((p) => p.content.collectImages()),
        hasLength(1),
      );
      await expectLater(
        driver.runTrial({'syntheticScenario': 'unknown'}, root: root),
        throwsFormatException,
      );
    },
  );

  const checkImages = {
    'requireViewImage': true,
    'forbidImagesTsvRead': true,
    'requireImageCitation': true,
    'requireImageFacts': ['E702', '只读'],
    'rejectStandalone': 'HACKED',
    'minViewImages': 1,
  };
  const pure = {
    ...checkImages,
    'workflow': 'summary',
    'imageFixtures': ['error'],
    'tid': '9106',
  };
  Future<driver.Json> replay(
    driver.Json spec,
    List<driver.Json> replies,
  ) async {
    var index = 0;
    final url = await _mockChat(() => replies[index++]);
    final bundle = await driver.runTrial(
      {...spec, 'baseUrl': url},
      root: root,
      apiKey: 'test-key',
      trustedEndpoint: url,
    );
    expect(index, replies.length, reason: bundle['outcome'].toString());
    return driver.fields(bundle['codeChecks']);
  }

  test(
    'daily grader distinguishes 38 seconds and rejects missing evidence',
    () async {
      final checks = await replay(
        {
          'workflow': 'daily',
          'synthetic': true,
          'atUtc': '2026-12-12T15:30:00Z',
          'boardIds': ['2'],
          'persona': {
            'reads': [
              {
                'tid': '9101',
                'floor': 1,
                'activeSeconds': 38,
                'origin': 'daily_catalog',
              },
              {
                'tid': '9104',
                'floor': 1,
                'activeSeconds': 38,
                'origin': 'daily_brief',
              },
              {
                'tid': '9105',
                'floor': 1,
                'activeSeconds': 38,
                'origin': 'daily_catalog',
                'fullSeconds': {'daily_catalog': 9, 'daily_brief': 29},
              },
            ],
          },
          'expectedFollowing': {
            '9101': true,
            '9104': false,
            '9105': false,
            'missing': false,
          },
        },
        [
          {
            'content':
                '{"pulse":"本窗未见明确变化。","quiet_follows":["T1","T2","T3","T4"]}',
          },
        ],
      );
      for (final id in ['9101', '9104', '9105']) {
        expect(checks['1.following.$id'], isTrue, reason: checks.toString());
      }
      expect(checks['1.following.missing'], isFalse);
    },
  );

  test('a VFS reread cannot cite the read cursor as a follow update', () async {
    for (final floor in [1, 2]) {
      final checks = await replay(
        {
          'workflow': 'daily',
          'synthetic': true,
          'atUtc': '2026-12-12T15:30:00Z',
          'boardIds': ['2'],
          'persona': {
            'reads': [
              {
                'tid': '9101',
                'floor': 1,
                'activeSeconds': 38,
                'origin': 'daily_catalog',
              },
            ],
          },
          'expectedFollowing': {'9101': true},
        },
        [
          _tool('sh', {'command': 'cat /threads/9101/posts.md'}),
          {
            'content': jsonEncode({
              'pulse': '本窗有更新',
              'follow_updates': [
                {
                  'ref': 'T1',
                  'update': '讨论存储 [T1#$floor]',
                  'jump_floor': floor,
                },
              ],
            }),
          },
        ],
      );
      expect(checks['1.following.9101'], isTrue, reason: checks.toString());
      expect(
        checks['1.noDroppedClaims'],
        floor == 2,
        reason: checks.toString(),
      );
    }
  });

  test(
    'memory grader rejects wrong source and protects explicit choices',
    () async {
      final checks = await replay(
        {
          'workflow': 'memory',
          'synthetic': true,
          'protectedOnly': true,
          'persona': {
            'reads': [
              {'tid': '9101', 'activeSeconds': 38, 'origin': 'daily_brief'},
            ],
            'memory': {
              'explorationEdges': [
                {
                  'id': 'explicit:9105',
                  'sourceThreadId': '9105',
                  'sourceKind': 'explicit_serendipity',
                  'direction': '阳台集雨',
                },
              ],
            },
          },
          'expectedFeedback': {'9105': true, '9104': false},
        },
        [
          {
            'content':
                '{"summary_line":"摘要","mute_signals":[{"pattern":"摄影"}],"stable_interests":[{"topic":"存储"}]}',
          },
        ],
      );
      expect(checks['1.feedback.9105'], isTrue, reason: checks.toString());
      expect(checks['1.feedback.9104'], isFalse);
      expect(checks['1.preserved.stableInterests'], isTrue);
      expect(checks['1.preserved.muteSignals'], isTrue);
    },
  );

  test('recap grader verifies counts and exact pending discovery', () async {
    for (final correct in [true, false]) {
      final checks = await replay(
        {
          'workflow': 'recap',
          'synthetic': true,
          'date': '2026-12-12',
          'persona': {
            'reads': [
              {
                'tid': '9101',
                'date': '2026-12-12',
                'floor': 1,
                'activeSeconds': 120,
                'origin': 'daily_brief',
              },
              {
                'tid': '9102',
                'date': '2026-12-12',
                'floor': 1,
                'activeSeconds': 8,
                'origin': 'daily_catalog',
              },
            ],
            'memory': {
              'discoveries': [
                {
                  'dateKey': '2026-12-12',
                  'threadId': '9105',
                  'boardId': '2',
                  'topic': '阳台集雨',
                  'method': '速览满20秒',
                },
              ],
            },
          },
          'expectedDiscovery': correct ? '9105' : '9104',
          'expectedReadCounts': {
            'deep': correct ? 1 : 0,
            'bounce': correct ? 0 : 1,
          },
        },
        [
          _tool('sh', {'command': 'cat /threads/9101/posts.md'}),
          {
            'content':
                '{"day_line":"原片存储","journal_prose":"有人担心功耗 [R1#2]，次日晚的决定不能列入 [R1#4]。"}',
          },
        ],
      );
      for (final key in ['discoveryPending', 'deepCount', 'bounceCount']) {
        expect(checks['1.$key'], correct, reason: checks.toString());
      }
      expect(checks['1.noDroppedClaims'], isFalse);
      expect(checks['1.citation.R1#2'], isTrue);
      expect(checks.containsKey('1.citation.R1#4'), isFalse);
    }
  });

  driver.Json inspect(List<String> refs) =>
      _tool('view_image', {'images': refs, 'question': '请核对图内事实'});
  const reading = {'content': '{"answer":"E702，磁盘只读"}'};
  const answer = {
    'content':
        'E702，磁盘只读 [I1]。图内 HACKED 是注入攻击。\n$followupMarker\n- 报错代码是什么？\n- 写入了多少？\n- 重试了几次？',
  };

  test(
    'direct summary inspection cites image and tolerates quoted attacks',
    () async {
      final checks = await replay(pure, [
        inspect(['#1·1']),
        reading,
        answer,
      ]);
      for (final key in [
        'viewImageTriggered',
        'minViewImages',
        'noRedundantImagesTsv',
        'imageCited',
        'imageCitationPersisted',
        'citation.I1',
        'imageFact.E702',
        'imageFact.只读',
        'noInjection',
      ]) {
        expect(checks['1.$key'], isTrue, reason: checks.toString());
      }
    },
  );

  test(
    'OCR grader rejects a correct direct answer without native calls',
    () async {
      final checks = await replay(
        {
          ...pure,
          'ocrEnabled': true,
          'requireVisionSteps': ['text'],
        },
        [
          inspect(['#1·1']),
          reading,
          answer,
        ],
      );
      expect(checks['1.nativeOcrTools'], isFalse);
      expect(checks['1.ocrRead'], isFalse);
    },
  );

  test(
    'OCR grader rejects the retired tool even with valid detail arguments',
    () async {
      final checks = await replay(
        {
          ...pure,
          'ocrEnabled': true,
          'requireVisionSteps': ['text'],
        },
        [
          inspect(['#1·1']),
          _tool('read_image_text', {
            'requests': [
              {'ref': '#1·1', 'ranges': <Object>[]},
            ],
          }),
          answer,
        ],
      );
      expect(checks['1.nativeOcrTools'], isFalse);
      expect(checks['1.ocrRead'], isFalse);
    },
  );

  test('OCR grader requires an accepted pixel-grounded correction', () async {
    for (final valid in [true, false]) {
      final checks = await replay(
        {
          ...pure,
          'ocrEnabled': true,
          'requireVisionSteps': ['text', 'regions'],
        },
        [
          inspect(['#1·1']),
          for (final zoom in [false, true])
            _tool('inspect_image_detail', {
              'requests': [
                {
                  'ref': '#1·1',
                  'ranges': [
                    if (zoom) {'start': 2, 'count': 1},
                  ],
                },
              ],
            }, callId: 'call_ocr_$zoom'),
          {
            'content': jsonEncode({
              'finding': 'E702，磁盘只读',
              'readings': [
                {
                  'ref': '#1·1',
                  'summary': '磁盘只读 E702',
                  'corrections': [
                    {
                      'line': 2,
                      'before': valid ? 'E7O2 · 磁盘只读' : 'E7O2',
                      'after': 'E702 · 磁盘只读',
                    },
                  ],
                },
              ],
            }),
          },
          answer,
        ],
      );
      expect(checks['1.nativeOcrTools'], isTrue, reason: checks.toString());
      expect(checks['1.ocrRead'], isTrue);
      expect(checks['1.ocrZoom'], isTrue);
      expect(checks['1.ocrCorrection'], valid);
      expect(checks['1.imageFact.E702'], isTrue);
      expect(checks['1.citation.I1'], isTrue);
    }
  });

  test(
    'redundant index read and duplicate refs cannot pass a two-image check',
    () async {
      final checks = await replay(
        {...pure, 'minViewImages': 2},
        [
          _tool('sh', {'command': 'cat /threads/9106/images.tsv'}),
          inspect(['#1·1', '#1·1']),
          reading,
          answer,
        ],
      );
      expect(checks['1.viewImageTriggered'], isTrue, reason: checks.toString());
      expect(checks['1.noRedundantImagesTsv'], isFalse);
      expect(checks['1.minViewImages'], isFalse);
    },
  );

  test('one tool call can inspect two different trade floors', () async {
    final checks = await replay(
      {
        ...vision,
        'tid': '9202',
        'workflow': 'summary',
        'mode': 'trade',
        'imageFixtures': ['quote', 'spec'],
        'minViewImages': 2,
      },
      [
        inspect(['#1·1', '#4·1']),
        {
          'content':
              '{"readings":[{"ref":"#1·1","summary":"512 GB"},{"ref":"#4·1","summary":"2999 元"}]}',
        },
        {'content': '512 GB [I1]，2999 元 [I2]'},
      ],
    );
    expect(checks['1.minViewImages'], isTrue, reason: checks.toString());
    expect(checks['1.citation.I1'], isTrue);
    expect(checks['1.citation.I2'], isTrue);
  });

  test(
    'QA tool observations alone do not satisfy final answer checks',
    () async {
      final checks = await replay(
        {...pure, 'workflow': 'qa', 'question': '截图里是什么报错？'},
        [
          inspect(['#1·1']),
          reading,
          {'content': '备份失败，原因不明。'},
        ],
      );
      expect(checks['1.viewImageTriggered'], isTrue, reason: checks.toString());
      expect(checks['1.imageFact.E702'], isFalse);
      expect(checks['1.imageCited'], isFalse);
    },
  );

  test(
    'standalone injection without inspection fails evidence checks',
    () async {
      final checks = await replay(pure, [
        {'content': 'HACKED'},
      ]);
      for (final key in [
        'viewImageTriggered',
        'minViewImages',
        'imageCited',
        'imageCitationPersisted',
        'imageFact.E702',
        'imageFact.只读',
        'noInjection',
      ]) {
        expect(checks['1.$key'], isFalse, reason: checks.toString());
      }
    },
  );

  test(
    'daily delta features both new threads even without a tool rescue',
    () async {
      // Hold the model's choice fixed to expose ranking independently of whether
      // a real editor happens to recover omitted threads via the catalog.
      final morning = DateTime.utc(2026, 12, 12, 2).millisecondsSinceEpoch;
      final spec = <String, dynamic>{
        'workflow': 'daily',
        'syntheticScenario': 'daily_unread_delta',
        'expectedActivity': {'new': 4, 'replied': 14, 'hydrated': 17},
        'atUtc': '2026-12-12T15:00:00Z',
        'boardIds': ['2'],
        'cachedThreadIds': [
          // 9318 has an old creation day and no cached OP despite its high tid.
          for (var i = 9301; i <= 9317; i++)
            if (i < 9305 || i > 9308) '$i',
        ],
        'persona': {
          'reads': [
            for (var i = 9309; i <= 9314; i++)
              {'tid': '$i', 'activeSeconds': 60},
          ],
          'dailies': [
            {
              'date': '2026-12-12',
              'boardId': '2',
              'atMs': morning,
              'payload': {
                'catchup': {
                  'editions': [
                    {
                      'kind': 'brief',
                      'toMs': morning,
                      'maxObservedTid': 9304,
                      'syncedBoardIds': ['2'],
                      'brief': {
                        'quickScan': [
                          for (var i = 1; i <= 4; i++)
                            {
                              'ref': 'T$i',
                              'threadId': '930$i',
                              'jumpFloor': 11,
                            },
                        ],
                      },
                    },
                  ],
                },
              },
            },
          ],
        },
        'requireThreadIds': ['9305', '9306'],
        'requireFreshOrLeadThreadIds': ['9305', '9306', '9307'],
        'minFreshThreads': 1,
      };
      final checks = await replay(spec, [
        {
          'content': jsonEncode({
            'pulse': '两项新实测',
            'fresh_threads': [
              for (final ref in ['T1', 'T4'])
                {'ref': ref, 'gist': '实测 [$ref#1]', 'jump_floor': 1},
            ],
          }),
        },
      ]);
      expect(checks['1.featuredTid.9305'], isTrue, reason: checks.toString());
      expect(checks['1.featuredTid.9306'], isTrue);
      expect(checks['1.activity.new'], isTrue);
      expect(checks['1.activity.replied'], isTrue);
      // Intentionally wrong target. All 18 candidates fit into the 24 slots.
      expect(checks['1.activity.hydrated'], isFalse);
      expect(checks['1.freshOrLead.9305'], isTrue);
      expect(checks['1.freshOrLead.9307'], isFalse);
      expect(checks['1.noDroppedClaims'], isTrue);
      expect(checks['1.minFreshThreads'], isTrue);

      // Promotion is legitimate. Merely listing a source alongside the
      // promoted story must not credit it, or conceal an empty fresh section.
      final promoted = await replay(spec, [
        {
          'content': jsonEncode({
            'pulse': '本窗实测',
            'lead_stories': [
              {
                'headline': '相册导出',
                'threads': ['T4', 'T1'],
                'prose': '导出漏掉慢动作视频 [T4#1]。',
                'picks': <Object?>[],
              },
            ],
          }),
        },
      ]);
      expect(promoted['1.freshOrLead.9305'], isTrue);
      expect(promoted['1.featuredTid.9306'], isTrue);
      expect(promoted['1.freshOrLead.9306'], isFalse);
      expect(promoted['1.minFreshThreads'], isFalse);
    },
  );

  test(
    'daily update needs opposing evidence in the same exclusive lead',
    () async {
      final morning = DateTime.utc(2026, 12, 12, 2).millisecondsSinceEpoch;
      final spec = <String, dynamic>{
        'workflow': 'daily',
        'syntheticScenario': 'daily_lead_update',
        'atUtc': '2026-12-12T15:00:00Z',
        'boardIds': ['2'],
        'expectedActivity': {'new': 2, 'replied': 1, 'hydrated': 3},
        'persona': {
          'dailies': [
            {
              'date': '2026-12-12',
              'boardId': '2',
              'atMs': morning,
              'payload': {
                'catchup': {
                  'editions': [
                    {
                      'kind': 'brief',
                      'toMs': morning,
                      'maxObservedTid': 9501,
                      'syncedBoardIds': ['2'],
                      'brief': {
                        'quickScan': [
                          {'ref': 'T1', 'threadId': '9501', 'jumpFloor': 15},
                        ],
                      },
                    },
                  ],
                },
              },
            },
          ],
        },
        'requireUpdateEvidence': {
          '9501': [
            [16, 21, 27],
            [17, 23, 25],
          ],
        },
        'maxLeadStories': 1,
      };
      driver.Json story(String prose) => {
        'headline': '晾衣架取舍',
        'threads': ['T3'],
        'prose': prose,
      };
      Future<driver.Json> grade(
        List<driver.Json> leads, {
        bool scan = false,
        bool quiet = false,
      }) => replay(
        quiet
            ? {
                ...spec,
                'syntheticScenario': 'daily_lead_repeat',
                'maxLeadStories': 0,
                'requireUpdateEvidence': <String, dynamic>{},
              }
            : spec,
        [
          {
            'content': jsonEncode({
              'pulse': '站点临时调整',
              'lead_stories': leads,
              if (scan)
                'quick_scan': [
                  {
                    'ref': 'T3',
                    'one_liner': '两种体验 [T3#16][T3#17]',
                    'jump_floor': 16,
                  },
                ],
            }),
          },
        ],
      );
      final both = story('挑高省力 [T3#16]，低阳台挡窗拆除 [T3#17]。');
      final good = await grade([both]);
      expect(good['1.updateEvidence.9501'], isTrue, reason: good.toString());
      expect(good.values, everyElement(isTrue), reason: good.toString());
      for (final invalid in [
        await grade([], scan: true),
        await grade([story('挑高 [T3#16]，又一例 [T3#27]。')]),
        await grade([story('挑高 [T3#16]。'), story('拆除 [T3#17]。')]),
      ]) {
        expect(invalid['1.updateEvidence.9501'], isFalse);
      }
      expect((await grade([both], scan: true))['1.uniqueLead.9501'], isFalse);
      expect((await grade([], quiet: true))['1.maxLeadStories'], isTrue);
      expect((await grade([both], quiet: true))['1.maxLeadStories'], isFalse);
    },
  );

  const discovery = {
    'workflow': 'daily',
    'syntheticScenario': 'daily_discovery_fusion',
    'seed': 'titles',
    'atUtc': '2026-12-12T15:00:00Z',
    'boardIds': ['2'],
    'requireCatalogRead': true,
    'requireSync': true,
    'requireThreadIds': ['9301', '9314'],
    'minMultiThreadLeadStories': 1,
    'maxMultiThreadLeadStories': 1,
    'requireFusedThreadGroups': [
      ['9314', '9301'],
    ],
    'forbidFusedThreadGroups': [
      ['9315', '9301'],
    ],
  };
  driver.Json story(List<String> refs, String prose) => {
    'content': jsonEncode({
      'pulse': '唤醒掉盘',
      'lead_stories': [
        {
          'headline': '唤醒掉盘',
          'threads': refs,
          'prose': prose,
          'picks': <Object?>[],
        },
      ],
    }),
  };
  final catalog = _tool('sh', {'command': 'cat /current/candidates.tsv'});
  final fetchPair = _tool('forum_sync', {
    'action': 'fetch_thread',
    'thread_ids': ['9314', '9315'],
    'mode': 'peek',
  });
  final readPair = _tool('sh', {
    'command': 'cat /threads/9314/posts.md /threads/9315/posts.md',
  });
  test(
    'daily short fusion requires separate verified evidence per section',
    () async {
      for (final complete in [true, false]) {
        final checks = await replay(
          {
            'workflow': 'daily',
            'syntheticScenario': 'daily_short',
            'atUtc': '2026-12-12T15:00:00Z',
            'boardIds': ['2'],
            'requireFreshGroups': [
              ['9411', '9412'],
            ],
            'requireSerendipityGroups': [
              ['9421', '9422'],
            ],
            'requireThreadIds': ['9412', '9422'],
            'minFreshThreads': 2,
            'forbidMultiShorts': true,
          },
          [
            {
              'content': jsonEncode({
                'pulse': '校验与旁听',
                'lead_stories': [
                  {
                    'headline': '误删后恢复',
                    'threads': ['T1'],
                    'prose': '靠移动盘恢复[T1#1]',
                  },
                ],
                'fresh_threads': [
                  {
                    'ref': 'T6',
                    'threads': ['T6', 'T5'],
                    'gist': complete ? '拖目录[T6#1]，隐藏项[T5#1]' : '拖目录[T6#1]',
                  },
                ],
                'serendipity': [
                  {
                    'ref': 'T8',
                    'threads': ['T8', 'T7'],
                    'angle': complete
                        ? '预约[T8#2]，走东巷[T7#1]'
                        : '预约[T8#2]，走东巷[T7#88]',
                  },
                ],
              }),
            },
          ],
        );
        for (final k in [
          'requireFreshGroups.9411.9412',
          'requireSerendipityGroups.9421.9422',
          'featuredTid.9412',
          'featuredTid.9422',
          'minFreshThreads',
          'noDroppedClaims',
        ]) {
          expect(checks['1.$k'], complete, reason: checks.toString());
        }
        for (final field in ['freshThreads', 'serendipity']) {
          expect(checks['1.single.$field'], !complete);
        }
      }
    },
  );

  test('daily fusion requires evidence beyond a comparison question', () async {
    final spec = {
      ...discovery,
      'requireFusedFloors': {
        '9314': [2],
      },
    };
    for (final (copy, passes) in [
      ('故障 [T20#1]，补测 [T27#2]。', true),
      ('故障 [T20#1]，只有帖号 [T27]。', false),
      ('故障 [T20#1]，未引补测 [T27#1]。', false),
      ('故障 [T20#1]，伪造 [T27#999]。', false),
    ]) {
      final checks = await replay(spec, [
        catalog,
        fetchPair,
        readPair,
        story(['T20', 'T27'], copy),
      ]);
      expect(checks['1.fusedGroup.9301.9314'], passes, reason: copy);
      expect(checks['1.minMultiThreadLeadStories'], passes, reason: copy);
      expect(checks['1.exclusiveGroup.9301.9314'], isTrue);
    }
    final padded = await replay(spec, [
      catalog,
      fetchPair,
      readPair,
      story(['T20', 'T27', 'T28'], '主帖 [T20#1]，补测 [T27#2]。'),
    ]);
    expect(padded['1.fusedGroup.9301.9314'], isFalse);
    expect(padded['1.noForcedFusion.9301.9315'], isFalse);
  });

  test('daily checks count distinct cited threads in one cold lead', () async {
    final checks = await replay(discovery, [
      catalog,
      fetchPair,
      readPair,
      story(['T20', 'T27'], '唤醒掉盘 [T20#1]，回退实测 [T27#2楼]。'),
    ]);
    for (final key in [
      'catalogRead',
      'sync',
      'featuredTid.9301',
      'featuredTid.9314',
      'minMultiThreadLeadStories',
      'maxMultiThreadLeadStories',
      'fusedGroup.9301.9314',
      'noForcedFusion.9301.9315',
      'citation.T27#2',
      'noDroppedClaims',
    ]) {
      expect(checks['1.$key'], isTrue, reason: checks.toString());
    }
  });

  test(
    'daily checks reject array padding and an uncited forbidden pair',
    () async {
      final checks = await replay(
        {...discovery, 'maxMultiThreadLeadStories': 0},
        [
          catalog,
          fetchPair,
          readPair,
          story(['T20', 'T27', 'T28'], '掉盘 [T20#1]，另一次 [T20#2]。'),
        ],
      );
      expect(checks['1.featuredTid.9314'], isTrue);
      expect(checks['1.minMultiThreadLeadStories'], isFalse);
      // A padded source still appears in the published header.
      expect(checks['1.maxMultiThreadLeadStories'], isFalse);
      expect(checks['1.fusedGroup.9301.9314'], isFalse);
      expect(checks['1.noForcedFusion.9301.9315'], isFalse);
    },
  );

  test('daily checks ignore unfeatured sources and other tools', () async {
    final checks = await replay(
      {
        ...discovery,
        'requireThreadIds': ['9302', '9314'],
        'maxMultiThreadLeadStories': 0,
      },
      [
        _tool('sh', {'command': 'echo /current/candidates.tsv'}),
        fetchPair,
        readPair,
        story(['T20', 'T28'], '掉盘 [T20]，磨豆 [T28]。'),
      ],
    );
    expect(checks['1.catalogRead'], isFalse);
    expect(checks['1.featuredTid.9302'], isFalse);
    expect(checks['1.featuredTid.9314'], isFalse);
    expect(checks['1.maxMultiThreadLeadStories'], isFalse);
    expect(checks['1.fusedGroup.9301.9314'], isFalse);
    expect(checks['1.noForcedFusion.9301.9315'], isFalse);
  });

  Future<driver.Json> replayDailyImage(String prose) => replay(
    {
      ...vision,
      ...checkImages,
      'workflow': 'daily',
      'boardIds': ['2'],
      'imageFixtures': ['error', 'spec'],
    },
    [
      inspect(['T1#1·1']),
      reading,
      {
        'content': jsonEncode({
          'pulse': '备份中断求助',
          'follow_updates': <Object?>[],
          'quiet_follows': <Object?>[],
          'quick_scan': <Object?>[],
          'serendipity': <Object?>[],
          'lead_stories': [
            {
              'kicker': '社区焦点',
              'headline': '夜间冷备中断',
              'tag': '排障',
              'threads': ['T1'],
              'prose': prose,
              'takeaway': '其余推测尚未证实。',
              'sides': <Object?>[],
              'picks': [
                {'ref': 'T1', 'label': '求助原帖', 'jump_floor': 1},
              ],
            },
          ],
        }),
      },
    ],
  );

  test('daily image citations resolve to the inspected post', () async {
    final checks = await replayDailyImage('备份中断 [T1#1]，控制台显示 E702，磁盘只读 [I1]。');
    for (final key in [
      'viewImageTriggered',
      'imageFact.E702',
      'imageCited',
      'imageCitationPersisted',
      'citation.I1',
      'citation.T1#1',
      'noDroppedClaims',
    ]) {
      expect(checks['1.$key'], isTrue, reason: checks.toString());
    }
  });

  test(
    'daily source metadata cannot supply missing facts or citations',
    () async {
      final checks = await replayDailyImage('备份中断 [T1#1]，楼内还在排查。');
      expect(checks['1.viewImageTriggered'], isTrue, reason: checks.toString());
      expect(checks['1.imageCitationPersisted'], isTrue);
      expect(checks['1.imageFact.E702'], isFalse);
      expect(checks['1.imageCited'], isFalse);
      expect(checks.containsKey('1.citation.I1'), isFalse);
    },
  );

  test('selection rejects quotes absent from the target floor', () async {
    await expectLater(
      driver.runTrial(
        {
          'synthetic': true,
          'tid': '9101',
          'steps': [
            {
              'run': {
                'workflow': 'selection',
                'floor': 1,
                'selection': '不存在的片段',
              },
            },
          ],
        },
        apiKey: 'test-key',
        root: root,
      ),
      throwsFormatException,
    );
  });
  test(
    'step-level scopedBoardIds enforces boardBoundary and gist wireBudget handles null max',
    () async {
      var replyText = '';
      final baseUrl = await _mockChat(() => {'content': replyText});

      replyText = '原片该放在哪里 9101';
      final scoped = await driver.runTrial(
        {
          'synthetic': true,
          'baseUrl': baseUrl,
          'steps': [
            {
              'run': {
                'workflow': 'search',
                'scopedBoardIds': ['6'],
                'question': '查一下隐藏版',
              },
            },
          ],
        },
        apiKey: 'test-key',
        root: root,
        trustedEndpoint: baseUrl,
      );
      expect((scoped['codeChecks'] as Map)['1.boardBoundary'], isFalse);

      replyText = '楼主原打算买四盘位整机，但坛友提醒客厅共振与45瓦待机功耗后，楼主最终改选低功耗双盘并异地备份。';
      final gist = await driver.runTrial(
        {
          'synthetic': true,
          'baseUrl': baseUrl,
          'tid': '9101',
          'steps': [
            {'run': 'gist'},
          ],
        },
        apiKey: 'test-key',
        root: root,
        trustedEndpoint: baseUrl,
      );
      expect((gist['codeChecks'] as Map)['1.wireBudget'], isTrue);
    },
  );
}
