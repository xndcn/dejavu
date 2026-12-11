import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import 'daily_catchup_card.dart';

/// Topic folding group (Decision D1 · B-folding, §8.1):
///
/// Groups 2+ threads discussing the same event/subject under a single neutral
/// serif headline (`16.5px`), reply delta tally, and muted reason.
/// Collapsed by default (showing each card as a compact `title + gist` line);
/// tapping expands full [DailyCatchupCard]s with motion respecting
/// `MediaQuery.disableAnimationsOf(context)`.
class DailyTopicGroup extends StatefulWidget {
  const DailyTopicGroup({
    required this.topic,
    required this.cards,
    required this.restRows,
    required this.boardLabel,
    required this.dismissedCardIds,
    required this.focusedCardId,
    required this.developerMode,
    required this.currentMaxFloorByTid,
    required this.invalidatedCardIds,
    required this.regeneratingCardIds,
    required this.onJumpFloor,
    required this.onOpenThread,
    required this.onToggleDismiss,
    this.onRegenerateCard,
    this.onPreviewFloor,
    super.key,
  });

  final CatchupTopic topic;
  final List<CatchupCard> cards;
  final List<CatchupRestRow> restRows;
  final String Function(String boardId) boardLabel;
  final Set<String> dismissedCardIds;
  final String? focusedCardId;
  final bool developerMode;
  final Map<String, int> currentMaxFloorByTid;
  final Set<String> invalidatedCardIds;
  final Set<String> regeneratingCardIds;
  final void Function(CatchupCard card, int floor, String? postId) onJumpFloor;
  final void Function(String threadId, String title, String boardId)
  onOpenThread;
  final ValueChanged<CatchupCard> onToggleDismiss;
  final ValueChanged<CatchupCard>? onRegenerateCard;
  final Future<String?> Function(String threadId, int floor, String? postId)?
  onPreviewFloor;
  @override
  State<DailyTopicGroup> createState() => _DailyTopicGroupState();
}

class _DailyTopicGroupState extends State<DailyTopicGroup> {
  bool _expanded = false;

  @override
  void didUpdateWidget(covariant DailyTopicGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_expanded &&
        widget.focusedCardId != null &&
        widget.focusedCardId != oldWidget.focusedCardId &&
        widget.cards.any((c) => c.id == widget.focusedCardId)) {
      _expanded = true;
    }
  }

  int get _totalThreads => widget.cards.length + widget.restRows.length;

  int get _totalReplies {
    var sum = 0;
    for (final c in widget.cards) {
      sum += c.windowReplies;
    }
    for (final r in widget.restRows) {
      sum += r.windowReplies ?? 0;
    }
    return sum;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Container(
      key: Key('catchup_topic_${widget.topic.id}'),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            key: Key('catchup_topic_toggle_${widget.topic.id}'),
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          widget.topic.headline,
                          style: type.feedTitle.copyWith(
                            fontSize: 16.5,
                            height: 1.32,
                            color: tokens.inkPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$_totalThreads 帖'
                        '${_totalReplies > 0 ? ' · +$_totalReplies 回' : ''}',
                        style: type.metaMono.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: tokens.accentPrimary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        _expanded
                            ? FLucideIcons.chevronUp
                            : FLucideIcons.chevronDown,
                        size: 15,
                        color: tokens.inkMuted,
                      ),
                    ],
                  ),
                  if (widget.topic.reason.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      widget.topic.reason,
                      style: type.uiLabel.copyWith(
                        fontSize: 12,
                        color: tokens.inkMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Divider(height: 1, color: tokens.borderSubtle),
          AnimatedSize(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _expanded
                ? _buildExpandedContent(tokens, type)
                : _buildCollapsedSummary(tokens, type),
          ),
        ],
      ),
    );
  }

  Widget _buildCollapsedSummary(
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < widget.cards.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 6),
            InkWell(
              onTap: () => setState(() => _expanded = true),
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      TextSpan(
                        text: widget.cards[i].title,
                        style: type.uiLabel.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      if (widget.cards[i].gist?.isNotEmpty ==
                          true) ...<InlineSpan>[
                        TextSpan(
                          text: ' — ',
                          style: type.uiLabel.copyWith(color: tokens.inkMuted),
                        ),
                        TextSpan(
                          text: widget.cards[i].gist,
                          style: type.uiLabel.copyWith(
                            fontSize: 12.5,
                            color: tokens.inkSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
          if (widget.restRows.isNotEmpty) ...<Widget>[
            if (widget.cards.isNotEmpty) const SizedBox(height: 6),
            for (final row in widget.restRows) _buildRestRow(tokens, type, row),
          ],
        ],
      ),
    );
  }

  Widget _buildExpandedContent(
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < widget.cards.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 10),
            DailyCatchupCard(
              card: widget.cards[i],
              boardName: widget.boardLabel(widget.cards[i].boardId),
              dismissed: widget.dismissedCardIds.contains(widget.cards[i].id),
              focused: widget.focusedCardId == widget.cards[i].id,
              developerMode: widget.developerMode,
              currentMaxFloor:
                  widget.currentMaxFloorByTid[widget.cards[i].threadId],
              invalidated: widget.invalidatedCardIds.contains(
                widget.cards[i].id,
              ),
              regenerating: widget.regeneratingCardIds.contains(
                widget.cards[i].id,
              ),
              onJumpFloor: (f, pid) =>
                  widget.onJumpFloor(widget.cards[i], f, pid),
              onToggleDismiss: () => widget.onToggleDismiss(widget.cards[i]),
              onRegenerate: widget.onRegenerateCard != null
                  ? () => widget.onRegenerateCard!(widget.cards[i])
                  : null,
              onPreviewFloor: widget.onPreviewFloor,
            ),
          ],
          if (widget.restRows.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            Divider(height: 1, color: tokens.borderSubtle),
            const SizedBox(height: 6),
            for (final row in widget.restRows) _buildRestRow(tokens, type, row),
          ],
        ],
      ),
    );
  }

  Widget _buildRestRow(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    CatchupRestRow row,
  ) {
    final deltaText = row.windowReplies != null
        ? '+${row.windowReplies} 回'
        : '有新回复';
    return InkWell(
      onTap: () => widget.onOpenThread(row.threadId, row.title, row.boardId),
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                row.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.uiLabel.copyWith(
                  fontSize: 12.5,
                  color: tokens.inkSecondary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              deltaText,
              style: type.metaMono.copyWith(
                fontSize: 11,
                color: tokens.accentPrimary,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              widget.boardLabel(row.boardId),
              style: type.metaMono.copyWith(
                fontSize: 10.5,
                color: tokens.inkMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
