import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'collapsible_quote_body.dart';
import 'reply_ribbon.dart';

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
    this.onOpenPostInBrowser,
    this.imageWidgetBuilder,
    this.dimImagesInDarkMode = true,
    this.isInsideQuote = false,
    this.imageBaseIndex = 0,
    this.threadId,
    this.replyTargets,
    this.onOpenThreadPost,
    this.onOpenReplyImage,
    this.onOpenReplyInBrowser,
    this.imageTagPrefix,
  });

  final Content content;
  final String postId;
  final ValueChanged<String> onLocatePost;
  final void Function(String heroTag, ImageBlock block) onOpenImage;
  final ValueChanged<String>? onOpenUrl;
  final VoidCallback? onOpenPostInBrowser;
  final ContentImageWidgetBuilder? imageWidgetBuilder;
  final bool dimImagesInDarkMode;
  final bool isInsideQuote;
  final int imageBaseIndex;
  final String? threadId;
  final ReaderReplyTargets? replyTargets;
  final void Function(String threadId, String postId)? onOpenThreadPost;
  final void Function(String heroTag, Post target, String tagPrefix)?
  onOpenReplyImage;
  final ValueChanged<String>? onOpenReplyInBrowser;
  final String? imageTagPrefix;

  static const double maxInlineImageHeight = 480;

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

    var i = 0;
    while (i < blocks.length) {
      final block = blocks[i];

      // Group consecutive ImageBlocks into a smart 2-up gallery grid when width allows.
      if (block is ImageBlock && !isInsideQuote) {
        final run = <({ImageBlock block, String heroTag})>[];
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
          children.add(_buildImageGrid(context, run));
        }
        continue;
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
            children.add(_buildTextBlock(context, block));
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
          children.add(
            _FileBlockView(block: block, onOpenInBrowser: onOpenPostInBrowser),
          );
        case EmbedBlock():
          children.add(
            _SmartVideoEmbedCard(
              block: block,
              onOpen: () => _launchUrl(block.url),
            ),
          );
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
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
            onOpenPostInBrowser: onOpenReplyInBrowser == null
                ? null
                : () => onOpenReplyInBrowser!(target.id),
            imageWidgetBuilder: imageWidgetBuilder,
            dimImagesInDarkMode: dimImagesInDarkMode,
            isInsideQuote: true,
            imageTagPrefix: prefix,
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

  Widget _buildTextBlock(BuildContext context, TextBlock block) {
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

    Widget textWidget = _ManagedInlineRichText(
      inlines: block.inlines,
      baseStyle: blockStyle,
      textAlign: textAlign,
      isInsideQuote: isInsideQuote,
      imageWidgetBuilder: imageWidgetBuilder,
      singleLine: isInsideQuote && isReplyBlock(block),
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
      onLaunchUrl: _launchUrl,
    );

    if (block.list != null) {
      final indent = (block.list!.level.clamp(0, 4) * 16.0) + 4.0;
      textWidget = Padding(
        padding: EdgeInsets.only(left: indent),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 2, right: 8),
              child: Text(
                block.list!.ordered ? '•' : '·',
                style: blockStyle.copyWith(
                  color: tokens.accentEditorial,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Expanded(child: textWidget),
          ],
        ),
      );
    }

    return textWidget;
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
      onOpenImage: onOpenImage,
      onOpenUrl: onOpenUrl,
      onOpenPostInBrowser: onOpenPostInBrowser,
      imageWidgetBuilder: imageWidgetBuilder,
      isInsideQuote: true,
      imageBaseIndex: childImageBase,
      dimImagesInDarkMode: dimImagesInDarkMode,
    );

    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border(
          left: BorderSide(
            color: canLocate ? tokens.accentEditorial : tokens.borderStrong,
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
                  Icon(FLucideIcons.quote, size: 12, color: tokens.inkTertiary),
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
                            color: tokens.accentEditorial,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          FLucideIcons.arrowUpRight,
                          size: 11,
                          color: tokens.accentEditorial,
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
    String heroTag,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : DejavuThemeTokens.maxReadingWidth;

        double slotWidth = maxW;
        double slotHeight;
        bool isClampedTall = false;

        if (block.width != null &&
            block.height != null &&
            block.width! > 0 &&
            block.height! > 0) {
          final naturalW = block.width!.toDouble();
          final naturalH = block.height!.toDouble();
          slotWidth = naturalW < maxW ? naturalW : maxW;
          final rawH = slotWidth * (naturalH / naturalW);
          if (rawH > maxInlineImageHeight) {
            slotHeight = maxInlineImageHeight;
            isClampedTall = true;
          } else {
            slotHeight = rawH.clamp(120.0, maxInlineImageHeight);
          }
        } else {
          // Unknown dimensions: lock deterministic 16:10 slot to prevent vertical layout shift.
          slotHeight = (maxW * 0.62).clamp(180.0, 360.0);
        }

        return Align(
          alignment: Alignment.centerLeft,
          child: _FixedSlotImageCard(
            block: block,
            heroTag: heroTag,
            slotWidth: slotWidth,
            slotHeight: slotHeight,
            isClampedTall: isClampedTall,
            dimImagesInDarkMode: dimImagesInDarkMode,
            containFit: block.width == null || block.height == null,
            onTap: () => onOpenImage(heroTag, block),
            imageWidgetBuilder: imageWidgetBuilder,
          ),
        );
      },
    );
  }

  Widget _buildImageGrid(
    BuildContext context,
    List<({ImageBlock block, String heroTag})> items,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : DejavuThemeTokens.maxReadingWidth;
        final columns = maxW >= 460 ? 2 : 1;
        if (columns == 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (var i = 0; i < items.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(height: 10),
                _buildSingleImage(context, items[i].block, items[i].heroTag),
              ],
            ],
          );
        }

        const gap = 8.0;
        final tileW = (maxW - gap) / 2;
        final tileH = (tileW * 0.72).clamp(160.0, 260.0);

        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: <Widget>[
            for (final entry in items)
              _FixedSlotImageCard(
                block: entry.block,
                heroTag: entry.heroTag,
                slotWidth: tileW,
                slotHeight: tileH,
                isClampedTall: false,
                dimImagesInDarkMode: dimImagesInDarkMode,
                onTap: () => onOpenImage(entry.heroTag, entry.block),
                imageWidgetBuilder: imageWidgetBuilder,
              ),
          ],
        );
      },
    );
  }
}

class _FixedSlotImageCard extends StatelessWidget {
  const _FixedSlotImageCard({
    required this.block,
    required this.heroTag,
    required this.slotWidth,
    required this.slotHeight,
    required this.isClampedTall,
    required this.onTap,
    required this.dimImagesInDarkMode,
    this.containFit = false,
    this.imageWidgetBuilder,
  });

  final ImageBlock block;
  final String heroTag;
  final double slotWidth;
  final double slotHeight;
  final bool isClampedTall;
  final bool dimImagesInDarkMode;
  final bool containFit;
  final VoidCallback onTap;
  final ContentImageWidgetBuilder? imageWidgetBuilder;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    // Nearby window widths share a decoded image. Layout still tracks every pixel.
    final decodeWidth = ((slotWidth * dpr / 64).ceil() * 64).clamp(160, 2048);

    final dim = dimImagesInDarkMode && tokens.isDark;

    Widget imagePixels(Widget child) => dim
        ? ColorFiltered(
            colorFilter: DejavuThemeTokens.darkPhotoFilter,
            child: child,
          )
        : child;
    final imageContent = imageWidgetBuilder != null
        ? imagePixels(
            imageWidgetBuilder!(context, block, slotWidth, slotHeight),
          )
        : ExtendedImage.network(
            block.thumbUrl ?? block.url,
            width: slotWidth,
            height: slotHeight,
            fit: containFit ? BoxFit.contain : BoxFit.cover,
            alignment: isClampedTall ? Alignment.topCenter : Alignment.center,
            cache: true,
            cacheWidth: decodeWidth,
            loadStateChanged: (state) {
              switch (state.extendedImageLoadState) {
                case LoadState.loading:
                  return EditorialPulseSkeleton(
                    width: slotWidth,
                    height: slotHeight,
                    borderRadius: 0,
                  );
                case LoadState.failed:
                  return Container(
                    width: slotWidth,
                    height: slotHeight,
                    color: tokens.bgSubtle,
                    alignment: Alignment.center,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          FLucideIcons.imageOff,
                          size: 20,
                          color: tokens.inkTertiary,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '图片加载失败 · 点击在画廊重试',
                          style: type.metaMono.copyWith(
                            color: tokens.inkTertiary,
                          ),
                        ),
                      ],
                    ),
                  );
                case LoadState.completed:
                  return dim ? imagePixels(state.completedWidget) : null;
              }
            },
          );

    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: Container(
            width: slotWidth,
            height: slotHeight,
            decoration: BoxDecoration(
              color: tokens.bgSubtle,
              border: Border.all(color: tokens.borderHairline),
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                Hero(
                  tag: heroTag,
                  // Blend the cropped thumbnail into the full-color, fitted
                  // gallery image. The route animation runs in reverse on pop.
                  flightShuttleBuilder: dim
                      ? (_, animation, direction, from, to) {
                          final push = direction == HeroFlightDirection.push;
                          final reader = (push ? from : to).widget as Hero;
                          final gallery = (push ? to : from).widget as Hero;
                          return Stack(
                            fit: StackFit.expand,
                            children: [
                              reader.child,
                              FadeTransition(
                                opacity: animation,
                                child: ColoredBox(
                                  color: tokens.scrimGallery.withValues(
                                    alpha: 1,
                                  ),
                                  child: gallery.child,
                                ),
                              ),
                            ],
                          );
                        }
                      : null,
                  child: imageContent,
                ),
                if (isClampedTall) ...<Widget>[
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 64,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.68),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 10,
                    bottom: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rPill,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(
                            FLucideIcons.maximize2,
                            size: 11,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '长图 · 点击展开',
                            style: type.metaMono.copyWith(
                              fontSize: 10.5,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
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
        const Color(0xFFD64579),
        FLucideIcons.play,
      ),
      VideoPlatform.youtube => (
        'YOUTUBE',
        const Color(0xFFCC2B2B),
        FLucideIcons.play,
      ),
      VideoPlatform.douyin => (
        'DOUYIN',
        tokens.inkPrimary,
        FLucideIcons.clapperboard,
      ),
      VideoPlatform.directVideo => (
        'VIDEO STREAM',
        tokens.accentEditorial,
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
                            color: tokens.inkTertiary,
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
              border: Border(bottom: BorderSide(color: tokens.borderHairline)),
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
                              ? tokens.semanticTrade
                              : tokens.inkSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _copied ? '已复制' : '复制',
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: _copied
                                ? tokens.semanticTrade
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

class _FileBlockView extends StatelessWidget {
  const _FileBlockView({required this.block, this.onOpenInBrowser});

  final FileBlock block;
  final VoidCallback? onOpenInBrowser;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final sizeLabel = block.sizeBytes == null
        ? '附件'
        : _formatBytes(block.sizeBytes!);

    return DejavuSurface(
      color: tokens.bgSubtle,
      borderRadius: DejavuThemeTokens.rSm,
      child: InkWell(
        onTap: onOpenInBrowser,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: <Widget>[
              Icon(
                FLucideIcons.paperclip,
                size: 15,
                color: tokens.inkSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      block.filename,
                      style: type.uiLabel.copyWith(fontWeight: FontWeight.w500),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(sizeLabel, style: type.metaMono),
                  ],
                ),
              ),
              if (onOpenInBrowser != null)
                Icon(
                  FLucideIcons.externalLink,
                  size: 14,
                  color: tokens.inkTertiary,
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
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
        border: Border.all(color: tokens.borderHairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            block.kind == NoticeKind.blocked
                ? FLucideIcons.shieldAlert
                : FLucideIcons.info,
            size: 14,
            color: tokens.inkTertiary,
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
                  color: tokens.accentEditorial,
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
    required this.inlines,
    required this.baseStyle,
    required this.textAlign,
    required this.isInsideQuote,
    required this.describeReference,
    required this.singleLine,
    required this.onLaunchUrl,
    this.imageWidgetBuilder,
  });

  final List<Inline> inlines;
  final TextStyle baseStyle;
  final TextAlign textAlign;
  final bool isInsideQuote;
  final ({String label, VoidCallback? onTap}) Function(PostRefInline)
  describeReference;
  final bool singleLine;
  final ValueChanged<String> onLaunchUrl;
  final ContentImageWidgetBuilder? imageWidgetBuilder;

  @override
  State<_ManagedInlineRichText> createState() => _ManagedInlineRichTextState();
}

class _ManagedInlineRichTextState extends State<_ManagedInlineRichText> {
  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final spans = <InlineSpan>[
      for (final inline in widget.inlines)
        _buildInlineSpan(inline, tokens, type),
    ];

    return Text.rich(
      TextSpan(style: widget.baseStyle, children: spans),
      textAlign: widget.textAlign,
      maxLines: widget.singleLine ? 1 : null,
      overflow: widget.singleLine ? TextOverflow.ellipsis : null,
    );
  }

  InlineSpan _buildInlineSpan(
    Inline inline,
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final baseStyle = widget.baseStyle;
    switch (inline) {
      case TextRun():
        final hasBold = (inline.marks & Marks.bold) != 0;
        final hasItalic = (inline.marks & Marks.italic) != 0;
        final hasUnderline = (inline.marks & Marks.underline) != 0;
        final hasStrike = (inline.marks & Marks.strike) != 0;
        final hasCode = (inline.marks & Marks.code) != 0;
        final hasSupOrSub = (inline.marks & (Marks.sup | Marks.sub)) != 0;

        final decorations = <TextDecoration>[
          if (hasUnderline || inline.href != null) TextDecoration.underline,
          if (hasStrike) TextDecoration.lineThrough,
        ];

        final fontScale = switch (inline.size) {
          TextSize.small => 0.86,
          TextSize.normal => 1.0,
          TextSize.large => 1.15,
          TextSize.xLarge => 1.30,
        };

        Color? color;
        if (inline.href != null) {
          color = tokens.accentEditorial;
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
          fontWeight: hasBold ? FontWeight.w600 : baseStyle.fontWeight,
          fontStyle: hasItalic ? FontStyle.italic : baseStyle.fontStyle,
          decoration: decorations.isEmpty
              ? null
              : TextDecoration.combine(decorations),
          decorationColor: color?.withValues(alpha: 0.65),
          color: color,
          backgroundColor: hasCode ? tokens.bgSubtle : null,
        );

        TapGestureRecognizer? recognizer;
        if (inline.href != null) {
          recognizer = TapGestureRecognizer()
            ..onTap = () => widget.onLaunchUrl(inline.href!);
          _recognizers.add(recognizer);
        }

        return TextSpan(
          text: inline.text,
          style: style,
          recognizer: recognizer,
        );

      case EmojiInline():
        return WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: inline.url == null || widget.imageWidgetBuilder != null
                ? Text(
                    '[${inline.code}]',
                    style: type.metaMono.copyWith(color: tokens.inkTertiary),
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
                        if (state.extendedImageLoadState == LoadState.failed) {
                          return Text(
                            '[${inline.code}]',
                            style: type.metaMono.copyWith(
                              fontSize: 10,
                              color: tokens.inkTertiary,
                            ),
                          );
                        }
                        if (state.extendedImageLoadState == LoadState.loading) {
                          return const SizedBox(width: 20, height: 20);
                        }
                        return null;
                      },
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
            color: tokens.accentEditorial,
            fontWeight: FontWeight.w600,
          ),
          recognizer: recognizer,
          mouseCursor: onTap == null ? null : SystemMouseCursors.click,
        );

      case MentionInline():
        return TextSpan(
          text: '@${inline.name}',
          style: baseStyle.copyWith(
            color: tokens.accentEditorial,
            fontWeight: FontWeight.w500,
          ),
        );

      case FallbackInline():
        return TextSpan(
          text: inline.text,
          style: type.metaMono.copyWith(
            color: tokens.inkSecondary,
            backgroundColor: tokens.bgSubtle,
          ),
        );
    }
  }
}
