import 'dart:async';
import 'dart:math' as math;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/forum_attachment_service.dart';
import '../gallery/image_progress.dart';
import 'post_attachment_menu.dart';
import 'post_image_menu.dart';

typedef ReaderAttachmentEnvironment = ({
  ForumAttachmentService service,
  Uri referer,
  VoidCallback openThread,
});

class PostAttachmentRun extends StatelessWidget {
  const PostAttachmentRun({
    required this.blocks,
    required this.postId,
    this.environment,
    this.floor,
    super.key,
  });

  final List<FileBlock> blocks;
  final String postId;
  final ReaderAttachmentEnvironment? environment;
  final ImageFloorActions? floor;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final stacked = blocks.length > 1;

    Widget row(int index, FileBlock block) => _AttachmentRow(
      key: ValueKey((index, block.attachmentId)),
      postId: postId,
      block: block,
      environment: environment,
      floor: floor,
      stacked: stacked,
    );
    if (!stacked) {
      return _AttachmentSurface(
        key: const ValueKey('attachment-slip'),
        radius: DejavuThemeTokens.rSm,
        child: row(0, blocks.single),
      );
    }
    final sizes = blocks.map((block) => block.sizeBytes).nonNulls;
    return _AttachmentSurface(
      key: const ValueKey('attachment-stack'),
      radius: DejavuThemeTokens.rMd,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: tokens.bgSubtle,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'ATTACHMENTS · ${blocks.length} 个附件',
                    style: type.microCaps.copyWith(color: tokens.inkSecondary),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (sizes.isNotEmpty)
                  Text(
                    _bytes(sizes.fold<int>(0, (sum, bytes) => sum + bytes)),
                    style: type.metaMono.copyWith(color: tokens.inkSecondary),
                  ),
              ],
            ),
          ),
          for (final (index, block) in blocks.indexed) ...[
            Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
            row(index, block),
          ],
        ],
      ),
    );
  }
}

class _AttachmentSurface extends StatefulWidget {
  const _AttachmentSurface({
    required this.child,
    required this.radius,
    super.key,
  });
  final Widget child;
  final double radius;

  @override
  State<_AttachmentSurface> createState() => _AttachmentSurfaceState();
}

class _AttachmentSurfaceState extends State<_AttachmentSurface> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final radius = BorderRadius.circular(widget.radius);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : DejavuMotion.micro(context),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: radius,
        ),
        foregroundDecoration: BoxDecoration(
          border: Border.all(
            color: _hover ? tokens.borderStrong : tokens.borderSubtle,
          ),
          borderRadius: radius,
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            children: [
              widget.child,
              if (tokens.isDark)
                Positioned(
                  top: 0,
                  left: 1,
                  right: 1,
                  height: 1,
                  child: IgnorePointer(
                    child: ColoredBox(color: tokens.floatingTopHighlight),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AttachmentRow extends StatelessWidget {
  const _AttachmentRow({
    required this.block,
    required this.postId,
    required this.environment,
    required this.floor,
    required this.stacked,
    super.key,
  });

  final FileBlock block;
  final String postId;
  final ReaderAttachmentEnvironment? environment;
  final ImageFloorActions? floor;
  final bool stacked;

  AttachmentKey get transferKey =>
      (postId: postId, attachmentId: block.attachmentId);

  @override
  Widget build(BuildContext context) {
    final service = environment?.service;
    return service == null
        ? _buildRow(context, ForumAttachmentService.idle)
        : ValueListenableBuilder(
            valueListenable: service.watch(transferKey),
            builder: (context, state, _) => _buildRow(context, state),
          );
  }

  Widget _buildRow(BuildContext context, AttachmentTransferState state) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final desktop = DejavuMotion.isDesktopPlatform();
    final env = environment;
    final service = env?.service;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final extension = _extension(block.filename);
    final label = extension.isEmpty
        ? 'FILE'
        : extension.substring(1).toUpperCase();
    final format = label.characters.take(4).toString();
    final size = block.sizeBytes == null ? null : _bytes(block.sizeBytes!);
    final details = _join([
      if (block.downloadCount case final count?) '$count 次下载',
      if (block.uploadedAt case final uploaded?) _date(uploaded.toLocal()),
    ]);
    final status = _status(state, size, details);
    final hasSavedFile = state.saved != null;
    final statusColor = switch (state.phase) {
      AttachmentTransferPhase.idle => tokens.inkMuted,
      AttachmentTransferPhase.downloading =>
        state.committing ? tokens.inkSecondary : tokens.accentPrimary,
      AttachmentTransferPhase.saved => tokens.semanticPositive,
      AttachmentTransferPhase.failed => tokens.semanticDanger,
      AttachmentTransferPhase.restricted => tokens.semanticWarning,
    };

    Future<void> open({bool directory = false, bool share = false}) async {
      final message = await service?.open(
        transferKey,
        directory: directory,
        share: share,
      );
      if (message != null) {
        showAttachmentFeedback(messenger, tokens, message: message);
      }
    }

    Future<void> download() async {
      if (env == null) return;
      final saved = await env.service.download(
        transferKey,
        block,
        referer: env.referer,
      );
      if (saved != null) {
        showAttachmentFeedback(
          messenger,
          tokens,
          saved: saved,
          onOpen: () => unawaited(open()),
        );
      }
    }

    final (actionLabel, icon, ink, run) = switch (state.phase) {
      AttachmentTransferPhase.idle => (
        '下载',
        FLucideIcons.download,
        tokens.accentPrimary,
        env == null ? null : () => unawaited(download()),
      ),
      AttachmentTransferPhase.downloading => (
        state.committing ? '保存' : '取消',
        state.committing ? FLucideIcons.download : FLucideIcons.x,
        tokens.inkSecondary,
        state.committing ? null : () => service!.cancel(transferKey),
      ),
      AttachmentTransferPhase.saved ||
      AttachmentTransferPhase.failed ||
      AttachmentTransferPhase.restricted when hasSavedFile => (
        '打开',
        FLucideIcons.externalLink,
        tokens.semanticPositive,
        () => unawaited(open()),
      ),
      AttachmentTransferPhase.saved => (
        '打开',
        FLucideIcons.externalLink,
        tokens.semanticPositive,
        null,
      ),
      AttachmentTransferPhase.failed => (
        '重试',
        FLucideIcons.rotateCcw,
        tokens.semanticDanger,
        () => unawaited(download()),
      ),
      AttachmentTransferPhase.restricted => (
        '原帖',
        FLucideIcons.externalLink,
        tokens.semanticWarning,
        env?.openThread,
      ),
    };
    final idle = state.phase == AttachmentTransferPhase.idle;
    final ready = state.phase == AttachmentTransferPhase.saved;
    final loading = state.phase == AttachmentTransferPhase.downloading;
    final failed = state.phase == AttachmentTransferPhase.failed;

    void menu(Offset? position) => unawaited(
      showPostAttachmentMenu(
        context,
        position: desktop ? position ?? _actionPosition(context) : null,
        floor: floor,
        filename: state.saved?.fileName ?? block.filename,
        metadata: '$format · ${_join([size, _menuStatus(state)])}',
        sourceDetails: details,
        state: state,
        link: service?.downloadUri(block),
        download: env == null ? null : () => unawaited(download()),
        open: () => unawaited(open()),
        openDirectory: () => unawaited(open(directory: true)),
        share: () => unawaited(open(share: true)),
        openPost: env?.openThread,
      ),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: desktop
          ? (details) => menu(details.globalPosition)
          : null,
      onLongPress: desktop ? null : () => menu(null),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scaler = MediaQuery.textScalerOf(context);
          final labelWidth = scaler.scale(type.uiLabel.fontSize!);
          final statusIconSize = math.min(
            11.0,
            scaler.scale(type.metaMono.fontSize!),
          );
          final compact = constraints.maxWidth < 264 + (labelWidth - 13) * 5;
          final target = desktop ? 30.0 : 44.0;
          final mainWidth = compact
              ? target
              : math.max(target, labelWidth * 2 + 38);
          return Stack(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                child: Row(
                  children: [
                    _FormatStamp(
                      format: format,
                      extension: extension.toLowerCase(),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _AttachmentName(
                            block.filename,
                            extension: extension,
                            tooltip: desktop,
                          ),
                          Row(
                            children: [
                              if (ready) ...[
                                Icon(
                                  FLucideIcons.check,
                                  size: statusIconSize,
                                  color: tokens.semanticPositive,
                                ),
                                const SizedBox(width: 3),
                              ],
                              Expanded(
                                child: Text(
                                  status,
                                  strutStyle: StrutStyle.fromTextStyle(
                                    type.metaMono,
                                    forceStrutHeight: true,
                                  ),
                                  style: type.metaMono.copyWith(
                                    color: adaptForumColor(
                                      statusColor,
                                      tokens.bgSurface,
                                    ),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          if (block.description case final description?)
                            Text(
                              description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: type.uiLabel.copyWith(
                                color: tokens.inkSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (env != null) ...[
                      const SizedBox(width: 4),
                      SizedBox(
                        width: mainWidth + target,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            _AttachmentButton(
                              label: actionLabel,
                              icon: icon,
                              ink: ink,
                              onTap: run,
                              height: target,
                              width: mainWidth,
                              iconOnly: compact,
                              fill: idle ? tokens.accentPrimarySoft : null,
                              outlined: idle,
                            ),
                            if (hasSavedFile || (!desktop && compact))
                              Builder(
                                builder: (buttonContext) => _AttachmentButton(
                                  label: '更多附件操作',
                                  icon: FLucideIcons.ellipsis,
                                  ink: tokens.inkSecondary,
                                  height: target,
                                  width: target,
                                  iconOnly: true,
                                  onTap: () =>
                                      menu(_actionPosition(buttonContext)),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (loading || failed)
                Positioned(
                  bottom: 0,
                  left: stacked ? 1 : 0,
                  right: stacked ? 1 : 0,
                  height: 2,
                  child: failed
                      ? ColoredBox(color: tokens.semanticDanger)
                      : ImageProgress(fraction: state.fraction),
                ),
            ],
          );
        },
      ),
    );
  }

  String _status(AttachmentTransferState state, String? size, String details) {
    return switch (state.phase) {
      AttachmentTransferPhase.idle => _join([
        size,
        if (details.isNotEmpty) details,
      ], fallback: '附件'),
      AttachmentTransferPhase.downloading =>
        state.committing
            ? '正在保存…'
            : state.totalBytes == null || state.totalBytes! <= 0
            ? '${_bytes(state.receivedBytes)} · 下载中'
            : '${imagePercent(state.fraction)} · ${_bytes(state.receivedBytes)} / ${_bytes(state.totalBytes!)}',
      AttachmentTransferPhase.saved => _join([
        '已保存',
        _bytes(state.receivedBytes),
      ]),
      AttachmentTransferPhase.failed => _join([
        state.errorMessage ?? '下载失败',
        size,
      ]),
      AttachmentTransferPhase.restricted => state.restrictedMessage ?? '下载受限',
    };
  }
}

class _AttachmentButton extends StatelessWidget {
  const _AttachmentButton({
    required this.label,
    required this.icon,
    required this.ink,
    required this.onTap,
    required this.height,
    required this.width,
    required this.iconOnly,
    this.outlined = false,
    this.fill,
  });

  final String label;
  final IconData icon;
  final Color ink;
  final VoidCallback? onTap;
  final double height, width;
  final bool iconOnly, outlined;
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final color = adaptForumColor(
      ink,
      fill == null
          ? tokens.bgSurface
          : Color.alphaBlend(fill!, tokens.bgSurface),
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      side: outlined ? BorderSide(color: ink) : BorderSide.none,
    );
    return SizedBox(
      width: width,
      height: height,
      child: Material(
        color: fill ?? const Color(0x00000000),
        shape: shape,
        child: Tooltip(
          message: iconOnly ? label : '',
          child: InkWell(
            customBorder: shape,
            onTap: onTap,
            child: Center(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 14, color: color),
                  if (!iconOnly) ...[
                    const SizedBox(width: 4),
                    Text(label, style: type.uiLabel.copyWith(color: color)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FormatStamp extends StatelessWidget {
  const _FormatStamp({required this.format, required this.extension});
  final String format, extension;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final (icon, ink, background) = switch (extension) {
      '.zip' || '.rar' || '.7z' || '.tar' || '.gz' => (
        FLucideIcons.fileArchive,
        tokens.semanticWarning,
        Color.alphaBlend(
          tokens.semanticWarning.withValues(alpha: .10),
          tokens.bgSurface,
        ),
      ),
      '.js' ||
      '.ts' ||
      '.py' ||
      '.sh' ||
      '.bat' ||
      '.json' ||
      '.xml' ||
      '.yaml' => (FLucideIcons.fileCode, tokens.inkSecondary, tokens.bgSubtle),
      '.txt' ||
      '.log' ||
      '.md' => (FLucideIcons.fileText, tokens.inkSecondary, tokens.bgSubtle),
      '.bin' || '.hex' || '.img' => (
        FLucideIcons.cpu,
        tokens.accentPrimary,
        Color.alphaBlend(tokens.accentPrimarySoft, tokens.bgSurface),
      ),
      '.apk' || '.exe' || '.dmg' || '.deb' => (
        FLucideIcons.package,
        tokens.accentPrimary,
        Color.alphaBlend(tokens.accentPrimarySoft, tokens.bgSurface),
      ),
      '.pdf' ||
      '.doc' ||
      '.docx' ||
      '.ppt' ||
      '.epub' => (FLucideIcons.fileText, tokens.inkPrimary, tokens.bgSubtle),
      '.xls' || '.xlsx' => (
        FLucideIcons.fileSpreadsheet,
        tokens.inkPrimary,
        tokens.bgSubtle,
      ),
      '.mp3' ||
      '.flac' ||
      '.wav' ||
      '.m4a' => (FLucideIcons.fileAudio, tokens.inkSecondary, tokens.bgSubtle),
      '.mp4' ||
      '.mkv' => (FLucideIcons.fileVideo, tokens.inkSecondary, tokens.bgSubtle),
      _ => (FLucideIcons.file, tokens.inkSecondary, tokens.bgSubtle),
    };
    final color = adaptForumColor(ink, background);
    return ExcludeSemantics(
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(height: 2),
            SizedBox(
              width: 34,
              height: 13,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  format,
                  style: type.metaMono.copyWith(
                    fontSize: 9,
                    height: 1,
                    color: color,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AttachmentName extends StatelessWidget {
  const _AttachmentName(
    this.name, {
    required this.extension,
    required this.tooltip,
  });
  final String name, extension;
  final bool tooltip;

  @override
  Widget build(BuildContext context) {
    final style = DejavuTypography.of(context).uiLabel.copyWith(
      fontWeight: FontWeight.w600,
      color: DejavuThemeTokens.of(context).inkPrimary,
    );
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final child = LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          textDirection: direction,
          textScaler: scaler,
          maxLines: 1,
        );
        bool fits(String text) {
          painter.text = TextSpan(text: text, style: style);
          painter.layout();
          return painter.width <= constraints.maxWidth;
        }

        String visible = name;
        if (extension.isNotEmpty && !fits(name) && fits('…$extension')) {
          final stem = name
              .substring(0, name.length - extension.length)
              .characters;
          var low = 0;
          var high = stem.length;
          while (low < high) {
            final count = (low + high + 1) ~/ 2;
            final left = count ~/ 2;
            final candidate =
                '${stem.take(left)}…${stem.takeLast(count - left)}$extension';
            if (fits(candidate)) {
              low = count;
            } else {
              high = count - 1;
            }
          }
          visible =
              '${stem.take(low ~/ 2)}…${stem.takeLast(low - low ~/ 2)}$extension';
        }
        painter.dispose();
        return Text(
          visible,
          semanticsLabel: name,
          style: style,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
    return tooltip ? Tooltip(message: name, child: child) : child;
  }
}

Offset _actionPosition(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(box.size.bottomRight(Offset.zero));
}

String _extension(String name) {
  final dot = name.lastIndexOf('.');
  return dot <= 0 || dot == name.length - 1 ? '' : name.substring(dot);
}

String _bytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final unit = bytes >= 1024 * 1024 * 1024
      ? (1024 * 1024 * 1024, 'GB')
      : bytes >= 1024 * 1024
      ? (1024 * 1024, 'MB')
      : (1024, 'KB');
  final number = (bytes / unit.$1)
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'\.?0+$'), '');
  return '$number ${unit.$2}';
}

String _join(List<String?> parts, {String fallback = ''}) {
  final text = parts.nonNulls.join(' · ');
  return text.isEmpty ? fallback : text;
}

String _date(DateTime date) {
  String pad(int value) => value.toString().padLeft(2, '0');
  return '${pad(date.month)}-${pad(date.day)} ${pad(date.hour)}:${pad(date.minute)}';
}

String _menuStatus(AttachmentTransferState state) => switch (state.phase) {
  AttachmentTransferPhase.idle => '未下载',
  AttachmentTransferPhase.downloading => '下载中',
  AttachmentTransferPhase.saved => '已保存',
  AttachmentTransferPhase.failed => state.errorMessage ?? '下载失败',
  AttachmentTransferPhase.restricted => state.restrictedMessage ?? '下载受限',
};
