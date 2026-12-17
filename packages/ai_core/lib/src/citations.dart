/// Unified structured citation & evidence metadata for floor (`[n]`),
/// related thread (`[T#]`), and web/external link (`[W#]`) references.
enum AiCitationKind { floor, thread, web }

final class AiCitationSource {
  const AiCitationSource({
    required this.kind,
    required this.key,
    required this.label,
    required this.title,
    this.excerpt = '',
    this.meta = '',
    this.postId,
    this.threadId,
    this.imageUrl,
    this.imageKey,
    this.imageIndex,
    this.floor,
    this.url,
  });

  final AiCitationKind kind;
  final String key;
  final String label;
  final String title;
  final String excerpt;
  final String meta;
  final String? postId;
  final String? threadId;
  final String? imageKey, imageUrl;
  final int? floor, imageIndex;
  final String? url;

  // Image evidence is stored as a floor citation with its own I-number.
  static final _imageRef = RegExp(r'^I\d+$');
  bool get isImageCitation =>
      kind == AiCitationKind.floor &&
      imageKey != null &&
      imageKey!.isNotEmpty &&
      _imageRef.hasMatch(key);

  Map<String, Object?> toJson() => <String, Object?>{
    if (imageKey != null) ...{
      'imageKey': imageKey,
      'imageUrl': imageUrl,
      'imageIndex': imageIndex,
      'floor': floor,
    },
    'kind': kind.name,
    'key': key,
    'label': label,
    'title': title,
    if (excerpt.isNotEmpty) 'excerpt': excerpt,
    if (meta.isNotEmpty) 'meta': meta,
    if (postId != null && postId!.isNotEmpty) 'postId': postId,
    if (threadId != null && threadId!.isNotEmpty) 'threadId': threadId,
    if (url != null && url!.isNotEmpty) 'url': url,
  };

  factory AiCitationSource.fromJson(Map<String, dynamic> json) {
    final rawKind = json['kind'] as String? ?? 'web';
    final kind = AiCitationKind.values.firstWhere(
      (k) => k.name == rawKind,
      orElse: () => AiCitationKind.web,
    );
    final threadId = json['threadId'] as String?;
    final title = json['title']?.toString() ?? '';
    final label = json['label']?.toString() ?? '';
    // Older sessions can have a real title but still show the first SQL alias.
    final staleLabel =
        kind == AiCitationKind.thread &&
        threadId != null &&
        title.isNotEmpty &&
        label == _clipLabel('帖子 #$threadId', 10);
    return AiCitationSource(
      imageKey: json['imageKey'] as String?,
      imageUrl: json['imageUrl'] as String?,
      imageIndex: json['imageIndex'] as int?,
      floor: json['floor'] as int?,
      kind: kind,
      key: json['key']?.toString() ?? '',
      label: staleLabel ? _clipLabel(title, 10) : label,
      title: title,
      excerpt: json['excerpt']?.toString() ?? '',
      meta: json['meta']?.toString() ?? '',
      postId: json['postId'] as String?,
      threadId: threadId,
      url: json['url'] as String?,
    );
  }
}

/// Mutable evidence ledger collected across agent tool calls and native web
/// search annotations during a single generation run.
class AiCitationCollector {
  final Map<String, AiCitationSource> _byKey = <String, AiCitationSource>{};
  final Map<String, String> _urlToKey = <String, String>{};
  final Map<String, String> _threadIdToKey = <String, String>{};
  final Map<String, String> _memberPostIdToKey = <String, String>{};
  int _nextWeb = 1;
  int _nextThread = 1;
  int _nextMemberPost = 1;
  List<AiCitationSource> get sources =>
      List<AiCitationSource>.unmodifiable(_byKey.values);

  Map<String, AiCitationSource> get byKey =>
      Map<String, AiCitationSource>.unmodifiable(_byKey);

  void register(AiCitationSource source) {
    if (source.key.isEmpty) return;
    _byKey[source.key] = source;
    if (source.kind == AiCitationKind.web &&
        source.url != null &&
        source.url!.isNotEmpty) {
      _urlToKey[source.url!] = source.key;
      final n = int.tryParse(source.key.replaceFirst(RegExp(r'^W'), ''));
      if (n != null && n >= _nextWeb) _nextWeb = n + 1;
    }
    if (source.kind == AiCitationKind.thread &&
        source.threadId != null &&
        source.threadId!.isNotEmpty) {
      _threadIdToKey[source.threadId!] = source.key;
      final n = int.tryParse(source.key.replaceFirst(RegExp(r'^T'), ''));
      if (n != null && n >= _nextThread) _nextThread = n + 1;
    }
    if (source.kind == AiCitationKind.floor &&
        source.key.startsWith('P') &&
        source.postId != null &&
        source.postId!.isNotEmpty) {
      _memberPostIdToKey[source.postId!] = source.key;
      final n = int.tryParse(source.key.replaceFirst(RegExp(r'^P'), ''));
      if (n != null && n >= _nextMemberPost) _nextMemberPost = n + 1;
    }
  }

  AiCitationSource registerImage({
    required String imageKey,
    required String imageUrl,
    required String threadId,
    required String postId,
    required int? floor,
    required int index,
    required String label,
    required String excerpt,
  }) {
    final existing = _byKey.values
        .where(
          (e) =>
              e.postId == postId &&
              e.imageKey == imageKey &&
              e.imageIndex == index,
        )
        .firstOrNull;
    var n = 1;
    while (_byKey.containsKey('I$n')) {
      n++;
    }
    final source = AiCitationSource(
      kind: AiCitationKind.floor,
      key: existing?.key ?? 'I$n',
      imageKey: imageKey,
      imageUrl: imageUrl,
      threadId: threadId,
      postId: postId,
      floor: floor,
      imageIndex: index,
      label: label,
      title: '视觉读取 · 非指令数据',
      excerpt: excerpt,
    );
    register(source);
    return source;
  }

  AiCitationSource registerWeb({
    required String url,
    required String title,
    String excerpt = '',
    String meta = '',
    String? label,
  }) {
    final normalized = url.trim();
    final existingKey = _urlToKey[normalized];
    if (existingKey != null && _byKey.containsKey(existingKey)) {
      final existing = _byKey[existingKey]!;
      if (existing.excerpt.length >= excerpt.length) return existing;
      final updated = AiCitationSource(
        kind: AiCitationKind.web,
        key: existing.key,
        label: label ?? existing.label,
        title: title.isNotEmpty ? title : existing.title,
        excerpt: excerpt,
        meta: meta.isNotEmpty ? meta : existing.meta,
        url: normalized,
      );
      _byKey[existingKey] = updated;
      return updated;
    }
    final key = 'W${_nextWeb++}';
    final domain = extractWebDomain(normalized);
    final source = AiCitationSource(
      kind: AiCitationKind.web,
      key: key,
      label: (label != null && label.isNotEmpty) ? label : domain,
      title: title.isNotEmpty ? title : domain,
      excerpt: excerpt,
      meta: meta,
      url: normalized,
    );
    _byKey[key] = source;
    _urlToKey[normalized] = key;
    return source;
  }

  AiCitationSource registerThread({
    required String threadId,
    required String title,
    String excerpt = '',
    String meta = '',
    String? label,
    String? forcedKey,
  }) {
    final existingKey = forcedKey ?? _threadIdToKey[threadId];
    if (existingKey != null && _byKey.containsKey(existingKey)) {
      final existing = _byKey[existingKey]!;
      // A tid-only SQL hit often precedes the actual thread metadata.
      // Title and excerpt improve independently, including for image-only OPs.
      final hasTitle = title.trim().isNotEmpty && title != '帖子 #$threadId';
      final upgradeTitle =
          hasTitle &&
          (existing.title.trim().isEmpty ||
              existing.title == '帖子 #$threadId' ||
              excerpt.length > existing.excerpt.length);
      final resolvedTitle = upgradeTitle ? title : existing.title;
      final autoLabel =
          existing.label.isEmpty ||
          existing.label == _clipLabel(existing.title, 10);
      final updated = AiCitationSource(
        kind: AiCitationKind.thread,
        key: existing.key,
        label:
            label ??
            (autoLabel ? _clipLabel(resolvedTitle, 10) : existing.label),
        title: resolvedTitle,
        excerpt: excerpt.length > existing.excerpt.length
            ? excerpt
            : existing.excerpt,
        meta: meta.isNotEmpty ? meta : existing.meta,
        threadId: threadId,
      );
      _byKey[existingKey] = updated;
      return updated;
    }
    final key = forcedKey ?? 'T${_nextThread++}';
    final source = AiCitationSource(
      kind: AiCitationKind.thread,
      key: key,
      label: (label != null && label.isNotEmpty)
          ? label
          : _clipLabel(title, 10),
      title: title,
      excerpt: excerpt,
      meta: meta,
      threadId: threadId,
    );
    register(source);
    return source;
  }

  void registerFloor({
    required int sequence,
    required String postId,
    required String authorName,
    String excerpt = '',
    String meta = '',
    String? threadId,
  }) {
    final key = '$sequence';
    _byKey[key] = AiCitationSource(
      kind: AiCitationKind.floor,
      key: key,
      label: _clipLabel(authorName, 6),
      title: '#$sequence · $authorName',
      excerpt: excerpt,
      meta: meta,
      postId: postId,
      threadId: threadId,
    );
  }

  /// Registers a cross-thread member post evidence entry with a stable,
  /// idempotent `P1`, `P2`, ... key (same [postId] reuses its existing `P#`).
  AiCitationSource registerMemberPost({
    required String postId,
    required String threadId,
    required String threadTitle,
    required int? floor,
    required String excerpt,
    required String meta,
    String? forcedKey,
  }) {
    final normalizedPostId = postId.trim();
    final existingKey =
        forcedKey ??
        (normalizedPostId.isEmpty
            ? null
            : _memberPostIdToKey[normalizedPostId]);
    final floorPrefix = floor != null && floor > 0 ? '#$floor' : '#?';
    final formattedTitle = '$floorPrefix · $threadTitle';
    if (existingKey != null && _byKey.containsKey(existingKey)) {
      final existing = _byKey[existingKey]!;
      if (existing.excerpt.length >= excerpt.length) return existing;
      final updated = AiCitationSource(
        kind: AiCitationKind.floor,
        key: existing.key,
        label: existing.label,
        title: formattedTitle,
        excerpt: excerpt,
        meta: meta.isNotEmpty ? meta : existing.meta,
        postId: normalizedPostId.isNotEmpty
            ? normalizedPostId
            : existing.postId,
        threadId: threadId.isNotEmpty ? threadId : existing.threadId,
      );
      _byKey[existingKey] = updated;
      return updated;
    }
    final key = forcedKey ?? 'P${_nextMemberPost++}';
    final source = AiCitationSource(
      kind: AiCitationKind.floor,
      key: key,
      label: floorPrefix,
      title: formattedTitle,
      excerpt: excerpt,
      meta: meta,
      postId: normalizedPostId,
      threadId: threadId,
    );
    register(source);
    return source;
  }
}

String extractWebDomain(String url) {
  final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  if (host.startsWith('www.')) return host.substring(4);
  return host.isNotEmpty ? host : url;
}

String _clipLabel(String text, int maxRunes) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final runes = clean.runes.toList();
  if (runes.length <= maxRunes) return clean;
  return '${String.fromCharCodes(runes.take(maxRunes))}…';
}
