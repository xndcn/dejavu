import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the local-first thread page contract (docs/specs/cache.md,
/// “本地优先规则”). UI code reads pages through `watchThreadPage` or
/// `loadThreadPage` so a cached or prefetched page mounts without a round
/// trip. A direct `refreshThreadPage` is network-only and must stay a
/// reviewed, cache-first fallback.
const _allowedRefreshCallers = <String, String>{
  // Resolves the first post ID only after `cachedFirstPage` misses.
  'lib/features/feed/feed_page.dart': 'edit OP fallback',
  'lib/features/profile/my_activity_page.dart': 'edit OP fallback',
  // AI peek after `cachedFirstPage` misses, under the task's cancel token.
  'lib/features/ai_studio/forum_intelligence_source.dart': 'AI peek fallback',
};

/// Adapter network reads. In the app they must run inside
/// `RequestScheduler.schedule` (concurrency, spacing, 429 backoff); the
/// repository and stores already do so for everything else.
final _adapterReads = RegExp(
  r'\.(fetchThreadPage|fetchThreadList|searchThreads|fetchUserProfile|'
  r'fetchUserThreads|resolvePostLocation|fetchMyThreads|fetchMyPosts|'
  r'fetchFavoriteThreads|fetchConversations|fetchConversation|'
  r'fetchThreadNotices|fetchSystemNotices)\(',
);
const _scheduledAdapterCallers = <String>{
  'lib/features/profile/my_activity_page.dart',
};

Iterable<(String, List<String>)> _sources() sync* {
  for (final entity in Directory('lib').listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    yield (entity.path.replaceAll(r'\', '/'), entity.readAsLinesSync());
  }
}

void main() {
  test('app code reaches adapter reads only through the scheduler', () {
    final offenders = <String>[];
    for (final (path, lines) in _sources()) {
      for (var i = 0; i < lines.length; i++) {
        if (!_adapterReads.hasMatch(lines[i])) continue;
        // The call must sit inside a `.schedule(() => ...)` closure.
        final window = lines.sublist(i < 6 ? 0 : i - 6, i).join('\n');
        if (_scheduledAdapterCallers.contains(path) &&
            window.contains('.schedule(')) {
          continue;
        }
        offenders.add('$path:${i + 1}');
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'Route forum reads through the repository/stores or '
          'RequestScheduler.schedule. See docs/specs/cache.md.',
    );
  });

  test('UI code never bypasses local-first thread page reads', () {
    final offenders = <String>[];
    for (final (path, lines) in _sources()) {
      if (_allowedRefreshCallers.containsKey(path)) continue;
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].contains('.refreshThreadPage(')) {
          offenders.add('$path:${i + 1}');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'Use watchThreadPage/loadThreadPage (local-first SWR + single '
          'flight). See docs/specs/cache.md.',
    );
  });

  test('allowlisted callers read the local first page before the network', () {
    for (final path in _allowedRefreshCallers.keys) {
      final source = File(path).readAsStringSync();
      expect(source, contains('.refreshThreadPage('), reason: path);
      expect(source, contains('cachedFirstPage('), reason: path);
    }
  });
}
