import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart'
    show DiscuzForumLinkParser;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../features/gallery/image_gallery_page.dart';
import '../features/profile/member_dossier_sheet.dart';
import '../features/reader/content_view.dart';
import '../features/reader/thread_peek_sheet.dart';
import 'providers.dart';

/// How an internal forum link should be presented when activated.
enum ForumLinkOpenMode {
  /// Default Plan C1 behavior: open the C1 peek drawer first so the reader
  /// stays in context, with a single-tap promotion into full reading.
  peek,

  /// Open directly into the full reader / board / member view (used for
  /// Command Palette / Unified Search Enter and explicit "直达 →" buttons).
  direct,
}

/// Resolves [rawUrl] using the active [ForumAdapter] if it implements
/// [ForumLinkResolver], returning `null` for external or unsupported URLs.
ForumLinkTarget? resolveActiveForumLink(
  WidgetRef ref,
  String rawUrl, {
  bool allowEmbeddedUrl = false,
}) => resolveActiveForumLinkFromContainer(
  ProviderScope.containerOf(ref.context, listen: false),
  rawUrl,
  allowEmbeddedUrl: allowEmbeddedUrl,
);

ForumLinkTarget? resolveActiveForumLinkFromContainer(
  ProviderContainer container,
  String rawUrl, {
  bool allowEmbeddedUrl = false,
}) {
  try {
    final adapter = container.read(forumAdapterProvider);
    if (adapter is ForumLinkResolver) {
      final direct = (adapter as ForumLinkResolver).resolveForumLink(rawUrl);
      if (direct != null) return direct;
      if (allowEmbeddedUrl) {
        final extracted = DiscuzForumLinkParser.parseLoose(rawUrl);
        if (extracted != null) {
          return (adapter as ForumLinkResolver).resolveForumLink(
                extracted.canonicalUri.toString(),
              ) ??
              extracted;
        }
      }
    }
  } catch (_) {
    // Minimal widget tests (e.g. CommandPalette without AppDependencies) omit adapter override.
  }
  return null;
}

/// Builds the [ThreadSelection] for a [ThreadLinkTarget], strictly respecting
/// the user's `resumeReadingPosition` setting when the link does not carry an
/// explicit post/page/lastPage locator.
Future<ThreadSelection> buildThreadSelectionForLink(
  WidgetRef ref,
  ThreadLinkTarget target, {
  CachedThreadLinkMeta? cachedMeta,
}) => buildThreadSelectionForLinkFromContainer(
  ProviderScope.containerOf(ref.context, listen: false),
  target,
  cachedMeta: cachedMeta,
);

Future<ThreadSelection> buildThreadSelectionForLinkFromContainer(
  ProviderContainer container,
  ThreadLinkTarget target, {
  CachedThreadLinkMeta? cachedMeta,
}) async {
  PageLocator locator;
  if (target.postId != null && target.postId!.isNotEmpty) {
    locator = ContainingPost(target.postId!);
  } else if (target.lastPage) {
    locator = const LastPage();
  } else if (target.page != null && target.page! > 1) {
    locator = PageNumber(target.page!);
  } else {
    final resume = container.read(appSettingsProvider).resumeReadingPosition;
    String? lastReadPostId = cachedMeta?.lastReadPostId;
    if (resume && lastReadPostId == null) {
      try {
        final progress = await container
            .read(forumRepositoryProvider)
            .loadReadProgress(target.threadId);
        lastReadPostId = progress?.lastReadPostId;
      } catch (_) {}
    }
    locator = (resume && lastReadPostId != null && lastReadPostId.isNotEmpty)
        ? ContainingPost(lastReadPostId)
        : const PageNumber(1);
  }

  return ThreadSelection(
    threadId: target.threadId,
    locator: locator,
    initialTitle: cachedMeta?.title,
    boardId: cachedMeta?.boardId,
    replyCount: cachedMeta?.replyCount,
    filterAuthorId: target.authorId,
    spotlightOnEnter: target.postId != null && target.postId!.isNotEmpty,
  );
}

/// Unified entry point for opening any URL inside Dejavu.
///
/// - Recognizes all supported internal forum targets (`viewthread.php`,
///   `redirect.php`, `gotopost.php`, pseudo-static `thread-*.html` /
///   `forum-*.html`, `forumdisplay.php`, `space.php`, and legacy `hi-pda.com`).
/// - Same-thread post anchors invoke [onLocateSameThreadPost] directly.
/// - Threads follow [mode]: [ForumLinkOpenMode.peek] shows the C1 peek drawer
///   first; [ForumLinkOpenMode.direct] enters full reading immediately.
/// - Unsupported forum endpoints and external URLs fall back cleanly to
///   `launchUrl(..., LaunchMode.externalApplication)`.
Future<bool> handleForumOrExternalUrl(
  BuildContext context,
  WidgetRef ref,
  String rawUrl, {
  ForumLinkOpenMode mode = ForumLinkOpenMode.peek,
  String? currentThreadId,
  Future<void> Function(String postId)? onLocateSameThreadPost,
  Future<void> Function(ThreadLinkTarget target)? onNavigateSameThread,
  ReaderHistoryEntry? pushOrigin,
  ValueChanged<ThreadSelection>? onOpenThreadOverride,
  String? sourceLabel,
  CachedThreadLinkMeta? cachedMeta,
  ContentImageWidgetBuilder? imageWidgetBuilder,
  GalleryImageWidgetBuilder? galleryImageBuilder,
}) async {
  final target = resolveActiveForumLink(ref, rawUrl);
  if (target == null) {
    await _launchExternalFallback(rawUrl);
    return false;
  }

  return openResolvedForumLink(
    context,
    ref,
    target,
    mode: mode,
    currentThreadId: currentThreadId,
    onLocateSameThreadPost: onLocateSameThreadPost,
    onNavigateSameThread: onNavigateSameThread,
    pushOrigin: pushOrigin,
    onOpenThreadOverride: onOpenThreadOverride,
    sourceLabel: sourceLabel,
    cachedMeta: cachedMeta,
    imageWidgetBuilder: imageWidgetBuilder,
    galleryImageBuilder: galleryImageBuilder,
  );
}

/// Dispatches an already-parsed [ForumLinkTarget] inside the app.
Future<bool> openResolvedForumLink(
  BuildContext context,
  WidgetRef ref,
  ForumLinkTarget target, {
  ForumLinkOpenMode mode = ForumLinkOpenMode.peek,
  String? currentThreadId,
  int? targetFloor,
  Future<void> Function(String postId)? onLocateSameThreadPost,
  Future<void> Function(ThreadLinkTarget target)? onNavigateSameThread,
  ReaderHistoryEntry? pushOrigin,
  ValueChanged<ThreadSelection>? onOpenThreadOverride,
  String? sourceLabel,
  CachedThreadLinkMeta? cachedMeta,
  ContentImageWidgetBuilder? imageWidgetBuilder,
  GalleryImageWidgetBuilder? galleryImageBuilder,
}) => openResolvedForumLinkWithContainer(
  context,
  ProviderScope.containerOf(context, listen: false),
  target,
  mode: mode,
  currentThreadId: currentThreadId,
  targetFloor: targetFloor,
  onLocateSameThreadPost: onLocateSameThreadPost,
  onNavigateSameThread: onNavigateSameThread,
  pushOrigin: pushOrigin,
  onOpenThreadOverride: onOpenThreadOverride,
  sourceLabel: sourceLabel,
  cachedMeta: cachedMeta,
  imageWidgetBuilder: imageWidgetBuilder,
  galleryImageBuilder: galleryImageBuilder,
);

/// Container-based variant safe to call from non-Consumer widgets (such as
/// [AiEditorialMarkdownView]) or after closing a modal without touching a
/// disposed [WidgetRef].
Future<bool> openResolvedForumLinkWithContainer(
  BuildContext context,
  ProviderContainer container,
  ForumLinkTarget target, {
  ForumLinkOpenMode mode = ForumLinkOpenMode.peek,
  String? currentThreadId,
  int? targetFloor,
  Future<void> Function(String postId)? onLocateSameThreadPost,
  Future<void> Function(ThreadLinkTarget target)? onNavigateSameThread,
  ReaderHistoryEntry? pushOrigin,
  ValueChanged<ThreadSelection>? onOpenThreadOverride,
  String? sourceLabel,
  CachedThreadLinkMeta? cachedMeta,
  ContentImageWidgetBuilder? imageWidgetBuilder,
  GalleryImageWidgetBuilder? galleryImageBuilder,
}) async {
  final navHandle = container.read(forumLinkNavigationHandleProvider);

  void openThreadFull(ThreadSelection selection) {
    if (onOpenThreadOverride != null) {
      if (pushOrigin != null && selection.threadId != currentThreadId) {
        container.read(readerHistoryStackProvider.notifier).push(pushOrigin);
      }
      onOpenThreadOverride(selection);
      return;
    }
    if (navHandle.openThread != null) {
      navHandle.openThread!(
        selection,
        pushOrigin: selection.threadId == currentThreadId ? null : pushOrigin,
      );
      return;
    }
    if (pushOrigin != null && selection.threadId != currentThreadId) {
      container.read(readerHistoryStackProvider.notifier).push(pushOrigin);
    }
    container.read(selectedThreadProvider.notifier).select(selection);
  }

  switch (target) {
    case ThreadLinkTarget():
      // Same-thread explicit post link → smooth in-thread locate.
      if (currentThreadId != null && target.threadId == currentThreadId) {
        if (target.postId != null &&
            target.postId!.isNotEmpty &&
            onLocateSameThreadPost != null) {
          unawaited(HapticFeedback.selectionClick());
          await onLocateSameThreadPost(target.postId!);
          return true;
        }
        // Same-thread page / lastPage / authorId / bare tid link → navigate in place
        // instead of popping a redundant self-peek drawer.
        if (onNavigateSameThread != null) {
          unawaited(HapticFeedback.selectionClick());
          await onNavigateSameThread(target);
          return true;
        }
      }

      // If this thread belongs to a root board currently hidden by the user,
      // route safely into the C1 peek drawer (showing the hidden-board strip
      // with one-tap "重新启用") instead of silently mutating subscriptions.
      var forcePeekForHiddenBoard = false;
      if (mode == ForumLinkOpenMode.direct) {
        final knownBoardId =
            cachedMeta?.boardId ??
            (await container
                    .read(forumRepositoryProvider)
                    .cachedThread(target.threadId))
                ?.boardId;
        if (knownBoardId != null && knownBoardId.isNotEmpty) {
          final isVisible = container.read(isBoardVisibleProvider);
          if (!isVisible(knownBoardId)) {
            forcePeekForHiddenBoard = true;
          }
        }
      }

      if (mode == ForumLinkOpenMode.direct && !forcePeekForHiddenBoard) {
        final selection = await buildThreadSelectionForLinkFromContainer(
          container,
          target,
          cachedMeta: cachedMeta,
        );
        if (!context.mounted) return true;
        openThreadFull(selection);
        return true;
      }

      if (!context.mounted) return true;
      unawaited(HapticFeedback.selectionClick());
      await showThreadPeekSheet(
        context,
        target: target,
        targetFloor: targetFloor,
        sourceLabel: sourceLabel,
        cachedMeta: cachedMeta,
        imageWidgetBuilder: imageWidgetBuilder,
        galleryImageBuilder: galleryImageBuilder,
        onEnterFullThread: openThreadFull,
        onOpenNestedUrl: (sheetContext, nestedUrl, dismissPeek) async {
          final nestedTarget = resolveActiveForumLinkFromContainer(
            container,
            nestedUrl,
          );
          if (nestedTarget == null) {
            await _launchExternalFallback(nestedUrl);
            return;
          }
          if (nestedTarget is BoardLinkTarget) {
            dismissPeek();
            if (!context.mounted) return;
            await openResolvedForumLinkWithContainer(
              context,
              container,
              nestedTarget,
              mode: ForumLinkOpenMode.direct,
              pushOrigin: pushOrigin,
              onOpenThreadOverride: onOpenThreadOverride,
              sourceLabel: '速览内链接',
              imageWidgetBuilder: imageWidgetBuilder,
              galleryImageBuilder: galleryImageBuilder,
            );
            return;
          }
          if (nestedTarget is MemberLinkTarget) {
            if (!sheetContext.mounted) return;
            await openResolvedForumLinkWithContainer(
              sheetContext,
              container,
              nestedTarget,
              mode: ForumLinkOpenMode.direct,
              pushOrigin: pushOrigin,
              onOpenThreadOverride: (selection) {
                dismissPeek();
                openThreadFull(selection);
              },
              sourceLabel: '速览内链接',
              imageWidgetBuilder: imageWidgetBuilder,
              galleryImageBuilder: galleryImageBuilder,
            );
            return;
          }
          // Nested thread/post link: handled in-place by ThreadPeekSheet stack when
          // ThreadLinkTarget; resolve PostOnlyLinkTarget then delegate back.
          if (nestedTarget is PostOnlyLinkTarget) {
            final repo = container.read(forumRepositoryProvider);
            try {
              final resolved = await repo.resolveRemotePostLocation(
                nestedTarget.postId,
              );
              if (resolved != null && sheetContext.mounted) {
                final resolvedThread = ThreadLinkTarget(
                  canonicalUri: nestedTarget.canonicalUri,
                  threadId: resolved.threadId,
                  postId: nestedTarget.postId,
                  page: resolved.page,
                );
                dismissPeek();
                if (!context.mounted) return;
                await openResolvedForumLinkWithContainer(
                  context,
                  container,
                  resolvedThread,
                  mode: ForumLinkOpenMode.peek,
                  pushOrigin: pushOrigin,
                  onOpenThreadOverride: onOpenThreadOverride,
                  sourceLabel: '速览内链接',
                  imageWidgetBuilder: imageWidgetBuilder,
                  galleryImageBuilder: galleryImageBuilder,
                );
                return;
              }
            } catch (_) {}
            await _launchExternalFallback(nestedTarget.canonicalUri.toString());
            return;
          }
          // Fallback for ThreadLinkTarget if not handled in-place.
          dismissPeek();
          if (!context.mounted) return;
          await openResolvedForumLinkWithContainer(
            context,
            container,
            nestedTarget,
            mode: ForumLinkOpenMode.peek,
            pushOrigin: pushOrigin,
            onOpenThreadOverride: onOpenThreadOverride,
            sourceLabel: '速览内链接',
            imageWidgetBuilder: imageWidgetBuilder,
            galleryImageBuilder: galleryImageBuilder,
          );
        },
      );
      return true;

    case PostOnlyLinkTarget():
      final repo = container.read(forumRepositoryProvider);
      try {
        final resolved = await repo.resolveRemotePostLocation(target.postId);
        if (resolved != null && context.mounted) {
          final threadTarget = ThreadLinkTarget(
            canonicalUri: target.canonicalUri,
            threadId: resolved.threadId,
            postId: target.postId,
            page: resolved.page,
          );
          return await openResolvedForumLinkWithContainer(
            context,
            container,
            threadTarget,
            mode: mode,
            currentThreadId: currentThreadId,
            onLocateSameThreadPost: onLocateSameThreadPost,
            onNavigateSameThread: onNavigateSameThread,
            pushOrigin: pushOrigin,
            onOpenThreadOverride: onOpenThreadOverride,
            sourceLabel: sourceLabel,
            imageWidgetBuilder: imageWidgetBuilder,
            galleryImageBuilder: galleryImageBuilder,
          );
        }
      } catch (_) {}
      // Graceful degradation when offline or adapter lacks post resolution.
      await _launchExternalFallback(target.canonicalUri.toString());
      return false;

    case BoardLinkTarget():
      final catalog = container.read(boardCatalogProvider);
      final siteId = container.read(forumRepositoryProvider).siteId;
      final rootId = catalog.rootOf(target.boardId);
      final isVisible = container.read(isBoardVisibleProvider);
      if (!isVisible(target.boardId)) {
        if (!context.mounted) return false;
        final boardName = catalog.label(rootId);
        final confirmed = await showEditorialAdaptiveSheet<bool>(
          context: context,
          builder: (sheetCtx, _) {
            final tokens = DejavuThemeTokens.of(sheetCtx);
            final type = DejavuTypography.of(sheetCtx);
            return EditorialSheetContainer(
              title: '版块当前已隐藏',
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      '「$boardName」当前已隐藏。是否重新启用该版块并前往浏览？',
                      style: type.uiLabel.copyWith(
                        fontSize: 13.5,
                        height: 1.5,
                        color: tokens.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.end,
                      children: <Widget>[
                        EditorialButton(
                          key: const Key('hidden_board_prompt_cancel'),
                          label: '取消',
                          variant: EditorialButtonVariant.subtle,
                          compact: true,
                          onPressed: () => Navigator.of(sheetCtx).pop(false),
                        ),
                        EditorialButton(
                          key: const Key('hidden_board_prompt_enable'),
                          label: '临时启用并前往',
                          variant: EditorialButtonVariant.primary,
                          compact: true,
                          onPressed: () => Navigator.of(sheetCtx).pop(true),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
        if (confirmed != true) return false;
        unawaited(HapticFeedback.selectionClick());
        await container
            .read(appSettingsProvider.notifier)
            .setBoardEnabled(siteId, rootId, true, catalog);
      }
      final sortMode = switch (target.mode) {
        'digest' => FeedSortMode.digest,
        'hot' => FeedSortMode.hot,
        _ => null,
      };
      if (navHandle.openBoard != null) {
        navHandle.openBoard!(target.boardId, mode: sortMode);
      } else {
        container.read(activeParentBoardProvider.notifier).set(rootId);
        container
            .read(activeSubforumIdProvider.notifier)
            .set(rootId == target.boardId ? null : target.boardId);
        container
            .read(activeSubforumNameProvider.notifier)
            .set(
              rootId == target.boardId ? null : catalog.label(target.boardId),
            );
        if (sortMode != null) {
          container.read(activeFeedModeProvider.notifier).set(sortMode);
        }
        container.read(activeNavTabProvider.notifier).set(0);
      }
      return true;
    case MemberLinkTarget():
      final uid = target.userId;
      if (uid != null && uid.isNotEmpty) {
        if (!context.mounted) return true;
        unawaited(HapticFeedback.selectionClick());
        await showMemberDossier(
          context,
          userId: uid,
          username: target.username ?? 'UID $uid',
          onOpenThread: openThreadFull,
          onOpenTopics: navHandle.openMemberTopics,
        );
        return true;
      }
      // Username-only space.php cannot be fetched without uid → browser fallback.
      await _launchExternalFallback(target.canonicalUri.toString());
      return false;
  }
}

/// Formats a concise human-readable title + subtitle for a parsed
/// [ForumLinkTarget] (used by Unified Search and Command Palette URL paste).
({String badge, String title, String subtitle}) describeForumLinkTarget(
  ForumLinkTarget target, {
  required BoardCatalog catalog,
  CachedThreadLinkMeta? cachedMeta,
}) {
  switch (target) {
    case ThreadLinkTarget():
      final hasMeta = cachedMeta != null && cachedMeta.title.isNotEmpty;
      final title = hasMeta ? cachedMeta.title : '站内主题 #${target.threadId}';
      final details = <String>[
        if (hasMeta) catalog.label(cachedMeta.boardId),
        if (hasMeta) '${cachedMeta.replyCount} 回复',
        if (target.postId != null) '定位 pid=${target.postId}',
        if (target.lastPage) '直达末页',
        if (target.page != null && target.page! > 1) '第 ${target.page} 页',
        if (target.authorId != null) '只看作者 ${target.authorId}',
      ];
      return (
        badge: hasMeta ? '站内主题 · 已缓存' : '站内主题',
        title: title,
        subtitle: details.isEmpty
            ? target.canonicalUri.toString()
            : details.join(' · '),
      );
    case PostOnlyLinkTarget():
      return (
        badge: '站内楼层',
        title: '定位帖子楼层 #pid${target.postId}',
        subtitle: target.canonicalUri.toString(),
      );
    case BoardLinkTarget():
      final label = catalog.label(target.boardId);
      final modeText = switch (target.mode) {
        'digest' => ' · 精华',
        'hot' => ' · 热门',
        _ => '',
      };
      return (
        badge: '站内版块',
        title: '前往「$label」$modeText',
        subtitle: 'fid=${target.boardId}',
      );
    case MemberLinkTarget():
      return (
        badge: '站内成员',
        title: target.username != null
            ? '查看成员「${target.username}」档案'
            : '查看成员 UID ${target.userId} 档案',
        subtitle: target.canonicalUri.toString(),
      );
  }
}

Future<void> _launchExternalFallback(String rawUrl) async {
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {}
}
