import 'dart:async';
import 'dart:io';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/ocr_service.dart';
import '../../core/providers.dart';
import '../../core/semantic_service.dart';
import 'debug_ai_lab_tab.dart';
import 'debug_cache_ir_tab.dart';
import 'debug_network_probe_tab.dart';
import 'debug_ocr_tab.dart';
import 'debug_overview_tab.dart';
import 'debug_semantic_tab.dart';
import 'debug_talker_stream_tab.dart';
import 'debug_widgets.dart';

class DebugWorkbenchPage extends ConsumerStatefulWidget {
  const DebugWorkbenchPage({super.key});

  @override
  ConsumerState<DebugWorkbenchPage> createState() => _Workbench();
}

class _Workbench extends ConsumerState<DebugWorkbenchPage> {
  int tab = 0;

  static const List<({String label, IconData icon, DebugTone tone})> _tabs = [
    (label: '概览与调度', icon: FLucideIcons.barChart2, tone: DebugTone.editorial),
    (
      label: '缓存与 IR 透视',
      icon: FLucideIcons.database,
      tone: DebugTone.editorial,
    ),
    (label: '4D4Y 网络与探针', icon: FLucideIcons.radar, tone: DebugTone.editorial),
    (label: 'AI 追踪与沙盒', icon: FLucideIcons.sparkles, tone: DebugTone.ai),
    (label: 'Talker / 状态流', icon: FLucideIcons.activity, tone: DebugTone.ai),
    (label: '端侧 OCR 诊断', icon: FLucideIcons.scanText, tone: DebugTone.ai),
    (label: 'Embedding 诊断', icon: FLucideIcons.textSearch, tone: DebugTone.ai),
  ];

  Future<void> export() async {
    final d = ref.read(appDependenciesProvider);
    try {
      final env = await environmentInfo(d, context);
      final stats = await d.storageInspector.listTableStats();
      final ocr = ref.read(ocrServiceProvider);
      final semantic = ref.read(semanticServiceProvider);
      // A broken index must not cost the reader the rest of the bundle.
      final index = await semantic.inspectIndex().catchError((_) => null);
      final json = d.debugHub.buildDiagnosticBundle(
        environment: env,
        scheduler: schedulerInfo(d.scheduler.snapshot),
        tables: [
          for (final t in stats)
            {
              'name': t.tableName,
              'rows': t.rowCount,
              'estimatedBytes': t.estimatedBytes,
            },
        ],
        ocr: {
          'config': ocr.engineConfig.toJson(),
          'diagnostics': ocr.diagnostics.toJson(),
        },
        semantic: semanticDebugJson(semantic, index: index),
      );
      if (mounted) {
        await showDebugText(
          context,
          '脱敏诊断包 · JSON',
          json,
          save: () async {
            final directory = await getApplicationDocumentsDirectory();
            await directory.create(recursive: true);
            final file = File(
              '${directory.path}/dejavu-diagnostics-${DateTime.now().microsecondsSinceEpoch}.json',
            );
            await file.writeAsString(json, flush: true);
            return file.path;
          },
        );
      }
    } catch (e) {
      if (mounted) await showDebugText(context, '诊断包生成失败', e.toString());
    }
  }

  @override
  Widget build(BuildContext c) {
    final settings = ref.watch(appSettingsProvider);
    final controls = ref.read(appSettingsProvider.notifier);
    if (!ref.watch(debugVisibleProvider)) return const SizedBox.shrink();

    final tokens = DejavuThemeTokens.of(c);
    final type = DejavuTypography.of(c);
    final hub = ref.watch(appDependenciesProvider).debugHub;

    return StreamBuilder<void>(
      stream: hub.changes,
      builder: (c, _) {
        final forumCount = hub.http.length;
        Widget withCaptureCount(Widget Function(int) build) =>
            StreamBuilder<int>(
              stream: hub.images.changes
                  .map((_) => hub.images.length)
                  .distinct(),
              builder: (_, _) => build(forumCount + hub.images.length),
            );
        final aiCount = hub.aiRuns.isNotEmpty
            ? hub.aiRuns.length
            : hub.ai.length;
        final eventCount = hub.events.length;
        final recPalette = debugTonePalette(
          c,
          hub.recording ? DebugTone.trade : DebugTone.neutral,
        );

        Widget tabItem(int index, int? count) {
          final item = _tabs[index];
          return _EditorialDebugTabItem(
            label: item.label,
            icon: item.icon,
            tone: item.tone,
            selected: index == tab,
            count: count,
            onTap: () {
              unawaited(HapticFeedback.selectionClick());
              setState(() => tab = index);
            },
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Editorial Masthead + Single Authoritative Recording Control
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: <Widget>[
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'DEVELOPER DIAGNOSTICS · PRECISION STUDIO',
                      style: type.microCaps.copyWith(color: tokens.accentAi),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '开发者调试工作台',
                      style: type.masthead.copyWith(fontSize: 23),
                    ),
                  ],
                ),
                TactilePress(
                  child: Material(
                    color: recPalette.bg,
                    borderRadius: BorderRadius.circular(
                      DejavuThemeTokens.rPill,
                    ),
                    child: InkWell(
                      onTap: () {
                        unawaited(HapticFeedback.selectionClick());
                        hub.recording = !hub.recording;
                      },
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rPill,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5.5,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rPill,
                          ),
                          border: Border.all(color: recPalette.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            DebugStatusDot(
                              color: recPalette.fg,
                              active: hub.recording,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              hub.recording ? 'REC · 暂停录制' : 'PAUSED · 恢复录制',
                              style: type.metaMono.copyWith(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: recPalette.fg,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            withCaptureCount(
              (count) => EditorialDatelineRule(
                leading: 'HTTP $count · AI $aiCount · EVT $eventCount',
                trailing: 'REDACTED',
              ),
            ),
            const SizedBox(height: 11),

            // Clean Single-Tier Utility Strip (no heavy nested boxes)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                EditorialButton(
                  label: '导出诊断包',
                  icon: FLucideIcons.download,
                  compact: true,
                  variant: EditorialButtonVariant.ai,
                  onPressed: export,
                ),
                EditorialButton(
                  label: '清空当前记录',
                  icon: FLucideIcons.trash2,
                  compact: true,
                  variant: EditorialButtonVariant.subtle,
                  onPressed: () async {
                    if (tab == 5) {
                      if (await confirmDebug(c, '清空端侧 OCR 诊断记录')) {
                        ref.read(ocrServiceProvider).diagnostics.clear();
                      }
                      return;
                    }
                    if (tab == 6) {
                      if (await confirmDebug(c, '清空 Embedding 诊断记录')) {
                        ref.read(semanticServiceProvider).diagnostics.clear();
                      }
                      return;
                    }
                    final tag = switch (tab) {
                      2 => 'HTTP',
                      3 => 'LLM',
                      _ => null,
                    };
                    final scope = tag == 'HTTP' ? 'HTTP 抓包（含图片）' : tag ?? '全部';
                    if (await confirmDebug(c, '清空$scope调试记录')) {
                      hub.clearAll(tag: tag);
                    }
                  },
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3.5,
                  ),
                  decoration: BoxDecoration(
                    color: settings.debugHudEnabled
                        ? tokens.accentAiSoft
                        : tokens.bgSurface,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    border: Border.all(
                      color: settings.debugHudEnabled
                          ? debugTonePalette(c, DebugTone.ai).border
                          : tokens.borderSubtle,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        FLucideIcons.maximize2,
                        size: 12,
                        color: settings.debugHudEnabled
                            ? tokens.accentAi
                            : tokens.inkSecondary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '实时 HUD',
                        style: type.uiLabel.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: settings.debugHudEnabled
                              ? tokens.accentAi
                              : tokens.inkSecondary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      EditorialSwitch(
                        value: settings.debugHudEnabled,
                        activeColor: tokens.accentAi,
                        onChanged: (enabled) {
                          ref.read(hudExpandedProvider.notifier).set(false);
                          controls.setDebugHud(enabled);
                        },
                      ),
                    ],
                  ),
                ),
                if (settings.developerDebugEnabled)
                  EditorialButton(
                    label: '退出开发者模式',
                    icon: FLucideIcons.logOut,
                    compact: true,
                    variant: EditorialButtonVariant.ghost,
                    onPressed: () {
                      ref.read(hudExpandedProvider.notifier).set(false);
                      ref
                          .read(meWorkspaceSectionProvider.notifier)
                          .set(MeWorkspaceSection.storage);
                      controls.setDeveloperDebug(false);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),

            // Architectural Editorial Hairline-Baseline Tab Strip
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    for (var i = 0; i < _tabs.length; i++) ...<Widget>[
                      if (i > 0) const SizedBox(width: 4),
                      if (i == 2)
                        withCaptureCount((count) => tabItem(i, count))
                      else
                        tabItem(
                          i,
                          i == 3
                              ? aiCount
                              : i == 4
                              ? eventCount
                              : null,
                        ),
                    ],
                  ],
                ),
              ),
            ),

            // Smooth Tab Body Crossfade
            AnimatedSwitcher(
              duration: DejavuMotion.micro(c),
              switchInCurve: DejavuMotion.microCurve,
              switchOutCurve: Curves.easeInCubic,
              child: KeyedSubtree(
                key: ValueKey<int>(tab),
                child: switch (tab) {
                  0 => const DebugOverviewTab(),
                  1 => const DebugCacheIrTab(),
                  2 => const DebugNetworkProbeTab(),
                  3 => const DebugAiLabTab(),
                  4 => const DebugTalkerStreamTab(),
                  5 => const DebugOcrTab(),
                  _ => const DebugSemanticTab(),
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _EditorialDebugTabItem extends StatefulWidget {
  const _EditorialDebugTabItem({
    required this.label,
    required this.icon,
    required this.tone,
    required this.selected,
    required this.onTap,
    this.count,
  });

  final String label;
  final IconData icon;
  final DebugTone tone;
  final bool selected;
  final VoidCallback onTap;
  final int? count;

  @override
  State<_EditorialDebugTabItem> createState() => _EditorialDebugTabItemState();
}

class _EditorialDebugTabItemState extends State<_EditorialDebugTabItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final palette = debugTonePalette(context, widget.tone);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: TactilePress(
        pressedScale: 0.985,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(DejavuThemeTokens.rSm),
            ),
            child: AnimatedContainer(
              duration: DejavuMotion.micro(context),
              curve: DejavuMotion.microCurve,
              padding: const EdgeInsets.fromLTRB(12, 8.5, 12, 9.5),
              decoration: BoxDecoration(
                color: widget.selected
                    ? palette.bg
                    : (_hovered
                          ? tokens.bgSubtle.withValues(alpha: 0.7)
                          : Colors.transparent),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(DejavuThemeTokens.rSm),
                ),
                border: Border(
                  bottom: BorderSide(
                    color: widget.selected
                        ? palette.fg
                        : (_hovered ? tokens.borderStrong : Colors.transparent),
                    width: 2,
                  ),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    widget.icon,
                    size: 13.5,
                    color: widget.selected
                        ? palette.fg
                        : (_hovered ? tokens.inkPrimary : tokens.inkSecondary),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    widget.label,
                    style: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      fontWeight: widget.selected
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: widget.selected
                          ? palette.fg
                          : (_hovered
                                ? tokens.inkPrimary
                                : tokens.inkSecondary),
                    ),
                  ),
                  if (widget.count != null && widget.count! > 0) ...<Widget>[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: widget.selected
                            ? palette.fg.withValues(alpha: 0.16)
                            : tokens.bgSubtle,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rPill,
                        ),
                      ),
                      child: Text(
                        '${widget.count}',
                        style: type.metaMono.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: widget.selected
                              ? palette.fg
                              : tokens.inkSecondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
