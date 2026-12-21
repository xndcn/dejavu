import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/debug/debug_hub.dart';
import '../../core/debug/image_trace.dart';
import '../../core/providers.dart';
import '../settings/settings_subpages.dart' show formatStorageBytes;
import 'debug_widgets.dart';

class DebugNetworkProbeTab extends ConsumerStatefulWidget {
  const DebugNetworkProbeTab({super.key});

  @override
  ConsumerState<DebugNetworkProbeTab> createState() => _Network();
}

class _Network extends ConsumerState<DebugNetworkProbeTab> {
  final path = TextEditingController(text: 'forumdisplay.php?fid=2');
  DiscuzProbeResult? probeResult;
  String? probeError;
  bool busy = false;

  static const List<({String label, String path})> _presets = [
    (label: '帖子页', path: 'viewthread.php?tid=1'),
    (label: '版块列表', path: 'forumdisplay.php?fid=2'),
    (label: '成员空间', path: 'space.php?uid=1'),
  ];

  @override
  void dispose() {
    path.dispose();
    super.dispose();
  }

  Future<void> probe(Discuz7Adapter adapter) async {
    setState(() {
      busy = true;
      probeError = null;
    });
    try {
      final r = await adapter.debugProbe(path.text);
      if (mounted) {
        setState(() => probeResult = r);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          probeResult = null;
          probeError = e.toString();
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  DebugTone _statusTone(int status, String? err) {
    if (err != null || status >= 400 || status == 0) return DebugTone.danger;
    if (status >= 300) return DebugTone.warn;
    return DebugTone.trade;
  }

  @override
  Widget build(BuildContext c) {
    final d = ref.watch(appDependenciesProvider);
    final adapter = d.adapter;
    final tokens = DejavuThemeTokens.of(c);
    final type = DejavuTypography.of(c);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Active Same-Origin Probe Card
        DebugSectionCard(
          kicker: 'SAME-ORIGIN PROBE · NO CACHE WRITE',
          title: '主动 GET 探针',
          icon: FLucideIcons.radar,
          tone: DebugTone.editorial,
          tintedBorder: true,
          trailing: const DebugBadge(
            label: '仅允许同源路径',
            icon: FLucideIcons.shieldCheck,
            tone: DebugTone.neutral,
          ),
          children: <Widget>[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final preset in _presets)
                  DebugFilterPill(
                    label: preset.label,
                    selected: path.text.trim() == preset.path,
                    onTap: () => setState(() => path.text = preset.path),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            DebugInputField(
              label: '同源路径',
              hint: 'viewthread.php?tid=... 或 forumdisplay.php?fid=2',
              controller: path,
              icon: FLucideIcons.link,
              mono: true,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                if (adapter is Discuz7Adapter && !busy) {
                  probe(adapter);
                }
              },
            ),
            const SizedBox(height: 10),
            group([
              action(
                busy ? '请求中…' : '发送探针',
                adapter is Discuz7Adapter && !busy
                    ? () => probe(adapter)
                    : null,
                icon: FLucideIcons.play,
                variant: EditorialButtonVariant.primary,
              ),
              Text(
                '走真实 CookieJar + Gzip/GBK Isolate 解码 + PageGuard，不污染业务缓存',
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: tokens.inkMuted,
                ),
              ),
            ]),
            if (probeError != null) ...<Widget>[
              const SizedBox(height: 10),
              DebugNoticeStrip(message: probeError!, tone: DebugTone.danger),
            ],
            if (probeResult case final r?) ...<Widget>[
              const SizedBox(height: 10),
              _buildProbeVerdict(c, r),
            ],
          ],
        ),

        _HttpCapture(d.debugHub),
      ],
    );
  }

  Widget _buildProbeVerdict(BuildContext c, DiscuzProbeResult r) {
    final tokens = DejavuThemeTokens.of(c);
    final type = DejavuTypography.of(c);
    final tone = r.pageGuardSummary == 'authRequired' && r.statusCode == 200
        ? DebugTone.warn
        : _statusTone(r.statusCode, null);
    final savedPct = r.decodedBytes > 0 && r.compressedBytes < r.decodedBytes
        ? ((1 - r.compressedBytes / r.decodedBytes) * 100).toStringAsFixed(0)
        : null;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: debugTonePalette(c, tone).border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 6,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              DebugBadge(label: 'HTTP ${r.statusCode}', tone: tone),
              DebugBadge(label: r.pageGuardSummary, tone: DebugTone.neutral),
              DebugBadge(
                label:
                    '${formatStorageBytes(r.compressedBytes)} → ${formatStorageBytes(r.decodedBytes)}${savedPct == null ? '' : ' (-$savedPct%)'}',
                tone: DebugTone.editorial,
              ),
              if (r.threadCount != null)
                DebugBadge(label: '${r.threadCount} 主题', tone: DebugTone.trade),
              if (r.postCount != null)
                DebugBadge(label: '${r.postCount} 楼层', tone: DebugTone.trade),
              if (r.validationErrors != null)
                DebugBadge(
                  label: r.validationErrors == 0
                      ? 'IR 校验 0 错'
                      : 'IR 警告 ${r.validationErrors}',
                  tone: r.validationErrors == 0
                      ? DebugTone.trade
                      : DebugTone.warn,
                ),
              if (r.memberId != null)
                DebugBadge(label: 'uid=${r.memberId}', tone: DebugTone.ai),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            r.summary,
            style: type.metaMono.copyWith(color: tokens.inkPrimary),
          ),
        ],
      ),
    );
  }
}

// Merge only for display. Each source keeps its own history and privacy rules.
class _Capture {
  _Capture.forum(DiscuzHttpTrace t)
    : forum = t,
      image = null,
      timestamp = t.timestamp,
      sample = DebugLatencyBarSample(
        primaryMs: t.networkDurationMs,
        secondaryMs: t.parseDurationMs,
        isError:
            t.statusCode == 0 || t.statusCode >= 400 || t.errorMessage != null,
      );

  _Capture.image(ImageTrace t)
    : forum = null,
      image = t,
      timestamp = t.timestamp,
      sample = DebugLatencyBarSample(
        primaryMs: t.duration(ImageStage.headers) + t.duration(ImageStage.body),
        secondaryMs:
            t.duration(ImageStage.queue) +
            t.duration(ImageStage.prepare) +
            t.duration(ImageStage.verify) +
            t.duration(ImageStage.publish),
        isError: t.failure != null,
      );

  final DateTime timestamp;
  final DiscuzHttpTrace? forum;
  final ImageTrace? image;
  final DebugLatencyBarSample sample;

  bool get inChart =>
      image == null ||
      image!.result == ImageResult.ready ||
      image!.result == ImageResult.failed;

  Iterable<HttpTiming> get timings sync* {
    if (forum?.timing case final t?) yield t;
    for (final attempt in image?.attempts ?? const <ImageAttempt>[]) {
      yield attempt.timing;
    }
  }

  Iterable<ConnectionTiming> get hops => timings.expand((t) => t.connections);
  Set<String> get ids => hops.map((h) => h.connectionId).nonNulls.toSet();
  String? get protocolBadge {
    final p = timings
        .expand((t) => t.protocols)
        .map((v) => v == '2' || v == '2.0' ? 'H2' : 'HTTP/$v')
        .toSet();
    return p.isEmpty ? null : p.join(' / ');
  }

  bool matches(String filter) => switch (filter) {
    'HTTP/2' => timings.any(
      (t) => t.protocols.any((v) => v == '2' || v == '2.0'),
    ),
    'HTTP/1.1' => timings.any((t) => t.protocols.contains('1.1')),
    '论坛' => forum != null,
    '图片' => image != null,
    '缩略图' => image?.thumbnail == true,
    '原图' => image?.thumbnail == false,
    '异常' => sample.isError,
    '失败或重试' => image?.abnormal == true,
    '耗时 ≥ 1 秒' => image?.slow ?? sample.totalMs >= 1000,
    'SWR' => forum?.isSwr == true,
    '探针' => forum?.isDebugProbe == true,
    _ => true,
  };
}

class _HttpCapture extends StatefulWidget {
  const _HttpCapture(this.hub);
  final DebugHub hub;

  @override
  State<_HttpCapture> createState() => _HttpCaptureState();
}

class _HttpCaptureState extends State<_HttpCapture> {
  static const _filters = ['全部', '论坛', '图片', 'SWR', '异常', '探针'];
  static const _imageFilters = ['全部图片', '缩略图', '原图', '失败或重试', '耗时 ≥ 1 秒'];
  String filter = '全部';
  String protocol = '全部协议';
  String? connection;
  void _focus(String? id) {
    setState(() {
      connection = id;
      filter = '全部';
      imageFilter = '全部图片';
      protocol = '全部协议';
      limit = 20;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || connection != id) return;
      unawaited(Scrollable.ensureVisible(context));
    });
  }

  String imageFilter = '全部图片';
  int limit = 20;
  Timer? _tick;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: widget.hub.changes,
    builder: (context, _) => StreamBuilder<void>(
      stream: widget.hub.images.changes,
      builder: (context, _) => _buildCapture(context),
    ),
  );

  Widget _filterRow(
    List<_Capture> rows,
    List<String> labels,
    String current,
    ValueChanged<String> select,
  ) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final label in labels)
        DebugFilterPill(
          label: label,
          count: rows.where((t) => t.matches(label)).length,
          selected: current == label,
          tone: switch (label) {
            '异常' => DebugTone.danger,
            'SWR' => DebugTone.trade,
            '探针' => DebugTone.ai,
            '失败或重试' || '耗时 ≥ 1 秒' => DebugTone.warn,
            _ => DebugTone.editorial,
          },
          onTap: () => setState(() {
            select(label);
            limit = 20;
          }),
        ),
    ],
  );

  Widget _buildCapture(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final images = widget.hub.images.recent;
    if (images.any((t) => t.result == null)) {
      _tick ??= Timer.periodic(
        const Duration(seconds: 1),
        (_) => setState(() {}),
      );
    } else {
      _tick?.cancel();
      _tick = null;
    }
    final all = [
      for (final t in widget.hub.http) _Capture.forum(t),
      for (final t in images) _Capture.image(t),
    ]..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    final linked = connection == null
        ? all
        : all.where((t) => t.ids.contains(connection)).toList();
    final selected = linked.where((t) => t.matches(filter)).toList();
    final byKind = filter == '图片'
        ? selected.where((t) => t.matches(imageFilter)).toList()
        : selected;
    final filtered = byKind.where((t) => t.matches(protocol)).toList();
    final photos = filtered.map((t) => t.image).nonNulls;
    final copyPhotos = filter == '图片' && photos.isNotEmpty;
    final samples = filtered
        .where((t) => t.inChart)
        .take(28)
        .map((t) => t.sample)
        .toList();
    return DebugSectionCard(
      kicker: 'IN-MEMORY · 论坛与图片各 100 条',
      title: 'HTTP 抓包',
      icon: FLucideIcons.activity,
      tone: DebugTone.editorial,
      children: [
        if (connection case final id?) ...[
          group([
            DebugBadge(
              label: '同连接 $id · ${linked.length} 条',
              tone: DebugTone.editorial,
            ),
            action('清除连接筛选', () => _focus(null)),
          ]),
          const SizedBox(height: 6),
        ],
        _filterRow(linked, _filters, filter, (value) {
          filter = value;
          imageFilter = '全部图片';
        }),
        if (filter == '图片') ...[
          const SizedBox(height: 6),
          _filterRow(
            selected,
            _imageFilters,
            imageFilter,
            (value) => imageFilter = value,
          ),
        ],
        const SizedBox(height: 6),
        _filterRow(
          byKind,
          const ['全部协议', 'HTTP/2', 'HTTP/1.1'],
          protocol,
          (value) => protocol = value,
        ),
        if (samples.isNotEmpty) ...[
          const SizedBox(height: 10),
          DebugLatencyWaterfallChart(
            samples: samples,
            primaryColor: tokens.accentPrimary,
            secondaryColor: tokens.accentAi,
            primaryLabel: photos.isEmpty ? '网络传输' : '响应与传输',
            secondaryLabel: photos.isEmpty ? 'Isolate 解析' : '排队与处理',
          ),
        ],
        const SizedBox(height: 8),
        if (filtered.isEmpty)
          const EditorialEmptyState(
            icon: FLucideIcons.radar,
            title: '暂无匹配的 HTTP 请求',
            subtitle: '打开有图片的帖子或在上方发送探针，查看请求与加载耗时。',
          )
        else ...[
          for (final t in filtered.take(limit))
            _HttpTraceTile(
              key: ValueKey((connection, t.forum ?? t.image)),
              trace: t,
              onConnection: _focus,
            ),
          if (filtered.length > limit || copyPhotos) ...[
            const SizedBox(height: 10),
            group([
              if (filtered.length > limit)
                action('显示更多', () => setState(() => limit += 20)),
              if (copyPhotos)
                DebugCopyButton(
                  label: '复制配图诊断',
                  valueBuilder: () =>
                      pretty([for (final photo in photos) photo.toJson()]),
                ),
            ]),
          ],
        ],
      ],
    );
  }
}

class _HttpTraceTile extends StatefulWidget {
  const _HttpTraceTile({
    required this.trace,
    required this.onConnection,
    super.key,
  });
  final ValueChanged<String> onConnection;

  final _Capture trace;

  @override
  State<_HttpTraceTile> createState() => _HttpTraceTileState();
}

class _HttpTraceTileState extends State<_HttpTraceTile> {
  String detailTab = 'headers'; // headers | html | json

  @override
  Widget build(BuildContext c) {
    final row = widget.trace;
    final t = row.forum;
    final image = row.image;
    final tokens = DejavuThemeTokens.of(c);
    final type = DejavuTypography.of(c);
    final status = t?.statusCode ?? image?.status;
    final tone = switch (status) {
      _ when row.sample.isError => DebugTone.danger,
      _ when t?.pageGuardSummary == 'authRequired' => DebugTone.warn,
      _ when image?.result == ImageResult.cancelled => DebugTone.neutral,
      null => DebugTone.neutral,
      >= 300 => DebugTone.warn,
      _ => DebugTone.trade,
    };
    final endpoint =
        image?.host ??
        (t!.uri.pathSegments.isEmpty ? '/' : t.uri.pathSegments.last);
    final first = row.sample.primaryMs;
    final second = row.sample.secondaryMs;
    final totalMs = row.sample.totalMs;
    final cached = image?.result == ImageResult.cached;
    final httpError = status != null && status >= 400;
    final subtitle = image == null
        ? '网络 $first ms · 解析 $second ms'
        : [
            if (!cached) '排队 ${image.duration(ImageStage.queue)} ms',
            if (!cached) '传输 $first ms',
            if (image.threadId != null) '帖 ${image.threadId}',
            if (!httpError && image.failure != null) image.failure!,
          ].join(' · ');

    return DebugDisclosure(
      key: ObjectKey(t ?? image),
      accentTone: tone,
      leading: DebugBadge(
        label: switch (status) {
          null => image?.outcome ?? '无响应',
          0 => switch (t?.timing?.errorType) {
            'connectionTimeout' || 'receiveTimeout' || 'sendTimeout' => '超时',
            'cancel' => '已取消',
            _ => '无响应',
          },
          _ => '${t?.method ?? 'GET'} $status',
        },
        tone: tone,
        pill: false,
      ),
      title: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(
            endpoint,
            style: type.metaMono.copyWith(
              fontWeight: FontWeight.w600,
              color: tokens.inkPrimary,
            ),
          ),
          if (row.protocolBadge case final protocol?)
            DebugBadge(label: protocol, tone: DebugTone.neutral),
          if (image != null) ...[
            DebugBadge(label: image.kind, tone: DebugTone.editorial),
            if (status != null &&
                !httpError &&
                (image.result != ImageResult.ready ||
                    image.retryReason != null))
              DebugBadge(
                label: image.outcome,
                tone: image.retryReason != null && !row.sample.isError
                    ? DebugTone.warn
                    : tone,
              ),
          ],
          if (t?.isSwr == true)
            const DebugBadge(label: 'SWR', tone: DebugTone.trade),
          if (t?.isDebugProbe == true)
            const DebugBadge(label: 'PROBE', tone: DebugTone.ai),
        ],
      ),
      subtitle: Text(
        [
          ?(image?.currentAttempt?.timing ?? t?.timing)?.cdnPop,
          ?row.hops.lastOrNull?.streamLabel,
          if (subtitle.isNotEmpty) subtitle,
          formatDebugClockMs(row.timestamp),
        ].join(' · '),
        style: type.metaMono.copyWith(fontSize: 11, color: tokens.inkMuted),
      ),
      trailing: Text(
        '${totalMs}ms',
        style: type.metaMono.copyWith(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: tokens.inkSecondary,
        ),
      ),
      details: () => <Widget>[
        if (!cached) ...[
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            children: <Widget>[
              Text(
                image == null
                    ? '耗时拆解 · 网络传输 vs Isolate 解压/GBK/DOM'
                    : '耗时拆解 · 响应与传输 / 排队与处理',
                style: type.microCaps.copyWith(fontSize: 9.5),
              ),
              Text(
                '${first}ms + ${second}ms = ${totalMs}ms',
                style: type.metaMono.copyWith(fontSize: 10.5),
              ),
            ],
          ),
          const SizedBox(height: 6),
          DebugSpectrumBar(
            height: 6,
            segments: <DebugSpectrumSegment>[
              DebugSpectrumSegment(
                value: first.toDouble(),
                color: tokens.accentPrimary,
              ),
              DebugSpectrumSegment(
                value: second.toDouble(),
                color: tokens.accentAi,
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        DebugMetricGrid(
          minTileWidth: 128,
          children: <Widget>[
            if (image != null) ...[
              if (!cached)
                for (final stage in ImageStage.values)
                  if (stage.index <= image.stage.index ||
                      image.duration(stage) > 0)
                    DebugMetricTile(
                      label: stage.label,
                      value: '${image.duration(stage)} ms',
                      tone:
                          stage == ImageStage.headers ||
                              stage == ImageStage.body
                          ? DebugTone.editorial
                          : DebugTone.ai,
                    ),
              DebugMetricTile(
                label: '图片大小',
                value: formatStorageBytes(image.bytes),
                subtitle: image.expectedBytes == null
                    ? null
                    : '共 ${formatStorageBytes(image.expectedBytes!)}',
              ),
              if (image.frameMs case final ms?)
                DebugMetricTile(label: '就绪至正文首帧', value: '$ms ms'),
            ],
            if (t != null) ...[
              DebugMetricTile(
                label: '网络传输',
                value: '${t.networkDurationMs} ms',
                tone: DebugTone.editorial,
              ),
              DebugMetricTile(
                label: 'Isolate 解析',
                value: '${t.parseDurationMs} ms',
                tone: DebugTone.ai,
              ),
              DebugMetricTile(
                label: '传输 → 解码',
                value:
                    '${formatStorageBytes(t.compressedBytes)} → ${formatStorageBytes(t.decodedBytes)}',
                subtitle: t.contentEncoding ?? 'identity',
              ),
              DebugMetricTile(
                label: 'PageGuard',
                value: t.pageGuardSummary,
                tone: t.pageGuardSummary.startsWith('authenticated')
                    ? DebugTone.trade
                    : DebugTone.neutral,
              ),
            ],
          ],
        ),
        if ((t?.errorMessage ?? image?.failure) case final error?) ...[
          const SizedBox(height: 8),
          DebugNoticeStrip(message: error, tone: DebugTone.danger),
        ] else if (t?.isDebugProbe == true &&
            t?.statusCode == 200 &&
            t?.pageGuardSummary == 'authRequired') ...[
          const SizedBox(height: 8),
          const DebugNoticeStrip(
            message: '未识别登录状态，请登录后再检查页面内容。',
            tone: DebugTone.warn,
          ),
        ],
        if (image?.retryReason case final reason?) ...[
          const SizedBox(height: 8),
          DebugNoticeStrip(
            message: '首次$reason。耗时合计两次尝试，字节数为最后一次。',
            tone: DebugTone.warn,
          ),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            DebugFilterPill(
              label: image == null ? '摘要与头' : '图片摘要',
              selected: detailTab == 'headers',
              onTap: () => setState(() => detailTab = 'headers'),
            ),
            if (t != null)
              DebugFilterPill(
                label: '解码 HTML',
                selected: detailTab == 'html',
                onTap: () => setState(() => detailTab = 'html'),
              ),
            DebugFilterPill(
              label: '原始 JSON',
              selected: detailTab == 'json',
              onTap: () => setState(() => detailTab = 'json'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (detailTab == 'headers' && row.hops.isNotEmpty) ...[
          DebugKvLedger(
            entries: [
              for (final hop in row.hops) ...[
                if (hop.healthSummary case final health?)
                  (
                    label: hop.negotiated == '2' ? 'HTTP/2' : '握手',
                    value: health,
                    tone: null,
                  ),
                if (hop.routeSummary case final quality?)
                  (label: '选路', value: quality, tone: null),
              ],
            ],
          ),
          if (row.ids.isNotEmpty) ...[
            group([
              for (final id in row.ids)
                action('查看同连接请求 $id', () => widget.onConnection(id)),
            ]),
            const SizedBox(height: 6),
          ],
        ],
        if (detailTab == 'headers' && image != null)
          DebugKvLedger(
            entries: [
              (label: '图片标识', value: image.key, tone: null),
              (label: '网络', value: image.network.label, tone: null),
              (label: '加载结果', value: image.outcome, tone: tone),
              if (image.retrySummary.isNotEmpty)
                (label: '重试对照', value: image.retrySummary, tone: null),
              if (image.currentAttempt?.timing.rangeSummary case final info?
                  when info.isNotEmpty)
                (label: '响应特征', value: info, tone: null),
              for (final (i, attempt) in image.attempts.indexed)
                (label: '第 ${i + 1} 次', value: attempt.summary, tone: null),
              (
                label: '合并 / 重定向',
                value: '${image.joined} 次合并 · ${image.redirects} 次重定向',
                tone: null,
              ),
            ],
          )
        else if (detailTab == 'headers' && t != null)
          DebugKvLedger(
            entries: [
              (label: 'URI（脱敏）', value: t.uri.toString(), tone: null),
              if (t.timing case final timing?) ...[
                (label: '网络', value: timing.network.label, tone: null),
                if (timing.cdnSummary case final cdn?)
                  (label: 'CDN', value: cdn, tone: null),
                if (timing.summary.isNotEmpty)
                  (label: '连接', value: timing.summary, tone: null),
                if (timing.stallSummary.isNotEmpty)
                  (label: '传输停顿', value: timing.stallSummary, tone: null),
                if (timing.errorType case final error?)
                  (
                    label: '传输异常',
                    value: '$error · ${timing.phase}',
                    tone: null,
                  ),
              ],
              (
                label: '优先级 / 重定向',
                value: '${t.priority} · ${t.redirectCount} 次重定向',
                tone: null,
              ),
              for (final e in t.redactedRequestHeaders.entries)
                (label: 'Req · ${e.key}', value: e.value, tone: null),
              for (final e in t.redactedResponseHeaders.entries)
                (label: 'Res · ${e.key}', value: e.value, tone: null),
            ],
          )
        else if (detailTab == 'html' && t != null)
          DebugCodeWell(
            title: 'DECODED HTML SNIPPET',
            badge: '${t.htmlSnippet.length} chars',
            syntax: DebugSyntaxKind.html,
            content: t.htmlSnippet.isEmpty ? '（空响应体）' : t.htmlSnippet,
            maxHeight: 220,
          )
        else
          DebugCodeWell(
            title: 'TRACE PAYLOAD · REDACTED JSON',
            syntax: DebugSyntaxKind.json,
            content: pretty(t?.toJson() ?? image!.toJson()),
            maxHeight: 220,
          ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: t == null
              ? DebugCopyButton(
                  label: '复制图片记录',
                  valueBuilder: () => pretty(image!.toJson()),
                )
              : DebugCopyButton(
                  value: t.redactedCurl,
                  label: '复制脱敏 cURL',
                  copiedLabel: '已复制 cURL',
                ),
        ),
      ],
    );
  }
}
