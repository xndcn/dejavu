import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'ocr_plan.dart';

class OcrStatusBadge extends StatelessWidget {
  const OcrStatusBadge({required this.summary, super.key});
  final OcrStatusSummary summary;

  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final (Color fg, Color bg, Color border) = switch (summary.tone) {
      OcrStatusTone.muted => (t.inkMuted, t.bgSubtle, t.borderSubtle),
      OcrStatusTone.ai => (t.accentAi, t.accentAiSoft, t.accentAiBorder),
      OcrStatusTone.warning => (
        t.semanticWarning,
        t.semanticWarningSoft,
        t.semanticWarningBorder,
      ),
      OcrStatusTone.danger => (
        t.semanticDanger,
        t.semanticDangerSoft,
        t.semanticDangerBorder,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
        border: Border.all(color: border),
      ),
      child: Text(
        summary.label,
        style: type.uiLabel.copyWith(
          fontSize: 10.5,
          height: 1.15,
          color: fg,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
