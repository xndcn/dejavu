import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Maps `ai_core` [AiStepLedgerSnapshot] into `dejavu_ui` progress phase and
/// step entries while keeping `dejavu_ui` decoupled from `ai_core`.
EditorialAiProgressPhase mapAiRunPhase(AiRunPhase phase) => switch (phase) {
  AiRunPhase.idle => EditorialAiProgressPhase.idle,
  AiRunPhase.preparing => EditorialAiProgressPhase.tooling,
  AiRunPhase.tooling => EditorialAiProgressPhase.tooling,
  AiRunPhase.streaming => EditorialAiProgressPhase.streaming,
  AiRunPhase.completed => EditorialAiProgressPhase.completed,
  AiRunPhase.failed => EditorialAiProgressPhase.failed,
  AiRunPhase.cancelled => EditorialAiProgressPhase.cancelled,
};

EditorialStepStatus mapAiStepStatus(AiStepStatus status) => switch (status) {
  AiStepStatus.pending => EditorialStepStatus.pending,
  AiStepStatus.running => EditorialStepStatus.running,
  AiStepStatus.done => EditorialStepStatus.done,
  AiStepStatus.skipped => EditorialStepStatus.skipped,
  AiStepStatus.failed => EditorialStepStatus.failed,
};

List<EditorialLiveStep> mapAiStepEntries(List<AiStepEntry> entries) => entries
    .map(
      (e) => EditorialLiveStep(
        id: e.id,
        title: e.title,
        status: mapAiStepStatus(e.status),
        toolName: e.toolName,
        detail: e.detail,
        durationMs: e.durationMs,
        artifacts: e.artifacts,
        canSkip: e.canSkip,
      ),
    )
    .toList(growable: false);

/// Safely opens an external HTTP(S) citation link via `url_launcher`.
Future<void> launchExternalCitationUrl(String url) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    // Gracefully ignore platform launcher unavailability in headless tests.
  }
}

/// Compact editorial Lucide `globe` toggle pill for session-level web search
/// control inside the Q&A composer bar and Intelligence Hub masthead.
class EditorialWebSearchTogglePill extends StatelessWidget {
  const EditorialWebSearchTogglePill({
    required this.enabled,
    required this.tooltip,
    required this.onToggle,
    this.compact = false,
    super.key,
  });

  final bool enabled;
  final String tooltip;
  final VoidCallback onToggle;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final fg = enabled ? tokens.accentAi : tokens.inkTertiary;
    final bg = enabled ? tokens.accentAiSoft : tokens.bgSubtle;
    final border = enabled
        ? tokens.accentAi.withValues(alpha: tokens.isDark ? 0.42 : 0.34)
        : tokens.borderHairline;

    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 220),
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          side: BorderSide(color: border),
        ),
        child: InkWell(
          onTap: onToggle,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 10,
              vertical: compact ? 4.5 : 5.5,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(FLucideIcons.globe, size: 13.5, color: fg),
                const SizedBox(width: 5),
                Text(
                  enabled ? '联网' : '联网关',
                  style: type.uiLabel.copyWith(
                    fontSize: 11.5,
                    fontWeight: enabled ? FontWeight.w600 : FontWeight.w500,
                    color: fg,
                    height: 1.15,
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

/// Computes whether the current platform/viewport should use desktop rich hover
/// popovers (true) vs mobile bottom evidence sheet (false).
bool shouldUseDesktopCitationPopover(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  if (width >= DejavuThemeTokens.mediumBreakpoint) return true;
  return defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.windows;
}
