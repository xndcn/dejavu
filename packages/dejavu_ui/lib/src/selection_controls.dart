import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Android caret handles that let taps through while they are faded out.
///
/// Flutter keeps a hidden handle hit-testable. In a two-row composer it covers
/// the middle of the send button once the text ends right above it, so the tap
/// opens the paste menu instead of sending.
///
/// Returns null elsewhere, which keeps the platform's own controls.
TextSelectionControls? composerSelectionControls() =>
    defaultTargetPlatform == TargetPlatform.android ? _controls : null;

final _controls = _ComposerSelectionControls();

// TextField itself still uses this class so that contextMenuBuilder draws the
// menu.
// ignore: deprecated_member_use
class _ComposerSelectionControls extends MaterialTextSelectionHandleControls {
  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textHeight, [
    VoidCallback? onTap,
  ]) => _HiddenHandleGuard(
    child: super.buildHandle(context, type, textHeight, onTap),
  );
}

class _HiddenHandleGuard extends StatelessWidget {
  const _HiddenHandleGuard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // The selection overlay wraps every handle in its own fade.
    final fade = context.findAncestorWidgetOfExactType<FadeTransition>();
    if (fade == null) return child;
    return AnimatedBuilder(
      animation: fade.opacity,
      builder: (_, child) =>
          IgnorePointer(ignoring: fade.opacity.value == 0, child: child),
      child: child,
    );
  }
}
