import 'dart:async';
import 'dart:math' as math;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/ai_task_orchestrator.dart';
import '../../core/avatar_cache.dart';
import '../../core/providers.dart';
import '../../core/settings_state.dart';
import '../ai_studio/ai_studio_ui_bridge.dart';
import '../ai_studio/markdown_editorial_view.dart';
import '../ai_studio/streaming_markdown.dart';
import '../debug/debug_ai_run_inspector.dart';
import 'inbox_controller.dart';
import 'member_dossier_widgets.dart';
import 'private_chat.dart';
import 'profile_widgets.dart';

/// Active tab inside [MemberDossierView].
enum MemberDossierTab { overview, aiProfile, messages, localPosts }

/// Opens the three-tab editorial Member Dossier for another forum user:
/// - Compact mobile (<760px): architectural `DraggableScrollableSheet`
/// - Medium/Expanded desktop (>=760px): right-docked 420px editorial drawer
///   with an inline expand toggle to `min(680px, screenWidth - 48)` wide reading mode.
Future<void> showMemberDossier(
  BuildContext context, {
  required String userId,
  required String username,
  required ValueChanged<ThreadSelection> onOpenThread,
  ValueChanged<MemberTopics>? onOpenTopics,
  AuthorPreview? initialPreview,
  int? floorsInCurrentThread,
  VoidCallback? onFilterOnlyAuthor,
  VoidCallback? onOpenSettings,
  MemberDossierTab initialTab = MemberDossierTab.overview,
}) {
  final isWide = DejavuLayoutProfile.of(context).usesSideDrawerPanels;
  final tokens = DejavuThemeTokens.of(context);

  if (!isWide) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
        return Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: ClipRRect(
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
                        ? tokens.floatingTopHighlight
                        : tokens.borderSubtle,
                  ),
                ),
                boxShadow: tokens.isDark
                    ? null
                    : <BoxShadow>[
                        BoxShadow(
                          color: tokens.floatingShadowColor,
                          blurRadius: 18,
                          offset: const Offset(0, -4),
                        ),
                      ],
              ),
              child: DraggableScrollableSheet(
                initialChildSize: 0.72,
                minChildSize: 0.45,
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
                        initialTab: initialTab,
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
                        onOpenSettings: onOpenSettings == null
                            ? null
                            : () {
                                Navigator.of(ctx).pop();
                                onOpenSettings();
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
      },
    );
  }

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭成员档案',
    barrierColor: Colors.black.withValues(alpha: tokens.isDark ? 0.42 : 0.18),
    transitionDuration: DejavuMotion.standard(context),
    pageBuilder: (ctx, animation, secondaryAnimation) =>
        _DesktopMemberDossierDrawer(
          userId: userId,
          username: username,
          initialPreview: initialPreview,
          floorsInCurrentThread: floorsInCurrentThread,
          initialTab: initialTab,
          onOpenTopics: onOpenTopics,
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
          onOpenSettings: onOpenSettings == null
              ? null
              : () {
                  Navigator.of(ctx).pop();
                  onOpenSettings();
                },
          onClose: () => Navigator.of(ctx).pop(),
        ),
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

class _DesktopMemberDossierDrawer extends StatefulWidget {
  const _DesktopMemberDossierDrawer({
    required this.userId,
    required this.username,
    required this.onOpenThread,
    required this.onClose,
    required this.initialTab,
    this.initialPreview,
    this.floorsInCurrentThread,
    this.onFilterOnlyAuthor,
    this.onOpenTopics,
    this.onOpenSettings,
  });

  final String userId;
  final String username;
  final AuthorPreview? initialPreview;
  final int? floorsInCurrentThread;
  final MemberDossierTab initialTab;
  final VoidCallback? onFilterOnlyAuthor;
  final ValueChanged<ThreadSelection> onOpenThread;
  final ValueChanged<MemberTopics>? onOpenTopics;
  final VoidCallback? onOpenSettings;
  final VoidCallback onClose;

  @override
  State<_DesktopMemberDossierDrawer> createState() =>
      _DesktopMemberDossierDrawerState();
}

class _DesktopMemberDossierDrawerState
    extends State<_DesktopMemberDossierDrawer> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final profile = DejavuLayoutProfile.of(context);
    final screenW = MediaQuery.sizeOf(context).width;
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final baseW = profile.isPhoneLandscape
        ? (screenW * 0.50).clamp(340.0, 440.0)
        : 420.0;
    final expandedW = profile.isPhoneLandscape
        ? math.min(620.0, math.max(baseW, screenW - 72.0))
        : math.min(680.0, math.max(420.0, screenW - 48.0));
    final targetW = _expanded ? expandedW : baseW;
    final reduce = MediaQuery.disableAnimationsOf(context);

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          DismissIntent: CallbackAction<DismissIntent>(
            onInvoke: (_) {
              if (EditorialEffortSelector.dismissActivePopover()) {
                return null;
              }
              final focus = FocusManager.instance.primaryFocus;
              if (focus != null &&
                  focus.context
                          ?.findAncestorWidgetOfExactType<EditableText>() !=
                      null) {
                focus.unfocus();
                return null;
              }
              widget.onClose();
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: Align(
            alignment: Alignment.centerRight,
            child: Material(
              color: Colors.transparent,
              child: AnimatedContainer(
                key: const Key('member_dossier_desktop_drawer'),
                duration: reduce
                    ? Duration.zero
                    : DejavuMotion.standard(context),
                curve: DejavuMotion.standardCurve,
                width: targetW,
                height: double.infinity,
                decoration: BoxDecoration(
                  color: tokens.bgCanvas,
                  border: Border(
                    left: BorderSide(color: tokens.borderStrong),
                    top: tokens.isDark
                        ? BorderSide(color: tokens.floatingTopHighlight)
                        : BorderSide.none,
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: tokens.floatingShadowColor,
                      blurRadius: 28,
                      offset: const Offset(-6, 0),
                    ),
                  ],
                ),
                child: Padding(
                  padding: EdgeInsets.only(bottom: viewInsetsBottom),
                  child: SafeArea(
                    top: true,
                    left: false,
                    right: true,
                    bottom: viewInsetsBottom == 0,
                    child: MemberDossierView(
                      userId: widget.userId,
                      username: widget.username,
                      initialPreview: widget.initialPreview,
                      floorsInCurrentThread: widget.floorsInCurrentThread,
                      initialTab: widget.initialTab,
                      onOpenTopics: widget.onOpenTopics,
                      onFilterOnlyAuthor: widget.onFilterOnlyAuthor,
                      onOpenThread: widget.onOpenThread,
                      onOpenSettings: widget.onOpenSettings,
                      onClose: widget.onClose,
                      isDesktopExpanded: _expanded,
                      onToggleDesktopExpand: () =>
                          setState(() => _expanded = !_expanded),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Three-tab editorial Member Dossier body:
/// - Tab 0 (`概览`): instant preview -> SWR `space.php` full profile, AI Profile
///   entry/lead card, local behavioral baseline + 24h rhythm, and local intersection.
/// - Tab 1 (`AI 画像`): streaming editorial Markdown portrait with `[P#]`/`[T#]`
///   citations, docked evidence bar, persisted step ledger, and multi-turn Q&A.
/// - Tab 2 (`本地发言 (N)`): zero-token full local post archive (OP + replies) with
///   role/board/keyword filters and one-tap jump to the exact post floor.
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
    this.onOpenSettings,
    this.scrollController,
    this.initialTab = MemberDossierTab.overview,
    this.isDesktopExpanded = false,
    this.onToggleDesktopExpand,
    this.providerBuilderOverride,
  });

  final String userId;
  final String username;
  final ValueChanged<ThreadSelection> onOpenThread;
  final AuthorPreview? initialPreview;
  final int? floorsInCurrentThread;
  final VoidCallback? onFilterOnlyAuthor;
  final VoidCallback? onClose;
  final ValueChanged<MemberTopics>? onOpenTopics;
  final VoidCallback? onOpenSettings;
  final ScrollController? scrollController;
  final MemberDossierTab initialTab;
  final bool isDesktopExpanded;
  final VoidCallback? onToggleDesktopExpand;
  final LlmProviderBuilder? providerBuilderOverride;

  @override
  ConsumerState<MemberDossierView> createState() => _MemberDossierViewState();
}

class _MemberDossierViewState extends ConsumerState<MemberDossierView> {
  late int _tabIndex;
  int _chatRefresh = 0;
  UserProfile? _profile;
  bool _loadingProfile = true;
  String? _profileError;
  StreamSubscription<UserProfile>? _profileSub;

  LocalUserIntersection? _intersection;
  MemberActivityStats? _stats;
  LivingArtifact? _aiProfile;
  int _newPostsSinceProfile = 0;

  // Tab 1 (AI Profile) state
  LlmReasoningEffort? _localEffortOverride;
  bool _showPersistedLedger = false;
  EditorialCitationData? _lockedCitation;
  final TextEditingController _qaCtrl = TextEditingController();
  final FocusNode _qaFocus = FocusNode();
  bool _qaHasText = false;

  // Tab 2 (Local Posts) state
  MemberPostRoleFilter _postRoleFilter = MemberPostRoleFilter.all;
  String? _postBoardFilter;
  final TextEditingController _postSearchCtrl = TextEditingController();
  String _postSearchQuery = '';
  List<CachedMemberPost> _cachedPosts = const <CachedMemberPost>[];
  bool _loadingPosts = false;
  bool _hasMorePosts = false;
  static const int _postsPageSize = 50;
  final GlobalKey _boardFilterBtnKey = GlobalKey();
  AiTaskOrchestrator? _orchestratorRef;

  String get _siteId => ref.read(forumRepositoryProvider).siteId;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab.index;
    if (widget.initialPreview != null) {
      _profile = UserProfile.fromPreview(
        widget.initialPreview!,
        DateTime.now().toUtc(),
      );
    }
    _qaCtrl.addListener(() {
      final next = _qaCtrl.text.trim().isNotEmpty;
      if (next != _qaHasText && mounted) {
        setState(() => _qaHasText = next);
      }
    });
    if (_tabIndex != 2) _ensureProfile();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _orchestratorRef = ref.read(aiTaskOrchestratorProvider.notifier);
      _orchestratorRef?.setOpenMemberDossier(widget.userId);
    });
  }

  @override
  void dispose() {
    // NEVER cancel orchestrator AI tasks on dispose — tasks continue in background.
    _orchestratorRef?.setOpenMemberDossier(null);
    unawaited(_profileSub?.cancel());
    _qaCtrl.dispose();
    _qaFocus.dispose();
    _postSearchCtrl.dispose();
    super.dispose();
  }

  bool _started = false;
  void _ensureProfile() {
    if (_started) return;
    _started = true;
    _loadProfile(force: false);
    unawaited(_loadLocalData());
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

  Future<void> _loadLocalData() async {
    final store = ref.read(profileStatsStoreProvider);
    final artifactStore = ref.read(livingArtifactStoreProvider);
    final siteId = _siteId;

    final results = await Future.wait<Object?>(<Future<Object?>>[
      store.loadLocalUserIntersection(siteId, widget.userId),
      store.loadMemberActivityStats(siteId, widget.userId),
      artifactStore.load(siteId, LivingArtifact.memberProfileId(widget.userId)),
    ]);

    final intersection = results[0] as LocalUserIntersection;
    final stats = results[1] as MemberActivityStats;
    final artifact = results[2] as LivingArtifact?;

    var newPosts = 0;
    if (artifact != null && artifact.watermarkMs > 0) {
      newPosts = await store.countNewMemberPostsSince(
        siteId,
        widget.userId,
        artifact.watermarkMs,
      );
    }

    if (!mounted) return;
    setState(() {
      _intersection = intersection;
      _stats = stats;
      _aiProfile = artifact;
      _newPostsSinceProfile = newPosts;
    });
    await _loadPostsPage(reset: true);
  }

  Future<void> _loadPostsPage({required bool reset}) async {
    if (_loadingPosts && !reset) return;
    setState(() => _loadingPosts = true);
    final offset = reset ? 0 : _cachedPosts.length;
    final page = await ref
        .read(profileStatsStoreProvider)
        .loadMemberCachedPosts(
          _siteId,
          widget.userId,
          role: _postRoleFilter,
          boardId: _postBoardFilter,
          sort: MemberPostSort.recent,
          query: _postSearchQuery,
          limit: _postsPageSize,
          offset: offset,
        );
    if (!mounted) return;
    setState(() {
      _cachedPosts = reset
          ? page
          : <CachedMemberPost>[..._cachedPosts, ...page];
      _hasMorePosts = page.length == _postsPageSize;
      _loadingPosts = false;
    });
  }

  LlmReasoningEffort _effectiveEffort(AppSettings settings) =>
      _localEffortOverride ?? settings.llmReasoningEffort;

  void _startGenerateProfile() {
    final settings = ref.read(appSettingsProvider);
    final effort = _effectiveEffort(settings);
    final res = ref
        .read(aiTaskOrchestratorProvider.notifier)
        .startMemberProfile(
          userId: widget.userId,
          username: _profile?.username ?? widget.username,
          effort: effort,
          providerBuilder: widget.providerBuilderOverride,
        );
    if (res.status == AiTaskStartStatus.started ||
        res.status == AiTaskStartStatus.deduplicated) {
      setState(() {
        _tabIndex = MemberDossierTab.aiProfile.index;
        _lockedCitation = null;
      });
    } else if (res.message != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(res.message!)));
    }
  }

  void _submitQaQuestion([String? overrideQuestion]) {
    final text = (overrideQuestion ?? _qaCtrl.text).trim();
    if (text.isEmpty) return;
    final settings = ref.read(appSettingsProvider);
    final effort = _effectiveEffort(settings);
    final res = ref
        .read(aiTaskOrchestratorProvider.notifier)
        .startMemberProfileQa(
          userId: widget.userId,
          username: _profile?.username ?? widget.username,
          question: text,
          existingProfile: _aiProfile,
          effort: effort,
          providerBuilder: widget.providerBuilderOverride,
        );
    if (res.status == AiTaskStartStatus.started) {
      if (overrideQuestion == null) {
        _qaCtrl.clear();
      }
      setState(() {
        _tabIndex = MemberDossierTab.aiProfile.index;
        _lockedCitation = null;
      });
    } else if (res.message != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(res.message!)));
    }
  }

  Future<void> _clearQaTurns() async {
    final current = _aiProfile;
    if (current == null || current.qaTurns.isEmpty) return;
    final cleared = current.copyWith(qaTurns: const <ArtifactQaTurn>[]);
    await ref.read(livingArtifactStoreProvider).save(cleared);
    if (!mounted) return;
    setState(() => _aiProfile = cleared);
  }

  void _openSpaceInBrowser() {
    final adapter = ref.read(forumAdapterProvider);
    if (adapter is! UserProfileAdapter) return;
    final uri = adapter.userProfileWebUri(widget.userId);
    unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
  }

  void _jumpToPost({
    required String threadId,
    String? postId,
    String? title,
    String? boardId,
    bool isAiCitation = false,
  }) {
    final hasPost = postId != null && postId.isNotEmpty;
    widget.onOpenThread(
      ThreadSelection(
        threadId: threadId,
        locator: hasPost ? ContainingPost(postId) : const PageNumber(1),
        initialTitle: title,
        boardId: boardId,
        authorName: _profile?.username ?? widget.username,
        spotlightOnEnter: hasPost,
        spotlightIsAi: isAiCitation,
      ),
    );
  }

  Map<String, EditorialCitationData> _buildCitationsMap(
    LivingArtifact? artifact,
  ) {
    final map = <String, EditorialCitationData>{};
    if (artifact == null) return map;

    void addSource(ArtifactSourceEntry s) {
      if (s.key.isEmpty) return;
      final isMemberPost = s.key.startsWith('P');
      final isWeb =
          s.origin == ArtifactSourceOrigin.web || s.key.startsWith('W');
      final voice = isWeb
          ? EditorialCitationVoice.web
          : isMemberPost
          ? EditorialCitationVoice.floor
          : EditorialCitationVoice.thread;
      map[s.key] = EditorialCitationData(
        key: s.key,
        voice: voice,
        code: isMemberPost ? s.key : (isWeb ? '↗' : '¶ ${s.key}'),
        contextLabel: isMemberPost ? '' : _clipShort(s.title, 10),
        title: s.title,
        excerpt: s.excerpt,
        meta: s.meta,
        primaryActionLabel: isWeb
            ? '在浏览器打开 ↗'
            : (s.postId != null && s.postId!.isNotEmpty ? '前往原楼 →' : '打开原帖 →'),
        onPrimaryAction: () {
          if (isWeb && s.url != null && s.url!.isNotEmpty) {
            unawaited(launchExternalCitationUrl(s.url!));
          } else if (s.threadId != null && s.threadId!.isNotEmpty) {
            _jumpToPost(
              threadId: s.threadId!,
              postId: s.postId,
              title: s.title.replaceFirst(RegExp(r'^#(?:\d+|\?)\s*·\s*'), ''),
              boardId: s.boardId,
              isAiCitation: isMemberPost,
            );
          }
        },
      );
    }

    for (final s in artifact.payload.sources) {
      addSource(s);
    }
    for (final turn in artifact.qaTurns) {
      for (final c in turn.citations) {
        if (map.containsKey(c.key)) continue;
        final isMemberPost = c.key.startsWith('P');
        final isWeb = c.kind == AiCitationKind.web;
        map[c.key] = EditorialCitationData(
          key: c.key,
          voice: isWeb
              ? EditorialCitationVoice.web
              : isMemberPost
              ? EditorialCitationVoice.floor
              : EditorialCitationVoice.thread,
          code: isMemberPost ? c.key : (isWeb ? '↗' : '¶ ${c.key}'),
          title: c.title,
          excerpt: c.excerpt,
          meta: c.meta,
          primaryActionLabel: isWeb
              ? '在浏览器打开 ↗'
              : (c.postId != null && c.postId!.isNotEmpty
                    ? '前往原楼 →'
                    : '打开原帖 →'),
          onPrimaryAction: () {
            if (isWeb && c.url != null && c.url!.isNotEmpty) {
              unawaited(launchExternalCitationUrl(c.url!));
            } else if (c.threadId != null && c.threadId!.isNotEmpty) {
              _jumpToPost(
                threadId: c.threadId!,
                postId: c.postId,
                title: c.title.replaceFirst(RegExp(r'^#(?:\d+|\?)\s*·\s*'), ''),
                isAiCitation: isMemberPost,
              );
            }
          },
        );
      }
    }
    return map;
  }

  static String _clipShort(String s, int maxRunes) {
    final clean = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    final runes = clean.runes.toList();
    if (runes.length <= maxRunes) return clean;
    return '${String.fromCharCodes(runes.take(maxRunes))}…';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final adapter = ref.watch(forumAdapterProvider);
    final avatarCache = ref.watch(avatarCacheProvider);
    final settings = ref.watch(appSettingsProvider);
    final orchestratorState = ref.watch(aiTaskOrchestratorProvider);

    // Sync completed profile / QA task results into local state automatically.
    ref.listen<AiOrchestratorState>(aiTaskOrchestratorProvider, (prev, next) {
      for (final taskId in <String>[
        AiTaskOrchestrator.memberProfileKey(widget.userId),
        AiTaskOrchestrator.memberProfileQaKey(widget.userId),
      ]) {
        final cur = next.taskById(taskId);
        final old = prev?.taskById(taskId);
        if (cur != null &&
            cur.isCompleted &&
            cur.resultArtifact != null &&
            (cur.updatedAtMs != old?.updatedAtMs ||
                old?.status != AiTaskStatus.completed)) {
          if (mounted) {
            setState(() {
              _aiProfile = cur.resultArtifact;
              _newPostsSinceProfile = 0;
            });
          }
        }
      }
    });

    final profileTask = orchestratorState.taskById(
      AiTaskOrchestrator.memberProfileKey(widget.userId),
    );
    final qaTask = orchestratorState.taskById(
      AiTaskOrchestrator.memberProfileQaKey(widget.userId),
    );
    final activeTask = (profileTask?.isRunning == true)
        ? profileTask
        : (qaTask?.isRunning == true ? qaTask : null);
    final isProfileRunning = profileTask?.isRunning == true;
    final isQaRunning = qaTask?.isRunning == true;
    final isAnyAiRunning = activeTask != null;

    final hairlinePhase = activeTask != null
        ? mapAiRunPhase(activeTask.ledger?.phase ?? AiRunPhase.tooling)
        : EditorialAiProgressPhase.idle;

    final hasLlmConfigured =
        widget.providerBuilderOverride != null ||
        (settings.aiEnabled && settings.isLlmConfigured);
    final (account, canMessage, hasMail) = ref.watch(
      inboxProvider.select(
        (box) => (
          box.account,
          box.canMessage(widget.userId),
          box.unread.contains(widget.userId),
        ),
      ),
    );
    final messaging =
        _tabIndex == MemberDossierTab.messages.index && canMessage;
    final chatBusy =
        messaging &&
        ref.watch(
          inboxProvider.select(
            (box) =>
                box.loading.contains(widget.userId) ||
                box.sending.contains(widget.userId),
          ),
        );
    final cachedTotalCount =
        _stats?.cachedTotalPosts ?? _intersection?.cachedPostCount ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Stack(
          children: <Widget>[
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
              decoration: BoxDecoration(
                color: tokens.bgCanvas,
                border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'MEMBER DOSSIER · ${adapter.displayName}',
                      style: type.microCaps.copyWith(
                        color: tokens.accentPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (widget.onToggleDesktopExpand != null)
                    IconButton(
                      key: const Key('member_dossier_toggle_expand'),
                      tooltip: widget.isDesktopExpanded
                          ? '还原 420px 窄栏'
                          : '展宽至 680px 精读视图',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        widget.isDesktopExpanded
                            ? FLucideIcons.minimize2
                            : FLucideIcons.panelRightOpen,
                        size: 16,
                        color: tokens.inkSecondary,
                      ),
                      onPressed: widget.onToggleDesktopExpand,
                    ),
                  IconButton(
                    tooltip: messaging ? '刷新会话' : '刷新空间资料',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      FLucideIcons.refreshCw,
                      size: 16,
                      color: tokens.inkSecondary,
                    ),
                    onPressed: chatBusy
                        ? null
                        : () {
                            if (messaging) {
                              setState(() => _chatRefresh++);
                              return;
                            }
                            _loadProfile(force: true);
                            unawaited(_loadLocalData());
                          },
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
                      key: const Key('member_dossier_close'),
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
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 2,
              child: EditorialAiHairline(phase: hairlinePhase),
            ),
          ],
        ),

        if (_tabIndex != MemberDossierTab.overview.index)
          CompactMemberIdentityStrip(
            userId: widget.userId,
            username: widget.username,
            avatarCache: avatarCache,
            avatarUri: adapter.avatarUri(widget.userId),
            profile: _profile,
            cachedPostCount:
                messaging && _stats == null && _intersection == null
                ? null
                : cachedTotalCount,
            distinctThreadCount: _stats?.distinctThreadCount,
          ),

        // Borderless editorial underline tab strip
        MemberDossierTabBar(
          hasMail: hasMail,
          showMail: canMessage,
          activeIndex: _tabIndex,
          cachedPostCount: cachedTotalCount,
          hasAiProfile:
              _aiProfile != null &&
              _aiProfile!.payload.summaryMd.trim().isNotEmpty,
          aiRunning: isAnyAiRunning,
          onSelect: (idx) {
            if (idx == _tabIndex) return;
            if (idx != 2) _ensureProfile();
            unawaited(HapticFeedback.selectionClick());
            setState(() {
              _tabIndex = idx;
              _lockedCitation = null;
            });
          },
        ),

        // Active Tab Body
        Expanded(
          child: switch (_tabIndex) {
            0 => _buildOverviewTab(
              tokens,
              type,
              adapter,
              avatarCache,
              settings,
              hasLlmConfigured: hasLlmConfigured,
              isAnyAiRunning: isAnyAiRunning,
              runningHeadline: activeTask?.currentStepHeadline ?? '',
            ),
            1 => _buildAiProfileTab(
              tokens,
              type,
              settings,
              hasLlmConfigured: hasLlmConfigured,
              profileTask: profileTask,
              qaTask: qaTask,
              isProfileRunning: isProfileRunning,
              isQaRunning: isQaRunning,
            ),
            2 when canMessage => PrivateChat(
              refreshRevision: _chatRefresh,
              key: ValueKey('$account:${widget.userId}'),
              uid: widget.userId,
              name: widget.username,
            ),
            _ => _buildLocalPostsTab(tokens, type),
          },
        ),
      ],
    );
  }

  Widget _buildOverviewTab(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    ForumAdapter adapter,
    AvatarDiskCache avatarCache,
    AppSettings settings, {
    required bool hasLlmConfigured,
    required bool isAnyAiRunning,
    required String runningHeadline,
  }) {
    final intersection = _intersection;
    final stats = _stats;

    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: <Widget>[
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
            style: type.metaMono.copyWith(color: tokens.semanticWarning),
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

        // AI Profile Entry / Lead Card
        const SizedBox(height: 14),
        MemberOverviewAiEntryCard(
          stats: stats,
          profileArtifact: _aiProfile,
          newPostsSinceProfile: _newPostsSinceProfile,
          isRunning: isAnyAiRunning,
          runningHeadline: runningHeadline,
          hasLlmConfigured: hasLlmConfigured,
          selectedEffort: _effectiveEffort(settings),
          isLocalEffortOverride: _localEffortOverride != null,
          onEffortChanged: (e) => setState(
            () => _localEffortOverride = e == settings.llmReasoningEffort
                ? null
                : e,
          ),
          onGenerate: _startGenerateProfile,
          onOpenAiTab: () =>
              setState(() => _tabIndex = MemberDossierTab.aiProfile.index),
          onOpenSettings: widget.onOpenSettings,
        ),

        // Zero-token Local Behavioral Baseline Card
        if (stats != null && stats.cachedTotalPosts > 0) ...<Widget>[
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '本地缓存画像基线 · 零 TOKEN',
                  style: type.microCaps.copyWith(color: tokens.inkMuted),
                ),
              ),
              Text(
                '${stats.cachedTotalPosts} 条 · 跨 ${stats.distinctThreadCount} 帖',
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: tokens.inkMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          MemberLocalStatsCard(
            stats: stats,
            onTapBoard: (boardId) {
              setState(() {
                _postBoardFilter = boardId.isEmpty ? null : boardId;
                _tabIndex = MemberDossierTab.localPosts.index;
              });
              unawaited(_loadPostsPage(reset: true));
            },
          ),
        ],

        // Local cache intersection
        const SizedBox(height: 18),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          runSpacing: 4,
          children: <Widget>[
            Text(
              '本地缓存交集 · DEJAVU',
              style: type.microCaps.copyWith(color: tokens.inkMuted),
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
                  style: type.quoteBody.copyWith(color: tokens.inkMuted),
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
                              color: tokens.semanticPositive,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                '${ref.read(boardCatalogProvider).label(entry.key)} · ${entry.value} 条交易主题',
                                style: type.metaMono.copyWith(
                                  color: tokens.semanticPositive,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      const SizedBox(height: 8),
                      Divider(height: 1, color: tokens.borderSubtle),
                    ],
                    if (intersection.readThreads.isNotEmpty) ...<Widget>[
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 2),
                        child: Text(
                          '你读过 TA 的帖子',
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ),
                      for (
                        var i = 0;
                        i < intersection.readThreads.take(3).length;
                        i++
                      ) ...<Widget>[
                        if (i > 0)
                          Divider(height: 1, color: tokens.borderSubtle),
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
                            color: tokens.inkMuted,
                          ),
                        ),
                      ),
                      for (
                        var i = 0;
                        i < intersection.cachedThreads.take(3).length;
                        i++
                      ) ...<Widget>[
                        if (i > 0)
                          Divider(height: 1, color: tokens.borderSubtle),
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
                    if ((stats?.cachedTotalPosts ?? 0) > 0) ...<Widget>[
                      const SizedBox(height: 6),
                      Divider(height: 1, color: tokens.borderSubtle),
                      InkWell(
                        key: const Key('member_overview_jump_local_posts'),
                        onTap: () => setState(
                          () => _tabIndex = MemberDossierTab.localPosts.index,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Text(
                                '浏览全部 ${stats!.cachedTotalPosts} 条本地缓存发言 →',
                                style: type.metaMono.copyWith(
                                  fontSize: 11,
                                  color: tokens.accentPrimary,
                                  fontWeight: FontWeight.w600,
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
      ],
    );
  }

  Widget _buildAiProfileTab(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    AppSettings settings, {
    required bool hasLlmConfigured,
    required AiManagedTask? profileTask,
    required AiManagedTask? qaTask,
    required bool isProfileRunning,
    required bool isQaRunning,
  }) {
    final stats = _stats;
    final artifact = _aiProfile;
    final hasProfile =
        artifact != null && artifact.payload.summaryMd.trim().isNotEmpty;
    final citationsMap = _buildCitationsMap(artifact);
    final orchestrator = ref.read(aiTaskOrchestratorProvider.notifier);
    final profileStreamBuffer = isProfileRunning
        ? orchestrator.streamBufferFor(
            AiTaskOrchestrator.memberProfileKey(widget.userId),
          )
        : null;
    final qaStreamBuffer = isQaRunning
        ? orchestrator.streamBufferFor(
            AiTaskOrchestrator.memberProfileQaKey(widget.userId),
          )
        : null;

    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final followups = artifact?.payload.suggestedFollowups ?? const <String>[];
    final effectiveEffort = _effectiveEffort(settings);

    final sampleMeta = stats == null
        ? '正在统计样本…'
        : '样本：${stats.cachedTotalPosts} 楼 · ${stats.starterOpCount} 楼主 + ${stats.totalReplyCount} 回帖 · 跨 ${stats.distinctThreadCount} 帖';
    final metaSecondLine = hasProfile
        ? <String>[
            if (artifact.payload.model.isNotEmpty) artifact.payload.model,
            formatRelativeMoment(
              DateTime.fromMillisecondsSinceEpoch(
                artifact.updatedAtMs,
                isUtc: true,
              ),
            ),
          ].join(' · ')
        : '报刊体流式人物志 · 严格溯源原话';

    final (mainBodyMd, boundaryMd) = hasProfile
        ? _splitBoundarySection(artifact.payload.summaryMd)
        : ('', '');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Top Meta & Action Strip
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
          decoration: BoxDecoration(
            color: tokens.bgCanvas,
            border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
          ),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      sampleMeta,
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: 6,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          metaSecondLine,
                          style: type.metaMono.copyWith(
                            fontSize: 10.5,
                            color: tokens.inkMuted,
                          ),
                        ),
                        if (hasProfile && artifact.payload.steps.isNotEmpty)
                          InkWell(
                            key: const Key('member_ai_toggle_ledger'),
                            onTap: () => setState(
                              () =>
                                  _showPersistedLedger = !_showPersistedLedger,
                            ),
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 1,
                              ),
                              child: Text(
                                _showPersistedLedger ? '轨迹 ▴' : '轨迹 ▾',
                                style: type.metaMono.copyWith(
                                  fontSize: 10.5,
                                  color: tokens.accentAi,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        if (ref.watch(debugVisibleProvider))
                          Tooltip(
                            message: '查看人物画像 AI 调试链路',
                            child: InkWell(
                              key: const Key('member_ai_debug_trace_btn'),
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rXs,
                              ),
                              onTap: () => unawaited(
                                showAiRunTraceInspectorSheet(
                                  context,
                                  debugHub: ref
                                      .read(appDependenciesProvider)
                                      .debugHub,
                                  featureFilter: 'memberProfile',
                                  titleContains:
                                      _profile?.username ?? widget.username,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(3),
                                child: Icon(
                                  FLucideIcons.activity,
                                  size: 13,
                                  color: tokens.accentAi,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (isProfileRunning)
                EditorialButton(
                  key: const Key('member_ai_stop_btn'),
                  label: '停止',
                  icon: FLucideIcons.square,
                  compact: true,
                  variant: EditorialButtonVariant.subtle,
                  onPressed: () => orchestrator.cancel(
                    AiTaskOrchestrator.memberProfileKey(widget.userId),
                  ),
                )
              else if (hasLlmConfigured)
                AiEffortSplitActionButton(
                  selected: effectiveEffort,
                  isLocalOverride: _localEffortOverride != null,
                  effortKey: const Key('member_ai_effort_selector'),
                  actionKey: const Key('member_ai_generate_btn'),
                  label: !hasProfile
                      ? '生成画像'
                      : (_newPostsSinceProfile > 0
                            ? '+$_newPostsSinceProfile 条刷新'
                            : '刷新画像'),
                  icon: hasProfile
                      ? FLucideIcons.refreshCw
                      : FLucideIcons.sparkles,
                  compact: true,
                  variant: (!hasProfile || _newPostsSinceProfile > 0)
                      ? EditorialButtonVariant.ai
                      : EditorialButtonVariant.subtle,
                  onEffortChanged: (e) => setState(
                    () => _localEffortOverride =
                        e == settings.llmReasoningEffort ? null : e,
                  ),
                  onPressed: _startGenerateProfile,
                )
              else
                EditorialButton(
                  label: '配置 AI 引擎',
                  icon: FLucideIcons.slidersHorizontal,
                  compact: true,
                  variant: EditorialButtonVariant.subtle,
                  onPressed: widget.onOpenSettings,
                ),
            ],
          ),
        ),

        // Scrollable Portrait + Q&A Reading Canvas (max 680px measure)
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: DejavuThemeTokens.maxReadingWidth,
              ),
              child: ListView(
                controller: widget.scrollController,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                children: <Widget>[
                  // Error banner if profile failed
                  if (profileTask != null &&
                      profileTask.status == AiTaskStatus.failed &&
                      profileTask.errorText.isNotEmpty) ...<Widget>[
                    EditorialStatusBanner(
                      message: profileTask.errorText,
                      tone: EditorialBannerTone.danger,
                    ),
                    const SizedBox(height: 10),
                  ],

                  // Live step ledger while generating profile
                  if (isProfileRunning && profileTask != null) ...<Widget>[
                    EditorialLiveStepLedger(
                      phase: mapAiRunPhase(
                        profileTask.ledger?.phase ?? AiRunPhase.tooling,
                      ),
                      headline: profileTask.currentStepHeadline,
                      steps: mapAiStepEntries(
                        profileTask.ledger?.steps ?? const <AiStepEntry>[],
                      ),
                      elapsedMs: profileTask.elapsedMs,
                      effortLabel: profileTask.ledger?.effortLabel,
                      onSkipTool: (toolName) => orchestrator.requestSkipTool(
                        profileTask.id,
                        toolName,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (profileStreamBuffer != null)
                      StreamingAiMarkdown(
                        buffer: profileStreamBuffer,
                        placeholder: const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            EditorialPulseSkeleton(width: 140, height: 14),
                            SizedBox(height: 10),
                            EditorialPulseSkeleton(height: 12),
                            SizedBox(height: 8),
                            EditorialPulseSkeleton(width: 220, height: 12),
                          ],
                        ),
                      ),
                  ],

                  // Persisted step ledger (toggled via `轨迹 ▾`)
                  if (!isProfileRunning &&
                      hasProfile &&
                      _showPersistedLedger &&
                      artifact.payload.steps.isNotEmpty) ...<Widget>[
                    EditorialLiveStepLedger(
                      phase: EditorialAiProgressPhase.completed,
                      headline: '人物画像执行轨迹',
                      steps: mapAiStepEntries(artifact.payload.steps),
                      elapsedMs: artifact.payload.elapsedMs,
                      receiptSummary: artifact.payload.auditSummary,
                      initiallyExpanded: true,
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Completed Portrait Prose
                  if (!isProfileRunning && hasProfile) ...<Widget>[
                    AiEditorialMarkdownView(
                      markdown: mainBodyMd,
                      citationsByKey: citationsMap,
                      enableHoverPopover: false,
                      onSelectCitation: (data) =>
                          setState(() => _lockedCitation = data),
                    ),
                    if (boundaryMd.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 12),
                      Container(
                        key: const Key('member_ai_boundary_box'),
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        decoration: BoxDecoration(
                          color: tokens.bgSubtle,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rSm,
                          ),
                          border: Border.all(color: tokens.borderSubtle),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '样本边界说明',
                              style: type.metaMono.copyWith(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.inkMuted,
                              ),
                            ),
                            const SizedBox(height: 4),
                            AiEditorialMarkdownView(
                              markdown: boundaryMd,
                              citationsByKey: citationsMap,
                              enableHoverPopover: false,
                              onSelectCitation: (data) =>
                                  setState(() => _lockedCitation = data),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],

                  // Empty state when not yet generated
                  if (!isProfileRunning && !hasProfile)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: EditorialEmptyState(
                        icon: FLucideIcons.sparkles,
                        title: '尚未生成该成员的人物画像',
                        subtitle: (stats?.cachedTotalPosts ?? 0) > 0
                            ? '本地已收录 ${stats!.cachedTotalPosts} 条发言（跨 ${stats.distinctThreadCount} 帖），点击上方「生成画像」基于真实原话提炼人物侧写。'
                            : '本地尚无该成员的缓存发言，可点击「生成画像」尝试拉取远端主题或先浏览包含 TA 的帖子。',
                      ),
                    ),

                  // Multi-turn Q&A History
                  if (artifact != null &&
                      artifact.qaTurns.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 18),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '画像追问 · ${artifact.qaTurns.length} 轮',
                            style: type.microCaps.copyWith(
                              color: tokens.inkMuted,
                            ),
                          ),
                        ),
                        if (!isQaRunning)
                          InkWell(
                            key: const Key('member_ai_clear_qa'),
                            onTap: () => unawaited(_clearQaTurns()),
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              child: Text(
                                '清空追问',
                                style: type.metaMono.copyWith(
                                  fontSize: 10.5,
                                  color: tokens.inkMuted,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    for (final turn in artifact.qaTurns) ...<Widget>[
                      _buildQaTurnItem(tokens, type, turn, citationsMap),
                      const SizedBox(height: 14),
                    ],
                  ],

                  // Active QA Turn Streaming
                  if (isQaRunning && qaTask != null) ...<Widget>[
                    const SizedBox(height: 12),
                    Text(
                      qaTask.activeQuestion,
                      style: type.uiLabel.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    EditorialLiveStepLedger(
                      phase: mapAiRunPhase(
                        qaTask.ledger?.phase ?? AiRunPhase.tooling,
                      ),
                      headline: qaTask.currentStepHeadline,
                      steps: mapAiStepEntries(
                        qaTask.ledger?.steps ?? const <AiStepEntry>[],
                      ),
                      elapsedMs: qaTask.elapsedMs,
                      effortLabel: qaTask.ledger?.effortLabel,
                      onSkipTool: (toolName) =>
                          orchestrator.requestSkipTool(qaTask.id, toolName),
                    ),
                    const SizedBox(height: 8),
                    if (qaStreamBuffer != null)
                      Container(
                        padding: const EdgeInsets.only(left: 11),
                        decoration: BoxDecoration(
                          border: Border(
                            left: BorderSide(color: tokens.accentAi, width: 2),
                          ),
                        ),
                        child: StreamingAiMarkdown(
                          buffer: qaStreamBuffer,
                          placeholder: const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              EditorialPulseSkeleton(width: 140, height: 12),
                              SizedBox(height: 8),
                              EditorialPulseSkeleton(height: 12),
                            ],
                          ),
                        ),
                      ),
                  ],

                  if (qaTask != null &&
                      qaTask.status == AiTaskStatus.failed &&
                      qaTask.errorText.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 8),
                    EditorialStatusBanner(
                      message: qaTask.errorText,
                      tone: EditorialBannerTone.danger,
                    ),
                  ],

                  // 3 Suggested Follow-up Questions (hidden while keyboard open)
                  if (!keyboardOpen &&
                      !isProfileRunning &&
                      !isQaRunning &&
                      followups.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 16),
                    Text(
                      '专属追问 · 点按直发 / 长按微调',
                      style: type.microCaps.copyWith(color: tokens.inkMuted),
                    ),
                    const SizedBox(height: 6),
                    for (var i = 0; i < followups.take(3).length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: InkWell(
                          key: Key('member_ai_followup_$i'),
                          onTap: () => _submitQaQuestion(followups[i]),
                          onLongPress: () {
                            _qaCtrl.text = followups[i];
                            _qaCtrl.selection = TextSelection.collapsed(
                              offset: _qaCtrl.text.length,
                            );
                            _qaFocus.requestFocus();
                          },
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rSm,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.bgSurface,
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rSm,
                              ),
                              border: Border.all(color: tokens.borderSubtle),
                            ),
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    followups[i],
                                    style: type.uiLabel.copyWith(
                                      fontSize: 12.5,
                                      color: tokens.inkPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Icon(
                                  FLucideIcons.arrowUpRight,
                                  size: 13.5,
                                  color: tokens.accentAi,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),

        // Docked Evidence Bar above Composer
        if (_lockedCitation != null)
          MemberDockedEvidenceBar(
            citation: _lockedCitation!,
            onClose: () => setState(() => _lockedCitation = null),
          ),

        // Bottom Editorial Follow-up Composer Dock
        _buildQaComposerDock(
          tokens,
          type,
          settings,
          hasLlmConfigured: hasLlmConfigured,
          isQaRunning: isQaRunning,
          effectiveEffort: effectiveEffort,
        ),
      ],
    );
  }

  Widget _buildQaTurnItem(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    ArtifactQaTurn turn,
    Map<String, EditorialCitationData> citationsMap,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          turn.question,
          style: type.uiLabel.copyWith(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: tokens.inkPrimary,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.only(left: 11),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: tokens.accentAi, width: 2)),
          ),
          child: AiEditorialMarkdownView(
            markdown: turn.answerMd,
            citationsByKey: citationsMap,
            enableHoverPopover: false,
            onSelectCitation: (data) => setState(() => _lockedCitation = data),
          ),
        ),
      ],
    );
  }

  Widget _buildQaComposerDock(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    AppSettings settings, {
    required bool hasLlmConfigured,
    required bool isQaRunning,
    required LlmReasoningEffort effectiveEffort,
  }) {
    final orchestrator = ref.read(aiTaskOrchestratorProvider.notifier);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(top: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Focus(
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.enter &&
              !HardwareKeyboard.instance.isShiftPressed) {
            if (_qaHasText && !isQaRunning && hasLlmConfigured) {
              _submitQaQuestion();
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              key: const Key('member_ai_qa_input'),
              controller: _qaCtrl,
              focusNode: _qaFocus,
              enabled: hasLlmConfigured && !isQaRunning,
              minLines: 1,
              maxLines: 3,
              style: type.readingBody.copyWith(
                fontSize: 13.5,
                height: 1.45,
                color: tokens.inkPrimary,
              ),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                hintText: hasLlmConfigured
                    ? '追问 TA 的观点、经验或历史发言…'
                    : '请先配置 AI 引擎后追问',
                hintStyle: type.quoteBody.copyWith(
                  fontSize: 12.5,
                  color: tokens.inkMuted,
                ),
                filled: true,
                fillColor: tokens.bgCanvas,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  borderSide: BorderSide(color: tokens.borderSubtle),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  borderSide: BorderSide(color: tokens.borderSubtle),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  borderSide: BorderSide(color: tokens.accentAi),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '基于本地全量发言与原话溯源',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.metaMono.copyWith(
                      fontSize: 10,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                AiEffortSplitSendButton(
                  selected: effectiveEffort,
                  isLocalOverride: _localEffortOverride != null,
                  generating: isQaRunning,
                  canSend: hasLlmConfigured && _qaHasText,
                  effortKey: const Key('member_ai_qa_effort_selector'),
                  sendKey: const Key('member_ai_qa_send_btn'),
                  onEffortChanged: (e) => setState(
                    () => _localEffortOverride =
                        e == settings.llmReasoningEffort ? null : e,
                  ),
                  onSend: _submitQaQuestion,
                  onStop: () => orchestrator.cancel(
                    AiTaskOrchestrator.memberProfileQaKey(widget.userId),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLocalPostsTab(DejavuThemeTokens tokens, DejavuTypography type) {
    final stats = _stats;
    final totalCount = stats?.cachedTotalPosts ?? 0;
    final opCount = stats?.starterOpCount ?? 0;
    final replyCount = stats?.totalReplyCount ?? 0;
    final boards = stats?.boardBreakdown ?? const <MemberBoardBreakdown>[];

    Widget roleSegment(MemberPostRoleFilter filter, String label, int count) {
      final selected = _postRoleFilter == filter;
      return InkWell(
        key: Key('member_posts_role_${filter.name}'),
        onTap: () {
          if (_postRoleFilter == filter) return;
          setState(() => _postRoleFilter = filter);
          unawaited(_loadPostsPage(reset: true));
        },
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? tokens.bgSurface : Colors.transparent,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
            border: Border.all(
              color: selected ? tokens.accentPrimaryBorder : Colors.transparent,
            ),
          ),
          child: Text(
            '$label $count',
            style: type.metaMono.copyWith(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? tokens.accentPrimary : tokens.inkSecondary,
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Compact dual-control filter + keyword search toolbar (wraps cleanly at 320dp + 1.5x)
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: tokens.bgCanvas,
            border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: tokens.bgSubtle,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                      border: Border.all(color: tokens.borderSubtle),
                    ),
                    child: Wrap(
                      spacing: 2,
                      runSpacing: 2,
                      children: <Widget>[
                        roleSegment(MemberPostRoleFilter.all, '全部', totalCount),
                        roleSegment(
                          MemberPostRoleFilter.reply,
                          '回帖',
                          replyCount,
                        ),
                        roleSegment(MemberPostRoleFilter.op, '主题', opCount),
                      ],
                    ),
                  ),
                  if (boards.length >= 2)
                    InkWell(
                      key: _boardFilterBtnKey,
                      onTap: () => unawaited(_showBoardFilterMenu(boards)),
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                      child: Container(
                        key: const Key('member_posts_board_filter'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _postBoardFilter != null
                              ? tokens.accentPrimarySoft
                              : tokens.bgSubtle,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rSm,
                          ),
                          border: Border.all(
                            color: _postBoardFilter != null
                                ? tokens.accentPrimaryBorder
                                : tokens.borderSubtle,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              _postBoardFilter == null
                                  ? '全部版块'
                                  : boards
                                        .firstWhere(
                                          (b) => b.boardId == _postBoardFilter,
                                          orElse: () => boards.first,
                                        )
                                        .boardName,
                              style: type.metaMono.copyWith(
                                fontSize: 11,
                                color: _postBoardFilter != null
                                    ? tokens.accentPrimary
                                    : tokens.inkSecondary,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              FLucideIcons.chevronDown,
                              size: 13,
                              color: tokens.inkMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('member_posts_search_input'),
                controller: _postSearchCtrl,
                onChanged: (v) {
                  setState(() => _postSearchQuery = v);
                  unawaited(_loadPostsPage(reset: true));
                },
                style: type.readingBody.copyWith(
                  fontSize: 13,
                  color: tokens.inkPrimary,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  prefixIcon: Icon(
                    FLucideIcons.search,
                    size: 14,
                    color: tokens.inkMuted,
                  ),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  suffixIcon: _postSearchQuery.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清空搜索',
                          icon: Icon(
                            FLucideIcons.x,
                            size: 14,
                            color: tokens.inkMuted,
                          ),
                          onPressed: () {
                            _postSearchCtrl.clear();
                            setState(() => _postSearchQuery = '');
                            unawaited(_loadPostsPage(reset: true));
                          },
                        ),
                  hintText: '搜索原帖标题、正文或引用上文…',
                  hintStyle: type.quoteBody.copyWith(
                    fontSize: 12.5,
                    color: tokens.inkMuted,
                  ),
                  filled: true,
                  fillColor: tokens.bgSurface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    borderSide: BorderSide(color: tokens.borderSubtle),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    borderSide: BorderSide(color: tokens.borderSubtle),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    borderSide: BorderSide(color: tokens.borderStrong),
                  ),
                ),
              ),
            ],
          ),
        ),

        // Posts List
        Expanded(
          child: _loadingPosts && _cachedPosts.isEmpty
              ? const Center(
                  child: EditorialPulseSkeleton(width: 140, height: 14),
                )
              : _cachedPosts.isEmpty
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: EditorialEmptyState(
                    icon: FLucideIcons.messageSquare,
                    title:
                        _postSearchQuery.trim().isNotEmpty ||
                            _postBoardFilter != null ||
                            _postRoleFilter != MemberPostRoleFilter.all
                        ? '当前筛选条件下暂无匹配发言'
                        : '本地尚未缓存该成员的发言记录',
                    subtitle:
                        _postSearchQuery.trim().isNotEmpty ||
                            _postBoardFilter != null ||
                            _postRoleFilter != MemberPostRoleFilter.all
                        ? '可尝试清空关键词或切换至「全部」。'
                        : '浏览包含 TA 的帖子后将自动收录。',
                  ),
                )
              : ListView.builder(
                  controller: widget.scrollController,
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: _cachedPosts.length + (_hasMorePosts ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index >= _cachedPosts.length) {
                      return Padding(
                        padding: const EdgeInsets.all(14),
                        child: Center(
                          child: EditorialButton(
                            label: _loadingPosts ? '加载中…' : '加载更多发言',
                            compact: true,
                            variant: EditorialButtonVariant.subtle,
                            onPressed: _loadingPosts
                                ? null
                                : () => unawaited(_loadPostsPage(reset: false)),
                          ),
                        ),
                      );
                    }
                    final post = _cachedPosts[index];
                    return MemberCachedPostRow(
                      post: post,
                      onTap: () => _jumpToPost(
                        threadId: post.threadId,
                        postId: post.postId,
                        title: post.threadTitle,
                        boardId: post.boardId,
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _showBoardFilterMenu(List<MemberBoardBreakdown> boards) async {
    final profile = DejavuLayoutProfile.of(context);
    final isWide =
        profile.usesMasterDetail && !profile.prefersFullscreenCompactModals;
    final anchorRect = editorialAnchorRectFromContext(
      _boardFilterBtnKey.currentContext,
    );

    Widget buildMenu(BuildContext menuCtx, VoidCallback close) {
      final tokens = DejavuThemeTokens.of(menuCtx);
      final type = DejavuTypography.of(menuCtx);

      Widget item({
        required Key key,
        required String label,
        String? trailing,
        required bool selected,
        required VoidCallback onTap,
      }) {
        return InkWell(
          key: key,
          onTap: () {
            onTap();
            close();
          },
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: selected ? tokens.accentPrimarySoft : Colors.transparent,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.uiLabel.copyWith(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected
                          ? tokens.accentPrimary
                          : tokens.inkPrimary,
                    ),
                  ),
                ),
                if (trailing != null)
                  Text(
                    trailing,
                    style: type.metaMono.copyWith(
                      fontSize: 11,
                      color: selected ? tokens.accentPrimary : tokens.inkMuted,
                    ),
                  ),
              ],
            ),
          ),
        );
      }

      return ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 280),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              item(
                key: const Key('member_posts_board_opt_all'),
                label: '全部版块',
                selected: _postBoardFilter == null,
                onTap: () {
                  setState(() => _postBoardFilter = null);
                  unawaited(_loadPostsPage(reset: true));
                },
              ),
              for (final b in boards)
                item(
                  key: Key('member_posts_board_opt_${b.boardId}'),
                  label: b.boardName,
                  trailing: '${b.totalPosts}',
                  selected: _postBoardFilter == b.boardId,
                  onTap: () {
                    setState(() => _postBoardFilter = b.boardId);
                    unawaited(_loadPostsPage(reset: true));
                  },
                ),
            ],
          ),
        ),
      );
    }

    if (isWide) {
      await showEditorialAnchoredPopover<void>(
        context: context,
        anchorRect: anchorRect,
        width: 240,
        margin: 12,
        gap: 6,
        align: EditorialPopoverHorizontalAlign.left,
        barrierLabel: '关闭版块筛选',
        surfaceKey: const Key('member_posts_board_popover'),
        padding: const EdgeInsets.all(8),
        builder: (popCtx, close) => buildMenu(popCtx, close),
      );
      return;
    }

    await showEditorialAdaptiveSheet<void>(
      context: context,
      builder: (sheetCtx, isDialog) => EditorialSheetContainer(
        isDialog: isDialog,
        title: '按版块筛选',
        child: buildMenu(sheetCtx, () => Navigator.of(sheetCtx).maybePop()),
      ),
    );
  }

  /// Splits the optional trailing `## 样本边界说明` section out of the portrait
  /// Markdown so it can be rendered in its dedicated `bgSubtle` box.
  static (String mainBody, String boundaryBody) _splitBoundarySection(
    String markdown,
  ) {
    final re = RegExp(r'^##\s+样本边界说明\s*$', multiLine: true);
    final m = re.firstMatch(markdown);
    if (m == null) return (markdown.trim(), '');
    final before = markdown.substring(0, m.start).trim();
    final after = markdown.substring(m.end).trim();
    return (before, after);
  }
}
