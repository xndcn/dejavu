import 'dart:math' as math;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/avatar_cache.dart';
import '../ai_studio/ai_studio_ui_bridge.dart';
import '../ai_studio/ai_task_companion_widgets.dart';
import 'profile_widgets.dart';

/// Compact single-line identity strip displayed on all secondary tabs inside Member Dossier so content gets maximum vertical room.
class CompactMemberIdentityStrip extends StatelessWidget {
  const CompactMemberIdentityStrip({
    required this.userId,
    required this.username,
    required this.avatarCache,
    this.avatarUri,
    this.profile,
    this.cachedPostCount,
    this.distinctThreadCount,
    super.key,
  });

  final String userId;
  final String username;
  final AvatarDiskCache avatarCache;
  final Uri? avatarUri;
  final UserProfile? profile;
  final int? cachedPostCount;
  final int? distinctThreadCount;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final effectiveName =
        (profile?.username.isNotEmpty == true ? profile!.username : null) ??
        username;
    final effectiveAvatarUri =
        (profile?.avatarUrl != null && profile!.avatarUrl!.isNotEmpty
            ? Uri.tryParse(profile!.avatarUrl!)
            : null) ??
        avatarUri;
    final avatarProvider = effectiveAvatarUri == null
        ? null
        : AvatarImageProvider(
            cache: avatarCache,
            userId: userId,
            uri: effectiveAvatarUri,
          );
    final metaParts = <String>[
      if (userId.isNotEmpty && userId != '0') 'UID $userId',
      if (cachedPostCount != null) '缓存 $cachedPostCount 条',
      if (distinctThreadCount != null && distinctThreadCount! > 0)
        '跨 $distinctThreadCount 帖',
    ];

    return Container(
      key: const Key('member_dossier_compact_identity'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Row(
        children: <Widget>[
          MonogramAvatar(
            name: effectiveName,
            seed: userId,
            size: 32,
            imageProvider: avatarProvider,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  effectiveName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.sectionHeading.copyWith(fontSize: 15),
                ),
                if (metaParts.isNotEmpty)
                  Text(
                    metaParts.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Borderless editorial underline tab strip (`概览` / `AI 画像` / `本地发言 (N)`).
class MemberDossierTabBar extends StatelessWidget {
  const MemberDossierTabBar({
    this.hasMail = false,
    this.showMail = false,
    required this.activeIndex,
    required this.cachedPostCount,
    required this.hasAiProfile,
    required this.aiRunning,
    required this.onSelect,
    super.key,
  });

  final bool hasMail, showMail;
  final int activeIndex;
  final int cachedPostCount;
  final bool hasAiProfile;
  final bool aiRunning;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);

    Widget buildTab({
      required Key key,
      required int index,
      required String label,
      required bool isAiVoice,
      Widget? trailing,
    }) {
      final selected = activeIndex == index;
      final activeColor = isAiVoice ? tokens.accentAi : tokens.accentPrimary;
      return InkWell(
        key: key,
        onTap: () => onSelect(index),
        child: AnimatedContainer(
          duration: reduce ? Duration.zero : DejavuMotion.micro(context),
          curve: DejavuMotion.microCurve,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected ? activeColor : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: type.uiLabel.copyWith(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? activeColor : tokens.inkSecondary,
                ),
              ),
              if (trailing != null) ...<Widget>[
                const SizedBox(width: 5),
                trailing,
              ],
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: tokens.bgCanvas,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: <Widget>[
            buildTab(
              key: const Key('member_dossier_tab_overview'),
              index: 0,
              label: '概览',
              isAiVoice: false,
            ),
            buildTab(
              key: const Key('member_dossier_tab_ai'),
              index: 1,
              label: 'AI 画像',
              isAiVoice: true,
              trailing: (aiRunning || hasAiProfile)
                  ? AiStatusBreathingDot(
                      running: aiRunning,
                      size: 5.5,
                      color: tokens.accentAi,
                    )
                  : null,
            ),
            if (showMail)
              buildTab(
                key: const Key('member_dossier_tab_mail'),
                index: 2,
                label: '消息',
                isAiVoice: false,
                trailing: hasMail
                    ? Semantics(
                        label: '有未读提醒',
                        child: AiStatusBreathingDot(
                          running: false,
                          color: tokens.accentPrimary,
                        ),
                      )
                    : null,
              ),
            buildTab(
              key: const Key('member_dossier_tab_posts'),
              index: 3,
              label: '本地发言',
              isAiVoice: false,
              trailing: Text(
                '($cachedPostCount)',
                style: type.metaMono.copyWith(
                  fontSize: 11,
                  color: activeIndex == 3
                      ? tokens.accentPrimary
                      : tokens.inkMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Overview tab AI Profile entry / one-liner lead card with `2.5px accentAi` rail.
class MemberOverviewAiEntryCard extends StatelessWidget {
  const MemberOverviewAiEntryCard({
    required this.stats,
    required this.profileArtifact,
    required this.newPostsSinceProfile,
    required this.isRunning,
    required this.runningHeadline,
    required this.hasLlmConfigured,
    required this.selectedEffort,
    required this.isLocalEffortOverride,
    required this.onEffortChanged,
    required this.onGenerate,
    required this.onOpenAiTab,
    required this.onOpenSettings,
    super.key,
  });

  final MemberActivityStats? stats;
  final LivingArtifact? profileArtifact;
  final int newPostsSinceProfile;
  final bool isRunning;
  final String runningHeadline;
  final bool hasLlmConfigured;
  final LlmReasoningEffort selectedEffort;
  final bool isLocalEffortOverride;
  final ValueChanged<LlmReasoningEffort> onEffortChanged;
  final VoidCallback onGenerate;
  final VoidCallback onOpenAiTab;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final cachedTotal = stats?.cachedTotalPosts ?? 0;
    final replyTotal = stats?.totalReplyCount ?? 0;
    final threadCount = stats?.distinctThreadCount ?? 0;

    return Container(
      key: const Key('member_overview_ai_card'),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
        border: Border.all(color: tokens.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: tokens.accentAi, width: 2.5)),
        ),
        padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
        child: _buildBody(
          context,
          tokens,
          type,
          cachedTotal: cachedTotal,
          replyTotal: replyTotal,
          threadCount: threadCount,
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    DejavuThemeTokens tokens,
    DejavuTypography type, {
    required int cachedTotal,
    required int replyTotal,
    required int threadCount,
  }) {
    if (isRunning) {
      return InkWell(
        onTap: onOpenAiTab,
        child: Row(
          children: <Widget>[
            AiStatusBreathingDot(
              running: true,
              size: 7,
              color: tokens.accentAi,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '正在编研人物画像',
                    style: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.accentAi,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    runningHeadline.isNotEmpty ? runningHeadline : '查看实时流式轨迹 →',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.metaMono.copyWith(
                      fontSize: 11,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(FLucideIcons.chevronRight, size: 15, color: tokens.accentAi),
          ],
        ),
      );
    }

    if (profileArtifact != null &&
        profileArtifact!.payload.summaryMd.trim().isNotEmpty) {
      final oneLiner = profileArtifact!.payload.portraitOneLiner.isNotEmpty
          ? profileArtifact!.payload.portraitOneLiner
          : ForumResearchAgent.extractPortraitOneLiner(
              profileArtifact!.payload.summaryMd,
            );
      return InkWell(
        key: const Key('member_overview_ai_open_profile'),
        onTap: onOpenAiTab,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      FLucideIcons.sparkles,
                      size: 13,
                      color: tokens.accentAi,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'AI 人物侧写',
                      style: type.microCaps.copyWith(color: tokens.accentAi),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    if (newPostsSinceProfile > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.accentAiSoft,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rXs,
                          ),
                          border: Border.all(color: tokens.accentAiBorder),
                        ),
                        child: Text(
                          '+$newPostsSinceProfile 新发言',
                          style: type.metaMono.copyWith(
                            fontSize: 10,
                            color: tokens.accentAi,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (cachedTotal > 0)
                      Text(
                        '$cachedTotal 楼 · 跨 $threadCount 帖',
                        style: type.metaMono.copyWith(
                          fontSize: 10.5,
                          color: tokens.inkMuted,
                        ),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              oneLiner.isNotEmpty ? oneLiner : '已生成人物画像，点击展开全文与追问。',
              style: type.sectionHeading.copyWith(
                fontSize: 14.5,
                height: 1.48,
                color: tokens.inkPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '查看全文、溯源原话与多轮追问',
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.accentAi,
                    ),
                  ),
                ),
                Icon(FLucideIcons.arrowRight, size: 13, color: tokens.accentAi),
              ],
            ),
          ],
        ),
      );
    }

    // Un-generated state
    final sampleDesc = stats == null
        ? '正在汇总本地发言缓存…'
        : cachedTotal > 0
        ? '本地已缓存 $cachedTotal 条发言（含 $replyTotal 条回帖 · 跨 $threadCount 帖）'
        : '本地暂无该成员缓存发言，仍可尝试结合远端主题生成侧写';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        FLucideIcons.sparkles,
                        size: 13,
                        color: tokens.accentAi,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'AI 人物画像',
                        style: type.microCaps.copyWith(color: tokens.accentAi),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    sampleDesc,
                    style: type.quoteBody.copyWith(
                      fontSize: 12.5,
                      color: tokens.inkSecondary,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            if (hasLlmConfigured)
              AiEffortSplitActionButton(
                selected: selectedEffort,
                isLocalOverride: isLocalEffortOverride,
                effortKey: const Key('member_overview_effort_selector'),
                actionKey: const Key('member_overview_generate_profile'),
                label: '生成画像',
                icon: FLucideIcons.sparkles,
                compact: true,
                variant: EditorialButtonVariant.ai,
                onEffortChanged: onEffortChanged,
                onPressed: onGenerate,
              )
            else
              EditorialButton(
                key: const Key('member_overview_configure_ai'),
                label: '配置 AI 引擎',
                icon: FLucideIcons.slidersHorizontal,
                compact: true,
                variant: EditorialButtonVariant.subtle,
                onPressed: onOpenSettings,
              ),
          ],
        ),
      ],
    );
  }
}

/// Zero-token local behavioral baseline card in Overview tab:
/// active boards, OP / opReply / otherReply breakdown, median chars,
/// and minimalist 24h circadian rhythm micro-bar strip.
class MemberLocalStatsCard extends StatelessWidget {
  const MemberLocalStatsCard({required this.stats, this.onTapBoard, super.key});

  final MemberActivityStats stats;
  final ValueChanged<String>? onTapBoard;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    final total = stats.cachedTotalPosts;
    final peakHour = _findPeakHour(stats.hourlyCounts);
    final maxHourCount = stats.hourlyCounts.fold<int>(0, math.max);

    return DejavuSurface(
      key: const Key('member_local_stats_card'),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: <Widget>[
              _StatPill(
                label: '主题首楼',
                value: '${stats.starterOpCount}',
                accent: true,
              ),
              _StatPill(label: '楼主自回', value: '${stats.opReplyCount}'),
              _StatPill(label: '他帖回帖', value: '${stats.otherReplyCount}'),
              _StatPill(label: '中位字数', value: '${stats.medianChars}字'),
              if (stats.totalReplyCount > 0)
                _StatPill(
                  label: '引用互动',
                  value: '${(stats.quoteReplyRatio * 100).round()}%',
                ),
            ],
          ),
          if (stats.boardBreakdown.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Divider(height: 1, color: tokens.borderSubtle),
            const SizedBox(height: 10),
            Text(
              '活跃版块分布',
              style: type.metaMono.copyWith(
                fontSize: 10.5,
                color: tokens.inkMuted,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final b in stats.boardBreakdown.take(5))
                  InkWell(
                    onTap: onTapBoard == null
                        ? null
                        : () => onTapBoard!(b.boardId),
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.bgSubtle,
                        borderRadius: BorderRadius.circular(
                          DejavuThemeTokens.rXs,
                        ),
                        border: Border.all(color: tokens.borderSubtle),
                      ),
                      child: Text(
                        '${b.boardName} · ${b.totalPosts}',
                        style: type.metaMono.copyWith(
                          fontSize: 11,
                          color: tokens.inkPrimary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (total > 0 && maxHourCount > 0) ...<Widget>[
            const SizedBox(height: 12),
            Divider(height: 1, color: tokens.borderSubtle),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '24h 发言节律',
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
                if (peakHour != null)
                  Text(
                    '峰值 ${peakHour.toString().padLeft(2, '0')}:00',
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.accentPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 28,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  for (var h = 0; h < 24; h++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 0.75),
                        child: Container(
                          height: stats.hourlyCounts[h] == 0
                              ? 2
                              : (4 +
                                    24 *
                                        (stats.hourlyCounts[h] / maxHourCount)),
                          decoration: BoxDecoration(
                            color: h == peakHour
                                ? tokens.accentPrimary
                                : stats.hourlyCounts[h] == 0
                                ? tokens.borderSubtle
                                : tokens.inkSecondary.withValues(alpha: 0.52),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(1.5),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 3),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                for (final mark in const <String>['00', '06', '12', '18', '23'])
                  Text(
                    mark,
                    style: type.metaMono.copyWith(
                      fontSize: 9.5,
                      color: tokens.inkMuted,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static int? _findPeakHour(List<int> counts) {
    if (counts.length != 24) return null;
    int? bestHour;
    var bestCount = 0;
    for (var h = 0; h < 24; h++) {
      if (counts[h] > bestCount) {
        bestCount = counts[h];
        bestHour = h;
      }
    }
    return bestHour;
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.label,
    required this.value,
    this.accent = false,
  });

  final String label;
  final String value;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          value,
          style: type.metaMono.copyWith(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: accent ? tokens.accentPrimary : tokens.inkPrimary,
          ),
        ),
        Text(
          label,
          style: type.metaMono.copyWith(fontSize: 10, color: tokens.inkMuted),
        ),
      ],
    );
  }
}

/// Docked evidence bar shown above the AI Profile composer whenever a `[P#]` or
/// `[T#]` citation chip is tapped.
class MemberDockedEvidenceBar extends StatelessWidget {
  const MemberDockedEvidenceBar({
    required this.citation,
    required this.onClose,
    super.key,
  });

  final EditorialCitationData citation;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final (fg, soft, border) = resolveCitationColors(tokens, citation.voice);

    // Split optional quoted context line (`↪ ...`) from body excerpt
    String? quoteLine;
    var bodyExcerpt = citation.excerpt.trim();
    if (bodyExcerpt.startsWith('↪ ')) {
      final nl = bodyExcerpt.indexOf('\n');
      if (nl > 0) {
        quoteLine = bodyExcerpt.substring(0, nl).trim();
        bodyExcerpt = bodyExcerpt.substring(nl + 1).trim();
      }
    }

    return Container(
      key: Key('member_evidence_dock_${citation.key}'),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(
          top: BorderSide(color: tokens.accentAiBorder, width: 1.5),
          left: BorderSide(color: fg, width: 2.5),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 1.5,
                ),
                decoration: BoxDecoration(
                  color: soft,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                  border: Border.all(color: border),
                ),
                child: Text(
                  '[${citation.key}]',
                  style: type.metaMono.copyWith(
                    fontSize: 10.5,
                    color: fg,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (citation.meta.isNotEmpty) ...<Widget>[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    citation.meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
              ] else
                const Spacer(),
              InkWell(
                key: const Key('member_evidence_dock_close'),
                onTap: onClose,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(FLucideIcons.x, size: 14, color: tokens.inkMuted),
                ),
              ),
            ],
          ),
          if (citation.title.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              citation.title.trim(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.uiLabel.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: tokens.inkPrimary,
              ),
            ),
          ],
          if (quoteLine != null && quoteLine.isNotEmpty) ...<Widget>[
            const SizedBox(height: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: tokens.bgSubtle,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
              ),
              child: Text(
                quoteLine,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.metaMono.copyWith(
                  fontSize: 11,
                  color: tokens.inkSecondary,
                ),
              ),
            ),
          ],
          if (bodyExcerpt.isNotEmpty) ...<Widget>[
            const SizedBox(height: 5),
            Text(
              bodyExcerpt,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: type.quoteBody.copyWith(
                fontSize: 12,
                color: tokens.inkSecondary,
                height: 1.48,
              ),
            ),
          ],
          if (citation.onPrimaryAction != null) ...<Widget>[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: EditorialButton(
                key: const Key('member_evidence_dock_jump'),
                label: citation.primaryActionLabel.isNotEmpty
                    ? citation.primaryActionLabel
                    : '前往原楼 →',
                compact: true,
                variant: citation.voice == EditorialCitationVoice.thread
                    ? EditorialButtonVariant.primary
                    : EditorialButtonVariant.ai,
                onPressed: () {
                  onClose();
                  citation.onPrimaryAction!.call();
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Hairline-separated editorial row for Tab 3 (`本地发言`).
class MemberCachedPostRow extends StatelessWidget {
  const MemberCachedPostRow({
    required this.post,
    required this.onTap,
    super.key,
  });

  final CachedMemberPost post;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final isStarterOp = post.role == MemberPostRole.starterOp;
    final floorNum = post.floor != null && post.floor! > 0
        ? '#${post.floor}'
        : '';
    final roleLabel = isStarterOp
        ? '楼主 ${floorNum.isEmpty ? '#1' : floorNum}'
        : (post.role == MemberPostRole.opReply
              ? '楼主回 $floorNum'
              : '回帖 $floorNum');

    return InkWell(
      key: Key('member_cached_post_${post.postId}'),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: 7,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: isStarterOp
                        ? tokens.accentPrimarySoft
                        : tokens.bgSubtle,
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                    border: Border.all(
                      color: isStarterOp
                          ? tokens.accentPrimaryBorder
                          : tokens.borderSubtle,
                    ),
                  ),
                  child: Text(
                    roleLabel.trim(),
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: isStarterOp
                          ? tokens.accentPrimary
                          : tokens.inkSecondary,
                    ),
                  ),
                ),
                Text(
                  post.boardName,
                  style: type.metaMono.copyWith(
                    fontSize: 10.5,
                    color: tokens.inkMuted,
                  ),
                ),
                Text(
                  '· ${formatRelativeMoment(post.postedAt)}',
                  style: type.metaMono.copyWith(
                    fontSize: 10.5,
                    color: tokens.inkMuted,
                  ),
                ),
                if (post.imageCount > 0)
                  Text(
                    '· ${post.imageCount}图',
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.inkMuted,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              post.threadTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.uiLabel.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: tokens.inkSecondary,
              ),
            ),
            if (post.quotedExcerpt != null &&
                post.quotedExcerpt!.isNotEmpty) ...<Widget>[
              const SizedBox(height: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: tokens.bgSubtle,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
                ),
                child: Text(
                  '↪ ${post.quotedAuthor != null ? '@${post.quotedAuthor}：' : ''}${post.quotedExcerpt}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.metaMono.copyWith(
                    fontSize: 11,
                    color: tokens.inkMuted,
                  ),
                ),
              ),
            ],
            if (post.plainText.isNotEmpty) ...<Widget>[
              const SizedBox(height: 5),
              Text(
                post.plainText,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: type.readingBody.copyWith(
                  fontSize: (type.bodyFontSize - 1.5).clamp(13.0, 16.0),
                  height: 1.55,
                  color: tokens.inkPrimary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
