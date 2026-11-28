import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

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
  String filter = '全部';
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
                  color: tokens.inkTertiary,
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

        // Captured HTTP Ring Buffer
        DebugSectionCard(
          kicker: 'IN-MEMORY RING BUFFER · MAX 100',
          title: 'HTTP 抓包',
          icon: FLucideIcons.activity,
          tone: DebugTone.editorial,
          children: <Widget>[
            StreamBuilder<void>(
              stream: d.debugHub.changes,
              builder: (c, _) {
                final all = d.debugHub.http.toList();
                final swrCount = all.where((t) => t.isSwr).length;
                final errCount = all
                    .where((t) => t.statusCode >= 400 || t.errorMessage != null)
                    .length;
                final probeCount = all.where((t) => t.isDebugProbe).length;
                final filtered = all
                    .where(
                      (t) => switch (filter) {
                        'SWR' => t.isSwr,
                        '异常' => t.statusCode >= 400 || t.errorMessage != null,
                        '探针' => t.isDebugProbe,
                        _ => true,
                      },
                    )
                    .toList();

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (all.isNotEmpty) ...<Widget>[
                      DebugLatencyWaterfallChart(
                        samples: <DebugLatencyBarSample>[
                          for (final t in all)
                            DebugLatencyBarSample(
                              primaryMs: t.networkDurationMs,
                              secondaryMs: t.parseDurationMs,
                              isError:
                                  t.statusCode >= 400 || t.errorMessage != null,
                            ),
                        ],
                        primaryColor: tokens.accentEditorial,
                        secondaryColor: tokens.accentAi,
                        primaryLabel: '网络传输',
                        secondaryLabel: 'Isolate 解析',
                      ),
                      const SizedBox(height: 10),
                    ],
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        DebugFilterPill(
                          label: '全部',
                          count: all.length,
                          selected: filter == '全部',
                          onTap: () => setState(() => filter = '全部'),
                        ),
                        DebugFilterPill(
                          label: 'SWR',
                          count: swrCount,
                          selected: filter == 'SWR',
                          tone: DebugTone.trade,
                          onTap: () => setState(() => filter = 'SWR'),
                        ),
                        DebugFilterPill(
                          label: '异常',
                          count: errCount,
                          selected: filter == '异常',
                          tone: DebugTone.danger,
                          onTap: () => setState(() => filter = '异常'),
                        ),
                        DebugFilterPill(
                          label: '探针',
                          count: probeCount,
                          selected: filter == '探针',
                          tone: DebugTone.ai,
                          onTap: () => setState(() => filter = '探针'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (filtered.isEmpty)
                      const EditorialEmptyState(
                        icon: FLucideIcons.radar,
                        title: '暂无匹配的 HTTP 请求',
                        subtitle:
                            '浏览帖子列表、打开主题或在上方发送一次探针请求，即可实时观测网络与 Isolate 解码耗时。',
                      )
                    else
                      for (final t in filtered) _HttpTraceTile(trace: t),
                  ],
                );
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildProbeVerdict(BuildContext c, DiscuzProbeResult r) {
    final tokens = DejavuThemeTokens.of(c);
    final type = DejavuTypography.of(c);
    final tone = _statusTone(r.statusCode, null);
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

class _HttpTraceTile extends StatefulWidget {
  const _HttpTraceTile({required this.trace});

  final DiscuzHttpTrace trace;

  @override
  State<_HttpTraceTile> createState() => _HttpTraceTileState();
}

class _HttpTraceTileState extends State<_HttpTraceTile> {
  String detailTab = 'headers'; // headers | html | json

  DebugTone _statusTone(int status, String? err) {
    if (err != null || status >= 400 || status == 0) return DebugTone.danger;
    if (status >= 300) return DebugTone.warn;
    return DebugTone.trade;
  }

  @override
  Widget build(BuildContext c) {
    final t = widget.trace;
    final tokens = DejavuThemeTokens.of(c);
    final type = DejavuTypography.of(c);
    final tone = _statusTone(t.statusCode, t.errorMessage);
    final endpoint = t.uri.pathSegments.isEmpty ? '/' : t.uri.pathSegments.last;
    final totalMs = t.networkDurationMs + t.parseDurationMs;

    return DebugDisclosure(
      key: ValueKey(t.id),
      accentTone: tone,
      leading: DebugBadge(
        label: '${t.method} ${t.statusCode}',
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
          if (t.isSwr) const DebugBadge(label: 'SWR', tone: DebugTone.trade),
          if (t.isDebugProbe)
            const DebugBadge(label: 'PROBE', tone: DebugTone.ai),
        ],
      ),
      subtitle: Text(
        '网络 ${t.networkDurationMs} ms · 解析 ${t.parseDurationMs} ms · ${formatDebugClock(t.timestamp)}',
        style: type.metaMono.copyWith(fontSize: 11, color: tokens.inkTertiary),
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
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          children: <Widget>[
            Text(
              '耗时拆解 · 网络传输 vs Isolate 解压/GBK/DOM',
              style: type.microCaps.copyWith(fontSize: 9.5),
            ),
            Text(
              '${t.networkDurationMs}ms + ${t.parseDurationMs}ms = ${totalMs}ms',
              style: type.metaMono.copyWith(fontSize: 10.5),
            ),
          ],
        ),
        const SizedBox(height: 6),
        DebugSpectrumBar(
          height: 6,
          segments: <DebugSpectrumSegment>[
            DebugSpectrumSegment(
              value: t.networkDurationMs.toDouble(),
              color: tokens.accentEditorial,
            ),
            DebugSpectrumSegment(
              value: t.parseDurationMs.toDouble(),
              color: tokens.accentAi,
            ),
          ],
        ),
        const SizedBox(height: 10),
        DebugMetricGrid(
          minTileWidth: 128,
          children: <Widget>[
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
        ),
        if (t.errorMessage != null) ...<Widget>[
          const SizedBox(height: 8),
          DebugNoticeStrip(message: t.errorMessage!, tone: DebugTone.danger),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            DebugFilterPill(
              label: '摘要与头',
              selected: detailTab == 'headers',
              onTap: () => setState(() => detailTab = 'headers'),
            ),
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
        if (detailTab == 'headers')
          DebugKvLedger(
            entries: [
              (label: 'URI（脱敏）', value: t.uri.toString(), tone: null),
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
        else if (detailTab == 'html')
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
            content: pretty(t.toJson()),
            maxHeight: 220,
          ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: DebugCopyButton(
            value: t.redactedCurl,
            label: '复制脱敏 cURL',
            copiedLabel: '已复制 cURL',
          ),
        ),
      ],
    );
  }
}
