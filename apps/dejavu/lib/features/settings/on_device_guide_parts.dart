import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import 'ocr_plan.dart';

/// The pieces of the first-run guide in `on_device_guide_sheet.dart`.

BoxDecoration _paper(DejavuThemeTokens tokens) => BoxDecoration(
  color: tokens.isDark
      ? Color.lerp(tokens.bgSubtle, tokens.inkPrimary, 0.05)
      : const Color(0xFFFBF6EA),
  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
  border: Border.all(
    color: tokens.isDark ? tokens.borderStrong : tokens.borderSubtle,
  ),
);

BoxDecoration _choice(DejavuThemeTokens tokens, bool selected) => BoxDecoration(
  color: selected ? null : tokens.bgSurface,
  gradient: selected
      ? LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          // Blended first: fading the alpha as well would leave a grey middle.
          colors: [
            Color.alphaBlend(tokens.accentAiSoft, tokens.bgSurface),
            tokens.bgSurface,
          ],
        )
      : null,
  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
  border: Border.all(color: selected ? tokens.accentAi : tokens.borderSubtle),
);

/// A query that no floor contains. The real model ranks [_similarFloor] first
/// for it among unrelated floors, so change the two only together.
const _similarQuery = '晚上睡不着';
const _similarTitle = '换了遮光窗帘';
const _similarFloor = '夜里终于能踏实睡到天亮了。';

/// Exact search finds nothing, similar search does. It switches once by itself
/// and has the same switch as the search page, to show where that is.
class SemanticGuideSample extends StatefulWidget {
  const SemanticGuideSample({super.key});

  @override
  State<SemanticGuideSample> createState() => _SemanticGuideSampleState();
}

class _SemanticGuideSampleState extends State<SemanticGuideSample> {
  static const _firstLook = Duration(milliseconds: 1500);

  Timer? _timer;
  bool? _chosen;
  bool _elapsed = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(_firstLook, () => setState(() => _elapsed = true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _choose(bool similar) {
    _timer?.cancel();
    setState(() => _chosen = similar);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final similar =
        _chosen ?? (_elapsed || MediaQuery.disableAnimationsOf(context));
    final text = type.uiLabel.copyWith(fontSize: 11.5, height: 1.5);
    Widget shown(bool visible, Widget child) => ExcludeSemantics(
      excluding: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: DejavuMotion.standard(context),
        // One leaves before the other comes, as they share the same place.
        curve: visible ? const Interval(.4, 1) : const Interval(0, .4),
        child: child,
      ),
    );
    return Container(
      key: const Key('on_device_guide_semantic_sample'),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: _paper(tokens),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 32),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: tokens.bgSubtle,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    border: Border.all(color: tokens.borderSubtle),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        FLucideIcons.search,
                        size: 12,
                        color: tokens.inkSecondary,
                      ),
                      const SizedBox(width: 5),
                      Expanded(child: Text(_similarQuery, style: text)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                // As wide as the switch on the search page.
                width: MediaQuery.textScalerOf(context).scale(12) * 7.5,
                child: EditorialSegmentedControl<bool>(
                  key: const Key('on_device_guide_semantic_mode'),
                  compact: true,
                  segments: const [
                    EditorialSegment(value: false, label: '精确'),
                    EditorialSegment(value: true, label: '相似'),
                  ],
                  selected: similar,
                  onChanged: _choose,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Both states take part in the layout, so switching moves nothing.
          Stack(
            children: [
              Positioned.fill(
                child: shown(
                  !similar,
                  Center(
                    child: Text(
                      '没有帖子包含「$_similarQuery」',
                      textAlign: TextAlign.center,
                      style: text.copyWith(color: tokens.inkMuted),
                    ),
                  ),
                ),
              ),
              shown(
                similar,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text.rich(
                      TextSpan(
                        text: '$_similarTitle ',
                        children: [
                          TextSpan(
                            text: '#2',
                            style: type.metaMono.copyWith(
                              fontSize: 9.5,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ],
                      ),
                      style: text.copyWith(fontWeight: FontWeight.w600),
                    ),
                    EditorialRuledText(
                      RuledTextSpan(
                        text: _similarFloor,
                        style: text,
                        rule: EditorialTextRule(color: tokens.accentPrimary),
                      ),
                      overflow: TextOverflow.clip,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One line of evidence inside an [AbilityOption].
class AbilityExample extends StatelessWidget {
  const AbilityExample.ocr({super.key}) : _ocr = true;
  const AbilityExample.semantic({super.key}) : _ocr = false;

  final bool _ocr;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final text = DejavuTypography.of(
      context,
    ).uiLabel.copyWith(fontSize: 11, height: 1.5);
    final found = EditorialTextRule(
      color: tokens.accentAi,
      wash: tokens.accentAiSoft,
    );
    RuledTextSpan read(String word) => RuledTextSpan(
      text: word,
      rule: found,
      style: TextStyle(color: tokens.accentAi),
    );
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: _paper(tokens),
      child: EditorialRuledText(
        overflow: TextOverflow.clip,
        TextSpan(
          style: text,
          children: _ocr
              ? [
                  const TextSpan(text: '图书馆夜读延至 '),
                  read('22:30'),
                  const TextSpan(text: ' · '),
                  read('Room 307'),
                ]
              : [
                  const TextSpan(text: '搜「$_similarQuery」→ '),
                  RuledTextSpan(
                    text: '终于踏实睡到天亮',
                    rule: EditorialTextRule(color: tokens.accentPrimary),
                  ),
                ],
        ),
      ),
    );
  }
}

/// An ability the reader can leave out of the combined guide.
class AbilityOption extends StatelessWidget {
  const AbilityOption({
    required this.title,
    required this.size,
    required this.description,
    required this.example,
    required this.selected,
    required this.onChanged,
    this.child,
    super.key,
  });

  final String title, size, description;
  final Widget example;
  final bool selected;
  final ValueChanged<bool> onChanged;

  /// Further choices, outside the area that toggles the option.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Container(
      decoration: _choice(tokens, selected),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              checked: selected,
              child: InkWell(
                onTap: () => onChanged(!selected),
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _CheckMark(selected: selected),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    title,
                                    style: type.uiLabel.copyWith(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  size,
                                  style: type.metaMono.copyWith(
                                    fontSize: 10.5,
                                    color: tokens.inkSecondary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              description,
                              style: type.uiLabel.copyWith(
                                fontSize: 11,
                                height: 1.5,
                                fontWeight: FontWeight.w400,
                                color: tokens.inkSecondary,
                              ),
                            ),
                            example,
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (child case final child?)
              Padding(
                padding: const EdgeInsets.fromLTRB(35, 0, 10, 10),
                child: child,
              ),
          ],
        ),
      ),
    );
  }
}

class _CheckMark extends StatelessWidget {
  const _CheckMark({required this.selected});
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return Container(
      width: 16,
      height: 16,
      margin: const EdgeInsets.only(top: 1),
      decoration: BoxDecoration(
        color: selected ? tokens.accentAi : null,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        border: Border.all(
          color: selected ? tokens.accentAi : tokens.borderStrong,
        ),
      ),
      child: selected
          ? Icon(FLucideIcons.check, size: 12, color: tokens.inkOnAccent)
          : null,
    );
  }
}

/// The OCR plans in a single line, for the combined guide.
class OcrPlanChip extends StatelessWidget {
  const OcrPlanChip({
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
    final radius = BorderRadius.circular(DejavuThemeTokens.rPill);
    return Semantics(
      container: true,
      button: true,
      inMutuallyExclusiveGroup: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? tokens.accentAiSoft : null,
            borderRadius: radius,
            border: Border.all(
              color: selected ? tokens.accentAiBorder : tokens.borderSubtle,
            ),
          ),
          child: Text(
            plan == OcrPlan.lite ? '${plan.title} $ocrLiteSize' : plan.title,
            style: type.uiLabel.copyWith(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? tokens.accentAi : tokens.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// A made-up notice whose words can be selected and searched.
class OcrGuideSample extends StatelessWidget {
  const OcrGuideSample({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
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
      decoration: _paper(tokens),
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

class OcrPlanCard extends StatelessWidget {
  const OcrPlanCard({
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
          decoration: _choice(tokens, selected),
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
