import 'dart:async';
import 'dart:math' as math;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/forum_attachment_service.dart';
import 'post_image_menu.dart';

Future<void> showPostAttachmentMenu(
  BuildContext context, {
  required Offset? position,
  required ImageFloorActions? floor,
  required String filename,
  required String metadata,
  required String sourceDetails,
  required AttachmentTransferState state,
  required Uri? link,
  required VoidCallback? download,
  required VoidCallback open,
  required VoidCallback openDirectory,
  required VoidCallback share,
  required VoidCallback? openPost,
}) {
  final tokens = DejavuThemeTokens.of(context);
  final type = DejavuTypography.of(context);
  final desktop = position != null;
  ReaderMediaMenuAction action(String label, IconData icon, VoidCallback run) =>
      (label: label, icon: icon, run: run, color: null, hint: null);
  final hasSavedFile = state.saved != null;
  return showReaderMediaMenu(
    context,
    position: position,
    floor: floor,
    heading: Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            floor?.floor == null ? '本楼附件' : '#${floor!.floor} 楼附件',
            style: type.microCaps.copyWith(color: tokens.inkSecondary),
          ),
          Text(
            filename,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: type.uiLabel.copyWith(fontWeight: FontWeight.w600),
          ),
          Text(
            metadata,
            style: type.metaMono.copyWith(color: tokens.inkSecondary),
          ),
          if (sourceDetails.isNotEmpty)
            Text(
              sourceDetails,
              style: type.metaMono.copyWith(color: tokens.inkSecondary),
            ),
        ],
      ),
    ),
    actions: [
      if (download != null &&
          state.phase != AttachmentTransferPhase.downloading)
        action(hasSavedFile ? '重新下载' : '下载', FLucideIcons.download, download),
      if (hasSavedFile)
        action(desktop ? '打开文件' : '用其他应用打开', FLucideIcons.externalLink, open),
      if (hasSavedFile && desktop)
        action('打开所在目录', FLucideIcons.folderOpen, openDirectory),
      if (hasSavedFile && !desktop) action('分享文件', FLucideIcons.share2, share),
      action('复制文件名', FLucideIcons.copy, () => _copy(filename)),
      if (link != null)
        action('复制附件链接', FLucideIcons.link, () => _copy(link.toString())),
      if (openPost != null)
        action('在浏览器中打开原帖', FLucideIcons.externalLink, openPost),
    ],
  );
}

void _copy(String text) =>
    unawaited(Clipboard.setData(ClipboardData(text: text)));

void showAttachmentFeedback(
  ScaffoldMessengerState? messenger,
  DejavuThemeTokens tokens, {
  SavedAttachment? saved,
  String? message,
  VoidCallback? onOpen,
}) {
  if (messenger == null || !messenger.mounted) return;
  final width = MediaQuery.maybeSizeOf(messenger.context)?.width;
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      width: width == null ? null : math.min(480, width - 24),
      backgroundColor: tokens.bgSurface,
      elevation: 0,
      persist: false,
      duration: Duration(seconds: saved == null ? 3 : 5),
      shape: RoundedRectangleBorder(
        side: BorderSide(color: tokens.borderSubtle),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      ),
      content: Builder(
        builder: (context) {
          final type = DejavuTypography.of(context);
          final actionStyle = type.uiLabel.copyWith(
            color: adaptForumColor(tokens.accentPrimary, tokens.bgSurface),
          );
          Widget action(String label, VoidCallback? run) => InkWell(
            onTap: run,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Text(label, style: actionStyle),
            ),
          );
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                saved == null ? FLucideIcons.info : FLucideIcons.circleCheck,
                size: 16,
                color: saved == null
                    ? tokens.semanticWarning
                    : tokens.semanticPositive,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      saved?.fileName ?? message ?? '',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      semanticsLabel: saved == null
                          ? null
                          : '已保存附件，${saved.fileName}',
                      style: (saved == null ? type.uiLabel : type.metaMono)
                          .copyWith(
                            color: tokens.inkPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    if (saved != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        saved.directory,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: type.metaMono.copyWith(
                          color: tokens.inkSecondary,
                        ),
                      ),
                      Wrap(
                        spacing: 6,
                        children: [
                          action('打开', onOpen),
                          action('复制路径', () => _copy(saved.path)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
