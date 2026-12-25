import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:enough_convert/enough_convert.dart';
import 'package:html/parser.dart' as html_parser;

import 'forum_fixture.dart';

// Message and notice fixtures must contain reviewed synthetic text only.
const _messageDigests = <String, String>{
  'd-prompt-fid2-system.html':
      'a6bfb4664247f5a6cd266e61fc767f6496251995b281dd4f637e135e5fa14a20',
  'd-notice-system-new.html':
      'a60437ad37ad1397a847abef754fa6556d922663bf785a79afe815bf814ba4e2',
  'd-notice-all.html':
      'd73818c860df68125a680c93f75220a52d40adce1003847bd1a8813ea658ed1d',
  'd-notice-threads-new.html':
      '3e85331f4ba796629af905399ed4120919ec9400c159ecc0abe9d71c98a2f8a0',
  'd-notice-threads-read.html':
      '01c6b043ffb3c8e3bf4ee5a10571395394615a09d16a145ff49d575f04e2f9e7',
  'd-prompt-home-reply.html':
      'e82b55b459643a3dc0531e0ea742a991c6a5bc296b8c1424c85078aac2d28770',
  'd-notice-threads-empty.html':
      'b22c7b799bb2be08d6c9a28a0ef977b8843c50a02f6399d9007a7710a680c242',
  'd-pm-compose.html':
      '95c39c12ace6eeb1226dc85294003ab15ad8612ea6b138bf6808d31422b904e6',
  'd-pm-new.html':
      '2d92df2c32547513a55a96d1f2d091ea726c9cbabc9f66b75ea00ff46c12ee50',
  'd-pm-private-after.html':
      'ef63dc19dd590ac32b01445ff787e1da8e6c68b2f0a485582108c0290af5ea83',
  'd-pm-private.html':
      'a7ce0b1540c673ab1423689cca34dba50e470c139d16d8b7fd2c51b320d929e3',
  'd-pm-rich.html':
      '3eab2a81efc32b691e9af270866a7c4d804b897e7b6f3618d5f742ab4d9ffed6',
  'd-pm-send.xml':
      '04e2236117bfcc5a2e24b40152bb5fa16f00fbe39f233bc844b45d00181b0e97',
  'd-pm-view-sent.html':
      '806e7ad0f61cccd1e9fbf0f4f16b2bc0d3c304d0662479c9e3775d57ef714b21',
  'd-pm-view-unread.html':
      '102b186f95e24c3af597af1792f067f18d90381201380d59e58616c5a41ac6ca',
  'd-prompt-home-cleared.html':
      'ba0744525cf224c1958d00af0e8ba3a664cc6da1285e75e3ddc74279462a29d2',
  'd-prompt-home-new.html':
      '5625c2f10150b8df08c8bf8a49ebb99667c30ccdd4ef89e861fa010cd8a1ed7f',
};

final _expectedFixtures = <String>[
  ..._messageDigests.keys,
  'd-fid2.html',
  'd-fid2-digest.html',
  'd-fid2-guest.html',
  'd-fid2-hot.html',
  'd-fid2-rated.html',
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
  'd-thread-3481045-unnamed-attachment.html',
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
  'login-failed.xml',
  'login-seccode.xml',
  'cloudflare-challenge.html',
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
    final digest = _messageDigests[filename];
    if (digest != null && sha256.convert(bytes).toString() != digest) {
      stderr.writeln('Unreviewed message fixture: $filename');
      failed = true;
      continue;
    }
    final html = filename == 'cloudflare-challenge.html'
        ? utf8.decode(bytes)
        : const GbkCodec(allowInvalid: false).decode(bytes);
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
    if (filename != 'd-pm-send.xml' &&
        !filename.contains('guest') &&
        filename != 'logging.html' &&
        filename != 'login-result.html' &&
        filename != 'login-failed.xml' &&
        filename != 'login-seccode.xml' &&
        filename != 'cloudflare-challenge.html') {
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
    'fixtures: verified (${_expectedFixtures.length} scrubbed fixture files and 1 reviewed forum snapshot)',
  );
}

Directory _rootDirectory(List<String> args) {
  final index = args.indexOf('--root');
  if (index >= 0 && index + 1 < args.length) {
    return Directory(args[index + 1]).absolute;
  }
  return Directory.current.absolute;
}
