import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

String dailyHourMinute(int ms) {
  final dt = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
  return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
}

/// Includes the unnumbered tail beyond the agent's TSV, and deduplicates
/// older archives where unused hydrated sources also appeared in rest.
class DailyWindowCatalog {
  DailyWindowCatalog(CatchupEdition edition)
    : featured = edition.brief?.featuredByTid ?? const {},
      split = edition.hasActivityBreakdown {
    final rows = <String, CatchupRestRow>{
      for (final row in edition.rest) row.threadId: row,
    };
    for (final t
        in edition.brief?.threadRefs.values ?? const <BriefThreadRef>[]) {
      rows.putIfAbsent(
        t.threadId,
        () => CatchupRestRow(
          threadId: t.threadId,
          title: t.title,
          boardId: t.boardId,
          isNewInWindow: t.isNewInWindow,
          authorName: t.authorName,
          totalReplies: t.totalReplies,
          createdDateKey: t.createdDateKey,
          windowReplies: t.windowReplies,
          lastPostAtMs: t.lastPostAtMs ?? 0,
          readCursorFloor: t.readCursorFloor,
          following: t.following,
        ),
      );
    }
    for (final row in rows.values) {
      (row.isNewInWindow ? fresh : replies).add(row);
    }
    fresh.sort((a, b) {
      final tid = (int.tryParse(b.threadId) ?? 0).compareTo(
        int.tryParse(a.threadId) ?? 0,
      );
      return tid != 0 ? tid : b.lastPostAtMs.compareTo(a.lastPostAtMs);
    });
    replies.sort((a, b) {
      final delta = (b.windowReplies ?? -1).compareTo(a.windowReplies ?? -1);
      return delta != 0 ? delta : b.lastPostAtMs.compareTo(a.lastPostAtMs);
    });
  }
  final Map<String, String> featured;
  final bool split;
  final fresh = <CatchupRestRow>[];
  final replies = <CatchupRestRow>[];
  int get unfeaturedFresh =>
      fresh.where((r) => !featured.containsKey(r.threadId)).length;
  int get count => fresh.length + replies.length;
}

class DailySpine extends StatelessWidget {
  const DailySpine(this.fresh, {super.key});
  final bool fresh;
  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    return Container(
      width: 3,
      height: 22,
      color: fresh ? t.accentPrimary : t.inkSecondary,
    );
  }
}

class DailyStamp extends StatelessWidget {
  const DailyStamp(
    this.label, {
    this.emphasis = true,
    this.muted = false,
    super.key,
  });
  final String label;
  final bool emphasis;
  final bool muted;
  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: emphasis
            ? t.accentPrimarySoft
            : muted
            ? null
            : t.bgSubtle,
        border: Border.all(
          color: emphasis ? t.accentPrimaryBorder : t.borderSubtle,
        ),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
      ),
      child: Text(
        label,
        style: DejavuTypography.of(context).metaMono.copyWith(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: emphasis
              ? t.accentPrimary
              : muted
              ? t.inkMuted
              : t.inkPrimary,
        ),
      ),
    );
  }
}

class DailyReplyBadge extends StatelessWidget {
  const DailyReplyBadge(this.count, {this.fresh = true, super.key});
  final int count;
  final bool fresh;
  @override
  Widget build(BuildContext context) => DailyStamp(
    '${fresh ? "" : "+"}$count 回',
    emphasis: fresh ? count > 0 : count >= 30,
    muted: fresh && count == 0,
  );
}

enum DailyWindowFilter { all, fresh, replies }

class DailyWindowCatalogView extends StatefulWidget {
  const DailyWindowCatalogView({
    required this.catalog,
    required this.onOpen,
    required this.initialFilter,
    super.key,
  });
  final DailyWindowCatalog catalog;
  final ValueChanged<CatchupRestRow> onOpen;
  final DailyWindowFilter initialFilter;
  @override
  State<DailyWindowCatalogView> createState() => _DailyWindowCatalogViewState();
}

class _DailyWindowCatalogViewState extends State<DailyWindowCatalogView> {
  late DailyWindowFilter filter = widget.initialFilter;
  bool hide = false;
  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final catalog = widget.catalog;
    final meta = type.metaMono;
    Widget choice(DailyWindowFilter key, String title) {
      final active = filter == key;
      return Semantics(
        selected: active,
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
          onTap: () => setState(() => filter = key),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Center(
              widthFactor: 1,
              child: AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : DejavuMotion.micro(context),
                decoration: BoxDecoration(
                  color: active ? t.accentPrimarySoft : null,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Text(
                  title,
                  style: meta.copyWith(
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? t.accentPrimary : t.inkSecondary,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final fresh = catalog.fresh
        .where(
          (r) =>
              filter != DailyWindowFilter.replies &&
              (!hide || !catalog.featured.containsKey(r.threadId)),
        )
        .toList();
    final replies = catalog.replies
        .where(
          (r) =>
              filter != DailyWindowFilter.fresh &&
              (!hide || !catalog.featured.containsKey(r.threadId)),
        )
        .toList();

    Widget row(CatchupRestRow r) {
      final isNew = r.isNewInWindow;
      final n = isNew ? r.totalReplies : r.windowReplies;
      final featured = catalog.featured[r.threadId];
      final info = [
        if (isNew && r.lastPostAtMs > 0)
          r.totalReplies == 0
              ? dailyHourMinute(r.lastPostAtMs)
              : '最后活跃 ${dailyHourMinute(r.lastPostAtMs)}',
        if (isNew && r.authorName?.isNotEmpty == true) r.authorName!,
        if (!isNew && r.createdDateKey != null) r.createdDateKey!,
        if (!isNew && r.totalReplies != null) '共 ${r.totalReplies} 回',
        if (!isNew && r.readCursorFloor != null) '已读至 #${r.readCursorFloor}',
      ].join(' · ');
      return InkWell(
        key: Key('window_thread_${r.threadId}'),
        onTap: () => widget.onOpen(r),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DailySpine(isNew),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.title,
                      style: type.feedTitle.copyWith(
                        fontWeight: isNew ? FontWeight.w600 : FontWeight.w500,
                        color: t.inkPrimary,
                      ),
                    ),
                    if (info.isNotEmpty || featured != null) ...[
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (info.isNotEmpty) Text(info, style: meta),
                          if (featured != null)
                            Text(
                              '✦ $featured',
                              style: meta.copyWith(
                                color: t.accentAi,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (n != null) ...[
                const SizedBox(width: 8),
                DailyReplyBadge(n, fresh: isNew),
              ],
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 4,
              children: [
                choice(DailyWindowFilter.all, '全部 (${catalog.count})'),
                if (catalog.split) ...[
                  choice(
                    DailyWindowFilter.fresh,
                    '新发表 (${catalog.fresh.length})',
                  ),
                  choice(
                    DailyWindowFilter.replies,
                    '新回复 (${catalog.replies.length})',
                  ),
                ],
              ],
            ),
            Semantics(
              checked: hide,
              child: InkWell(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                onTap: () => setState(() => hide = !hide),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 14,
                    horizontal: 4,
                  ),
                  child: Wrap(
                    spacing: 5,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Icon(
                        hide ? FLucideIcons.squareCheck : FLucideIcons.square,
                        size: 14,
                        color: hide ? t.accentAi : t.inkSecondary,
                      ),
                      Text(
                        '隐藏已入选简报',
                        style: meta.copyWith(
                          color: hide ? t.accentAi : t.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        if (fresh.isEmpty && replies.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Column(
              children: [
                Text(
                  hide &&
                          (filter == DailyWindowFilter.all ||
                              (filter == DailyWindowFilter.fresh
                                  ? catalog.fresh.isNotEmpty
                                  : catalog.replies.isNotEmpty))
                      ? '此分类下的帖子都已入选简报'
                      : '当前分类暂无帖子',
                  style: type.uiLabel.copyWith(color: t.inkSecondary),
                ),
                if (hide)
                  InkWell(
                    onTap: () => setState(() => hide = false),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        '显示已入选',
                        style: type.uiLabel.copyWith(color: t.accentAi),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        for (final group in [fresh, replies])
          if (group.isNotEmpty) ...[
            const SizedBox(height: 16),
            _CatalogHeading(
              fresh: catalog.split ? group.first.isNewInWindow : null,
              count: group.length,
            ),
            for (final entry in group) ...[
              row(entry),
              if (entry != group.last)
                Divider(height: 1, indent: 15, color: t.borderSubtle),
            ],
          ],
      ],
    );
  }
}

class _CatalogHeading extends StatelessWidget {
  const _CatalogHeading({required this.fresh, required this.count});
  final bool? fresh;
  final int count;
  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final label = switch (fresh) {
      true => '本窗新发表',
      false => '既有帖新回复',
      null => '窗内活跃帖',
    };
    return Semantics(
      header: true,
      child: Container(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: tokens.borderStrong)),
        ),
        padding: const EdgeInsets.only(bottom: 8),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text.rich(
              TextSpan(
                text: label,
                children: [
                  TextSpan(
                    text: '  $count',
                    style: type.metaMono.copyWith(
                      fontWeight: FontWeight.w600,
                      color: fresh == true
                          ? tokens.accentPrimary
                          : tokens.inkSecondary,
                    ),
                  ),
                ],
              ),
              style: type.sectionHeading,
            ),
            if (fresh != null)
              Text(fresh! ? '按发帖时间倒序' : '按增量降序', style: type.metaMono),
          ],
        ),
      ),
    );
  }
}
