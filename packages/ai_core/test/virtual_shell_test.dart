import 'package:ai_core/ai_core.dart';
import 'package:test/test.dart';

void main() {
  group('VfsPath', () {
    test('normalizes relative, parent, and duplicate slashes', () {
      expect(VfsPath.normalize('threads/123', cwd: '/'), '/threads/123');
      expect(
        VfsPath.normalize('../me/notes', cwd: '/threads/123'),
        '/threads/me/notes',
      );
      expect(VfsPath.normalize('/a//b/./c/../d'), '/a/b/d');
      expect(VfsPath.dirname('/threads/123/posts.md'), '/threads/123');
      expect(VfsPath.basename('/threads/123/posts.md'), 'posts.md');
      expect(VfsPath.isWritableTmp('/tmp/out.tsv'), isTrue);
      expect(VfsPath.isWritableTmp('/threads/1/posts.md'), isFalse);
      expect(VfsPath.matchGlob('*.md', 'posts.md'), isTrue);
      expect(VfsPath.matchGlob('p??.md', 'p01.md'), isTrue);
      expect(VfsPath.matchGlob('p??.md', 'p1.md'), isFalse);
    });
  });

  group('VirtualShell core pipelines, redirections, variables, and commands', () {
    late StaticMemoryVfs vfs;
    late VirtualShell sh;

    setUp(() {
      vfs = StaticMemoryVfs(
        initialFiles: <String, String>{
          '/docs/items.tsv':
              'id\tcategory\tprice\tname\n'
              '1\tmac\t3650\tMac Mini M4 16+256\n'
              '2\tmac\t4200\tMac Mini M4 16+512\n'
              '3\tcamera\t8500\tSony 35mm GM\n'
              '4\tmac\t3899\tMac Mini M4 24+256\n',
          '/docs/a.txt': 'alpha\nbeta\ngamma\n',
          '/docs/b.txt': 'beta\ngamma\ndelta\n',
          '/docs/sub/note.md':
              'Line 1: hello\nLine 2: Mac Mini\nLine 3: world\n',
        },
      );
      sh = VirtualShell(vfs: vfs);
    });

    test('supports ls, tree, find, cd, pwd, and cat -n', () async {
      final lsRes = await sh.execute('ls -l /docs');
      expect(lsRes.ok, isTrue);
      expect(lsRes.stdout, contains('items.tsv'));
      expect(lsRes.stdout, contains('sub/'));

      final treeRes = await sh.execute('tree -L 2 /docs');
      expect(treeRes.ok, isTrue);
      expect(treeRes.stdout, contains('note.md'));

      final findRes = await sh.execute('find /docs -type f -name "*.md"');
      expect(findRes.ok, isTrue);
      expect(findRes.stdout.trim(), '/docs/sub/note.md');

      final cdRes = await sh.execute('cd /docs && pwd');
      expect(cdRes.ok, isTrue);
      expect(cdRes.stdout.trim(), '/docs');

      final catRes = await sh.execute('cat -n a.txt');
      expect(catRes.ok, isTrue);
      expect(catRes.stdout, contains('1\talpha'));
      expect(catRes.stdout, contains('3\tgamma'));
    });

    test(
      'supports pipes, grep/rg, cut, sort -n -r, uniq -c, wc, head, tail, sed, tr',
      () async {
        final pipeRes = await sh.execute(
          'grep -i mac /docs/items.tsv | cut -f3,4 | sort -n -r | head -n 2',
        );
        expect(pipeRes.ok, isTrue);
        final lines = pipeRes.stdout.trim().split('\n');
        expect(lines, hasLength(2));
        expect(lines.first, startsWith('4200'));
        expect(lines.last, startsWith('3899'));

        final uniqRes = await sh.execute(
          'tail -n +2 /docs/items.tsv | cut -f2 | sort | uniq -c | sort -nr',
        );
        expect(uniqRes.ok, isTrue);
        expect(uniqRes.stdout, contains('3 mac'));
        expect(uniqRes.stdout, contains('1 camera'));

        final wcRes = await sh.execute('wc -l /docs/a.txt');
        expect(wcRes.ok, isTrue);
        expect(wcRes.stdout.trim(), startsWith('3'));

        final sedRange = await sh.execute('sed -n "2,3p" /docs/sub/note.md');
        expect(sedRange.ok, isTrue);
        expect(sedRange.stdout, contains('Line 2: Mac Mini'));
        expect(sedRange.stdout, isNot(contains('Line 1')));

        final sedSub = await sh.execute(
          'echo "a-b-c" | sed "s/-/_/g" | tr a-z A-Z',
        );
        expect(sedSub.ok, isTrue);
        expect(sedSub.stdout.trim(), 'A_B_C');

        final rgRes = await sh.execute('rg -n "mac mini" /docs');
        expect(rgRes.ok, isTrue);
        expect(rgRes.stdout, contains('/docs/items.tsv:'));
        expect(rgRes.stdout, contains('/docs/sub/note.md:2:'));

        final grepAfter = await sh.execute(
          'grep -A 1 "Line 1" /docs/sub/note.md',
        );
        expect(grepAfter.ok, isTrue);
        expect(grepAfter.stdout, contains('Line 1'));
        expect(grepAfter.stdout, contains('Line 2'));
        expect(grepAfter.stdout, isNot(contains('Line 3')));

        final grepBefore = await sh.execute(
          'grep -B 1 "Line 3" /docs/sub/note.md',
        );
        expect(grepBefore.ok, isTrue);
        expect(grepBefore.stdout, contains('Line 2'));
        expect(grepBefore.stdout, contains('Line 3'));
        expect(grepBefore.stdout, isNot(contains('Line 1')));
      },
    );

    test(
      'supports /tmp writes, append, tee, comm, diff, mkdir, rm and blocks read-only writes',
      () async {
        final roErr = await sh.execute('echo hack > /docs/a.txt');
        expect(roErr.ok, isFalse);
        expect(roErr.stderr, contains('EROFS'));

        final rwRes = await sh.execute(
          'mkdir -p /tmp/work && echo "first" > /tmp/work/log.txt && echo "second" >> /tmp/work/log.txt && cat /tmp/work/log.txt',
        );
        expect(rwRes.ok, isTrue);
        expect(rwRes.stdout, 'first\nsecond\n');

        final teeRes = await sh.execute(
          'printf "x\\ny\\n" | tee /tmp/tee.txt | wc -l',
        );
        expect(teeRes.ok, isTrue);
        expect(teeRes.stdout.trim(), '2');
        expect(await vfs.readFile('/tmp/tee.txt'), 'x\ny\n');

        final commRes = await sh.execute('comm -12 /docs/a.txt /docs/b.txt');
        expect(commRes.ok, isTrue);
        expect(commRes.stdout, contains('beta'));
        expect(commRes.stdout, contains('gamma'));
        expect(commRes.stdout, isNot(contains('alpha')));

        final diffRes = await sh.execute('diff /docs/a.txt /docs/b.txt');
        expect(diffRes.exitCode, 1);
        expect(diffRes.stdout, contains('-alpha'));
        expect(diffRes.stdout, contains('+delta'));

        final rmRes = await sh.execute('rm -rf /tmp/work && ls /tmp');
        expect(rmRes.ok, isTrue);
        expect(rmRes.stdout, isNot(contains('work')));
      },
    );

    test(
      'supports variables, logical chains &&/||, globs, and spill-to-tmp on long output',
      () async {
        final varRes = await sh.execute(
          r'TARGET=mac && grep "$TARGET" /docs/items.tsv | wc -l',
        );
        expect(varRes.ok, isTrue);
        expect(varRes.stdout.trim(), '3');

        final orRes = await sh.execute(
          'grep "NONEXISTENT" /docs/a.txt || echo fallback_ok',
        );
        expect(orRes.ok, isTrue);
        expect(orRes.stdout.trim(), 'fallback_ok');

        final globRes = await sh.execute('ls /docs/*.txt');
        expect(globRes.ok, isTrue);
        expect(globRes.stdout, contains('a.txt'));
        expect(globRes.stdout, contains('b.txt'));

        // Spill test with small inline cap.
        final smallSh = VirtualShell(
          vfs: vfs,
          limits: const VirtualShellLimits(maxInlineOutputChars: 120),
        );
        await vfs.writeFile(
          '/tmp/big.txt',
          List<String>.filled(40, '0123456789').join('\n'),
        );
        final spillRes = await smallSh.execute('cat /tmp/big.txt');
        expect(spillRes.ok, isTrue);
        expect(spillRes.truncated, isTrue);
        expect(spillRes.spilledPath, '/tmp/cmd_out_1.txt');
        expect(spillRes.stdout, contains('/tmp/cmd_out_1.txt'));
        expect(
          (await vfs.readFile('/tmp/cmd_out_1.txt')).length,
          greaterThan(300),
        );
      },
    );

    test(
      'default shell inlines 20,000 characters and spills longer output',
      () async {
        // cat includes a trailing newline in stdout.
        await vfs.writeFile('/tmp/batch', '字' * 19999);
        final exact = await sh.execute('cat /tmp/batch');
        expect(exact.stdout, hasLength(20000));
        expect(exact.spilledPath, isNull);
        await vfs.writeFile('/tmp/batch', '字' * 20000);
        expect((await sh.execute('cat /tmp/batch')).spilledPath, isNotNull);
      },
    );

    test('enforces cancellation and command limits', () async {
      final token = LlmCancelToken()..cancel();
      await expectLater(
        sh.execute('ls /docs', cancelToken: token),
        throwsA(isA<LlmCancelledException>()),
      );

      final tightSh = VirtualShell(
        vfs: vfs,
        limits: const VirtualShellLimits(maxCommandsPerRun: 2),
      );
      final limitRes = await tightSh.execute('echo 1; echo 2; echo 3');
      expect(limitRes.ok, isFalse);
      expect(limitRes.stderr, contains('command limit'));
    });
  });
}
