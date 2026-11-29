import 'package:forum_core/forum_core.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

final class UserIdentity {
  const UserIdentity({required this.userId, required this.username});

  final String userId;
  final String username;
}

/// Inspects HTML responses for Cloudflare challenges and Discuz! login state.
abstract final class PageGuard {
  static final RegExp _uidPattern = RegExp(r'[?&]uid=(\d+)');

  static bool isCloudflareChallenge(String html) {
    return html.contains('cf_chl_opt') ||
        html.contains('challenges.cloudflare.com');
  }

  static UserIdentity? identityFromDocument(dom.Document document) {
    final umenu = document.querySelector('div#umenu');
    if (umenu != null) {
      final profileLink = umenu.querySelector('a[href*="space.php?uid="]');
      if (profileLink != null) {
        final href = profileLink.attributes['href'] ?? '';
        final uid = _uidPattern.firstMatch(href)?.group(1);
        final username = profileLink.text.trim();
        if (uid != null && username.isNotEmpty) {
          return UserIdentity(userId: uid, username: username);
        }
      }
    }
    return null;
  }

  /// Extracts an attachment denial while preserving the shared login guard.
  static String? attachmentMessage(String html) {
    final inspected = inspect(html);
    final alert = inspected.document.querySelector(
      '[class^="alert_"], [class*=" alert_"], #messagetext, .showmessage',
    );
    final message = alert?.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (message == null || message.isEmpty) return null;
    if (inspected.identity == null &&
        RegExp(r'(?:请先|尚未|没有|未|重新)登[录陆]|登录后').hasMatch(message)) {
      throw const AuthRequiredException();
    }
    return String.fromCharCodes(message.runes.take(240));
  }

  /// Validates [html] and returns parsed [dom.Document] plus authenticated [UserIdentity].
  /// Throws [ChallengeRequiredException] or [AuthRequiredException] when blocked.
  static ({dom.Document document, UserIdentity? identity}) inspect(
    String html, {
    bool requireAuth = true,
  }) {
    if (isCloudflareChallenge(html)) {
      throw const ChallengeRequiredException();
    }
    final document = html_parser.parse(html);
    final identity = identityFromDocument(document);
    if (identity != null) return (document: document, identity: identity);
    final umenu = document.querySelector('div#umenu');
    if (umenu != null) {
      final loginLink = umenu.querySelector(
        'a[href*="logging.php?action=login"]',
      );
      if (loginLink != null && requireAuth) {
        throw const AuthRequiredException();
      }
    }

    if (requireAuth) {
      final loginForm = document.querySelector(
        'form[action*="logging.php?action=login"]',
      );
      if (loginForm != null) {
        throw const AuthRequiredException();
      }
    }
    return (document: document, identity: null);
  }
}
