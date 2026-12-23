/// Login form metadata parsed from the forum's login page.
library;

/// One security question option from the login page's `questionid` select.
final class SecurityQuestion {
  const SecurityQuestion({required this.id, required this.label});

  final int id;
  final String label;

  @override
  bool operator ==(Object other) =>
      other is SecurityQuestion && other.id == id && other.label == label;

  @override
  int get hashCode => Object.hash(id, label);

  @override
  String toString() => 'SecurityQuestion($id, $label)';
}

/// Login page state needed to submit credentials without hardcoded question IDs.
final class LoginForm {
  const LoginForm({
    this.formhash = '',
    this.sid = '',
    this.questions = const <SecurityQuestion>[],
    this.captchaRequired = false,
  });

  final String formhash;
  final String sid;
  final List<SecurityQuestion> questions;
  final bool captchaRequired;

  /// Questions a user can actually choose (id 0 means "no security question").
  List<SecurityQuestion> get selectableQuestions =>
      questions.where((question) => question.id > 0).toList(growable: false);
}

/// Optional adapter capability for fetching login page options before login.
abstract interface class LoginFormAdapter {
  Future<LoginForm> fetchLoginForm();
}
