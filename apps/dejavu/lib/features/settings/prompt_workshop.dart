import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

class PromptWorkshop extends StatefulWidget {
  const PromptWorkshop({
    required this.store,
    required this.interests,
    required this.definitions,
    required this.onSaved,
    super.key,
  });

  final PromptOverrideStore store;
  final String interests;
  final List<AiPromptDefinition> definitions;
  final VoidCallback onSaved;

  @override
  State<PromptWorkshop> createState() => _PromptWorkshopState();
}

class _PromptWorkshopState extends State<PromptWorkshop> {
  final TextEditingController _instruction = TextEditingController();
  final TextEditingController _raw = TextEditingController();
  late AiPromptDefinition _definition = widget.definitions.first;
  final Map<AiPromptKey, PromptOverride> _custom =
      <AiPromptKey, PromptOverride>{};
  final Map<AiPromptKey, PromptOverride> _drafts = {};
  bool _full = false;
  bool _confirmReset = false;
  bool _loaded = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(PromptWorkshop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.definitions.contains(_definition)) {
      _select(widget.definitions.first);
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

  void _select(AiPromptDefinition def) {
    _definition = def;
    final o = _drafts[def.key] ?? _custom[def.key];
    _instruction.text = o?.customInstruction ?? def.defaultInstruction;
    _full = o?.fullOverride ?? false;
    _raw.text =
        o?.fullSystemPrompt ?? '${_instruction.text}\n\n${def.protocolGuard}';
    _notice = null;
    _confirmReset = false;
  }

  PromptOverride get _draft => PromptOverride(
    _definition.key,
    _instruction.text,
    fullOverride: _full,
    fullSystemPrompt: _raw.text,
  );

  @override
  void dispose() {
    _instruction.dispose();
    _raw.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final o = _draft;
    await widget.store.save(o);
    unawaited(HapticFeedback.lightImpact());
    if (!mounted) return;
    setState(() {
      _custom[o.key] = o;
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

  void _insert(String key) {
    unawaited(HapticFeedback.selectionClick());
    final controller = _full ? _raw : _instruction;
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
        color: enabled ? tokens.inkSecondary : tokens.inkTertiary,
      ),
      filled: true,
      fillColor: enabled
          ? tokens.bgSubtle
          : tokens.bgSubtle.withValues(alpha: 0.45),
      contentPadding: const EdgeInsets.all(13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        borderSide: BorderSide(color: tokens.borderHairline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        borderSide: BorderSide(color: tokens.borderHairline),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        borderSide: BorderSide(
          color: tokens.borderHairline.withValues(alpha: 0.6),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        borderSide: BorderSide(color: tokens.accentAi, width: 1.3),
      ),
    );
  }

  void _openPreviewSheet(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final preview =
        PromptRegistry(
          definitions: widget.definitions,
          userInterests: widget.interests,
        ).assemble(
          _definition.key,
          _draft,
          variables: <String, String>{
            'board_name': '示例版块',
            'date': localDateKey(DateTime.now()),
            'watchlist_topics': '数码硬件',
          },
        );

    unawaited(
      showEditorialAdaptiveSheet<void>(
        context: context,
        desktopMaxWidth: 560,
        builder: (ctx, isDialog) {
          var copied = false;
          return StatefulBuilder(
            builder: (ctx, setSheetState) => EditorialSheetContainer(
              title: '最终提示词',
              subtitle:
                  '${_definition.title} · ${_full ? '完整自定义' : '标准模式'} · 约 ${const TokenEstimator().estimateText(preview.text)} Token',
              isDialog: isDialog,
              trailing: IconButton(
                tooltip: copied ? '已复制提示词' : '复制最终提示词',
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  unawaited(
                    Clipboard.setData(ClipboardData(text: preview.text)),
                  );
                  unawaited(HapticFeedback.lightImpact());
                  setSheetState(() => copied = true);
                },
                icon: Icon(
                  copied ? FLucideIcons.check : FLucideIcons.copy,
                  size: 15,
                  color: copied ? tokens.semanticTrade : tokens.inkSecondary,
                ),
              ),
              child: Flexible(
                child: SingleChildScrollView(
                  child: DejavuSurface(
                    color: tokens.bgCanvas,
                    padding: const EdgeInsets.all(14),
                    child: SelectableText(
                      preview.text,
                      style: type.metaMono.copyWith(
                        fontSize: 12,
                        color: tokens.inkPrimary,
                        height: 1.62,
                      ),
                    ),
                  ),
                ),
              ),
            ),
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

    final activeText = _full ? _raw.text : _instruction.text;
    final tokenCount = const TokenEstimator().estimateText(activeText);
    final isCustomized = _custom.containsKey(_definition.key);
    final savedOverride = _custom[_definition.key];
    final savedInst =
        savedOverride?.customInstruction ?? _definition.defaultInstruction;
    final savedFull = savedOverride?.fullOverride ?? false;
    final savedRaw =
        savedOverride?.fullSystemPrompt ??
        '$savedInst\n\n${_definition.protocolGuard}';
    final isDirty =
        _full != savedFull ||
        _instruction.text != savedInst ||
        (_full && _raw.text != savedRaw);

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
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: tokens.accentAiSoft,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
                  border: Border.all(
                    color: tokens.accentAi.withValues(alpha: 0.28),
                  ),
                ),
                child: Text(
                  '已自定义 ${widget.definitions.where((d) => _custom.containsKey(d.key)).length}/${widget.definitions.length} 项',
                  style: type.metaMono.copyWith(
                    color: tokens.accentAi,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const EditorialDatelineRule(
            leading: 'CUSTOM INSTRUCTIONS · CITATIONS PROTECTED',
            trailing: 'AI STUDIO',
          ),
          const SizedBox(height: 14),

          // Scenario Selector Card
          DejavuSurface(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final (idx, group) in const <(String, String)>[
                  ('单帖工作室', '单帖阅读'),
                  ('AI 情报局', 'AI 情报中心'),
                ].indexed) ...<Widget>[
                  if (idx > 0) ...<Widget>[
                    const SizedBox(height: 12),
                    Divider(height: 1, color: tokens.borderHairline),
                    const SizedBox(height: 10),
                  ],
                  Text(group.$2, style: type.microCaps),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final d in widget.definitions.where(
                        (d) => d.group == group.$1,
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
                              color: tokens.semanticWarn.withValues(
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
                                color: tokens.semanticWarn,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                    Text(
                      '${activeText.runes.length} 字 · 约 $tokenCount Token',
                      style: type.metaMono.copyWith(color: tokens.inkTertiary),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _instruction,
                  minLines: 4,
                  maxLines: 10,
                  enabled: !_full,
                  onChanged: (_) => setState(() {}),
                  style: type.readingBody.copyWith(fontSize: 13.5, height: 1.6),
                  decoration: _editorDecoration(
                    tokens,
                    type,
                    label: '核心编辑指令',
                    enabled: !_full,
                  ),
                ),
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
                      color: tokens.inkTertiary,
                      height: 1.45,
                    ),
                  ),
                ],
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
                      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      iconColor: tokens.accentAi,
                      collapsedIconColor: tokens.inkSecondary,
                      trailing: const Icon(FLucideIcons.chevronDown, size: 15),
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
                                color: tokens.inkTertiary,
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
                                    color: tokens.inkTertiary,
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
                                                      Navigator.pop(ctx, false),
                                                ),
                                                EditorialButton(
                                                  label: '确认开启',
                                                  icon: FLucideIcons.check,
                                                  variant:
                                                      EditorialButtonVariant.ai,
                                                  onPressed: () =>
                                                      Navigator.pop(ctx, true),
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
                          onPressed: _save,
                        ),
                        EditorialButton(
                          label: '预览最终拼装',
                          icon: FLucideIcons.eye,
                          variant: EditorialButtonVariant.subtle,
                          onPressed: () => _openPreviewSheet(context),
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
                      color: tokens.semanticTrade.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          FLucideIcons.check,
                          size: 13.5,
                          color: tokens.semanticTrade,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            _notice!,
                            style: type.metaMono.copyWith(
                              color: tokens.semanticTrade,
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
