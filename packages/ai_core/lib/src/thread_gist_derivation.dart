import 'living_artifact.dart';
import 'prompt_registry.dart';
import 'stores.dart';

String cleanThreadGist(String raw, {int maxSentences = 2}) {
  final text = raw
      .split(followupMarker)
      .first
      .replaceAll(RegExp(r'```[\s\S]*?(?:```|$)|~~~[\s\S]*?(?:~~~|$)'), '')
      .replaceAll(RegExp(r'^[ \t]*#{1,6}[ \t]+.*$', multiLine: true), '')
      .replaceAll(
        RegExp(r'^[ \t>]*(?:[-*+] |\d+(?:[.)]\s+|、\s*))?', multiLine: true),
        '',
      )
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m[1]!)
      .replaceAllMapped(RegExp(r'\[#?(\d+)\]'), (m) => '#${m[1]}')
      .replaceAllMapped(RegExp(r'\[T\d+#(\d+)\]'), (m) => '#${m[1]}')
      .replaceAll(RegExp(r'\[T\d+\]|[*`!！]|__|~~'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceAll(RegExp(r'^[“"「]+|[”"」]+$'), '')
      .trim();
  final ends = RegExp(r'[。？?]|[.](?=\s|$)').allMatches(text).take(maxSentences);
  final sentences = ends.isEmpty ? text : text.substring(0, ends.last.end);
  if (sentences.runes.length <= 75) return sentences;
  final prefix = String.fromCharCodes(sentences.runes.take(74));
  final boundary = prefix.lastIndexOf(RegExp(r'[。；，、,;]'));
  if (boundary >= 40) {
    return prefix[boundary] == '。'
        ? prefix.substring(0, boundary + 1)
        : '${prefix.substring(0, boundary)}…';
  }
  return '${prefix.trimRight()}…';
}

StoredThreadGist? deriveGistFromSummary(
  StoredSummary summary, {
  required int replyCountHint,
}) {
  final gist = cleanThreadGist(summary.summaryMd);
  if (gist.isEmpty) return null;
  return StoredThreadGist(
    siteId: summary.siteId,
    threadId: summary.threadId,
    gist: gist,
    source: ThreadGistSource.summary,
    coveredReplyCount: replyCountHint,
    coveredUntilSortKey: summary.coveredUntilSortKey,
    model: summary.model,
    promptHash: summary.promptHash,
    createdAt: summary.createdAt,
    updatedAt: summary.createdAt,
  );
}

List<StoredThreadGist> extractGistsFromDailyArtifact(LivingArtifact artifact) {
  final payload = artifact.payload.catchup;
  if (artifact.kind != LivingArtifactKind.daily || payload == null) {
    return const [];
  }
  final result = <String, StoredThreadGist>{};
  for (final edition in payload.editions) {
    // Saving cursor or QA changes must never re-date an earlier edition.
    final at = DateTime.fromMillisecondsSinceEpoch(
      edition.createdAtMs,
      isUtc: true,
    );
    final brief = edition.brief;
    final floors = {
      if (brief != null)
        for (final ref in brief.threadRefs.values)
          ref.threadId: ref.coveredMaxFloor,
    };
    void add(String id, String? raw, [int? floor]) {
      final text = cleanThreadGist(raw ?? '');
      if (id.isEmpty || text.isEmpty) return;
      final count = (floor ?? floors[id] ?? 0) - 1;
      final prior = result[id];
      if (prior != null &&
          (!at.isAfter(prior.updatedAt) || count < prior.coveredReplyCount)) {
        return;
      }
      result[id] = StoredThreadGist(
        siteId: artifact.siteId,
        threadId: id,
        gist: text,
        source: ThreadGistSource.dailyBrief,
        coveredReplyCount: count,
        model: edition.model,
        promptHash: artifact.promptHash,
        createdAt: at,
        updatedAt: at,
      );
    }

    if (brief != null) {
      for (final item in brief.freshThreads) {
        if (item.related.isEmpty) add(item.threadId, item.gist);
      }
      for (final item in brief.quickScan) {
        add(item.threadId, item.oneLiner);
      }
      for (final item in brief.followUpdates) {
        add(item.threadId, item.update);
      }
      for (final item in brief.leadStories) {
        if (item.threadIds.length == 1) {
          add(item.threadIds.single, item.takeaway);
        }
      }
      for (final item in brief.serendipity) {
        if (item.related.isEmpty) add(item.threadId, item.angle);
      }
    }
    for (final card in edition.cards) {
      if (card.status != 'failed' && card.status != 'invalidated') {
        add(card.threadId, card.gist, card.toFloor);
      }
    }
  }
  return result.values.toList();
}
