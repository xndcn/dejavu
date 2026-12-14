import 'dart:convert';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/debug/debug_hub.dart';
import '../ai_studio/markdown_editorial_view.dart';
import 'debug_regression_sheet.dart';
import 'debug_widgets.dart';

/// Opens a full-size editorial adaptive sheet inspecting a single [AiRunTrace]
/// (or live updates while running) directly from Intelligence Hub, Thread AI
/// Studio, or the Debug Workbench.
Future<void> showAiRunTraceInspectorSheet(
  BuildContext context, {
  required DebugHub debugHub,
  String? runId,
  String? featureFilter,
  String? titleContains,
}) => showEditorialAdaptiveSheet<void>(
  context: context,
  desktopMaxWidth: 920,
  builder: (c, isDialog) => _AiRunInspectorSheetBody(
    debugHub: debugHub,
    runId: runId,
    featureFilter: featureFilter,
    titleContains: titleContains,
    isDialog: isDialog,
  ),
);

class _AiRunInspectorSheetBody extends StatelessWidget {
  const _AiRunInspectorSheetBody({
    required this.debugHub,
    required this.isDialog,
    this.runId,
    this.featureFilter,
    this.titleContains,
  });

  final DebugHub debugHub;
  final bool isDialog;
  final String? runId;
  final String? featureFilter;
  final String? titleContains;

  @override
  Widget build(BuildContext context) {
    final screenH = MediaQuery.sizeOf(context).height;
    return StreamBuilder<void>(
      stream: debugHub.changes,
      builder: (context, _) {
        final hasSpecificTarget =
            (runId != null && runId!.isNotEmpty) ||
            (titleContains != null && titleContains!.isNotEmpty);
        final run =
            debugHub.findRun(runId) ??
            debugHub.findLatestRun(
              feature: featureFilter,
              titleContains: titleContains,
            ) ??
            (hasSpecificTarget
                ? null
                : debugHub.findLatestRun(feature: featureFilter) ??
                      debugHub.findLatestRun());

        return EditorialSheetContainer(
          isDialog: isDialog,
          title: run == null ? 'AI 调试链路检视' : 'AI 调试链路 · ${run.title}',
          subtitle: run == null
              ? '暂无匹配的内存运行链路记录'
              : '${run.feature} · ${run.model}${run.protocol != null ? ' · ${run.protocol}' : ''} · REDACTED',
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: (screenH * 0.72).clamp(260.0, 680.0),
            ),
            child: run == null
                ? const SingleChildScrollView(
                    child: EditorialEmptyState(
                      icon: FLucideIcons.activity,
                      title: '暂无对应的 AI 运行链路记录',
                      subtitle:
                          '内存环最多保留最近 30 次完整运行；重新触发一次生成或前往「设置 → 开发者调试工作台 → AI 追踪与沙盒」查看。',
                    ),
                  )
                : SingleChildScrollView(child: AiRunTimelineBody(run: run)),
          ),
        );
      },
    );
  }
}

/// Builds a human-readable redacted Markdown post-mortem report for [run].
String buildRedactedRunMarkdownReport(AiRunTrace run) {
  final buf = StringBuffer()
    ..writeln('# AI Run Trace · ${DiagnosticText.redact(run.title)}')
    ..writeln()
    ..writeln('- **Run ID**: `${run.runId}`')
    ..writeln('- **Feature**: `${run.feature}`')
    ..writeln('- **Status**: `${run.status}`')
    ..writeln(
      '- **Model / Protocol**: `${run.model}`${run.protocol != null ? ' (`${run.protocol}`)' : ''}',
    )
    ..writeln('- **Duration**: `${run.durationMs} ms`')
    ..writeln(
      '- **Tokens**: prompt `${run.totalPromptTokens}` (cached `${run.totalCachedTokens}`) + completion `${run.totalCompletionTokens}` = `${run.totalTokens}`',
    )
    ..writeln(
      '- **Turns / Tools**: `${run.llmTurnCount}` LLM turns · `${run.toolCallCount}` tool calls',
    );
  if (run.errorSummary != null && run.errorSummary!.isNotEmpty) {
    buf.writeln('- **Error**: `${DiagnosticText.redact(run.errorSummary!)}`');
  }
  buf
    ..writeln()
    ..writeln('## Execution Timeline (${run.spans.length} spans)')
    ..writeln();
  for (var i = 0; i < run.spans.length; i++) {
    final s = run.spans[i];
    buf.writeln(
      '### ${i + 1}. [${s.kind.name}] ${DiagnosticText.redact(s.name)} (`${s.status}` · `${s.durationMs} ms`)',
    );
    if (s.summary != null && s.summary!.isNotEmpty) {
      buf.writeln('> ${DiagnosticText.redact(s.summary!)}');
    }
    if (s.metrics.isNotEmpty) {
      buf
        ..writeln('```json')
        ..writeln(pretty(s.metrics))
        ..writeln('```');
    }
    if (s.inputJson != null) {
      buf
        ..writeln('**Input:**')
        ..writeln('```json')
        ..writeln(DiagnosticText.redact(s.inputJson!))
        ..writeln('```');
    }
    if (s.outputJson != null) {
      buf
        ..writeln('**Output:**')
        ..writeln('```json')
        ..writeln(DiagnosticText.redact(s.outputJson!))
        ..writeln('```');
    }
    if (s.llmEvent case final ev?) {
      if (ev.reasoningPreview != null && ev.reasoningPreview!.isNotEmpty) {
        buf
          ..writeln('**Reasoning:**')
          ..writeln(DiagnosticText.redact(ev.reasoningPreview!));
      }
      if (ev.toolCalls.isNotEmpty) {
        buf
          ..writeln('**Tool Calls:**')
          ..writeln('```json')
          ..writeln(pretty([for (final tc in ev.toolCalls) tc.toJson()]))
          ..writeln('```');
      }
      if (ev.outputPreview.isNotEmpty) {
        buf
          ..writeln('**Text Output:**')
          ..writeln(DiagnosticText.redact(ev.outputPreview));
      }
    }
    buf.writeln();
  }
  return DiagnosticText.redact(buf.toString());
}

/// Maps feature keys to concise Chinese labels for badges & filters.
String debugFeatureLabel(String? feature) => switch (feature) {
  'dailyChronicle' || 'dailyRecap' || 'dailyDigest' => '日报',
  'livingDossier' || 'topicBroadsheet' || 'watchlistRadar' => '专题',
  'threadSummary' => '单帖总结',
  'threadQa' || 'forumGlobalQa' => '追问',
  'debugProbe' => '探针',
  _ => feature ?? 'AI',
};

/// Maps run/turn status strings to Dejavu semantic debug tones.
DebugTone debugStatusTone(String status) => switch (status) {
  'completed' || 'ok' => DebugTone.trade,
  'running' => DebugTone.ai,
  'cancelled' || 'skipped' || 'fallback' => DebugTone.warn,
  _ => DebugTone.danger,
};

/// Expandable Run-level card used in the default 「运行链路（Run）」 view.
class AiRunTraceCard extends StatelessWidget {
  const AiRunTraceCard({
    required this.run,
    super.key,
    this.canAct = false,
    this.onLoadLlmEvent,
    this.onReplayLlmEvent,
  });

  final AiRunTrace run;
  final bool canAct;
  final ValueChanged<LlmTraceEvent>? onLoadLlmEvent;
  final ValueChanged<LlmTraceEvent>? onReplayLlmEvent;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final statusTone = debugStatusTone(run.status);
    final cachePct = run.totalPromptTokens > 0 && run.totalCachedTokens > 0
        ? ' · 缓存 ${(run.totalCachedTokens * 100 / run.totalPromptTokens).toStringAsFixed(0)}%'
        : '';

    return DebugDisclosure(
      key: ValueKey('run_${run.runId}'),
      accentTone: run.status == 'error' ? DebugTone.danger : DebugTone.ai,
      leading: DebugBadge(
        label: run.status == 'running' ? 'RUNNING' : run.status,
        tone: statusTone,
        dot: run.status == 'running',
        pill: false,
      ),
      title: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          DebugBadge(label: debugFeatureLabel(run.feature), tone: DebugTone.ai),
          Text(
            run.title,
            style: type.uiLabel.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: tokens.inkPrimary,
            ),
          ),
          if (run.model.isNotEmpty)
            Text(
              '${run.model}${run.protocol != null ? ' · ${run.protocol}' : ''}',
              style: type.metaMono.copyWith(
                fontSize: 11,
                color: tokens.accentAi,
              ),
            ),
        ],
      ),
      subtitle: Text(
        '${run.durationMs} ms · ${run.totalTokens} tok$cachePct · ${run.llmTurnCount} 轮 LLM · ${run.toolCallCount} 次工具',
        style: type.metaMono.copyWith(fontSize: 11, color: tokens.inkMuted),
      ),
      trailing: Text(
        formatDebugClock(run.startedAt),
        style: type.metaMono.copyWith(fontSize: 10.5, color: tokens.inkMuted),
      ),
      details: () => <Widget>[
        AiRunTimelineBody(
          run: run,
          canAct: canAct,
          onLoadLlmEvent: onLoadLlmEvent,
          onReplayLlmEvent: onReplayLlmEvent,
        ),
      ],
    );
  }
}

/// Precision Execution Timeline body for a single [AiRunTrace]:
/// - Phase duration spectrum bar (local stage / TTFT / streaming / tool)
/// - Core KPI grid (tabular monospace figures)
/// - Vertical architectural hairline timeline connecting every ordered span
class AiRunTimelineBody extends StatelessWidget {
  const AiRunTimelineBody({
    required this.run,
    super.key,
    this.canAct = false,
    this.onLoadLlmEvent,
    this.onReplayLlmEvent,
  });

  final AiRunTrace run;
  final bool canAct;
  final ValueChanged<LlmTraceEvent>? onLoadLlmEvent;
  final ValueChanged<LlmTraceEvent>? onReplayLlmEvent;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    // Compute phase duration breakdown across spans.
    var localScanMs = 0;
    var ttftMs = 0;
    var streamMs = 0;
    var toolMs = 0;
    var fallbackStageMs = 0;
    for (final s in run.spans) {
      switch (s.kind) {
        case AiTraceSpanKind.stage:
          if (s.name.contains('Stage 0') || s.name.contains('扫描')) {
            localScanMs += s.durationMs;
          } else {
            fallbackStageMs += s.durationMs;
          }
        case AiTraceSpanKind.toolCall:
          toolMs += s.durationMs;
        case AiTraceSpanKind.llmTurn:
          final ev = s.llmEvent;
          if (ev != null) {
            final wait = ev.ttftMs ?? ev.totalDurationMs;
            final gen = (ev.totalDurationMs - wait).clamp(0, 1 << 30);
            ttftMs += wait;
            streamMs += gen;
          } else {
            ttftMs += s.durationMs;
          }
      }
    }
    if (localScanMs + ttftMs + streamMs + toolMs == 0 && fallbackStageMs > 0) {
      localScanMs = fallbackStageMs;
    }

    final cacheRate = run.totalPromptTokens > 0
        ? '${(run.totalCachedTokens * 100 / run.totalPromptTokens).toStringAsFixed(1)}%'
        : '—';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Phase duration breakdown bar
        if (localScanMs + ttftMs + streamMs + toolMs > 0) ...<Widget>[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      'PHASE DURATION SPECTRUM',
                      style: type.microCaps.copyWith(
                        fontSize: 9.5,
                        color: tokens.inkSecondary,
                      ),
                    ),
                    Text(
                      '总计 ${run.durationMs} ms',
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                DebugSpectrumBar(
                  height: 8,
                  segments: <DebugSpectrumSegment>[
                    if (localScanMs > 0)
                      DebugSpectrumSegment(
                        value: localScanMs.toDouble(),
                        color: tokens.inkSecondary,
                        label: '本地扫描',
                      ),
                    if (ttftMs > 0)
                      DebugSpectrumSegment(
                        value: ttftMs.toDouble(),
                        color: tokens.accentAi,
                        label: 'LLM 首字等待',
                      ),
                    if (streamMs > 0)
                      DebugSpectrumSegment(
                        value: streamMs.toDouble(),
                        color: tokens.semanticPositive,
                        label: '流式生成',
                      ),
                    if (toolMs > 0)
                      DebugSpectrumSegment(
                        value: toolMs.toDouble(),
                        color: tokens.accentPrimary,
                        label: '工具执行',
                      ),
                  ],
                ),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  children: <Widget>[
                    if (localScanMs > 0)
                      _PhaseLegendChip(
                        color: tokens.inkSecondary,
                        label: '本地扫描 $localScanMs ms',
                      ),
                    if (ttftMs > 0)
                      _PhaseLegendChip(
                        color: tokens.accentAi,
                        label: 'TTFT 等待 $ttftMs ms',
                      ),
                    if (streamMs > 0)
                      _PhaseLegendChip(
                        color: tokens.semanticPositive,
                        label: '流式生成 $streamMs ms',
                      ),
                    if (toolMs > 0)
                      _PhaseLegendChip(
                        color: tokens.accentPrimary,
                        label: '工具执行 $toolMs ms',
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        // Core KPI grid
        DebugMetricGrid(
          minTileWidth: 126,
          children: <Widget>[
            DebugMetricTile(
              label: '总耗时',
              value: '${(run.durationMs / 1000).toStringAsFixed(2)} s',
              subtitle: '${run.durationMs} ms',
              tone: DebugTone.ai,
            ),
            DebugMetricTile(
              label: '总 Token',
              value: '${run.totalTokens}',
              subtitle:
                  'in ${run.totalPromptTokens} / out ${run.totalCompletionTokens}',
              tone: DebugTone.ai,
            ),
            DebugMetricTile(
              label: '缓存命中',
              value: cacheRate,
              subtitle: 'cached ${run.totalCachedTokens}',
              tone: run.totalCachedTokens > 0
                  ? DebugTone.trade
                  : DebugTone.neutral,
            ),
            DebugMetricTile(
              label: '调用结构',
              value: '${run.llmTurnCount} LLM · ${run.toolCallCount} Tool',
              subtitle: run.protocol ?? 'auto',
            ),
          ],
        ),

        if (run.errorSummary != null &&
            run.errorSummary!.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          DebugNoticeStrip(message: run.errorSummary!, tone: DebugTone.danger),
        ],

        const SizedBox(height: 12),
        Text(
          'EXECUTION TIMELINE · ${run.spans.length} SPANS',
          style: type.microCaps.copyWith(fontSize: 9.5, color: tokens.accentAi),
        ),
        const SizedBox(height: 8),

        if (run.spans.isEmpty)
          DebugNoticeStrip(
            message: run.status == 'running'
                ? '任务执行中，等待首个阶段或模型响应上报…'
                : '本次运行未记录细粒度 Span（可能使用了纯文本降级通道）。',
            tone: DebugTone.neutral,
          )
        else
          for (var i = 0; i < run.spans.length; i++)
            _TimelineSpanNode(
              span: run.spans[i],
              isLast: i == run.spans.length - 1,
              canAct: canAct,
              onLoadLlmEvent: onLoadLlmEvent,
              onReplayLlmEvent: onReplayLlmEvent,
            ),

        const SizedBox(height: 10),
        group([
          DebugCopyButton(
            value: buildRedactedRunMarkdownReport(run),
            label: '复制 Markdown 复盘',
            copiedLabel: '已复制复盘',
            variant: EditorialButtonVariant.ai,
          ),
          DebugCopyButton(
            value: pretty(run.toJson()),
            label: '复制脱敏 Run JSON',
            copiedLabel: '已复制 JSON',
          ),
          action(
            '导出评测用例',
            run.status == 'running'
                ? null
                : () => showRegressionSheet(context, run),
            icon: FLucideIcons.archive,
          ),
          action(
            '全屏检视报告',
            () => showDebugText(
              context,
              'Run 复盘 · ${run.title}',
              buildRedactedRunMarkdownReport(run),
              syntax: DebugSyntaxKind.plain,
              allowMarkdown: true,
              secondaryCopyLabel: '复制 JSON',
              secondaryCopyValue: pretty(run.toJson()),
            ),
            icon: FLucideIcons.maximize2,
          ),
        ]),
      ],
    );
  }
}

class _PhaseLegendChip extends StatelessWidget {
  const _PhaseLegendChip({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: type.metaMono.copyWith(
            fontSize: 10.5,
            color: tokens.inkSecondary,
          ),
        ),
      ],
    );
  }
}

class _TimelineSpanNode extends StatelessWidget {
  const _TimelineSpanNode({
    required this.span,
    required this.isLast,
    required this.canAct,
    this.onLoadLlmEvent,
    this.onReplayLlmEvent,
  });

  final AiTraceSpan span;
  final bool isLast;
  final bool canAct;
  final ValueChanged<LlmTraceEvent>? onLoadLlmEvent;
  final ValueChanged<LlmTraceEvent>? onReplayLlmEvent;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final dotColor = switch (span.kind) {
      AiTraceSpanKind.stage => tokens.inkSecondary,
      AiTraceSpanKind.llmTurn => tokens.accentAi,
      AiTraceSpanKind.toolCall =>
        span.status == 'failed' ? tokens.semanticDanger : tokens.accentPrimary,
    };

    return Stack(
      children: <Widget>[
        if (!isLast)
          Positioned(
            left: 6.5,
            top: 16,
            bottom: 0,
            child: Container(width: 1, color: tokens.borderSubtle),
          ),
        Positioned(
          left: 2.5,
          top: 11,
          child: Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color: dotColor,
              shape: BoxShape.circle,
              border: Border.all(color: tokens.softTint(dotColor), width: 2),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 20, bottom: 8),
          child: switch (span.kind) {
            AiTraceSpanKind.stage => _StageSpanCard(span: span),
            AiTraceSpanKind.toolCall => _ToolSpanCard(span: span),
            AiTraceSpanKind.llmTurn => _LlmTurnSpanCard(
              span: span,
              canAct: canAct,
              onLoad: onLoadLlmEvent,
              onReplay: onReplayLlmEvent,
            ),
          },
        ),
      ],
    );
  }
}

class _StageSpanCard extends StatelessWidget {
  const _StageSpanCard({required this.span});

  final AiTraceSpan span;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 8, 11, 8),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 6,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  const DebugBadge(
                    label: 'STAGE',
                    tone: DebugTone.neutral,
                    pill: false,
                  ),
                  Text(
                    span.name,
                    style: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.inkPrimary,
                    ),
                  ),
                ],
              ),
              Text(
                '${span.durationMs} ms',
                style: type.metaMono.copyWith(
                  fontSize: 11,
                  color: tokens.inkMuted,
                ),
              ),
            ],
          ),
          if (span.summary != null && span.summary!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              span.summary!,
              style: type.metaMono.copyWith(
                fontSize: 11,
                color: tokens.inkSecondary,
              ),
            ),
          ],
          if (span.metrics.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: <Widget>[
                for (final entry in span.metrics.entries)
                  if (entry.value != null)
                    DebugBadge(
                      label: '${entry.key}: ${entry.value}',
                      tone: DebugTone.ai,
                    ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ToolSpanCard extends StatelessWidget {
  const _ToolSpanCard({required this.span});

  final AiTraceSpan span;

  /// Adds human-readable local time annotations next to Unix timestamp fields
  /// like `since_ts` inside tool arguments JSON.
  String _annotateTimestamps(String raw) {
    final pattern = RegExp(r'"(since_ts|watermark\w*)"\s*:\s*(\d{9,13})');
    return raw.replaceAllMapped(pattern, (m) {
      final key = m.group(1)!;
      final numStr = m.group(2)!;
      final n = int.tryParse(numStr);
      if (n == null) return m.group(0)!;
      final ms = numStr.length >= 12 ? n : n * 1000;
      final local = DateTime.fromMillisecondsSinceEpoch(
        ms,
        isUtc: true,
      ).toLocal();
      final formatted =
          '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')} '
          '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}:${local.second.toString().padLeft(2, '0')}';
      return '"$key": $numStr /* 本地 $formatted */';
    });
  }

  String? _countBadge(String? jsonStr) {
    if (jsonStr == null || jsonStr.isEmpty) return null;
    try {
      final decoded = jsonDecode(jsonStr);
      if (decoded is Map) {
        if (decoded['row_count'] is num) {
          final trunc = decoded['truncated'] == true ? '+' : '';
          return '${decoded['row_count']}$trunc 行';
        }
        if (decoded['exit_code'] is num) {
          final code = decoded['exit_code'] as num;
          final spilled = decoded['spilled_to'] != null ? ' · 溢写' : '';
          return 'exit=$code$spilled';
        }
        if (decoded['fetched'] is num) {
          final total = decoded['total'];
          return total is num
              ? '同步 ${decoded['fetched']}/$total 帖'
              : '同步 ${decoded['fetched']} 帖';
        }
        if (decoded['returned'] is num) {
          return '命中 ${decoded['returned']} 帖';
        }
        if (decoded['total_scanned'] is num) {
          return '扫入 ${decoded['total_scanned']} 帖';
        }
        if (decoded['synced_count'] is num) {
          return '同步 ${decoded['synced_count']} 帖';
        }
        if (decoded['returned_count'] is num) {
          return '${decoded['returned_count']} 条';
        }
        if (decoded['count'] is num) return '${decoded['count']} 条';
        if (decoded['hit_count'] is num) return '${decoded['hit_count']} 命中';
        if (decoded['floor_count'] is num) return '${decoded['floor_count']} 楼';
        return '${decoded.length} 字段';
      }
      if (decoded is List) return '${decoded.length} 项';
    } catch (_) {
      return null;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final statusTone = debugStatusTone(span.status);
    final outBadge = _countBadge(span.outputJson);

    return DebugDisclosure(
      key: ValueKey('span_${span.id}'),
      accentTone: span.status == 'failed'
          ? DebugTone.danger
          : DebugTone.editorial,
      leading: DebugBadge(
        label: 'TOOL · ${span.status}',
        tone: statusTone,
        pill: false,
      ),
      title: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(
            span.name,
            style: type.metaMono.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: tokens.accentPrimary,
            ),
          ),
          if (outBadge != null)
            DebugBadge(label: outBadge, tone: DebugTone.neutral),
          if (span.truncated)
            const DebugBadge(label: 'TRUNCATED', tone: DebugTone.warn),
        ],
      ),
      subtitle: Text(
        span.summary?.isNotEmpty == true
            ? '${span.summary!} · ${span.durationMs} ms'
            : '${span.durationMs} ms',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: type.metaMono.copyWith(fontSize: 11, color: tokens.inkMuted),
      ),
      details: () {
        final inputAnnotated = _annotateTimestamps(span.inputJson ?? '{}');
        final outputStr = span.outputJson ?? 'null';
        return <Widget>[
          LayoutBuilder(
            builder: (ctx, box) {
              final inputWell = DebugCodeWell(
                title: 'INPUT ARGUMENTS',
                tone: DebugTone.editorial,
                syntax: DebugSyntaxKind.json,
                content: inputAnnotated,
                maxHeight: 220,
              );
              final outputWell = DebugCodeWell(
                title: 'TOOL RESULT',
                badge: outBadge,
                tone: span.status == 'failed'
                    ? DebugTone.danger
                    : DebugTone.trade,
                syntax: DebugSyntaxKind.json,
                content: outputStr,
                maxHeight: 260,
              );
              if (box.maxWidth >= 640) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(flex: 4, child: inputWell),
                    const SizedBox(width: 8),
                    Expanded(flex: 6, child: outputWell),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  inputWell,
                  const SizedBox(height: 8),
                  outputWell,
                ],
              );
            },
          ),
        ];
      },
    );
  }
}

class _LlmTurnSpanCard extends StatefulWidget {
  const _LlmTurnSpanCard({
    required this.span,
    required this.canAct,
    this.onLoad,
    this.onReplay,
  });

  final AiTraceSpan span;
  final bool canAct;
  final ValueChanged<LlmTraceEvent>? onLoad;
  final ValueChanged<LlmTraceEvent>? onReplay;

  @override
  State<_LlmTurnSpanCard> createState() => _LlmTurnSpanCardState();
}

class _LlmTurnSpanCardState extends State<_LlmTurnSpanCard> {
  String _tab = 'output'; // messages | reasoning | tools | output | json
  bool _markdownOutput = false;
  bool _systemExpanded = false;

  @override
  void initState() {
    super.initState();
    final ev = widget.span.llmEvent;
    if (ev != null && ev.outputPreview.isEmpty && ev.toolCalls.isNotEmpty) {
      _tab = 'tools';
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final ev = widget.span.llmEvent;
    if (ev == null) {
      return _StageSpanCard(span: widget.span);
    }

    final hasReasoning =
        ev.reasoningPreview != null && ev.reasoningPreview!.isNotEmpty;
    final hasTools = ev.toolCalls.isNotEmpty;

    return DebugDisclosure(
      key: ValueKey('span_${widget.span.id}'),
      accentTone: DebugTone.ai,
      leading: DebugBadge(
        label: 'LLM · ${ev.status}',
        tone: debugStatusTone(ev.status),
        pill: false,
      ),
      title: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(
            widget.span.name,
            style: type.metaMono.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: tokens.accentAi,
            ),
          ),
          if (ev.protocol != null && ev.protocol!.isNotEmpty)
            DebugBadge(label: ev.protocol!, tone: DebugTone.neutral),
          if (hasReasoning)
            const DebugBadge(
              label: 'Reasoning',
              icon: FLucideIcons.brain,
              tone: DebugTone.ai,
            ),
          if (hasTools)
            DebugBadge(
              label: '${ev.toolCalls.length} Tools',
              icon: FLucideIcons.wrench,
              tone: DebugTone.editorial,
            ),
        ],
      ),
      subtitle: Text(
        widget.span.summary?.isNotEmpty == true
            ? widget.span.summary!
            : 'TTFT ${ev.ttftMs ?? '—'} ms · ${ev.totalDurationMs} ms · ${ev.tokensPerSecond.toStringAsFixed(1)} tok/s',
        style: type.metaMono.copyWith(fontSize: 11, color: tokens.inkMuted),
      ),
      details: () {
        final messages = _resolveMessages(ev);
        return <Widget>[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              DebugFilterPill(
                label: '对话消息',
                count: messages.length,
                selected: _tab == 'messages',
                tone: DebugTone.ai,
                onTap: () => setState(() => _tab = 'messages'),
              ),
              if (hasReasoning)
                DebugFilterPill(
                  label: '思考链 Reasoning',
                  selected: _tab == 'reasoning',
                  tone: DebugTone.ai,
                  onTap: () => setState(() => _tab = 'reasoning'),
                ),
              if (hasTools)
                DebugFilterPill(
                  label: '工具请求',
                  count: ev.toolCalls.length,
                  selected: _tab == 'tools',
                  tone: DebugTone.editorial,
                  onTap: () => setState(() => _tab = 'tools'),
                ),
              DebugFilterPill(
                label: '输出预览',
                selected: _tab == 'output',
                tone: DebugTone.ai,
                onTap: () => setState(() => _tab = 'output'),
              ),
              DebugFilterPill(
                label: '原始 Trace JSON',
                selected: _tab == 'json',
                tone: DebugTone.ai,
                onTap: () => setState(() => _tab = 'json'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_tab == 'messages') ...<Widget>[
            for (var i = 0; i < messages.length; i++) ...<Widget>[
              _StructuredMessageCard(
                message: messages[i],
                initiallyCollapsed:
                    messages[i].role == 'system' && !_systemExpanded,
                onToggleSystem: messages[i].role == 'system'
                    ? () => setState(() => _systemExpanded = !_systemExpanded)
                    : null,
              ),
              if (i < messages.length - 1) const SizedBox(height: 6),
            ],
          ] else if (_tab == 'reasoning') ...<Widget>[
            DebugCodeWell(
              title: 'MODEL REASONING CHAIN',
              badge: '${ev.reasoningPreview?.length ?? 0} chars',
              tone: DebugTone.ai,
              content: ev.reasoningPreview ?? '',
              maxHeight: 280,
              allowMarkdown: true,
            ),
          ] else if (_tab == 'tools') ...<Widget>[
            for (final tc in ev.toolCalls) ...<Widget>[
              DebugCodeWell(
                title: 'CALL · ${tc.name}',
                badge: tc.id.isNotEmpty ? tc.id : null,
                tone: DebugTone.editorial,
                syntax: DebugSyntaxKind.json,
                content: _prettyJsonString(tc.arguments),
                maxHeight: 220,
              ),
              const SizedBox(height: 8),
            ],
          ] else if (_tab == 'output') ...<Widget>[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                DebugFilterPill(
                  label: '纯文本原文',
                  selected: !_markdownOutput,
                  tone: DebugTone.ai,
                  onTap: () => setState(() => _markdownOutput = false),
                ),
                DebugFilterPill(
                  label: 'Markdown 渲染',
                  selected: _markdownOutput,
                  tone: DebugTone.ai,
                  onTap: () => setState(() => _markdownOutput = true),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (ev.outputPreview.isEmpty)
              DebugNoticeStrip(
                message: hasTools
                    ? '本轮仅发出 ${ev.toolCalls.length} 次工具调用（${ev.toolCalls.map((t) => t.name).join(', ')}），未输出正文；请切换至「工具请求」标签查看参数。'
                    : '（本轮无文本输出）',
                tone: DebugTone.neutral,
              )
            else if (_markdownOutput)
              Container(
                constraints: const BoxConstraints(maxHeight: 320),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.bgCanvas,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  border: Border.all(color: tokens.accentAiBorder),
                ),
                child: SingleChildScrollView(
                  child: AiEditorialMarkdownView(
                    markdown: DiagnosticText.redact(ev.outputPreview),
                    enableHoverPopover: false,
                  ),
                ),
              )
            else
              DebugCodeWell(
                title: 'ASSISTANT OUTPUT',
                badge: '${ev.chunkCount} chunks',
                tone: DebugTone.ai,
                content: ev.outputPreview,
                maxHeight: 280,
                allowMarkdown: true,
              ),
          ] else ...<Widget>[
            DebugCodeWell(
              title: 'RAW TRACE JSON · REDACTED',
              tone: DebugTone.ai,
              syntax: DebugSyntaxKind.json,
              content: pretty(ev.toJson()),
              maxHeight: 280,
            ),
          ],
          if (widget.canAct &&
              (widget.onLoad != null || widget.onReplay != null)) ...<Widget>[
            const SizedBox(height: 8),
            group([
              if (widget.onLoad != null &&
                  (ev.operation == 'chat' ||
                      ev.operation == 'stream' ||
                      ev.structuredMessages.isNotEmpty))
                action(
                  '载入沙盒重发',
                  () => widget.onLoad!(ev),
                  ai: true,
                  icon: FLucideIcons.undo2,
                ),
              if (widget.onReplay != null && ev.outputPreview.isNotEmpty)
                action(
                  '本地重放',
                  () => widget.onReplay!(ev),
                  ai: true,
                  icon: FLucideIcons.play,
                ),
            ]),
          ],
        ];
      },
    );
  }
}

class _StructuredMessageCard extends StatefulWidget {
  const _StructuredMessageCard({
    required this.message,
    this.initiallyCollapsed = false,
    this.onToggleSystem,
  });

  final LlmTraceMessage message;
  final bool initiallyCollapsed;
  final VoidCallback? onToggleSystem;

  @override
  State<_StructuredMessageCard> createState() => _StructuredMessageCardState();
}

class _StructuredMessageCardState extends State<_StructuredMessageCard> {
  late bool _collapsed = widget.initiallyCollapsed;

  void _toggle() {
    setState(() => _collapsed = !_collapsed);
    if (widget.message.role == 'system') {
      widget.onToggleSystem?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final m = widget.message;
    final tone = switch (m.role) {
      'system' => DebugTone.ai,
      'tool' => DebugTone.editorial,
      'assistant' => DebugTone.trade,
      _ => DebugTone.neutral,
    };

    final titleParts = <String>[
      m.role.toUpperCase(),
      if (m.name != null && m.name!.isNotEmpty) m.name!,
    ];
    final badge =
        '≈ ${m.estimatedTokens} tok${m.truncated ? ' · TRUNCATED' : ''}';

    if (_collapsed) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _toggle,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Row(
              children: <Widget>[
                DebugBadge(
                  label: titleParts.join(' · '),
                  tone: tone,
                  pill: false,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    m.role == 'system'
                        ? '$badge · 点击展开查看 System Prompt'
                        : '$badge · 点击展开查看消息',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.metaMono.copyWith(
                      fontSize: 11,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
                Icon(
                  FLucideIcons.chevronDown,
                  size: 14,
                  color: tokens.inkMuted,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: _toggle,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(DejavuThemeTokens.rSm),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              child: Row(
                children: <Widget>[
                  DebugBadge(
                    label: titleParts.join(' · '),
                    tone: tone,
                    pill: false,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      badge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.metaMono.copyWith(
                        fontSize: 10.5,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ),
                  Icon(
                    FLucideIcons.chevronUp,
                    size: 13.5,
                    color: tokens.inkMuted,
                  ),
                  const SizedBox(width: 2),
                  Text(
                    '收起',
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        DebugCodeWell(
          title: titleParts.join(' · '),
          badge: badge,
          tone: tone,
          content: m.content,
          maxHeight: 200,
          allowMarkdown: m.role == 'assistant' || m.role == 'system',
        ),
      ],
    );
  }
}

List<LlmTraceMessage> _resolveMessages(LlmTraceEvent ev) {
  if (ev.structuredMessages.isNotEmpty) return ev.structuredMessages;
  try {
    final decoded = jsonDecode(ev.redactedMessages);
    if (decoded is List) {
      return <LlmTraceMessage>[
        for (final item in decoded)
          if (item is Map)
            LlmTraceMessage.fromJson(item.cast<String, dynamic>()),
      ];
    }
  } catch (_) {}
  if (ev.redactedMessages.isNotEmpty) {
    return <LlmTraceMessage>[
      LlmTraceMessage(role: 'raw', content: ev.redactedMessages),
    ];
  }
  return const <LlmTraceMessage>[];
}

String _prettyJsonString(String raw) {
  try {
    return pretty(jsonDecode(raw));
  } catch (_) {
    return raw;
  }
}
