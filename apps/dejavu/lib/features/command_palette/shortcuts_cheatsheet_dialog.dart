import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

/// Linear-grade Desktop Keyboard Shortcuts Cheat-Sheet Modal (`?`).
class ShortcutsCheatsheetDialog extends StatelessWidget {
  const ShortcutsCheatsheetDialog({super.key});

  static Future<void> open(BuildContext context) {
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (_) => const ShortcutsCheatsheetDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 540),
        child: DejavuSurface(
          elevated: true,
          borderRadius: DejavuThemeTokens.rMd,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 14),
                child: Row(
                  children: <Widget>[
                    Icon(
                      FLucideIcons.keyboard,
                      size: 16,
                      color: tokens.accentPrimary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '快捷键速查',
                      style: type.sectionHeading.copyWith(fontSize: 16),
                    ),
                    const Spacer(),
                    const KeyCapBadge('Esc'),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: '关闭',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(
                        FLucideIcons.x,
                        size: 16,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: tokens.borderSubtle),
              const Flexible(
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(20),
                  child: Wrap(
                    spacing: 28,
                    runSpacing: 22,
                    children: <Widget>[
                      SizedBox(
                        width: 266,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            _ShortcutGroup(
                              title: '全局与导航',
                              items: <(String, String)>[
                                (
                                  'Ctrl+Shift+F / /',
                                  '打开全站统一搜索（本地 / AI / 4D4Y）',
                                ),
                                ('Alt+S', '统一搜索内切换精确 / 相似'),
                                ('Ctrl+F', '本帖正文 / 收藏 / 足迹页内查找'),
                                ('Ctrl+K', '打开 / 关闭命令面板'),
                                ('?', '打开 / 关闭快捷键速查'),
                                ('1 / 2', '切换第一个 / 第二个版块'),
                                ('3', '进入 AI 日报'),
                                ('T', '轮切主题（素宣 / 松烟 / 玄漆）'),
                                ('Esc', '逐层收起画廊 / 浮层 / AI 侧栏'),
                              ],
                            ),
                            SizedBox(height: 18),
                            _ShortcutGroup(
                              title: '列表浏览与 AI 日报',
                              items: <(String, String)>[
                                ('J / K', '下一条 / 上一条（列表与追平卡）'),
                                ('Enter / O', '打开选中帖子 / 跳至追平卡推荐楼层'),
                                ('E', '将聚焦追平卡标记「已追平」'),
                                ('V', '开关列表速览'),
                                ('U', '开关「只看未读」筛选'),
                                ('R', '刷新列表 / 触发今日追平'),
                                ('Shift+N', '在当前版块发布新主题'),
                              ],
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 266,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            _ShortcutGroup(
                              title: '正文阅读与 AI 工作室',
                              items: <(String, String)>[
                                ('Space', '向下翻阅一屏'),
                                ('Shift+Space', '向上翻阅一屏'),
                                ('] / [', '跳至下一楼 / 上一楼'),
                                ('G G', '跳至首楼（第 1 页）'),
                                ('Shift+G', '跳至最新末页'),
                                ('Shift+R', '打开快速回复书写坞'),
                                ('S', '展开 / 折叠 AI 摘要侧栏'),
                                ('Alt+←', '返回上一篇跳转前的原帖'),
                              ],
                            ),
                            SizedBox(height: 18),
                            _ShortcutGroup(
                              title: '鼠标与画廊',
                              items: <(String, String)>[
                                ('右键列表行', '跳到回复 / 快速 AI 总结'),
                                ('右键楼层', '问 AI 解读本楼 / 复制文本'),
                                ('悬停 [n]', '预览 AI 溯源原楼摘录'),
                                ('← / →', '暗房画廊切换上下图'),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShortcutGroup extends StatelessWidget {
  const _ShortcutGroup({required this.title, required this.items});

  final String title;
  final List<(String, String)> items;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return SizedBox(
      width: 268,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(title, style: type.microCaps),
          const SizedBox(height: 10),
          for (final (keys, desc) in items) ...<Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      desc,
                      style: type.uiLabel.copyWith(
                        fontSize: 12.5,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  KeyCapBadge(keys),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
