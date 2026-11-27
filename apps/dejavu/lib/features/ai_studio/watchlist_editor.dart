import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

class WatchlistEditor extends StatefulWidget {
  const WatchlistEditor(this.store, {this.isDialog = false, super.key});

  final WatchlistStore store;
  final bool isDialog;

  @override
  State<WatchlistEditor> createState() => _WatchlistEditorState();
}

class _WatchlistEditorState extends State<WatchlistEditor> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _words = TextEditingController();
  late final Stream<List<WatchlistTopic>> _changes = widget.store.watch();
  WatchlistTopic? _editing;
  String _board = 'all';

  void _select(WatchlistTopic? topic) {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _editing = topic;
      _title.text = topic?.title ?? '';
      _words.text = topic?.keywords.join('，') ?? '';
      _board = topic?.boardScope ?? 'all';
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _words.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final old = _editing;
    final now = DateTime.now();
    final keywords = WatchlistRadarService.keywords(_words.text);
    if (_title.text.trim().isEmpty || keywords.isEmpty) return;
    await widget.store.save(
      WatchlistTopic(
        id: old?.id ?? now.microsecondsSinceEpoch.toString(),
        title: _title.text.trim(),
        keywords: keywords,
        boardScope: _board,
        createdAt: old?.createdAt ?? now,
        enabled: old?.enabled ?? true,
        sortOrder: old?.sortOrder ?? 0,
      ),
    );
    unawaited(HapticFeedback.lightImpact());
    if (mounted) _select(null);
  }

  Future<void> _presets(List<WatchlistTopic> existing) async {
    for (final (id, name, scope, keys) in const [
      ('hardware', '数码硬件', 'all', <String>['数码', '硬件', 'NAS', 'Linux']),
      ('apple', '苹果 / 电脑好价', '6', <String>['苹果', 'Mac', '电脑', 'iPhone']),
      ('tech', '深度长文与技术', '2', <String>['技术', '长文', '开源']),
    ]) {
      if (!existing.any((t) => t.id == id)) {
        await widget.store.save(
          WatchlistTopic(
            id: id,
            title: name,
            keywords: keys,
            boardScope: scope,
            createdAt: DateTime.now(),
          ),
        );
      }
    }
    unawaited(HapticFeedback.lightImpact());
  }

  InputDecoration _inputDecoration(
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required String label,
    String? helper,
  }) {
    return InputDecoration(
      labelText: label,
      labelStyle: type.uiLabel.copyWith(
        fontSize: 12.5,
        color: tokens.inkSecondary,
      ),
      helperText: helper,
      helperMaxLines: 2,
      helperStyle: type.metaMono.copyWith(
        fontSize: 10.5,
        color: tokens.inkTertiary,
      ),
      filled: true,
      fillColor: tokens.bgSubtle,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Theme(
      data: DejavuThemeFactory.studioEditorTheme(context),
      child: EditorialSheetContainer(
        title: '管理关注主题',
        subtitle: '本地实时匹配关键词，可按版块限定范围',
        isDialog: widget.isDialog,
        padding: widget.isDialog
            ? const EdgeInsets.fromLTRB(22, 18, 22, 20)
            : const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Flexible(
          child: StreamBuilder<List<WatchlistTopic>>(
            stream: _changes,
            builder: (context, snapshot) {
              final topics = snapshot.data ?? const <WatchlistTopic>[];
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          if (topics.isEmpty)
                            DejavuSurface(
                              color: tokens.bgCanvas,
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: <Widget>[
                                  Icon(
                                    FLucideIcons.radar,
                                    size: 16,
                                    color: tokens.accentAi,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      '尚未添加关注主题。在下方输入主题与关键词，或导入常用预设快速开始。',
                                      style: type.quoteBody.copyWith(
                                        fontSize: 12.5,
                                        color: tokens.inkSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else ...<Widget>[
                            Text(
                              '已订阅主题 (${topics.length})',
                              style: type.microCaps,
                            ),
                            const SizedBox(height: 8),
                            for (final t in topics) ...<Widget>[
                              _TopicItemTile(
                                topic: t,
                                isEditing: _editing?.id == t.id,
                                onSelect: () => _select(t),
                                onToggle: (v) => widget.store.save(
                                  WatchlistTopic(
                                    id: t.id,
                                    title: t.title,
                                    keywords: t.keywords,
                                    boardScope: t.boardScope,
                                    enabled: v,
                                    createdAt: t.createdAt,
                                    sortOrder: t.sortOrder,
                                  ),
                                ),
                                onDelete: () async {
                                  await widget.store.remove(t.id);
                                  if (mounted && _editing?.id == t.id) {
                                    _select(null);
                                  }
                                },
                              ),
                              const SizedBox(height: 7),
                            ],
                          ],
                          const SizedBox(height: 10),
                          DejavuSurface(
                            color: tokens.bgCanvas,
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: Text(
                                        _editing == null
                                            ? '新建主题'
                                            : '编辑：${_editing!.title}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: type.microCaps.copyWith(
                                          color: tokens.accentAi,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    if (_editing != null)
                                      EditorialButton(
                                        label: '取消编辑',
                                        compact: true,
                                        variant: EditorialButtonVariant.ghost,
                                        onPressed: () => _select(null),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: _title,
                                  style: type.uiLabel.copyWith(fontSize: 13.5),
                                  decoration: _inputDecoration(
                                    tokens,
                                    type,
                                    label: '主题名称',
                                  ),
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: _words,
                                  style: type.uiLabel.copyWith(fontSize: 13.5),
                                  decoration: _inputDecoration(
                                    tokens,
                                    type,
                                    label: '关键词',
                                    helper: '用空格或逗号分隔',
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text('匹配版块范围', style: type.microCaps),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: <Widget>[
                                    for (final id in const <String>[
                                      'all',
                                      '2',
                                      '6',
                                    ])
                                      EditorialButton(
                                        label: id == 'all'
                                            ? '全部'
                                            : boardLabel(id),
                                        compact: true,
                                        variant: _board == id
                                            ? EditorialButtonVariant.ai
                                            : EditorialButtonVariant.subtle,
                                        onPressed: () {
                                          unawaited(
                                            HapticFeedback.selectionClick(),
                                          );
                                          setState(() => _board = id);
                                        },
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
                  const SizedBox(height: 10),
                  Divider(height: 1, color: tokens.borderHairline),
                  const SizedBox(height: 8),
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
                          EditorialButton(
                            label: _editing == null ? '添加主题' : '保存主题',
                            icon: _editing == null
                                ? FLucideIcons.plus
                                : FLucideIcons.check,
                            compact: true,
                            variant: EditorialButtonVariant.ai,
                            onPressed: _save,
                          ),
                          EditorialButton(
                            label: '导入推荐预设',
                            icon: FLucideIcons.sparkles,
                            compact: true,
                            variant: EditorialButtonVariant.subtle,
                            onPressed: () => _presets(topics),
                          ),
                        ],
                      ),
                      EditorialButton(
                        label: '完成',
                        compact: true,
                        variant: EditorialButtonVariant.ghost,
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _TopicItemTile extends StatelessWidget {
  const _TopicItemTile({
    required this.topic,
    required this.isEditing,
    required this.onSelect,
    required this.onToggle,
    required this.onDelete,
  });

  final WatchlistTopic topic;
  final bool isEditing;
  final VoidCallback onSelect;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final scopeLabel = topic.boardScope == 'all'
        ? '全部版块'
        : boardLabel(topic.boardScope);

    return DejavuSurface(
      color: isEditing
          ? tokens.accentAiSoft.withValues(alpha: tokens.isDark ? 0.14 : 0.08)
          : tokens.bgCanvas,
      borderColor: isEditing
          ? tokens.accentAi.withValues(alpha: 0.45)
          : tokens.borderHairline,
      borderRadius: DejavuThemeTokens.rSm,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: <Widget>[
          EditorialSwitch(
            value: topic.enabled,
            activeColor: tokens.accentAi,
            onChanged: onToggle,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: InkWell(
              onTap: onSelect,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          topic.title,
                          style: type.uiLabel.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: topic.enabled
                                ? tokens.inkPrimary
                                : tokens.inkTertiary,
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
                            scopeLabel,
                            style: type.metaMono.copyWith(
                              fontSize: 10,
                              color: tokens.inkSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (topic.keywords.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 3),
                      Text(
                        topic.keywords.join(' · '),
                        style: type.metaMono.copyWith(
                          fontSize: 11,
                          color: tokens.inkTertiary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: '删除 ${topic.title}',
            visualDensity: VisualDensity.compact,
            icon: Icon(
              FLucideIcons.trash2,
              size: 15,
              color: tokens.inkSecondary,
            ),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
