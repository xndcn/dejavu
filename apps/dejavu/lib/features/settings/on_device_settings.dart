import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ocr_service.dart';
import 'ocr_plan.dart';
import 'ocr_status_badge.dart';
import 'on_device_guide_sheet.dart';

/// Shared by the compact settings route and desktop detail column.
class OnDeviceSettingsPanel extends ConsumerWidget {
  const OnDeviceSettingsPanel({super.key, this.modelsKey});
  final Key? modelsKey;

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
        return _OcrSettings(service: service, modelsKey: modelsKey);
      },
    );
  }
}

class _OcrSettings extends StatefulWidget {
  const _OcrSettings({required this.service, this.modelsKey});
  final Key? modelsKey;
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
  bool _modelsExpanded = false;
  bool _sampleExpanded = false;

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

  Future<void> _startPlan(OcrPlan plan, {bool forceReader = false}) async {
    if (_busy) return;
    final gallery = plan.galleryModel;
    final includeTiny =
        plan == OcrPlan.high && (forceReader || service.autoOcr);
    final needTiny = includeTiny && !service.installed(OcrModel.tiny);
    final needGallery = !service.installed(gallery);
    final needAuto = forceReader && plan == OcrPlan.high && !service.autoOcr;
    if (!needGallery && !needTiny && !needAuto) {
      if (!service.enabled || service.selected != gallery) {
        await _change(() => service.activate(gallery));
      }
      return;
    }
    unawaited(service.markGuidePromptSeen());
    await _change(() async {
      if (needAuto) await service.setAutoOcr(true);
      await service.installAndActivate(
        galleryModel: gallery,
        includeReaderTiny: includeTiny,
      );
    });
  }

  Future<void> _toggleMaster(bool on) async {
    if (_busy) return;
    if (!on) {
      await _change(service.disable);
      return;
    }
    final selected = service.selected;
    if (selected != null && service.installed(selected)) {
      await _change(() => service.activate(selected));
      return;
    }
    final installed = OcrModel.values.where(service.installed).firstOrNull;
    if (installed != null) {
      await _change(() => service.activate(installed));
      return;
    }
    unawaited(service.markGuidePromptSeen());
    final action = await showOnDeviceGuideSheet(
      context: context,
      showSettingsLink: false,
    );
    if (!mounted || action == null) return;
    if (action == OnDeviceGuideAction.lite) {
      await _startPlan(OcrPlan.lite, forceReader: true);
    } else if (action == OnDeviceGuideAction.high) {
      await _startPlan(OcrPlan.high, forceReader: true);
    }
  }

  Future<void> _toggleAutoReader(bool on) async {
    if (_busy) return;
    if (!on) {
      await _change(() => service.setAutoOcr(false));
      return;
    }
    if (service.enabled &&
        service.selected == OcrModel.small &&
        !service.installed(OcrModel.tiny)) {
      final confirmed = await showEditorialAdaptiveSheet<bool>(
        context: context,
        builder: (dialog, isDialog) => EditorialSheetContainer(
          isDialog: isDialog,
          title: '开启正文静默识字？',
          subtitle: '正文静默固定使用 6.0 MiB 轻量组件 Tiny，下载后画廊仍保持 Small。',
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
                key: const Key('ocr_confirm_reader_tiny'),
                label: '下载 Tiny · 6.0 MiB',
                icon: FLucideIcons.download,
                variant: EditorialButtonVariant.ai,
                onPressed: () => Navigator.pop(dialog, true),
              ),
            ],
          ),
        ),
      );
      if (mounted && confirmed == true) {
        await _change(() async {
          await service.installReaderModel();
          if (service.installed(OcrModel.tiny) && service.enabled) {
            await service.setAutoOcr(true);
          }
        });
      }
      return;
    }
    await _change(() => service.setAutoOcr(true));
  }

  String _removalImpact(OcrModel model) {
    final other = OcrModel.values
        .where((m) => m != model && service.installed(m))
        .firstOrNull;
    if (service.enabled && service.selected == model) {
      if (other != null) {
        return '移除 ${model.label} 后，画廊将切换至已安装的 ${other.label}。';
      }
      return '移除 ${model.label} 后，图片识字将关闭。';
    }
    if (model == OcrModel.tiny &&
        service.enabled &&
        service.selected == OcrModel.small &&
        service.autoOcr) {
      return '移除 Tiny 后，正文静默识字将暂停，画廊仍保持 Small。';
    }
    return '再次使用此模型需要重新下载。';
  }

  Future<void> _remove(OcrModel model) async {
    final confirmed = await showEditorialAdaptiveSheet<bool>(
      context: context,
      builder: (dialog, isDialog) => EditorialSheetContainer(
        isDialog: isDialog,
        title: '移除 ${model.label} 模型？',
        subtitle: _removalImpact(model),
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
              key: const Key('ocr_confirm_remove'),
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
    setState(() => _sampleExpanded = true);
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
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final secondary = type.uiLabel.copyWith(
      color: tokens.inkSecondary,
      height: 1.6,
    );
    final summary = ocrStatusSummary(service);
    final sampleForced = _test != null || _result != null || _testError != null;
    final sampleExpanded = _sampleExpanded || sampleForced;
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DejavuSurface(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('图片识字', style: type.sectionHeading),
                        const SizedBox(height: 6),
                        OcrStatusBadge(summary: summary),
                        const SizedBox(height: 6),
                        Text(
                          '长按画廊图片选字、全文搜索图中文字；正文静默识字只处理已加载图片。',
                          style: secondary,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Semantics(
                    label: '启用图片识字',
                    child: EditorialSwitch(
                      key: const Key('ocr_master_switch'),
                      value: service.enabled,
                      activeColor: tokens.accentAi,
                      onChanged: _busy
                          ? null
                          : (on) => unawaited(_toggleMaster(on)),
                    ),
                  ),
                ],
              ),
            ),
            if (service.downloading != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: _downloadCard(context),
              ),
            if (service.error case final message?) ...[
              const SizedBox(height: 8),
              Text(
                message,
                style: type.uiLabel.copyWith(color: tokens.semanticDanger),
              ),
            ],
            const SizedBox(height: 22),
            Text('离线识字方案', style: type.microCaps),
            const SizedBox(height: 8),
            _planCards(context),
            const SizedBox(height: 20),
            _autoReaderCard(context, secondary),
            const SizedBox(height: 18),
            _CollapsibleSection(
              headerKey: const Key('ocr_models_toggle'),
              title: '模型包明细与存储管理',
              subtitle: _modelsSubtitle(),
              expanded: _modelsExpanded,
              onToggle: () =>
                  setState(() => _modelsExpanded = !_modelsExpanded),
              child: _modelsBody(context),
            ),
            const SizedBox(height: 10),
            _CollapsibleSection(
              headerKey: const Key('ocr_sample_toggle'),
              title: '样图试跑与自检',
              subtitle: _sampleSubtitle(),
              expanded: sampleExpanded,
              onToggle: () {
                if (sampleForced) return;
                setState(() => _sampleExpanded = !_sampleExpanded);
              },
              child: _sampleBody(context, secondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _downloadCard(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final model = service.downloading;
    final queue = service.downloadingModels;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return DejavuSurface(
      key: const Key('ocr_download_progress'),
      borderColor: tokens.accentAiBorder,
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: service.progress),
        duration: reduce ? Duration.zero : const Duration(milliseconds: 240),
        curve: DejavuMotion.standardCurve,
        builder: (context, animated, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '正在下载 ${model?.label ?? ''} · ${(animated * 100).floor()}%',
                    style: type.uiLabel.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 8),
                EditorialButton(
                  key: const Key('ocr_cancel_download'),
                  label: '取消',
                  variant: EditorialButtonVariant.subtle,
                  compact: true,
                  onPressed: service.cancelDownload,
                ),
              ],
            ),
            if (queue.length > 1) ...[
              const SizedBox(height: 4),
              Text(
                '队列：${queue.map((m) => m.label).join(' → ')}',
                style: type.metaMono.copyWith(fontSize: 11),
              ),
            ],
            const SizedBox(height: 8),
            EditorialAiHairline(
              phase: EditorialAiProgressPhase.tooling,
              determinateProgress: animated,
            ),
            const SizedBox(height: 6),
            Text(
              '从 Hugging Face 下载，连接失败时自动切换魔搭社区。',
              style: type.uiLabel.copyWith(
                fontSize: 11,
                color: tokens.inkMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _planCards(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14.0;
        final stack = constraints.maxWidth < 240 * scale;
        if (stack) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _planCard(context, OcrPlan.lite, fillHeight: false),
              const SizedBox(height: 10),
              _planCard(context, OcrPlan.high, fillHeight: false),
            ],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _planCard(context, OcrPlan.lite, fillHeight: true),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _planCard(context, OcrPlan.high, fillHeight: true),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _planCard(
    BuildContext context,
    OcrPlan plan, {
    required bool fillHeight,
  }) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final active = service.enabled && service.selected == plan.galleryModel;
    final auto = service.autoOcr;
    final installedTiny = service.installed(OcrModel.tiny);
    final required = plan == OcrPlan.lite
        ? <OcrModel>[OcrModel.tiny]
        : <OcrModel>[OcrModel.small, if (auto) OcrModel.tiny];
    final missing = required.where((m) => !service.installed(m)).toList();
    final String badge;
    final OcrStatusTone badgeTone;
    if (active && plan == OcrPlan.high && auto && !installedTiny) {
      badge = '待补 6.0M';
      badgeTone = OcrStatusTone.warning;
    } else if (active) {
      badge = '当前使用';
      badgeTone = OcrStatusTone.ai;
    } else if (plan == OcrPlan.high) {
      badge = '推荐起步';
      badgeTone = OcrStatusTone.muted;
    } else {
      badge = '轻量省空间';
      badgeTone = OcrStatusTone.muted;
    }
    final readiness = missing.isNotEmpty
        ? '还需下载 ${formatOcrCompactSize(missing)}'
        : plan == OcrPlan.lite
        ? 'Tiny 已就绪'
        : auto
        ? 'Small + Tiny 已就绪'
        : 'Small 已就绪';
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: Key('ocr_plan_${plan.name}'),
        onTap: _busy ? null : () => unawaited(_startPlan(plan)),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          decoration: BoxDecoration(
            color: active ? null : tokens.bgSurface,
            gradient: active
                ? LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [tokens.accentAiSoft, tokens.bgSurface],
                  )
                : null,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
            border: Border.all(
              color: active ? tokens.accentAi : tokens.borderSubtle,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text(plan.title, style: type.feedTitle)),
                  const SizedBox(width: 6),
                  OcrStatusBadge(
                    key: const Key('ocr_plan_badge'),
                    summary: OcrStatusSummary(badge, badgeTone),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${plan.sizeLabel(autoOcr: auto)} · ${plan.engineLine(autoOcr: auto)}',
                style: type.metaMono.copyWith(
                  fontSize: 10,
                  color: tokens.inkSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                plan.summary,
                style: type.uiLabel.copyWith(
                  fontSize: 12.5,
                  color: tokens.inkSecondary,
                  height: 1.5,
                ),
              ),
              if (fillHeight) const Spacer() else const SizedBox(height: 8),
              Text(
                readiness,
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: tokens.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _autoReaderCard(BuildContext context, TextStyle secondary) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final missingTiny =
        service.enabled &&
        service.selected == OcrModel.small &&
        service.autoOcr &&
        !service.installed(OcrModel.tiny);
    return DejavuSurface(
      key: const Key('ocr_auto_reader_card'),
      borderColor: missingTiny ? tokens.semanticWarningBorder : null,
      color: missingTiny
          ? Color.alphaBlend(tokens.semanticWarningSoft, tokens.bgSurface)
          : null,
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('看帖时静默识字（搜图内文字）', style: type.feedTitle),
                    if (missingTiny)
                      const OcrStatusBadge(
                        key: Key('ocr_reader_missing_badge'),
                        summary: OcrStatusSummary(
                          '需补充 Tiny',
                          OcrStatusTone.warning,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Semantics(
                label: '看帖时静默识字',
                child: EditorialSwitch(
                  key: const Key('ocr_auto_reader_switch'),
                  value: service.autoOcr,
                  activeColor: tokens.accentAi,
                  onChanged: _busy
                      ? null
                      : (on) => unawaited(_toggleAutoReader(on)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text('只识别已加载的正文图片，绝不偷跑原图流量；关闭保留已识别文字，画廊识字不受影响。', style: secondary),
          if (!service.enabled && service.autoOcr) ...[
            const SizedBox(height: 6),
            Text('启用图片识字并安装 Tiny 后生效。', style: secondary),
          ],
          if (missingTiny) ...[
            const SizedBox(height: 8),
            Text(
              '正文静默固定使用 6.0 MiB 轻量组件 Tiny；补齐后画廊仍保持 Small。',
              style: secondary,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: EditorialButton(
                key: const Key('ocr_install_reader'),
                label: '一键补齐 · 6.0 MiB',
                icon: FLucideIcons.download,
                variant: EditorialButtonVariant.subtle,
                onPressed: _busy
                    ? null
                    : () => _change(service.installReaderModel),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _modelsSubtitle() {
    final installed = OcrModel.values.where(service.installed).toList();
    final names = installed.isEmpty
        ? '未安装'
        : installed.map((m) => m.label).join(' + ');
    return 'PP-OCRv6 · 已占用 ${formatOcrInstalledSize(installed)} · $names';
  }

  String _sampleSubtitle() {
    if (!service.enabled) return '启用图片识字后可离线试跑';
    final label = service.selected?.label ?? 'Tiny';
    return '使用当前画廊引擎（$label）离线验证';
  }

  Widget _modelsBody(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final model in OcrModel.values) ...[
          if (model != OcrModel.values.first)
            Divider(color: tokens.borderSubtle, height: 1),
          _modelRow(context, model),
        ],
        const SizedBox(height: 8),
        Text(
          '从 Hugging Face 下载模型，连接失败时尝试魔搭社区。关闭识别会保留已下载的模型。',
          style: type.uiLabel.copyWith(color: tokens.inkSecondary, height: 1.6),
        ),
        const SizedBox(height: 4),
        Text(
          '使用 AI 读图时，所选 AI 服务可能收到图中文字和局部原图。',
          style: type.uiLabel.copyWith(color: tokens.inkSecondary, height: 1.6),
        ),
      ],
    );
  }

  Widget _modelRow(BuildContext context, OcrModel model) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final active = service.enabled && service.selected == model;
    final installed = service.installed(model);
    final downloading = !installed && service.downloading == model;
    final size = formatOcrModelSize(model);
    final description = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${model.label} · ${model == OcrModel.tiny ? '轻快' : '精准'}',
              style: type.feedTitle,
            ),
            Text(size, style: type.metaMono),
            if (active)
              Text(
                '画廊使用中',
                style: type.uiLabel.copyWith(color: tokens.accentAi),
              ),
            if (model == OcrModel.tiny && service.readerEnabled)
              Text(
                '正文使用中',
                style: type.uiLabel.copyWith(color: tokens.accentAi),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          model == OcrModel.tiny
              ? '占用空间少，适合日常截图；同时供正文静默识字使用。'
              : '字库更大，适合密集排版和生僻字。',
          style: type.uiLabel.copyWith(color: tokens.inkSecondary),
        ),
      ],
    );
    final controls = Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (downloading)
          Text('正在下载', style: type.uiLabel.copyWith(color: tokens.accentAi))
        else if (!installed)
          EditorialButton(
            key: Key('ocr_activate_${model.name}'),
            label: '下载',
            icon: FLucideIcons.download,
            variant: EditorialButtonVariant.subtle,
            onPressed: _busy
                ? null
                : () => _change(() => service.installModel(model)),
          ),
        if (installed)
          IconButton(
            key: Key('ocr_remove_${model.name}'),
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
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth <
              MediaQuery.textScalerOf(context).scale(14) * 16) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                description,
                const SizedBox(height: 8),
                Align(alignment: Alignment.centerRight, child: controls),
              ],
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
    );
  }

  Widget _sampleBody(BuildContext context, TextStyle secondary) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final enabled = service.enabled;
    final selected = service.selected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            if (!enabled)
              Text('启用图片识字后可离线试跑。', style: secondary)
            else
              const SizedBox.shrink(),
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
        if (_test != null) ...[
          const SizedBox(height: 8),
          EditorialAiHairline(
            phase: EditorialAiProgressPhase.tooling,
            determinateProgress: _progress,
          ),
          const SizedBox(height: 6),
          Text('正在识别 · ${(_progress * 100).floor()}%', style: type.metaMono),
        ],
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
    );
  }
}

class _CollapsibleSection extends StatelessWidget {
  const _CollapsibleSection({
    required this.headerKey,
    required this.title,
    required this.subtitle,
    required this.expanded,
    required this.onToggle,
    required this.child,
  });

  final Key headerKey;
  final String title;
  final String subtitle;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return DejavuSurface(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: headerKey,
            onTap: onToggle,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: type.feedTitle),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    expanded
                        ? FLucideIcons.chevronUp
                        : FLucideIcons.chevronDown,
                    size: 16,
                    color: tokens.inkMuted,
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            Divider(color: tokens.borderSubtle, height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
              child: child,
            ),
          ],
        ],
      ),
    );
  }
}
