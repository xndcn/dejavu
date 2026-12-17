import 'dart:convert';
import 'dart:isolate';

import 'package:forum_store/forum_store.dart';

import 'document.dart';

LocalImageTextRow encodeArchive(
  OcrDocument doc,
  String siteId,
  String hash,
  String model,
  String revision,
  int time,
) {
  final original = doc.originalText;
  final corrected = doc.corrected ? doc.text : null;
  return LocalImageTextRow(
    siteId: siteId,
    imageHash: hash,
    model: model,
    revision: revision,
    originalText: original,
    correctedText: corrected,
    ocrText: corrected ?? original,
    metadataJson: jsonEncode(doc.metadata),
    updatedAtMs: time,
  );
}

Future<LocalImageTextRow> prepareArchive(
  OcrDocument doc,
  String siteId,
  String hash,
  String model,
) => Isolate.run(() {
  final now = DateTime.now().microsecondsSinceEpoch;
  return encodeArchive(doc, siteId, hash, model, '$hash:$now', now ~/ 1000);
});

OcrDocument decodeArchive(LocalImageTextRow row) => OcrDocument.fromMetadata(
  jsonDecode(row.metadataJson) as Map<String, dynamic>,
  row.originalText,
  row.correctedText,
);

Future<OcrDocument?> readArchive(LocalImageTextRow row) => Isolate.run(() {
  try {
    if (!row.revision.startsWith('${row.imageHash}:')) return null;
    return decodeArchive(row);
  } catch (_) {
    // An unreadable layout will be reconstructed from the original pixels.
    return null;
  }
});
