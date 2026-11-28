import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/debug/debug_widgets.dart';
import '../providers.dart';

class DebugHudOverlay extends ConsumerStatefulWidget {
  const DebugHudOverlay({
    required this.child,
    this.onOpen,
    this.visible = true,
    super.key,
  });

  final Widget child;
  final VoidCallback? onOpen;
  final bool visible;

  @override
  ConsumerState<DebugHudOverlay> createState() => _Hud();
}

class _Hud extends ConsumerState<DebugHudOverlay> {
  double? vertical;
  bool left = false;
  bool _dragging = false;

  DebugTone _httpTone(int? code, String? err) {
    if (err != null || (code != null && (code >= 400 || code == 0))) {
      return DebugTone.danger;
    }
    if (code != null && code >= 300) return DebugTone.warn;
    if (code != null) return DebugTone.trade;
    return DebugTone.neutral;
  }

  DebugTone _eventTone(String? title) => switch (title) {
    'LLM' => DebugTone.ai,
    'HTTP' => DebugTone.editorial,
    'ERROR' => DebugTone.danger,
    'RIVERPOD' => DebugTone.ai,
    _ => DebugTone.neutral,
  };

  @override
  Widget build(BuildContext c) {
    if (!widget.visible ||
        !ref.watch(debugVisibleProvider) ||
        !ref.watch(appSettingsProvider.select((s) => s.debugHudEnabled))) {
      return Stack(fit: StackFit.expand, children: <Widget>[widget.child]);
    }

    final deps = ref.watch(appDependenciesProvider);
    final open = ref.watch(hudExpandedProvider);
    final compact = MediaQuery.sizeOf(c).width < 760;
    final hidden = compact && ref.watch(mobileChromeHiddenProvider);
    final tokens = DejavuThemeTokens.of(c);
    final type = DejavuTypography.of(c);

    final panel = StreamBuilder<void>(
      stream: deps.debugHub.changes,
      builder: (c, _) => StreamBuilder<void>(
        stream: deps.scheduler.snapshots,
        builder: (c, _) {
          final http = deps.debugHub.http.firstOrNull;
          final ai = deps.debugHub.ai.firstOrNull;
          final s = deps.scheduler.snapshot;
          final rec = deps.debugHub.recording;
          final httpTone = _httpTone(http?.statusCode, http?.errorMessage);
          final httpColor = debugTonePalette(c, httpTone).fg;

          return AnimatedSize(
            duration: DejavuMotion.micro(c),
            curve: DejavuMotion.microCurve,
            alignment: left ? Alignment.topLeft : Alignment.topRight,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(
                open ? DejavuThemeTokens.rMd : DejavuThemeTokens.rPill,
              ),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: DejavuSurface(
                  elevated: true,
                  borderRadius: open
                      ? DejavuThemeTokens.rMd
                      : DejavuThemeTokens.rPill,
                  borderColor: open
                      ? debugTonePalette(c, DebugTone.ai).border
                      : tokens.borderStrong,
                  color: tokens.bgSurface.withValues(
                    alpha: tokens.isDark ? 0.86 : 0.92,
                  ),
                  padding: EdgeInsets.symmetric(
                    horizontal: open ? 12 : 10,
                    vertical: open ? 10 : 6,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: open
                        ? CrossAxisAlignment.stretch
                        : CrossAxisAlignment.start,
                    children: <Widget>[
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: const Key('debug_hud_capsule'),
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rSm,
                          ),
                          onTap: () {
                            unawaited(HapticFeedback.selectionClick());
                            ref.read(hudExpandedProvider.notifier).toggle();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 2,
                              vertical: 1,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                _HudDragGrip(color: tokens.inkTertiary),
                                const SizedBox(width: 5),
                                DebugStatusDot(
                                  color: s.activeCount > 0
                                      ? tokens.accentEditorial
                                      : rec
                                      ? tokens.semanticTrade
                                      : tokens.inkTertiary,
                                  active: rec || s.activeCount > 0,
                                  size: 6.5,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    '${http?.statusCode ?? '—'} · ${http?.networkDurationMs ?? '—'}ms',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: type.metaMono.copyWith(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: httpColor,
                                    ),
                                  ),
                                ),
                                Container(
                                  width: 1,
                                  height: 11,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                  ),
                                  color: tokens.borderHairline,
                                ),
                                Flexible(
                                  child: Text(
                                    '${ai?.tokensPerSecond.toStringAsFixed(1) ?? '—'} t/s',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: type.metaMono.copyWith(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: ai != null
                                          ? tokens.accentAi
                                          : tokens.inkTertiary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                AnimatedRotation(
                                  turns: open ? 0.5 : 0.0,
                                  duration: DejavuMotion.micro(c),
                                  child: Icon(
                                    FLucideIcons.chevronDown,
                                    size: 13,
                                    color: tokens.inkTertiary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (open) ...<Widget>[
                        const SizedBox(height: 8),
                        Divider(height: 1, color: tokens.borderHairline),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Text(
                              'LIVE TELEMETRY',
                              style: type.microCaps.copyWith(
                                fontSize: 9.5,
                                color: tokens.accentAi,
                              ),
                            ),
                            DebugBadge(
                              label:
                                  '并发 ${s.activeCount}/${s.maxConcurrent} · 队列 ${s.userQueueLength + s.prefetchQueueLength}',
                              tone: s.activeCount > 0
                                  ? DebugTone.editorial
                                  : DebugTone.neutral,
                            ),
                            InkWell(
                              onTap: () {
                                unawaited(HapticFeedback.selectionClick());
                                deps.debugHub.recording = !rec;
                              },
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rXs,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(3),
                                child: Icon(
                                  rec ? FLucideIcons.square : FLucideIcons.play,
                                  size: 12,
                                  color: rec
                                      ? tokens.semanticTrade
                                      : tokens.inkTertiary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (deps.debugHub.http.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 7),
                          DebugLatencyWaterfallChart(
                            height: 28,
                            compact: true,
                            samples: <DebugLatencyBarSample>[
                              for (final t in deps.debugHub.http.take(12))
                                DebugLatencyBarSample(
                                  primaryMs: t.networkDurationMs,
                                  secondaryMs: t.parseDurationMs,
                                  isError:
                                      t.statusCode >= 400 ||
                                      t.errorMessage != null,
                                ),
                            ],
                            primaryColor: tokens.accentEditorial,
                            secondaryColor: tokens.accentAi,
                            primaryLabel: 'NET',
                            secondaryLabel: 'IR',
                          ),
                        ],
                        const SizedBox(height: 7),
                        if (deps.debugHub.events.isEmpty)
                          Text(
                            '等待实时事件…',
                            style: type.metaMono.copyWith(
                              fontSize: 11,
                              color: tokens.inkTertiary,
                            ),
                          )
                        else
                          for (final e in deps.debugHub.events.take(3))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Row(
                                children: <Widget>[
                                  DebugBadge(
                                    label: e.title ?? 'LOG',
                                    tone: _eventTone(e.title),
                                    pill: false,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      e.message ?? '',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: type.metaMono.copyWith(
                                        fontSize: 11,
                                        color: tokens.inkSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: <Widget>[
                            EditorialButton(
                              label: '打开完整调试工作台',
                              icon: FLucideIcons.activity,
                              variant: EditorialButtonVariant.ai,
                              compact: true,
                              onPressed: () {
                                ref
                                    .read(hudExpandedProvider.notifier)
                                    .set(false);
                                ref
                                    .read(meWorkspaceSectionProvider.notifier)
                                    .set(MeWorkspaceSection.debug);
                                ref.read(activeNavTabProvider.notifier).set(2);
                                widget.onOpen?.call();
                              },
                            ),
                            EditorialButton(
                              label: '隐藏 HUD',
                              icon: FLucideIcons.eyeOff,
                              variant: EditorialButtonVariant.subtle,
                              compact: true,
                              onPressed: () {
                                ref
                                    .read(hudExpandedProvider.notifier)
                                    .set(false);
                                ref
                                    .read(appSettingsProvider.notifier)
                                    .setDebugHud(false);
                              },
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        widget.child,
        SafeArea(
          child: LayoutBuilder(
            builder: (c, box) {
              final top = compact ? 10.0 : 48.0;
              final bottom = compact ? (hidden ? 64.0 : 100.0) : 14.0;
              return Padding(
                padding: EdgeInsets.fromLTRB(
                  10,
                  top,
                  10,
                  bottom.clamp(
                    0,
                    (box.maxHeight - top).clamp(0, double.infinity),
                  ),
                ),
                child: AnimatedAlign(
                  duration: _dragging
                      ? Duration.zero
                      : DejavuMotion.standard(c),
                  curve: DejavuMotion.standardCurve,
                  alignment: Alignment(
                    left ? -1 : 1,
                    vertical ?? (compact ? -1 : 1),
                  ),
                  child: GestureDetector(
                    onPanStart: (_) => setState(() => _dragging = true),
                    onPanUpdate: (d) => setState(() {
                      final render = c.findRenderObject() as RenderBox;
                      final local = render.globalToLocal(d.globalPosition);
                      left = local.dx < box.maxWidth / 2;
                      vertical =
                          ((local.dy - top) /
                                      (box.maxHeight - top - bottom).clamp(
                                        1,
                                        double.infinity,
                                      ) *
                                      2 -
                                  1)
                              .clamp(-1, 1);
                    }),
                    onPanEnd: (_) => setState(() => _dragging = false),
                    onPanCancel: () => setState(() => _dragging = false),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: (box.maxWidth - 20).clamp(
                          180.0,
                          open ? 328.0 : 284.0,
                        ),
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        child: SingleChildScrollView(child: panel),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _HudDragGrip extends StatelessWidget {
  const _HudDragGrip({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    final dot = Container(
      width: 2.2,
      height: 2.2,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.65),
        shape: BoxShape.circle,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [dot, const SizedBox(width: 2), dot],
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [dot, const SizedBox(width: 2), dot],
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [dot, const SizedBox(width: 2), dot],
        ),
      ],
    );
  }
}

/// Register with the actual page route so Android also advertises a handled
/// back gesture when the workspace is the only route on the stack.
class HudRouteBackScope extends ConsumerWidget {
  const HudRouteBackScope({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handlesBack = ref.watch(hudHandlesBackProvider);
    return PopScope<Object?>(
      canPop: !handlesBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && handlesBack) {
          ref.read(hudExpandedProvider.notifier).set(false);
        }
      },
      child: child,
    );
  }
}
