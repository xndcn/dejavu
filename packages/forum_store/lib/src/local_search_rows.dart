import 'dart:convert';

import 'package:drift/drift.dart';

import 'unified_search_store.dart';

/// Turns source text into the excerpt shown on a result card.
typedef LocalHitClip = String Function(String text, {int maxChars});

/// Column lists and row mappings shared by literal and semantic search, so a
/// hit looks and opens the same however it was found.
const postHitColumns =
    'p.post_id, p.thread_id, p.floor, p.author_name, p.posted_at_ms, '
    'p.plain_text, m.title AS thread_title, m.board_id AS board_id';

UnifiedLocalHit postHit(QueryRow row, LocalHitClip clip) {
  final tid = row.read<String>('thread_id');
  final pid = row.read<String>('post_id');
  final floor = row.readNullable<int>('floor');
  final title = row.readNullable<String>('thread_title');
  return UnifiedLocalHit(
    id: 'post_$pid',
    category: LocalSearchCategory.post,
    title: (title != null && title.isNotEmpty) ? title : '帖子 #$tid',
    snippet: clip(row.read<String>('plain_text')),
    authorName: row.read<String>('author_name'),
    boardId: row.readNullable<String>('board_id') ?? '',
    timestampMs: row.read<int>('posted_at_ms'),
    threadId: tid,
    postId: pid,
    floor: floor,
    metaLabel: floor != null ? '#$floor · 本地缓存正文' : '本地缓存正文',
  );
}

const noteHighlights =
    '(SELECT GROUP_CONCAT(h.exact_text || CASE WHEN h.note_text != \'\' THEN \' — \' || h.note_text ELSE \'\' END, \' · \') '
    ' FROM local_post_highlight h '
    ' WHERE h.site_id = n.site_id AND h.post_id = n.post_id)';

const noteHitColumns =
    'n.post_id, n.thread_id, n.floor, n.page, n.board_id, '
    'n.board_name, n.thread_title, n.author_name, n.plain_text, '
    'n.note_text, n.updated_at_ms, n.explicit_bookmark, '
    '$noteHighlights AS hl_summary';

UnifiedLocalHit noteHit(QueryRow row, LocalHitClip clip) {
  final pid = row.read<String>('post_id');
  final noteText = row.read<String>('note_text').trim();
  final highlights = row.readNullable<String>('hl_summary')?.trim() ?? '';
  return UnifiedLocalHit(
    id: 'note_$pid',
    category: LocalSearchCategory.note,
    title: row.read<String>('thread_title'),
    snippet: clip(
      highlights.isNotEmpty ? highlights : row.read<String>('plain_text'),
    ),
    noteExcerpt: noteText.isNotEmpty ? clip(noteText, maxChars: 110) : null,
    authorName: row.read<String>('author_name'),
    boardId: row.read<String>('board_id'),
    boardName: row.read<String>('board_name'),
    timestampMs: row.read<int>('updated_at_ms'),
    threadId: row.read<String>('thread_id'),
    postId: pid,
    floor: row.readNullable<int>('floor'),
    page: row.readNullable<int>('page'),
    metaLabel: highlights.isNotEmpty ? '朱批划线 · 本机永久快照' : '楼层笔记 · 本机永久快照',
  );
}

const favoriteHitColumns =
    'f.thread_id, f.title, f.board_id, f.board_name, '
    'f.reply_count, f.last_post_at_ms, f.synced_at_ms, '
    'COALESCE(m.author_name, f.last_poster, \'\') AS author_name';

UnifiedLocalHit favoriteHit(QueryRow row) {
  final tid = row.read<String>('thread_id');
  return UnifiedLocalHit(
    id: 'fav_$tid',
    category: LocalSearchCategory.favorite,
    title: row.read<String>('title'),
    snippet: '${row.read<int>('reply_count')} 条回复 · 4D4Y 同步主题收藏',
    authorName: row.read<String>('author_name'),
    boardId: row.read<String>('board_id'),
    boardName: row.read<String>('board_name'),
    timestampMs:
        row.readNullable<int>('last_post_at_ms') ??
        row.read<int>('synced_at_ms'),
    threadId: tid,
    metaLabel: '主题收藏',
  );
}

/// [local] selects on-device recognition; otherwise the row is an AI reading.
/// The query names the text to excerpt `body`.
UnifiedLocalHit imageHit(
  QueryRow row,
  LocalHitClip clip, {
  required bool local,
}) {
  final floor = row.readNullable<int>('floor');
  final index = row.read<int>('image_index');
  final key = row.read<String>('image_key');
  return UnifiedLocalHit(
    id: local ? 'ocr_${row.read<String>("post_id")}_$key' : 'img_$key',
    category: local ? LocalSearchCategory.post : LocalSearchCategory.ai,
    isAiChannel: !local,
    title:
        row.readNullable<String>('title') ??
        (local ? '图片文字' : row.read<String>('short_label')),
    snippet: clip(row.read<String>('body')),
    authorName: row.readNullable<String>('author_name') ?? '',
    boardId: row.readNullable<String>('board_id') ?? '',
    timestampMs: row.read<int>('updated_at_ms'),
    threadId: row.read<String>('thread_id'),
    postId: row.read<String>('post_id'),
    floor: floor,
    imageUrl: row.read<String>('image_url'),
    imageKey: key,
    imageIndex: index,
    sortKey: row.readNullable<int>('sort_key'),
    metaLabel:
        '${local ? "图片文字" : "✦ 图证"} · ${floor == null ? '' : '#$floor 楼'}图 $index',
  );
}

const summaryHitColumns =
    's.thread_id, s.summary_md, s.created_at_ms, s.mode, '
    'm.title AS thread_title, m.board_id AS board_id, m.author_name AS author_name';

UnifiedLocalHit summaryHit(QueryRow row, LocalHitClip clip) {
  final tid = row.read<String>('thread_id');
  final mode = row.readNullable<String>('mode') ?? 'standard';
  final title = row.readNullable<String>('thread_title');
  return UnifiedLocalHit(
    id: 'ai_sum_${tid}_$mode',
    category: LocalSearchCategory.ai,
    title: (title != null && title.isNotEmpty) ? title : '帖子 #$tid 摘要',
    snippet: clip(row.read<String>('summary_md')),
    authorName: row.readNullable<String>('author_name') ?? 'AI 摘要',
    boardId: row.readNullable<String>('board_id') ?? '',
    timestampMs: row.read<int>('created_at_ms'),
    threadId: tid,
    metaLabel: '单帖 AI 摘要 · 零 Token',
    isAiChannel: true,
  );
}

const artifactHitColumns =
    'id, kind, title, brief, payload_json, updated_at_ms';

/// Artifacts shown as search results; legacy dossier rows are excluded.
const artifactHitKinds = "kind IN ('daily', 'adHocQa')";

UnifiedLocalHit artifactHit(QueryRow row, LocalHitClip clip) {
  final id = row.read<String>('id');
  final kind = row.read<String>('kind');
  return UnifiedLocalHit(
    id: 'ai_art_$id',
    category: LocalSearchCategory.ai,
    title: row.read<String>('title'),
    snippet: clip(artifactBody(row)),
    authorName: switch (kind) {
      'daily' => 'AI 日报',
      'readerMemory' => '阅读记忆',
      _ => 'AI 搜索',
    },
    boardId: '',
    boardName: 'AI 情报',
    timestampMs: row.read<int>('updated_at_ms'),
    artifactId: id,
    artifactKind: kind,
    metaLabel: switch (kind) {
      'daily' => '活版日报',
      'readerMemory' => '阅读记忆档案',
      _ => 'AI 搜索历史',
    },
    isAiChannel: true,
  );
}

/// The readable text of an artifact: its brief and latest generated body.
String artifactBody(QueryRow row) {
  final brief = row.read<String>('brief');
  try {
    final decoded = jsonDecode(row.read<String>('payload_json'));
    if (decoded is Map) {
      final summary = decoded['summaryMd']?.toString() ?? '';
      if (summary.isNotEmpty) return '$brief $summary';
      final entries = decoded['timelineEntries'];
      if (entries is List && entries.isNotEmpty) {
        final first = entries.first;
        if (first is Map && first['markdown'] is String) {
          return '$brief ${first['markdown']}';
        }
      }
    }
  } on FormatException {
    // A damaged payload still has a title and a brief.
  }
  return brief;
}

/// Whether [hit] may be shown while only [boardIds] are visible. Items without
/// a board stay visible unless a daily id names a hidden one.
bool localHitVisible(UnifiedLocalHit hit, Set<String>? boardIds) {
  if (boardIds == null || boardIds.isEmpty) return true;
  if (hit.boardId.isNotEmpty) return boardIds.contains(hit.boardId);
  final artifact = hit.artifactId;
  if (artifact != null && artifact.startsWith('daily:')) {
    final marker = artifact.indexOf(':b:');
    final board = marker < 0 ? '' : artifact.substring(marker + 3).trim();
    if (board.isNotEmpty) return boardIds.contains(board);
  }
  return true;
}
