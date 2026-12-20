import 'dart:async';
import 'dart:math' as math;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/ai_task_orchestrator.dart';
import '../../core/providers.dart';
import '../../core/settings_state.dart';
import 'ai_trajectory.dart';
import 'forum_agent_context.dart';
import 'forum_intelligence_source.dart';

final Map<String, Future<ReaderMemoryProfile>> _inFlightMemoryMigrations =
    <String, Future<ReaderMemoryProfile>>{};

/// Loads [ReaderMemoryProfile] for [siteId] (expired quests pruned) and
/// performs single-flight one-time migration of legacy `aiUserInterests` into
/// [ReaderMemoryProfile.pinnedInterests].
Future<ReaderMemoryProfile> loadReaderMemoryProfileWithMigration({
  required LivingArtifactStore store,
  required String siteId,
  required AppSettingsController settingsController,
}) {
  final pending = _inFlightMemoryMigrations[siteId];
  if (pending != null) return pending;
  final future = _loadReaderMemoryProfileWithMigrationImpl(
    store: store,
    siteId: siteId,
    settingsController: settingsController,
  );
  _inFlightMemoryMigrations[siteId] = future;
  return future.whenComplete(() {
    if (identical(_inFlightMemoryMigrations[siteId], future)) {
      _inFlightMemoryMigrations.remove(siteId);
    }
  });
}

Future<ReaderMemoryProfile> _loadReaderMemoryProfileWithMigrationImpl({
  required LivingArtifactStore store,
  required String siteId,
  required AppSettingsController settingsController,
}) async {
  final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
  final existing = await store.load(siteId, ReaderMemoryProfile.artifactId);
  var profile = (existing?.payload.readerMemory ?? const ReaderMemoryProfile())
      .pruneExpired(nowMs);
  final legacy = settingsController.legacyAiUserInterests.trim();
  if (legacy.isNotEmpty) {
    profile = await store.editMemory(
      siteId,
      nowMs,
      (latest) => latest.mergeLegacyInterests(legacy),
    );
    await settingsController.clearLegacyAiUserInterests();
  }
  return profile;
}

/// Opens the transparent, user-editable "阅读记忆档案" (Dreaming Memory) adaptive sheet.
Future<void> showReaderMemorySheet(
  BuildContext context, {
  LlmProviderBuilder? providerBuilder,
}) {
  return showEditorialAdaptiveSheet<void>(
    context: context,
    desktopMaxWidth: 540,
    builder: (ctx, isDialog) {
      final size = MediaQuery.sizeOf(ctx);
      final kb = isDialog ? 0.0 : MediaQuery.viewInsetsOf(ctx).bottom;
      final avail = math.max(160.0, size.height - kb - 148.0);
      final maxH = math.min(560.0, math.min(size.height * 0.72, avail));
      final container = EditorialSheetContainer(
        isDialog: isDialog,
        title: '✦ 阅读记忆档案',
        subtitle: '置顶偏好不会被覆盖 · 档案保存在本机',
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: ReaderMemorySheetBody(providerBuilder: providerBuilder),
        ),
      );
      if (kb <= 0) return container;
      return Padding(
        padding: EdgeInsets.only(bottom: kb),
        child: container,
      );
    },
  );
}

class ReaderMemorySheetBody extends ConsumerStatefulWidget {
  const ReaderMemorySheetBody({this.providerBuilder, super.key});

  final LlmProviderBuilder? providerBuilder;

  @override
  ConsumerState<ReaderMemorySheetBody> createState() =>
      _ReaderMemorySheetBodyState();
}

class _ReaderMemorySheetBodyState extends ConsumerState<ReaderMemorySheetBody> {
  ReaderMemoryProfile _profile = const ReaderMemoryProfile();
  final TextEditingController _pinCtrl = TextEditingController();
  bool _loading = true;
  bool _dreaming = false;
  EditorialAiProgressPhase _hairlinePhase = EditorialAiProgressPhase.idle;
  AiStageLedger _dreamLedger = AiStageLedger();
  int _dreamStartedAtMs = 0;
  String? _pinNotice;
  String? _editingId;
  String? _editError;
  final _editCtrl = TextEditingController();
  String? _error;
  LlmCancelToken? _cancelToken;
  @override
  void initState() {
    super.initState();
    unawaited(_loadProfile());
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    _pinCtrl.dispose();
    _editCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    final store = ref.read(livingArtifactStoreProvider);
    final siteId = ref.read(forumRepositoryProvider).siteId;
    final migrated = await loadReaderMemoryProfileWithMigration(
      store: store,
      siteId: siteId,
      settingsController: ref.read(appSettingsProvider.notifier),
    );
    if (!mounted) return;
    setState(() {
      _profile = migrated;
      _loading = false;
    });
  }

  Future<void> _addPinnedInterest() async {
    final text = _pinCtrl.text.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
    if (text.isEmpty) return;
    final norm = text.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (_profile.pinnedInterests.any(
      (e) => e.toLowerCase().replaceAll(RegExp(r'\s+'), '') == norm,
    )) {
      _pinCtrl.clear();
      setState(() => _pinNotice = '该偏好已在置顶列表中');
      return;
    }
    if (_profile.pinnedInterests.length >= kMaxPinnedInterests) {
      setState(() => _pinNotice = '最多可置顶 $kMaxPinnedInterests 条偏好，请先移除旧条目');
      return;
    }
    _pinCtrl.clear();
    if (_pinNotice != null) setState(() => _pinNotice = null);
    await _saveProfile((latest) => latest.addPinnedInterest(text));
  }

  Future<void> _saveProfile(
    ReaderMemoryProfile Function(ReaderMemoryProfile) edit,
  ) async {
    final repo = ref.read(forumRepositoryProvider);
    final updated = await ref
        .read(livingArtifactStoreProvider)
        .editMemory(repo.siteId, repo.now.millisecondsSinceEpoch, edit);
    if (!mounted) return;
    ref.read(readerMemoryRevisionProvider.notifier).bump();
    setState(() => _profile = updated);
  }

  Widget _memoryRow({
    required String id,
    required String title,
    required String subtitle,
    required String evidence,
    required String badge,
    bool explicit = false,
  }) {
    final revision = _profile.revision;
    final change = revision?.added.contains(id) == true
        ? '新增'
        : revision?.updated.contains(id) == true
        ? '更新'
        : null;
    return _MemoryItemRow(
      title: title,
      subtitle: subtitle,
      evidence: evidence,
      badge: change == null ? badge : '$change · $badge',
      onRemove: () =>
          unawaited(_saveProfile((latest) => latest.reviseMemory(id, null))),
      editControl: explicit
          ? null
          : _editingId == id
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: const Key('memory_edit_input'),
                  controller: _editCtrl,
                  autofocus: true,
                  maxLength: 40,
                  decoration: InputDecoration(
                    labelText: '纠正记忆',
                    errorText: _editError,
                  ),
                  onChanged: (_) => setState(() => _editError = null),
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    EditorialButton(
                      label: '取消',
                      compact: true,
                      variant: EditorialButtonVariant.ghost,
                      onPressed: () => setState(() => _editingId = null),
                    ),
                    EditorialButton(
                      label: '保存',
                      key: const Key('memory_edit_save'),
                      compact: true,
                      variant: EditorialButtonVariant.ai,
                      onPressed: _editCtrl.text.trim().isEmpty
                          ? null
                          : () async {
                              final value = _editCtrl.text.trim();
                              if (value != title &&
                                  identical(
                                    _profile.reviseMemory(id, value),
                                    _profile,
                                  )) {
                                setState(() => _editError = '名称重复或过长，请换一个名称');
                                return;
                              }
                              await _saveProfile(
                                (latest) => latest.reviseMemory(id, value),
                              );
                              if (mounted) setState(() => _editingId = null);
                            },
                    ),
                  ],
                ),
              ],
            )
          : EditorialButton(
              key: Key('memory_edit_$id'),
              label: '纠正',
              compact: true,
              variant: EditorialButtonVariant.ghost,
              onPressed: () => setState(() {
                _editingId = id;
                _editError = null;
                _editCtrl.text = title;
              }),
            ),
    );
  }

  Future<void> _runDreamConsolidation() async {
    if (_dreaming) return;
    final settings = ref.read(appSettingsProvider);
    final effort = settings.llmReasoningEffort;
    final provider = widget.providerBuilder != null
        ? widget.providerBuilder!(settings)
        : ref
              .read(appDependenciesProvider)
              .createLlmProvider(
                settings,
                featureTag: 'readerMemoryDream',
                reasoningEffortOverride: effort,
              );
    final effectiveModel = settings.llmModel.trim();
    if (provider == null ||
        (widget.providerBuilder == null && effectiveModel.isEmpty)) {
      provider?.close();
      setState(() => _error = '尚未配置 AI 引擎、模型或 API Key，请先前往「设置 → AI 引擎」配置。');
      return;
    }

    final token = LlmCancelToken();
    final startMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    setState(() {
      _dreaming = true;
      _hairlinePhase = EditorialAiProgressPhase.tooling;
      _error = null;
      _cancelToken = token;
      _dreamStartedAtMs = startMs;
      _dreamLedger = AiStageLedger()
        ..report(
          const AiStageProgress(
            stepIndex: 1,
            totalSteps: 2,
            fraction: 0.15,
            title: '收集近期阅读与笔记信号',
          ),
          elapsedMs: 0,
          effortLabel: effort == LlmReasoningEffort.auto
              ? null
              : effort.shortLabel,
        );
    });
    try {
      final repo = ref.read(forumRepositoryProvider);
      final source = ForumIntelligenceSource(
        repo,
        ref.read(summaryStoreProvider),
        ref.read(hotRadarStoreProvider),
        () => ref.read(boardIntelligenceProvider),
      );
      final prompts = ref
          .read(boardIntelligenceProvider)
          .prompts(store: ref.read(promptOverrideStoreProvider));
      final agent = ForumResearchAgent(
        request: EditorialRequest(
          provider: provider,
          model: effectiveModel.isEmpty ? 'test-model' : effectiveModel,
          usageLedger: ref.read(usageLedgerProvider),
          prompts: prompts,
          budget: settings.toBudgetConfig(),
        ),
        store: ref.read(livingArtifactStoreProvider),
        forum: ForumAgentContext(
          repository: repo,
          intelligenceSource: source,
          profileStatsStore: ref.read(profileStatsStoreProvider),
        ),
        prompts: prompts,
      );
      final result = await agent.runMemoryDreamConsolidation(
        cancelToken: token,
        onProgress: (p) {
          if (!mounted) return;
          final nowTick = DateTime.now().toUtc().millisecondsSinceEpoch;
          setState(() {
            _dreamLedger.report(p, elapsedMs: nowTick - startMs);
          });
        },
      );
      ref.read(readerMemoryRevisionProvider.notifier).bump();
      if (!mounted) return;
      setState(() {
        _profile = result;
        _dreaming = false;
        _hairlinePhase = EditorialAiProgressPhase.completed;
        _cancelToken = null;
      });
    } on LlmCancelledException {
      if (!mounted) return;
      setState(() {
        _dreaming = false;
        _hairlinePhase = EditorialAiProgressPhase.cancelled;
        _cancelToken = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _dreaming = false;
        _hairlinePhase = EditorialAiProgressPhase.failed;
        _cancelToken = null;
        _error = DiagnosticText.redact(e.toString());
      });
    } finally {
      provider.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      readerMemoryRevisionProvider,
      (_, _) => unawaited(_loadProfile()),
    );
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    final automatic = ref.watch(
      aiTaskOrchestratorProvider.select(
        (s) => s.tasks[AiTaskOrchestrator.memoryDreamKey],
      ),
    );
    if (automatic != null && automatic.unreadCompleted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final current = ref
            .read(aiTaskOrchestratorProvider)
            .tasks[automatic.id];
        if (identical(current, automatic)) {
          ref
              .read(aiTaskOrchestratorProvider.notifier)
              .markTaskRead(automatic.id);
        }
      });
    }
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(height: 2, child: EditorialAiHairline(phase: _hairlinePhase)),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(top: 8, bottom: 12),
            children: <Widget>[
              if (automatic != null && automatic.isRunning) ...[
                aiStageCard(
                  automatic.stageProgress ??
                      const AiStageProgress(
                        stepIndex: 1,
                        totalSteps: 2,
                        fraction: 0,
                        title: '整理近 14 天阅读记忆',
                      ),
                  onStop: () => ref
                      .read(aiTaskOrchestratorProvider.notifier)
                      .cancel(automatic.id),
                ),
                const SizedBox(height: 12),
              ] else if (_dreaming) ...<Widget>[
                liveAiTrajectory(
                  key: const Key('reader_memory_dream_ledger'),
                  ledger: _dreamLedger.snapshot,
                  elapsedMs: nowMs - _dreamStartedAtMs,
                  onStop: () => _cancelToken?.cancel(),
                ),
                const SizedBox(height: 12),
              ] else ...<Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      _profile.lastDreamedDateKey != null
                          ? '上次整理：${_profile.lastDreamedDateKey}'
                          : '尚未执行过做梦整理',
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.inkMuted,
                      ),
                    ),
                    EditorialButton(
                      key: const Key('reader_memory_run_dream_btn'),
                      label: '立即整理近 14 天记忆',
                      icon: FLucideIcons.sparkles,
                      variant: EditorialButtonVariant.ai,
                      compact: true,
                      onPressed: _runDreamConsolidation,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              Text(
                '昨日回顾完成后，新增深读 5 帖或收藏、划线和笔记共 3 条时，自动调用 AI 整理。两次整理至少间隔 3 天，手动整理不限。整理后直接生效，置顶偏好不变。',
                style: type.uiLabel.copyWith(
                  fontSize: 12,
                  color: tokens.inkSecondary,
                ),
              ),
              const SizedBox(height: 12),
              if (_profile.revision case final revision?) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '上次整理 · ${revision.detail}',
                      style: type.uiLabel.copyWith(color: tokens.accentAi),
                    ),
                    if (revision.changed)
                      EditorialButton(
                        key: const Key('memory_undo_dream'),
                        label: '撤销本次整理',
                        compact: true,
                        variant: EditorialButtonVariant.subtle,
                        onPressed: () {
                          final now = ref.read(forumRepositoryProvider).now;
                          unawaited(
                            _saveProfile(
                              (latest) => latest.undoDream(
                                revision.atMs,
                                now.millisecondsSinceEpoch,
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              if (_error != null) ...<Widget>[
                EditorialStatusBanner(
                  tone: EditorialBannerTone.warn,
                  message: _error!,
                ),
                const SizedBox(height: 12),
              ],
              _MemorySectionHeader(
                label: '置顶偏好 · 做梦不覆盖 (${_profile.pinnedInterests.length})',
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Theme(
                      data: DejavuThemeFactory.studioEditorTheme(context),
                      child: TextField(
                        key: const Key('reader_memory_pin_input'),
                        controller: _pinCtrl,
                        onChanged: (_) {
                          if (_pinNotice != null) {
                            setState(() => _pinNotice = null);
                          }
                        },
                        onSubmitted: (_) => unawaited(_addPinnedInterest()),
                        style: type.uiLabel.copyWith(fontSize: 13),
                        decoration: InputDecoration(
                          hintText: '手动置顶长期偏好（如：数码硬件、NAS、苹果二手）',
                          hintStyle: TextStyle(
                            color: tokens.inkMuted,
                            fontSize: 12,
                          ),
                          isDense: true,
                          filled: true,
                          fillColor: tokens.bgSubtle,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 9,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rSm,
                            ),
                            borderSide: BorderSide(color: tokens.borderSubtle),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rSm,
                            ),
                            borderSide: BorderSide(color: tokens.borderSubtle),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rSm,
                            ),
                            borderSide: BorderSide(
                              color: tokens.accentAi,
                              width: 1.2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  EditorialButton(
                    key: const Key('reader_memory_pin_add_btn'),
                    label: '置顶',
                    icon: FLucideIcons.plus,
                    variant: EditorialButtonVariant.subtle,
                    compact: true,
                    onPressed: () => unawaited(_addPinnedInterest()),
                  ),
                ],
              ),
              if (_pinNotice != null) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  _pinNotice!,
                  key: const Key('reader_memory_pin_notice'),
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: tokens.semanticWarning,
                  ),
                ),
              ],
              if (_profile.pinnedInterests.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                _MemoryCardList(
                  children: <Widget>[
                    for (final item in _profile.pinnedInterests)
                      _MemoryItemRow(
                        title: item,
                        subtitle: '',
                        evidence: '手动固定 · 最高优先级',
                        badge: '置顶',
                        onRemove: () {
                          if (_pinNotice != null) {
                            setState(() => _pinNotice = null);
                          }
                          unawaited(
                            _saveProfile(
                              (latest) => latest.removePinnedInterest(item),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              if (_profile.mutedFollows.isNotEmpty) ...[
                _MemorySectionHeader(
                  label: '已静音追更 · 14 天自动过期 (${_profile.mutedFollows.length})',
                ),
                _MemoryCardList(
                  children: [
                    for (final follow in _profile.mutedFollows)
                      _MemoryItemRow(
                        title: follow.title,
                        subtitle:
                            '静音至 ${localDateKey(DateTime.fromMillisecondsSinceEpoch(follow.expiresAtMs))}',
                        evidence: '',
                        badge: '恢复追踪',
                        onRemove: () => _saveProfile(
                          (latest) => latest.setMuted(
                            follow.threadId,
                            follow.title,
                            ref
                                .read(forumRepositoryProvider)
                                .now
                                .millisecondsSinceEpoch,
                            false,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
              ],
              if (!_profile.hasDreamedEntries) ...<Widget>[
                const EditorialEmptyState(
                  icon: FLucideIcons.sparkles,
                  title: '还没有沉淀的做梦记忆',
                  subtitle: '长期关注需要跨日、跨帖的依据。近期课题和自动降权保留 7 天。你也可以随时手动整理。',
                ),
              ] else ...<Widget>[
                if (_profile.summaryLine.isNotEmpty) ...<Widget>[
                  Container(
                    padding: const EdgeInsets.only(left: 11, top: 3, bottom: 3),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(color: tokens.accentAi, width: 2),
                      ),
                    ),
                    child: Text(
                      _profile.summaryLine,
                      style: type.readingBody.copyWith(
                        fontSize: 14,
                        height: 1.55,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                if (_profile.stableInterests.isNotEmpty) ...<Widget>[
                  _MemorySectionHeader(
                    label: '长期稳定关注 (${_profile.stableInterests.length})',
                  ),
                  const SizedBox(height: 6),
                  _MemoryCardList(
                    children: <Widget>[
                      for (final item in _profile.stableInterests)
                        _memoryRow(
                          id: item.id,
                          title: item.topic,
                          subtitle: item.why,
                          evidence: item.evidence.join(' · '),
                          badge: item.confidence == 'high' ? '高置信' : '中置信',
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],

                if (_profile.activeQuests.isNotEmpty) ...<Widget>[
                  _MemorySectionHeader(
                    label: '近期课题 · 自动衰减 (${_profile.activeQuests.length})',
                  ),
                  const SizedBox(height: 6),
                  _MemoryCardList(
                    children: <Widget>[
                      for (final q in _profile.activeQuests)
                        _memoryRow(
                          id: q.id,
                          title: q.quest,
                          subtitle: '',
                          evidence: q.evidence.join(' · '),
                          badge: '余 ${q.remainingDaysAt(nowMs)} 天',
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],

                if (_profile.explorationEdges.isNotEmpty) ...<Widget>[
                  _MemorySectionHeader(
                    label: '破茧邻接地带 (${_profile.explorationEdges.length})',
                  ),
                  const SizedBox(height: 6),
                  _MemoryCardList(
                    children: <Widget>[
                      for (final edge in _profile.explorationEdges)
                        _memoryRow(
                          id: edge.id,
                          explicit: edge.sourceKind == explicitSerendipity,
                          title: edge.direction,
                          subtitle: edge.bridge,
                          evidence: edge.evidence.join(' · '),
                          badge: edge.sourceKind == explicitSerendipity
                              ? '多看这类'
                              : '破茧',
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],

                if (_profile.muteSignals.isNotEmpty) ...<Widget>[
                  _MemorySectionHeader(
                    label: '降权与秒关噪声隔离 (${_profile.muteSignals.length})',
                  ),
                  const SizedBox(height: 6),
                  _MemoryCardList(
                    children: <Widget>[
                      for (final m in _profile.muteSignals)
                        _memoryRow(
                          id: m.id,
                          explicit: m.sourceKind == explicitSerendipity,
                          title: m.pattern,
                          subtitle: m.reason,
                          evidence: '',
                          badge: m.sourceKind == explicitSerendipity
                              ? '少推这类'
                              : '已隔离',
                        ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _MemorySectionHeader extends StatelessWidget {
  const _MemorySectionHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Text(
      label,
      style: type.metaMono.copyWith(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: tokens.inkSecondary,
      ),
    );
  }
}

class _MemoryCardList extends StatelessWidget {
  const _MemoryCardList({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < children.length; i++) ...<Widget>[
            if (i > 0) Divider(height: 1, color: tokens.borderSubtle),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _MemoryItemRow extends StatelessWidget {
  const _MemoryItemRow({
    required this.title,
    required this.subtitle,
    required this.evidence,
    required this.badge,
    required this.onRemove,
    this.editControl,
  });

  final String title;
  final String subtitle;
  final String evidence;
  final String badge;
  final VoidCallback onRemove;
  final Widget? editControl;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      title,
                      style: type.uiLabel.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5.5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.accentAiSoft,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rXs,
                        ),
                      ),
                      child: Text(
                        badge,
                        style: type.metaMono.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: tokens.accentAi,
                        ),
                      ),
                    ),
                  ],
                ),
                if (subtitle.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: type.uiLabel.copyWith(
                      fontSize: 12.2,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ],
                if (evidence.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    '依据：$evidence',
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                ],
                if (editControl != null) ...[
                  const SizedBox(height: 4),
                  editControl!,
                ],
              ],
            ),
          ),
          const SizedBox(width: 4),
          Tooltip(
            message: badge == '恢复追踪' ? '恢复追踪' : '移除该条记忆',
            child: Material(
              color: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onRemove,
                child: SizedBox(
                  width: 38,
                  height: 38,
                  child: Center(
                    child: Icon(
                      FLucideIcons.x,
                      size: 15,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
