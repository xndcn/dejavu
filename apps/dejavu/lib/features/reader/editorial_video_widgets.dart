import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/foundation.dart' show ValueListenable, kIsWeb;
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/forum_image_store.dart';
import '../gallery/image_progress.dart';
import 'post_image.dart' show ImageReflowAnchorHost;
import 'post_image_layout.dart';
import 'video_platform_labels.dart';
import 'video_player_backend.dart';
import 'youtube_video_session.dart';

/// Maximum tiles visible before a merged video contact-sheet folds at the 6th
/// tile with a `+N` darkroom overlay.
const int kMaxFoldedVideoGroupItems = 6;

/// Reader-scoped environment wiring on-demand video metadata/stream
/// resolution, single-player coordination, persistent cover disk cache, and
/// external URL fallback.
final class ReaderVideoEnvironment {
  const ReaderVideoEnvironment({
    required this.resolver,
    required this.coordinator,
    required this.onOpenExternalUrl,
    this.imageStore,
    this.sessionFactory = _defaultSessionFactory,
    this.autoResolveMetadata = true,
  });

  final VideoMediaResolver resolver;
  final ReaderVideoPlaybackCoordinator coordinator;
  final ValueChanged<String> onOpenExternalUrl;
  final ForumImageStore? imageStore;
  final EditorialVideoSessionFactory sessionFactory;
  final bool autoResolveMetadata;

  static EditorialVideoSession _defaultSessionFactory(
    Uri uri,
    Map<String, String> headers,
  ) => VideoPlayerEditorialSession(uri, headers);
}

/// Formats video duration in seconds as `MM:SS` or `H:MM:SS`.
String formatVideoDuration(int? seconds) {
  if (seconds == null || seconds <= 0) return '播放';
  final d = Duration(seconds: seconds);
  final hours = d.inHours;
  final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (hours > 0) return '$hours:$mins:$secs';
  return '$mins:$secs';
}

String _formatPlaybackDuration(Duration d) {
  final safe = d.isNegative ? Duration.zero : d;
  final hours = safe.inHours;
  final mins = safe.inMinutes.remainder(60).toString().padLeft(2, '0');
  final secs = safe.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (hours > 0) return '$hours:$mins:$secs';
  return '$mins:$secs';
}

String _platformLabel(
  ProjectedVideoShare share,
  ResolvedVideoMedia? resolved,
) => videoPlatformFor(share, resolved).label;

/// Formats viewer counts compactly for live room badges (`32 人在看`, `1.2万人在看`).
String formatLiveViewerCount(int? viewers) {
  if (viewers == null || viewers <= 0) return '';
  if (viewers >= 10000) {
    final wan = viewers / 10000.0;
    return '${wan.toStringAsFixed(wan >= 10 ? 0 : 1)}万人在看';
  }
  return '$viewers 人在看';
}

/// Default assumed aspect ratio before silent metadata resolution returns true
/// dimensions. Short-video platforms default to 9:16 portrait; Bilibili /
/// direct streams default to 16:9 landscape to minimize reflow.
double defaultAspectRatioForShare(ProjectedVideoShare share) =>
    switch (share.share.kind) {
      VideoShareKind.douyinShort || VideoShareKind.douyinLive => 9 / 16,
      VideoShareKind.xiaohongshuNote || VideoShareKind.xiaohongshuLive => 3 / 4,
      VideoShareKind.douyinVideo => 9 / 16,
      VideoShareKind.youtubeVideo ||
      VideoShareKind.bilibiliVideo ||
      VideoShareKind.bilibiliShort ||
      VideoShareKind.bilibiliLive => 16 / 9,
    };

/// Renders a single B1-B editorial video card (inline cinema stage with
/// bottom-right play pill, desktop 9:16 dual-column layout, in-card raw share
/// text drawer, honest non-video degradation, and fullscreen darkroom upgrade).
class EditorialVideoCard extends StatefulWidget {
  const EditorialVideoCard({
    required this.share,
    required this.playerKey,
    required this.environment,
    required this.dimImagesInDarkMode,
    this.initialResolved,
    this.topLeftBadge,
    this.showCloseDockButton = false,
    this.onCloseDock,
    this.autoStartPlayback = false,
    super.key,
  });

  final ProjectedVideoShare share;
  final String playerKey;
  final ReaderVideoEnvironment environment;
  final bool dimImagesInDarkMode;
  final ResolvedVideoMedia? initialResolved;
  final String? topLeftBadge;
  final bool showCloseDockButton;
  final VoidCallback? onCloseDock;
  final bool autoStartPlayback;

  @override
  State<EditorialVideoCard> createState() => _EditorialVideoCardState();
}

class _EditorialVideoCardState extends State<EditorialVideoCard> {
  final _rootKey = GlobalKey();
  final _inlinePlayerKey = GlobalKey();
  final _endKey = GlobalKey();
  final ValueNotifier<ResolvedVideoMedia?> _resolvedNotifier =
      ValueNotifier<ResolvedVideoMedia?>(null);
  ResolvedVideoMedia? get _resolved => _resolvedNotifier.value;
  set _resolved(ResolvedVideoMedia? value) => _resolvedNotifier.value = value;
  bool _resolvingMeta = false;
  bool _resolvingPlay = false;
  String? _playError;
  bool _rawDrawerOpen = false;
  bool _copiedRaw = false;
  VideoCancellationToken? _metaCancel;
  VideoCancellationToken? _playCancel;
  ScrollPosition? _scrollPosition;

  @override
  void initState() {
    super.initState();
    _resolved =
        widget.initialResolved ??
        widget.environment.resolver.peekCached(widget.share.cacheKey);
    widget.environment.coordinator.addListener(_onCoordinatorChanged);
    if (_resolved == null && widget.environment.autoResolveMetadata) {
      unawaited(_loadMetadataSilently());
    }
    if (widget.autoStartPlayback &&
        _resolved?.kind != ResolvedMediaKind.liveOffline &&
        _resolved?.kind != ResolvedMediaKind.imageNote) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_startInlinePlayback());
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextPos = Scrollable.maybeOf(context)?.position;
    if (nextPos != _scrollPosition) {
      _scrollPosition?.removeListener(_onScrollCheckVisibility);
      _scrollPosition = nextPos;
      _scrollPosition?.addListener(_onScrollCheckVisibility);
    }
  }

  @override
  void didUpdateWidget(EditorialVideoCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changedShare =
        oldWidget.share.cacheKey != widget.share.cacheKey ||
        oldWidget.playerKey != widget.playerKey;
    if (changedShare ||
        oldWidget.environment.coordinator != widget.environment.coordinator) {
      _retireSession(oldWidget);
    }
    if (oldWidget.environment.coordinator != widget.environment.coordinator) {
      oldWidget.environment.coordinator.removeListener(_onCoordinatorChanged);
      widget.environment.coordinator.addListener(_onCoordinatorChanged);
    }
    if (changedShare) {
      _metaCancel?.cancel();
      _playCancel?.cancel();
      _playError = null;
      _resolvingMeta = false;
      _resolvingPlay = false;
      _rawDrawerOpen = false;
      _resolved =
          widget.initialResolved ??
          widget.environment.resolver.peekCached(widget.share.cacheKey);
      if (_resolved == null && widget.environment.autoResolveMetadata) {
        unawaited(_loadMetadataSilently());
      }
      if (widget.autoStartPlayback &&
          _resolved?.kind != ResolvedMediaKind.liveOffline &&
          _resolved?.kind != ResolvedMediaKind.imageNote) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_startInlinePlayback());
        });
      }
    } else if (widget.initialResolved != null) {
      final incoming = widget.initialResolved!;
      final current = _resolved;
      final wouldDowngradeStream =
          current != null &&
          current.isStreamFresh &&
          (incoming.streamUrl == null || incoming.streamUrl!.isEmpty);
      if (current == null ||
          (!wouldDowngradeStream &&
              incoming.resolvedAt.isAfter(current.resolvedAt))) {
        _resolved = incoming;
      }
    }
  }

  @override
  void dispose() {
    _metaCancel?.cancel();
    if (widget.environment.coordinator.fullscreenKey != widget.playerKey) {
      _playCancel?.cancel();
    }
    _scrollPosition?.removeListener(_onScrollCheckVisibility);
    widget.environment.coordinator.removeListener(_onCoordinatorChanged);
    if (!widget.environment.coordinator.hasFullscreen) _retireSession(widget);
    _resolvedNotifier.dispose();
    super.dispose();
  }

  // A refreshed post can reuse the same player key for a different URL.
  // Defer notification past build and never stop a newly mounted replacement.
  void _retireSession(EditorialVideoCard card) {
    final coord = card.environment.coordinator;
    final session = coord.activeSession;
    if (!coord.isActive(card.playerKey) || session == null) return;
    scheduleMicrotask(() {
      if (identical(coord.activeSession, session)) {
        unawaited(coord.stop(card.playerKey));
      }
    });
  }

  void _onCoordinatorChanged() {
    if (mounted) setState(() {});
  }

  /// Auto-pauses inline playback if the card scrolls completely out of the
  /// reading viewport so offscreen audio never leaks while reading further.
  void _onScrollCheckVisibility() {
    final coord = widget.environment.coordinator;
    if (!coord.isActive(widget.playerKey) || coord.hasFullscreen) return;
    final session = coord.activeSession;
    if (session == null || !session.state.value.playing) return;
    if (!_playerVisible) unawaited(session.pause());
  }

  bool get _playerVisible {
    final box = (_inlinePlayerKey.currentContext ?? _rootKey.currentContext)
        ?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final viewport = RenderAbstractViewport.maybeOf(box);
    final bounds =
        viewport?.paintBounds ?? Offset.zero & MediaQuery.sizeOf(context);
    final origin = box.localToGlobal(Offset.zero, ancestor: viewport);
    return bounds.overlaps(origin & box.size);
  }

  void _preserveAboveViewport() {
    final endBox = _endKey.currentContext?.findRenderObject();
    if (endBox is! RenderBox || !endBox.attached || !endBox.hasSize) return;
    final viewport = RenderAbstractViewport.maybeOf(endBox);
    if (viewport == null) return;
    final before = endBox.localToGlobal(Offset.zero, ancestor: viewport).dy;
    if (before > 0) return;
    for (
      RenderObject? parent = endBox.parent;
      parent != null && parent != viewport;
      parent = parent.parent
    ) {
      if (parent case final ImageReflowAnchorHost host) {
        host.preserveImageAnchor(endBox);
        return;
      }
    }
  }

  Future<void> _loadMetadataSilently({bool forceRefresh = false}) async {
    if (_resolvingMeta && !forceRefresh) return;
    _metaCancel?.cancel();
    final cancel = VideoCancellationToken();
    _metaCancel = cancel;
    if (mounted) setState(() => _resolvingMeta = true);
    try {
      final result = await widget.environment.resolver.resolve(
        widget.share,
        resolveStream: false,
        forceRefresh: forceRefresh,
        cancellation: cancel,
      );
      if (!mounted || cancel.isCancelled) return;
      if (result.kind == ResolvedMediaKind.liveOffline &&
          widget.environment.coordinator.isActive(widget.playerKey) &&
          !widget.environment.coordinator.hasFullscreen) {
        unawaited(widget.environment.coordinator.stop(widget.playerKey));
      }
      _preserveAboveViewport();
      setState(() {
        _resolved = result;
      });
    } on VideoResolutionCancelledException {
      // Silently aborted on dispose / switch.
    } catch (_) {
      // Keep fallback state on transient network failure.
    } finally {
      if (mounted && identical(_metaCancel, cancel)) {
        setState(() => _resolvingMeta = false);
      }
    }
  }

  bool get _isYouTube => widget.share.share.kind == VideoShareKind.youtubeVideo;

  void _activateYouTube() {
    final session = YouTubeVideoSession(widget.share.share);
    // A scroll while the iframe is loading precedes its first playing event.
    session.onPlaying = () {
      if (mounted) _onScrollCheckVisibility();
    };
    unawaited(
      widget.environment.coordinator.activate(widget.playerKey, session),
    );
    unawaited(session.initialize());
  }

  Future<void> _startInlinePlayback({
    bool immediateSurface = true,
    bool forceRefresh = false,
  }) async {
    if (_isYouTube) {
      final width = _rootKey.currentContext?.size?.width ?? 0;
      if (!Platform.isAndroid || width < 200) {
        await _openFullscreen();
      } else {
        _activateYouTube();
      }
      return;
    }
    if (_resolvingPlay && !forceRefresh) return;
    _playCancel?.cancel();
    final cancel = VideoCancellationToken();
    _playCancel = cancel;
    if (mounted) {
      setState(() {
        _resolvingPlay = true;
        _playError = null;
      });
    }

    final existingMedia = _resolved;
    final hasFreshStream =
        !forceRefresh && existingMedia != null && existingMedia.isStreamFresh;
    DeferredEditorialVideoSession? deferred;

    if (immediateSurface) {
      deferred = DeferredEditorialVideoSession(
        initialAspectRatio: _effectiveAspectRatio,
        initialStageLabel: hasFreshStream
            ? '连接视频流'
            : (widget.share.isExplicitLive || existingMedia?.isLiveKind == true)
            ? '连接直播间'
            : '解析视频流',
      );
      await widget.environment.coordinator.activate(widget.playerKey, deferred);
    }

    try {
      final media = await widget.environment.resolver.resolve(
        widget.share,
        resolveStream: true,
        forceRefresh: forceRefresh,
        cancellation: cancel,
      );
      final inFullscreen =
          widget.environment.coordinator.fullscreenKey == widget.playerKey;
      if ((!mounted && !inFullscreen) ||
          cancel.isCancelled ||
          (deferred != null && deferred.isDisposed)) {
        return;
      }
      if (mounted) {
        _preserveAboveViewport();
        setState(() => _resolved = media);
      }
      if (media.kind == ResolvedMediaKind.imageNote) {
        if (deferred != null) {
          await widget.environment.coordinator.stop(widget.playerKey);
        }
        if (mounted) setState(() => _resolvingPlay = false);
        widget.environment.onOpenExternalUrl(media.canonicalUrl);
        return;
      }

      if (media.kind == ResolvedMediaKind.liveOffline) {
        final offlineMsg = media.noteReason ?? '主播已下播';
        final inFullscreen =
            widget.environment.coordinator.fullscreenKey == widget.playerKey;
        if (inFullscreen && deferred != null) {
          deferred.reportError(offlineMsg);
        } else if (deferred != null) {
          await widget.environment.coordinator.stop(widget.playerKey);
        }
        if (mounted) {
          setState(() {
            _playError = offlineMsg;
          });
        }
        return;
      }

      final candidateUris = <Uri>[
        for (final raw in media.candidateStreamUrls) ?Uri.tryParse(raw),
      ];
      if (!media.isPlayableVideo || candidateUris.isEmpty) {
        final msg = media.noteReason ?? '暂无法直连播放，请点击原站打开';
        deferred?.reportError(msg);
        if (mounted) {
          setState(() {
            _playError = msg;
          });
        }
        return;
      }
      EditorialVideoSession? initializedSession;
      Object? lastError;
      for (var i = 0; i < candidateUris.length; i++) {
        final activeInFullscreen =
            widget.environment.coordinator.fullscreenKey == widget.playerKey;
        if ((!mounted && !activeInFullscreen) ||
            cancel.isCancelled ||
            (deferred != null && deferred.isDisposed) ||
            !widget.environment.coordinator.isActive(widget.playerKey)) {
          return;
        }
        final attemptUri = candidateUris[i];
        final stageLabel = i == 0
            ? '连接视频流'
            : '切换备用节点 (${i + 1}/${candidateUris.length})';
        deferred?.reportStage(stageLabel);
        final attempt = widget.environment.sessionFactory(
          attemptUri,
          media.streamHeaders,
        );
        try {
          await attempt.initialize();
          final stillInFullscreen =
              widget.environment.coordinator.fullscreenKey == widget.playerKey;
          if ((!mounted && !stillInFullscreen) ||
              cancel.isCancelled ||
              (deferred != null && deferred.isDisposed) ||
              !widget.environment.coordinator.isActive(widget.playerKey)) {
            unawaited(attempt.dispose());
            return;
          }
          initializedSession = attempt;
          break;
        } catch (err) {
          lastError = err;
          unawaited(attempt.dispose());
        }
      }

      if (initializedSession == null) {
        throw lastError ?? StateError('All stream candidates failed');
      }

      if (deferred != null) {
        deferred.attach(initializedSession);
      } else {
        await widget.environment.coordinator.activate(
          widget.playerKey,
          initializedSession,
        );
      }
      await initializedSession.play();
    } on VideoResolutionCancelledException {
      // Cancelled by stop / switch / dispose.
    } catch (_) {
      const msg = '视频流加载失败，可重试或原站打开';
      deferred?.reportError(msg);
      if (mounted) {
        setState(() {
          _playError = msg;
        });
      }
    } finally {
      if (mounted && identical(_playCancel, cancel)) {
        setState(() => _resolvingPlay = false);
      }
    }
  }

  Future<void> _openFullscreen() async {
    final coord = widget.environment.coordinator;
    if (coord.hasFullscreen) return;
    if (_isYouTube && !coord.isActive(widget.playerKey)) {
      _activateYouTube();
    } else if (!coord.isActive(widget.playerKey)) {
      // Enter the unified player immediately (deferred session) and push
      // fullscreen darkroom without waiting for stream init, so loading happens
      // once inside the fullscreen player surface itself.
      unawaited(
        _startInlinePlayback(immediateSurface: true, forceRefresh: false),
      );
    }
    if (!mounted || !coord.isActive(widget.playerKey)) return;
    final session = coord.activeSession;
    if (session == null) return;
    final media = _resolved;
    final coverUrl = media?.coverUrl ?? widget.share.thumbnailUrl;
    final backdrop = (coverUrl != null && coverUrl.isNotEmpty)
        ? _VideoPosterBackdrop(
            coverUrl: coverUrl,
            platform: _platformLabel(widget.share, media),
            dimInDarkMode: widget.dimImagesInDarkMode,
            imageStore: widget.environment.imageStore,
          )
        : null;
    final aspect = session.state.value.aspectRatio > 0.1
        ? session.state.value.aspectRatio
        : (media?.aspectRatio ?? defaultAspectRatioForShare(widget.share));
    final hasKnownAspect =
        session.state.value.initialized || media?.aspectRatio != null;
    final isLive = media?.isLiveStream ?? widget.share.isExplicitLive;
    final playerKey = widget.playerKey;
    coord.setFullscreenKey(playerKey);
    var resumeInline = false;
    try {
      final route = PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: _isYouTube
            ? Duration.zero
            : const Duration(milliseconds: 300),
        barrierDismissible: false,
        pageBuilder: (_, _, _) => EditorialVideoDarkroomPage(
          session: session,
          coordinator: coord,
          playerKey: playerKey,
          mediaListenable: _resolvedNotifier,
          platformLabel: _platformLabel(widget.share, media),
          title: _displayTitle,
          aspectRatio: aspect,
          hasKnownAspectRatio: hasKnownAspect,
          canonicalUrl: media?.canonicalUrl ?? widget.share.cacheKey,
          posterBackdrop: backdrop,
          isLive: isLive,
          liveViewerCount: media?.liveViewerCount,
          onReconnectLive: () {
            if (mounted) {
              unawaited(
                _startInlinePlayback(
                  immediateSurface: true,
                  forceRefresh: true,
                ),
              );
            }
          },
          onLiveEndedCheck: () {
            if (mounted) {
              unawaited(_loadMetadataSilently(forceRefresh: true));
            }
          },
          onOpenExternalUrl: widget.environment.onOpenExternalUrl,
        ),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      );
      await Navigator.of(context, rootNavigator: true).push<void>(route);
      // A platform view may only have one parent. Wait for the outgoing
      // route's overlay entries to detach before restoring the inline view.
      if (session is YouTubeVideoSession) {
        resumeInline = Platform.isAndroid && session.state.value.playing;
        await route.completed;
      }
    } finally {
      if (session is YouTubeVideoSession &&
          identical(coord.activeSession, session) &&
          (!Platform.isAndroid ||
              !mounted ||
              (_rootKey.currentContext?.size?.width ?? 0) < 200)) {
        await coord.stop(playerKey);
        if (mounted && widget.showCloseDockButton) widget.onCloseDock?.call();
      }
      if (coord.fullscreenKey == playerKey) {
        coord.setFullscreenKey(null);
      }
      // Android pauses media while detaching a WebView. Restore only a
      // playing session after the inline platform view has been mounted.
      if (session is YouTubeVideoSession &&
          resumeInline &&
          mounted &&
          identical(coord.activeSession, session)) {
        await WidgetsBinding.instance.endOfFrame;
        if (mounted &&
            identical(coord.activeSession, session) &&
            !coord.hasFullscreen &&
            _playerVisible &&
            ModalRoute.of(context)?.isCurrent == true &&
            (WidgetsBinding.instance.lifecycleState ==
                    AppLifecycleState.resumed ||
                WidgetsBinding.instance.lifecycleState ==
                    AppLifecycleState.inactive)) {
          await session.resumeAfterAttach();
        }
      }
      // If the originating card unmounted while fullscreen was open (e.g.
      // thread switch/filter change), stop playback cleanly so no orphaned
      // decoder keeps playing offscreen.
      if (!mounted && coord.isActive(playerKey)) {
        _playCancel?.cancel();
        unawaited(coord.stop(playerKey));
      }
    }
  }

  String get _displayTitle {
    final rTitle = _resolved?.title?.trim();
    if (rTitle != null && rTitle.isNotEmpty) return rTitle;
    final fTitle = widget.share.fallbackTitle?.trim();
    if (fTitle != null && fTitle.isNotEmpty) return fTitle;
    final id = _resolved?.mediaId ?? widget.share.share.videoId;
    if (id != null && id.isNotEmpty) {
      return '${_platformLabel(widget.share, _resolved)} · $id';
    }
    return widget.share.cacheKey;
  }

  String? get _displayAuthor {
    final r = _resolved?.author?.trim();
    if (r != null && r.isNotEmpty) return r;
    final f = widget.share.fallbackAuthor?.trim();
    if (f != null && f.isNotEmpty) return f;
    return null;
  }

  double get _effectiveAspectRatio =>
      _resolved?.aspectRatio ?? defaultAspectRatioForShare(widget.share);

  bool get _isPortrait => _effectiveAspectRatio < 0.95;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final media = _resolved;

    // Honest degradation when resolved destination is an image note (non-video)
    // or an offline live broadcast room.
    if (media != null && media.kind == ResolvedMediaKind.imageNote) {
      return _buildNonVideoNoteCard(context, tokens, type, media);
    }
    if (media != null && media.kind == ResolvedMediaKind.liveOffline) {
      return _buildLiveOfflineCard(context, tokens, type, media);
    }
    final isPlayingHere =
        widget.environment.coordinator.isActive(widget.playerKey) &&
        widget.environment.coordinator.activeSession != null &&
        !widget.environment.coordinator.hasFullscreen;

    return SelectionContainer.disabled(
      child: KeyedSubtree(
        key: _rootKey,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isDesktopPortraitSplit =
                _isPortrait && constraints.maxWidth >= 460;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _EditorialMediaSurface(
                  radius: DejavuThemeTokens.rMd,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isDesktopPortraitSplit)
                        _buildPortraitSplitDesktop(
                          context,
                          tokens,
                          type,
                          isPlayingHere: isPlayingHere,
                        )
                      else ...[
                        _buildStageBox(
                          context,
                          tokens,
                          type,
                          isPlayingHere: isPlayingHere,
                          portraitCompact: _isPortrait,
                        ),
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: tokens.borderSubtle,
                        ),
                        _buildFooterBar(context, tokens, type),
                      ],
                      if (_rawDrawerOpen)
                        _buildRawShareDrawer(context, tokens, type),
                    ],
                  ),
                ),
                SizedBox(key: _endKey, height: 0),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildPortraitSplitDesktop(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required bool isPlayingHere,
  }) {
    final author = _displayAuthor;
    final platform = _platformLabel(widget.share, _resolved);
    final ratioLabel = _effectiveAspectRatio <= 0.65 ? '9:16 竖屏' : '3:4 竖屏';
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final splitHeight = math.max(348.0, 348.0 * textScale.clamp(1.0, 1.6));
    return SizedBox(
      height: splitHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 210,
            child: _buildStageContent(
              context,
              tokens,
              type,
              isPlayingHere: isPlayingHere,
              compactControls: true,
            ),
          ),
          VerticalDivider(width: 1, thickness: 1, color: tokens.borderSubtle),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                platform,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.microCaps.copyWith(
                                  fontSize: 10,
                                  color: tokens.accentPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              ratioLabel,
                              style: type.metaMono.copyWith(
                                fontSize: 10.5,
                                color: tokens.inkMuted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _displayTitle,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: type.uiLabel.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            height: 1.4,
                          ),
                        ),
                        if (author != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            '@$author',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.metaMono.copyWith(
                              fontSize: 11.5,
                              color: tokens.inkSecondary,
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: tokens.borderSubtle,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _playError ??
                              (_resolvingMeta
                                  ? '正在静默补齐封面与画幅…'
                                  : _resolved?.noteReason ??
                                        (_resolved?.isLiveStream == true
                                            ? '正在直播 · 应用内直连播放'
                                            : _resolved?.durationSeconds != null
                                            ? '时长 ${formatVideoDuration(_resolved!.durationSeconds)} · 应用内直连播放'
                                            : '应用内直连播放')),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: _playError != null
                                ? tokens.semanticDanger
                                : tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: tokens.borderSubtle,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _InlineActionChip(
                              icon: isPlayingHere
                                  ? FLucideIcons.square
                                  : FLucideIcons.play,
                              label: isPlayingHere
                                  ? '停止'
                                  : (_resolved?.isLiveStream == true
                                        ? '观看直播'
                                        : '原位播放'),
                              emphasized: true,
                              onTap: () {
                                if (isPlayingHere) {
                                  unawaited(
                                    widget.environment.coordinator.stop(
                                      widget.playerKey,
                                    ),
                                  );
                                } else {
                                  unawaited(_startInlinePlayback());
                                }
                              },
                            ),
                            _buildActionIcons(tokens, type),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStageBox(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required bool isPlayingHere,
    required bool portraitCompact,
  }) {
    if (portraitCompact) {
      // Portrait compact card: letterbox the natural 9:16 poster/player inside
      // the full-width dark frame, while anchoring the bottom-right play pill
      // and overlays to the outer frame corner (matching landscape cards).
      return SizedBox(
        height: 336,
        child: _buildStageContent(
          context,
          tokens,
          type,
          isPlayingHere: isPlayingHere,
          compactControls: true,
          frameAspectRatio: _effectiveAspectRatio.clamp(0.5, 0.9),
        ),
      );
    }
    return ConstrainedBox(
      // Leave room for the footer actions in short landscape windows.
      constraints: _isYouTube
          ? BoxConstraints(
              minHeight: 200,
              maxHeight: math.max(200, MediaQuery.sizeOf(context).height * .68),
            )
          : const BoxConstraints(),
      child: AspectRatio(
        aspectRatio: _effectiveAspectRatio.clamp(1.2, 2.2),
        child: _buildStageContent(
          context,
          tokens,
          type,
          isPlayingHere: isPlayingHere,
          compactControls: false,
        ),
      ),
    );
  }

  Widget _buildStageContent(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required bool isPlayingHere,
    required bool compactControls,
    double? frameAspectRatio,
  }) {
    final coverUrl = _resolved?.coverUrl ?? widget.share.thumbnailUrl;
    final isLive = _resolved?.isLiveStream ?? widget.share.isExplicitLive;
    final durationLabel = isLive
        ? '观看直播'
        : formatVideoDuration(_resolved?.durationSeconds);
    final viewerText = isLive
        ? formatLiveViewerCount(_resolved?.liveViewerCount)
        : '';

    Widget buildPosterLayer({required bool showTransferProgress}) =>
        _VideoPosterBackdrop(
          coverUrl: coverUrl,
          platform: _platformLabel(widget.share, _resolved),
          dimInDarkMode: widget.dimImagesInDarkMode,
          imageStore: widget.environment.imageStore,
          showTransferProgress: showTransferProgress,
          resolvingMetadata: showTransferProgress && _resolvingMeta,
        );

    if (isPlayingHere) {
      final active = widget.environment.coordinator.activeSession!;
      if (active is YouTubeVideoSession) {
        return ColoredBox(
          key: _inlinePlayerKey,
          color: DejavuThemeTokens.xuanQi.bgCanvas,
          child: active.buildVideoSurface(context),
        );
      }
      Widget? backdrop;
      if (coverUrl != null && coverUrl.isNotEmpty) {
        backdrop = buildPosterLayer(showTransferProgress: false);
        if (frameAspectRatio != null) {
          backdrop = ColoredBox(
            color: DejavuThemeTokens.xuanQi.bgCanvas,
            child: Center(
              child: AspectRatio(
                aspectRatio: frameAspectRatio,
                child: backdrop,
              ),
            ),
          );
        }
      }
      final playerSurface = _InlineVideoPlayerSurface(
        session: widget.environment.coordinator.activeSession!,
        compact: compactControls,
        posterBackdrop: backdrop,
        isLive: isLive,
        liveViewerCount: _resolved?.liveViewerCount,
        onReconnectLive: isLive
            ? () => unawaited(
                _startInlinePlayback(
                  immediateSurface: true,
                  forceRefresh: true,
                ),
              )
            : null,
        onLiveEndedCheck: isLive
            ? () => unawaited(_loadMetadataSilently(forceRefresh: true))
            : null,
        onStop: () {
          _playCancel?.cancel();
          unawaited(widget.environment.coordinator.stop(widget.playerKey));
          if (mounted && _resolvingPlay) {
            setState(() => _resolvingPlay = false);
          }
        },
        onFullscreen: () => unawaited(_openFullscreen()),
      );
      if (frameAspectRatio != null) {
        return ColoredBox(
          color: DejavuThemeTokens.xuanQi.bgCanvas,
          child: playerSurface,
        );
      }
      return playerSurface;
    }
    Widget posterLayer = buildPosterLayer(showTransferProgress: true);
    if (frameAspectRatio != null) {
      posterLayer = ColoredBox(
        color: DejavuThemeTokens.xuanQi.bgCanvas,
        child: Center(
          child: AspectRatio(aspectRatio: frameAspectRatio, child: posterLayer),
        ),
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: ValueKey('video_stage_${widget.playerKey}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(_startInlinePlayback()),
        child: Stack(
          fit: StackFit.expand,
          children: [
            posterLayer,
            // Subtle bottom gradient so the bottom-right play pill stays
            // crisp on bright posters while leaving center frame 100% open.
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 54,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Color(0xB8070709), Color(0x00070709)],
                    ),
                  ),
                ),
              ),
            ),
            if (isLive)
              Positioned(
                left: 8,
                top: 8,
                child: _LiveStatusBadge(
                  key: ValueKey('video_live_badge_${widget.playerKey}'),
                  viewerText: viewerText,
                ),
              )
            else if (widget.topLeftBadge != null)
              Positioned(
                left: 8,
                top: 8,
                child: _OverlayMicroBadge(label: widget.topLeftBadge!),
              ),
            // B1-B Bottom-Right Compact Play + Duration Pill anchored to the
            // outer card frame corner (consistent across landscape & portrait).
            Positioned(
              right: 9,
              bottom: 9,
              child: _BottomRightPlayPill(
                key: ValueKey('video_play_pill_${widget.playerKey}'),
                durationLabel: durationLabel,
                loading: false,
                mini: false,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFooterBar(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final author = _displayAuthor;
    final platform = _platformLabel(widget.share, _resolved);
    final subParts = <String>[
      if (author != null) '@$author',
      ?_resolved?.mediaId,
      ?_playError,
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final stackActions =
            constraints.maxWidth < 340 ||
            MediaQuery.textScalerOf(context).scale(1.0) > 1.25;
        final metaColumn = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  platform,
                  style: type.microCaps.copyWith(
                    fontSize: 10,
                    color: tokens.accentPrimary,
                  ),
                ),
                if (subParts.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      subParts.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.metaMono.copyWith(
                        fontSize: 10.5,
                        color: _playError != null
                            ? tokens.semanticDanger
                            : tokens.inkMuted,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 2),
            Text(
              _displayTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: type.uiLabel.copyWith(
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ],
        );
        if (stackActions) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                metaColumn,
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: _buildActionIcons(tokens, type),
                ),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            children: [
              Expanded(child: metaColumn),
              const SizedBox(width: 8),
              _buildActionIcons(tokens, type),
            ],
          ),
        );
      },
    );
  }

  Widget _buildActionIcons(DejavuThemeTokens tokens, DejavuTypography type) {
    final hasRaw = (widget.share.rawShareText?.trim().isNotEmpty ?? false);
    final canonical = _resolved?.canonicalUrl ?? widget.share.cacheKey;
    return Wrap(
      spacing: 2,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (_isYouTube &&
            widget.environment.coordinator.isActive(widget.playerKey) &&
            !widget.environment.coordinator.hasFullscreen &&
            !widget.showCloseDockButton)
          _CardCompactIconButton(
            key: ValueKey('video_stop_${widget.playerKey}'),
            icon: FLucideIcons.square,
            tooltip: '停止播放',
            onTap: () => unawaited(
              widget.environment.coordinator.stop(widget.playerKey),
            ),
          ),
        if (hasRaw)
          _CardCompactIconButton(
            key: ValueKey('video_raw_toggle_${widget.playerKey}'),
            icon: FLucideIcons.quote,
            label: '口令',
            tooltip: '查看或收起原始分享口令',
            active: _rawDrawerOpen,
            onTap: () => setState(() => _rawDrawerOpen = !_rawDrawerOpen),
          ),
        _CardCompactIconButton(
          key: ValueKey('video_fullscreen_${widget.playerKey}'),
          icon: FLucideIcons.maximize2,
          tooltip: '全屏暗房播放',
          onTap: () => unawaited(_openFullscreen()),
        ),
        _CardCompactIconButton(
          key: ValueKey('video_open_ext_${widget.playerKey}'),
          icon: FLucideIcons.externalLink,
          tooltip: '在原站打开',
          onTap: () => widget.environment.onOpenExternalUrl(canonical),
        ),
        if (widget.showCloseDockButton && widget.onCloseDock != null)
          _CardCompactIconButton(
            key: ValueKey('video_close_dock_${widget.playerKey}'),
            icon: FLucideIcons.x,
            tooltip: '收起放映槽',
            onTap: () {
              unawaited(widget.environment.coordinator.stop(widget.playerKey));
              widget.onCloseDock!();
            },
          ),
      ],
    );
  }

  Widget _buildRawShareDrawer(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final raw = widget.share.rawShareText?.trim() ?? widget.share.cacheKey;
    return Container(
      key: ValueKey('video_raw_drawer_${widget.playerKey}'),
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        border: Border(top: BorderSide(color: tokens.borderSubtle)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'ORIGINAL SHARE TEXT · 原始分享口令',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.microCaps.copyWith(
                    fontSize: 9.5,
                    color: tokens.inkMuted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _CardCompactIconButton(
                icon: _copiedRaw ? FLucideIcons.check : FLucideIcons.copy,
                label: _copiedRaw ? '已复制' : '复制',
                tooltip: '复制原始分享口令',
                onTap: () {
                  unawaited(Clipboard.setData(ClipboardData(text: raw)));
                  setState(() => _copiedRaw = true);
                  Future<void>.delayed(const Duration(milliseconds: 1400), () {
                    if (mounted) setState(() => _copiedRaw = false);
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 4),
          SelectableText(
            raw,
            style: type.metaMono.copyWith(
              fontSize: 11,
              color: tokens.inkSecondary,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNonVideoNoteCard(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type,
    ResolvedVideoMedia media,
  ) {
    final hasRaw = (widget.share.rawShareText?.trim().isNotEmpty ?? false);
    return SelectionContainer.disabled(
      child: _EditorialMediaSurface(
        key: ValueKey('video_nonvideo_${widget.playerKey}'),
        radius: DejavuThemeTokens.rMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () =>
                  widget.environment.onOpenExternalUrl(media.canonicalUrl),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compactActions =
                      constraints.maxWidth < 380 ||
                      MediaQuery.textScalerOf(context).scale(1.0) > 1.25;
                  final actions = <Widget>[
                    if (hasRaw)
                      _CardCompactIconButton(
                        key: ValueKey('video_raw_toggle_${widget.playerKey}'),
                        icon: FLucideIcons.quote,
                        label: '口令',
                        tooltip: '查看或收起原始分享口令',
                        active: _rawDrawerOpen,
                        onTap: () =>
                            setState(() => _rawDrawerOpen = !_rawDrawerOpen),
                      ),
                    _CardCompactIconButton(
                      icon: FLucideIcons.externalLink,
                      tooltip: '在原站打开',
                      onTap: () => widget.environment.onOpenExternalUrl(
                        media.canonicalUrl,
                      ),
                    ),
                  ];
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rSm,
                              ),
                              child: SizedBox(
                                width: 52,
                                height: 52,
                                child: _VideoPosterBackdrop(
                                  coverUrl: media.coverUrl,
                                  platform: _platformLabel(widget.share, media),
                                  dimInDarkMode: widget.dimImagesInDarkMode,
                                  imageStore: widget.environment.imageStore,
                                ),
                              ),
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        _platformLabel(widget.share, media),
                                        style: type.microCaps.copyWith(
                                          fontSize: 10,
                                          color: tokens.inkSecondary,
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 5,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: tokens.semanticWarningSoft,
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                          border: Border.all(
                                            color: tokens.semanticWarningBorder,
                                          ),
                                        ),
                                        child: Text(
                                          '图文笔记 · 非视频',
                                          style: type.uiLabel.copyWith(
                                            fontSize: 10,
                                            color: tokens.semanticWarning,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    _displayTitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: type.uiLabel.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (media.noteReason != null) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      media.noteReason!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: type.metaMono.copyWith(
                                        fontSize: 10.5,
                                        color: tokens.inkMuted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (!compactActions) ...[
                              const SizedBox(width: 6),
                              ...actions,
                            ],
                          ],
                        ),
                        if (compactActions) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            alignment: WrapAlignment.end,
                            children: actions,
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
            if (_rawDrawerOpen) _buildRawShareDrawer(context, tokens, type),
          ],
        ),
      ),
    );
  }

  /// Compact archive card shown when a shared live room has ended or is not
  /// currently broadcasting — never renders a broken playback stage.
  Widget _buildLiveOfflineCard(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type,
    ResolvedVideoMedia media,
  ) {
    final hasRaw = (widget.share.rawShareText?.trim().isNotEmpty ?? false);
    final author = _displayAuthor;
    return SelectionContainer.disabled(
      child: _EditorialMediaSurface(
        key: ValueKey('video_live_offline_${widget.playerKey}'),
        radius: DejavuThemeTokens.rMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () =>
                  widget.environment.onOpenExternalUrl(media.canonicalUrl),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compactActions =
                      constraints.maxWidth < 410 ||
                      MediaQuery.textScalerOf(context).scale(1.0) > 1.25;
                  final actions = <Widget>[
                    _CardCompactIconButton(
                      key: ValueKey('video_live_refresh_${widget.playerKey}'),
                      icon: FLucideIcons.refreshCw,
                      label: _resolvingMeta ? '刷新中' : '刷新',
                      tooltip: '重新检查直播间开播状态',
                      onTap: () =>
                          unawaited(_loadMetadataSilently(forceRefresh: true)),
                    ),
                    if (hasRaw)
                      _CardCompactIconButton(
                        key: ValueKey('video_raw_toggle_${widget.playerKey}'),
                        icon: FLucideIcons.quote,
                        label: '口令',
                        tooltip: '查看或收起原始分享口令',
                        active: _rawDrawerOpen,
                        onTap: () =>
                            setState(() => _rawDrawerOpen = !_rawDrawerOpen),
                      ),
                    _CardCompactIconButton(
                      icon: FLucideIcons.externalLink,
                      tooltip: '在原站查看主页或回放',
                      onTap: () => widget.environment.onOpenExternalUrl(
                        media.canonicalUrl,
                      ),
                    ),
                  ];
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rSm,
                              ),
                              child: SizedBox(
                                width: 52,
                                height: 52,
                                child: _VideoPosterBackdrop(
                                  coverUrl: media.coverUrl,
                                  platform: _platformLabel(widget.share, media),
                                  dimInDarkMode: widget.dimImagesInDarkMode,
                                  imageStore: widget.environment.imageStore,
                                ),
                              ),
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        _platformLabel(widget.share, media),
                                        style: type.microCaps.copyWith(
                                          fontSize: 10,
                                          color: tokens.inkSecondary,
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 5,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: tokens.bgSubtle,
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                          border: Border.all(
                                            color: tokens.borderSubtle,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Container(
                                              width: 5,
                                              height: 5,
                                              decoration: BoxDecoration(
                                                color: tokens.inkMuted,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              '已下播',
                                              style: type.uiLabel.copyWith(
                                                fontSize: 10,
                                                color: tokens.inkSecondary,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (author != null)
                                        Text(
                                          '@$author',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: type.metaMono.copyWith(
                                            fontSize: 10,
                                            color: tokens.inkMuted,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    _displayTitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: type.uiLabel.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (media.noteReason != null) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      media.noteReason!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: type.metaMono.copyWith(
                                        fontSize: 10.5,
                                        color: tokens.inkMuted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (!compactActions) ...[
                              const SizedBox(width: 6),
                              ...actions,
                            ],
                          ],
                        ),
                        if (compactActions) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            alignment: WrapAlignment.end,
                            children: actions,
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
            if (_rawDrawerOpen) _buildRawShareDrawer(context, tokens, type),
          ],
        ),
      ),
    );
  }
}

enum _VideoGroupDisplayMode { foldedPlate, unfoldedPlate, expandedColumn }

/// Renders 2+ consecutive video shares using the exact mixed-orientation
/// contact-sheet geometry from `post_image_layout.dart` (3-up closed-form
/// asymmetric solver + Knuth-Plass DP justified rows), paired with the
/// B1-B lifted playback stage above the plate and a header bar matching
/// `PostImageRun`.
class EditorialVideoRun extends StatefulWidget {
  const EditorialVideoRun({
    required this.shares,
    required this.groupKey,
    required this.mergeByDefault,
    required this.environment,
    required this.dimImagesInDarkMode,
    super.key,
  }) : assert(shares.length >= 2);

  final List<ProjectedVideoShare> shares;
  final String groupKey;
  final bool mergeByDefault;
  final ReaderVideoEnvironment environment;
  final bool dimImagesInDarkMode;

  @override
  State<EditorialVideoRun> createState() => _EditorialVideoRunState();
}

class _EditorialVideoRunState extends State<EditorialVideoRun> {
  final _endKey = GlobalKey();
  late List<ResolvedVideoMedia?> _resolved;
  late List<bool> _metaPending;
  final List<VideoCancellationToken> _cancels = <VideoCancellationToken>[];
  _VideoGroupDisplayMode get _defaultMode => widget.mergeByDefault
      ? _VideoGroupDisplayMode.foldedPlate
      : _VideoGroupDisplayMode.expandedColumn;
  late _VideoGroupDisplayMode _mode = _defaultMode;
  int? _dockedIndex;
  @override
  void initState() {
    super.initState();
    _initAndResolve();
  }

  @override
  void didUpdateWidget(EditorialVideoRun oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sharesChanged = !_sameShares(oldWidget.shares, widget.shares);
    if (sharesChanged || oldWidget.mergeByDefault != widget.mergeByDefault) {
      _dockedIndex = null;
      _mode = _defaultMode;
    }
    if (sharesChanged) {
      _cancelAll();
      _initAndResolve();
    }
  }

  @override
  void dispose() {
    _cancelAll();
    super.dispose();
  }

  bool _sameShares(List<ProjectedVideoShare> a, List<ProjectedVideoShare> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].cacheKey != b[i].cacheKey) return false;
    }
    return true;
  }

  void _cancelAll() {
    for (final c in _cancels) {
      c.cancel();
    }
    _cancels.clear();
  }

  void _preserveAboveViewport() {
    final endBox = _endKey.currentContext?.findRenderObject();
    if (endBox is! RenderBox || !endBox.attached || !endBox.hasSize) return;
    final viewport = RenderAbstractViewport.maybeOf(endBox);
    if (viewport == null) return;
    final before = endBox.localToGlobal(Offset.zero, ancestor: viewport).dy;
    if (before > 0) return;
    for (
      RenderObject? parent = endBox.parent;
      parent != null && parent != viewport;
      parent = parent.parent
    ) {
      if (parent case final ImageReflowAnchorHost host) {
        host.preserveImageAnchor(endBox);
        return;
      }
    }
  }

  void _initAndResolve() {
    _resolved = List<ResolvedVideoMedia?>.generate(
      widget.shares.length,
      (i) => widget.environment.resolver.peekCached(widget.shares[i].cacheKey),
    );
    _metaPending = List<bool>.generate(
      widget.shares.length,
      (i) => widget.environment.autoResolveMetadata && _resolved[i] == null,
    );
    if (!widget.environment.autoResolveMetadata) return;
    for (var i = 0; i < widget.shares.length; i++) {
      if (_resolved[i] != null) continue;
      final cancel = VideoCancellationToken();
      _cancels.add(cancel);
      unawaited(_resolveOne(i, cancel));
    }
  }

  Future<void> _resolveOne(int index, VideoCancellationToken cancel) async {
    try {
      final result = await widget.environment.resolver.resolve(
        widget.shares[index],
        resolveStream: false,
        cancellation: cancel,
      );
      if (!mounted || cancel.isCancelled || index >= _resolved.length) return;
      _preserveAboveViewport();
      setState(() {
        _resolved[index] = result;
        _metaPending[index] = false;
      });
    } on VideoResolutionCancelledException {
      // Aborted on dispose.
    } catch (_) {
      if (!mounted || cancel.isCancelled || index >= _metaPending.length) {
        return;
      }
      setState(() {
        _metaPending[index] = false;
      });
    }
  }

  double _ratioAt(int index) =>
      _resolved[index]?.aspectRatio ??
      defaultAspectRatioForShare(widget.shares[index]);

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final total = widget.shares.length;
    final isExpandedColumn = _mode == _VideoGroupDisplayMode.expandedColumn;
    final hasOverflow = total > kMaxFoldedVideoGroupItems;
    final foldedCount =
        !isExpandedColumn &&
            _mode == _VideoGroupDisplayMode.foldedPlate &&
            hasOverflow
        ? total - kMaxFoldedVideoGroupItems
        : 0;
    final canRefold =
        !isExpandedColumn &&
        _mode == _VideoGroupDisplayMode.unfoldedPlate &&
        hasOverflow;

    var landscapeCount = 0;
    var portraitCount = 0;
    for (var i = 0; i < total; i++) {
      final r = _ratioAt(i);
      if (r >= 1.12) {
        landscapeCount++;
      } else if (r <= 0.90) {
        portraitCount++;
      }
    }
    final orientSuffix = (landscapeCount > 0 && portraitCount > 0)
        ? ' · $landscapeCount横$portraitCount竖'
        : (portraitCount == total ? ' · 竖屏' : '');
    final statusText = isExpandedColumn
        ? '已逐条展开 · $total 条视频'
        : (foldedCount > 0
              ? '视频组 · $total 条$orientSuffix · 已折起 $foldedCount 条'
              : '视频组 · $total 条$orientSuffix');

    return SelectionContainer.disabled(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _VideoGroupHeaderBar(
            groupKey: widget.groupKey,
            statusText: statusText,
            isExpandedColumn: isExpandedColumn,
            canRefold: canRefold,
            foldedCount: foldedCount,
            totalCount: total,
            onExpandColumn: () {
              _preserveAboveViewport();
              setState(() {
                _dockedIndex = null;
                _mode = _VideoGroupDisplayMode.expandedColumn;
              });
            },
            onCollapseToPlate: () {
              _preserveAboveViewport();
              setState(() {
                _mode = _VideoGroupDisplayMode.foldedPlate;
              });
            },
            onRefoldToCap: () {
              _preserveAboveViewport();
              setState(() {
                _mode = _VideoGroupDisplayMode.foldedPlate;
              });
            },
          ),
          const SizedBox(height: 8),
          if (isExpandedColumn)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < total; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  EditorialVideoCard(
                    key: ValueKey('video_exp_${widget.groupKey}_$i'),
                    share: widget.shares[i],
                    playerKey: '${widget.groupKey}_$i',
                    environment: widget.environment,
                    dimImagesInDarkMode: widget.dimImagesInDarkMode,
                    initialResolved: _resolved[i],
                    topLeftBadge: '${i + 1} / $total',
                  ),
                ],
              ],
            )
          else ...[
            if (_dockedIndex case final activeIdx?
                when activeIdx >= 0 && activeIdx < total) ...[
              EditorialVideoCard(
                key: ValueKey('video_dock_${widget.groupKey}_$activeIdx'),
                share: widget.shares[activeIdx],
                playerKey: '${widget.groupKey}_dock_$activeIdx',
                environment: widget.environment,
                dimImagesInDarkMode: widget.dimImagesInDarkMode,
                initialResolved: _resolved[activeIdx],
                topLeftBadge: '正在播放 · ${activeIdx + 1}/$total',
                showCloseDockButton: true,
                autoStartPlayback: true,
                onCloseDock: () {
                  _preserveAboveViewport();
                  setState(() => _dockedIndex = null);
                },
              ),
              const SizedBox(height: 8),
            ],
            _buildContactSheetPlate(
              context,
              tokens,
              type,
              visibleCount: foldedCount > 0 ? kMaxFoldedVideoGroupItems : total,
              foldedCount: foldedCount,
            ),
          ],
          SizedBox(key: _endKey, height: 0),
        ],
      ),
    );
  }

  Widget _buildContactSheetPlate(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required int visibleCount,
    required int foldedCount,
  }) {
    final total = widget.shares.length;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : 320.0;
        final inputs = List<ImageLayoutInput>.generate(
          visibleCount,
          (i) => ImageLayoutInput(index: i, aspectRatio: _ratioAt(i)),
          growable: false,
        );
        final layout = visibleCount == 3
            ? solveThreeUpLayout(inputs, containerWidth: width)
            : solveJustifiedLayout(inputs, containerWidth: width);

        final radius = BorderRadius.circular(DejavuThemeTokens.rSm);
        return Container(
          key: ValueKey('video_plate_${widget.groupKey}'),
          width: layout.width,
          height: layout.height,
          decoration: BoxDecoration(
            color: tokens.bgCanvas,
            borderRadius: radius,
          ),
          foregroundDecoration: BoxDecoration(
            border: Border.all(color: tokens.borderSubtle),
            borderRadius: radius,
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(
              children: [
                for (final tile in layout.tiles)
                  _buildPlateTile(
                    context,
                    tokens,
                    type,
                    tile: tile,
                    total: total,
                    isFoldMaskTile:
                        foldedCount > 0 && tile.index == visibleCount - 1,
                    foldedCount: foldedCount,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPlateTile(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required ImageTileRect tile,
    required int total,
    required bool isFoldMaskTile,
    required int foldedCount,
  }) {
    final idx = tile.index;
    final share = widget.shares[idx];
    final resolved = _resolved[idx];
    final isDocked = _dockedIndex == idx;
    final isNote = resolved?.kind == ResolvedMediaKind.imageNote;
    final isLive = resolved?.isLiveStream ?? share.isExplicitLive;
    final isLiveOffline = resolved?.kind == ResolvedMediaKind.liveOffline;
    final coverUrl = resolved?.coverUrl ?? share.thumbnailUrl;
    final durationLabel = isNote
        ? '图文'
        : isLiveOffline
        ? '已下播'
        : isLive
        ? '直播'
        : formatVideoDuration(resolved?.durationSeconds);
    final title = resolved?.title ?? share.fallbackTitle;
    final showTitle = tile.width >= 185 && title != null && title.isNotEmpty;

    return Positioned(
      left: tile.left,
      top: tile.top,
      width: tile.width,
      height: tile.height,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          key: ValueKey('video_tile_${widget.groupKey}_$idx'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (isFoldMaskTile) {
              _preserveAboveViewport();
              setState(() => _mode = _VideoGroupDisplayMode.unfoldedPlate);
              return;
            }
            if (isNote && resolved != null) {
              widget.environment.onOpenExternalUrl(resolved.canonicalUrl);
              return;
            }
            _preserveAboveViewport();
            setState(() => _dockedIndex = idx);
          },
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: isDocked
                ? BoxDecoration(
                    border: Border.all(color: tokens.accentPrimary, width: 2),
                  )
                : const BoxDecoration(),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _VideoPosterBackdrop(
                  coverUrl: coverUrl,
                  platform: _platformLabel(share, resolved),
                  dimInDarkMode: widget.dimImagesInDarkMode,
                  imageStore: widget.environment.imageStore,
                  showTransferProgress: true,
                  resolvingMetadata:
                      idx < _metaPending.length && _metaPending[idx],
                ),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 46,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [Color(0xBF070709), Color(0x00070709)],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 6,
                  top: 6,
                  child: _OverlayMicroBadge(
                    label:
                        '${idx + 1}/$total · ${videoPlatformFor(share, resolved).shortLabel}',
                  ),
                ),
                if (showTitle)
                  Positioned(
                    left: 8,
                    right: tile.width < 220 ? 68 : 82,
                    bottom: 8,
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.uiLabel.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: DejavuThemeTokens.xuanQi.inkPrimary,
                        shadows: const [
                          Shadow(color: Color(0xCC000000), blurRadius: 4),
                        ],
                      ),
                    ),
                  ),
                // Bottom-Right Play + Duration Pill
                Positioned(
                  right: 7,
                  bottom: 7,
                  child: _BottomRightPlayPill(
                    durationLabel: durationLabel,
                    loading: false,
                    mini: tile.width < 220,
                    isNote: isNote,
                  ),
                ),
                if (isFoldMaskTile)
                  ColoredBox(
                    color: DejavuThemeTokens.xuanQi.bgCanvas.withValues(
                      alpha: 0.68,
                    ),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '+$foldedCount',
                              style: type.metaMono.copyWith(
                                color: DejavuThemeTokens.xuanQi.inkPrimary,
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '展开余下视频',
                              style: type.uiLabel.copyWith(
                                color: DejavuThemeTokens.xuanQi.inkPrimary
                                    .withValues(alpha: 0.9),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Fullscreen darkroom video player (matching `ImageGalleryPage` aesthetics:
/// xuanQi dark backdrop, natural aspect ratio framing, tap-to-hide/reveal
/// chrome, auto-landscape orientation on mobile for landscape videos,
/// Space/Arrow/M/Esc shortcuts, 3-layer buffer/play scrub track, transfer
/// speed readout, double-tap ±10s skip, and external open).
class EditorialVideoDarkroomPage extends StatefulWidget {
  const EditorialVideoDarkroomPage({
    required this.session,
    required this.platformLabel,
    required this.title,
    required this.aspectRatio,
    required this.canonicalUrl,
    required this.onOpenExternalUrl,
    this.coordinator,
    this.playerKey,
    this.mediaListenable,
    this.hasKnownAspectRatio = true,
    this.posterBackdrop,
    this.isLive = false,
    this.liveViewerCount,
    this.onReconnectLive,
    this.onLiveEndedCheck,
    this.orientationHandler,
    super.key,
  });

  final EditorialVideoSession session;
  final ReaderVideoPlaybackCoordinator? coordinator;
  final String? playerKey;
  final ValueListenable<ResolvedVideoMedia?>? mediaListenable;
  final bool hasKnownAspectRatio;
  final String platformLabel;
  final String title;
  final double aspectRatio;
  final String canonicalUrl;
  final ValueChanged<String> onOpenExternalUrl;
  final Widget? posterBackdrop;
  final bool isLive;
  final int? liveViewerCount;
  final VoidCallback? onReconnectLive;
  final VoidCallback? onLiveEndedCheck;

  /// Optional override for testing orientation lock/restore without platform
  /// channels. Defaults to [SystemChrome.setPreferredOrientations].
  final Future<void> Function(List<DeviceOrientation> orientations)?
  orientationHandler;

  @override
  State<EditorialVideoDarkroomPage> createState() =>
      _EditorialVideoDarkroomPageState();
}

class _EditorialVideoDarkroomPageState
    extends State<EditorialVideoDarkroomPage> {
  final _focusNode = FocusNode();
  late EditorialVideoSession _currentSession;
  bool _sessionDetached = false;
  VideoPlaybackSnapshot _lastSnapshot = const VideoPlaybackSnapshot();
  ResolvedVideoMedia? _liveMedia;
  bool _chromeVisible = true;
  bool _lockedLandscape = false;
  bool _immersiveActive = false;

  bool get _isMobilePlatform {
    if (kIsWeb) return false;
    return Platform.isAndroid || Platform.isIOS;
  }

  bool get _effectiveIsLive => _liveMedia?.isLiveStream ?? widget.isLive;

  int? get _effectiveLiveViewerCount =>
      _liveMedia?.liveViewerCount ?? widget.liveViewerCount;

  String get _effectiveTitle {
    final t = _liveMedia?.title?.trim();
    return (t != null && t.isNotEmpty) ? t : widget.title;
  }

  String get _effectiveCanonicalUrl =>
      _liveMedia?.canonicalUrl ?? widget.canonicalUrl;

  String get _effectivePlatformLabel =>
      _liveMedia?.platform.label ?? widget.platformLabel;

  @override
  void initState() {
    super.initState();
    _liveMedia = widget.mediaListenable?.value;
    widget.mediaListenable?.addListener(_onMediaChanged);
    _currentSession = _resolveCurrentSession();
    if (_currentSession case final YouTubeVideoSession session) {
      session.onEscape = () {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
      };
    }
    _lastSnapshot = _currentSession.state.value;
    _currentSession.state.addListener(_onSessionStateChanged);
    widget.coordinator?.addListener(_onCoordinatorChanged);
    _enterImmersiveIfMobile();
    _applyLandscapeIfNeeded();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    if (_currentSession case final YouTubeVideoSession session) {
      session.onEscape = null;
    }
    widget.mediaListenable?.removeListener(_onMediaChanged);
    widget.coordinator?.removeListener(_onCoordinatorChanged);
    if (!_sessionDetached) {
      _currentSession.state.removeListener(_onSessionStateChanged);
    }
    _restoreOrientationAndChrome();
    _focusNode.dispose();
    super.dispose();
  }

  void _onMediaChanged() {
    final next = widget.mediaListenable?.value;
    if (!mounted) return;
    setState(() => _liveMedia = next);
    _applyLandscapeIfNeeded();
  }

  EditorialVideoSession _resolveCurrentSession() {
    final coord = widget.coordinator;
    final key = widget.playerKey;
    if (coord != null &&
        key != null &&
        coord.isActive(key) &&
        coord.activeSession != null) {
      return coord.activeSession!;
    }
    return widget.session;
  }

  void _onCoordinatorChanged() {
    final coord = widget.coordinator;
    final key = widget.playerKey;
    if (coord != null && key != null) {
      if (!coord.isActive(key) || coord.activeSession == null) {
        if (!_sessionDetached) {
          _sessionDetached = true;
          _currentSession.state.removeListener(_onSessionStateChanged);
        }
        if (mounted) {
          setState(() {});
          if (ModalRoute.of(context)?.isCurrent == true) {
            Navigator.of(context).maybePop();
          }
        }
        return;
      }
    }
    final next = _resolveCurrentSession();
    if (identical(next, _currentSession) && !_sessionDetached) return;
    if (!_sessionDetached) {
      _currentSession.state.removeListener(_onSessionStateChanged);
    }
    _sessionDetached = false;
    _currentSession = next;
    _lastSnapshot = _currentSession.state.value;
    _currentSession.state.addListener(_onSessionStateChanged);
    if (mounted) setState(() {});
    _applyLandscapeIfNeeded();
  }

  void _onSessionStateChanged() {
    if (_sessionDetached) return;
    _lastSnapshot = _currentSession.state.value;
    if (!_lockedLandscape) {
      _applyLandscapeIfNeeded();
    }
  }

  void _enterImmersiveIfMobile() {
    if (_immersiveActive || !_isMobilePlatform) return;
    _immersiveActive = true;
    unawaited(
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
    );
  }

  void _applyLandscapeIfNeeded() {
    if (_lockedLandscape || _sessionDetached) return;
    if (!_isMobilePlatform && widget.orientationHandler == null) return;
    final snap = _currentSession.state.value;
    final resolvedAspect = _liveMedia?.aspectRatio;
    final hasRealAspect =
        snap.initialized ||
        resolvedAspect != null ||
        widget.hasKnownAspectRatio;
    // Avoid prematurely locking landscape while a short link's true dimensions
    // (e.g. vertical 9:16 b23.tv clip) are still unknown.
    if (!hasRealAspect) return;
    final effectiveRatio = (snap.initialized && snap.aspectRatio > 0.1)
        ? snap.aspectRatio
        : (resolvedAspect ??
              (snap.aspectRatio > 0.1 ? snap.aspectRatio : widget.aspectRatio));
    if (effectiveRatio < 1.05) return;
    _lockedLandscape = true;
    final setOrientations =
        widget.orientationHandler ?? SystemChrome.setPreferredOrientations;
    unawaited(
      setOrientations(const <DeviceOrientation>[
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]),
    );
  }

  void _restoreOrientationAndChrome() {
    if (_lockedLandscape) {
      _lockedLandscape = false;
      final setOrientations =
          widget.orientationHandler ?? SystemChrome.setPreferredOrientations;
      unawaited(setOrientations(const <DeviceOrientation>[]));
    }
    if (_immersiveActive) {
      _immersiveActive = false;
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
  }

  void _seekRelative(Duration delta) {
    if (_sessionDetached) return;
    final snap = _currentSession.state.value;
    if (snap.duration <= Duration.zero) return;
    final nextMs = (snap.position + delta).inMilliseconds.clamp(
      0,
      snap.duration.inMilliseconds,
    );
    unawaited(_currentSession.seekTo(Duration(milliseconds: nextMs)));
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).maybePop();
      return KeyEventResult.handled;
    }
    if (_sessionDetached) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.keyK) {
      final playing = _currentSession.state.value.playing;
      if (!playing && _effectiveIsLive && widget.onReconnectLive != null) {
        widget.onReconnectLive!();
      } else {
        unawaited(playing ? _currentSession.pause() : _currentSession.play());
      }
      return KeyEventResult.handled;
    }
    if (!_effectiveIsLive &&
        (key == LogicalKeyboardKey.arrowLeft ||
            key == LogicalKeyboardKey.keyJ)) {
      _seekRelative(const Duration(seconds: -5));
      return KeyEventResult.handled;
    }
    if (!_effectiveIsLive &&
        (key == LogicalKeyboardKey.arrowRight ||
            key == LogicalKeyboardKey.keyL)) {
      _seekRelative(const Duration(seconds: 5));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyM) {
      final muted = _currentSession.state.value.isMuted;
      unawaited(_currentSession.setVolume(muted ? 1.0 : 0.0));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final dark = DejavuThemeTokens.xuanQi;
    final type = DejavuTypography.of(context);
    if (!_sessionDetached && _currentSession is YouTubeVideoSession) {
      return Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _handleKey,
        child: Material(
          color: dark.bgCanvas,
          child: SafeArea(
            child: Column(
              children: [
                SizedBox(
                  height: YouTubeVideoSession.toolbarHeight,
                  child: Row(
                    children: [
                      IconButton(
                        key: const ValueKey('youtube_close'),
                        tooltip: '退出全屏',
                        icon: Icon(FLucideIcons.x, color: dark.inkPrimary),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      Expanded(
                        child: Text(
                          _effectiveTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.uiLabel.copyWith(color: dark.inkPrimary),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('youtube_external'),
                        tooltip: '在原站打开',
                        icon: Icon(
                          FLucideIcons.externalLink,
                          color: dark.inkPrimary,
                        ),
                        onPressed: () {
                          unawaited(_currentSession.pause());
                          widget.onOpenExternalUrl(_effectiveCanonicalUrl);
                        },
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SizedBox.expand(
                    child: _currentSession.buildVideoSurface(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Material(
        color: dark.scrimGallery,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: _sessionDetached
                  ? AspectRatio(
                      aspectRatio:
                          (_lastSnapshot.aspectRatio > 0.1
                                  ? _lastSnapshot.aspectRatio
                                  : widget.aspectRatio)
                              .clamp(0.45, 2.4),
                      child: ColoredBox(color: dark.bgCanvas),
                    )
                  : ValueListenableBuilder<VideoPlaybackSnapshot>(
                      valueListenable: _currentSession.state,
                      builder: (context, snap, _) {
                        final ratio = snap.aspectRatio > 0.1
                            ? snap.aspectRatio
                            : (_liveMedia?.aspectRatio ?? widget.aspectRatio);
                        return AspectRatio(
                          aspectRatio: ratio.clamp(0.45, 2.4),
                          child: _InlineVideoPlayerSurface(
                            session: _currentSession,
                            compact: false,
                            posterBackdrop: widget.posterBackdrop,
                            isLive: _effectiveIsLive,
                            liveViewerCount: _effectiveLiveViewerCount,
                            onReconnectLive: _effectiveIsLive
                                ? widget.onReconnectLive
                                : null,
                            onLiveEndedCheck: _effectiveIsLive
                                ? widget.onLiveEndedCheck
                                : null,
                            showFullscreenButton: false,
                            isFullscreenDarkroom: true,
                            onStop: () => Navigator.of(context).maybePop(),
                            onFullscreen: () {},
                            onChromeVisibilityChanged: (visible) {
                              if (mounted && _chromeVisible != visible) {
                                setState(() => _chromeVisible = visible);
                              }
                            },
                          ),
                        );
                      },
                    ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: IgnorePointer(
                ignoring: !_chromeVisible,
                child: ExcludeSemantics(
                  excluding: !_chromeVisible,
                  child: AnimatedOpacity(
                    duration: DejavuMotion.micro(context),
                    opacity: _chromeVisible ? 1.0 : 0.0,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0xE8070709),
                            Color(0xA6070709),
                            Color(0x00070709),
                          ],
                          stops: [0.0, 0.65, 1.0],
                        ),
                      ),
                      child: SafeArea(
                        bottom: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                          child: Row(
                            children: [
                              _PlayerIconAction(
                                icon: FLucideIcons.chevronLeft,
                                tooltip: '退出全屏',
                                onTap: () => Navigator.of(context).maybePop(),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                _effectivePlatformLabel,
                                style: type.microCaps.copyWith(
                                  fontSize: 10.5,
                                  color: dark.accentPrimary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _effectiveTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: type.uiLabel.copyWith(
                                    color: dark.inkPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              _DarkroomPillButton(
                                icon: FLucideIcons.externalLink,
                                label: '原站打开',
                                onTap: () => widget.onOpenExternalUrl(
                                  _effectiveCanonicalUrl,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineVideoPlayerSurface extends StatefulWidget {
  const _InlineVideoPlayerSurface({
    required this.session,
    required this.compact,
    required this.onStop,
    required this.onFullscreen,
    this.posterBackdrop,
    this.isLive = false,
    this.liveViewerCount,
    this.onReconnectLive,
    this.onLiveEndedCheck,
    this.showFullscreenButton = true,
    this.isFullscreenDarkroom = false,
    this.onChromeVisibilityChanged,
  });

  final EditorialVideoSession session;
  final bool compact;
  final VoidCallback onStop;
  final VoidCallback onFullscreen;
  final Widget? posterBackdrop;
  final bool isLive;
  final int? liveViewerCount;
  final VoidCallback? onReconnectLive;
  final VoidCallback? onLiveEndedCheck;
  final bool showFullscreenButton;
  final bool isFullscreenDarkroom;
  final ValueChanged<bool>? onChromeVisibilityChanged;

  @override
  State<_InlineVideoPlayerSurface> createState() =>
      _InlineVideoPlayerSurfaceState();
}

class _InlineVideoPlayerSurfaceState extends State<_InlineVideoPlayerSurface> {
  static const _speeds = <double>[0.75, 1.0, 1.25, 1.5, 2.0];
  static const _autoHideDelay = Duration(seconds: 3);

  bool _controlsVisible = true;
  bool _scrubbing = false;
  double? _scrubFraction;
  Offset? _lastDoubleTapLocalPos;
  String? _gestureFeedback;
  Timer? _autoHideTimer;
  Timer? _feedbackTimer;

  @override
  void initState() {
    super.initState();
    widget.session.state.addListener(_onPlaybackStateChanged);
    _scheduleAutoHideIfPlaying();
  }

  @override
  void didUpdateWidget(_InlineVideoPlayerSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      oldWidget.session.state.removeListener(_onPlaybackStateChanged);
      widget.session.state.addListener(_onPlaybackStateChanged);
      _notifiedLiveEnd = false;
    }
  }

  @override
  void dispose() {
    _autoHideTimer?.cancel();
    _feedbackTimer?.cancel();
    widget.session.state.removeListener(_onPlaybackStateChanged);
    super.dispose();
  }

  bool _notifiedLiveEnd = false;

  void _onPlaybackStateChanged() {
    final snap = widget.session.state.value;
    // If a live stream hits EOF / error, re-check room status once so an ended
    // broadcast transitions cleanly to the offline archive card.
    if (widget.isLive &&
        !_notifiedLiveEnd &&
        (snap.completed || snap.hasError) &&
        widget.onLiveEndedCheck != null) {
      _notifiedLiveEnd = true;
      widget.onLiveEndedCheck!();
    }
    // Never hide controls while paused, errored, or completed (industry rule:
    // paused viewers are mid-decision and should not need an extra tap).
    if (!snap.playing || snap.hasError || snap.completed) {
      _autoHideTimer?.cancel();
      _autoHideTimer = null;
    } else if (_controlsVisible && !_scrubbing && _autoHideTimer == null) {
      _scheduleAutoHideIfPlaying();
    }
  }

  void _setControlsVisible(bool visible, {bool scheduleHide = true}) {
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
    if (_controlsVisible != visible) {
      setState(() => _controlsVisible = visible);
      widget.onChromeVisibilityChanged?.call(visible);
    }
    if (visible && scheduleHide) {
      _scheduleAutoHideIfPlaying();
    }
  }

  void _scheduleAutoHideIfPlaying() {
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
    final snap = widget.session.state.value;
    if (!_controlsVisible ||
        _scrubbing ||
        !snap.playing ||
        snap.hasError ||
        snap.completed) {
      return;
    }
    _autoHideTimer = Timer(_autoHideDelay, () {
      if (!mounted) return;
      final cur = widget.session.state.value;
      if (cur.playing && !_scrubbing && !cur.hasError && !cur.completed) {
        _setControlsVisible(false, scheduleHide: false);
      }
    });
  }

  void _showGestureHint(String label) {
    _feedbackTimer?.cancel();
    setState(() => _gestureFeedback = label);
    _feedbackTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _gestureFeedback = null);
    });
  }

  void _toggleControls() {
    _setControlsVisible(!_controlsVisible);
  }

  void _hideControlsExplicitly() {
    _setControlsVisible(false, scheduleHide: false);
  }

  void _togglePlayPause(VideoPlaybackSnapshot snap) {
    if (snap.playing) {
      unawaited(widget.session.pause());
      _setControlsVisible(true, scheduleHide: false);
    } else {
      if (widget.isLive && widget.onReconnectLive != null) {
        // Re-join live edge on resume so viewers don't watch stale frames.
        widget.onReconnectLive!();
        _setControlsVisible(true, scheduleHide: true);
        return;
      }
      if (snap.completed) {
        unawaited(widget.session.seekTo(Duration.zero));
      }
      unawaited(widget.session.play());
      _setControlsVisible(true, scheduleHide: true);
    }
  }

  void _seekRelative(VideoPlaybackSnapshot snap, Duration delta) {
    if (widget.isLive || snap.duration <= Duration.zero) return;
    final nextMs = (snap.position + delta).inMilliseconds.clamp(
      0,
      snap.duration.inMilliseconds,
    );
    unawaited(widget.session.seekTo(Duration(milliseconds: nextMs)));
    final sec = delta.inSeconds;
    _showGestureHint(sec < 0 ? '« ${sec.abs()}s' : '+${sec}s »');
    _scheduleAutoHideIfPlaying();
  }

  void _handleDoubleTap(VideoPlaybackSnapshot snap, double width) {
    if (widget.isLive) {
      _togglePlayPause(snap);
      return;
    }
    final dx = _lastDoubleTapLocalPos?.dx;
    if (dx == null || width <= 0 || snap.duration <= Duration.zero) {
      _togglePlayPause(snap);
      return;
    }
    final frac = dx / width;
    if (frac < 0.30) {
      _seekRelative(snap, const Duration(seconds: -10));
    } else if (frac > 0.70) {
      _seekRelative(snap, const Duration(seconds: 10));
    } else {
      _togglePlayPause(snap);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = DejavuThemeTokens.xuanQi;
    final type = DejavuTypography.of(context);
    return ValueListenableBuilder<VideoPlaybackSnapshot>(
      valueListenable: widget.session.state,
      builder: (context, snap, _) {
        final durationMs = math.max(1, snap.duration.inMilliseconds);
        final liveProgress = (snap.position.inMilliseconds / durationMs).clamp(
          0.0,
          1.0,
        );
        final shownProgress = _scrubbing
            ? (_scrubFraction ?? liveProgress)
            : liveProgress;
        final bufferedProgress = snap.bufferedFraction.clamp(
          shownProgress,
          1.0,
        );
        final shownPosition = _scrubbing && snap.duration > Duration.zero
            ? Duration(
                milliseconds: (snap.duration.inMilliseconds * shownProgress)
                    .round(),
              )
            : snap.position;
        final speedLabel =
            snap.playbackSpeed == snap.playbackSpeed.roundToDouble()
            ? '${snap.playbackSpeed.toStringAsFixed(1)}×'
            : '${snap.playbackSpeed}×';
        final transferSpeed = formatTransferSpeed(snap.downloadBytesPerSecond);
        // Only display a deterministic progress bar & percentage when we have
        // a real measurable fraction (e.g. actual buffering progress);
        // indeterminate phases keep a clean spinner without fake percentages.
        final loadingProg = snap.loadingProgress?.clamp(0.0, 1.0);
        final loadingPct = loadingProg != null
            ? (loadingProg * 100).round()
            : null;
        final stageText =
            snap.loadingStageLabel ?? (!snap.initialized ? '加载视频' : '缓冲中');
        final showBufferOverlay = !snap.initialized || snap.buffering;
        final showCenterTransport =
            _controlsVisible &&
            !showBufferOverlay &&
            !snap.hasError &&
            !_scrubbing;

        return ColoredBox(
          color: dark.bgCanvas,
          child: LayoutBuilder(
            builder: (context, surfaceBox) {
              final surfaceWidth = surfaceBox.maxWidth;
              final isTight = widget.compact || surfaceWidth < 360;
              return Stack(
                fit: StackFit.expand,
                children: [
                  // 0. Keep poster softly dimmed behind player while stream
                  //    initializes so there is zero black flash on play tap.
                  if (!snap.initialized && widget.posterBackdrop != null)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Opacity(
                          opacity: 0.45,
                          child: widget.posterBackdrop!,
                        ),
                      ),
                    ),
                  // 1. Video frame with industry-standard tap zones:
                  //    single-tap toggles controls; double-tap left/right 30%
                  //    skips ±10s, center toggles play/pause.
                  Positioned.fill(
                    child: GestureDetector(
                      key: const ValueKey('video_player_tap_canvas'),
                      behavior: HitTestBehavior.opaque,
                      onTap: _toggleControls,
                      onDoubleTapDown: (d) =>
                          _lastDoubleTapLocalPos = d.localPosition,
                      onDoubleTap: () => _handleDoubleTap(snap, surfaceWidth),
                      child: widget.session.buildVideoSurface(context),
                    ),
                  ),
                  // 2. Center transport triad (skip -10s / play-pause / skip +10s)
                  //    when controls are visible and stream is ready.
                  if (showCenterTransport)
                    Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!widget.isLive &&
                              !isTight &&
                              snap.duration > Duration.zero) ...[
                            _CenterTransportCircle(
                              icon: FLucideIcons.rotateCcw,
                              label: '10',
                              tooltip: '后退 10 秒',
                              size: 40,
                              onTap: () => _seekRelative(
                                snap,
                                const Duration(seconds: -10),
                              ),
                            ),
                            const SizedBox(width: 24),
                          ],
                          _CenterTransportCircle(
                            key: const ValueKey('video_center_play_btn'),
                            icon: snap.completed
                                ? FLucideIcons.rotateCcw
                                : (snap.playing
                                      ? FLucideIcons.pause
                                      : FLucideIcons.play),
                            tooltip: snap.playing ? '暂停' : '播放',
                            size: isTight ? 46 : 52,
                            emphasized: true,
                            onTap: () => _togglePlayPause(snap),
                          ),
                          if (!widget.isLive &&
                              !isTight &&
                              snap.duration > Duration.zero) ...[
                            const SizedBox(width: 24),
                            _CenterTransportCircle(
                              icon: FLucideIcons.rotateCw,
                              label: '10',
                              tooltip: '快进 10 秒',
                              size: 40,
                              onTap: () => _seekRelative(
                                snap,
                                const Duration(seconds: 10),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  // 3. Scrubbing timecode HUD (legible above thumb while dragging)
                  if (_scrubbing && snap.duration > Duration.zero)
                    IgnorePointer(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: dark.bgCanvas.withValues(alpha: 0.84),
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rPill,
                            ),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.18),
                            ),
                          ),
                          child: Text(
                            '${_formatPlaybackDuration(shownPosition)} / ${_formatPlaybackDuration(snap.duration)}',
                            style: type.metaMono.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: dark.inkPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  // 4. Transient double-tap skip feedback pill
                  if (_gestureFeedback != null && !_scrubbing)
                    IgnorePointer(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: dark.bgCanvas.withValues(alpha: 0.80),
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rPill,
                            ),
                          ),
                          child: Text(
                            _gestureFeedback!,
                            style: type.metaMono.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: dark.inkPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  // 5. Unified loading & buffering HUD: clean spinner during
                  //    indeterminate stages; deterministic percentage + progress
                  //    bar only when real buffer progress is known.
                  if (showBufferOverlay && !snap.hasError)
                    IgnorePointer(
                      child: Center(
                        child: Container(
                          key: const ValueKey('video_buffering_pill'),
                          constraints: const BoxConstraints(maxWidth: 240),
                          padding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: loadingProg != null ? 8 : 7,
                          ),
                          decoration: BoxDecoration(
                            color: dark.bgCanvas.withValues(alpha: 0.84),
                            borderRadius: BorderRadius.circular(
                              loadingProg != null
                                  ? 10
                                  : DejavuThemeTokens.rPill,
                            ),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 13,
                                    height: 13,
                                    child: CircularProgressIndicator(
                                      value: loadingProg,
                                      strokeWidth: 1.8,
                                      color: dark.accentPrimary,
                                      backgroundColor: loadingProg != null
                                          ? Colors.white.withValues(alpha: 0.20)
                                          : null,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      [
                                        stageText,
                                        if (loadingPct != null &&
                                            loadingPct > 0)
                                          '$loadingPct%',
                                        if (transferSpeed.isNotEmpty)
                                          transferSpeed,
                                      ].join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: type.metaMono.copyWith(
                                        fontSize: 11,
                                        color: dark.inkPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (loadingProg != null) ...[
                                const SizedBox(height: 6),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(2),
                                  child: SizedBox(
                                    height: 2.5,
                                    width: 120,
                                    child: LinearProgressIndicator(
                                      key: const ValueKey(
                                        'video_loading_linear_progress',
                                      ),
                                      value: loadingProg,
                                      color: dark.accentPrimary,
                                      backgroundColor: Colors.white.withValues(
                                        alpha: 0.22,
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
                  // 6. Playback error banner
                  if (snap.hasError)
                    Center(
                      child: Container(
                        margin: const EdgeInsets.all(12),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: dark.bgSurface.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: dark.semanticDangerBorder),
                        ),
                        child: Text(
                          snap.errorMessage!,
                          textAlign: TextAlign.center,
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: dark.semanticDanger,
                          ),
                        ),
                      ),
                    ),
                  // 7. Inline top bar: live transfer speed pill (left) + hide / stop (right)
                  if (!widget.isFullscreenDarkroom)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      child: IgnorePointer(
                        ignoring: !_controlsVisible,
                        child: ExcludeSemantics(
                          excluding: !_controlsVisible,
                          child: AnimatedOpacity(
                            duration: DejavuMotion.micro(context),
                            opacity: _controlsVisible ? 1.0 : 0.0,
                            child: DecoratedBox(
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0xCC070709),
                                    Color(0x00070709),
                                  ],
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
                                child: Row(
                                  children: [
                                    if (transferSpeed.isNotEmpty)
                                      Container(
                                        key: const ValueKey(
                                          'video_speed_badge',
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: dark.bgCanvas.withValues(
                                            alpha: 0.65,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                        child: Text(
                                          transferSpeed,
                                          style: type.metaMono.copyWith(
                                            fontSize: 10,
                                            color: dark.inkSecondary,
                                          ),
                                        ),
                                      ),
                                    const Spacer(),
                                    _DarkroomPillButton(
                                      key: const ValueKey(
                                        'video_hide_controls_btn',
                                      ),
                                      icon: FLucideIcons.eyeOff,
                                      label: isTight ? null : '隐藏',
                                      tooltip: '隐藏播放控件（点击画面重新显示）',
                                      onTap: _hideControlsExplicitly,
                                    ),
                                    const SizedBox(width: 5),
                                    _DarkroomPillButton(
                                      icon: FLucideIcons.x,
                                      label: isTight ? null : '停止',
                                      tooltip: '停止播放',
                                      onTap: widget.onStop,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  // 8. Bottom control dock: 44px-hit-target 3-layer scrub bar
                  //    (bg / buffered / played + active thumb) + compact bottom row.
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      ignoring: !_controlsVisible,
                      child: ExcludeSemantics(
                        excluding: !_controlsVisible,
                        child: AnimatedOpacity(
                          duration: DejavuMotion.micro(context),
                          opacity: _controlsVisible ? 1.0 : 0.0,
                          child: DecoratedBox(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                colors: [
                                  Color(0xEC070709),
                                  Color(0xA8070709),
                                  Color(0x00070709),
                                ],
                                stops: [0.0, 0.62, 1.0],
                              ),
                            ),
                            child: SafeArea(
                              top: false,
                              left: widget.isFullscreenDarkroom,
                              right: widget.isFullscreenDarkroom,
                              bottom: widget.isFullscreenDarkroom,
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  10,
                                  widget.isFullscreenDarkroom ? 18 : 10,
                                  10,
                                  widget.isFullscreenDarkroom ? 10 : 6,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    // Scrub bar only for VOD (hidden in Live Mode)
                                    if (!widget.isLive)
                                      LayoutBuilder(
                                        builder: (context, barConstraints) {
                                          final barW = math.max(
                                            1.0,
                                            barConstraints.maxWidth,
                                          );
                                          void updateScrub(double dx) {
                                            setState(() {
                                              _scrubbing = true;
                                              _scrubFraction = (dx / barW)
                                                  .clamp(0.0, 1.0);
                                            });
                                          }

                                          void commitScrub() {
                                            final frac = _scrubFraction;
                                            setState(() {
                                              _scrubbing = false;
                                              _scrubFraction = null;
                                            });
                                            if (frac != null &&
                                                snap.duration > Duration.zero) {
                                              unawaited(
                                                widget.session.seekTo(
                                                  Duration(
                                                    milliseconds:
                                                        (snap
                                                                    .duration
                                                                    .inMilliseconds *
                                                                frac)
                                                            .round(),
                                                  ),
                                                ),
                                              );
                                            }
                                            _scheduleAutoHideIfPlaying();
                                          }

                                          final trackHeight = _scrubbing
                                              ? 5.0
                                              : 3.0;
                                          final thumbSize = _scrubbing
                                              ? 14.0
                                              : 10.0;
                                          return GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTapDown: (d) {
                                              if (snap.duration <=
                                                  Duration.zero) {
                                                return;
                                              }
                                              final frac =
                                                  (d.localPosition.dx / barW)
                                                      .clamp(0.0, 1.0);
                                              unawaited(
                                                widget.session.seekTo(
                                                  Duration(
                                                    milliseconds:
                                                        (snap
                                                                    .duration
                                                                    .inMilliseconds *
                                                                frac)
                                                            .round(),
                                                  ),
                                                ),
                                              );
                                              _scheduleAutoHideIfPlaying();
                                            },
                                            onHorizontalDragStart: (d) {
                                              _autoHideTimer?.cancel();
                                              updateScrub(d.localPosition.dx);
                                            },
                                            onHorizontalDragUpdate: (d) =>
                                                updateScrub(d.localPosition.dx),
                                            onHorizontalDragEnd: (_) =>
                                                commitScrub(),
                                            child: SizedBox(
                                              height:
                                                  widget.isFullscreenDarkroom
                                                  ? 36
                                                  : 28,
                                              child: Center(
                                                child: SizedBox(
                                                  height: trackHeight,
                                                  child: Stack(
                                                    clipBehavior: Clip.none,
                                                    alignment:
                                                        Alignment.centerLeft,
                                                    children: [
                                                      // Track background
                                                      ClipRRect(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              2,
                                                            ),
                                                        child: ColoredBox(
                                                          color: Colors.white
                                                              .withValues(
                                                                alpha: 0.22,
                                                              ),
                                                          child:
                                                              const SizedBox.expand(),
                                                        ),
                                                      ),
                                                      // Buffered progress track
                                                      if (bufferedProgress > 0)
                                                        FractionallySizedBox(
                                                          key: const ValueKey(
                                                            'video_buffered_bar',
                                                          ),
                                                          widthFactor:
                                                              bufferedProgress,
                                                          child: ClipRRect(
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  2,
                                                                ),
                                                            child: ColoredBox(
                                                              color: Colors
                                                                  .white
                                                                  .withValues(
                                                                    alpha: 0.48,
                                                                  ),
                                                              child:
                                                                  const SizedBox.expand(),
                                                            ),
                                                          ),
                                                        ),
                                                      // Played progress track
                                                      FractionallySizedBox(
                                                        widthFactor:
                                                            shownProgress,
                                                        child: ClipRRect(
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                2,
                                                              ),
                                                          child: ColoredBox(
                                                            color: dark
                                                                .accentPrimary,
                                                            child:
                                                                const SizedBox.expand(),
                                                          ),
                                                        ),
                                                      ),
                                                      // Scrub thumb dot
                                                      Positioned(
                                                        left:
                                                            (barW *
                                                                shownProgress) -
                                                            thumbSize / 2,
                                                        child: Container(
                                                          width: thumbSize,
                                                          height: thumbSize,
                                                          decoration: BoxDecoration(
                                                            color:
                                                                dark.inkPrimary,
                                                            shape:
                                                                BoxShape.circle,
                                                            border: Border.all(
                                                              color: dark
                                                                  .accentPrimary,
                                                              width: 1.5,
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    Row(
                                      children: [
                                        _PlayerIconAction(
                                          icon: snap.playing
                                              ? FLucideIcons.pause
                                              : FLucideIcons.play,
                                          tooltip: snap.playing ? '暂停' : '播放',
                                          onTap: () => _togglePlayPause(snap),
                                        ),
                                        const SizedBox(width: 4),
                                        if (widget.isLive) ...[
                                          Flexible(
                                            child: _LiveStatusBadge(
                                              key: const ValueKey(
                                                'video_player_live_badge',
                                              ),
                                              viewerText: isTight
                                                  ? ''
                                                  : (transferSpeed.isNotEmpty
                                                        ? transferSpeed
                                                        : formatLiveViewerCount(
                                                            widget
                                                                .liveViewerCount,
                                                          )),
                                            ),
                                          ),
                                          if (widget.onReconnectLive !=
                                              null) ...[
                                            const SizedBox(width: 4),
                                            _DarkroomPillButton(
                                              key: const ValueKey(
                                                'video_live_reconnect_btn',
                                              ),
                                              icon: FLucideIcons.refreshCw,
                                              label: isTight ? null : '追齐实时',
                                              tooltip: '重连直播流并追齐最新画面',
                                              onTap: widget.onReconnectLive!,
                                            ),
                                          ],
                                        ] else
                                          Flexible(
                                            child: Text(
                                              '${_formatPlaybackDuration(shownPosition)} / ${_formatPlaybackDuration(snap.duration)}'
                                              '${(!isTight && transferSpeed.isNotEmpty) ? ' · $transferSpeed' : ''}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: type.metaMono.copyWith(
                                                fontSize: 10.5,
                                                color: dark.inkPrimary,
                                              ),
                                            ),
                                          ),
                                        const Spacer(),
                                        if (widget.isFullscreenDarkroom) ...[
                                          _DarkroomPillButton(
                                            key: const ValueKey(
                                              'video_hide_controls_btn',
                                            ),
                                            icon: FLucideIcons.eyeOff,
                                            label: isTight ? null : '隐藏',
                                            tooltip: '隐藏播放控件（点击画面重新显示）',
                                            onTap: _hideControlsExplicitly,
                                          ),
                                          const SizedBox(width: 5),
                                        ],
                                        if (!widget.isLive) ...[
                                          _DarkroomPillButton(
                                            key: const ValueKey(
                                              'video_speed_cycle_btn',
                                            ),
                                            label: speedLabel,
                                            tooltip: '切换倍速',
                                            onTap: () {
                                              final idx = _speeds.indexOf(
                                                snap.playbackSpeed,
                                              );
                                              final next =
                                                  _speeds[(idx + 1) %
                                                      _speeds.length];
                                              unawaited(
                                                widget.session.setPlaybackSpeed(
                                                  next,
                                                ),
                                              );
                                              _scheduleAutoHideIfPlaying();
                                            },
                                          ),
                                          const SizedBox(width: 4),
                                        ],
                                        _PlayerIconAction(
                                          icon: snap.isMuted
                                              ? FLucideIcons.volumeX
                                              : FLucideIcons.volume2,
                                          tooltip: snap.isMuted ? '取消静音' : '静音',
                                          onTap: () {
                                            unawaited(
                                              widget.session.setVolume(
                                                snap.isMuted ? 1.0 : 0.0,
                                              ),
                                            );
                                            _scheduleAutoHideIfPlaying();
                                          },
                                        ),
                                        if (widget.showFullscreenButton) ...[
                                          const SizedBox(width: 2),
                                          _PlayerIconAction(
                                            key: const ValueKey(
                                              'video_fullscreen_btn',
                                            ),
                                            icon: FLucideIcons.maximize2,
                                            tooltip: '全屏播放',
                                            onTap: widget.onFullscreen,
                                          ),
                                        ] else if (widget
                                            .isFullscreenDarkroom) ...[
                                          const SizedBox(width: 2),
                                          _PlayerIconAction(
                                            icon: FLucideIcons.minimize2,
                                            tooltip: '退出全屏',
                                            onTap: widget.onStop,
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // 9. Quiet 2px bottom hairline progress + buffer bar when
                  //    controls are hidden (YouTube/Bilibili standard).
                  if (!_controlsVisible && !widget.isLive)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 2,
                      child: IgnorePointer(
                        child: Stack(
                          children: [
                            ColoredBox(
                              color: Colors.white.withValues(alpha: 0.16),
                              child: const SizedBox.expand(),
                            ),
                            if (bufferedProgress > 0)
                              FractionallySizedBox(
                                widthFactor: bufferedProgress,
                                child: ColoredBox(
                                  color: Colors.white.withValues(alpha: 0.44),
                                  child: const SizedBox.expand(),
                                ),
                              ),
                            FractionallySizedBox(
                              widthFactor: shownProgress,
                              child: ColoredBox(
                                color: dark.accentPrimary,
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _CenterTransportCircle extends StatelessWidget {
  const _CenterTransportCircle({
    required this.icon,
    required this.tooltip,
    required this.size,
    required this.onTap,
    this.label,
    this.emphasized = false,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final double size;
  final VoidCallback onTap;
  final String? label;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final dark = DejavuThemeTokens.xuanQi;
    final type = DejavuTypography.of(context);
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: dark.bgCanvas.withValues(alpha: emphasized ? 0.68 : 0.54),
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white.withValues(alpha: emphasized ? 0.24 : 0.14),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: emphasized ? 20 : 15, color: dark.inkPrimary),
              if (label != null)
                Text(
                  label!,
                  style: type.metaMono.copyWith(
                    fontSize: 9,
                    color: dark.inkSecondary,
                    height: 1.0,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayerIconAction extends StatelessWidget {
  const _PlayerIconAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = DejavuThemeTokens.xuanQi;
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 32,
          height: 32,
          child: Center(child: Icon(icon, size: 16, color: dark.inkPrimary)),
        ),
      ),
    );
  }
}

class _BottomRightPlayPill extends StatelessWidget {
  const _BottomRightPlayPill({
    required this.durationLabel,
    required this.loading,
    required this.mini,
    this.isNote = false,
    super.key,
  });

  final String durationLabel;
  final bool loading;
  final bool mini;
  final bool isNote;

  @override
  Widget build(BuildContext context) {
    final dark = DejavuThemeTokens.xuanQi;
    final type = DejavuTypography.of(context);
    return Container(
      constraints: BoxConstraints(minHeight: mini ? 24 : 28),
      padding: EdgeInsets.symmetric(
        horizontal: mini ? 7 : 9,
        vertical: mini ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: dark.bgCanvas.withValues(alpha: 0.80),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
        border: Border.all(color: Colors.white.withValues(alpha: 0.26)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (loading)
            SizedBox(
              width: mini ? 10 : 11,
              height: mini ? 10 : 11,
              child: CircularProgressIndicator(
                strokeWidth: 1.6,
                color: dark.accentPrimary,
              ),
            )
          else
            Icon(
              isNote ? FLucideIcons.image : FLucideIcons.play,
              size: mini ? 10 : 11,
              color: dark.accentPrimary,
            ),
          const SizedBox(width: 5),
          Text(
            durationLabel,
            style: type.metaMono.copyWith(
              fontSize: mini ? 10 : 11,
              color: dark.inkPrimary,
              fontWeight: FontWeight.w500,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Restrained editorial live badge (`● LIVE` + optional viewer/speed detail)
/// using only existing `xuanQi` tokens (`accentPrimary` vermilion dot).
class _LiveStatusBadge extends StatelessWidget {
  const _LiveStatusBadge({this.viewerText = '', super.key});

  final String viewerText;

  @override
  Widget build(BuildContext context) {
    final dark = DejavuThemeTokens.xuanQi;
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: dark.bgCanvas.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: dark.accentPrimary,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              viewerText.isNotEmpty ? 'LIVE · $viewerText' : 'LIVE',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.metaMono.copyWith(
                fontSize: 10,
                color: dark.inkPrimary,
                fontWeight: FontWeight.w600,
                height: 1.1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VideoPosterBackdrop extends StatefulWidget {
  const _VideoPosterBackdrop({
    required this.coverUrl,
    required this.platform,
    required this.dimInDarkMode,
    this.imageStore,
    this.showTransferProgress = false,
    this.resolvingMetadata = false,
  });

  final String? coverUrl;
  final String platform;
  final bool dimInDarkMode;
  final ForumImageStore? imageStore;
  final bool showTransferProgress;
  final bool resolvingMetadata;

  @override
  State<_VideoPosterBackdrop> createState() => _VideoPosterBackdropState();
}

class _VideoPosterBackdropState extends State<_VideoPosterBackdrop> {
  ForumImageSource? _visibleSource;
  ForumImageStore? _visibleStore;

  @override
  void initState() {
    super.initState();
    _syncStoreVisibility();
  }

  @override
  void didUpdateWidget(_VideoPosterBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.coverUrl != widget.coverUrl ||
        oldWidget.imageStore != widget.imageStore ||
        oldWidget.platform != widget.platform) {
      _syncStoreVisibility();
    }
  }

  @override
  void dispose() {
    _releaseStoreVisibility();
    super.dispose();
  }

  Uri? _refererForPlatform() => switch (widget.platform) {
    'BILIBILI' => Uri.parse('https://www.bilibili.com/'),
    'XIAOHONGSHU' => Uri.parse('https://www.xiaohongshu.com/'),
    _ => null,
  };

  void _releaseStoreVisibility() {
    final prevStore = _visibleStore;
    final prevSource = _visibleSource;
    _visibleStore = null;
    _visibleSource = null;
    if (prevStore != null && prevSource != null) {
      prevStore.setVisible(prevSource, this, false);
    }
  }

  void _syncStoreVisibility() {
    _releaseStoreVisibility();
    final store = widget.imageStore;
    final url = widget.coverUrl;
    if (store == null ||
        store.directory == null ||
        url == null ||
        url.isEmpty) {
      return;
    }
    final source = ForumImageSource(url, referer: _refererForPlatform());
    store.register(source);
    _visibleStore = store;
    _visibleSource = source;
    store.setVisible(source, this, true);
    if (store.cached(url) == null) {
      unawaited(store.ensureFullImage(source, priority: ImagePriority.visible));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final placeholder = ColoredBox(
      color: tokens.bgSubtle,
      child: Center(
        child: Icon(
          FLucideIcons.clapperboard,
          size: 26,
          color: tokens.inkMuted.withValues(alpha: 0.45),
        ),
      ),
    );
    final url = widget.coverUrl;
    final store = widget.imageStore;

    // Path 1: Persistent disk cache + real byte progress via ForumImageStore
    if (store != null &&
        store.directory != null &&
        url != null &&
        url.isNotEmpty) {
      return ValueListenableBuilder<ImageTransfer>(
        valueListenable: store.watch(url),
        builder: (context, transfer, _) {
          final cachedImg = transfer.image;
          final file = transfer.file;
          Widget visual;
          if (cachedImg != null) {
            store.touch(cachedImg);
            visual = Image(
              image: store.provider(cachedImg, width: 720),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => placeholder,
            );
            if (tokens.isDark && widget.dimInDarkMode) {
              visual = ColorFiltered(
                colorFilter: DejavuThemeTokens.darkPhotoFilter,
                child: visual,
              );
            }
          } else if (file != null) {
            visual = Image.file(
              file,
              fit: BoxFit.cover,
              cacheWidth: 720,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => placeholder,
            );
            if (tokens.isDark && widget.dimInDarkMode) {
              visual = ColorFiltered(
                colorFilter: DejavuThemeTokens.darkPhotoFilter,
                child: visual,
              );
            }
          } else {
            visual = placeholder;
          }
          final showBar =
              widget.showTransferProgress &&
              file == null &&
              (transfer.pending || widget.resolvingMetadata);
          final pct = file == null ? imagePercent(transfer.fraction) : null;
          return Stack(
            fit: StackFit.expand,
            children: [
              visual,
              if (showBar)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 2,
                  child: ImageProgress(
                    key: const ValueKey('video_cover_progress_bar'),
                    fraction: transfer.fraction,
                    animating:
                        transfer.phase == ImageTransferPhase.loading ||
                        widget.resolvingMetadata,
                  ),
                ),
              if (widget.showTransferProgress && pct != null)
                Positioned(
                  left: 8,
                  bottom: 9,
                  child: Container(
                    key: const ValueKey('video_cover_progress_pct'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: DejavuThemeTokens.xuanQi.bgCanvas.withValues(
                        alpha: 0.72,
                      ),
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                    ),
                    child: Text(
                      '封面 $pct',
                      style: type.metaMono.copyWith(
                        fontSize: 10,
                        color: DejavuThemeTokens.xuanQi.inkPrimary,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      );
    }

    // Path 2: No cover URL yet (still resolving metadata) or test fallback without disk store
    if (url == null || url.isEmpty) {
      if (!widget.showTransferProgress || !widget.resolvingMetadata) {
        return placeholder;
      }
      return Stack(
        fit: StackFit.expand,
        children: [
          placeholder,
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 2,
            child: ImageProgress(
              key: ValueKey('video_cover_progress_bar'),
              animating: true,
            ),
          ),
        ],
      );
    }

    final headers = switch (widget.platform) {
      'BILIBILI' => const <String, String>{
        'Referer': 'https://www.bilibili.com/',
        'User-Agent': VideoMediaResolver.desktopUserAgent,
      },
      'XIAOHONGSHU' => const <String, String>{
        'Referer': 'https://www.xiaohongshu.com/',
        'User-Agent': VideoMediaResolver.mobileUserAgent,
      },
      _ => const <String, String>{
        'User-Agent': VideoMediaResolver.mobileUserAgent,
      },
    };
    Widget image = ExtendedImage.network(
      url,
      headers: headers,
      fit: BoxFit.cover,
      cache: true,
      cacheWidth: 720,
      clearMemoryCacheIfFailed: true,
      loadStateChanged: (state) {
        if (state.extendedImageLoadState == LoadState.failed) {
          return placeholder;
        }
        if (state.extendedImageLoadState == LoadState.loading) {
          final event = state.loadingProgress;
          final total = event?.expectedTotalBytes;
          final frac = total != null && total > 0
              ? (event!.cumulativeBytesLoaded / total).clamp(0.0, 1.0)
              : null;
          return Stack(
            fit: StackFit.expand,
            children: [
              placeholder,
              if (widget.showTransferProgress)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 2,
                  child: ImageProgress(
                    key: const ValueKey('video_cover_progress_bar'),
                    fraction: frac,
                    animating: true,
                  ),
                ),
            ],
          );
        }
        return null;
      },
    );
    if (tokens.isDark && widget.dimInDarkMode) {
      image = ColorFiltered(
        colorFilter: DejavuThemeTokens.darkPhotoFilter,
        child: image,
      );
    }
    return image;
  }
}

class _OverlayMicroBadge extends StatelessWidget {
  const _OverlayMicroBadge({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final dark = DejavuThemeTokens.xuanQi;
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: dark.bgCanvas.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
      ),
      child: Text(
        label,
        style: type.metaMono.copyWith(
          fontSize: 9.5,
          color: dark.inkPrimary,
          height: 1.2,
        ),
      ),
    );
  }
}

class _DarkroomPillButton extends StatelessWidget {
  const _DarkroomPillButton({
    this.icon,
    this.label,
    this.tooltip,
    required this.onTap,
    super.key,
  });

  final IconData? icon;
  final String? label;
  final String? tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = DejavuThemeTokens.xuanQi;
    final type = DejavuTypography.of(context);
    final button = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: label != null ? 8 : 6,
          vertical: 4,
        ),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) Icon(icon, size: 12, color: dark.inkPrimary),
            if (icon != null && label != null) const SizedBox(width: 4),
            if (label != null)
              Text(
                label!,
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: dark.inkPrimary,
                ),
              ),
          ],
        ),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

class _CardCompactIconButton extends StatefulWidget {
  const _CardCompactIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.label,
    this.active = false,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final String? label;
  final bool active;

  @override
  State<_CardCompactIconButton> createState() => _CardCompactIconButtonState();
}

class _CardCompactIconButtonState extends State<_CardCompactIconButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final fg = widget.active
        ? tokens.accentPrimary
        : (_hover ? tokens.inkPrimary : tokens.inkSecondary);
    final bg = widget.active
        ? tokens.accentPrimarySoft
        : (_hover ? tokens.bgSubtle : Colors.transparent);
    final border = widget.active
        ? tokens.accentPrimaryBorder
        : (_hover ? tokens.borderSubtle : Colors.transparent);

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 26),
            padding: EdgeInsets.symmetric(
              horizontal: widget.label != null ? 7 : 6,
              vertical: 4,
            ),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.icon, size: 13, color: fg),
                if (widget.label != null) ...[
                  const SizedBox(width: 4),
                  Text(
                    widget.label!,
                    style: type.uiLabel.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: fg,
                      height: 1.1,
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

class _EditorialMediaSurface extends StatefulWidget {
  const _EditorialMediaSurface({
    required this.child,
    required this.radius,
    super.key,
  });

  final Widget child;
  final double radius;

  @override
  State<_EditorialMediaSurface> createState() => _EditorialMediaSurfaceState();
}

class _EditorialMediaSurfaceState extends State<_EditorialMediaSurface> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final radius = BorderRadius.circular(widget.radius);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : DejavuMotion.micro(context),
        curve: DejavuMotion.microCurve,
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: radius,
          boxShadow: [
            if (!tokens.isDark)
              BoxShadow(
                color: tokens.floatingShadowColor,
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
          ],
        ),
        foregroundDecoration: BoxDecoration(
          border: Border.all(
            color: _hover ? tokens.borderStrong : tokens.borderSubtle,
          ),
          borderRadius: radius,
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            children: [
              widget.child,
              if (tokens.isDark)
                Positioned(
                  top: 0,
                  left: 1,
                  right: 1,
                  height: 1,
                  child: IgnorePointer(
                    child: ColoredBox(color: tokens.floatingTopHighlight),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VideoGroupHeaderBar extends StatelessWidget {
  const _VideoGroupHeaderBar({
    required this.groupKey,
    required this.statusText,
    required this.isExpandedColumn,
    required this.canRefold,
    required this.foldedCount,
    required this.totalCount,
    required this.onExpandColumn,
    required this.onCollapseToPlate,
    required this.onRefoldToCap,
  });

  final String groupKey;
  final String statusText;
  final bool isExpandedColumn;
  final bool canRefold;
  final int foldedCount;
  final int totalCount;
  final VoidCallback onExpandColumn;
  final VoidCallback onCollapseToPlate;
  final VoidCallback onRefoldToCap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final surfaceBg = tokens.bgSubtle;
    final metaInk = adaptForumColor(
      tokens.inkSecondary,
      surfaceBg,
      minContrast: 4.6,
    );

    final lead = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 5,
          height: 5,
          decoration: BoxDecoration(
            color: isExpandedColumn
                ? tokens.accentPrimary
                : tokens.borderStrong,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            statusText,
            style: type.metaMono.copyWith(
              fontSize: 11,
              color: metaInk,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );

    final actions = <Widget>[
      if (canRefold)
        _InlineActionChip(
          key: ValueKey('video_group_refold_$groupKey'),
          icon: FLucideIcons.chevronUp,
          label: '折回 $kMaxFoldedVideoGroupItems 条',
          emphasized: false,
          onTap: onRefoldToCap,
        ),
      if (isExpandedColumn)
        _InlineActionChip(
          key: ValueKey('video_group_collapse_$groupKey'),
          icon: FLucideIcons.layoutGrid,
          label: '合并为视频组',
          emphasized: true,
          onTap: onCollapseToPlate,
        )
      else
        _InlineActionChip(
          key: ValueKey('video_group_expand_$groupKey'),
          icon: FLucideIcons.rows2,
          label: foldedCount > 0 ? '逐条展开 ($totalCount)' : '逐条展开',
          emphasized: false,
          onTap: onExpandColumn,
        ),
    ];

    return Container(
      key: ValueKey('video_group_header_$groupKey'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: surfaceBg,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(
          color: isExpandedColumn
              ? tokens.accentPrimaryBorder
              : tokens.borderSubtle,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tight =
              constraints.maxWidth < 340 ||
              MediaQuery.textScalerOf(context).scale(1.0) > 1.25;
          if (tight) {
            return Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                lead,
                Wrap(spacing: 6, runSpacing: 6, children: actions),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: lead),
              const SizedBox(width: 8),
              Wrap(spacing: 6, runSpacing: 6, children: actions),
            ],
          );
        },
      ),
    );
  }
}

class _InlineActionChip extends StatefulWidget {
  const _InlineActionChip({
    required this.icon,
    required this.label,
    required this.emphasized,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final bool emphasized;
  final VoidCallback onTap;

  @override
  State<_InlineActionChip> createState() => _InlineActionChipState();
}

class _InlineActionChipState extends State<_InlineActionChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final desktop = DejavuMotion.isDesktopPlatform();
    final bg = widget.emphasized
        ? tokens.accentPrimarySoft
        : (_hovered ? tokens.bgActive : tokens.bgSurface);
    final effectiveBg = Color.alphaBlend(bg, tokens.bgSubtle);
    final fg = widget.emphasized
        ? adaptForumColor(tokens.accentPrimary, effectiveBg, minContrast: 4.6)
        : adaptForumColor(tokens.inkPrimary, effectiveBg, minContrast: 4.6);
    final border = widget.emphasized
        ? tokens.accentPrimaryBorder
        : (_hovered ? tokens.borderStrong : tokens.borderSubtle);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: desktop ? 26 : 30),
          padding: EdgeInsets.symmetric(
            horizontal: desktop ? 9 : 10,
            vertical: desktop ? 4 : 5,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: 12, color: fg),
              const SizedBox(width: 5),
              Text(
                widget.label,
                style: type.uiLabel.copyWith(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: fg,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
