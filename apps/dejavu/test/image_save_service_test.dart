import 'dart:io';

import 'package:dejavu/core/forum_image_store.dart';
import 'package:dejavu/core/image_save_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/image_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const source = ForumImageSource(
    'https://forum.test/full.jpg',
    thumbUrl: 'https://forum.test/thumb.jpg',
  );

  test(
    'Android save joins the original and sends original bytes to the Dejavu album',
    () async {
      final fixture = await ImageStoreFixture.create();
      addTearDown(fixture.dispose);
      fixture.http.reply(source.thumbUrl!, await photoBytes(32, 20));
      await fixture.store.ensureThumbnail(source);
      final bytes = await photoBytes(300, 180);
      final reply = fixture.http.reply(source.fullUrl, bytes, pauseAfter: 32);
      final reading = fixture.store.ensureFullImage(
        source,
        priority: ImagePriority.visible,
      );
      await waitImageState(
        fixture.store,
        source.fullUrl,
        (transfer) => transfer.receivedBytes == 32,
      );
      File? exported;
      final service = ImageSaveService(
        fixture.store,
        target: ImageSaveTarget.android,
        writeAlbum: (path, album) async {
          exported = File(path);
          expect(path, endsWith('dejavu_123_456.png'));
          expect(album, 'Dejavu');
          expect(await exported!.readAsBytes(), bytes);
          return const ImageSaved('Pictures/Dejavu/dejavu_123_456.png');
        },
      );
      final saving = service.save(source, postId: '123', attachmentId: '456');
      expect(exported, isNull);
      reply.release();
      expect(await reading, isNotNull);
      expect((await saving as ImageSaved).fileName, 'dejavu_123_456.png');
      expect(exported, isNotNull);
      expect(await exported!.exists(), isFalse);
      expect(fixture.http.requests, hasLength(2));
    },
  );

  test(
    'Android reports the new MediaStore filename after a collision',
    () async {
      final fixture = await ImageStoreFixture.create();
      addTearDown(fixture.dispose);
      final bytes = await photoBytes(60, 40);
      fixture.http.reply(source.fullUrl, bytes);
      const name = 'dejavu_123_456.png';
      const existing = 'Pictures/Dejavu/$name';
      const renamed = 'Pictures/Dejavu/dejavu_123_456 (1).png';
      final media = {'100': existing};
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const lookup = MethodChannel('dejavu/image_album');
      const gal = MethodChannel('gal');
      messenger.setMockMethodCallHandler(lookup, (call) async {
        expect(call.method, 'matchingImages');
        expect(call.arguments, {'name': name, 'album': 'Dejavu'});
        return Map<String, String>.of(media);
      });
      messenger.setMockMethodCallHandler(gal, (call) async {
        if (call.method == 'requestAccess') return true;
        expect(call.method, 'putImage');
        final arguments = call.arguments as Map<Object?, Object?>;
        expect(arguments, containsPair('album', 'Dejavu'));
        final snapshot = File(arguments['path']! as String);
        expect(snapshot.path, endsWith('/$name'));
        expect(await snapshot.readAsBytes(), bytes);
        media['101'] = renamed;
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(lookup, null);
        messenger.setMockMethodCallHandler(gal, null);
      });
      final service = ImageSaveService(
        fixture.store,
        target: ImageSaveTarget.android,
      );
      final saved =
          await service.save(source, postId: '123', attachmentId: '456')
              as ImageSaved;

      expect(saved.fileName, 'dejavu_123_456 (1).png');
      expect(saved.directory, 'Pictures/Dejavu');
      expect(saved.path, renamed);
    },
  );

  test(
    'Linux chooser supports silent cancellation and exports the snapshot after eviction',
    () async {
      final fixture = await ImageStoreFixture.create();
      addTearDown(fixture.dispose);
      final bytes = await photoBytes(40, 40);
      fixture.http.reply(source.fullUrl, bytes);
      final destination = File('${fixture.directory.path}/chosen.png');
      var canceled = true;
      final service = ImageSaveService(
        fixture.store,
        target: ImageSaveTarget.linux,
        chooseLocation: (name, ext) async {
          expect(name, matches(r'^dejavu_99_[0-9a-f]{10}\.png$'));
          expect(ext, 'png');
          if (canceled) return null;
          await fixture.store.clearAll();
          return destination.path;
        },
      );
      expect(
        await service.save(source, postId: '99'),
        ImageSaveFailure.cancelled,
      );
      expect(await destination.exists(), isFalse);
      canceled = false;
      final result = await service.save(source, postId: '99') as ImageSaved;
      expect(result.path, destination.path);
      expect(result.fileName, 'chosen.png');
      expect(result.directory, fixture.directory.path);
      expect(await destination.readAsBytes(), bytes);
      expect(fixture.http.requests, hasLength(1));
    },
  );

  test(
    'an incomplete PNG with a valid header never reaches an exporter',
    () async {
      final fixture = await ImageStoreFixture.create();
      addTearDown(fixture.dispose);
      const source = ForumImageSource(
        'https://forum.test/forum/interrupted.png',
      );
      final original = await photoBytes(1920, 1080);
      var writes = 0;
      final service = ImageSaveService(
        fixture.store,
        target: ImageSaveTarget.android,
        writeAlbum: (_, _) async {
          writes++;
          return ImageSaveFailure.failed;
        },
      );
      for (final partial in [
        Uint8List.sublistView(original, 0, 120),
        Uint8List.sublistView(original, 0, original.length - 12),
      ]) {
        fixture.http.reply(source.fullUrl, partial, withLength: false);
        expect(await service.save(source), ImageSaveFailure.failed);
        expect(writes, 0);
        expect(
          fixture.store.watch(source.fullUrl).value.phase,
          ImageTransferPhase.failed,
        );
        expect(await fixture.store.inspectStats(), (
          fileCount: 0,
          totalBytes: 0,
        ));
        expect(await fixture.directory.list().isEmpty, isTrue);
      }
    },
  );

  test(
    'save replaces an original removed from disk and joins a concurrent reader',
    () async {
      final fixture = await ImageStoreFixture.create();
      addTearDown(fixture.dispose);
      const source = ForumImageSource(
        'https://forum.test/forum/external-purge.png',
      );
      final oldBytes = await photoBytes(32, 20);
      fixture.http.reply(source.fullUrl, oldBytes);
      final stale = (await fixture.store.ensureFullImage(source))!;
      await stale.file.delete();
      final revised = await photoBytes(64, 40);
      final reply = fixture.http.reply(source.fullUrl, revised, pauseAfter: 30);
      Uint8List? export;
      final service = ImageSaveService(
        fixture.store,
        target: ImageSaveTarget.android,
        writeAlbum: (path, _) async {
          export = await File(path).readAsBytes();
          return const ImageSaved('Pictures/Dejavu/export.png');
        },
      );
      final saving = service.save(source);
      await waitImageState(
        fixture.store,
        source.fullUrl,
        (s) => s.phase == ImageTransferPhase.loading,
      );
      final reading = fixture.store.ensureFullImage(source);
      reply.release();
      expect((await saving as ImageSaved).path, 'Pictures/Dejavu/export.png');
      expect(export, revised);
      expect((await reading)?.info.dimensions, (width: 64, height: 40));
      expect(fixture.http.requests, hasLength(2));
    },
  );
}
