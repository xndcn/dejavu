import 'dart:convert';

import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_store/forum_store.dart';

/// Keep the resolver's LRU order. Only serialize replaced immutable entries;
/// stream URLs, credentials and live status never belong to this cache.
final class DriftVideoMetadataCachePersistence
    implements VideoMetadataCachePersistence {
  DriftVideoMetadataCachePersistence(this.store);
  final MediaCacheStore store;
  Future<void> _writes = Future.value();
  Map<String, ResolvedVideoMedia>? _saved;
  int _order = 0;

  static bool _persistable(ResolvedVideoMedia media) =>
      media.kind != ResolvedMediaKind.unavailable && !media.isLiveKind;

  Future<T> _enqueue<T>(Future<T> Function() operation) {
    final result = _writes.then((_) => operation());
    _writes = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  @override
  Future<Map<String, ResolvedVideoMedia>> loadAll() => _enqueue(_read);

  Future<Map<String, ResolvedVideoMedia>> _read() async {
    final result = <String, ResolvedVideoMedia>{};
    final invalid = <String>{};
    for (final row in await store.videos()) {
      _order = row.cacheOrder;
      try {
        final json = jsonDecode(row.metadataJson) as Map<String, dynamic>;
        final media = ResolvedVideoMedia.fromMetadataJson(json);
        if (media != null && _persistable(media)) {
          result[row.cacheKey] = media;
          continue;
        }
      } catch (_) {
        // One corrupt video should not prevent restoring the others.
      }
      invalid.add(row.cacheKey);
    }
    if (invalid.isNotEmpty) {
      try {
        await store.patchVideos([], invalid);
      } on Exception {
        // Retry cleanup at next load. Keep the other entries available.
      }
    }
    _saved = result;
    return Map.of(result);
  }

  @override
  Future<void> saveAll(Map<String, ResolvedVideoMedia> entries) {
    final snapshot = {
      for (final e in entries.entries)
        if (_persistable(e.value)) e.key: e.value,
    };
    return _enqueue(() async {
      final previous = _saved ?? await _read();
      final removed = previous.keys.toSet().difference(snapshot.keys.toSet());
      final changed = [
        for (final e in snapshot.entries)
          if (!identical(previous[e.key], e.value))
            VideoMetadataRow(
              siteId: store.siteId,
              cacheKey: e.key,
              cacheOrder: ++_order,
              metadataJson: jsonEncode(e.value.toMetadataJson()),
            ),
      ];
      if (changed.isNotEmpty || removed.isNotEmpty) {
        await store.patchVideos(changed, removed);
      }
      _saved = snapshot;
    });
  }
}
