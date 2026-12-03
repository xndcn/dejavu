import 'dart:async';
import 'dart:math' as math;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/avatar_cache.dart';

/// Formats active reading duration concisely in Chinese (e.g. `42 分钟`, `6.4 小时`).
String formatReadingDuration(int totalSeconds) {
  if (totalSeconds <= 0) return '0 分钟';
  if (totalSeconds < 60) return '< 1 分钟';
  final minutes = totalSeconds / 60.0;
  if (minutes < 60) return '${minutes.round()} 分钟';
  final hours = minutes / 60.0;
  if (hours < 10) return '${hours.toStringAsFixed(1)} 小时';
  return '${hours.round()} 小时';
}

/// Formats integer counts compactly (e.g. `36,534`, `1,284`).
String formatGroupedInt(int value) {
  final sign = value < 0 ? '-' : '';
  final digits = value.abs().toString();
  final buf = StringBuffer(sign);
  for (var i = 0; i < digits.length; i++) {
    final remaining = digits.length - i;
    if (i > 0 && remaining % 3 == 0) buf.write(',');
    buf.write(digits[i]);
  }
  return buf.toString();
}

/// Formats the calendar fields of a date. Convert instants to local time at the call site.
String formatShortDate(DateTime dt) {
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '${dt.year}-$m-$d';
}

/// Formats a UTC timestamp into compact relative Chinese text.
String formatRelativeMoment(DateTime utc, {DateTime? now}) {
  final ref = (now ?? DateTime.now()).toLocal();
  final local = utc.toLocal();
  final diff = ref.difference(local);
  if (diff.inSeconds < 60) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
  if (diff.inHours < 24 && local.day == ref.day) {
    return '${diff.inHours} 小时前';
  }
  final yesterday = DateTime(ref.year, ref.month, ref.day - 1);
  if (local.year == yesterday.year &&
      local.month == yesterday.month &&
      local.day == yesterday.day) {
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '昨天 $hh:$mm';
  }
  if (local.year == ref.year) {
    return '${local.month}-${local.day}';
  }
  return formatShortDate(local);
}

/// Shared editorial identity card displaying 4D4Y `space.php` member info & 4-column KPI strip.
class UserProfileIdentityCard extends StatefulWidget {
  const UserProfileIdentityCard({
    required this.userId,
    required this.username,
    required this.avatarCache,
    this.avatarUri,
    this.profile,
    this.loading = false,
    this.initiallyExpandedDetails = false,
    this.trailingAction,
    super.key,
  });

  final String userId;
  final String username;
  final AvatarDiskCache avatarCache;
  final Uri? avatarUri;
  final UserProfile? profile;
  final bool loading;
  final bool initiallyExpandedDetails;
  final Widget? trailingAction;

  @override
  State<UserProfileIdentityCard> createState() =>
      _UserProfileIdentityCardState();
}

class _UserProfileIdentityCardState extends State<UserProfileIdentityCard> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpandedDetails;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final profile = widget.profile;
    final effectiveName =
        (profile?.username.isNotEmpty == true ? profile!.username : null) ??
        widget.username;
    final effectiveAvatarUri =
        (profile?.avatarUrl != null && profile!.avatarUrl!.isNotEmpty
            ? Uri.tryParse(profile.avatarUrl!)
            : null) ??
        widget.avatarUri;

    final avatarProvider = effectiveAvatarUri == null
        ? null
        : AvatarImageProvider(
            cache: widget.avatarCache,
            userId: widget.userId,
            uri: effectiveAvatarUri,
          );

    final tenureYears = profile?.tenureYears(DateTime.now());
    final regText = profile?.registeredAt != null
        ? formatShortDate(profile!.registeredAt!)
        : null;
    final subMeta = <String>[
      if (widget.userId.isNotEmpty && widget.userId != '0')
        'UID ${widget.userId}',
      if (regText != null) '$regText 注册',
      if (tenureYears != null && tenureYears > 0) '$tenureYears 年老友',
    ].join(' · ');

    final onlineHours = profile?.onlineHours;
    final onlineText = onlineHours == null
        ? '—'
        : onlineHours >= 100
        ? '${onlineHours.round()}h'
        : '${onlineHours.toStringAsFixed(1)}h';

    final hasExtendedDetails =
        profile != null &&
        (profile.monthlyOnlineHours != null ||
            profile.readAccess != null ||
            profile.postsPerDay != null ||
            profile.pageViews != null ||
            profile.lastVisitAt != null ||
            profile.lastPostAt != null ||
            profile.extCredits.isNotEmpty ||
            profile.buyerCredit != null ||
            profile.sellerCredit != null ||
            profile.bioFields.isNotEmpty);

    return DejavuSurface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  MonogramAvatar(
                    name: effectiveName,
                    seed: widget.userId,
                    size: 50,
                    imageProvider: avatarProvider,
                  ),
                  if (profile?.isOnline == true)
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: tokens.semanticPositive,
                          shape: BoxShape.circle,
                          border: Border.all(color: tokens.bgSurface, width: 2),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          effectiveName,
                          style: type.sectionHeading.copyWith(fontSize: 18),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (profile?.displayTitle != null)
                          _SmallEditorialBadge(
                            label: profile!.displayTitle!,
                            color: tokens.accentPrimary,
                            background: tokens.accentPrimarySoft,
                          ),
                        if (profile?.userGroup != null &&
                            profile!.userGroup != profile.displayTitle)
                          _SmallEditorialBadge(
                            label: profile.userGroup!,
                            color: tokens.inkSecondary,
                            background: tokens.bgSubtle,
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subMeta.isNotEmpty ? subMeta : '论坛成员',
                      style: type.metaMono.copyWith(fontSize: 11.5),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (widget.trailingAction != null) ...<Widget>[
                const SizedBox(width: 8),
                widget.trailingAction!,
              ],
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: tokens.borderSubtle),
          const SizedBox(height: 12),
          if (widget.loading && profile == null)
            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: <Widget>[
                EditorialPulseSkeleton(width: 52, height: 28),
                EditorialPulseSkeleton(width: 52, height: 28),
                EditorialPulseSkeleton(width: 52, height: 28),
                EditorialPulseSkeleton(width: 52, height: 28),
              ],
            )
          else
            Row(
              children: <Widget>[
                Expanded(
                  child: _KpiColumn(
                    value: profile != null
                        ? formatGroupedInt(profile.postCount)
                        : '—',
                    label: '发帖',
                  ),
                ),
                Expanded(
                  child: _KpiColumn(
                    value: profile != null
                        ? formatGroupedInt(profile.digestCount)
                        : '—',
                    label: '精华',
                  ),
                ),
                Expanded(
                  child: _KpiColumn(
                    value: profile != null
                        ? formatGroupedInt(profile.credits)
                        : '—',
                    label: '积分',
                  ),
                ),
                Expanded(
                  child: _KpiColumn(value: onlineText, label: '在线'),
                ),
              ],
            ),
          if (hasExtendedDetails) ...<Widget>[
            const SizedBox(height: 10),
            InkWell(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              onTap: () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Text(
                      _expanded ? '收起空间详情' : '展开论坛空间详情',
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.inkMuted,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _expanded
                          ? FLucideIcons.chevronUp
                          : FLucideIcons.chevronDown,
                      size: 13,
                      color: tokens.inkMuted,
                    ),
                  ],
                ),
              ),
            ),
            if (_expanded) ...<Widget>[
              const SizedBox(height: 8),
              Divider(height: 1, color: tokens.borderSubtle),
              const SizedBox(height: 10),
              _ProfileMetadataGrid(profile: profile),
            ],
          ],
        ],
      ),
    );
  }
}

class _KpiColumn extends StatelessWidget {
  const _KpiColumn({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          value,
          style: type.metaMono.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: tokens.inkPrimary,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: type.metaMono.copyWith(fontSize: 10.5, color: tokens.inkMuted),
        ),
      ],
    );
  }
}

class _ProfileMetadataGrid extends StatelessWidget {
  const _ProfileMetadataGrid({required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final pairs = <(String, String)>[
      if (profile.readAccess != null) ('阅读权限', '${profile.readAccess}'),
      if (profile.postsPerDay != null)
        ('日均发帖', '${profile.postsPerDay!.toStringAsFixed(2)} 篇'),
      if (profile.monthlyOnlineHours != null)
        ('本月在线', '${profile.monthlyOnlineHours!.toStringAsFixed(1)} 小时'),
      if (profile.upgradeRemainingHours != null)
        ('升级还需', '${profile.upgradeRemainingHours} 小时'),
      if (profile.pageViews != null)
        ('空间访问', formatGroupedInt(profile.pageViews!)),
      if (profile.lastVisitAt != null)
        ('上次访问', formatShortDate(profile.lastVisitAt!.toLocal())),
      if (profile.lastPostAt != null)
        ('最后发表', formatShortDate(profile.lastPostAt!.toLocal())),
      for (final e in profile.extCredits.entries) (e.key, '${e.value}'),
      if (profile.buyerCredit != null) ('买家信用', '${profile.buyerCredit}'),
      if (profile.sellerCredit != null) ('卖家信用', '${profile.sellerCredit}'),
      if (profile.gender != null && profile.gender!.isNotEmpty)
        ('性别', profile.gender!),
      for (final e in profile.bioFields.entries) (e.key, e.value),
    ];

    return Wrap(
      spacing: 16,
      runSpacing: 8,
      children: <Widget>[
        for (final pair in pairs)
          SizedBox(
            width: 148,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  pair.$1,
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: tokens.inkMuted,
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    pair.$2,
                    style: type.metaMono.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SmallEditorialBadge extends StatelessWidget {
  const _SmallEditorialBadge({
    required this.label,
    required this.color,
    required this.background,
  });

  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final type = DejavuTypography.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
      ),
      child: Text(
        label,
        style: type.metaMono.copyWith(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

const List<String> _kWeekdayChars = <String>['一', '二', '三', '四', '五', '六', '日'];

DateTime? _parseDateKey(String key) {
  final parts = key.split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) return null;
  return DateTime(y, m, d);
}

String _circadianBandLabel(int hour) {
  if (hour < 6) return '深夜';
  if (hour < 12) return '晨间';
  if (hour < 18) return '午后';
  return '夜间';
}

/// GitHub-style Monday-aligned 7-row reading heatmap with interactive readout bar,
/// horizontal scroll defaulting to the latest week, month/weekday rulers, and streak summary.
class ReadingHeatmapView extends StatefulWidget {
  const ReadingHeatmapView({
    required this.buckets,
    this.currentStreakDays,
    this.activeDaysInWindow,
    super.key,
  });

  final List<DailyReadingBucket> buckets;
  final int? currentStreakDays;
  final int? activeDaysInWindow;

  @override
  State<ReadingHeatmapView> createState() => _ReadingHeatmapViewState();
}

class _ReadingHeatmapViewState extends State<ReadingHeatmapView> {
  final ScrollController _scrollController = ScrollController();
  String? _selectedDateKey;
  bool _scrolledToEndOnce = false;

  @override
  void initState() {
    super.initState();
    _selectedDateKey = _pickDefaultDateKey(widget.buckets);
    _scheduleScrollToLatest();
  }

  @override
  void didUpdateWidget(ReadingHeatmapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final keys = widget.buckets.map((b) => b.dateKey).toSet();
    if (_selectedDateKey == null || !keys.contains(_selectedDateKey)) {
      _selectedDateKey = _pickDefaultDateKey(widget.buckets);
    }
    if (oldWidget.buckets.length != widget.buckets.length) {
      _scrolledToEndOnce = false;
      _scheduleScrollToLatest();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scheduleScrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _scrolledToEndOnce || !_scrollController.hasClients) {
        return;
      }
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent > 0) {
        _scrollController.jumpTo(maxExtent);
      }
      _scrolledToEndOnce = true;
    });
  }

  String? _pickDefaultDateKey(List<DailyReadingBucket> buckets) {
    if (buckets.isEmpty) return null;
    if (buckets.last.intensityScore > 0) return buckets.last.dateKey;
    for (var i = buckets.length - 1; i >= 0; i--) {
      if (buckets[i].intensityScore > 0) return buckets[i].dateKey;
    }
    return buckets.last.dateKey;
  }

  int _computeFallbackStreak(List<DailyReadingBucket> buckets) {
    if (buckets.isEmpty) return 0;
    var end = buckets.length - 1;
    if (buckets[end].intensityScore <= 0 && end > 0) {
      end -= 1;
    }
    var streak = 0;
    for (var i = end; i >= 0; i--) {
      if (buckets[i].intensityScore > 0) {
        streak++;
      } else {
        break;
      }
    }
    return streak;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final buckets = widget.buckets;
    if (buckets.isEmpty) return const SizedBox.shrink();

    final maxScore = buckets.fold<int>(
      0,
      (prev, b) => math.max(prev, b.intensityScore),
    );

    // Organize buckets into Monday-aligned week columns (7 rows per column).
    final firstDate = _parseDateKey(buckets.first.dateKey);
    final leadingPad = firstDate == null
        ? 0
        : (firstDate.weekday - DateTime.monday).clamp(0, 6);
    final totalSlots = leadingPad + buckets.length;
    final weekCols = (totalSlots / 7).ceil();
    final grid = List<List<DailyReadingBucket?>>.generate(
      weekCols,
      (col) => List<DailyReadingBucket?>.generate(7, (row) {
        final idx = col * 7 + row - leadingPad;
        if (idx < 0 || idx >= buckets.length) return null;
        return buckets[idx];
      }),
    );

    // Month labels above week columns, avoiding adjacent collisions (< 2 cols apart).
    final monthLabels = <int, String>{};
    int? lastMonth;
    var lastLabelCol = -10;
    for (var col = 0; col < weekCols; col++) {
      DateTime? colDate;
      for (var row = 0; row < 7; row++) {
        final b = grid[col][row];
        if (b != null) {
          colDate = _parseDateKey(b.dateKey);
          break;
        }
      }
      if (colDate == null) continue;
      if (lastMonth == null || colDate.month != lastMonth) {
        if (col - lastLabelCol >= 2) {
          monthLabels[col] = '${colDate.month}月';
          lastLabelCol = col;
        }
        lastMonth = colDate.month;
      }
    }

    final selectedBucket = buckets.firstWhere(
      (b) => b.dateKey == _selectedDateKey,
      orElse: () => buckets.last,
    );
    final selectedDate = _parseDateKey(selectedBucket.dateKey);
    final weekdayText = selectedDate == null
        ? ''
        : '（周${_kWeekdayChars[(selectedDate.weekday - 1).clamp(0, 6)]}）';
    final selectedHasActivity =
        selectedBucket.openedCount > 0 || selectedBucket.activeSeconds > 0;

    final streakDays =
        widget.currentStreakDays ?? _computeFallbackStreak(buckets);
    final activeDays =
        widget.activeDaysInWindow ??
        buckets.where((b) => b.openedCount > 0 || b.activeSeconds > 0).length;

    Color cellColor(int score) {
      if (score <= 0 || maxScore <= 0) return tokens.bgSubtle;
      final ratio = score / maxScore;
      if (ratio < 0.28) {
        return Color.lerp(tokens.bgSubtle, tokens.accentPrimary, 0.28)!;
      }
      if (ratio < 0.58) {
        return Color.lerp(tokens.bgSubtle, tokens.accentPrimary, 0.55)!;
      }
      if (ratio < 0.82) {
        return Color.lerp(tokens.bgSubtle, tokens.accentPrimary, 0.78)!;
      }
      return tokens.accentPrimary;
    }

    const cellGap = 3.0;
    final textScale = MediaQuery.textScalerOf(context).scale(10) / 10.0;
    final monthHeaderHeight = (15.0 * textScale).clamp(15.0, 26.0);
    final weekdayAxisWidth = (15.0 * textScale).clamp(15.0, 24.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Zero-long-press top editorial readout bar
        Container(
          key: const Key('heatmap_readout_bar'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: tokens.bgSubtle,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 2,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                '${selectedBucket.dateKey}$weekdayText',
                style: type.metaMono.copyWith(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
              Text(
                selectedHasActivity
                    ? '${selectedBucket.openedCount} 帖 · ${formatReadingDuration(selectedBucket.activeSeconds)}'
                    : '无阅读记录',
                style: type.metaMono.copyWith(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: selectedHasActivity
                      ? tokens.accentPrimary
                      : tokens.inkMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        // Fixed weekday axis + responsive / horizontally scrollable week matrix
        LayoutBuilder(
          builder: (context, constraints) {
            final availGridWidth = math.max(
              0.0,
              constraints.maxWidth - weekdayAxisWidth - 6,
            );
            final fittedCell = weekCols > 0
                ? (availGridWidth - (weekCols - 1) * cellGap) / weekCols
                : 13.0;
            final cellSize = fittedCell.clamp(13.0, 22.0);
            final colStride = cellSize + cellGap;

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // Weekday axis aligned with the 7 rows (top offset matches month header)
                Padding(
                  padding: EdgeInsets.only(
                    top: monthHeaderHeight + 3,
                    right: 6,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      for (var r = 0; r < 7; r++) ...<Widget>[
                        if (r > 0) const SizedBox(height: cellGap),
                        SizedBox(
                          height: cellSize,
                          width: weekdayAxisWidth,
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                (r == 0 || r == 2 || r == 4 || r == 6)
                                    ? _kWeekdayChars[r]
                                    : '',
                                style: type.metaMono.copyWith(
                                  fontSize: 9.5,
                                  color: tokens.inkMuted,
                                  height: 1.0,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    key: const Key('heatmap_horizontal_scroll'),
                    controller: _scrollController,
                    scrollDirection: Axis.horizontal,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        // Month ruler aligned to week columns
                        SizedBox(
                          height: monthHeaderHeight,
                          width: weekCols * colStride - cellGap,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: <Widget>[
                              for (final entry in monthLabels.entries)
                                Positioned(
                                  left: entry.key * colStride,
                                  top: 0,
                                  child: Text(
                                    entry.value,
                                    style: type.metaMono.copyWith(
                                      fontSize: 9.5,
                                      color: tokens.inkMuted,
                                      height: 1.1,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            for (var c = 0; c < weekCols; c++) ...<Widget>[
                              if (c > 0) const SizedBox(width: cellGap),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  for (var r = 0; r < 7; r++) ...<Widget>[
                                    if (r > 0) const SizedBox(height: cellGap),
                                    Builder(
                                      builder: (_) {
                                        final b = grid[c][r];
                                        if (b == null) {
                                          return SizedBox(
                                            width: cellSize,
                                            height: cellSize,
                                          );
                                        }
                                        final isSelected =
                                            b.dateKey == selectedBucket.dateKey;
                                        final isEmpty = b.intensityScore <= 0;
                                        return MouseRegion(
                                          cursor: SystemMouseCursors.click,
                                          onEnter: (_) {
                                            if (_selectedDateKey != b.dateKey) {
                                              setState(
                                                () => _selectedDateKey =
                                                    b.dateKey,
                                              );
                                            }
                                          },
                                          child: GestureDetector(
                                            key: ValueKey<String>(
                                              'heatmap_cell_${b.dateKey}',
                                            ),
                                            onTap: () {
                                              unawaited(
                                                HapticFeedback.selectionClick(),
                                              );
                                              setState(
                                                () => _selectedDateKey =
                                                    b.dateKey,
                                              );
                                            },
                                            child: Semantics(
                                              button: true,
                                              label:
                                                  '${b.dateKey}，${b.openedCount} 帖，${formatReadingDuration(b.activeSeconds)}',
                                              child: Container(
                                                width: cellSize,
                                                height: cellSize,
                                                decoration: BoxDecoration(
                                                  color: cellColor(
                                                    b.intensityScore,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        2.5,
                                                      ),
                                                  border: isSelected
                                                      ? Border.all(
                                                          color:
                                                              tokens.inkPrimary,
                                                          width: 1.5,
                                                        )
                                                      : isEmpty
                                                      ? Border.all(
                                                          color: tokens
                                                              .borderSubtle,
                                                          width: 1,
                                                        )
                                                      : null,
                                                ),
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        // Bottom streak summary + 5-level legend (auto-wraps on narrow screens)
        Wrap(
          spacing: 10,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text.rich(
              key: const Key('heatmap_streak_summary'),
              TextSpan(
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  color: tokens.inkSecondary,
                ),
                children: <InlineSpan>[
                  const TextSpan(text: '连续阅读 '),
                  TextSpan(
                    text: '$streakDays',
                    style: type.metaMono.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: tokens.accentPrimary,
                    ),
                  ),
                  TextSpan(text: ' 天 · 近 $weekCols 周活跃 $activeDays 天'),
                ],
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '少',
                  style: type.metaMono.copyWith(
                    fontSize: 10,
                    color: tokens.inkMuted,
                  ),
                ),
                const SizedBox(width: 4),
                for (final step in const <double>[
                  0,
                  0.28,
                  0.55,
                  0.78,
                  1.0,
                ]) ...<Widget>[
                  Container(
                    width: 9,
                    height: 9,
                    margin: const EdgeInsets.only(right: 3),
                    decoration: BoxDecoration(
                      color: step == 0
                          ? tokens.bgSubtle
                          : Color.lerp(
                              tokens.bgSubtle,
                              tokens.accentPrimary,
                              step,
                            ),
                      borderRadius: BorderRadius.circular(2),
                      border: step == 0
                          ? Border.all(color: tokens.borderSubtle, width: 0.8)
                          : null,
                    ),
                  ),
                ],
                Text(
                  '多',
                  style: type.metaMono.copyWith(
                    fontSize: 10,
                    color: tokens.inkMuted,
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

/// 24-hour reading circadian rhythm precision histogram with Zeitgeber daylight bands,
/// interactive click/hover readout bar, and balanced integer board share strip.
class CircadianRhythmChart extends StatefulWidget {
  const CircadianRhythmChart({required this.insights, super.key});

  final ReadingInsightsSnapshot insights;

  @override
  State<CircadianRhythmChart> createState() => _CircadianRhythmChartState();
}

class _CircadianRhythmChartState extends State<CircadianRhythmChart> {
  int? _selectedHour;

  @override
  void initState() {
    super.initState();
    _selectedHour = widget.insights.peakHour ?? 22;
  }

  @override
  void didUpdateWidget(CircadianRhythmChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.insights.peakHour != widget.insights.peakHour &&
        _selectedHour == (oldWidget.insights.peakHour ?? 22)) {
      _selectedHour = widget.insights.peakHour ?? 22;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final insights = widget.insights;

    final scores = List<int>.generate(
      24,
      (h) => insights.hourlySeconds[h] + insights.hourlyOpens[h] * 45,
    );
    final maxScore = scores.fold<int>(0, math.max);
    final peak = insights.peakHour;
    final activeHour = (_selectedHour ?? peak ?? 22).clamp(0, 23);
    final nextHour = (activeHour + 1) % 24;
    final activeOpens = insights.hourlyOpens[activeHour];
    final activeSecs = insights.hourlySeconds[activeHour];
    final activeHasData = activeOpens > 0 || activeSecs > 0;

    final shares = insights.boardShares;
    final total = shares.fold(0, (sum, s) => sum + s.readCount);
    final percents = <BoardReadingShare, int>{};
    if (total > 0) {
      for (final s in shares) {
        percents[s] = s.readCount * 100 ~/ total;
      }
      final byRemainder = shares.toList()
        ..sort((a, b) {
          final result = (b.readCount * 100 % total).compareTo(
            a.readCount * 100 % total,
          );
          return result != 0 ? result : a.boardId.compareTo(b.boardId);
        });
      final remaining =
          100 - percents.values.fold<int>(0, (sum, value) => sum + value);
      for (final s in byRemainder.take(remaining)) {
        percents[s] = percents[s]! + 1;
      }
    }

    final bands = <(String, Color)>[
      (
        '深夜 0-6',
        tokens.accentAi.withValues(alpha: tokens.isDark ? 0.09 : 0.06),
      ),
      (
        '晨间 6-12',
        tokens.accentPrimary.withValues(alpha: tokens.isDark ? 0.08 : 0.05),
      ),
      (
        '午后 12-18',
        tokens.semanticWarning.withValues(alpha: tokens.isDark ? 0.08 : 0.06),
      ),
      (
        '夜间 18-24',
        tokens.accentAi.withValues(alpha: tokens.isDark ? 0.13 : 0.09),
      ),
    ];

    Color barColor(int h) {
      if (maxScore <= 0 || scores[h] <= 0) {
        return tokens.inkMuted.withValues(alpha: 0.25);
      }
      final ratio = scores[h] / maxScore;
      if (ratio >= 0.7) return tokens.accentPrimary;
      if (ratio >= 0.35) {
        return Color.lerp(tokens.bgSubtle, tokens.accentPrimary, 0.58)!;
      }
      return tokens.inkMuted.withValues(alpha: 0.35);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text('24 小时阅读节律', style: type.uiLabel.copyWith(fontSize: 13)),
            _SmallEditorialBadge(
              label: peak == null
                  ? insights.rhythmPersona
                  : '${insights.rhythmPersona} · 峰值 ${peak.toString().padLeft(2, '0')}:00',
              color: tokens.accentPrimary,
              background: tokens.accentPrimarySoft,
            ),
          ],
        ),
        const SizedBox(height: 8),
        // Interactive hour readout bar
        Container(
          key: const Key('circadian_readout_bar'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: tokens.bgSubtle,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 2,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                '${activeHour.toString().padLeft(2, '0')}:00–${nextHour.toString().padLeft(2, '0')}:00 · ${_circadianBandLabel(activeHour)}',
                style: type.metaMono.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
              Text(
                activeHasData
                    ? '$activeOpens 帖 · ${formatReadingDuration(activeSecs)}'
                    : '无阅读记录',
                style: type.metaMono.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: activeHasData ? tokens.accentPrimary : tokens.inkMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // Zeitgeber daylight-band container + 24-hour precision bars
        ClipRRect(
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
          child: Container(
            height: 78,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Stack(
              children: <Widget>[
                // 4 daylight bands behind bars
                Positioned.fill(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (var i = 0; i < bands.length; i++)
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: bands[i].$2,
                              border: i > 0
                                  ? Border(
                                      left: BorderSide(
                                        color: tokens.borderSubtle.withValues(
                                          alpha: 0.65,
                                        ),
                                      ),
                                    )
                                  : null,
                            ),
                            padding: const EdgeInsets.only(top: 4, left: 4),
                            alignment: Alignment.topLeft,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.topLeft,
                              child: Text(
                                bands[i].$1,
                                style: type.metaMono.copyWith(
                                  fontSize: 9,
                                  color: tokens.inkMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                // 24 interactive vertical bars
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 20, 4, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        for (var h = 0; h < 24; h++) ...<Widget>[
                          if (h > 0) const SizedBox(width: 2),
                          Expanded(
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              onEnter: (_) {
                                if (_selectedHour != h) {
                                  setState(() => _selectedHour = h);
                                }
                              },
                              child: GestureDetector(
                                key: ValueKey<String>('circadian_bar_$h'),
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  unawaited(HapticFeedback.selectionClick());
                                  setState(() => _selectedHour = h);
                                },
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: FractionallySizedBox(
                                    heightFactor: maxScore <= 0
                                        ? 0.10
                                        : (0.10 + 0.90 * (scores[h] / maxScore))
                                              .clamp(0.10, 1.0),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: activeHour == h
                                            ? tokens.accentPrimary
                                            : barColor(h),
                                        borderRadius:
                                            const BorderRadius.vertical(
                                              top: Radius.circular(2),
                                            ),
                                        border: activeHour == h
                                            ? Border.all(
                                                color: tokens.inkPrimary,
                                                width: 1,
                                              )
                                            : null,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 5),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            for (final tick in const <String>[
              '00:00',
              '06:00',
              '12:00',
              '18:00',
              '23:00',
            ])
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    tick,
                    style: type.metaMono.copyWith(fontSize: 10),
                  ),
                ),
              ),
          ],
        ),
        if (insights.boardShares.isNotEmpty) ...<Widget>[
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: <Widget>[
              for (final share in insights.boardShares)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: [
                          tokens.accentPrimary,
                          tokens.inkSecondary,
                          tokens.inkMuted,
                        ][insights.boardShares.indexOf(share) % 3],
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${share.label} ${percents[share] ?? 0}%',
                      style: type.metaMono.copyWith(fontSize: 11),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            child: SizedBox(
              height: 6,
              child: Row(
                children: <Widget>[
                  for (final share in insights.boardShares)
                    Expanded(
                      flex: math.max(1, (share.fraction * 1000).round()),
                      child: ColoredBox(
                        color: [
                          tokens.accentPrimary,
                          tokens.inkSecondary,
                          tokens.inkMuted,
                        ][insights.boardShares.indexOf(share) % 3],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Clean editorial row for a footprint entry or locally matched thread.
class FootprintThreadRow extends StatelessWidget {
  const FootprintThreadRow({
    required this.title,
    required this.boardLabel,
    required this.isBuySell,
    required this.subtitle,
    required this.onTap,
    this.tradeSignal,
    this.trailing,
    super.key,
  });

  final String title;
  final String boardLabel;
  final bool isBuySell;
  final String subtitle;
  final VoidCallback onTap;
  final TradeSignal? tradeSignal;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final signal = isBuySell
        ? tradeSignal ?? TradeSignalExtractor.extract(title)
        : null;
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: type.uiLabel.copyWith(
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      _SmallEditorialBadge(
                        label: boardLabel,
                        color: isBuySell
                            ? tokens.semanticPositive
                            : tokens.inkSecondary,
                        background: isBuySell
                            ? tokens.semanticPositive.withValues(alpha: 0.12)
                            : tokens.bgSubtle,
                      ),
                      if (signal != null)
                        _SmallEditorialBadge(
                          label: _formatTradeSignal(signal),
                          color: signal.kind == TradeKind.sold
                              ? tokens.inkMuted
                              : tokens.semanticPositive,
                          background: signal.kind == TradeKind.sold
                              ? tokens.bgSubtle
                              : tokens.semanticPositive.withValues(alpha: 0.14),
                        ),
                      Text(
                        subtitle,
                        style: type.metaMono.copyWith(fontSize: 11),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (trailing != null) ...<Widget>[
              const SizedBox(width: 8),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }

  String _formatTradeSignal(TradeSignal signal) {
    final kindLabel = switch (signal.kind) {
      TradeKind.sell => '出',
      TradeKind.buy => '收',
      TradeKind.trade => '换',
      TradeKind.sold => '已出',
      null => null,
    };
    final parts = <String>[
      ?kindLabel,
      if (signal.priceText != null) signal.priceText!,
      if (signal.isFreeShipping) '包邮',
    ];
    return parts.join(' · ');
  }
}
