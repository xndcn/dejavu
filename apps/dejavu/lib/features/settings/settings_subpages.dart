import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/forum_image_store.dart';
import '../../core/network_policy_monitor.dart';
import '../../core/providers.dart';
import '../../core/settings_state.dart';
import '../reader/reader_sheets.dart' show ReaderMinimapSettingsSection;
import 'prompt_workshop.dart';
import 'output_limit_field.dart';
import '../debug/debug_widgets.dart' show confirmDebug;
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
    super.key,
  });

  final String title;
  final String kicker;
  final Widget child;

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
          onPressed: () => Navigator.of(context).maybePop(),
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
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Secondary panel 1: Appearance & live editorial typography controls.
class AppearanceSettingsPanel extends ConsumerWidget {
  const AppearanceSettingsPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);
    final dimImages = tokens.isDark && settings.dimImagesInDarkMode;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text('外观与阅读排印', style: type.microCaps),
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
                      color: tokens.accentPrimary,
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
                          ((settings.bodyFontSize - 0.5) * 2).round() / 2.0;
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
                          ((settings.bodyFontSize + 0.5) * 2).round() / 2.0;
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
              EditorialReadingRhythmControl(
                selected: settings.readingRhythm,
                onChanged: (value) => ref
                    .read(appSettingsProvider.notifier)
                    .updateAppearance(readingRhythm: value),
              ),
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text('主标题使用衬线体（杂志排印风格）', style: type.uiLabel),
                  ),
                  const SizedBox(width: 12),
                  EditorialSwitch(
                    value: settings.useSerifHeadings,
                    activeColor: tokens.accentPrimary,
                    onChanged: (v) => ref
                        .read(appSettingsProvider.notifier)
                        .updateAppearance(useSerifHeadings: v),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              MergeSemantics(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('交易扩展', style: type.uiLabel),
                          const SizedBox(height: 4),
                          Text(
                            '在交易版显示价格标记、验机估价和行情简报',
                            style: type.metaMono.copyWith(
                              color: tokens.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    EditorialSwitch(
                      key: const ValueKey('trade_extension_switch'),
                      value: settings.tradeExtensionEnabled,
                      activeColor: tokens.accentPrimary,
                      onChanged: ref
                          .read(appSettingsProvider.notifier)
                          .setTradeExtensionEnabled,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              MergeSemantics(
                child: Row(
                  children: [
                    Expanded(child: Text('打开帖子时回到上次阅读位置', style: type.uiLabel)),
                    const SizedBox(width: 12),
                    EditorialSwitch(
                      key: const ValueKey('resume_reading_switch'),
                      value: settings.resumeReadingPosition,
                      activeColor: tokens.accentPrimary,
                      onChanged: ref
                          .read(appSettingsProvider.notifier)
                          .setResumeReadingPosition,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              MergeSemantics(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('暗色模式柔和降低图片亮度', style: type.uiLabel),
                          const SizedBox(height: 4),
                          Text(
                            tokens.isDark ? '仅作用于正文配图，点开画廊还原原色' : '切换到暗色主题后可调节',
                            style: type.metaMono.copyWith(
                              color: tokens.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    EditorialSwitch(
                      key: const ValueKey('dim_images_switch'),
                      value: dimImages,
                      activeColor: tokens.accentPrimary,
                      onChanged: tokens.isDark
                          ? (value) => ref
                                .read(appSettingsProvider.notifier)
                                .updateAppearance(dimImagesInDarkMode: value)
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              MergeSemantics(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('连续多图默认合并排布', style: type.uiLabel),
                          const SizedBox(height: 4),
                          Text(
                            '连续附图自动按比例拼版合并，超长与超宽图独立保留，随时可在图组顶部展开',
                            style: type.metaMono.copyWith(
                              color: tokens.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    EditorialSwitch(
                      key: const ValueKey('merge_consecutive_images_switch'),
                      value: settings.mergeConsecutiveImages,
                      activeColor: tokens.accentPrimary,
                      onChanged: (value) => ref
                          .read(appSettingsProvider.notifier)
                          .updateAppearance(mergeConsecutiveImages: value),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _ReadingSpecimen(dimImages: dimImages),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text('图片与流量', style: type.microCaps),
        const SizedBox(height: 8),
        DejavuSurface(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('正文自动加载原图', style: type.uiLabel),
              const SizedBox(height: 8),
              EditorialSegmentedControl<AutoFullImageMode>(
                key: const Key('auto_full_image_mode'),
                maxLabelLines: 2,
                segments: const [
                  EditorialSegment(value: AutoFullImageMode.off, label: '关闭'),
                  EditorialSegment(
                    value: AutoFullImageMode.wifiOrEthernet,
                    label: '仅 Wi-Fi 或有线',
                  ),
                  EditorialSegment(
                    value: AutoFullImageMode.always,
                    label: '始终开启',
                  ),
                ],
                selected: settings.autoFullImageMode,
                onChanged: (mode) => ref
                    .read(appSettingsProvider.notifier)
                    .updateAppearance(autoFullImageMode: mode),
              ),
              const SizedBox(height: 8),
              Text(switch (settings.autoFullImageMode) {
                AutoFullImageMode.off => '有缩略图时优先显示缩略图。点击「加载原图」、打开画廊或保存时加载原图。',
                AutoFullImageMode.wifiOrEthernet =>
                  '连接 Wi-Fi 或有线网络时，自动升级视口内图片。使用移动流量时可点击「加载原图」。',
                AutoFullImageMode.always => '在所有网络下自动升级视口内图片，包括移动数据网络。',
              }, style: type.uiLabel.copyWith(color: tokens.inkSecondary)),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text('长帖微图导航', style: type.microCaps),
        const SizedBox(height: 8),
        const DejavuSurface(
          padding: EdgeInsets.all(16),
          child: ReaderMinimapSettingsSection(keyPrefix: 'settings_minimap'),
        ),
      ],
    );
  }
}

class _ReadingSpecimen extends StatelessWidget {
  const _ReadingSpecimen({required this.dimImages});

  final bool dimImages;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final image = Image.asset(
      'assets/images/print_sample.png',
      semanticLabel: '白纸上的五色色样',
      fit: BoxFit.contain,
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'DISCOVERY · 实时排印标本',
            style: type.microCaps.copyWith(
              fontSize: 10,
              color: tokens.accentPrimary,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            '克制的字距与留白，让长帖拥有精装书的呼吸感',
            style: type.threadHeroTitle.copyWith(fontSize: 18),
          ),
          const SizedBox(height: 6),
          Text('窗边的光落在书页上。我把这张色卡夹在页间，给朋友留了个记号。', style: type.readingBody),
          SizedBox(height: type.blockSpacing),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: AspectRatio(
              aspectRatio: 860 / 440,
              child: dimImages
                  ? ColorFiltered(
                      colorFilter: DejavuThemeTokens.darkPhotoFilter,
                      child: image,
                    )
                  : image,
            ),
          ),
          SizedBox(height: type.blockSpacing),
          Text('隔了几天再翻开，色卡还在原处。页边多了一行铅笔字，是朋友接着写下的回答。', style: type.readingBody),
        ],
      ),
    );
  }
}

class AiEngineSettingsPage extends StatelessWidget {
  const AiEngineSettingsPage({
    this.providerBuilder,
    this.csvExportDirectoryOverride,
    this.revealOutputLimit = false,
    super.key,
  });

  final LlmProviderBuilder? providerBuilder;
  final Directory? csvExportDirectoryOverride;
  final bool revealOutputLimit;

  @override
  Widget build(BuildContext context) => EditorialSettingsSubpageScaffold(
    kicker: 'BYO AI STUDIO & LEDGER',
    title: 'AI 引擎与预算账本',
    child: AiEngineSettingsPanel(
      providerBuilder: providerBuilder,
      csvExportDirectoryOverride: csvExportDirectoryOverride,
      revealOutputLimit: revealOutputLimit,
    ),
  );

  static Future<void> openAtOutputLimit(BuildContext context) =>
      Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => const AiEngineSettingsPage(revealOutputLimit: true),
        ),
      );
}

/// Secondary panel 2: BYO OpenAI-compatible LLM configuration & Token Usage Ledger.
class AiEngineSettingsPanel extends ConsumerStatefulWidget {
  const AiEngineSettingsPanel({
    super.key,
    this.providerBuilder,
    this.csvExportDirectoryOverride,
    this.desktopSplit = false,
    this.revealOutputLimit = false,
  });

  final bool desktopSplit;
  final bool revealOutputLimit;
  final LlmProviderBuilder? providerBuilder;
  final Directory? csvExportDirectoryOverride;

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
  late final TextEditingController _dailyLimitCtrl;
  late final TextEditingController _monthlyLimitCtrl;
  late final TextEditingController _inPriceCtrl;
  late final TextEditingController _outPriceCtrl;
  late final TextEditingController _searxngUrlCtrl;

  String _presetId = 'openai';
  bool _aiEnabled = true;
  bool _threadSummaryEnabled = true;
  LlmApiMode _apiMode = LlmApiMode.auto;
  LlmReasoningEffort _reasoningEffort = LlmReasoningEffort.auto;
  AiWebSearchMode _webSearchMode = AiWebSearchMode.auto;
  bool _allowJinaReader = false;
  late final TextEditingController _interests;
  bool _obscureApiKey = true;

  bool _showWorkshop = false;
  Set<AiPromptKey> _customKeys = {};
  Future<void> _refreshCount() async {
    final list = await ref.read(promptOverrideStoreProvider).list();
    if (!mounted) return;
    setState(() => _customKeys = list.map((item) => item.key).toSet());
  }

  bool _testingConnection = false;
  String? _connectionStatus;
  bool _connectionOk = false;

  bool _loadingModels = false;
  List<String> _discoveredModels = const <String>[];
  String? _saveNotice;

  @override
  void initState() {
    super.initState();
    final s = ref.read(appSettingsProvider);
    unawaited(_refreshCount());
    if (widget.revealOutputLimit) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _outputLimitAnchor.currentContext;
        if (target != null) {
          unawaited(Scrollable.ensureVisible(target, alignment: 0.24));
        }
      });
    }
    _presetId = s.llmPresetId;
    _aiEnabled = s.aiEnabled;
    _threadSummaryEnabled = s.threadSummaryEnabled;
    _apiMode = s.llmApiMode;
    _reasoningEffort = s.llmReasoningEffort;
    _webSearchMode = s.webSearchMode;
    _allowJinaReader = s.allowJinaReader;
    _interests = TextEditingController(text: s.aiUserInterests);
    _searxngUrlCtrl = TextEditingController(text: s.searxngUrl);

    _baseUrlCtrl = TextEditingController(text: s.llmBaseUrl);
    _modelCtrl = TextEditingController(text: s.llmModel);
    _apiKeyCtrl = TextEditingController(text: s.apiKey);
    _contextWindow = s.contextWindow;
    _maxOutCtrl = TextEditingController(text: '${s.maxOutputTokens}');
    _dailyLimitCtrl = TextEditingController(text: '${s.dailyTokenLimit}');
    _monthlyLimitCtrl = TextEditingController(text: '${s.monthlyTokenLimit}');
    _inPriceCtrl = TextEditingController(
      text: s.inputPricePerMillion?.toString() ?? '',
    );
    _outPriceCtrl = TextEditingController(
      text: s.outputPricePerMillion?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _interests.dispose();
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    _apiKeyCtrl.dispose();
    _maxOutCtrl.dispose();
    _dailyLimitCtrl.dispose();
    _monthlyLimitCtrl.dispose();
    _inPriceCtrl.dispose();
    _outPriceCtrl.dispose();
    _searxngUrlCtrl.dispose();
    super.dispose();
  }

  AppSettings _draftSettings() {
    final current = ref.read(appSettingsProvider);
    return current.copyWith(
      aiEnabled: _aiEnabled,
      threadSummaryEnabled: _threadSummaryEnabled,
      aiUserInterests: _interests.text.trim(),
      llmPresetId: _presetId,
      llmBaseUrl: _baseUrlCtrl.text.trim(),
      llmModel: _modelCtrl.text.trim(),
      apiKey: _apiKeyCtrl.text.trim(),
      contextWindow: _contextWindow,
      maxOutputTokens: _draftOutputLimit ?? current.maxOutputTokens,
      dailyTokenLimit: int.tryParse(_dailyLimitCtrl.text.trim()) ?? 300000,
      monthlyTokenLimit: int.tryParse(_monthlyLimitCtrl.text.trim()) ?? 5000000,
      inputPricePerMillion: double.tryParse(_inPriceCtrl.text.trim()),
      clearInputPrice: _inPriceCtrl.text.trim().isEmpty,
      outputPricePerMillion: double.tryParse(_outPriceCtrl.text.trim()),
      clearOutputPrice: _outPriceCtrl.text.trim().isEmpty,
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
    final ctrl = ref.read(appSettingsProvider.notifier);
    final ok = await ctrl.saveLlmConfig(
      aiEnabled: _aiEnabled,
      threadSummaryEnabled: _threadSummaryEnabled,
      aiUserInterests: _interests.text.trim(),
      presetId: _presetId,
      baseUrl: _baseUrlCtrl.text,
      model: _modelCtrl.text,
      contextWindow: _contextWindow,
      maxOutputTokens: maxOut,
      dailyTokenLimit: int.tryParse(_dailyLimitCtrl.text.trim()) ?? 300000,
      monthlyTokenLimit: int.tryParse(_monthlyLimitCtrl.text.trim()) ?? 5000000,
      inputPricePerMillion: double.tryParse(_inPriceCtrl.text.trim()),
      outputPricePerMillion: double.tryParse(_outPriceCtrl.text.trim()),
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
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingModels = false;
        _connectionOk = false;
        _connectionStatus = '拉取模型列表失败（可手动填写模型名）';
      });
    } finally {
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

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);

    final definitions = ref.watch(boardIntelligenceProvider).availablePrompts;
    final customCount = definitions
        .where((def) => _customKeys.contains(def.key))
        .length;
    Widget workshop() => PromptWorkshop(
      definitions: definitions,
      store: ref.read(promptOverrideStoreProvider),
      interests: _interests.text.trim(),
      onSaved: _refreshCount,
    );
    if (_showWorkshop) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
                          _contextWindow = preset.defaultContextWindow;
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
                        onTap: () => setState(() => _modelCtrl.text = m),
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
              const SizedBox(height: 18),
              OutputLimitField(
                key: _outputLimitAnchor,
                controller: _maxOutCtrl,
                contextWindow: _contextWindow,
                onChanged: () => setState(() => _saveNotice = null),
              ),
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
        const SizedBox(height: 24),
        Text('接口协议与推理强度', style: type.microCaps),
        const SizedBox(height: 8),
        DejavuSurface(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '接口协议（API 模式）',
                style: type.uiLabel.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                '自动模式优先尝试新一代 /v1/responses 接口，若网关不支持则自动回落至 /v1/chat/completions 并在本地缓存协商结果（14 天有效）。',
                style: type.metaMono.copyWith(
                  fontSize: 11,
                  color: tokens.inkMuted,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 10),
              EditorialSegmentedControl<LlmApiMode>(
                key: const Key('settings_llm_api_mode'),
                maxLabelLines: 2,
                segments: const <EditorialSegment<LlmApiMode>>[
                  EditorialSegment(value: LlmApiMode.auto, label: '自动(推荐)'),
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
              if (_apiMode == LlmApiMode.auto) ...<Widget>[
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
                    final text = cached != null
                        ? '已缓存自动协商：${cached.displayLabel}（点击「测试连接」可重新探测）'
                        : '尚未探测当前模型协议，点击「测试连接」或首次请求将优先尝试 Responses API';
                    return Text(
                      text,
                      key: const Key('settings_negotiated_protocol_status'),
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
              const SizedBox(height: 16),
              Divider(height: 1, color: tokens.borderSubtle),
              const SizedBox(height: 14),
              Text(
                '推理强度（Reasoning Effort）',
                style: type.uiLabel.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                '选「默认」时不主动发送该参数，兼容所有非推理模型；选「关闭」可提速省 Token，选「低/中/高」控制深度思考力度。',
                style: type.metaMono.copyWith(
                  fontSize: 11,
                  color: tokens.inkMuted,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 10),
              EditorialSegmentedControl<LlmReasoningEffort>(
                key: const Key('settings_llm_reasoning_effort'),
                compact: true,
                maxLabelLines: 2,
                segments: const <EditorialSegment<LlmReasoningEffort>>[
                  EditorialSegment(value: LlmReasoningEffort.auto, label: '默认'),
                  EditorialSegment(value: LlmReasoningEffort.none, label: '关闭'),
                  EditorialSegment(value: LlmReasoningEffort.low, label: '低'),
                  EditorialSegment(
                    value: LlmReasoningEffort.medium,
                    label: '中',
                  ),
                  EditorialSegment(value: LlmReasoningEffort.high, label: '高'),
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
            ],
          ),
        ),
        const SizedBox(height: 24),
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
                '当前引擎：${describeActiveWebSearchEngine(
                  baseUrl: _baseUrlCtrl.text.trim(),
                  config: AiWebSearchConfig(mode: _webSearchMode, searxngUrl: _searxngUrlCtrl.text.trim(), allowJinaReader: _allowJinaReader),
                )}',
                style: type.metaMono.copyWith(
                  fontSize: 11,
                  color: tokens.inkSecondary,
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
        const SizedBox(height: 24),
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
                    '个人阅读偏好',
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
                      '关联 {{user_interests}}',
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
                '用于昨日回顾的未读精选、关注雷达摘要与社区专题排序。',
                style: type.quoteBody.copyWith(
                  fontSize: 12.5,
                  color: tokens.inkMuted,
                ),
              ),
              const SizedBox(height: 10),
              Theme(
                data: DejavuThemeFactory.studioEditorTheme(context),
                child: TextField(
                  controller: _interests,
                  minLines: 2,
                  maxLines: 4,
                  style: type.uiLabel.copyWith(fontSize: 13.5, height: 1.5),
                  decoration: InputDecoration(
                    labelText: '个人阅读偏好 / 兴趣画像',
                    labelStyle: type.uiLabel.copyWith(
                      fontSize: 12,
                      color: tokens.inkSecondary,
                    ),
                    hintText: '关注数码硬件、NAS、高性价比苹果二手',
                    hintStyle: TextStyle(
                      color: tokens.inkMuted,
                      fontSize: 12.5,
                    ),
                    filled: true,
                    fillColor: tokens.bgSubtle,
                    contentPadding: const EdgeInsets.all(12),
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
                        width: 1.3,
                      ),
                    ),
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
                    label: '提示词工坊 · 已自定义 $customCount/${definitions.length} 项',
                    icon: FLucideIcons.slidersHorizontal,
                    variant: EditorialButtonVariant.subtle,
                    onPressed: () {
                      if (widget.desktopSplit) {
                        setState(() => _showWorkshop = true);
                        return;
                      }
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
                                interests: _interests.text.trim(),
                                onSaved: _refreshCount,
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
        const SizedBox(height: 24),
        UsageLedgerCard(
          exportDirectoryOverride: widget.csvExportDirectoryOverride,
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
  int? _logicalCacheBytes;
  ImageCacheStats? _imageStats;
  bool _clearingImages = false;
  var _statsGeneration = 0;
  late final ForumImageStore _images;
  int _taps = 0;
  DateTime _lastTap = DateTime.fromMillisecondsSinceEpoch(0);
  bool _clearingCache = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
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
    var notice = '已清空图片缓存';
    try {
      await _images.clearAll();
      await _readImageStats();
    } on FileSystemException {
      notice = '图片缓存清理失败';
    } finally {
      if (mounted) {
        setState(() {
          _clearingImages = false;
          _notice = notice;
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
        _notice = '已清空帖子正文缓存（阅读进度、足迹统计与 AI 摘要已完整保留）';
      });
    }
  }

  Future<void> _logout() async {
    await ref.read(activeReadFlusherProvider).flushNow();
    await ref.read(forumAdapterProvider).logout();
    await ref.read(currentSessionProvider.notifier).clearSession();
    widget.onLoggedOut();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text('本地存储与账号', style: type.microCaps),
        const SizedBox(height: 8),
        DejavuSurface(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _StorageActionRow(
                description: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('帖子缓存占用（200 MiB 自动淘汰上限）', style: type.uiLabel),
                    const SizedBox(height: 3),
                    Text(
                      _logicalCacheBytes == null
                          ? '计算中…'
                          : formatStorageBytes(_logicalCacheBytes!),
                      style: type.metaMono,
                    ),
                    const SizedBox(height: 4),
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
                  style: type.metaMono.copyWith(color: tokens.semanticPositive),
                ),
              ],
              const SizedBox(height: 14),
              Divider(height: 1, color: tokens.borderSubtle),
              const SizedBox(height: 14),
              _StorageActionRow(
                description: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('图片缓存占用', style: type.uiLabel),
                    Text(
                      '300 MiB 自动淘汰上限',
                      style: type.metaMono.copyWith(color: tokens.inkSecondary),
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
              const SizedBox(height: 14),
              Divider(height: 1, color: tokens.borderSubtle),
              const SizedBox(height: 14),
              _StorageActionRow(
                description: Text(
                  '退出当前 4D4Y 账号并清除本地 Cookie',
                  style: type.uiLabel.copyWith(color: tokens.inkSecondary),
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
        const SizedBox(height: 14),
        DejavuSurface(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              TactilePress(
                child: InkWell(
                  key: const Key('developer_version'),
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  onTap: () {
                    final now = DateTime.now();
                    if (now.difference(_lastTap) > const Duration(seconds: 2)) {
                      _taps = 0;
                    }
                    _lastTap = now;
                    unawaited(HapticFeedback.selectionClick());
                    setState(() => _taps++);
                    if (_taps >= 5) {
                      _taps = 0;
                      unawaited(HapticFeedback.mediumImpact());
                      ref
                          .read(appSettingsProvider.notifier)
                          .setDeveloperDebug(true);
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          'Dejavu  1.0.0+1',
                          style: type.metaMono.copyWith(
                            fontWeight: FontWeight.w600,
                            color: tokens.inkSecondary,
                          ),
                        ),
                        if (ref
                            .watch(appSettingsProvider)
                            .developerDebugEnabled)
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
                              '开发者模式',
                              style: type.metaMono.copyWith(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.accentAi,
                              ),
                            ),
                          )
                        else if (_taps > 0)
                          Text(
                            '再点击 ${5 - _taps} 次解锁开发者调试',
                            style: type.metaMono.copyWith(
                              fontSize: 11,
                              color: tokens.accentAi,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (ref.watch(appSettingsProvider).developerDebugEnabled)
                EditorialButton(
                  label: '关闭开发者模式',
                  icon: FLucideIcons.logOut,
                  compact: true,
                  variant: EditorialButtonVariant.subtle,
                  onPressed: () {
                    ref.read(hudExpandedProvider.notifier).set(false);
                    ref
                        .read(appSettingsProvider.notifier)
                        .setDeveloperDebug(false);
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StorageActionRow extends StatelessWidget {
  const _StorageActionRow({required this.description, required this.action});
  final Widget description, action;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth <
          340 * MediaQuery.textScalerOf(context).scale(14) / 14) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [description, const SizedBox(height: 8), action],
        );
      }
      return Row(
        children: [
          Expanded(child: description),
          const SizedBox(width: 10),
          action,
        ],
      );
    },
  );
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
              border: Border.all(color: tokens.borderSubtle),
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
