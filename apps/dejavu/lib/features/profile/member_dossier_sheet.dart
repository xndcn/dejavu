import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/providers.dart';
import 'profile_widgets.dart';

/// Opens the two-stage progressive Member Dossier for another forum user:
/// - Compact mobile (<760px): architectural `DraggableScrollableSheet`
/// - Medium/Expanded desktop (>=760px): right-docked 420px editorial drawer (dismissible via Esc/scrim)
Future<void> showMemberDossier(
  BuildContext context, {
  required String userId,
  required String username,
  required ValueChanged<ThreadSelection> onOpenThread,
  ValueChanged<MemberTopics>? onOpenTopics,
  AuthorPreview? initialPreview,
  int? floorsInCurrentThread,
  VoidCallback? onFilterOnlyAuthor,
}) {
  final width = MediaQuery.sizeOf(context).width;
  final isWide = width >= DejavuThemeTokens.mediumBreakpoint;
  final tokens = DejavuThemeTokens.of(context);

  if (!isWide) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ClipRRect(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(DejavuThemeTokens.rLg),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tokens.bgCanvas,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(DejavuThemeTokens.rLg),
            ),
            border: Border(
              top: BorderSide(
                color: tokens.isDark
                    ? tokens.borderStrong
                    : tokens.borderHairline,
              ),
            ),
          ),
          child: DraggableScrollableSheet(
            initialChildSize: 0.70,
            minChildSize: 0.42,
            maxChildSize: 0.94,
            expand: false,
            builder: (context, scrollController) => Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 4),
                  child: Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: tokens.borderStrong,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rPill,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: MemberDossierView(
                    onOpenTopics: onOpenTopics,
                    userId: userId,
                    username: username,
                    initialPreview: initialPreview,
                    floorsInCurrentThread: floorsInCurrentThread,
                    scrollController: scrollController,
                    onFilterOnlyAuthor: onFilterOnlyAuthor == null
                        ? null
                        : () {
                            Navigator.of(ctx).pop();
                            onFilterOnlyAuthor();
                          },
                    onOpenThread: (selection) {
                      Navigator.of(ctx).pop();
                      onOpenThread(selection);
                    },
                    onClose: () => Navigator.of(ctx).pop(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭成员档案',
    barrierColor: Colors.black.withValues(alpha: tokens.isDark ? 0.42 : 0.18),
    transitionDuration: DejavuMotion.standard(context),
    pageBuilder: (ctx, animation, secondaryAnimation) {
      return Align(
        alignment: Alignment.centerRight,
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: 420,
            height: double.infinity,
            decoration: BoxDecoration(
              color: tokens.bgCanvas,
              border: Border(left: BorderSide(color: tokens.borderStrong)),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: tokens.floatingShadowColor,
                  blurRadius: 28,
                  offset: const Offset(-6, 0),
                ),
              ],
            ),
            child: SafeArea(
              child: MemberDossierView(
                onOpenTopics: onOpenTopics,
                userId: userId,
                username: username,
                initialPreview: initialPreview,
                floorsInCurrentThread: floorsInCurrentThread,
                onFilterOnlyAuthor: onFilterOnlyAuthor == null
                    ? null
                    : () {
                        Navigator.of(ctx).pop();
                        onFilterOnlyAuthor();
                      },
                onOpenThread: (selection) {
                  Navigator.of(ctx).pop();
                  onOpenThread(selection);
                },
                onClose: () => Navigator.of(ctx).pop(),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: DejavuMotion.standardCurve,
      );
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      );
    },
  );
}

/// Reusable Member Dossier body: instant preview -> SWR `space.php` full profile,
/// "本帖只看 TA", local cache intersection (read + Buy&Sell history), and "TA 的主题".
class MemberDossierView extends ConsumerStatefulWidget {
  const MemberDossierView({
    required this.userId,
    required this.username,
    required this.onOpenThread,
    super.key,
    this.initialPreview,
    this.floorsInCurrentThread,
    this.onFilterOnlyAuthor,
    this.onClose,
    this.onOpenTopics,
    this.scrollController,
  });

  final String userId;
  final String username;
  final ValueChanged<ThreadSelection> onOpenThread;
  final AuthorPreview? initialPreview;
  final int? floorsInCurrentThread;
  final VoidCallback? onFilterOnlyAuthor;
  final VoidCallback? onClose;
  final ValueChanged<MemberTopics>? onOpenTopics;
  final ScrollController? scrollController;

  @override
  ConsumerState<MemberDossierView> createState() => _MemberDossierViewState();
}

class _MemberDossierViewState extends ConsumerState<MemberDossierView> {
  UserProfile? _profile;
  bool _loadingProfile = true;
  String? _profileError;
  StreamSubscription<UserProfile>? _profileSub;

  LocalUserIntersection? _intersection;
  @override
  void initState() {
    super.initState();
    if (widget.initialPreview != null) {
      _profile = UserProfile.fromPreview(
        widget.initialPreview!,
        DateTime.now().toUtc(),
      );
    }
    _loadProfile(force: false);
    unawaited(_loadIntersection());
  }

  @override
  void dispose() {
    unawaited(_profileSub?.cancel());
    super.dispose();
  }

  void _loadProfile({required bool force}) {
    unawaited(_profileSub?.cancel());
    final adapter = ref.read(forumAdapterProvider);
    if (adapter is! UserProfileAdapter) {
      setState(() => _loadingProfile = false);
      return;
    }
    setState(() {
      _loadingProfile = true;
      _profileError = null;
    });
    final deps = ref.read(appDependenciesProvider);
    _profileSub = deps.profileStatsStore
        .watchUserProfile(
          adapter.siteId,
          widget.userId,
          adapter: adapter,
          scheduler: deps.scheduler,
          force: force,
          scope: 'profile:${widget.userId}',
        )
        .listen(
          (fresh) {
            if (!mounted) return;
            setState(() {
              _profile = fresh;
              _loadingProfile = false;
              _profileError = null;
            });
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _loadingProfile = false;
              _profileError = error is ForumException
                  ? error.message
                  : '无法加载空间资料';
            });
          },
          onDone: () {
            if (mounted && _loadingProfile) {
              setState(() => _loadingProfile = false);
            }
          },
        );
  }

  Future<void> _loadIntersection() async {
    final siteId = ref.read(forumRepositoryProvider).siteId;
    final result = await ref
        .read(profileStatsStoreProvider)
        .loadLocalUserIntersection(siteId, widget.userId);
    if (mounted) {
      setState(() => _intersection = result);
    }
  }

  void _openSpaceInBrowser() {
    final adapter = ref.read(forumAdapterProvider);
    if (adapter is! UserProfileAdapter) return;
    final uri = adapter.userProfileWebUri(widget.userId);
    unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final adapter = ref.watch(forumAdapterProvider);
    final avatarCache = ref.watch(avatarCacheProvider);
    final intersection = _intersection;

    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                'MEMBER DOSSIER · ${adapter.displayName}',
                style: type.microCaps.copyWith(color: tokens.accentEditorial),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(
              tooltip: '刷新空间资料',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                FLucideIcons.refreshCw,
                size: 16,
                color: tokens.inkSecondary,
              ),
              onPressed: () => _loadProfile(force: true),
            ),
            IconButton(
              tooltip: '在浏览器打开 space.php',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                FLucideIcons.externalLink,
                size: 16,
                color: tokens.inkSecondary,
              ),
              onPressed: adapter is UserProfileAdapter
                  ? _openSpaceInBrowser
                  : null,
            ),
            if (widget.onClose != null)
              IconButton(
                tooltip: '关闭',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  FLucideIcons.x,
                  size: 17,
                  color: tokens.inkSecondary,
                ),
                onPressed: widget.onClose,
              ),
          ],
        ),
        const SizedBox(height: 6),
        UserProfileIdentityCard(
          userId: widget.userId,
          username: widget.username,
          avatarCache: avatarCache,
          avatarUri: adapter.avatarUri(widget.userId),
          profile: _profile,
          loading: _loadingProfile,
          initiallyExpandedDetails: true,
        ),
        if (_profileError != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            _profileError!,
            style: type.metaMono.copyWith(color: tokens.semanticWarn),
          ),
        ],
        const SizedBox(height: 12),
        // Contextual quick actions: "本帖只看 TA" + "查看 TA 的主题"
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            if (widget.onFilterOnlyAuthor != null)
              EditorialButton(
                key: const Key('member_dossier_only_author'),
                label: widget.floorsInCurrentThread != null
                    ? '本帖只看 TA（${widget.floorsInCurrentThread} 楼）'
                    : '本帖只看 TA',
                icon: FLucideIcons.filter,
                compact: true,
                onPressed: widget.onFilterOnlyAuthor,
              ),
            if (adapter is UserProfileAdapter && widget.onOpenTopics != null)
              EditorialButton(
                key: const Key('member_dossier_load_threads'),
                label: '查看 TA 的主题',
                icon: FLucideIcons.fileText,
                compact: true,
                variant: EditorialButtonVariant.subtle,
                onPressed: () {
                  final open = widget.onOpenTopics!;
                  final topics = (
                    userId: widget.userId,
                    username: widget.username,
                    searchPath: _profile?.threadsSearchPath,
                  );
                  widget.onClose?.call();
                  open(topics);
                },
              ),
          ],
        ),

        // Local cache intersection (Dejavu-unique value: read history + Buy & Sell history!)
        const SizedBox(height: 18),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          runSpacing: 4,
          children: <Widget>[
            Text(
              '本地缓存交集 · DEJAVU',
              style: type.microCaps.copyWith(color: tokens.inkTertiary),
            ),

            if (intersection != null)
              Text(
                '曾读 ${intersection.readThreadCount} 帖 · 缓存 ${intersection.cachedPostCount} 楼',
                style: type.metaMono.copyWith(fontSize: 11),
              ),
          ],
        ),
        const SizedBox(height: 8),
        DejavuSurface(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: intersection == null
              ? const Center(
                  child: EditorialPulseSkeleton(width: 140, height: 14),
                )
              : (intersection.readThreads.isEmpty &&
                    intersection.cachedThreads.isEmpty)
              ? Text(
                  '本地尚未记录你读过或缓存过该作者的主题。',
                  style: type.quoteBody.copyWith(color: tokens.inkTertiary),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (ref.watch(tradeExtensionProvider).enabled &&
                        intersection
                            .tradeThreadsByBoard
                            .isNotEmpty) ...<Widget>[
                      for (final entry
                          in intersection.tradeThreadsByBoard.entries)
                        Row(
                          children: <Widget>[
                            Icon(
                              FLucideIcons.tag,
                              size: 13,
                              color: tokens.semanticTrade,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                '${ref.read(boardCatalogProvider).label(entry.key)} · ${entry.value} 条交易主题',
                                style: type.metaMono.copyWith(
                                  color: tokens.semanticTrade,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      const SizedBox(height: 8),
                      Divider(height: 1, color: tokens.borderHairline),
                    ],
                    if (intersection.readThreads.isNotEmpty) ...<Widget>[
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 2),
                        child: Text(
                          '你读过 TA 的帖子',
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: tokens.inkTertiary,
                          ),
                        ),
                      ),
                      for (
                        var i = 0;
                        i < intersection.readThreads.take(5).length;
                        i++
                      ) ...<Widget>[
                        if (i > 0)
                          Divider(height: 1, color: tokens.borderHairline),
                        FootprintThreadRow(
                          title: intersection.readThreads[i].title,
                          boardLabel: ref
                              .read(boardCatalogProvider)
                              .label(intersection.readThreads[i].boardId),
                          isBuySell: ref
                              .watch(tradeExtensionProvider)
                              .applies(intersection.readThreads[i].boardId),
                          tradeSignal: intersection.readThreads[i].tradeSignal,
                          subtitle:
                              '${formatRelativeMoment(intersection.readThreads[i].lastOpenedAt)} 读过 · ${intersection.readThreads[i].replyCount} 回复',
                          onTap: () {
                            final item = intersection.readThreads[i];
                            widget.onOpenThread(
                              ThreadSelection(
                                threadId: item.threadId,
                                locator: threadTitleLocator(
                                  ref,
                                  item.lastReadPostId,
                                ),
                                initialTitle: item.title,
                                boardId: item.boardId,
                                authorName: item.authorName,
                                replyCount: item.replyCount,
                              ),
                            );
                          },
                        ),
                      ],
                    ] else ...<Widget>[
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 2),
                        child: Text(
                          '本地列表缓存中的主题',
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: tokens.inkTertiary,
                          ),
                        ),
                      ),
                      for (
                        var i = 0;
                        i < intersection.cachedThreads.take(5).length;
                        i++
                      ) ...<Widget>[
                        if (i > 0)
                          Divider(height: 1, color: tokens.borderHairline),
                        FootprintThreadRow(
                          title: intersection.cachedThreads[i].title,
                          boardLabel: ref
                              .read(boardCatalogProvider)
                              .label(intersection.cachedThreads[i].boardId),
                          isBuySell: ref
                              .watch(tradeExtensionProvider)
                              .applies(intersection.cachedThreads[i].boardId),
                          tradeSignal:
                              intersection.cachedThreads[i].tradeSignal,
                          subtitle:
                              '${formatShortDate(intersection.cachedThreads[i].createdDate)} · ${intersection.cachedThreads[i].replyCount} 回复',
                          onTap: () {
                            final t = intersection.cachedThreads[i];
                            widget.onOpenThread(
                              ThreadSelection(
                                threadId: t.id,
                                locator: const PageNumber(1),
                                initialTitle: t.title,
                                boardId: t.boardId,
                                authorName: t.authorName,
                                replyCount: t.replyCount,
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}
