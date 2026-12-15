import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

String composerAiError(Object error) => switch (error) {
  LlmException() => DiagnosticText.redact(error.message),
  _ => '暂时无法完成，请检查网络与 AI 配置后重试',
};

const composerAiNotConfigured = '请在设置中启用 AI 并配置模型与 API Key';

class ComposerAiAction extends StatelessWidget {
  const ComposerAiAction(
    this.label,
    this.onTap, {
    super.key,
    this.icon,
    this.active = false,
    this.iconOnly = false,
    this.quiet = false,
    this.underline = false,
  });
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool active, iconOnly, quiet, underline;

  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final color = onTap == null
        ? t.inkMuted
        : quiet && !active
        ? t.inkSecondary
        : t.accentAi;
    final radius = BorderRadius.circular(DejavuThemeTokens.rXs);
    final button = InkWell(
      onTap: onTap,
      borderRadius: radius,
      child: Container(
        constraints: const BoxConstraints(minHeight: 28),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: underline
            ? BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    width: 2,
                    color: active
                        ? t.accentAi
                        : t.accentAi.withValues(alpha: 0),
                  ),
                ),
              )
            : active
            ? BoxDecoration(
                color: t.accentAiSoft,
                border: Border.all(color: t.accentAiBorder),
                borderRadius: radius,
              )
            : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null)
              Icon(
                icon,
                size: iconOnly ? 16 : 14,
                color: quiet && !iconOnly && onTap != null ? t.accentAi : color,
              ),
            if (!iconOnly) ...[
              if (icon != null) const SizedBox(width: 4),
              Text(
                label,
                maxLines: 1,
                style: DejavuTypography.of(context).uiLabel.copyWith(
                  fontSize: 12,
                  height: 1.15,
                  color: color,
                  fontWeight: quiet && !active
                      ? FontWeight.w500
                      : FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
    return iconOnly ? Tooltip(message: label, child: button) : button;
  }
}

class ComposerAiStage extends StatelessWidget {
  const ComposerAiStage(this.stage, {super.key});
  final AiStageProgress stage;
  @override
  Widget build(BuildContext context) => EditorialStageProgressCard(
    stepIndex: stage.stepIndex,
    totalSteps: stage.totalSteps,
    fraction: stage.fraction,
    title: stage.title,
    detail: stage.detail,
    inline: true,
  );
}
