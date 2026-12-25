import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/device_guide.dart';
import '../../core/ocr_service.dart';
import '../../core/semantic/model.dart' show semanticModel;
import '../../core/semantic_service.dart';
import 'ocr_plan.dart';
import 'on_device_guide_parts.dart';
import 'semantic_status.dart';

/// What the reader picked: abilities to turn on, or the settings instead.
@immutable
class DeviceGuideChoice {
  const DeviceGuideChoice({this.ocr, this.semantic = false})
    : openSettings = false;
  const DeviceGuideChoice.settings()
    : ocr = null,
      semantic = false,
      openSettings = true;

  final OcrPlan? ocr;
  final bool semantic, openSettings;
}

/// Introduces the abilities in [offer], one or both, and returns null when
/// dismissed. [startDeviceGuideChoice] does the actual work, so the sheet stays
/// free of services.
///
/// [cachedFloors] tells readers with a history how much of it becomes
/// searchable. [ocrEnabled] says that image text is among it.
Future<DeviceGuideChoice?> showOnDeviceGuideSheet({
  required BuildContext context,
  required DeviceGuideOffer offer,
  int? cachedFloors,
  bool ocrEnabled = false,
  bool showSettingsLink = true,
}) {
  assert(offer != noDeviceGuide);
  return showEditorialAdaptiveSheet<DeviceGuideChoice>(
    context: context,
    desktopMaxWidth: 316,
    builder: (dialogContext, isDialog) => _OnDeviceGuideSheet(
      isDialog: isDialog,
      offer: offer,
      cachedFloors: cachedFloors,
      ocrEnabled: ocrEnabled,
      showSettingsLink: showSettingsLink,
    ),
  );
}

/// Downloads and turns on what was chosen. Failures are kept by the services
/// and shown on the settings pages.
void startDeviceGuideChoice(
  DeviceGuideChoice choice, {
  required OcrService ocr,
  required SemanticService semantic,
}) {
  if (choice.ocr case final plan?) unawaited(_startOcr(ocr, plan));
  if (choice.semantic) unawaited(semantic.enable());
}

Future<void> _startOcr(OcrService service, OcrPlan plan) async {
  // The card of the larger plan promises reading in the background.
  if (plan == OcrPlan.high) await service.setAutoOcr(true);
  await service.installAndActivate(
    galleryModel: plan.galleryModel,
    includeReaderTiny: true,
  );
}

/// Below this a number would only show how little there is to search.
const _floorsWorthNaming = 1000;

/// How much of the cache becomes searchable, or null when it is too little to
/// mention. Rounded down, because some of the floors are too short to index.
String? _historyScope(int? cachedFloors) =>
    cachedFloors == null || cachedFloors < _floorsWorthNaming
    ? null
    : '会在空闲时整理本机缓存的约 ${formatCount(cachedFloors ~/ 100 * 100)} 层楼';

class _OnDeviceGuideSheet extends StatefulWidget {
  const _OnDeviceGuideSheet({
    required this.isDialog,
    required this.offer,
    required this.cachedFloors,
    required this.ocrEnabled,
    required this.showSettingsLink,
  });

  final bool isDialog, ocrEnabled, showSettingsLink;
  final DeviceGuideOffer offer;
  final int? cachedFloors;

  @override
  State<_OnDeviceGuideSheet> createState() => _OnDeviceGuideSheetState();
}

class _OnDeviceGuideSheetState extends State<_OnDeviceGuideSheet> {
  OcrPlan _plan = OcrPlan.high;
  late bool _ocr = widget.offer.ocr;
  late bool _semantic = widget.offer.semantic;

  bool get _both => widget.offer.ocr && widget.offer.semantic;

  late final _history = _historyScope(widget.cachedFloors);

  void _choosePlan(OcrPlan plan) => setState(() => _plan = plan);

  void _start() => Navigator.of(
    context,
  ).pop(DeviceGuideChoice(ocr: _ocr ? _plan : null, semantic: _semantic));

  String get _startLabel {
    if (!_ocr && !_semantic) return '至少选一项';
    final size = formatOcrInstalledBytes([
      if (_ocr)
        for (final model in _plan.models) model.bytes,
      if (_semantic) semanticModel.bytes,
    ]);
    return '后台开启${_ocr && _semantic ? '两项' : ''} · $size';
  }

  @override
  Widget build(BuildContext context) {
    return EditorialSheetContainer(
      isDialog: widget.isDialog,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      dialogPadding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Flexible(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _header(),
              const SizedBox(height: 10),
              if (_both)
                ..._bothOptions()
              else if (widget.offer.ocr) ...[
                const OcrGuideSample(),
                const SizedBox(height: 10),
                _planCards(),
              ] else ...[
                const SemanticGuideSample(),
                const SizedBox(height: 10),
                _scope(),
              ],
              const SizedBox(height: 12),
              _actions(),
              const SizedBox(height: 10),
              _footer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final (kicker, title) = switch (widget.offer) {
      (ocr: true, semantic: true) => ('端侧智能', '图里的字、忘了的话，都能搜到'),
      (ocr: true, semantic: _) => ('端侧智能 · 图片识字', '帖子图片也能选字与搜索'),
      _ => ('端侧智能 · 语义搜索', '忘了原话，也能找到'),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                kicker,
                style: type.microCaps.copyWith(
                  color: tokens.accentAi,
                  fontSize: 9.5,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                title,
                style: type.sectionHeading.copyWith(
                  fontSize: 15.5,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        IconButton(
          key: const Key('on_device_guide_close'),
          tooltip: '关闭',
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          onPressed: () => Navigator.of(context).pop(),
          icon: Icon(FLucideIcons.x, size: 16, color: tokens.inkMuted),
        ),
      ],
    );
  }

  List<Widget> _bothOptions() => [
    AbilityOption(
      key: const Key('on_device_guide_option_ocr'),
      title: '图片识字',
      size: _plan == OcrPlan.lite ? ocrLiteSize : ocrHighSize,
      description: '长按图片选字，图中文字也能搜到',
      example: const AbilityExample.ocr(),
      selected: _ocr,
      onChanged: (on) => setState(() => _ocr = on),
      child: _ocr
          ? Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final plan in [OcrPlan.high, OcrPlan.lite])
                  OcrPlanChip(
                    key: Key('on_device_guide_plan_${plan.name}'),
                    plan: plan,
                    selected: _plan == plan,
                    onTap: () => _choosePlan(plan),
                  ),
              ],
            )
          : null,
    ),
    const SizedBox(height: 8),
    AbilityOption(
      key: const Key('on_device_guide_option_semantic'),
      title: '语义搜索',
      size: formatMiB(semanticModel.bytes),
      description: [
        '忘了原话，也能用意思找到看过的帖子',
        if (_history case final scope?) '$scope。',
      ].join('。'),
      example: const AbilityExample.semantic(),
      selected: _semantic,
      onChanged: (on) => setState(() => _semantic = on),
    ),
  ];

  Widget _planCards() {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final cards = [
          for (final plan in OcrPlan.values)
            OcrPlanCard(
              key: Key('on_device_guide_plan_${plan.name}'),
              plan: plan,
              selected: _plan == plan,
              onTap: () => _choosePlan(plan),
            ),
        ];
        if (constraints.maxWidth < 220 * scale) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [cards.first, const SizedBox(height: 8), cards.last],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: cards.first),
              const SizedBox(width: 8),
              Expanded(child: cards.last),
            ],
          ),
        );
      },
    );
  }

  Widget _scope() {
    return Text(
      switch (_history) {
        null => '以后看过的帖子会自动收录，空闲时在后台整理。',
        final scope when widget.ocrEnabled => '$scope，图片里认出的文字也一起收录。',
        final scope => '$scope。',
      },
      key: const Key('on_device_guide_scope'),
      style: DejavuTypography.of(context).uiLabel.copyWith(
        fontSize: 11,
        height: 1.6,
        fontWeight: FontWeight.w400,
        color: DejavuThemeTokens.of(context).inkSecondary,
      ),
    );
  }

  Widget _actions() {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final primary = EditorialButton(
          key: const Key('on_device_guide_start'),
          label: _startLabel,
          variant: EditorialButtonVariant.ai,
          onPressed: _ocr || _semantic ? _start : null,
        );
        final later = EditorialButton(
          key: const Key('on_device_guide_later'),
          label: '稍后',
          variant: EditorialButtonVariant.subtle,
          onPressed: () => Navigator.of(context).pop(),
        );
        if (constraints.maxWidth < 230 * scale) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [primary, const SizedBox(height: 8), later],
          );
        }
        return Row(
          children: [
            Expanded(child: primary),
            const SizedBox(width: 8),
            later,
          ],
        );
      },
    );
  }

  Widget _footer() {
    final tokens = DejavuThemeTokens.of(context);
    final small = DejavuTypography.of(
      context,
    ).uiLabel.copyWith(fontSize: 10.5, color: tokens.inkMuted);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: <Widget>[
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(FLucideIcons.shieldCheck, size: 11, color: tokens.inkMuted),
            const SizedBox(width: 4),
            Text(
              widget.offer.semantic ? '本机离线 · 不上传内容' : '本机离线 · 不上传图片',
              style: small,
            ),
          ],
        ),
        if (widget.showSettingsLink)
          InkWell(
            key: const Key('on_device_guide_settings_link'),
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
            onTap: () =>
                Navigator.of(context).pop(const DeviceGuideChoice.settings()),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
              child: Text(
                '端侧设置 →',
                style: small.copyWith(
                  color: tokens.accentAi,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
