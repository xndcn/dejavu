import 'dart:async';
import 'dart:math' as math;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'smiley_image.dart';

/// Docked under the draft: smilies and emoji go in one after another while the
/// text stays in view.
class SmileyPanel extends StatefulWidget {
  const SmileyPanel({
    required this.prefs,
    required this.onInsert,
    required this.onBackspace,
    this.showEmoji = true,
    super.key,
  });

  final SharedPreferences prefs;
  final ValueChanged<String> onInsert;
  final VoidCallback onBackspace;
  final bool showEmoji;

  static const recentKey = 'composerRecentSmilies';
  static const _recentLimit = 16;

  @override
  State<SmileyPanel> createState() => _SmileyPanelState();
}

/// Shares its place with the soft keyboard. While one slides away and the
/// other appears, this fills only what the keyboard leaves free.
class KeyboardSlot extends StatefulWidget {
  const KeyboardSlot({
    required this.height,
    required this.enabled,
    required this.child,
    super.key,
  });

  final double height;
  final bool enabled;
  final Widget child;

  @override
  State<KeyboardSlot> createState() => _KeyboardSlotState();
}

class _KeyboardSlotState extends State<KeyboardSlot>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  // The scaffold around a composer may already have consumed the inset.
  @override
  void didChangeMetrics() => setState(() {});

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = View.of(context);
    final keyboard = widget.enabled
        ? view.viewInsets.bottom / view.devicePixelRatio
        : 0.0;
    return ClipRect(
      child: SizedBox(
        height: math.max(0, widget.height - keyboard),
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: widget.height,
          maxHeight: widget.height,
          child: widget.child,
        ),
      ),
    );
  }
}

enum _Tab { frequent, classic, coolMonkey, grapeMan, emoji }

class _SmileyPanelState extends State<SmileyPanel> {
  _Tab _tab = _Tab.frequent;
  final _scroll = ScrollController();

  /// Read once: the grid must not reorder under the finger.
  late final List<String> _frequent = _loadFrequent();
  late List<String> _recent =
      widget.prefs.getStringList(SmileyPanel.recentKey) ?? const [];

  List<String> _loadFrequent() {
    final recent =
        widget.prefs.getStringList(SmileyPanel.recentKey) ?? const <String>[];
    return {
      for (final item in recent)
        if (DiscuzSmilies.byCode(item) != null || _emoji.contains(item)) item,
      for (final smiley in DiscuzSmilies.frequent) smiley.code,
      '😂', '👍', '🙏', '😅', '😄', '😊', //
    }.toList();
  }

  List<String> get _items => switch (_tab) {
    _Tab.frequent => _frequent,
    _Tab.emoji => _emoji,
    _ => [
      for (final smiley in DiscuzSmilies.all)
        if (smiley.set.name == _tab.name) smiley.code,
    ],
  };

  String _label(_Tab tab) => switch (tab) {
    _Tab.frequent => '常用',
    _Tab.emoji => 'Emoji',
    _ => SmileySet.values.byName(tab.name).label,
  };

  void _insert(String item) {
    widget.onInsert(item);
    _recent = [
      item,
      for (final other in _recent)
        if (other != item) other,
    ].take(SmileyPanel._recentLimit).toList();
    unawaited(widget.prefs.setStringList(SmileyPanel.recentKey, _recent));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final items = [
      for (final item in _items)
        if (widget.showEmoji || DiscuzSmilies.byCode(item) != null) item,
    ];
    // Clicking here must not take the focus, and the caret, from the draft.
    return TextFieldTapRegion(
      child: ColoredBox(
        color: tokens.bgCanvas,
        child: Column(
          children: [
            Divider(height: 1, color: tokens.borderSubtle),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 6, 0),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final tab in _Tab.values)
                            if (tab != _Tab.emoji || widget.showEmoji)
                              _TabButton(
                                label: _label(tab),
                                selected: tab == _tab,
                                onTap: () {
                                  if (_scroll.hasClients) _scroll.jumpTo(0);
                                  setState(() => _tab = tab);
                                },
                              ),
                        ],
                      ),
                    ),
                  ),
                  Tooltip(
                    message: '删除前一个',
                    child: InkWell(
                      key: const Key('smiley_backspace'),
                      canRequestFocus: false,
                      onTap: widget.onBackspace,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                      child: SizedBox(
                        width: 44,
                        height: 34,
                        child: Icon(
                          FLucideIcons.delete,
                          size: 17,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: tokens.borderSubtle),
            Expanded(
              child: CustomScrollView(
                controller: _scroll,
                primary: false,
                slivers: [
                  if (_tab == _Tab.emoji)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 7, 14, 0),
                        child: Text(
                          '带点的在论坛网页上会显示成代码',
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ),
                    ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(8, 5, 8, 8),
                    sliver: SliverGrid.builder(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 48,
                            mainAxisExtent: 44,
                          ),
                      itemCount: items.length,
                      itemBuilder: (context, index) => _Cell(
                        key: ValueKey('smiley_${items[index]}'),
                        item: items[index],
                        onTap: () => _insert(items[index]),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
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
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        canRequestFocus: false,
        onTap: onTap,
        child: Container(
          height: 36,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                width: 2,
                color: selected ? tokens.accentPrimary : Colors.transparent,
              ),
            ),
          ),
          child: Text(
            label,
            style: DejavuTypography.of(context).uiLabel.copyWith(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? tokens.inkPrimary : tokens.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.item, required this.onTap, super.key});

  final String item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final smiley = DiscuzSmilies.byCode(item);
    final cell = InkWell(
      canRequestFocus: false,
      onTap: onTap,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      child: Center(
        child: smiley != null
            ? SmileyImage(smiley, size: smiley.set.pixels > 20 ? 36 : 22)
            : Stack(
                clipBehavior: Clip.none,
                children: [
                  Text(
                    item,
                    textScaler: TextScaler.noScaling,
                    style: DejavuTypography.of(
                      context,
                    ).uiLabel.copyWith(fontSize: 24, height: 1.2),
                  ),
                  if (inspectGbkCompatibility(item).hasAstralEmoji)
                    Positioned(
                      top: 0,
                      right: -4,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: tokens.semanticWarning,
                        ),
                        child: const SizedBox.square(dimension: 4),
                      ),
                    ),
                ],
              ),
      ),
    );
    return Semantics(
      button: true,
      child: smiley == null
          ? cell
          : Tooltip(
              message: smiley.label,
              excludeFromSemantics: true,
              child: cell,
            ),
    );
  }
}

const _emoji = <String>[
  '😂', '🤣', '😄', '😁', '😆', '😅', '😊', '🙂', '😉', '😍', '🥰', '😘', //
  '😋', '😛', '😜', '🤪', '😎', '🤩', '🥳', '😏', '😒', '🙄', '😔', '😢',
  '😭', '🥺', '😤', '😡', '🤬', '😱', '😨', '😰', '😓', '🤗', '🤔', '🤨',
  '😐', '😶', '😬', '😴', '🤤', '😷', '🤒', '🤮', '😵', '🤯', '😲', '😳',
  '🤭', '🤫', '🤐', '🤡', '💩', '👻', '🐶', '🐱', '🐮', '🐷', '🙈', '🌚',
  '👍', '👎', '👌', '✌️', '🤞', '🤝', '👏', '🙌', '🙏', '💪', '👋', '✊',
  '👉', '👀', '🧠', '❤️', '💔', '💖', '💯', '🔥', '✨', '⭐', '🎉', '🎁',
  '🏆', '🚀', '💡', '📱', '💻', '⌨️', '🖥️', '📷', '🎧', '🎮', '🔋', '🔧',
  '🚗', '✈️', '🏠', '💰', '📈', '📉', '📌', '📖', '☕', '🍺', '🍉', '🍬',
  '🍜', '🌃', '☀️', '☁️', '☔', '❄️', '🌈', '✅', '❌', '⚠️', '❓', '❗',
];
