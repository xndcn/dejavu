part of 'image_gallery_page.dart';

class _GalleryFade extends StatelessWidget {
  const _GalleryFade({required this.show, required this.child});
  final bool show;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !show,
    child: ExcludeSemantics(
      excluding: !show,
      child: AnimatedOpacity(
        duration: imageTransitionDuration(context),
        opacity: show ? 1 : 0,
        child: child,
      ),
    ),
  );
}

class _GalleryGradient extends StatelessWidget {
  const _GalleryGradient({required this.child, this.top = false});
  final bool top;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = DejavuThemeTokens.of(context).bgCanvas;
    // The fade must finish before the first label. A percentage of the
    // whole bar also fades the metadata when actions wrap or a filmstrip opens.
    const fadeHeight = 16.0;
    final shade = dark.withValues(alpha: .93);
    final fade = SizedBox(
      height: fadeHeight,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: top ? Alignment.topCenter : Alignment.bottomCenter,
            end: top ? Alignment.bottomCenter : Alignment.topCenter,
            colors: [shade, dark.withValues(alpha: 0)],
          ),
        ),
      ),
    );
    return Stack(
      children: [
        Positioned.fill(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!top) fade,
              Expanded(child: ColoredBox(color: shade)),
              if (top) fade,
            ],
          ),
        ),
        SafeArea(
          top: top,
          bottom: !top,
          minimum: EdgeInsets.fromLTRB(
            12,
            top ? 4 : fadeHeight,
            12,
            top ? fadeHeight : 8,
          ),
          child: child,
        ),
      ],
    );
  }
}

class _GalleryIcon extends StatelessWidget {
  const _GalleryIcon(this.icon, this.label, this.onPressed);

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    onPressed: onPressed,
    constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
    padding: const EdgeInsets.all(8),
    visualDensity: VisualDensity.compact,
    color: DejavuThemeTokens.of(context).inkPrimary,
    icon: Icon(icon, size: 17),
  );
}

class _GalleryControls extends StatelessWidget {
  final List<Widget> buttons;
  const _GalleryControls({
    required this.buttons,
    required this.transfer,
    required this.ocrProgress,
    required this.dimensions,
    required this.scale,
    required this.desktop,
    required this.saving,
    required this.saved,
    required this.onSave,
    required this.resetZoom,
    required this.fitWidth,
    required this.openBrowser,
  });

  final ImageTransfer transfer;
  final double? ocrProgress;
  final ImageDimensions? dimensions;
  final double scale;
  final bool desktop, saving, saved;
  final VoidCallback onSave, resetZoom, fitWidth, openBrowser;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final file = transfer.image;
    final bytes =
        file?.bytes ??
        transfer.totalBytes ??
        (transfer.receivedBytes > 0 ? transfer.receivedBytes : null);
    final scanning = file != null && ocrProgress != null;
    final fraction = scanning ? ocrProgress : transfer.fraction;
    final percent = imagePercent(fraction);
    final zoomed = (scale - 1).abs() > .02;
    final failed = transfer.phase == ImageTransferPhase.failed;
    final viewport = MediaQuery.sizeOf(context);
    final fitScale = dimensions == null
        ? 1.0
        : math.max(
            1.0,
            viewport.width *
                dimensions!.height /
                (viewport.height * dimensions!.width),
          );
    final canFit =
        (fitScale - scale).abs() > .02 && (zoomed || fitScale > 1.05);
    final metadata = [
      if (scanning)
        '识别文字 $percent'
      else if (file != null)
        '原图就绪'
      else if (failed)
        '原图加载失败'
      else if (percent != null)
        '原图 $percent'
      else if (transfer.phase == ImageTransferPhase.queued)
        '原图等待下载'
      else
        '原图加载中',
      if (dimensions case final dims?) '${dims.width}×${dims.height}',
      if (file != null) file.info.mimeExt.toUpperCase(),
      if (bytes != null) _displayImageBytes(bytes),
    ].join(' · ');

    final stats = Row(
      children: [
        if (failed)
          Icon(FLucideIcons.imageOff, size: 18, color: tokens.inkSecondary)
        else
          ImageProgress(
            key: const Key('gallery_progress_ring'),
            ring: true,
            fraction: fraction,
            complete: file != null && !scanning,
            animating: scanning || transfer.phase == ImageTransferPhase.loading,
          ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            metadata,
            style: type.metaMono.copyWith(color: tokens.inkPrimary),
          ),
        ),
      ],
    );
    final actions = Wrap(
      spacing: 6,
      runSpacing: 4,
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ...buttons,
        _GalleryPill(
          label: '${(scale * 100).round()}%',
          tooltip: '还原 100% (0)',
          foreground: zoomed ? tokens.accentPrimary : tokens.inkPrimary,
          onTap: resetZoom,
        ),
        if (canFit) _GalleryPill(label: '适应宽', onTap: fitWidth),
        _GalleryPill(
          key: const Key('gallery_save_original'),
          label: saved
              ? '已保存 ✓'
              : saving
              ? percent == null || file != null
                    ? '保存中'
                    : '等待 $percent'
              : desktop
              ? '下载原图 (S)'
              : '下载原图',
          foreground: saved ? tokens.semanticPositive : tokens.inkOnAccent,
          background: saved ? tokens.bgSubtle : tokens.accentPrimary,
          onTap: saving || saved ? null : onSave,
        ),
        _GalleryIcon(FLucideIcons.externalLink, '在浏览器中打开原图', openBrowser),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth <
            MediaQuery.textScalerOf(
              context,
            ).scale(buttons.isEmpty ? 610 : 880)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [stats, actions],
          );
        }
        return Row(
          children: [
            Expanded(child: stats),
            const SizedBox(width: 12),
            Flexible(flex: 2, child: actions),
          ],
        );
      },
    );
  }
}

String _displayImageBytes(int bytes) {
  if (bytes < 1024) return '$bytes\u00a0B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)}\u00a0KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}\u00a0MB';
}

class _GalleryPill extends StatelessWidget {
  const _GalleryPill({
    required this.label,
    required this.onTap,
    super.key,
    this.tooltip,
    this.foreground,
    this.background,
  });

  final String label;
  final VoidCallback? onTap;
  final String? tooltip;
  final Color? foreground, background;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final radius = BorderRadius.circular(DejavuThemeTokens.rPill);
    final content = Material(
      color: background ?? tokens.bgSubtle,
      shape: RoundedRectangleBorder(
        side: BorderSide(
          color: foreground == tokens.accentAi
              ? tokens.accentAiBorder
              : background ?? tokens.borderStrong,
        ),
        borderRadius: radius,
      ),
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          child: Text(
            label,
            style: type.metaMono.copyWith(
              color: foreground ?? tokens.inkPrimary,
              fontSize: 11,
            ),
          ),
        ),
      ),
    );
    return tooltip == null
        ? content
        : Tooltip(message: tooltip!, child: content);
  }
}

class _Filmstrip extends StatefulWidget {
  const _Filmstrip({
    required this.items,
    required this.selected,
    required this.store,
    required this.onSelected,
  });

  final List<GalleryImageItem> items;
  final int selected;
  final ForumImageStore? store;
  final ValueChanged<int> onSelected;

  @override
  State<_Filmstrip> createState() => _FilmstripState();
}

class _FilmstripState extends State<_Filmstrip> {
  static const _pitch = 56.0;
  final _scroll = ScrollController();
  double _width = 0;

  void _recenter() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final offset = (widget.selected * _pitch - (_width - _pitch) / 2).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      if ((_scroll.offset - offset).abs() < .5) return;
      final duration = imageTransitionDuration(context);
      if (duration == Duration.zero) {
        _scroll.jumpTo(offset);
      } else {
        unawaited(
          _scroll.animateTo(
            offset,
            duration: duration,
            curve: Curves.easeOutCubic,
          ),
        );
      }
    });
  }

  @override
  void didUpdateWidget(_Filmstrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected) _recenter();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = math.min(
        constraints.maxWidth,
        widget.items.length * _pitch,
      );
      if (_width != width) {
        _width = width;
        _recenter();
      }
      return Center(
        child: SizedBox(
          key: const Key('gallery_filmstrip'),
          height: 38,
          width: width,
          child: ListView.builder(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            itemExtent: _pitch,
            itemCount: widget.items.length,
            itemBuilder: (context, i) => _FilmFrame(
              key: ValueKey(i),
              item: widget.items[i],
              store: widget.store,
              selected: i == widget.selected,
              label: '图 ${i + 1}',
              onTap: () => widget.onSelected(i),
            ),
          ),
        ),
      );
    },
  );
}

class _FilmFrame extends StatefulWidget {
  const _FilmFrame({
    required super.key,
    required this.item,
    required this.store,
    required this.selected,
    required this.label,
    required this.onTap,
  });

  final GalleryImageItem item;
  final ForumImageStore? store;
  final bool selected;
  final String label;
  final VoidCallback onTap;

  @override
  State<_FilmFrame> createState() => _FilmFrameState();
}

class _FilmFrameState extends State<_FilmFrame> {
  ValueListenable<ImageTransfer>? _full, _thumb;

  @override
  void initState() {
    super.initState();
    final store = widget.store;
    if (store == null) return;
    final source = widget.item.source;
    _full = store.watch(source.fullUrl)..addListener(_update);
    final thumb = store.thumbnailUrl(source);
    if (thumb != null) {
      _thumb = store.watch(thumb)..addListener(_update);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(
            store.ensureThumbnail(source, priority: ImagePriority.background),
          );
        }
      });
    }
  }

  void _update() => setState(() {});

  @override
  void dispose() {
    _full?.removeListener(_update);
    _thumb?.removeListener(_update);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final transfer = _full?.value;
    final original = transfer?.image;
    final file = original ?? _thumb?.value.image;
    final status = original != null
        ? tokens.semanticPositive
        : transfer?.pending == true
        ? tokens.accentPrimary
        : null;
    return Semantics(
      selected: widget.selected,
      button: true,
      label: widget.label,
      child: InkWell(
        onTap: widget.onTap,
        child: Center(
          child: AnimatedScale(
            duration: imageTransitionDuration(context),
            scale: widget.selected ? 1.055 : 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              child: SizedBox(
                width: 48,
                height: 32,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: tokens.bgSubtle),
                    if (file != null)
                      Image(
                        image: widget.store!.provider(
                          file,
                          width: 96,
                          height: 96,
                        ),
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      )
                    else
                      Icon(
                        FLucideIcons.image,
                        size: 14,
                        color: tokens.inkMuted,
                      ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: widget.selected
                              ? tokens.accentPrimary
                              : tokens.borderStrong,
                        ),
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rXs,
                        ),
                      ),
                    ),
                    if (status != null)
                      Positioned(
                        bottom: 3,
                        right: 3,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: status,
                            border: Border.all(color: tokens.bgCanvas),
                          ),
                          child: const SizedBox.square(dimension: 6),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
