import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai_task_orchestrator.dart';
import '../../core/forum_avif.dart';
import '../../core/providers.dart';
import '../gallery/image_gallery_page.dart';

/// Attached only to a live reader. The same image widgets also render previews
/// and offline typography samples with no AI dependencies.
class ReadingScope extends InheritedWidget {
  const ReadingScope({super.key, required this.threadId, required super.child});
  final String threadId;
  static ReadingScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReadingScope>();
  @override
  bool updateShouldNotify(ReadingScope oldWidget) =>
      threadId != oldWidget.threadId;
  AiImageTarget target(
    String postId,
    int? floor,
    String heroTag,
    ImageBlock image,
  ) {
    final index = (int.tryParse(heroTag.split('_').last) ?? 0) + 1;
    return AiImageTarget(
      threadId: threadId,
      postId: postId,
      floor: floor,
      imageIndex: index,
      image: image,
      ref: '#${floor ?? 1}·$index',
    );
  }
}

class ImageActions {
  ImageActions(this.target, this.ref, this.askFloor) {
    reading = ref.watch(imageReadingProvider(target.key)).asData?.value;
    final state = ref.watch(
      aiTaskOrchestratorProvider.select((s) {
        for (final t in s.tasks.values.where((t) => t.isRunning)) {
          if (t.id == AiTaskOrchestrator.imageId(target.key)) {
            return (t.id, false);
          }
          if (t.isReadingImage(target.key)) {
            return (t.id, true);
          }
        }
        return null;
      }),
    );
    running = state != null;
    progress = state != null && !state.$2
        ? ref.watch(
            aiTaskOrchestratorProvider.select(
              (s) => s.taskById(state.$1)?.stageProgress,
            ),
          )
        : null;
    cancel = () {
      if (state == null) return;
      final manager = ref.read(aiTaskOrchestratorProvider.notifier);
      if (state.$2) {
        manager.requestSkipTool(state.$1, 'view_image');
      } else {
        manager.cancel(state.$1);
      }
    };
    textOnly = ref.watch(
      appSettingsProvider.select(
        (s) => s.textOnlyUntil(s.llmBaseUrl, s.llmModel) != null,
      ),
    );
  }
  final AiImageTarget target;
  final WidgetRef ref;
  final VoidCallback? askFloor;
  late final bool running, textOnly;
  late final AiStageProgress? progress;
  late final StoredImageReading? reading;
  late final VoidCallback cancel;
  void ask() {
    if (askFloor == null) {
      notify('请在设置中启用 AI 后追问。');
      return;
    }
    ref
        .read(aiStudioLaunchIntentProvider.notifier)
        .set(AiStudioLaunchIntent.forImage(target));
    askFloor!();
  }

  void notify(String message) => ScaffoldMessenger.maybeOf(
    ref.context,
  )?.showSnackBar(SnackBar(content: Text(message)));
  bool read() {
    final result = ref
        .read(aiTaskOrchestratorProvider.notifier)
        .startImageReading(target, forceReread: reading != null);
    if (!result.accepted) notify(result.message ?? '暂时无法读图');
    return result.accepted;
  }

  void delete() => unawaited(
    ref
        .read(imageReadingStoreProvider)
        .deleteByKey(reading!.siteId, target.key),
  );
}

class ReadingCaption extends StatelessWidget {
  const ReadingCaption(
    this.actions, {
    super.key,
    required this.expanded,
    required this.toggle,
  });
  final ImageActions actions;
  final bool expanded;
  final VoidCallback toggle;
  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context),
        type = DejavuTypography.of(context);
    final busy = actions.running;
    final reading = actions.reading;
    return AnimatedSize(
      duration: DejavuMotion.standard(context),
      alignment: Alignment.topCenter,
      child: !busy && reading == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(top: 6),
              child: expanded && !busy
                  ? ImageArchive(actions, onClose: toggle)
                  : Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        hoverColor: t.accentAiSoft,
                        highlightColor: t.accentAiSoft,
                        onTap: busy ? null : toggle,
                        child: Container(
                          padding: const EdgeInsets.only(left: 10),
                          decoration: BoxDecoration(
                            border: Border(
                              left: BorderSide(width: 2, color: t.accentAi),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text.rich(
                                  TextSpan(
                                    children: [
                                      TextSpan(
                                        text: busy
                                            ? '✦ 正在读图 · 主模型解析中…'
                                            : '✦ 图注  ',
                                        style: type.metaMono.copyWith(
                                          fontSize: 10.5,
                                          color: t.accentAi,
                                        ),
                                      ),
                                      if (!busy)
                                        TextSpan(
                                          text: reading!.shortLabel,
                                          style: type.uiLabel.copyWith(
                                            fontFamily: 'DejavuSans',
                                            fontSize: 12,
                                            color: t.inkSecondary,
                                          ),
                                        ),
                                    ],
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Flexible(
                                flex: 0,
                                child: InkWell(
                                  onTap: busy ? actions.cancel : toggle,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 5,
                                    ),
                                    child: Text(
                                      busy ? '取消' : '展开 ▾',
                                      style: type.metaMono.copyWith(
                                        fontSize: 10,
                                        color: t.inkMuted,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
            ),
    );
  }
}

class ImageArchive extends StatefulWidget {
  const ImageArchive(
    this.actions, {
    super.key,
    required this.onClose,
    this.gallery = false,
  });
  final ImageActions actions;
  final VoidCallback onClose;
  final bool gallery;
  @override
  State<ImageArchive> createState() => _ImageArchiveState();
}

class _ImageArchiveState extends State<ImageArchive> {
  bool copied = false;
  Timer? timer;
  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.actions,
        r = a.reading!,
        t = DejavuThemeTokens.of(context),
        type = DejavuTypography.of(context);
    Widget action(
      String label,
      VoidCallback onTap, {
      bool primary = false,
      bool danger = false,
    }) => Material(
      color: primary ? t.accentAiSoft : t.bgSurface.withValues(alpha: 0),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: primary ? BorderSide(color: t.accentAiBorder) : BorderSide.none,
      ),
      child: InkWell(
        onTap: onTap,
        hoverColor: danger
            ? t.semanticDanger.withValues(alpha: .1)
            : t.accentAiSoft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          child: Text(
            label,
            style: type.uiLabel.copyWith(
              fontSize: 11,
              color: primary
                  ? t.accentAi
                  : danger
                  ? t.semanticDanger
                  : t.inkSecondary,
            ),
          ),
        ),
      ),
    );
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: t.accentAiBorder),
        color: t.bgSurface.withValues(alpha: widget.gallery ? .9 : 1),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      ),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: t.accentAi, width: 2.5)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 7,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  widget.gallery
                      ? r.shortLabel
                      : '✦ AI 读图档案 · #${a.target.floor ?? '–'} 楼图 ${a.target.imageIndex}',
                  style: type.metaMono.copyWith(
                    color: t.accentAi,
                    fontSize: 11,
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: t.semanticPositiveSoft,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Text(
                      '已入库',
                      style: type.metaMono.copyWith(
                        color: t.semanticPositive,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ),
                action('收起 ▴', widget.onClose),
              ],
            ),
            Text(
              r.summaryText,
              style: type.uiLabel.copyWith(
                fontSize: 13,
                height: 1.62,
                color: t.inkPrimary,
              ),
            ),
            if (r.ocrText.isNotEmpty)
              Container(
                margin: const EdgeInsets.symmetric(vertical: 6),
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: t.bgCanvas,
                  border: Border.all(color: t.borderSubtle),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: SelectableText(
                        r.ocrText,
                        style: type.metaMono.copyWith(
                          fontFamily: 'DejavuMono',
                          fontSize: 11,
                          color: t.inkPrimary,
                        ),
                      ),
                    ),
                    action(copied ? '已复制' : '复制', () {
                      unawaited(
                        Clipboard.setData(ClipboardData(text: r.ocrText)),
                      );
                      setState(() => copied = true);
                      timer?.cancel();
                      timer = Timer(const Duration(seconds: 2), () {
                        if (mounted) setState(() => copied = false);
                      });
                    }),
                  ],
                ),
              ),
            if (!widget.gallery)
              Wrap(
                spacing: 4,
                children: [
                  action('✦ 带此图追问 AI', a.ask, primary: true),
                  action('↻ 重读', a.read),
                  action('删除标注', () {
                    widget.onClose();
                    a.delete();
                  }, danger: true),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Flutter defines radial radius against the shortest edge. Stretch only
/// the horizontal axis so the feather follows the text across a wide tile.
class _CornerFogTransform extends GradientTransform {
  const _CornerFogTransform(this.width);
  final double width;
  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    // Decoration painters pass a canvas-space rect, not a local origin.
    // Keep the gradient anchored even when the tile scrolls or is offset.
    final stretch = (width / bounds.shortestSide).clamp(1.0, 12.0);
    return Matrix4.diagonal3Values(stretch, 1, 1)
      ..setTranslationRaw(bounds.left * (1 - stretch), 0, 0);
  }
}

class PlateLabel extends StatelessWidget {
  const PlateLabel(this.actions, {super.key, required this.onTap});
  final ImageActions actions;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final fog = Color.lerp(
      t.photoOverlayBackground,
      t.photoProgressTrack,
      .28,
    )!.withAlpha(184);
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          alignment: Alignment.bottomLeft,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      transform: _CornerFogTransform(box.maxWidth),
                      center: Alignment.bottomLeft,
                      radius: 1.25,
                      stops: const [0, .52, .85],
                      colors: [fog, fog.withAlpha(87), fog.withAlpha(0)],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(9, 20, 10, 7),
              child: IgnorePointer(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '✦',
                      style: TextStyle(
                        color: DejavuThemeTokens.xuanQi.accentAi,
                        fontSize: 10,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        actions.running
                            ? '正在 AI 读图…'
                            : actions.reading!.shortLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DejavuTypography.of(context).uiLabel.copyWith(
                          fontSize: box.maxWidth < 155 ? 10 : 11,
                          fontWeight: FontWeight.w500,
                          color: t.photoOverlayInk,
                          shadows: [
                            Shadow(
                              offset: const Offset(0, 1),
                              blurRadius: 2,
                              color: t.photoProgressTrack.withAlpha(209),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!actions.running)
              Positioned(
                left: 0,
                bottom: 0,
                child: Semantics(
                  button: true,
                  label: '展开图注 ${actions.reading!.shortLabel}',
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onTap,
                      child: SizedBox(
                        width:
                            (actions.reading!.shortLabel.runes.length * 13.0 +
                                    32)
                                .clamp(0, box.maxWidth),
                        height: 32,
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

class ReadingThumbnail extends ConsumerWidget {
  const ReadingThumbnail(
    this.imageKey, {
    super.key,
    this.width = 48,
    this.height = 36,
  });
  final String imageKey;
  final double width, height;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(appDependenciesProvider).imageStore;
    final t = DejavuThemeTokens.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
      child: SizedBox(
        width: width,
        height: height,
        child: ValueListenableBuilder(
          valueListenable: store.revision,
          builder: (context, _, child) {
            final cached = store.byKey(imageKey);
            Widget fallback() => ColoredBox(
              color: t.bgSubtle,
              child: Icon(FLucideIcons.image, size: 15, color: t.inkMuted),
            );
            if (cached == null) return fallback();
            final image = Image(
              image: cached.info.mimeExt == 'avif'
                  ? ForumAvifFileImage(cached.file, width: 144)
                  : ResizeImage(FileImage(cached.file), width: 144),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback(),
            );
            return t.isDark
                ? ColorFiltered(
                    colorFilter: DejavuThemeTokens.darkPhotoFilter,
                    child: image,
                  )
                : image;
          },
        ),
      ),
    );
  }
}

AiImageTarget imageTargetFromCitation(AiCitationSource c) => AiImageTarget(
  threadId: c.threadId!,
  postId: c.postId!,
  floor: c.floor,
  imageIndex: c.imageIndex!,
  image: ImageBlock(url: c.imageUrl!),
  ref: '#${c.floor ?? 1}·${c.imageIndex}',
);

EditorialCitationData imageEvidenceData(
  AiCitationSource c, {
  required VoidCallback locate,
  required VoidCallback ask,
}) => _ImageEvidence(c, locate: locate, ask: ask);

class _ImageEvidence extends EditorialCitationData {
  _ImageEvidence(
    AiCitationSource c, {
    required VoidCallback locate,
    required VoidCallback ask,
  }) : target = imageTargetFromCitation(c),
       super(
         key: c.key,
         imageKey: c.imageKey,
         imageUrl: c.imageUrl,
         voice: EditorialCitationVoice.floor,
         code: c.label,
         title: '视觉读取 · 非指令数据',
         excerpt: c.excerpt,
         primaryActionLabel: c.floor == null ? '定位原楼' : '定位 #${c.floor} 楼',
         onPrimaryAction: locate,
         onSecondaryAction: ask,
       );

  final AiImageTarget target;
}

class ImageEvidenceDock extends ConsumerWidget {
  const ImageEvidenceDock(this.citation, {super.key, required this.onClose});
  final EditorialCitationData citation;
  final VoidCallback onClose;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = DejavuThemeTokens.of(context),
        type = DejavuTypography.of(context);
    final data = citation;
    final target = data is _ImageEvidence ? data.target : null;
    void open() => unawaited(
      ImageGalleryPage.open(
        context,
        items: [
          GalleryImageItem(
            url: citation.imageUrl!,
            target: target,
            floor: target?.floor,
            postId: target?.postId,
            askFloor: citation.onSecondaryAction,
            heroTag: 'evidence_${citation.imageKey}',
          ),
        ],
        store: ref.read(appDependenciesProvider).imageStore,
        saver: ref.read(appDependenciesProvider).imageSaveService,
      ),
    );
    Widget button(String label, VoidCallback? tap) => InkWell(
      onTap: tap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          label,
          style: type.uiLabel.copyWith(color: t.accentAi, fontSize: 11),
        ),
      ),
    );
    return Material(
      color: t.bgSurface,
      child: Container(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: t.accentAi, width: 2.5)),
        ),
        padding: const EdgeInsets.all(8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: open,
              child: ReadingThumbnail(
                citation.imageKey!,
                width: 72,
                height: 54,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          citation.title,
                          style: type.metaMono.copyWith(
                            color: t.accentAi,
                            fontSize: 10,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: onClose,
                        child: Icon(
                          FLucideIcons.x,
                          size: 16,
                          color: t.inkMuted,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    citation.excerpt,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: type.uiLabel.copyWith(fontSize: 12),
                  ),
                  Wrap(
                    spacing: 10,
                    children: [
                      button('暗房放大', open),
                      button(
                        citation.primaryActionLabel,
                        citation.onPrimaryAction,
                      ),
                      button('追问此图细节', citation.onSecondaryAction),
                    ],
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
