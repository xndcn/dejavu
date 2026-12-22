import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_update/app_update.dart';
import 'update_panel.dart';
import '../../core/forum_image_store.dart';
import '../../core/providers.dart';
import '../../core/settings_state.dart';
import '../debug/debug_widgets.dart' show confirmDebug;
import '../feedback/quick_feedback_popover.dart';
import '../profile/profile_widgets.dart' show formatGroupedInt;
import 'output_limit_field.dart';
import 'model_autocomplete_field.dart';
import 'prompt_workshop.dart';
import '../ai_studio/reader_memory_sheet.dart';
import 'typography_studio_panel.dart';
import 'usage_ledger_page.dart';

String formatStorageBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
}

/// Editorial secondary-page wrapper for mobile drill-down menus.
class EditorialSettingsSubpageScaffold extends StatelessWidget {
  const EditorialSettingsSubpageScaffold({
    required this.title,
    required this.kicker,
    required this.child,
    this.scrollable = true,
    this.maxWidth = 720,
    this.onBack,
    super.key,
  });

  final String title;
  final String kicker;
  final Widget child;
  final bool scrollable;
  final double maxWidth;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Scaffold(
      backgroundColor: tokens.bgCanvas,
      appBar: AppBar(
        backgroundColor: tokens.bgCanvas,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: Icon(
            FLucideIcons.arrowLeft,
            size: 18,
            color: tokens.inkPrimary,
          ),
          onPressed: onBack ?? () => Navigator.of(context).maybePop(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              kicker,
              style: type.microCaps.copyWith(
                fontSize: 9.5,
                color: tokens.accentPrimary,
              ),
            ),
            Text(title, style: type.sectionHeading.copyWith(fontSize: 16)),
          ],
        ),
      ),
      body: scrollable
          ? Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
                  child: child,
                ),
              ),
            )
          : Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: child,
              ),
            ),
    );
  }
}

/// Secondary panel 1: Appearance Typography Studio (Mode 3) & Reading Behavior tabs.
class AppearanceSettingsPanel extends StatelessWidget {
  const AppearanceSettingsPanel({
    super.key,
    this.fillViewport = false,
    this.initialTab,
  });

  final bool fillViewport;
  final AppearanceSettingsTab? initialTab;

  @override
  Widget build(BuildContext context) => TypographyAndBehaviorPanel(
    fillViewport: fillViewport,
    initialTab: initialTab,
  );
}

class AiEngineSettingsPage extends StatelessWidget {
  const AiEngineSettingsPage({
    this.providerBuilder,
    this.csvExportDirectoryOverride,
    this.revealOutputLimit = false,
    this.initialTab,
    this.onBudgetChanged,
    super.key,
  });

  final LlmProviderBuilder? providerBuilder;
  final Directory? csvExportDirectoryOverride;
  final bool revealOutputLimit;
  final AiSettingsTab? initialTab;
  final VoidCallback? onBudgetChanged;

  @override
  Widget build(BuildContext context) => EditorialSettingsSubpageScaffold(
    kicker: 'BYO AI STUDIO & LEDGER',
    title: 'AI 引擎、工坊与账本',
    child: AiEngineSettingsPanel(
      providerBuilder: providerBuilder,
      csvExportDirectoryOverride: csvExportDirectoryOverride,
      revealOutputLimit: revealOutputLimit,
      initialTab: initialTab,
      onBudgetChanged: onBudgetChanged,
    ),
  );

  static Future<void> openAtOutputLimit(BuildContext context) =>
      Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => const AiEngineSettingsPage(
            revealOutputLimit: true,
            initialTab: AiSettingsTab.connection,
          ),
        ),
      );
}

/// Secondary panel 2: 3-Tab BYO OpenAI-compatible LLM Engine, Web & Prompts,
/// and Upgraded Usage & Budget Analytics Ledger.
class AiEngineSettingsPanel extends ConsumerStatefulWidget {
  const AiEngineSettingsPanel({
    super.key,
    this.providerBuilder,
    this.csvExportDirectoryOverride,
    this.desktopSplit = false,
    this.revealOutputLimit = false,
    this.initialTab,
    this.onBudgetChanged,
  });

  final bool desktopSplit;
  final bool revealOutputLimit;
  final AiSettingsTab? initialTab;
  final LlmProviderBuilder? providerBuilder;
  final Directory? csvExportDirectoryOverride;
  final VoidCallback? onBudgetChanged;

  @override
  ConsumerState<AiEngineSettingsPanel> createState() =>
      _AiEngineSettingsPanelState();
}

class _AiEngineSettingsPanelState extends ConsumerState<AiEngineSettingsPanel> {
  final _outputLimitAnchor = GlobalKey();
  late final TextEditingController _baseUrlCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _apiKeyCtrl;
  late int _contextWindow;
  int? get _draftOutputLimit =>
      OutputLimitField.parse(_maxOutCtrl.text, _contextWindow);
  late final TextEditingController _maxOutCtrl;
  late final TextEditingController _searxngUrlCtrl;

  String _presetId = 'openai';
  bool _threadSummaryEnabled = true;
  LlmApiMode _apiMode = LlmApiMode.auto;
  LlmReasoningEffort _reasoningEffort = AppSettings.defaultReasoningEffort;
  AiWebSearchMode _webSearchMode = AiWebSearchMode.auto;
  bool _allowJinaReader = false;
  bool _obscureApiKey = true;
  bool _advancedExpanded = false;
  ReaderMemoryProfile _memoryProfile = const ReaderMemoryProfile();

  bool _showWorkshop = false;
  Set<AiPromptKey> _customKeys = <AiPromptKey>{};

  Future<void> _refreshCount() async {
    final list = await ref.read(promptOverrideStoreProvider).list();
    if (!mounted) return;
    setState(() => _customKeys = list.map((item) => item.key).toSet());
  }

  Future<void> _refreshMemoryProfile() async {
    final store = ref.read(livingArtifactStoreProvider);
    final siteId = ref.read(forumRepositoryProvider).siteId;
    final profile = await loadReaderMemoryProfileWithMigration(
      store: store,
      siteId: siteId,
      settingsController: ref.read(appSettingsProvider.notifier),
    );
    if (!mounted) return;
    setState(() => _memoryProfile = profile);
  }

  bool _testingConnection = false;
  String? _connectionStatus;
  bool _connectionOk = false;

  LlmCancelToken? _fetchModelsCancelToken;
  List<String> _discoveredModels = const <String>[];
  ModelCatalogFetchStatus _modelFetchStatus = ModelCatalogFetchStatus.idle;
  String? _modelFetchError;
  String? _fetchedBaseUrlKey;
  int _modelOpenSignal = 0;
  String? _saveNotice;
  @override
  void initState() {
    super.initState();
    final s = ref.read(appSettingsProvider);
    unawaited(_refreshCount());
    unawaited(_refreshMemoryProfile());
    _advancedExpanded = widget.revealOutputLimit;
    if (widget.revealOutputLimit || widget.initialTab != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final desiredTab = widget.revealOutputLimit
            ? AiSettingsTab.connection
            : widget.initialTab;
        if (desiredTab != null) {
          ref.read(aiSettingsTabProvider.notifier).set(desiredTab);
        }
        if (widget.revealOutputLimit) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            final target = _outputLimitAnchor.currentContext;
            if (target != null) {
              unawaited(Scrollable.ensureVisible(target, alignment: 0.28));
            }
          });
        }
      });
    }
    _presetId = s.llmPresetId;
    _threadSummaryEnabled = s.threadSummaryEnabled;
    _apiMode = s.llmApiMode;
    _reasoningEffort = s.llmReasoningEffort;
    _webSearchMode = s.webSearchMode;
    _allowJinaReader = s.allowJinaReader;
    _searxngUrlCtrl = TextEditingController(text: s.searxngUrl);

    _baseUrlCtrl = TextEditingController(text: s.llmBaseUrl);
    _modelCtrl = TextEditingController(text: s.llmModel);
    _apiKeyCtrl = TextEditingController(text: s.apiKey);
    _contextWindow = s.contextWindow;
    _maxOutCtrl = TextEditingController(text: '${s.maxOutputTokens}');
    _hydrateModelCatalogFromSessionCache(s.llmBaseUrl);
    _baseUrlCtrl.addListener(_onBaseUrlChanged);
  }

  @override
  void dispose() {
    _fetchModelsCancelToken?.cancel();
    _fetchModelsCancelToken = null;
    _baseUrlCtrl.removeListener(_onBaseUrlChanged);
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    _apiKeyCtrl.dispose();
    _maxOutCtrl.dispose();
    _searxngUrlCtrl.dispose();
    super.dispose();
  }

  void _hydrateModelCatalogFromSessionCache(String baseUrl) {
    final cached = ref
        .read(llmModelCatalogCacheProvider.notifier)
        .lookup(baseUrl);
    if (cached == null) return;
    _discoveredModels = cached.models;
    _modelFetchStatus = cached.status;
    _modelFetchError = cached.errorMessage;
    _fetchedBaseUrlKey = cached.normalizedBaseUrl;
  }

  void _onBaseUrlChanged() {
    final newKey = normalizeModelCatalogBaseUrlKey(_baseUrlCtrl.text);
    if (newKey == _fetchedBaseUrlKey &&
        _modelFetchStatus != ModelCatalogFetchStatus.stale) {
      return;
    }
    if (_fetchModelsCancelToken != null) {
      _fetchModelsCancelToken!.cancel();
      _fetchModelsCancelToken = null;
    }
    final cached = ref
        .read(llmModelCatalogCacheProvider.notifier)
        .lookup(newKey);
    setState(() {
      if (cached != null) {
        _discoveredModels = cached.models;
        _modelFetchStatus = cached.status;
        _modelFetchError = cached.errorMessage;
        _fetchedBaseUrlKey = cached.normalizedBaseUrl;
      } else {
        final hadCatalog =
            _discoveredModels.isNotEmpty || _fetchedBaseUrlKey != null;
        _discoveredModels = const <String>[];
        _modelFetchError = null;
        _modelFetchStatus = hadCatalog
            ? ModelCatalogFetchStatus.stale
            : ModelCatalogFetchStatus.idle;
      }
    });
  }

  AppSettings _draftSettings() {
    final current = ref.read(appSettingsProvider);
    return current.copyWith(
      threadSummaryEnabled: _threadSummaryEnabled,
      llmPresetId: _presetId,
      llmBaseUrl: _baseUrlCtrl.text.trim(),
      llmModel: _modelCtrl.text.trim(),
      apiKey: _apiKeyCtrl.text.trim(),
      contextWindow: _contextWindow,
      maxOutputTokens: _draftOutputLimit ?? current.maxOutputTokens,
      llmApiMode: _apiMode,
      llmReasoningEffort: _reasoningEffort,
      webSearchMode: _webSearchMode,
      searxngUrl: _searxngUrlCtrl.text.trim(),
      allowJinaReader: _allowJinaReader,
    );
  }

  Future<void> _saveLlmSettings() async {
    final maxOut = _draftOutputLimit;
    if (maxOut == null) return;
    final current = ref.read(appSettingsProvider);
    final ctrl = ref.read(appSettingsProvider.notifier);
    final ok = await ctrl.saveLlmConfig(
      aiEnabled: current.aiEnabled,
      threadSummaryEnabled: _threadSummaryEnabled,
      presetId: _presetId,
      baseUrl: _baseUrlCtrl.text,
      model: _modelCtrl.text,
      contextWindow: _contextWindow,
      maxOutputTokens: maxOut,
      dailyTokenLimit: current.dailyTokenLimit,
      monthlyTokenLimit: current.monthlyTokenLimit,
      inputPricePerMillion: current.inputPricePerMillion,
      outputPricePerMillion: current.outputPricePerMillion,
      llmApiMode: _apiMode,
      llmReasoningEffort: _reasoningEffort,
      webSearchMode: _webSearchMode,
      searxngUrl: _searxngUrlCtrl.text.trim(),
      allowJinaReader: _allowJinaReader,
      apiKey: _apiKeyCtrl.text,
    );
    if (!mounted) return;
    if (!ok) {
      await _showSecretFallbackDialog();
      return;
    }
    unawaited(HapticFeedback.lightImpact());
    setState(() => _saveNotice = 'AI 配置已安全保存');
  }

  Future<void> _showSecretFallbackDialog() async {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final choice = await showDialog<SecretFallbackMode>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: tokens.bgSurface,
        title: Text('系统密钥环不可用', style: type.sectionHeading),
        content: Text(
          '当前 Linux 环境无法访问 libsecret / 系统密钥环。为保障安全，Dejavu 绝不静默降级明文存储，请选择 API Key 的保存方式：',
          style: type.quoteBody,
        ),
        actions: <Widget>[
          EditorialButton(
            key: const Key('fallback_memory_only'),
            label: '仅本次运行保存在内存',
            compact: true,
            variant: EditorialButtonVariant.subtle,
            onPressed: () => Navigator.pop(ctx, SecretFallbackMode.memoryOnly),
          ),
          EditorialButton(
            key: const Key('fallback_file_0600'),
            label: '以 0600 权限保存至私有目录',
            compact: true,
            onPressed: () => Navigator.pop(ctx, SecretFallbackMode.file0600),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    final ctrl = ref.read(appSettingsProvider.notifier);
    await ctrl.switchSecretFallback(choice);
    await _saveLlmSettings();
  }

  Future<void> _fetchModels() async {
    final draft = _draftSettings();
    if (draft.llmBaseUrl.isEmpty && widget.providerBuilder == null) {
      setState(() {
        _modelFetchStatus = ModelCatalogFetchStatus.error;
        _modelFetchError = '请先填写 Base URL';
      });
      return;
    }
    final targetKey = normalizeModelCatalogBaseUrlKey(draft.llmBaseUrl);
    final provider = widget.providerBuilder != null
        ? widget.providerBuilder!(draft)
        : OpenAiCompatibleProvider(
            traceObserver: ref.read(appDependenciesProvider).debugHub,
            featureTag: 'settings',
            apiKey: draft.apiKey,
            baseUrl: draft.llmBaseUrl,
            model: draft.llmModel.isEmpty ? 'gpt-6.1-terra' : draft.llmModel,
            id: draft.llmPresetId,
          );
    if (provider == null) return;

    _fetchModelsCancelToken?.cancel();
    final cancelToken = LlmCancelToken();
    _fetchModelsCancelToken = cancelToken;

    setState(() {
      _modelFetchStatus = ModelCatalogFetchStatus.loading;
      _modelFetchError = null;
      _connectionStatus = null;
    });
    try {
      final metadata = provider is OpenAiCompatibleProvider
          ? await provider.listModelsWithMetadata(cancelToken: cancelToken)
          : [
              for (final id in await provider.listModels(
                cancelToken: cancelToken,
              ))
                DiscoveredModelInfo(id: id),
            ];
      final models = [for (final item in metadata) item.id];
      final prices = {
        for (final item in metadata)
          if (item.pricing != null) item.id: item.pricing!,
      };
      if (!mounted ||
          cancelToken.isCancelled ||
          normalizeModelCatalogBaseUrlKey(_baseUrlCtrl.text) != targetKey) {
        return;
      }
      final status = models.isEmpty
          ? ModelCatalogFetchStatus.notSupported
          : ModelCatalogFetchStatus.ready;
      if (targetKey.isNotEmpty) {
        if (!isLocalFreeEndpoint(targetKey, providerId: draft.llmPresetId)) {
          unawaited(
            ref
                .read(appSettingsProvider.notifier)
                .saveEndpointPrices(targetKey, prices),
          );
        }
        ref
            .read(llmModelCatalogCacheProvider.notifier)
            .put(
              CachedModelCatalog(
                normalizedBaseUrl: targetKey,
                models: models,
                endpointNativePricing: prices,
                contextWindows: {
                  for (final item in metadata)
                    if (item.contextWindow != null)
                      item.id: item.contextWindow!,
                },
                status: status,
                fetchedAt: DateTime.now(),
              ),
            );
      }
      setState(() {
        _discoveredModels = models;
        _modelFetchStatus = status;
        _modelFetchError = null;
        _fetchedBaseUrlKey = targetKey;
        if (models.isNotEmpty) {
          if (_modelCtrl.text.trim().isEmpty) {
            final first = ModelCatalogMatcher.firstRecommendedChatModel(models);
            if (first != null) _modelCtrl.text = first;
          }
          _modelOpenSignal++;
        }
      });
    } on LlmCancelledException {
      if (!mounted || cancelToken.isCancelled) return;
      setState(() {
        _modelFetchStatus = _discoveredModels.isNotEmpty
            ? ModelCatalogFetchStatus.ready
            : ModelCatalogFetchStatus.idle;
      });
    } catch (error) {
      if (!mounted ||
          cancelToken.isCancelled ||
          normalizeModelCatalogBaseUrlKey(_baseUrlCtrl.text) != targetKey) {
        return;
      }
      final message = switch (error) {
        LlmAuthException() => '鉴权失败，请检查 API Key（可手动填写）',
        LlmRateLimitException() => '请求过于频繁，请稍后重试',
        LlmNetworkException() => '网络超时或连接失败（可手动填写）',
        _ => '拉取模型列表失败（可手动填写）',
      };
      setState(() {
        // Keep previously discovered models for the same endpoint on transient errors.
        if (_fetchedBaseUrlKey != targetKey) {
          _discoveredModels = const <String>[];
        }
        _modelFetchStatus = ModelCatalogFetchStatus.error;
        _modelFetchError = message;
      });
    } finally {
      if (identical(_fetchModelsCancelToken, cancelToken)) {
        _fetchModelsCancelToken = null;
      }
      provider.close();
    }
  }

  Future<void> _testConnection() async {
    final draft = _draftSettings();
    final settingsCtrl = ref.read(appSettingsProvider.notifier);
    final provider = widget.providerBuilder != null
        ? widget.providerBuilder!(draft)
        : OpenAiCompatibleProvider(
            traceObserver: ref.read(appDependenciesProvider).debugHub,
            featureTag: 'settings',
            apiKey: draft.apiKey,
            baseUrl: draft.llmBaseUrl,
            model: draft.llmModel,
            id: draft.llmPresetId,
            apiMode: draft.llmApiMode,
            reasoningEffort: draft.llmReasoningEffort,
            onProtocolNegotiated: (baseUrl, model, protocol) {
              unawaited(
                settingsCtrl.recordNegotiatedProtocol(baseUrl, model, protocol),
              );
            },
          );
    if (provider == null) {
      setState(() {
        _connectionOk = false;
        _connectionStatus = '请先填写 Base URL 与模型名';
      });
      return;
    }

    setState(() {
      _testingConnection = true;
      _connectionStatus = null;
    });
    try {
      await settingsCtrl.recordVision(draft.llmBaseUrl, draft.llmModel, true);
      final latency = await provider.testConnection();
      if (!mounted) return;
      var status = '连接正常 · ${latency.inMilliseconds}ms';
      if (provider is OpenAiCompatibleProvider &&
          provider.resolvedProtocol != null) {
        final resolved = provider.resolvedProtocol!;
        if (draft.llmApiMode == LlmApiMode.auto) {
          await settingsCtrl.recordNegotiatedProtocol(
            draft.llmBaseUrl,
            draft.llmModel,
            resolved,
          );
        }
        final fallbackTag = provider.didAutoFallback ? '（已自动回落）' : '';
        status =
            '连接正常 · ${resolved.displayLabel}$fallbackTag · ${latency.inMilliseconds}ms';
      }
      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _testingConnection = false;
        _connectionOk = true;
        _connectionStatus = status;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _testingConnection = false;
        _connectionOk = false;
        _connectionStatus = error is LlmException
            ? error.message
            : '连接失败，请检查端点与 API Key';
      });
    } finally {
      provider.close();
    }
  }

  String _advancedSummaryLine(AppSettings settings) {
    final apiPart = switch (_apiMode) {
      LlmApiMode.auto => () {
        final cached = settings.negotiatedProtocolFor(
          _baseUrlCtrl.text,
          _modelCtrl.text,
        );
        return cached == null
            ? '自动(Responses 优先)'
            : '自动(${cached == LlmResolvedProtocol.responses ? 'Responses' : 'Chat'})';
      }(),
      LlmApiMode.chatCompletions => 'Chat',
      LlmApiMode.responses => 'Responses',
    };
    final effortPart = '思考${_reasoningEffort.shortLabel}';
    final outTok = _draftOutputLimit ?? settings.maxOutputTokens;
    return '$apiPart · $effortPart · 输出 ${formatGroupedInt(outTok)} tok';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);
    final activeTab = ref.watch(aiSettingsTabProvider);
    ref.listen(aiSettingsTabProvider, (_, next) {
      if (next != AiSettingsTab.connection && _fetchModelsCancelToken != null) {
        _fetchModelsCancelToken?.cancel();
        _fetchModelsCancelToken = null;
        _modelFetchStatus = ModelCatalogFetchStatus.idle;
        _hydrateModelCatalogFromSessionCache(_baseUrlCtrl.text);
      }
    });
    ref.listen<int>(
      readerMemoryRevisionProvider,
      (_, _) => unawaited(_refreshMemoryProfile()),
    );
    final definitions = ref.watch(boardIntelligenceProvider).availablePrompts;
    final customCount = definitions
        .where((def) => _customKeys.contains(def.key))
        .length;
    Widget workshop() => PromptWorkshop(
      definitions: definitions,
      store: ref.read(promptOverrideStoreProvider),
      readerMemory: _memoryProfile,
      onSaved: _refreshCount,
    );
    if (_showWorkshop) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Align(
            alignment: Alignment.centerLeft,
            child: EditorialButton(
              label: '返回 AI 引擎',
              icon: FLucideIcons.arrowLeft,
              variant: EditorialButtonVariant.ghost,
              onPressed: () => setState(() => _showWorkshop = false),
            ),
          ),
          const SizedBox(height: 12),
          workshop(),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EditorialSegmentedControl<AiSettingsTab>(
          key: const Key('ai_settings_subtab_control'),
          maxLabelLines: 2,
          segments: const <EditorialSegment<AiSettingsTab>>[
            EditorialSegment(value: AiSettingsTab.connection, label: '引擎连接'),
            EditorialSegment(
              value: AiSettingsTab.webAndPrompts,
              label: '联网与提示词',
            ),
            EditorialSegment(
              value: AiSettingsTab.usageAndBudget,
              label: '用量与预算',
            ),
          ],
          selected: activeTab,
          onChanged: (tab) => ref.read(aiSettingsTabProvider.notifier).set(tab),
        ),
        const SizedBox(height: 14),
        switch (activeTab) {
          AiSettingsTab.connection => _buildConnectionTab(
            context,
            tokens: tokens,
            type: type,
            settings: settings,
          ),
          AiSettingsTab.webAndPrompts => _buildWebAndPromptsTab(
            context,
            tokens: tokens,
            type: type,
            customCount: customCount,
            totalPromptCount: definitions.length,
          ),
          AiSettingsTab.usageAndBudget => UsageLedgerCard(
            exportDirectoryOverride: widget.csvExportDirectoryOverride,
            onBudgetChanged: widget.onBudgetChanged,
          ),
        },
      ],
    );
  }

  Widget _buildConnectionTab(
    BuildContext context, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required AppSettings settings,
  }) {
    final fallbackLabel = switch (settings.secretFallbackMode) {
      SecretFallbackMode.secure => '系统密钥环',
      SecretFallbackMode.memoryOnly => '仅本次内存',
      SecretFallbackMode.file0600 => '0600 私有文件',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text('AI 引擎配置（自带 OpenAI 兼容端点）', style: type.microCaps),
        const SizedBox(height: 8),
        DejavuSurface(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '启用 AI 能力（总结 / 追问 / 简报 / 雷达）',
                      style: type.uiLabel,
                    ),
                  ),
                  const SizedBox(width: 12),
                  EditorialSwitch(
                    key: const Key('settings_ai_enabled_switch'),
                    value: settings.aiEnabled,
                    activeColor: tokens.accentAi,
                    onChanged: (v) =>
                        ref.read(appSettingsProvider.notifier).setAiEnabled(v),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text('端点预设', style: type.microCaps),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final preset in LlmEndpointPreset.all)
                    InkWell(
                      onTap: () {
                        setState(() {
                          _presetId = preset.id;
                          _contextWindow = preset.defaultContextWindow;
                        });
                        if (preset.baseUrl.isNotEmpty) {
                          _baseUrlCtrl.text = preset.baseUrl;
                        }
                      },
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rPill,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _presetId == preset.id
                              ? tokens.accentAiSoft
                              : tokens.bgSubtle,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rPill,
                          ),
                          border: Border.all(
                            color: _presetId == preset.id
                                ? tokens.accentAiBorder
                                : tokens.borderSubtle,
                          ),
                        ),
                        child: Text(
                          preset.label,
                          style: type.uiLabel.copyWith(
                            fontSize: 12,
                            color: _presetId == preset.id
                                ? tokens.accentAi
                                : tokens.inkSecondary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              _LabeledInput(
                label: 'Base URL',
                controller: _baseUrlCtrl,
                hint: 'https://api.openai.com/v1',
                fieldKey: const Key('settings_base_url'),
              ),
              const SizedBox(height: 12),
              _LabeledInput(
                label: 'API Key（当前存储：$fallbackLabel）',
                controller: _apiKeyCtrl,
                hint: 'sk-...',
                obscureText: _obscureApiKey,
                fieldKey: const Key('settings_api_key'),
                suffix: IconButton(
                  onPressed: () =>
                      setState(() => _obscureApiKey = !_obscureApiKey),
                  icon: Icon(
                    _obscureApiKey ? FLucideIcons.eye : FLucideIcons.eyeOff,
                    size: 16,
                    color: tokens.inkMuted,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ModelAutocompleteField(
                endpoint: _baseUrlCtrl.text,
                providerId: _presetId,
                controller: _modelCtrl,
                models: _discoveredModels,
                fetchStatus: _modelFetchStatus,
                errorMessage: _modelFetchError,
                openSignal: _modelOpenSignal,
                onFetchModels: _fetchModels,
                onModelChanged: (_) {
                  if (_saveNotice != null) {
                    setState(() => _saveNotice = null);
                  }
                },
              ),
              const SizedBox(height: 16),
              // Progressive disclosure accordion for Protocol · Reasoning · Output Limit
              Container(
                decoration: BoxDecoration(
                  color: tokens.bgCanvas,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    InkWell(
                      key: const Key('settings_ai_advanced_toggle'),
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                      onTap: () {
                        unawaited(HapticFeedback.selectionClick());
                        setState(() => _advancedExpanded = !_advancedExpanded);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    '高级参数（协议 · 推理强度 · 输出上限）',
                                    style: type.uiLabel.copyWith(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  ListenableBuilder(
                                    listenable: Listenable.merge(<Listenable>[
                                      _baseUrlCtrl,
                                      _modelCtrl,
                                      _maxOutCtrl,
                                    ]),
                                    builder: (context, _) => Text(
                                      _advancedSummaryLine(settings),
                                      key: const Key(
                                        'settings_ai_advanced_summary',
                                      ),
                                      style: type.metaMono.copyWith(
                                        fontSize: 11,
                                        color: tokens.inkMuted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              _advancedExpanded
                                  ? FLucideIcons.chevronUp
                                  : FLucideIcons.chevronDown,
                              size: 15,
                              color: tokens.inkMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_advancedExpanded) ...<Widget>[
                      Divider(height: 1, color: tokens.borderSubtle),
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Text(
                              '接口协议（API 模式）',
                              style: type.uiLabel.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '自动模式优先尝试 /v1/responses，不支持时回落至 /v1/chat/completions 并本地缓存 14 天。',
                              style: type.metaMono.copyWith(
                                fontSize: 11,
                                color: tokens.inkMuted,
                                height: 1.45,
                              ),
                            ),
                            const SizedBox(height: 8),
                            EditorialSegmentedControl<LlmApiMode>(
                              key: const Key('settings_llm_api_mode'),
                              maxLabelLines: 2,
                              segments: const <EditorialSegment<LlmApiMode>>[
                                EditorialSegment(
                                  value: LlmApiMode.auto,
                                  label: '自动(推荐)',
                                ),
                                EditorialSegment(
                                  value: LlmApiMode.chatCompletions,
                                  label: 'Chat',
                                ),
                                EditorialSegment(
                                  value: LlmApiMode.responses,
                                  label: 'Responses',
                                ),
                              ],
                              selected: _apiMode,
                              onChanged: (mode) {
                                setState(() {
                                  _apiMode = mode;
                                  _saveNotice = null;
                                });
                                unawaited(_saveLlmSettings());
                              },
                            ),
                            ...<Widget>[
                              const SizedBox(height: 8),
                              ListenableBuilder(
                                listenable: Listenable.merge(<Listenable>[
                                  _baseUrlCtrl,
                                  _modelCtrl,
                                ]),
                                builder: (context, _) {
                                  final cached = settings.negotiatedProtocolFor(
                                    _baseUrlCtrl.text,
                                    _modelCtrl.text,
                                  );
                                  final vision =
                                      settings.textOnlyUntil(
                                            _baseUrlCtrl.text,
                                            _modelCtrl.text,
                                          ) ==
                                          null
                                      ? '视觉可用'
                                      : '仅文本';
                                  final text = _apiMode != LlmApiMode.auto
                                      ? '${_apiMode == LlmApiMode.responses ? 'Responses API' : 'Chat Completions'} · $vision'
                                      : cached != null
                                      ? '已缓存自动协商：${cached.displayLabel} · $vision（点击「测试连接」可重新探测）'
                                      : '尚未探测当前模型协议，点击「测试连接」或首次请求将优先尝试 Responses API · $vision';
                                  return Text(
                                    text,
                                    key: const Key(
                                      'settings_negotiated_protocol_status',
                                    ),
                                    style: type.metaMono.copyWith(
                                      fontSize: 11,
                                      color: cached != null
                                          ? tokens.semanticPositive
                                          : tokens.inkMuted,
                                      height: 1.4,
                                    ),
                                  );
                                },
                              ),
                            ],
                            const SizedBox(height: 14),
                            Divider(height: 1, color: tokens.borderSubtle),
                            const SizedBox(height: 12),
                            Text(
                              '默认思考深度（Reasoning Effort）',
                              style: type.uiLabel.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '作为全站各 AI 任务的默认思考深度；在单帖总结、追问、AI 日报与 AI 搜索入口中也可按需临时调整。选「默认」时不发送该参数，兼容所有非推理模型。',
                              style: type.metaMono.copyWith(
                                fontSize: 11,
                                color: tokens.inkMuted,
                                height: 1.45,
                              ),
                            ),
                            const SizedBox(height: 8),
                            EditorialSegmentedControl<LlmReasoningEffort>(
                              key: const Key('settings_llm_reasoning_effort'),
                              compact: true,
                              maxLabelLines: 2,
                              segments: <EditorialSegment<LlmReasoningEffort>>[
                                for (final effort in LlmReasoningEffort.values)
                                  EditorialSegment(
                                    value: effort,
                                    label: effort.shortLabel,
                                  ),
                              ],
                              selected: _reasoningEffort,
                              onChanged: (effort) {
                                setState(() {
                                  _reasoningEffort = effort;
                                  _saveNotice = null;
                                });
                                unawaited(_saveLlmSettings());
                              },
                            ),
                            const SizedBox(height: 14),
                            Divider(height: 1, color: tokens.borderSubtle),
                            const SizedBox(height: 14),
                            OutputLimitField(
                              key: _outputLimitAnchor,
                              controller: _maxOutCtrl,
                              contextWindow: _contextWindow,
                              onChanged: () =>
                                  setState(() => _saveNotice = null),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  EditorialButton(
                    key: const Key('settings_save_llm'),
                    label: '保存配置',
                    icon: FLucideIcons.check,
                    variant: EditorialButtonVariant.ai,
                    onPressed: _draftOutputLimit == null
                        ? null
                        : _saveLlmSettings,
                  ),
                  EditorialButton(
                    key: const Key('settings_test_connection'),
                    label: _testingConnection ? '测试中…' : '测试连接',
                    icon: FLucideIcons.activity,
                    variant: EditorialButtonVariant.subtle,
                    onPressed: _testingConnection ? null : _testConnection,
                  ),
                  if (_connectionStatus != null)
                    Text(
                      _connectionStatus!,
                      style: type.metaMono.copyWith(
                        color: _connectionOk
                            ? tokens.semanticPositive
                            : tokens.semanticDanger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
              if (_saveNotice != null) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  _saveNotice!,
                  style: type.metaMono.copyWith(color: tokens.semanticPositive),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWebAndPromptsTab(
    BuildContext context, {
    required DejavuThemeTokens tokens,
    required DejavuTypography type,
    required int customCount,
    required int totalPromptCount,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text('联网检索与外链直读', style: type.microCaps),
        const SizedBox(height: 8),
        DejavuSurface(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(FLucideIcons.globe, size: 14, color: tokens.accentAi),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '端侧混合双擎联网策略',
                      style: type.uiLabel.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '全站 AI 任务（单帖总结、追问、AI 日报、AI 搜索与人物画像）统一遵循此处联网配置；开启后 AI 将优先依据帖内证据并按需自动联网，生成期间可在步骤轨迹中随时跳过联网。',
                style: type.metaMono.copyWith(
                  fontSize: 11,
                  color: tokens.inkMuted,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 6),
              ListenableBuilder(
                listenable: Listenable.merge(<Listenable>[
                  _baseUrlCtrl,
                  _searxngUrlCtrl,
                ]),
                builder: (context, _) => Text(
                  '当前引擎：${describeActiveWebSearchEngine(
                    baseUrl: _baseUrlCtrl.text.trim(),
                    config: AiWebSearchConfig(mode: _webSearchMode, searxngUrl: _searxngUrlCtrl.text.trim(), allowJinaReader: _allowJinaReader),
                  )}',
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: tokens.inkSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              EditorialSegmentedControl<AiWebSearchMode>(
                key: const Key('settings_web_search_mode'),
                maxLabelLines: 2,
                segments: const <EditorialSegment<AiWebSearchMode>>[
                  EditorialSegment(
                    value: AiWebSearchMode.auto,
                    label: '自动(原生优先)',
                  ),
                  EditorialSegment(
                    value: AiWebSearchMode.clientOnly,
                    label: '仅端侧免 Key',
                  ),
                  EditorialSegment(value: AiWebSearchMode.off, label: '关闭'),
                ],
                selected: _webSearchMode,
                onChanged: (mode) {
                  setState(() {
                    _webSearchMode = mode;
                    _saveNotice = null;
                  });
                  unawaited(_saveLlmSettings());
                },
              ),
              const SizedBox(height: 12),
              _LabeledInput(
                label: '自建 SearXNG 地址（可选，端侧免 Key 检索优先）',
                controller: _searxngUrlCtrl,
                hint: 'https://search.example.com',
                fieldKey: const Key('settings_searxng_url'),
                onChanged: (_) => unawaited(_saveLlmSettings()),
              ),
              const SizedBox(height: 12),
              MergeSemantics(
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('允许通过 r.jina.ai 读取动态网页', style: type.uiLabel),
                          const SizedBox(height: 3),
                          Text(
                            '默认关闭。开启后仅在本地提取正文过短/疑似纯 JS 渲染时，将该外链 URL 发送至 r.jina.ai 解析。',
                            style: type.metaMono.copyWith(
                              fontSize: 11,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    EditorialSwitch(
                      key: const Key('settings_allow_jina_switch'),
                      value: _allowJinaReader,
                      activeColor: tokens.accentAi,
                      onChanged: (v) {
                        setState(() {
                          _allowJinaReader = v;
                          _saveNotice = null;
                        });
                        unawaited(_saveLlmSettings());
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text('阅读偏好与提示词', style: type.microCaps),
        const SizedBox(height: 8),
        DejavuSurface(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    '阅读记忆档案',
                    style: type.uiLabel.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.accentAiSoft,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rPill,
                      ),
                    ),
                    child: Text(
                      '尾挂载 <reader_memory>',
                      style: type.metaMono.copyWith(
                        fontSize: 10,
                        color: tokens.accentAi,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '统一管理手动置顶偏好（做梦不覆盖）与近 14 天沉淀记忆，自动以结构化 XML 挂载到日报、回顾、AI 搜索与单帖追问末尾；单帖摘要与人物画像保持客观不注入。',
                style: type.quoteBody.copyWith(
                  fontSize: 12.5,
                  color: tokens.inkMuted,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                key: const Key('settings_reader_memory_summary'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: tokens.bgSubtle,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Text(
                  () {
                    final parts = <String>[
                      if (_memoryProfile.revision case final batch?)
                        batch.detail,
                      if (_memoryProfile.pinnedInterests.isNotEmpty)
                        '置顶 ${_memoryProfile.pinnedInterests.length} 条',
                      if (_memoryProfile.stableInterests.isNotEmpty)
                        '稳定关注 ${_memoryProfile.stableInterests.length} 条',
                      if (_memoryProfile.activeQuests.isNotEmpty)
                        '近期课题 ${_memoryProfile.activeQuests.length} 条',
                      if (_memoryProfile.explorationEdges.isNotEmpty)
                        '破茧 ${_memoryProfile.explorationEdges.length} 条',
                      if (_memoryProfile.muteSignals.isNotEmpty)
                        '降权 ${_memoryProfile.muteSignals.length} 条',
                      if (_memoryProfile.lastDreamedDateKey != null)
                        '上次整理 ${_memoryProfile.lastDreamedDateKey}',
                    ];
                    if (parts.isNotEmpty) return parts.join(' · ');
                    return _memoryProfile.summaryLine.isNotEmpty
                        ? _memoryProfile.summaryLine
                        : '尚未添加置顶偏好或执行做梦整理';
                  }(),
                  style: type.metaMono.copyWith(
                    fontSize: 11.5,
                    color: tokens.inkSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: EditorialButton(
                  key: const Key('settings_open_reader_memory'),
                  label: '管理阅读记忆与置顶偏好',
                  icon: FLucideIcons.bookMarked,
                  compact: true,
                  variant: EditorialButtonVariant.ai,
                  onPressed: () => unawaited(
                    showReaderMemorySheet(
                      context,
                      providerBuilder: widget.providerBuilder,
                    ).whenComplete(_refreshMemoryProfile),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: tokens.borderSubtle),
              const SizedBox(height: 14),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '自定义提示词',
                        style: type.uiLabel.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '按场景调整分析侧重点与表达风格，系统自动保护引用跳转格式',
                        style: type.metaMono.copyWith(
                          fontSize: 11,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ],
                  ),
                  EditorialButton(
                    label: '提示词工坊 · 已自定义 $customCount/$totalPromptCount 项',
                    icon: FLucideIcons.slidersHorizontal,
                    variant: EditorialButtonVariant.subtle,
                    onPressed: () {
                      if (widget.desktopSplit) {
                        setState(() => _showWorkshop = true);
                        return;
                      }
                      unawaited(
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => EditorialSettingsSubpageScaffold(
                              title: 'AI 提示词工坊',
                              kicker: '高级选项',
                              child: Consumer(
                                builder: (context, ref, _) => PromptWorkshop(
                                  definitions: ref
                                      .watch(boardIntelligenceProvider)
                                      .availablePrompts,
                                  store: ref.read(promptOverrideStoreProvider),
                                  readerMemory: _memoryProfile,
                                  onSaved: _refreshCount,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Secondary panel 3: Local storage cache management & 4D4Y session logout.
class StorageAccountSettingsPanel extends ConsumerStatefulWidget {
  const StorageAccountSettingsPanel({
    required this.onLoggedOut,
    this.onCacheCleared,
    super.key,
  });

  final VoidCallback onLoggedOut;
  final VoidCallback? onCacheCleared;

  @override
  ConsumerState<StorageAccountSettingsPanel> createState() =>
      _StorageAccountSettingsPanelState();
}

class _StorageAccountSettingsPanelState
    extends ConsumerState<StorageAccountSettingsPanel> {
  static const int _postCacheLimitBytes = 200 * 1024 * 1024;

  int? _logicalCacheBytes;
  ImageCacheStats? _imageStats;
  bool _clearingImages = false;
  var _statsGeneration = 0;
  late final ForumImageStore _images;
  bool _clearingCache = false;
  String? _notice;
  bool _noticeFailed = false;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(appUpdateProvider).refreshCacheSize());
    _images = ref.read(appDependenciesProvider).imageStore;
    _images.revision.addListener(_refreshImages);
    _refreshImages();
    unawaited(_refreshCacheSize());
  }

  @override
  void dispose() {
    _images.revision.removeListener(_refreshImages);
    super.dispose();
  }

  void _refreshImages() => unawaited(_readImageStats());

  Future<void> _readImageStats() async {
    final generation = ++_statsGeneration;
    final stats = await _images.inspectStats();
    if (mounted && generation == _statsGeneration) {
      setState(() => _imageStats = stats);
    }
  }

  Future<void> _clearImageCache() async {
    if (!await confirmDebug(context, '清空图片缓存') || !mounted) return;
    setState(() => _clearingImages = true);
    var cleared = false;
    try {
      await _images.clearAll();
      cleared = true;
      await _readImageStats();
    } on Exception {
      // A database error can also prevent clearing the cache.
    } finally {
      if (mounted) {
        setState(() {
          _clearingImages = false;
          _noticeFailed = !cleared;
          _notice = cleared ? '已清空图片缓存' : '图片缓存清理失败，请重试';
        });
      }
    }
  }

  Future<void> _refreshCacheSize() async {
    try {
      final bytes = await ref
          .read(appDependenciesProvider)
          .cacheEvictor
          .computeLogicalCacheBytes();
      if (mounted) setState(() => _logicalCacheBytes = bytes);
    } catch (_) {}
  }

  Future<void> _clearPostCache() async {
    if (!await confirmDebug(context, '清空帖子正文与分页缓存') || !mounted) return;
    setState(() => _clearingCache = true);
    await ref.read(appDependenciesProvider).cacheEvictor.clearPostCache();
    await _refreshCacheSize();
    widget.onCacheCleared?.call();
    unawaited(HapticFeedback.mediumImpact());
    if (mounted) {
      setState(() {
        _clearingCache = false;
        _noticeFailed = false;
        _notice = '已清空帖子正文缓存（阅读进度、足迹统计与 AI 摘要已完整保留）';
      });
    }
  }

  Future<void> _logout() async {
    await ref.read(activeReadFlusherProvider).flushNow();
    await ref.read(collectionsStoreProvider).clearRemoteFavoritesMirror();
    final siteId = ref.read(forumAdapterProvider).siteId;
    await ref.read(composeDraftStoreProvider).clearRemoteAttachmentAids(siteId);
    await ref.read(myActivityStoreProvider).clearRemoteActivityMirror(siteId);
    await ref.read(forumAdapterProvider).logout();
    await ref.read(currentSessionProvider.notifier).clearSession();
    widget.onLoggedOut();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final postRatio = ((_logicalCacheBytes ?? 0) / _postCacheLimitBytes).clamp(
      0.0,
      1.0,
    );

    final update = ref.watch(appUpdateProvider);
    final divider = Divider(
      height: 25,
      thickness: 1,
      color: tokens.borderSubtle,
    );
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('版本与更新', style: type.microCaps),
            const SizedBox(height: 8),
            const UpdatePanel(),
            const SizedBox(height: 20),
            Text('本地存储', style: type.microCaps),
            const SizedBox(height: 8),
            DejavuSurface(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _StorageActionRow(
                    description: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text('帖子缓存占用', style: type.uiLabel),
                        Text(
                          '200 MiB 自动淘汰上限',
                          style: type.metaMono.copyWith(
                            color: tokens.inkSecondary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _logicalCacheBytes == null
                              ? '计算中…'
                              : formatStorageBytes(_logicalCacheBytes!),
                          style: type.metaMono,
                        ),
                        const SizedBox(height: 7),
                        ColoredBox(
                          color: tokens.borderSubtle,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: postRatio,
                              child: SizedBox(
                                height: 2,
                                child: ColoredBox(color: tokens.accentPrimary),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '永不淘汰：阅读进度、足迹与时长统计、AI 摘要、每日简报、Token 账本',
                          style: type.metaMono.copyWith(
                            fontSize: 10.5,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                    action: EditorialButton(
                      key: const Key('settings_clear_cache'),
                      label: _clearingCache ? '清理中…' : '清空帖子缓存',
                      icon: FLucideIcons.trash2,
                      compact: true,
                      variant: EditorialButtonVariant.subtle,
                      onPressed: _clearingCache ? null : _clearPostCache,
                    ),
                  ),
                  if (_notice != null) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(
                      _notice!,
                      style: type.metaMono.copyWith(
                        color: _noticeFailed
                            ? tokens.semanticDanger
                            : tokens.semanticPositive,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Divider(height: 1, color: tokens.borderSubtle),
                  const SizedBox(height: 14),
                  _StorageActionRow(
                    description: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text('图片缓存占用', style: type.uiLabel),
                        Text(
                          '300 MiB 自动淘汰上限',
                          style: type.metaMono.copyWith(
                            color: tokens.inkSecondary,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          _imageStats == null
                              ? '正在统计…'
                              : '${formatStorageBytes(_imageStats!.totalBytes)} · ${_imageStats!.fileCount} 张',
                          style: type.metaMono,
                        ),
                        const SizedBox(height: 7),
                        ColoredBox(
                          color: tokens.borderSubtle,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor:
                                  ((_imageStats?.totalBytes ?? 0) /
                                          ForumImageStore.defaultMaxBytes)
                                      .clamp(0.0, 1.0),
                              child: SizedBox(
                                height: 2,
                                child: ColoredBox(color: tokens.accentPrimary),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    action: EditorialButton(
                      key: const Key('clear_image_cache'),
                      label: _clearingImages ? '清理中…' : '清空图片缓存',
                      icon: FLucideIcons.trash2,
                      compact: true,
                      variant: EditorialButtonVariant.subtle,
                      onPressed: _clearingImages ? null : _clearImageCache,
                    ),
                  ),
                  if (update.android) ...[
                    divider,
                    _StorageActionRow(
                      description: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('临时安装包缓存', style: type.uiLabel),
                          Text(
                            formatUpdateBytes(update.cacheBytes),
                            style: type.metaMono,
                          ),
                          if (update.cacheBytes == 0)
                            Text(
                              '启动后自动回收旧包',
                              style: type.metaMono.copyWith(
                                color: tokens.inkMuted,
                              ),
                            ),
                        ],
                      ),
                      action: EditorialButton(
                        label: '清理',
                        icon: FLucideIcons.trash2,
                        compact: true,
                        variant: EditorialButtonVariant.subtle,
                        onPressed: update.busy || update.cacheBytes == 0
                            ? null
                            : () async {
                                try {
                                  await update.clearUpdateCache();
                                  if (mounted) {
                                    setState(() {
                                      _noticeFailed = false;
                                      _notice = '已清空临时安装包';
                                    });
                                  }
                                } on Exception {
                                  if (mounted) {
                                    setState(() {
                                      _noticeFailed = true;
                                      _notice = '安装包清理失败，请重试';
                                    });
                                  }
                                }
                              },
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),
            Text('账号与诊断', style: type.microCaps),
            const SizedBox(height: 8),
            DejavuSurface(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _StorageActionRow(
                    description: Text('问题反馈与诊断包', style: type.uiLabel),
                    action: Builder(
                      builder: (btnCtx) => EditorialButton(
                        key: const Key('settings_quick_feedback_btn'),
                        label: '反馈问题',
                        icon: FLucideIcons.flag,
                        compact: true,
                        variant: EditorialButtonVariant.subtle,
                        onPressed: () => unawaited(
                          showEditorialQuickFeedback(
                            btnCtx,
                            anchorRect: editorialAnchorRectFromContext(btnCtx),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (ref.watch(appSettingsProvider).developerDebugEnabled) ...[
                    divider,
                    _StorageActionRow(
                      description: Text('开发者调试模式已开启', style: type.uiLabel),
                      action: EditorialButton(
                        label: '关闭',
                        compact: true,
                        variant: EditorialButtonVariant.subtle,
                        onPressed: () {
                          ref.read(hudExpandedProvider.notifier).set(false);
                          ref
                              .read(appSettingsProvider.notifier)
                              .setDeveloperDebug(false);
                        },
                      ),
                    ),
                  ],
                  divider,
                  _StorageActionRow(
                    description: Text(
                      '退出当前 4D4Y 账号',
                      style: type.uiLabel.copyWith(
                        color: tokens.semanticDanger,
                      ),
                    ),
                    action: EditorialButton(
                      key: const Key('settings_logout'),
                      label: '退出登录',
                      icon: FLucideIcons.logOut,
                      compact: true,
                      variant: EditorialButtonVariant.subtle,
                      onPressed: _logout,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StorageActionRow extends StatelessWidget {
  const _StorageActionRow({required this.description, required this.action});
  final Widget description, action;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final button = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40, minWidth: 40),
        child: action,
      );
      if (box.maxWidth <
          340 * MediaQuery.textScalerOf(context).scale(14) / 14) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[description, const SizedBox(height: 8), button],
        );
      }
      return Row(
        children: <Widget>[
          Expanded(child: description),
          const SizedBox(width: 10),
          button,
        ],
      );
    },
  );
}

class _LabeledInput extends StatelessWidget {
  const _LabeledInput({
    required this.label,
    required this.controller,
    required this.hint,
    this.fieldKey,
    this.obscureText = false,
    this.suffix,
    this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final String hint;
  final Key? fieldKey;
  final bool obscureText;
  final Widget? suffix;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: type.uiLabel.copyWith(
            fontSize: 12,
            color: tokens.inkSecondary,
          ),
        ),
        const SizedBox(height: 5),
        TextField(
          key: fieldKey,
          controller: controller,
          obscureText: obscureText,
          onChanged: onChanged,
          style: type.uiLabel.copyWith(fontSize: 13.5),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: tokens.inkMuted, fontSize: 13),
            filled: true,
            fillColor: tokens.bgSubtle,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 11,
              vertical: 10,
            ),
            suffixIcon: suffix,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              borderSide: BorderSide(color: tokens.borderSubtle),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              borderSide: BorderSide(color: tokens.borderSubtle),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              borderSide: BorderSide(color: tokens.accentAi, width: 1.3),
            ),
          ),
        ),
      ],
    );
  }
}
