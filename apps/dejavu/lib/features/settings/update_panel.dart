import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_update/app_update.dart';
import '../../core/providers.dart';
import 'update_widgets.dart';

String formatUpdateBytes(num bytes) {
  if (bytes < 1000) return '${bytes.round()} B';
  if (bytes < 1000000) return '${(bytes / 1000).toStringAsFixed(1)}\u00a0KB';
  return '${(bytes / 1000000).toStringAsFixed(1)}\u00a0MB';
}

String _short(String hash) => '${hash.substring(0, 4)}…${hash.substring(60)}';

class UpdatePanel extends ConsumerStatefulWidget {
  const UpdatePanel({super.key});
  @override
  ConsumerState<UpdatePanel> createState() => _UpdatePanelState();
}

class _UpdatePanelState extends ConsumerState<UpdatePanel> {
  int _taps = 0;
  DateTime _lastTap = DateTime.fromMillisecondsSinceEpoch(0);
  String? _linkNotice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(appUpdateProvider).initialize());
    });
  }

  void _unlock() {
    final now = DateTime.now();
    if (now.difference(_lastTap) > const Duration(seconds: 2)) _taps = 0;
    _lastTap = now;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _taps++);
    if (_taps >= 5) {
      _taps = 0;
      unawaited(HapticFeedback.mediumImpact());
      ref.read(appSettingsProvider.notifier).setDeveloperDebug(true);
    }
  }

  Future<void> _open(Uri url, {bool copy = false}) async {
    String? notice;
    try {
      if (copy) {
        await Clipboard.setData(ClipboardData(text: url.toString()));
        notice = '已复制发行页链接';
      } else if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        notice = '无法打开浏览器，请复制链接。';
      }
    } catch (_) {
      notice = '操作失败，请重试。';
    }
    if (mounted) setState(() => _linkNotice = notice);
  }

  Widget _status(AppUpdate u) {
    final t = DejavuThemeTokens.of(context);
    final (label, color) = switch (u.phase) {
      UpdatePhase.unchecked => ('尚未检查', t.inkMuted),
      UpdatePhase.checking => ('检查中', t.semanticPositive),
      UpdatePhase.latest => ('已是最新', t.semanticPositive),
      UpdatePhase.skipped => ('已忽略', t.inkMuted),
      UpdatePhase.available => ('发现 ${u.badge}', t.semanticPositive),
      UpdatePhase.downloading => (u.downloadLabel, t.semanticPositive),
      UpdatePhase.verifying => ('校验中', t.semanticPositive),
      UpdatePhase.verifyFailed => ('校验失败', t.semanticDanger),
      UpdatePhase.ready => ('已校验就绪', t.semanticPositive),
      UpdatePhase.permissionRequired => ('需要授权', t.semanticWarning),
      UpdatePhase.installing => ('等待系统安装', t.semanticPositive),
    };
    return UpdateStamp(label, color: color);
  }

  @override
  Widget build(BuildContext context) {
    final u = ref.watch(appUpdateProvider);
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final developer = ref.watch(
      appSettingsProvider.select((s) => s.developerDebugEnabled),
    );
    final rule = Divider(height: 17, thickness: 1, color: t.borderSubtle);
    final release = u.release;
    final date = release?.published?.toLocal().toString().split(' ').first;
    final apk = u.apk;
    final mono = type.metaMono.copyWith(color: t.inkMuted, fontSize: 11.5);
    return Stack(
      children: [
        DejavuSurface(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TactilePress(
                    child: InkWell(
                      key: const Key('developer_version'),
                      onTap: _unlock,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 40),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'Dejavu v${u.version}',
                                  style: type.metaMono.copyWith(
                                    color: t.inkPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                _status(u),
                                if (developer)
                                  UpdateStamp('开发者模式', color: t.inkSecondary),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${u.systemLabel} · GitHub Releases',
                              style: mono,
                            ),
                            if (!developer && _taps > 0)
                              Text('再点击 ${5 - _taps} 次解锁开发者调试', style: mono),
                          ],
                        ),
                      ),
                    ),
                  ),
                  _action(
                    '检查更新',
                    u.busy ? null : u.check,
                    icon: FLucideIcons.refreshCw,
                  ),
                ],
              ),
              if (u.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _box(
                    t.semanticDangerSoft,
                    t.semanticDangerBorder,
                    Text(
                      u.error!,
                      style: type.uiLabel.copyWith(color: t.semanticDanger),
                    ),
                  ),
                ),
              if (u.phase == UpdatePhase.skipped)
                Align(
                  alignment: Alignment.centerLeft,
                  child: UpdateButton(
                    label: '查看 ${release!.label}',
                    textOnly: true,
                    onTap: u.reveal,
                  ),
                )
              else if (release != null && u.phase != UpdatePhase.checking) ...[
                rule,
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(
                      'v${u.version} → ${release.label}',
                      style: type.metaMono.copyWith(
                        color: t.semanticPositive,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      children: [
                        if (date != null) Text(date, style: mono),
                        if (apk != null)
                          Text(
                            '${apk.abi ?? '通用'} · ${formatUpdateBytes(apk.size)}',
                            style: mono,
                          ),
                      ],
                    ),
                  ],
                ),
                ReleaseNotes(release.notes, key: ValueKey(release)),
                const SizedBox(height: 6),
                _actions(u),
                if (_linkNotice != null) Text(_linkNotice!, style: mono),
              ],
              rule,
              InkWell(
                onTap: () => u.setAutoCheck(!u.autoCheckUpdates),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 40),
                  child: Row(
                    children: [
                      Expanded(child: Text('启动时静默检查更新', style: type.uiLabel)),
                      const SizedBox(width: 8),
                      EditorialSwitch(
                        value: u.autoCheckUpdates,
                        onChanged: u.setAutoCheck,
                        activeColor: t.semanticPositive,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (u.phase == UpdatePhase.checking ||
            u.phase == UpdatePhase.downloading)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 2,
            child: EditorialAiHairline(
              phase: EditorialAiProgressPhase.tooling,
              color: t.semanticPositive,
              determinateProgress: u.phase == UpdatePhase.downloading
                  ? u.fraction
                  : null,
            ),
          ),
      ],
    );
  }

  Widget _action(
    String label,
    VoidCallback? tap, {
    IconData? icon,
    bool ghost = false,
  }) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 40, minWidth: 40),
    child: EditorialButton(
      label: label,
      onPressed: tap,
      icon: icon,
      compact: true,
      variant: ghost
          ? EditorialButtonVariant.ghost
          : EditorialButtonVariant.subtle,
    ),
  );

  Widget _box(Color bg, Color border, Widget child) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: bg,
      border: Border.all(color: border),
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
    ),
    child: child,
  );

  Widget _actions(AppUpdate u) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final release = u.release!;
    final url = release.htmlUrl;
    final skip = _action('忽略此版本', u.busy ? null : u.skip, ghost: true);
    final copy = _action('复制链接', () => _open(url, copy: true));
    final muted = type.metaMono.copyWith(fontSize: 11, color: t.inkMuted);
    if (!u.android) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              UpdateButton(
                label: '前往 GitHub Release (${release.label})',
                icon: FLucideIcons.externalLink,
                onTap: () => _open(url),
              ),
              copy,
              skip,
            ],
          ),
          Text('Linux 桌面端仅提供版本检查与发行页直达', style: muted),
        ],
      );
    }
    final apk = u.apk;
    final available = u.phase == UpdatePhase.available;
    final progress = u.progress;
    final hash = u.fingerprint;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (apk == null)
          Text('未找到适合本机的安装包，请查看发行页。', style: muted)
        else if (u.phase == UpdatePhase.downloading)
          _box(
            t.bgSubtle,
            t.borderSubtle,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${formatUpdateBytes(progress?.receivedBytes ?? 0)} / ${formatUpdateBytes(apk.size)} · ${formatUpdateBytes(progress?.bytesPerSecond ?? 0)}/s',
                  style: type.metaMono,
                ),
                const SizedBox(height: 6),
                ColoredBox(
                  color: t.borderSubtle,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: u.fraction ?? 0,
                      child: Container(height: 2, color: t.semanticPositive),
                    ),
                  ),
                ),
              ],
            ),
          )
        else if (u.phase == UpdatePhase.verifying)
          Text('正在校验 SHA-256 摘要… ${_short(hash!)}', style: type.metaMono)
        else if (u.phase == UpdatePhase.permissionRequired)
          _box(
            t.semanticWarningSoft,
            t.semanticWarningBorder,
            Text(
              '请开启「允许安装未知应用」。返回后将自动继续安装，无需重新下载。',
              style: type.uiLabel.copyWith(color: t.semanticWarning),
            ),
          )
        else if (u.phase == UpdatePhase.ready)
          _box(
            t.semanticPositiveSoft,
            t.semanticPositiveBorder,
            Row(
              children: [
                Icon(FLucideIcons.check, size: 15, color: t.semanticPositive),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'SHA-256 校验通过 · ${_short(hash!)}',
                    style: type.metaMono.copyWith(color: t.semanticPositive),
                  ),
                ),
              ],
            ),
          ),
        if (!available || apk == null) const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            if (apk != null &&
                (available || u.phase == UpdatePhase.verifyFailed))
              UpdateButton(
                label: available
                    ? '下载并安装 (${formatUpdateBytes(apk.size)})'
                    : '重新下载',
                icon: FLucideIcons.arrowUp,
                onTap: () async {
                  await u.download();
                  if (mounted &&
                      ModalRoute.isCurrentOf(context) == true &&
                      WidgetsBinding.instance.lifecycleState ==
                          AppLifecycleState.resumed &&
                      u.phase == UpdatePhase.ready) {
                    await u.install();
                  }
                },
              ),
            if (u.phase == UpdatePhase.downloading) _action('取消下载', u.cancel),
            if (u.phase == UpdatePhase.permissionRequired)
              UpdateButton(label: '前往系统设置授权', onTap: u.openSettings),
            if (u.phase == UpdatePhase.ready)
              UpdateButton(label: '立即安装 ${release.label}', onTap: u.install),
            _action(
              available && apk != null ? '浏览器' : '浏览器下载',
              () => _open(url),
              icon: FLucideIcons.externalLink,
            ),
            if (_linkNotice != null) copy,
          ],
        ),
        if (available || u.phase == UpdatePhase.verifyFailed)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (apk != null) Text('GitHub 直连 · SHA-256 校验', style: muted),
              skip,
            ],
          ),
      ],
    );
  }
}
