/// Replay a sequence of real VFS tool inputs against a disposable
/// forum. Read one JSON document from stdin and write one JSON report.
library;

import 'dart:convert';
import 'dart:io';

import 'package:forum_core/forum_core.dart';

import '../apps/dejavu/tool/simulated_forum/simulated_forum.dart';
import 'forum_fixture.dart';

Future<void> main(List<String> args) async {
  if (args.length > 1 || (args.isNotEmpty && args.first.startsWith('-'))) {
    stdout.writeln(
      'Usage: dart run tool/replay_forum.dart [FILE.snapshot.json.gz] < tool/forum_replay.json',
    );
    if (args.singleOrNull != '--help') exitCode = 2;
    return;
  }
  try {
    final input = jsonDecode(await stdin.transform(utf8.decoder).join());
    if (input is! Map<String, dynamic> ||
        input['steps'] is! List ||
        (input['steps'] as List).isEmpty) {
      throw const FormatException('Expected a nonempty steps list');
    }
    if (input.containsKey('fixture')) {
      throw const FormatException(
        'Pass the snapshot as a file argument or omit it for the reviewed dataset',
      );
    }
    final snapshot = args.isEmpty
        ? ForumSnapshot.decode(
            await readForumFixture(Platform.script.resolve('.')),
          )
        : await ForumSnapshot.read(File(args.single));
    var at = snapshot.lastInstant;
    if (input.containsKey('atUtc')) {
      final value = input['atUtc'];
      final date = value is String ? DateTime.tryParse(value) : null;
      if (date == null || !date.isUtc) {
        throw const FormatException('atUtc needs an explicit timezone');
      }
      at = date;
    }
    final seed = ForumSeed.values
        .where((s) => s.name == (input['seed'] ?? 'baseline'))
        .firstOrNull;
    if (seed == null) {
      throw const FormatException(
        'Unknown seed. Use baseline, titles or empty',
      );
    }
    final report = await SimulatedForum.run(
      (world) => _replay(world, input['steps'] as List<dynamic>),
      seed: seed,
      snapshot: snapshot,
      at: at,
    );
    stdout.writeln(
      const JsonEncoder.withIndent('  ').convert({
        'format': ForumSnapshot.format,
        'fromUtc': snapshot.from.toIso8601String(),
        'untilUtc': snapshot.until.toIso8601String(),
        'seed': seed.name,
        'clockUtc': at.toIso8601String(),
        'localOffsetMinutes': at.toLocal().timeZoneOffset.inMinutes,
        'results': report,
      }),
    );
  } on FileSystemException {
    stderr.writeln('Cannot read forum snapshot');
    exitCode = 2;
  } on FormatException catch (e) {
    stderr.writeln(e.message);
    exitCode = 2;
  }
}

Future<List<Map<String, Object?>>> _replay(
  SimulatedForum world,
  List<dynamic> steps,
) async {
  final tools = world.tools();
  final results = <Map<String, Object?>>[];
  for (final (index, step) in steps.indexed) {
    if (step is! Map<String, dynamic> || step.length != 1) {
      throw FormatException(
        'Step ${index + 1} must contain exactly one operation',
      );
    }
    final op = step.keys.single;
    final input = step[op];
    final before = world.remote.calls.length;
    Map<String, Object?> output;
    try {
      switch ((op, input)) {
        case ('advanceMinutes', final int minutes) when minutes >= 0:
          world.advance(Duration(minutes: minutes));
          output = {'ok': true};
        case ('offline', final bool offline):
          world.remote.offline = offline;
          output = {'ok': true, 'offline': offline};
        case ('sql', final Map<String, dynamic> args):
          final sql = (await tools.sqlTool()(args)).output;
          // The SQL summary embeds elapsed wall time.
          output = Map.of(sql)
            ..remove('elapsed_ms')
            ..remove('summary');
        case ('sh', final Map<String, dynamic> args):
          output = (await tools.shTool()(args)).output;
        case ('forum_sync', final Map<String, dynamic> args):
          output = (await tools.forumSyncTool()(args)).output;
        default:
          throw FormatException(
            'Unknown operation or malformed input at step ${index + 1}: $op',
          );
      }
    } on ForumException catch (error) {
      output = {'ok': false, 'error': error.message};
    }
    results.add({
      'step': index + 1,
      'operation': op,
      'atUtc': world.clock().toIso8601String(),
      'remote': [
        for (final call in world.remote.calls.skip(before))
          {
            'operation': call.operation.name,
            'target': call.target,
            'detail': call.detail,
          },
      ],
      'output': output,
    });
  }
  return results;
}
