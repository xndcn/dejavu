import 'dart:io';

import 'package:enough_convert/enough_convert.dart';
import 'package:html/parser.dart' as html_parser;

import 'forum_fixture.dart';

const _expectedFixtures = <String>[
  'd-fid2.html',
  'd-fid2-digest.html',
  'd-fid2-guest.html',
  'd-fid2-hot.html',
  'd-fid6.html',
  'd-fid63.html',
  'd-fid64.html',
  'd-fid70.html',
  'd-lastpost-2602293.html',
  'd-thread-3075777.html',
  'd-thread-3259384.html',
  'd-thread-3477299.html',
  'd-thread-3477540.html',
  'd-thread-3477742-p1.html',
  'd-thread-3477811.html',
  'd-thread-3477894.html',
  'd-thread-3477930.html',
  'd-thread-3477968.html',
  'd-thread-3479930.html',
  'd-thread-3479930-after-reply.html',
  'd-video-shares.html',
  'd-post-newthread-fid2.html',
  'd-post-newthread-fid6.html',
  'd-post-reply-3479930.html',
  'd-post-reppost-3479930.html',
  'd-post-repquote-3479930.html',
  'd-post-edit-reply-3479930.html',
  'd-space-self.html',
  'd-space-141634.html',
  'd-user-threads-141634.html',
  'd-favorites-thread.html',
  'd-my-threads.html',
  'd-my-posts.html',
  'd-search-form.html',
  'd-search-results-p1.html',
  'd-search-results-p2.html',
  'd-search-title-results.html',
  'd-search-fid6-cn.html',
  'd-search-fulltext-cn.html',
  'd-search-empty.html',
  'logging.html',
  'login-result.html',
];

const _forbiddenBasenames = <String>{
  'discuz-logging.php',
  'common.js',
  'discuz-md5.js',
  'login.headers',
  'forum.headers',
};

final _residualFormhash = RegExp(
  r'formhash(?:=|"(?:\s+id="formhash")?\s+value=")(?!00000000)[0-9a-fA-F]{8}',
);
final _residualUploadHash = RegExp(
  r'name="hash"\s+value="(?!0{32})[0-9a-fA-F]{32}"',
);
final _residualAttachment = RegExp(
  r'attachment\.php\?aid=(?!SCRUBBED(?=["&\s<]|$))[^"&\s<]+',
);

Future<void> main(List<String> args) async {
  final root = _rootDirectory(args);
  final fixtureDir = Directory(
    '${root.path}/packages/discuz7_adapter/test/fixtures',
  );
  if (!fixtureDir.existsSync()) {
    stderr.writeln('Missing fixture directory: ${fixtureDir.path}');
    exitCode = 1;
    return;
  }

  var failed = false;
  try {
    await readForumFixture(root.uri.resolve('tool/'));
  } on FileSystemException {
    stderr.writeln('Missing reviewed forum fixture');
    failed = true;
  } on FormatException catch (error) {
    stderr.writeln(error.message);
    failed = true;
  }

  // Verify no forbidden third-party or header files were committed.
  for (final entity in root.listSync(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final path = entity.path;
    if (path.contains('/.git/') ||
        path.contains('/.dart_tool/') ||
        path.contains('/build/')) {
      continue;
    }
    final name = path.split('/').last;
    if (_forbiddenBasenames.contains(name) ||
        name.endsWith('.headers') ||
        (path.startsWith('${root.path}/tool/fixtures/') &&
            name.endsWith('.gz') &&
            path != '${root.path}/tool/$forumFixture')) {
      stderr.writeln('Forbidden file detected: $path');
      failed = true;
    }
  }

  for (final filename in _expectedFixtures) {
    final file = File('${fixtureDir.path}/$filename');
    if (!file.existsSync()) {
      stderr.writeln('Missing fixture: $filename');
      failed = true;
      continue;
    }
    final bytes = file.readAsBytesSync();
    final html = const GbkCodec(allowInvalid: false).decode(bytes);
    if (_residualFormhash.hasMatch(html)) {
      stderr.writeln('Residual unscrubbed formhash in $filename');
      failed = true;
    }
    if (_residualUploadHash.hasMatch(html)) {
      stderr.writeln('Residual unscrubbed upload hash in $filename');
      failed = true;
    }
    if (_residualAttachment.hasMatch(html)) {
      stderr.writeln('Residual unscrubbed attachment token in $filename');
      failed = true;
    }
    if (!filename.contains('guest') &&
        filename != 'logging.html' &&
        filename != 'login-result.html') {
      final link = html_parser
          .parse(html)
          .querySelector('div#umenu a[href*="space.php?uid="]');
      final href = link?.attributes['href'] ?? '';
      final username = link?.text.trim() ?? '';
      if (username != 'testuser' || !href.contains('uid=1')) {
        stderr.writeln(
          'Unexpected logged-in identity in $filename: $username ($href)',
        );
        failed = true;
      }
    }
  }

  if (failed) {
    stderr.writeln('fixtures: verification failed');
    exitCode = 1;
    return;
  }
  stdout.writeln(
    'fixtures: verified (${_expectedFixtures.length} scrubbed GBK files and 1 reviewed forum snapshot)',
  );
}

Directory _rootDirectory(List<String> args) {
  final index = args.indexOf('--root');
  if (index >= 0 && index + 1 < args.length) {
    return Directory(args[index + 1]).absolute;
  }
  return Directory.current.absolute;
}
