import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forum_store/forum_store.dart' show SemanticKind;
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/semantic_service.dart';
import 'ocr_status_badge.dart';
import 'semantic_enable_sheet.dart';
import 'semantic_status.dart';

/// Detail page for semantic search below 端侧智能.
class SemanticSettingsPanel extends ConsumerWidget {
  const SemanticSettingsPanel({super.key});

  static const _contents = [
    (SemanticKind.post, '帖子正文'),
    (SemanticKind.note, '划线、笔记与批注'),
    (SemanticKind.favorite, '收藏标题'),
    (SemanticKind.ai, 'AI 摘要与日报'),
    (SemanticKind.image, '图片识字'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(semanticServiceProvider);
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        if (!service.ready) {
          return const EditorialAiHairline(
            phase: EditorialAiProgressPhase.tooling,
          );
        }
        final type = DejavuTypography.of(context);
        final tokens = DejavuThemeTokens.of(context);
        final muted = type.uiLabel.copyWith(
          fontSize: 11.5,
          height: 1.6,
          color: tokens.inkMuted,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(service: service),
            if (_working(service)) ...[
              const SizedBox(height: 10),
              _ProgressCard(service: service),
            ],
            if (service.error case final message?) ...[
              const SizedBox(height: 8),
              Text(
                message,
                style: type.uiLabel.copyWith(color: tokens.semanticDanger),
              ),
            ],
            const SizedBox(height: 20),
            Text('收录内容', style: type.microCaps),
            const SizedBox(height: 8),
            _Rows([
              for (final (kind, label) in _contents)
                (label, _count(service, kind)),
            ]),
            const SizedBox(height: 8),
            Text('少于 8 个字的回帖不收录，精确搜索仍能找到。', style: muted),
            const SizedBox(height: 20),
            Text('整理时机', style: type.microCaps),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: EditorialSegmentedControl<bool>(
                  key: const Key('semantic_timing'),
                  compact: true,
                  activeColor: tokens.accentAi,
                  segments: const [
                    EditorialSegment(value: false, label: '空闲时'),
                    EditorialSegment(value: true, label: '仅充电时'),
                  ],
                  selected: service.onlyCharging,
                  onChanged: (value) =>
                      unawaited(service.setOnlyCharging(value)),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text('占用空间', style: type.microCaps),
            const SizedBox(height: 8),
            _Rows([
              (
                '模型 bge-small-zh-v1.5',
                service.installed ? formatMiB(service.modelBytes) : '未下载',
              ),
              ('索引', service.statsKnown ? formatMiB(service.indexBytes) : '—'),
            ]),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                EditorialButton(
                  key: const Key('semantic_rebuild'),
                  label: '重建索引',
                  icon: FLucideIcons.refreshCw,
                  compact: true,
                  variant: EditorialButtonVariant.subtle,
                  onPressed: service.enabled && !service.downloading
                      ? () => unawaited(service.rebuild())
                      : null,
                ),
                EditorialButton(
                  key: const Key('semantic_remove'),
                  label: '移除模型与索引',
                  icon: FLucideIcons.trash2,
                  compact: true,
                  variant: EditorialButtonVariant.subtle,
                  onPressed: service.installed && !service.downloading
                      ? () => unawaited(_remove(context, service))
                      : null,
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  static bool _working(SemanticService service) => switch (service.phase) {
    SemanticPhase.off || SemanticPhase.ready => false,
    _ => true,
  };

  static String _count(SemanticService service, SemanticKind kind) =>
      service.statsKnown ? formatCount(service.counts[kind] ?? 0) : '—';

  static Future<void> _remove(
    BuildContext context,
    SemanticService service,
  ) async {
    final confirmed = await showEditorialAdaptiveSheet<bool>(
      context: context,
      builder: (dialog, isDialog) => EditorialSheetContainer(
        isDialog: isDialog,
        title: '移除模型与索引？',
        subtitle: '语义搜索会关闭。帖子、笔记和批注不受影响，再次启用需要重新下载和整理。',
        child: Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            EditorialButton(
              label: '取消',
              variant: EditorialButtonVariant.ghost,
              onPressed: () => Navigator.pop(dialog),
            ),
            EditorialButton(
              key: const Key('semantic_confirm_remove'),
              label: '移除',
              onPressed: () => Navigator.pop(dialog, true),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) await service.remove();
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.service});
  final SemanticService service;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return DejavuSurface(
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('语义搜索', style: type.sectionHeading),
                const SizedBox(height: 6),
                OcrStatusBadge(summary: semanticStatusSummary(service)),
                const SizedBox(height: 8),
                Text(
                  '在搜索页选「相似」，用自己的话找内容。只比较本机已缓存的文字，不会为此联网抓帖。',
                  style: type.uiLabel.copyWith(
                    color: tokens.inkSecondary,
                    height: 1.6,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Semantics(
            label: '启用语义搜索',
            child: EditorialSwitch(
              key: const Key('semantic_switch'),
              value: service.enabled,
              activeColor: tokens.accentAi,
              onChanged: service.downloading
                  ? null
                  : (on) => unawaited(
                      on
                          ? enableSemanticSearch(context, service)
                          : service.disable(),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.service});
  final SemanticService service;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final downloading = service.phase == SemanticPhase.downloading;
    final failed = service.phase == SemanticPhase.failed;
    final counting = !downloading && !failed && service.total == 0;
    final title = switch (service.phase) {
      SemanticPhase.downloading => '正在下载 bge-small-zh',
      SemanticPhase.paused => '已暂停整理',
      SemanticPhase.waiting => '接上电源后继续整理',
      SemanticPhase.failed => '整理中断',
      _ => '正在整理本机内容',
    };
    final detail = downloading
        ? '${(service.downloadProgress * service.modelBytes / (1024 * 1024)).toStringAsFixed(1)} / ${formatMiB(service.modelBytes)}'
        : counting
        ? (service.paused ? '继续后清点还有多少内容' : '正在清点')
        : '${formatCount(service.total - service.remaining)} / ${formatCount(service.total)} 条';
    return DejavuSurface(
      padding: const EdgeInsets.fromLTRB(16, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: type.feedTitle),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              EditorialButton(
                key: Key(
                  downloading
                      ? 'semantic_cancel'
                      : failed
                      ? 'semantic_retry'
                      : 'semantic_pause',
                ),
                label: downloading
                    ? '取消'
                    : failed
                    ? '重试'
                    : service.paused
                    ? '继续'
                    : '暂停',
                compact: true,
                variant: EditorialButtonVariant.subtle,
                onPressed: downloading
                    ? service.cancelDownload
                    : failed
                    ? service.retry
                    : () => unawaited(service.setPaused(!service.paused)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          EditorialAiHairline(
            phase: EditorialAiProgressPhase.tooling,
            determinateProgress: downloading
                ? service.downloadProgress
                : counting && !service.paused
                ? null
                : service.progress,
          ),
        ],
      ),
    );
  }
}

class _Rows extends StatelessWidget {
  const _Rows(this.rows);
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return DejavuSurface(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        children: [
          for (final (i, (label, value)) in rows.indexed) ...[
            if (i > 0) Divider(height: 1, color: tokens.borderSubtle),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Expanded(child: Text(label, style: type.uiLabel)),
                  const SizedBox(width: 12),
                  Text(
                    value,
                    style: type.metaMono.copyWith(color: tokens.inkMuted),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
