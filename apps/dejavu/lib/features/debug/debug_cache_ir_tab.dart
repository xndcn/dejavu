import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/discuz_reparser.dart';
import '../../core/providers.dart';
import '../settings/settings_subpages.dart' show formatStorageBytes;
import 'debug_widgets.dart';

class DebugCacheIrTab extends ConsumerStatefulWidget {
  const DebugCacheIrTab({super.key});

  @override
  ConsumerState<DebugCacheIrTab> createState() => _Cache();
}

class _Cache extends ConsumerState<DebugCacheIrTab> {
  String view = 'Drift 11 表', table = 'post_cache', search = '', message = '';
  DebugTone messageTone = DebugTone.trade;
  int offset = 0;

  AppDependencies get d => ref.read(appDependenciesProvider);
  late Future<List<TableStorageStat>> stats;
  late Future<PagedTableRows> rows;
  PostCacheRow? selected;
  final _inspectorAnchor = GlobalKey();
  final _selectedRowAnchor = GlobalKey();
  int _selectionGeneration = 0;

  void _reveal(GlobalKey anchor) {
    final target = anchor.currentContext;
    if (target != null) {
      unawaited(
        Scrollable.ensureVisible(
          target,
          duration: MediaQuery.disableAnimationsOf(target)
              ? Duration.zero
              : DejavuMotion.standard(target),
        ),
      );
    }
  }

  Future<void> _selectPost(String siteId, String postId) async {
    final generation = ++_selectionGeneration;
    final post = await d.storageInspector.loadPostForInspection(siteId, postId);
    if (!mounted || generation != _selectionGeneration || post == null) return;
    setState(() => selected = post);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && generation == _selectionGeneration) {
        _reveal(_inspectorAnchor);
      }
    });
  }

  static const List<({String label, IconData icon})> _views = [
    (label: 'Drift 11 表', icon: FLucideIcons.database),
    (label: '头像与图片', icon: FLucideIcons.image),
    (label: 'Cookie（脱敏）', icon: FLucideIcons.lock),
    (label: 'SharedPrefs & 密钥状态', icon: FLucideIcons.slidersHorizontal),
  ];

  @override
  void initState() {
    super.initState();
    refresh();
  }

  void refresh() {
    stats = d.storageInspector.listTableStats();
    page();
  }

  void page() {
    _selectionGeneration++;
    selected = null;
    rows = d.storageInspector.queryTableRows(
      table,
      search: search,
      offset: offset,
    );
  }

  Future<void> clear(String label, Future<void> Function() run) async {
    if (!await confirmDebug(context, label) || !mounted) return;
    try {
      await run();
      message = '已完成 · $label';
      messageTone = DebugTone.trade;
    } catch (e) {
      message = e.toString();
      messageTone = DebugTone.danger;
    }
    if (mounted) setState(refresh);
  }

  @override
  Widget build(BuildContext c) {
    final adapter = d.adapter;
    final settings = ref.watch(appSettingsProvider);
    final tokens = DejavuThemeTokens.of(c);
    final type = DejavuTypography.of(c);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final item in _views)
                DebugFilterPill(
                  label: item.label,
                  icon: item.icon,
                  selected: view == item.label,
                  tone: item.label.contains('Cookie')
                      ? DebugTone.trade
                      : DebugTone.editorial,
                  onTap: () => setState(() => view = item.label),
                ),
            ],
          ),
        ),
        if (view == '头像与图片')
          DebugSectionCard(
            kicker: 'DISK & MEMORY IMAGE CACHE',
            title: view,
            icon: FLucideIcons.image,
            tone: DebugTone.editorial,
            children: <Widget>[
              DebugResult(d.avatarCache.inspectStats(), (s) {
                final imgCache = PaintingBinding.instance.imageCache;
                return DebugMetricGrid(
                  children: <Widget>[
                    DebugMetricTile(
                      label: '头像文件数',
                      value: '${s.fileCount} JPG',
                      subtitle: '30d TTL · 500 MiB Cap',
                      icon: FLucideIcons.user,
                      tone: DebugTone.editorial,
                    ),
                    DebugMetricTile(
                      label: '头像磁盘占用',
                      value: formatStorageBytes(s.totalBytes),
                      subtitle: '${s.totalBytes} B',
                      icon: FLucideIcons.hardDrive,
                    ),
                    DebugMetricTile(
                      label: '内存图片张数',
                      value: '${imgCache.currentSize} 张',
                      subtitle: '上限 ${imgCache.maximumSize} 张',
                      icon: FLucideIcons.image,
                    ),
                    DebugMetricTile(
                      label: '内存图片占用',
                      value: formatStorageBytes(imgCache.currentSizeBytes),
                      subtitle: '${imgCache.currentSizeBytes} B',
                      icon: FLucideIcons.zap,
                    ),
                  ],
                );
              }),
              const SizedBox(height: 12),
              group([
                action(
                  '清空头像磁盘缓存',
                  () => clear('清空头像磁盘缓存', () async {
                    await d.avatarCache.clearAll();
                  }),
                  icon: FLucideIcons.trash2,
                ),
                action(
                  '清空内存图片',
                  () => clear('清空内存图片', () async {
                    PaintingBinding.instance.imageCache.clear();
                    PaintingBinding.instance.imageCache.clearLiveImages();
                  }),
                  icon: FLucideIcons.rotateCcw,
                ),
              ]),
            ],
          ),
        if (view == 'Cookie（脱敏）')
          DebugSectionCard(
            kicker: 'PERSIST COOKIE JAR · MASKED',
            title: view,
            icon: FLucideIcons.lock,
            tone: DebugTone.trade,
            trailing: const DebugBadge(
              label: 'REDACTION ACTIVE',
              icon: FLucideIcons.shieldCheck,
              tone: DebugTone.trade,
            ),
            children: <Widget>[
              if (adapter is Discuz7Adapter)
                DebugResult(adapter.inspectCookies(), (cookies) {
                  if (cookies.isEmpty) {
                    return const EditorialEmptyState(
                      icon: FLucideIcons.lock,
                      title: '暂无本地 Cookie',
                      subtitle: '登录 4D4Y 账号后，这里将以脱敏元数据形式展示会话 Cookie 状态。',
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (var i = 0; i < cookies.length; i++) ...<Widget>[
                        if (i > 0)
                          Divider(height: 1, color: tokens.borderHairline),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: <Widget>[
                                  Text(
                                    cookies[i].name,
                                    style: type.metaMono.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: tokens.inkPrimary,
                                    ),
                                  ),
                                  DebugBadge(
                                    label:
                                        '${cookies[i].maskedPreview} (${cookies[i].valueLength})',
                                    tone: DebugTone.trade,
                                  ),
                                  if (cookies[i].httpOnly)
                                    const DebugBadge(
                                      label: 'HttpOnly',
                                      tone: DebugTone.neutral,
                                    ),
                                  if (cookies[i].secure)
                                    const DebugBadge(
                                      label: 'Secure',
                                      tone: DebugTone.ai,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${cookies[i].domain}${cookies[i].path} · expires ${cookies[i].expires?.toLocal().toString() ?? 'Session'}',
                                style: type.metaMono.copyWith(
                                  fontSize: 11,
                                  color: tokens.inkTertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  );
                })
              else
                const EditorialEmptyState(
                  icon: FLucideIcons.lock,
                  title: '当前适配器未提供 Cookie 检查',
                ),
            ],
          ),
        if (view == 'SharedPrefs & 密钥状态')
          DebugSectionCard(
            kicker: 'PREFERENCES & SECRET STORE',
            title: view,
            icon: FLucideIcons.slidersHorizontal,
            tone: DebugTone.editorial,
            trailing: DebugBadge(
              label: settings.apiKey.isEmpty ? '密钥未加载' : '密钥已安全加载',
              icon: FLucideIcons.lock,
              tone: settings.apiKey.isEmpty
                  ? DebugTone.neutral
                  : DebugTone.trade,
            ),
            children: <Widget>[
              DebugMetricGrid(
                minTileWidth: 160,
                children: <Widget>[
                  DebugMetricTile(
                    label: '密钥存储后端',
                    value: settings.secretFallbackMode.name,
                    subtitle: settings.secureStorageFailed
                        ? '系统密钥环不可用'
                        : '安全存储正常',
                    tone: settings.secureStorageFailed
                        ? DebugTone.warn
                        : DebugTone.trade,
                  ),
                  DebugMetricTile(
                    label: 'SharedPreferences 键数',
                    value: '${d.prefs.getKeys().length}',
                    subtitle: '明文字符串值已自动隐藏',
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DebugKvLedger(
                entries: [
                  for (final k in d.prefs.getKeys().toList()..sort())
                    (
                      label: k,
                      value: switch (d.prefs.get(k)) {
                        bool b => b ? 'true' : 'false',
                        num n => '$n',
                        String s => '文本（${s.length} 字符）',
                        _ => '列表',
                      },
                      tone: d.prefs.get(k) is bool
                          ? (d.prefs.get(k) == true
                                ? DebugTone.trade
                                : DebugTone.neutral)
                          : null,
                    ),
                ],
              ),
            ],
          ),
        if (view == 'Drift 11 表') ...<Widget>[
          LayoutBuilder(
            builder: (context, box) {
              final isWide = box.maxWidth >= 740;
              final post = selected;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isWide)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 248, child: _buildWideTableRail(c)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _buildTableRowsPanel(c, topPadding: 0),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    _buildCompactTableDirectory(c),
                    _buildTableRowsPanel(c),
                  ],
                  if (post != null)
                    Column(
                      key: _inspectorAnchor,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: action(
                            '返回所选楼层',
                            () => _reveal(_selectedRowAnchor),
                            icon: FLucideIcons.arrowUp,
                          ),
                        ),
                        _PostInspector(
                          key: ValueKey((
                            post.siteId,
                            post.postId,
                            post.parserVersion,
                            post.contentHash,
                          )),
                          row: post,
                          onRefresh: () async {
                            final fresh = await d.storageInspector
                                .loadPostForInspection(
                                  post.siteId,
                                  post.postId,
                                );
                            if (mounted && identical(selected, post)) {
                              setState(() {
                                refresh();
                                selected = fresh;
                              });
                            }
                          },
                          onClear: () => clear(
                            '清理帖子 ${post.threadId} 的正文与分页',
                            () => d.storageInspector.clearThreadCache(
                              post.siteId,
                              post.threadId,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              );
            },
          ),
        ],
        if (message.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          DebugNoticeStrip(message: message, tone: messageTone),
        ],
      ],
    );
  }

  Widget _buildWideTableRail(BuildContext c) {
    final tokens = DejavuThemeTokens.of(c);
    final type = DejavuTypography.of(c);
    return DejavuSurface(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                FLucideIcons.database,
                size: 13.5,
                color: tokens.accentEditorial,
              ),
              const SizedBox(width: 6),
              Text(
                'DRIFT 11 表目录',
                style: type.microCaps.copyWith(color: tokens.accentEditorial),
              ),
            ],
          ),
          const SizedBox(height: 10),
          DebugResult(stats, (all) {
            final groups = <(String, String, DebugTone)>[
              ('evictable', '可淘汰缓存', DebugTone.editorial),
              ('cache', '运行缓存', DebugTone.neutral),
              ('protected', '受保护资产 · 只读', DebugTone.ai),
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final g in groups) ...<Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 4),
                    child: Text(
                      g.$2,
                      style: type.microCaps.copyWith(
                        fontSize: 9.5,
                        color: g.$3 == DebugTone.neutral
                            ? tokens.inkTertiary
                            : debugTonePalette(c, g.$3).fg,
                      ),
                    ),
                  ),
                  for (final t in all.where((x) => x.category == g.$1))
                    _DriftTableRailItem(
                      stat: t,
                      selected: table == t.tableName,
                      tone: g.$3,
                      onTap: () => setState(() {
                        table = t.tableName;
                        offset = 0;
                        search = '';
                        page();
                      }),
                    ),
                ],
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _buildCompactTableDirectory(BuildContext c) {
    final tokens = DejavuThemeTokens.of(c);
    final type = DejavuTypography.of(c);
    return DebugSectionCard(
      kicker: 'DRIFT SQLITE SCHEMA V${d.database.schemaVersion}',
      title: 'Drift 表目录',
      icon: FLucideIcons.database,
      tone: DebugTone.editorial,
      children: <Widget>[
        DebugResult(stats, (all) {
          final active = all.firstWhere((t) => t.tableName == table);
          final activeTone = switch (active.category) {
            'protected' => DebugTone.ai,
            'evictable' => DebugTone.editorial,
            _ => DebugTone.neutral,
          };
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final t in all)
                    DebugFilterPill(
                      label: t.tableName,
                      count: t.rowCount,
                      icon: t.category == 'protected'
                          ? FLucideIcons.lock
                          : null,
                      selected: table == t.tableName,
                      tone: switch (t.category) {
                        'protected' => DebugTone.ai,
                        'evictable' => DebugTone.editorial,
                        _ => DebugTone.neutral,
                      },
                      onTap: () => setState(() {
                        table = t.tableName;
                        offset = 0;
                        search = '';
                        page();
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              _buildTableSummaryBox(c, active, activeTone, tokens, type),
            ],
          );
        }),
      ],
    );
  }

  Widget _buildTableSummaryBox(
    BuildContext c,
    TableStorageStat active,
    DebugTone activeTone,
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(color: debugTonePalette(c, activeTone).border),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    active.tableName,
                    style: type.metaMono.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: tokens.inkPrimary,
                    ),
                  ),
                  DebugBadge(
                    label: active.category == 'protected'
                        ? '受保护资产 · 只读'
                        : active.category == 'evictable'
                        ? '可淘汰'
                        : '缓存',
                    icon: active.category == 'protected'
                        ? FLucideIcons.shieldCheck
                        : null,
                    tone: activeTone,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${active.description} · ${active.rowCount} 行 · ≈ ${formatStorageBytes(active.estimatedBytes)}',
                style: type.metaMono.copyWith(
                  fontSize: 11.5,
                  color: tokens.inkSecondary,
                ),
              ),
            ],
          ),
          if (!kProtectedTables.contains(table))
            action(
              '清空当前表',
              () => clear('清空 $table', () async {
                await d.storageInspector.clearCacheTable(table);
              }),
              icon: FLucideIcons.trash2,
            ),
        ],
      ),
    );
  }

  Widget _buildTableRowsPanel(BuildContext c, {double topPadding = 12}) {
    final tokens = DejavuThemeTokens.of(c);
    final type = DejavuTypography.of(c);
    return DebugSectionCard(
      topSpacing: topPadding,
      kicker: 'TABLE ROWS · CLICK TO INSPECT',
      title: table,
      icon: FLucideIcons.fileText,
      tone: kProtectedTables.contains(table)
          ? DebugTone.ai
          : DebugTone.editorial,
      trailing: !kProtectedTables.contains(table) && topPadding == 0
          ? action(
              '清空当前表',
              () => clear('清空 $table', () async {
                await d.storageInspector.clearCacheTable(table);
              }),
              icon: FLucideIcons.trash2,
            )
          : (kProtectedTables.contains(table)
                ? const DebugBadge(
                    label: '受保护 · 只读',
                    icon: FLucideIcons.lock,
                    tone: DebugTone.ai,
                  )
                : null),
      children: <Widget>[
        DebugInputField(
          key: ValueKey('search_$table'),
          label: '搜索字段内容',
          hint: '按 tid / post_id / 作者 / 任意字段过滤',
          icon: FLucideIcons.search,
          onChanged: (v) => setState(() {
            search = v;
            offset = 0;
            page();
          }),
        ),
        const SizedBox(height: 10),
        DebugResult(
          rows,
          (r) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    '${offset ~/ 30 + 1} 页 · 共 ${r.total} 行',
                    style: type.metaMono.copyWith(
                      fontWeight: FontWeight.w600,
                      color: tokens.inkSecondary,
                    ),
                  ),
                  group([
                    action(
                      '上一页',
                      offset == 0
                          ? null
                          : () => setState(() {
                              offset -= 30;
                              page();
                            }),
                      icon: FLucideIcons.chevronLeft,
                    ),
                    action(
                      '下一页',
                      offset + 30 >= r.total
                          ? null
                          : () => setState(() {
                              offset += 30;
                              page();
                            }),
                      icon: FLucideIcons.chevronRight,
                    ),
                  ]),
                ],
              ),
              const SizedBox(height: 8),
              if (r.rows.isEmpty)
                const EditorialEmptyState(
                  icon: FLucideIcons.database,
                  title: '当前表无匹配记录',
                  subtitle: '可调整筛选关键词，或先在论坛内浏览页面以生成本地缓存。',
                )
              else
                for (final row in r.rows) _buildRowTile(c, row),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRowTile(BuildContext c, Map<String, Object?> row) {
    final tokens = DejavuThemeTokens.of(c);
    final type = DejavuTypography.of(c);
    final isPost = table == 'post_cache';
    final isSelected =
        isPost &&
        selected?.siteId == row['site_id'] &&
        selected?.postId == row['post_id'];
    final isDeleted =
        isPost && (row['is_deleted'] == 1 || row['is_deleted'] == true);

    return Padding(
      key: isSelected ? _selectedRowAnchor : null,
      padding: const EdgeInsets.only(top: 5),
      child: Material(
        color: isSelected ? tokens.accentEditorialSoft : tokens.bgCanvas,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        child: InkWell(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          onTap: () async {
            unawaited(HapticFeedback.selectionClick());
            if (isPost) {
              await _selectPost(
                row['site_id']! as String,
                row['post_id']! as String,
              );
            } else {
              await showDebugText(c, table, pretty(row));
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(
                color: isSelected
                    ? debugTonePalette(c, DebugTone.editorial).border
                    : tokens.borderHairline,
              ),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        isPost
                            ? '楼层 ${row['floor'] ?? '—'} · ${row['post_id']} · ${row['author_name']}'
                            : DiagnosticText.preview(
                                row.entries
                                    .take(4)
                                    .map((e) => '${e.key}=${e.value}')
                                    .join(' · '),
                                maxBytes: 200,
                              ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: type.metaMono.copyWith(
                          color: isSelected
                              ? tokens.accentEditorial
                              : tokens.inkPrimary,
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      if (isPost) ...<Widget>[
                        const SizedBox(height: 3),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: <Widget>[
                            Text(
                              'tid=${row['thread_id']} · v${row['parser_version']}',
                              style: type.metaMono.copyWith(
                                fontSize: 10.5,
                                color: tokens.inkTertiary,
                              ),
                            ),
                            if (isDeleted)
                              const DebugBadge(
                                label: '已删除',
                                tone: DebugTone.danger,
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  FLucideIcons.chevronRight,
                  size: 14,
                  color: isSelected
                      ? tokens.accentEditorial
                      : tokens.inkTertiary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PostInspector extends ConsumerStatefulWidget {
  const _PostInspector({
    required super.key,
    required this.row,
    required this.onRefresh,
    required this.onClear,
  });

  final PostCacheRow row;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onClear;

  @override
  ConsumerState<_PostInspector> createState() => _PostDetail();
}

class _PostDetail extends ConsumerState<_PostInspector> {
  String? diffStatus;
  bool diffHasChanges = false;
  bool busy = false;
  String paneView = 'all'; // all | html | ir | compressed
  List<
    ({
      String postId,
      List<({String field, String before, String after})> changes,
    })
  >
  diffEntries = [];
  List<(PostCacheRow, ReparsedPost)> pending = [];
  static const parser = DiscuzIsolateReparser();

  Future<void> reparse(bool thread) async {
    final r = widget.row;
    final store = ref.read(appDependenciesProvider).storageInspector;
    setState(() {
      busy = true;
      pending = [];
      diffEntries = [];
      diffStatus = null;
      diffHasChanges = false;
    });
    try {
      final rows = thread ? await store.threadPosts(r.siteId, r.threadId) : [r];
      final results = <(PostCacheRow, ReparsedPost)>[];
      final entries =
          <
            ({
              String postId,
              List<({String field, String before, String after})> changes,
            })
          >[];
      var anyChange = false;
      for (final old in rows) {
        final parsed = await parser.reparse(old.rawHtml);
        results.add((old, parsed));
        final changes = <({String field, String before, String after})>[];
        void compare(String name, Object? before, Object? after) {
          if (before != after) {
            changes.add((field: name, before: '$before', after: '$after'));
          }
        }

        compare(
          'content',
          old.contentJson,
          ContentCodec.encode(parsed.content),
        );
        compare('hash', old.contentHash, parsed.contentHash);
        compare(
          'parser_version',
          old.parserVersion,
          parser.currentParserVersion,
        );
        compare('clientTag', old.clientTag, parsed.clientTag);
        compare(
          'editedAt',
          old.editedAtMs,
          parsed.editedAt?.millisecondsSinceEpoch,
        );
        compare('editNote', old.editNote, parsed.editNote);
        if (changes.isNotEmpty) anyChange = true;
        entries.add((postId: old.postId, changes: changes));
      }
      pending = results;
      diffEntries = entries;
      diffHasChanges = anyChange;
      diffStatus = anyChange
          ? '免网重解析完成（${rows.length} 楼，检测到字段更新，可点击「写回缓存」生效）'
          : '免网重解析完成（${rows.length} 楼，与现有缓存完全一致）';
    } catch (e) {
      diffStatus = e.toString();
      diffHasChanges = false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> apply() async {
    if (!await confirmDebug(context, '将 ${pending.length} 楼重解析结果写回缓存') ||
        !mounted) {
      return;
    }
    setState(() => busy = true);
    final store = ref.read(appDependenciesProvider).storageInspector;
    try {
      await store.db.transaction(() async {
        for (final (r, p) in pending) {
          await store.applyReparsedPost(
            r.siteId,
            r.postId,
            p,
            parser.currentParserVersion,
            expectedHtml: r.rawHtml,
          );
        }
      });
      pending = [];
      diffEntries = [];
      diffStatus = '已写回缓存';
      diffHasChanges = false;
      await widget.onRefresh();
    } catch (e) {
      diffStatus = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final r = widget.row;
    var json = r.contentJson;
    var compressed = 'IR 无法解码';
    var validOk = false;
    int? estTokens;
    late String validation;
    try {
      final post = r.storedPost;
      final issues = post.content.validate();
      validOk = issues.isEmpty;
      validation = validOk ? '通过' : issues.join('\n');
      json = pretty(ContentCodec.toJson(post.content));
      final text = PostCompressor.compress([post]).joinUnits();
      estTokens = const TokenEstimator().estimateText(text);
      compressed = '≈ $estTokens tokens\n$text';
    } catch (error) {
      validation = error.toString();
    }

    final panes =
        <
          ({
            String id,
            String title,
            String content,
            String? badge,
            DebugTone tone,
            DebugSyntaxKind syntax,
          })
        >[
          (
            id: 'html',
            title: 'Raw HTML',
            content: r.rawHtml,
            badge: '${r.rawHtml.length} chars',
            tone: DebugTone.neutral,
            syntax: DebugSyntaxKind.html,
          ),
          (
            id: 'ir',
            title: 'Content IR JSON',
            content: validOk ? json : '/* 校验告警: $validation */\n$json',
            badge: validOk ? 'PASS · v${r.parserVersion}' : 'WARN',
            tone: validOk ? DebugTone.editorial : DebugTone.warn,
            syntax: DebugSyntaxKind.json,
          ),
          (
            id: 'compressed',
            title: 'PostCompressor',
            content: compressed,
            badge: estTokens == null ? null : '≈ $estTokens tok',
            tone: DebugTone.ai,
            syntax: DebugSyntaxKind.plain,
          ),
        ];

    final visiblePanes = paneView == 'all'
        ? panes
        : panes.where((p) => p.id == paneView).toList();

    return DebugSectionCard(
      kicker: 'ONE SOURCE · THREE USES PIPELINE',
      title: '楼层透视 · ${r.postId}',
      icon: FLucideIcons.layoutGrid,
      tone: DebugTone.editorial,
      tintedBorder: true,
      trailing: Wrap(
        spacing: 5,
        runSpacing: 4,
        children: <Widget>[
          DebugBadge(
            label: validOk ? 'IR PASS' : 'IR ERROR',
            tone: validOk ? DebugTone.trade : DebugTone.danger,
          ),
          DebugBadge(
            label: r.isDeleted ? '已删除' : 'v${r.parserVersion}',
            tone: r.isDeleted ? DebugTone.danger : DebugTone.neutral,
          ),
        ],
      ),
      children: <Widget>[
        // Pipeline Flow Ribbon
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: DejavuThemeTokens.of(c).bgCanvas,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            border: Border.all(color: DejavuThemeTokens.of(c).borderHairline),
          ),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              const DebugBadge(label: '1 · Raw HTML', tone: DebugTone.neutral),
              Icon(
                FLucideIcons.arrowRight,
                size: 12,
                color: DejavuThemeTokens.of(c).inkTertiary,
              ),
              DebugBadge(
                label: '2 · Content IR v${r.parserVersion}',
                tone: DebugTone.editorial,
              ),
              Icon(
                FLucideIcons.arrowRight,
                size: 12,
                color: DejavuThemeTokens.of(c).inkTertiary,
              ),
              DebugBadge(
                label: estTokens == null
                    ? '3 · Compressor'
                    : '3 · Compressor (≈$estTokens tok)',
                tone: DebugTone.ai,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        DebugKvLedger(
          entries: [
            (
              label: '归属站点 / 帖子',
              value: '${r.siteId} / tid=${r.threadId}',
              tone: null,
            ),
            (
              label: '拉取时间',
              value: formatDebugClock(
                DateTime.fromMillisecondsSinceEpoch(r.fetchedAtMs),
              ),
              tone: null,
            ),
            (label: 'Content Hash', value: r.contentHash, tone: null),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (c, box) {
            final wells = <Widget>[
              for (final pane in visiblePanes)
                DebugCodeWell(
                  title: pane.title,
                  badge: pane.badge,
                  tone: pane.tone,
                  syntax: pane.syntax,
                  content: pane.content,
                  maxHeight: paneView == 'all' ? 240 : 360,
                ),
            ];
            final sideBySide = box.maxWidth >= 720;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    for (final mode in <(String, String, DebugTone)>[
                      (
                        'all',
                        sideBySide ? '三栏并排' : '上下对照',
                        DebugTone.editorial,
                      ),
                      ('html', '聚焦 HTML', DebugTone.neutral),
                      ('ir', '聚焦 IR', DebugTone.editorial),
                      ('compressed', '聚焦压缩文', DebugTone.ai),
                    ])
                      DebugFilterPill(
                        label: mode.$2,
                        selected: paneView == mode.$1,
                        tone: mode.$3,
                        onTap: () => setState(() => paneView = mode.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                if (visiblePanes.length > 1 && sideBySide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (i, well) in wells.indexed) ...[
                        if (i > 0) const SizedBox(width: 10),
                        Expanded(child: well),
                      ],
                    ],
                  )
                else
                  for (final (i, well) in wells.indexed) ...[
                    if (i > 0) const SizedBox(height: 10),
                    well,
                  ],
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        group([
          action(
            '免网重解析',
            busy ? null : () => reparse(false),
            icon: FLucideIcons.zap,
            variant: EditorialButtonVariant.primary,
          ),
          action(
            '重解析整帖',
            busy ? null : () => reparse(true),
            icon: FLucideIcons.refreshCw,
          ),
          action(
            '清理本帖缓存',
            busy ? null : widget.onClear,
            icon: FLucideIcons.trash2,
          ),
          if (pending.isNotEmpty)
            action(
              '写回缓存',
              busy ? null : apply,
              icon: FLucideIcons.check,
              variant: EditorialButtonVariant.ai,
            ),
        ]),
        if (diffStatus != null) ...<Widget>[
          const SizedBox(height: 10),
          DebugNoticeStrip(
            message: diffStatus!,
            tone: diffHasChanges ? DebugTone.warn : DebugTone.trade,
          ),
        ],
        if (diffEntries.isNotEmpty)
          for (final entry in diffEntries)
            DebugDiffEntryCard(postId: entry.postId, changes: entry.changes),
      ],
    );
  }
}

class _DriftTableRailItem extends StatefulWidget {
  const _DriftTableRailItem({
    required this.stat,
    required this.selected,
    required this.tone,
    required this.onTap,
  });

  final TableStorageStat stat;
  final bool selected;
  final DebugTone tone;
  final VoidCallback onTap;

  @override
  State<_DriftTableRailItem> createState() => _DriftTableRailItemState();
}

class _DriftTableRailItemState extends State<_DriftTableRailItem> {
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
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Material(
          color: widget.selected
              ? palette.bg
              : (_hovered ? tokens.bgSubtle : Colors.transparent),
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: InkWell(
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            onTap: () {
              unawaited(HapticFeedback.selectionClick());
              widget.onTap();
            },
            child: AnimatedContainer(
              duration: DejavuMotion.micro(context),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                border: Border.all(
                  color: widget.selected
                      ? palette.border
                      : (_hovered ? tokens.borderHairline : Colors.transparent),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      if (widget.stat.category == 'protected') ...<Widget>[
                        Icon(
                          FLucideIcons.lock,
                          size: 11,
                          color: widget.selected
                              ? palette.fg
                              : tokens.inkTertiary,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          widget.stat.tableName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.metaMono.copyWith(
                            fontSize: 11.5,
                            fontWeight: widget.selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: widget.selected
                                ? palette.fg
                                : tokens.inkPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${widget.stat.rowCount}',
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: widget.selected
                              ? palette.fg
                              : tokens.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          widget.stat.description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.metaMono.copyWith(
                            fontSize: 10,
                            color: tokens.inkTertiary,
                          ),
                        ),
                      ),
                      Text(
                        formatStorageBytes(widget.stat.estimatedBytes),
                        style: type.metaMono.copyWith(
                          fontSize: 10,
                          color: tokens.inkTertiary,
                        ),
                      ),
                    ],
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
