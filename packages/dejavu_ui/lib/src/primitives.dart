import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import 'citation_primitives.dart';
import 'interaction_primitives.dart';
import 'tokens.dart';
import 'typography.dart';
import 'typography_fonts.dart';

/// Architectural surface with 1px hairline border and subtle optical depth
/// (Obsidian 1px top specular highlight / Paper soft ambient shadow).
class DejavuSurface extends StatelessWidget {
  const DejavuSurface({
    required this.child,
    super.key,
    this.padding,
    this.color,
    this.borderRadius = DejavuThemeTokens.rMd,
    this.elevated = false,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final double borderRadius;
  final bool elevated;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final bg = color ?? tokens.bgSurface;
    final radius = BorderRadius.circular(borderRadius);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: radius,
        border: Border.all(color: borderColor ?? tokens.borderHairline),
        boxShadow: elevated
            ? <BoxShadow>[
                BoxShadow(
                  color: tokens.floatingShadowColor,
                  blurRadius: tokens.isDark ? 24 : 18,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          children: <Widget>[
            if (elevated && tokens.isDark)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 1,
                child: ColoredBox(color: tokens.floatingTopHighlight),
              ),
            Padding(padding: padding ?? EdgeInsets.zero, child: child),
          ],
        ),
      ),
    );
  }
}

/// Shimmerless low-frequency breathing skeleton matching editorial geometry.
class EditorialPulseSkeleton extends StatefulWidget {
  const EditorialPulseSkeleton({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = DejavuThemeTokens.rXs,
  });

  final double? width;
  final double height;
  final double borderRadius;

  @override
  State<EditorialPulseSkeleton> createState() => _EditorialPulseSkeletonState();
}

class _EditorialPulseSkeletonState extends State<EditorialPulseSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: DejavuMotion.skeletonPulse,
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final box = Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        borderRadius: BorderRadius.circular(widget.borderRadius),
      ),
    );
    if (reduce) return box;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = Curves.easeInOutSine.transform(_controller.value);
        return Opacity(opacity: 0.40 + t * 0.40, child: child);
      },
      child: box,
    );
  }
}

/// Quiet editorial empty state with restrained icon, serif/sans headline, and optional CTA.
class EditorialEmptyState extends StatelessWidget {
  const EditorialEmptyState({
    required this.title,
    super.key,
    this.subtitle,
    this.icon = FLucideIcons.bookOpen,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: tokens.bgSubtle,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
                  border: Border.all(color: tokens.borderHairline),
                ),
                child: Icon(icon, size: 20, color: tokens.inkSecondary),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: type.sectionHeading,
                textAlign: TextAlign.center,
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  subtitle!,
                  style: type.quoteBody.copyWith(color: tokens.inkTertiary),
                  textAlign: TextAlign.center,
                ),
              ],
              if (actionLabel != null && onAction != null) ...<Widget>[
                const SizedBox(height: 18),
                EditorialButton(
                  label: actionLabel!,
                  onPressed: onAction,
                  variant: EditorialButtonVariant.subtle,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Non-blocking slim status strip for offline fallback or inline notices.
class EditorialStatusBanner extends StatelessWidget {
  const EditorialStatusBanner({
    required this.message,
    super.key,
    this.tone = EditorialBannerTone.warn,
    this.actionLabel,
    this.onAction,
    this.wrapActionOnNarrow = false,
  });

  final String message;
  final EditorialBannerTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool wrapActionOnNarrow;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final color = switch (tone) {
      EditorialBannerTone.warn => tokens.semanticWarn,
      EditorialBannerTone.danger => tokens.semanticDanger,
      EditorialBannerTone.ai => tokens.accentAi,
    };

    final action = actionLabel == null || onAction == null
        ? null
        : TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: color,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              actionLabel!,
              style: type.uiLabel.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: tokens.isDark ? 0.14 : 0.09),
        border: Border(
          bottom: BorderSide(color: color.withValues(alpha: 0.25)),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(12.5) / 12.5;
          final wrap =
              wrapActionOnNarrow &&
              action != null &&
              constraints.maxWidth < 240 * textScale;
          final row = Row(
            crossAxisAlignment: wrap
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              Padding(
                padding: EdgeInsets.only(top: wrap ? 3 : 0),
                child: Icon(
                  tone == EditorialBannerTone.ai
                      ? FLucideIcons.sparkles
                      : FLucideIcons.triangleAlert,
                  size: 14,
                  color: color,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: type.uiLabel.copyWith(fontSize: 12.5, color: color),
                ),
              ),
              if (!wrap) ?action,
            ],
          );
          if (!wrap) return row;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [row, const SizedBox(height: 4), action],
          );
        },
      ),
    );
  }
}

enum EditorialBannerTone { warn, danger, ai }

enum EditorialButtonVariant { primary, ai, subtle, ghost }

/// Precision editorial button with restrained tactile feedback.
class EditorialButton extends StatelessWidget {
  const EditorialButton({
    required this.label,
    required this.onPressed,
    super.key,
    this.icon,
    this.variant = EditorialButtonVariant.primary,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final EditorialButtonVariant variant;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final disabled = onPressed == null;

    final (Color bg, Color fg, Color border) = switch (variant) {
      EditorialButtonVariant.primary => (
        tokens.accentEditorialFilled,
        const Color(0xFFFCFBF8),
        Colors.transparent,
      ),
      EditorialButtonVariant.ai => (
        tokens.accentAiFilled,
        const Color(0xFFFCFBF8),
        Colors.transparent,
      ),
      EditorialButtonVariant.subtle => (
        tokens.bgSubtle,
        tokens.inkPrimary,
        tokens.borderHairline,
      ),
      EditorialButtonVariant.ghost => (
        Colors.transparent,
        tokens.inkSecondary,
        Colors.transparent,
      ),
    };

    final Color hoverColor = switch (variant) {
      EditorialButtonVariant.primary ||
      EditorialButtonVariant.ai => const Color(0x18FFFFFF),
      EditorialButtonVariant.subtle || EditorialButtonVariant.ghost =>
        tokens.inkPrimary.withValues(alpha: tokens.isDark ? 0.08 : 0.05),
    };
    final Color splashColor = switch (variant) {
      EditorialButtonVariant.primary ||
      EditorialButtonVariant.ai => const Color(0x26FFFFFF),
      EditorialButtonVariant.subtle || EditorialButtonVariant.ghost =>
        tokens.inkPrimary.withValues(alpha: tokens.isDark ? 0.14 : 0.09),
    };

    return TactilePress(
      enabled: !disabled,
      child: Opacity(
        opacity: disabled ? 0.45 : 1.0,
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: InkWell(
            onTap: onPressed,
            hoverColor: hoverColor,
            splashColor: splashColor,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 10 : 14,
                vertical: compact ? 6 : 9,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                border: Border.all(color: border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(icon, size: compact ? 13 : 15, color: fg),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.uiLabel.copyWith(
                        color: fg,
                        fontSize: compact ? 12 : 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Interactive `[n]` AI floor citation chip in Studio Indigo voice,
/// supporting optional hover/long-press verbatim source preview tooltip.
/// Inline semantic citation pill (`#14 · 老王` / `¶ T3 · A7C2已出` / `↗ dpreview.com`),
/// backward compatible with plain `[n]` / `[T#]` labels.
class AiCitationChip extends StatelessWidget {
  const AiCitationChip({
    required this.label,
    required this.onTap,
    super.key,
    this.previewTooltip,
    this.voice = EditorialCitationVoice.floor,
    this.code,
    this.contextLabel,
  });

  final String label;
  final VoidCallback onTap;
  final String? previewTooltip;
  final EditorialCitationVoice voice;

  /// Optional structured monospace code (e.g. `#14`, `¶ T3`, `↗`).
  /// When provided together with [contextLabel], renders a semantic context pill.
  final String? code;
  final String? contextLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final (fg, softBg, borderColor) = resolveCitationColors(tokens, voice);

    final hasSemanticContext =
        code != null &&
        code!.trim().isNotEmpty &&
        contextLabel != null &&
        contextLabel!.trim().isNotEmpty;

    final radius = BorderRadius.circular(5);
    final chip = Material(
      color: softBg,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: borderColor, width: 0.75),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
          child: hasSemanticContext
              ? ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 168),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        code!.trim(),
                        style: type.metaMono.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: fg,
                        ),
                      ),
                      if (voice != EditorialCitationVoice.web) ...<Widget>[
                        Text(
                          ' · ',
                          style: type.metaMono.copyWith(
                            fontSize: 10.5,
                            color: fg.withValues(alpha: 0.55),
                          ),
                        ),
                      ] else
                        const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          contextLabel!.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.uiLabel.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: fg,
                            height: 1.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              : Text(
                  code?.trim().isNotEmpty == true ? code!.trim() : label,
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
        ),
      ),
    );

    if (previewTooltip == null || previewTooltip!.trim().isEmpty) {
      return chip;
    }

    return Tooltip(
      message: previewTooltip!,
      waitDuration: const Duration(milliseconds: 280),
      preferBelow: false,
      child: chip,
    );
  }
}

/// Crisp desktop keyboard shortcut keycap (`⌘K`, `J`, `S`).
class KeyCapBadge extends StatelessWidget {
  const KeyCapBadge(this.keys, {super.key});

  final String keys;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: tokens.bgSubtle,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        border: Border.all(color: tokens.borderStrong),
      ),
      child: Text(
        keys,
        style: type.metaMono.copyWith(
          fontSize: 10.5,
          color: tokens.inkSecondary,
        ),
      ),
    );
  }
}

/// Squircle monogram avatar fallback using deterministic low-saturation editorial hues.
class MonogramAvatar extends StatelessWidget {
  const MonogramAvatar({
    required this.name,
    required this.seed,
    super.key,
    this.size = 40,
    this.imageProvider,
  });

  final String name;
  final String seed;
  final double size;
  final ImageProvider? imageProvider;

  static const List<Color> _morandiLight = <Color>[
    Color(0xFFE7DFD5),
    Color(0xFFDCE3DF),
    Color(0xFFE4DDD4),
    Color(0xFFDCDDE6),
    Color(0xFFE8DDD9),
    Color(0xFFDAE2E4),
  ];

  static const List<Color> _morandiDark = <Color>[
    Color(0xFF28231E),
    Color(0xFF1F2724),
    Color(0xFF262320),
    Color(0xFF21222C),
    Color(0xFF2B2220),
    Color(0xFF1D2528),
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final palette = tokens.isDark ? _morandiDark : _morandiLight;
    final hash = seed.codeUnits.fold<int>(
      0,
      (acc, c) => (acc * 31 + c) & 0x7fff,
    );
    final bg = palette[hash % palette.length];
    final initial = name.trim().isEmpty
        ? '?'
        : String.fromCharCode(name.trim().runes.first).toUpperCase();
    final radius = BorderRadius.circular(size * 0.25);

    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: radius,
        border: Border.all(color: tokens.borderHairline),
      ),
      child: Text(
        initial,
        style: TextStyle(
          fontFamily: DejavuFonts.serif,
          fontFamilyFallback: DejavuFonts.serifFallback,
          fontSize: size * 0.44,
          fontWeight: FontWeight.w700,
          color: tokens.inkSecondary,
          height: 1.0,
        ),
      ),
    );

    if (imageProvider == null) return fallback;

    return Container(
      width: size,
      height: size,
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: tokens.borderHairline),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Image(
          image: imageProvider!,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          frameBuilder: (context, child, frame, wasSync) {
            if (wasSync || frame != null) return child;
            return fallback;
          },
          errorBuilder: (context, error, stackTrace) => fallback,
        ),
      ),
    );
  }
}

/// 2px top reading progress hairline smoothly interpolating reader position.
class ReadingProgressHairline extends StatelessWidget {
  const ReadingProgressHairline({
    required this.progress,
    super.key,
    this.color,
  });

  final double progress;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final clamped = progress.clamp(0.0, 1.0);
    return SizedBox(
      height: 2,
      width: double.infinity,
      child: Align(
        alignment: Alignment.centerLeft,
        child: AnimatedFractionallySizedBox(
          duration: DejavuMotion.micro(context),
          curve: DejavuMotion.microCurve,
          widthFactor: clamped,
          child: ColoredBox(color: color ?? tokens.accentEditorial),
        ),
      ),
    );
  }
}

/// Precision multi-stage progress card with Studio Indigo hairline rail,
/// step pip telemetry, optional skip affordance, and immediate stop control.
class EditorialStageProgressCard extends StatelessWidget {
  const EditorialStageProgressCard({
    required this.stepIndex,
    required this.totalSteps,
    required this.title,
    required this.fraction,
    required this.onStop,
    this.detail,
    this.onSkip,
    super.key,
  });

  final int stepIndex;
  final int totalSteps;
  final String title;
  final double fraction;
  final String? detail;
  final VoidCallback onStop;
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final pct = fraction.clamp(0.0, 1.0);
    final tintBg = Color.alphaBlend(
      t.accentAi.withValues(alpha: t.isDark ? 0.08 : 0.035),
      t.bgSurface,
    );
    final reduce = MediaQuery.disableAnimationsOf(context);

    return DejavuSurface(
      color: tintBg,
      borderColor: t.accentAi.withValues(alpha: t.isDark ? 0.36 : 0.28),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 10,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: t.accentAiSoft,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
                  border: Border.all(color: t.accentAi.withValues(alpha: 0.28)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(FLucideIcons.sparkles, size: 11.5, color: t.accentAi),
                    const SizedBox(width: 5),
                    Text(
                      '步骤 $stepIndex/$totalSteps · ${(pct * 100).round()}%',
                      style: type.metaMono.copyWith(
                        color: t.accentAi,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (totalSteps > 1 && totalSteps <= 6)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (var i = 1; i <= totalSteps; i++) ...<Widget>[
                      AnimatedContainer(
                        duration: reduce
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        curve: DejavuMotion.microCurve,
                        width: i == stepIndex ? 18 : 8,
                        height: 3.5,
                        decoration: BoxDecoration(
                          color: i <= stepIndex
                              ? t.accentAi
                              : t.borderStrong.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rPill,
                          ),
                        ),
                      ),
                      if (i < totalSteps) const SizedBox(width: 4),
                    ],
                  ],
                ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            title,
            style: type.uiLabel.copyWith(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: t.inkPrimary,
            ),
          ),
          const SizedBox(height: 9),
          ClipRRect(
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            child: ColoredBox(
              color: t.bgSubtle,
              child: SizedBox(
                height: 4.5,
                width: double.infinity,
                child: AnimatedFractionallySizedBox(
                  duration: reduce
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: DejavuMotion.standardCurve,
                  alignment: Alignment.centerLeft,
                  widthFactor: pct,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: t.accentAi,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rPill,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (detail != null && detail!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      FLucideIcons.activity,
                      size: 12,
                      color: t.inkTertiary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      detail!,
                      style: type.metaMono.copyWith(
                        color: t.inkSecondary,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 11),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              if (onSkip != null)
                EditorialButton(
                  label: '跳过此步',
                  icon: FLucideIcons.fastForward,
                  compact: true,
                  variant: EditorialButtonVariant.ai,
                  onPressed: onSkip,
                ),
              EditorialButton(
                label: '停止',
                icon: FLucideIcons.square,
                compact: true,
                variant: EditorialButtonVariant.subtle,
                onPressed: onStop,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
