import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/build_info.dart';
import '../../core/debug/debug_hub.dart';

/// Optional callback invoked when the user taps "完整反馈" inside an
/// [EditorialErrorRecoveryCard].
typedef EditorialErrorFeedbackOpener =
    void Function(BuildContext context, DiagnosticErrorRecord? record);

/// Dynamic host hook populated by `DejavuApp` so the global
/// [ErrorWidget.builder] installed in `main()` can open Variant B quick
/// feedback and thread URLs without mutating `ErrorWidget.builder` inside
/// widget `initState`/`dispose` (which breaks Flutter's widget-test binding).
EditorialErrorFeedbackOpener? editorialErrorRecoveryFeedbackHost;
Uri Function(String threadId, {String? postId})?
editorialErrorRecoveryThreadUriBuilder;

/// Installs Dejavu's publication-grade global [ErrorWidget.builder] so release
/// builds never collapse into Flutter's blank grey screen.
///
/// Wrapped in an outer `try/catch` and completely independent of ancestor
/// [Theme] / [Directionality] / [Navigator] lookups so it stays safe even if
/// the fault occurs near the root of the tree.
ErrorWidgetBuilder? installEditorialErrorWidgetBuilder(
  DebugHub hub, {
  Uri Function(String threadId, {String? postId})? threadUriBuilder,
  EditorialErrorFeedbackOpener? onOpenFeedback,
}) {
  final previous = ErrorWidget.builder;
  ErrorWidget.builder = (FlutterErrorDetails details) {
    try {
      return EditorialErrorRecoveryCard(
        details: details,
        debugHub: hub,
        threadUriBuilder:
            threadUriBuilder ?? editorialErrorRecoveryThreadUriBuilder,
        onOpenFeedback: onOpenFeedback ?? editorialErrorRecoveryFeedbackHost,
      );
    } catch (_) {
      // Ultimate zero-dependency fallback if even the recovery card fails.
      return Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(
          color: DejavuThemeTokens.xuanPaper.bgCanvas,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Dejavu 渲染异常 (${AppBuildInfo.symbolTag})\n'
                '${DiagnosticText.preview(DiagnosticText.redact(hub.redactKnownSecrets(details.exceptionAsString())), maxBytes: 400)}',
                style: const TextStyle(
                  color: Color(0xFF26211C),
                  fontSize: 13,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
          ),
        ),
      );
    }
  };
  return previous;
}

/// Editorial broadsheet recovery card shown in place of a widget subtree that
/// failed during build, replacing Flutter's default release grey box.
class EditorialErrorRecoveryCard extends StatefulWidget {
  const EditorialErrorRecoveryCard({
    required this.details,
    required this.debugHub,
    super.key,
    this.threadUriBuilder,
    this.onOpenFeedback,
  });

  final FlutterErrorDetails details;
  final DebugHub debugHub;
  final Uri Function(String threadId, {String? postId})? threadUriBuilder;
  final EditorialErrorFeedbackOpener? onOpenFeedback;

  @override
  State<EditorialErrorRecoveryCard> createState() =>
      _EditorialErrorRecoveryCardState();
}

class _EditorialErrorRecoveryCardState
    extends State<EditorialErrorRecoveryCard> {
  bool _copied = false;
  Timer? _copiedReset;

  @override
  void dispose() {
    _copiedReset?.cancel();
    super.dispose();
  }

  DiagnosticErrorRecord? _latestRecord() {
    return widget.debugHub.errorRecords.firstOrNull;
  }

  String _compactReport(DiagnosticViewContext ctx) {
    final latest = _latestRecord();
    final primary =
        latest ??
        DiagnosticErrorRecord(
          id: 'ephemeral',
          timestamp: DateTime.now().toUtc(),
          source: 'flutter_build',
          summary: DiagnosticText.preview(
            widget.debugHub.redactKnownSecrets(
              widget.details.exceptionAsString(),
            ),
            maxBytes: 1024,
          ),
          buildId: AppBuildInfo.compactLabel(),
          symbolTag: AppBuildInfo.symbolTag,
          stackTrace: widget.details.stack == null
              ? null
              : DiagnosticText.preview(
                  widget.debugHub.redactKnownSecrets(
                    widget.details.stack.toString(),
                  ),
                  maxBytes: 4096,
                ),
          route: ctx.route,
          threadId: ctx.threadId,
          page: ctx.page,
          postId: ctx.postId,
          floor: ctx.floor,
        );
    return widget.debugHub.buildCompactFeedbackText(
      symptom: '页面白屏/崩溃',
      viewContext: ctx,
      primaryError: primary,
    );
  }

  Future<void> _copyReport(DiagnosticViewContext ctx) async {
    final text = _compactReport(ctx);
    await Clipboard.setData(ClipboardData(text: text));
    unawaited(HapticFeedback.lightImpact());
    if (!mounted) return;
    setState(() => _copied = true);
    _copiedReset?.cancel();
    _copiedReset = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    DejavuThemeTokens? maybeTokens;
    try {
      maybeTokens = Theme.of(context).extension<DejavuThemeTokens>();
    } catch (_) {
      maybeTokens = null;
    }
    final brightness =
        maybeTokens?.brightness ??
        MediaQuery.maybePlatformBrightnessOf(context) ??
        Brightness.light;
    final tokens =
        maybeTokens ??
        (brightness == Brightness.dark
            ? DejavuThemeTokens.xuanQi
            : DejavuThemeTokens.xuanPaper);
    final ctx = widget.debugHub.activeContext;
    final hasThread = ctx.threadId != null && ctx.threadId!.isNotEmpty;
    final canPop = Navigator.maybeOf(context)?.canPop() ?? false;
    final safeSummary = DiagnosticText.preview(
      DiagnosticText.redact(
        widget.debugHub.redactKnownSecrets(widget.details.exceptionAsString()),
      ),
      maxBytes: 360,
    );
    final locationTag = hasThread
        ? 'tid=${ctx.threadId}${ctx.page != null ? ' · P${ctx.page}' : ''}'
        : ctx.route;

    final card = Directionality(
      textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
      child: Material(
        color: tokens.bgCanvas,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: tokens.semanticDanger,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'ERRATA · RENDER RECOVERY',
                          style: TextStyle(
                            fontFamily: DejavuFonts.mono,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.9,
                            color: tokens.semanticDanger,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '这一页排版时遇到了意外',
                      style: TextStyle(
                        fontFamily: DejavuFonts.serif,
                        fontFamilyFallback: DejavuFonts.serifFallback,
                        fontSize: 21,
                        fontWeight: FontWeight.w600,
                        height: 1.32,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '应用已拦截异常并记录脱敏现场（不含 Cookie 与 API 密钥），阅读进度与本地笔记未受影响。',
                      style: TextStyle(
                        fontFamily: DejavuFonts.sans,
                        fontSize: 13,
                        height: 1.55,
                        color: tokens.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      key: const Key('editorial_error_recovery_card'),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: tokens.bgSurface,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rMd,
                        ),
                        border: Border.all(color: tokens.borderSubtle),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: <Widget>[
                              Text(
                                'FAULT FINGERPRINT',
                                style: TextStyle(
                                  fontFamily: DejavuFonts.mono,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.8,
                                  color: tokens.inkMuted,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.semanticDangerSoft,
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rXs,
                                  ),
                                  border: Border.all(
                                    color: tokens.semanticDangerBorder,
                                  ),
                                ),
                                child: Text(
                                  locationTag,
                                  style: TextStyle(
                                    fontFamily: DejavuFonts.mono,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.semanticDanger,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.bgSubtle,
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rSm,
                              ),
                              border: Border.all(color: tokens.borderSubtle),
                            ),
                            child: Text(
                              '$safeSummary\n${AppBuildInfo.compactLabel()}',
                              style: TextStyle(
                                fontFamily: DejavuFonts.mono,
                                fontSize: 11,
                                height: 1.48,
                                color: tokens.inkSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: <Widget>[
                              _RecoveryActionButton(
                                key: const Key('error_recovery_copy_btn'),
                                icon: _copied
                                    ? FLucideIcons.check
                                    : FLucideIcons.copy,
                                label: _copied ? '已复制反馈摘要' : '一键复制反馈摘要',
                                bg: tokens.accentPrimary,
                                fg: tokens.inkOnAccent,
                                onTap: () => unawaited(_copyReport(ctx)),
                              ),
                              if (widget.onOpenFeedback != null)
                                _RecoveryActionButton(
                                  key: const Key('error_recovery_feedback_btn'),
                                  icon: FLucideIcons.flag,
                                  label: '快捷反馈',
                                  bg: tokens.bgSubtle,
                                  fg: tokens.inkPrimary,
                                  border: tokens.borderSubtle,
                                  onTap: () => widget.onOpenFeedback!(
                                    context,
                                    _latestRecord(),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        if (canPop)
                          _RecoveryActionButton(
                            key: const Key('error_recovery_back_btn'),
                            icon: FLucideIcons.arrowLeft,
                            label: '返回上一页',
                            bg: tokens.bgSubtle,
                            fg: tokens.inkPrimary,
                            border: tokens.borderSubtle,
                            onTap: () => Navigator.maybeOf(context)?.maybePop(),
                          ),
                        if (hasThread)
                          _RecoveryActionButton(
                            key: const Key('error_recovery_browser_btn'),
                            icon: FLucideIcons.externalLink,
                            label: '在浏览器打开原帖',
                            bg: tokens.bgSubtle,
                            fg: tokens.inkPrimary,
                            border: tokens.borderSubtle,
                            onTap: () {
                              final uri =
                                  widget.threadUriBuilder?.call(
                                    ctx.threadId!,
                                    postId: ctx.postId,
                                  ) ??
                                  Uri.parse(
                                    'https://www.4d4y.com/forum/viewthread.php?tid=${ctx.threadId}',
                                  );
                              unawaited(
                                launchUrl(
                                  uri,
                                  mode: LaunchMode.externalApplication,
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return card;
  }
}

class _RecoveryActionButton extends StatelessWidget {
  const _RecoveryActionButton({
    required this.icon,
    required this.label,
    required this.bg,
    required this.fg,
    required this.onTap,
    this.border,
    super.key,
  });

  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;
  final Color? border;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: border == null ? null : Border.all(color: border!),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(icon, size: 14, color: fg),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: DejavuFonts.sans,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: fg,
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

/// Compact Variant B in-place fault slip shown when a single floor fails to
/// render, isolating the failure so all sibling floors remain readable.
class FloorRenderFaultSlip extends StatefulWidget {
  const FloorRenderFaultSlip({
    required this.post,
    required this.error,
    required this.onCopyDiagnostic,
    required this.onOpenFeedback,
    required this.onOpenInBrowser,
    super.key,
  });

  final Post post;
  final Object error;
  final VoidCallback onCopyDiagnostic;
  final ValueChanged<Rect?> onOpenFeedback;
  final VoidCallback onOpenInBrowser;

  @override
  State<FloorRenderFaultSlip> createState() => _FloorRenderFaultSlipState();
}

class _FloorRenderFaultSlipState extends State<FloorRenderFaultSlip> {
  bool _copied = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final floorTag = widget.post.floor != null
        ? '第 #${widget.post.floor} 楼'
        : '本楼';
    final safeErr = DiagnosticText.preview(
      DiagnosticText.redact(widget.error.toString()),
      maxBytes: 120,
    );

    return ClipRRect(
      key: ValueKey<String>('floor_render_fault_${widget.post.id}'),
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          border: Border.all(color: tokens.borderSubtle),
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(11, 9, 10, 9),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: tokens.semanticDanger, width: 2.5),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    '$floorTag正文渲染异常',
                    style: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.semanticDanger,
                    ),
                  ),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      EditorialButton(
                        key: ValueKey<String>(
                          'floor_fault_copy_${widget.post.id}',
                        ),
                        label: _copied ? '已复制' : '复制诊断',
                        icon: _copied ? FLucideIcons.check : FLucideIcons.copy,
                        compact: true,
                        variant: EditorialButtonVariant.subtle,
                        onPressed: () {
                          widget.onCopyDiagnostic();
                          setState(() => _copied = true);
                          _timer?.cancel();
                          _timer = Timer(const Duration(seconds: 2), () {
                            if (mounted) setState(() => _copied = false);
                          });
                        },
                      ),
                      Builder(
                        builder: (btnCtx) => EditorialButton(
                          key: ValueKey<String>(
                            'floor_fault_feedback_${widget.post.id}',
                          ),
                          label: '反馈',
                          icon: FLucideIcons.flag,
                          compact: true,
                          variant: EditorialButtonVariant.ghost,
                          onPressed: () => widget.onOpenFeedback(
                            editorialAnchorRectFromContext(btnCtx),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '在浏览器查看本楼',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints.tightFor(
                          width: 30,
                          height: 30,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: widget.onOpenInBrowser,
                        icon: Icon(
                          FLucideIcons.externalLink,
                          size: 14,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '$safeErr · pid=${widget.post.id} · 已局部隔离，其余楼层不受影响',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: tokens.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Safely builds a floor's body subtree so a synchronous build error inside one
/// post (e.g. an unexpected IR edge case) degrades only that floor into
/// [FloorRenderFaultSlip] instead of blanking the entire thread reader.
class SafeFloorBodyBoundary extends StatelessWidget {
  const SafeFloorBodyBoundary({
    required this.post,
    required this.buildBody,
    required this.onError,
    required this.onCopyDiagnostic,
    required this.onOpenFeedback,
    required this.onOpenInBrowser,
    super.key,
  });

  final Post post;
  final Widget Function(BuildContext context) buildBody;
  final void Function(Object error, StackTrace stack) onError;
  final VoidCallback onCopyDiagnostic;
  final ValueChanged<Rect?> onOpenFeedback;
  final VoidCallback onOpenInBrowser;

  @override
  Widget build(BuildContext context) {
    try {
      return buildBody(context);
    } catch (error, stack) {
      onError(error, stack);
      return FloorRenderFaultSlip(
        post: post,
        error: error,
        onCopyDiagnostic: onCopyDiagnostic,
        onOpenFeedback: onOpenFeedback,
        onOpenInBrowser: onOpenInBrowser,
      );
    }
  }
}
