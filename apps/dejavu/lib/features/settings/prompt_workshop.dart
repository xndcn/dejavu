import 'dart:async';
import 'dart:convert';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

class PromptWorkshop extends StatefulWidget {
  const PromptWorkshop({
    required this.store,
    required this.definitions,
    required this.onSaved,
    this.readerMemory,
    super.key,
  });

  final PromptOverrideStore store;
  final ReaderMemoryProfile? readerMemory;
  final List<AiPromptDefinition> definitions;
  final VoidCallback onSaved;
  @override
  State<PromptWorkshop> createState() => _PromptWorkshopState();
}

class _PromptWorkshopState extends State<PromptWorkshop> {
  final TextEditingController _instruction = TextEditingController();
  final TextEditingController _raw = TextEditingController();
  final TextEditingController _search = TextEditingController();
  final FocusNode _instructionFocus = FocusNode();
  final FocusNode _rawFocus = FocusNode();
  late AiPromptDefinition _definition = widget.definitions.first;
  final Map<AiPromptKey, PromptOverride> _custom =
      <AiPromptKey, PromptOverride>{};
  final Map<AiPromptKey, PromptOverride> _drafts = {};
  bool _full = false;
  bool _confirmReset = false;
  bool _loaded = false;
  bool _onlyCustomized = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(PromptWorkshop oldWidget) {
    super.didUpdateWidget(oldWidget);
    final match = widget.definitions
        .where((d) => d.key == _definition.key)
        .firstOrNull;
    if (match == null) {
      _select(widget.definitions.first);
    } else if (!identical(match, _definition)) {
      _definition = match;
    }
  }

  Future<void> _load() async {
    final overrides = await widget.store.list();
    if (!mounted) return;
    setState(() {
      for (final o in overrides) {
        _custom[o.key] = o;
      }
      _loaded = true;
      _select(_definition);
    });
  }

  String _defaultSecondaryText(AiPromptDefinition def) {
    if (def.isToolSchema) {
      return def.defaultSchemaJson ??
          '{\n  "type": "object",\n  "properties": {}\n}';
    }
    return def.hasProtocolGuard
        ? '${_instruction.text}\n\n${def.protocolGuard}'
        : _instruction.text;
  }

  void _select(AiPromptDefinition def) {
    _definition = def;
    final o = _drafts[def.key] ?? _custom[def.key];
    _instruction.text = o?.customInstruction ?? def.defaultInstruction;
    _full =
        (def.supportsFullOverride || def.isToolSchema) &&
        (o?.fullOverride ?? false);
    final savedSecondary = o?.fullSystemPrompt;
    _raw.text = (savedSecondary != null && savedSecondary.trim().isNotEmpty)
        ? savedSecondary
        : _defaultSecondaryText(def);
    _notice = null;
    _confirmReset = false;
  }

  PromptOverride get _draft => PromptOverride(
    _definition.key,
    _instruction.text,
    fullOverride:
        (_definition.supportsFullOverride || _definition.isToolSchema) && _full,
    fullSystemPrompt:
        (_definition.supportsFullOverride || _definition.isToolSchema)
        ? _raw.text
        : null,
  );

  @override
  void dispose() {
    _instruction.dispose();
    _raw.dispose();
    _search.dispose();
    _instructionFocus.dispose();
    _rawFocus.dispose();
    super.dispose();
  }

  String? get _schemaError {
    if (!_definition.isToolSchema || !_full) return null;
    return PromptRegistry.parseToolSchemaJson(
      _raw.text,
      values: const <String, String>{
        'board_list': '2 (Discovery)、6 (Buy & Sell)',
      },
    ).error;
  }

  Future<void> _save() async {
    if (_schemaError != null) return;
    final o = _draft;
    await widget.store.save(o);
    unawaited(HapticFeedback.lightImpact());
    if (!mounted) return;
    setState(() {
      _custom[o.key] = o;
      _drafts.remove(o.key);
      if (_definition.key == o.key) {
        _notice = '已保存「${_definition.title}」，重新生成后生效';
        _confirmReset = false;
      }
    });
    widget.onSaved();
  }

  Future<void> _reset() async {
    if (!_confirmReset) {
      unawaited(HapticFeedback.selectionClick());
      setState(() => _confirmReset = true);
      return;
    }
    final def = _definition;
    await widget.store.reset(def.key);
    unawaited(HapticFeedback.lightImpact());
    if (!mounted) return;
    setState(() {
      _custom.remove(def.key);
      _drafts.remove(def.key);
      if (_definition.key == def.key) {
        _select(def);
        _notice = '已恢复「${def.title}」出厂默认提示词';
      }
    });
    widget.onSaved();
  }

  Future<void> _resetAll(BuildContext context) async {
    final activeCustomized = widget.definitions
        .where((d) => _custom.containsKey(d.key))
        .toList();
    if (activeCustomized.isEmpty) return;
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final confirmed = await showEditorialAdaptiveSheet<bool>(
      context: context,
      builder: (ctx, isDialog) => EditorialSheetContainer(
        title: '恢复全部出厂默认？',
        subtitle: '将清除 ${activeCustomized.length} 项自定义提示词与 Schema 覆写',
        isDialog: isDialog,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '此操作会恢复全部已修改的提示词、内部控制语及工具 Schema 为出厂默认设置，且无法撤销。',
              style: type.quoteBody.copyWith(color: tokens.inkSecondary),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: <Widget>[
                EditorialButton(
                  label: '取消',
                  variant: EditorialButtonVariant.subtle,
                  onPressed: () => Navigator.pop(ctx, false),
                ),
                EditorialButton(
                  label: '确认全部恢复',
                  icon: FLucideIcons.rotateCcw,
                  variant: EditorialButtonVariant.primary,
                  onPressed: () => Navigator.pop(ctx, true),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    for (final def in activeCustomized) {
      await widget.store.reset(def.key);
    }
    unawaited(HapticFeedback.lightImpact());
    if (!mounted) return;
    setState(() {
      for (final def in activeCustomized) {
        _custom.remove(def.key);
        _drafts.remove(def.key);
      }
      _onlyCustomized = false;
      _select(_definition);
      _notice = '已恢复全部 ${activeCustomized.length} 项自定义提示词为出厂默认';
    });
    widget.onSaved();
  }

  void _insert(String key) {
    unawaited(HapticFeedback.selectionClick());
    final useRaw = _definition.isToolSchema
        ? (_full && _rawFocus.hasFocus)
        : _full;
    final controller = useRaw ? _raw : _instruction;
    final selection = controller.selection;
    final start = selection.isValid ? selection.start : controller.text.length;
    final end = selection.isValid ? selection.end : controller.text.length;
    final token = '{{$key}}';
    controller.value = TextEditingValue(
      text: controller.text.replaceRange(start, end, token),
      selection: TextSelection.collapsed(offset: start + token.length),
    );
    setState(() {});
  }

  InputDecoration _editorDecoration(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required String label,
    bool enabled = true,
  }) {
    return InputDecoration(
      labelText: label,
      labelStyle: type.uiLabel.copyWith(
        fontSize: 12.5,
        color: enabled ? tokens.inkSecondary : tokens.inkMuted,
      ),
      filled: true,
      fillColor: enabled
          ? tokens.bgSubtle
          : tokens.bgSubtle.withValues(alpha: 0.45),
      contentPadding: const EdgeInsets.all(13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        borderSide: BorderSide(color: tokens.borderSubtle),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        borderSide: BorderSide(color: tokens.borderSubtle),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        borderSide: BorderSide(
          color: tokens.borderSubtle.withValues(alpha: 0.6),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        borderSide: BorderSide(color: tokens.accentAi, width: 1.3),
      ),
    );
  }

  List<AiPromptDefinition> get _fullPreviewScenarios => widget.definitions
      .where(
        (d) =>
            d.key == AiPromptKey.imageReadingPrompt ||
            d.category == AiPromptCategory.threadStudio ||
            d.category == AiPromptCategory.intelligence,
      )
      .where(
        (d) =>
            d.key != AiPromptKey.threadQaFollowups &&
            d.key != AiPromptKey.floorExplainQuestion &&
            d.key != AiPromptKey.selectionExplain,
      )
      .toList();

  AiPromptKey _defaultFullPreviewScenarioKey() {
    final scenarios = _fullPreviewScenarios;
    if (scenarios.any((d) => d.key == _definition.key)) {
      return _definition.key;
    }
    if (_definition.key == AiPromptKey.toolInspectImageDetail) {
      return AiPromptKey.imageReadingPrompt;
    }
    if (_definition.key == AiPromptKey.agentWebEditionPolicy) {
      return AiPromptKey.forumGlobalQa;
    }
    if (_definition.key == AiPromptKey.agentVfsToolGuide ||
        _definition.key == AiPromptKey.toolSql ||
        _definition.key == AiPromptKey.toolSh ||
        _definition.key == AiPromptKey.toolForumSync) {
      return AiPromptKey.forumGlobalQa;
    }
    return AiPromptKey.threadQa;
  }

  void _openFullAssemblyPreviewSheet(
    BuildContext context, {
    AiPromptKey? initialScenario,
  }) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final scenarios = _fullPreviewScenarios;
    if (scenarios.isEmpty) return;

    final registry = PromptRegistry(definitions: widget.definitions);
    final effectiveOverrides = <AiPromptKey, PromptOverride>{
      ..._custom,
      ..._drafts,
      _definition.key: _draft,
    };
    final sampleVars = <String, String>{
      'board_name': '示例版块',
      'board_list': '2 (Discovery)、6 (Buy & Sell)',
      'date': localDateKey(DateTime.now()),
      'floor': '#12',
      'author_name': '示例坛友',
      'max_cards': '10',
    };

    var selectedScenario = initialScenario ?? _defaultFullPreviewScenarioKey();
    if (!scenarios.any((d) => d.key == selectedScenario)) {
      selectedScenario = scenarios.first.key;
    }
    var webMode = _definition.key == AiPromptKey.agentWebCitationNative
        ? FullPromptPreviewWebMode.nativeWeb
        : _definition.key == AiPromptKey.agentOfflineCitationHint
        ? FullPromptPreviewWebMode.offline
        : FullPromptPreviewWebMode.clientWeb;
    var imagePhase = ImageReadingPhase.read;
    var showTools =
        _definition.isToolSchema ||
        selectedScenario == AiPromptKey.imageReadingPrompt;
    var showDefault = false;
    var copied = false;

    String formatCombined(FullSystemPromptPreview result, bool includeTools) {
      final buf = StringBuffer(result.systemPrompt);
      if (includeTools && result.tools.isNotEmpty) {
        const encoder = JsonEncoder.withIndent('  ');
        buf.writeln('\n\n==============================');
        final label = result.scenarioKey == AiPromptKey.imageReadingPrompt
            ? '读图'
            : 'Agent';
        buf.writeln('附加 $label 工具清单（${result.tools.length} 个）');
        buf.writeln('==============================');
        for (final t in result.tools) {
          buf.writeln('\n### ${t.name}');
          buf.writeln(t.description);
          buf.writeln(encoder.convert(t.schema));
        }
      }
      return buf.toString();
    }

    unawaited(
      showEditorialAdaptiveSheet<void>(
        context: context,
        desktopMaxWidth: 680,
        builder: (ctx, isDialog) => StatefulBuilder(
          builder: (ctx, setSheetState) {
            final vision = selectedScenario == AiPromptKey.imageReadingPrompt;
            final current = composeFullSystemPromptPreview(
              registry: registry,
              scenarioKey: selectedScenario,
              overrides: effectiveOverrides,
              webMode: webMode,
              imagePhase: imagePhase,
              variables: sampleVars,
              readerMemory: widget.readerMemory,
            );
            final baseline = composeFullSystemPromptPreview(
              registry: registry,
              scenarioKey: selectedScenario,
              webMode: webMode,
              imagePhase: imagePhase,
              variables: sampleVars,
              readerMemory: widget.readerMemory,
            );
            final currentText = formatCombined(current, showTools);
            final baselineText = formatCombined(baseline, showTools);
            final shownText = showDefault ? baselineText : currentText;
            final hasDiff = currentText != baselineText;
            final shownTokens = const TokenEstimator().estimateText(shownText);

            return EditorialSheetContainer(
              title: '全量系统提示词总览',
              subtitle:
                  '${current.scenarioTitle} · ${vision ? imagePhase.label : webMode.label} · 约 $shownTokens Token',
              isDialog: isDialog,
              trailing: IconButton(
                tooltip: copied ? '已复制完整系统提示词' : '复制完整系统提示词',
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  unawaited(Clipboard.setData(ClipboardData(text: shownText)));
                  unawaited(HapticFeedback.lightImpact());
                  setSheetState(() => copied = true);
                },
                icon: Icon(
                  copied ? FLucideIcons.check : FLucideIcons.copy,
                  size: 15,
                  color: copied ? tokens.semanticPositive : tokens.inkSecondary,
                ),
              ),
              child: Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text('选择运行场景', style: type.microCaps),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          for (final s in scenarios)
                            EditorialButton(
                              label: s.title,
                              compact: true,
                              variant: s.key == selectedScenario
                                  ? EditorialButtonVariant.ai
                                  : EditorialButtonVariant.subtle,
                              onPressed: () => setSheetState(() {
                                selectedScenario = s.key;
                                if (s.key == AiPromptKey.imageReadingPrompt) {
                                  showTools = true;
                                }
                                copied = false;
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        vision ? '读图阶段 · 按需查验图片细节' : '运行模式',
                        style: type.microCaps,
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          if (vision)
                            for (final phase in ImageReadingPhase.values)
                              EditorialButton(
                                key: ValueKey('preview_vision_${phase.name}'),
                                label: phase.label,
                                compact: true,
                                variant: phase == imagePhase
                                    ? EditorialButtonVariant.ai
                                    : EditorialButtonVariant.subtle,
                                onPressed: () => setSheetState(() {
                                  imagePhase = phase;
                                  copied = false;
                                }),
                              )
                          else
                            for (final mode in FullPromptPreviewWebMode.values)
                              EditorialButton(
                                label: mode.label,
                                compact: true,
                                variant: mode == webMode
                                    ? EditorialButtonVariant.ai
                                    : EditorialButtonVariant.subtle,
                                onPressed: () => setSheetState(() {
                                  webMode = mode;
                                  copied = false;
                                }),
                              ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          EditorialButton(
                            key: const Key('full_preview_toggle_tools'),
                            label: showTools
                                ? '已附带工具 Schema (${current.tools.length})'
                                : '附带工具 Schema (${current.tools.length})',
                            compact: true,
                            icon: FLucideIcons.wrench,
                            variant: showTools
                                ? EditorialButtonVariant.ai
                                : EditorialButtonVariant.subtle,
                            onPressed: () => setSheetState(() {
                              showTools = !showTools;
                              copied = false;
                            }),
                          ),
                          if (hasDiff) ...<Widget>[
                            EditorialButton(
                              label: '当前生效（含草稿）',
                              compact: true,
                              variant: !showDefault
                                  ? EditorialButtonVariant.ai
                                  : EditorialButtonVariant.subtle,
                              onPressed: () => setSheetState(() {
                                showDefault = false;
                                copied = false;
                              }),
                            ),
                            EditorialButton(
                              label: '对比出厂默认',
                              compact: true,
                              variant: showDefault
                                  ? EditorialButtonVariant.ai
                                  : EditorialButtonVariant.subtle,
                              onPressed: () => setSheetState(() {
                                showDefault = true;
                                copied = false;
                              }),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        () {
                          final slice = readerMemorySliceForPrompt(
                            selectedScenario,
                          );
                          final hasMem =
                              widget.readerMemory != null &&
                              widget.readerMemory!
                                  .toSystemMemoryEnvelope(
                                    slice: slice,
                                    nowMs: DateTime.now()
                                        .toUtc()
                                        .millisecondsSinceEpoch,
                                  )
                                  .isNotEmpty;
                          final memTag = switch (slice) {
                            ReaderMemorySlice.full =>
                              hasMem
                                  ? '阅读记忆 (Full · 尾挂载)'
                                  : '阅读记忆 (Full · 空档案 0 Token 省略)',
                            ReaderMemorySlice.core =>
                              hasMem
                                  ? '阅读记忆 (Core · 尾挂载)'
                                  : '阅读记忆 (Core · 空档案 0 Token 省略)',
                            ReaderMemorySlice.none => '不注入记忆（保持客观与缓存稳定）',
                          };
                          return '本次拼装模块：${current.includedPromptKeys.map((k) => registry.forKey(k)?.title ?? k.name).join(' + ')} · $memTag';
                        }(),
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkMuted,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 10),
                      DejavuSurface(
                        color: tokens.bgCanvas,
                        padding: const EdgeInsets.all(14),
                        child: SelectableText(
                          shownText,
                          key: const Key('full_assembly_preview_text'),
                          style: type.metaMono.copyWith(
                            fontSize: 12,
                            color: tokens.inkPrimary,
                            height: 1.62,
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
    );
  }

  void _openPreviewSheet(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final registry = PromptRegistry(definitions: widget.definitions);
    final sampleVars = <String, String>{
      'board_name': '示例版块',
      'board_list': '2 (Discovery)、6 (Buy & Sell)',
      'date': localDateKey(DateTime.now()),
      'floor': '#12',
      'author_name': '示例坛友',
      'title': '示例帖子标题',
      'previous_count': '25',
      'merge_stage': '合并最终总结',
    };

    String formatToolPreview(PromptOverride? override) {
      final spec = registry.assembleToolSpec(
        _definition,
        override,
        variables: sampleVars,
      );
      const encoder = JsonEncoder.withIndent('  ');
      return '【Tool Description】\n${spec.description}\n\n'
          '【Input JSON Schema】\n${encoder.convert(spec.schema)}';
    }

    final previewText = _definition.isToolSchema
        ? formatToolPreview(_draft)
        : registry
              .assemble(_definition.key, _draft, variables: sampleVars)
              .text;
    final defaultText = _definition.isToolSchema
        ? formatToolPreview(null)
        : registry.assemble(_definition.key, null, variables: sampleVars).text;
    final hasDiffFromDefault = previewText != defaultText;

    unawaited(
      showEditorialAdaptiveSheet<void>(
        context: context,
        desktopMaxWidth: 560,
        builder: (ctx, isDialog) {
          var copied = false;
          var showDefault = false;
          return StatefulBuilder(
            builder: (ctx, setSheetState) {
              final shownText = showDefault ? defaultText : previewText;
              final modeLabel = showDefault
                  ? '出厂默认'
                  : (_definition.isToolSchema
                        ? (_full ? '自定义 Schema' : '默认 Schema')
                        : (_definition.supportsFullOverride && _full
                              ? '完整自定义'
                              : '当前草稿'));
              return EditorialSheetContainer(
                title: _definition.isToolSchema ? '工具定义预览' : '最终提示词',
                subtitle:
                    '${_definition.title} · $modeLabel · 约 ${const TokenEstimator().estimateText(shownText)} Token',
                isDialog: isDialog,
                trailing: IconButton(
                  tooltip: copied ? '已复制提示词' : '复制最终提示词',
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    unawaited(
                      Clipboard.setData(ClipboardData(text: shownText)),
                    );
                    unawaited(HapticFeedback.lightImpact());
                    setSheetState(() => copied = true);
                  },
                  icon: Icon(
                    copied ? FLucideIcons.check : FLucideIcons.copy,
                    size: 15,
                    color: copied
                        ? tokens.semanticPositive
                        : tokens.inkSecondary,
                  ),
                ),
                child: Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (hasDiffFromDefault) ...<Widget>[
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: <Widget>[
                              EditorialButton(
                                label: '当前草稿',
                                compact: true,
                                variant: !showDefault
                                    ? EditorialButtonVariant.ai
                                    : EditorialButtonVariant.subtle,
                                onPressed: () => setSheetState(() {
                                  showDefault = false;
                                  copied = false;
                                }),
                              ),
                              EditorialButton(
                                label: '对比出厂默认',
                                compact: true,
                                variant: showDefault
                                    ? EditorialButtonVariant.ai
                                    : EditorialButtonVariant.subtle,
                                onPressed: () => setSheetState(() {
                                  showDefault = true;
                                  copied = false;
                                }),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                        ],
                        DejavuSurface(
                          color: tokens.bgCanvas,
                          padding: const EdgeInsets.all(14),
                          child: SelectableText(
                            shownText,
                            style: type.metaMono.copyWith(
                              fontSize: 12,
                              color: tokens.inkPrimary,
                              height: 1.62,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    if (!_loaded) {
      return const DejavuSurface(
        padding: EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            EditorialPulseSkeleton(width: 140, height: 14),
            SizedBox(height: 12),
            EditorialPulseSkeleton(height: 44),
            SizedBox(height: 10),
            EditorialPulseSkeleton(height: 120),
          ],
        ),
      );
    }

    final activeText = _definition.isToolSchema
        ? (_full ? '${_instruction.text}\n${_raw.text}' : _instruction.text)
        : (_full ? _raw.text : _instruction.text);
    final tokenCount = const TokenEstimator().estimateText(activeText);
    final unknownVariables = PromptRegistry.findUnknownVariables(
      _definition,
      activeText,
    );
    final schemaErr = _schemaError;
    final isCustomized = _custom.containsKey(_definition.key);
    final savedOverride = _custom[_definition.key];
    final savedInst =
        savedOverride?.customInstruction ?? _definition.defaultInstruction;
    final savedFull =
        (_definition.supportsFullOverride || _definition.isToolSchema) &&
        (savedOverride?.fullOverride ?? false);
    final savedRaw =
        (savedOverride?.fullSystemPrompt?.trim().isNotEmpty == true)
        ? savedOverride!.fullSystemPrompt!
        : _defaultSecondaryText(_definition);
    final isDirty =
        _full != savedFull ||
        _instruction.text != savedInst ||
        (_full && _raw.text != savedRaw);
    final customizedCount = widget.definitions
        .where((d) => _custom.containsKey(d.key))
        .length;

    final query = _search.text.trim().toLowerCase();
    bool matchesFilter(AiPromptDefinition d) {
      if (_onlyCustomized && !_custom.containsKey(d.key)) return false;
      if (query.isEmpty) return true;
      return d.title.toLowerCase().contains(query) ||
          d.key.name.toLowerCase().contains(query) ||
          d.description.toLowerCase().contains(query) ||
          d.category.displayLabel.toLowerCase().contains(query);
    }

    final filteredDefs = widget.definitions.where(matchesFilter).toList();
    final activeCategories = <AiPromptCategory>[
      for (final category in AiPromptCategory.values)
        if (filteredDefs.any((d) => d.category == category)) category,
    ];
    final selectedHiddenByFilter = !filteredDefs.contains(_definition);

    return Theme(
      data: DejavuThemeFactory.studioEditorTheme(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Header
          Wrap(
            spacing: 10,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'PROMPT STUDIO',
                    style: type.microCaps.copyWith(color: tokens.accentAi),
                  ),
                  const SizedBox(height: 3),
                  Text('AI 提示词工坊', style: type.masthead.copyWith(fontSize: 20)),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.accentAiSoft,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rPill,
                      ),
                      border: Border.all(
                        color: tokens.accentAi.withValues(alpha: 0.28),
                      ),
                    ),
                    child: Text(
                      '已自定义 $customizedCount/${widget.definitions.length} 项',
                      style: type.metaMono.copyWith(
                        color: tokens.accentAi,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  EditorialButton(
                    key: const Key('prompt_workshop_full_preview_btn'),
                    label: '查看全量拼装',
                    compact: true,
                    icon: FLucideIcons.layers,
                    variant: EditorialButtonVariant.subtle,
                    onPressed: () => _openFullAssemblyPreviewSheet(context),
                  ),
                  if (customizedCount > 0)
                    EditorialButton(
                      label: '全部恢复默认',
                      compact: true,
                      icon: FLucideIcons.rotateCcw,
                      variant: EditorialButtonVariant.ghost,
                      onPressed: () => unawaited(_resetAll(context)),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          const EditorialDatelineRule(
            leading: 'CUSTOM INSTRUCTIONS · TOOLS & SCHEMAS',
            trailing: 'AI STUDIO',
          ),
          const SizedBox(height: 14),

          // Scenario Selector Card (with search & customized filter)
          DejavuSurface(
            padding: const EdgeInsets.all(14),
            child: LayoutBuilder(
              builder: (context, constraints) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      SizedBox(
                        width: constraints.maxWidth < 360
                            ? constraints.maxWidth
                            : 240,
                        child: TextField(
                          key: const Key('prompt_workshop_search'),
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          style: type.uiLabel.copyWith(fontSize: 12.5),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: '搜索场景、控制语或工具名…',
                            hintStyle: type.uiLabel.copyWith(
                              fontSize: 12,
                              color: tokens.inkMuted,
                            ),
                            prefixIcon: Icon(
                              FLucideIcons.search,
                              size: 14,
                              color: tokens.inkMuted,
                            ),
                            suffixIcon: query.isNotEmpty
                                ? IconButton(
                                    tooltip: '清空搜索',
                                    onPressed: () {
                                      _search.clear();
                                      setState(() {});
                                    },
                                    icon: Icon(
                                      FLucideIcons.x,
                                      size: 13,
                                      color: tokens.inkMuted,
                                    ),
                                  )
                                : null,
                            filled: true,
                            fillColor: tokens.bgSubtle,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rSm,
                              ),
                              borderSide: BorderSide(
                                color: tokens.borderSubtle,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rSm,
                              ),
                              borderSide: BorderSide(
                                color: tokens.borderSubtle,
                              ),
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
                      EditorialButton(
                        label: '仅看已自定义 ($customizedCount)',
                        compact: true,
                        variant: _onlyCustomized
                            ? EditorialButtonVariant.ai
                            : EditorialButtonVariant.subtle,
                        onPressed: () =>
                            setState(() => _onlyCustomized = !_onlyCustomized),
                      ),
                    ],
                  ),
                  if (selectedHiddenByFilter &&
                      filteredDefs.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      '当前编辑项「${_definition.title}」不在筛选结果中，点击下方任意条目可切换。',
                      style: type.metaMono.copyWith(
                        fontSize: 10.5,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (activeCategories.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        '没有匹配的提示词条目，请清空搜索或取消「仅看已自定义」。',
                        style: type.metaMono.copyWith(
                          fontSize: 11.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ),
                  for (final (idx, category)
                      in activeCategories.indexed) ...<Widget>[
                    if (idx > 0) ...<Widget>[
                      const SizedBox(height: 12),
                      Divider(height: 1, color: tokens.borderSubtle),
                      const SizedBox(height: 10),
                    ],
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            category.displayLabel,
                            style: type.microCaps,
                          ),
                        ),
                        if (category.isAdvanced) ...<Widget>[
                          const SizedBox(width: 6),
                          Icon(
                            FLucideIcons.triangleAlert,
                            size: 11.5,
                            color: tokens.semanticWarning,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        for (final d in filteredDefs.where(
                          (d) => d.category == category,
                        ))
                          EditorialButton(
                            label:
                                d.title +
                                (_custom.containsKey(d.key) ? ' · 已自定义' : ''),
                            compact: true,
                            variant: d == _definition
                                ? EditorialButtonVariant.ai
                                : EditorialButtonVariant.subtle,
                            onPressed: () {
                              unawaited(HapticFeedback.selectionClick());
                              if (d.key == _definition.key) return;
                              setState(() {
                                _drafts[_definition.key] = _draft;
                                _select(d);
                              });
                            },
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Active Prompt Editor Surface
          DejavuSurface(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(_definition.title, style: type.sectionHeading),
                        if (_definition.category.isAdvanced)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.semanticWarning.withValues(
                                alpha: 0.12,
                              ),
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rPill,
                              ),
                            ),
                            child: Text(
                              '高级控制',
                              style: type.metaMono.copyWith(
                                fontSize: 10,
                                color: tokens.semanticWarning,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        if (isCustomized)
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
                              '已自定义',
                              style: type.metaMono.copyWith(
                                fontSize: 10,
                                color: tokens.accentAi,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        if (isDirty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.semanticWarning.withValues(
                                alpha: 0.12,
                              ),
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rPill,
                              ),
                            ),
                            child: Text(
                              '未保存更改',
                              style: type.metaMono.copyWith(
                                fontSize: 10,
                                color: tokens.semanticWarning,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                    Text(
                      '${activeText.runes.length} 字 · 约 $tokenCount Token',
                      style: type.metaMono.copyWith(color: tokens.inkMuted),
                    ),
                  ],
                ),
                if (_definition.description.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    _definition.description,
                    style: type.uiLabel.copyWith(
                      fontSize: 12,
                      color: tokens.inkSecondary,
                      height: 1.45,
                    ),
                  ),
                ],
                if (_definition.hasCaution) ...<Widget>[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    child: EditorialStatusBanner(
                      tone: EditorialBannerTone.warn,
                      message: _definition.caution!,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: _instruction,
                  focusNode: _instructionFocus,
                  minLines: 4,
                  maxLines: 10,
                  enabled: _definition.isToolSchema || !_full,
                  onChanged: (_) => setState(() {}),
                  style: type.readingBody.copyWith(fontSize: 13.5, height: 1.6),
                  decoration: _editorDecoration(
                    tokens,
                    type,
                    label: _definition.isToolSchema
                        ? '工具描述（供模型判断调用时机与边界）'
                        : '核心编辑指令',
                    enabled: _definition.isToolSchema || !_full,
                  ),
                ),
                if (unknownVariables.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    child: EditorialStatusBanner(
                      tone: EditorialBannerTone.warn,
                      message:
                          '包含当前场景未提供的占位符：${unknownVariables.map((v) => '{{$v}}').join('、')}，运行时将自动置空。',
                    ),
                  ),
                ],
                if (_definition.supportedVariables.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 12),
                  Text('点击插入可用变量占位符', style: type.microCaps),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final entry
                          in _definition.supportedVariables.entries)
                        Tooltip(
                          message: entry.value,
                          child: TactilePress(
                            child: InkWell(
                              onTap: () => _insert(entry.key),
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rPill,
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.accentAiSoft,
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rPill,
                                  ),
                                  border: Border.all(
                                    color: tokens.accentAi.withValues(
                                      alpha: 0.28,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  '{{${entry.key}}}',
                                  style: type.metaMono.copyWith(
                                    color: tokens.accentAi,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _definition.supportedVariables.entries
                        .map((e) => '{{${e.key}}} ${e.value}')
                        .join(' · '),
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                      height: 1.45,
                    ),
                  ),
                ],
                if (_definition.hasProtocolGuard) ...<Widget>[
                  const SizedBox(height: 14),

                  // Format Protection Section (Read-Only)
                  DejavuSurface(
                    color: tokens.bgCanvas,
                    borderRadius: DejavuThemeTokens.rSm,
                    child: Material(
                      type: MaterialType.transparency,
                      child: ExpansionTile(
                        key: ValueKey<AiPromptKey>(_definition.key),
                        shape: const Border(),
                        collapsedShape: const Border(),
                        tilePadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 2,
                        ),
                        childrenPadding: const EdgeInsets.fromLTRB(
                          12,
                          0,
                          12,
                          12,
                        ),
                        iconColor: tokens.accentAi,
                        collapsedIconColor: tokens.inkSecondary,
                        trailing: const Icon(
                          FLucideIcons.chevronDown,
                          size: 15,
                        ),
                        title: Row(
                          children: <Widget>[
                            Icon(
                              FLucideIcons.lock,
                              size: 13.5,
                              color: tokens.accentAi,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                '输出格式约束',
                                style: type.uiLabel.copyWith(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.bgSubtle,
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rPill,
                                ),
                              ),
                              child: Text(
                                '自动保护',
                                style: type.metaMono.copyWith(
                                  fontSize: 9.5,
                                  color: tokens.inkMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                        children: <Widget>[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: tokens.bgSubtle.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rXs,
                              ),
                            ),
                            child: SelectableText(
                              _definition.protocolGuard,
                              style: type.metaMono.copyWith(
                                fontSize: 11.5,
                                color: tokens.inkSecondary,
                                height: 1.55,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (_definition.isToolSchema) ...<Widget>[
                  const SizedBox(height: 14),

                  // Tool Input JSON Schema Editor (with explicit risk confirmation & validation)
                  DejavuSurface(
                    color: tokens.bgSubtle.withValues(alpha: 0.6),
                    borderRadius: DejavuThemeTokens.rSm,
                    padding: const EdgeInsets.all(12),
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
                                    '自定义参数 JSON Schema',
                                    style: type.uiLabel.copyWith(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '默认只读展示出厂 Schema；开启后可微调字段说明与枚举约束，切勿删除后端读取的参数键名',
                                    style: type.metaMono.copyWith(
                                      fontSize: 10.5,
                                      color: tokens.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            EditorialSwitch(
                              key: const Key('prompt_workshop_schema_switch'),
                              value: _full,
                              activeColor: tokens.accentAi,
                              onChanged: (v) async {
                                if (v) {
                                  final ok = await showEditorialAdaptiveSheet<bool>(
                                    context: context,
                                    builder: (ctx, isDialog) =>
                                        EditorialSheetContainer(
                                          title: '解锁编辑参数 JSON Schema？',
                                          subtitle: '高风险高级选项 · 需保持字段键名一致',
                                          isDialog: isDialog,
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: <Widget>[
                                              Text(
                                                '你可以修改参数 description、enum 或取值提示来引导模型传参，但请勿重命名或删去后端代码依赖的字段键名（如 thread_id、board_id、query），否则工具调用会报错。',
                                                style: type.quoteBody.copyWith(
                                                  color: tokens.inkSecondary,
                                                ),
                                              ),
                                              const SizedBox(height: 16),
                                              Wrap(
                                                spacing: 8,
                                                runSpacing: 8,
                                                alignment: WrapAlignment.end,
                                                children: <Widget>[
                                                  EditorialButton(
                                                    label: '取消',
                                                    variant:
                                                        EditorialButtonVariant
                                                            .subtle,
                                                    onPressed: () =>
                                                        Navigator.pop(
                                                          ctx,
                                                          false,
                                                        ),
                                                  ),
                                                  EditorialButton(
                                                    label: '确认解锁',
                                                    icon: FLucideIcons.check,
                                                    variant:
                                                        EditorialButtonVariant
                                                            .ai,
                                                    onPressed: () =>
                                                        Navigator.pop(
                                                          ctx,
                                                          true,
                                                        ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                  );
                                  if (ok != true || !mounted) return;
                                  if (_raw.text.trim().isEmpty) {
                                    _raw.text = _defaultSecondaryText(
                                      _definition,
                                    );
                                  }
                                }
                                setState(() => _full = v);
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        if (_full && schemaErr != null) ...<Widget>[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                            child: EditorialStatusBanner(
                              tone: EditorialBannerTone.danger,
                              message: 'JSON Schema 校验失败：$schemaErr',
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        TextField(
                          key: const Key('prompt_workshop_schema_editor'),
                          controller: _raw,
                          focusNode: _rawFocus,
                          minLines: 6,
                          maxLines: 16,
                          enabled: _full,
                          onChanged: (_) => setState(() {}),
                          style: type.metaMono.copyWith(
                            fontSize: 12,
                            color: _full
                                ? tokens.inkPrimary
                                : tokens.inkSecondary,
                            height: 1.55,
                          ),
                          decoration: _editorDecoration(
                            tokens,
                            type,
                            label: _full
                                ? '工具参数 JSON Schema（已解锁编辑）'
                                : '工具参数 JSON Schema（只读参考）',
                            enabled: _full,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_definition.supportsFullOverride) ...<Widget>[
                  const SizedBox(height: 14),

                  // Advanced Full-Override Section
                  DejavuSurface(
                    color: tokens.bgSubtle.withValues(alpha: 0.6),
                    borderRadius: DejavuThemeTokens.rSm,
                    padding: const EdgeInsets.all(12),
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
                                    '自定义完整系统提示词',
                                    style: type.uiLabel.copyWith(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '关闭自动格式保护，由你编写完整提示词并自行维护引用标记',
                                    style: type.metaMono.copyWith(
                                      fontSize: 10.5,
                                      color: tokens.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            EditorialSwitch(
                              value: _full,
                              activeColor: tokens.accentAi,
                              onChanged: (v) async {
                                if (v) {
                                  final ok = await showEditorialAdaptiveSheet<bool>(
                                    context: context,
                                    builder: (ctx, isDialog) =>
                                        EditorialSheetContainer(
                                          title: '改用完整自定义模式？',
                                          subtitle: '需自行维护楼层与帖子引用格式',
                                          isDialog: isDialog,
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: <Widget>[
                                              Text(
                                                '开启后系统不再自动附加格式约束，请自行保留 [n]、[T#] 引用标记与追问格式，确保点击跳转正常。',
                                                style: type.quoteBody.copyWith(
                                                  color: tokens.inkSecondary,
                                                ),
                                              ),
                                              const SizedBox(height: 16),
                                              Wrap(
                                                spacing: 8,
                                                runSpacing: 8,
                                                alignment: WrapAlignment.end,
                                                children: <Widget>[
                                                  EditorialButton(
                                                    label: '取消',
                                                    variant:
                                                        EditorialButtonVariant
                                                            .subtle,
                                                    onPressed: () =>
                                                        Navigator.pop(
                                                          ctx,
                                                          false,
                                                        ),
                                                  ),
                                                  EditorialButton(
                                                    label: '确认开启',
                                                    icon: FLucideIcons.check,
                                                    variant:
                                                        EditorialButtonVariant
                                                            .ai,
                                                    onPressed: () =>
                                                        Navigator.pop(
                                                          ctx,
                                                          true,
                                                        ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                  );
                                  if (ok != true || !mounted) return;
                                  if (_custom[_definition.key]
                                          ?.fullSystemPrompt ==
                                      null) {
                                    _raw.text =
                                        '${_instruction.text}\n\n${_definition.protocolGuard}';
                                  }
                                }
                                setState(() => _full = v);
                              },
                            ),
                          ],
                        ),
                        if (_full) ...<Widget>[
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                            child: const EditorialStatusBanner(
                              tone: EditorialBannerTone.warn,
                              message:
                                  '当前为完整自定义模式，请保留 [n] / [T#] 及追问格式，以确保引用跳转正常。',
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _raw,
                            focusNode: _rawFocus,
                            minLines: 5,
                            maxLines: 14,
                            onChanged: (_) => setState(() {}),
                            style: type.metaMono.copyWith(
                              fontSize: 12,
                              color: tokens.inkPrimary,
                              height: 1.55,
                            ),
                            decoration: _editorDecoration(
                              tokens,
                              type,
                              label: '完整系统提示词',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),

                // Actions Bar
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        EditorialButton(
                          label: '保存',
                          icon: FLucideIcons.check,
                          variant: EditorialButtonVariant.ai,
                          onPressed: schemaErr == null ? _save : null,
                        ),
                        EditorialButton(
                          label: '预览最终拼装',
                          icon: FLucideIcons.eye,
                          variant: EditorialButtonVariant.subtle,
                          onPressed: schemaErr == null
                              ? () => _openPreviewSheet(context)
                              : null,
                        ),
                      ],
                    ),
                    EditorialButton(
                      label: _confirmReset ? '确认恢复默认？' : '恢复默认',
                      icon: FLucideIcons.rotateCcw,
                      variant: _confirmReset
                          ? EditorialButtonVariant.primary
                          : EditorialButtonVariant.ghost,
                      onPressed: _reset,
                    ),
                  ],
                ),
                if (_notice != null) ...<Widget>[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.semanticPositive.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          FLucideIcons.check,
                          size: 13.5,
                          color: tokens.semanticPositive,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            _notice!,
                            style: type.metaMono.copyWith(
                              color: tokens.semanticPositive,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
