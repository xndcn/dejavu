import 'dart:collection';
import 'dart:math' as math;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

/// Visual kind of one miniature content segment extracted from a post's IR.
enum MinimapContentBlockKind { text, quote, image, video, code }

/// Offline summary of one recognized video or live share on a floor, enriched
/// opportunistically from cached [ResolvedVideoMedia] with zero network I/O.
final class MinimapVideoBadge {
  const MinimapVideoBadge({
    required this.platformLabel,
    required this.isLive,
    this.isLiveOffline = false,
    this.title,
    this.durationSeconds,
  });

  final String platformLabel;
  final bool isLive;
  final bool isLiveOffline;
  final String? title;
  final int? durationSeconds;
}

/// Lightweight structural segment of a post's body used to render faithful
/// multi-paragraph miniature typesetting and within-post excerpt previews for
/// long posts without allocating full rich-text widgets.
final class MinimapContentSegment {
  const MinimapContentSegment({
    required this.kind,
    required this.text,
    required this.startFraction,
    required this.endFraction,
    required this.lineUnits,
    this.imageCount = 0,
    this.videoCount = 0,
    this.hasLiveVideo = false,
    this.highlightColor,
  });

  final MinimapContentBlockKind kind;
  final String text;

  /// Normalized `[0.0, 1.0]` vertical range inside this floor's content.
  final double startFraction;
  final double endFraction;

  /// Estimated miniature visual line count for this segment (`>= 1`).
  final int lineUnits;
  final int imageCount;
  final int videoCount;
  final bool hasLiveVideo;
  final HighlightColor? highlightColor;
}

/// Cached metadata for a single post rendered inside the minimap and magnifier.
final class MinimapPostEntry {
  const MinimapPostEntry({
    required this.post,
    required this.page,
    required this.indexInPage,
    required this.pagePostCount,
    required this.heightWeight,
    required this.startProgress,
    required this.endProgress,
    required this.globalProgress,
    required this.plainText,
    required this.excerpt,
    required this.quoteHeader,
    required this.textWeight,
    required this.imageCount,
    this.videoCount = 0,
    this.hasLiveVideo = false,
    this.videoBadges = const <MinimapVideoBadge>[],
    required this.isOp,
    required this.isAiCited,
    required this.matchesFilter,
    required this.isLastReadAnchor,
    required this.isNewRepliesStart,
    required this.localPostedAt,
    required this.dayKey,
    this.segments = const <MinimapContentSegment>[],
    this.isBookmarked = false,
    this.explicitBookmark = false,
    this.hasNote = false,
    this.notePreview,
    this.highlightColors = const <HighlightColor>[],
    this.paragraphHighlightColors = const <int, HighlightColor>{},
    this.highlightPreviews =
        const <({HighlightColor color, String excerpt, String? note})>[],
    this.totalHighlightCount = 0,
    this.highlightNoteCount = 0,
  });
  final Post post;
  final int page;
  final int indexInPage;
  final int pagePostCount;

  /// Relative visual vertical weight of this floor based on its content volume
  /// (hero OP floor, body text length, and attached images).
  final double heightWeight;

  /// Start of this floor's normalized vertical span in `[0.0, 1.0]`.
  final double startProgress;

  /// End of this floor's normalized vertical span in `[0.0, 1.0]`.
  final double endProgress;

  /// Center vertical position `(startProgress + endProgress) / 2` in `[0.0, 1.0]`.
  final double globalProgress;
  final String plainText;
  final String excerpt;
  final String? quoteHeader;

  /// Normalized body length in `[0.16, 1.0]` for drawing text density bars.
  final double textWeight;
  final int imageCount;
  final int videoCount;
  final bool hasLiveVideo;
  final List<MinimapVideoBadge> videoBadges;
  final bool isOp;
  final bool isAiCited;
  final bool matchesFilter;
  final bool isLastReadAnchor;
  final bool isNewRepliesStart;
  final DateTime localPostedAt;
  final String dayKey;
  final List<MinimapContentSegment> segments;
  final bool isBookmarked;
  final bool explicitBookmark;
  final bool hasNote;
  final String? notePreview;

  /// Distinct highlight colors present on this floor in canonical `c1..c4` order.
  final List<HighlightColor> highlightColors;

  /// Mapping from miniature paragraph line index (`0..3`) to its primary highlight color.
  final Map<int, HighlightColor> paragraphHighlightColors;

  /// Up to 2 highlight previews for the side preview card.
  final List<({HighlightColor color, String excerpt, String? note})>
  highlightPreviews;

  /// Total highlights on this floor (to show `+ 另有 N 条` when > 2).
  final int totalHighlightCount;

  /// Number of highlights on this floor carrying non-empty sentence notes.
  final int highlightNoteCount;

  bool get hasAnyNote => hasNote || highlightNoteCount > 0;
  bool get hasHighlights => highlightColors.isNotEmpty;
  bool get hasVideos => videoCount > 0;
  bool get hasSavedOrHighlighted => isBookmarked || highlightColors.isNotEmpty;

  /// Estimated visual reading lines across text, quotes, code, and images.
  int get estimatedLineUnits =>
      segments.fold<int>(0, (sum, seg) => sum + seg.lineUnits);

  /// True when this post has enough reading volume (text, quotes, code, or
  /// images) to warrant within-floor scrolling, excerpt sampling, and
  /// multi-paragraph miniature rendering.
  bool get isLongPost =>
      plainText.length >= 600 ||
      imageCount >= 3 ||
      estimatedLineUnits >= 16 ||
      heightWeight >= 2.8;
  int get displayFloor =>
      post.floor ??
      ((page - 1) * math.max<int>(1, pagePostCount) + indexInPage + 1);

  /// Returns a readable excerpt centered around [withinFraction] (`0.0..1.0`)
  /// inside this post so scrubbing through a long post previews the actual
  /// section under the pointer instead of repeating the opening 160 chars.
  String excerptAtFraction(double withinFraction, {int maxChars = 160}) {
    final f = withinFraction.clamp(0.0, 1.0);
    if (plainText.length <= maxChars || f <= 0.08) {
      return excerpt;
    }
    if (segments.length >= 2) {
      for (final seg in segments) {
        if (f <= seg.endFraction || seg == segments.last) {
          final segText = seg.text.trim();
          if (segText.isNotEmpty && seg.kind != MinimapContentBlockKind.image) {
            final segSpan = math.max(1e-6, seg.endFraction - seg.startFraction);
            final localF = ((f - seg.startFraction) / segSpan).clamp(0.0, 1.0);
            if (segText.length <= maxChars) return segText;
            return _sliceTextAtFraction(segText, localF, maxChars);
          }
          break;
        }
      }
    }
    return _sliceTextAtFraction(plainText, f, maxChars);
  }

  static String _sliceTextAtFraction(
    String text,
    double fraction,
    int maxChars,
  ) {
    if (text.length <= maxChars) return text;
    final maxStart = math.max(0, text.length - maxChars);
    var start = (fraction * maxStart).round().clamp(0, maxStart);
    if (start > 0) {
      // Snap forward slightly to a punctuation/whitespace boundary if nearby.
      final lookaheadEnd = math.min(start + 18, maxStart);
      for (var i = start; i < lookaheadEnd; i++) {
        final ch = text.codeUnitAt(i);
        if (ch == 0x20 ||
            ch == 0x3002 || // 。
            ch == 0xFF0C || // ，
            ch == 0xFF1B || // ；
            ch == 0xFF01 || // ！
            ch == 0xFF1F || // ？
            ch == 0x2E || // .
            ch == 0x2C) {
          start = math.min(maxStart, i + 1);
          break;
        }
      }
    }
    final end = math.min(text.length, start + maxChars);
    final slice = text.substring(start, end).trim();
    final prefix = start > 0 ? '…' : '';
    final suffix = end < text.length ? '…' : '';
    return '$prefix$slice$suffix';
  }
}

/// A saved local post snapshot located on an uncached page slot.
final class MinimapUncachedBookmarkPin {
  const MinimapUncachedBookmarkPin({
    required this.note,
    required this.page,
    required this.progress,
    this.highlightColors = const <HighlightColor>[],
    this.highlightPreviews =
        const <({HighlightColor color, String excerpt, String? note})>[],
    this.totalHighlightCount = 0,
    this.highlightNoteCount = 0,
    this.matchesColorFilter = true,
  });

  final LocalPostNote note;
  final int page;
  final double progress;
  final List<HighlightColor> highlightColors;
  final List<({HighlightColor color, String excerpt, String? note})>
  highlightPreviews;
  final int totalHighlightCount;
  final int highlightNoteCount;
  final bool matchesColorFilter;

  int get displayFloor => note.floor ?? 0;
  bool get hasNote => note.hasNote || highlightNoteCount > 0;
}

/// Summary of one page slot (`1..totalPages`) in the thread minimap.
final class MinimapPageSlot {
  const MinimapPageSlot({
    required this.page,
    required this.startProgress,
    required this.endProgress,
    required this.posts,
    required this.estimatedFloorRange,
    this.uncachedBookmarks = const <MinimapUncachedBookmarkPin>[],
  });

  final int page;
  final double startProgress;
  final double endProgress;
  final List<MinimapPostEntry> posts;
  final ({int start, int end})? estimatedFloorRange;
  final List<MinimapUncachedBookmarkPin> uncachedBookmarks;

  bool get isCached => posts.isNotEmpty;
}

/// A cross-day boundary label displayed in the frosted macro-spine date column.
final class MinimapDateMarker {
  const MinimapDateMarker({
    required this.progress,
    required this.label,
    required this.dayKey,
    required this.page,
  });

  final double progress;
  final String label;
  final String dayKey;
  final int page;
}

/// A precise date or 3-hour time boundary anchored to a row inside the B3 lens.
final class MinimapLensTimeTick {
  const MinimapLensTimeTick({
    required this.rowIndex,
    required this.label,
    required this.isDayBoundary,
  });

  final int rowIndex;
  final String label;
  final bool isDayBoundary;
}

/// Resolved pointer target on the minimap track.
final class MinimapPointerTarget {
  const MinimapPointerTarget({
    required this.progress,
    required this.page,
    required this.slot,
    this.post,
    this.indexInPage,
    this.uncachedBookmark,
    this.withinPostFraction = 0.0,
  });

  final double progress;
  final int page;
  final MinimapPageSlot slot;
  final MinimapPostEntry? post;
  final int? indexInPage;
  final MinimapUncachedBookmarkPin? uncachedBookmark;

  /// Normalized `[0.0, 1.0]` vertical position inside [post]'s minimap span.
  final double withinPostFraction;

  bool get isCached => post != null;

  /// True when the resolved post occupies enough track height or content volume
  /// that within-post positioning and dynamic section preview are meaningful.
  bool get supportsWithinPostPositioning {
    final entry = post;
    if (entry == null) return false;
    final span = entry.endProgress - entry.startProgress;
    return entry.isLongPost || span >= 0.22;
  }
}

/// Slice rendered inside the B3 inline magnifier window.
///
/// - Standard multi-floor threads (`isSegmentMode == false`): consecutive floors
///   around the focused floor with soft-weighted `rowStarts` / `rowEnds` and
///   day / 3-hour time ticks.
/// - Few-floor / long-post threads (`isSegmentMode == true`): consecutive
///   content segments inside the focused long post with percentage progress ticks,
///   preventing the magnifier from shrinking a single tall floor.
final class MinimapLensSlice {
  const MinimapLensSlice({
    required this.entries,
    required this.rowStarts,
    required this.rowEnds,
    required this.focusedIndex,
    required this.startProgress,
    required this.endProgress,
    required this.ticks,
    required this.daySeparatorIndices,
    this.segments = const <MinimapContentSegment>[],
    this.segmentHostEntry,
  });

  /// Consecutive cached entries around the focused floor (floor mode).
  final List<MinimapPostEntry> entries;

  /// Consecutive content segments around the pointer (within-post segment mode).
  final List<MinimapContentSegment> segments;

  /// Owning post when [isSegmentMode] is true.
  final MinimapPostEntry? segmentHostEntry;

  /// Normalized `[0.0, 1.0]` start offset for each row inside the lens body.
  final List<double> rowStarts;

  /// Normalized `[0.0, 1.0]` end offset for each row inside the lens body.
  final List<double> rowEnds;

  final int focusedIndex;
  final double startProgress;
  final double endProgress;
  final List<MinimapLensTimeTick> ticks;
  final Set<int> daySeparatorIndices;

  bool get isSegmentMode => segmentHostEntry != null && segments.isNotEmpty;

  int get rowCount => isSegmentMode ? segments.length : entries.length;

  MinimapPostEntry? get focusedEntry => isSegmentMode
      ? segmentHostEntry
      : (focusedIndex >= 0 && focusedIndex < entries.length
            ? entries[focusedIndex]
            : null);

  /// Normalized `[0.0, 1.0]` center Y for [rowIndex] inside the lens body.
  double rowCenterFraction(int rowIndex) {
    final count = rowCount;
    final i = rowIndex.clamp(0, math.max<int>(0, count - 1));
    return (rowStarts[i] + rowEnds[i]) * 0.5;
  }
}

/// Pure optical geometry for the H1 centered weighted floating dock and B3
/// inline magnifier window.
final class MinimapOpticalLayout {
  const MinimapOpticalLayout({
    required this.dockTop,
    required this.dockHeight,
    required this.bodyTop,
    required this.bodyHeight,
    required this.avgMainRowHeight,
    required this.targetAvgLensRowHeight,
    required this.maxLoupeHeight,
    required this.dynamicMaxRows,
  });

  /// Natural visual pitch per height-weight unit (`~11–13px` average per floor).
  static const double unitPitch = 9.2;

  /// Computes the adaptive floating-island vertical bounds and monotonic
  /// magnification parameters (`>= 1.85x` clamped to `[18.5, 26.5]px/row`).
  factory MinimapOpticalLayout.compute({
    required ThreadMinimapSnapshot snapshot,
    required double topMargin,
    required double availHeight,
    required double headerHeight,
  }) {
    final safeAvail = math.max(80.0, availHeight);
    final floorCount = math.max(1, snapshot.totalFloorsLabelCount);
    // Blend base visual weight with long-form reading volume so a single
    // 1000–5000+ char essay naturally stretches into a tall readable floating
    // island while a short 1-floor reply stays compact at `minDockHeight`.
    final longFormVolumeBonus = snapshot.allCachedEntries.fold<double>(0.0, (
      sum,
      entry,
    ) {
      final extra = math.max(0.0, entry.heightWeight - 2.6);
      return sum + extra * 7.5;
    });
    final effectiveUnits = snapshot.totalVisualWeight + longFormVolumeBonus;
    final naturalHeight = effectiveUnits * unitPitch + headerHeight + 8.0;
    final minDockHeight = math.min(168.0, safeAvail);
    final dockHeight = naturalHeight.clamp(minDockHeight, safeAvail).toDouble();
    final dockTop = topMargin + (safeAvail - dockHeight) / 2;
    final bodyTop = dockTop + headerHeight;
    final bodyHeight = math.max(40.0, dockHeight - headerHeight);

    final avgMainRowH = bodyHeight / floorCount;
    final targetAvgLensRowH = (avgMainRowH * 1.85).clamp(18.5, 26.5).toDouble();
    final maxLoupeH = math.min(
      math.max(48.0, bodyHeight - 6.0),
      math.min(236.0, math.max(168.0, bodyHeight * 0.56)),
    );
    // When the lens fills the available height on very short threads, ensure
    // at least 1px of breathing margin remains and keep rows roomy.
    final dynamicMaxRows = ((maxLoupeH - 10.0) / targetAvgLensRowH)
        .floor()
        .clamp(4, 12);

    return MinimapOpticalLayout(
      dockTop: dockTop,
      dockHeight: dockHeight,
      bodyTop: bodyTop,
      bodyHeight: bodyHeight,
      avgMainRowHeight: avgMainRowH,
      targetAvgLensRowHeight: targetAvgLensRowH,
      maxLoupeHeight: maxLoupeH,
      dynamicMaxRows: dynamicMaxRows,
    );
  }
  final double dockTop;
  final double dockHeight;
  final double bodyTop;
  final double bodyHeight;
  final double avgMainRowHeight;
  final double targetAvgLensRowHeight;
  final double maxLoupeHeight;
  final int dynamicMaxRows;

  /// Computes final rendered magnifier height for [sliceRowCount] rows.
  double computeLensHeight(int sliceRowCount) {
    final rows = math.max(1, sliceRowCount);
    final minH = math.min(maxLoupeHeight, 36.0);
    return (rows * targetAvgLensRowHeight + 10.0)
        .clamp(minH, maxLoupeHeight)
        .toDouble();
  }
}

/// Pure immutable snapshot powering the macro-spine minimap, B3 magnifier,
/// frosted date rails, and S1 side preview cards.
final class ThreadMinimapSnapshot {
  ThreadMinimapSnapshot._({
    required this.totalPages,
    required this.estimatedPerPage,
    required this.estimatedTotalFloors,
    required this.totalVisualWeight,
    required this.slots,
    required this.allCachedEntries,
    required this.entryIndexByPostId,
    required this.dateMarkers,
    required this.hasAuthorFilter,
    required this.savedOnlyFilter,
    required this.videoOnlyFilter,
    required this.videoFocusFilter,
    required this.videoPostCount,
    required this.totalVideoCount,
    required this.lastReadProgress,
    required this.newRepliesProgress,
    required this.savedNotes,
    required this.uncachedBookmarks,
    required this.highlightColorFilter,
    required this.highlightsByPostId,
    required this.totalHighlightsCount,
    required this.highlightCountsByColor,
  });

  /// Computes the content-volume vertical weight of a cached floor.
  ///
  /// Short/medium replies stay compact so multi-page threads remain balanced,
  /// while genuinely long posts (> 320 chars, heavy quotes/code, or 3+ images)
  /// scale smoothly via sublinear growth (capped at `12.0`) so long-form OP
  /// essays or long replies occupy faithful proportional vertical space
  /// relative to short replies.
  static double computeFloorHeightWeight({
    required int? floor,
    required double textWeight,
    required int imageCount,
    int videoCount = 0,
    int plainTextLength = 0,
    int quoteTextLength = 0,
  }) {
    final effectiveChars = plainTextLength + (quoteTextLength * 0.65).round();
    final effectiveTextWeight = math.max(
      textWeight,
      (effectiveChars / 260.0).clamp(0.16, 1.0),
    );
    final longTextExtra = effectiveChars > 320
        ? (math.sqrt((effectiveChars - 320) / 140.0) * 1.15).clamp(0.0, 8.2)
        : 0.0;
    final extraImages = imageCount > 2
        ? ((imageCount - 2) * 0.35).clamp(0.0, 2.2)
        : 0.0;
    final videoExtra = videoCount > 0
        ? (0.95 + math.min(videoCount - 1, 3) * 0.45).clamp(0.0, 2.4)
        : 0.0;
    if (floor == 1) {
      return (2.35 + longTextExtra + extraImages + videoExtra).clamp(
        2.35,
        12.0,
      );
    }
    return (0.58 +
            effectiveTextWeight * 1.05 +
            (imageCount > 0 ? 0.85 : 0.0) +
            longTextExtra +
            extraImages +
            videoExtra)
        .clamp(0.58, 12.0);
  }

  /// Pure-offline helper returning recognized video/live badges on [content],
  /// optionally enriched via [peekResolvedVideo] (zero network requests).
  /// Cached non-video image notes (`ResolvedMediaKind.imageNote`) are excluded.
  static List<MinimapVideoBadge> extractVideoBadges(
    Content content, {
    ResolvedVideoMedia? Function(String sourceUrl)? peekResolvedVideo,
  }) {
    final badges = <MinimapVideoBadge>[];
    final seen = <String>{};
    void addShare(ProjectedVideoShare share) {
      if (!seen.add(share.cacheKey)) return;
      final resolved = peekResolvedVideo?.call(share.cacheKey);
      if (resolved?.kind == ResolvedMediaKind.imageNote) return;
      final isLive = resolved?.isLiveStream ?? share.isExplicitLive;
      final isLiveOffline = resolved?.kind == ResolvedMediaKind.liveOffline;
      final title = (resolved?.title?.trim().isNotEmpty ?? false)
          ? resolved!.title!.trim()
          : share.fallbackTitle?.trim();
      badges.add(
        MinimapVideoBadge(
          platformLabel: _shortPlatformLabel(share, resolved),
          isLive: isLive,
          isLiveOffline: isLiveOffline,
          title: (title != null && title.isNotEmpty) ? title : null,
          durationSeconds: resolved?.durationSeconds,
        ),
      );
    }

    for (var i = 0; i < content.blocks.length; i++) {
      final block = content.blocks[i];
      if (block is EmbedBlock) {
        if (block.kind != EmbedKind.video) continue;
        final proj = VideoShareRecognizer.projectEmbedBlock(
          block,
          blockIndex: i,
        );
        if (proj != null) {
          addShare(proj);
        } else if (seen.add(block.url)) {
          badges.add(
            MinimapVideoBadge(
              platformLabel: _embedPlatformLabel(block.platform),
              isLive: false,
              title: block.title?.trim().isNotEmpty == true
                  ? block.title!.trim()
                  : null,
            ),
          );
        }
      } else if (block is TextBlock) {
        final proj = VideoShareRecognizer.projectTextBlock(
          block,
          blockIndex: i,
        );
        if (proj != null) {
          for (final s in proj.shares) {
            addShare(s);
          }
        }
      }
    }
    return badges;
  }

  /// True when [content] contains at least one recognized playable video/live
  /// share (offline detection, excluding cached photo notes).
  static bool postHasVideos(
    Content content, {
    ResolvedVideoMedia? Function(String sourceUrl)? peekResolvedVideo,
  }) => extractVideoBadges(
    content,
    peekResolvedVideo: peekResolvedVideo,
  ).isNotEmpty;

  static String _shortPlatformLabel(
    ProjectedVideoShare share,
    ResolvedVideoMedia? resolved,
  ) {
    if (resolved != null) {
      return switch (resolved.platform) {
        ResolvedVideoPlatform.bilibili => 'B站',
        ResolvedVideoPlatform.douyin => '抖音',
        ResolvedVideoPlatform.xiaohongshu => '小红书',
        ResolvedVideoPlatform.directVideo => '视频',
      };
    }
    return switch (share.share.kind) {
      VideoShareKind.bilibiliVideo ||
      VideoShareKind.bilibiliShort ||
      VideoShareKind.bilibiliLive => 'B站',
      VideoShareKind.douyinVideo ||
      VideoShareKind.douyinShort ||
      VideoShareKind.douyinLive => '抖音',
      VideoShareKind.xiaohongshuNote || VideoShareKind.xiaohongshuLive => '小红书',
    };
  }

  static String _embedPlatformLabel(VideoPlatform? platform) =>
      switch (platform) {
        VideoPlatform.bilibili => 'B站',
        VideoPlatform.douyin => '抖音',
        VideoPlatform.youtube => 'YouTube',
        VideoPlatform.directVideo || null => '视频',
      };

  /// Highlight-independent analysis of one floor. The most expensive part of
  /// a snapshot, so [MinimapAnalysisCache] memoizes it per [Post] instance.
  static _PreparedPostMetrics _preparePost(
    Post post,
    ResolvedVideoMedia? Function(String sourceUrl)? peekResolvedVideo,
  ) {
    final videoBadges = extractVideoBadges(
      post.content,
      peekResolvedVideo: peekResolvedVideo,
    );
    final videoCount = videoBadges.length;
    final plain = _normalizePlainText(
      post.content,
      peekResolvedVideo: peekResolvedVideo,
    );
    final quoteChars = _quotePlainTextLength(post.content);
    final excerpt = plain.length <= 160 ? plain : '${plain.substring(0, 160)}…';
    final textWeight = (plain.length / 260.0).clamp(0.16, 1.0);
    final imageCount = post.content.collectImages().length;
    return _PreparedPostMetrics(
      post: post,
      plainText: plain,
      excerpt: excerpt,
      quoteHeader: _extractQuoteLead(post.content),
      textWeight: textWeight,
      imageCount: imageCount,
      videoCount: videoCount,
      hasLiveVideo: videoBadges.any((v) => v.isLive),
      videoBadges: List<MinimapVideoBadge>.unmodifiable(videoBadges),
      heightWeight: computeFloorHeightWeight(
        floor: post.floor,
        textWeight: textWeight,
        imageCount: imageCount,
        videoCount: videoCount,
        plainTextLength: plain.length,
        quoteTextLength: quoteChars,
      ),
    );
  }

  factory ThreadMinimapSnapshot.build({
    required int totalPages,
    required Map<int, List<Post>> cachedPages,
    required String? opAuthorId,
    String? filterAuthorId,
    bool savedOnlyFilter = false,
    bool videoOnlyFilter = false,
    bool videoFocusFilter = false,
    StoredSummary? summary,
    int? knownReplyCount,
    String? lastReadPostId,
    String? newRepliesStartPostId,
    List<LocalPostNote> savedNotes = const <LocalPostNote>[],
    List<LocalPostHighlight> highlights = const <LocalPostHighlight>[],
    HighlightColor? highlightColorFilter,
    ResolvedVideoMedia? Function(String sourceUrl)? peekResolvedVideo,
    MinimapAnalysisCache? analysisCache,
    DateTime? now,
  }) {
    final safeTotalPages = math.max(1, totalPages);
    final referenceNow = (now ?? DateTime.now()).toLocal();
    final citedPostIds = extractCitedPostIds(summary);
    final savedByPostId = <String, LocalPostNote>{
      for (final n in savedNotes) n.postId: n,
    };
    final highlightsByPostId = <String, List<LocalPostHighlight>>{};
    final highlightCountsByColor = <HighlightColor, int>{
      for (final c in HighlightColor.values) c: 0,
    };
    for (final hl in highlights) {
      highlightsByPostId
          .putIfAbsent(hl.postId, () => <LocalPostHighlight>[])
          .add(hl);
      highlightCountsByColor[hl.color] =
          (highlightCountsByColor[hl.color] ?? 0) + 1;
    }
    final estimatedPerPage = inferPerPage(
      cachedPages: cachedPages,
      totalPages: safeTotalPages,
    );
    final knownLastFloor = _inferTotalFloors(
      cachedPages: cachedPages,
      totalPages: safeTotalPages,
      estimatedPerPage: estimatedPerPage,
      knownReplyCount: knownReplyCount,
    );

    // Precompute content-volume weights for every cached floor and estimated
    // floor counts (`× 1.0` unit weight) for uncached pages so the track height
    // and per-floor spans match real editorial reading volume.
    final fallbackPerPage = math.max(1, estimatedPerPage ?? 50);
    final preparedByPage = <int, List<_PreparedPostMetrics>>{};
    final pageWeights = List<double>.filled(safeTotalPages, 0);
    var totalVisualWeight = 0.0;

    for (var page = 1; page <= safeTotalPages; page++) {
      final rawPosts = cachedPages[page];
      final livePosts = rawPosts == null
          ? const <Post>[]
          : rawPosts.where((p) => !p.isDeleted).toList(growable: false);

      if (livePosts.isNotEmpty) {
        final metrics = <_PreparedPostMetrics>[];
        var pageWeight = 0.0;
        for (final post in livePosts) {
          final prepared =
              analysisCache?._metricsFor(post, peekResolvedVideo) ??
              _preparePost(post, peekResolvedVideo);
          metrics.add(prepared);
          pageWeight += prepared.heightWeight;
        }
        preparedByPage[page] = metrics;
        pageWeights[page - 1] = pageWeight;
        totalVisualWeight += pageWeight;
      } else {
        preparedByPage[page] = const <_PreparedPostMetrics>[];
        double estimatedFloors;
        if (page == safeTotalPages && knownLastFloor != null) {
          final precedingFloors = (safeTotalPages - 1) * fallbackPerPage;
          final remaining = knownLastFloor - precedingFloors;
          estimatedFloors = remaining > 0
              ? remaining.clamp(1, fallbackPerPage).toDouble()
              : fallbackPerPage.toDouble();
        } else {
          estimatedFloors = fallbackPerPage.toDouble();
        }
        final pageWeight = estimatedFloors * 1.0;
        pageWeights[page - 1] = pageWeight;
        totalVisualWeight += pageWeight;
      }
    }
    if (totalVisualWeight <= 0) totalVisualWeight = safeTotalPages.toDouble();

    final slots = <MinimapPageSlot>[];
    final allEntries = <MinimapPostEntry>[];
    final entryIndexByPostId = <String, int>{};
    double? lastReadProgress;
    double? newRepliesProgress;
    var accumWeight = 0.0;

    for (var page = 1; page <= safeTotalPages; page++) {
      final startP = accumWeight / totalVisualWeight;
      final pageWeight = pageWeights[page - 1];
      accumWeight += pageWeight;
      final endP = page == safeTotalPages
          ? 1.0
          : accumWeight / totalVisualWeight;
      final preparedPosts = preparedByPage[page]!;

      final pageEntries = <MinimapPostEntry>[];
      if (preparedPosts.isNotEmpty) {
        final count = preparedPosts.length;
        final safePageWeight = math.max(1e-6, pageWeight);
        final pageSpan = endP - startP;
        var localAccum = 0.0;

        for (var i = 0; i < count; i++) {
          final item = preparedPosts[i];
          final post = item.post;
          final entryStart = startP + (localAccum / safePageWeight) * pageSpan;
          localAccum += item.heightWeight;
          final entryEnd = i == count - 1
              ? endP
              : startP + (localAccum / safePageWeight) * pageSpan;
          final progress = (entryStart + entryEnd) * 0.5;

          final isOp =
              post.floor == 1 ||
              (opAuthorId != null &&
                  opAuthorId.isNotEmpty &&
                  post.authorId == opAuthorId);
          final isCited = citedPostIds.contains(post.id);
          final savedNote = savedByPostId[post.id];
          final postHighlights =
              highlightsByPostId[post.id] ?? const <LocalPostHighlight>[];
          final postColors = <HighlightColor>[
            for (final c in HighlightColor.values)
              if (postHighlights.any((h) => h.color == c)) c,
          ];
          final isBookmarked = savedNote != null || postHighlights.isNotEmpty;
          final matchesBaseFilter = savedOnlyFilter
              ? isBookmarked
              : videoOnlyFilter
              ? item.videoCount > 0
              : (filterAuthorId == null || post.authorId == filterAuthorId);
          final matchesColorFilter =
              highlightColorFilter == null ||
              postColors.contains(highlightColorFilter);
          final matchesVideoFocus = !videoFocusFilter || item.videoCount > 0;
          final matchesFilter =
              matchesBaseFilter && matchesColorFilter && matchesVideoFocus;
          final isLastRead =
              lastReadPostId != null && post.id == lastReadPostId;
          final isNewStart =
              newRepliesStartPostId != null && post.id == newRepliesStartPostId;
          if (isLastRead) lastReadProgress = progress;
          if (isNewStart) newRepliesProgress = progress;

          final localTime = post.postedAt.millisecondsSinceEpoch > 0
              ? post.postedAt.toLocal()
              : DateTime.fromMillisecondsSinceEpoch(0);
          final dayKey = localTime.millisecondsSinceEpoch > 0
              ? _dayKey(localTime)
              : '';

          final trimmedNote = savedNote?.noteText.trim() ?? '';
          final notePreview = trimmedNote.isEmpty
              ? null
              : (trimmedNote.length <= 90
                    ? trimmedNote
                    : '${trimmedNote.substring(0, 90)}…');

          final paraColors = _mapParagraphHighlightColors(
            post.content,
            postHighlights,
          );
          final segments =
              analysisCache?.segmentsFor(
                post,
                postHighlights,
                peekResolvedVideo,
              ) ??
              List<MinimapContentSegment>.unmodifiable(
                _extractContentSegments(
                  post.content,
                  postHighlights,
                  peekResolvedVideo: peekResolvedVideo,
                ),
              );
          final hlPreviews =
              <({HighlightColor color, String excerpt, String? note})>[
                for (final hl in postHighlights.take(2))
                  (
                    color: hl.color,
                    excerpt: _clipHighlightText(hl.exactText, 64),
                    note: hl.hasNote
                        ? _clipHighlightText(hl.noteText, 72)
                        : null,
                  ),
              ];
          final hlNoteCount = postHighlights.where((h) => h.hasNote).length;

          final entry = MinimapPostEntry(
            post: post,
            page: page,
            indexInPage: i,
            pagePostCount: count,
            heightWeight: item.heightWeight,
            startProgress: entryStart,
            endProgress: entryEnd,
            globalProgress: progress,
            plainText: item.plainText,
            excerpt: item.excerpt,
            quoteHeader: item.quoteHeader,
            textWeight: item.textWeight,
            imageCount: item.imageCount,
            videoCount: item.videoCount,
            hasLiveVideo: item.hasLiveVideo,
            videoBadges: item.videoBadges,
            isOp: isOp,
            isAiCited: isCited,
            matchesFilter: matchesFilter,
            isLastReadAnchor: isLastRead,
            isNewRepliesStart: isNewStart,
            localPostedAt: localTime,
            dayKey: dayKey,
            segments: segments,
            isBookmarked: isBookmarked,
            explicitBookmark: savedNote?.explicitBookmark ?? false,
            hasNote: savedNote?.hasNote ?? false,
            notePreview: notePreview,
            highlightColors: List<HighlightColor>.unmodifiable(postColors),
            paragraphHighlightColors: Map<int, HighlightColor>.unmodifiable(
              paraColors,
            ),
            highlightPreviews: hlPreviews,
            totalHighlightCount: postHighlights.length,
            highlightNoteCount: hlNoteCount,
          );
          entryIndexByPostId[post.id] = allEntries.length;
          allEntries.add(entry);
          pageEntries.add(entry);
        }
      }

      ({int start, int end})? range;
      if (preparedPosts.isNotEmpty &&
          preparedPosts.first.post.floor != null &&
          preparedPosts.last.post.floor != null) {
        range = (
          start: preparedPosts.first.post.floor!,
          end: preparedPosts.last.post.floor!,
        );
      } else if (estimatedPerPage != null && estimatedPerPage > 0) {
        final s = (page - 1) * estimatedPerPage + 1;
        final rawEnd = page * estimatedPerPage;
        final e = knownLastFloor != null
            ? math.min(rawEnd, math.max(s, knownLastFloor))
            : rawEnd;
        if (knownLastFloor == null || s <= knownLastFloor) {
          range = (start: s, end: e);
        }
      }

      final slotUncached = <MinimapUncachedBookmarkPin>[];
      if (preparedPosts.isEmpty && savedNotes.isNotEmpty) {
        final perPage = math.max(1, estimatedPerPage ?? fallbackPerPage);
        for (final note in savedNotes) {
          if (entryIndexByPostId.containsKey(note.postId)) continue;
          final inferredPage = note.page != null && note.page! >= 1
              ? note.page!.clamp(1, safeTotalPages)
              : (note.floor != null && note.floor! >= 1
                    ? (((note.floor! - 1) ~/ perPage) + 1).clamp(
                        1,
                        safeTotalPages,
                      )
                    : null);
          if (inferredPage != page) continue;
          double localFrac = 0.5;
          if (note.floor != null && range != null && range.end >= range.start) {
            final span = math.max(1, range.end - range.start);
            localFrac = ((note.floor! - range.start) / span)
                .clamp(0.06, 0.94)
                .toDouble();
          }
          final pinProgress = startP + (endP - startP) * localFrac;
          final pinHighlights =
              highlightsByPostId[note.postId] ?? const <LocalPostHighlight>[];
          final pinColors = <HighlightColor>[
            for (final c in HighlightColor.values)
              if (pinHighlights.any((h) => h.color == c)) c,
          ];
          final pinPreviews =
              <({HighlightColor color, String excerpt, String? note})>[
                for (final hl in pinHighlights.take(2))
                  (
                    color: hl.color,
                    excerpt: _clipHighlightText(hl.exactText, 64),
                    note: hl.hasNote
                        ? _clipHighlightText(hl.noteText, 72)
                        : null,
                  ),
              ];
          slotUncached.add(
            MinimapUncachedBookmarkPin(
              note: note,
              page: page,
              progress: pinProgress,
              highlightColors: List<HighlightColor>.unmodifiable(pinColors),
              highlightPreviews: pinPreviews,
              totalHighlightCount: pinHighlights.length,
              highlightNoteCount: pinHighlights.where((h) => h.hasNote).length,
              matchesColorFilter:
                  highlightColorFilter == null ||
                  pinColors.contains(highlightColorFilter),
            ),
          );
        }
        slotUncached.sort((a, b) => a.progress.compareTo(b.progress));
      }

      slots.add(
        MinimapPageSlot(
          page: page,
          startProgress: startP,
          endProgress: endP,
          posts: List<MinimapPostEntry>.unmodifiable(pageEntries),
          estimatedFloorRange: range,
          uncachedBookmarks: List<MinimapUncachedBookmarkPin>.unmodifiable(
            slotUncached,
          ),
        ),
      );
    }

    final allUncachedBookmarks = <MinimapUncachedBookmarkPin>[
      for (final slot in slots) ...slot.uncachedBookmarks,
    ];
    final sortedSavedNotes = List<LocalPostNote>.of(savedNotes)
      ..sort((a, b) {
        final fa = a.floor ?? 1 << 20;
        final fb = b.floor ?? 1 << 20;
        if (fa != fb) return fa.compareTo(fb);
        return a.savedAt.compareTo(b.savedAt);
      });

    final dateMarkers = _buildMacroDateMarkers(slots: slots, now: referenceNow);
    var videoPostCount = 0;
    var totalVideoCount = 0;
    for (final e in allEntries) {
      if (e.videoCount > 0) {
        videoPostCount++;
        totalVideoCount += e.videoCount;
      }
    }

    return ThreadMinimapSnapshot._(
      totalPages: safeTotalPages,
      estimatedPerPage: estimatedPerPage,
      estimatedTotalFloors: knownLastFloor,
      totalVisualWeight: totalVisualWeight,
      slots: List<MinimapPageSlot>.unmodifiable(slots),
      allCachedEntries: List<MinimapPostEntry>.unmodifiable(allEntries),
      entryIndexByPostId: Map<String, int>.unmodifiable(entryIndexByPostId),
      dateMarkers: List<MinimapDateMarker>.unmodifiable(dateMarkers),
      hasAuthorFilter:
          filterAuthorId != null ||
          savedOnlyFilter ||
          videoOnlyFilter ||
          videoFocusFilter ||
          highlightColorFilter != null,
      savedOnlyFilter: savedOnlyFilter,
      videoOnlyFilter: videoOnlyFilter,
      videoFocusFilter: videoFocusFilter,
      videoPostCount: videoPostCount,
      totalVideoCount: totalVideoCount,
      highlightColorFilter: highlightColorFilter,
      highlightsByPostId: Map<String, List<LocalPostHighlight>>.unmodifiable({
        for (final e in highlightsByPostId.entries)
          e.key: List<LocalPostHighlight>.unmodifiable(e.value),
      }),
      totalHighlightsCount: highlights.length,
      highlightCountsByColor: Map<HighlightColor, int>.unmodifiable(
        highlightCountsByColor,
      ),
      lastReadProgress: lastReadProgress,
      newRepliesProgress: newRepliesProgress,
      savedNotes: List<LocalPostNote>.unmodifiable(sortedSavedNotes),
      uncachedBookmarks: List<MinimapUncachedBookmarkPin>.unmodifiable(
        allUncachedBookmarks,
      ),
    );
  }

  final int totalPages;
  final int? estimatedPerPage;
  final int? estimatedTotalFloors;

  /// Sum of all cached floors' `heightWeight` plus estimated weights of uncached
  /// pages (`estimatedFloors * 1.0`). Single source of truth for dock height.
  final double totalVisualWeight;
  final List<MinimapPageSlot> slots;
  final List<MinimapPostEntry> allCachedEntries;
  final Map<String, int> entryIndexByPostId;
  final List<MinimapDateMarker> dateMarkers;
  final bool hasAuthorFilter;
  final bool savedOnlyFilter;
  final bool videoOnlyFilter;
  final bool videoFocusFilter;
  final int videoPostCount;
  final int totalVideoCount;
  final double? lastReadProgress;
  final double? newRepliesProgress;

  /// All local snapshots saved for this thread (both cached & uncached pages),
  /// sorted by floor ascending.
  final List<LocalPostNote> savedNotes;

  /// Saved snapshots located in uncached page slots, positioned by interpolated
  /// track progress.
  final List<MinimapUncachedBookmarkPin> uncachedBookmarks;
  final HighlightColor? highlightColorFilter;
  final Map<String, List<LocalPostHighlight>> highlightsByPostId;
  final int totalHighlightsCount;
  final Map<HighlightColor, int> highlightCountsByColor;
  int get savedCount => savedNotes.length;

  bool get isSinglePage => totalPages <= 1;

  int get totalFloorsLabelCount =>
      estimatedTotalFloors ?? allCachedEntries.length;

  /// Resolves a normalized track progress `[0.0, 1.0]` into a page & optional post
  /// via binary search over weighted page slots and weighted per-floor spans.
  MinimapPointerTarget resolveProgress(double progress) {
    final p = progress.clamp(0.0, 1.0);
    // Binary search over proportional slot boundaries (`startProgress..endProgress`).
    var lo = 0;
    var hi = slots.length - 1;
    var slotIdx = hi;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final s = slots[mid];
      if (p < s.startProgress) {
        hi = mid - 1;
      } else if (p >= s.endProgress && mid < slots.length - 1) {
        lo = mid + 1;
      } else {
        slotIdx = mid;
        break;
      }
    }
    final slot = slots[slotIdx];
    final page = slot.page;
    if (!slot.isCached) {
      MinimapUncachedBookmarkPin? hitPin;
      if (slot.uncachedBookmarks.isNotEmpty) {
        final slotSpan = math.max(0.008, slot.endProgress - slot.startProgress);
        final hitTolerance = math.max(0.018, math.min(0.06, slotSpan * 0.28));
        var bestDist = double.infinity;
        for (final pin in slot.uncachedBookmarks) {
          final dist = (pin.progress - p).abs();
          if (dist <= hitTolerance && dist < bestDist) {
            bestDist = dist;
            hitPin = pin;
          }
        }
      }
      return MinimapPointerTarget(
        progress: p,
        page: page,
        slot: slot,
        uncachedBookmark: hitPin,
      );
    }

    // Binary search over weighted per-floor `[startProgress, endProgress]`.
    var pLo = 0;
    var pHi = slot.posts.length - 1;
    var idx = pHi;
    while (pLo <= pHi) {
      final mid = (pLo + pHi) >> 1;
      final e = slot.posts[mid];
      if (p < e.startProgress) {
        pHi = mid - 1;
      } else if (p >= e.endProgress && mid < slot.posts.length - 1) {
        pLo = mid + 1;
      } else {
        idx = mid;
        break;
      }
    }
    final entry = slot.posts[idx];
    final span = entry.endProgress - entry.startProgress;
    final withinFraction = span <= 1e-6
        ? 0.0
        : ((p - entry.startProgress) / span).clamp(0.0, 1.0).toDouble();
    return MinimapPointerTarget(
      progress: p,
      page: page,
      slot: slot,
      post: entry,
      indexInPage: idx,
      withinPostFraction: withinFraction,
    );
  }

  /// Returns the exact `[start, end]` vertical progress band on the minimap
  /// occupied by [postId], or `null` if the post is not present in this snapshot.
  ({double start, double end})? postProgressRange(String postId) {
    final idx = entryIndexByPostId[postId];
    if (idx == null) return null;
    final entry = allCachedEntries[idx];
    return (start: entry.startProgress, end: entry.endProgress);
  }

  /// Resolves the target for a given floor offset from a slow-mode anchor.
  ///
  /// When the anchor is inside a cached page, steps cleanly through consecutive
  /// cached entries and crosses smoothly into adjacent uncached pages if the
  /// user drags past a cached boundary.
  MinimapPointerTarget resolveSlowStep({
    required double anchorProgress,
    required double deltaY,
    required double trackHeight,
  }) {
    final anchorTarget = resolveProgress(anchorProgress);
    final safeHeight = math.max(120.0, trackHeight);

    // When anchored inside a tall/long post (e.g. single-floor essay or a
    // 2–3 floor thread with long posts), let slow-mode scrub smoothly through
    // the post's internal paragraphs before crossing into adjacent floors.
    if (anchorTarget.post != null &&
        (allCachedEntries.length <= 1 ||
            anchorTarget.supportsWithinPostPositioning)) {
      final entry = anchorTarget.post!;
      final span = entry.endProgress - entry.startProgress;
      if (span >= 0.22 || allCachedEntries.length <= 1) {
        final dampedProgress = (anchorProgress + (deltaY * 0.32) / safeHeight)
            .clamp(0.0, 1.0);
        return resolveProgress(dampedProgress);
      }
    }

    final pxPerFloor = isSinglePage ? 10.0 : 6.0;
    final floorDelta = (deltaY / pxPerFloor).round();

    if (anchorTarget.post != null) {
      final anchorGlobalIdx = entryIndexByPostId[anchorTarget.post!.post.id];
      if (anchorGlobalIdx != null) {
        final desiredIdx = anchorGlobalIdx + floorDelta;
        if (desiredIdx >= 0 && desiredIdx < allCachedEntries.length) {
          final candidate = allCachedEntries[desiredIdx];
          // Check whether there is an uncached page gap between anchor and candidate.
          final minP = math.min(anchorTarget.page, candidate.page);
          final maxP = math.max(anchorTarget.page, candidate.page);
          var hasGap = false;
          for (var p = minP; p <= maxP; p++) {
            if (!slots[p - 1].isCached) {
              hasGap = true;
              break;
            }
          }
          if (!hasGap) {
            final slot = slots[candidate.page - 1];
            return MinimapPointerTarget(
              progress: candidate.globalProgress,
              page: candidate.page,
              slot: slot,
              post: candidate,
              indexInPage: candidate.indexInPage,
            );
          }
        }
      }
    }

    // Fallback (uncached page or crossing a cache gap): damped ~0.18x scale.
    final dampedProgress = (anchorProgress + (deltaY * 0.18) / safeHeight)
        .clamp(0.0, 1.0);
    return resolveProgress(dampedProgress);
  }

  /// Returns up to 5 adjacent entries centered around [target] for the fast-mode
  /// multi-floor preview card.
  ({List<MinimapPostEntry> entries, int focusedIndex}) fastPreviewWindow(
    MinimapPointerTarget target, {
    int windowSize = 5,
  }) {
    final focused = target.post;
    if (focused == null) {
      return (entries: const <MinimapPostEntry>[], focusedIndex: -1);
    }
    final globalIdx = entryIndexByPostId[focused.post.id];
    if (globalIdx == null) {
      return (entries: <MinimapPostEntry>[focused], focusedIndex: 0);
    }
    final contiguous = _contiguousEntriesAround(globalIdx);
    final localFocus = globalIdx - contiguous.start;
    final half = windowSize ~/ 2;
    var sliceStart = localFocus - half;
    var sliceEnd = sliceStart + windowSize;
    if (sliceStart < 0) {
      sliceEnd = math.min(contiguous.length, sliceEnd - sliceStart);
      sliceStart = 0;
    }
    if (sliceEnd > contiguous.length) {
      sliceStart = math.max(0, sliceStart - (sliceEnd - contiguous.length));
      sliceEnd = contiguous.length;
    }
    final entries = allCachedEntries.sublist(
      contiguous.start + sliceStart,
      contiguous.start + sliceEnd,
    );
    return (entries: entries, focusedIndex: localFocus - sliceStart);
  }

  /// Builds the B3 inline magnifier window centered on [target].
  ///
  /// When the focused floor is already tall on the main minimap (e.g. a
  /// single-floor essay or a 2–3 floor thread with long posts whose segment
  /// structure spans >= 2 blocks) and [bodyHeight] gives it >= 44px, switches
  /// seamlessly to within-post segment magnification so the loupe zooms into
  /// paragraphs instead of shrinking a single tall floor.
  MinimapLensSlice? buildLensSlice(
    MinimapPointerTarget target, {
    required int maxRows,
    double? bodyHeight,
    DateTime? now,
  }) {
    final safeMaxRows = math.max(1, maxRows);
    final focused = target.post;
    if (focused == null) return null;
    final globalIdx = entryIndexByPostId[focused.post.id];
    if (globalIdx == null) return null;

    final focusedSpan = focused.endProgress - focused.startProgress;
    final focusedRowPx = bodyHeight != null
        ? focusedSpan * bodyHeight
        : (allCachedEntries.length <= 1 ? 120.0 : 0.0);
    final preferSegmentLens =
        focused.segments.length >= 2 &&
        (allCachedEntries.length <= 1 ||
            (target.supportsWithinPostPositioning && focusedRowPx >= 44.0));
    if (preferSegmentLens) {
      return _buildSegmentLensSlice(
        focused,
        withinFraction: target.withinPostFraction,
        maxRows: safeMaxRows,
      );
    }

    final contiguous = _contiguousEntriesAround(globalIdx);
    final localFocus = globalIdx - contiguous.start;
    final half = safeMaxRows ~/ 2;
    var sliceStart = localFocus - half;
    var sliceEnd = sliceStart + safeMaxRows;
    if (sliceStart < 0) {
      sliceEnd = math.min(contiguous.length, sliceEnd - sliceStart);
      sliceStart = 0;
    }
    if (sliceEnd > contiguous.length) {
      sliceStart = math.max(0, sliceStart - (sliceEnd - contiguous.length));
      sliceEnd = contiguous.length;
    }

    final entries = allCachedEntries.sublist(
      contiguous.start + sliceStart,
      contiguous.start + sliceEnd,
    );
    if (entries.isEmpty) return null;
    // while keeping short one-line replies roomy and readable inside the lens.
    final softWeights = List<double>.filled(entries.length, 0);
    var totalSoftWeight = 0.0;
    for (var i = 0; i < entries.length; i++) {
      final w = 0.55 + 0.45 * entries[i].heightWeight;
      softWeights[i] = w;
      totalSoftWeight += w;
    }
    if (totalSoftWeight <= 0) totalSoftWeight = entries.length.toDouble();
    final rowStarts = List<double>.filled(entries.length, 0);
    final rowEnds = List<double>.filled(entries.length, 0);
    var accumSoft = 0.0;
    for (var i = 0; i < entries.length; i++) {
      rowStarts[i] = accumSoft / totalSoftWeight;
      accumSoft += softWeights[i];
      rowEnds[i] = i == entries.length - 1 ? 1.0 : accumSoft / totalSoftWeight;
    }

    final referenceNow = (now ?? DateTime.now()).toLocal();
    final ticks = <MinimapLensTimeTick>[];
    final daySeparators = <int>{};

    String? prevDay;
    int? prevBucket;
    var lastTickRow = -99;

    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      if (entry.dayKey.isEmpty) continue;
      final bucket = entry.localPostedAt.hour ~/ 3;
      final isFirstValid = prevDay == null;
      final dayChanged = !isFirstValid && entry.dayKey != prevDay;

      if (dayChanged) {
        daySeparators.add(i);
      }

      if (isFirstValid || dayChanged) {
        ticks.add(
          MinimapLensTimeTick(
            rowIndex: i,
            label: formatCompactDate(entry.localPostedAt, referenceNow),
            isDayBoundary: true,
          ),
        );
        lastTickRow = i;
      } else if (bucket != prevBucket && (i - lastTickRow) >= 2) {
        final hour = bucket * 3;
        ticks.add(
          MinimapLensTimeTick(
            rowIndex: i,
            label: '${hour.toString().padLeft(2, '0')}:00',
            isDayBoundary: false,
          ),
        );
        lastTickRow = i;
      }

      prevDay = entry.dayKey;
      prevBucket = bucket;
    }

    final startProgress = entries.first.startProgress.clamp(0.0, 1.0);
    final endProgress = math
        .min(1.0, math.max(startProgress + 0.005, entries.last.endProgress))
        .toDouble();

    return MinimapLensSlice(
      entries: List<MinimapPostEntry>.unmodifiable(entries),
      rowStarts: List<double>.unmodifiable(rowStarts),
      rowEnds: List<double>.unmodifiable(rowEnds),
      focusedIndex: localFocus - sliceStart,
      startProgress: startProgress,
      endProgress: endProgress,
      ticks: List<MinimapLensTimeTick>.unmodifiable(ticks),
      daySeparatorIndices: Set<int>.unmodifiable(daySeparators),
    );
  }

  MinimapLensSlice _buildSegmentLensSlice(
    MinimapPostEntry entry, {
    required double withinFraction,
    required int maxRows,
  }) {
    final segs = entry.segments;
    final f = withinFraction.clamp(0.0, 1.0);
    var focusIdx = segs.length - 1;
    for (var i = 0; i < segs.length; i++) {
      if (f <= segs[i].endFraction) {
        focusIdx = i;
        break;
      }
    }
    final half = maxRows ~/ 2;
    var sliceStart = focusIdx - half;
    var sliceEnd = sliceStart + maxRows;
    if (sliceStart < 0) {
      sliceEnd = math.min(segs.length, sliceEnd - sliceStart);
      sliceStart = 0;
    }
    if (sliceEnd > segs.length) {
      sliceStart = math.max(0, sliceStart - (sliceEnd - segs.length));
      sliceEnd = segs.length;
    }
    final windowSegs = segs.sublist(sliceStart, sliceEnd);
    final softWeights = List<double>.filled(windowSegs.length, 0);
    var totalSoft = 0.0;
    for (var i = 0; i < windowSegs.length; i++) {
      final w = 0.65 + 0.35 * windowSegs[i].lineUnits.clamp(1, 6);
      softWeights[i] = w;
      totalSoft += w;
    }
    if (totalSoft <= 0) totalSoft = windowSegs.length.toDouble();
    final rowStarts = List<double>.filled(windowSegs.length, 0);
    final rowEnds = List<double>.filled(windowSegs.length, 0);
    var accum = 0.0;
    for (var i = 0; i < windowSegs.length; i++) {
      rowStarts[i] = accum / totalSoft;
      accum += softWeights[i];
      rowEnds[i] = i == windowSegs.length - 1 ? 1.0 : accum / totalSoft;
    }

    final ticks = <MinimapLensTimeTick>[];
    var lastTickRow = -99;
    for (var i = 0; i < windowSegs.length; i++) {
      final isEdge = i == 0 || i == windowSegs.length - 1;
      final isFocus = i == focusIdx - sliceStart;
      if (isEdge || isFocus || (i - lastTickRow) >= 2) {
        final midFrac =
            (windowSegs[i].startFraction + windowSegs[i].endFraction) * 0.5;
        final pct = (midFrac * 100).round().clamp(0, 100);
        ticks.add(
          MinimapLensTimeTick(
            rowIndex: i,
            label: '$pct%',
            isDayBoundary: isFocus,
          ),
        );
        lastTickRow = i;
      }
    }

    final postSpan = entry.endProgress - entry.startProgress;
    final startProgress =
        (entry.startProgress + windowSegs.first.startFraction * postSpan)
            .clamp(0.0, 1.0)
            .toDouble();
    final endProgress = math
        .min(
          1.0,
          math.max(
            startProgress + 0.005,
            entry.startProgress + windowSegs.last.endFraction * postSpan,
          ),
        )
        .toDouble();

    return MinimapLensSlice(
      entries: const <MinimapPostEntry>[],
      segments: List<MinimapContentSegment>.unmodifiable(windowSegs),
      segmentHostEntry: entry,
      rowStarts: List<double>.unmodifiable(rowStarts),
      rowEnds: List<double>.unmodifiable(rowEnds),
      focusedIndex: focusIdx - sliceStart,
      startProgress: startProgress,
      endProgress: endProgress,
      ticks: List<MinimapLensTimeTick>.unmodifiable(ticks),
      daySeparatorIndices: const <int>{},
    );
  }

  /// Filters macro-spine date markers by [minSpacingPx] so labels never collide.
  List<({MinimapDateMarker marker, double y})> layoutMacroDateMarkers({
    required double trackHeight,
    double minSpacingPx = 24,
  }) {
    if (dateMarkers.isEmpty || trackHeight <= 0) {
      return const <({MinimapDateMarker marker, double y})>[];
    }
    final laidOut = <({MinimapDateMarker marker, double y})>[];
    var lastY = -minSpacingPx * 2;
    for (final marker in dateMarkers) {
      final y = (marker.progress * trackHeight)
          .clamp(10.0, math.max<double>(10.0, trackHeight - 10.0))
          .toDouble();
      if (y - lastY < minSpacingPx) continue;
      laidOut.add((marker: marker, y: y));
      lastY = y;
    }
    return laidOut;
  }

  ({int start, int length}) _contiguousEntriesAround(int globalIdx) {
    final centerPage = allCachedEntries[globalIdx].page;
    var minPage = centerPage;
    while (minPage > 1 && slots[minPage - 2].isCached) {
      minPage--;
    }
    var maxPage = centerPage;
    while (maxPage < totalPages && slots[maxPage].isCached) {
      maxPage++;
    }
    var start = globalIdx;
    while (start > 0 && allCachedEntries[start - 1].page >= minPage) {
      start--;
    }
    var end = globalIdx + 1;
    while (end < allCachedEntries.length &&
        allCachedEntries[end].page <= maxPage) {
      end++;
    }
    return (start: start, length: end - start);
  }

  /// Extracts all post IDs cited by [summary] (both `citations` and `[n]` tags).
  static Set<String> extractCitedPostIds(StoredSummary? summary) {
    if (summary == null) return const <String>{};
    final result = <String>{};
    for (final citation in summary.citations) {
      if (citation.kind == AiCitationKind.floor &&
          citation.postId != null &&
          citation.postId!.isNotEmpty) {
        result.add(citation.postId!);
      }
    }
    final regex = RegExp(r'\[(\d+)\]');
    for (final match in regex.allMatches(summary.summaryMd)) {
      final seq = int.tryParse(match.group(1) ?? '');
      if (seq != null) {
        final pid = summary.postIdsBySequence[seq];
        if (pid != null && pid.isNotEmpty) {
          result.add(pid);
        }
      }
    }
    return result;
  }

  /// Infers floors per page from observed page boundaries without inventing
  /// counts when evidence is insufficient.
  static int? inferPerPage({
    required Map<int, List<Post>> cachedPages,
    required int totalPages,
  }) {
    for (final entry in cachedPages.entries) {
      final start = entry.value.firstOrNull?.floor;
      if (entry.key > 1 &&
          start != null &&
          start > 1 &&
          (start - 1) % (entry.key - 1) == 0) {
        return (start - 1) ~/ (entry.key - 1);
      }
      if (entry.key == 1 && start == 1 && totalPages > 1) {
        final lastFloor = entry.value.lastOrNull?.floor;
        if (lastFloor != null && lastFloor > 0) return lastFloor;
      }
    }
    for (final entry in cachedPages.entries) {
      if (entry.key < totalPages && entry.value.isNotEmpty) {
        return entry.value.length;
      }
    }
    return cachedPages.values.firstOrNull?.length;
  }

  static int? _inferTotalFloors({
    required Map<int, List<Post>> cachedPages,
    required int totalPages,
    required int? estimatedPerPage,
    required int? knownReplyCount,
  }) {
    final lastPageLastFloor = cachedPages[totalPages]?.lastOrNull?.floor;
    if (lastPageLastFloor != null && lastPageLastFloor > 0) {
      return lastPageLastFloor;
    }
    if (knownReplyCount != null && knownReplyCount >= 0) {
      return knownReplyCount + 1;
    }
    if (totalPages == 1 && cachedPages[1] != null) {
      return cachedPages[1]!.lastOrNull?.floor ?? cachedPages[1]!.length;
    }
    if (estimatedPerPage != null && estimatedPerPage > 0) {
      return totalPages * estimatedPerPage;
    }
    return null;
  }

  static List<MinimapDateMarker> _buildMacroDateMarkers({
    required List<MinimapPageSlot> slots,
    required DateTime now,
  }) {
    final markers = <MinimapDateMarker>[];
    String? lastDayKey;
    for (final slot in slots) {
      if (!slot.isCached) {
        // Never bridge dates across uncached gaps.
        lastDayKey = null;
        continue;
      }
      for (final entry in slot.posts) {
        if (entry.dayKey.isEmpty) continue;
        if (entry.dayKey != lastDayKey) {
          markers.add(
            MinimapDateMarker(
              progress: entry.globalProgress,
              label: formatCompactDate(entry.localPostedAt, now),
              dayKey: entry.dayKey,
              page: slot.page,
            ),
          );
          lastDayKey = entry.dayKey;
        }
      }
    }
    return markers;
  }

  static String formatCompactDate(DateTime local, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(local.year, local.month, local.day);
    final diffDays = today.difference(date).inDays;
    if (diffDays == 0) return '今天';
    if (diffDays == 1) return '昨天';
    if (local.year == now.year) {
      return '${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
    }
    final yy = (local.year % 100).toString().padLeft(2, '0');
    return '$yy/${local.month.toString().padLeft(2, '0')}';
  }

  static String _dayKey(DateTime local) =>
      '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';

  static String _normalizePlainText(
    Content content, {
    ResolvedVideoMedia? Function(String sourceUrl)? peekResolvedVideo,
  }) {
    final buf = StringBuffer();
    for (var i = 0; i < content.blocks.length; i++) {
      final block = content.blocks[i];
      if (block is QuoteBlock) continue;
      switch (block) {
        case TextBlock(:final inlines):
          if (VideoShareRecognizer.isStandaloneXiaohongshuTailBlock(block)) {
            continue;
          }
          final proj = VideoShareRecognizer.projectTextBlock(
            block,
            blockIndex: i,
          );
          if (proj != null) {
            if (proj.remainingLines.isNotEmpty) {
              buf.write(proj.remainingLines.join(' '));
              buf.write(' ');
            }
            for (final share in proj.shares) {
              final resolved = peekResolvedVideo?.call(share.cacheKey);
              final title = (resolved?.title?.trim().isNotEmpty ?? false)
                  ? resolved!.title!.trim()
                  : share.fallbackTitle?.trim();
              final tag = resolved?.kind == ResolvedMediaKind.imageNote
                  ? '图文'
                  : (resolved?.isLiveStream ?? share.isExplicitLive)
                  ? '直播'
                  : '视频';
              buf.write(
                title != null && title.isNotEmpty
                    ? '[$tag:$title] '
                    : '[$tag] ',
              );
            }
            break;
          }
          for (final inline in inlines) {
            switch (inline) {
              case TextRun(:final text):
                buf.write(text);
              case EmojiInline(:final code):
                buf.write(code);
              case PostRefInline(:final label):
                buf.write(label);
              case MentionInline(:final name):
                buf.write('@$name');
              case FallbackInline(:final text):
                buf.write(text);
            }
          }
          buf.write(' ');
        case CodeBlock(:final code):
          buf.write(code);
          buf.write(' ');
        case ImageBlock():
          buf.write('[图] ');
        case FileBlock(:final filename):
          buf.write('[附件:$filename] ');
        case EmbedBlock(:final title):
          buf.write(title != null && title.isNotEmpty ? '[$title] ' : '[视频] ');
        case NoticeBlock(:final text):
          buf.write(text);
          buf.write(' ');
        case FallbackBlock(:final text):
          buf.write(text);
          buf.write(' ');
        case QuoteBlock():
          break;
      }
    }
    return buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String? _extractQuoteLead(Content content) {
    for (final block in content.blocks) {
      if (block is QuoteBlock) {
        final author = block.authorName?.trim();
        final quoteText = Content(
          block.blocks,
        ).plainText().replaceAll(RegExp(r'\s+'), ' ').trim();
        if (author != null && author.isNotEmpty) {
          if (quoteText.isNotEmpty) return '引用 $author：$quoteText';
          return '引用 $author';
        }
        if (quoteText.isNotEmpty) return '引用：$quoteText';
      }
    }
    return null;
  }

  static Map<int, HighlightColor> _mapParagraphHighlightColors(
    Content content,
    List<LocalPostHighlight> postHighlights,
  ) {
    if (postHighlights.isEmpty) return const <int, HighlightColor>{};
    final textBlockIndices = <int>[];
    for (var i = 0; i < content.blocks.length; i++) {
      if (content.blocks[i] is TextBlock) {
        textBlockIndices.add(i);
      }
    }
    if (textBlockIndices.isEmpty) {
      return <int, HighlightColor>{0: postHighlights.first.color};
    }
    final anchored = anchorPostHighlights(content, postHighlights);
    final result = <int, HighlightColor>{};
    final totalBlocks = textBlockIndices.length;
    for (final entry in anchored.byBlock.entries) {
      final rank = textBlockIndices.indexOf(entry.key);
      if (rank < 0 || entry.value.isEmpty) continue;
      final lineSlot = totalBlocks <= 1
          ? 0
          : ((rank * 4) ~/ totalBlocks).clamp(0, 3);
      result.putIfAbsent(lineSlot, () => entry.value.first.highlight.color);
    }
    if (result.isEmpty) {
      result[0] = postHighlights.first.color;
    }
    return result;
  }

  static List<MinimapContentSegment> _extractContentSegments(
    Content content,
    List<LocalPostHighlight> postHighlights, {
    ResolvedVideoMedia? Function(String sourceUrl)? peekResolvedVideo,
  }) {
    final anchored = postHighlights.isEmpty
        ? null
        : anchorPostHighlights(content, postHighlights);
    final raw =
        <
          ({
            MinimapContentBlockKind kind,
            String text,
            double weight,
            int lineUnits,
            int imageCount,
            int videoCount,
            bool hasLiveVideo,
            HighlightColor? highlightColor,
          })
        >[];

    var pendingImages = 0;
    void flushImages() {
      if (pendingImages <= 0) return;
      final count = pendingImages;
      pendingImages = 0;
      raw.add((
        kind: MinimapContentBlockKind.image,
        text: count > 1 ? '[图片 ×$count]' : '[图片]',
        weight: 1.8 + math.min(count - 1, 3) * 0.6,
        lineUnits: 2,
        imageCount: count,
        videoCount: 0,
        hasLiveVideo: false,
        highlightColor: null,
      ));
    }

    var pendingVideos = 0;
    var pendingLive = false;
    String? pendingVideoTitle;
    void flushVideos() {
      if (pendingVideos <= 0) return;
      final count = pendingVideos;
      final isLive = pendingLive;
      final title = pendingVideoTitle;
      pendingVideos = 0;
      pendingLive = false;
      pendingVideoTitle = null;
      final prefix = isLive ? '直播' : '视频';
      raw.add((
        kind: MinimapContentBlockKind.video,
        text: count > 1
            ? '[$prefix ×$count]'
            : (title != null && title.isNotEmpty
                  ? '[$prefix:$title]'
                  : '[$prefix]'),
        weight: 2.1 + math.min(count - 1, 3) * 0.65,
        lineUnits: 2,
        imageCount: 0,
        videoCount: count,
        hasLiveVideo: isLive,
        highlightColor: null,
      ));
    }

    for (var i = 0; i < content.blocks.length; i++) {
      final block = content.blocks[i];
      final blockHighlight = anchored?.byBlock[i]?.firstOrNull?.highlight.color;
      if (block is ImageBlock) {
        flushVideos();
        pendingImages++;
        continue;
      }
      flushImages();
      switch (block) {
        case TextBlock(:final inlines):
          if (VideoShareRecognizer.isStandaloneXiaohongshuTailBlock(block)) {
            continue;
          }
          final proj = VideoShareRecognizer.projectTextBlock(
            block,
            blockIndex: i,
          );
          if (proj != null) {
            if (proj.remainingLines.isNotEmpty) {
              flushVideos();
              for (final part in proj.remainingLines) {
                final cleaned = part.replaceAll(RegExp(r'\s+'), ' ').trim();
                if (cleaned.isEmpty) continue;
                final units = (cleaned.length / 42.0).ceil().clamp(1, 10);
                raw.add((
                  kind: MinimapContentBlockKind.text,
                  text: cleaned,
                  weight: 0.65 + units * 0.85,
                  lineUnits: units,
                  imageCount: 0,
                  videoCount: 0,
                  hasLiveVideo: false,
                  highlightColor: blockHighlight,
                ));
              }
            }
            for (final share in proj.shares) {
              final resolved = peekResolvedVideo?.call(share.cacheKey);
              if (resolved?.kind == ResolvedMediaKind.imageNote) {
                flushVideos();
                pendingImages++;
                continue;
              }
              pendingVideos++;
              if (resolved?.isLiveStream ?? share.isExplicitLive) {
                pendingLive = true;
              }
              pendingVideoTitle ??=
                  (resolved?.title?.trim().isNotEmpty ?? false)
                  ? resolved!.title!.trim()
                  : share.fallbackTitle?.trim();
            }
            break;
          }
          flushVideos();
          final buf = StringBuffer();
          for (final inline in inlines) {
            switch (inline) {
              case TextRun(:final text):
                buf.write(text);
              case EmojiInline(:final code):
                buf.write(code);
              case PostRefInline(:final label):
                buf.write(label);
              case MentionInline(:final name):
                buf.write('@$name');
              case FallbackInline(:final text):
                buf.write(text);
            }
          }
          final full = buf.toString().trim();
          if (full.isEmpty) continue;
          final parts = full
              .split(RegExp(r'\n+'))
              .map((s) => s.replaceAll(RegExp(r'\s+'), ' ').trim())
              .where((s) => s.isNotEmpty)
              .toList(growable: false);
          for (final part in parts) {
            // Split un-paragraphed walls of text into ~240-char visual chunks
            // so single-block essays still produce proportional miniature
            // lines and segment-level magnification without leaving blank gaps.
            if (part.length > 320) {
              var offset = 0;
              while (offset < part.length) {
                final chunkEnd = math.min(part.length, offset + 240);
                final chunk = part.substring(offset, chunkEnd).trim();
                if (chunk.isNotEmpty) {
                  final units = (chunk.length / 42.0).ceil().clamp(1, 8);
                  raw.add((
                    kind: MinimapContentBlockKind.text,
                    text: chunk,
                    weight: 0.65 + units * 0.85,
                    lineUnits: units,
                    imageCount: 0,
                    videoCount: 0,
                    hasLiveVideo: false,
                    highlightColor: blockHighlight,
                  ));
                }
                offset = chunkEnd;
              }
            } else {
              final units = (part.length / 42.0).ceil().clamp(1, 10);
              raw.add((
                kind: MinimapContentBlockKind.text,
                text: part,
                weight: 0.65 + units * 0.85,
                lineUnits: units,
                imageCount: 0,
                videoCount: 0,
                hasLiveVideo: false,
                highlightColor: blockHighlight,
              ));
            }
          }
        case QuoteBlock(:final blocks, :final authorName):
          flushVideos();
          final qText = Content(
            blocks,
          ).plainText().replaceAll(RegExp(r'\s+'), ' ').trim();
          final label = authorName != null && authorName.trim().isNotEmpty
              ? '引用 ${authorName.trim()}：$qText'
              : '引用：$qText';
          if (qText.length > 320) {
            var offset = 0;
            while (offset < qText.length) {
              final chunkEnd = math.min(qText.length, offset + 240);
              final chunk = qText.substring(offset, chunkEnd).trim();
              if (chunk.isNotEmpty) {
                final units = (chunk.length / 55.0).ceil().clamp(1, 6);
                raw.add((
                  kind: MinimapContentBlockKind.quote,
                  text: offset == 0 ? label : chunk,
                  weight: 0.75 + units * 0.65,
                  lineUnits: units,
                  imageCount: 0,
                  videoCount: 0,
                  hasLiveVideo: false,
                  highlightColor: blockHighlight,
                ));
              }
              offset = chunkEnd;
            }
          } else {
            final units = (qText.length / 55.0).ceil().clamp(1, 8);
            raw.add((
              kind: MinimapContentBlockKind.quote,
              text: label,
              weight: 0.8 + units * 0.7,
              lineUnits: units,
              imageCount: 0,
              videoCount: 0,
              hasLiveVideo: false,
              highlightColor: blockHighlight,
            ));
          }
        case CodeBlock(:final code):
          flushVideos();
          final cleaned = code.replaceAll(RegExp(r'\s+'), ' ').trim();
          if (cleaned.isEmpty) continue;
          final units = (cleaned.length / 48.0).ceil().clamp(2, 16);
          raw.add((
            kind: MinimapContentBlockKind.code,
            text: cleaned,
            weight: 0.8 + units * 0.8,
            lineUnits: units,
            imageCount: 0,
            videoCount: 0,
            hasLiveVideo: false,
            highlightColor: blockHighlight,
          ));
        case FileBlock(:final filename):
          flushVideos();
          raw.add((
            kind: MinimapContentBlockKind.text,
            text: '[附件:$filename]',
            weight: 1.0,
            lineUnits: 1,
            imageCount: 0,
            videoCount: 0,
            hasLiveVideo: false,
            highlightColor: null,
          ));
        case EmbedBlock(:final title, :final kind):
          if (kind == EmbedKind.video) {
            final proj = VideoShareRecognizer.projectEmbedBlock(
              block,
              blockIndex: i,
            );
            final resolved = proj != null
                ? peekResolvedVideo?.call(proj.cacheKey)
                : null;
            if (resolved?.kind == ResolvedMediaKind.imageNote) {
              flushVideos();
              pendingImages++;
              break;
            }
            pendingVideos++;
            if (resolved?.isLiveStream ?? proj?.isExplicitLive ?? false) {
              pendingLive = true;
            }
            pendingVideoTitle ??= (resolved?.title?.trim().isNotEmpty ?? false)
                ? resolved!.title!.trim()
                : title?.trim();
          } else {
            flushVideos();
            raw.add((
              kind: MinimapContentBlockKind.text,
              text: title != null && title.isNotEmpty ? '[$title]' : '[外链]',
              weight: 1.0,
              lineUnits: 1,
              imageCount: 0,
              videoCount: 0,
              hasLiveVideo: false,
              highlightColor: null,
            ));
          }
        case NoticeBlock(:final text):
        case FallbackBlock(:final text):
          flushVideos();
          final cleaned = text.replaceAll(RegExp(r'\s+'), ' ').trim();
          if (cleaned.isEmpty) continue;
          final units = (cleaned.length / 45.0).ceil().clamp(1, 4);
          raw.add((
            kind: MinimapContentBlockKind.text,
            text: cleaned,
            weight: 0.65 + units * 0.75,
            lineUnits: units,
            imageCount: 0,
            videoCount: 0,
            hasLiveVideo: false,
            highlightColor: blockHighlight,
          ));
        case ImageBlock():
          break;
      }
    }
    flushImages();
    flushVideos();

    if (raw.isEmpty) return const <MinimapContentSegment>[];
    final totalWeight = raw.fold<double>(0.0, (s, r) => s + r.weight);
    final safeTotal = math.max(1e-6, totalWeight);
    final result = <MinimapContentSegment>[];
    var accum = 0.0;
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      final start = accum / safeTotal;
      accum += item.weight;
      final end = i == raw.length - 1 ? 1.0 : accum / safeTotal;
      result.add(
        MinimapContentSegment(
          kind: item.kind,
          text: item.text,
          startFraction: start,
          endFraction: end,
          lineUnits: item.lineUnits,
          imageCount: item.imageCount,
          videoCount: item.videoCount,
          hasLiveVideo: item.hasLiveVideo,
          highlightColor: item.highlightColor,
        ),
      );
    }
    return result;
  }

  static int _quotePlainTextLength(Content content) {
    var total = 0;
    for (final block in content.blocks) {
      if (block is QuoteBlock) {
        total += Content(
          block.blocks,
        ).plainText().replaceAll(RegExp(r'\s+'), ' ').trim().length;
      }
    }
    return total;
  }

  static String _clipHighlightText(String raw, int maxChars) {
    final cleaned = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.runes.length <= maxChars) return cleaned;
    return '${String.fromCharCodes(cleaned.runes.take(maxChars))}…';
  }
}

/// Per-floor analysis reused across [ThreadMinimapSnapshot.build] calls.
///
/// A snapshot rebuild (filter, note, highlight, summary or scroll-anchor
/// change) only re-runs the cheap layout pass. Entries are keyed by [Post]
/// identity: an edited or refetched floor is a new [Post] and is analyzed
/// again. Call [invalidate] when cached video metadata changes, because video
/// titles feed the plain text and badges.
final class MinimapAnalysisCache {
  Expando<_PreparedPostMetrics> _metrics = Expando<_PreparedPostMetrics>();
  Expando<List<MinimapContentSegment>> _segments =
      Expando<List<MinimapContentSegment>>();

  void invalidate() {
    _metrics = Expando<_PreparedPostMetrics>();
    _segments = Expando<List<MinimapContentSegment>>();
  }

  _PreparedPostMetrics _metricsFor(
    Post post,
    ResolvedVideoMedia? Function(String sourceUrl)? peekResolvedVideo,
  ) => _metrics[post] ??= ThreadMinimapSnapshot._preparePost(
    post,
    peekResolvedVideo,
  );

  /// Segments without highlights are memoized. Highlighted floors are few and
  /// change with every brush stroke, so they are extracted fresh.
  List<MinimapContentSegment> segmentsFor(
    Post post,
    List<LocalPostHighlight> highlights,
    ResolvedVideoMedia? Function(String sourceUrl)? peekResolvedVideo,
  ) {
    if (highlights.isNotEmpty) {
      return List<MinimapContentSegment>.unmodifiable(
        ThreadMinimapSnapshot._extractContentSegments(
          post.content,
          highlights,
          peekResolvedVideo: peekResolvedVideo,
        ),
      );
    }
    return _segments[post] ??= List<MinimapContentSegment>.unmodifiable(
      ThreadMinimapSnapshot._extractContentSegments(
        post.content,
        const <LocalPostHighlight>[],
        peekResolvedVideo: peekResolvedVideo,
      ),
    );
  }

  /// Analyzes floors from [posts], starting at [start], until [budget]
  /// elapses. Returns the index of the first floor not yet analyzed, which
  /// equals `posts.length` when done. Lets callers spread a large thread over
  /// several idle slices instead of one long frame.
  int warm(
    List<Post> posts,
    ResolvedVideoMedia? Function(String sourceUrl)? peekResolvedVideo, {
    int start = 0,
    Duration budget = const Duration(milliseconds: 6),
  }) {
    final watch = Stopwatch()..start();
    var i = start;
    while (i < posts.length) {
      final post = posts[i++];
      if (post.isDeleted) continue;
      _metricsFor(post, peekResolvedVideo);
      segmentsFor(post, const <LocalPostHighlight>[], peekResolvedVideo);
      if (watch.elapsed >= budget) break;
    }
    return i;
  }
}

final class _PreparedPostMetrics {
  const _PreparedPostMetrics({
    required this.post,
    required this.plainText,
    required this.excerpt,
    required this.quoteHeader,
    required this.textWeight,
    required this.imageCount,
    required this.videoCount,
    required this.hasLiveVideo,
    required this.videoBadges,
    required this.heightWeight,
  });

  final Post post;
  final String plainText;
  final String excerpt;
  final String? quoteHeader;
  final double textWeight;
  final int imageCount;
  final int videoCount;
  final bool hasLiveVideo;
  final List<MinimapVideoBadge> videoBadges;
  final double heightWeight;
}

/// Deterministic low-saturation micro-swatch color for a post author, reusing
/// `MonogramAvatar`'s exact 4-voice hash rule from `DejavuThemeTokens`.
Color minimapAuthorSwatchColor(DejavuThemeTokens tokens, String seed) {
  final tints = <Color>[
    tokens.accentPrimary,
    tokens.accentAi,
    tokens.semanticPositive,
    tokens.borderStrong,
  ];
  final hash = seed.codeUnits.fold<int>(0, (acc, c) => (acc * 31 + c) & 0x7fff);
  final tint = tints[hash % tints.length];
  return Color.lerp(tokens.bgSubtle, tint, tokens.isDark ? 0.30 : 0.24)!;
}

/// Sliding ~60ms release-stabilizer window preventing thumb-lift final-frame
/// drift on touch screens.
final class MinimapReleaseStabilizer {
  MinimapReleaseStabilizer({
    this.window = const Duration(milliseconds: 60),
    this.maxSamples = 12,
  });

  final Duration window;
  final int maxSamples;
  final Queue<({DateTime time, double y})> _samples =
      Queue<({DateTime time, double y})>();

  void record(double y, DateTime now) {
    _samples.addLast((time: now, y: y));
    while (_samples.length > maxSamples) {
      _samples.removeFirst();
    }
    _prune(now);
  }

  /// Returns the earliest sample inside the trailing [window] (immune to the
  /// last-frame lift jerk), or [fallback] if no samples exist.
  double stabilizedY(double fallback, DateTime now) {
    _prune(now);
    if (_samples.isEmpty) return fallback;
    return _samples.first.y;
  }

  void clear() => _samples.clear();

  void _prune(DateTime now) {
    final cutoff = now.subtract(window);
    while (_samples.length > 1 && _samples.first.time.isBefore(cutoff)) {
      _samples.removeFirst();
    }
  }
}
