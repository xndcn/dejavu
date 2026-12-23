import 'dart:async';
import 'dart:developer' show Timeline;

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/providers.dart';
import '../../core/window_chrome.dart';
import '../../core/wordmark.dart';
import 'challenge_browser.dart';

enum _ChallengeRetry { none, login, questions, restore }

/// Quiet architectural login screen with cache-racing session restore.
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({
    required this.onAuthenticated,
    super.key,
    this.sessionExpired = false,
  });

  final VoidCallback onAuthenticated;
  final bool sessionExpired;

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _answerController = TextEditingController();

  bool _restoring = false;
  bool _submitting = false;
  bool _showSecurityQuestion = false;
  bool _loadingQuestions = false;
  bool _questionsLoaded = false;
  bool _obscurePassword = true;
  bool _navigated = false;
  bool _observedExpired = false;
  String? _errorMessage;
  String? _questionLoadError;
  bool _challengeRequired = false;
  ChallengeKind _challengeKind = ChallengeKind.cloudflare;
  _ChallengeRetry _challengeRetry = _ChallengeRetry.none;
  int _questionId = 0;
  List<SecurityQuestion> _questions = const <SecurityQuestion>[];
  StreamSubscription<SessionState>? _sessionSub;

  @override
  void initState() {
    super.initState();
    _usernameController.addListener(_onFieldChanged);
    _passwordController.addListener(_onFieldChanged);
    _answerController.addListener(_onFieldChanged);

    final adapter = ref.read(forumAdapterProvider);
    _sessionSub = adapter.sessionChanges.listen((state) {
      if (state == SessionState.expired) {
        _observedExpired = true;
      }
    });

    if (!widget.sessionExpired) {
      _restoring = true;
      unawaited(_attemptRestoreWithCacheRace());
    }
  }

  @override
  void dispose() {
    unawaited(_sessionSub?.cancel());
    _usernameController.dispose();
    _passwordController.dispose();
    _answerController.dispose();
    super.dispose();
  }

  void _onFieldChanged() {
    if (!_challengeRequired && _errorMessage != null) {
      setState(() => _errorMessage = null);
    } else {
      setState(() {});
    }
  }

  void _showChallenge(
    String message, {
    _ChallengeRetry retry = _ChallengeRetry.none,
    ChallengeKind kind = ChallengeKind.cloudflare,
  }) {
    setState(() {
      _restoring = false;
      _submitting = false;
      _loadingQuestions = false;
      _questionLoadError = null;
      _challengeRequired = true;
      _challengeKind = kind;
      _challengeRetry = retry;
      _errorMessage = message;
    });
  }

  void _clearChallenge() {
    _challengeRequired = false;
    _challengeKind = ChallengeKind.cloudflare;
    _challengeRetry = _ChallengeRetry.none;
  }

  Future<void> _retryAfterChallenge() async {
    final retry = _challengeRetry;
    setState(() {
      _clearChallenge();
      _errorMessage = null;
    });
    switch (retry) {
      case _ChallengeRetry.login:
        if (_canSubmit) {
          await _submit();
        } else if (mounted) {
          setState(() => _errorMessage = '请补全用户名、密码和安全提问答案后重试');
        }
      case _ChallengeRetry.questions:
        await _loadSecurityQuestions();
      case _ChallengeRetry.restore:
        setState(() => _restoring = true);
        await _attemptRestoreWithCacheRace();
      case _ChallengeRetry.none:
        if (mounted) {
          setState(() => _errorMessage = '验证已完成，请重试登录');
        }
    }
  }

  Future<void> _openInAppChallenge() async {
    final repo = ref.read(forumRepositoryProvider);
    final result = await openChallengeBrowser(
      context,
      uri: repo.challengeWebUri,
    );
    if (!mounted || result == null) return;
    if (result.error != null && result.cookies.isEmpty) {
      setState(() {
        _challengeRequired = true;
        _errorMessage = result.error!;
      });
      return;
    }
    try {
      await repo.importChallengeCookies(result.cookies);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _challengeRequired = true;
        _errorMessage = '无法保存 Cloudflare 验证 Cookie，请重试';
      });
      return;
    }
    if (!mounted) return;
    if ((result.cookies['cf_clearance'] ?? '').isEmpty) {
      setState(() {
        _challengeRequired = true;
        _errorMessage = '未检测到 Cloudflare 验证 Cookie，请完成验证后重试，或改用系统浏览器';
      });
      return;
    }
    await _retryAfterChallenge();
  }

  Future<void> _openExternalChallenge() async {
    final uri = ref.read(forumRepositoryProvider).challengeWebUri;
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!mounted) return;
      setState(() {
        _errorMessage = opened
            ? '已在系统浏览器打开。完成验证后返回点击「重试」'
            : '无法打开系统浏览器，请手动访问 ${uri.host}';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = '无法打开系统浏览器，请手动访问 ${uri.host}');
    }
  }

  void _enterHomeOnce() {
    if (_navigated || !mounted) return;
    _navigated = true;
    if (_restoring) {
      setState(() => _restoring = false);
    }
    widget.onAuthenticated();
  }

  Future<void> _attemptRestoreWithCacheRace() async {
    final repo = ref.read(forumRepositoryProvider);

    void enterCachedBoard(String id) {
      final catalog = repo.catalog;
      final root = catalog.rootOf(id);
      ref.read(activeParentBoardProvider.notifier).set(root);
      ref.read(activeSubforumIdProvider.notifier).set(root == id ? null : id);
      ref
          .read(activeSubforumNameProvider.notifier)
          .set(root == id ? null : catalog.label(id));
      _enterHomeOnce();
    }

    final visibleIds = ref.read(visibleRootBoardIdsProvider);
    final preferredRoot = visibleIds.isNotEmpty
        ? visibleIds.first
        : ref.read(activeParentBoardProvider);
    Timeline.instantSync('ForumEntry.start');
    final entry = repo.openEntry(
      preferredRoot,
      allowedRootIds: visibleIds.isNotEmpty ? visibleIds.toSet() : null,
    );
    final cachedBoard = entry.cachedBoard;
    unawaited(
      cachedBoard.then((id) {
        Timeline.instantSync(
          id == null ? 'ForumEntry.cacheMiss' : 'ForumEntry.cacheHit',
        );
        if (id != null && mounted && !_observedExpired && !_navigated) {
          enterCachedBoard(id);
        }
      }),
    );

    try {
      final session = await ref
          .read(currentSessionProvider.notifier)
          .restore(entry: entry);
      if (!mounted) return;
      if (session != null && !_observedExpired) {
        _enterHomeOnce();
        return;
      }
      setState(() => _restoring = false);
    } on NetworkException {
      if (!mounted) return;
      final cached = await cachedBoard;
      if (!mounted || _observedExpired || _navigated) return;
      if (cached != null) {
        enterCachedBoard(cached);
      } else {
        setState(() {
          _restoring = false;
          _errorMessage = '网络连接失败，请检查网络后重试';
        });
      }
    } on ChallengeRequiredException catch (error) {
      if (!mounted) return;
      _showChallenge(
        error.message,
        retry: _ChallengeRetry.restore,
        kind: error.kind,
      );
    } on ForumException catch (error) {
      if (!mounted) return;
      setState(() {
        _restoring = false;
        _challengeRequired = false;
        _errorMessage = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _restoring = false;
        _errorMessage = '会话恢复失败，请重新登录';
      });
    } finally {
      Timeline.instantSync('ForumEntry.restoreFinished');
    }
  }

  bool get _canSubmit =>
      !_submitting &&
      _usernameController.text.isNotEmpty &&
      _passwordController.text.isNotEmpty &&
      (_questionId == 0 || _answerController.text.trim().isNotEmpty);

  Future<void> _loadSecurityQuestions() async {
    if (_loadingQuestions) return;
    setState(() {
      _loadingQuestions = true;
      _questionLoadError = null;
    });
    try {
      final form = await ref.read(forumRepositoryProvider).fetchLoginForm();
      if (!mounted) return;
      setState(() {
        _questions = form.questions;
        _questionsLoaded = true;
        _loadingQuestions = false;
        if (form.captchaRequired) {
          _challengeRequired = true;
          _challengeKind = ChallengeKind.loginCaptcha;
          _challengeRetry = _ChallengeRetry.questions;
          _errorMessage = '登录页要求图形验证码，请稍后重试（连续失败冷却后会自动消失）';
        }
      });
    } on ChallengeRequiredException catch (error) {
      if (!mounted) return;
      _showChallenge(
        error.message,
        retry: _ChallengeRetry.questions,
        kind: error.kind,
      );
    } on ForumException catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingQuestions = false;
        _questionLoadError = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingQuestions = false;
        _questionLoadError = '无法读取安全提问列表，请检查网络后重试';
      });
    }
  }

  void _toggleSecurityQuestion() {
    final next = !_showSecurityQuestion;
    setState(() => _showSecurityQuestion = next);
    if (next && !_questionsLoaded && !_loadingQuestions) {
      unawaited(_loadSecurityQuestions());
    }
  }

  Future<void> _pickSecurityQuestion() async {
    final picked = await showEditorialAdaptiveSheet<int>(
      context: context,
      builder: (sheetContext, isDialog) {
        final tokens = DejavuThemeTokens.of(sheetContext);
        final type = DejavuTypography.of(sheetContext);
        return DejavuSurface(
          borderRadius: DejavuThemeTokens.rLg,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text(
                    '安全提问',
                    style: type.sectionHeading.copyWith(fontSize: 16),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    icon: Icon(
                      FLucideIcons.x,
                      size: 18,
                      color: tokens.inkMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: <Widget>[
                      _questionOption(sheetContext, 0, '未启用安全提问'),
                      for (final question in _questions.where((q) => q.id > 0))
                        _questionOption(
                          sheetContext,
                          question.id,
                          question.label,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
    if (picked == null || !mounted) return;
    setState(() {
      _questionId = picked;
      if (picked == 0) _answerController.clear();
      if (!_challengeRequired) _errorMessage = null;
    });
  }

  Widget _questionOption(BuildContext context, int id, String label) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final selected = _questionId == id;
    return InkWell(
      key: Key('login_question_option_$id'),
      onTap: () => Navigator.of(context).pop(id),
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        decoration: BoxDecoration(
          color: selected ? tokens.accentPrimarySoft : Colors.transparent,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                label,
                style: type.uiLabel.copyWith(
                  fontSize: 13.5,
                  color: selected ? tokens.accentPrimary : tokens.inkPrimary,
                ),
              ),
            ),
            if (selected)
              Icon(FLucideIcons.check, size: 15, color: tokens.accentPrimary),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() {
      _submitting = true;
      _challengeRequired = false;
      _challengeRetry = _ChallengeRetry.none;
      _errorMessage = null;
    });

    final repo = ref.read(forumRepositoryProvider);
    final questionId = _questionId;

    try {
      final result = await repo.login(
        LoginRequest(
          username: _usernameController.text,
          password: _passwordController.text,
          questionId: questionId,
          answer: questionId > 0 ? _answerController.text : '',
        ),
        ref.read(activeSubforumIdProvider) ??
            ref.read(activeParentBoardProvider),
      );
      if (!mounted) return;
      unawaited(
        ref
            .read(currentSessionProvider.notifier)
            .setSession(result.session, entry: result.entry),
      );
      unawaited(HapticFeedback.lightImpact());
      _enterHomeOnce();
    } on ChallengeRequiredException catch (error) {
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      _showChallenge(
        error.message,
        retry: _ChallengeRetry.login,
        kind: error.kind,
      );
    } on ForumException catch (error) {
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      setState(() {
        _submitting = false;
        _challengeRequired = false;
        _errorMessage = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = '网络连接失败，请稍后重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final site = ref.watch(forumAdapterProvider).displayName;
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    if (_restoring) {
      return Scaffold(
        backgroundColor: tokens.bgCanvas,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              DejavuWordmark(
                size: 42,
                style: type.masthead.copyWith(fontSize: 30),
              ),
              const SizedBox(height: 16),
              const EditorialPulseSkeleton(width: 120, height: 3),
            ],
          ),
        ),
      );
    }

    final profile = DejavuLayoutProfile.of(context);
    final isDesktop = profile.isDesktopPlatform;

    return Scaffold(
      backgroundColor: tokens.bgCanvas,
      body: Column(
        children: <Widget>[
          if (isDesktop)
            DejavuDesktopLoginBar(
              onToggleTheme: () => ref
                  .read(appSettingsProvider.notifier)
                  .toggleThemeQuick(currentlyDark: tokens.isDark),
            ),
          Expanded(
            child: SafeArea(
              top: !isDesktop,
              child: Stack(
                children: <Widget>[
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final useLandscapeSplit =
                          profile.isShortViewport &&
                          constraints.maxWidth >= 640;
                      final securityNote = Row(
                        children: <Widget>[
                          Icon(
                            FLucideIcons.shieldCheck,
                            size: 13,
                            color: tokens.inkMuted,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '密码仅在内存中计算一次性摘要，绝不落盘存储',
                              style: type.metaMono.copyWith(fontSize: 11),
                            ),
                          ),
                        ],
                      );
                      final expiredBanner = widget.sessionExpired
                          ? const ClipRRect(
                              borderRadius: BorderRadius.all(
                                Radius.circular(DejavuThemeTokens.rSm),
                              ),
                              child: EditorialStatusBanner(
                                message: '登录状态已过期，请重新登录（已缓存阅读进度与 AI 摘要完好保留）',
                              ),
                            )
                          : null;

                      Widget buildFormCard({required bool compact}) {
                        return DejavuSurface(
                          elevated: true,
                          padding: EdgeInsets.all(compact ? 16 : 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              _fieldLabel('用户名', type, tokens),
                              SizedBox(height: compact ? 4 : 6),
                              TextField(
                                key: const Key('login_username'),
                                controller: _usernameController,
                                enabled: !_submitting,
                                textInputAction: TextInputAction.next,
                                style: type.uiLabel.copyWith(fontSize: 14.5),
                                decoration: _inputDecoration(
                                  tokens,
                                  hint: '$site 论坛账号',
                                ),
                              ),
                              SizedBox(height: compact ? 10 : 16),
                              _fieldLabel('密码', type, tokens),
                              SizedBox(height: compact ? 4 : 6),
                              TextField(
                                key: const Key('login_password'),
                                controller: _passwordController,
                                enabled: !_submitting,
                                obscureText: _obscurePassword,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) => _submit(),
                                style: type.uiLabel.copyWith(fontSize: 14.5),
                                decoration: _inputDecoration(
                                  tokens,
                                  hint: '输入密码',
                                  suffix: IconButton(
                                    onPressed: () => setState(
                                      () =>
                                          _obscurePassword = !_obscurePassword,
                                    ),
                                    icon: Icon(
                                      _obscurePassword
                                          ? FLucideIcons.eye
                                          : FLucideIcons.eyeOff,
                                      size: 16,
                                      color: tokens.inkMuted,
                                    ),
                                  ),
                                ),
                              ),
                              if (!compact) ...<Widget>[
                                const SizedBox(height: 8),
                                securityNote,
                              ],
                              SizedBox(height: compact ? 8 : 14),
                              InkWell(
                                onTap: _toggleSecurityQuestion,
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rXs,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  child: Row(
                                    children: <Widget>[
                                      Icon(
                                        _showSecurityQuestion
                                            ? FLucideIcons.chevronDown
                                            : FLucideIcons.chevronRight,
                                        size: 14,
                                        color: tokens.inkSecondary,
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          '账号启用了安全提问？（可选）',
                                          style: type.uiLabel.copyWith(
                                            fontSize: 12.5,
                                            color: tokens.inkSecondary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (_showSecurityQuestion) ...<Widget>[
                                const SizedBox(height: 10),
                                if (_loadingQuestions)
                                  Row(
                                    children: <Widget>[
                                      const EditorialPulseSkeleton(
                                        width: 150,
                                        height: 3,
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        '正在读取登录页安全提问…',
                                        style: type.uiLabel.copyWith(
                                          fontSize: 12,
                                          color: tokens.inkMuted,
                                        ),
                                      ),
                                    ],
                                  )
                                else if (_questionLoadError != null)
                                  Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: Text(
                                          _questionLoadError!,
                                          style: type.uiLabel.copyWith(
                                            fontSize: 12,
                                            color: tokens.semanticDanger,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      InkWell(
                                        key: const Key('login_questions_retry'),
                                        onTap: _loadSecurityQuestions,
                                        borderRadius: BorderRadius.circular(
                                          DejavuThemeTokens.rXs,
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 4,
                                          ),
                                          child: Text(
                                            '重试',
                                            style: type.uiLabel.copyWith(
                                              fontSize: 12,
                                              color: tokens.accentPrimary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  )
                                else if (_challengeRequired &&
                                    !_questionsLoaded)
                                  Text(
                                    '完成人机校验后重试读取安全提问',
                                    style: type.uiLabel.copyWith(
                                      fontSize: 12,
                                      color: tokens.inkMuted,
                                    ),
                                  )
                                else ...<Widget>[
                                  Builder(
                                    builder: (context) {
                                      String? selectedLabel;
                                      for (final question in _questions) {
                                        if (question.id == _questionId) {
                                          selectedLabel = question.label;
                                          break;
                                        }
                                      }
                                      final hasOptions = _questions.any(
                                        (question) => question.id > 0,
                                      );
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: <Widget>[
                                          InkWell(
                                            key: const Key(
                                              'login_question_select',
                                            ),
                                            onTap: _submitting
                                                ? null
                                                : _pickSecurityQuestion,
                                            borderRadius: BorderRadius.circular(
                                              DejavuThemeTokens.rSm,
                                            ),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                    vertical: 11,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: tokens.bgSubtle,
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      DejavuThemeTokens.rSm,
                                                    ),
                                                border: Border.all(
                                                  color: tokens.borderSubtle,
                                                ),
                                              ),
                                              child: Row(
                                                children: <Widget>[
                                                  Icon(
                                                    FLucideIcons.shieldCheck,
                                                    size: 15,
                                                    color: _questionId > 0
                                                        ? tokens.accentPrimary
                                                        : tokens.inkMuted,
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: Text(
                                                      _questionId > 0
                                                          ? (selectedLabel ??
                                                                '安全提问')
                                                          : (hasOptions
                                                                ? '选择安全提问'
                                                                : '未启用安全提问'),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: type.uiLabel
                                                          .copyWith(
                                                            fontSize: 13.5,
                                                            color:
                                                                _questionId > 0
                                                                ? tokens
                                                                      .inkPrimary
                                                                : tokens
                                                                      .inkMuted,
                                                          ),
                                                    ),
                                                  ),
                                                  Icon(
                                                    FLucideIcons.chevronDown,
                                                    size: 15,
                                                    color: tokens.inkMuted,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          if (_questionId > 0) ...<Widget>[
                                            const SizedBox(height: 8),
                                            TextField(
                                              key: const Key('login_answer'),
                                              controller: _answerController,
                                              enabled: !_submitting,
                                              textInputAction:
                                                  TextInputAction.done,
                                              onSubmitted: (_) => _submit(),
                                              style: type.uiLabel.copyWith(
                                                fontSize: 14.5,
                                              ),
                                              decoration: _inputDecoration(
                                                tokens,
                                                hint: '安全提问答案',
                                              ),
                                            ),
                                          ],
                                        ],
                                      );
                                    },
                                  ),
                                ],
                              ],
                              if (_challengeRequired) ...<Widget>[
                                SizedBox(height: compact ? 8 : 14),
                                _challengeCard(tokens, type),
                              ] else if (_errorMessage != null) ...<Widget>[
                                SizedBox(height: compact ? 8 : 14),
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: tokens.semanticDanger.withValues(
                                      alpha: 0.10,
                                    ),
                                    borderRadius: BorderRadius.circular(
                                      DejavuThemeTokens.rSm,
                                    ),
                                    border: Border.all(
                                      color: tokens.semanticDanger.withValues(
                                        alpha: 0.30,
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    _errorMessage!,
                                    style: type.uiLabel.copyWith(
                                      fontSize: 12.5,
                                      color: tokens.semanticDanger,
                                    ),
                                  ),
                                ),
                              ],
                              SizedBox(height: compact ? 12 : 20),
                              SizedBox(
                                height: compact ? 38 : 42,
                                child: EditorialButton(
                                  key: const Key('login_submit'),
                                  label: _submitting ? '正在登录…' : '登录 $site',
                                  icon: _submitting
                                      ? FLucideIcons.loader
                                      : FLucideIcons.arrowRight,
                                  onPressed: _canSubmit ? _submit : null,
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      if (useLandscapeSplit) {
                        return Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 12,
                            ),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 680),
                              child: Row(
                                key: const Key('login_landscape_split'),
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: <Widget>[
                                  Expanded(
                                    flex: 44,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        EditorialDatelineRule(
                                          leading: 'A QUIET READER FOR $site',
                                          trailing: 'EDITION',
                                        ),
                                        const SizedBox(height: 12),
                                        DejavuWordmark(
                                          size: 40,
                                          style: type.masthead.copyWith(
                                            fontSize: 30,
                                            letterSpacing: 1.0,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          '精装阅读 · 零后端 · AI 原生社区客户端',
                                          style: type.quoteBody.copyWith(
                                            fontSize: 12.5,
                                            color: tokens.inkMuted,
                                          ),
                                        ),
                                        const SizedBox(height: 14),
                                        securityNote,
                                        if (expiredBanner != null) ...<Widget>[
                                          const SizedBox(height: 12),
                                          expiredBanner,
                                        ],
                                        const SizedBox(height: 14),
                                        Text(
                                          'CLIENT-ONLY · ZERO BACKEND · LOCAL KEYSTORE',
                                          style: type.metaMono.copyWith(
                                            fontSize: 9.5,
                                            letterSpacing: 0.7,
                                            color: tokens.inkMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 24),
                                  Expanded(
                                    flex: 56,
                                    child: buildFormCard(compact: true),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }

                      return Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 32,
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 400),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                EditorialDatelineRule(
                                  leading: 'A QUIET READER FOR $site',
                                  trailing: 'EDITION',
                                ),
                                const SizedBox(height: 16),
                                DejavuWordmark(
                                  size: 50,
                                  style: type.masthead.copyWith(
                                    fontSize: 38,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '精装阅读 · 零后端 · AI 原生社区客户端',
                                  style: type.quoteBody.copyWith(
                                    fontSize: 13,
                                    color: tokens.inkMuted,
                                  ),
                                ),
                                const SizedBox(height: 22),
                                if (expiredBanner != null) ...<Widget>[
                                  expiredBanner,
                                  const SizedBox(height: 16),
                                ],
                                buildFormCard(compact: false),
                                const SizedBox(height: 18),
                                Center(
                                  child: Text(
                                    'CLIENT-ONLY · ZERO BACKEND · LOCAL KEYSTORE',
                                    style: type.metaMono.copyWith(
                                      fontSize: 10,
                                      letterSpacing: 0.9,
                                      color: tokens.inkMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  if (!isDesktop)
                    Positioned(
                      top: 8,
                      right: 12,
                      child: IconButton(
                        key: const Key('login_theme_toggle'),
                        tooltip: '切换主题',
                        onPressed: () => ref
                            .read(appSettingsProvider.notifier)
                            .toggleThemeQuick(currentlyDark: tokens.isDark),
                        icon: Icon(
                          tokens.isDark ? FLucideIcons.sun : FLucideIcons.moon,
                          size: 18,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _challengeCard(DejavuThemeTokens tokens, DejavuTypography type) {
    return Container(
      key: const Key('login_challenge_card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.semanticWarning.withValues(
          alpha: tokens.isDark ? 0.14 : 0.09,
        ),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        border: Border.all(
          color: tokens.semanticWarning.withValues(alpha: 0.30),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                FLucideIcons.shieldAlert,
                size: 16,
                color: tokens.semanticWarning,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _challengeKind == ChallengeKind.loginCaptcha
                      ? '论坛要求登录验证码'
                      : '论坛当前触发人机校验',
                  style: type.uiLabel.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: tokens.semanticWarning,
                  ),
                ),
              ),
            ],
          ),
          if (_errorMessage != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              _errorMessage!,
              style: type.uiLabel.copyWith(
                fontSize: 12.5,
                color: tokens.inkSecondary,
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (supportsInAppChallengeBrowser &&
              _challengeKind != ChallengeKind.loginCaptcha) ...<Widget>[
            SizedBox(
              height: 36,
              child: EditorialButton(
                key: const Key('login_challenge_in_app'),
                label: '在应用内完成验证',
                icon: FLucideIcons.shieldCheck,
                compact: true,
                onPressed: _submitting
                    ? null
                    : () => unawaited(_openInAppChallenge()),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              if (_challengeKind != ChallengeKind.loginCaptcha)
                EditorialButton(
                  key: const Key('login_challenge_browser'),
                  label: '在系统浏览器打开',
                  icon: FLucideIcons.externalLink,
                  variant: EditorialButtonVariant.subtle,
                  compact: true,
                  onPressed: () => unawaited(_openExternalChallenge()),
                ),
              EditorialButton(
                key: const Key('login_challenge_retry'),
                label: '重试',
                icon: FLucideIcons.refreshCw,
                variant: EditorialButtonVariant.ghost,
                compact: true,
                onPressed: () => unawaited(_retryAfterChallenge()),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _fieldLabel(
    String text,
    DejavuTypography type,
    DejavuThemeTokens tokens,
  ) {
    return Text(
      text,
      style: type.uiLabel.copyWith(fontSize: 12.5, color: tokens.inkSecondary),
    );
  }

  InputDecoration _inputDecoration(
    DejavuThemeTokens tokens, {
    required String hint,
    Widget? suffix,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: tokens.inkMuted, fontSize: 13.5),
      filled: true,
      fillColor: tokens.bgSubtle,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      suffixIcon: suffix,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        borderSide: BorderSide(color: tokens.borderSubtle),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        borderSide: BorderSide(color: tokens.borderSubtle),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
        borderSide: BorderSide(color: tokens.accentPrimary, width: 1.4),
      ),
    );
  }
}
