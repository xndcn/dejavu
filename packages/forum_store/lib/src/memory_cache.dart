import 'dart:collection';

/// Small bounded in-memory cache with a per-entry time to live.
///
/// For network results that are cheap to keep but expensive or rate limited
/// to repeat (remote search, post location lookups). Entries are evicted in
/// least-recently-used order once [maxEntries] is exceeded. Failures are never
/// cached by callers.
final class ExpiringMemoryCache<K, V> {
  ExpiringMemoryCache({
    required this.ttl,
    required DateTime Function() clock,
    this.maxEntries = 64,
  }) : assert(maxEntries > 0),
       _clock = clock;

  final Duration ttl;
  final int maxEntries;
  final DateTime Function() _clock;
  final LinkedHashMap<K, ({V value, DateTime storedAt})> _entries =
      LinkedHashMap<K, ({V value, DateTime storedAt})>();

  int get length => _entries.length;

  /// Returns a live entry and marks it most recently used.
  V? get(K key) {
    final entry = _entries.remove(key);
    if (entry == null) return null;
    if (_clock().difference(entry.storedAt) > ttl) return null;
    _entries[key] = entry;
    return entry.value;
  }

  void put(K key, V value) {
    _entries
      ..remove(key)
      ..[key] = (value: value, storedAt: _clock());
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  void clear() => _entries.clear();
}
