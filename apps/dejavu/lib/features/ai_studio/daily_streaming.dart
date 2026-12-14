import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Overlay, never insert space below a paragraph when the active key changes.
class DailyInk extends StatelessWidget {
  const DailyInk({required this.active, required this.child, super.key});
  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      child,
      if (active)
        const Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 2,
          child: EditorialAiHairline(phase: EditorialAiProgressPhase.streaming),
        ),
    ],
  );
}

/// Fade once on mount. Later deltas retain the same layout and scroll owner.
class DailyLiveCanvas extends StatelessWidget {
  const DailyLiveCanvas({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      tween: Tween(begin: 0, end: 1),
      builder: (_, opacity, content) =>
          Opacity(opacity: opacity, child: content),
      child: child,
    );
  }
}

class DailyContinuation extends StatelessWidget {
  const DailyContinuation({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(
      '✦ 正在续编后续版面…',
      style: DejavuTypography.of(
        context,
      ).metaMono.copyWith(color: DejavuThemeTokens.of(context).inkMuted),
    ),
  );
}

const dailyCaret = WidgetSpan(
  alignment: PlaceholderAlignment.middle,
  child: EditorialStreamingCaret(height: 13),
);

/// Keep the column title readable at large text scales. The rule takes only
/// the remaining width rather than reserving half the measure.
class DailySectionRule extends StatelessWidget {
  const DailySectionRule({required this.label, super.key});
  final String label;
  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth * .93),
            child: Text(
              label,
              style: type.metaMono.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: tokens.inkSecondary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: Divider(height: 1, color: tokens.borderSubtle)),
        ],
      ),
    );
  }
}
