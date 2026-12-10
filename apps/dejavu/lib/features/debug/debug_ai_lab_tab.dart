import 'dart:async';
import 'dart:convert';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../ai_studio/markdown_editorial_view.dart';
import 'debug_ai_run_inspector.dart';
import 'debug_vfs_sandbox_card.dart';
import 'debug_widgets.dart';

class DebugAiLabTab extends ConsumerStatefulWidget {
  const DebugAiLabTab({super.key});

  @override
  ConsumerState<DebugAiLabTab> createState() => _Lab();
}

class _Lab extends ConsumerState<DebugAiLabTab> {
  late Future<List<({String id, String title, String boardId})>> threads;
  AppDependencies get d => ref.read(appDependenciesProvider);

  ({String id, String title, String boardId})? target;
  SummaryMode mode = SummaryMode.standard;
  String query = '';
  String output = '';
  String? dryError;
  String? loadedBanner;
  ({
    int postCount,
    int estimatedTokens,
    int availableBudget,
    double contextPercent,
    bool willChunk,
    List<LlmMessage> messages,
  })?
  dryResult;

  late final TextEditingController _modelCtrl;
  late final TextEditingController _tempCtrl;
  late final TextEditingController _limitCtrl;
  late final TextEditingController _promptCtrl;

  int offset = 0;
  int revision = 0;
  bool streaming = true;
  LlmCancelToken? token;
  Timer? paint;
  AiStageProgress? progress;
  List<LlmMessage>? loadedMessages;
  String? sourceId;

  // Dual-view toggle & filter state for AI Trace Ring Buffer
  String _traceViewMode = 'runs'; // runs | flat
  String _featureFilter = 'all'; // all | daily | dossier | summary | qa | probe
  String _statusFilter = 'all'; // all | running | completed | error | cancelled
  String _traceSearch = '';

  @override
  void initState() {
    super.initState();
    _modelCtrl = TextEditingController(
      text: ref.read(appSettingsProvider).llmModel,
    );
    _tempCtrl = TextEditingController(text: '0.3');
    _limitCtrl = TextEditingController(text: '128');
    _promptCtrl = TextEditingController(text: 'Reply with OK.');
    load();
  }

  @override
  void dispose() {
    token?.cancel();
    paint?.cancel();
    _modelCtrl.dispose();
    _tempCtrl.dispose();
    _limitCtrl.dispose();
    _promptCtrl.dispose();
    super.dispose();
  }

  Future<void> loadTrace(LlmTraceEvent trace) async {
    try {
      List<LlmMessage> messages;
      if (trace.structuredMessages.isNotEmpty) {
        final hasTruncated = trace.structuredMessages.any((m) => m.truncated);
        if (hasTruncated) {
          throw const FormatException('truncated');
        }
        messages = <LlmMessage>[
          for (final m in trace.structuredMessages)
            if (m.role == 'system' || m.role == 'user' || m.role == 'assistant')
              LlmMessage(
                role: LlmRole.values.byName(m.role),
                content: m.content,
              ),
        ];
      } else {
        final data = jsonDecode(trace.redactedMessages) as List<Object?>;
        messages = [
          for (final entry in data.cast<Map<String, Object?>>())
            if (entry['role'] == 'system' ||
                entry['role'] == 'user' ||
                entry['role'] == 'assistant')
              LlmMessage(
                role: LlmRole.values.byName(entry['role']! as String),
                content: entry['content']! as String,
              ),
        ];
      }
      if (messages.isEmpty) throw const FormatException();
      setState(() {
        loadedMessages = messages;
        sourceId = trace.id;
        _modelCtrl.text = trace.model;
        streaming = trace.isStream;
        loadedBanner = '已将 Trace #${trace.id}（${trace.model}）载入上方沙盒，可微调参数后重发';
      });
    } catch (_) {
      await showDebugText(context, '无法载入请求', '输入预览不完整，无法恢复消息角色与内容。');
    }
  }

  bool _matchesFeatureFilter(String? feature) {
    if (_featureFilter == 'all') return true;
    return switch (_featureFilter) {
      'daily' =>
        feature == 'dailyChronicle' ||
            feature == 'dailyRecap' ||
            feature == 'dailyDigest',
      'dossier' =>
        feature == 'livingDossier' ||
            feature == 'topicBroadsheet' ||
            feature == 'watchlistRadar',
      'summary' => feature == 'threadSummary',
      'qa' => feature == 'threadQa' || feature == 'forumGlobalQa',
      'probe' => feature == 'debugProbe',
      _ => true,
    };
  }

  bool _matchesStatusFilter(String status) {
    if (_statusFilter == 'all') return true;
    return status == _statusFilter;
  }

  bool _matchesRunSearch(AiRunTrace r) {
    final q = _traceSearch.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (r.title.toLowerCase().contains(q)) return true;
    if (r.model.toLowerCase().contains(q)) return true;
    if (r.feature.toLowerCase().contains(q)) return true;
    if (r.errorSummary?.toLowerCase().contains(q) == true) return true;
    for (final s in r.spans) {
      if (s.name.toLowerCase().contains(q)) return true;
      if (s.summary?.toLowerCase().contains(q) == true) return true;
    }
    return false;
  }

  bool _matchesEventSearch(LlmTraceEvent e) {
    final q = _traceSearch.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (e.model.toLowerCase().contains(q)) return true;
    if (e.feature?.toLowerCase().contains(q) == true) return true;
    if (e.stageLabel?.toLowerCase().contains(q) == true) return true;
    if (e.errorMessage?.toLowerCase().contains(q) == true) return true;
    for (final tc in e.toolCalls) {
      if (tc.name.toLowerCase().contains(q)) return true;
    }
    return false;
  }

  void load() {
    threads = d.storageInspector.cachedThreads(
      d.adapter.siteId,
      search: query,
      offset: offset,
    );
  }

  void reset() {
    revision++;
    dryResult = null;
    dryError = null;
  }

  Future<void> dry() async {
    final t = target;
    if (t == null) return;
    final ticket = ++revision;
    final s = ref.read(appSettingsProvider);
    final deps = d;
    final prompts = ref
        .read(boardIntelligenceProvider)
        .prompts(
          store: ref.read(promptOverrideStoreProvider),
          userInterests: s.aiUserInterests,
        );
    try {
      final rows = await deps.storageInspector.threadPosts(
        deps.adapter.siteId,
        t.id,
      );
      final meta = await deps.storageInspector.threadMeta(
        deps.adapter.siteId,
        t.id,
      );
      final v = await ThreadSummaryService.previewSummaryPrompt(
        threadTitle: t.title,
        posts: [
          for (final r in rows)
            if (!r.isDeleted) r.storedPost,
        ],
        mode:
            ref
                .read(boardIntelligenceProvider)
                .lenses(meta?.boardId)
                .contains(mode)
            ? mode
            : SummaryMode.standard,
        contextWindow: s.contextWindow,
        maxOutputTokens: s.maxOutputTokens,
        calibrationFactor: await deps.usageLedger.calibrationFactor(
          s.llmPresetId,
          s.llmModel,
        ),
        prompts: prompts,
        boardName: deps.repository.catalog.label(meta?.boardId),
      );
      if (mounted && ticket == revision) {
        setState(() {
          dryError = null;
          dryResult = (
            postCount: v.postCount,
            estimatedTokens: v.estimatedPromptTokens,
            availableBudget: v.availableInputBudget,
            contextPercent: v.estimatedPromptTokens * 100 / s.contextWindow,
            willChunk: v.willChunk,
            messages: v.messages,
          );
        });
      }
    } catch (e) {
      if (mounted && ticket == revision) {
        setState(() {
          dryResult = null;
          dryError = e.toString();
        });
      }
    }
  }

  Future<void> run({LlmTraceEvent? replay}) async {
    if (token != null) return;
    final s = ref.read(appSettingsProvider);
    final deps = d;
    final model = _modelCtrl.text.trim();
    final temp = double.tryParse(_tempCtrl.text.trim());
    final max = int.tryParse(_limitCtrl.text.trim());
    if (replay == null &&
        (max == null ||
            max < 1 ||
            max > s.maxOutputTokens ||
            temp == null ||
            !temp.isFinite ||
            temp < 0 ||
            temp > 2 ||
            model.isEmpty)) {
      setState(() => output = '请检查模型、温度（0–2）与输出上限（1–${s.maxOutputTokens}）');
      return;
    }
    if (replay == null &&
            !await confirmDebug(context, '发送至模型端点，将消耗 Token 并计入账本') ||
        !mounted) {
      return;
    }
    final cancel = LlmCancelToken();
    final watch = Stopwatch()..start();
    final buffer = StringBuffer();
    int? first;
    var count = 0;

    void update() {
      if (!mounted) return;
      final safe = DiagnosticText.redact(buffer.toString(), secret: s.apiKey);
      setState(() {
        output = safe;
        progress = AiStageProgress(
          stepIndex: 1,
          totalSteps: 1,
          fraction: first == null ? 0 : .5,
          title: replay == null ? '单次模型探针' : '本地重放',
          detail:
              'TTFT ${first ?? '—'} ms · $count chunks · ≈ ${(1000 * const TokenEstimator().estimateText(safe) / watch.elapsedMilliseconds.clamp(1, 1 << 30)).toStringAsFixed(1)} tok/s',
        );
      });
    }

    void delta(String text) {
      first ??= watch.elapsedMilliseconds;
      count++;
      buffer.write(text);
      paint ??= Timer(const Duration(milliseconds: 40), () {
        paint = null;
        update();
      });
    }

    token = cancel;
    update();
    LlmProvider? provider;
    try {
      if (replay != null) {
        final chars = replay.outputPreview.runes.iterator;
        while (chars.moveNext()) {
          cancel.check();
          final part = StringBuffer()..writeCharCode(chars.current);
          for (var i = 1; i < 32 && chars.moveNext(); i++) {
            part.writeCharCode(chars.current);
          }
          delta(part.toString());
          await Future<void>.delayed(const Duration(milliseconds: 40));
        }
      } else {
        provider = deps.createLlmProvider(
          s.copyWith(llmModel: model),
          featureTag: 'debugProbe',
        );
        if (provider == null) throw StateError('请先启用并配置模型端点');
        await EditorialRequest(
          provider: provider,
          usageLedger: deps.usageLedger,
          model: model,
          budget: s.toBudgetConfig(),
        ).stream(
          deps.adapter.siteId,
          AiFeature.debugProbe,
          loadedMessages ?? [LlmMessage.user(_promptCtrl.text)],
          cancelToken: cancel,
          onDelta: delta,
          outputLimit: max,
          temperature: temp,
          streaming: streaming,
        );
      }
    } catch (e) {
      buffer.write('\n${e.toString()}');
    } finally {
      paint?.cancel();
      paint = null;
      provider?.close();
      update();
      token = null;
      if (mounted) setState(() => progress = null);
    }
  }

  @override
  Widget build(BuildContext c) {
    final deps = d;
    ref.listen(boardIntelligenceProvider, (_, next) {
      if (!next.lenses(target?.boardId).contains(mode)) {
        setState(() {
          mode = next.defaultLens(target?.boardId);
          reset();
        });
      }
    });
    final tokens = DejavuThemeTokens.of(c);
    final type = DejavuTypography.of(c);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 1. 0-Token Prompt Dry-Run
        DebugSectionCard(
          kicker: 'ZERO-TOKEN LOCAL ASSEMBLY',
          title: '0-Token Prompt Dry-Run',
          icon: FLucideIcons.sparkles,
          tone: DebugTone.ai,
          tintedBorder: true,
          trailing: const DebugBadge(label: '零费用 · 不写账本', tone: DebugTone.ai),
          children: <Widget>[
            DebugInputField(
              label: '搜索缓存帖子',
              hint: '按帖子标题或 tid 筛选本地已缓存主题',
              icon: FLucideIcons.search,
              ai: true,
              onChanged: (s) => setState(() {
                query = s;
                offset = 0;
                load();
              }),
            ),
            const SizedBox(height: 8),
            DebugResult(threads, (rows) {
              if (rows.isEmpty) {
                return const EditorialEmptyState(
                  icon: FLucideIcons.bookOpen,
                  title: '暂无匹配的缓存帖子',
                  subtitle: '打开任意帖子阅读后即可在此零费用预览完整提示词。',
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Container(
                    constraints: const BoxConstraints(maxHeight: 190),
                    decoration: BoxDecoration(
                      color: tokens.bgCanvas,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                      border: Border.all(color: tokens.borderSubtle),
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.all(5),
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 3),
                      itemBuilder: (ctx, i) {
                        final r = rows[i];
                        final selected = r == target;
                        return Material(
                          color: selected
                              ? tokens.accentAiSoft
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rXs + 2,
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs + 2,
                            ),
                            onTap: () {
                              unawaited(HapticFeedback.selectionClick());
                              setState(() {
                                reset();
                                target = r;
                                mode = ref
                                    .read(boardIntelligenceProvider)
                                    .defaultLens(r.boardId);
                              });
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 7,
                              ),
                              child: Row(
                                children: <Widget>[
                                  Icon(
                                    selected
                                        ? FLucideIcons.check
                                        : FLucideIcons.fileText,
                                    size: 13,
                                    color: selected
                                        ? tokens.accentAi
                                        : tokens.inkMuted,
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      '${r.title} · ${r.id}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: type.uiLabel.copyWith(
                                        fontSize: 12.5,
                                        fontWeight: selected
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        color: selected
                                            ? tokens.accentAi
                                            : tokens.inkPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  group([
                    action(
                      '上一页',
                      offset == 0
                          ? null
                          : () => setState(() {
                              offset -= 30;
                              load();
                            }),
                      icon: FLucideIcons.chevronLeft,
                    ),
                    action(
                      '下一页',
                      rows.length < 30
                          ? null
                          : () => setState(() {
                              offset += 30;
                              load();
                            }),
                      icon: FLucideIcons.chevronRight,
                    ),
                  ]),
                ],
              );
            }),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final m
                    in ref
                        .watch(boardIntelligenceProvider)
                        .lenses(target?.boardId))
                  DebugFilterPill(
                    label: ref
                        .read(boardIntelligenceProvider)
                        .prompts()
                        .labelFor(m),
                    selected: mode == m,
                    tone: DebugTone.ai,
                    onTap: () => setState(() {
                      mode = m;
                      reset();
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            group([
              action(
                '预览提示词',
                target == null ? null : dry,
                ai: true,
                icon: FLucideIcons.sparkles,
              ),
              if (target != null)
                DebugBadge(label: '已选 tid=${target!.id}', tone: DebugTone.ai),
            ]),
            if (dryError != null) ...<Widget>[
              const SizedBox(height: 10),
              DebugNoticeStrip(message: dryError!, tone: DebugTone.danger),
            ],
            if (dryResult case final v?) ...<Widget>[
              const SizedBox(height: 12),
              DebugMetricGrid(
                minTileWidth: 126,
                children: <Widget>[
                  DebugMetricTile(
                    label: '涵盖楼层',
                    value: '${v.postCount} 楼',
                    tone: DebugTone.ai,
                  ),
                  DebugMetricTile(
                    label: '估算输入 Token',
                    value: '${v.estimatedTokens}',
                    subtitle: '预算 ${v.availableBudget}',
                    tone: DebugTone.ai,
                  ),
                  DebugMetricTile(
                    label: '上下文占比',
                    value: '${v.contextPercent.toStringAsFixed(2)}%',
                    subtitle: v.willChunk ? '将分段 Map-Reduce' : '单次直出',
                    tone: v.willChunk ? DebugTone.warn : DebugTone.trade,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              DebugRulerGauge(
                fraction: (v.contextPercent / 100.0).clamp(0.0, 1.0),
                color: v.willChunk ? tokens.semanticWarning : tokens.accentAi,
              ),
              for (final msg in v.messages) ...<Widget>[
                const SizedBox(height: 10),
                DebugCodeWell(
                  title: '${msg.role.name.toUpperCase()} MESSAGE',
                  badge:
                      '≈ ${const TokenEstimator().estimateText(msg.content)} tok',
                  tone: msg.role == LlmRole.system
                      ? DebugTone.ai
                      : DebugTone.neutral,
                  content: msg.content,
                  maxHeight: 220,
                ),
              ],
            ],
          ],
        ),

        // 2. Single-Shot Generation & Replay Sandbox
        DebugSectionCard(
          kicker: 'STREAMING SANDBOX & CANCEL PROBE',
          title: '单次生成与重放',
          icon: FLucideIcons.play,
          tone: DebugTone.ai,
          children: <Widget>[
            if (loadedBanner != null) ...<Widget>[
              DebugNoticeStrip(message: loadedBanner!, tone: DebugTone.ai),
              const SizedBox(height: 10),
            ],
            LayoutBuilder(
              builder: (context, box) {
                final modelField = DebugInputField(
                  label: 'Model',
                  controller: _modelCtrl,
                  ai: true,
                  mono: true,
                );
                final tempField = DebugInputField(
                  label: 'Temperature',
                  controller: _tempCtrl,
                  ai: true,
                  mono: true,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                );
                final limitField = DebugInputField(
                  label: '最大输出 Token',
                  controller: _limitCtrl,
                  ai: true,
                  mono: true,
                  keyboardType: TextInputType.number,
                );
                if (box.maxWidth >= 520) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(flex: 2, child: modelField),
                      const SizedBox(width: 10),
                      Expanded(child: tempField),
                      const SizedBox(width: 10),
                      Expanded(child: limitField),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    modelField,
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Expanded(child: tempField),
                        const SizedBox(width: 10),
                        Expanded(child: limitField),
                      ],
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
            if (loadedMessages case final messages?) ...<Widget>[
              for (final m in messages) ...<Widget>[
                DebugCodeWell(
                  title: 'Trace #$sourceId · ${m.role.name.toUpperCase()}',
                  tone: m.role == LlmRole.system
                      ? DebugTone.ai
                      : DebugTone.neutral,
                  content: m.content,
                  maxHeight: 140,
                ),
                const SizedBox(height: 8),
              ],
              group([
                action(
                  '使用新消息',
                  () => setState(() {
                    loadedMessages = null;
                    sourceId = null;
                    loadedBanner = null;
                  }),
                  icon: FLucideIcons.undo2,
                ),
              ]),
            ] else
              DebugInputField(
                label: '探针消息',
                controller: _promptCtrl,
                ai: true,
                maxLines: 2,
              ),
            const SizedBox(height: 12),
            group([
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: tokens.bgSubtle,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text('流式输出', style: type.uiLabel.copyWith(fontSize: 12)),
                    const SizedBox(width: 8),
                    EditorialSwitch(
                      value: streaming,
                      onChanged: token == null
                          ? (v) => setState(() => streaming = v)
                          : null,
                      activeColor: tokens.accentAi,
                    ),
                  ],
                ),
              ),
              action(
                loadedMessages == null ? '发送模型探针' : '重发脱敏请求',
                token == null ? () => run() : null,
                ai: true,
                icon: FLucideIcons.play,
              ),
            ]),
            if (progress case final p?) ...<Widget>[
              const SizedBox(height: 12),
              EditorialLiveStepLedger(
                phase: p.fraction >= 0.5
                    ? EditorialAiProgressPhase.streaming
                    : EditorialAiProgressPhase.tooling,
                headline: p.title,
                steps: <EditorialLiveStep>[
                  EditorialLiveStep(
                    id: 'sandbox_probe',
                    title: p.title,
                    detail: p.detail,
                    status: EditorialStepStatus.running,
                  ),
                ],
                onStop: () => token?.cancel(),
              ),
            ],
            if (output.isNotEmpty) ...<Widget>[
              const SizedBox(height: 10),
              DebugCodeWell(
                title: 'SANDBOX OUTPUT',
                tone: DebugTone.ai,
                content: output,
                maxHeight: 220,
              ),
            ],
          ],
        ),

        // 2.5 Phase 1 Agent VFS / Read-Only SQL / Virtual Shell Sandbox
        const DebugVfsSandboxCard(),

        // 3. AI Run & LLM Trace Ring Buffer
        DebugSectionCard(
          kicker: 'IN-MEMORY AI RING · 30 RUNS / 100 LLM',
          title: 'AI 调用链路与请求追踪',
          icon: FLucideIcons.barChart3,
          tone: DebugTone.ai,
          children: <Widget>[
            StreamBuilder<void>(
              stream: deps.debugHub.changes,
              builder: (c, _) {
                final allRuns = deps.debugHub.aiRuns.toList();
                final allItems = deps.debugHub.ai.toList();
                if (allRuns.isEmpty && allItems.isEmpty) {
                  return const EditorialEmptyState(
                    icon: FLucideIcons.sparkles,
                    title: '暂无 AI 调用链路与请求追踪',
                    subtitle:
                        '使用每日日报、专题调研、单帖总结、追问本帖或在上方发起模型探针后，这里将实时呈现全链路阶段耗时、工具入参/出参、思考链与流式吞吐。',
                  );
                }

                // Auto-default to flat view only when legacy tests inject plain
                // LlmTraceEvent records without any Run traces.
                final effectiveView =
                    _traceViewMode == 'runs' &&
                        allRuns.isEmpty &&
                        allItems.isNotEmpty
                    ? 'flat'
                    : _traceViewMode;

                final filteredRuns = allRuns
                    .where(
                      (r) =>
                          _matchesFeatureFilter(r.feature) &&
                          _matchesStatusFilter(r.status) &&
                          _matchesRunSearch(r),
                    )
                    .toList();
                final filteredItems = allItems
                    .where(
                      (e) =>
                          _matchesFeatureFilter(e.feature) &&
                          _matchesStatusFilter(e.status) &&
                          _matchesEventSearch(e),
                    )
                    .toList();

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Dual-view switcher: Run Timeline vs Flat LLM Requests
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: <Widget>[
                            DebugFilterPill(
                              key: const Key('debug_ai_view_runs'),
                              label: '运行链路（Run）',
                              count: allRuns.length,
                              icon: FLucideIcons.gitBranch,
                              selected: effectiveView == 'runs',
                              tone: DebugTone.ai,
                              onTap: () =>
                                  setState(() => _traceViewMode = 'runs'),
                            ),
                            DebugFilterPill(
                              key: const Key('debug_ai_view_flat'),
                              label: '单次请求（LLM）',
                              count: allItems.length,
                              icon: FLucideIcons.list,
                              selected: effectiveView == 'flat',
                              tone: DebugTone.ai,
                              onTap: () =>
                                  setState(() => _traceViewMode = 'flat'),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Feature & status filter pills + keyword search
                    Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: <Widget>[
                        for (final f in const <(String, String)>[
                          ('all', '全部功能'),
                          ('daily', '日报'),
                          ('dossier', '专题'),
                          ('summary', '单帖总结'),
                          ('qa', '追问'),
                          ('probe', '探针'),
                        ])
                          DebugFilterPill(
                            label: f.$2,
                            selected: _featureFilter == f.$1,
                            tone: DebugTone.ai,
                            onTap: () => setState(() => _featureFilter = f.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: <Widget>[
                        for (final st in const <(String, String)>[
                          ('all', '全部状态'),
                          ('running', '进行中'),
                          ('completed', '完成'),
                          ('error', '失败'),
                          ('cancelled', '取消'),
                        ])
                          DebugFilterPill(
                            label: st.$2,
                            selected: _statusFilter == st.$1,
                            tone: st.$1 == 'error'
                                ? DebugTone.danger
                                : (st.$1 == 'cancelled'
                                      ? DebugTone.warn
                                      : DebugTone.neutral),
                            onTap: () => setState(() => _statusFilter = st.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    DebugInputField(
                      label: '检索链路 / 请求',
                      hint: '按模型名、工具名、标题或报错关键词筛选…',
                      icon: FLucideIcons.search,
                      ai: true,
                      onChanged: (v) => setState(() => _traceSearch = v),
                    ),
                    const SizedBox(height: 10),

                    if (allItems.isNotEmpty) ...<Widget>[
                      DebugLatencyWaterfallChart(
                        samples: <DebugLatencyBarSample>[
                          for (final e in allItems)
                            DebugLatencyBarSample(
                              primaryMs: e.ttftMs ?? e.totalDurationMs,
                              secondaryMs: e.ttftMs == null
                                  ? 0
                                  : (e.totalDurationMs - e.ttftMs!).clamp(
                                      0,
                                      1 << 30,
                                    ),
                              isError: e.status == 'error',
                            ),
                        ],
                        primaryColor: tokens.accentAi,
                        secondaryColor: tokens.semanticPositive,
                        primaryLabel: '首字 TTFT',
                        secondaryLabel: '流式生成',
                      ),
                      const SizedBox(height: 10),
                    ],

                    if (effectiveView == 'runs') ...<Widget>[
                      if (filteredRuns.isEmpty)
                        const EditorialEmptyState(
                          icon: FLucideIcons.search,
                          title: '没有匹配的运行链路',
                          subtitle: '尝试切换功能/状态筛选或清空关键词。',
                        )
                      else
                        for (final r in filteredRuns)
                          AiRunTraceCard(
                            run: r,
                            canAct: token == null,
                            onLoadLlmEvent: loadTrace,
                            onReplayLlmEvent: (ev) => run(replay: ev),
                          ),
                    ] else ...<Widget>[
                      if (filteredItems.isEmpty)
                        const EditorialEmptyState(
                          icon: FLucideIcons.search,
                          title: '没有匹配的 LLM 请求',
                          subtitle: '尝试切换功能/状态筛选或清空关键词。',
                        )
                      else
                        for (final e in filteredItems)
                          _AiTraceTile(
                            trace: e,
                            canAct: token == null,
                            onLoad: () => loadTrace(e),
                            onReplay: () => run(replay: e),
                          ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ],
    );
  }
}

class _AiTraceTile extends StatefulWidget {
  const _AiTraceTile({
    required this.trace,
    required this.canAct,
    required this.onLoad,
    required this.onReplay,
  });

  final LlmTraceEvent trace;
  final bool canAct;
  final VoidCallback onLoad;
  final VoidCallback onReplay;

  @override
  State<_AiTraceTile> createState() => _AiTraceTileState();
}

class _AiTraceTileState extends State<_AiTraceTile> {
  String detailTab = 'dialogue'; // dialogue | reasoning | tools | json
  bool markdownOutput = false;

  DebugTone _statusTone(String status) => switch (status) {
    'completed' => DebugTone.trade,
    'cancelled' => DebugTone.warn,
    _ => DebugTone.danger,
  };

  List<LlmTraceMessage> _resolveStructuredMessages(LlmTraceEvent e) {
    if (e.structuredMessages.isNotEmpty) return e.structuredMessages;
    try {
      final decoded = jsonDecode(e.redactedMessages);
      if (decoded is! List) return const <LlmTraceMessage>[];
      return <LlmTraceMessage>[
        for (final item in decoded)
          if (item is Map)
            LlmTraceMessage.fromJson(item.cast<String, dynamic>()),
      ];
    } catch (_) {
      return const <LlmTraceMessage>[];
    }
  }

  String _prettyArgs(String raw) {
    try {
      return pretty(jsonDecode(raw));
    } catch (_) {
      return raw;
    }
  }

  @override
  Widget build(BuildContext c) {
    final e = widget.trace;
    final tokens = DejavuThemeTokens.of(c);
    final type = DejavuTypography.of(c);
    final statusTone = _statusTone(e.status);
    final actualPrompt = e.actualUsage?.promptTokens ?? 0;
    final deviation = actualPrompt > 0
        ? (e.estimatedPromptTokens - actualPrompt) * 100 / actualPrompt
        : null;
    final hasReasoning =
        e.reasoningPreview != null && e.reasoningPreview!.isNotEmpty;
    final hasTools = e.toolCalls.isNotEmpty;

    return DebugDisclosure(
      key: ValueKey(e.id),
      accentTone: DebugTone.ai,
      leading: DebugBadge(label: e.status, tone: statusTone, pill: false),
      title: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(
            e.model,
            style: type.metaMono.copyWith(
              fontWeight: FontWeight.w700,
              color: tokens.accentAi,
            ),
          ),
          if (e.feature != null && e.feature!.isNotEmpty)
            DebugBadge(label: debugFeatureLabel(e.feature), tone: DebugTone.ai),
          if (e.protocol != null && e.protocol!.isNotEmpty)
            DebugBadge(label: e.protocol!, tone: DebugTone.neutral),
          if (hasReasoning)
            const DebugBadge(
              label: 'Reasoning',
              icon: FLucideIcons.brain,
              tone: DebugTone.ai,
            ),
          if (hasTools)
            DebugBadge(
              label: '${e.toolCalls.length} Tools',
              icon: FLucideIcons.wrench,
              tone: DebugTone.editorial,
            ),
        ],
      ),
      subtitle: Text(
        '${e.operation}${e.stageLabel != null ? ' · ${e.stageLabel}' : ''} · TTFT ${e.ttftMs ?? '—'} ms · ${e.tokensPerSecond.toStringAsFixed(1)} tok/s · ${e.chunkCount} chunks',
        style: type.metaMono.copyWith(fontSize: 11, color: tokens.inkMuted),
      ),
      trailing: Text(
        formatDebugClock(e.timestamp),
        style: type.metaMono.copyWith(fontSize: 10.5, color: tokens.inkMuted),
      ),
      details: () {
        final payload = pretty({
          ...e.toJson(),
          'promptDeviationPercent': deviation,
        });
        final parsedMessages = _resolveStructuredMessages(e);

        return <Widget>[
          DebugMetricGrid(
            minTileWidth: 126,
            children: <Widget>[
              DebugMetricTile(
                label: '首字延迟 TTFT',
                value: e.ttftMs == null ? '—' : '${e.ttftMs} ms',
                tone: DebugTone.ai,
              ),
              DebugMetricTile(
                label: '总耗时 / 吞吐',
                value: '${(e.totalDurationMs / 1000).toStringAsFixed(2)} s',
                subtitle: '${e.tokensPerSecond.toStringAsFixed(1)} tok/s',
              ),
              DebugMetricTile(
                label: 'Prompt 估算偏差',
                value: deviation == null
                    ? '—'
                    : '${deviation > 0 ? '+' : ''}${deviation.toStringAsFixed(1)}%',
                subtitle:
                    'est ${e.estimatedPromptTokens} / real ${actualPrompt == 0 ? '—' : actualPrompt}',
                tone: deviation != null && deviation.abs() > 15
                    ? DebugTone.warn
                    : DebugTone.trade,
              ),
              DebugMetricTile(
                label: '输出 / 缓存',
                value: '${e.actualUsage?.completionTokens ?? '—'} tok',
                subtitle: 'cached ${e.actualUsage?.cachedTokens ?? 0}',
              ),
            ],
          ),
          const SizedBox(height: 8),
          DebugNoticeStrip(
            message: '参数协商：${e.parameterNegotiation}',
            tone: e.parameterNegotiation.contains('fallback')
                ? DebugTone.warn
                : DebugTone.ai,
            icon: FLucideIcons.slidersHorizontal,
          ),
          if (e.errorMessage != null) ...<Widget>[
            const SizedBox(height: 8),
            DebugNoticeStrip(
              message: '${e.errorType ?? 'Error'} · ${e.errorMessage!}',
              tone: DebugTone.danger,
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              DebugFilterPill(
                label: '消息与输出',
                selected: detailTab == 'dialogue',
                tone: DebugTone.ai,
                onTap: () => setState(() => detailTab = 'dialogue'),
              ),
              if (hasReasoning)
                DebugFilterPill(
                  label: '思考链 Reasoning',
                  selected: detailTab == 'reasoning',
                  tone: DebugTone.ai,
                  onTap: () => setState(() => detailTab = 'reasoning'),
                ),
              if (hasTools)
                DebugFilterPill(
                  label: '工具请求',
                  count: e.toolCalls.length,
                  selected: detailTab == 'tools',
                  tone: DebugTone.editorial,
                  onTap: () => setState(() => detailTab = 'tools'),
                ),
              DebugFilterPill(
                label: '原始 JSON',
                selected: detailTab == 'json',
                tone: DebugTone.ai,
                onTap: () => setState(() => detailTab = 'json'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (detailTab == 'dialogue') ...<Widget>[
            if (parsedMessages.isNotEmpty)
              for (final msg in parsedMessages) ...<Widget>[
                DebugCodeWell(
                  title:
                      'INPUT · ${msg.role.toUpperCase()}${msg.name != null ? ' (${msg.name})' : ''}',
                  badge:
                      '≈ ${msg.estimatedTokens} tok${msg.truncated ? ' · TRUNC' : ''}',
                  tone: msg.role == 'system'
                      ? DebugTone.ai
                      : (msg.role == 'tool'
                            ? DebugTone.editorial
                            : DebugTone.neutral),
                  content: msg.content,
                  maxHeight: 180,
                ),
                const SizedBox(height: 8),
              ]
            else if (e.redactedMessages.isNotEmpty) ...<Widget>[
              DebugCodeWell(
                title: 'INPUT MESSAGES',
                content: e.redactedMessages,
                maxHeight: 180,
              ),
              const SizedBox(height: 8),
            ],
            if (e.outputPreview.isNotEmpty) ...<Widget>[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  DebugFilterPill(
                    label: '纯文本',
                    selected: !markdownOutput,
                    tone: DebugTone.ai,
                    onTap: () => setState(() => markdownOutput = false),
                  ),
                  DebugFilterPill(
                    label: 'Markdown 渲染',
                    selected: markdownOutput,
                    tone: DebugTone.ai,
                    onTap: () => setState(() => markdownOutput = true),
                  ),
                ],
              ),
              const SizedBox(height: 6),
            ],
            if (markdownOutput && e.outputPreview.isNotEmpty)
              Container(
                constraints: const BoxConstraints(maxHeight: 280),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.bgCanvas,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  border: Border.all(color: tokens.accentAiBorder),
                ),
                child: SingleChildScrollView(
                  child: AiEditorialMarkdownView(
                    markdown: DiagnosticText.redact(e.outputPreview),
                    enableHoverPopover: false,
                  ),
                ),
              )
            else
              DebugCodeWell(
                title: 'OUTPUT PREVIEW',
                badge: '${e.chunkCount} chunks',
                tone: DebugTone.ai,
                content: e.outputPreview.isEmpty
                    ? (hasTools
                          ? '本轮仅调用工具：${e.toolCalls.map((t) => t.name).join(', ')}'
                          : '（无文本输出）')
                    : e.outputPreview,
                maxHeight: 240,
                allowMarkdown: e.outputPreview.isNotEmpty,
              ),
          ] else if (detailTab == 'reasoning') ...<Widget>[
            DebugCodeWell(
              title: 'REASONING CHAIN',
              tone: DebugTone.ai,
              content: e.reasoningPreview ?? '',
              maxHeight: 260,
              allowMarkdown: true,
            ),
          ] else if (detailTab == 'tools') ...<Widget>[
            for (final tc in e.toolCalls) ...<Widget>[
              DebugCodeWell(
                title: 'TOOL CALL · ${tc.name}',
                badge: tc.id.isNotEmpty ? tc.id : null,
                tone: DebugTone.editorial,
                syntax: DebugSyntaxKind.json,
                content: _prettyArgs(tc.arguments),
                maxHeight: 220,
              ),
              const SizedBox(height: 8),
            ],
          ] else
            DebugCodeWell(
              title: 'TRACE PAYLOAD · REDACTED JSON',
              tone: DebugTone.ai,
              syntax: DebugSyntaxKind.json,
              content: payload,
              maxHeight: 260,
            ),
          const SizedBox(height: 8),
          group([
            DebugCopyButton(
              value: payload,
              label: '复制脱敏 Trace',
              copiedLabel: '已复制 Trace',
            ),
            if (e.operation == 'chat' || e.operation == 'stream')
              action(
                '载入脱敏请求',
                widget.canAct ? widget.onLoad : null,
                ai: true,
                icon: FLucideIcons.undo2,
              ),
            action(
              '本地重放',
              widget.canAct && e.outputPreview.isNotEmpty
                  ? widget.onReplay
                  : null,
              ai: true,
              icon: FLucideIcons.play,
            ),
          ]),
        ];
      },
    );
  }
}
