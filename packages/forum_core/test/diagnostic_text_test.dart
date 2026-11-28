import 'dart:convert';
import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

void main() {
  test('credentials are removed before limiting UTF-8 bytes', () {
    final sample = DiagnosticText.preview(
      'Cookie: session=private\npassword=hidden&formhash=nope Bearer token sk-project-secret ${'你😀' * 13000}',
    );
    for (final word in [
      'private',
      'hidden',
      'nope',
      'Bearer token',
      'sk-project',
    ]) {
      expect(sample, isNot(contains(word)));
    }
    expect(utf8.encode(sample).length, lessThanOrEqualTo(65536));
    expect(sample, isNot(contains('�')));
    expect(ForumRequestContext.priority, 'user');
    expect(
      ForumRequestContext.run(
        () => ForumRequestContext.isRevalidation,
        revalidation: true,
      ),
      isTrue,
    );
  });
}
