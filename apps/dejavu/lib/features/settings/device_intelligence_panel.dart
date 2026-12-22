import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ocr_service.dart';
import 'ocr_plan.dart';
import 'ocr_status_badge.dart';
import 'on_device_guide_sheet.dart';
import 'on_device_settings.dart';

enum DevicePage { hub, ocr }

class _DevicePageNotifier extends Notifier<DevicePage> {
  @override
  DevicePage build() => DevicePage.hub;
  void set(DevicePage value) => state = value;
}

final devicePageProvider = NotifierProvider<_DevicePageNotifier, DevicePage>(
  _DevicePageNotifier.new,
  name: 'devicePageProvider',
);

// Both PopScopes on the workspace route receive the same back event.
class DeviceNavigation {
  VoidCallback? back;
  VoidCallback? openOcr;
}

final deviceNavigationProvider = Provider((ref) => DeviceNavigation());

class DeviceIntelligencePanel extends ConsumerStatefulWidget {
  const DeviceIntelligencePanel({
    super.key,
    this.hudHandlesBack = false,
    this.showBreadcrumb = true,
    this.showHubHeader = true,
  });
  final bool hudHandlesBack;
  final bool showBreadcrumb;
  final bool showHubHeader;

  @override
  ConsumerState<DeviceIntelligencePanel> createState() =>
      _DeviceIntelligencePanelState();
}

class _DeviceIntelligencePanelState
    extends ConsumerState<DeviceIntelligencePanel> {
  final _models = GlobalKey();
  late final _navigation = ref.read(deviceNavigationProvider);
  bool _changing = false;

  @override
  void dispose() {
    if (_navigation.back == _back) _navigation.back = null;
    if (_navigation.openOcr == _openOcr) _navigation.openOcr = null;
    super.dispose();
  }

  void _back() => ref.read(devicePageProvider.notifier).set(DevicePage.hub);

  void _openOcr() => _open(DevicePage.ocr);

  void _open(DevicePage page, {bool focusModels = false}) {
    ref.read(devicePageProvider.notifier).set(page);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ref.read(devicePageProvider) != page) return;
      final position = Scrollable.maybeOf(context)?.position;
      position?.jumpTo(position.minScrollExtent);
      final target = _models.currentContext;
      if (focusModels && target != null) {
        unawaited(
          Scrollable.ensureVisible(
            target,
            duration: MediaQuery.disableAnimationsOf(target)
                ? Duration.zero
                : DejavuMotion.standard(target),
          ),
        );
      }
    });
  }

  Future<void> _runChange(Future<void> Function() action) async {
    if (_changing) return;
    setState(() => _changing = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _changing = false);
    }
  }

  Future<void> _toggleOcr(OcrService service, bool on) async {
    if (!on) {
      await _runChange(service.disable);
      return;
    }
    final selected = service.selected;
    if (selected != null && service.installed(selected)) {
      await _runChange(() => service.activate(selected));
      return;
    }
    final installed = OcrModel.values.where(service.installed).firstOrNull;
    if (installed != null) {
      await _runChange(() => service.activate(installed));
      return;
    }
    unawaited(service.markGuidePromptSeen());
    final action = await showOnDeviceGuideSheet(
      context: context,
      showSettingsLink: false,
    );
    if (!mounted || action == null) return;
    await _startPlan(service, action);
  }

  Future<void> _startPlan(
    OcrService service,
    OnDeviceGuideAction action,
  ) async {
    if (action != OnDeviceGuideAction.lite &&
        action != OnDeviceGuideAction.high) {
      return;
    }
    unawaited(service.markGuidePromptSeen());
    if (action == OnDeviceGuideAction.lite) {
      unawaited(
        service.installAndActivate(
          galleryModel: OcrModel.tiny,
          includeReaderTiny: true,
        ),
      );
      return;
    }
    unawaited(() async {
      await service.setAutoOcr(true);
      await service.installAndActivate(
        galleryModel: OcrModel.small,
        includeReaderTiny: true,
      );
    }());
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(ocrServiceProvider);
    final page = ref.watch(devicePageProvider);
    final hub = page == DevicePage.hub;
    _navigation.back = hub ? null : _back;
    _navigation.openOcr = _openOcr;
    return PopScope<Object?>(
      canPop: hub,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !hub && !widget.hudHandlesBack) _back();
      },
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: hub
              ? _hub(service)
              : Column(
                  key: const Key('device_detail_ocr'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.showBreadcrumb) _breadcrumb(),
                    OnDeviceSettingsPanel(modelsKey: _models),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _breadcrumb() {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return InkWell(
      key: const Key('device_back'),
      onTap: _back,
      child: SizedBox(
        height: 44,
        child: Row(
          children: [
            Icon(FLucideIcons.chevronLeft, size: 15, color: t.inkSecondary),
            const SizedBox(width: 5),
            Text('端侧智能', style: type.uiLabel.copyWith(color: t.inkSecondary)),
            Text(' / ', style: type.uiLabel.copyWith(color: t.inkMuted)),
            Text('图片识字', style: type.uiLabel.copyWith(color: t.inkPrimary)),
          ],
        ),
      ),
    );
  }

  Widget _hub(OcrService ocr) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return ListenableBuilder(
      key: const Key('device_hub'),
      listenable: ocr,
      builder: (context, _) {
        final installed = OcrModel.values.where(ocr.installed).toList();
        final summary = ocrStatusSummary(ocr);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (widget.showHubHeader || installed.isNotEmpty)
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(
                    child: widget.showHubHeader
                        ? Text(
                            'ON-DEVICE INTELLIGENCE',
                            style: type.microCaps.copyWith(color: t.accentAi),
                          )
                        : const SizedBox.shrink(),
                  ),
                  if (installed.isNotEmpty)
                    Container(
                      key: const Key('device_installed_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: t.bgSubtle,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rPill,
                        ),
                        border: Border.all(color: t.borderSubtle),
                      ),
                      child: Text(
                        '${formatOcrInstalledSize(installed)} 本机模型',
                        style: type.metaMono.copyWith(
                          fontSize: 10,
                          color: t.inkSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            if (widget.showHubHeader) ...<Widget>[
              const SizedBox(height: 4),
              Text('端侧智能', style: type.sectionHeading),
            ],
            const SizedBox(height: 8),
            Text(
              '全程本机推理，数据不离设备。所有端侧能力仅使用本机缓存，不上传帖子、图片或记录；模型按需下载，随时可移除。',
              style: type.uiLabel.copyWith(color: t.inkSecondary, height: 1.6),
            ),
            const SizedBox(height: 18),
            Text('已支持能力', style: type.microCaps),
            const SizedBox(height: 8),
            DejavuSurface(
              child: Material(
                type: MaterialType.transparency,
                child: _ocrCard(ocr, summary),
              ),
            ),
            if (ocr.error case final message?
                when ocr.enabled || installed.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  message,
                  style: type.uiLabel.copyWith(color: t.semanticDanger),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              '后续新增的其他本机端侧能力将统一在此处展示与管理。',
              style: type.uiLabel.copyWith(fontSize: 11.5, color: t.inkMuted),
            ),
          ],
        );
      },
    );
  }

  Widget _ocrCard(OcrService ocr, OcrStatusSummary summary) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final downloading = ocr.downloading != null;
    final toggle = !ocr.ready || downloading || _changing
        ? null
        : (bool on) => unawaited(_toggleOcr(ocr, on));
    void open() => _openOcr();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: InkWell(
            key: const Key('device_open_ocr'),
            hoverColor: t.bgSubtle,
            highlightColor: t.bgActive,
            onTap: open,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 16, 8, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: t.accentAiSoft,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rSm,
                          ),
                        ),
                        child: Icon(
                          FLucideIcons.scanText,
                          size: 16,
                          color: t.accentAi,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text('图片识字', style: type.feedTitle)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '画廊图片选字、正文静默识字，离线搜索图中文字。',
                    style: type.uiLabel.copyWith(
                      color: t.inkSecondary,
                      height: 1.6,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OcrStatusBadge(
                      key: const Key('device_status_badge'),
                      summary: summary,
                    ),
                  ),
                  if (!ocr.ready)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: EditorialAiHairline(
                        phase: EditorialAiProgressPhase.tooling,
                      ),
                    ),
                  if (downloading)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: EditorialAiHairline(
                        phase: EditorialAiProgressPhase.tooling,
                        determinateProgress: ocr.progress,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Semantics(
          label: '启用图片识字',
          child: EditorialSwitch(
            key: const Key('device_ocr_switch'),
            value: ocr.enabled,
            activeColor: t.accentAi,
            onChanged: toggle,
          ),
        ),
        InkWell(
          key: const Key('device_chevron_ocr'),
          onTap: open,
          excludeFromSemantics: true,
          child: SizedBox(
            width: 36,
            height: 48,
            child: Icon(FLucideIcons.chevronRight, size: 16, color: t.inkMuted),
          ),
        ),
      ],
    );
  }
}
