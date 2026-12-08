import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/foundation.dart';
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

/// Maps [LlmReasoningEffort] onto `dejavu_ui`'s visual meter level.
EditorialEffortLevel mapEffortLevel(LlmReasoningEffort effort) =>
    switch (effort) {
      LlmReasoningEffort.auto => EditorialEffortLevel.auto,
      LlmReasoningEffort.none => EditorialEffortLevel.none,
      LlmReasoningEffort.low => EditorialEffortLevel.low,
      LlmReasoningEffort.medium => EditorialEffortLevel.medium,
      LlmReasoningEffort.high => EditorialEffortLevel.high,
    };

/// Single source of truth for the 5 intent-oriented reasoning effort options
/// shared by every AI task entry across Dejavu (Plan A).
List<EditorialEffortOption<LlmReasoningEffort>> buildDejavuEffortOptions() =>
    <EditorialEffortOption<LlmReasoningEffort>>[
      for (final effort in LlmReasoningEffort.values)
        EditorialEffortOption<LlmReasoningEffort>(
          value: effort,
          label: effort.shortLabel,
          description: effort.description,
          speedHint: effort.speedHint,
          level: mapEffortLevel(effort),
        ),
    ];

/// Unified Plan A reasoning-effort capsule wrapper binding [LlmReasoningEffort]
/// to [EditorialEffortSelector]. Kept for standalone usage and backward
/// compatibility; primary AI action triggers use [AiEffortSplitActionButton]
/// and composers use [AiEffortSplitSendButton].
class AiEffortSelectorChip extends StatelessWidget {
  const AiEffortSelectorChip({
    required this.selected,
    required this.onChanged,
    this.isLocalOverride = false,
    this.prefixLabel,
    this.compact = false,
    this.enabled = true,
    this.sheetTitle = '思考深度',
    this.tooltip,
    super.key,
  });

  final LlmReasoningEffort selected;
  final ValueChanged<LlmReasoningEffort> onChanged;
  final bool isLocalOverride;
  final String? prefixLabel;
  final bool compact;
  final bool enabled;
  final String sheetTitle;
  final String? tooltip;

  static final List<EditorialEffortOption<LlmReasoningEffort>> _options =
      buildDejavuEffortOptions();

  @override
  Widget build(BuildContext context) {
    final highlighted =
        isLocalOverride ||
        selected == LlmReasoningEffort.low ||
        selected == LlmReasoningEffort.medium ||
        selected == LlmReasoningEffort.high;
    return EditorialEffortSelector<LlmReasoningEffort>(
      selected: selected,
      options: _options,
      onChanged: onChanged,
      prefixLabel: prefixLabel,
      compact: compact,
      highlighted: highlighted,
      enabled: enabled,
      sheetTitle: sheetTitle,
      tooltip:
          tooltip ??
          '思考深度：${selected.shortLabel}（${selected.description}）'
              '${isLocalOverride ? ' · 已仅对当前面板调整' : ''}',
    );
  }
}

/// M1 Paper-Well Inlay split action button binding [LlmReasoningEffort] to
/// [EditorialEffortSplitButton] (`[left effort well] | [right execute]`).
class AiEffortSplitActionButton extends StatelessWidget {
  const AiEffortSplitActionButton({
    required this.selected,
    required this.onEffortChanged,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLocalOverride = false,
    this.variant = EditorialButtonVariant.ai,
    this.compact = false,
    this.effortEnabled = true,
    this.actionEnabled,
    this.effortKey,
    this.actionKey,
    this.sheetTitle = '思考深度',
    this.effortTooltip,
    super.key,
  });

  final LlmReasoningEffort selected;
  final ValueChanged<LlmReasoningEffort> onEffortChanged;
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool isLocalOverride;
  final EditorialButtonVariant variant;
  final bool compact;
  final bool effortEnabled;
  final bool? actionEnabled;
  final Key? effortKey;
  final Key? actionKey;
  final String sheetTitle;
  final String? effortTooltip;

  static final List<EditorialEffortOption<LlmReasoningEffort>> _options =
      buildDejavuEffortOptions();

  @override
  Widget build(BuildContext context) {
    final highlighted =
        isLocalOverride ||
        selected == LlmReasoningEffort.low ||
        selected == LlmReasoningEffort.medium ||
        selected == LlmReasoningEffort.high;
    return EditorialEffortSplitButton<LlmReasoningEffort>(
      selected: selected,
      options: _options,
      onEffortChanged: onEffortChanged,
      label: label,
      icon: icon,
      onPressed: onPressed,
      variant: variant,
      compact: compact,
      highlighted: highlighted,
      effortEnabled: effortEnabled,
      actionEnabled: actionEnabled,
      effortKey: effortKey,
      actionKey: actionKey,
      sheetTitle: sheetTitle,
      effortTooltip:
          effortTooltip ??
          '思考深度：${selected.shortLabel}（${selected.description}）'
              '${isLocalOverride ? ' · 已仅对当前面板调整' : ''}',
    );
  }
}

/// M1 Paper-Well Inlay composer split send button binding [LlmReasoningEffort]
/// to [EditorialEffortSplitSendButton] (`[left effort well] | [↑]`, morphing
/// into `[■ 停止]` while generating).
class AiEffortSplitSendButton extends StatelessWidget {
  const AiEffortSplitSendButton({
    required this.selected,
    required this.onEffortChanged,
    required this.canSend,
    required this.generating,
    required this.onSend,
    required this.onStop,
    this.isLocalOverride = false,
    this.compact = true,
    this.effortKey,
    this.sendKey,
    this.stopKey,
    this.sheetTitle = '思考深度',
    this.effortTooltip,
    this.sendTooltip = '发送',
    super.key,
  });

  final LlmReasoningEffort selected;
  final ValueChanged<LlmReasoningEffort> onEffortChanged;
  final bool canSend;
  final bool generating;
  final VoidCallback onSend;
  final VoidCallback onStop;
  final bool isLocalOverride;
  final bool compact;
  final Key? effortKey;
  final Key? sendKey;
  final Key? stopKey;
  final String sheetTitle;
  final String? effortTooltip;
  final String sendTooltip;

  static final List<EditorialEffortOption<LlmReasoningEffort>> _options =
      buildDejavuEffortOptions();

  @override
  Widget build(BuildContext context) {
    final highlighted =
        isLocalOverride ||
        selected == LlmReasoningEffort.low ||
        selected == LlmReasoningEffort.medium ||
        selected == LlmReasoningEffort.high;
    return EditorialEffortSplitSendButton<LlmReasoningEffort>(
      selected: selected,
      options: _options,
      onEffortChanged: onEffortChanged,
      canSend: canSend,
      generating: generating,
      onSend: onSend,
      onStop: onStop,
      highlighted: highlighted,
      compact: compact,
      effortKey: effortKey,
      sendKey: sendKey,
      stopKey: stopKey,
      sheetTitle: sheetTitle,
      effortTooltip:
          effortTooltip ??
          '思考深度：${selected.shortLabel}（${selected.description}）'
              '${isLocalOverride ? ' · 已仅对当前面板调整' : ''}',
      sendTooltip: sendTooltip,
    );
  }
}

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

/// Computes whether the current platform/viewport should use desktop rich hover
/// popovers (true) vs mobile bottom evidence sheet (false).
bool shouldUseDesktopCitationPopover(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  if (width >= DejavuThemeTokens.mediumBreakpoint) return true;
  return defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.windows;
}
