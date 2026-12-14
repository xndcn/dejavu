import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/forum_image_store.dart';
import '../gallery/image_actions.dart';
import 'image_reading_widgets.dart';
import '../gallery/image_progress.dart';

typedef ImageFloorActions = ({
  int? floor,
  VoidCallback? askAi,
  bool isBookmarked,
  bool hasNote,
  VoidCallback? toggleBookmark,
  VoidCallback? editBookmarkNote,
  VoidCallback? removeBookmark,
  VoidCallback copyText,
  VoidCallback copyLink,
  VoidCallback openBrowser,
});

typedef ReaderMediaMenuAction = ({
  String label,
  String? hint,
  IconData icon,
  Color? color,
  VoidCallback run,
});

Future<void> showPostImageMenu(
  BuildContext context, {
  required ImageFloorActions floor,
  ImageActions? ai,
  VoidCallback? showArchive,
  required ForumImageSource image,
  required ImageTransfer? transfer,
  required ForumImageInfo? info,
  required Offset? position,
  required VoidCallback onSave,
  required VoidCallback onLoad,
  required VoidCallback onGallery,
}) async {
  final tokens = DejavuThemeTokens.of(context);
  final type = DejavuTypography.of(context);
  final dimensions = info?.dimensions;
  final size = dimensions == null
      ? ''
      : ' · ${dimensions.width}×${dimensions.height}';
  final ready = transfer?.phase == ImageTransferPhase.ready;
  final loading = transfer?.pending ?? false;
  final percent = imagePercent(transfer?.fraction);
  final status = ready
      ? '原图已就绪$size'
      : loading
      ? '原图升级中${percent == null ? '' : ' · $percent'}'
      : image.thumbUrl != null
      ? '仅缩略图'
      : '原图未加载';
  final heading = Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    child: Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          floor.floor == null ? '本楼配图' : '#${floor.floor} 楼配图',
          style: type.metaMono,
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: tokens.bgSubtle,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            child: Text(
              status,
              style: type.metaMono.copyWith(
                color: ready
                    ? tokens.semanticPositive
                    : loading
                    ? tokens.accentPrimary
                    : tokens.inkSecondary,
                fontSize: 10,
              ),
            ),
          ),
        ),
      ],
    ),
  );

  ReaderMediaMenuAction action(
    String label,
    IconData icon,
    VoidCallback run, {
    String? hint,
    Color? color,
  }) => (label: label, hint: hint, icon: icon, run: run, color: color);

  final images = [
    if (ai != null) ...[
      if (ai.reading != null && showArchive != null)
        action(
          '✦ 查看 AI 读图档案',
          FLucideIcons.eye,
          showArchive,
          hint: '已入库',
          color: tokens.accentAi,
        ),
      if (ai.running)
        action('取消读图', FLucideIcons.x, ai.cancel, color: tokens.accentAi)
      else
        action(
          ai.reading == null ? '✦ AI 读图' : '↻ 重新 AI 读图',
          FLucideIcons.eye,
          ai.read,
          hint: ai.textOnly
              ? '仅文本 · 请更换主模型或测试连接'
              : ai.reading == null
              ? '标注并反哺本地检索'
              : '高清覆写',
          color: tokens.accentAi,
        ),
      action(
        '✦ 带此图追问 AI',
        FLucideIcons.sparkles,
        ai.ask,
        color: tokens.accentAi,
      ),
    ],
    action(
      '下载原图',
      FLucideIcons.download,
      onSave,
      hint: ready ? null : '等待加载后保存',
      color: tokens.accentPrimary,
    ),
    if (!ready && !loading) action('立即加载原图', FLucideIcons.image, onLoad),
    action('在画廊中查看', FLucideIcons.maximize2, onGallery),
    action(
      '复制原图链接',
      FLucideIcons.link,
      () => unawaited(Clipboard.setData(ClipboardData(text: image.fullUrl))),
    ),
    action(
      '在浏览器中打开原图',
      FLucideIcons.externalLink,
      () => openImageInBrowser(image.fullUrl),
    ),
  ];
  await showReaderMediaMenu(
    context,
    position: position,
    heading: heading,
    actions: images,
    floor: floor,
  );
}

Future<void> showReaderMediaMenu(
  BuildContext context, {
  required Offset? position,
  required Widget heading,
  required List<ReaderMediaMenuAction> actions,
  ImageFloorActions? floor,
}) async {
  final tokens = DejavuThemeTokens.of(context);
  final type = DejavuTypography.of(context);
  final floors = floor == null
      ? <ReaderMediaMenuAction>[]
      : [
          if (floor.isBookmarked) ...[
            if (floor.editBookmarkNote case final editNote?)
              (
                label: floor.hasNote ? '编辑此楼批注' : '写一句批注',
                icon: FLucideIcons.penLine,
                run: editNote,
                color: tokens.accentPrimary,
                hint: null,
              ),
            if (floor.removeBookmark case final remove?)
              (
                label: '取消收楼',
                icon: FLucideIcons.bookmarkMinus,
                run: remove,
                color: tokens.semanticDanger,
                hint: null,
              ),
          ] else if (floor.toggleBookmark case final toggle?)
            (
              label: '收楼为本机快照',
              icon: FLucideIcons.bookmark,
              run: toggle,
              color: null,
              hint: null,
            ),
          if (floor.askAi case final ask?)
            (
              label: '✦ 问 AI 解读本楼',
              icon: FLucideIcons.sparkles,
              run: ask,
              color: tokens.accentAi,
              hint: null,
            ),
          (
            label: '复制本楼纯文本',
            icon: FLucideIcons.copy,
            run: floor.copyText,
            color: null,
            hint: null,
          ),
          (
            label: '复制原楼链接',
            icon: FLucideIcons.link,
            run: floor.copyLink,
            color: null,
            hint: null,
          ),
          (
            label: '在浏览器中打开本楼',
            icon: FLucideIcons.externalLink,
            run: floor.openBrowser,
            color: null,
            hint: null,
          ),
        ];

  Widget row(ReaderMediaMenuAction action, {required bool compact}) => Padding(
    padding: EdgeInsets.symmetric(vertical: compact ? 4 : 8),
    child: Row(
      children: [
        Icon(action.icon, size: 16, color: action.color ?? tokens.inkSecondary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                action.label,
                style: type.uiLabel.copyWith(color: action.color),
              ),
              if (action.hint case final hint?)
                Text(
                  hint,
                  style: type.metaMono.copyWith(
                    color: tokens.inkSecondary,
                    fontSize: 10,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  final ReaderMediaMenuAction? choice;
  if (position != null) {
    final overlay =
        Overlay.of(context, rootOverlay: true).context.findRenderObject()!
            as RenderBox;
    final local = overlay.globalToLocal(position);
    PopupMenuItem<ReaderMediaMenuAction> item(ReaderMediaMenuAction action) =>
        PopupMenuItem(
          value: action,
          height: 32,
          child: row(action, compact: true),
        );
    choice = await showMenu<ReaderMediaMenuAction>(
      context: context,
      useRootNavigator: true,
      popUpAnimationStyle: AnimationStyle.noAnimation,
      color: tokens.bgSurface,
      surfaceTintColor: tokens.bgSurface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        side: BorderSide(color: tokens.borderSubtle),
      ),
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 320),
      position: RelativeRect.fromSize(local & const Size(1, 1), overlay.size),
      items: [
        PopupMenuItem<ReaderMediaMenuAction>(
          enabled: false,
          height: 0,
          padding: EdgeInsets.zero,
          child: heading,
        ),
        for (final entry in actions) item(entry),
        if (floors.isNotEmpty) const PopupMenuDivider(height: 9),
        for (final entry in floors) item(entry),
      ],
    );
  } else {
    choice = await showModalBottomSheet<ReaderMediaMenuAction>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: tokens.bgCanvas.withValues(alpha: 0),
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (sheet) => FractionallySizedBox(
        widthFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * .87,
          ),
          child: EditorialSheetContainer(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
            child: Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    heading,
                    for (final entry in actions)
                      InkWell(
                        onTap: () => Navigator.pop(sheet, entry),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: row(entry, compact: false),
                        ),
                      ),
                    if (floors.isNotEmpty)
                      Divider(height: 9, color: tokens.borderSubtle),
                    for (final entry in floors)
                      InkWell(
                        onTap: () => Navigator.pop(sheet, entry),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: row(entry, compact: false),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
  if (context.mounted) choice?.run();
}
