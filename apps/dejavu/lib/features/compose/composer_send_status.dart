import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:material_ui/material_ui.dart';

enum ComposerSendStage {
  /// Reading the form (tokens and upload permission).
  preparing,
  uploading,

  /// Post body handed to the network; no answer yet.
  posting,

  /// No usable answer. Looking for the post on the forum.
  checking,
  deleting,
}

/// What the composer footer shows while a submission runs.
@immutable
final class ComposerSendState {
  const ComposerSendState(
    this.stage, {
    this.image = 1,
    this.imageCount = 1,
    this.imageSent = false,
    this.progress,
    this.editing = false,
  });

  final ComposerSendStage stage;

  /// One-based index of the image being uploaded.
  final int image;
  final int imageCount;

  /// The current image has left the device but is not acknowledged yet.
  final bool imageSent;

  /// Share of all image bytes sent, only while uploading.
  final double? progress;
  final bool editing;

  /// [idleSeconds] counts from the last visible change.
  String label(int idleSeconds, {bool compact = false}) {
    final waited = '$idleSeconds 秒';
    switch (stage) {
      case ComposerSendStage.preparing:
        return compact ? '准备中…' : '正在准备发送…';
      case ComposerSendStage.uploading:
        final which = imageCount > 1 ? ' $image/$imageCount' : '';
        if (imageSent) {
          final suffix = idleSeconds < 3 ? '' : ' · $waited';
          return compact ? '等论坛处理$suffix' : '图片$which 已传完，等论坛处理$suffix';
        }
        if (idleSeconds >= 5) {
          return compact
              ? '图片$which · 已等 $waited'
              : '图片$which · 没有进展，已等 $waited';
        }
        return '${compact ? '上传' : '上传图片'}$which · '
            '${((progress ?? 0) * 100).floor()}%';
      case ComposerSendStage.posting:
        if (idleSeconds < 3) return editing ? '正在保存修改…' : '正在提交正文…';
        if (compact) return '等待确认 · $waited';
        return idleSeconds < 10 ? '等待论坛确认 · $waited' : '论坛响应慢，仍在等 · $waited';
      case ComposerSendStage.checking:
        final suffix = idleSeconds < 3 ? '…' : ' · $waited';
        return '${compact ? '核对中' : '正在核对是否已经发出'}$suffix';
      case ComposerSendStage.deleting:
        return '正在删除…';
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ComposerSendState &&
      other.stage == stage &&
      other.image == image &&
      other.imageCount == imageCount &&
      other.imageSent == imageSent &&
      other.progress == progress &&
      other.editing == editing;

  @override
  int get hashCode =>
      Object.hash(stage, image, imageCount, imageSent, progress, editing);
}

/// Replaces the draft status in the footer while a submission runs.
class ComposerSendStatus extends StatefulWidget {
  const ComposerSendStatus({
    required this.state,
    super.key,
    this.compact = false,
  });

  final ComposerSendState state;
  final bool compact;

  @override
  State<ComposerSendStatus> createState() => _ComposerSendStatusState();
}

class _ComposerSendStatusState extends State<ComposerSendStatus> {
  late Timer _timer;
  int _idleSeconds = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(ComposerSendStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state == widget.state) return;
    _timer.cancel();
    _idleSeconds = 0;
    _start();
  }

  void _start() {
    _timer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() => _idleSeconds++),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Row(
      children: <Widget>[
        SizedBox(
          width: 11,
          height: 11,
          child: CircularProgressIndicator(
            strokeWidth: 1.6,
            // A still arc when the system asks for reduced motion.
            value: reduce ? .3 : null,
            color: tokens.accentPrimary,
            backgroundColor: tokens.borderSubtle,
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          // Announce each stage once, not every second.
          child: Semantics(
            liveRegion: true,
            label: ComposerSendState(
              widget.state.stage,
              image: widget.state.image,
              imageCount: widget.state.imageCount,
              editing: widget.state.editing,
            ).label(0),
            excludeSemantics: true,
            child: Text(
              widget.state.label(_idleSeconds, compact: widget.compact),
              key: const Key('composer_send_status_text'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.uiLabel.copyWith(
                fontSize: 12,
                color: tokens.inkPrimary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
