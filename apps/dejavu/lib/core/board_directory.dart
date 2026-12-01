import 'dart:convert';

import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Rehydrates the site's navigation before opening the cache or restoring a session.
Future<void> initializeBoardDirectory(
  ForumRepository repo,
  SharedPreferences prefs,
) async {
  final catalog = repo.catalog;
  final key = 'boardDirectory.${repo.siteId}';
  final saved = prefs.getStringList(key) ?? const [];
  for (final entry in saved) {
    try {
      final data = jsonDecode(entry);
      if (data case [
        final String id,
        final String name,
        final String? parent,
        final String? subtitle,
      ]) {
        catalog.register([
          Board(
            id: id,
            name: name,
            parentId: parent,
            subtitle: subtitle,
            isSubforum: parent != null,
          ),
        ]);
      }
    } on FormatException {
      // Other cached entries and the built-in directory are still usable.
      continue;
    }
  }

  var savedRevision = catalog.revision;
  Future<void> persist() async {
    if (savedRevision == catalog.revision) return;
    final revision = catalog.revision;
    if (await prefs.setStringList(key, [
      for (final b in catalog.boards)
        jsonEncode([b.id, b.name, b.parentId, b.subtitle]),
    ])) {
      savedRevision = revision;
    }
  }

  repo.persistCatalog = persist;
  try {
    catalog.register(await repo.adapter.fetchBoards());
    await persist();
  } on NetworkException {
    if (catalog.roots.isEmpty) rethrow;
  }
}
