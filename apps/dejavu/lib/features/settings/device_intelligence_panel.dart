import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ocr_service.dart';
import '../../core/semantic_service.dart';
import 'ocr_plan.dart';
import 'ocr_status_badge.dart';
import 'on_device_guide_sheet.dart';
import 'on_device_settings.dart';
import 'semantic_enable_sheet.dart';
import 'semantic_settings.dart';
import 'semantic_status.dart';

enum DevicePage {
  hub('端侧智能'),
  ocr('图片识字'),
  semantic('语义搜索');

  const DevicePage(this.title);
  final String title;
}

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
    final semantic = ref.watch(semanticServiceProvider);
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
              ? _hub(service, semantic)
              : Column(
                  key: Key('device_detail_${page.name}'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.showBreadcrumb) _breadcrumb(page),
                    if (page == DevicePage.semantic)
                      const SemanticSettingsPanel()
                    else
                      OnDeviceSettingsPanel(modelsKey: _models),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _breadcrumb(DevicePage page) {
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
            Text(
              DevicePage.hub.title,
              style: type.uiLabel.copyWith(color: t.inkSecondary),
            ),
            Text(' / ', style: type.uiLabel.copyWith(color: t.inkMuted)),
            Text(page.title, style: type.uiLabel.copyWith(color: t.inkPrimary)),
          ],
        ),
      ),
    );
  }

  Widget _hub(OcrService ocr, SemanticService semantic) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return ListenableBuilder(
      key: const Key('device_hub'),
      listenable: Listenable.merge([ocr, semantic]),
      builder: (context, _) {
        final installed = OcrModel.values.where(ocr.installed).toList();
        final storedBytes = [
          for (final model in installed) model.bytes,
          if (semantic.installed) semantic.modelBytes,
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (widget.showHubHeader || storedBytes.isNotEmpty)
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
                  if (storedBytes.isNotEmpty)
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
                        '${formatOcrInstalledBytes(storedBytes)} 本机模型',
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
                child: _ocrCard(ocr),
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
            const SizedBox(height: 10),
            DejavuSurface(
              child: Material(
                type: MaterialType.transparency,
                child: _semanticCard(semantic),
              ),
            ),
            if (semantic.error case final message?)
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

  Widget _ocrCard(OcrService ocr) {
    final downloading = ocr.downloading != null;
    return _capabilityCard(
      name: 'ocr',
      title: DevicePage.ocr.title,
      description: '画廊图片选字、正文静默识字，离线搜索图中文字。',
      icon: FLucideIcons.scanText,
      badge: OcrStatusBadge(
        key: const Key('device_status_badge'),
        summary: ocrStatusSummary(ocr),
      ),
      busy: !ocr.ready || downloading,
      progress: downloading ? ocr.progress : null,
      enabled: ocr.enabled,
      onToggle: !ocr.ready || downloading || _changing
          ? null
          : (on) => unawaited(_toggleOcr(ocr, on)),
      onOpen: _openOcr,
    );
  }

  Widget _semanticCard(SemanticService service) {
    final downloading = service.downloading;
    final indexing = service.phase == SemanticPhase.indexing;
    return _capabilityCard(
      name: 'semantic',
      title: DevicePage.semantic.title,
      description: '用自己的话搜本机缓存的帖子、笔记和批注，说法不同也能找到。',
      icon: FLucideIcons.textSearch,
      badge: OcrStatusBadge(
        key: const Key('device_semantic_badge'),
        summary: semanticStatusSummary(service),
      ),
      busy: !service.ready || downloading || indexing,
      progress: downloading
          ? service.downloadProgress
          : indexing && service.total > 0
          ? service.progress
          : null,
      enabled: service.enabled,
      onToggle: !service.ready || downloading || _changing
          ? null
          : (on) => unawaited(
              on
                  ? enableSemanticSearch(context, service)
                  : _runChange(service.disable),
            ),
      onOpen: () => _open(DevicePage.semantic),
    );
  }

  Widget _capabilityCard({
    required String name,
    required String title,
    required String description,
    required IconData icon,
    required Widget badge,
    required bool busy,
    required double? progress,
    required bool enabled,
    required ValueChanged<bool>? onToggle,
    required VoidCallback onOpen,
  }) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: InkWell(
            key: Key('device_open_$name'),
            hoverColor: t.bgSubtle,
            highlightColor: t.bgActive,
            onTap: onOpen,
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
                        child: Icon(icon, size: 16, color: t.accentAi),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text(title, style: type.feedTitle)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    description,
                    style: type.uiLabel.copyWith(
                      color: t.inkSecondary,
                      height: 1.6,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(alignment: Alignment.centerLeft, child: badge),
                  if (busy)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: EditorialAiHairline(
                        phase: EditorialAiProgressPhase.tooling,
                        determinateProgress: progress,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Semantics(
          label: '启用$title',
          child: EditorialSwitch(
            key: Key('device_${name}_switch'),
            value: enabled,
            activeColor: t.accentAi,
            onChanged: onToggle,
          ),
        ),
        InkWell(
          key: Key('device_chevron_$name'),
          onTap: onOpen,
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
