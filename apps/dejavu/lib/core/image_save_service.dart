import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:path/path.dart' as p;

import 'forum_image_store.dart';

enum ImageSaveTarget { android, linux, unsupported }

sealed class ImageSaveResult {
  const ImageSaveResult();
}

final class ImageSaved extends ImageSaveResult {
  const ImageSaved(this.path) : _directoryOnly = false;
  const ImageSaved.directoryOnly(this.path) : _directoryOnly = true;

  final String path;
  final bool _directoryOnly;

  String? get fileName => _directoryOnly ? null : p.basename(path);
  String get directory => _directoryOnly ? path : p.dirname(path);
}

enum ImageSaveFailure implements ImageSaveResult {
  cancelled,
  permissionDenied,
  failed,
}

typedef ImageSaveLocation = Future<String?> Function(String name, String ext);
typedef ImageAlbumWriter =
    Future<ImageSaveResult> Function(String path, String album);

final class ImageSaveService {
  ImageSaveService(
    this.store, {
    ImageSaveTarget? target,
    ImageSaveLocation? chooseLocation,
    ImageAlbumWriter? writeAlbum,
  }) : _target =
           target ??
           (Platform.isAndroid
               ? ImageSaveTarget.android
               : Platform.isLinux
               ? ImageSaveTarget.linux
               : ImageSaveTarget.unsupported),
       _chooseLocation = chooseLocation ?? _nativeLocation,
       _writeAlbum = writeAlbum ?? _galWriter;

  final ForumImageStore store;
  final ImageSaveTarget _target;
  final ImageSaveLocation _chooseLocation;
  final ImageAlbumWriter _writeAlbum;
  final _exports = <String, Future<ImageSaveResult>>{};
  Future<void> _albumOperation = Future<void>.value();
  static const _album = 'Dejavu';
  static const _albumChannel = MethodChannel('dejavu/image_album');

  Future<ImageSaveResult> save(
    ForumImageSource source, {
    String? postId,
    String? attachmentId,
  }) {
    final key = ForumImageStore.normalize(source.fullUrl);
    return _exports.putIfAbsent(key, () async {
      try {
        return await _save(source, postId, attachmentId);
      } finally {
        unawaited(_exports.remove(key));
      }
    });
  }

  Future<ImageSaveResult> _save(
    ForumImageSource source,
    String? postId,
    String? attachmentId,
  ) async {
    File? snapshot;
    try {
      if (_target == ImageSaveTarget.unsupported) {
        return ImageSaveFailure.failed;
      }
      // An eviction or OS purge can race the gap between acquiring an
      // original and snapshotting it. Recover once before invoking native UI.
      late String ext;
      late String name;
      for (var attempt = 0; attempt < 2; attempt++) {
        final original = await store.ensureFullImage(source);
        if (original == null) return ImageSaveFailure.failed;
        ext = original.info.mimeExt;
        final hash = ForumImageStore.fileKey(source.fullUrl).substring(0, 10);
        name =
            'dejavu_${_filePart(postId) ?? 'image'}_'
            '${_filePart(attachmentId) ?? hash}.$ext';
        try {
          snapshot = await store.copyForExport(original, name);
          break;
        } on PathNotFoundException {
          await store.invalidate(original);
        }
      }
      if (snapshot == null) return ImageSaveFailure.failed;
      switch (_target) {
        case ImageSaveTarget.android:
          return await _saveInAlbum(snapshot.path);
        case ImageSaveTarget.linux:
          final destination = await _chooseLocation(name, ext);
          if (destination == null) return ImageSaveFailure.cancelled;
          final saved = await snapshot.copy(destination);
          return ImageSaved(saved.absolute.path);
        case ImageSaveTarget.unsupported:
          return ImageSaveFailure.failed;
      }
    } on GalException catch (error) {
      return error.type == GalExceptionType.accessDenied
          ? ImageSaveFailure.permissionDenied
          : ImageSaveFailure.failed;
    } catch (_) {
      return ImageSaveFailure.failed;
    } finally {
      try {
        await snapshot?.parent.delete(recursive: true);
      } on FileSystemException {
        // The image has already been handed to the platform.
      }
    }
  }

  static String? _filePart(String? value) {
    if (value == null || !RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(value)) {
      return null;
    }
    return value;
  }

  Future<ImageSaveResult> _saveInAlbum(String path) {
    // A lookup on either side of Gal identifies the new entry even when two
    // exports ask for the same name. Keep the pair of lookups with its write.
    final save = _albumOperation.then((_) => _writeAlbum(path, _album));
    _albumOperation = save.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return save;
  }

  static Future<ImageSaveResult> _galWriter(String path, String album) async {
    if (!await Gal.requestAccess(toAlbum: true)) {
      return ImageSaveFailure.permissionDenied;
    }
    final name = p.basename(path);
    final before = await _albumMatches(name, album);
    await Gal.putImage(path, album: album);
    if (before != null) {
      final after = await _albumMatches(name, album);
      final savedPath = after?.entries
          .where((entry) => !before.containsKey(entry.key))
          .singleOrNull
          ?.value;
      if (savedPath != null) return ImageSaved(savedPath);
    }
    return ImageSaved.directoryOnly('Pictures/$album');
  }

  static Future<Map<String, String>?> _albumMatches(
    String name,
    String album,
  ) async {
    try {
      return await _albumChannel.invokeMapMethod<String, String>(
        'matchingImages',
        {'name': name, 'album': album},
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<String?> _nativeLocation(String name, String ext) async =>
      (await getSaveLocation(
        suggestedName: name,
        acceptedTypeGroups: [
          XTypeGroup(label: ext.toUpperCase(), extensions: [ext]),
        ],
      ))?.path;
}
