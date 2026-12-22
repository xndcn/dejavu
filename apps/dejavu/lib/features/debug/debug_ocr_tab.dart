import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ocr_service.dart';
import 'debug_widgets.dart';

class DebugOcrTab extends ConsumerStatefulWidget {
  const DebugOcrTab({super.key});

  @override
  ConsumerState<DebugOcrTab> createState() => _Ocr();
}

class _Ocr extends ConsumerState<DebugOcrTab> {
  late Future<OcrRuntimeInfo> _runtime;
  bool _busy = false;
  String? _status;
  DebugTone _tone = DebugTone.neutral;

  @override
  void initState() {
    super.initState();
    _runtime = inspectOcrRuntime();
  }

  void _refreshRuntime() {
    setState(() => _runtime = inspectOcrRuntime());
  }

  Future<void> _runSample() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final service = ref.read(ocrServiceProvider);
      final data = await rootBundle.load('assets/images/ocr_sample.png');
      final bytes = Uint8List.sublistView(data);
      final doc = await service.diagnose(bytes);
      final timing = doc.timing;
      final provider = timing?.provider ?? '未报告';
      final total = timing?.totalMs.round() ?? 0;
      if (mounted) {
        setState(() {
          _status =
              '样图识别 ${doc.lines.length} 行 · $provider · $total ms'
              '${timing?.sessionReused == true ? ' · 会话复用' : ''}';
          _tone = DebugTone.trade;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _status = error.toString();
          _tone = DebugTone.danger;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(ocrServiceProvider);
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([service, service.diagnostics]),
      builder: (context, _) {
        final latest = service.diagnostics.latest;
        final reports = service.diagnostics.reports.take(12).toList();
        final installed = [
          for (final model in OcrModel.values)
            if (service.installed(model)) model.label,
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            DebugSectionCard(
              kicker: 'ON-DEVICE OCR · ENGINE DIAGNOSTICS',
              title: '端侧 OCR 引擎',
              icon: FLucideIcons.scanText,
              tone: DebugTone.ai,
              tintedBorder: true,
              trailing: DebugBadge(
                label: service.enabled ? '已启用' : '未启用',
                tone: service.enabled ? DebugTone.trade : DebugTone.neutral,
              ),
              children: <Widget>[
                DebugMetricGrid(
                  minTileWidth: 118,
                  children: <Widget>[
                    DebugMetricTile(
                      label: '当前模型',
                      value: service.selected?.label ?? '未选择',
                      subtitle: installed.isEmpty
                          ? '未安装'
                          : '已装 ${installed.join(' / ')}',
                      tone: service.selected == null
                          ? DebugTone.neutral
                          : DebugTone.ai,
                    ),
                    DebugMetricTile(
                      label: '正文自动 OCR',
                      value: service.readerEnabled ? '运行中' : '未运行',
                      subtitle:
                          'Tiny ${service.installed(OcrModel.tiny) ? '已装' : '未装'}',
                      tone: service.readerEnabled
                          ? DebugTone.trade
                          : DebugTone.neutral,
                    ),
                    DebugMetricTile(
                      label: '运行 / 缓存 / 错误',
                      value:
                          '${service.diagnostics.runs} / ${service.diagnostics.cacheHits} / ${service.diagnostics.errors}',
                      subtitle: '本会话累计',
                      tone: service.diagnostics.errors > 0
                          ? DebugTone.warn
                          : DebugTone.neutral,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                DebugKvLedger(
                  entries: [
                    (
                      label: '服务状态',
                      value: !service.ready
                          ? '正在检查模型'
                          : service.downloading != null
                          ? '正在下载 ${(service.progress * 100).round()}%'
                          : service.error ?? (service.enabled ? '就绪' : '已关闭'),
                      tone: service.error != null
                          ? DebugTone.danger
                          : service.enabled
                          ? DebugTone.trade
                          : DebugTone.neutral,
                    ),
                    (
                      label: '引擎配置',
                      value:
                          '${service.engineConfig.intraOpThreads} 线程 · '
                          '检测 ${service.engineConfig.detectionMaxSide}px / '
                          '${(service.engineConfig.detectionMaxPixels / 1000000).toStringAsFixed(1)}MP · '
                          '识别 min ${service.engineConfig.recognitionMinWidth}px',
                      tone: null,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                FutureBuilder<OcrRuntimeInfo>(
                  future: _runtime,
                  builder: (context, snapshot) {
                    final info = snapshot.data;
                    if (info == null) {
                      return Text(
                        snapshot.hasError
                            ? '运行时检测失败'
                            : '正在检测 ONNX Runtime 运行时…',
                        style: type.metaMono.copyWith(
                          fontSize: 11,
                          color: tokens.inkMuted,
                        ),
                      );
                    }
                    return DebugKvLedger(
                      entries: [
                        (
                          label: 'ONNX Runtime',
                          value: info.error != null
                              ? '检测失败：${info.error}'
                              : 'v${info.ortVersion}',
                          tone: info.error != null
                              ? DebugTone.danger
                              : DebugTone.neutral,
                        ),
                        (
                          label: '可用 Provider',
                          value: info.availableProviders.isEmpty
                              ? '—'
                              : info.availableProviders.join(' · '),
                          tone: null,
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    EditorialButton(
                      label: _busy ? '识别中…' : '运行内置样图',
                      icon: FLucideIcons.play,
                      compact: true,
                      variant: EditorialButtonVariant.ai,
                      onPressed: _busy ? null : _runSample,
                    ),
                    EditorialButton(
                      label: '刷新运行时',
                      icon: FLucideIcons.refreshCw,
                      compact: true,
                      variant: EditorialButtonVariant.ghost,
                      onPressed: _refreshRuntime,
                    ),
                    EditorialButton(
                      label: '清空 OCR 记录',
                      icon: FLucideIcons.trash2,
                      compact: true,
                      variant: EditorialButtonVariant.ghost,
                      onPressed: service.diagnostics.clear,
                    ),
                    EditorialButton(
                      label: '复制诊断 JSON',
                      icon: FLucideIcons.copy,
                      compact: true,
                      variant: EditorialButtonVariant.ghost,
                      onPressed: () => copySafe(
                        pretty({
                          'config': service.engineConfig.toJson(),
                          'diagnostics': service.diagnostics.toJson(),
                        }),
                      ),
                    ),
                  ],
                ),
                if (_status case final message?) ...<Widget>[
                  const SizedBox(height: 10),
                  DebugNoticeStrip(message: message, tone: _tone),
                ],
              ],
            ),
            if (latest != null) ...<Widget>[
              DebugSectionCard(
                kicker: 'LATEST RUN · STAGE BREAKDOWN',
                title: '最近一次识别耗时',
                icon: FLucideIcons.timer,
                tone: latest.failed ? DebugTone.warn : DebugTone.ai,
                trailing: DebugBadge(
                  label: latest.failed ? '失败' : latest.provider,
                  tone: latest.failed ? DebugTone.danger : DebugTone.neutral,
                ),
                children: <Widget>[
                  DebugMetricGrid(
                    minTileWidth: 108,
                    children: <Widget>[
                      DebugMetricTile(
                        label: '总耗时',
                        value: '${latest.timing.totalMs.round()} ms',
                        subtitle:
                            '墙钟 ${latest.wallMs} ms · 未归属 ${latest.unattributedMs.round()} ms',
                        tone: DebugTone.ai,
                      ),
                      DebugMetricTile(
                        label: '解码',
                        value: '${latest.timing.decodeMs.round()} ms',
                        subtitle:
                            '${latest.timing.width}×${latest.timing.height}',
                      ),
                      DebugMetricTile(
                        label: '检测',
                        value: '${latest.timing.detectionMs.round()} ms',
                        subtitle:
                            '模型 ${latest.timing.detModelMs.round()} · 后处理 ${latest.timing.detPostMs.round()}',
                      ),
                      DebugMetricTile(
                        label: '识别',
                        value: '${latest.timing.recognitionMs.round()} ms',
                        subtitle:
                            '模型 ${latest.timing.recModelMs.round()} · 解码 ${latest.timing.recDecodeMs.round()}',
                      ),
                      DebugMetricTile(
                        label: '模型加载',
                        value: '${latest.timing.modelLoadMs.round()} ms',
                        subtitle: latest.timing.sessionReused ? '会话复用' : '新建会话',
                      ),
                      DebugMetricTile(
                        label: '候选 / 行',
                        value:
                            '${latest.timing.boxes} / ${latest.timing.lines}',
                        subtitle: '${latest.timing.bands} 分片',
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  DebugKvLedger(
                    entries: [
                      (
                        label: '来源 / 模型',
                        value:
                            '${latest.source} · ${latest.model} · ${latest.provider}',
                        tone: null,
                      ),
                      (
                        label: '检测预处理 / 识别预处理',
                        value:
                            '${latest.timing.detPreprocessMs.round()} ms / '
                            '${latest.timing.recPreprocessMs.round()} ms · '
                            '后处理 ${latest.timing.postprocessMs.round()} ms',
                        tone: null,
                      ),
                      if (latest.error case final error?)
                        (label: '错误', value: error, tone: DebugTone.danger),
                    ],
                  ),
                ],
              ),
            ],
            if (reports.isNotEmpty) ...<Widget>[
              DebugSectionCard(
                kicker: 'RECENT OCR RUNS · ${reports.length}',
                title: '最近 OCR 运行',
                icon: FLucideIcons.activity,
                tone: DebugTone.editorial,
                children: <Widget>[
                  DebugLatencyWaterfallChart(
                    samples: [
                      for (final report in reports)
                        DebugLatencyBarSample(
                          primaryMs:
                              (report.timing.decodeMs +
                                      report.timing.detectionMs)
                                  .round(),
                          secondaryMs:
                              (report.timing.recognitionMs +
                                      report.timing.postprocessMs)
                                  .round(),
                          isError: report.failed,
                        ),
                    ],
                    primaryColor: tokens.accentAi,
                    secondaryColor: tokens.accentPrimary,
                    primaryLabel: '解码+检测',
                    secondaryLabel: '识别+后处理',
                    compact: true,
                  ),
                  const SizedBox(height: 8),
                  for (final report in reports) ...<Widget>[
                    DebugDisclosure(
                      key: ValueKey(
                        '${report.timestamp.microsecondsSinceEpoch}-${report.source}',
                      ),
                      title: Text(
                        '${report.source} · ${report.model} · ${report.provider}',
                        style: type.uiLabel.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      subtitle: Text(
                        '${formatDebugClockMs(report.timestamp)} · '
                        '${report.timing.totalMs.round()} ms · '
                        '${report.timing.width}×${report.timing.height} · '
                        '${report.timing.lines} 行'
                        '${report.timing.sessionReused ? ' · 复用会话' : ''}'
                        '${report.error == null ? '' : ' · ${report.error}'}',
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: report.failed
                              ? tokens.semanticDanger
                              : tokens.inkMuted,
                        ),
                      ),
                      accentTone: report.failed
                          ? DebugTone.danger
                          : DebugTone.ai,
                      details: () => [
                        DebugKvLedger(
                          entries: [
                            (
                              label: '解码',
                              value: '${report.timing.decodeMs.round()} ms',
                              tone: null,
                            ),
                            (
                              label: '检测预处理',
                              value:
                                  '${report.timing.detPreprocessMs.round()} ms',
                              tone: null,
                            ),
                            (
                              label: '检测模型',
                              value: '${report.timing.detModelMs.round()} ms',
                              tone: null,
                            ),
                            (
                              label: '检测后处理',
                              value: '${report.timing.detPostMs.round()} ms',
                              tone: null,
                            ),
                            (
                              label: '识别预处理',
                              value:
                                  '${report.timing.recPreprocessMs.round()} ms',
                              tone: null,
                            ),
                            (
                              label: '识别模型',
                              value: '${report.timing.recModelMs.round()} ms',
                              tone: null,
                            ),
                            (
                              label: 'CTC 解码',
                              value: '${report.timing.recDecodeMs.round()} ms',
                              tone: null,
                            ),
                            (
                              label: '后处理 / 模型加载',
                              value:
                                  '${report.timing.postprocessMs.round()} ms / '
                                  '${report.timing.modelLoadMs.round()} ms',
                              tone: null,
                            ),
                            (
                              label: 'Provider',
                              value: report.timing.availableProviders.isEmpty
                                  ? report.provider
                                  : '${report.provider} · 可用 ${report.timing.availableProviders.join(', ')}',
                              tone: null,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}
