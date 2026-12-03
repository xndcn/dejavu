import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/external_ai_handoff.dart';

/// Compact C1-B split action button:
/// - Left main area triggers direct handoff to the remembered / primary target
/// - Right narrow chevron (`▾`) opens a restrained [EditorialSheetContainer]
///   bottom sheet / dialog to switch targets or copy/export.
class ExternalAiSplitButton extends StatelessWidget {
  const ExternalAiSplitButton({
    required this.primaryLabel,
    required this.onPrimaryPressed,
    required this.onChooseTarget,
    super.key,
    this.primaryKey,
    this.menuKey,
    this.icon = FLucideIcons.share2,
    this.busy = false,
  });

  final String primaryLabel;
  final VoidCallback? onPrimaryPressed;
  final VoidCallback? onChooseTarget;
  final Key? primaryKey;
  final Key? menuKey;
  final IconData icon;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final disabled = busy || onPrimaryPressed == null;
    final fg = tokens.inkOnAccent;
    final hoverColor = fg.withValues(alpha: 0.12);
    final splashColor = fg.withValues(alpha: 0.20);
    final dividerColor = fg.withValues(alpha: 0.24);

    return TactilePress(
      enabled: !disabled,
      child: Opacity(
        opacity: disabled ? 0.55 : 1.0,
        child: Material(
          color: tokens.accentAi,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: IntrinsicHeight(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Flexible(
                  child: InkWell(
                    key: primaryKey,
                    onTap: disabled
                        ? null
                        : () {
                            unawaited(HapticFeedback.lightImpact());
                            onPrimaryPressed?.call();
                          },
                    hoverColor: hoverColor,
                    splashColor: splashColor,
                    borderRadius: const BorderRadius.horizontal(
                      left: Radius.circular(DejavuThemeTokens.rSm),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 9, 12, 9),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Icon(icon, size: 15, color: fg),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              busy ? '正在打包…' : primaryLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: type.uiLabel.copyWith(
                                color: fg,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Container(width: 1, color: dividerColor),
                Tooltip(
                  message: '选择外部 AI 或导出方式',
                  child: InkWell(
                    key: menuKey,
                    onTap: busy || onChooseTarget == null
                        ? null
                        : () {
                            unawaited(HapticFeedback.selectionClick());
                            onChooseTarget?.call();
                          },
                    hoverColor: hoverColor,
                    splashColor: splashColor,
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(DejavuThemeTokens.rSm),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      child: Icon(
                        FLucideIcons.chevronDown,
                        size: 15,
                        color: fg,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Restrained single-line payload spec eyebrow (`28 楼 · 6.4K 字 · 文本直传` or
/// warning pill `142 楼 · 24.8K 字 · 自动转 .md 附件` when > 10,000 chars).
class ExternalHandoffSpecBadge extends StatelessWidget {
  const ExternalHandoffSpecBadge({
    required this.floorCount,
    required this.charCount,
    super.key,
    this.isAndroid = true,
  });

  final int floorCount;
  final int charCount;
  final bool isAndroid;

  static String formatCharCount(int count) {
    if (count < 1000) return '$count 字';
    final k = count / 1000.0;
    return '${k.toStringAsFixed(k >= 100 ? 0 : 1)}K 字';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final overLimit = charCount > kExternalHandoffTextCharLimit;
    final transportLabel = isAndroid
        ? (overLimit ? '自动转 .md 附件' : '文本直传')
        : (overLimit ? '推荐导出 .md' : '复制结构化 Prompt');
    final text =
        '$floorCount 楼 · ${formatCharCount(charCount)} · $transportLabel';

    if (!overLimit) {
      return Text(
        text,
        textAlign: TextAlign.center,
        style: type.metaMono.copyWith(fontSize: 11, color: tokens.inkMuted),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(
        color: tokens.semanticWarningSoft,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
        border: Border.all(color: tokens.semanticWarningBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(FLucideIcons.fileText, size: 12, color: tokens.semanticWarning),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: type.metaMono.copyWith(
                fontSize: 11,
                color: tokens.semanticWarning,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Choice returned by [showExternalAiTargetSheet].
sealed class ExternalAiSheetChoice {
  const ExternalAiSheetChoice();
}

final class ChooseInstalledAiTarget extends ExternalAiSheetChoice {
  const ChooseInstalledAiTarget(this.target);
  final ExternalAiAppTarget target;
}

final class ChooseSystemShareSheet extends ExternalAiSheetChoice {
  const ChooseSystemShareSheet();
}

final class ChooseCopyPromptOnly extends ExternalAiSheetChoice {
  const ChooseCopyPromptOnly();
}

final class ChooseExportMarkdownDesktop extends ExternalAiSheetChoice {
  const ChooseExportMarkdownDesktop();
}

/// Low-height adaptive target selector sheet built strictly with
/// [EditorialSheetContainer] and `1px` hairline separators (zero colorful icon
/// grids, zero native Material menus).
Future<ExternalAiSheetChoice?> showExternalAiTargetSheet({
  required BuildContext context,
  required bool supportsAndroidIntentShare,
  required List<ExternalAiAppTarget> installedTargets,
  required String selectedPackageName,
  required int floorCount,
  required int charCount,
}) {
  final specLine =
      '$floorCount 楼 · ${ExternalHandoffSpecBadge.formatCharCount(charCount)}'
      ' · ${charCount > kExternalHandoffTextCharLimit ? (supportsAndroidIntentShare ? '自动转 .md 附件 + 复制指令' : '推荐导出 .md 文档') : (supportsAndroidIntentShare ? '文本直传 + 剪贴板双保险' : '复制 Prompt 并开启剪贴板自动归档')}';

  return showEditorialAdaptiveSheet<ExternalAiSheetChoice>(
    context: context,
    desktopMaxWidth: 380,
    builder: (ctx, isDialog) {
      final tokens = DejavuThemeTokens.of(ctx);
      final type = DejavuTypography.of(ctx);

      Widget buildRow({
        required Key key,
        required IconData icon,
        required String label,
        String? trailingMeta,
        bool selected = false,
        required ExternalAiSheetChoice choice,
      }) {
        return InkWell(
          key: key,
          onTap: () {
            unawaited(HapticFeedback.selectionClick());
            Navigator.of(ctx).pop(choice);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 11),
            child: Row(
              children: <Widget>[
                Icon(
                  icon,
                  size: 16,
                  color: selected ? tokens.accentAi : tokens.inkSecondary,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.uiLabel.copyWith(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? tokens.accentAi : tokens.inkPrimary,
                    ),
                  ),
                ),
                if (trailingMeta != null) ...<Widget>[
                  const SizedBox(width: 8),
                  Text(
                    trailingMeta,
                    style: type.metaMono.copyWith(
                      fontSize: 11,
                      color: tokens.inkMuted,
                    ),
                  ),
                ],
                if (selected) ...<Widget>[
                  const SizedBox(width: 8),
                  Icon(FLucideIcons.check, size: 15, color: tokens.accentAi),
                ],
              ],
            ),
          ),
        );
      }

      final rows = <Widget>[];
      void addRow(Widget row) {
        if (rows.isNotEmpty) {
          rows.add(Divider(height: 1, color: tokens.borderSubtle));
        }
        rows.add(row);
      }

      if (supportsAndroidIntentShare) {
        for (final app in installedTargets) {
          addRow(
            buildRow(
              key: ValueKey<String>('external_ai_target_${app.packageName}'),
              icon: FLucideIcons.sparkles,
              label: app.displayName,
              selected: app.packageName == selectedPackageName,
              choice: ChooseInstalledAiTarget(app),
            ),
          );
        }
        addRow(
          buildRow(
            key: const Key('external_ai_target_system_share'),
            icon: FLucideIcons.share2,
            label: '其他系统应用…',
            choice: const ChooseSystemShareSheet(),
          ),
        );
      } else {
        addRow(
          buildRow(
            key: const Key('external_ai_target_export_md'),
            icon: FLucideIcons.fileText,
            label: '导出 .md 文档',
            trailingMeta: '附复制指令',
            choice: const ChooseExportMarkdownDesktop(),
          ),
        );
      }

      addRow(
        buildRow(
          key: const Key('external_ai_target_copy_only'),
          icon: FLucideIcons.copy,
          label: '仅复制结构化 Prompt',
          choice: const ChooseCopyPromptOnly(),
        ),
      );

      return EditorialSheetContainer(
        title: supportsAndroidIntentShare ? '选择外部 AI' : '导出至外部 AI',
        subtitle: specLine,
        isDialog: isDialog,
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        ),
      );
    },
  );
}

/// Preserve-old confirmation banner shown when an external AI reply arrives for
/// a thread that already has a saved summary. Supports toggling a 3-line
/// preview before choosing `[替换归档]` or `[忽略]`.
class ExternalReplyReplaceBanner extends StatefulWidget {
  const ExternalReplyReplaceBanner({
    required this.pendingReplace,
    required this.onReplace,
    required this.onDismiss,
    super.key,
  });

  final PendingReplaceExternalReply pendingReplace;
  final VoidCallback onReplace;
  final VoidCallback onDismiss;

  @override
  State<ExternalReplyReplaceBanner> createState() =>
      _ExternalReplyReplaceBannerState();
}

class _ExternalReplyReplaceBannerState
    extends State<ExternalReplyReplaceBanner> {
  bool _showPreview = false;

  String _previewExcerpt(String markdown) {
    final lines = markdown
        .split(String.fromCharCode(10))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .take(3)
        .toList();
    return lines.join(String.fromCharCode(10));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final color = tokens.semanticWarning;

    return Container(
      key: const Key('external_reply_replace_banner'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
      decoration: BoxDecoration(
        color: tokens.semanticWarningSoft,
        border: Border(bottom: BorderSide(color: tokens.semanticWarningBorder)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          InkWell(
            onTap: () => setState(() => _showPreview = !_showPreview),
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    FLucideIcons.triangleAlert,
                    size: 14,
                    color: color,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.pendingReplace.bannerMessage,
                    style: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      color: color,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Tooltip(
                  message: _showPreview ? '收起预览' : '预览前 3 行',
                  child: Icon(
                    _showPreview
                        ? FLucideIcons.chevronUp
                        : FLucideIcons.chevronDown,
                    size: 14,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
          if (_showPreview) ...<Widget>[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: tokens.bgCanvas.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                border: Border.all(color: tokens.semanticWarningBorder),
              ),
              child: Text(
                _previewExcerpt(widget.pendingReplace.reply.normalizedMarkdown),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: type.quoteBody.copyWith(
                  fontSize: 12,
                  color: tokens.inkSecondary,
                  height: 1.45,
                ),
              ),
            ),
          ],
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.end,
            children: <Widget>[
              EditorialButton(
                key: const Key('external_reply_ignore_button'),
                label: '忽略',
                compact: true,
                variant: EditorialButtonVariant.ghost,
                onPressed: widget.onDismiss,
              ),
              EditorialButton(
                key: const Key('external_reply_replace_button'),
                label: '替换归档',
                icon: FLucideIcons.check,
                compact: true,
                variant: EditorialButtonVariant.ai,
                onPressed: widget.onReplace,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
