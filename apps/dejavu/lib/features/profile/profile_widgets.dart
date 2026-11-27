import 'dart:math' as math;

import 'package:dejavu_ui/dejavu_ui.dart';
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

String boardDisplayLabel(String boardId) {
  return switch (boardId) {
    '' => '未知版块',
    '2' => 'Discovery',
    '64' => '只讨论 2.0',
    '70' => '俄乌战争',
    '6' => 'Buy & Sell',
    '63' => '已完成交易',
    _ => '版块 #$boardId',
  };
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
                          color: tokens.semanticTrade,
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
                            color: tokens.accentEditorial,
                            background: tokens.accentEditorialSoft,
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
                      subMeta.isNotEmpty ? subMeta : '4D4Y 成员',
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
          Divider(height: 1, color: tokens.borderHairline),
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
                      _expanded ? '收起空间详情' : '展开 4D4Y 空间详情',
                      style: type.metaMono.copyWith(
                        fontSize: 11,
                        color: tokens.inkTertiary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _expanded
                          ? FLucideIcons.chevronUp
                          : FLucideIcons.chevronDown,
                      size: 13,
                      color: tokens.inkTertiary,
                    ),
                  ],
                ),
              ),
            ),
            if (_expanded) ...<Widget>[
              const SizedBox(height: 8),
              Divider(height: 1, color: tokens.borderHairline),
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
          style: type.metaMono.copyWith(
            fontSize: 10.5,
            color: tokens.inkTertiary,
          ),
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
                    color: tokens.inkTertiary,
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

/// Compact 8-week editorial reading heatmap in muted Editorial Vermilion sequential steps.
class ReadingHeatmapView extends StatelessWidget {
  const ReadingHeatmapView({required this.buckets, super.key});

  final List<DailyReadingBucket> buckets;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    if (buckets.isEmpty) return const SizedBox.shrink();

    final maxScore = buckets.fold<int>(
      0,
      (prev, b) => math.max(prev, b.intensityScore),
    );

    Color cellColor(int score) {
      if (score <= 0 || maxScore <= 0) return tokens.bgSubtle;
      final ratio = score / maxScore;
      if (ratio < 0.28) {
        return Color.lerp(tokens.bgSubtle, tokens.accentEditorial, 0.28)!;
      }
      if (ratio < 0.58) {
        return Color.lerp(tokens.bgSubtle, tokens.accentEditorial, 0.55)!;
      }
      if (ratio < 0.82) {
        return Color.lerp(tokens.bgSubtle, tokens.accentEditorial, 0.78)!;
      }
      return tokens.accentEditorial;
    }

    // 4 rows x 14 columns = 56 days (clean, scannable on both mobile & desktop)
    const columns = 14;
    final rows = (buckets.length / columns).ceil();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (var r = 0; r < rows; r++) ...<Widget>[
          if (r > 0) const SizedBox(height: 4),
          Row(
            children: <Widget>[
              for (var c = 0; c < columns; c++) ...<Widget>[
                if (c > 0) const SizedBox(width: 4),
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: Builder(
                      builder: (_) {
                        final idx = r * columns + c;
                        if (idx >= buckets.length) {
                          return const SizedBox.shrink();
                        }
                        final b = buckets[idx];
                        return Tooltip(
                          message:
                              '${b.dateKey} · ${b.openedCount} 帖 · ${formatReadingDuration(b.activeSeconds)}',
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: cellColor(b.intensityScore),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text(
              buckets.first.dateKey.substring(5),
              style: type.metaMono.copyWith(fontSize: 10),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text('少', style: type.metaMono.copyWith(fontSize: 10)),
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
                              tokens.accentEditorial,
                              step,
                            ),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ],
                Text('多', style: type.metaMono.copyWith(fontSize: 10)),
              ],
            ),
            Text(
              buckets.last.dateKey.substring(5),
              style: type.metaMono.copyWith(fontSize: 10),
            ),
          ],
        ),
      ],
    );
  }
}

/// 24-hour reading circadian rhythm bar chart + Discovery / Buy & Sell board share bar.
class CircadianRhythmChart extends StatelessWidget {
  const CircadianRhythmChart({required this.insights, super.key});

  final ReadingInsightsSnapshot insights;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final scores = List<int>.generate(
      24,
      (h) => insights.hourlySeconds[h] + insights.hourlyOpens[h] * 45,
    );
    final maxScore = scores.fold<int>(0, math.max);
    final peak = insights.peakHour;
    final shares = insights.boardShares;
    final total = shares.fold(0, (sum, s) => sum + s.readCount);
    final percents = {for (final s in shares) s: s.readCount * 100 ~/ total};
    final byRemainder = shares.toList()
      ..sort((a, b) {
        final result = (b.readCount * 100 % total).compareTo(
          a.readCount * 100 % total,
        );
        return result != 0 ? result : a.boardGroupId.compareTo(b.boardGroupId);
      });
    final remaining =
        100 - percents.values.fold<int>(0, (sum, value) => sum + value);
    for (final s in byRemainder.take(remaining)) {
      percents[s] = percents[s]! + 1;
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
              color: tokens.accentEditorial,
              background: tokens.accentEditorialSoft,
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 54,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              for (var h = 0; h < 24; h++) ...<Widget>[
                if (h > 0) const SizedBox(width: 2.5),
                Expanded(
                  child: Tooltip(
                    message:
                        '${h.toString().padLeft(2, '0')}:00 · ${insights.hourlyOpens[h]} 帖 · ${formatReadingDuration(insights.hourlySeconds[h])}',
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: FractionallySizedBox(
                        heightFactor: maxScore <= 0
                            ? 0.08
                            : (0.08 + 0.92 * (scores[h] / maxScore)).clamp(
                                0.08,
                                1.0,
                              ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: (maxScore > 0 && scores[h] >= maxScore * 0.7)
                                ? tokens.accentEditorial
                                : tokens.inkTertiary.withValues(alpha: 0.35),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(2.5),
                            ),
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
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
                        color: share.boardGroupId == '6'
                            ? tokens.semanticTrade
                            : share.boardGroupId == '2'
                            ? tokens.accentEditorial
                            : tokens.inkTertiary,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${share.label} ${percents[share]}%',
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
                        color: share.boardGroupId == '6'
                            ? tokens.semanticTrade
                            : share.boardGroupId == '2'
                            ? tokens.accentEditorial
                            : tokens.inkTertiary,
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
                            ? tokens.semanticTrade
                            : tokens.inkSecondary,
                        background: isBuySell
                            ? tokens.semanticTrade.withValues(alpha: 0.12)
                            : tokens.bgSubtle,
                      ),
                      if (tradeSignal != null)
                        _SmallEditorialBadge(
                          label: _formatTradeSignal(tradeSignal!),
                          color: tradeSignal!.kind == TradeKind.sold
                              ? tokens.inkTertiary
                              : tokens.semanticTrade,
                          background: tradeSignal!.kind == TradeKind.sold
                              ? tokens.bgSubtle
                              : tokens.semanticTrade.withValues(alpha: 0.14),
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
