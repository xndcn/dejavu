import 'dart:io';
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
}
