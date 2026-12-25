import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:ai_core/ai_core.dart';
import 'package:crypto/crypto.dart';
import 'package:dejavu/core/ai_image_loader_bridge.dart';
import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/ocr/archive.dart';
import 'package:dejavu/core/ocr/engine.dart';
import 'package:dejavu/core/ocr/models.dart';
import 'package:dejavu/core/ocr_service.dart';
import 'package:drift/native.dart';
import 'package:forum_store/forum_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forum_core/forum_core.dart';
import 'package:image/image.dart' as im;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/image_fixtures.dart';

class _Installed extends OcrModelStore {
  _Installed(super.root);
  @override
  Future<bool> verified(OcrModel model) async => true;
}

class _Missing extends OcrModelStore {
  _Missing(
    super.root, {
    this.installed = const <OcrModel>{},
    this.autoComplete = false,
  });
  final Set<OcrModel> installed;
  final bool autoComplete;
  final started = <OcrModel>[];
  final gates = <OcrModel, Completer<void>>{};

  @override
  Future<bool> verified(OcrModel model) async => installed.contains(model);

  @override
  Future<void> install(
    OcrModel model,
    CancelToken token,
    void Function(double) onProgress,
  ) async {
    started.add(model);
    onProgress(autoComplete ? 1 : .42);
    if (autoComplete) return;
    final gate = gates.putIfAbsent(model, Completer<void>.new);
    await Future.any<void>([gate.future, token.whenCancel]);
  }

  void finish(OcrModel model) {
    final gate = gates.putIfAbsent(model, Completer<void>.new);
    if (!gate.isCompleted) gate.complete();
  }

  @override
  Future<void> remove(OcrModel model) async {}
}

class _DelayedPreferences implements SharedPreferences {
  final values = <String, String>{};
  final saving = Completer<void>();
  final release = Completer<void>();
  bool writable = true;
  final bools = <String, bool>{};
  @override
  String? getString(String key) => values[key];
  @override
  bool? getBool(String key) => bools[key];
  @override
  bool containsKey(String key) =>
      values.containsKey(key) || bools.containsKey(key);
  @override
  Set<String> getKeys() => {...values.keys, ...bools.keys};
  @override
  Object? get(String key) => values[key] ?? bools[key];
  @override
  Future<bool> setString(String key, String value) async {
    if (!saving.isCompleted) {
      saving.complete();
      await release.future;
    }
    if (writable) values[key] = value;
    return writable;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    if (writable) bools[key] = value;
    return writable;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _url = 'https://forum.test/ocr.png';
const _target = AiImageTarget(
  threadId: '1',
  postId: '2',
  floor: 1,
  imageIndex: 1,
  image: ImageBlock(url: _url),
  ref: '#1·1',
);
const _doc = OcrDocument(
  width: 240,
  height: 200,
  lines: [
    OcrLine(
      original: '2340',
      rect: Rect.fromLTRB(70, 60, 150, 80),
      edges: [70, 90, 110, 130, 150],
    ),
    OcrLine(
      original: '例',
      rect: Rect.fromLTRB(60, 120, 80, 140),
      edges: [60, 80],
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late SharedPreferences prefs;
  var calls = 0;
  late ImageStoreFixture fixture;
  late DejavuDatabase database;
  OcrService create({OcrRunner? runner, LocalImageTextStore? search}) {
    final s = OcrService(
      prefs,
      dir,
      models: _Installed(dir),
      archive: search ?? LocalImageTextStore(database, '4d4y'),
      runner:
          runner ??
          (d, m, bytes, avif, progress, token) async {
            calls++;
            progress(.6);
            return _doc;
          },
    );
    addTearDown(s.dispose);
    return s;
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ocr-test');
    addTearDown(() => dir.delete(recursive: true));
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    database = DejavuDatabase(NativeDatabase.memory());
    addTearDown(() => database.close());
    calls = 0;
    fixture = await ImageStoreFixture.create();
    addTearDown(fixture.dispose);
    fixture.http.reply(_url, await photoBytes(240, 200));
  });

  Future<void> index(
    OcrService service,
    CachedForumImage image, {
    bool thumbnail = false,
    List<double>? progress,
  }) => service.indexReaderImage(
    _target.ocrOrigin,
    image,
    thumbnail: thumbnail,
    wanted: () => true,
    onProgress: (v) => progress?.add(v),
  );

  test(
    'Tiny previews are searchable but never selectable, and a gallery original supersedes them across restarts',
    () async {
      final models = <OcrModel>[];
      final service = create(
        runner: (_, model, bytes, avif, progress, token) async {
          models.add(model);
          progress(.75);
          if (model == OcrModel.small) {
            return const OcrDocument(
              width: 240,
              height: 200,
              lines: [
                OcrLine(
                  original: '全文正确',
                  rect: Rect.fromLTRB(1, 1, 9, 3),
                  edges: [1, 3, 5, 7, 9],
                ),
              ],
            );
          }
          return _doc;
        },
      );
      const source = ForumImageSource(
        _url,
        thumbUrl: 'https://forum.test/preview',
      );
      fixture.http.reply(source.thumbUrl!, await photoBytes(120, 100));
      await fixture.store.ensureThumbnail(source);
      final preview = fixture.store.watch(source.thumbUrl!).value.image!;
      expect(service.autoOcr, isTrue);
      await index(service, preview, thumbnail: true);
      expect(models, isEmpty);
      await service.activate(OcrModel.small);
      final progress = <double>[];
      await index(service, preview, thumbnail: true, progress: progress);
      await index(service, preview, thumbnail: true, progress: progress);
      expect(models, [OcrModel.tiny]);
      expect(progress, [0, .75]);
      expect(service.page(_url), isNull);
      expect(service.watch(_url).value.document, isNull);
      final search = UnifiedLocalSearchStore(database, siteId: '4d4y');
      expect(
        (await search.searchAll('2340')).hits.single.imageKey,
        _target.key,
      );
      expect(fixture.http.requests, hasLength(1));
      final original = (await fixture.store.ensureFullImage(source))!;
      await service.recognize(_url, original, origin: _target.ocrOrigin);
      expect(models, [OcrModel.tiny, OcrModel.small]);
      expect((await search.searchAll('2340')).hits, isEmpty);
      expect((await search.searchAll('全文正确')).hits.single.postId, '2');
      final after = create();
      await index(after, original);
      await after.recognize(_url, original, origin: _target.ocrOrigin);
      expect(after.page(_url)!.lines, ['全文正确']);
      expect(calls, 0);
      expect(fixture.http.requests, hasLength(2));
    },
  );

  test(
    'reader and gallery share Tiny original work, auto opt-out does not disable the gallery',
    () async {
      final started = Completer<void>(), release = Completer<void>();
      final service = create(
        runner: (_, model, bytes, avif, progress, token) async {
          calls++;
          started.complete();
          await release.future;
          progress(.8);
          return _doc;
        },
      );
      await service.activate(OcrModel.tiny);
      final original = (await fixture.store.ensureFullImage(
        const ForumImageSource(_url),
      ))!;
      final reader = index(service, original);
      await started.future;
      final watch = service.watch(_url);
      final updates = <double?>[];
      watch.addListener(() => updates.add(watch.value.progress));
      final gallery = service.recognize(
        _url,
        original,
        origin: _target.ocrOrigin,
      );
      release.complete();
      await reader;
      expect((await gallery)!.text, _doc.text);
      expect(updates, contains(.8));
      expect(calls, 1);
      await service.setAutoOcr(false);
      final after = create();
      await after.initialized;
      expect(after.autoOcr, isFalse);
      expect(after.enabled, isTrue);
      await after.activate(OcrModel.small);
      await index(after, original);
      expect(calls, 1);
      await after.recognize(_url, original, origin: _target.ocrOrigin);
      expect(calls, 2);
      expect(fixture.http.requests, hasLength(1));
    },
  );

  test('a failed Small upgrade leaves the Tiny original searchable', () async {
    final models = <OcrModel>[];
    final service = create(
      runner: (_, model, bytes, avif, progress, token) async {
        models.add(model);
        if (model == OcrModel.small) throw const FormatException();
        return _doc;
      },
    );
    await service.activate(OcrModel.small);
    final original = (await fixture.store.ensureFullImage(
      const ForumImageSource(_url),
    ))!;
    await index(service, original);
    expect(service.page(_url), isNull);
    expect(
      await service.recognize(_url, original, origin: _target.ocrOrigin),
      isNull,
    );
    expect(models, [OcrModel.tiny, OcrModel.small]);
    final search = UnifiedLocalSearchStore(database, siteId: '4d4y');
    expect((await search.searchAll('2340')).hits.single.postId, '2');
    await service.activate(OcrModel.tiny);
    expect(
      (await service.recognize(
        _url,
        original,
        origin: _target.ocrOrigin,
      ))!.text,
      _doc.text,
    );
    expect(models, hasLength(2));
  });

  test(
    'cancelling auto OCR discards queued and late results without cancelling foreground OCR',
    () async {
      final started = Completer<LlmCancelToken>(), release = Completer<void>();
      final service = create(
        runner: (_, model, bytes, avif, progress, token) async {
          calls++;
          started.complete(token);
          await release.future;
          return _doc;
        },
      );
      await service.activate(OcrModel.small);
      final original = (await fixture.store.ensureFullImage(
        const ForumImageSource(_url),
      ))!;
      final first = index(service, original);
      final token = await started.future;
      final second = index(service, original);
      await service.setAutoOcr(false);
      expect(token.isCancelled, isTrue);
      expect(service.generation.isCancelled, isFalse);
      release.complete();
      await Future.wait([first, second]);
      expect(calls, 1);
      expect(
        await database.select(database.localImageTextTable).get(),
        isEmpty,
      );
    },
  );

  test(
    'opting out during preference commit never re-enables OCR on restart',
    () async {
      final delayed = _DelayedPreferences();
      prefs = delayed;
      final s = create();
      final enabling = s.activate(OcrModel.small);
      await delayed.saving.future;
      final disable = s.disable();
      await Future<void>.delayed(Duration.zero);
      delayed.release.complete();
      await Future.wait([enabling, disable]);
      expect(s.enabled, isFalse);
      final restored = create();
      await restored.initialized;
      expect(restored.enabled, isFalse);
      await restored.activate(OcrModel.tiny);
      expect(restored.enabled, isTrue);
      delayed.writable = false;
      await restored.disable();
      expect(restored.error, isNotNull);
    },
  );

  test(
    'render rows and wrapped Chinese without changing evidence line IDs',
    () {
      const doc = OcrDocument(
        width: 100,
        height: 100,
        lines: [
          OcrLine(
            original: '新闻',
            rect: Rect.fromLTRB(2, 0, 24, 10),
            edges: [2, 13, 24],
          ),
          OcrLine(
            original: '作者',
            rect: Rect.fromLTRB(31, 1, 52, 11),
            edges: [31, 41, 52],
          ),
          OcrLine(
            original: '黑',
            rect: Rect.fromLTRB(2, 18, 96, 28),
            edges: [2, 96],
          ),
          OcrLine(
            original: '龙江',
            rect: Rect.fromLTRB(2, 34, 36, 44),
            edges: [2, 19, 36],
          ),
        ],
      );
      expect(doc.text, '新闻 作者\n黑龙江');
      expect(doc.lines, hasLength(4));
      // A full-width headline and a byline separated by almost one
      // line-height are distinct, even when their left edges align.
      expect(
        doc.separator(
          const Rect.fromLTRB(5, 10, 95, 30),
          const Rect.fromLTRB(3, 49, 80, 65),
        ),
        '\n',
      );
    },
  );

  test(
    'metadata has ranges without text and restores supplementary characters after a length change',
    () {
      final doc = OcrDocument(
        width: 240,
        height: 200,
        lines: [
          _doc.lines.first.edit('340'),
          const OcrLine(
            original: '🔍好',
            rect: Rect.fromLTRB(60, 120, 100, 140),
            edges: [60, 80, 100],
          ),
        ],
      );
      final record = encodeArchive(doc, '4d4y', 'abcd', 'tiny', 'abcd:1', 1);
      expect(record.metadataJson, isNot(contains('🔍')));
      expect(record.metadataJson, isNot(contains('2340')));
      expect(record.originalText, '2340\n🔍好');
      expect(record.correctedText, '340\n🔍好');
      final restored = decodeArchive(record);
      expect(restored.text, doc.text);
      expect(restored.lines.last.correction, isNull);
      expect(restored.lines.first.edges, _doc.lines.first.edges);
    },
  );

  test(
    'different URLs share a persisted recognition and edits across a database restart',
    () async {
      final file = File('${dir.path}/test.sqlite');
      await database.close();
      var db = database = DejavuDatabase(NativeDatabase(file));
      final service = create(search: LocalImageTextStore(db, '4d4y'));
      await service.activate(OcrModel.tiny);
      final image = (await fixture.store.ensureFullImage(
        const ForumImageSource(_url),
      ))!;
      await service.recognize(_url, image, origin: _target.ocrOrigin);
      const alias = 'https://forum.test/other.png';
      const origin = (
        url: alias,
        threadId: '2',
        postId: '3',
        floor: 2,
        imageIndex: 1,
      );
      await service.recognize(alias, image, origin: origin);
      expect(calls, 1);
      expect(await db.select(db.localImageTextTable).get(), hasLength(1));
      expect(await db.select(db.localImageSourceTable).get(), hasLength(2));
      await service.correct(_url, service.page(_url)!.revision, {
        1: '340',
      }, LlmCancelToken());
      expect(service.page(alias)!.lines.first, '340');
      await db.close();
      db = database = DejavuDatabase(NativeDatabase(file));
      final reopened = create(search: LocalImageTextStore(db, '4d4y'));
      final saved = await reopened.recognize(alias, image, origin: origin);
      expect(saved!.lines.first.correction, '340');
      await reopened.restore(alias);
      expect(
        (await UnifiedLocalSearchStore(
          db,
          siteId: '4d4y',
        ).searchAll('2340')).hits,
        hasLength(2),
      );
      expect(calls, 1);
    },
  );

  test(
    'gallery indexing, correction and restoration store no standalone files',
    () async {
      final db = database;
      final index = LocalImageTextStore(db, '4d4y');
      final search = UnifiedLocalSearchStore(db, siteId: '4d4y');
      final service = create(search: index);
      await service.activate(OcrModel.tiny);
      final image = (await fixture.store.ensureFullImage(
        const ForumImageSource(_url),
      ))!;
      await service.recognize(_url, image, origin: _target.ocrOrigin);
      expect((await search.searchAll('2340')).hits.single.postId, '2');
      expect(
        await DriftImageReadingStore(db).loadByKey('4d4y', _target.key),
        isNull,
      );
      final loader = AiImageLoaderBridge(
        fixture.store,
        (id) => Uri.parse('https://forum.test/'),
        ocr: service,
      );
      final token = LlmCancelToken();
      final page = (await loader.readText(_target, token))!;
      await loader.correctText(_target, page, {1: '340'}, token);
      expect((await search.searchAll('2340')).hits, isEmpty);
      expect(
        (await search.searchAll('340')).hits.single.snippet,
        contains('340'),
      );
      await service.restore(_url);
      expect((await search.searchAll('2340')).hits, hasLength(1));
      await service.disable();
      expect((await search.searchAll('2340')).hits, hasLength(1));
      expect(calls, 1);

      final record = await db.select(db.localImageTextTable).getSingle();
      expect(record.originalText, '2340\n例');
      expect(record.correctedText, isNull);
      expect(record.metadataJson, isNot(contains('例')));
      expect(Directory('${dir.path}/text').existsSync(), isFalse);
      expect(fixture.http.requests, hasLength(1));
      expect(calls, 1);
    },
  );

  test(
    'disabled by default, single flight across gallery and AI, revision-bound crops, edits and durable restore',
    () async {
      final service = create();
      final loader = AiImageLoaderBridge(
        fixture.store,
        (id) => Uri.parse('https://forum.test/'),
        ocr: service,
      );
      final token = LlmCancelToken();
      expect(await loader.readText(_target, token), isNull);
      expect(fixture.http.requests, isEmpty);
      await service.activate(OcrModel.tiny);
      final original = (await fixture.store.ensureFullImage(
        const ForumImageSource(_url),
      ))!;
      final status = service.watch(_url);
      final progress = <double?>[];
      status.addListener(() => progress.add(status.value.progress));
      final (doc, page) = await (
        service.recognize(_url, original),
        loader.readText(_target, token),
      ).wait;
      expect(doc!.text, '2340\n例');
      expect(page!.lines, ['2340', '例']);
      expect(calls, 1);
      expect(progress, [0, .6, null]);
      final images = (await loader.viewRegions(_target, page, [
        (start: 1, end: 1),
        (start: 2, end: 2),
      ], token))!;
      expect(images, hasLength(2));
      expect(images.last.width, 48);
      final image = images.first;
      final crop = im.decodeJpg(base64Decode(image.base64Data))!;
      expect(crop.width, 108);
      expect(crop.height, 48);
      expect(crop.exif.isEmpty, isTrue);
      expect(
        await loader.viewRegions(_target, page, [(start: 0, end: 2)], token),
        isNull,
      );
      expect(
        await loader.viewRegions(_target, page, [(start: 1, end: 3)], token),
        isNull,
      );
      await loader.correctText(_target, page, {1: '340'}, token);
      expect(status.value.document!.text, '340\n例');
      expect(status.value.document!.originalText, '2340\n例');
      await loader.correctText(_target, page, {1: '999'}, token);
      expect(status.value.document!.text, '340\n例');
      expect(
        await loader.viewRegions(_target, page, [(start: 1, end: 1)], token),
        isNull,
      );
      expect(fixture.http.requests, hasLength(1));
      final after = create();
      final saved = (await after.recognize(_url, original))!;
      expect(saved.corrected, isTrue);
      expect(saved.lines.first.edges, _doc.lines.first.edges);
      expect(calls, 1);
      await after.restore(_url);
      expect((await create().recognize(_url, original))!.text, _doc.text);
      expect(calls, 1);
      await after.activate(OcrModel.small);
      expect(after.watch(_url).value.document, isNull);
      await after.recognize(_url, original);
      expect(calls, 2);
      await after.disable();
      expect(await after.recognize(_url, original), isNull);
      expect(calls, 2);
    },
  );

  test(
    'a changed original triggers fresh OCR before evidence is sent, even for the same cache object',
    () async {
      final replacement = im.encodePng(im.Image(width: 240, height: 200));
      final s = create(
        runner: (d, m, bytes, avif, progress, token) async {
          calls++;
          return base64Encode(bytes) == base64Encode(replacement)
              ? const OcrDocument(
                  width: 240,
                  height: 200,
                  lines: [
                    OcrLine(
                      original: '其他',
                      rect: Rect.fromLTRB(20, 30, 60, 50),
                      edges: [20, 40, 60],
                    ),
                  ],
                )
              : _doc;
        },
      );
      await s.activate(OcrModel.tiny);
      final original = (await fixture.store.ensureFullImage(
        const ForumImageSource(_url),
      ))!;
      final loader = AiImageLoaderBridge(
        fixture.store,
        (id) => Uri.parse('https://forum.test/'),
        ocr: s,
      );
      final token = LlmCancelToken();
      final page = (await loader.readText(_target, token))!;
      expect(page.lines, ['2340', '例']);
      await original.file.writeAsBytes(replacement);
      expect(
        await loader.viewRegions(_target, page, [(start: 1, end: 1)], token),
        isNull,
      );
      await loader.correctText(_target, page, {1: '340'}, token);
      expect(s.watch(_url).value.document!.corrected, isFalse);
      final refreshed = (await loader.readText(_target, token))!;
      expect(refreshed.lines, ['其他']);
      expect(refreshed.revision, isNot(page.revision));
      expect(calls, 2);
      expect(fixture.http.requests, hasLength(1));
    },
  );

  test(
    'disabling while recognition is running cancels and does not publish partial results',
    () async {
      final started = Completer<LlmCancelToken>(), release = Completer<void>();
      final s = create(
        runner: (d, m, bytes, avif, progress, token) async {
          started.complete(token);
          await release.future;
          return _doc;
        },
      );
      await s.activate(OcrModel.small);
      final original = (await fixture.store.ensureFullImage(
        const ForumImageSource(_url),
      ))!;
      final op = s.recognize(_url, original);
      final token = await started.future;
      await s.disable();
      release.complete();
      expect(token.isCancelled, isTrue);
      expect(await op, isNull);
      expect(s.watch(_url).value.document, isNull);
      expect(Directory('${dir.path}/text').existsSync(), isFalse);
    },
  );

  test('invalid downloaded weights never replace the active model', () async {
    final fake = ImageHttpFixture();
    final asset = OcrModel.tiny.assets.first;
    fake.reply(asset.url(OcrModel.tiny), Uint8List(asset.bytes));
    final store = OcrModelStore(dir, client: Dio()..httpClientAdapter = fake);
    final s = OcrService(
      prefs,
      dir,
      archive: LocalImageTextStore(database, '4d4y'),
      models: store,
    );
    addTearDown(s.dispose);
    await s.activate(OcrModel.tiny);
    expect(s.error, isNotNull);
    expect(s.enabled, isFalse);
    expect(s.installed(OcrModel.tiny), isFalse);
    expect(await store.directory(OcrModel.tiny).exists(), isFalse);
    expect(fake.requests, hasLength(1));
    expect(fake.requests.single.headers.containsKey('Cookie'), isFalse);
    expect(fake.requests.single.headers.containsKey('Authorization'), isFalse);
  });

  test(
    'DB components, CTC repeated characters, blank separator and column order',
    () {
      final mask = Float32List(100 * 40);
      for (var y = 8; y < 19; y++) {
        mask.fillRange(y * 100 + 10, y * 100 + 80, .9);
      }
      final region = detectRegions(mask, 100, 40, .4).single;
      expect(region.contains(const Offset(10, 8)), isTrue);
      final line = decodeLine(
        Float32List.fromList([0, 1, 0, 1, 1, 0, 0, 1]),
        ['', '好'],
        region,
        1,
      )!;
      expect(line.original, '好好');
      expect(line.edges, hasLength(3));
      final boxes = [
        for (var y = 0; y < 6; y++)
          for (final x in [10, 120])
            Rect.fromLTWH(x.toDouble(), y * 20, 60, 18),
      ];
      expect(
        readingOrder(boxes, 200).take(6).every((r) => r.left == 10),
        isTrue,
      );
    },
  );
  test(
    'fused OCR preprocessing matches the resize path and clears padding',
    () {
      final source = im.Image(width: 7, height: 5);
      for (var y = 0; y < source.height; y++) {
        for (var x = 0; x < source.width; x++) {
          source.setPixelRgb(
            x,
            y,
            (x * 37 + y * 11) % 256,
            (x * 17 + y * 43) % 256,
            (x * 7 + y * 71) % 256,
          );
        }
      }
      final pixels = OcrImage.fromImage(source);
      Float32List expected(
        im.Image resized, {
        required int width,
        required int height,
        required int padded,
        required bool detector,
      }) {
        final rgb = resized.getBytes(order: im.ChannelOrder.rgb);
        final n = padded * height;
        final out = Float32List(3 * n);
        final bLut = Float32List(256);
        final gLut = Float32List(256);
        final rLut = Float32List(256);
        for (var i = 0; i < 256; i++) {
          if (detector) {
            bLut[i] = (i / 255 - .485) / .229;
            gLut[i] = (i / 255 - .456) / .224;
            rLut[i] = (i / 255 - .406) / .225;
          } else {
            bLut[i] = i / 127.5 - 1;
            gLut[i] = i / 127.5 - 1;
            rLut[i] = i / 127.5 - 1;
          }
        }
        var k = 0;
        for (var y = 0; y < height; y++) {
          for (var x = 0; x < width; x++) {
            final r = rgb[k++], g = rgb[k++], b = rgb[k++];
            final i = y * padded + x;
            out[i] = bLut[b];
            out[i + n] = gLut[g];
            out[i + 2 * n] = rLut[r];
          }
        }
        return out;
      }

      const width = 5, height = 3, padded = 8;
      final crop = im.copyCrop(source, x: 1, y: 1, width: 6, height: 4);
      final resized = im.copyResize(
        crop,
        width: width,
        height: height,
        interpolation: im.Interpolation.linear,
      );
      final reused = Float32List(3 * padded * height)
        ..fillRange(0, 3 * padded * height, 1);
      final actual = prepareOcrInput(
        pixels,
        width,
        height,
        padded: padded,
        srcX: 1,
        srcY: 1,
        srcWidth: 6,
        srcHeight: 4,
        target: reused,
      );
      expect(
        actual,
        expected(
          resized,
          width: width,
          height: height,
          padded: padded,
          detector: false,
        ),
      );
      for (var y = 0; y < height; y++) {
        for (var x = width; x < padded; x++) {
          final i = y * padded + x;
          expect(actual[i], 0);
          expect(actual[i + padded * height], 0);
          expect(actual[i + 2 * padded * height], 0);
        }
      }

      final det = im.copyResize(
        source,
        width: 4,
        height: 3,
        interpolation: im.Interpolation.linear,
      );
      expect(
        prepareOcrInput(pixels, 4, 3, detector: true),
        expected(det, width: 4, height: 3, padded: 4, detector: true),
      );
    },
  );

  test('OcrImage converts non-uint8 images to packed RGB', () {
    final image = im.Image(
      width: 2,
      height: 2,
      format: im.Format.uint16,
      numChannels: 3,
    );
    image.setPixelRgb(0, 0, 65535, 0, 32768);
    final pixels = OcrImage.fromImage(image);
    expect(pixels.width, 2);
    expect(pixels.height, 2);
    expect(pixels.rgb, hasLength(12));
  });

  test('detectRegions reuses workspace without leaking marked pixels', () {
    final mask = Float32List(100 * 40);
    for (var y = 8; y < 19; y++) {
      mask.fillRange(y * 100 + 10, y * 100 + 80, .9);
    }
    final marked = Uint8List(mask.length);
    final queue = Int32List(mask.length);
    final first = detectRegions(
      mask,
      100,
      40,
      .4,
      marked: marked,
      queue: queue,
    );
    final second = detectRegions(
      mask,
      100,
      40,
      .4,
      marked: marked,
      queue: queue,
    );
    expect(second, first);
    expect(first, hasLength(1));
  });

  test(
    'diagnostics record stage timings, archive hits and debug diagnoses',
    () async {
      var runs = 0;
      final s = create(
        runner: (d, m, bytes, avif, progress, token) async {
          runs++;
          progress(.5);
          return const OcrDocument(
            width: 240,
            height: 200,
            lines: [],
            timing: OcrRunTiming(
              decodeMs: 1,
              detPreprocessMs: 2,
              detModelMs: 3,
              detPostMs: 4,
              recPreprocessMs: 5,
              recModelMs: 6,
              recDecodeMs: 7,
              postprocessMs: 8,
              modelLoadMs: 9,
              totalMs: 45,
              bands: 1,
              boxes: 2,
              lines: 0,
              width: 240,
              height: 200,
              bytes: 4,
              provider: 'CPU',
              availableProviders: ['CPUExecutionProvider'],
              sessionReused: true,
            ),
          );
        },
      );
      await s.activate(OcrModel.tiny);
      final sample = Uint8List.fromList([1, 2, 3, 4]);
      await s.test(sample, onProgress: (_) {}, cancelToken: LlmCancelToken());
      expect(s.diagnostics.runs, 1);
      final report = s.diagnostics.latest!;
      expect(report.source, 'test');
      expect(report.model, OcrModel.tiny.name);
      expect(report.provider, 'CPU');
      expect(report.timing.detModelMs, 3);
      expect(report.timing.sessionReused, isTrue);
      expect(report.toJson()['timing'], containsPair('provider', 'CPU'));

      final original = (await fixture.store.ensureFullImage(
        const ForumImageSource(_url),
      ))!;
      await s.recognize(_url, original, origin: _target.ocrOrigin);
      await s.recognize(_url, original, origin: _target.ocrOrigin);
      expect(s.diagnostics.runs, 2);
      expect(s.diagnostics.cacheHits, 1);
      expect(s.diagnostics.latest!.source, 'gallery');

      await s.diagnose(sample);
      expect(s.diagnostics.runs, 3);
      expect(s.diagnostics.latest!.source, 'debug');
      expect(runs, 3);
      expect(
        OcrEngineConfig.fromJson(const OcrEngineConfig().toJson()).signature,
        const OcrEngineConfig().signature,
      );
    },
  );

  test('CTC peak decoder matches full argmax scan', () {
    const vocab = 120, steps = 80;
    final keys = ['', ...List<String>.generate(vocab - 2, (i) => '字$i'), ' '];
    final probs = Float32List(steps * vocab);
    final indices = Int64List(steps);
    final values = Float32List(steps);
    for (var t = 0; t < steps; t++) {
      probs[t * vocab] = .01;
      final peak = 2 + (t * 7) % (vocab - 3);
      probs[t * vocab + peak] = .95;
      indices[t] = peak;
      values[t] = .95;
    }
    const rect = Rect.fromLTRB(10, 10, 210, 50);
    final full = decodeLine(probs, keys, rect, 1.25)!;
    final peaks = decodeLineFromPeaks(indices, values, keys, rect, 1.25)!;
    expect(peaks.original, full.original);
    expect(peaks.edges, full.edges);
    expect(peaks.confidence, closeTo(full.confidence, 1e-6));
    expect(
      () => decodeLineFromPeaks(
        Int64List.fromList([vocab]),
        Float32List.fromList([.9]),
        keys,
        rect,
        1,
      ),
      throwsFormatException,
    );
  });

  test('OcrImage composites straight RGBA over white', () {
    final pixels = OcrImage.fromRgba(
      Uint8List.fromList([
        10,
        20,
        30,
        255,
        10,
        20,
        30,
        128,
        10,
        20,
        30,
        0,
        200,
        100,
        50,
        255,
      ]),
      2,
      2,
    );
    expect(pixels.rgb, [
      10,
      20,
      30,
      132,
      137,
      142,
      255,
      255,
      255,
      200,
      100,
      50,
    ]);
  });

  test('platform decode matches the pure Dart decoder', () async {
    final source = im.Image(width: 64, height: 40);
    for (var y = 0; y < 40; y++) {
      for (var x = 0; x < 64; x++) {
        source.setPixelRgb(x, y, x * 3, y * 5, 200);
      }
    }
    final bytes = Uint8List.fromList(im.encodePng(source));
    final platform = await decodePlatformPixels(bytes);
    expect(platform, isNotNull);
    expect((platform!.width, platform.height), (64, 40));
    final rgb = OcrImage.fromRgba(platform.rgba, 64, 40);
    final legacy = OcrImage.fromImage(decodePixels(bytes, false));
    expect(rgb.rgb, legacy.rgb);
    expect(await decodePlatformPixels(Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('persistent digest worker matches sha256 across calls', () async {
    final worker = ImageDigestWorker();
    addTearDown(worker.close);
    final bytes = Uint8List.fromList(List.generate(1024, (i) => i % 251));
    final expected = sha256.convert(bytes).toString();
    expect(await worker.digest(bytes), expected);
    expect(await worker.digest(bytes), expected);
    await worker.close();
    expect(() => worker.digest(bytes), throwsStateError);
  });

  test('unattributed time is derived from wall and engine totals', () {
    final report = OcrRunReport(
      timestamp: DateTime.utc(2026, 1, 1),
      source: 'debug',
      model: 'tiny',
      wallMs: 30,
      timing: const OcrRunTiming(totalMs: 18.5),
    );
    expect(report.unattributedMs, 11.5);
    expect(report.toJson()['unattributedMs'], 11.5);
  });

  test('diagnostics log bounds reports and exports scrubbed JSON', () {
    final log = OcrDiagnosticsLog();
    addTearDown(log.dispose);
    for (var i = 0; i < OcrDiagnosticsLog.maxReports + 3; i++) {
      log.record(
        OcrRunReport(
          timestamp: DateTime.utc(2026, 1, 1, 0, 0, i),
          source: 'debug',
          model: 'tiny',
          wallMs: i,
          timing: OcrRunTiming(totalMs: i.toDouble()),
        ),
      );
    }
    expect(log.runs, OcrDiagnosticsLog.maxReports + 3);
    expect(log.reports.length, OcrDiagnosticsLog.maxReports);
    expect(log.reports.first.wallMs, OcrDiagnosticsLog.maxReports + 2);
    final json = log.toJson();
    expect(json['reports'], hasLength(OcrDiagnosticsLog.maxReports));
    log.clear();
    expect(log.runs, 0);
    expect(log.reports, isEmpty);
  });

  test(
    'guide prompt state waits for readiness and clears after choice, install or activation',
    () async {
      final store = _Missing(dir);
      final fresh = OcrService(
        prefs,
        dir,
        models: store,
        archive: LocalImageTextStore(database, '4d4y'),
      );
      addTearDown(fresh.dispose);
      expect(fresh.shouldShowGuidePrompt, isFalse);
      await fresh.initialized;
      expect(fresh.shouldShowGuidePrompt, isTrue);
      await fresh.markGuidePromptSeen();
      expect(fresh.shouldShowGuidePrompt, isFalse);
      final restarted = OcrService(
        prefs,
        dir,
        models: _Missing(dir),
        archive: LocalImageTextStore(database, '4d4y'),
      );
      addTearDown(restarted.dispose);
      await restarted.initialized;
      expect(restarted.shouldShowGuidePrompt, isFalse);

      SharedPreferences.setMockInitialValues({'ocr.choice': 'off:tiny'});
      final chosenOff = await SharedPreferences.getInstance();
      final off = OcrService(
        chosenOff,
        dir,
        models: _Missing(dir),
        archive: LocalImageTextStore(database, '4d4y'),
      );
      addTearDown(off.dispose);
      await off.initialized;
      expect(off.shouldShowGuidePrompt, isFalse);

      SharedPreferences.setMockInitialValues({});
      final enabledPrefs = await SharedPreferences.getInstance();
      final withModel = OcrService(
        enabledPrefs,
        dir,
        models: _Missing(dir, installed: {OcrModel.tiny}),
        archive: LocalImageTextStore(database, '4d4y'),
      );
      addTearDown(withModel.dispose);
      await withModel.initialized;
      expect(withModel.shouldShowGuidePrompt, isFalse);

      SharedPreferences.setMockInitialValues({});
      final activatingPrefs = await SharedPreferences.getInstance();
      final activating = OcrService(
        activatingPrefs,
        dir,
        models: _Missing(dir, autoComplete: true),
        archive: LocalImageTextStore(database, '4d4y'),
      );
      addTearDown(activating.dispose);
      await activating.initialized;
      expect(activating.shouldShowGuidePrompt, isTrue);
      await activating.activate(OcrModel.tiny);
      expect(activating.enabled, isTrue);
      expect(activating.shouldShowGuidePrompt, isFalse);
      expect(activatingPrefs.getBool('ocr.guidePromptSeen'), isTrue);
    },
  );

  test(
    'plan install chains Small and Tiny with continuous progress and activates once',
    () async {
      SharedPreferences.setMockInitialValues({});
      final planPrefs = await SharedPreferences.getInstance();
      final store = _Missing(dir);
      final service = OcrService(
        planPrefs,
        dir,
        models: store,
        archive: LocalImageTextStore(database, '4d4y'),
      );
      addTearDown(service.dispose);
      await service.initialized;
      final progress = <double>[];
      service.addListener(() {
        if (service.downloading != null) progress.add(service.progress);
      });
      final pending = service.installAndActivate(
        galleryModel: OcrModel.small,
        includeReaderTiny: true,
      );
      await Future<void>.delayed(Duration.zero);
      expect(store.started, [OcrModel.small]);
      expect(service.downloadingModels, [OcrModel.small, OcrModel.tiny]);
      final expectedFirst =
          .42 *
          OcrModel.small.bytes /
          (OcrModel.small.bytes + OcrModel.tiny.bytes);
      expect(service.progress, closeTo(expectedFirst, 1e-6));
      store.finish(OcrModel.small);
      await Future<void>.delayed(Duration.zero);
      expect(store.started, [OcrModel.small, OcrModel.tiny]);
      expect(service.downloading, OcrModel.tiny);
      expect(service.installed(OcrModel.small), isTrue);
      expect(service.installed(OcrModel.tiny), isFalse);
      expect(
        service.progress,
        greaterThanOrEqualTo(
          OcrModel.small.bytes / (OcrModel.small.bytes + OcrModel.tiny.bytes),
        ),
      );
      store.finish(OcrModel.tiny);
      await pending;
      expect(service.enabled, isTrue);
      expect(service.selected, OcrModel.small);
      expect(service.readerEnabled, isTrue);
      expect(service.downloading, isNull);
      expect(service.progress, 1);
      expect(planPrefs.getString('ocr.choice'), 'on:small');
      for (var i = 1; i < progress.length; i++) {
        expect(progress[i], greaterThanOrEqualTo(progress[i - 1]));
      }
    },
  );

  test(
    'cancelling a chained plan keeps the completed model without switching the gallery',
    () async {
      SharedPreferences.setMockInitialValues({});
      final planPrefs = await SharedPreferences.getInstance();
      final store = _Missing(dir);
      final service = OcrService(
        planPrefs,
        dir,
        models: store,
        archive: LocalImageTextStore(database, '4d4y'),
      );
      addTearDown(service.dispose);
      await service.initialized;
      final pending = service.installAndActivate(
        galleryModel: OcrModel.small,
        includeReaderTiny: true,
      );
      await Future<void>.delayed(Duration.zero);
      store.finish(OcrModel.small);
      await Future<void>.delayed(Duration.zero);
      expect(store.started, [OcrModel.small, OcrModel.tiny]);
      service.cancelDownload();
      await pending;
      expect(service.installed(OcrModel.small), isTrue);
      expect(service.installed(OcrModel.tiny), isFalse);
      expect(service.enabled, isFalse);
      expect(service.selected, isNull);
      expect(service.downloading, isNull);
      expect(planPrefs.getString('ocr.choice'), isNull);
    },
  );

  test(
    'removing the gallery model falls back to the other installed model or disables',
    () async {
      SharedPreferences.setMockInitialValues({});
      final removePrefs = await SharedPreferences.getInstance();
      final store = _Missing(dir, installed: {OcrModel.tiny, OcrModel.small});
      final service = OcrService(
        removePrefs,
        dir,
        models: store,
        archive: LocalImageTextStore(database, '4d4y'),
      );
      addTearDown(service.dispose);
      await service.initialized;
      await service.activate(OcrModel.small);
      await service.remove(OcrModel.small);
      expect(service.enabled, isTrue);
      expect(service.selected, OcrModel.tiny);
      expect(service.installed(OcrModel.tiny), isTrue);
      expect(service.installed(OcrModel.small), isFalse);
      expect(removePrefs.getString('ocr.choice'), 'on:tiny');
      await service.remove(OcrModel.tiny);
      expect(service.enabled, isFalse);
      expect(service.selected, isNull);
      expect(removePrefs.getString('ocr.choice'), 'off:');

      SharedPreferences.setMockInitialValues({});
      final tinyPrefs = await SharedPreferences.getInstance();
      final reader = OcrService(
        tinyPrefs,
        dir,
        models: _Missing(dir, installed: {OcrModel.tiny, OcrModel.small}),
        archive: LocalImageTextStore(database, '4d4y'),
      );
      addTearDown(reader.dispose);
      await reader.initialized;
      await reader.activate(OcrModel.small);
      expect(reader.readerEnabled, isTrue);
      await reader.remove(OcrModel.tiny);
      expect(reader.enabled, isTrue);
      expect(reader.selected, OcrModel.small);
      expect(reader.autoOcr, isTrue);
      expect(reader.readerEnabled, isFalse);
    },
  );
}
