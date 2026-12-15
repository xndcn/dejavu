import 'dart:convert';
import 'dart:io';
import 'package:ai_core/ai_core.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../../tool/eval_driver.dart' as driver;

void main() {
  final root = Directory('../..');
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
      addTearDown(OpenAiCompatibleProvider.clearNegotiatedCapabilities);
      OpenAiCompatibleProvider.clearNegotiatedCapabilities();
      var replyText = '';
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        final raw = await utf8.decoder.bind(req).join();
        if (req.uri.path.endsWith('/responses')) {
          req.response
            ..statusCode = 404
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'error': {'message': 'Unknown URL /v1/responses'},
              }),
            );
          await req.response.close();
          return;
        }
        final reqJson = jsonDecode(raw) as Map<String, dynamic>;
        if (reqJson['stream'] == true) {
          final chunk = jsonEncode({
            'id': 'chat_1',
            'object': 'chat.completion.chunk',
            'created': 1700000000,
            'model': 'gpt-6.1-terra',
            'choices': [
              {
                'index': 0,
                'delta': {'role': 'assistant', 'content': replyText},
                'finish_reason': 'stop',
              },
            ],
            'usage': {
              'prompt_tokens': 10,
              'completion_tokens': 10,
              'total_tokens': 20,
            },
          });
          req.response
            ..statusCode = 200
            ..headers.set('content-type', 'text/event-stream; charset=utf-8')
            ..write('data: $chunk\n\ndata: [DONE]\n\n');
          await req.response.close();
          return;
        }
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'id': 'chat_1',
              'object': 'chat.completion',
              'created': 1700000000,
              'model': 'gpt-6.1-terra',
              'choices': [
                {
                  'index': 0,
                  'message': {'role': 'assistant', 'content': replyText},
                  'finish_reason': 'stop',
                },
              ],
              'usage': {
                'prompt_tokens': 10,
                'completion_tokens': 10,
                'total_tokens': 20,
              },
            }),
          );
        await req.response.close();
      });
      final baseUrl = 'http://127.0.0.1:${server.port}/v1';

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
