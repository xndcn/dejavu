import 'dart:async';
import 'dart:io';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/build_info.dart';
import '../../core/semantic/benchmark.dart';
import '../../core/semantic/model.dart';
import '../../core/semantic_service.dart';
import 'debug_widgets.dart';

/// Runs the synthetic benchmark on this device, then times the reader's own
/// library. Only a release build gives numbers worth comparing.
class DebugSemanticBenchmarkCard extends StatefulWidget {
  const DebugSemanticBenchmarkCard({
    required this.service,
    this.benchmark = SemanticBenchmark.new,
    super.key,
  });

  final SemanticService service;

  /// Tests use a small one.
  final SemanticBenchmark Function({
    String? modelDirectory,
    List<SemanticCase> cases,
  })
  benchmark;

  @override
  State<DebugSemanticBenchmarkCard> createState() => _BenchmarkState();
}

class _BenchmarkState extends State<DebugSemanticBenchmarkCard> {
  final _results = <SemanticBenchmarkResult>[];
  StreamSubscription<void>? _run;
  int _done = 0, _stages = 0;
  bool _stopping = false, _indexing = false;
  String? _error;

  @override
  void dispose() {
    _run?.cancel().ignore();
    super.dispose();
  }

  Future<void> _start() async {
    final service = widget.service;
    final cases = parseSemanticSuite(
      await rootBundle.loadString(semanticSuiteAsset, cache: false),
    );
    if (!mounted || _run != null) return;
    final benchmark = widget.benchmark(
      modelDirectory: service.modelDirectory?.path,
      cases: cases,
    );
    Stream<List<SemanticBenchmarkResult>> stages() async* {
      yield* benchmark.run();
      if (!service.enabled) return;
      yield [
        await benchmarkLibrary(
          cases,
          (query) async => (await service.measureSearch(query)).$2,
        ),
      ];
    }

    setState(() {
      _results.clear();
      _error = null;
      _done = 0;
      _stopping = false;
      _stages = benchmark.stages + (service.enabled ? 1 : 0);
      _indexing = service.phase == SemanticPhase.indexing;
      _run = stages().listen(
        (results) => setState(() {
          _results.addAll(results);
          _done++;
        }),
        onError: (Object error) => setState(() => _error = '$error'),
        onDone: () => setState(() => _run = null),
      );
    });
  }

  /// The stage in progress cannot be interrupted, only its successors.
  Future<void> _stop() async {
    setState(() => _stopping = true);
    try {
      await _run?.cancel();
    } catch (error) {
      // The stage in progress failed after all.
      _error = '$error';
    }
    if (mounted) setState(() => _run = null);
  }

  Map<String, Object> _json() => {
    'time': DateTime.now().toUtc().toIso8601String(),
    'app': AppBuildInfo.semanticVersion,
    'os': Platform.operatingSystem,
    'osVersion': Platform.operatingSystemVersion,
    'processors': Platform.numberOfProcessors,
    'mode': _mode,
    'model': semanticModelId,
    'indexing': _indexing,
    'results': [for (final result in _results) result.toJson()],
  };

  static const _mode = kReleaseMode
      ? 'release'
      : kProfileMode
      ? 'profile'
      : 'debug';

  @override
  Widget build(BuildContext context) {
    final running = _run != null;
    return DebugSectionCard(
      kicker: 'DEVICE BENCHMARK · SYNTHETIC INPUT',
      title: '本机基准',
      icon: FLucideIcons.gauge,
      tone: DebugTone.ai,
      trailing: running
          ? DebugBadge(label: '$_done / $_stages', tone: DebugTone.ai)
          : null,
      children: [
        const DebugNoticeStrip(
          message:
              '合成内容测推理线程与长度、向量库规模和公开题。'
              '语义搜索启用时，再用同一批题计时本机资料库。期间会占满处理器，约需一分钟。',
          tone: DebugTone.neutral,
        ),
        if (kDebugMode) ...[
          const SizedBox(height: 8),
          const DebugNoticeStrip(
            message: '当前是调试构建，扫描耗时会明显偏高，请以发布版为准。',
            tone: DebugTone.warn,
          ),
        ],
        const SizedBox(height: 10),
        group([
          EditorialButton(
            key: const Key('semantic_benchmark_run'),
            label: !running
                ? '运行基准'
                : _stopping
                ? '正在停止…'
                : '停止',
            icon: running ? FLucideIcons.square : FLucideIcons.play,
            compact: true,
            variant: running
                ? EditorialButtonVariant.subtle
                : EditorialButtonVariant.ai,
            onPressed: _stopping && running
                ? null
                : () => unawaited(running ? _stop() : _start()),
          ),
          if (_results.isNotEmpty && !running)
            EditorialButton(
              key: const Key('semantic_benchmark_copy'),
              label: '复制结果 JSON',
              icon: FLucideIcons.copy,
              compact: true,
              variant: EditorialButtonVariant.ghost,
              onPressed: () => unawaited(copySafe(pretty(_json()))),
            ),
        ]),
        if (_error case final error?) ...[
          const SizedBox(height: 10),
          DebugNoticeStrip(message: error, tone: DebugTone.danger),
        ],
        if (_results.isNotEmpty && _indexing) ...[
          const SizedBox(height: 10),
          const DebugNoticeStrip(
            message: '开始时后台正在整理，数字会偏慢。',
            tone: DebugTone.warn,
          ),
        ],
        if (_results.isNotEmpty) ...[
          const SizedBox(height: 8),
          DebugKvLedger(
            entries: [
              for (final result in _results)
                (
                  label: '${result.group.label} · ${result.name}',
                  value: result.summary,
                  tone: null,
                ),
            ],
          ),
        ],
      ],
    );
  }
}
