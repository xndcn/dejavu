import 'package:ai_core/ai_core.dart';
import 'package:test/test.dart';

void main() {
  test('package version is defined', () {
    expect(aiCorePackageVersion(), isNotEmpty);
  });
}
