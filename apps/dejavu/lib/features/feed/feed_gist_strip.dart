part of 'feed_page.dart';

class _GistStrip extends StatelessWidget {
  const _GistStrip({
    required this.threads,
    required this.gists,
    required this.tasks,
    required this.onRun,
    required this.stop,
    required this.ready,
  });
  final List<ThreadSummary> threads;
  final Map<String, StoredThreadGist> gists;
  final FeedGistState tasks;
  final ValueChanged<List<String>> onRun;
  final VoidCallback stop;
  final bool ready;

  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final candidates = <String>[];
    var count = 0, stale = 0;
    for (final thread in threads) {
      final g = gists[thread.id];
      if (g != null) count++;
      final outdated = g?.isStaleFor(thread.replyCount) ?? false;
      if (outdated) stale++;
      if (!thread.isSticky &&
          candidates.length < kThreadGistBatchLimit &&
          !tasks.runningThreadIds.contains(thread.id) &&
          (outdated || (g == null && thread.replyCount >= 10))) {
        candidates.add(thread.id);
      }
    }
    final refresh = candidates.where(gists.containsKey).length;
    final running = tasks.batchRunning;
    final label = running
        ? '✦ 极速省流 ${tasks.batchCompleted}/${tasks.batchTotal} · ${tasks.batchStageLabel}…'
        : '速览 $count/${threads.length}${stale > 0 ? " · $stale 条有新进展" : ""}';
    final action = running
        ? '■ 停止'
        : refresh == 0
        ? '✦ 补全热帖 (${candidates.length})'
        : refresh == candidates.length
        ? '↻ 刷新过期 ($refresh)'
        : '✦ 补全/更新热帖 (${candidates.length})';
    return Container(
      key: const Key('feed_gist_strip'),
      height: 28,
      decoration: BoxDecoration(
        color: t.bgCanvas,
        border: Border(bottom: BorderSide(color: t.borderSubtle)),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: running ? t.accentAi : t.inkMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                if (running || (ready && candidates.isNotEmpty))
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth:
                          MediaQuery.sizeOf(context).width.clamp(0, 320) * .53,
                    ),
                    child: GestureDetector(
                      key: Key(running ? 'feed_gist_stop' : 'feed_gist_batch'),
                      behavior: HitTestBehavior.opaque,
                      onTap: running ? stop : () => onRun(candidates),
                      child: Semantics(
                        button: true,
                        child: Container(
                          height: 22,
                          decoration: BoxDecoration(
                            color: t.accentAiSoft,
                            border: Border.all(color: t.accentAiBorder),
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rXs,
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              action,
                              style: type.uiLabel.copyWith(
                                fontSize: 11,
                                color: t.accentAi,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                else if (ready &&
                    threads.isNotEmpty &&
                    tasks.runningThreadIds.isEmpty)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '✓ 热帖均已最新',
                      style: type.uiLabel.copyWith(
                        fontSize: 11,
                        color: t.semanticPositive,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (running)
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 2,
              child: EditorialAiHairline(
                phase: EditorialAiProgressPhase.tooling,
              ),
            ),
        ],
      ),
    );
  }
}
