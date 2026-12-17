import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:ai_core/ai_core.dart';
import 'package:path/path.dart' as p;

/// The public offline lookup directory. No user configuration goes into it.
/// Only the picker and price-setting operations need the full snapshot.
final class ModelPriceCatalogFile {
  ModelPriceCatalogFile(String supportDir)
    : file = File(p.join(supportDir, 'models.dev.json'));

  static const _maxBytes = 24 * 1024 * 1024;
  final File file;
  Future<ModelsDevCatalog?>? _loading;

  Future<ModelsDevCatalog?> read() {
    final pending = _loading;
    if (pending != null) return pending;
    late final Future<ModelsDevCatalog?> read;
    read = _read(file.path).whenComplete(() {
      // A refresh can invalidate a read while its isolate is still decoding.
      if (identical(_loading, read)) _loading = null;
    });
    return _loading = read;
  }

  static Future<ModelsDevCatalog?> _read(String path) async {
    try {
      final file = File(path);
      if (!await file.exists() || await file.length() > _maxBytes) {
        return null;
      }
      return await Isolate.run(() {
        final raw =
            jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
        final catalog = ModelsDevCatalog.fromCache(
          raw,
          raw['syncedAtMs'] as int,
        );
        if (catalog.entries.isEmpty) return null;
        catalog.prepareForMatching();
        return catalog;
      });
    } catch (_) {
      // A missing or damaged directory must not invalidate saved unit prices.
      return null;
    }
  }

  // Isolate the full JSON and the alias index from the UI thread. The caller
  // serializes refreshes with price edits and model changes.
  static Future<ModelsDevCatalog> _stage(
    String path,
    ModelsDevCatalog catalog,
  ) => Isolate.run(() {
    final bytes = JsonUtf8Encoder().convert(catalog.toCache());
    if (bytes.length > _maxBytes) {
      throw const FormatException('catalog too large');
    }
    File(path).writeAsBytesSync(bytes, flush: true);
    catalog.prepareForMatching();
    return catalog;
  });

  Future<void> replace(
    ModelsDevCatalog value, {
    required Future<void> Function(ModelsDevCatalog prepared) beforeCommit,
    LlmCancelToken? cancelToken,
  }) async {
    cancelToken?.check();
    if (value.entries.isEmpty) throw const FormatException('empty catalog');
    await file.parent.create(recursive: true);
    final tmp = await file.parent.createTemp('.price-');
    try {
      final staged = File(p.join(tmp.path, 'catalog.tmp'));
      final prepared = await _stage(staged.path, value);
      cancelToken?.check();
      await beforeCommit(prepared);
      cancelToken?.check();
      await staged.rename(file.path);
      _loading = null;
    } finally {
      try {
        await tmp.delete(recursive: true);
      } on FileSystemException {
        // Cleanup after the atomic rename cannot roll it back.
      }
    }
  }
}
