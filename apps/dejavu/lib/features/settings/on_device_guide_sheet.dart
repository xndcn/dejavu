import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import 'ocr_plan.dart';

enum OnDeviceGuideAction { lite, high, openSettings }

/// First-run and hub-toggle prompt for on-device image OCR.
///
/// Returns the chosen plan, a request to open the detail page, or `null` when
/// dismissed. Callers own the actual download so the sheet stays lightweight.
Future<OnDeviceGuideAction?> showOnDeviceGuideSheet({
  required BuildContext context,
  bool showSettingsLink = true,
}) {
  return showEditorialAdaptiveSheet<OnDeviceGuideAction>(
    context: context,
    desktopMaxWidth: 316,
    builder: (dialogContext, isDialog) => _OnDeviceGuideSheet(
      isDialog: isDialog,
      showSettingsLink: showSettingsLink,
    ),
  );
}

class _OnDeviceGuideSheet extends StatefulWidget {
  const _OnDeviceGuideSheet({
    required this.isDialog,
    required this.showSettingsLink,
  });

  final bool isDialog;
  final bool showSettingsLink;

  @override
  State<_OnDeviceGuideSheet> createState() => _OnDeviceGuideSheetState();
}

class _OnDeviceGuideSheetState extends State<_OnDeviceGuideSheet> {
  OcrPlan _plan = OcrPlan.high;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14.0;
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
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '端侧智能 · 图片识字',
                          style: type.microCaps.copyWith(
                            color: tokens.accentAi,
                            fontSize: 9.5,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '帖子图片也能选字与搜索',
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
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      FLucideIcons.x,
                      size: 16,
                      color: tokens.inkMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _SampleCard(),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final stack = constraints.maxWidth < 220 * scale;
                  final lite = _PlanChoiceCard(
                    key: const Key('on_device_guide_plan_lite'),
                    plan: OcrPlan.lite,
                    selected: _plan == OcrPlan.lite,
                    onTap: () => setState(() => _plan = OcrPlan.lite),
                  );
                  final high = _PlanChoiceCard(
                    key: const Key('on_device_guide_plan_high'),
                    plan: OcrPlan.high,
                    selected: _plan == OcrPlan.high,
                    onTap: () => setState(() => _plan = OcrPlan.high),
                  );
                  if (stack) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [lite, const SizedBox(height: 8), high],
                    );
                  }
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: lite),
                        const SizedBox(width: 8),
                        Expanded(child: high),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final stack = constraints.maxWidth < 230 * scale;
                  final sizeLabel = _plan == OcrPlan.lite
                      ? ocrLiteSize
                      : ocrHighSize;
                  final primary = EditorialButton(
                    key: const Key('on_device_guide_start'),
                    label: '后台开启 · $sizeLabel',
                    variant: EditorialButtonVariant.ai,
                    onPressed: () => Navigator.of(context).pop(
                      _plan == OcrPlan.lite
                          ? OnDeviceGuideAction.lite
                          : OnDeviceGuideAction.high,
                    ),
                  );
                  final later = EditorialButton(
                    key: const Key('on_device_guide_later'),
                    label: '稍后',
                    variant: EditorialButtonVariant.subtle,
                    onPressed: () => Navigator.of(context).pop(),
                  );
                  if (stack) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(width: double.infinity, child: primary),
                        const SizedBox(height: 8),
                        SizedBox(width: double.infinity, child: later),
                      ],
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
              ),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: <Widget>[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        FLucideIcons.shieldCheck,
                        size: 11,
                        color: tokens.inkMuted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '本机离线 · 不上传图片',
                        style: type.uiLabel.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ],
                  ),
                  if (widget.showSettingsLink)
                    InkWell(
                      key: const Key('on_device_guide_settings_link'),
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      onTap: () => Navigator.of(
                        context,
                      ).pop(OnDeviceGuideAction.openSettings),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 2,
                        ),
                        child: Text(
                          '端侧设置 →',
                          style: type.uiLabel.copyWith(
                            fontSize: 10.5,
                            color: tokens.accentAi,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SampleCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final paper = tokens.isDark
        ? Color.lerp(tokens.bgSubtle, tokens.inkPrimary, 0.05)!
        : const Color(0xFFFBF6EA);
    final highlight = TextStyle(
      color: tokens.accentAi,
      backgroundColor: tokens.accentAiSoft,
      decoration: TextDecoration.underline,
      decorationColor: tokens.accentAi,
      decorationThickness: 1,
    );
    final micro = type.uiLabel.copyWith(
      fontSize: 9.5,
      color: tokens.accentAi,
      fontWeight: FontWeight.w500,
    );
    return Container(
      key: const Key('on_device_guide_sample'),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: paper,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(
          color: tokens.isDark ? tokens.borderStrong : tokens.borderSubtle,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(width: 3, height: 11, color: tokens.accentPrimary),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  '城市阅读周刊',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '2026.12.17',
                style: type.metaMono.copyWith(
                  fontSize: 9,
                  color: tokens.inkMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: '图书馆夜读延至 '),
                TextSpan(text: '22:30', style: highlight),
                const TextSpan(text: ' · 地点：'),
                TextSpan(text: 'Room 307', style: highlight),
              ],
            ),
            style: type.uiLabel.copyWith(
              fontSize: 10.5,
              height: 1.4,
              color: tokens.inkPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            runSpacing: 2,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    FLucideIcons.scanText,
                    size: 10.5,
                    color: tokens.accentAi,
                  ),
                  const SizedBox(width: 3),
                  Text('长按选字', style: micro),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(FLucideIcons.search, size: 10.5, color: tokens.accentAi),
                  const SizedBox(width: 3),
                  Text('搜「Room 307」命中', style: micro),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlanChoiceCard extends StatelessWidget {
  const _PlanChoiceCard({
    required this.plan,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final OcrPlan plan;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final detail = plan == OcrPlan.lite ? '6.0 MiB · Tiny' : '35.7 MiB · 双模型';
    final subtitle = plan == OcrPlan.lite ? '画廊 + 正文静默' : '高精画廊 + 正文静默';
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          decoration: BoxDecoration(
            color: selected ? null : tokens.bgSurface,
            gradient: selected
                ? LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [tokens.accentAiSoft, tokens.bgSurface],
                  )
                : null,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            border: Border.all(
              color: selected ? tokens.accentAi : tokens.borderSubtle,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  _RadioMark(selected: selected),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      plan.title,
                      style: type.uiLabel.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (plan == OcrPlan.high) ...<Widget>[
                    const SizedBox(width: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.accentAiSoft,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rPill,
                        ),
                      ),
                      child: Text(
                        '推荐',
                        style: type.uiLabel.copyWith(
                          fontSize: 8.5,
                          height: 1.1,
                          color: tokens.accentAi,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 5),
              Text(
                detail,
                style: type.metaMono.copyWith(
                  fontSize: 9.5,
                  color: tokens.inkSecondary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: type.uiLabel.copyWith(
                  fontSize: 10,
                  color: tokens.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RadioMark extends StatelessWidget {
  const _RadioMark({required this.selected});
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return Container(
      width: 13,
      height: 13,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? tokens.accentAi : tokens.borderStrong,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: selected
          ? Center(
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tokens.accentAi,
                ),
              ),
            )
          : null,
    );
  }
}
