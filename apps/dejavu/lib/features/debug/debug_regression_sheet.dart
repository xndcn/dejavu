import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/debug/regression_export.dart';
import '../../core/providers.dart';
import 'debug_widgets.dart';

final regressionExporterProvider = Provider<RegressionExporter>(
  (ref) => RegressionExporter(
    ref.watch(forumRepositoryProvider),
    ref.watch(appDependenciesProvider).debugHub,
  ),
);

Future<void> showRegressionSheet(BuildContext context, AiRunTrace run) {
  final exporter = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(regressionExporterProvider);
  return showEditorialAdaptiveSheet<void>(
    context: context,
    desktopMaxWidth: 520,
    builder: (context, isDialog) =>
        _RegressionSheet(run: run, exporter: exporter, isDialog: isDialog),
  );
}

class _RegressionSheet extends StatefulWidget {
  const _RegressionSheet({
    required this.run,
    required this.exporter,
    required this.isDialog,
  });
  final AiRunTrace run;
  final RegressionExporter exporter;
  final bool isDialog;
  @override
  State<_RegressionSheet> createState() => _RegressionSheetState();
}

class _RegressionSheetState extends State<_RegressionSheet> {
  bool scrub = true, busy = false;
  String note = '', tid = '';
  String? path, error;
  Future<void> _save() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final dir = await widget.exporter.save(
        widget.run,
        note: note,
        scrub: scrub,
        extraTid: tid,
      );
      if (mounted) setState(() => path = dir.path);
    } on FormatException {
      if (mounted) setState(() => error = '未找到可回放的楼层。请确认关联帖号为数字，且原帖在运行时已有缓存。');
    } catch (_) {
      if (mounted) setState(() => error = '无法保存。请检查私有目录权限和可用空间。');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = DejavuTypography.of(context),
        tokens = DejavuThemeTokens.of(context);
    return EditorialSheetContainer(
      isDialog: widget.isDialog,
      title: '导出评测用例',
      subtitle: '仅保存到本机私有目录，不调用模型',
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .6,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (path == null) ...[
                DebugInputField(
                  label: '期望行为或问题',
                  hint: '例如，区分报价和实际成交价',
                  maxLines: 2,
                  enabled: !busy,
                  onChanged: (v) => note = v,
                ),
                const SizedBox(height: 12),
                DebugInputField(
                  label: '补充关联帖号（可选）',
                  hint: '默认从运行记录中识别',
                  keyboardType: TextInputType.number,
                  enabled: !busy,
                  onChanged: (v) => tid = v,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: Text('隐去正文与身份信息', style: type.uiLabel)),
                    EditorialSwitch(
                      value: scrub,
                      onChanged: busy ? null : (v) => setState(() => scrub = v),
                      activeColor: tokens.accentAi,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  scrub
                      ? '只保留楼层结构、阅读状态与运行统计。批注会保留，请勿填写个人信息。'
                      : '包含缓存原文、昵称、笔记和运行详情。请勿分享或提交到仓库。',
                  style: type.uiLabel.copyWith(
                    color: scrub ? tokens.inkSecondary : tokens.accentPrimary,
                  ),
                ),
                if (error != null)
                  DebugNoticeStrip(message: error!, tone: DebugTone.danger),
              ] else ...[
                const DebugNoticeStrip(message: '用例已保存', tone: DebugTone.trade),
                mono(context, path!),
              ],
              const SizedBox(height: 16),
              group([
                if (path == null)
                  action(
                    busy ? '正在保存…' : '保存用例',
                    busy ? null : _save,
                    ai: true,
                    icon: FLucideIcons.archive,
                  ),
                action(
                  path == null ? '取消' : '完成',
                  busy ? null : () => Navigator.of(context).pop(),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
