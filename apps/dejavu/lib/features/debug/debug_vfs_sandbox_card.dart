import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../ai_studio/forum_agent_context.dart';
import '../ai_studio/forum_intelligence_source.dart';
import 'debug_widgets.dart';

/// Zero-token interactive developer sandbox inside `DebugAiLabTab` for
/// inspecting [ForumVfs], read-only `sql` semantic views, and pure-Dart
/// [VirtualShell] commands directly against the local Drift database.
class DebugVfsSandboxCard extends ConsumerStatefulWidget {
  const DebugVfsSandboxCard({super.key});

  @override
  ConsumerState<DebugVfsSandboxCard> createState() =>
      _DebugVfsSandboxCardState();
}

class _DebugVfsSandboxCardState extends ConsumerState<DebugVfsSandboxCard> {
  final TextEditingController _shCtrl = TextEditingController(
    text: 'ls -l / && cat /boards/index.tsv',
  );
  final TextEditingController _sqlCtrl = TextEditingController(
    text:
        'SELECT tid, board_name, reply_count, is_favorite, title FROM v_threads ORDER BY last_post_ms DESC LIMIT 15',
  );

  String _mode = 'sh'; // sh | sql | vfs_md
  bool _running = false;
  String _output = '';
  String? _error;
  String? _metaBanner;
  List<String> _citations = const <String>[];

  DejavuVfsToolset? _sessionToolset;
  AiCitationCollector? _sessionCitations;
  String? _sessionSiteId;

  static const List<({String label, String mode, String input})>
  _presets = <({String label, String mode, String input})>[
    (label: 'VFS.md', mode: 'vfs_md', input: '/VFS.md'),
    (label: '根目录', mode: 'sh', input: 'ls -l / && ls -l /me && ls -l /memory'),
    (
      label: '个人收藏/划线',
      mode: 'sh',
      input: 'cat /me/favorites.tsv && head -n 20 /me/highlights/index.tsv',
    ),
    (
      label: '热门缓存帖 SQL',
      mode: 'sql',
      input:
          'SELECT tid, board_name, reply_count, cached_posts, is_favorite, title FROM v_threads ORDER BY reply_count DESC LIMIT 20',
    ),
    (
      label: '个人笔记 SQL',
      mode: 'sql',
      input:
          'SELECT tid, floor, author_name, explicit_bookmark, note_text, thread_title FROM v_notes ORDER BY saved_ms DESC LIMIT 20',
    ),
    (
      label: '安全护栏测试',
      mode: 'sql',
      input: 'SELECT * FROM compose_draft LIMIT 5',
    ),
  ];

  DejavuVfsToolset _ensureSession() {
    final repo = ref.read(forumRepositoryProvider);
    if (_sessionToolset != null && _sessionSiteId == repo.siteId) {
      return _sessionToolset!;
    }
    final intelSource = ForumIntelligenceSource(
      repo,
      ref.read(summaryStoreProvider),
      ref.read(hotRadarStoreProvider),
      () => ref.read(boardIntelligenceProvider),
    );
    final forumCtx = ForumAgentContext(
      repository: repo,
      intelligenceSource: intelSource,
      profileStatsStore: ref.read(profileStatsStoreProvider),
    );
    final collector = AiCitationCollector();
    final toolset = DejavuVfsToolset(
      forum: forumCtx,
      citations: collector,
      cancelToken: LlmCancelToken(),
      focus: const ForumVfsFocus(taskTitle: '开发者调试 VFS / SQL 沙盒'),
    );
    _sessionToolset = toolset;
    _sessionCitations = collector;
    _sessionSiteId = repo.siteId;
    return toolset;
  }

  void _resetSession() {
    setState(() {
      _sessionToolset = null;
      _sessionCitations = null;
      _output = '';
      _error = null;
      _metaBanner = '已重置会话 /tmp 工作区与引用表';
      _citations = const <String>[];
    });
  }

  Future<void> _execute() async {
    if (_running) return;
    setState(() {
      _running = true;
      _error = null;
    });
    final toolset = _ensureSession();
    final watch = Stopwatch()..start();
    try {
      if (_mode == 'vfs_md') {
        final text = toolset.vfs.renderVfsGuide();
        watch.stop();
        if (!mounted) return;
        setState(() {
          _output = text;
          _metaBanner =
              '/VFS.md · ${text.length} 字符 · 约 ${const TokenEstimator().estimateText(text)} tok';
          _citations = _formatCitations();
        });
      } else if (_mode == 'sql') {
        final query = _sqlCtrl.text.trim();
        final res = await toolset.forum.executeReadOnlySql(query, maxRows: 200);
        watch.stop();
        if (!mounted) return;
        if (!res.ok) {
          setState(() {
            _output = '';
            _error = res.error ?? 'SQL 执行失败';
            _metaBanner = '只读 SQL 拦截/失败 · ${watch.elapsedMilliseconds}ms';
          });
        } else {
          setState(() {
            _output = res.toTsv();
            _error = null;
            _metaBanner =
                'SQL 命中 ${res.rows.length} 行${res.truncated ? '（已截断）' : ''} · ${res.elapsedMs}ms · 零 Token';
            _citations = _formatCitations();
          });
        }
      } else {
        final cmd = _shCtrl.text.trim();
        final res = await toolset.shell.execute(cmd);
        watch.stop();
        if (!mounted) return;
        final combined = StringBuffer()..write(res.stdout);
        if (res.stderr.isNotEmpty) {
          if (combined.isNotEmpty) combined.writeln();
          combined.write('[stderr]\n${res.stderr}');
        }
        setState(() {
          _output = combined.toString();
          _error = res.ok ? null : 'exit=${res.exitCode}';
          _metaBanner =
              'sh exit=${res.exitCode} · cwd=${toolset.shell.cwd} · ${watch.elapsedMilliseconds}ms'
              '${res.spilledPath != null ? ' · 溢写 ${res.spilledPath}' : ''}'
              ' · 触达 ${res.accessedPaths.length} 路径';
          _citations = _formatCitations();
        });
      }
    } catch (e) {
      watch.stop();
      if (!mounted) return;
      setState(() {
        _error = DiagnosticText.redact(e.toString());
        _metaBanner = '执行异常 · ${watch.elapsedMilliseconds}ms';
      });
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  List<String> _formatCitations() {
    final collector = _sessionCitations;
    if (collector == null) return const <String>[];
    return <String>[for (final c in collector.sources) '[${c.key}] ${c.title}'];
  }

  @override
  void dispose() {
    _shCtrl.dispose();
    _sqlCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DebugSectionCard(
      kicker: 'PHASE 1 · ZERO-TOKEN VFS / SQL / SHELL',
      title: 'Agent VFS 与只读 SQL 沙盒',
      icon: FLucideIcons.terminal,
      tone: DebugTone.ai,
      trailing: DebugBadge(
        label: _mode == 'sql'
            ? 'READ-ONLY SQL'
            : _mode == 'vfs_md'
            ? 'VFS.MD'
            : 'PURE-DART SH',
        tone: DebugTone.ai,
      ),
      children: <Widget>[
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            DebugFilterPill(
              label: '虚拟 Shell (sh)',
              selected: _mode == 'sh',
              tone: DebugTone.ai,
              onTap: () => setState(() => _mode = 'sh'),
            ),
            DebugFilterPill(
              label: '只读语义 SQL',
              selected: _mode == 'sql',
              tone: DebugTone.ai,
              onTap: () => setState(() => _mode = 'sql'),
            ),
            DebugFilterPill(
              label: '预览 /VFS.md',
              selected: _mode == 'vfs_md',
              tone: DebugTone.ai,
              onTap: () {
                setState(() => _mode = 'vfs_md');
                unawaited(_execute());
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            for (final p in _presets)
              EditorialButton(
                label: p.label,
                compact: true,
                variant: EditorialButtonVariant.subtle,
                onPressed: _running
                    ? null
                    : () {
                        setState(() {
                          _mode = p.mode;
                          if (p.mode == 'sh') _shCtrl.text = p.input;
                          if (p.mode == 'sql') _sqlCtrl.text = p.input;
                        });
                        unawaited(_execute());
                      },
              ),
          ],
        ),
        if (_mode != 'vfs_md') ...<Widget>[
          const SizedBox(height: 10),
          DebugInputField(
            key: Key('debug_vfs_${_mode}_input'),
            label: _mode == 'sql' ? '只读 SQL（仅 v_* 语义视图）' : '虚拟 Shell 命令',
            controller: _mode == 'sql' ? _sqlCtrl : _shCtrl,
            ai: true,
            mono: true,
            maxLines: 3,
          ),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            EditorialButton(
              key: const Key('debug_vfs_run_btn'),
              label: _running ? '执行中…' : '本地执行（零 Token）',
              icon: FLucideIcons.play,
              compact: true,
              variant: EditorialButtonVariant.ai,
              onPressed: _running ? null : _execute,
            ),
            EditorialButton(
              label: '重置 /tmp 与引用表',
              icon: FLucideIcons.rotateCcw,
              compact: true,
              variant: EditorialButtonVariant.subtle,
              onPressed: _running ? null : _resetSession,
            ),
          ],
        ),
        if (_metaBanner != null) ...<Widget>[
          const SizedBox(height: 10),
          DebugNoticeStrip(
            message: _metaBanner!,
            tone: _error != null ? DebugTone.danger : DebugTone.ai,
          ),
        ],
        if (_error != null) ...<Widget>[
          const SizedBox(height: 8),
          DebugNoticeStrip(message: _error!, tone: DebugTone.danger),
        ],
        if (_citations.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final c in _citations.take(8))
                DebugBadge(label: c, tone: DebugTone.trade),
            ],
          ),
        ],
        if (_output.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          DebugCodeWell(
            title: _mode == 'sql'
                ? 'SQL TSV OUTPUT'
                : _mode == 'vfs_md'
                ? '/VFS.MD'
                : 'VIRTUAL SHELL OUTPUT',
            tone: DebugTone.ai,
            content: _output,
            maxHeight: 260,
          ),
        ],
      ],
    );
  }
}
