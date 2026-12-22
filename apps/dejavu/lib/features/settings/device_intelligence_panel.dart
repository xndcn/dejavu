import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ocr_service.dart';
import 'on_device_settings.dart';

enum _DevicePage { hub, ocr }

// Both PopScopes on the workspace route receive the same back event.
class DeviceNavigation {
  VoidCallback? back;
}

final deviceNavigationProvider = Provider((ref) => DeviceNavigation());

class DeviceIntelligencePanel extends ConsumerStatefulWidget {
  const DeviceIntelligencePanel({super.key, this.hudHandlesBack = false});
  final bool hudHandlesBack;

  @override
  ConsumerState<DeviceIntelligencePanel> createState() =>
      _DeviceIntelligencePanelState();
}

class _DeviceIntelligencePanelState
    extends ConsumerState<DeviceIntelligencePanel> {
  final _models = GlobalKey();
  late final _navigation = ref.read(deviceNavigationProvider);
  _DevicePage _page = _DevicePage.hub;
  bool _changing = false;

  @override
  void dispose() {
    if (_navigation.back == _back) _navigation.back = null;
    super.dispose();
  }

  void _back() => _open(_DevicePage.hub);

  void _open(_DevicePage page, {bool focusModels = false}) {
    setState(() => _page = page);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || page != _page) return;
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

  Future<void> _toggleOcr(OcrService service, bool on) async {
    final selected = service.selected;
    if (on && (selected == null || !service.installed(selected))) {
      _open(_DevicePage.ocr, focusModels: true);
      return;
    }
    setState(() => _changing = true);
    try {
      if (on) {
        await service.activate(selected!);
      } else {
        await service.disable();
      }
    } finally {
      if (mounted) setState(() => _changing = false);
    }
  }

  String _ocrStatus(OcrService s) {
    if (!s.ready) return '正在检查模型';
    if (s.downloading != null && s.installed(s.downloading!)) return '正在切换';
    if (s.downloading != null) return '正在下载 ${(s.progress * 100).round()}%';
    if (_changing) return '正在切换';
    if (!s.enabled) {
      return OcrModel.values.any(s.installed) ? '已下载模型 · 已关闭' : '未启用';
    }
    return [
      s.selected!.label,
      s.autoOcr ? '正文自动识字开启' : '仅画廊识别',
      if (s.autoOcr && !s.installed(OcrModel.tiny)) '正文待安装 Tiny',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(ocrServiceProvider);
    final hub = _page == _DevicePage.hub;
    _navigation.back = hub ? null : _back;
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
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
                    InkWell(
                      key: const Key('device_back'),
                      onTap: _back,
                      child: SizedBox(
                        height: 48,
                        child: Row(
                          children: [
                            Icon(
                              FLucideIcons.chevronLeft,
                              size: 16,
                              color: t.inkSecondary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '端侧智能',
                              style: type.uiLabel.copyWith(
                                color: t.inkSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    OnDeviceSettingsPanel(modelsKey: _models),
                  ],
                ),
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
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('仅本机', style: type.sectionHeading),
          const SizedBox(height: 6),
          Text(
            '文字识别只使用本机内容，不上传帖子或图片。模型由你选择下载。',
            style: type.uiLabel.copyWith(color: t.inkSecondary, height: 1.6),
          ),
          const SizedBox(height: 18),
          DejavuSurface(
            child: Material(
              type: MaterialType.transparency,
              child: _row(
                _DevicePage.ocr,
                '图片识别',
                '在画廊识别文字、正文自动识字，搜索图片里的内容。',
                _ocrStatus(ocr),
                ocr.enabled,
                !ocr.ready || ocr.downloading != null || _changing
                    ? null
                    : (on) => _toggleOcr(ocr, on),
                loading: !ocr.ready,
                error: ocr.error,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(
    _DevicePage page,
    String title,
    String description,
    String status,
    bool value,
    ValueChanged<bool>? toggle, {
    required bool loading,
    String? error,
  }) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    void open() => _open(page);
    return Row(
      children: [
        Expanded(
          child: InkWell(
            key: Key('device_open_${page.name}'),
            hoverColor: t.bgSubtle,
            highlightColor: t.bgActive,
            onTap: open,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 18, 10, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title, style: type.feedTitle),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: type.uiLabel.copyWith(
                      color: t.inkSecondary,
                      height: 1.6,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    status,
                    style: type.metaMono.copyWith(color: t.inkMuted),
                  ),
                  if (loading)
                    const EditorialAiHairline(
                      phase: EditorialAiProgressPhase.tooling,
                    ),
                  if (error != null)
                    Text(
                      error,
                      style: type.uiLabel.copyWith(color: t.semanticDanger),
                    ),
                ],
              ),
            ),
          ),
        ),
        Semantics(
          label: '启用$title',
          child: EditorialSwitch(
            key: Key('device_${page.name}_switch'),
            value: value,
            activeColor: t.accentAi,
            onChanged: toggle,
          ),
        ),
        InkWell(
          key: Key('device_chevron_${page.name}'),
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
