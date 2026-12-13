import 'dart:convert';
import 'dart:io';

import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:path/path.dart' as p;

/// Atomic JSON disk cache for [VideoMediaResolver] metadata so resolved video
/// titles, cover URLs, durations, and aspect ratios survive app restarts.
///
/// Stream URLs are intentionally excluded from disk persistence because CDN
/// play URLs carry short-lived signatures; only durable metadata is persisted.
final class FileVideoMetadataCachePersistence
    implements VideoMetadataCachePersistence {
  FileVideoMetadataCachePersistence(this.directory);
  final Directory? directory;
  Future<void> _writeQueue = Future<void>.value();
  int _writeNonce = 0;

  static const _filename = 'video_metadata_v1.json';
  @override
  Future<Map<String, ResolvedVideoMedia>> loadAll() async {
    final dir = directory;
    if (dir == null) return const <String, ResolvedVideoMedia>{};
    final file = File(p.join(dir.path, _filename));
    if (!file.existsSync()) return const <String, ResolvedVideoMedia>{};
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) {
        return const <String, ResolvedVideoMedia>{};
      }
      final result = <String, ResolvedVideoMedia>{};
      for (final entry in decoded.entries) {
        final v = entry.value;
        if (v is! Map<String, Object?>) continue;
        final media = ResolvedVideoMedia.fromMetadataJson(v);
        if (media != null &&
            media.kind != ResolvedMediaKind.unavailable &&
            !media.isLiveKind) {
          result[entry.key] = media;
        }
      }
      return result;
    } catch (_) {
      return const <String, ResolvedVideoMedia>{};
    }
  }

  @override
  Future<void> saveAll(Map<String, ResolvedVideoMedia> entries) {
    final dir = directory;
    if (dir == null) return Future<void>.value();
    final snapshot = Map<String, ResolvedVideoMedia>.of(entries);
    final next = _writeQueue.then((_) async {
      try {
        await dir.create(recursive: true);
        final encoded = <String, Object?>{};
        for (final entry in snapshot.entries) {
          if (entry.value.kind == ResolvedMediaKind.unavailable ||
              entry.value.isLiveKind) {
            continue;
          }
          encoded[entry.key] = entry.value.toMetadataJson();
        }
        final target = File(p.join(dir.path, _filename));
        final tmp = File('${target.path}.${++_writeNonce}.tmp');
        await tmp.writeAsString(jsonEncode(encoded), flush: true);
        await tmp.rename(target.path);
      } catch (_) {
        // Cache persistence is best-effort and never blocks UI.
      }
    });
    _writeQueue = next.catchError((_) {});
    return next;
  }
}
