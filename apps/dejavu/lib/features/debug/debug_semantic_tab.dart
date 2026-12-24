import 'dart:async';
import 'dart:io';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ocr_service.dart' show OcrRuntimeInfo, inspectOcrRuntime;
import '../../core/semantic/model.dart';
import '../../core/semantic_service.dart';
import '../settings/semantic_status.dart';
import 'debug_semantic_benchmark.dart';
import 'debug_semantic_explain.dart';
import 'debug_semantic_log.dart';
import 'debug_widgets.dart';

/// Everything about the index that may leave the device: no query, no text.
Map<String, Object?> semanticDebugJson(
  SemanticService service, {
  SemanticIndexReport? index,
}) => {
  'phase': service.phase.name,
  'onlyCharging': service.onlyCharging,
  'model': semanticModelId,
  'listed': service.total,
  'remaining': service.remaining,
  'error': ?service.error,
  if (index != null)
    'index': {
      'identity': index.identity,
      'documents': _byName(index.documents),
      'skipped': _byName(index.skipped),
      'vectors': _byName(index.vectors),
      'longest': index.longest,
      'bytes': index.bytes,
      'freeBytes': index.freeBytes,
      'loadedVectors': index.loaded,
    },
  'diagnostics': service.diagnostics.toJson(),
};

Map<String, int> _byName(Map<SemanticKind, int> counts) => {
  for (final MapEntry(:key, :value) in counts.entries) key.name: value,
};

int _sum(Map<SemanticKind, int> counts) =>
    counts.values.fold(0, (sum, count) => sum + count);

/// Embedding engine, index health, one search taken apart, recent timings and
/// a benchmark for this device.
class DebugSemanticTab extends ConsumerStatefulWidget {
  const DebugSemanticTab({super.key});

  @override
  ConsumerState<DebugSemanticTab> createState() => _DebugSemanticTabState();
}

class _DebugSemanticTabState extends ConsumerState<DebugSemanticTab> {
  late final Future<OcrRuntimeInfo> _runtime = inspectOcrRuntime();
  late final SemanticService _service = ref.read(semanticServiceProvider);
  late final Listenable _changes = Listenable.merge([
    _service,
    _service.diagnostics,
  ]);
  late Future<SemanticIndexReport?> _index = _service.inspectIndex();
  Object? _seenPass, _seenSearch;

  @override
  void initState() {
    super.initState();
    _seenPass = _service.diagnostics.passes.firstOrNull;
    _seenSearch = _service.diagnostics.searches.firstOrNull;
    _service.diagnostics.addListener(_afterWork);
  }

  @override
  void dispose() {
    _service.diagnostics.removeListener(_afterWork);
    super.dispose();
  }

  /// A pass changes the contents, a search reads the vectors into memory.
  void _afterWork() {
    final pass = _service.diagnostics.passes.firstOrNull;
    final search = _service.diagnostics.searches.firstOrNull;
    if (identical(pass, _seenPass) && identical(search, _seenSearch)) return;
    _seenPass = pass;
    _seenSearch = search;
    _refresh();
  }

  void _refresh() => setState(() {
    _index = _service.inspectIndex();
  });

  Future<void> _release() async {
    await _service.releaseWorker();
    if (mounted) _refresh();
  }

  Future<void> _copy() async {
    SemanticIndexReport? index;
    try {
      index = await _index;
    } catch (_) {
      // The rest is still worth copying.
    }
    await copySafe(pretty(semanticDebugJson(_service, index: index)));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _changes,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _engine(context),
        DebugSemanticExplainCard(service: _service),
        DebugSemanticBenchmarkCard(service: _service),
        if (_service.diagnostics.searches case final searches
            when searches.isNotEmpty)
          DebugSemanticSearchLog(searches),
        if (_service.diagnostics.passes case final passes
            when passes.isNotEmpty)
          DebugSemanticPassLog(passes),
      ],
    ),
  );

  Widget _engine(BuildContext context) {
    final status = semanticStatusSummary(_service);
    return DebugSectionCard(
      kicker: 'ON-DEVICE EMBEDDING · INDEX HEALTH',
      title: 'Embedding 引擎与索引',
      icon: FLucideIcons.textSearch,
      tone: DebugTone.ai,
      tintedBorder: true,
      trailing: DebugBadge(
        label: status.label,
        tone: _service.error != null
            ? DebugTone.warn
            : _service.phase == SemanticPhase.off
            ? DebugTone.neutral
            : DebugTone.ai,
      ),
      children: <Widget>[
        FutureBuilder<SemanticIndexReport?>(
          future: _index,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return DebugNoticeStrip(
                message: '读取索引失败：${snapshot.error}',
                tone: DebugTone.danger,
              );
            }
            final index = snapshot.data;
            if (index == null) {
              return DebugNoticeStrip(
                message: snapshot.connectionState == ConnectionState.done
                    ? '语义搜索未启用。启用后这里显示索引、检索与整理的诊断。'
                    : '正在读取索引…',
                tone: DebugTone.neutral,
              );
            }
            return _IndexReport(index);
          },
        ),
        const SizedBox(height: 8),
        FutureBuilder<OcrRuntimeInfo>(
          future: _runtime,
          builder: (context, snapshot) => DebugKvLedger(
            entries: [
              (
                label: '模型',
                value: '$semanticModelId · $semanticDimensions 维',
                tone: null,
              ),
              (
                label: 'ONNX Runtime',
                value: switch (snapshot.data) {
                  null => snapshot.hasError ? '检测失败' : '检测中',
                  OcrRuntimeInfo(:final error?) => '检测失败：$error',
                  OcrRuntimeInfo(:final ortVersion) => 'v$ortVersion · CPU',
                },
                tone: null,
              ),
              (
                label: '进程内存',
                value: formatMiB(ProcessInfo.currentRss),
                tone: null,
              ),
            ],
          ),
        ),
        if (_service.error case final error?) ...[
          const SizedBox(height: 8),
          DebugNoticeStrip(message: error, tone: DebugTone.danger),
        ],
        const SizedBox(height: 10),
        group([
          _button('刷新', FLucideIcons.refreshCw, _refresh),
          _button(
            '立即整理',
            FLucideIcons.listRestart,
            // While paused or already running there is nothing to start.
            _service.enabled &&
                    !_service.paused &&
                    _service.phase != SemanticPhase.indexing
                ? _service.reconcileNow
                : null,
          ),
          _button(
            '释放模型',
            FLucideIcons.power,
            _service.enabled ? () => unawaited(_release()) : null,
          ),
          _button('复制诊断 JSON', FLucideIcons.copy, () => unawaited(_copy())),
        ]),
      ],
    );
  }

  Widget _button(String label, IconData icon, VoidCallback? onPressed) =>
      EditorialButton(
        label: label,
        icon: icon,
        compact: true,
        variant: EditorialButtonVariant.ghost,
        onPressed: onPressed,
      );
}

class _IndexReport extends StatelessWidget {
  const _IndexReport(this.index);
  final SemanticIndexReport index;

  @override
  Widget build(BuildContext context) {
    final skipped = _sum(index.skipped);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DebugMetricGrid(
          minTileWidth: 118,
          children: [
            DebugMetricTile(
              label: '已收录',
              value: formatCount(_sum(index.documents)),
              subtitle: '跳过 ${formatCount(skipped)} 条短内容',
              tone: DebugTone.ai,
            ),
            DebugMetricTile(
              label: '向量',
              value: formatCount(_sum(index.vectors)),
              subtitle: '单条最多 ${index.longest} 个',
            ),
            DebugMetricTile(
              label: '索引文件',
              value: formatMiB(index.bytes),
              subtitle: '可复用 ${formatMiB(index.freeBytes)}',
            ),
            DebugMetricTile(
              label: '常驻向量',
              value: formatCount(index.loaded),
              subtitle: index.loaded == 0
                  ? '首次检索时读入'
                  : formatMiB(index.loaded * semanticDimensions),
            ),
          ],
        ),
        const SizedBox(height: 8),
        DebugKvLedger(
          entries: [
            (label: '索引标识', value: index.identity, tone: null),
            for (final kind in SemanticKind.values)
              if ((index.documents[kind] ?? 0) + (index.skipped[kind] ?? 0) > 0)
                (
                  label: kind.label,
                  value:
                      '${formatCount(index.documents[kind] ?? 0)} 条 · '
                      '${formatCount(index.vectors[kind] ?? 0)} 向量',
                  tone: null,
                ),
          ],
        ),
      ],
    );
  }
}
