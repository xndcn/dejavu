import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import 'debug_widgets.dart';

class DebugTalkerStreamTab extends ConsumerStatefulWidget {
  const DebugTalkerStreamTab({super.key});

  @override
  ConsumerState<DebugTalkerStreamTab> createState() => _Timeline();
}

class _Timeline extends ConsumerState<DebugTalkerStreamTab> {
  String tag = '全部';
  String search = '';

  static const List<String> _tags = [
    '全部',
    'RIVERPOD',
    'HTTP',
    'LLM',
    'ERROR',
    'INFO',
  ];

  DebugTone _toneFor(String? title) => switch (title) {
    'LLM' => DebugTone.ai,
    'HTTP' => DebugTone.editorial,
    'ERROR' => DebugTone.danger,
    'RIVERPOD' => DebugTone.ai,
    _ => DebugTone.neutral,
  };

  @override
  Widget build(BuildContext c) {
    final hub = ref.watch(appDependenciesProvider).debugHub;
    final tokens = DejavuThemeTokens.of(c);
    final type = DejavuTypography.of(c);

    return DebugSectionCard(
      kicker: 'TALKER UNIFIED BUS · RIVERPOD 3 + NETWORK + AI + ERRORS',
      title: '事件时间线',
      icon: FLucideIcons.activity,
      tone: DebugTone.ai,
      children: <Widget>[
        StreamBuilder<void>(
          stream: hub.changes,
          builder: (c, _) {
            final all = hub.events.toList();
            final filtered = all
                .where(
                  (e) =>
                      (tag == '全部' || e.title == tag) &&
                      e.generateTextMessage().toLowerCase().contains(search),
                )
                .toList();

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    for (final t in _tags)
                      DebugFilterPill(
                        label: t,
                        count: t == '全部'
                            ? all.length
                            : all.where((e) => e.title == t).length,
                        selected: t == tag,
                        tone: t == '全部' ? DebugTone.ai : _toneFor(t),
                        onTap: () => setState(() => tag = t),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                DebugInputField(
                  label: '搜索事件',
                  hint: '按 Provider 名、接口路径、模型或错误关键词过滤',
                  icon: FLucideIcons.search,
                  ai: true,
                  onChanged: (v) => setState(() => search = v.toLowerCase()),
                ),
                const SizedBox(height: 8),
                if (filtered.isEmpty)
                  const EditorialEmptyState(
                    icon: FLucideIcons.activity,
                    title: '暂无匹配的运行时事件',
                    subtitle: '切换标签筛选或清空搜索词，应用内的状态流转、网络、AI 与异常事件会在此统一汇聚。',
                  )
                else
                  for (final e in filtered)
                    DebugDisclosure(
                      key: ObjectKey(e),
                      accentTone: _toneFor(e.title),
                      leading: DebugBadge(
                        label: e.title ?? 'LOG',
                        tone: _toneFor(e.title),
                        pill: false,
                      ),
                      title: Text(
                        (e.message ?? '').trim().isEmpty
                            ? (e.title ?? '事件')
                            : e.message!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: type.uiLabel.copyWith(
                          fontSize: 12.5,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      subtitle: Text(
                        formatDebugClockMs(e.time),
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkTertiary,
                        ),
                      ),
                      details: () {
                        final full = e.generateTextMessage();
                        return <Widget>[
                          DebugCodeWell(
                            title: '${e.title ?? 'LOG'} · DETAIL',
                            tone: _toneFor(e.title),
                            content: full,
                            maxHeight: 220,
                            showCopy: false,
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: DebugCopyButton(
                              value: full,
                              label: '复制事件',
                              copiedLabel: '已复制事件',
                            ),
                          ),
                        ];
                      },
                    ),
              ],
            );
          },
        ),
      ],
    );
  }
}
