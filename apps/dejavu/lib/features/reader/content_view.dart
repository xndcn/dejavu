import 'dart:async';

import 'package:ai_core/ai_core.dart' show SelectionExplainMode;
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show SelectionStatus;
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/settings_state.dart';
import '../compose/smiley_image.dart';
import 'highlight_widgets.dart';
import 'forum_link_card.dart';
import 'collapsible_quote_body.dart';
import 'editorial_video_widgets.dart';
import 'reply_ribbon.dart';
import 'post_attachment.dart';
import 'post_image.dart';
import 'post_image_group.dart';
import 'post_image_menu.dart';

typedef ContentImageWidgetBuilder =
    Widget Function(
      BuildContext context,
      ImageBlock block,
      double slotWidth,
      double slotHeight,
    );

typedef ReaderReplyTargets = ({
  Map<String, Post> loaded,
  Future<Map<String, Post>>? cached,
  String? previousVisiblePostId,
});

/// Zero-network local resolver context passed into [PostContentView] so
/// standalone internal forum links upgrade into Plan C1 reference strips
/// without issuing any remote HTTP requests during render.
typedef ReaderForumLinkEnvironment = ({
  ForumLinkTarget? Function(String rawUrl) resolveLink,
  Future<Map<String, CachedThreadLinkMeta>>? cachedThreadMetas,
  String Function(String? boardId) boardLabel,
  void Function(ForumLinkTarget target, CachedThreadLinkMeta? meta) onPeekLink,
  void Function(ForumLinkTarget target, CachedThreadLinkMeta? meta)
  onOpenLinkDirect,
});

/// Renders canonical [Content] IR (all 8 Block + 5 Inline nodes) with editorial
/// typography, contrast-adapted forum colors, smart video cards, fixed-slot
/// progressive images with 480px tall-image clamping, and clickable quotes.
class PostContentView extends StatelessWidget {
  const PostContentView({
    required this.content,
    required this.postId,
    required this.onLocatePost,
    required this.onOpenImage,
    super.key,
    this.onOpenUrl,
    this.forumLinkEnvironment,
    this.onOpenPostInBrowser,
    this.imageWidgetBuilder,
    this.dimImagesInDarkMode = true,
    this.mergeConsecutiveImages = true,
    this.isInsideQuote = false,
    this.shrinkWrapText = false,
    this.imageBaseIndex = 0,
    this.threadId,
    this.replyTargets,
    this.onOpenThreadPost,
    this.onOpenReplyImage,
    this.onOpenReplyInBrowser,
    this.imageTagPrefix,
    this.imageEnvironment,
    this.attachmentEnvironment,
    this.videoEnvironment,
    this.imageFloor,
    this.replyImageFloor,
    this.highlights = const <LocalPostHighlight>[],
    this.inlineNoteDisplayMode = ReaderInlineNoteDisplayMode.hidden,
    this.expandedHighlightId,
    this.editingHighlightId,
    this.quickActionHighlightId,
    this.selectionTracker,
    this.explanation,
    this.onExplainAi,
    this.onEscalateToStudio,
    this.onTapHighlight,
    this.onChangeHighlightColor,
    this.onSaveHighlightNote,
    this.onCopyHighlight,
    this.onDeleteHighlight,
    this.onOpenHighlightAnnotate,
    this.onCollapseHighlightOverlay,
    this.searchHighlightQuery,
    this.isActiveSearchMatchFloor = false,
  });
  final Content content;
  final String postId;
  final ValueChanged<String> onLocatePost;
  final void Function(String heroTag, ImageBlock block) onOpenImage;
  final ValueChanged<String>? onOpenUrl;
  final ReaderForumLinkEnvironment? forumLinkEnvironment;
  final VoidCallback? onOpenPostInBrowser;
  final ContentImageWidgetBuilder? imageWidgetBuilder;
  final bool dimImagesInDarkMode;
  final bool mergeConsecutiveImages;
  final bool isInsideQuote;
  final bool shrinkWrapText;
  final int imageBaseIndex;
  final String? threadId;
  final ReaderReplyTargets? replyTargets;
  final void Function(String threadId, String postId)? onOpenThreadPost;
  final void Function(String heroTag, Post target, String tagPrefix)?
  onOpenReplyImage;
  final ValueChanged<String>? onOpenReplyInBrowser;
  final String? imageTagPrefix;

  final ReaderImageEnvironment? imageEnvironment;
  final ReaderAttachmentEnvironment? attachmentEnvironment;
  final ReaderVideoEnvironment? videoEnvironment;
  final ImageFloorActions? imageFloor;
  final ImageFloorActions Function(Post target)? replyImageFloor;
  final List<LocalPostHighlight> highlights;
  final ReaderInlineNoteDisplayMode inlineNoteDisplayMode;
  final String? expandedHighlightId;
  final String? editingHighlightId;
  final String? quickActionHighlightId;
  final HighlightSelectionTracker? selectionTracker;
  final HighlightStream? explanation;
  final void Function(LocalPostHighlight, SelectionExplainMode)? onExplainAi;
  final ValueChanged<LocalPostHighlight>? onEscalateToStudio;
  final ValueChanged<LocalPostHighlight>? onTapHighlight;
  final void Function(LocalPostHighlight hl, HighlightColor color)?
  onChangeHighlightColor;
  final Future<void> Function(LocalPostHighlight hl, String noteText)?
  onSaveHighlightNote;
  final ValueChanged<LocalPostHighlight>? onCopyHighlight;
  final ValueChanged<LocalPostHighlight>? onDeleteHighlight;
  final ValueChanged<LocalPostHighlight>? onOpenHighlightAnnotate;
  final VoidCallback? onCollapseHighlightOverlay;
  final String? searchHighlightQuery;
  final bool isActiveSearchMatchFloor;
  static const double maxInlineImageHeight = PostImage.maxInlineHeight;

  @override
  Widget build(BuildContext context) {
    final blocks = content.blocks;
    if (blocks.isEmpty) return const SizedBox.shrink();

    final type = DejavuTypography.of(context);
    final children = <Widget>[];
    var imageCounter = imageBaseIndex;
    final tagPrefix = imageTagPrefix ?? 'img_${postId}_';
    final ribbonBlockCount = isInsideQuote
        ? 0
        : leadingReplyBlocks(content).length;
    final anchored = (!isInsideQuote && highlights.isNotEmpty)
        ? anchorPostHighlights(content, highlights)
        : (
            byBlock: const <int, List<AnchoredHighlight>>{},
            unanchored: const <LocalPostHighlight>[],
          );

    var i = 0;
    while (i < blocks.length) {
      final block = blocks[i];

      // Group consecutive ImageBlocks into an adaptive contact-sheet run.
      if (block is ImageBlock && !isInsideQuote) {
        final run = <PostImageRunItem>[];
        while (i < blocks.length && blocks[i] is ImageBlock) {
          final img = blocks[i] as ImageBlock;
          final tag = '$tagPrefix$imageCounter';
          imageCounter++;
          run.add((block: img, heroTag: tag));
          i++;
        }
        if (children.isNotEmpty) {
          children.add(SizedBox(height: type.blockSpacing));
        }
        if (run.length == 1) {
          children.add(
            _buildSingleImage(context, run.first.block, run.first.heroTag),
          );
        } else {
          children.add(
            PostImageRun(
              key: ValueKey('img_run_${postId}_${run.first.heroTag}'),
              items: run,
              postId: postId,
              onOpenImage: onOpenImage,
              dimImagesInDarkMode: dimImagesInDarkMode,
              mergeConsecutiveImages: mergeConsecutiveImages,
              imageEnvironment: imageEnvironment,
              imageWidgetBuilder: imageWidgetBuilder,
              imageFloor: imageFloor,
            ),
          );
        }
        continue;
      }

      // Group consecutive pure-share video blocks (both EmbedBlocks and
      // visually denoised share-only TextBlocks) into an adaptive B1-B
      // contact-sheet video run matching PostImageRun.
      if (!isInsideQuote && videoEnvironment != null) {
        final pureRun = _tryCollectPureVideoRun(
          blocks,
          i,
          ribbonBlockCount: ribbonBlockCount,
          anchoredByBlock: anchored.byBlock,
        );
        if (pureRun != null) {
          if (children.isNotEmpty) {
            children.add(SizedBox(height: type.blockSpacing));
          }
          children.add(_buildVideoShareCollection(pureRun.shares, i));
          i = pureRun.nextIndex;
          continue;
        }
      }

      if (children.isNotEmpty) {
        children.add(
          SizedBox(
            height: i < ribbonBlockCount
                ? 4
                : isInsideQuote
                ? type.quoteSpacing
                : type.blockSpacing,
          ),
        );
      }

      switch (block) {
        case TextBlock():
          if (i < ribbonBlockCount) {
            for (final (index, inline)
                in block.inlines.cast<PostRefInline>().indexed) {
              children.add(_buildReplyRibbon(inline, '${i}_$index'));
            }
          } else {
            final blockHighlights =
                anchored.byBlock[i] ?? const <AnchoredHighlight>[];
            final standaloneLink = !isInsideQuote && blockHighlights.isEmpty
                ? _extractStandaloneForumLink(block)
                : null;
            if (standaloneLink != null) {
              children.add(
                _buildStandaloneForumLinkCard(
                  i,
                  standaloneLink.target,
                  standaloneLink.rawUrl,
                  standaloneLink.displayText,
                ),
              );
            } else if (!isInsideQuote &&
                videoEnvironment != null &&
                blockHighlights.isEmpty) {
              final proj = VideoShareRecognizer.projectTextBlock(
                block,
                blockIndex: i,
              );
              if (proj != null) {
                if (!proj.strippedAll && proj.remainingLines.isNotEmpty) {
                  final commentaryBlock = TextBlock(<Inline>[
                    TextRun(proj.remainingLines.join('\n')),
                  ], align: block.align);
                  children.add(
                    _buildTextBlock(context, commentaryBlock, i, const []),
                  );
                  children.add(SizedBox(height: type.blockSpacing));
                }
                children.add(_buildVideoShareCollection(proj.shares, i));
              } else {
                children.add(
                  _buildTextBlock(context, block, i, blockHighlights),
                );
              }
            } else {
              children.add(_buildTextBlock(context, block, i, blockHighlights));
            }
          }
        case ImageBlock():
          final tag = '$tagPrefix$imageCounter';
          imageCounter++;
          children.add(_buildSingleImage(context, block, tag));
        case QuoteBlock():
          children.add(_buildQuoteBlock(context, block, imageCounter));
          imageCounter += Content(block.blocks).collectImages().length;
        case CodeBlock():
          children.add(_CodeBlockView(block: block));
        case FileBlock():
          final attachments = <FileBlock>[block];
          while (i + 1 < blocks.length && blocks[i + 1] is FileBlock) {
            attachments.add(blocks[++i] as FileBlock);
          }
          children.add(
            PostAttachmentRun(
              blocks: attachments,
              postId: postId,
              environment: attachmentEnvironment,
              floor: imageFloor,
            ),
          );
        case EmbedBlock():
          final projected = !isInsideQuote && videoEnvironment != null
              ? VideoShareRecognizer.projectEmbedBlock(block, blockIndex: i)
              : null;
          if (projected != null) {
            children.add(_buildVideoShareCollection([projected], i));
          } else {
            children.add(
              _SmartVideoEmbedCard(
                block: block,
                onOpen: () => _launchUrl(block.url),
              ),
            );
          }
        case NoticeBlock():
          children.add(_NoticeBlockView(block: block));
        case FallbackBlock():
          children.add(
            _FallbackBlockView(
              block: block,
              onOpenPostInBrowser: onOpenPostInBrowser,
            ),
          );
      }
      i++;
    }
    if (!isInsideQuote && anchored.unanchored.isNotEmpty) {
      children.add(
        SelectionContainer.disabled(
          child: UnanchoredHighlightsFallbackCard(
            highlights: anchored.unanchored,
            onChangeColor: (hl, color) =>
                onChangeHighlightColor?.call(hl, color),
            onSaveNote: (hl, text) async {
              if (onSaveHighlightNote != null) {
                await onSaveHighlightNote!(hl, text);
              }
            },
            onDelete: (hl) => onDeleteHighlight?.call(hl),
          ),
        ),
      );
    }

    if (shrinkWrapText &&
        blocks.length == 1 &&
        blocks.single is TextBlock &&
        children.length == 1) {
      return children.single;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  ({List<ProjectedVideoShare> shares, int nextIndex})? _tryCollectPureVideoRun(
    List<Block> blocks,
    int startIndex, {
    required int ribbonBlockCount,
    required Map<int, List<AnchoredHighlight>> anchoredByBlock,
  }) {
    final shares = <ProjectedVideoShare>[];
    final seen = <String>{};
    var cursor = startIndex;

    while (cursor < blocks.length) {
      final b = blocks[cursor];
      if (b is EmbedBlock) {
        final proj = VideoShareRecognizer.projectEmbedBlock(
          b,
          blockIndex: cursor,
        );
        if (proj == null) break;
        if (seen.add(proj.cacheKey)) shares.add(proj);
        cursor++;
        continue;
      }
      if (b is TextBlock &&
          cursor >= ribbonBlockCount &&
          (anchoredByBlock[cursor]?.isEmpty ?? true)) {
        final proj = VideoShareRecognizer.projectTextBlock(
          b,
          blockIndex: cursor,
        );
        if (proj != null && proj.strippedAll) {
          for (final s in proj.shares) {
            if (seen.add(s.cacheKey)) shares.add(s);
          }
          cursor++;
          // Absorb an immediately following standalone Xiaohongshu tail block
          // (split across `<br/>\n`) into the preceding share's rawShareText.
          if (cursor < blocks.length &&
              blocks[cursor] is TextBlock &&
              shares.isNotEmpty &&
              shares.last.share.kind == VideoShareKind.xiaohongshuNote &&
              VideoShareRecognizer.isStandaloneXiaohongshuTailBlock(
                blocks[cursor] as TextBlock,
              )) {
            final tailText = Content(<Block>[
              blocks[cursor],
            ]).plainText().trim();
            final prev = shares.removeLast();
            shares.add(
              ProjectedVideoShare(
                share: prev.share,
                sourceBlockIndex: prev.sourceBlockIndex,
                fallbackTitle: prev.fallbackTitle,
                fallbackAuthor: prev.fallbackAuthor,
                rawShareText: prev.rawShareText == null
                    ? tailText
                    : '${prev.rawShareText}\n$tailText',
                platformHint: prev.platformHint,
                directStreamUrl: prev.directStreamUrl,
                thumbnailUrl: prev.thumbnailUrl,
              ),
            );
            cursor++;
          }
          continue;
        }
      }
      break;
    }

    if (shares.isEmpty) return null;
    return (shares: shares, nextIndex: cursor);
  }

  Widget _buildVideoShareCollection(
    List<ProjectedVideoShare> shares,
    int startBlockIndex,
  ) {
    final env = videoEnvironment!;
    final baseKey = 'video_${postId}_$startBlockIndex';
    if (shares.length == 1) {
      return EditorialVideoCard(
        key: ValueKey('video_card_$baseKey'),
        share: shares.single,
        playerKey: baseKey,
        environment: env,
        dimImagesInDarkMode: dimImagesInDarkMode,
      );
    }
    return EditorialVideoRun(
      key: ValueKey('video_run_$baseKey'),
      shares: shares,
      groupKey: baseKey,
      mergeByDefault: mergeConsecutiveImages,
      environment: env,
      dimImagesInDarkMode: dimImagesInDarkMode,
    );
  }

  bool _isSameThread(String? targetThreadId) =>
      targetThreadId == null || threadId == targetThreadId;

  VoidCallback? _locateAction(String postId, String? targetThreadId) {
    if (_isSameThread(targetThreadId)) return () => onLocatePost(postId);
    final openThread = onOpenThreadPost;
    return openThread == null
        ? null
        : () => openThread(targetThreadId!, postId);
  }

  Widget _buildReplyRibbon(PostRefInline reference, String position) {
    final sameThread = _isSameThread(reference.threadId);
    final targets = replyTargets;
    final loaded = sameThread ? targets?.loaded[reference.postId] : null;
    final cached = sameThread ? targets?.cached : null;

    Widget ribbon(Post? target) => ReplyRibbon(
      reference: reference,
      target: target,
      isAdjacent:
          sameThread && targets?.previousVisiblePostId == reference.postId,
      onLocate: _locateAction(reference.postId, reference.threadId),
      buildPreview: (target) {
        final prefix = 'reply_img_${postId}_${position}_${target.id}_';
        return CollapsibleQuoteBody(
          child: PostContentView(
            content: target.content,
            postId: target.id,
            threadId: threadId,
            replyTargets: replyTargets,
            onLocatePost: onLocatePost,
            onOpenThreadPost: onOpenThreadPost,
            onOpenImage: (tag, block) {
              final openReplyImage = onOpenReplyImage;
              if (openReplyImage == null) {
                onOpenImage(tag, block);
              } else {
                openReplyImage(tag, target, prefix);
              }
            },
            onOpenUrl: onOpenUrl,
            forumLinkEnvironment: forumLinkEnvironment,
            onOpenPostInBrowser: onOpenReplyInBrowser == null
                ? null
                : () => onOpenReplyInBrowser!(target.id),
            imageWidgetBuilder: imageWidgetBuilder,
            dimImagesInDarkMode: dimImagesInDarkMode,
            isInsideQuote: true,
            imageTagPrefix: prefix,
            imageEnvironment: imageEnvironment,
            attachmentEnvironment: attachmentEnvironment,
            imageFloor: replyImageFloor?.call(target),
          ),
        );
      },
    );

    return FutureBuilder<Map<String, Post>>(
      key: ValueKey((postId, position, reference.postId, reference.threadId)),
      future: loaded == null ? cached : null,
      builder: (_, snapshot) => ribbon(
        loaded ?? (cached == null ? null : snapshot.data?[reference.postId]),
      ),
    );
  }

  static final RegExp _leadingWs = RegExp(r'^[\s\u00A0]+');
  static final RegExp _trailingWs = RegExp(r'[\s\u00A0]+$');

  static bool _looksLikeBareForumUrlText(String text) {
    final trimmed = text.trim().toLowerCase();
    if (trimmed.isEmpty || RegExp(r'\s').hasMatch(trimmed)) return false;
    return trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('//') ||
        trimmed.startsWith('www.4d4y.com') ||
        trimmed.startsWith('4d4y.com') ||
        trimmed.startsWith('www.hi-pda.com') ||
        trimmed.startsWith('hi-pda.com') ||
        trimmed.startsWith('www.hipda.com') ||
        trimmed.startsWith('hipda.com') ||
        trimmed.startsWith('viewthread.php') ||
        trimmed.startsWith('redirect.php') ||
        trimmed.startsWith('gotopost.php') ||
        trimmed.startsWith('forumdisplay.php') ||
        trimmed.startsWith('space.php') ||
        trimmed.startsWith('thread-') ||
        trimmed.startsWith('forum-') ||
        trimmed.startsWith('/forum/') ||
        trimmed.startsWith('./');
  }

  static String _formatInlineForumLinkLabel(
    ForumLinkTarget target, {
    required String Function(String? boardId) boardLabel,
    CachedThreadLinkMeta? cachedMeta,
  }) {
    switch (target) {
      case ThreadLinkTarget():
        final title = cachedMeta?.title.trim();
        final base = (title != null && title.isNotEmpty)
            ? title
            : '站内主题 #${target.threadId}';
        final suffix = target.postId != null
            ? ' · #pid${target.postId}'
            : target.lastPage
            ? ' · 末页'
            : (target.page != null && target.page! > 1)
            ? ' · 第${target.page}页'
            : '';
        return '¶ $base$suffix';
      case PostOnlyLinkTarget():
        return '¶ 站内楼层 #pid${target.postId}';
      case BoardLinkTarget():
        final label = boardLabel(target.boardId);
        final modeText = switch (target.mode) {
          'digest' => ' · 精华',
          'hot' => ' · 热门',
          _ => '',
        };
        return '¶ $label$modeText';
      case MemberLinkTarget():
        final name = target.username?.trim();
        if (name != null && name.isNotEmpty) {
          return '¶ @$name';
        }
        return '¶ 成员 UID ${target.userId}';
    }
  }

  ({ForumLinkTarget target, String rawUrl, String displayText})?
  _extractStandaloneForumLink(TextBlock block) {
    final env = forumLinkEnvironment;
    if (env == null || block.list != null || block.heading > 0) return null;
    final nonEmpty = block.inlines
        .where((e) => e is! TextRun || e.text.trim().isNotEmpty)
        .toList(growable: false);
    if (nonEmpty.length != 1) return null;
    final only = nonEmpty.first;
    if (only is! TextRun) return null;
    // Never promote small-font trailing client signatures into full cards.
    if (only.size == TextSize.small) return null;
    final candidate = only.href ?? only.text.trim();
    if (candidate.isEmpty) return null;
    final target = env.resolveLink(candidate);
    if (target == null) return null;
    // Only upgrade bare URL links (or standalone thread URLs whose visible text
    // is the URL itself) so inline prose anchor sentences stay editorial prose.
    if (!_looksLikeBareForumUrlText(only.text)) return null;
    return (target: target, rawUrl: candidate, displayText: only.text.trim());
  }

  Widget _buildStandaloneForumLinkCard(
    int blockIndex,
    ForumLinkTarget target,
    String rawUrl,
    String displayText,
  ) {
    final env = forumLinkEnvironment!;
    Widget card(CachedThreadLinkMeta? meta) {
      final boardId =
          meta?.boardId ?? (target is BoardLinkTarget ? target.boardId : null);
      return ForumLinkReferenceCard(
        key: ValueKey<String>(
          'forum_ref_card_${postId}_${blockIndex}_${target.canonicalUri}',
        ),
        target: target,
        rawUrl: rawUrl,
        displayText: displayText,
        cachedMeta: meta,
        boardLabel: boardId == null ? null : env.boardLabel(boardId),
        onPeek: () => env.onPeekLink(target, meta),
        onOpenDirect: () => env.onOpenLinkDirect(target, meta),
      );
    }

    if (target is! ThreadLinkTarget || env.cachedThreadMetas == null) {
      return card(null);
    }
    return FutureBuilder<Map<String, CachedThreadLinkMeta>>(
      key: ValueKey<String>(
        'forum_link_meta_${postId}_${blockIndex}_${target.threadId}',
      ),
      future: env.cachedThreadMetas,
      builder: (_, snapshot) => card(snapshot.data?[target.threadId]),
    );
  }

  void _launchUrl(String rawUrl) {
    if (onOpenUrl != null) {
      onOpenUrl!(rawUrl);
      return;
    }
    final uri = Uri.tryParse(rawUrl);
    if (uri != null) {
      unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
    }
  }

  Widget _buildTextBlock(
    BuildContext context,
    TextBlock block,
    int blockIndex,
    List<AnchoredHighlight> blockHighlights,
  ) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final baseStyle = isInsideQuote ? type.quoteBody : type.readingBody;

    TextStyle blockStyle = baseStyle;
    if (block.heading > 0) {
      final scale = switch (block.heading) {
        1 => 1.32,
        2 => 1.18,
        _ => 1.08,
      };
      blockStyle = baseStyle.copyWith(
        fontSize: (baseStyle.fontSize ?? 15.5) * scale,
        fontWeight: FontWeight.w700,
        height: 1.4,
      );
    }

    final textAlign = switch (block.align) {
      BlockAlign.start => TextAlign.start,
      BlockAlign.center => TextAlign.center,
      BlockAlign.end => TextAlign.end,
    };

    final linkEnv = forumLinkEnvironment;
    final hasInlineBareForumLinks =
        linkEnv != null &&
        block.inlines.any((inline) {
          if (inline is! TextRun || inline.size == TextSize.small) return false;
          final candidate = inline.href ?? inline.text.trim();
          if (candidate.isEmpty || !_looksLikeBareForumUrlText(inline.text)) {
            return false;
          }
          return linkEnv.resolveLink(candidate) != null;
        });

    Widget buildRichText(Map<String, CachedThreadLinkMeta>? cachedMetas) {
      return _ManagedInlineRichText(
        postId: postId,
        blockIndex: blockIndex,
        canonicalBlockText: textBlockRawPlainText(block),
        selectionTracker: isInsideQuote ? null : selectionTracker,
        inlines: block.inlines,
        baseStyle: blockStyle,
        textAlign: textAlign,
        isInsideQuote: isInsideQuote,
        imageWidgetBuilder: imageWidgetBuilder,
        singleLine: isInsideQuote && isReplyBlock(block),
        blockHighlights: blockHighlights,
        expandedHighlightId: expandedHighlightId,
        onTapHighlight: onTapHighlight,
        searchHighlightQuery: searchHighlightQuery,
        isActiveSearchMatchFloor: isActiveSearchMatchFloor,
        describeReference: (reference) => (
          label: replyFloorLabel(
            reference.label,
            floor: _isSameThread(reference.threadId)
                ? replyTargets?.loaded[reference.postId]?.floor
                : null,
            preserveText: true,
          ),
          onTap: _locateAction(reference.postId, reference.threadId),
        ),
        describeInlineForumLink: hasInlineBareForumLinks
            ? (run, prevInline) {
                if (run.size == TextSize.small ||
                    !_looksLikeBareForumUrlText(run.text)) {
                  return null;
                }
                final candidate = run.href ?? run.text.trim();
                if (candidate.isEmpty) return null;
                final target = linkEnv.resolveLink(candidate);
                if (target == null) return null;
                final meta = (target is ThreadLinkTarget && cachedMetas != null)
                    ? cachedMetas[target.threadId]
                    : null;
                final rawLead = _leadingWs.stringMatch(run.text) ?? '';
                final trail = _trailingWs.stringMatch(run.text) ?? '';
                // Add a thin breathing space before `¶` when directly glued to
                // preceding non-whitespace prose (e.g. `帖子是这个https://...`).
                final needsLeadSpace =
                    rawLead.isEmpty &&
                    prevInline != null &&
                    !(prevInline is TextRun &&
                        (prevInline.text.isEmpty ||
                            RegExp(
                              r'[\s\u00A0(（\[【《「『“‘：:]$',
                            ).hasMatch(prevInline.text)));
                final formatted = _formatInlineForumLinkLabel(
                  target,
                  boardLabel: linkEnv.boardLabel,
                  cachedMeta: meta,
                );
                return (
                  lead: needsLeadSpace ? ' ' : rawLead,
                  label: formatted,
                  trail: trail,
                  onTap: () => linkEnv.onPeekLink(target, meta),
                );
              }
            : null,
        onLaunchUrl: _launchUrl,
      );
    }

    Widget textWidget =
        hasInlineBareForumLinks && linkEnv.cachedThreadMetas != null
        ? FutureBuilder<Map<String, CachedThreadLinkMeta>>(
            key: ValueKey<String>(
              'inline_forum_link_meta_${postId}_$blockIndex',
            ),
            future: linkEnv.cachedThreadMetas,
            builder: (_, snapshot) => buildRichText(snapshot.data),
          )
        : buildRichText(null);
    if (block.list != null) {
      final indent = (block.list!.level.clamp(0, 4) * 16.0) + 4.0;
      textWidget = Padding(
        padding: EdgeInsets.only(left: indent),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SelectionContainer.disabled(
              child: Padding(
                padding: const EdgeInsets.only(top: 2, right: 8),
                child: Text(
                  block.list!.ordered ? '•' : '·',
                  style: blockStyle.copyWith(
                    color: tokens.accentPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            Expanded(child: textWidget),
          ],
        ),
      );
    }

    if (isInsideQuote || (blockHighlights.isEmpty && onExplainAi == null)) {
      return textWidget;
    }

    final belowParagraphWidgets = <Widget>[];
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    // 1. N5 resting single-line hairline peek strips for annotated highlights
    //    that are not currently expanded.
    if (inlineNoteDisplayMode == ReaderInlineNoteDisplayMode.peek) {
      for (final ah in blockHighlights) {
        final hl = ah.highlight;
        if (hl.hasNote && hl.id != expandedHighlightId) {
          belowParagraphWidgets.add(
            HighlightInlinePeekStrip(
              highlight: hl,
              onTap: () => onTapHighlight?.call(hl),
            ),
          );
        }
      }
    }

    // 2. Pure-highlight quick action strip (if a pure highlight in this block is active).
    final quickMatch = blockHighlights
        .where((ah) => ah.highlight.id == quickActionHighlightId)
        .firstOrNull;
    if (quickMatch != null && quickMatch.highlight.id != expandedHighlightId) {
      final hl = quickMatch.highlight;
      belowParagraphWidgets.add(
        HighlightQuickActionStrip(
          highlight: hl,
          onChangeColor: (color) => onChangeHighlightColor?.call(hl, color),
          onExplainAi: onExplainAi == null
              ? null
              : () => onExplainAi!(hl, SelectionExplainMode.explain),
          onAnnotate: () => onOpenHighlightAnnotate?.call(hl),
          onCopy: () => onCopyHighlight?.call(hl),
          onDelete: () => onDeleteHighlight?.call(hl),
          onClose: () => onCollapseHighlightOverlay?.call(),
        ),
      );
    }

    // 3. A2 in-place expandable paragraph-below annotation drawer.
    final expandedMatch = blockHighlights
        .where((ah) => ah.highlight.id == expandedHighlightId)
        .firstOrNull;
    if (expandedMatch != null) {
      final hl = expandedMatch.highlight;
      belowParagraphWidgets.add(
        HighlightInlineAnnotationDrawer(
          key: ValueKey(hl.id),
          highlight: hl,
          stream: explanation,
          onMode: onExplainAi == null ? null : (mode) => onExplainAi!(hl, mode),
          onEscalate: onEscalateToStudio == null
              ? null
              : () => onEscalateToStudio!(hl),
          startInEditMode: editingHighlightId == hl.id,
          onChangeColor: (color) => onChangeHighlightColor?.call(hl, color),
          onSaveNote: (text) async {
            if (onSaveHighlightNote != null) {
              await onSaveHighlightNote!(hl, text);
            }
          },
          onCopyWithNote: () => onCopyHighlight?.call(hl),
          onDelete: () => onDeleteHighlight?.call(hl),
          onCollapse: () => onCollapseHighlightOverlay?.call(),
        ),
      );
    }

    if (belowParagraphWidgets.isEmpty && onExplainAi == null) {
      return textWidget;
    }

    final below = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: belowParagraphWidgets,
    );
    return Column(
      key: ValueKey<String>('text_block_wrap_${postId}_$blockIndex'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        textWidget,
        SelectionContainer.disabled(
          child: reduceMotion
              ? below
              : AnimatedSize(
                  duration: DejavuMotion.micro(context),
                  curve: DejavuMotion.microCurve,
                  alignment: Alignment.topCenter,
                  child: below,
                ),
        ),
      ],
    );
  }

  Widget _buildQuoteBlock(
    BuildContext context,
    QuoteBlock block,
    int childImageBase,
  ) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final id = block.postId;
    final locate = id == null || id.isEmpty
        ? null
        : _locateAction(id, block.threadId);
    final canLocate = locate != null;

    final body = PostContentView(
      content: Content(block.blocks),
      postId: postId,
      threadId: threadId,
      replyTargets: replyTargets,
      onLocatePost: onLocatePost,
      onOpenThreadPost: onOpenThreadPost,
      imageTagPrefix: imageTagPrefix,
      imageEnvironment: imageEnvironment,
      attachmentEnvironment: attachmentEnvironment,
      imageFloor: imageFloor,
      onOpenImage: onOpenImage,
      onOpenUrl: onOpenUrl,
      forumLinkEnvironment: forumLinkEnvironment,
      onOpenPostInBrowser: onOpenPostInBrowser,
      imageWidgetBuilder: imageWidgetBuilder,
      isInsideQuote: true,
      imageBaseIndex: childImageBase,
      dimImagesInDarkMode: dimImagesInDarkMode,
      searchHighlightQuery: searchHighlightQuery,
      isActiveSearchMatchFloor: isActiveSearchMatchFloor,
    );

    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border(
          left: BorderSide(
            color: canLocate ? tokens.accentPrimary : tokens.borderStrong,
            width: 2.5,
          ),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (block.authorName != null || canLocate) ...<Widget>[
            InkWell(
              onTap: locate,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              child: Row(
                children: <Widget>[
                  Icon(FLucideIcons.quote, size: 12, color: tokens.inkMuted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      block.authorName ?? '引用原楼',
                      style: type.metaMono.copyWith(
                        color: tokens.inkSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (canLocate)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          '定位原楼',
                          style: type.metaMono.copyWith(
                            fontSize: 10.5,
                            color: tokens.accentPrimary,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          FLucideIcons.arrowUpRight,
                          size: 11,
                          color: tokens.accentPrimary,
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
          isInsideQuote ? body : CollapsibleQuoteBody(child: body),
        ],
      ),
    );
  }

  Widget _buildSingleImage(
    BuildContext context,
    ImageBlock block,
    String tag,
  ) => PostImage(
    key: ValueKey(tag),
    block: block,
    heroTag: tag,
    postId: postId,
    onTap: () => onOpenImage(tag, block),
    dimImagesInDarkMode: dimImagesInDarkMode,
    environment: imageEnvironment,
    builder: imageWidgetBuilder,
    floor: imageFloor,
  );
}

class _SmartVideoEmbedCard extends StatelessWidget {
  const _SmartVideoEmbedCard({required this.block, required this.onOpen});

  final EmbedBlock block;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final (
      String platformLabel,
      Color badgeColor,
      IconData icon,
    ) = switch (block.platform) {
      VideoPlatform.bilibili => (
        'BILIBILI',
        tokens.accentPrimary,
        FLucideIcons.play,
      ),
      VideoPlatform.youtube => (
        'YOUTUBE',
        tokens.accentPrimary,
        FLucideIcons.play,
      ),
      VideoPlatform.douyin => (
        'DOUYIN',
        tokens.inkSecondary,
        FLucideIcons.clapperboard,
      ),
      VideoPlatform.directVideo => (
        'VIDEO STREAM',
        tokens.accentPrimary,
        FLucideIcons.film,
      ),
      null => (
        block.kind == EmbedKind.audio ? 'AUDIO' : 'EXTERNAL MEDIA',
        tokens.inkSecondary,
        FLucideIcons.externalLink,
      ),
    };

    final displayTitle = (block.title?.trim().isNotEmpty ?? false)
        ? block.title!.trim()
        : (block.mediaId != null
              ? '$platformLabel · ${block.mediaId}'
              : block.url);

    return DejavuSurface(
      borderRadius: DejavuThemeTokens.rMd,
      color: tokens.bgSurface,
      child: InkWell(
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (block.thumbnailUrl != null &&
                block.thumbnailUrl!.isNotEmpty) ...<Widget>[
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    ExtendedImage.network(
                      block.thumbnailUrl!,
                      fit: BoxFit.cover,
                      cache: true,
                      cacheWidth: 640,
                      loadStateChanged: (state) {
                        if (state.extendedImageLoadState == LoadState.failed) {
                          return ColoredBox(color: tokens.bgSubtle);
                        }
                        if (state.extendedImageLoadState == LoadState.loading) {
                          return const EditorialPulseSkeleton(
                            height: 160,
                            borderRadius: 0,
                          );
                        }
                        return null;
                      },
                    ),
                    ColoredBox(color: Colors.black.withValues(alpha: 0.24)),
                    Center(
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.70),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.35),
                          ),
                        ),
                        child: const Icon(
                          FLucideIcons.play,
                          size: 20,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                    ),
                    child: Icon(icon, size: 17, color: badgeColor),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Text(
                              platformLabel,
                              style: type.microCaps.copyWith(
                                fontSize: 10,
                                color: badgeColor,
                              ),
                            ),
                            if (block.mediaId != null) ...<Widget>[
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  block.mediaId!,
                                  style: type.metaMono.copyWith(fontSize: 10.5),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          displayTitle,
                          style: type.uiLabel.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          block.url,
                          style: type.metaMono.copyWith(
                            fontSize: 10.5,
                            color: tokens.inkMuted,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    FLucideIcons.externalLink,
                    size: 15,
                    color: tokens.inkSecondary,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CodeBlockView extends StatefulWidget {
  const _CodeBlockView({required this.block});

  final CodeBlock block;

  @override
  State<_CodeBlockView> createState() => _CodeBlockViewState();
}

class _CodeBlockViewState extends State<_CodeBlockView> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.block.code));
    unawaited(HapticFeedback.lightImpact());
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return DejavuSurface(
      color: tokens.bgSubtle,
      borderRadius: DejavuThemeTokens.rSm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
            ),
            child: Row(
              children: <Widget>[
                Text(
                  (widget.block.language ?? 'CODE').toUpperCase(),
                  style: type.microCaps.copyWith(fontSize: 10),
                ),
                const Spacer(),
                InkWell(
                  onTap: _copy,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          _copied ? FLucideIcons.check : FLucideIcons.copy,
                          size: 12,
                          color: _copied
                              ? tokens.semanticPositive
                              : tokens.inkSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _copied ? '已复制' : '复制',
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: _copied
                                ? tokens.semanticPositive
                                : tokens.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(12),
            child: Text(
              widget.block.code,
              style: type.metaMono.copyWith(
                fontSize: 12.5,
                height: 1.55,
                color: tokens.inkPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoticeBlockView extends StatelessWidget {
  const _NoticeBlockView({required this.block});

  final NoticeBlock block;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            block.kind == NoticeKind.blocked
                ? FLucideIcons.shieldAlert
                : FLucideIcons.info,
            size: 14,
            color: tokens.inkMuted,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              block.text,
              style: type.quoteBody.copyWith(
                color: tokens.inkSecondary,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FallbackBlockView extends StatelessWidget {
  const _FallbackBlockView({required this.block, this.onOpenPostInBrowser});

  final FallbackBlock block;
  final VoidCallback? onOpenPostInBrowser;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderStrong),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            block.text.isEmpty ? '（此区域包含复杂排版内容）' : block.text,
            style: type.quoteBody,
          ),
          if (onOpenPostInBrowser != null) ...<Widget>[
            const SizedBox(height: 8),
            InkWell(
              onTap: onOpenPostInBrowser,
              child: Text(
                '在浏览器中查看原楼 ↗',
                style: type.metaMono.copyWith(
                  color: tokens.accentPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Stateful rich-text renderer that owns and cleanly disposes [TapGestureRecognizer]
/// instances created for linked [TextRun] nodes across widget rebuilds.
class _ManagedInlineRichText extends StatefulWidget {
  const _ManagedInlineRichText({
    required this.postId,
    required this.blockIndex,
    required this.canonicalBlockText,
    required this.inlines,
    required this.baseStyle,
    required this.textAlign,
    required this.isInsideQuote,
    required this.describeReference,
    required this.singleLine,
    required this.onLaunchUrl,
    this.describeInlineForumLink,
    this.selectionTracker,
    this.imageWidgetBuilder,
    this.blockHighlights = const <AnchoredHighlight>[],
    this.expandedHighlightId,
    this.onTapHighlight,
    this.searchHighlightQuery,
    this.isActiveSearchMatchFloor = false,
  });

  final String postId;
  final int blockIndex;
  final String canonicalBlockText;
  final List<Inline> inlines;
  final TextStyle baseStyle;
  final TextAlign textAlign;
  final bool isInsideQuote;
  final ({String label, VoidCallback? onTap}) Function(PostRefInline)
  describeReference;
  final ({String lead, String label, String trail, VoidCallback onTap})?
  Function(TextRun run, Inline? prevInline)?
  describeInlineForumLink;
  final bool singleLine;
  final ValueChanged<String> onLaunchUrl;
  final HighlightSelectionTracker? selectionTracker;
  final ContentImageWidgetBuilder? imageWidgetBuilder;
  final List<AnchoredHighlight> blockHighlights;
  final String? expandedHighlightId;
  final ValueChanged<LocalPostHighlight>? onTapHighlight;
  final String? searchHighlightQuery;
  final bool isActiveSearchMatchFloor;

  @override
  State<_ManagedInlineRichText> createState() => _ManagedInlineRichTextState();
}

class _ManagedInlineRichTextState extends State<_ManagedInlineRichText> {
  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];
  SelectionListenerNotifier? _selectionNotifier;
  List<HighlightRenderSpanSegment> _renderSegments =
      const <HighlightRenderSpanSegment>[];

  @override
  void initState() {
    super.initState();
    _syncSelectionNotifier();
  }

  @override
  void didUpdateWidget(covariant _ManagedInlineRichText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectionTracker != widget.selectionTracker ||
        oldWidget.postId != widget.postId ||
        oldWidget.blockIndex != widget.blockIndex) {
      oldWidget.selectionTracker?.clearBlock(
        oldWidget.postId,
        oldWidget.blockIndex,
      );
      _syncSelectionNotifier();
    }
  }

  void _syncSelectionNotifier() {
    if (widget.selectionTracker != null) {
      _selectionNotifier ??= SelectionListenerNotifier()
        ..addListener(_onBlockSelectionChanged);
    } else if (_selectionNotifier != null) {
      _selectionNotifier!
        ..removeListener(_onBlockSelectionChanged)
        ..dispose();
      _selectionNotifier = null;
    }
  }

  void _onBlockSelectionChanged() {
    final tracker = widget.selectionTracker;
    final notifier = _selectionNotifier;
    if (tracker == null || notifier == null || !notifier.registered) return;
    final details = notifier.selection;
    final range = details.range;
    if (details.status != SelectionStatus.uncollapsed || range == null) {
      tracker.reportBlockSelection(widget.postId, widget.blockIndex, null);
      return;
    }
    final mapped = mapRenderSelectionToCanonicalBlock(
      postId: widget.postId,
      blockIndex: widget.blockIndex,
      canonicalBlockText: widget.canonicalBlockText,
      segments: _renderSegments,
      rawStart: range.startOffset,
      rawEnd: range.endOffset,
    );
    tracker.reportBlockSelection(widget.postId, widget.blockIndex, mapped);
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    widget.selectionTracker?.clearBlock(widget.postId, widget.blockIndex);
    if (_selectionNotifier != null) {
      _selectionNotifier!
        ..removeListener(_onBlockSelectionChanged)
        ..dispose();
      _selectionNotifier = null;
    }
    _disposeRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final searchTerms = _parseSearchTerms(widget.searchHighlightQuery);
    final built = widget.blockHighlights.isEmpty && searchTerms.isEmpty
        ? _buildPlainSpansWithMap(tokens, type)
        : _buildHighlightedSpansWithMap(tokens, type, searchTerms);
    _renderSegments = built.segments;

    Widget richText = EditorialTextRules(
      child: Text.rich(
        TextSpan(style: widget.baseStyle, children: built.spans),
        strutStyle: EditorialTextRules.strut,
        textAlign: widget.textAlign,
        maxLines: widget.singleLine ? 1 : null,
        overflow: widget.singleLine ? TextOverflow.ellipsis : null,
      ),
    );

    if (_selectionNotifier != null &&
        SelectionContainer.maybeOf(context) != null) {
      richText = SelectionListener(
        selectionNotifier: _selectionNotifier!,
        child: richText,
      );
    }
    return richText;
  }

  ({List<InlineSpan> spans, List<HighlightRenderSpanSegment> segments})
  _buildPlainSpansWithMap(DejavuThemeTokens tokens, DejavuTypography type) {
    final spans = <InlineSpan>[];
    final segments = <HighlightRenderSpanSegment>[];
    var canonCursor = 0;
    var renderCursor = 0;
    Inline? prevInline;

    for (final inline in widget.inlines) {
      if (inline is EmojiInline) {
        spans.add(_buildInlineSpan(inline, tokens, type));
        // WidgetSpan occupies 1 U+FFFC code unit in RenderParagraph, 0 in canonical text.
        renderCursor += 1;
        prevInline = inline;
        continue;
      }
      final rawText = _plainTextOfInline(inline);
      final inlineForumLink = inline is TextRun
          ? widget.describeInlineForumLink?.call(inline, prevInline)
          : null;
      if (inlineForumLink != null) {
        final parts = _buildStyledTextSpanParts(
          inline,
          tokens,
          type,
          prevInline: prevInline,
        );
        final linkStart = renderCursor;
        if (inlineForumLink.lead.isNotEmpty) {
          spans.add(TextSpan(text: inlineForumLink.lead));
          renderCursor += inlineForumLink.lead.length;
        }
        spans.add(
          _span(
            inlineForumLink.label,
            parts.style,
            parts.rule,
            recognizer: _newTap(inlineForumLink.onTap),
            mouseCursor: SystemMouseCursors.click,
          ),
        );
        renderCursor += inlineForumLink.label.length;
        if (inlineForumLink.trail.isNotEmpty) {
          spans.add(TextSpan(text: inlineForumLink.trail));
          renderCursor += inlineForumLink.trail.length;
        }
        if (rawText.isNotEmpty) {
          segments.add((
            renderStart: linkStart,
            renderEnd: renderCursor,
            canonicalStart: canonCursor,
            canonicalEnd: canonCursor + rawText.length,
          ));
        }
        canonCursor += rawText.length;
        prevInline = inline;
        continue;
      }
      final span = _buildInlineSpan(inline, tokens, type);
      spans.add(span);
      final renderedLen = span is TextSpan ? (span.text?.length ?? 0) : 1;
      if (rawText.isNotEmpty) {
        segments.add((
          renderStart: renderCursor,
          renderEnd: renderCursor + renderedLen,
          canonicalStart: canonCursor,
          canonicalEnd: canonCursor + rawText.length,
        ));
      }
      canonCursor += rawText.length;
      renderCursor += renderedLen;
      prevInline = inline;
    }
    return (spans: spans, segments: segments);
  }

  ({List<InlineSpan> spans, List<HighlightRenderSpanSegment> segments})
  _buildHighlightedSpansWithMap(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    List<String> searchTerms,
  ) {
    final spans = <InlineSpan>[];
    final segments = <HighlightRenderSpanSegment>[];
    var cursor = 0;
    var renderCursor = 0;
    Inline? prevInline;

    final searchRanges = searchTerms.isEmpty
        ? const <({int start, int end})>[]
        : _findSearchRanges(widget.canonicalBlockText, searchTerms);
    for (final inline in widget.inlines) {
      if (inline is EmojiInline) {
        spans.add(_buildInlineSpan(inline, tokens, type));
        renderCursor += 1;
        prevInline = inline;
        continue;
      }

      final rawText = _plainTextOfInline(inline);
      final runStart = cursor;
      final runEnd = cursor + rawText.length;
      cursor = runEnd;

      if (rawText.isEmpty) {
        prevInline = inline;
        continue;
      }

      final inlineForumLink = inline is TextRun
          ? widget.describeInlineForumLink?.call(inline, prevInline)
          : null;
      final base = _buildStyledTextSpanParts(
        inline,
        tokens,
        type,
        prevInline: prevInline,
      );
      prevInline = inline;
      // Collect split points within [runStart, runEnd].
      final cuts = <int>{runStart, runEnd};
      for (final ah in widget.blockHighlights) {
        final s = ah.startOffset!;
        final e = ah.endOffset!;
        if (e <= runStart || s >= runEnd) continue;
        if (s > runStart && s < runEnd) cuts.add(s);
        if (e > runStart && e < runEnd) cuts.add(e);
      }
      for (final sr in searchRanges) {
        if (sr.end <= runStart || sr.start >= runEnd) continue;
        if (sr.start > runStart && sr.start < runEnd) cuts.add(sr.start);
        if (sr.end > runStart && sr.end < runEnd) cuts.add(sr.end);
      }
      final sortedCuts = cuts.toList()..sort();

      if (inlineForumLink != null && sortedCuts.length == 2) {
        final covering = _primaryCoveringHighlight(runStart, runEnd);
        final isSearchHit = _isCoveredBySearch(searchRanges, runStart, runEnd);
        if (covering == null && !isSearchHit) {
          final linkStart = renderCursor;
          if (inlineForumLink.lead.isNotEmpty) {
            spans.add(TextSpan(text: inlineForumLink.lead));
            renderCursor += inlineForumLink.lead.length;
          }
          spans.add(
            _span(
              inlineForumLink.label,
              base.style,
              base.rule,
              recognizer: _newTap(inlineForumLink.onTap),
              mouseCursor: SystemMouseCursors.click,
            ),
          );
          renderCursor += inlineForumLink.label.length;
          if (inlineForumLink.trail.isNotEmpty) {
            spans.add(TextSpan(text: inlineForumLink.trail));
            renderCursor += inlineForumLink.trail.length;
          }
          segments.add((
            renderStart: linkStart,
            renderEnd: renderCursor,
            canonicalStart: runStart,
            canonicalEnd: runEnd,
          ));
          continue;
        }
      }

      for (var ci = 0; ci < sortedCuts.length - 1; ci++) {
        final segStart = sortedCuts[ci];
        final segEnd = sortedCuts[ci + 1];
        if (segEnd <= segStart) continue;
        final segText = rawText.substring(
          segStart - runStart,
          segEnd - runStart,
        );

        final covering = _primaryCoveringHighlight(segStart, segEnd);
        final isSearchHit = _isCoveredBySearch(searchRanges, segStart, segEnd);
        if (covering == null && !isSearchHit) {
          spans.add(
            _span(
              segText,
              base.style,
              base.rule,
              recognizer: base.onTap == null ? null : _newTap(base.onTap!),
              mouseCursor: base.mouseCursor,
            ),
          );
          segments.add((
            renderStart: renderCursor,
            renderEnd: renderCursor + segText.length,
            canonicalStart: segStart,
            canonicalEnd: segEnd,
          ));
          renderCursor += segText.length;
          continue;
        }
        if (covering == null && isSearchHit) {
          final searchStyle = base.style.copyWith(
            color: widget.isActiveSearchMatchFloor
                ? tokens.inkOnAccent
                : tokens.accentPrimary,
            fontWeight: FontWeight.w700,
          );
          spans.add(
            _span(
              segText,
              searchStyle,
              EditorialTextRule(
                color: base.rule?.color,
                wash: widget.isActiveSearchMatchFloor
                    ? tokens.accentPrimary
                    : tokens.accentPrimarySoft,
              ),
              recognizer: base.onTap == null ? null : _newTap(base.onTap!),
              mouseCursor: base.mouseCursor,
            ),
          );
          segments.add((
            renderStart: renderCursor,
            renderEnd: renderCursor + segText.length,
            canonicalStart: segStart,
            canonicalEnd: segEnd,
          ));
          renderCursor += segText.length;
          continue;
        }

        final hl = covering!.highlight;
        final isExpanded = widget.expandedHighlightId == hl.id;
        final color = hl.isAi ? HighlightColor.c4 : hl.color;
        final brushColor = resolveHighlightBrushColor(tokens, color);
        final washColor = resolveHighlightWashColor(
          tokens,
          color,
          expanded: isExpanded,
        );
        final onTap = widget.onTapHighlight != null
            ? () => widget.onTapHighlight!(hl)
            : base.onTap;

        final underline = EditorialHighlightStyle.underlineMetrics(
          hasNote: hl.hasNote,
          isAi: hl.isAi,
        );
        final ink = hl.isAi
            ? (isExpanded
                  ? EditorialHighlightStyle.expandedAiInk(tokens)
                  : tokens.inkPrimary)
            : base.style.color;
        final hlStyle = base.style.copyWith(
          color: isSearchHit && widget.isActiveSearchMatchFloor
              ? tokens.inkOnAccent
              : (isSearchHit ? tokens.accentPrimary : ink),
          fontWeight: isSearchHit ? FontWeight.w700 : base.style.fontWeight,
        );

        spans.add(
          RuledTextSpan(
            text: segText,
            rule: EditorialTextRule(
              color: brushColor,
              style: underline.style,
              thickness: underline.thickness,
              wash: isSearchHit
                  ? (widget.isActiveSearchMatchFloor
                        ? tokens.accentPrimary
                        : tokens.accentPrimarySoft)
                  : washColor,
            ),
            style: hlStyle,
            recognizer: onTap == null ? null : _newTap(onTap),
            mouseCursor: onTap == null ? null : SystemMouseCursors.click,
          ),
        );
        segments.add((
          renderStart: renderCursor,
          renderEnd: renderCursor + segText.length,
          canonicalStart: segStart,
          canonicalEnd: segEnd,
        ));
        renderCursor += segText.length;
      }
    }

    return (spans: spans, segments: segments);
  }

  AnchoredHighlight? _primaryCoveringHighlight(int segStart, int segEnd) {
    AnchoredHighlight? match;
    for (final ah in widget.blockHighlights) {
      if (ah.startOffset! <= segStart && ah.endOffset! >= segEnd) {
        // Prefer the expanded highlight if overlapping, else latest created.
        if (match == null ||
            ah.highlight.id == widget.expandedHighlightId ||
            (match.highlight.id != widget.expandedHighlightId &&
                ah.highlight.createdAt.isAfter(match.highlight.createdAt))) {
          match = ah;
        }
      }
    }
    return match;
  }

  static List<String> _parseSearchTerms(String? query) {
    if (query == null) return const <String>[];
    final trimmed = query.trim().toLowerCase();
    if (trimmed.isEmpty) return const <String>[];
    return trimmed
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList(growable: false);
  }

  static List<({int start, int end})> _findSearchRanges(
    String text,
    List<String> terms,
  ) {
    if (text.isEmpty || terms.isEmpty) return const <({int start, int end})>[];
    final lower = text.toLowerCase();
    final raw = <({int start, int end})>[];
    for (final term in terms) {
      var idx = 0;
      while (idx < lower.length) {
        final found = lower.indexOf(term, idx);
        if (found == -1) break;
        raw.add((start: found, end: found + term.length));
        idx = found + term.length;
      }
    }
    if (raw.length <= 1) return raw;
    raw.sort((a, b) => a.start.compareTo(b.start));
    final merged = <({int start, int end})>[raw.first];
    for (var i = 1; i < raw.length; i++) {
      final prev = merged.last;
      final cur = raw[i];
      if (cur.start <= prev.end) {
        merged[merged.length - 1] = (
          start: prev.start,
          end: cur.end > prev.end ? cur.end : prev.end,
        );
      } else {
        merged.add(cur);
      }
    }
    return merged;
  }

  static bool _isCoveredBySearch(
    List<({int start, int end})> ranges,
    int segStart,
    int segEnd,
  ) {
    for (final r in ranges) {
      if (r.start <= segStart && r.end >= segEnd) return true;
    }
    return false;
  }

  TapGestureRecognizer _newTap(VoidCallback onTap) {
    final r = TapGestureRecognizer()..onTap = onTap;
    _recognizers.add(r);
    return r;
  }

  String _plainTextOfInline(Inline inline) {
    switch (inline) {
      case TextRun(:final text):
        return text;
      case EmojiInline():
        return '';
      case PostRefInline(:final label, :final authorName):
        return authorName == null || authorName.isEmpty
            ? label
            : '$label $authorName';
      case MentionInline(:final name):
        return '@$name';
      case FallbackInline(:final text):
        return text;
    }
  }

  static TextSpan _span(
    String text,
    TextStyle style,
    EditorialTextRule? rule, {
    GestureRecognizer? recognizer,
    MouseCursor? mouseCursor,
  }) => rule == null
      ? TextSpan(
          text: text,
          style: style,
          recognizer: recognizer,
          mouseCursor: mouseCursor,
        )
      : RuledTextSpan(
          text: text,
          style: style,
          rule: rule,
          recognizer: recognizer,
          mouseCursor: mouseCursor,
        );

  ({
    TextStyle style,
    EditorialTextRule? rule,
    VoidCallback? onTap,
    MouseCursor? mouseCursor,
  })
  _buildStyledTextSpanParts(
    Inline inline,
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    Inline? prevInline,
  }) {
    final baseStyle = widget.baseStyle;
    switch (inline) {
      case TextRun():
        final inlineForumLink = widget.describeInlineForumLink?.call(
          inline,
          prevInline,
        );
        final isLink = inline.href != null || inlineForumLink != null;
        final hasBold = (inline.marks & Marks.bold) != 0;
        final hasItalic = (inline.marks & Marks.italic) != 0;
        final hasUnderline = (inline.marks & Marks.underline) != 0;
        final hasStrike = (inline.marks & Marks.strike) != 0;
        final hasCode = (inline.marks & Marks.code) != 0;
        final hasSupOrSub = (inline.marks & (Marks.sup | Marks.sub)) != 0;
        final fontScale = switch (inline.size) {
          TextSize.small => 0.86,
          TextSize.normal => 1.0,
          TextSize.large => 1.15,
          TextSize.xLarge => 1.30,
        };
        Color? color;
        if (isLink) {
          color = tokens.accentPrimary;
        } else if (inline.color != null) {
          color = adaptForumColor(
            Color(inline.color!),
            widget.isInsideQuote ? tokens.bgSubtle : tokens.bgCanvas,
          );
        }
        final style = baseStyle.copyWith(
          fontFamily: hasCode ? DejavuFonts.mono : baseStyle.fontFamily,
          fontSize:
              (baseStyle.fontSize ?? 15.5) *
              fontScale *
              (hasSupOrSub ? 0.8 : 1.0),
          fontWeight: hasBold
              ? FontWeight.w600
              : (inlineForumLink != null
                    ? FontWeight.w500
                    : baseStyle.fontWeight),
          fontStyle: hasItalic ? FontStyle.italic : baseStyle.fontStyle,
          decoration: hasStrike ? TextDecoration.lineThrough : null,
          decorationColor: color?.withValues(alpha: 0.65),
          color: color,
        );
        return (
          style: style,
          rule: hasUnderline || isLink || hasCode
              ? EditorialTextRule(
                  color: hasUnderline || isLink
                      ? (style.color ?? tokens.inkPrimary).withValues(
                          alpha: color == null ? 1 : 0.65,
                        )
                      : null,
                  wash: hasCode ? tokens.bgSubtle : null,
                )
              : null,
          onTap: inlineForumLink != null
              ? inlineForumLink.onTap
              : (inline.href == null
                    ? null
                    : () => widget.onLaunchUrl(inline.href!)),
          mouseCursor: isLink ? SystemMouseCursors.click : null,
        );
      case PostRefInline():
        final (label: _, :onTap) = widget.describeReference(inline);
        return (
          style: type.metaMono.copyWith(
            color: tokens.accentPrimary,
            fontWeight: FontWeight.w600,
          ),
          rule: null,
          onTap: onTap,
          mouseCursor: onTap == null ? null : SystemMouseCursors.click,
        );
      case MentionInline():
        return (
          style: baseStyle.copyWith(
            color: tokens.accentPrimary,
            fontWeight: FontWeight.w500,
          ),
          rule: null,
          onTap: null,
          mouseCursor: null,
        );
      case FallbackInline():
        return (
          style: type.metaMono.copyWith(color: tokens.inkSecondary),
          rule: EditorialTextRule(wash: tokens.bgSubtle),
          onTap: null,
          mouseCursor: null,
        );
      case EmojiInline():
        return (style: baseStyle, rule: null, onTap: null, mouseCursor: null);
    }
  }

  InlineSpan _buildInlineSpan(
    Inline inline,
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final baseStyle = widget.baseStyle;
    switch (inline) {
      case TextRun():
        final parts = _buildStyledTextSpanParts(inline, tokens, type);
        final recognizer = parts.onTap == null ? null : _newTap(parts.onTap!);
        return _span(
          inline.text,
          parts.style,
          parts.rule,
          recognizer: recognizer,
          mouseCursor: parts.mouseCursor,
        );
      case EmojiInline():
        final smiley = DiscuzSmilies.byId(inline.code);
        return WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: SelectionContainer.disabled(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: smiley != null
                  ? SmileyImage(smiley, size: SmileyImage.readingSize(smiley))
                  : inline.url == null || widget.imageWidgetBuilder != null
                  ? Text(
                      '[${inline.code}]',
                      style: type.metaMono.copyWith(color: tokens.inkMuted),
                    )
                  : SizedBox(
                      width: 20,
                      height: 20,
                      child: ExtendedImage.network(
                        inline.url!,
                        width: 20,
                        height: 20,
                        cache: true,
                        cacheWidth: 64,
                        fit: BoxFit.contain,
                        loadStateChanged: (state) {
                          if (state.extendedImageLoadState ==
                              LoadState.failed) {
                            return Text(
                              '[${inline.code}]',
                              style: type.metaMono.copyWith(
                                fontSize: 10,
                                color: tokens.inkMuted,
                              ),
                            );
                          }
                          if (state.extendedImageLoadState ==
                              LoadState.loading) {
                            return const SizedBox(width: 20, height: 20);
                          }
                          return null;
                        },
                      ),
                    ),
            ),
          ),
        );

      case PostRefInline():
        final (:label, :onTap) = widget.describeReference(inline);
        final recognizer = onTap == null
            ? null
            : (TapGestureRecognizer()..onTap = onTap);
        if (recognizer != null) _recognizers.add(recognizer);
        final author = inline.authorName;
        return TextSpan(
          text: author == null || author.isEmpty ? label : '$label $author',
          style: type.metaMono.copyWith(
            color: tokens.accentPrimary,
            fontWeight: FontWeight.w600,
          ),
          recognizer: recognizer,
          mouseCursor: onTap == null ? null : SystemMouseCursors.click,
        );

      case MentionInline():
        return TextSpan(
          text: '@${inline.name}',
          style: baseStyle.copyWith(
            color: tokens.accentPrimary,
            fontWeight: FontWeight.w500,
          ),
        );

      case FallbackInline():
        final parts = _buildStyledTextSpanParts(inline, tokens, type);
        return _span(inline.text, parts.style, parts.rule);
    }
  }
}
