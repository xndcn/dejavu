import 'dart:async';

import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'semantic/seed.dart';
import 'avatar_cache.dart';
import 'board_directory.dart';
import 'compose_image_processor.dart';
import 'debug/debug_hub.dart';
import 'discuz_reparser.dart';
import 'forum_attachment_service.dart';
import 'forum_image_store.dart';
import 'image_save_service.dart';
import 'network_policy_monitor.dart';
import 'settings_state.dart';
import 'video_metadata_cache.dart';

part 'feed_gist_controller.dart';

/// Forum search context used by the shared feed when browsing an author's topics.
typedef MemberTopics = ({String userId, String username, String? searchPath});

/// Landing page for a thread title in a feed or reading history.
PageLocator threadTitleLocator(WidgetRef ref, String? lastReadPostId) {
  if (lastReadPostId != null &&
      ref.read(appSettingsProvider).resumeReadingPosition) {
    return ContainingPost(lastReadPostId);
  }
  return const PageNumber(1);
}

/// Selected thread intent carried into the reader canvas / route.
final class ThreadSelection {
  const ThreadSelection({
    required this.threadId,
    required this.locator,
    this.initialTitle,
    this.boardId,
    this.authorName,
    this.replyCount,
    this.filterAuthorId,
    this.openReplies = false,
    this.openAiOnEnter = false,
    this.openComposerOnEnter = false,
    this.returnToCollections = false,
    this.returnToDaily = false,
    this.readOrigin = ReadOrigin.feed,
    this.readTopic,
    this.spotlightOnEnter = false,
    this.spotlightIsAi = false,
  });
  final String threadId;
  final PageLocator locator;
  final String? initialTitle;
  final String? boardId;
  final String? authorName;
  final int? replyCount;
  final String? filterAuthorId;
  final bool openReplies;
  final bool openAiOnEnter;
  final bool openComposerOnEnter;
  final bool returnToCollections;
  final bool returnToDaily;
  final ReadOrigin readOrigin;
  final String? readTopic;
  final bool spotlightOnEnter;
  final bool spotlightIsAi;
}

/// Optional launch intent passed into AI Studio (e.g., jump straight into
/// "追问本帖" Q&A or ask about a specific floor).
final class AiStudioLaunchIntent {
  const AiStudioLaunchIntent({
    required this.threadId,
    this.startInQa = false,
    this.summaryMode,
    this.focusedPostId,
    this.focusedFloor,
    this.focusedImage,
    this.prefilledQuestion,
  });

  final String threadId;
  final bool startInQa;
  final SummaryMode? summaryMode;
  final String? focusedPostId;
  final int? focusedFloor;
  final String? prefilledQuestion;
  final AiImageTarget? focusedImage;

  factory AiStudioLaunchIntent.forImage(AiImageTarget target) =>
      AiStudioLaunchIntent(
        threadId: target.threadId,
        startInQa: true,
        focusedFloor: target.floor,
        focusedPostId: target.postId,
        focusedImage: target,
      );
}

/// Active section inside the "我的" Editorial Dossier & Secondary Settings hub.
enum MeWorkspaceSection {
  overview,
  collections,
  activity,
  alerts,
  footprint,
  appearance,
  onDevice,
  ai,
  storage,
  debug,
}

/// Sub-tabs inside "排印预览与阅读行为".
enum AppearanceSettingsTab { typographyPreview, behaviorAndExtensions }

/// Sub-tabs inside "AI 引擎、工坊与账本".
enum AiSettingsTab { connection, webAndPrompts, usageAndBudget }

/// Application-layer board sort modes. Keeps protocol-layer [ThreadListMode]
/// strictly scoped to remote `forumdisplay.php` modes while adding local
/// zero-token velocity ranking.
enum FeedSortMode {
  latest,
  hot,
  digest,
  velocity;

  /// Maps remote forum modes to [ThreadListMode]; returns `null` for local
  /// modes such as [velocity].
  ThreadListMode? get remoteMode => switch (this) {
    FeedSortMode.latest => ThreadListMode.latest,
    FeedSortMode.hot => ThreadListMode.hot,
    FeedSortMode.digest => ThreadListMode.digest,
    FeedSortMode.velocity => null,
  };
}

/// Complete production dependency graph initialized before [runApp].
final class AppDependencies {
  AppDependencies({
    required this.adapter,
    required this.database,
    required this.scheduler,
    required this.repository,
    required this.prefetcher,
    required this.summaryStore,
    required this.hotRadarStore,
    required this.dailyDigestStore,
    required this.usageLedger,
    required this.cacheEvictor,
    required this.historyPruner,
    required this.avatarCache,
    required this.prefs,
    required this.secretStore,
    DebugHub? debugHub,
    ForumImageStore? imageStore,
    this.attachmentService,
    NetworkPolicyMonitor? networkPolicy,
    VideoMediaResolver? videoMediaResolver,
    ImageSaveService? imageSaveService,
    ProfileStatsStore? profileStatsStore,
    CollectionsStore? collectionsStore,
    ComposeDraftStore? composeDraftStore,
    MyActivityStore? myActivityStore,
    UnifiedLocalSearchStore? unifiedLocalSearchStore,
    ComposeImageProcessor? composeImageProcessor,
    this.supportDirPath,
  }) : debugHub = debugHub ?? DebugHub(),
       imageStore = imageStore ?? ForumImageStore(null),
       networkPolicy = networkPolicy ?? NetworkPolicyMonitor(),
       _imageSaveService = imageSaveService,
       videoMediaResolver = videoMediaResolver ?? VideoMediaResolver(),
       storageInspector = StorageInspector(database),
       profileStatsStore =
           profileStatsStore ??
           ProfileStatsStore(
             database,
             catalog: repository.catalog,
             tradeEnabled: () => tradeExtensionPreference(prefs),
           ),
       collectionsStore =
           collectionsStore ??
           CollectionsStore(
             db: database,
             adapter: adapter,
             catalog: repository.catalog,
             reparser: repository.reparser,
             tradeEnabled: () => tradeExtensionPreference(prefs),
             scheduler: scheduler,
           ),
       composeDraftStore = composeDraftStore ?? ComposeDraftStore(database),
       myActivityStore = myActivityStore ?? MyActivityStore(database),
       composeImageProcessor =
           composeImageProcessor ??
           ComposeImageProcessor(
             rootDirPath: supportDirPath ?? Directory.systemTemp.path,
           ),
       unifiedLocalSearchStore =
           unifiedLocalSearchStore ??
           UnifiedLocalSearchStore(database, siteId: adapter.siteId);

  final DebugHub debugHub;
  final StorageInspector storageInspector;
  final ForumAdapter adapter;
  final DejavuDatabase database;
  late final aiRuntimeStore = AiRuntimeStore(database, adapter.siteId);
  final RequestScheduler scheduler;
  final ForumRepository repository;
  final Prefetcher prefetcher;
  final SummaryStore summaryStore;
  final HotRadarStore hotRadarStore;
  final DailyDigestStore dailyDigestStore;
  final UsageLedger usageLedger;
  final CacheEvictor cacheEvictor;
  final HistoryPruner historyPruner;
  final AvatarDiskCache avatarCache;
  final ForumImageStore imageStore;
  final ForumAttachmentService? attachmentService;
  final NetworkPolicyMonitor networkPolicy;
  final VideoMediaResolver videoMediaResolver;
  final ImageSaveService? _imageSaveService;
  late final ImageSaveService imageSaveService =
      _imageSaveService ?? ImageSaveService(imageStore);
  final SharedPreferences prefs;
  final SecretStore secretStore;
  final ProfileStatsStore profileStatsStore;
  final CollectionsStore collectionsStore;
  final ComposeDraftStore composeDraftStore;
  final MyActivityStore myActivityStore;
  final ComposeImageProcessor composeImageProcessor;
  final UnifiedLocalSearchStore unifiedLocalSearchStore;
  final String? supportDirPath;

  static Future<AppDependencies> createProduction() async {
    final supportDir = await getApplicationSupportDirectory();
    final cookieDir = p.join(supportDir.path, 'cookies');
    final crashRingFile = File(p.join(supportDir.path, 'crash_ring.jsonl'));
    final hub = DebugHub(crashRingFile: crashRingFile);
    // Independent startup reads overlap instead of queueing before runApp.
    final (_, prefs) = await (
      hub.loadPersistedCrashes(),
      SharedPreferences.getInstance(),
    ).wait;
    bool tradeEnabled() => tradeExtensionPreference(prefs);
    late final Future<String?> Function(Uri) forumCookieHeader;
    final routes = TransportRoutes();
    final network = NetworkPolicyMonitor(
      onNetworkChanged: routes.reset,
      defaultChanges: NetworkPolicyMonitor.platformChanges(),
    );
    final adapter = Discuz7Adapter(
      networkType: () => network.transport,
      tradeEnabled: tradeEnabled,
      cookieDirectory: cookieDir,
      networkObserver: hub,
      httpClientFactory: (jar, base) {
        forumCookieHeader = (uri) async {
          final cookies = await jar.loadForRequest(uri);
          return cookies
              .map((cookie) => '${cookie.name}=${cookie.value}')
              .join('; ');
        };
        return createDefaultDiscuzDio(jar, base, routes: routes);
      },
    );
    final db = DejavuDatabase(driftDatabase(name: 'dejavu'));
    final scheduler = RequestScheduler();
    const reparser = DiscuzIsolateReparser();
    final repository = ForumRepository(
      tradeEnabled: tradeEnabled,
      adapter: adapter,
      db: db,
      scheduler: scheduler,
      reparser: reparser,
    );
    final prefetcher = Prefetcher(repository);

    Directory? avatarDir;
    var imageDir = Directory(p.join(supportDir.path, 'post_images'));
    try {
      final cacheDir = await getApplicationCacheDirectory();
      avatarDir = Directory(p.join(cacheDir.path, 'avatars'));
      imageDir = Directory(p.join(cacheDir.path, 'post_images'));
    } catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stackTrace),
      );
    }

    final media = MediaCacheStore(db, adapter.siteId);
    network.start();
    hub.images.network = () => network.transport;
    final images = ForumImageStore(
      imageDir,
      routes: routes,
      traces: hub.images,
      indexStore: media,
      forumBase: adapter.baseUri,
      cookieHeader: forumCookieHeader,
      adoptAfter: () => WidgetsBinding.instance.waitUntilFirstFrameRasterized,
    );
    final videoResolver = VideoMediaResolver(
      persistence: DriftVideoMetadataCachePersistence(media),
    );
    final deps = AppDependencies(
      debugHub: hub,
      adapter: adapter,
      database: db,
      scheduler: scheduler,
      repository: repository,
      prefetcher: prefetcher,
      summaryStore: DriftSummaryStore(db),
      hotRadarStore: DriftHotRadarStore(db),
      dailyDigestStore: DriftDailyDigestStore(db),
      usageLedger: DriftUsageLedger(db),
      cacheEvictor: CacheEvictor(db),
      historyPruner: HistoryPruner(db),
      avatarCache: AvatarDiskCache(avatarDir),
      imageStore: images,
      attachmentService: ForumAttachmentService(
        forumBase: adapter.baseUri,
        cookieHeader: forumCookieHeader,
        onSessionExpired: adapter.notifySessionExpired,
      ),
      networkPolicy: network,
      videoMediaResolver: videoResolver,
      prefs: prefs,
      secretStore: PlatformSecretStore(),
      supportDirPath: supportDir.path,
    );

    // Load task recovery before the first provider read. The price directory
    // is used only when configuring prices or opening the model picker.
    await (
      videoResolver.initialize(),
      initializeBoardDirectory(repository, prefs),
      deps.aiRuntimeStore.initialize(),
    ).wait;
    // Avoid competing with the first forum queries on the same database.
    // An image requested earlier still starts the shared read via ready.
    unawaited(
      WidgetsBinding.instance.waitUntilFirstFrameRasterized.then(
        (_) => images.initialize(),
      ),
    );

    // Delayed non-blocking background maintenance (cache eviction & history pruning).
    unawaited(
      Future<void>.delayed(const Duration(seconds: 5), () async {
        try {
          await deps.cacheEvictor.evictIfNeeded();
          await deps.historyPruner.prune(DateTime.now().toUtc());
          await deps.avatarCache.enforceCap();
          await deps.imageStore.enforceCap();
        } catch (_) {}
      }),
    );

    return deps;
  }

  void disposeImages() {
    networkPolicy.dispose();
    imageStore.dispose();
    attachmentService?.dispose();
    videoMediaResolver.dispose();
  }

  /// Creates a fresh [LlmProvider] from current settings (caller owns `close()`).
  LlmProvider? createLlmProvider(
    AppSettings settings, {
    String? featureTag,
    bool privateText = false,
    LlmReasoningEffort? reasoningEffortOverride,
    AiWebSearchConfig? webSearchConfigOverride,
    void Function(String baseUrl, String model, LlmResolvedProtocol protocol)?
    onProtocolNegotiated,
    void Function(String, String, bool)? onVisionNegotiated,
  }) {
    if (!settings.aiEnabled || !settings.isLlmConfigured) return null;
    return OpenAiCompatibleProvider(
      traceObserver: privateText ? null : debugHub,
      featureTag: featureTag,
      apiKey: settings.apiKey,
      baseUrl: settings.llmBaseUrl,
      model: settings.llmModel,
      id: settings.llmPresetId,
      apiMode: settings.llmApiMode,
      reasoningEffort: reasoningEffortOverride ?? settings.llmReasoningEffort,
      onVisionNegotiated: onVisionNegotiated,
      visionUnsupportedUntil: settings.textOnlyUntil(
        settings.llmBaseUrl,
        settings.llmModel,
      ),
      initialResolvedProtocol: settings.negotiatedProtocolFor(
        settings.llmBaseUrl,
        settings.llmModel,
      ),
      onProtocolNegotiated: (baseUrl, model, protocol) {
        unawaited(
          AppSettingsController.writeNegotiatedProtocol(
            prefs,
            baseUrl: baseUrl,
            model: model,
            protocol: protocol,
          ),
        );
        onProtocolNegotiated?.call(baseUrl, model, protocol);
      },
      webSearchConfig: webSearchConfigOverride ?? settings.toWebSearchConfig(),
    );
  }
}

final appDependenciesProvider = Provider<AppDependencies>(
  (ref) => throw StateError('appDependenciesProvider must be overridden'),
);

final appSettingsProvider =
    NotifierProvider<AppSettingsController, AppSettings>(() {
      throw StateError('appSettingsProvider must be overridden');
    });

final forumAdapterProvider = Provider<ForumAdapter>(
  (ref) => ref.watch(appDependenciesProvider).adapter,
);

final forumRepositoryProvider = Provider<ForumRepository>(
  (ref) => ref.watch(appDependenciesProvider).repository,
);

final citationFloorExcerptProvider = FutureProvider.autoDispose
    .family<String, (String, int)>((ref, target) {
      return ref
          .watch(forumRepositoryProvider)
          .cachedFloorExcerpt(target.$1, target.$2);
    });

final boardCatalogProvider = Provider<BoardCatalog>(
  (ref) => ref.watch(forumRepositoryProvider).catalog,
);
final visibleRootBoardsProvider = Provider<List<Board>>((ref) {
  final catalog = ref.watch(boardCatalogProvider);
  final siteId = catalog.siteId;
  ref.watch(appSettingsProvider.select((s) => s.enabledRootBoardsBySite));
  final settings = ref.read(appSettingsProvider);
  return settings.resolveVisibleRootBoards(catalog, siteId);
});

final visibleRootBoardIdsProvider = Provider<List<String>>(
  (ref) => ref
      .watch(visibleRootBoardsProvider)
      .map((b) => b.id)
      .toList(growable: false),
);

/// The boards named [roots] together with their subforums.
Set<String> boardIdsUnder(BoardCatalog catalog, Iterable<String> roots) => {
  for (final root in roots) ...[
    root,
    for (final child in catalog.children(root)) child.id,
  ],
};

/// Returns whether [boardId] (including subforums mapped via `catalog.rootOf`)
/// belongs to the user's currently visible root boards.
bool isBoardIdVisible(
  String? boardId, {
  required BoardCatalog catalog,
  required List<String> visibleRootIds,
}) {
  if (boardId == null || boardId.isEmpty) return true;
  final root = catalog.rootOf(boardId);
  return visibleRootIds.contains(root);
}

final isBoardVisibleProvider = Provider<bool Function(String? boardId)>((ref) {
  final catalog = ref.watch(boardCatalogProvider);
  final visibleIds = ref.watch(visibleRootBoardIdsProvider);
  return (boardId) =>
      isBoardIdVisible(boardId, catalog: catalog, visibleRootIds: visibleIds);
});

/// Whether the Trade extension is effectively active: requires BOTH the user's
/// `tradeExtensionEnabled` preference AND at least one visible trade-capable
/// root board. Hiding Buy & Sell puts Trade into silent dormancy without
/// mutating the persisted preference.
final tradeExtensionEffectiveProvider = Provider<bool>((ref) {
  final catalog = ref.watch(boardCatalogProvider);
  final visibleIds = ref.watch(visibleRootBoardIdsProvider);
  final prefEnabled = ref.watch(
    appSettingsProvider.select((s) => s.tradeExtensionEnabled),
  );
  return prefEnabled &&
      visibleIds.any((id) => catalog.supports(TradeExtension.id, id));
});

final tradeExtensionProvider = Provider<TradeExtension>(
  (ref) => TradeExtension(
    ref.watch(boardCatalogProvider),
    enabled: ref.watch(tradeExtensionEffectiveProvider),
  ),
);

final boardIntelligenceProvider = Provider<BoardIntelligence>((ref) {
  final trade = ref.watch(tradeExtensionProvider);
  return BoardIntelligence(trade.catalog, [TradeIntelligence(trade)]);
});

final prefetcherProvider = Provider<Prefetcher>(
  (ref) => ref.watch(appDependenciesProvider).prefetcher,
);

final imageReadingStoreProvider = Provider<AiImageReadingStore>(
  (ref) => DriftImageReadingStore(ref.watch(appDependenciesProvider).database),
);
final imageReadingProvider = StreamProvider.autoDispose
    .family<StoredImageReading?, String>((ref, key) {
      final site = ref.watch(forumRepositoryProvider).siteId;
      return ref.watch(imageReadingStoreProvider).watchByKey(site, key);
    });
final summaryStoreProvider = Provider<SummaryStore>(
  (ref) => ref.watch(appDependenciesProvider).summaryStore,
);

final hotRadarStoreProvider = Provider<HotRadarStore>(
  (ref) => ref.watch(appDependenciesProvider).hotRadarStore,
);

final dailyDigestStoreProvider = Provider<DailyDigestStore>(
  (ref) => ref.watch(appDependenciesProvider).dailyDigestStore,
);

final modelsDevClientProvider =
    Provider<
      Future<ModelsDevCatalog> Function(LlmCancelToken, ProgressCallback)
    >(
      (ref) =>
          (token, onProgress) => const ModelsDevPricingClient().fetch(
            cancelToken: token,
            onProgress: onProgress,
          ),
    );

final usageLedgerProvider = Provider<UsageLedger>(
  (ref) => ref.watch(appDependenciesProvider).usageLedger,
);

final avatarCacheProvider = Provider<AvatarDiskCache>(
  (ref) => ref.watch(appDependenciesProvider).avatarCache,
);

final profileStatsStoreProvider = Provider<ProfileStatsStore>(
  (ref) => ref.watch(appDependenciesProvider).profileStatsStore,
);

final collectionsStoreProvider = Provider<CollectionsStore>(
  (ref) => ref.watch(appDependenciesProvider).collectionsStore,
);

final composeDraftStoreProvider = Provider<ComposeDraftStore>(
  (ref) => ref.watch(appDependenciesProvider).composeDraftStore,
);

final myActivityStoreProvider = Provider<MyActivityStore>(
  (ref) => ref.watch(appDependenciesProvider).myActivityStore,
);

final composeImageProcessorProvider = Provider<ComposeImageProcessor>(
  (ref) => ref.watch(appDependenciesProvider).composeImageProcessor,
);

final unifiedLocalSearchStoreProvider = Provider<UnifiedLocalSearchStore>(
  (ref) => ref.watch(appDependenciesProvider).unifiedLocalSearchStore,
);

/// Global launcher hook wired by [DejavuApp] so any top bar, contextual find
/// bar ("全站搜 ↗"), Intelligence Hub ("✦ AI 搜索 ↗"), or keyboard shortcut
/// (`Ctrl+Shift+F` / `/`) can open the unified 3-track search surface without
/// threading callbacks everywhere.
final class GlobalSearchLauncher {
  void Function({
    String initialQuery,
    bool startInRemote,
    bool startInAi,
    bool? initialIncludeRemote,
    String? initialAiArtifactId,
    LocalSearchCategory initialCategory,
    String? boardId,
  })?
  openSearch;

  /// Lists what is like [seed]. A result opened on the desktop can go back to
  /// [from].
  void Function(SemanticSeed seed, {ReaderHistoryEntry? from})? openSimilar;
}

final globalSearchLauncherProvider = Provider<GlobalSearchLauncher>(
  (ref) => GlobalSearchLauncher(),
);

/// Reactive total draft count for the active site.
final composeDraftCountProvider = StreamProvider<int>((ref) {
  final siteId = ref.watch(forumAdapterProvider).siteId;
  return ref.watch(composeDraftStoreProvider).watchDraftCount(siteId);
});

/// Reactive set of thread IDs that currently have a saved reply draft.
final draftThreadIdsProvider = StreamProvider<Set<String>>((ref) {
  final siteId = ref.watch(forumAdapterProvider).siteId;
  return ref.watch(composeDraftStoreProvider).watchDraftThreadIds(siteId);
});

/// Reactive set of remotely favorited thread IDs for the active site.
final favoriteThreadIdsProvider = StreamProvider<Set<String>>(
  (ref) => ref.watch(collectionsStoreProvider).watchFavoriteThreadIds(),
);

/// Reactive collection counts (`favoriteCount`, `uncaughtFavoriteCount`, `noteCount`).
final collectionCountsProvider = StreamProvider<CollectionCounts>(
  (ref) => ref.watch(collectionsStoreProvider).watchCollectionCounts(),
);

/// Where the user jumped into Collections ("收藏") from, so Back returns
/// directly to the originating surface instead of dropping into Me overview.
enum CollectionsReturnTarget { feed, reader }

/// Optional deep-link launch intent into Collections ("收藏") page
/// (e.g. clicking `笔记 N` badge on a feed/favorite thread row or `书册 ↗`
/// in the reader minimap directory).
final class CollectionsLaunchIntent {
  const CollectionsLaunchIntent({
    this.initialTabIndex = 0,
    this.focusThreadId,
    this.focusPostId,
    this.expandGroupedBook = true,
    this.returnTarget,
  });

  /// `0` = 主题收藏, `1` = 楼层笔记.
  final int initialTabIndex;
  final String? focusThreadId;
  final String? focusPostId;
  final bool expandGroupedBook;
  final CollectionsReturnTarget? returnTarget;
}

class _CollectionsLaunchIntentNotifier
    extends Notifier<CollectionsLaunchIntent?> {
  @override
  CollectionsLaunchIntent? build() => null;
  void set(CollectionsLaunchIntent? value) => state = value;
}

final collectionsLaunchIntentProvider =
    NotifierProvider<
      _CollectionsLaunchIntentNotifier,
      CollectionsLaunchIntent?
    >(
      _CollectionsLaunchIntentNotifier.new,
      name: 'collectionsLaunchIntentProvider',
    );

/// Keyboard/Escape handle registered by the active Collections page so global
/// `Esc` peels back sheets -> note editor -> search focus -> return.

/// Optional deep-link launch intent into My Activity ("发言") page
/// (e.g. Command Palette -> 打开本地草稿箱 / 我的发言).
final class ActivityLaunchIntent {
  const ActivityLaunchIntent({this.initialTabIndex = 0});

  /// `0` = 已发主题, `1` = 已发回帖, `2` = 本地草稿.
  final int initialTabIndex;
}

class _ActivityLaunchIntentNotifier extends Notifier<ActivityLaunchIntent?> {
  @override
  ActivityLaunchIntent? build() => null;
  void set(ActivityLaunchIntent? value) => state = value;
}

final activityLaunchIntentProvider =
    NotifierProvider<_ActivityLaunchIntentNotifier, ActivityLaunchIntent?>(
      _ActivityLaunchIntentNotifier.new,
      name: 'activityLaunchIntentProvider',
    );

final class CollectionsKeyboardHandle {
  bool Function()? handleEscape;
  VoidCallback? openFindBar;
  VoidCallback? moveNext;
  VoidCallback? movePrevious;
}

final collectionsKeyboardHandleProvider = Provider<CollectionsKeyboardHandle>(
  (ref) => CollectionsKeyboardHandle(),
);

/// Persisted & live current authenticated session (uid + username).
class CurrentSessionController extends Notifier<Session?> {
  static const String _uidKey = 'session_user_id';
  static const String _usernameKey = 'session_username';
  static const String _siteIdKey = 'session_site_id';

  @override
  Session? build() {
    final prefs = ref.watch(appDependenciesProvider).prefs;
    final uid = prefs.getString(_uidKey);
    final username = prefs.getString(_usernameKey);
    final siteId = prefs.getString(_siteIdKey) ?? '4d4y';
    if (uid == null || uid.isEmpty || username == null || username.isEmpty) {
      return null;
    }
    return Session(
      siteId: siteId,
      userId: uid,
      username: username,
      restoredAt: DateTime.now().toUtc(),
    );
  }

  ForumEntry? _entry;
  Future<Session?>? _restoring;

  ForumEntry? takeEntry() {
    final entry = _entry;
    _entry = null;
    return entry;
  }

  void invalidateRestore() {
    _restoring = null;
    _entry = null;
  }

  /// Survives disposal of the login route when the disk cache wins.
  Future<Session?> restore({ForumEntry? entry}) {
    if (entry == null && _restoring != null) return _restoring!;
    _entry = entry;
    final repo = ref.read(forumRepositoryProvider);
    final response =
        entry?.session ?? repo.scheduler.schedule(repo.adapter.restoreSession);
    late final Future<Session?> pending;
    pending = response
        .then((session) {
          if (!ref.mounted || _restoring != pending) return null;
          if (session != null) unawaited(_persist(session));
          return session;
        })
        .whenComplete(() {
          if (_restoring == pending) _restoring = null;
        });
    return _restoring = pending;
  }

  Future<void> setSession(Session session, {ForumEntry? entry}) {
    invalidateRestore();
    _entry = entry;
    return _persist(session);
  }

  Future<void> _persist(Session session) async {
    state = session;
    final prefs = ref.read(appDependenciesProvider).prefs;
    for (final (key, value) in [
      (_siteIdKey, session.siteId),
      (_uidKey, session.userId),
      (_usernameKey, session.username),
    ]) {
      if (prefs.getString(key) != value) await prefs.setString(key, value);
    }
  }

  Future<void> clearSession() async {
    invalidateRestore();
    state = null;
    final prefs = ref.read(appDependenciesProvider).prefs;
    await prefs.remove(_uidKey);
    await prefs.remove(_usernameKey);
  }
}

final currentSessionProvider =
    NotifierProvider<CurrentSessionController, Session?>(
      CurrentSessionController.new,
    );

class _MeSectionNotifier extends Notifier<MeWorkspaceSection> {
  @override
  MeWorkspaceSection build() => MeWorkspaceSection.overview;
  void set(MeWorkspaceSection value) => state = value;
}

final meWorkspaceSectionProvider =
    NotifierProvider<_MeSectionNotifier, MeWorkspaceSection>(
      _MeSectionNotifier.new,
      name: 'meWorkspaceSectionProvider',
    );

class _AppearanceTabNotifier extends Notifier<AppearanceSettingsTab> {
  @override
  AppearanceSettingsTab build() => AppearanceSettingsTab.typographyPreview;
  void set(AppearanceSettingsTab value) => state = value;
}

final appearanceSettingsTabProvider =
    NotifierProvider<_AppearanceTabNotifier, AppearanceSettingsTab>(
      _AppearanceTabNotifier.new,
      name: 'appearanceSettingsTabProvider',
    );

class _AiSettingsTabNotifier extends Notifier<AiSettingsTab> {
  @override
  AiSettingsTab build() => AiSettingsTab.connection;
  void set(AiSettingsTab value) => state = value;
}

final aiSettingsTabProvider =
    NotifierProvider<_AiSettingsTabNotifier, AiSettingsTab>(
      _AiSettingsTabNotifier.new,
      name: 'aiSettingsTabProvider',
    );

/// Active navigation destination index (0=Feed, 1=AI Intelligence, 2=Settings).
class _IntStateNotifier extends Notifier<int> {
  _IntStateNotifier(this._initial);
  final int _initial;
  @override
  int build() => _initial;
  void set(int value) => state = value;
  void bump() => state = state + 1;
}

/// Bumped whenever [ReaderMemoryProfile] is mutated from any surface
/// (Settings, Intelligence Hub, Dream consolidation, or semi-auto proposals).
final readerMemoryRevisionProvider = NotifierProvider<_IntStateNotifier, int>(
  () => _IntStateNotifier(0),
  name: 'readerMemoryRevisionProvider',
);

class _StringStateNotifier extends Notifier<String> {
  @override
  String build() {
    final visible = ref.read(visibleRootBoardsProvider);
    ref.listen<List<Board>>(visibleRootBoardsProvider, (_, next) {
      if (next.isEmpty) return;
      if (!next.any((b) => b.id == state)) {
        state = next.first.id;
        ref.read(activeSubforumIdProvider.notifier).set(null);
        ref.read(activeSubforumNameProvider.notifier).set(null);
      }
    });
    return visible.firstOrNull?.id ??
        ref.read(boardCatalogProvider).roots.firstOrNull?.id ??
        '';
  }

  void set(String value) => state = value;
}

class _NullableStringNotifier extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? value) => state = value;
}

class _BoolStateNotifier extends Notifier<bool> {
  _BoolStateNotifier(this._initial);
  final bool _initial;
  @override
  bool build() => _initial;
  void set(bool value) => state = value;
  void toggle() => state = !state;
}

class _ThreadSelectionNotifier extends Notifier<ThreadSelection?> {
  @override
  ThreadSelection? build() => null;
  void select(ThreadSelection? selection) => state = selection;
}

/// Snapshot pushed onto [readerHistoryStackProvider] when navigating from one
/// thread to another inside the desktop split-pane reader so users can jump
/// back cleanly via topbar `← 返回原帖`, bottom capsule, or `Alt+←`.
final class ReaderHistoryEntry {
  const ReaderHistoryEntry({
    required this.selection,
    required this.title,
    this.floor,
  });

  final ThreadSelection selection;
  final String title;
  final int? floor;
}

class _ReaderHistoryStackNotifier extends Notifier<List<ReaderHistoryEntry>> {
  @override
  List<ReaderHistoryEntry> build() => const <ReaderHistoryEntry>[];

  void push(ReaderHistoryEntry entry) {
    final next = <ReaderHistoryEntry>[...state, entry];
    // Cap depth to 20 to keep memory bounded in long link-hopping sessions.
    state = next.length > 20 ? next.sublist(next.length - 20) : next;
  }

  ReaderHistoryEntry? pop() {
    if (state.isEmpty) return null;
    final last = state.last;
    state = state.sublist(0, state.length - 1);
    return last;
  }

  void clear() {
    if (state.isNotEmpty) state = const <ReaderHistoryEntry>[];
  }
}

final readerHistoryStackProvider =
    NotifierProvider<_ReaderHistoryStackNotifier, List<ReaderHistoryEntry>>(
      _ReaderHistoryStackNotifier.new,
      name: 'readerHistoryStackProvider',
    );

/// Imperative router handle registered by [DejavuApp] so any descendant
/// (reader, AI studio, search, command palette) can open threads, boards,
/// members, or C1 peek drawers through a single entry point.
class ForumLinkNavigationHandle {
  void Function(ThreadSelection selection, {ReaderHistoryEntry? pushOrigin})?
  openThread;
  void Function(String boardId, {FeedSortMode? mode})? openBoard;
  void Function(MemberTopics member)? openMemberTopics;
  VoidCallback? navigateBackInReaderHistory;
}

final forumLinkNavigationHandleProvider = Provider<ForumLinkNavigationHandle>(
  (ref) => ForumLinkNavigationHandle(),
);

class _FeedModeNotifier extends Notifier<FeedSortMode> {
  @override
  FeedSortMode build() => FeedSortMode.latest;
  void set(FeedSortMode mode) => state = mode;
}

final activeNavTabProvider = NotifierProvider<_IntStateNotifier, int>(
  () => _IntStateNotifier(0),
  name: 'activeNavTabProvider',
);

final activeParentBoardProvider =
    NotifierProvider<_StringStateNotifier, String>(
      _StringStateNotifier.new,
      name: 'activeParentBoardProvider',
    );

final activeSubforumIdProvider =
    NotifierProvider<_NullableStringNotifier, String?>(
      _NullableStringNotifier.new,
      name: 'activeSubforumIdProvider',
    );

final activeSubforumNameProvider =
    NotifierProvider<_NullableStringNotifier, String?>(
      _NullableStringNotifier.new,
      name: 'activeSubforumNameProvider',
    );

final activeFeedModeProvider =
    NotifierProvider<_FeedModeNotifier, FeedSortMode>(
      _FeedModeNotifier.new,
      name: 'activeFeedModeProvider',
    );

final unreadOnlyProvider = NotifierProvider<_BoolStateNotifier, bool>(
  () => _BoolStateNotifier(false),
  name: 'unreadOnlyProvider',
);

final selectedThreadProvider =
    NotifierProvider<_ThreadSelectionNotifier, ThreadSelection?>(
      _ThreadSelectionNotifier.new,
      name: 'selectedThreadProvider',
    );

final aiSidePaneOpenProvider = NotifierProvider<_BoolStateNotifier, bool>(
  () => _BoolStateNotifier(false),
  name: 'aiSidePaneOpenProvider',
);

/// In touch Master-Detail mode (phone landscape / medium tablet), toggles the
/// reading canvas between split dual-pane (`false`) and full-width 680px focus
/// mode (`true`). Ephemeral per session (not persisted across restarts).
final readerFocusExpandedProvider = NotifierProvider<_BoolStateNotifier, bool>(
  () => _BoolStateNotifier(false),
  name: 'readerFocusExpandedProvider',
);

class _AiStudioIntentNotifier extends Notifier<AiStudioLaunchIntent?> {
  @override
  AiStudioLaunchIntent? build() => null;
  void set(AiStudioLaunchIntent? intent) => state = intent;
}

final mobileChromeHiddenProvider = NotifierProvider<_BoolStateNotifier, bool>(
  () => _BoolStateNotifier(false),
);

final aiStudioLaunchIntentProvider =
    NotifierProvider<_AiStudioIntentNotifier, AiStudioLaunchIntent?>(
      _AiStudioIntentNotifier.new,
      name: 'aiStudioLaunchIntentProvider',
    );

/// Remembers the last selected [SummaryMode] per thread across panel / bottom
/// sheet collapse and reopen cycles.
class _ThreadSummarySelectedLensNotifier
    extends Notifier<Map<String, SummaryMode>> {
  @override
  Map<String, SummaryMode> build() => const <String, SummaryMode>{};

  void select(String threadId, SummaryMode mode) {
    if (state[threadId] == mode) return;
    state = <String, SummaryMode>{...state, threadId: mode};
  }
}

final threadSummarySelectedLensProvider =
    NotifierProvider<
      _ThreadSummarySelectedLensNotifier,
      Map<String, SummaryMode>
    >(
      _ThreadSummarySelectedLensNotifier.new,
      name: 'threadSummarySelectedLensProvider',
    );

/// Callback registered by active reader so `AppLifecycleListener` can flush
/// progress immediately and rotation sync can snapshot the live reading floor.
class ActiveReadFlusher {
  Future<void> Function({bool pauseSession})? _flush;
  ThreadSelection? Function()? _snapshot;

  void register(
    Future<void> Function({bool pauseSession}) flush, {
    ThreadSelection? Function()? snapshot,
  }) {
    _flush = flush;
    _snapshot = snapshot;
  }

  void unregister(Future<void> Function({bool pauseSession}) flush) {
    if (_flush == flush) {
      _flush = null;
      _snapshot = null;
    }
  }

  ThreadSelection? snapshotActiveSelection() {
    final fn = _snapshot;
    if (fn == null) return null;
    try {
      return fn();
    } catch (_) {
      return null;
    }
  }

  Future<void> flushNow({bool pauseSession = false}) async {
    final fn = _flush;
    if (fn != null) {
      try {
        await fn(pauseSession: pauseSession);
      } catch (_) {}
    }
  }
}

final activeReadFlusherProvider = Provider<ActiveReadFlusher>(
  (ref) => ActiveReadFlusher(),
);

final threadQaStoreProvider = Provider<ThreadQaStore>(
  (ref) => DriftThreadQaStore(ref.watch(forumRepositoryProvider).db),
);

final promptOverrideStoreProvider = Provider<PromptOverrideStore>(
  (ref) => DriftPromptOverrideStore(ref.watch(forumRepositoryProvider).db),
);

final dailyRecapStoreProvider = Provider<DailyRecapStore>(
  (ref) => DriftDailyRecapStore(ref.watch(forumRepositoryProvider).db),
);

final livingArtifactStoreProvider = Provider<LivingArtifactStore>(
  (ref) => DriftLivingArtifactStore(ref.watch(forumRepositoryProvider).db),
);

/// Keyboard/Escape callback handle registered by the active Intelligence Hub
/// so global `Esc` strictly peels back modals -> evidence/drawer -> source focus -> unfocus.
final class IntelligenceHubKeyboardHandle {
  bool Function()? handleEscape;
  VoidCallback? triggerCatchup;
  VoidCallback? moveNextCard;
  VoidCallback? movePrevCard;
  VoidCallback? openFocusedCard;
  VoidCallback? dismissFocusedCard;
}

final intelligenceHubKeyboardHandleProvider =
    Provider<IntelligenceHubKeyboardHandle>(
      (ref) => IntelligenceHubKeyboardHandle(),
    );

/// Escape callback registered by the active [UnifiedSearchSurface] modal so
/// global `Esc` strictly peels back sub-popovers → `DockedEvidenceBar` → modal
/// dismissal (keeping running AI search tasks alive in the background).
final class UnifiedSearchKeyboardHandle {
  bool Function()? handleEscape;
}

final unifiedSearchKeyboardHandleProvider =
    Provider<UnifiedSearchKeyboardHandle>(
      (ref) => UnifiedSearchKeyboardHandle(),
    );

final debugBuildProvider = Provider<bool>((ref) => kDebugMode);
final debugVisibleProvider = Provider<bool>(
  (ref) =>
      ref.watch(debugBuildProvider) ||
      ref.watch(appSettingsProvider.select((s) => s.developerDebugEnabled)),
);
final hudExpandedProvider = NotifierProvider<_BoolStateNotifier, bool>(
  () => _BoolStateNotifier(false),
  name: 'hudExpandedProvider',
);

final hudHandlesBackProvider = Provider<bool>(
  (ref) =>
      ref.watch(hudExpandedProvider) &&
      ref.watch(debugVisibleProvider) &&
      ref.watch(appSettingsProvider.select((s) => s.debugHudEnabled)),
);

/// Short local-context calls and composer research share the same settings, budget and prompt store.
final quickEditorialRequestProvider =
    Provider.family<EditorialRequest?, AiFeature>(
      (ref, feature) => _editorialRequest(ref, feature),
    );

// Use the normal prompt, quota, and ledger, but never record a private draft
// or its corrected text in the HTTP debug inspector.
final privateComposerRequestProvider = Provider<EditorialRequest?>(
  (ref) => _editorialRequest(ref, AiFeature.composerAssist, privateText: true),
);

EditorialRequest? _editorialRequest(
  Ref ref,
  AiFeature feature, {
  bool privateText = false,
}) {
  // Appearance changes, including the inline toggle, should not close a live client.
  ref.watch(
    appSettingsProvider.select(
      (s) => (
        s.aiEnabled,
        s.llmPresetId,
        s.llmBaseUrl,
        s.llmApiMode,
        s.llmModel,
        researchEffort: feature == AiFeature.prePostDuplicateCheck
            ? s.llmReasoningEffort
            : null,
        s.apiKey,
        s.contextWindow,
        s.maxOutputTokens,
        s.dailyTokenLimit,
        s.monthlyTokenLimit,
        s.budgetGuardrailMode,
        s.dailyCostLimit,
        s.monthlyCostLimit,
        s.modelPricingOverrides,
        s.endpointPricing,
        s.inputPricePerMillion,
        s.outputPricePerMillion,
      ),
    ),
  );
  final settings = ref.read(appSettingsProvider);
  if (settings.apiKey.trim().isEmpty) return null;
  final provider = ref
      .watch(appDependenciesProvider)
      .createLlmProvider(
        settings,
        featureTag: feature.name,
        privateText: privateText,
        reasoningEffortOverride: feature == AiFeature.prePostDuplicateCheck
            ? null
            : LlmReasoningEffort.none,
        webSearchConfigOverride: const AiWebSearchConfig(
          mode: AiWebSearchMode.off,
        ),
      );
  if (provider == null) return null;
  ref.onDispose(provider.close);
  return EditorialRequest(
    provider: provider,
    model: settings.llmModel,
    usageLedger: ref.watch(usageLedgerProvider),
    budget: settings.toBudgetConfig(),
    prompts: ref
        .watch(boardIntelligenceProvider)
        .prompts(store: ref.watch(promptOverrideStoreProvider)),
  );
}

final selectionExplainServiceProvider = Provider<SelectionExplainService?>((
  ref,
) {
  final request = ref.watch(
    quickEditorialRequestProvider(AiFeature.selectionExplain),
  );
  return request == null ? null : SelectionExplainService(request: request);
});
