import 'package:forum_core/forum_core.dart';
import 'package:html/parser.dart' as html_parser;

import 'page_guard.dart';

/// Parses the Discuz! 7.2 login page and its AJAX login responses.
abstract final class DiscuzLoginFormParser {
  static final RegExp _formhashPattern = RegExp(
    r'name="formhash"\s+value="([0-9a-fA-F]{8})"',
  );
  static final RegExp _sidPattern = RegExp(r'name="sid"\s+value="([^"]+)"');
  static final RegExp _captchaMarkers = RegExp(
    r'name="seccodeverify"|seccodeverify_logging|logging\.php\?action=seccode',
    caseSensitive: false,
  );
  static final RegExp _remainingAttempts = RegExp(r'还可以尝试\s*(\d+)\s*次');
  static final RegExp _captchaResponse = RegExp(
    r'验证码|seccodeverify|seccode_invalid',
    caseSensitive: false,
  );
  static final RegExp _loginStrike = RegExp(
    r'登录失败次数过多|登录尝试次数过多|login_strike|15\s*分钟后',
    caseSensitive: false,
  );

  static LoginForm parse(String html) {
    if (PageGuard.isCloudflareChallenge(html)) {
      throw const ChallengeRequiredException();
    }
    final document = html_parser.parse(html);
    final form =
        document.querySelector('form[action*="logging.php?action=login"]') ??
        document.querySelector('#loginform');
    final select =
        form?.querySelector('select#questionid') ??
        form?.querySelector('select[name="questionid"]') ??
        document.querySelector('select#questionid');
    final questions = <SecurityQuestion>[];
    if (select != null) {
      for (final option in select.querySelectorAll('option')) {
        final id = int.tryParse(option.attributes['value']?.trim() ?? '');
        final label = option.text.trim();
        if (id != null && label.isNotEmpty) {
          questions.add(SecurityQuestion(id: id, label: label));
        }
      }
    }
    return LoginForm(
      formhash: _formhashPattern.firstMatch(html)?.group(1) ?? '',
      sid: _sidPattern.firstMatch(html)?.group(1) ?? '',
      questions: List<SecurityQuestion>.unmodifiable(questions),
      captchaRequired: _captchaMarkers.hasMatch(html),
    );
  }

  /// Remaining attempts advertised by 4D4Y's login failure message, if any.
  static int? remainingAttempts(String html) {
    final value = _remainingAttempts.firstMatch(html)?.group(1);
    return value == null ? null : int.tryParse(value);
  }

  static bool requiresCaptchaResponse(String html) =>
      _captchaResponse.hasMatch(html);

  static bool isLoginStrike(String html) => _loginStrike.hasMatch(html);
}
