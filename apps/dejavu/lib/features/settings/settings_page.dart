import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/settings_state.dart';
import '../ai_studio/thread_summary_panel.dart';
import 'usage_ledger_page.dart';

/// Editorial Settings & Preferences Hub:
/// - Appearance & live typography preview (Paper / Obsidian / System)
/// - BYO OpenAI-compatible LLM configuration, presets, `GET /models`, connection test
/// - Explicit Linux `libsecret` fallback dialog (Memory-only vs `0600` file)
/// - Token Usage Ledger + RFC 4180 CSV export
/// - Cache metrics, clear cache (preserving read progress & AI assets), and Logout
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({
    required this.onLoggedOut,
    super.key,
    this.providerBuilder,
    this.csvExportDirectoryOverride,
  });

  final VoidCallback onLoggedOut;
  final LlmProviderBuilder? providerBuilder;
  final Directory? csvExportDirectoryOverride;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  late final TextEditingController _baseUrlCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _apiKeyCtrl;
  late final TextEditingController _contextCtrl;
  late final TextEditingController _maxOutCtrl;
  late final TextEditingController _dailyLimitCtrl;
  late final TextEditingController _monthlyLimitCtrl;
  late final TextEditingController _inPriceCtrl;
  late final TextEditingController _outPriceCtrl;

  String _presetId = 'openai';
  bool _aiEnabled = true;
  bool _threadSummaryEnabled = true;
  bool _digestDeepOpPeek = false;
  bool _obscureApiKey = true;

  bool _testingConnection = false;
  String? _connectionStatus;
  bool _connectionOk = false;

  bool _loadingModels = false;
  List<String> _discoveredModels = const <String>[];
  String? _saveNotice;

  int? _logicalCacheBytes;
  bool _clearingCache = false;

  @override
  void initState() {
    super.initState();
    final s = ref.read(appSettingsProvider);
    _presetId = s.llmPresetId;
    _aiEnabled = s.aiEnabled;
    _threadSummaryEnabled = s.threadSummaryEnabled;
    _digestDeepOpPeek = s.digestDeepOpPeek;

    _baseUrlCtrl = TextEditingController(text: s.llmBaseUrl);
    _modelCtrl = TextEditingController(text: s.llmModel);
    _apiKeyCtrl = TextEditingController(text: s.apiKey);
    _contextCtrl = TextEditingController(text: '${s.contextWindow}');
    _maxOutCtrl = TextEditingController(text: '${s.maxOutputTokens}');
    _dailyLimitCtrl = TextEditingController(text: '${s.dailyTokenLimit}');
    _monthlyLimitCtrl = TextEditingController(text: '${s.monthlyTokenLimit}');
    _inPriceCtrl = TextEditingController(
      text: s.inputPricePerMillion?.toString() ?? '',
    );
    _outPriceCtrl = TextEditingController(
      text: s.outputPricePerMillion?.toString() ?? '',
    );

    unawaited(_refreshCacheSize());
  }

  @override
  void dispose() {
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    _apiKeyCtrl.dispose();
    _contextCtrl.dispose();
    _maxOutCtrl.dispose();
    _dailyLimitCtrl.dispose();
    _monthlyLimitCtrl.dispose();
    _inPriceCtrl.dispose();
    _outPriceCtrl.dispose();
    super.dispose();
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

  AppSettings _draftSettings() {
    final current = ref.read(appSettingsProvider);
    return current.copyWith(
      aiEnabled: _aiEnabled,
      threadSummaryEnabled: _threadSummaryEnabled,
      digestDeepOpPeek: _digestDeepOpPeek,
      llmPresetId: _presetId,
      llmBaseUrl: _baseUrlCtrl.text.trim(),
      llmModel: _modelCtrl.text.trim(),
      apiKey: _apiKeyCtrl.text.trim(),
      contextWindow: int.tryParse(_contextCtrl.text.trim()) ?? 128000,
      maxOutputTokens: int.tryParse(_maxOutCtrl.text.trim()) ?? 900,
      dailyTokenLimit: int.tryParse(_dailyLimitCtrl.text.trim()) ?? 300000,
      monthlyTokenLimit: int.tryParse(_monthlyLimitCtrl.text.trim()) ?? 5000000,
      inputPricePerMillion: double.tryParse(_inPriceCtrl.text.trim()),
      clearInputPrice: _inPriceCtrl.text.trim().isEmpty,
      outputPricePerMillion: double.tryParse(_outPriceCtrl.text.trim()),
      clearOutputPrice: _outPriceCtrl.text.trim().isEmpty,
    );
  }

  Future<void> _saveLlmSettings() async {
    final ctrl = ref.read(appSettingsProvider.notifier);
    final ok = await ctrl.saveLlmConfig(
      aiEnabled: _aiEnabled,
      threadSummaryEnabled: _threadSummaryEnabled,
      digestDeepOpPeek: _digestDeepOpPeek,
      presetId: _presetId,
      baseUrl: _baseUrlCtrl.text,
      model: _modelCtrl.text,
      contextWindow: int.tryParse(_contextCtrl.text.trim()) ?? 128000,
      maxOutputTokens: int.tryParse(_maxOutCtrl.text.trim()) ?? 900,
      dailyTokenLimit: int.tryParse(_dailyLimitCtrl.text.trim()) ?? 300000,
      monthlyTokenLimit: int.tryParse(_monthlyLimitCtrl.text.trim()) ?? 5000000,
      inputPricePerMillion: double.tryParse(_inPriceCtrl.text.trim()),
      outputPricePerMillion: double.tryParse(_outPriceCtrl.text.trim()),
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
    final deps = ref.read(appDependenciesProvider);
    final provider = widget.providerBuilder != null
        ? widget.providerBuilder!(draft)
        : OpenAiCompatibleProvider(
            apiKey: draft.apiKey,
            baseUrl: draft.llmBaseUrl,
            model: draft.llmModel.isEmpty ? 'gpt-6.1-terra' : draft.llmModel,
            id: draft.llmPresetId,
          );
    if (provider == null) return;

    setState(() {
      _loadingModels = true;
      _connectionStatus = null;
    });
    try {
      final models = await provider.listModels();
      if (!mounted) return;
      setState(() {
        _discoveredModels = models;
        _loadingModels = false;
        if (_modelCtrl.text.trim().isEmpty && models.isNotEmpty) {
          _modelCtrl.text = models.first;
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingModels = false;
        _connectionOk = false;
        _connectionStatus = '拉取模型列表失败（可手动填写模型名）';
      });
    } finally {
      provider.close();
    }
    // Keep reference to deps used cleanly
    assert(deps.prefs == ref.read(appDependenciesProvider).prefs);
  }

  Future<void> _testConnection() async {
    final draft = _draftSettings();
    final provider = widget.providerBuilder != null
        ? widget.providerBuilder!(draft)
        : OpenAiCompatibleProvider(
            apiKey: draft.apiKey,
            baseUrl: draft.llmBaseUrl,
            model: draft.llmModel,
            id: draft.llmPresetId,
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
      final latency = await provider.testConnection();
      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _testingConnection = false;
        _connectionOk = true;
        _connectionStatus = '连接正常 · ${latency.inMilliseconds}ms';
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

  Future<void> _clearPostCache() async {
    setState(() => _clearingCache = true);
    await ref.read(appDependenciesProvider).cacheEvictor.clearPostCache();
    await _refreshCacheSize();
    unawaited(HapticFeedback.mediumImpact());
    if (mounted) {
      setState(() {
        _clearingCache = false;
        _saveNotice = '已清空帖子正文缓存（阅读进度与 AI 摘要已完整保留）';
      });
    }
  }

  Future<void> _logout() async {
    await ref.read(activeReadFlusherProvider).flushNow();
    await ref.read(forumAdapterProvider).logout();
    widget.onLoggedOut();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);

    final fallbackLabel = switch (settings.secretFallbackMode) {
      SecretFallbackMode.secure => '系统密钥环',
      SecretFallbackMode.memoryOnly => '仅本次内存',
      SecretFallbackMode.file0600 => '0600 私有文件',
    };

    return ColoredBox(
      color: tokens.bgCanvas,
      child: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 96),
              children: <Widget>[
                Text(
                  'PREFERENCES & AI STUDIO',
                  style: type.microCaps.copyWith(color: tokens.accentEditorial),
                ),
                const SizedBox(height: 6),
                Text('偏好设置与账本', style: type.masthead.copyWith(fontSize: 26)),
                const SizedBox(height: 12),
                const EditorialDatelineRule(
                  leading: 'DÉJÀ VU · CLIENT-SIDE STUDIO',
                  trailing: '4D4Y',
                ),
                const SizedBox(height: 20),

                // 1. Appearance & Typography (Zero raw Material Slider/Switch!)
                const _SectionTitle('外观与阅读排印'),
                const SizedBox(height: 8),
                DejavuSurface(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      EditorialThemeSwatchRow(
                        selected: settings.themePreference,
                        onSelected: (pref) => ref
                            .read(appSettingsProvider.notifier)
                            .updateAppearance(themePreference: pref),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: <Widget>[
                          Text('正文字号', style: type.uiLabel),
                          const Spacer(),
                          Text(
                            '${settings.bodyFontSize.toStringAsFixed(1)} px',
                            style: type.metaMono.copyWith(
                              color: tokens.accentEditorial,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: <Widget>[
                          _CompactFontStep(
                            label: 'A-',
                            enabled: settings.bodyFontSize > 14.0,
                            onTap: () {
                              final next =
                                  ((settings.bodyFontSize - 0.5) * 2).round() /
                                  2.0;
                              ref
                                  .read(appSettingsProvider.notifier)
                                  .updateAppearance(
                                    bodyFontSize: next.clamp(14.0, 19.0),
                                  );
                            },
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: EditorialRulerSlider(
                              value: (settings.bodyFontSize - 14.0) / 5.0,
                              steps: 10,
                              onChanged: (fraction) {
                                final raw = 14.0 + fraction * 5.0;
                                final snapped = ((raw * 2).round() / 2.0).clamp(
                                  14.0,
                                  19.0,
                                );
                                if (snapped != settings.bodyFontSize) {
                                  unawaited(HapticFeedback.selectionClick());
                                  ref
                                      .read(appSettingsProvider.notifier)
                                      .updateAppearance(bodyFontSize: snapped);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          _CompactFontStep(
                            label: 'A+',
                            enabled: settings.bodyFontSize < 19.0,
                            onTap: () {
                              final next =
                                  ((settings.bodyFontSize + 0.5) * 2).round() /
                                  2.0;
                              ref
                                  .read(appSettingsProvider.notifier)
                                  .updateAppearance(
                                    bodyFontSize: next.clamp(14.0, 19.0),
                                  );
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '主标题使用衬线体（杂志排印风格）',
                              style: type.uiLabel,
                            ),
                          ),
                          const SizedBox(width: 12),
                          EditorialSwitch(
                            value: settings.useSerifHeadings,
                            activeColor: tokens.accentEditorial,
                            onChanged: (v) => ref
                                .read(appSettingsProvider.notifier)
                                .updateAppearance(useSerifHeadings: v),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      // Miniature Live Editorial Magazine Specimen Preview
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: tokens.bgCanvas,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rMd,
                          ),
                          border: Border.all(color: tokens.borderHairline),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'DISCOVERY · 实时排印标本',
                              style: type.microCaps.copyWith(
                                fontSize: 10,
                                color: tokens.accentEditorial,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '克制的字距与留白，让长帖拥有精装书的呼吸感',
                              style: type.threadHeroTitle.copyWith(
                                fontSize: 18,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '在 680px 黄金测度与 1.72 倍行高下，每一次阅读都安静、清晰、毫不费眼。',
                              style: type.readingBody,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 24),

                // 2. BYO LLM Configuration
                const _SectionTitle('AI 引擎配置（自带 OpenAI 兼容端点）'),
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
                            value: _aiEnabled,
                            activeColor: tokens.accentAi,
                            onChanged: (v) => setState(() => _aiEnabled = v),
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
                                  if (preset.baseUrl.isNotEmpty) {
                                    _baseUrlCtrl.text = preset.baseUrl;
                                  }
                                  _contextCtrl.text =
                                      '${preset.defaultContextWindow}';
                                });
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
                                        ? tokens.accentAi.withValues(alpha: 0.4)
                                        : tokens.borderHairline,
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
                            _obscureApiKey
                                ? FLucideIcons.eye
                                : FLucideIcons.eyeOff,
                            size: 16,
                            color: tokens.inkTertiary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          Expanded(
                            child: _LabeledInput(
                              label: '模型名',
                              controller: _modelCtrl,
                              hint: '例如 gpt-6.1-terra / deepseek-chat',
                              fieldKey: const Key('settings_model'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          EditorialButton(
                            key: const Key('settings_list_models'),
                            label: _loadingModels ? '拉取中…' : '拉取模型',
                            compact: true,
                            variant: EditorialButtonVariant.subtle,
                            onPressed: _loadingModels ? null : _fetchModels,
                          ),
                        ],
                      ),
                      if (_discoveredModels.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: <Widget>[
                            for (final m in _discoveredModels.take(10))
                              InkWell(
                                onTap: () =>
                                    setState(() => _modelCtrl.text = m),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: tokens.bgSubtle,
                                    borderRadius: BorderRadius.circular(
                                      DejavuThemeTokens.rXs,
                                    ),
                                  ),
                                  child: Text(m, style: type.metaMono),
                                ),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 14),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _LabeledInput(
                              label: '日预算上限 (tok)',
                              controller: _dailyLimitCtrl,
                              hint: '300000',
                              keyboardType: TextInputType.number,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _LabeledInput(
                              label: '月预算上限 (tok)',
                              controller: _monthlyLimitCtrl,
                              hint: '5000000',
                              keyboardType: TextInputType.number,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _LabeledInput(
                              label: '输入单价 (\$/1M，可选)',
                              controller: _inPriceCtrl,
                              hint: '例如 2.5',
                              keyboardType: TextInputType.number,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _LabeledInput(
                              label: '输出单价 (\$/1M，可选)',
                              controller: _outPriceCtrl,
                              hint: '例如 10.0',
                              keyboardType: TextInputType.number,
                            ),
                          ),
                        ],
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
                            onPressed: _saveLlmSettings,
                          ),
                          EditorialButton(
                            key: const Key('settings_test_connection'),
                            label: _testingConnection ? '测试中…' : '测试连接',
                            icon: FLucideIcons.activity,
                            variant: EditorialButtonVariant.subtle,
                            onPressed: _testingConnection
                                ? null
                                : _testConnection,
                          ),
                          if (_connectionStatus != null)
                            Text(
                              _connectionStatus!,
                              style: type.metaMono.copyWith(
                                color: _connectionOk
                                    ? tokens.semanticTrade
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
                          style: type.metaMono.copyWith(
                            color: tokens.semanticTrade,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 24),

                // 3. Token Usage Ledger
                UsageLedgerCard(
                  exportDirectoryOverride: widget.csvExportDirectoryOverride,
                ),

                const SizedBox(height: 24),

                // 4. Storage & Session
                const _SectionTitle('本地存储与账号'),
                const SizedBox(height: 8),
                DejavuSurface(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '帖子缓存占用（200 MiB 自动淘汰上限）',
                                  style: type.uiLabel,
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  _logicalCacheBytes == null
                                      ? '计算中…'
                                      : _formatBytes(_logicalCacheBytes!),
                                  style: type.metaMono,
                                ),
                              ],
                            ),
                          ),
                          EditorialButton(
                            key: const Key('settings_clear_cache'),
                            label: _clearingCache ? '清理中…' : '清空帖子缓存',
                            icon: FLucideIcons.trash2,
                            compact: true,
                            variant: EditorialButtonVariant.subtle,
                            onPressed: _clearingCache ? null : _clearPostCache,
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Divider(height: 1, color: tokens.borderHairline),
                      const SizedBox(height: 14),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '退出当前 4D4Y 账号并清除本地 Cookie',
                              style: type.uiLabel.copyWith(
                                color: tokens.inkSecondary,
                              ),
                            ),
                          ),
                          EditorialButton(
                            key: const Key('settings_logout'),
                            label: '退出登录',
                            icon: FLucideIcons.logOut,
                            compact: true,
                            variant: EditorialButtonVariant.subtle,
                            onPressed: _logout,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    final type = DejavuTypography.of(context);
    return Text(title, style: type.microCaps);
  }
}

class _CompactFontStep extends StatelessWidget {
  const _CompactFontStep({
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return TactilePress(
      enabled: enabled,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.4,
        child: InkWell(
          onTap: enabled
              ? () {
                  unawaited(HapticFeedback.selectionClick());
                  onTap();
                }
              : null,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: Container(
            width: 38,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tokens.bgSubtle,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderHairline),
            ),
            child: Text(
              label,
              style: type.uiLabel.copyWith(
                fontFamily: DejavuFonts.serif,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LabeledInput extends StatelessWidget {
  const _LabeledInput({
    required this.label,
    required this.controller,
    required this.hint,
    this.fieldKey,
    this.obscureText = false,
    this.keyboardType,
    this.suffix,
  });

  final String label;
  final TextEditingController controller;
  final String hint;
  final Key? fieldKey;
  final bool obscureText;
  final TextInputType? keyboardType;
  final Widget? suffix;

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
          keyboardType: keyboardType,
          style: type.uiLabel.copyWith(fontSize: 13.5),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: tokens.inkTertiary, fontSize: 13),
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
              borderSide: BorderSide(color: tokens.borderHairline),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              borderSide: BorderSide(color: tokens.borderHairline),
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
