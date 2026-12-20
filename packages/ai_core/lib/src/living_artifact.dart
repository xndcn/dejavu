import 'package:forum_core/forum_core.dart';

import 'citations.dart';
import 'step_ledger.dart';
import 'daily_catchup.dart';
import 'reader_memory.dart';

/// Canonical kind for every unified AI intelligence artifact.
enum LivingArtifactKind { daily, adHocQa, memberProfile, readerMemory }

/// Source provenance bucket shown in the Sources drawer & bidirectional focus.
enum ArtifactSourceOrigin { userRead, agentDiscovered, web }

/// A single unified source entry stored inside a [LivingArtifact].
final class ArtifactSourceEntry {
  const ArtifactSourceEntry({
    required this.key,
    required this.origin,
    required this.title,
    this.excerpt = '',
    this.meta = '',
    this.threadId,
    this.boardId,
    this.postId,
    this.url,
    this.replyCount,
  });

  /// Canonical citation key (`T1`, `W1`, `14`, or `T1·#14`).
  final String key;
  final ArtifactSourceOrigin origin;
  final String title;
  final String excerpt;
  final String meta;
  final String? threadId;
  final String? boardId;
  final String? postId;
  final String? url;
  final int? replyCount;

  Map<String, Object?> toJson() => <String, Object?>{
    'key': key,
    'origin': origin.name,
    'title': title,
    if (excerpt.isNotEmpty) 'excerpt': excerpt,
    if (meta.isNotEmpty) 'meta': meta,
    if (threadId != null && threadId!.isNotEmpty) 'threadId': threadId,
    if (boardId != null && boardId!.isNotEmpty) 'boardId': boardId,
    if (postId != null && postId!.isNotEmpty) 'postId': postId,
    if (url != null && url!.isNotEmpty) 'url': url,
    if (replyCount != null) 'replyCount': replyCount,
  };

  factory ArtifactSourceEntry.fromJson(Map<String, dynamic> json) {
    final originRaw = json['origin']?.toString() ?? 'agentDiscovered';
    final origin = ArtifactSourceOrigin.values.firstWhere(
      (o) => o.name == originRaw,
      orElse: () => ArtifactSourceOrigin.agentDiscovered,
    );
    return ArtifactSourceEntry(
      key: json['key']?.toString() ?? '',
      origin: origin,
      title: json['title']?.toString() ?? '',
      excerpt: json['excerpt']?.toString() ?? '',
      meta: json['meta']?.toString() ?? '',
      threadId: json['threadId'] as String?,
      boardId: json['boardId'] as String?,
      postId: json['postId'] as String?,
      url: json['url'] as String?,
      replyCount: (json['replyCount'] as num?)?.toInt(),
    );
  }
}

/// A single news/bullet item inside a [TimelineDeltaEntry], supporting
/// semantic badges, bidirectional source highlighting, and quick follow-up
/// prefill into the Daily Chronicle composer dock.
final class TimelineDeltaItem {
  const TimelineDeltaItem({
    required this.headline,
    required this.body,
    this.tag = '',
    this.citationKeys = const <String>[],
    this.promoteTopicHint,
  });

  final String headline;
  final String body;
  final String tag;
  final List<String> citationKeys;
  final String? promoteTopicHint;

  Map<String, Object?> toJson() => <String, Object?>{
    'headline': headline,
    'body': body,
    if (tag.isNotEmpty) 'tag': tag,
    if (citationKeys.isNotEmpty) 'citationKeys': citationKeys,
    if (promoteTopicHint != null && promoteTopicHint!.isNotEmpty)
      'promoteTopicHint': promoteTopicHint,
  };

  factory TimelineDeltaItem.fromJson(Map<String, dynamic> json) =>
      TimelineDeltaItem(
        headline: json['headline']?.toString() ?? '',
        body: json['body']?.toString() ?? '',
        tag: json['tag']?.toString() ?? '',
        citationKeys:
            (json['citationKeys'] as List?)
                ?.map((e) => e.toString())
                .where((s) => s.isNotEmpty)
                .toList() ??
            const <String>[],
        promoteTopicHint: json['promoteTopicHint'] as String?,
      );
}

/// Lightweight catalog entry for every thread scanned during a Daily Chronicle
/// delta window (powers the zero-token collapsible full-scan overview strip).
final class DeltaCatalogEntry {
  const DeltaCatalogEntry({
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.replyCount,
    required this.viewCount,
    required this.authorName,
    required this.createdDateMs,
    required this.bucket,
    this.featured = false,
    this.priceText,
    this.repliesPerHour,
    this.deltaReplies,
  });

  final String threadId;
  final String boardId;
  final String title;
  final int replyCount;
  final int viewCount;
  final String authorName;
  final int createdDateMs;

  /// One of `'newThread'`, `'surging'`, `'updatedRead'`.
  final String bucket;
  final bool featured;
  final String? priceText;
  final double? repliesPerHour;
  final int? deltaReplies;

  DeltaCatalogEntry copyWith({bool? featured}) => DeltaCatalogEntry(
    threadId: threadId,
    boardId: boardId,
    title: title,
    replyCount: replyCount,
    viewCount: viewCount,
    authorName: authorName,
    createdDateMs: createdDateMs,
    bucket: bucket,
    featured: featured ?? this.featured,
    priceText: priceText,
    repliesPerHour: repliesPerHour,
    deltaReplies: deltaReplies,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'threadId': threadId,
    'boardId': boardId,
    'title': title,
    'replyCount': replyCount,
    'viewCount': viewCount,
    'authorName': authorName,
    'createdDateMs': createdDateMs,
    'bucket': bucket,
    if (featured) 'featured': true,
    if (priceText != null && priceText!.isNotEmpty) 'priceText': priceText,
    if (repliesPerHour != null) 'repliesPerHour': repliesPerHour,
    if (deltaReplies != null) 'deltaReplies': deltaReplies,
  };

  factory DeltaCatalogEntry.fromJson(Map<String, dynamic> json) =>
      DeltaCatalogEntry(
        threadId: json['threadId']?.toString() ?? '',
        boardId: json['boardId']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        replyCount: (json['replyCount'] as num?)?.toInt() ?? 0,
        viewCount: (json['viewCount'] as num?)?.toInt() ?? 0,
        authorName: json['authorName']?.toString() ?? '',
        createdDateMs: (json['createdDateMs'] as num?)?.toInt() ?? 0,
        bucket: json['bucket']?.toString() ?? 'newThread',
        featured: json['featured'] == true,
        priceText: json['priceText'] as String?,
        repliesPerHour: (json['repliesPerHour'] as num?)?.toDouble(),
        deltaReplies: (json['deltaReplies'] as num?)?.toInt(),
      );
}

/// A single FT Live Blog incremental edition node inside a Daily Chronicle.
/// Persists its OWN independent agent trajectory (`steps`, `elapsedMs`,
/// `auditSummary`), zero-token scanned catalog (`scannedCatalog`), and optional
/// developer `runId`.
final class TimelineDeltaEntry implements AiRunReceipt {
  const TimelineDeltaEntry({
    required this.id,
    required this.windowLabel,
    required this.createdAtMs,
    required this.watermarkFromMs,
    required this.watermarkToMs,
    required this.markdown,
    this.items = const <TimelineDeltaItem>[],
    this.citations = const <AiCitationSource>[],
    this.webCitations = const <AiCitationSource>[],
    this.steps = const <AiStepEntry>[],
    this.elapsedMs = 0,
    this.auditSummary = '',
    this.model = '',
    this.scannedCatalog = const <DeltaCatalogEntry>[],
    this.runId,
  });

  final String id;
  final String windowLabel;
  final int createdAtMs;
  final int watermarkFromMs;
  final int watermarkToMs;
  final String markdown;
  final List<TimelineDeltaItem> items;
  final List<AiCitationSource> citations;
  final List<AiCitationSource> webCitations;
  @override
  final List<AiStepEntry> steps;
  @override
  final int elapsedMs;
  @override
  final String auditSummary;
  final String model;
  final List<DeltaCatalogEntry> scannedCatalog;
  final String? runId;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'windowLabel': windowLabel,
    'createdAtMs': createdAtMs,
    'watermarkFromMs': watermarkFromMs,
    'watermarkToMs': watermarkToMs,
    'markdown': markdown,
    if (items.isNotEmpty) 'items': items.map((e) => e.toJson()).toList(),
    if (citations.isNotEmpty)
      'citations': citations.map((c) => c.toJson()).toList(),
    if (webCitations.isNotEmpty)
      'webCitations': webCitations.map((c) => c.toJson()).toList(),
    if (steps.isNotEmpty) 'steps': steps.map((s) => s.toJson()).toList(),
    if (elapsedMs > 0) 'elapsedMs': elapsedMs,
    if (auditSummary.isNotEmpty) 'auditSummary': auditSummary,
    if (model.isNotEmpty) 'model': model,
    if (scannedCatalog.isNotEmpty)
      'scannedCatalog': scannedCatalog.map((e) => e.toJson()).toList(),
    if (runId != null && runId!.isNotEmpty) 'runId': runId,
  };

  factory TimelineDeltaEntry.fromJson(
    Map<String, dynamic> json,
  ) => TimelineDeltaEntry(
    id: json['id']?.toString() ?? '',
    windowLabel: json['windowLabel']?.toString() ?? '',
    createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
    watermarkFromMs: (json['watermarkFromMs'] as num?)?.toInt() ?? 0,
    watermarkToMs: (json['watermarkToMs'] as num?)?.toInt() ?? 0,
    markdown: json['markdown']?.toString() ?? '',
    items:
        (json['items'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => TimelineDeltaItem.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <TimelineDeltaItem>[],
    citations: _decodeCitationsList(json['citations']),
    webCitations: _decodeCitationsList(json['webCitations']),
    steps: _decodeStepsList(json['steps']),
    elapsedMs: (json['elapsedMs'] as num?)?.toInt() ?? 0,
    auditSummary: json['auditSummary']?.toString() ?? '',
    model: json['model']?.toString() ?? '',
    scannedCatalog:
        (json['scannedCatalog'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => DeltaCatalogEntry.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <DeltaCatalogEntry>[],
    runId: json['runId'] as String?,
  );
}

/// Raw reading footprint entry persisted inside [PersonalRecapPayload].
final class RecapFootprintEntry {
  const RecapFootprintEntry({
    required this.threadId,
    required this.boardId,
    required this.title,
    this.lastReadPostId,
    this.staySeconds = 0,
    this.replyDelta = 0,
    this.citationKey,
  });

  final String threadId;
  final String boardId;
  final String title;
  final String? lastReadPostId;
  final int staySeconds;
  final int replyDelta;
  final String? citationKey;

  Map<String, Object?> toJson() => <String, Object?>{
    'threadId': threadId,
    'boardId': boardId,
    'title': title,
    if (lastReadPostId != null && lastReadPostId!.isNotEmpty)
      'lastReadPostId': lastReadPostId,
    if (staySeconds > 0) 'staySeconds': staySeconds,
    if (replyDelta > 0) 'replyDelta': replyDelta,
    if (citationKey != null && citationKey!.isNotEmpty)
      'citationKey': citationKey,
  };

  factory RecapFootprintEntry.fromJson(Map<String, dynamic> json) =>
      RecapFootprintEntry(
        threadId: json['threadId']?.toString() ?? '',
        boardId: json['boardId']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        lastReadPostId: json['lastReadPostId'] as String?,
        staySeconds: (json['staySeconds'] as num?)?.toInt() ?? 0,
        replyDelta: (json['replyDelta'] as num?)?.toInt() ?? 0,
        citationKey: json['citationKey'] as String?,
      );
}

/// Follow-up plot continuation card for a previously read thread with new replies.
final class RecapFollowupCard {
  const RecapFollowupCard({
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.deltaReplies,
    required this.summary,
    this.keyFloor,
    this.keyPostId,
    this.lastReadPostId,
    this.citationKey,
  });

  final String threadId;
  final String boardId;
  final String title;
  final int deltaReplies;
  final String summary;
  final int? keyFloor;
  final String? keyPostId;
  final String? lastReadPostId;
  final String? citationKey;

  Map<String, Object?> toJson() => <String, Object?>{
    'threadId': threadId,
    'boardId': boardId,
    'title': title,
    'deltaReplies': deltaReplies,
    'summary': summary,
    if (keyFloor != null) 'keyFloor': keyFloor,
    if (keyPostId != null && keyPostId!.isNotEmpty) 'keyPostId': keyPostId,
    if (lastReadPostId != null && lastReadPostId!.isNotEmpty)
      'lastReadPostId': lastReadPostId,
    if (citationKey != null && citationKey!.isNotEmpty)
      'citationKey': citationKey,
  };

  factory RecapFollowupCard.fromJson(Map<String, dynamic> json) =>
      RecapFollowupCard(
        threadId: json['threadId']?.toString() ?? '',
        boardId: json['boardId']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        deltaReplies: (json['deltaReplies'] as num?)?.toInt() ?? 0,
        summary: json['summary']?.toString() ?? '',
        keyFloor: (json['keyFloor'] as num?)?.toInt(),
        keyPostId: json['keyPostId'] as String?,
        lastReadPostId: json['lastReadPostId'] as String?,
        citationKey: json['citationKey'] as String?,
      );
}

/// Curated unread gem recommendation inside [PersonalRecapPayload].
final class RecapMissedGemCard {
  const RecapMissedGemCard({
    required this.threadId,
    required this.boardId,
    required this.title,
    required this.reason,
    this.citationKey,
  });

  final String threadId;
  final String boardId;
  final String title;
  final String reason;
  final String? citationKey;

  Map<String, Object?> toJson() => <String, Object?>{
    'threadId': threadId,
    'boardId': boardId,
    'title': title,
    'reason': reason,
    if (citationKey != null && citationKey!.isNotEmpty)
      'citationKey': citationKey,
  };

  factory RecapMissedGemCard.fromJson(Map<String, dynamic> json) =>
      RecapMissedGemCard(
        threadId: json['threadId']?.toString() ?? '',
        boardId: json['boardId']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        reason: json['reason']?.toString() ?? '',
        citationKey: json['citationKey'] as String?,
      );
}

/// Optional personal reading recap section attached to historical Daily Chronicles
/// that have local reading footprint (`reads.isNotEmpty`).
final class PersonalRecapPayload implements AiRunReceipt {
  const PersonalRecapPayload({
    required this.readCount,
    required this.activeSeconds,
    this.boardDistribution = const <String, int>{},
    this.summaryMd = '',
    this.followups = const <RecapFollowupCard>[],
    this.missedGems = const <RecapMissedGemCard>[],
    this.rawFootprints = const <RecapFootprintEntry>[],
    this.steps = const <AiStepEntry>[],
    this.elapsedMs = 0,
    this.auditSummary = '',
  });

  final int readCount;
  final int activeSeconds;
  final Map<String, int> boardDistribution;
  final String summaryMd;
  final List<RecapFollowupCard> followups;
  final List<RecapMissedGemCard> missedGems;
  final List<RecapFootprintEntry> rawFootprints;
  @override
  final List<AiStepEntry> steps;
  @override
  final int elapsedMs;
  @override
  final String auditSummary;

  Map<String, Object?> toJson() => <String, Object?>{
    'readCount': readCount,
    'activeSeconds': activeSeconds,
    if (boardDistribution.isNotEmpty) 'boardDistribution': boardDistribution,
    if (summaryMd.isNotEmpty) 'summaryMd': summaryMd,
    if (followups.isNotEmpty)
      'followups': followups.map((f) => f.toJson()).toList(),
    if (missedGems.isNotEmpty)
      'missedGems': missedGems.map((m) => m.toJson()).toList(),
    if (rawFootprints.isNotEmpty)
      'rawFootprints': rawFootprints.map((r) => r.toJson()).toList(),
    if (steps.isNotEmpty) 'steps': steps.map((s) => s.toJson()).toList(),
    if (elapsedMs > 0) 'elapsedMs': elapsedMs,
    if (auditSummary.isNotEmpty) 'auditSummary': auditSummary,
  };

  factory PersonalRecapPayload.fromJson(
    Map<String, dynamic> json,
  ) => PersonalRecapPayload(
    readCount: (json['readCount'] as num?)?.toInt() ?? 0,
    activeSeconds: (json['activeSeconds'] as num?)?.toInt() ?? 0,
    boardDistribution: json['boardDistribution'] is Map
        ? (json['boardDistribution'] as Map).map(
            (k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0),
          )
        : const <String, int>{},
    summaryMd: json['summaryMd']?.toString() ?? '',
    followups:
        (json['followups'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => RecapFollowupCard.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <RecapFollowupCard>[],
    missedGems:
        (json['missedGems'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => RecapMissedGemCard.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <RecapMissedGemCard>[],
    rawFootprints:
        (json['rawFootprints'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => RecapFootprintEntry.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <RecapFootprintEntry>[],
    steps: _decodeStepsList(json['steps']),
    elapsedMs: (json['elapsedMs'] as num?)?.toInt() ?? 0,
    auditSummary: json['auditSummary']?.toString() ?? '',
  );
}

/// Multi-turn grounded Q&A turn attached to any [LivingArtifact].
final class ArtifactQaTurn implements AiRunReceipt {
  const ArtifactQaTurn({
    required this.id,
    required this.question,
    required this.answerMd,
    this.citations = const <AiCitationSource>[],
    this.steps = const <AiStepEntry>[],
    this.elapsedMs = 0,
    this.auditSummary = '',
    this.model = '',
    this.createdAtMs = 0,
    this.isGlobalAsk = false,
  });

  final String id;
  final String question;
  final String answerMd;
  final List<AiCitationSource> citations;
  @override
  final List<AiStepEntry> steps;
  @override
  final int elapsedMs;
  @override
  final String auditSummary;
  final String model;
  final int createdAtMs;
  final bool isGlobalAsk;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'question': question,
    'answerMd': answerMd,
    if (citations.isNotEmpty)
      'citations': citations.map((c) => c.toJson()).toList(),
    if (steps.isNotEmpty) 'steps': steps.map((s) => s.toJson()).toList(),
    if (elapsedMs > 0) 'elapsedMs': elapsedMs,
    if (auditSummary.isNotEmpty) 'auditSummary': auditSummary,
    if (model.isNotEmpty) 'model': model,
    if (createdAtMs > 0) 'createdAtMs': createdAtMs,
    if (isGlobalAsk) 'isGlobalAsk': true,
  };

  factory ArtifactQaTurn.fromJson(Map<String, dynamic> json) => ArtifactQaTurn(
    id: json['id']?.toString() ?? '',
    question: json['question']?.toString() ?? '',
    answerMd: json['answerMd']?.toString() ?? '',
    citations: _decodeCitationsList(json['citations']),
    steps: _decodeStepsList(json['steps']),
    elapsedMs: (json['elapsedMs'] as num?)?.toInt() ?? 0,
    auditSummary: json['auditSummary']?.toString() ?? '',
    model: json['model']?.toString() ?? '',
    createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
    isGlobalAsk: json['isGlobalAsk'] == true,
  );
}

/// Structured body payload stored in `ai_living_artifact.payload_json`.
final class LivingArtifactPayload implements AiRunReceipt {
  const LivingArtifactPayload({
    this.timelineEntries = const <TimelineDeltaEntry>[],
    this.recap,
    this.catchup,
    this.summaryMd = '',
    this.consensusMd = '',
    this.minorityMd = '',
    this.deltaNote = '',
    this.portraitOneLiner = '',
    this.portraitTags = const <String>[],
    this.sources = const <ArtifactSourceEntry>[],
    this.suggestedFollowups = const <String>[],
    this.steps = const <AiStepEntry>[],
    this.elapsedMs = 0,
    this.auditSummary = '',
    this.model = '',
    this.watermarkMaxTid,
    this.readerMemory,
  });

  final List<TimelineDeltaEntry> timelineEntries;
  final PersonalRecapPayload? recap;
  final DailyCatchupPayload? catchup;
  final String summaryMd;
  final String consensusMd;
  final String minorityMd;
  final String deltaNote;
  final String portraitOneLiner;
  final List<String> portraitTags;
  final List<ArtifactSourceEntry> sources;
  final List<String> suggestedFollowups;
  @override
  final List<AiStepEntry> steps;
  @override
  final int elapsedMs;
  @override
  final String auditSummary;
  final String model;

  /// Monotonically increasing Discuz `tid` high-water mark persisted inside
  /// `payload_json` (zero Drift schema migration, backwards-compatible).
  final int? watermarkMaxTid;
  final ReaderMemoryProfile? readerMemory;

  LivingArtifactPayload copyWith({
    List<TimelineDeltaEntry>? timelineEntries,
    PersonalRecapPayload? recap,
    bool clearRecap = false,
    DailyCatchupPayload? catchup,
    bool clearCatchup = false,
    String? summaryMd,
    String? consensusMd,
    String? minorityMd,
    String? deltaNote,
    String? portraitOneLiner,
    List<String>? portraitTags,
    List<ArtifactSourceEntry>? sources,
    List<String>? suggestedFollowups,
    List<AiStepEntry>? steps,
    int? elapsedMs,
    String? auditSummary,
    String? model,
    int? watermarkMaxTid,
    ReaderMemoryProfile? readerMemory,
    bool clearReaderMemory = false,
  }) => LivingArtifactPayload(
    timelineEntries: timelineEntries ?? this.timelineEntries,
    recap: clearRecap ? null : (recap ?? this.recap),
    catchup: clearCatchup ? null : (catchup ?? this.catchup),
    summaryMd: summaryMd ?? this.summaryMd,
    consensusMd: consensusMd ?? this.consensusMd,
    minorityMd: minorityMd ?? this.minorityMd,
    deltaNote: deltaNote ?? this.deltaNote,
    portraitOneLiner: portraitOneLiner ?? this.portraitOneLiner,
    portraitTags: portraitTags ?? this.portraitTags,
    sources: sources ?? this.sources,
    suggestedFollowups: suggestedFollowups ?? this.suggestedFollowups,
    steps: steps ?? this.steps,
    elapsedMs: elapsedMs ?? this.elapsedMs,
    auditSummary: auditSummary ?? this.auditSummary,
    model: model ?? this.model,
    watermarkMaxTid: watermarkMaxTid ?? this.watermarkMaxTid,
    readerMemory: clearReaderMemory
        ? null
        : (readerMemory ?? this.readerMemory),
  );

  Map<String, Object?> toJson() => <String, Object?>{
    if (timelineEntries.isNotEmpty)
      'timelineEntries': timelineEntries.map((e) => e.toJson()).toList(),
    if (recap != null) 'recap': recap!.toJson(),
    if (catchup != null) 'catchup': catchup!.toJson(),
    if (summaryMd.isNotEmpty) 'summaryMd': summaryMd,
    if (consensusMd.isNotEmpty) 'consensusMd': consensusMd,
    if (minorityMd.isNotEmpty) 'minorityMd': minorityMd,
    if (deltaNote.isNotEmpty) 'deltaNote': deltaNote,
    if (portraitOneLiner.isNotEmpty) 'portraitOneLiner': portraitOneLiner,
    if (portraitTags.isNotEmpty) 'portraitTags': portraitTags,
    if (sources.isNotEmpty) 'sources': sources.map((s) => s.toJson()).toList(),
    if (suggestedFollowups.isNotEmpty) 'suggestedFollowups': suggestedFollowups,
    if (steps.isNotEmpty) 'steps': steps.map((s) => s.toJson()).toList(),
    if (elapsedMs > 0) 'elapsedMs': elapsedMs,
    if (auditSummary.isNotEmpty) 'auditSummary': auditSummary,
    if (model.isNotEmpty) 'model': model,
    if (watermarkMaxTid != null && watermarkMaxTid! > 0)
      'watermarkMaxTid': watermarkMaxTid,
    if (readerMemory != null) 'readerMemory': readerMemory!.toJson(),
  };

  factory LivingArtifactPayload.fromJson(
    Map<String, dynamic> json,
  ) => LivingArtifactPayload(
    timelineEntries:
        (json['timelineEntries'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => TimelineDeltaEntry.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <TimelineDeltaEntry>[],
    recap: json['recap'] is Map
        ? PersonalRecapPayload.fromJson(
            (json['recap'] as Map).cast<String, dynamic>(),
          )
        : null,
    catchup: json['catchup'] is Map
        ? DailyCatchupPayload.fromJson(
            (json['catchup'] as Map).cast<String, dynamic>(),
          )
        : null,
    summaryMd: json['summaryMd']?.toString() ?? '',
    consensusMd: json['consensusMd']?.toString() ?? '',
    minorityMd: json['minorityMd']?.toString() ?? '',
    deltaNote: json['deltaNote']?.toString() ?? '',
    portraitOneLiner: json['portraitOneLiner']?.toString() ?? '',
    portraitTags:
        (json['portraitTags'] as List?)
            ?.map((e) => e.toString())
            .where((s) => s.isNotEmpty)
            .toList() ??
        const <String>[],
    sources:
        (json['sources'] as List?)
            ?.whereType<Map<dynamic, dynamic>>()
            .map((m) => ArtifactSourceEntry.fromJson(m.cast<String, dynamic>()))
            .toList() ??
        const <ArtifactSourceEntry>[],
    suggestedFollowups:
        (json['suggestedFollowups'] as List?)
            ?.map((e) => e.toString())
            .where((s) => s.isNotEmpty)
            .toList() ??
        const <String>[],
    steps: _decodeStepsList(json['steps']),
    elapsedMs: (json['elapsedMs'] as num?)?.toInt() ?? 0,
    auditSummary: json['auditSummary']?.toString() ?? '',
    model: json['model']?.toString() ?? '',
    watermarkMaxTid: (json['watermarkMaxTid'] as num?)?.toInt(),
    readerMemory: json['readerMemory'] is Map
        ? ReaderMemoryProfile.fromJson(
            (json['readerMemory'] as Map).cast<String, dynamic>(),
          )
        : null,
  );
}

/// Unified living intelligence document stored in `ai_living_artifact`.
/// Covers Daily Chronicles (today live & historical), AI Search Q&A sessions
/// (`adHocQa`), and Member Dossier AI Profiles (`memberProfile`).
final class LivingArtifact {
  const LivingArtifact({
    required this.siteId,
    required this.id,
    required this.kind,
    required this.title,
    this.dateKey,
    this.brief = '',
    this.boardScope = const BoardScope.all(),
    this.pinned = false,
    this.watermarkMs = 0,
    this.unreadDeltaCount = 0,
    this.payload = const LivingArtifactPayload(),
    this.qaTurns = const <ArtifactQaTurn>[],
    this.promptHash = '',
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  final String siteId;
  final String id;
  final LivingArtifactKind kind;
  final String? dateKey;
  final String title;
  final String brief;
  final BoardScope boardScope;
  final bool pinned;
  final int watermarkMs;
  final int unreadDeltaCount;
  final LivingArtifactPayload payload;
  final List<ArtifactQaTurn> qaTurns;
  final String promptHash;
  final int createdAtMs;
  final int updatedAtMs;

  int? get watermarkMaxTid => payload.watermarkMaxTid;

  static String dailyId(String dateKey, {String? boardId}) {
    final clean = boardId?.trim() ?? '';
    if (clean.isEmpty) return 'daily:$dateKey';
    return 'daily:$dateKey:b:$clean';
  }

  /// Parses `daily:<dateKey>` and `daily:<dateKey>:b:<boardId>` identifiers.
  static ({String dateKey, String? boardId})? parseDailyId(String id) {
    if (!id.startsWith('daily:')) return null;
    final rest = id.substring('daily:'.length);
    if (rest.isEmpty) return null;
    final marker = rest.indexOf(':b:');
    if (marker < 0) return (dateKey: rest, boardId: null);
    final dateKey = rest.substring(0, marker);
    final boardId = rest.substring(marker + 3).trim();
    if (dateKey.isEmpty) return null;
    return (dateKey: dateKey, boardId: boardId.isEmpty ? null : boardId);
  }

  /// Filters a legacy unified `daily:<dateKey>` artifact down to a read-only
  /// view for a single root [boardId] (including its child subforums via
  /// [catalog.rootOf]). Returns `null` if the legacy artifact contains no
  /// entries belonging to [boardId].
  LivingArtifact? filterLegacyDailyForBoard(
    String boardId,
    BoardCatalog catalog,
  ) {
    final targetRoot = catalog.rootOf(boardId);
    bool matchesBoard(String bid) {
      if (bid.isEmpty) return false;
      return catalog.rootOf(bid) == targetRoot;
    }

    final catchup = payload.catchup;
    final filteredEditions = <CatchupEdition>[];
    if (catchup != null) {
      for (final ed in catchup.editions) {
        final cards = ed.cards
            .where((c) => matchesBoard(c.boardId))
            .toList(growable: false);
        final rest = ed.rest
            .where((r) => matchesBoard(r.boardId))
            .toList(growable: false);
        CatchupBriefEdition? filteredBrief;
        if (ed.brief != null) {
          final b = ed.brief!;
          final follows = b.followUpdates
              .where((f) => matchesBoard(f.boardId))
              .toList(growable: false);
          final quietFollows = b.quietFollowRefs
              .where((q) => matchesBoard(q.boardId))
              .toList(growable: false);
          final leads = <BriefLeadStory>[];
          for (final s in b.leadStories) {
            final keptPicks = s.picks
                .where((p) => matchesBoard(p.boardId))
                .toList(growable: false);
            final keptRefs = <String>[];
            final keptIds = <String>[];
            for (final r in s.threadRefs) {
              final meta = b.threadRefs[r];
              if (meta != null && matchesBoard(meta.boardId)) {
                keptRefs.add(r);
                keptIds.add(meta.threadId);
              }
            }
            if (keptRefs.isEmpty && keptPicks.isEmpty) continue;
            leads.add(
              BriefLeadStory(
                headline: s.headline,
                kicker: s.kicker,
                tag: s.tag,
                isUpdate: s.isUpdate,
                threadRefs: keptRefs,
                threadIds: keptIds,
                prose: s.prose,
                takeaway: s.takeaway,
                sides: s.sides,
                picks: keptPicks,
              ),
            );
          }
          final fresh = b.freshThreads
              .where((s) => s.sources.every((p) => matchesBoard(p.boardId)))
              .toList(growable: false);
          final quicks = b.quickScan
              .where((q) => matchesBoard(q.boardId))
              .toList(growable: false);
          final serens = b.serendipity
              .where((s) => s.sources.every((p) => matchesBoard(p.boardId)))
              .toList(growable: false);
          final keptThreadRefs = <String, BriefThreadRef>{
            for (final e in b.threadRefs.entries)
              if (matchesBoard(e.value.boardId)) e.key: e.value,
          };
          final keptTids = keptThreadRefs.values.map((t) => t.threadId).toSet();
          final keptImageRefs = <String, AiCitationSource>{
            for (final e in b.imageRefs.entries)
              if (e.value.threadId != null &&
                  keptTids.contains(e.value.threadId))
                e.key: e.value,
          };
          final keepDeltaPulseOnly =
              b.isDelta &&
              b.pulse.trim().isNotEmpty &&
              (keptThreadRefs.isNotEmpty || rest.isNotEmpty);
          if (follows.isNotEmpty ||
              quietFollows.isNotEmpty ||
              leads.isNotEmpty ||
              fresh.isNotEmpty ||
              quicks.isNotEmpty ||
              serens.isNotEmpty ||
              keepDeltaPulseOnly) {
            filteredBrief = CatchupBriefEdition(
              pulse: b.pulse,
              isDelta: b.isDelta,
              followUpdates: follows,
              quietFollowRefs: quietFollows,
              leadStories: leads,
              freshThreads: fresh,
              quickScan: quicks,
              serendipity: serens,
              threadRefs: keptThreadRefs,
              imageRefs: keptImageRefs,
              droppedClaims: b.droppedClaims,
              droppedReasons: b.droppedReasons,
            );
          }
        }
        if (cards.isEmpty && rest.isEmpty && filteredBrief == null) continue;
        final validTids = <String>{
          for (final c in cards) c.threadId,
          for (final r in rest) r.threadId,
        };
        final byTid = {
          for (final t
              in filteredBrief?.threadRefs.values ?? const <BriefThreadRef>[])
            t.threadId: t.isNewInWindow,
          for (final t in rest) t.threadId: t.isNewInWindow,
          for (final t in cards) t.threadId: false,
        };
        final freshCount = byTid.values.where((v) => v).length;
        final topics = <CatchupTopic>[
          for (final tp in ed.topics)
            if (tp.threadIds.where(validTids.contains).length >= 2)
              tp.copyWith(
                threadIds: tp.threadIds.where(validTids.contains).toList(),
              ),
        ];
        filteredEditions.add(
          ed.copyWith(
            brief: filteredBrief,
            clearMaxObservedTid: true,
            candidateCount: byTid.length,
            newThreadCount: freshCount,
            repliedThreadCount: ed.hasActivityBreakdown
                ? byTid.length - freshCount
                : 0,
            clearBrief: filteredBrief == null,
            cards: cards,
            rest: rest,
            topics: topics,
            syncedBoardIds: <String>[boardId],
          ),
        );
      }
    }

    final legacyRecap = catchup?.recap;
    final keepRecap =
        legacyRecap != null &&
        (legacyRecap.footprintBoardIds.isEmpty ||
            legacyRecap.footprintBoardIds.any(matchesBoard));
    final hasLegacyTimeline = payload.timelineEntries.isNotEmpty;
    if (filteredEditions.isEmpty && !keepRecap && !hasLegacyTimeline) {
      return null;
    }

    final nextCatchup = catchup?.copyWith(
      editions: filteredEditions,
      recap: keepRecap ? legacyRecap : null,
      clearRecap: !keepRecap,
    );
    return copyWith(
      boardScope: BoardScope.only(<String>[boardId]),
      payload: payload.copyWith(catchup: nextCatchup),
    );
  }

  static String memberProfileId(String userId) => 'member:$userId';

  LivingArtifact copyWith({
    LivingArtifactKind? kind,
    String? dateKey,
    String? title,
    String? brief,
    BoardScope? boardScope,
    bool? pinned,
    int? watermarkMs,
    int? unreadDeltaCount,
    LivingArtifactPayload? payload,
    List<ArtifactQaTurn>? qaTurns,
    String? promptHash,
    int? createdAtMs,
    int? updatedAtMs,
  }) => LivingArtifact(
    siteId: siteId,
    id: id,
    kind: kind ?? this.kind,
    dateKey: dateKey ?? this.dateKey,
    title: title ?? this.title,
    brief: brief ?? this.brief,
    boardScope: boardScope ?? this.boardScope,
    pinned: pinned ?? this.pinned,
    watermarkMs: watermarkMs ?? this.watermarkMs,
    unreadDeltaCount: unreadDeltaCount ?? this.unreadDeltaCount,
    payload: payload ?? this.payload,
    qaTurns: qaTurns ?? this.qaTurns,
    promptHash: promptHash ?? this.promptHash,
    createdAtMs: createdAtMs ?? this.createdAtMs,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );
}

/// Pure-Dart storage interface for [LivingArtifact] backed by Drift v11.
abstract interface class LivingArtifactStore {
  Future<LivingArtifact?> load(String siteId, String id);

  Future<LivingArtifact?> loadDaily(
    String siteId,
    String dateKey, {
    String? boardId,
  }) => load(siteId, LivingArtifact.dailyId(dateKey, boardId: boardId));

  Future<List<LivingArtifact>> listByKind(
    String siteId,
    LivingArtifactKind kind, {
    int limit = 50,
  });

  Stream<List<LivingArtifact>> watchByKind(
    String siteId,
    LivingArtifactKind kind, {
    int limit = 50,
  });

  Future<void> save(LivingArtifact artifact);

  Future<void> delete(String siteId, String id);

  Future<void> clearUnreadDelta(String siteId, String id);
}

List<AiCitationSource> _decodeCitationsList(Object? raw) {
  if (raw is! List) return const <AiCitationSource>[];
  return <AiCitationSource>[
    for (final item in raw)
      if (item is Map) AiCitationSource.fromJson(item.cast<String, dynamic>()),
  ];
}

List<AiStepEntry> _decodeStepsList(Object? raw) {
  if (raw is! List) return const <AiStepEntry>[];
  return <AiStepEntry>[
    for (final item in raw)
      if (item is Map) AiStepEntry.fromJson(item.cast<String, dynamic>()),
  ];
}

abstract interface class MemoryTransaction {
  Future<T> inMemoryTransaction<T>(Future<T> Function() action);
}

extension ReaderMemoryEdits on LivingArtifactStore {
  /// Commit the choice and the matching journal status together. Reload
  /// both records so a concurrent automatic pass or regenerated issue wins.
  Future<({LivingArtifact? dailyArtifact, ReaderMemoryProfile profile})>
  resolveRecapProposal({
    required String siteId,
    required String artifactId,
    required int nowMs,
    required String proposalId,
    required bool accept,
    int? expectedGeneratedAtMs,
  }) {
    Future<({LivingArtifact? dailyArtifact, ReaderMemoryProfile profile})>
    apply() async {
      final base = await load(siteId, artifactId);
      final catchup = base?.payload.catchup;
      final recap = catchup?.recap;
      final target = recap?.dreamProposals
          .where((p) => p.id == proposalId && p.isPending)
          .firstOrNull;
      if (base == null ||
          catchup == null ||
          recap == null ||
          target == null ||
          (expectedGeneratedAtMs != null &&
              recap.generatedAtMs != expectedGeneratedAtMs)) {
        final memory = await load(siteId, ReaderMemoryProfile.artifactId);
        return (
          dailyArtifact: base,
          profile: (memory?.payload.readerMemory ?? const ReaderMemoryProfile())
              .pruneExpired(nowMs),
        );
      }
      final profile = await editMemory(
        siteId,
        nowMs,
        (latest) => latest.resolveReadProposal(target, accept, nowMs),
      );
      final updated = base.copyWith(
        payload: base.payload.copyWith(
          catchup: catchup.copyWith(
            recap: recap.copyWith(
              dreamProposals: [
                for (final p in recap.dreamProposals)
                  if (identical(p, target))
                    p.copyWith(status: accept ? 'accepted' : 'dismissed')
                  else
                    p,
              ],
            ),
          ),
        ),
        updatedAtMs: nowMs,
      );
      await save(updated);
      return (dailyArtifact: updated, profile: profile);
    }

    final store = this;
    return store is MemoryTransaction
        ? (store as MemoryTransaction).inMemoryTransaction(apply)
        : apply();
  }

  Future<ReaderMemoryProfile> editMemory(
    String siteId,
    int nowMs,
    ReaderMemoryProfile Function(ReaderMemoryProfile) edit,
  ) {
    Future<ReaderMemoryProfile> apply() async {
      final old = await load(siteId, ReaderMemoryProfile.artifactId);
      final current = old?.payload.readerMemory ?? const ReaderMemoryProfile();
      final next = edit(current.pruneExpired(nowMs));
      if (identical(current, next)) return current;
      await save(
        LivingArtifact(
          siteId: siteId,
          id: ReaderMemoryProfile.artifactId,
          kind: LivingArtifactKind.readerMemory,
          title: '阅读记忆档案',
          brief: next.summaryLine,
          payload: (old?.payload ?? const LivingArtifactPayload()).copyWith(
            readerMemory: next,
          ),
          createdAtMs: old?.createdAtMs ?? nowMs,
          updatedAtMs: nowMs,
        ),
      );
      return next;
    }

    final store = this;
    return store is MemoryTransaction
        ? (store as MemoryTransaction).inMemoryTransaction(apply)
        : apply();
  }
}
