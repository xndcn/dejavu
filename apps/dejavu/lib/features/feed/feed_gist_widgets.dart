part of 'feed_row.dart';

class _GistRule extends CustomPainter {
  const _GistRule(this.color, this.width, this.dashed);
  final Color color;
  final double width;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    if (!dashed) {
      canvas.drawRect(Rect.fromLTWH(0, 0, width, size.height), paint);
      return;
    }
    for (double y = 0; y < size.height; y += 5.5) {
      canvas.drawRect(
        Rect.fromLTWH(0, y, width, (size.height - y).clamp(0, 3)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_GistRule old) =>
      old.color != color || old.width != width || old.dashed != dashed;
}

class _GistAnnotation extends StatelessWidget {
  const _GistAnnotation(this.row, this.gist, this.stale);
  final EditorialFeedRow row;
  final StoredThreadGist gist;
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final read = row.readState == ThreadReadVisualState.caughtUp;
    final rule = read ? t.borderStrong : t.accentAi;
    final text = Text(
      gist.gist,
      maxLines: row.showGistInline ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: type.uiLabel.copyWith(
        fontSize: 12,
        height: 1.48,
        fontWeight: FontWeight.w400,
        fontStyle: stale ? FontStyle.italic : FontStyle.normal,
        color: stale || read ? t.inkMuted : t.inkSecondary,
      ),
    );
    if (row.showGistInline) {
      final width = read ? 1.5 : 2.0;
      return CustomPaint(
        key: Key('feed_gist_inline_${gist.threadId}'),
        painter: _GistRule(
          stale ? rule.withValues(alpha: read ? .65 : .38) : rule,
          width,
          stale,
        ),
        child: Padding(
          padding: EdgeInsets.only(left: width + 8),
          child: text,
        ),
      );
    }
    final source = switch (gist.source) {
      ThreadGistSource.summary => '单帖总结',
      ThreadGistSource.dailyBrief => '每日追平',
      ThreadGistSource.dedicated => '一句话省流',
    };
    final style = type.uiLabel.copyWith(fontSize: 10.5, color: t.accentAi);
    return Container(
      key: Key('feed_gist_peek_${gist.threadId}'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: t.bgCanvas,
        border: Border(
          left: BorderSide(color: t.accentAi, width: 2.5),
          right: BorderSide(color: t.accentAiBorder),
          top: BorderSide(color: t.accentAiBorder),
          bottom: BorderSide(color: t.accentAiBorder),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  source,
                  style: style,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Flexible(
                child: InkWell(
                  onTap: row.gistGenerating
                      ? row.onStopGist
                      : row.onGenerateGist,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      row.gistGenerating
                          ? '■ 停止'
                          : stale
                          ? '↻ 增量更新'
                          : '↻ 刷新',
                      style: style,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ],
          ),
          Tooltip(message: gist.gist, child: text),
          InkWell(
            onTap: row.onOpenAiStudio ?? row.onQuickAiSummary,
            child: Padding(
              padding: const EdgeInsets.only(top: 5, bottom: 2),
              child: Text('进入 AI 工作室 →', style: style),
            ),
          ),
        ],
      ),
    );
  }
}

class _GistRefresh extends StatefulWidget {
  const _GistRefresh(this.id, this.delta, this.onTap);
  final String id;
  final int delta;
  final VoidCallback? onTap;
  @override
  State<_GistRefresh> createState() => _GistRefreshState();
}

class _GistRefreshState extends State<_GistRefresh> {
  bool hover = false, pressed = false;
  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final active = hover || pressed;
    return Semantics(
      button: true,
      label: '刷新微摘要，已有 ${widget.delta} 条新回复',
      child: Tooltip(
        message: '已有 +${widget.delta} 条新回复，点击刷新速览',
        excludeFromSemantics: true,
        child: InkWell(
          key: Key('feed_gist_refresh_${widget.id}'),
          onTap: widget.onTap,
          onHover: (v) => setState(() => hover = v),
          onHighlightChanged: (v) => setState(() => pressed = v),
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
          child: Container(
            width: 22,
            height: 18,
            decoration: BoxDecoration(
              color: active ? t.accentAiSoft : null,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
            ),
            child: Icon(
              FLucideIcons.refreshCw,
              size: 11.5,
              color: active ? t.accentAi : t.inkMuted,
            ),
          ),
        ),
      ),
    );
  }
}

class _GistPulse extends StatefulWidget {
  const _GistPulse(this.child);
  final Widget child;
  @override
  State<_GistPulse> createState() => _GistPulseState();
}

class _GistPulseState extends State<_GistPulse>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    lowerBound: .5,
    upperBound: 1,
    duration: DejavuMotion.skeletonPulse,
  )..repeat(reverse: true);
  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _pulse, child: widget.child);
  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }
}
