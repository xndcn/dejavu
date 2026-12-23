/// Optional adapter capability for completing an anti-bot challenge in an
/// embedded browser and importing the resulting clearance cookies.
library;

abstract interface class ChallengeBrowserAdapter {
  /// Page opened in the embedded challenge browser.
  Uri get challengeWebUri;

  /// Imports only anti-bot clearance cookies (never the forum session cookies)
  /// obtained after the user completes a challenge.
  Future<void> importChallengeCookies(Map<String, String> cookies);
}
