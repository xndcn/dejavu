import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ocr_service.dart';

/// Shared by the compact settings route and desktop detail column.
class OnDeviceSettingsPanel extends ConsumerWidget {
  const OnDeviceSettingsPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(ocrServiceProvider);
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        if (!service.ready) {
          return const EditorialAiHairline(
            phase: EditorialAiProgressPhase.tooling,
          );
        }
        return _OcrSettings(service: service);
      },
    );
  }
}

class _OcrSettings extends StatefulWidget {
  const _OcrSettings({required this.service});

  final OcrService service;

  @override
  State<_OcrSettings> createState() => _OcrSettingsState();
}

class _OcrSettingsState extends State<_OcrSettings> {
  static const _sample = 'assets/images/ocr_sample.png';
  final _output = GlobalKey();
  LlmCancelToken? _test;
  OcrModel? _testModel;
  double _progress = 0;
  int _elapsed = 0;
  String? _result;
  String? _testError;
  bool _changing = false;

  OcrService get service => widget.service;
  bool get _busy => _changing || service.downloading != null || _test != null;

  @override
  void didUpdateWidget(_OcrSettings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != service ||
        !service.enabled ||
        _testModel != service.selected) {
      _test?.cancel();
      _test = null;
      _testModel = null;
      _result = _testError = null;
    }
  }

  @override
  void dispose() {
    _test?.cancel();
    super.dispose();
  }

  Future<void> _change(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _changing = true;
      _testError = null;
    });
    try {
      await action();
    } finally {
      if (mounted) setState(() => _changing = false);
    }
  }

  Future<void> _remove(OcrModel model) async {
    final confirmed = await showEditorialAdaptiveSheet<bool>(
      context: context,
      builder: (dialog, isDialog) => EditorialSheetContainer(
        isDialog: isDialog,
        title: '移除 ${model.label} 模型？',
        subtitle: service.enabled && model == service.selected
            ? '移除后会关闭本机文字识别。再次使用需要重新下载。'
            : model == OcrModel.tiny && service.readerEnabled
            ? '移除后正文自动 OCR 将暂停，画廊仍使用 Small。'
            : '再次使用此模型需要重新下载。',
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
              label: '移除模型',
              onPressed: () => Navigator.pop(dialog, true),
            ),
          ],
        ),
      ),
    );
    if (mounted && confirmed == true) {
      await _change(() => service.remove(model));
    }
  }

  Future<void> _recognize() async {
    if (_busy || !service.enabled) return;
    final scroll = Scrollable.maybeOf(context)?.position;
    final start = scroll?.pixels;
    final token = LlmCancelToken();
    setState(() {
      _test = token;
      _testModel = service.selected;
      _progress = 0;
      _testError = null;
    });
    try {
      final data = await rootBundle.load(_sample);
      token.check();
      final clock = Stopwatch()..start();
      final result = await service.test(
        Uint8List.sublistView(data),
        cancelToken: token,
        onProgress: (fraction) {
          if (mounted && _test == token && !token.isCancelled) {
            setState(() => _progress = fraction);
          }
        },
      );
      clock.stop();
      token.check();
      if (mounted) {
        setState(() {
          _result = result.text;
          _elapsed = clock.elapsedMilliseconds;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final target = _output.currentContext;
          if (target == null || scroll?.pixels != start) return;
          unawaited(
            Scrollable.ensureVisible(
              target,
              alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
              duration: MediaQuery.disableAnimationsOf(target)
                  ? Duration.zero
                  : DejavuMotion.standard(target),
            ),
          );
        });
      }
    } on LlmCancelledException {
      // Keep the last successful result.
    } catch (_) {
      if (mounted && !token.isCancelled) {
        setState(() => _testError = '识别失败，请重试。若仍失败，请重新下载模型。');
      }
    } finally {
      if (mounted && _test == token) setState(() => _test = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = DejavuTypography.of(context);
    final tokens = DejavuThemeTokens.of(context);
    final selected = service.selected;
    final enabled = service.enabled;
    final secondary = type.uiLabel.copyWith(
      color: tokens.inkSecondary,
      height: 1.6,
    );
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('本机文字识别', style: type.sectionHeading)),
                const SizedBox(width: 10),
                if (selected != null && service.installed(selected))
                  Semantics(
                    label: '启用本机文字识别',
                    child: EditorialSwitch(
                      key: const Key('ocr_enabled_switch'),
                      value: enabled,
                      activeColor: tokens.accentAi,
                      onChanged: _busy
                          ? null
                          : (on) => unawaited(
                              _change(
                                on
                                    ? () => service.activate(selected)
                                    : service.disable,
                              ),
                            ),
                    ),
                  )
                else
                  Text('未启用', style: type.metaMono),
              ],
            ),
            const SizedBox(height: 8),
            Text('画廊用所选模型识别原图，更新本机搜索结果。长按图片选字，或点「文字」查看全文。', style: secondary),
            const SizedBox(height: 8),
            Text(
              '离线识别无需配置 AI。使用 AI 读图时，所选 AI 服务可能收到图中文字和局部原图。',
              style: secondary,
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(child: Text('正文自动 OCR', style: type.feedTitle)),
                const SizedBox(width: 10),
                Semantics(
                  label: '正文自动 OCR',
                  child: EditorialSwitch(
                    key: const Key('ocr_auto_reader_switch'),
                    value: service.autoOcr,
                    activeColor: tokens.accentAi,
                    onChanged: _busy
                        ? null
                        : (on) =>
                              unawaited(_change(() => service.setAutoOcr(on))),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '用 Tiny 识别正文图片，方便搜索图中文字。已加载原图就识别原图，否则识别缩略图，不额外下载图片。',
              style: secondary,
            ),
            if (service.autoOcr && !enabled)
              Text('启用本机文字识别并安装 Tiny 后生效。', style: secondary)
            else if (service.autoOcr && !service.installed(OcrModel.tiny)) ...[
              Text('正文识别已暂停。下载 Tiny 后，画廊仍使用 Small。', style: secondary),
              if (service.downloading != OcrModel.tiny)
                Align(
                  alignment: Alignment.centerLeft,
                  child: EditorialButton(
                    key: const Key('ocr_install_reader'),
                    label:
                        '下载 Tiny · ${(OcrModel.tiny.bytes / (1024 * 1024)).toStringAsFixed(1)} MiB',
                    icon: FLucideIcons.download,
                    variant: EditorialButtonVariant.subtle,
                    onPressed: _busy
                        ? null
                        : () => _change(service.installReaderModel),
                  ),
                ),
            ] else if (!service.autoOcr)
              Text('保留已识别的文字，画廊仍按本机文字识别设置运行。', style: secondary),
            const SizedBox(height: 20),
            Text('画廊与 AI 读图 · PP-OCRv6', style: type.microCaps),
            const SizedBox(height: 8),
            DejavuSurface(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final model in OcrModel.values) ...[
                    if (model != OcrModel.values.first)
                      Divider(color: tokens.borderSubtle, height: 1),
                    _modelRow(context, model),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '从 Hugging Face 下载模型，连接失败时尝试魔搭社区。关闭识别会保留已下载的模型。',
              style: secondary,
            ),
            if (service.error case final message?) ...[
              const SizedBox(height: 6),
              Text(
                message,
                style: type.uiLabel.copyWith(color: tokens.semanticDanger),
              ),
            ],
            const SizedBox(height: 24),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text('内置测试图', style: type.sectionHeading),
                if (_test case final token?)
                  EditorialButton(
                    label: '取消测试',
                    onPressed: () {
                      token.cancel();
                      // A queued test may still be waiting for a gallery scan.
                      setState(() => _test = null);
                    },
                    variant: EditorialButtonVariant.subtle,
                  )
                else
                  EditorialButton(
                    key: const Key('ocr_test_sample'),
                    label: _result == null ? '测试识别' : '重新测试',
                    icon: FLucideIcons.scanText,
                    variant: EditorialButtonVariant.ai,
                    onPressed: enabled && !_busy ? _recognize : null,
                  ),
              ],
            ),
            if (_test != null) _progressLine(context, '正在识别', _progress),
            const SizedBox(height: 10),
            DejavuSurface(
              borderRadius: DejavuThemeTokens.rSm,
              padding: const EdgeInsets.all(1),
              child: AspectRatio(
                aspectRatio: 1120 / 508,
                child: Image.asset(
                  _sample,
                  semanticLabel: '城市阅读周刊的夜读活动通知，含中文、英文、时间和数字',
                  fit: BoxFit.contain,
                ),
              ),
            ),
            if (!enabled) ...[
              const SizedBox(height: 8),
              Text('启用任一模型后即可测试。', style: secondary),
            ],
            if (_testError case final message?) ...[
              const SizedBox(height: 10),
              Text(
                message,
                style: type.uiLabel.copyWith(color: tokens.semanticDanger),
              ),
            ],
            if (_result case final result?) ...[
              const SizedBox(height: 12),
              Text(
                '识别结果 · ${selected?.label} · $_elapsed ms',
                style: type.metaMono,
              ),
              const SizedBox(height: 6),
              SelectableText(
                result.isEmpty ? '未识别到文字' : result,
                key: _output,
                style: type.readingBody,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _modelRow(BuildContext context, OcrModel model) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final active = service.enabled && service.selected == model;
    final installed = service.installed(model);
    final downloading = !installed && service.downloading == model;
    final size = (model.bytes / (1024 * 1024)).toStringAsFixed(1);
    final description = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(model.label, style: type.feedTitle),
            Text('$size MiB', style: type.metaMono),
            if (model == OcrModel.tiny && service.readerEnabled && !active)
              Text(
                '正文使用中',
                style: type.uiLabel.copyWith(color: tokens.accentAi),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          model == OcrModel.tiny ? '占用空间少，适合日常截图' : '字库更大，适合密集排版和生僻字',
          style: type.uiLabel.copyWith(color: tokens.inkSecondary),
        ),
      ],
    );
    final controls = Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (downloading)
          EditorialButton(
            label: '取消下载',
            variant: EditorialButtonVariant.subtle,
            onPressed: service.cancelDownload,
          )
        else if (active)
          Text('画廊使用中', style: type.uiLabel.copyWith(color: tokens.accentAi))
        else
          EditorialButton(
            key: Key('ocr_activate_${model.name}'),
            label: service.enabled
                ? (installed ? '用于画廊' : '下载并切换')
                : (installed ? '启用' : '下载并启用'),
            icon: installed ? FLucideIcons.check : FLucideIcons.download,
            variant: EditorialButtonVariant.subtle,
            onPressed: _busy
                ? null
                : () => _change(() => service.activate(model)),
          ),
        if (installed)
          IconButton(
            tooltip: '移除 ${model.label} 模型',
            onPressed: _busy ? null : () => _remove(model),
            icon: Icon(
              FLucideIcons.trash2,
              size: 16,
              color: tokens.inkSecondary,
            ),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth <
                  MediaQuery.textScalerOf(context).scale(14) * 25) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [description, const SizedBox(height: 8), controls],
                );
              }
              return Row(
                children: [
                  Expanded(child: description),
                  const SizedBox(width: 12),
                  controls,
                ],
              );
            },
          ),
          if (downloading) _progressLine(context, '正在下载', service.progress),
        ],
      ),
    );
  }

  Widget _progressLine(BuildContext context, String action, double fraction) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        EditorialAiHairline(
          phase: EditorialAiProgressPhase.tooling,
          determinateProgress: fraction,
        ),
        const SizedBox(height: 6),
        Text(
          '$action · ${(fraction * 100).floor()}%',
          style: DejavuTypography.of(context).metaMono,
        ),
      ],
    );
  }
}
