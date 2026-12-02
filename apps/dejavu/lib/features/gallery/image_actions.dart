import 'dart:async';
import 'dart:math' as math;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/image_save_service.dart';

void showImageSaveFeedback(
  ScaffoldMessengerState? messenger,
  ImageSaveResult result,
  DejavuThemeTokens tokens,
) {
  if (messenger == null ||
      !messenger.mounted ||
      result == ImageSaveFailure.cancelled) {
    return;
  }
  final saved = result is ImageSaved ? result : null;
  final fileName = saved?.fileName;
  final width = MediaQuery.maybeSizeOf(messenger.context)?.width;
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      width: width == null ? null : math.min(480.0, width - 24),
      backgroundColor: tokens.bgSurface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: tokens.borderSubtle),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      ),
      duration: Duration(seconds: saved == null ? 3 : 5),
      persist: false,
      action: saved == null
          ? null
          : SnackBarAction(
              label: '复制路径',
              textColor: tokens.accentPrimary,
              onPressed: () =>
                  unawaited(Clipboard.setData(ClipboardData(text: saved.path))),
            ),
      content: Builder(
        builder: (context) {
          final type = DejavuTypography.of(context);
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
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (fileName != null)
                      Text(
                        fileName,
                        semanticsLabel: '已保存原图，$fileName',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: type.metaMono.copyWith(
                          color: tokens.inkPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    else
                      Text(
                        switch (result) {
                          ImageSaved() => '已保存原图',
                          ImageSaveFailure.permissionDenied => '相册访问权限不足',
                          ImageSaveFailure.failed => '原图保存失败，请重试',
                          ImageSaveFailure.cancelled => '',
                        },
                        style: type.uiLabel.copyWith(color: tokens.inkPrimary),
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

void openImageInBrowser(String url) {
  final uri = Uri.tryParse(url);
  if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
    unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
  }
}
