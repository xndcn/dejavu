import 'dart:io';

import 'package:crypto/crypto.dart';

/// Only the reviewed projection belongs in Git. The capture format alone
/// cannot tell us whether the free text has been reviewed.
const forumFixture = 'fixtures/4d4y-20261211-13.scrubbed.json.gz';
const _reviewedDigest =
    'd7c383916c63b6fe09cec1d5f9bb46defdf452d6d0e0fc76637229a1aca7b429';

Future<List<int>> readForumFixture(Uri toolDirectory) async {
  final file = File.fromUri(toolDirectory.resolve(forumFixture));
  if (await FileSystemEntity.isLink(file.path)) {
    throw const FormatException('Expected a regular forum fixture');
  }
  final bytes = await file.readAsBytes();
  if (sha256.convert(bytes).toString() != _reviewedDigest) {
    throw const FormatException(
      'Unreviewed forum fixture. Do not commit a private capture.',
    );
  }
  return bytes;
}
