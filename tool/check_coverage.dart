import 'dart:io';

const double minimumCoverage = 80.0;
const List<String> pureDartPackages = <String>[
  'forum_core',
  'discuz7_adapter',
  'ai_core',
  'forum_store',
];

void main(List<String> args) {
  final root = args.isEmpty ? Directory.current.path : args.single;
  var failed = false;
  for (final package in pureDartPackages) {
    final file = File('$root/packages/$package/coverage/lcov.info');
    if (!file.existsSync()) {
      stderr.writeln('$package: missing ${file.path}');
      failed = true;
      continue;
    }
    if (!checkPackage(package, file.readAsLinesSync())) {
      failed = true;
    }
  }
  if (failed) {
    exitCode = 1;
  }
}

bool checkPackage(String package, List<String> lines) {
  var found = 0;
  var hit = 0;
  var generated = false;
  for (final line in lines) {
    if (line.startsWith('SF:')) {
      generated = line.endsWith('.g.dart') || line.endsWith('.freezed.dart');
    } else if (line == 'end_of_record') {
      generated = false;
    } else if (line.startsWith('LF:')) {
      final value = int.parse(line.substring(3));
      if (!generated) found += value;
    } else if (line.startsWith('LH:')) {
      final value = int.parse(line.substring(3));
      if (!generated) hit += value;
    }
  }
  if (found == 0) {
    stderr.writeln('$package: no coverable lines found');
    return false;
  }
  final percent = hit * 100 / found;
  final label = percent.toStringAsFixed(2);
  if (percent < minimumCoverage) {
    stderr.writeln('$package: $label% < $minimumCoverage%');
    return false;
  }
  stdout.writeln('$package: $label% ($hit/$found lines)');
  return true;
}
