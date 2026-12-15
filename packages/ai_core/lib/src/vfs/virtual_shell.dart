/// Pure-Dart sandboxed virtual shell interpreter for AI agents.
///
/// Architecture inspired by `vercel-labs/just-bash`:
///   Script -> Lexer -> AST -> Pipeline/Chain Evaluator -> Builtin Commands -> VfsBackend
///
/// Design invariants:
/// - Zero host process spawning, zero host filesystem access, zero network access.
/// - Supports pipes (`|`), logical chains (`&&`, `||`, `;`), redirections
///   (`>`, `>>`, `2>&1`), quotes, variables (`$VAR`, `${VAR}`), globs (`*`, `?`).
/// - Strictly bounded by [VirtualShellLimits] (command count, pipe stages,
///   output bytes) with automatic spill-to-`/tmp/cmd_out_N.txt` on long stdout.
library;

import '../llm_provider.dart';
import 'vfs_backend.dart';

/// Safety and budget limits enforced by [VirtualShell].
final class VirtualShellLimits {
  const VirtualShellLimits({
    this.maxCommandsPerRun = 32,
    this.maxPipelineStages = 12,
    this.maxInlineOutputChars = 20000,
    this.maxSpillOutputChars = 512 * 1024,
    this.maxWalkFiles = 200,
    this.maxGrepMatches = 300,
  });

  final int maxCommandsPerRun;
  final int maxPipelineStages;
  final int maxInlineOutputChars;
  final int maxSpillOutputChars;
  final int maxWalkFiles;
  final int maxGrepMatches;
}

/// Result of executing a single command string in [VirtualShell].
final class VirtualShellResult {
  const VirtualShellResult({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
    this.truncated = false,
    this.spilledPath,
    this.accessedPaths = const <String>[],
    this.commandNames = const <String>[],
  });

  final int exitCode;
  final String stdout;
  final String stderr;
  final bool truncated;
  final String? spilledPath;
  final List<String> accessedPaths;
  final List<String> commandNames;

  bool get ok => exitCode == 0;
}

/// Custom builtin callback signature for extending [VirtualShell].
typedef VirtualShellBuiltin =
    Future<({int exitCode, String stdout, String stderr})> Function(
      List<String> args,
      String stdin,
      VirtualShellContext ctx,
    );

/// Runtime context exposed to builtin commands.
final class VirtualShellContext {
  VirtualShellContext({
    required this.vfs,
    required this.cwd,
    required this.env,
    required this.limits,
    required this.cancelToken,
    required this.onAccessPath,
  });

  final VfsBackend vfs;
  String cwd;
  final Map<String, String> env;
  final VirtualShellLimits limits;
  final LlmCancelToken? cancelToken;
  final void Function(String path) onAccessPath;

  String resolve(String raw) => VfsPath.normalize(raw, cwd: cwd);

  void checkCancel() {
    if (cancelToken?.isCancelled == true) {
      throw const LlmCancelledException();
    }
  }
}

/// Pure-Dart sandboxed virtual shell over a [VfsBackend].
class VirtualShell {
  VirtualShell({
    required this.vfs,
    this.limits = const VirtualShellLimits(),
    String initialCwd = '/',
    Map<String, String> initialEnv = const <String, String>{},
    Map<String, VirtualShellBuiltin> customBuiltins =
        const <String, VirtualShellBuiltin>{},
  }) : _cwd = VfsPath.normalize(initialCwd),
       _env = Map<String, String>.of(initialEnv),
       _customBuiltins = Map<String, VirtualShellBuiltin>.of(customBuiltins);

  final VfsBackend vfs;
  final VirtualShellLimits limits;
  String _cwd;
  final Map<String, String> _env;
  final Map<String, VirtualShellBuiltin> _customBuiltins;
  int _spillSeq = 0;

  String get cwd => _cwd;
  Map<String, String> get env => Map<String, String>.unmodifiable(_env);

  static const List<String> supportedCommands = <String>[
    'ls',
    'find',
    'tree',
    'cat',
    'head',
    'tail',
    'sed',
    'grep',
    'rg',
    'cut',
    'sort',
    'uniq',
    'wc',
    'tr',
    'comm',
    'diff',
    'echo',
    'printf',
    'tee',
    'pwd',
    'cd',
    'mkdir',
    'rm',
    'help',
  ];

  /// Executes [script] against [vfs] and returns a bounded [VirtualShellResult].
  Future<VirtualShellResult> execute(
    String script, {
    LlmCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) {
      throw const LlmCancelledException();
    }
    final trimmed = script.trim();
    if (trimmed.isEmpty) {
      return const VirtualShellResult(exitCode: 0, stdout: '', stderr: '');
    }

    final List<_Token> tokens;
    try {
      tokens = _tokenize(trimmed);
    } on FormatException catch (e) {
      return VirtualShellResult(
        exitCode: 2,
        stdout: '',
        stderr: 'syntax error: ${e.message}\n',
      );
    }
    if (tokens.isEmpty) {
      return const VirtualShellResult(exitCode: 0, stdout: '', stderr: '');
    }

    final List<_ChainNode> chains;
    try {
      chains = _parseChains(tokens);
    } on FormatException catch (e) {
      return VirtualShellResult(
        exitCode: 2,
        stdout: '',
        stderr: 'syntax error: ${e.message}\n',
      );
    }

    final accessed = <String>[];
    final seenAccessed = <String>{};
    final cmdNames = <String>[];
    final ctx = VirtualShellContext(
      vfs: vfs,
      cwd: _cwd,
      env: _env,
      limits: limits,
      cancelToken: cancelToken,
      onAccessPath: (p) {
        if (seenAccessed.add(p)) accessed.add(p);
      },
    );

    final outBuf = StringBuffer();
    final errBuf = StringBuffer();
    var lastExit = 0;
    var commandCount = 0;

    for (final node in chains) {
      ctx.checkCancel();
      final shouldRun = switch (node.connector) {
        _Connector.start || _Connector.seq => true,
        _Connector.and => lastExit == 0,
        _Connector.or => lastExit != 0,
      };
      if (!shouldRun) continue;

      if (node.pipeline.stages.length > limits.maxPipelineStages) {
        errBuf.writeln(
          'sh: pipeline exceeds max stages (${limits.maxPipelineStages})',
        );
        lastExit = 2;
        break;
      }

      var pipeInput = '';
      var pipeExit = 0;
      for (final stage in node.pipeline.stages) {
        ctx.checkCancel();
        commandCount++;
        if (commandCount > limits.maxCommandsPerRun) {
          errBuf.writeln(
            'sh: command limit (${limits.maxCommandsPerRun}) exceeded',
          );
          pipeExit = 2;
          pipeInput = '';
          break;
        }
        final res = await _runStage(stage, pipeInput, ctx, cmdNames);
        if (res.stderr.isNotEmpty) {
          errBuf.write(res.stderr);
        }
        pipeInput = res.stdout;
        pipeExit = res.exitCode;
      }
      lastExit = pipeExit;
      if (pipeInput.isNotEmpty) {
        outBuf.write(pipeInput);
      }
    }

    _cwd = ctx.cwd;
    var finalStdout = outBuf.toString();
    final finalStderr = errBuf.toString();
    var truncated = false;
    String? spilledPath;

    if (finalStdout.length > limits.maxInlineOutputChars) {
      truncated = true;
      final capped = finalStdout.length > limits.maxSpillOutputChars
          ? finalStdout.substring(0, limits.maxSpillOutputChars)
          : finalStdout;
      _spillSeq++;
      final targetPath = '/tmp/cmd_out_$_spillSeq.txt';
      try {
        await vfs.writeFile(targetPath, capped);
        spilledPath = targetPath;
      } catch (_) {
        spilledPath = null;
      }
      final headLen = (limits.maxInlineOutputChars * 0.65).floor();
      final tailLen = (limits.maxInlineOutputChars * 0.25).floor();
      final headPart = finalStdout.substring(0, headLen);
      final tailPart = finalStdout.substring(finalStdout.length - tailLen);
      final totalLines = '\n'.allMatches(finalStdout).length + 1;
      final notice = spilledPath != null
          ? '\n... [output truncated: ${finalStdout.length} chars, ~$totalLines lines; full output saved to $spilledPath — use grep/head/tail/sed on $spilledPath] ...\n'
          : '\n... [output truncated: ${finalStdout.length} chars, ~$totalLines lines] ...\n';
      finalStdout = '$headPart$notice$tailPart';
    }

    return VirtualShellResult(
      exitCode: lastExit,
      stdout: finalStdout,
      stderr: finalStderr,
      truncated: truncated,
      spilledPath: spilledPath,
      accessedPaths: accessed,
      commandNames: cmdNames,
    );
  }

  Future<({int exitCode, String stdout, String stderr})> _runStage(
    _SimpleCommand cmd,
    String stdin,
    VirtualShellContext ctx,
    List<String> cmdNames,
  ) async {
    // Expand variables & globs.
    final expanded = <String>[];
    final assignments = <String, String>{};
    var seenCommandWord = false;

    for (final w in cmd.words) {
      final value = _expandVariables(
        w.text,
        ctx.env,
        allowExpand: !w.singleQuoted,
      );
      if (!seenCommandWord &&
          !w.singleQuoted &&
          !w.doubleQuoted &&
          _isAssignment(value)) {
        final eq = value.indexOf('=');
        assignments[value.substring(0, eq)] = value.substring(eq + 1);
        continue;
      }
      seenCommandWord = true;
      if (!w.singleQuoted && !w.doubleQuoted && _hasGlob(value)) {
        final matches = await _expandGlob(value, ctx);
        if (matches.isNotEmpty) {
          expanded.addAll(matches);
          continue;
        }
      }
      expanded.add(value);
    }

    // Pure variable assignment (e.g. `TID=3477894`).
    if (expanded.isEmpty) {
      ctx.env.addAll(assignments);
      return (exitCode: 0, stdout: '', stderr: '');
    }

    final savedEnv = <String, String?>{};
    for (final entry in assignments.entries) {
      savedEnv[entry.key] = ctx.env[entry.key];
      ctx.env[entry.key] = entry.value;
    }

    final name = expanded.first;
    final args = expanded.sublist(1);
    cmdNames.add(name);

    ({int exitCode, String stdout, String stderr}) result;
    try {
      result = await _dispatch(name, args, stdin, ctx);
    } on LlmCancelledException {
      rethrow;
    } on VfsException catch (e) {
      result = (exitCode: 1, stdout: '', stderr: '$name: $e\n');
    } catch (e) {
      result = (exitCode: 1, stdout: '', stderr: '$name: $e\n');
    } finally {
      for (final entry in savedEnv.entries) {
        if (entry.value == null) {
          ctx.env.remove(entry.key);
        } else {
          ctx.env[entry.key] = entry.value!;
        }
      }
    }

    var out = result.stdout;
    var err = result.stderr;
    var exitCode = result.exitCode;

    if (cmd.mergeStderrToStdout) {
      out = '$out$err';
      err = '';
    }

    if (cmd.redirectPath != null) {
      final rawTarget = _expandVariables(cmd.redirectPath!, ctx.env);
      final target = ctx.resolve(rawTarget);
      if (target == '/dev/null') {
        out = '';
      } else {
        try {
          await ctx.vfs.writeFile(target, out, append: cmd.redirectAppend);
          ctx.onAccessPath(target);
          out = '';
        } on VfsException catch (e) {
          err = '${err}sh: $e\n';
          exitCode = 1;
        }
      }
    }

    return (exitCode: exitCode, stdout: out, stderr: err);
  }

  Future<({int exitCode, String stdout, String stderr})> _dispatch(
    String name,
    List<String> args,
    String stdin,
    VirtualShellContext ctx,
  ) async {
    final custom = _customBuiltins[name];
    if (custom != null) {
      return custom(args, stdin, ctx);
    }
    return switch (name) {
      'ls' => _cmdLs(args, ctx),
      'find' => _cmdFind(args, ctx),
      'tree' => _cmdTree(args, ctx),
      'cat' => _cmdCat(args, stdin, ctx),
      'head' => _cmdHead(args, stdin, ctx),
      'tail' => _cmdTail(args, stdin, ctx),
      'sed' => _cmdSed(args, stdin, ctx),
      'grep' || 'rg' || 'egrep' || 'fgrep' => _cmdGrep(name, args, stdin, ctx),
      'cut' => _cmdCut(args, stdin, ctx),
      'sort' => _cmdSort(args, stdin, ctx),
      'uniq' => _cmdUniq(args, stdin, ctx),
      'wc' => _cmdWc(args, stdin, ctx),
      'tr' => _cmdTr(args, stdin),
      'comm' => _cmdComm(args, ctx),
      'diff' => _cmdDiff(args, ctx),
      'echo' => _cmdEcho(args),
      'printf' => _cmdPrintf(args),
      'tee' => _cmdTee(args, stdin, ctx),
      'pwd' => Future.value((exitCode: 0, stdout: '${ctx.cwd}\n', stderr: '')),
      'cd' => _cmdCd(args, ctx),
      'mkdir' => _cmdMkdir(args, ctx),
      'rm' => _cmdRm(args, ctx),
      'true' => Future.value((exitCode: 0, stdout: '', stderr: '')),
      'false' => Future.value((exitCode: 1, stdout: '', stderr: '')),
      'help' => Future.value((
        exitCode: 0,
        stdout: 'Available commands: ${supportedCommands.join(', ')}\n',
        stderr: '',
      )),
      _ => Future.value((
        exitCode: 127,
        stdout: '',
        stderr:
            'sh: $name: command not found (supported: ${supportedCommands.join(', ')})\n',
      )),
    };
  }

  // ---- Builtin implementations ----

  Future<({int exitCode, String stdout, String stderr})> _cmdCd(
    List<String> args,
    VirtualShellContext ctx,
  ) async {
    final target = args.isEmpty ? '/' : ctx.resolve(args.first);
    final st = await ctx.vfs.stat(target);
    if (st == null) {
      return (
        exitCode: 1,
        stdout: '',
        stderr: 'cd: $target: No such directory\n',
      );
    }
    if (!st.isDirectory) {
      return (
        exitCode: 1,
        stdout: '',
        stderr: 'cd: $target: Not a directory\n',
      );
    }
    ctx.cwd = target;
    return (exitCode: 0, stdout: '', stderr: '');
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdLs(
    List<String> args,
    VirtualShellContext ctx,
  ) async {
    var longFormat = false;
    var recursive = false;
    final targets = <String>[];
    for (final a in args) {
      if (a.startsWith('-') && a.length > 1) {
        if (a.contains('l')) longFormat = true;
        if (a.contains('R')) recursive = true;
      } else {
        targets.add(a);
      }
    }
    if (targets.isEmpty) targets.add(ctx.cwd);
    final out = StringBuffer();
    final err = StringBuffer();
    var code = 0;

    for (var i = 0; i < targets.length; i++) {
      final norm = ctx.resolve(targets[i]);
      if (recursive) {
        final denial = ctx.vfs.policyDenialForRecursiveWalk(norm, 'ls -R');
        if (denial != null) {
          err.writeln('ls: $denial');
          code = 1;
          continue;
        }
      }
      final st = await ctx.vfs.stat(norm);
      if (st == null) {
        err.writeln('ls: cannot access $norm: No such file or directory');
        code = 1;
        continue;
      }
      ctx.onAccessPath(norm);
      if (st.isFile) {
        out.writeln(_formatLsEntry(st, longFormat: longFormat));
        continue;
      }
      if (targets.length > 1 || recursive) {
        if (i > 0) out.writeln();
        out.writeln('$norm:');
      }
      final entries = await ctx.vfs.listDir(norm);
      for (final e in entries) {
        out.writeln(_formatLsEntry(e, longFormat: longFormat));
      }
      if (recursive) {
        var walked = 0;
        Future<void> walk(String dirPath) async {
          final sub = await ctx.vfs.listDir(dirPath);
          for (final e in sub) {
            if (!e.isDirectory) continue;
            if (++walked > 50) return;
            out.writeln('\n${e.path}:');
            final kids = await ctx.vfs.listDir(e.path);
            for (final k in kids) {
              out.writeln(_formatLsEntry(k, longFormat: longFormat));
            }
            await walk(e.path);
          }
        }

        await walk(norm);
      }
    }
    return (exitCode: code, stdout: out.toString(), stderr: err.toString());
  }

  String _formatLsEntry(VfsEntry e, {required bool longFormat}) {
    final suffix = e.isDirectory ? '/' : '';
    if (!longFormat) return '${e.name}$suffix';
    final kind = e.isDirectory ? 'd' : '-';
    final size = e.size.toString().padLeft(7);
    final note = (e.summary != null && e.summary!.isNotEmpty)
        ? '  # ${e.summary}'
        : '';
    return '$kind $size  ${e.name}$suffix$note';
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdFind(
    List<String> args,
    VirtualShellContext ctx,
  ) async {
    var root = ctx.cwd;
    String? nameGlob;
    String? typeFilter; // 'f' or 'd'
    var maxDepth = 4;

    var idx = 0;
    if (args.isNotEmpty && !args.first.startsWith('-')) {
      root = ctx.resolve(args.first);
      idx = 1;
    }
    while (idx < args.length) {
      final a = args[idx];
      if ((a == '-name' || a == '-iname') && idx + 1 < args.length) {
        nameGlob = args[++idx];
      } else if (a == '-type' && idx + 1 < args.length) {
        typeFilter = args[++idx];
      } else if (a == '-maxdepth' && idx + 1 < args.length) {
        maxDepth = int.tryParse(args[++idx]) ?? maxDepth;
      }
      idx++;
    }

    final denial = ctx.vfs.policyDenialForRecursiveWalk(root, 'find');
    if (denial != null) {
      return (exitCode: 1, stdout: '', stderr: 'find: $denial\n');
    }

    final st = await ctx.vfs.stat(root);
    if (st == null) {
      return (
        exitCode: 1,
        stdout: '',
        stderr: 'find: $root: No such file or directory\n',
      );
    }

    final out = StringBuffer();
    var visited = 0;
    Future<void> walk(VfsEntry node, int depth) async {
      ctx.checkCancel();
      if (visited >= ctx.limits.maxWalkFiles) return;
      visited++;

      final typeOk =
          typeFilter == null ||
          (typeFilter == 'f' && node.isFile) ||
          (typeFilter == 'd' && node.isDirectory);
      final nameOk = nameGlob == null || VfsPath.matchGlob(nameGlob, node.name);
      if (typeOk && nameOk) {
        out.writeln(node.path);
      }
      if (node.isDirectory && depth < maxDepth) {
        final children = await ctx.vfs.listDir(node.path);
        for (final child in children) {
          await walk(child, depth + 1);
          if (visited >= ctx.limits.maxWalkFiles) return;
        }
      }
    }

    await walk(st, 0);
    return (exitCode: 0, stdout: out.toString(), stderr: '');
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdTree(
    List<String> args,
    VirtualShellContext ctx,
  ) async {
    var maxDepth = 2;
    var root = ctx.cwd;
    for (var i = 0; i < args.length; i++) {
      if (args[i] == '-L' && i + 1 < args.length) {
        maxDepth = int.tryParse(args[++i]) ?? 2;
      } else if (!args[i].startsWith('-')) {
        root = ctx.resolve(args[i]);
      }
    }
    final st = await ctx.vfs.stat(root);
    if (st == null) {
      return (
        exitCode: 1,
        stdout: '',
        stderr: 'tree: $root: No such file or directory\n',
      );
    }
    final out = StringBuffer()..writeln(root);
    var count = 0;
    Future<void> walk(String dirPath, String prefix, int depth) async {
      if (depth >= maxDepth || count >= 120) return;
      final kids = await ctx.vfs.listDir(dirPath);
      for (var i = 0; i < kids.length; i++) {
        if (++count > 120) return;
        final child = kids[i];
        final isLast = i == kids.length - 1;
        final connector = isLast ? '└── ' : '├── ';
        final suffix = child.isDirectory ? '/' : '';
        out.writeln('$prefix$connector${child.name}$suffix');
        if (child.isDirectory) {
          final nextPrefix = '$prefix${isLast ? '    ' : '│   '}';
          await walk(child.path, nextPrefix, depth + 1);
        }
      }
    }

    if (st.isDirectory) {
      await walk(root, '', 0);
    }
    return (exitCode: 0, stdout: out.toString(), stderr: '');
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdCat(
    List<String> args,
    String stdin,
    VirtualShellContext ctx,
  ) async {
    var numberLines = false;
    final files = <String>[];
    for (final a in args) {
      if (a == '-n') {
        numberLines = true;
      } else if (!a.startsWith('-')) {
        files.add(a);
      }
    }
    final contentBuf = StringBuffer();
    final errBuf = StringBuffer();
    var code = 0;
    if (files.isEmpty) {
      contentBuf.write(stdin);
    } else {
      for (final f in files) {
        final norm = ctx.resolve(f);
        try {
          final text = await ctx.vfs.readFile(norm);
          ctx.onAccessPath(norm);
          contentBuf.write(text);
          if (text.isNotEmpty && !text.endsWith('\n')) {
            contentBuf.writeln();
          }
        } on VfsException catch (e) {
          errBuf.writeln('cat: $e');
          code = 1;
        }
      }
    }
    var out = contentBuf.toString();
    if (numberLines && out.isNotEmpty) {
      final lines = _splitLines(out);
      final numbered = StringBuffer();
      for (var i = 0; i < lines.length; i++) {
        numbered.writeln('${(i + 1).toString().padLeft(5)}\t${lines[i]}');
      }
      out = numbered.toString();
    }
    return (exitCode: code, stdout: out, stderr: errBuf.toString());
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdHead(
    List<String> args,
    String stdin,
    VirtualShellContext ctx,
  ) async {
    var n = 20;
    final files = <String>[];
    for (var i = 0; i < args.length; i++) {
      final a = args[i];
      if (a == '-n' && i + 1 < args.length) {
        n = int.tryParse(args[++i]) ?? n;
      } else if (a.startsWith('-n') && a.length > 2) {
        n = int.tryParse(a.substring(2)) ?? n;
      } else if (RegExp(r'^-\d+$').hasMatch(a)) {
        n = int.tryParse(a.substring(1)) ?? n;
      } else if (!a.startsWith('-')) {
        files.add(a);
      }
    }
    n = n.clamp(0, 5000);
    return _sliceLines(files, stdin, ctx, (lines) => lines.take(n).toList());
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdTail(
    List<String> args,
    String stdin,
    VirtualShellContext ctx,
  ) async {
    var n = 20;
    var fromLine = false;
    final files = <String>[];
    for (var i = 0; i < args.length; i++) {
      final a = args[i];
      if (a == '-n' && i + 1 < args.length) {
        final v = args[++i];
        if (v.startsWith('+')) {
          fromLine = true;
          n = int.tryParse(v.substring(1)) ?? 1;
        } else {
          n = int.tryParse(v) ?? n;
        }
      } else if (a.startsWith('-n') && a.length > 2) {
        final v = a.substring(2);
        if (v.startsWith('+')) {
          fromLine = true;
          n = int.tryParse(v.substring(1)) ?? 1;
        } else {
          n = int.tryParse(v) ?? n;
        }
      } else if (RegExp(r'^-\d+$').hasMatch(a)) {
        n = int.tryParse(a.substring(1)) ?? n;
      } else if (!a.startsWith('-')) {
        files.add(a);
      }
    }
    return _sliceLines(files, stdin, ctx, (lines) {
      if (fromLine) {
        final start = (n - 1).clamp(0, lines.length);
        return lines.sublist(start);
      }
      final count = n.clamp(0, lines.length);
      return lines.sublist(lines.length - count);
    });
  }

  Future<({int exitCode, String stdout, String stderr})> _sliceLines(
    List<String> files,
    String stdin,
    VirtualShellContext ctx,
    List<String> Function(List<String> lines) select,
  ) async {
    if (files.isEmpty) {
      final picked = select(_splitLines(stdin));
      return (
        exitCode: 0,
        stdout: picked.isEmpty ? '' : '${picked.join('\n')}\n',
        stderr: '',
      );
    }
    final out = StringBuffer();
    final err = StringBuffer();
    var code = 0;
    for (var i = 0; i < files.length; i++) {
      final norm = ctx.resolve(files[i]);
      try {
        final text = await ctx.vfs.readFile(norm);
        ctx.onAccessPath(norm);
        if (files.length > 1) {
          if (i > 0) out.writeln();
          out.writeln('==> $norm <==');
        }
        final picked = select(_splitLines(text));
        if (picked.isNotEmpty) {
          out.writeln(picked.join('\n'));
        }
      } on VfsException catch (e) {
        err.writeln('slice: $e');
        code = 1;
      }
    }
    return (exitCode: code, stdout: out.toString(), stderr: err.toString());
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdSed(
    List<String> args,
    String stdin,
    VirtualShellContext ctx,
  ) async {
    var quiet = false;
    String? expr;
    final files = <String>[];
    for (var i = 0; i < args.length; i++) {
      final a = args[i];
      if (a == '-n') {
        quiet = true;
      } else if (a == '-e' && i + 1 < args.length) {
        expr = args[++i];
      } else if (expr == null && !a.startsWith('-')) {
        expr = a;
      } else if (!a.startsWith('-')) {
        files.add(a);
      }
    }
    if (expr == null) {
      return (exitCode: 2, stdout: '', stderr: 'sed: missing expression\n');
    }
    final inputRes = await _readInputs(files, stdin, ctx);
    if (inputRes.error != null) {
      return (exitCode: 1, stdout: '', stderr: 'sed: ${inputRes.error}\n');
    }
    final lines = _splitLines(inputRes.text);

    // Range print: `10,40p` or `10p` or `10,$p`
    final rangeMatch = RegExp(r'^(\d+)(?:,(\d+|\$))?p$').firstMatch(expr);
    if (rangeMatch != null) {
      final start = int.parse(rangeMatch.group(1)!);
      final endRaw = rangeMatch.group(2);
      final end = endRaw == null
          ? start
          : (endRaw == r'$' ? lines.length : int.parse(endRaw));
      final out = StringBuffer();
      for (var i = 0; i < lines.length; i++) {
        final ln = i + 1;
        if (!quiet) out.writeln(lines[i]);
        if (ln >= start && ln <= end) {
          out.writeln(lines[i]);
        }
      }
      return (exitCode: 0, stdout: out.toString(), stderr: '');
    }

    // Substitution: `s/pat/rep/[g][i]`
    if (expr.startsWith('s') && expr.length >= 4) {
      final delim = expr[1];
      final parts = expr.substring(2).split(delim);
      if (parts.length >= 2) {
        final pat = parts[0];
        final rep = parts[1];
        final flags = parts.length > 2 ? parts[2] : '';
        final global = flags.contains('g');
        final icase = flags.contains('i');
        final re = RegExp(pat, caseSensitive: !icase);
        final out = StringBuffer();
        for (final line in lines) {
          final replaced = global
              ? line.replaceAll(re, rep)
              : line.replaceFirst(re, rep);
          if (!quiet || replaced != line) {
            out.writeln(replaced);
          }
        }
        return (exitCode: 0, stdout: out.toString(), stderr: '');
      }
    }

    return (
      exitCode: 2,
      stdout: '',
      stderr:
          'sed: unsupported expression "$expr" (supports "a,bp" and "s/pat/rep/g")\n',
    );
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdGrep(
    String cmdName,
    List<String> args,
    String stdin,
    VirtualShellContext ctx,
  ) async {
    var ignoreCase = false;
    var showLineNum = cmdName == 'rg';
    var countOnly = false;
    var filesWithMatches = false;
    var recursive = cmdName == 'rg';
    var invert = false;
    var fixedStrings = cmdName == 'fgrep';
    var beforeContext = 0;
    var afterContext = 0;
    var maxCount = ctx.limits.maxGrepMatches;
    String? pattern;
    final targets = <String>[];

    var stopFlags = false;
    for (var i = 0; i < args.length; i++) {
      final a = args[i];
      if (!stopFlags && a == '--') {
        stopFlags = true;
        continue;
      }
      if (!stopFlags && a.startsWith('-') && a.length > 1) {
        if (a == '-e' && i + 1 < args.length) {
          pattern = args[++i];
          continue;
        }
        if ((a == '-m' || a == '--max-count') && i + 1 < args.length) {
          maxCount = int.tryParse(args[++i]) ?? maxCount;
          continue;
        }
        if (a == '-C' && i + 1 < args.length) {
          final n = (int.tryParse(args[++i]) ?? 0).clamp(0, 10);
          beforeContext = n;
          afterContext = n;
          continue;
        }
        if (a == '-B' && i + 1 < args.length) {
          beforeContext = (int.tryParse(args[++i]) ?? 0).clamp(0, 10);
          continue;
        }
        if (a == '-A' && i + 1 < args.length) {
          afterContext = (int.tryParse(args[++i]) ?? 0).clamp(0, 10);
          continue;
        }
        if (a == '--files-with-matches') {
          filesWithMatches = true;
          continue;
        }
        if (a == '--ignore-case') {
          ignoreCase = true;
          continue;
        }
        if (a == '--line-number') {
          showLineNum = true;
          continue;
        }
        if (a == '--count') {
          countOnly = true;
          continue;
        }
        if (a == '--fixed-strings') {
          fixedStrings = true;
          continue;
        }
        if (a.startsWith('--')) continue;
        for (var j = 1; j < a.length; j++) {
          switch (a[j]) {
            case 'i':
              ignoreCase = true;
            case 'n':
              showLineNum = true;
            case 'c':
              countOnly = true;
            case 'l':
              filesWithMatches = true;
            case 'r':
            case 'R':
              recursive = true;
            case 'v':
              invert = true;
            case 'F':
              fixedStrings = true;
            case 'E':
              fixedStrings = false;
          }
        }
        continue;
      }
      if (pattern == null) {
        pattern = a;
      } else {
        targets.add(a);
      }
    }

    if (pattern == null) {
      return (exitCode: 2, stdout: '', stderr: '$cmdName: missing pattern\n');
    }

    // Smart-case for `rg` when pattern is all lowercase.
    if (cmdName == 'rg' && !ignoreCase && pattern == pattern.toLowerCase()) {
      ignoreCase = true;
    }

    RegExp? regex;
    if (!fixedStrings) {
      try {
        regex = RegExp(pattern, caseSensitive: !ignoreCase);
      } on FormatException catch (e) {
        return (
          exitCode: 2,
          stdout: '',
          stderr: '$cmdName: invalid regex "$pattern": ${e.message}\n',
        );
      }
    }

    bool matches(String line) {
      final hit = fixedStrings
          ? (ignoreCase
                ? line.toLowerCase().contains(pattern!.toLowerCase())
                : line.contains(pattern!))
          : regex!.hasMatch(line);
      return invert ? !hit : hit;
    }

    // Stdin mode.
    if (targets.isEmpty) {
      final lines = _splitLines(stdin);
      final out = _formatGrepLines(
        path: null,
        lines: lines,
        matches: matches,
        showLineNum: showLineNum,
        countOnly: countOnly,
        filesWithMatches: filesWithMatches,
        beforeContext: beforeContext,
        afterContext: afterContext,
        maxCount: maxCount,
      );
      return (exitCode: out.matched > 0 ? 0 : 1, stdout: out.text, stderr: '');
    }

    final filePaths = <String>[];
    final errBuf = StringBuffer();
    final acceleratedOut = StringBuffer();
    var totalMatched = 0;

    for (final rawTarget in targets) {
      final norm = ctx.resolve(rawTarget);
      final st = await ctx.vfs.stat(norm);
      if (st == null) {
        errBuf.writeln('$cmdName: $norm: No such file or directory');
        continue;
      }
      if (st.isDirectory) {
        if (!recursive) {
          errBuf.writeln(
            '$cmdName: $norm: Is a directory (use -r or specify file)',
          );
          continue;
        }
        final denial = ctx.vfs.policyDenialForRecursiveWalk(norm, cmdName);
        if (denial != null) {
          errBuf.writeln('$cmdName: $denial');
          continue;
        }
        // Try backend-accelerated search (e.g., SQLite FTS5 pushdown) first.
        if (!invert && beforeContext == 0 && afterContext == 0) {
          final fastHits = await ctx.vfs.searchAccelerated(
            rootPath: norm,
            pattern: pattern,
            ignoreCase: ignoreCase,
            isRegex: !fixedStrings,
            maxMatches: maxCount,
          );
          if (fastHits != null) {
            final byFile = <String, List<VfsSearchHit>>{};
            for (final h in fastHits) {
              byFile.putIfAbsent(h.path, () => <VfsSearchHit>[]).add(h);
              ctx.onAccessPath(h.path);
            }
            for (final entry in byFile.entries) {
              totalMatched += entry.value.length;
              if (filesWithMatches) {
                acceleratedOut.writeln(entry.key);
              } else if (countOnly) {
                acceleratedOut.writeln('${entry.key}:${entry.value.length}');
              } else {
                for (final h in entry.value) {
                  acceleratedOut.writeln(
                    showLineNum
                        ? '${h.path}:${h.lineNumber}:${h.line}'
                        : '${h.path}:${h.line}',
                  );
                }
              }
            }
            continue;
          }
        }
        await _collectFilesRecursive(norm, filePaths, ctx);
      } else {
        filePaths.add(norm);
      }
    }

    final multiFile = filePaths.length > 1 || recursive;
    final outBuf = StringBuffer()..write(acceleratedOut);

    for (final path in filePaths) {
      ctx.checkCancel();
      if (totalMatched >= maxCount) break;
      try {
        final content = await ctx.vfs.readFile(path);
        ctx.onAccessPath(path);
        final res = _formatGrepLines(
          path: multiFile ? path : null,
          lines: _splitLines(content),
          matches: matches,
          showLineNum: showLineNum,
          countOnly: countOnly,
          filesWithMatches: filesWithMatches,
          beforeContext: beforeContext,
          afterContext: afterContext,
          maxCount: maxCount - totalMatched,
        );
        totalMatched += res.matched;
        outBuf.write(res.text);
      } on VfsException catch (e) {
        errBuf.writeln('$cmdName: $e');
      }
    }

    final exitCode = totalMatched > 0 ? 0 : (errBuf.isEmpty ? 1 : 2);
    return (
      exitCode: exitCode,
      stdout: outBuf.toString(),
      stderr: errBuf.toString(),
    );
  }

  ({int matched, String text}) _formatGrepLines({
    required String? path,
    required List<String> lines,
    required bool Function(String line) matches,
    required bool showLineNum,
    required bool countOnly,
    required bool filesWithMatches,
    required int beforeContext,
    required int afterContext,
    required int maxCount,
  }) {
    final hitIndices = <int>[];
    for (var i = 0; i < lines.length; i++) {
      if (matches(lines[i])) {
        hitIndices.add(i);
        if (hitIndices.length >= maxCount) break;
      }
    }
    if (hitIndices.isEmpty) return (matched: 0, text: '');
    if (filesWithMatches) {
      return (
        matched: hitIndices.length,
        text: '${path ?? '(standard input)'}\n',
      );
    }
    if (countOnly) {
      final prefix = path == null ? '' : '$path:';
      return (
        matched: hitIndices.length,
        text: '$prefix${hitIndices.length}\n',
      );
    }
    final included = <int>{};
    for (final idx in hitIndices) {
      final lo = (idx - beforeContext).clamp(0, lines.length - 1);
      final hi = (idx + afterContext).clamp(0, lines.length - 1);
      for (var k = lo; k <= hi; k++) {
        included.add(k);
      }
    }
    final sorted = included.toList()..sort();
    final out = StringBuffer();
    for (final idx in sorted) {
      final prefix = StringBuffer();
      if (path != null) prefix.write('$path:');
      if (showLineNum) prefix.write('${idx + 1}:');
      out.writeln('$prefix${lines[idx]}');
    }
    return (matched: hitIndices.length, text: out.toString());
  }

  Future<void> _collectFilesRecursive(
    String dirPath,
    List<String> out,
    VirtualShellContext ctx, {
    int depth = 0,
  }) async {
    if (depth > 4 || out.length >= ctx.limits.maxWalkFiles) return;
    final entries = await ctx.vfs.listDir(dirPath);
    for (final e in entries) {
      if (out.length >= ctx.limits.maxWalkFiles) return;
      if (e.isFile) {
        out.add(e.path);
      } else {
        await _collectFilesRecursive(e.path, out, ctx, depth: depth + 1);
      }
    }
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdCut(
    List<String> args,
    String stdin,
    VirtualShellContext ctx,
  ) async {
    var delimiter = '\t';
    String? fieldsSpec;
    final files = <String>[];
    for (var i = 0; i < args.length; i++) {
      final a = args[i];
      if (a == '-d' && i + 1 < args.length) {
        delimiter = _unescape(args[++i]);
      } else if (a.startsWith('-d') && a.length > 2) {
        delimiter = _unescape(a.substring(2));
      } else if (a == '-f' && i + 1 < args.length) {
        fieldsSpec = args[++i];
      } else if (a.startsWith('-f') && a.length > 2) {
        fieldsSpec = a.substring(2);
      } else if (!a.startsWith('-')) {
        files.add(a);
      }
    }
    if (fieldsSpec == null) {
      return (exitCode: 2, stdout: '', stderr: 'cut: missing -f field list\n');
    }
    final inputRes = await _readInputs(files, stdin, ctx);
    if (inputRes.error != null) {
      return (exitCode: 1, stdout: '', stderr: 'cut: ${inputRes.error}\n');
    }
    final ranges = _parseFieldSpec(fieldsSpec);
    final out = StringBuffer();
    for (final line in _splitLines(inputRes.text)) {
      final cols = line.split(delimiter);
      final selected = <String>[];
      for (var c = 1; c <= cols.length; c++) {
        if (ranges.any((r) => c >= r.$1 && (r.$2 == null || c <= r.$2!))) {
          selected.add(cols[c - 1]);
        }
      }
      out.writeln(selected.join(delimiter));
    }
    return (exitCode: 0, stdout: out.toString(), stderr: '');
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdSort(
    List<String> args,
    String stdin,
    VirtualShellContext ctx,
  ) async {
    var reverse = false;
    var numeric = false;
    var unique = false;
    int? keyCol;
    String? sep;
    final files = <String>[];

    for (var i = 0; i < args.length; i++) {
      final a = args[i];
      if (a == '-k' && i + 1 < args.length) {
        keyCol = int.tryParse(
          args[++i].split(',').first.replaceAll(RegExp(r'[^0-9]'), ''),
        );
      } else if (a == '-t' && i + 1 < args.length) {
        sep = _unescape(args[++i]);
      } else if (a.startsWith('-') && a.length > 1) {
        for (var j = 1; j < a.length; j++) {
          switch (a[j]) {
            case 'r':
              reverse = true;
            case 'n':
              numeric = true;
            case 'u':
              unique = true;
          }
        }
      } else {
        files.add(a);
      }
    }

    final inputRes = await _readInputs(files, stdin, ctx);
    if (inputRes.error != null) {
      return (exitCode: 1, stdout: '', stderr: 'sort: ${inputRes.error}\n');
    }
    var lines = _splitLines(inputRes.text);
    String extractKey(String line) {
      if (keyCol == null) return line;
      final parts = sep != null
          ? line.split(sep)
          : line.split(RegExp(r'[\t ]+'));
      final idx = keyCol - 1;
      return (idx >= 0 && idx < parts.length) ? parts[idx] : '';
    }

    lines.sort((a, b) {
      final ka = extractKey(a);
      final kb = extractKey(b);
      int cmp;
      if (numeric) {
        final na = _parseLeadingNumber(ka);
        final nb = _parseLeadingNumber(kb);
        cmp = na.compareTo(nb);
        if (cmp == 0) cmp = a.compareTo(b);
      } else {
        cmp = ka.compareTo(kb);
      }
      return reverse ? -cmp : cmp;
    });

    if (unique) {
      final seen = <String>{};
      lines = lines.where((l) => seen.add(extractKey(l))).toList();
    }

    return (
      exitCode: 0,
      stdout: lines.isEmpty ? '' : '${lines.join('\n')}\n',
      stderr: '',
    );
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdUniq(
    List<String> args,
    String stdin,
    VirtualShellContext ctx,
  ) async {
    var count = false;
    var duplicatesOnly = false;
    var uniqueOnly = false;
    final files = <String>[];
    for (final a in args) {
      if (a.startsWith('-') && a.length > 1) {
        if (a.contains('c')) count = true;
        if (a.contains('d')) duplicatesOnly = true;
        if (a.contains('u')) uniqueOnly = true;
      } else {
        files.add(a);
      }
    }
    final inputRes = await _readInputs(files, stdin, ctx);
    if (inputRes.error != null) {
      return (exitCode: 1, stdout: '', stderr: 'uniq: ${inputRes.error}\n');
    }
    final lines = _splitLines(inputRes.text);
    if (lines.isEmpty) return (exitCode: 0, stdout: '', stderr: '');

    final out = StringBuffer();
    var current = lines.first;
    var run = 1;
    void emit(String line, int n) {
      if (duplicatesOnly && n < 2) return;
      if (uniqueOnly && n != 1) return;
      if (count) {
        out.writeln('${n.toString().padLeft(4)} $line');
      } else {
        out.writeln(line);
      }
    }

    for (var i = 1; i < lines.length; i++) {
      if (lines[i] == current) {
        run++;
      } else {
        emit(current, run);
        current = lines[i];
        run = 1;
      }
    }
    emit(current, run);
    return (exitCode: 0, stdout: out.toString(), stderr: '');
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdWc(
    List<String> args,
    String stdin,
    VirtualShellContext ctx,
  ) async {
    var linesOnly = false;
    var wordsOnly = false;
    var charsOnly = false;
    final files = <String>[];
    for (final a in args) {
      if (a.startsWith('-') && a.length > 1) {
        if (a.contains('l')) linesOnly = true;
        if (a.contains('w')) wordsOnly = true;
        if (a.contains('c') || a.contains('m')) charsOnly = true;
      } else {
        files.add(a);
      }
    }
    final showAll = !linesOnly && !wordsOnly && !charsOnly;
    String fmt(String text, {String? label}) {
      final l = _splitLines(text).length;
      final w = text.trim().isEmpty
          ? 0
          : text.trim().split(RegExp(r'\s+')).length;
      final c = text.length;
      final parts = <String>[
        if (showAll || linesOnly) '$l',
        if (showAll || wordsOnly) '$w',
        if (showAll || charsOnly) '$c',
      ];
      return label == null ? parts.join('\t') : '${parts.join('\t')}\t$label';
    }

    if (files.isEmpty) {
      return (exitCode: 0, stdout: '${fmt(stdin)}\n', stderr: '');
    }
    final out = StringBuffer();
    final err = StringBuffer();
    var code = 0;
    for (final f in files) {
      final norm = ctx.resolve(f);
      try {
        final text = await ctx.vfs.readFile(norm);
        ctx.onAccessPath(norm);
        out.writeln(fmt(text, label: norm));
      } on VfsException catch (e) {
        err.writeln('wc: $e');
        code = 1;
      }
    }
    return (exitCode: code, stdout: out.toString(), stderr: err.toString());
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdTr(
    List<String> args,
    String stdin,
  ) async {
    var delete = false;
    final pos = <String>[];
    for (final a in args) {
      if (a == '-d') {
        delete = true;
      } else {
        pos.add(_unescape(a));
      }
    }
    if (pos.isEmpty) {
      return (exitCode: 2, stdout: '', stderr: 'tr: missing operand\n');
    }
    final set1 = _expandTrSet(pos.first);
    if (delete) {
      final chars = set1.split('').toSet();
      final out = stdin.split('').where((c) => !chars.contains(c)).join();
      return (exitCode: 0, stdout: out, stderr: '');
    }
    if (pos.length < 2) {
      return (exitCode: 2, stdout: '', stderr: 'tr: missing second operand\n');
    }
    final set2 = _expandTrSet(pos[1]);
    final map = <String, String>{};
    for (var i = 0; i < set1.length; i++) {
      final repl = i < set2.length ? set2[i] : set2[set2.length - 1];
      map[set1[i]] = repl;
    }
    final out = stdin.split('').map((c) => map[c] ?? c).join();
    return (exitCode: 0, stdout: out, stderr: '');
  }

  static String _expandTrSet(String spec) {
    final out = StringBuffer();
    for (var i = 0; i < spec.length; i++) {
      if (i + 2 < spec.length && spec[i + 1] == '-') {
        final start = spec.codeUnitAt(i);
        final end = spec.codeUnitAt(i + 2);
        if (start <= end) {
          for (var c = start; c <= end; c++) {
            out.writeCharCode(c);
          }
          i += 2;
          continue;
        }
      }
      out.write(spec[i]);
    }
    return out.toString();
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdComm(
    List<String> args,
    VirtualShellContext ctx,
  ) async {
    var suppress1 = false;
    var suppress2 = false;
    var suppress3 = false;
    final files = <String>[];
    for (final a in args) {
      if (a.startsWith('-') && a.length > 1) {
        if (a.contains('1')) suppress1 = true;
        if (a.contains('2')) suppress2 = true;
        if (a.contains('3')) suppress3 = true;
      } else {
        files.add(a);
      }
    }
    if (files.length != 2) {
      return (
        exitCode: 2,
        stdout: '',
        stderr: 'comm: requires exactly 2 files\n',
      );
    }
    final p1 = ctx.resolve(files[0]);
    final p2 = ctx.resolve(files[1]);
    final s1 = _splitLines(await ctx.vfs.readFile(p1));
    final s2 = _splitLines(await ctx.vfs.readFile(p2));
    ctx
      ..onAccessPath(p1)
      ..onAccessPath(p2);
    final set1 = s1.toSet();
    final set2 = s2.toSet();
    final all = <String>{...set1, ...set2}.toList()..sort();
    final out = StringBuffer();
    for (final item in all) {
      final in1 = set1.contains(item);
      final in2 = set2.contains(item);
      if (in1 && in2) {
        if (!suppress3) {
          out.writeln('${suppress1 ? '' : '\t'}${suppress2 ? '' : '\t'}$item');
        }
      } else if (in1) {
        if (!suppress1) out.writeln(item);
      } else if (in2) {
        if (!suppress2) out.writeln('${suppress1 ? '' : '\t'}$item');
      }
    }
    return (exitCode: 0, stdout: out.toString(), stderr: '');
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdDiff(
    List<String> args,
    VirtualShellContext ctx,
  ) async {
    final files = args.where((a) => !a.startsWith('-')).toList();
    if (files.length != 2) {
      return (
        exitCode: 2,
        stdout: '',
        stderr: 'diff: requires exactly 2 files\n',
      );
    }
    final p1 = ctx.resolve(files[0]);
    final p2 = ctx.resolve(files[1]);
    final a = _splitLines(await ctx.vfs.readFile(p1));
    final b = _splitLines(await ctx.vfs.readFile(p2));
    ctx
      ..onAccessPath(p1)
      ..onAccessPath(p2);
    if (a.join('\n') == b.join('\n')) {
      return (exitCode: 0, stdout: '', stderr: '');
    }
    final setA = a.toSet();
    final setB = b.toSet();
    final out = StringBuffer()
      ..writeln('--- $p1')
      ..writeln('+++ $p2');
    for (final line in a) {
      if (!setB.contains(line)) out.writeln('-$line');
    }
    for (final line in b) {
      if (!setA.contains(line)) out.writeln('+$line');
    }
    return (exitCode: 1, stdout: out.toString(), stderr: '');
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdEcho(
    List<String> args,
  ) async {
    var noNewline = false;
    var interpretEscapes = false;
    final rest = <String>[];
    for (final a in args) {
      if (rest.isEmpty && a == '-n') {
        noNewline = true;
      } else if (rest.isEmpty && a == '-e') {
        interpretEscapes = true;
      } else {
        rest.add(a);
      }
    }
    var joined = rest.join(' ');
    if (interpretEscapes) joined = _unescape(joined);
    return (exitCode: 0, stdout: noNewline ? joined : '$joined\n', stderr: '');
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdPrintf(
    List<String> args,
  ) async {
    if (args.isEmpty) return (exitCode: 0, stdout: '', stderr: '');
    var fmt = _unescape(args.first);
    var argIdx = 1;
    fmt = fmt.replaceAllMapped(RegExp(r'%[sd%]'), (m) {
      if (m[0] == '%%') return '%';
      return argIdx < args.length ? args[argIdx++] : '';
    });
    return (exitCode: 0, stdout: fmt, stderr: '');
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdTee(
    List<String> args,
    String stdin,
    VirtualShellContext ctx,
  ) async {
    var append = false;
    final files = <String>[];
    for (final a in args) {
      if (a == '-a') {
        append = true;
      } else if (!a.startsWith('-')) {
        files.add(a);
      }
    }
    for (final f in files) {
      final norm = ctx.resolve(f);
      await ctx.vfs.writeFile(norm, stdin, append: append);
      ctx.onAccessPath(norm);
    }
    return (exitCode: 0, stdout: stdin, stderr: '');
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdMkdir(
    List<String> args,
    VirtualShellContext ctx,
  ) async {
    var recursive = false;
    final dirs = <String>[];
    for (final a in args) {
      if (a == '-p') {
        recursive = true;
      } else if (!a.startsWith('-')) {
        dirs.add(a);
      }
    }
    for (final d in dirs) {
      final norm = ctx.resolve(d);
      await ctx.vfs.mkdir(norm, recursive: recursive);
    }
    return (exitCode: 0, stdout: '', stderr: '');
  }

  Future<({int exitCode, String stdout, String stderr})> _cmdRm(
    List<String> args,
    VirtualShellContext ctx,
  ) async {
    var recursive = false;
    var force = false;
    final targets = <String>[];
    for (final a in args) {
      if (a.startsWith('-') && a.length > 1) {
        if (a.contains('r') || a.contains('R')) recursive = true;
        if (a.contains('f')) force = true;
      } else {
        targets.add(a);
      }
    }
    for (final t in targets) {
      final norm = ctx.resolve(t);
      try {
        await ctx.vfs.remove(norm, recursive: recursive);
      } on VfsException catch (e) {
        if (force && e.code == 'ENOENT') continue;
        rethrow;
      }
    }
    return (exitCode: 0, stdout: '', stderr: '');
  }

  // ---- Helpers ----

  Future<({String text, String? error})> _readInputs(
    List<String> files,
    String stdin,
    VirtualShellContext ctx,
  ) async {
    if (files.isEmpty) return (text: stdin, error: null);
    final buf = StringBuffer();
    for (final f in files) {
      final norm = ctx.resolve(f);
      try {
        final content = await ctx.vfs.readFile(norm);
        ctx.onAccessPath(norm);
        buf.write(content);
        if (content.isNotEmpty && !content.endsWith('\n')) {
          buf.writeln();
        }
      } on VfsException catch (e) {
        return (text: '', error: e.toString());
      }
    }
    return (text: buf.toString(), error: null);
  }

  Future<List<String>> _expandGlob(
    String pattern,
    VirtualShellContext ctx,
  ) async {
    final norm = ctx.resolve(pattern);
    final dir = VfsPath.dirname(norm);
    final base = VfsPath.basename(norm);
    try {
      final entries = await ctx.vfs.listDir(dir);
      final matches = <String>[
        for (final e in entries)
          if (VfsPath.matchGlob(base, e.name)) e.path,
      ]..sort();
      return matches;
    } catch (_) {
      return const <String>[];
    }
  }

  static bool _hasGlob(String value) =>
      value.contains('*') || value.contains('?');

  static bool _isAssignment(String value) =>
      RegExp(r'^[A-Za-z_][A-Za-z0-9_]*=').hasMatch(value);

  static String _expandVariables(
    String raw,
    Map<String, String> env, {
    bool allowExpand = true,
  }) {
    if (!allowExpand || !raw.contains(r'$')) return raw;
    return raw.replaceAllMapped(
      RegExp(
        r'\$\{([A-Za-z_][A-Za-z0-9_]*)(?::-([^}]*))?\}|\$([A-Za-z_][A-Za-z0-9_]*)',
      ),
      (m) {
        final name = m.group(1) ?? m.group(3)!;
        final fallback = m.group(2);
        final v = env[name];
        if (v != null && v.isNotEmpty) return v;
        return fallback ?? '';
      },
    );
  }

  static List<String> _splitLines(String text) {
    if (text.isEmpty) return const <String>[];
    final normalized = text.replaceAll('\r\n', '\n');
    final lines = normalized.split('\n');
    if (lines.isNotEmpty && lines.last.isEmpty) {
      lines.removeLast();
    }
    return lines;
  }

  static List<(int, int?)> _parseFieldSpec(String spec) {
    final result = <(int, int?)>[];
    for (final part in spec.split(',')) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.contains('-')) {
        final pair = trimmed.split('-');
        final start = int.tryParse(pair[0]) ?? 1;
        final end = pair.length > 1 && pair[1].isNotEmpty
            ? int.tryParse(pair[1])
            : null;
        result.add((start, end));
      } else {
        final single = int.tryParse(trimmed);
        if (single != null) result.add((single, single));
      }
    }
    return result;
  }

  static double _parseLeadingNumber(String raw) {
    final m = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(raw.trim());
    return m == null ? 0.0 : (double.tryParse(m[0]!) ?? 0.0);
  }

  static String _unescape(String s) => s
      .replaceAll(r'\t', '\t')
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\r', '\r')
      .replaceAll(r'\\', r'\');
}

// ---- Lexer & Parser AST ----

enum _TokenKind {
  word,
  pipe,
  and,
  or,
  semi,
  redirOut,
  redirAppend,
  mergeStderr,
}

final class _Token {
  const _Token(
    this.kind,
    this.text, {
    this.singleQuoted = false,
    this.doubleQuoted = false,
  });

  final _TokenKind kind;
  final String text;
  final bool singleQuoted;
  final bool doubleQuoted;
}

enum _Connector { start, seq, and, or }

final class _SimpleCommand {
  const _SimpleCommand({
    required this.words,
    this.redirectPath,
    this.redirectAppend = false,
    this.mergeStderrToStdout = false,
  });

  final List<_Token> words;
  final String? redirectPath;
  final bool redirectAppend;
  final bool mergeStderrToStdout;
}

final class _Pipeline {
  const _Pipeline(this.stages);
  final List<_SimpleCommand> stages;
}

final class _ChainNode {
  const _ChainNode(this.connector, this.pipeline);
  final _Connector connector;
  final _Pipeline pipeline;
}

List<_Token> _tokenize(String input) {
  final tokens = <_Token>[];
  var i = 0;
  final n = input.length;

  while (i < n) {
    // Skip whitespace.
    while (i < n && _isSpace(input[i])) {
      i++;
    }
    if (i >= n) break;

    final ch = input[i];
    // Comments starting with # at word boundary.
    if (ch == '#') {
      while (i < n && input[i] != '\n') {
        i++;
      }
      continue;
    }
    if (ch == '\n' || ch == ';') {
      tokens.add(const _Token(_TokenKind.semi, ';'));
      i++;
      continue;
    }
    if (ch == '|') {
      if (i + 1 < n && input[i + 1] == '|') {
        tokens.add(const _Token(_TokenKind.or, '||'));
        i += 2;
      } else {
        tokens.add(const _Token(_TokenKind.pipe, '|'));
        i++;
      }
      continue;
    }
    if (ch == '&') {
      if (i + 1 < n && input[i + 1] == '&') {
        tokens.add(const _Token(_TokenKind.and, '&&'));
        i += 2;
        continue;
      }
      throw const FormatException('background operator "&" is not supported');
    }
    if (ch == '>') {
      if (i + 1 < n && input[i + 1] == '>') {
        tokens.add(const _Token(_TokenKind.redirAppend, '>>'));
        i += 2;
      } else {
        tokens.add(const _Token(_TokenKind.redirOut, '>'));
        i++;
      }
      continue;
    }
    if (input.startsWith('2>&1', i)) {
      tokens.add(const _Token(_TokenKind.mergeStderr, '2>&1'));
      i += 4;
      continue;
    }
    if (input.startsWith('2>/dev/null', i)) {
      i += '2>/dev/null'.length;
      continue;
    }

    // Parse word (possibly concatenating quoted segments).
    final buf = StringBuffer();
    var allSingle = true;
    var anyDouble = false;
    var hadAnyQuote = false;
    while (i < n) {
      final c = input[i];
      if (_isSpace(c) ||
          c == ';' ||
          c == '\n' ||
          c == '|' ||
          c == '&' ||
          c == '>') {
        break;
      }
      if (c == "'") {
        hadAnyQuote = true;
        i++;
        final start = i;
        while (i < n && input[i] != "'") {
          i++;
        }
        if (i >= n) throw const FormatException('unterminated single quote');
        buf.write(input.substring(start, i));
        i++;
      } else if (c == '"') {
        hadAnyQuote = true;
        allSingle = false;
        anyDouble = true;
        i++;
        while (i < n && input[i] != '"') {
          if (input[i] == r'\' && i + 1 < n) {
            final next = input[i + 1];
            if (next == '"' || next == r'\' || next == r'$') {
              buf.write(next);
              i += 2;
              continue;
            }
          }
          buf.write(input[i]);
          i++;
        }
        if (i >= n) throw const FormatException('unterminated double quote');
        i++;
      } else if (c == r'\' && i + 1 < n) {
        allSingle = false;
        buf.write(input[i + 1]);
        i += 2;
      } else {
        allSingle = false;
        buf.write(c);
        i++;
      }
    }
    tokens.add(
      _Token(
        _TokenKind.word,
        buf.toString(),
        singleQuoted: hadAnyQuote && allSingle,
        doubleQuoted: anyDouble,
      ),
    );
  }
  return tokens;
}

bool _isSpace(String ch) => ch == ' ' || ch == '\t' || ch == '\r';

List<_ChainNode> _parseChains(List<_Token> tokens) {
  final chains = <_ChainNode>[];
  var connector = _Connector.start;
  var stages = <_SimpleCommand>[];
  var words = <_Token>[];
  String? redirectPath;
  var redirectAppend = false;
  var mergeStderr = false;

  void flushCommand() {
    if (words.isNotEmpty) {
      stages.add(
        _SimpleCommand(
          words: List<_Token>.of(words),
          redirectPath: redirectPath,
          redirectAppend: redirectAppend,
          mergeStderrToStdout: mergeStderr,
        ),
      );
      words = <_Token>[];
      redirectPath = null;
      redirectAppend = false;
      mergeStderr = false;
    }
  }

  void flushPipeline() {
    flushCommand();
    if (stages.isNotEmpty) {
      chains.add(
        _ChainNode(connector, _Pipeline(List<_SimpleCommand>.of(stages))),
      );
      stages = <_SimpleCommand>[];
    }
  }

  for (var i = 0; i < tokens.length; i++) {
    final t = tokens[i];
    switch (t.kind) {
      case _TokenKind.word:
        words.add(t);
      case _TokenKind.mergeStderr:
        mergeStderr = true;
      case _TokenKind.redirOut:
      case _TokenKind.redirAppend:
        if (i + 1 >= tokens.length || tokens[i + 1].kind != _TokenKind.word) {
          throw const FormatException('missing redirect target');
        }
        redirectAppend = t.kind == _TokenKind.redirAppend;
        redirectPath = tokens[++i].text;
      case _TokenKind.pipe:
        if (words.isEmpty) {
          throw const FormatException('unexpected "|"');
        }
        flushCommand();
      case _TokenKind.semi:
        flushPipeline();
        connector = _Connector.seq;
      case _TokenKind.and:
        if (words.isEmpty && stages.isEmpty) {
          throw const FormatException('unexpected "&&"');
        }
        flushPipeline();
        connector = _Connector.and;
      case _TokenKind.or:
        if (words.isEmpty && stages.isEmpty) {
          throw const FormatException('unexpected "||"');
        }
        flushPipeline();
        connector = _Connector.or;
    }
  }
  flushPipeline();
  return chains;
}
