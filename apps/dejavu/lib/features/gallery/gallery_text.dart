part of 'image_gallery_page.dart';

class _TextPanel extends StatefulWidget {
  const _TextPanel({
    required this.state,
    required this.legacy,
    required this.service,
    required this.url,
    required this.store,
    required this.close,
  });
  final OcrState state;
  final String legacy, url;
  final OcrService? service;
  final ForumImageStore? store;
  final VoidCallback close;

  @override
  State<_TextPanel> createState() => _TextPanelState();
}

class _TextPanelState extends State<_TextPanel> {
  bool _showOriginal = false;

  @override
  void didUpdateWidget(_TextPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.document != widget.state.document) {
      _showOriginal = false;
    }
  }

  Future<void> _restore() async {
    final service = widget.service;
    if (service == null) return;
    final current = widget.state.document;
    final confirmed = await showEditorialAdaptiveSheet<bool>(
      context: context,
      builder: (dialog, wide) => EditorialSheetContainer(
        isDialog: wide,
        title: '恢复端侧识别原文？',
        subtitle: '这张图片的 AI 校对将被移除，图注保持不变。',
        child: Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            EditorialButton(
              label: '取消',
              variant: EditorialButtonVariant.ghost,
              onPressed: () => Navigator.pop(dialog),
            ),
            EditorialButton(
              label: '确认恢复',
              onPressed: () => Navigator.pop(dialog, true),
            ),
          ],
        ),
      ),
    );
    if (!mounted ||
        confirmed != true ||
        widget.state.document != current ||
        widget.service != service) {
      return;
    }
    await service.restore(widget.url);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final state = widget.state;
    final doc = state.document;
    final corrected = doc?.corrected ?? false;
    final showAi = corrected && !_showOriginal;
    final local = doc != null && doc.lines.isNotEmpty;
    final text = local
        ? showAi
              ? doc.text
              : doc.originalText
        : widget.legacy;
    final source = local
        ? showAi
              ? 'AI 校对'
              : '端侧识别'
        : text.isEmpty
        ? '图片文字'
        : 'AI 摘录';
    final original = widget.store?.cached(widget.url);
    final hint = state.progress != null
        ? '正在识别文字 · ${imagePercent(state.progress)}'
        : state.error ??
              (doc != null
                  ? doc.lines.isEmpty
                        ? '未识别到文字'
                        : '长按图片可直接选字'
                  : text.isEmpty
                  ? '原图就绪后自动识别'
                  : null);

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .35,
        maxWidth: 680,
      ),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: tokens.borderStrong),
        borderRadius: BorderRadius.circular(8),
        color: tokens.bgSurface,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  source,
                  style: type.metaMono.copyWith(
                    color: showAi || !local && text.isNotEmpty
                        ? tokens.accentAi
                        : tokens.accentPrimary,
                  ),
                ),
                if (corrected)
                  _GalleryPill(
                    label: _showOriginal ? '看校对' : '看原文',
                    onTap: () => setState(() => _showOriginal = !_showOriginal),
                  ),
                if (corrected && _showOriginal && widget.service != null)
                  _GalleryPill(label: '恢复原文', onTap: _restore),
                if (text.isNotEmpty)
                  _CopyPill(
                    key: ValueKey(text),
                    label: '复制全文',
                    text: () => text,
                  ),
                if (state.error != null &&
                    original != null &&
                    widget.service != null)
                  _GalleryPill(
                    label: '重试',
                    onTap: () => unawaited(
                      widget.service!.recognize(
                        widget.url,
                        original,
                        force: true,
                      ),
                    ),
                  ),
                _GalleryIcon(FLucideIcons.x, '关闭文字', widget.close),
              ],
            ),
            if (hint != null)
              Text(
                hint,
                style: type.metaMono.copyWith(
                  color: state.error == null
                      ? tokens.inkSecondary
                      : tokens.semanticDanger,
                ),
              ),
            if (text.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: SelectableText(
                  text,
                  style: type.uiLabel.copyWith(
                    fontSize: 15,
                    height: 1.72,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Keep feedback on the control so repeated selections aren't covered by a
/// snackbar (the toolbar moves away from the selection as it crosses mid-screen).
class _CopyPill extends StatefulWidget {
  const _CopyPill({super.key, required this.label, required this.text});
  final String label;
  final String Function() text;
  @override
  State<_CopyPill> createState() => _CopyPillState();
}

class _CopyPillState extends State<_CopyPill> {
  Timer? _timer;
  String? _feedback;

  Future<void> copy() async {
    var feedback = '已复制';
    try {
      await Clipboard.setData(ClipboardData(text: widget.text()));
    } on PlatformException {
      feedback = '复制失败';
    }
    if (!mounted) return;
    setState(() => _feedback = feedback);
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 2), () {
      setState(() => _feedback = null);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return _GalleryPill(
      label: _feedback ?? widget.label,
      onTap: copy,
      foreground: tokens.inkOnAccent,
      background: tokens.accentPrimary,
    );
  }
}
