import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/semantic_service.dart';
import 'semantic_status.dart';

/// Turns semantic search on, asking first only when a download is needed.
Future<void> enableSemanticSearch(
  BuildContext context,
  SemanticService service,
) async {
  await service.initialized;
  if (!context.mounted) return;
  if (!service.installed) {
    final confirmed = await showEditorialAdaptiveSheet<bool>(
      context: context,
      builder: (dialog, isDialog) => EditorialSheetContainer(
        isDialog: isDialog,
        title: '启用语义搜索',
        subtitle:
            '需要下载 ${formatMiB(service.modelBytes)} 的中文模型。之后会在空闲时整理本机已缓存的帖子、笔记和批注，内容不会上传。',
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
              key: const Key('semantic_confirm_enable'),
              label: '下载并启用',
              icon: FLucideIcons.download,
              variant: EditorialButtonVariant.ai,
              onPressed: () => Navigator.pop(dialog, true),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
  }
  unawaited(service.enable());
}
