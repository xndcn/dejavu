import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../profile/inbox_controller.dart';

class ReminderBell extends StatelessWidget {
  const ReminderBell({
    required this.unread,
    required this.size,
    this.standalone = false,
    super.key,
  });

  final bool unread;
  final double size;
  final bool standalone;

  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(
          FLucideIcons.bell,
          size: size,
          color: unread ? t.accentPrimary : t.inkSecondary,
        ),
        if (standalone && unread)
          const Positioned(left: -7, top: 0, bottom: 0, child: _Spine()),
      ],
    );
  }
}

class _Spine extends StatelessWidget {
  const _Spine();

  @override
  Widget build(BuildContext context) => ColoredBox(
    key: const Key('reminder_spine'),
    color: DejavuThemeTokens.of(context).accentPrimary,
    child: const SizedBox(width: 3, height: 24),
  );
}

/// Paint into the existing left gutter, preserving intrinsic card heights,
/// icon positions, text baselines and hit regions in both states.
class ReminderEntry extends StatelessWidget {
  const ReminderEntry({
    required this.inbox,
    required this.onTap,
    required this.child,
    this.inset = 4,
    super.key,
  });
  final InboxState? inbox;
  final VoidCallback onTap;
  final Widget child;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final state = inbox;
    if (state == null) return child;
    return Semantics(
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      label: state.total == 0 ? '提醒，已读完' : '提醒，${state.description}',
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          child,
          if (state.total > 0)
            Positioned(
              left: inset,
              top: 0,
              bottom: 0,
              child: const IgnorePointer(child: Center(child: _Spine())),
            ),
        ],
      ),
    );
  }
}
