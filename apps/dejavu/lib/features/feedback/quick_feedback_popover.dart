import 'dart:async';
import 'dart:io';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/build_info.dart';
import '../../core/debug/content_ir_skeleton.dart';
import '../../core/debug/debug_hub.dart';
import '../../core/providers.dart';
import '../debug/debug_overview_tab.dart';

/// Contextual payload passed into [showEditorialQuickFeedback] so Variant B
/// ("极净锚定浮卡") pre-populates exact thread/floor/IR/error metadata with
/// zero manual typing required.
final class FeedbackLaunchContext {
  const FeedbackLaunchContext({
    this.initialSymptom,
    this.viewContext,
    this.focusPost,
    this.loadedPosts = const <Post>[],
    this.primaryError,
    this.fromColdStartRecovery = false,
  });

  final String? initialSymptom;
  final DiagnosticViewContext? viewContext;
  final Post? focusPost;
  final List<Post> loadedPosts;
  final DiagnosticErrorRecord? primaryError;
  final bool fromColdStartRecovery;
}

/// Active-popover coordinator for Variant B quick feedback so global `Esc`
/// dismisses the anchored desktop popover first and single-key shortcuts stay
/// silent while the popover is open.
abstract final class QuickFeedbackManager {
  static VoidCallback? _activeDismiss;

  static bool get hasActivePopover => _activeDismiss != null;

  static bool dismissActivePopover() {
    final dismiss = _activeDismiss;
    if (dismiss == null) return false;
    _activeDismiss = null;
    dismiss();
    return true;
  }
}

/// Variant B ("极净锚定浮卡 · Inline Studio") contextual feedback presenter.
///
/// - **Desktop / Medium+ (`>= mediumBreakpoint`)**: transparent-barrier `344px`
///   anchored popover matching `Aa` typography studio optics (or centered card
///   if no anchor rect is available, e.g. from Command Palette).
/// - **Mobile / Compact (`< mediumBreakpoint`)**: ultra-light low-scrim bottom
///   sheet keeping most of the reading canvas visible.
Future<void> showEditorialQuickFeedback(
  BuildContext context, {
  FeedbackLaunchContext launch = const FeedbackLaunchContext(),
  Rect? anchorRect,
}) {
  final profile = DejavuLayoutProfile.of(context);
  final isWide =
      profile.usesMasterDetail && !profile.prefersFullscreenCompactModals;
  if (isWide) {
    if (anchorRect != null) {
      QuickFeedbackManager.dismissActivePopover();
      return showEditorialAnchoredPopover<void>(
        context: context,
        anchorRect: anchorRect,
        width: 344,
        margin: 12,
        gap: 7,
        align: EditorialPopoverHorizontalAlign.right,
        barrierLabel: '关闭快捷反馈浮卡',
        surfaceKey: const Key('feedback_desktop_popover'),
        padding: const EdgeInsets.all(13),
        builder: (dialogCtx, close) {
          QuickFeedbackManager._activeDismiss = close;
          final maxH = (MediaQuery.sizeOf(dialogCtx).height - 48).clamp(
            260.0,
            560.0,
          );
          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: SingleChildScrollView(
              child: _QuickFeedbackBody(
                launch: launch,
                isDesktop: true,
                onClose: close,
              ),
            ),
          );
        },
      ).whenComplete(() {
        QuickFeedbackManager._activeDismiss = null;
      });
    }
    return showEditorialAdaptiveSheet<void>(
      context: context,
      desktopMaxWidth: 392,
      builder: (dialogCtx, _) => EditorialSheetContainer(
        isDialog: true,
        padding: const EdgeInsets.all(16),
        child: _QuickFeedbackBody(
          launch: launch,
          isDesktop: true,
          onClose: () => Navigator.of(dialogCtx).pop(),
        ),
      ),
    );
  }

  final tokens = DejavuThemeTokens.of(context);
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: tokens.isDark ? 0.24 : 0.16),
    builder: (sheetCtx) => _QuickFeedbackMobileSheet(
      launch: launch,
      onClose: () => Navigator.of(sheetCtx, rootNavigator: true).pop(),
    ),
  );
}

class _QuickFeedbackMobileSheet extends StatelessWidget {
  const _QuickFeedbackMobileSheet({
    required this.launch,
    required this.onClose,
  });

  final FeedbackLaunchContext launch;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxSheetHeight = (MediaQuery.sizeOf(context).height * 0.84).clamp(
      280.0,
      720.0,
    );
    const radius = BorderRadius.vertical(
      top: Radius.circular(DejavuThemeTokens.rLg),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxSheetHeight),
        child: ClipRRect(
          key: const Key('feedback_mobile_sheet'),
          borderRadius: radius,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              borderRadius: radius,
              border: Border(
                top: BorderSide(
                  color: tokens.isDark
                      ? tokens.borderStrong
                      : tokens.borderSubtle,
                ),
              ),
            ),
            child: Stack(
              children: <Widget>[
                if (tokens.isDark)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 1,
                    child: ColoredBox(color: tokens.floatingTopHighlight),
                  ),
                SafeArea(
                  top: false,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Center(
                          child: Container(
                            width: 34,
                            height: 3.5,
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: tokens.borderStrong,
                              borderRadius: BorderRadius.circular(
                                DejavuThemeTokens.rPill,
                              ),
                            ),
                          ),
                        ),
                        _QuickFeedbackBody(
                          launch: launch,
                          isDesktop: false,
                          onClose: onClose,
                        ),
                      ],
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

class _QuickFeedbackBody extends ConsumerStatefulWidget {
  const _QuickFeedbackBody({
    required this.launch,
    required this.isDesktop,
    required this.onClose,
  });

  final FeedbackLaunchContext launch;
  final bool isDesktop;
  final VoidCallback onClose;

  @override
  ConsumerState<_QuickFeedbackBody> createState() => _QuickFeedbackBodyState();
}

class _QuickFeedbackBodyState extends ConsumerState<_QuickFeedbackBody> {
  static const List<String> _symptoms = <String>[
    '页面白屏/崩溃',
    '排版/链接异常',
    '图片/视频异常',
    'AI / 其他',
  ];

  late String _symptom;
  late bool _includeIrSkeleton;
  bool _previewOpen = false;
  bool _busyExport = false;
  String? _statusMessage;
  bool _statusIsError = false;
  final TextEditingController _noteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final hub = ref.read(appDependenciesProvider).debugHub;
    final hasError =
        widget.launch.primaryError != null || hub.errorRecords.isNotEmpty;
    _symptom =
        widget.launch.initialSymptom ?? (hasError ? '页面白屏/崩溃' : '排版/链接异常');
    _includeIrSkeleton =
        widget.launch.focusPost != null || widget.launch.loadedPosts.isNotEmpty;
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  DiagnosticViewContext _resolvedContext(DebugHub hub) {
    final base = widget.launch.viewContext ?? hub.activeContext;
    final post = widget.launch.focusPost;
    if (post == null) return base;
    return base.copyWith(postId: post.id, floor: post.floor);
  }

  String _themeLabel(DejavuThemePreference pref, bool isDark) => switch (pref) {
    DejavuThemePreference.xuanPaper => '素宣',
    DejavuThemePreference.songYan => '松烟',
    DejavuThemePreference.xuanQi => '玄漆',
    DejavuThemePreference.system => isDark ? '跟随系统(玄漆)' : '跟随系统(素宣)',
  };

  String? _irSummaryLine() {
    if (!_includeIrSkeleton) return null;
    if (widget.launch.focusPost case final post?) {
      return ContentIrSkeleton.compactSummary(post);
    }
    if (widget.launch.loadedPosts.isNotEmpty) {
      return ContentIrSkeleton.compactSummary(widget.launch.loadedPosts.first);
    }
    return null;
  }

  Map<String, Object?>? _irSkeletonJson(DiagnosticViewContext ctx) {
    if (!_includeIrSkeleton) return null;
    if (widget.launch.focusPost case final post?) {
      return <String, Object?>{
        if (ctx.threadId != null) 'threadId': ctx.threadId,
        if (ctx.page != null) 'page': ctx.page,
        'mode': 'skeleton',
        'redacted': true,
        'post': ContentIrSkeleton.forPost(post),
      };
    }
    if (widget.launch.loadedPosts.isNotEmpty && ctx.threadId != null) {
      return ContentIrSkeleton.forPosts(
        threadId: ctx.threadId!,
        page: ctx.page,
        totalPages: ctx.totalPages,
        posts: widget.launch.loadedPosts,
        focusPostId: ctx.postId,
      );
    }
    return null;
  }

  String _buildCompactText(BuildContext context) {
    final deps = ref.read(appDependenciesProvider);
    final settings = ref.read(appSettingsProvider);
    final tokens = DejavuThemeTokens.of(context);
    final size = MediaQuery.sizeOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final ctx = _resolvedContext(deps.debugHub);
    return deps.debugHub.buildCompactFeedbackText(
      symptom: _symptom,
      note: _noteCtrl.text,
      themeLabel: _themeLabel(settings.themePreference, tokens.isDark),
      bodyFontSize: settings.bodyFontSize,
      viewportSummary: '${size.width.round()}×${size.height.round()}',
      textScale: scale,
      viewContext: ctx,
      primaryError: widget.launch.primaryError,
      irSummaryLine: _irSummaryLine(),
    );
  }

  Future<void> _copyCompact() async {
    final text = _buildCompactText(context);
    await Clipboard.setData(ClipboardData(text: text));
    unawaited(HapticFeedback.lightImpact());
    if (widget.launch.fromColdStartRecovery) {
      unawaited(
        ref
            .read(appDependenciesProvider)
            .debugHub
            .acknowledgePreviousSessionCrashes(),
      );
    }
    if (!mounted) return;
    setState(() {
      _statusMessage = '已复制脱敏反馈摘要，可直接粘贴发送';
      _statusIsError = false;
    });
  }

  Future<void> _exportJson() async {
    if (_busyExport) return;
    setState(() {
      _busyExport = true;
      _statusMessage = null;
    });
    final deps = ref.read(appDependenciesProvider);
    final ctx = _resolvedContext(deps.debugHub);
    try {
      final env = await environmentInfo(deps, context);
      final stats = await deps.storageInspector.listTableStats();
      final json = deps.debugHub.buildDiagnosticBundle(
        environment: env,
        scheduler: schedulerInfo(deps.scheduler.snapshot),
        tables: [
          for (final t in stats)
            <String, Object?>{
              'name': t.tableName,
              'rows': t.rowCount,
              'estimatedBytes': t.estimatedBytes,
            },
        ],
        feedback: <String, Object?>{
          'symptom': _symptom,
          'note': _noteCtrl.text.trim(),
          'context': ctx.toJson(),
        },
        irSkeleton: _irSkeletonJson(ctx),
      );
      final dir = await getApplicationDocumentsDirectory();
      await dir.create(recursive: true);
      final tidPart = ctx.threadId != null ? '-tid${ctx.threadId}' : '';
      final file = File(
        '${dir.path}/dejavu-feedback$tidPart-${DateTime.now().millisecondsSinceEpoch}.json',
      );
      await file.writeAsString(json, flush: true);
      await Clipboard.setData(ClipboardData(text: file.path));
      unawaited(HapticFeedback.lightImpact());
      if (widget.launch.fromColdStartRecovery) {
        unawaited(deps.debugHub.acknowledgePreviousSessionCrashes());
      }
      if (!mounted) return;
      setState(() {
        _busyExport = false;
        _statusMessage = '已保存并复制路径：${file.path}';
        _statusIsError = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busyExport = false;
        _statusMessage = '导出失败：${DiagnosticText.redact(error.toString())}';
        _statusIsError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final hub = ref.watch(appDependenciesProvider).debugHub;
    final ctx = _resolvedContext(hub);
    final errCount = hub.errorRecords.length;
    final hasIrSource =
        widget.launch.focusPost != null || widget.launch.loadedPosts.isNotEmpty;
    final headerTag = ctx.threadId != null && ctx.threadId!.isNotEmpty
        ? 'QUICK REPORT · #${ctx.threadId}${ctx.floor != null ? ' #${ctx.floor}楼' : ''}'
        : 'QUICK REPORT · ${AppBuildInfo.symbolTag}';

    return Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  headerTag,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.microCaps.copyWith(
                    color: tokens.accentPrimary,
                    fontSize: 10.5,
                  ),
                ),
              ),
              IconButton(
                tooltip: '关闭',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(
                  width: 28,
                  height: 28,
                ),
                padding: EdgeInsets.zero,
                onPressed: widget.onClose,
                icon: Icon(FLucideIcons.x, size: 14, color: tokens.inkMuted),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final s in _symptoms)
                _SymptomPill(
                  label: s,
                  selected: _symptom == s,
                  onTap: () {
                    unawaited(HapticFeedback.selectionClick());
                    setState(() => _symptom = s);
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('quick_feedback_note_input'),
            controller: _noteCtrl,
            maxLines: 2,
            minLines: 1,
            onChanged: (_) {
              if (_previewOpen) setState(() {});
            },
            style: type.uiLabel.copyWith(fontSize: 12.5),
            decoration: InputDecoration(
              hintText: '一句话现象说明（可留空直接复制）',
              hintStyle: type.uiLabel.copyWith(
                fontSize: 12,
                color: tokens.inkMuted,
                fontWeight: FontWeight.w400,
              ),
              isDense: true,
              filled: true,
              fillColor: tokens.bgSubtle,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 8,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                borderSide: BorderSide(color: tokens.borderSubtle),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                borderSide: BorderSide(color: tokens.borderSubtle),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                borderSide: BorderSide(color: tokens.borderStrong),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                errCount > 0
                    ? '已自动脱敏 · 含版本与 $errCount 条堆栈'
                    : '已自动脱敏 · 含版本与页面上下文',
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: tokens.inkMuted,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (hasIrSource)
                    InkWell(
                      key: const Key('quick_feedback_ir_toggle'),
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rXs,
                      ),
                      onTap: () {
                        unawaited(HapticFeedback.selectionClick());
                        setState(
                          () => _includeIrSkeleton = !_includeIrSkeleton,
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 5,
                        ),
                        child: Text(
                          _includeIrSkeleton ? 'IR骨架:开' : 'IR骨架:关',
                          style: type.metaMono.copyWith(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: _includeIrSkeleton
                                ? tokens.accentPrimary
                                : tokens.inkMuted,
                          ),
                        ),
                      ),
                    ),
                  InkWell(
                    key: const Key('quick_feedback_preview_toggle'),
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    onTap: () => setState(() => _previewOpen = !_previewOpen),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 5,
                      ),
                      child: Text(
                        _previewOpen ? '收起预览' : '预览',
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (_previewOpen) ...<Widget>[
            const SizedBox(height: 7),
            Container(
              key: const Key('quick_feedback_preview_box'),
              constraints: const BoxConstraints(maxHeight: 164),
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: tokens.bgCanvas,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                border: Border.all(color: tokens.borderSubtle),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  _buildCompactText(context),
                  style: type.metaMono.copyWith(
                    fontSize: 10.5,
                    height: 1.45,
                    color: tokens.inkSecondary,
                  ),
                ),
              ),
            ),
          ],
          if (_statusMessage != null) ...<Widget>[
            const SizedBox(height: 7),
            Text(
              _statusMessage!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: type.metaMono.copyWith(
                fontSize: 10.5,
                color: _statusIsError
                    ? tokens.semanticDanger
                    : tokens.semanticPositive,
              ),
            ),
          ],
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(14) / 14.0;
              final stackButtons = constraints.maxWidth < 210 * scale;
              final copyBtn = EditorialButton(
                key: const Key('quick_feedback_copy_btn'),
                label: '一键复制诊断',
                icon: FLucideIcons.copy,
                compact: true,
                variant: EditorialButtonVariant.primary,
                onPressed: () => unawaited(_copyCompact()),
              );
              final jsonBtn = EditorialButton(
                key: const Key('quick_feedback_export_btn'),
                label: _busyExport ? '导出中…' : 'JSON',
                icon: FLucideIcons.fileText,
                compact: true,
                variant: EditorialButtonVariant.subtle,
                onPressed: _busyExport ? null : () => unawaited(_exportJson()),
              );
              if (stackButtons) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    copyBtn,
                    const SizedBox(height: 6),
                    jsonBtn,
                  ],
                );
              }
              return Row(
                children: <Widget>[
                  Expanded(child: copyBtn),
                  const SizedBox(width: 7),
                  jsonBtn,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SymptomPill extends StatelessWidget {
  const _SymptomPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Material(
      color: selected ? tokens.accentPrimarySoft : tokens.bgSubtle,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            border: Border.all(
              color: selected
                  ? tokens.accentPrimaryBorder
                  : tokens.borderSubtle,
            ),
          ),
          child: Text(
            label,
            style: type.uiLabel.copyWith(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? tokens.accentPrimary : tokens.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Non-intrusive cold-start recovery banner shown at the top of the feed when
/// a crash was persisted into `crash_ring.jsonl` during a prior session.
class ColdStartCrashRecoveryBanner extends StatelessWidget {
  const ColdStartCrashRecoveryBanner({
    required this.record,
    required this.onOpenFeedback,
    required this.onDismiss,
    super.key,
  });

  final DiagnosticErrorRecord record;
  final ValueChanged<Rect?> onOpenFeedback;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Container(
      key: const Key('cold_start_crash_recovery_banner'),
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(
        color: tokens.semanticWarningSoft,
        border: Border(bottom: BorderSide(color: tokens.semanticWarningBorder)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14.0;
          final narrow = constraints.maxWidth < 340 * scale;
          final copyColumn = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '上次浏览 ${record.shortLocation} 时遇到渲染异常',
                maxLines: narrow ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: type.uiLabel.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                '已离线保留脱敏堆栈，可一键复制反馈',
                maxLines: narrow ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: type.uiLabel.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w400,
                  color: tokens.inkSecondary,
                ),
              ),
            ],
          );
          final actions = Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Builder(
                builder: (btnCtx) => EditorialButton(
                  key: const Key('cold_start_crash_feedback_btn'),
                  label: '快捷反馈',
                  compact: true,
                  variant: EditorialButtonVariant.primary,
                  onPressed: () =>
                      onOpenFeedback(editorialAnchorRectFromContext(btnCtx)),
                ),
              ),
              IconButton(
                key: const Key('cold_start_crash_dismiss_btn'),
                tooltip: '忽略',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(
                  width: 30,
                  height: 30,
                ),
                padding: EdgeInsets.zero,
                onPressed: onDismiss,
                icon: Icon(
                  FLucideIcons.x,
                  size: 14,
                  color: tokens.inkSecondary,
                ),
              ),
            ],
          );
          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                copyColumn,
                const SizedBox(height: 6),
                Align(alignment: Alignment.centerRight, child: actions),
              ],
            );
          }
          return Row(
            children: <Widget>[
              Expanded(child: copyColumn),
              const SizedBox(width: 8),
              actions,
            ],
          );
        },
      ),
    );
  }
}
