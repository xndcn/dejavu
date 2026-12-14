import 'dart:convert';
import 'dart:io';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../settings/settings_subpages.dart' show formatStorageBytes;
import 'debug_widgets.dart';

Map<String, Object?> schedulerInfo(SchedulerSnapshot s) => {
  'active': s.activeCount,
  'limit': s.maxConcurrent,
  'userQueue': s.userQueueLength,
  'prefetchQueue': s.prefetchQueueLength,
  'backoffs': s.rateLimitBackoffCount,
  'lastLaunch': s.lastLaunchAt?.toIso8601String(),
};

Future<Map<String, Object?>> environmentInfo(
  AppDependencies deps,
  BuildContext c,
) async {
  final profile = DejavuLayoutProfile.of(c);
  final scale = MediaQuery.textScalerOf(c).scale(1);
  final reduced = MediaQuery.disableAnimationsOf(c);
  final db = await deps.database.customSelect('PRAGMA database_list').get();
  final tool = Platform.isLinux
      ? (Platform.environment['PATH'] ?? '')
            .split(':')
            .any((p) => File('$p/secret-tool').existsSync())
      : null;
  return {
    'os': Platform.operatingSystemVersion,
    'shell': !profile.usesMasterDetail
        ? 'Compact'
        : !profile.usesThreePaneDock
        ? 'Medium'
        : 'Expanded',
    'formFactor': profile.formFactor.name,
    'textScale': scale,
    'disableAnimations': reduced,
    'database': db.first.data['file'],
    'support': deps.supportDirPath,
    'avatars': deps.avatarCache.directory?.path,
    'secret-tool installed': tool,
  };
}

class DebugOverviewTab extends ConsumerStatefulWidget {
  const DebugOverviewTab({super.key});

  @override
  ConsumerState<DebugOverviewTab> createState() => _Overview();
}

class _Overview extends ConsumerState<DebugOverviewTab> {
  late Future<List<(String, int)>> sizes;
  late Future<List<SwrFreshnessEntry>> swr;
  late Future<Map<String, Object?>> environment;
  String status = '';
  DebugTone statusTone = DebugTone.trade;
  DateTime? statusAt;
  bool busy = false;
  bool _initialized = false;

  AppDependencies get deps => ref.read(appDependenciesProvider);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _refresh();
    }
  }

  void _refresh() {
    sizes = _sizes();
    swr = deps.storageInspector.inspectSwrFreshness(deps.adapter.siteId);
    environment = environmentInfo(deps, context);
  }

  Future<List<(String, int)>> _sizes() async {
    final d = deps;
    final stats = await d.storageInspector.listTableStats();
    final avatars = await d.avatarCache.inspectStats();
    final adapter = d.adapter;
    final cookies = adapter is Discuz7Adapter
        ? await adapter.inspectCookies()
        : <CookieMetadataSummary>[];
    return [
      ('Drift · 11 表', stats.fold<int>(0, (v, t) => v + t.estimatedBytes)),
      ('头像磁盘', avatars.totalBytes),
      ('内存图片', PaintingBinding.instance.imageCache.currentSizeBytes),
      ('Cookie 值 · 逻辑大小', cookies.fold<int>(0, (v, c) => v + c.valueLength)),
      (
        'SharedPrefs · JSON 大小',
        utf8
            .encode(
              jsonEncode({
                for (final k in d.prefs.getKeys()) k: d.prefs.get(k),
              }),
            )
            .length,
      ),
    ];
  }

  Future<void> run(
    String label,
    Future<String> Function() work, {
    bool confirm = true,
  }) async {
    if (confirm && !await confirmDebug(context, label) || !mounted) return;
    setState(() => busy = true);
    try {
      final result = await work();
      status = result;
      statusTone = result.contains('需要登录') ? DebugTone.warn : DebugTone.trade;
      statusAt = DateTime.now();
    } catch (e) {
      status = e.toString();
      statusTone = DebugTone.danger;
      statusAt = DateTime.now();
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          _refresh();
        });
      }
    }
  }

  @override
  Widget build(BuildContext c) {
    final d = deps;
    final tokens = DejavuThemeTokens.of(c);
    final type = DejavuTypography.of(c);
    final settings = ref.watch(appSettingsProvider);
    final spectrumColors = <Color>[
      tokens.accentPrimary,
      tokens.semanticWarning,
      tokens.accentAi,
      tokens.semanticPositive,
      tokens.inkMuted,
    ];

    final schedulerCard = DebugSectionCard(
      kicker: 'CONCURRENCY & PREFETCH',
      title: '请求调度与预取',
      icon: FLucideIcons.zap,
      tone: DebugTone.editorial,
      trailing: StreamBuilder<SchedulerSnapshot>(
        stream: d.scheduler.snapshots,
        builder: (c, _) => DebugSlotMeter(
          active: d.scheduler.snapshot.activeCount,
          capacity: d.scheduler.snapshot.maxConcurrent,
        ),
      ),
      children: <Widget>[
        StreamBuilder<SchedulerSnapshot>(
          stream: d.scheduler.snapshots,
          builder: (c, _) => StreamBuilder<void>(
            stream: d.prefetcher.inFlightChanges,
            builder: (c, _) {
              final snap = d.scheduler.snapshot;
              final inFlight = d.prefetcher.inFlightKeys;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  DebugMetricGrid(
                    minTileWidth: 118,
                    children: <Widget>[
                      DebugMetricTile(
                        label: '活跃并发',
                        value: '${snap.activeCount} / ${snap.maxConcurrent}',
                        tone: snap.activeCount > 0
                            ? DebugTone.editorial
                            : DebugTone.neutral,
                      ),
                      DebugMetricTile(
                        label: '排队任务',
                        value:
                            '${snap.userQueueLength} U · ${snap.prefetchQueueLength} P',
                        subtitle: 'User / Prefetch',
                      ),
                      DebugMetricTile(
                        label: '429 退避',
                        value: '${snap.rateLimitBackoffCount}',
                        tone: snap.rateLimitBackoffCount > 0
                            ? DebugTone.warn
                            : DebugTone.trade,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DebugKvLedger(
                    entries: [
                      (
                        label: '最近发包时刻',
                        value: snap.lastLaunchAt == null
                            ? '尚未触发'
                            : formatDebugClock(snap.lastLaunchAt!),
                        tone: null,
                      ),
                      (
                        label: 'Prefetcher 去重中',
                        value: inFlight.isEmpty ? '空闲' : '${inFlight.length} 项',
                        tone: inFlight.isEmpty
                            ? DebugTone.neutral
                            : DebugTone.ai,
                      ),
                    ],
                  ),
                  if (inFlight.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        for (final key in inFlight)
                          DebugBadge(
                            label: key,
                            tone: DebugTone.ai,
                            pill: false,
                          ),
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );

    final maintenanceCard = DebugSectionCard(
      kicker: 'SAFE OPERATIONS ONLY',
      title: '维护',
      icon: FLucideIcons.slidersHorizontal,
      tone: DebugTone.editorial,
      trailing: const DebugBadge(
        label: '保护用户资产',
        icon: FLucideIcons.shieldCheck,
        tone: DebugTone.trade,
      ),
      children: <Widget>[
        Text(
          '实时体检与缓存维护（受保护表只读不删）',
          style: type.quoteBody.copyWith(fontSize: 12, color: tokens.inkMuted),
        ),
        const SizedBox(height: 10),
        group([
          action(
            '验证登录态',
            busy
                ? null
                : () => run(
                    '验证登录态',
                    () async => (await d.adapter.restoreSession()) == null
                        ? '需要登录'
                        : '会话有效',
                    confirm: false,
                  ),
            icon: FLucideIcons.shieldCheck,
            variant: EditorialButtonVariant.primary,
          ),
          action('刷新', () => setState(_refresh), icon: FLucideIcons.refreshCw),
        ]),
        const SizedBox(height: 10),
        Divider(height: 1, color: tokens.borderSubtle),
        const SizedBox(height: 10),
        group([
          for (final item in <(String, IconData, Future<String> Function())>[
            (
              '执行容量淘汰',
              FLucideIcons.hardDrive,
              () async => '已淘汰 ${await d.cacheEvictor.evictIfNeeded()} 帖',
            ),
            (
              '清理历史快照',
              FLucideIcons.clock,
              () async {
                await d.historyPruner.prune(
                  DateTime.now(),
                  preserveUsageLedger: true,
                );
                return '历史快照已清理';
              },
            ),
            (
              '执行头像限额',
              FLucideIcons.user,
              () async {
                await d.avatarCache.enforceCap();
                return '头像限额已检查';
              },
            ),
            (
              '清空内存图片',
              FLucideIcons.image,
              () async {
                PaintingBinding.instance.imageCache.clear();
                PaintingBinding.instance.imageCache.clearLiveImages();
                return '图片缓存已清空';
              },
            ),
          ])
            action(
              item.$1,
              busy ? null : () => run(item.$1, item.$3),
              icon: item.$2,
            ),
        ]),
        if (status.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          DebugNoticeStrip(
            message: statusAt == null
                ? status
                : '${formatDebugClock(statusAt!)} · $status',
            tone: statusTone,
          ),
        ],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Executive Telemetry Strip
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: StreamBuilder<SchedulerSnapshot>(
            stream: d.scheduler.snapshots,
            builder: (c, _) {
              final snap = d.scheduler.snapshot;
              return DebugResult(sizes, (rows) {
                final total = rows.fold<int>(0, (a, b) => a + b.$2);
                final driftBytes = rows.isEmpty ? 0 : rows.first.$2;
                return DebugMetricGrid(
                  children: <Widget>[
                    DebugMetricTile(
                      label: '本地总存储',
                      value: formatStorageBytes(total),
                      subtitle: 'Drift ${formatStorageBytes(driftBytes)}',
                      icon: FLucideIcons.hardDrive,
                      tone: DebugTone.editorial,
                    ),
                    DebugMetricTile(
                      label: '调度器并发',
                      value: '${snap.activeCount} / ${snap.maxConcurrent}',
                      subtitle:
                          '队列 ${snap.userQueueLength + snap.prefetchQueueLength} · 退避 ${snap.rateLimitBackoffCount}',
                      icon: FLucideIcons.zap,
                      tone: snap.rateLimitBackoffCount > 0
                          ? DebugTone.warn
                          : DebugTone.neutral,
                    ),
                    DebugMetricTile(
                      label: 'AI 追踪环',
                      value: '${d.debugHub.ai.length} / 30',
                      subtitle: 'HTTP ${d.debugHub.http.length} / 100',
                      icon: FLucideIcons.sparkles,
                      tone: DebugTone.ai,
                    ),
                    DebugMetricTile(
                      label: '密钥后端',
                      value: settings.secretFallbackMode.name,
                      subtitle: settings.secureStorageFailed
                          ? '密钥环不可用'
                          : '状态正常',
                      icon: FLucideIcons.lock,
                      tone: settings.secureStorageFailed
                          ? DebugTone.warn
                          : DebugTone.trade,
                    ),
                  ],
                );
              });
            },
          ),
        ),

        // 5-Layer Storage Distribution Card
        DebugSectionCard(
          kicker: 'FIVE-LAYER STORAGE SPECTRUM',
          title: '本地存储分布',
          icon: FLucideIcons.database,
          tone: DebugTone.editorial,
          trailing: const DebugBadge(
            label: '200 MiB 自动淘汰上限',
            tone: DebugTone.neutral,
          ),
          children: <Widget>[
            DebugResult(sizes, (rows) {
              final total = rows.fold<int>(0, (a, b) => a + b.$2);
              final driftBytes = rows.isEmpty ? 0 : rows.first.$2;
              const capBytes = 200 * 1024 * 1024;
              final quotaPct = (driftBytes * 100 / capBytes).clamp(0.0, 100.0);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    children: <Widget>[
                      Text(
                        '5 层存储占比频谱',
                        style: type.microCaps.copyWith(fontSize: 9.5),
                      ),
                      Text(
                        '总计 ${formatStorageBytes(total)}',
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  DebugSpectrumBar(
                    height: 9,
                    segments: <DebugSpectrumSegment>[
                      for (var i = 0; i < rows.length; i++)
                        DebugSpectrumSegment(
                          value: rows[i].$2.toDouble(),
                          color: spectrumColors[i % spectrumColors.length],
                          label: rows[i].$1,
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    children: <Widget>[
                      Text(
                        '数据库容量水位',
                        style: type.microCaps.copyWith(fontSize: 9.5),
                      ),
                      Text(
                        '${quotaPct.toStringAsFixed(2)}% / 200 MiB',
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: quotaPct > 80
                              ? tokens.semanticWarning
                              : tokens.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  DebugRulerGauge(
                    fraction: quotaPct / 100.0,
                    color: quotaPct > 80
                        ? tokens.semanticWarning
                        : tokens.accentPrimary,
                  ),
                  const SizedBox(height: 12),
                  for (var i = 0; i < rows.length; i++) ...<Widget>[
                    if (i > 0) Divider(height: 1, color: tokens.borderSubtle),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color:
                                      spectrumColors[i % spectrumColors.length],
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                rows[i].$1,
                                style: type.uiLabel.copyWith(fontSize: 12.5),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                formatStorageBytes(rows[i].$2),
                                style: type.metaMono.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: tokens.inkPrimary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                width: 44,
                                child: Text(
                                  total == 0
                                      ? '0.0%'
                                      : '${(rows[i].$2 * 100 / total).toStringAsFixed(1)}%',
                                  textAlign: TextAlign.right,
                                  style: type.metaMono.copyWith(
                                    fontSize: 11,
                                    color: tokens.inkMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              );
            }),
          ],
        ),

        // Scheduler + Maintenance Split
        LayoutBuilder(
          builder: (context, box) {
            if (box.maxWidth >= 660) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(child: schedulerCard),
                  const SizedBox(width: 12),
                  Expanded(child: maintenanceCard),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[schedulerCard, maintenanceCard],
            );
          },
        ),

        // SWR Freshness
        DebugSectionCard(
          kicker: 'REVALIDATION POLICY',
          title: 'SWR 新鲜度',
          icon: FLucideIcons.clock,
          tone: DebugTone.editorial,
          children: <Widget>[
            DebugResult(swr, (rows) {
              if (rows.isEmpty) {
                return const EditorialEmptyState(
                  icon: FLucideIcons.clock,
                  title: '暂无缓存页记录',
                  subtitle: '浏览版块列表或帖子正文后，这里将实时呈现各页 TTL 新鲜度。',
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (var i = 0; i < rows.length; i++) ...<Widget>[
                    if (i > 0) Divider(height: 1, color: tokens.borderSubtle),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Wrap(
                            spacing: 7,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: <Widget>[
                              DebugBadge(
                                label: rows[i].stale ? 'STALE' : 'FRESH',
                                tone: rows[i].stale
                                    ? DebugTone.warn
                                    : DebugTone.trade,
                                dot: true,
                              ),
                              Text(
                                rows[i].key,
                                style: type.metaMono.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: tokens.inkPrimary,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            '${formatDebugClock(rows[i].fetchedAt)} · TTL ${rows[i].remainingSeconds == null ? '∞' : '${rows[i].remainingSeconds}s'}',
                            style: type.metaMono.copyWith(
                              fontSize: 11,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              );
            }),
          ],
        ),

        // Environment Diagnostics
        DebugSectionCard(
          kicker: 'RUNTIME & PATHS',
          title: '运行环境',
          icon: FLucideIcons.info,
          tone: DebugTone.neutral,
          children: <Widget>[
            DebugResult(environment, (e) {
              final merged = <String, Object?>{
                ...e,
                '密钥存储': settings.secretFallbackMode.name,
                '密钥环失败': settings.secureStorageFailed,
              };
              final secretTool = e['secret-tool installed'];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  DebugKvLedger(
                    entries: [
                      (label: '操作系统', value: '${e['os'] ?? '—'}', tone: null),
                      (
                        label: '自适应壳层档位',
                        value: '${e['shell'] ?? '—'}',
                        tone: DebugTone.editorial,
                      ),
                      (
                        label: '字号缩放 / 减弱动效',
                        value:
                            '${(e['textScale'] as num?)?.toStringAsFixed(2) ?? '1.00'}x · ${e['disableAnimations'] == true ? '减弱动效' : '标准动效'}',
                        tone: null,
                      ),
                      (
                        label: '密钥后端模式',
                        value: settings.secretFallbackMode.name,
                        tone: settings.secureStorageFailed
                            ? DebugTone.warn
                            : DebugTone.trade,
                      ),
                      if (secretTool != null)
                        (
                          label: 'Linux secret-tool',
                          value: secretTool == true ? '已安装可用' : '未检测到',
                          tone: secretTool == true
                              ? DebugTone.trade
                              : DebugTone.warn,
                        ),
                      (
                        label: '数据库文件',
                        value: '${e['database'] ?? 'in-memory'}',
                        tone: null,
                      ),
                      (
                        label: '支持目录',
                        value: '${e['support'] ?? '—'}',
                        tone: null,
                      ),
                      (
                        label: '头像目录',
                        value: '${e['avatars'] ?? '—'}',
                        tone: null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: DebugCopyButton(
                      value: pretty(merged),
                      label: '复制环境 JSON',
                    ),
                  ),
                ],
              );
            }),
          ],
        ),
      ],
    );
  }
}
