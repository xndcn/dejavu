import 'dart:async';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'deferred_work.dart';
import 'forum_image_store.dart';
import 'inference_crash_guard.dart';
import 'ocr/archive.dart';
import 'ocr/diagnostics.dart';
import 'ocr/document.dart';
import 'ocr/engine.dart';
import 'ocr/models.dart';
import 'process_exit.dart';
import 'providers.dart';

export 'package:forum_store/forum_store.dart' show OcrOrigin;
export 'ocr/diagnostics.dart';
export 'ocr/document.dart';
export 'ocr/models.dart' show OcrModel;

final ocrServiceProvider = Provider<OcrService>((ref) {
  final deps = ref.watch(appDependenciesProvider);
  final root = deps.supportDirPath;
  final service = OcrService(
    deps.prefs,
    root == null ? null : Directory('$root/ocr-v1'),
    archive: LocalImageTextStore(deps.database, deps.adapter.siteId),
  );
  ref.onDispose(service.dispose);
  return service;
});

extension OcrImageOrigin on AiImageTarget {
  OcrOrigin get ocrOrigin => (
    url: image.url,
    threadId: threadId,
    postId: postId,
    floor: floor,
    imageIndex: imageIndex,
  );
}

/// Loads a model and runs one empty inference ahead of the first image.
typedef OcrPrewarm = Future<void> Function(Directory directory, OcrModel model);

class _Slot extends ValueNotifier<OcrState> {
  _Slot() : super(const OcrState());
  final origins = <String, OcrOrigin>{};
  String fingerprint = '';
  String revision = '';
  Object? source;
  Future<OcrDocument?>? pending;
  bool get unused => !hasListeners && pending == null;
}

/// One instance per application container. Recognition and archive writes share
/// a serial queue, so an AI edit cannot race an index refresh or a restore.
class OcrService extends ChangeNotifier {
  OcrService(
    this._prefs,
    Directory? root, {
    OcrModelStore? models,
    required this.archive,
    OcrRunner? runner,
    OcrPrewarm? prewarm,
    ProcessExitLookup previousExit = previousProcessExit,
    this.engineConfig = OcrEngineConfig.defaults,
  }) : _models = models ?? (root == null ? null : OcrModelStore(root)),
       _ownsWorker = runner == null,
       _guard = InferenceCrashGuard(_prefs, 'ocr', exit: previousExit),
       _prewarm =
           prewarm ??
           (runner == null
               ? (directory, model) =>
                     warmUpOcr(directory, model, config: engineConfig)
               : null),
       _runner =
           runner ??
           ((directory, model, bytes, avif, progress, token) => runOcr(
             directory,
             model,
             bytes,
             avif,
             progress,
             token,
             config: engineConfig,
           )) {
    final choice = _prefs.getString(_choiceKey);
    final name = choice == null
        ? _prefs.getString('ocr.model')
        : choice.split(':').last;
    _selected = OcrModel.values.where((m) => m.name == name).firstOrNull;
    _autoOcr = _prefs.getBool(_autoKey) ?? true;
    _guidePromptSeen = _prefs.getBool(_guidePromptSeenKey) ?? false;
    _hadExplicitChoice =
        _prefs.containsKey(_choiceKey) || _prefs.getBool('ocr.enabled') == true;
    initialized = _init();
  }
  // A single preference avoids reviving a previous enabled bit with a new model.
  static const _choiceKey = 'ocr.choice';
  static const _autoKey = 'ocr.autoReader';
  static const _guidePromptSeenKey = 'ocr.guidePromptSeen';
  final SharedPreferences _prefs;
  late bool _guidePromptSeen;
  late final bool _hadExplicitChoice;
  Future<void> _settingsTail = Future.value();
  Future<void> _settings(Future<void> Function() action) {
    return _settingsTail = _settingsTail.then((_) async {
      try {
        await action();
      } on Exception {
        _error = '未能保存设置';
        _notify();
      }
    });
  }

  Future<void> _persist(OcrModel? model, bool on) async {
    final choice = '${on ? 'on' : 'off'}:${model?.name ?? ''}';
    if (!await _prefs.setString(_choiceKey, choice)) {
      throw const FileSystemException('未能保存设置');
    }
  }

  Future<void> _persistWithGuide(OcrModel? model, bool on) async {
    await _persist(model, on);
    if (!_guidePromptSeen) {
      if (!await _prefs.setBool(_guidePromptSeenKey, true)) {
        throw const FileSystemException('未能保存设置');
      }
      _guidePromptSeen = true;
    }
  }

  void _markGuideSeen() {
    if (_guidePromptSeen) return;
    _guidePromptSeen = true;
    _notify();
  }

  Future<void> markGuidePromptSeen() async {
    if (_disposed || _guidePromptSeen) return;
    _guidePromptSeen = true;
    _notify();
    await _settings(() async {
      if (!await _prefs.setBool(_guidePromptSeenKey, true)) {
        throw const FileSystemException('未能保存设置');
      }
    });
  }

  final LocalImageTextStore archive;
  final OcrModelStore? _models;
  final OcrRunner _runner;
  final bool _ownsWorker;
  final InferenceCrashGuard _guard;
  final OcrPrewarm? _prewarm;
  final OcrEngineConfig engineConfig;
  final OcrDiagnosticsLog diagnostics = OcrDiagnosticsLog();
  ImageDigestWorker? _digests;
  IdleTask? _prewarmTask;
  late final Future<void> initialized;
  final _installed = <OcrModel>{};
  final _slots = <String, _Slot>{};
  bool _disposed = false, _ready = false, _enabled = false;
  OcrModel? _selected, _downloading;
  List<OcrModel> _downloadingModels = const <OcrModel>[];
  CancelToken? _download;
  LlmCancelToken _generation = LlmCancelToken();
  LlmCancelToken _readerToken = LlmCancelToken();
  late bool _autoOcr;
  bool get autoOcr => _autoOcr;
  bool get readerEnabled => enabled && autoOcr && installed(OcrModel.tiny);
  double _progress = 0;
  String? _error;
  bool get enabled => _enabled;
  LlmCancelToken get generation => _generation;
  bool get ready => _ready;
  OcrModel? get selected => _selected;
  OcrModel? get downloading => _downloading;
  List<OcrModel> get downloadingModels => _downloadingModels;
  double get progress => _progress;
  String? get error => _error;

  /// Whether the first-run guide should be offered. Hidden until model
  /// verification finishes so the navigation dot never flashes on launch.
  bool get shouldShowGuidePrompt =>
      _ready &&
      !_guidePromptSeen &&
      !_enabled &&
      _installed.isEmpty &&
      !_hadExplicitChoice;
  bool installed(OcrModel model) => _installed.contains(model);
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<OcrDocument> _runEngine(
    Directory directory,
    OcrModel model,
    Uint8List bytes,
    bool avif,
    void Function(double) progress,
    LlmCancelToken token, {
    OcrEngineConfig? config,
  }) {
    return _guard.run(model.name, () {
      if (config != null && _ownsWorker) {
        return runOcr(
          directory,
          model,
          bytes,
          avif,
          progress,
          token,
          config: config,
        );
      }
      return _runner(directory, model, bytes, avif, progress, token);
    });
  }

  void _recordRun({
    required String source,
    required OcrModel model,
    required int byteLength,
    required int wallMs,
    OcrDocument? document,
    Object? error,
    OcrEngineConfig? config,
  }) {
    final timing =
        document?.timing ??
        OcrRunTiming(
          totalMs: wallMs.toDouble(),
          width: document?.width ?? 0,
          height: document?.height ?? 0,
          lines: document?.lines.length ?? 0,
          bytes: byteLength,
          provider: config == null ? '未报告' : 'CPU',
        );
    diagnostics.record(
      OcrRunReport(
        timestamp: DateTime.now().toUtc(),
        source: source,
        model: model.name,
        wallMs: wallMs,
        timing: timing,
        error: error?.toString(),
      ),
    );
  }

  Future<void> _init() async {
    final store = _models;
    try {
      if (store == null) return;
      for (final m in OcrModel.values) {
        try {
          if (await store.verified(m)) _installed.add(m);
        } on Exception {
          _error = '${m.label} 校验失败，请重新下载';
        }
      }
      final requested =
          _prefs.getString(_choiceKey)?.startsWith('on:') ??
          (_prefs.getBool('ocr.enabled') == true);
      final crashed = await _guard.crashed();
      _enabled = _installed.contains(_selected) && requested && !crashed;
      if (crashed) {
        if (requested) {
          _error = '上次识字时应用意外退出，已自动关闭，可重新开启重试';
          await _settings(() => _persist(_selected, false));
        }
        await _guard.clear();
      } else if (!_enabled && requested) {
        _error = '模型缺失或校验失败，请重新下载';
      }
    } on Exception {
      _error = '读取模型失败，请重新下载';
    } finally {
      _ready = true;
      _notify();
      _schedulePrewarm();
    }
  }

  Future<String> _digest(Uint8List bytes) =>
      (_digests ??= ImageDigestWorker()).digest(bytes);

  void _cancelPrewarm() {
    _prewarmTask?.cancel();
    _prewarmTask = null;
  }

  void _schedulePrewarm() {
    final prewarm = _prewarm;
    if (prewarm == null ||
        _disposed ||
        _prewarmTask?.isPending == true ||
        !_enabled) {
      return;
    }
    final model = _selected;
    final store = _models;
    if (model == null || store == null || !_installed.contains(model)) return;
    _prewarmTask = runWhenIdle(() {
      _prewarmTask = null;
      if (_disposed || !_enabled || _selected != model) return;
      unawaited(
        _guard
            .run(model.name, () => prewarm(store.directory(model), model))
            .catchError((Object _) {}),
      );
    }, debugLabel: 'ocr prewarm');
  }

  void _cancelReader() {
    _readerToken.cancel();
    _readerToken = LlmCancelToken();
  }

  Future<void> setAutoOcr(bool on) async {
    if (_disposed || on == _autoOcr) return;
    _autoOcr = on;
    if (!on) _cancelReader();
    _error = null;
    _notify();
    await _settings(() async {
      if (!await _prefs.setBool(_autoKey, on)) {
        throw const FileSystemException('未能保存设置');
      }
    });
  }

  void _reset() {
    _cancelPrewarm();
    _generation.cancel();
    _generation = LlmCancelToken();
    for (final slot in _slots.values) {
      slot.source = null;
      slot.revision = '';
      slot.pending = null;
      slot.value = const OcrState();
    }
  }

  Future<void> activate(OcrModel model) async {
    await initialized;
    await _installModels([if (!installed(model)) model], activateModel: model);
  }

  /// Downloads the missing models in [queue] with one byte-weighted progress
  /// stream, then activates [galleryModel] in a single preference write.
  Future<void> installAndActivate({
    required OcrModel galleryModel,
    required bool includeReaderTiny,
  }) async {
    await initialized;
    final queue = <OcrModel>[
      if (!installed(galleryModel)) galleryModel,
      if (includeReaderTiny &&
          galleryModel != OcrModel.tiny &&
          !installed(OcrModel.tiny))
        OcrModel.tiny,
    ];
    await _installModels(queue, activateModel: galleryModel);
  }

  Future<void> installModel(OcrModel model) async {
    await initialized;
    await _installModels([if (!installed(model)) model]);
  }

  Future<void> installReaderModel() => installModel(OcrModel.tiny);

  Future<void> _installModels(
    List<OcrModel> queue, {
    OcrModel? activateModel,
  }) async {
    await initialized;
    final store = _models;
    if (_disposed || _download != null) return;
    if (store == null) {
      _error = '本机存储目录不可用';
      _notify();
      return;
    }
    if (queue.isEmpty && activateModel == null) {
      _markGuideSeen();
      await _settings(_persistGuideSeen);
      return;
    }
    final token = _download = CancelToken();
    _progress = 0;
    _error = null;
    _downloadingModels = List<OcrModel>.unmodifiable(queue);
    _downloading = queue.firstOrNull;
    _notify();
    final totalBytes = queue.fold<int>(0, (sum, model) => sum + model.bytes);
    try {
      var completedBytes = 0;
      for (final model in queue) {
        if (token.isCancelled) break;
        _downloading = model;
        _notify();
        await store.install(model, token, (p) {
          if (token.isCancelled) return;
          final overall = totalBytes == 0
              ? 1.0
              : (completedBytes + p * model.bytes) / totalBytes;
          final next = overall.clamp(0.0, 1.0);
          if (next > _progress && (next - _progress >= .005 || next >= 1)) {
            _progress = next;
            _notify();
          }
        });
        if (token.isCancelled) break;
        _installed.add(model);
        completedBytes += model.bytes;
        _progress = totalBytes == 0
            ? 1.0
            : (completedBytes / totalBytes).clamp(0.0, 1.0);
        _notify();
      }
      if (token.isCancelled) return;
      if (activateModel == null) {
        _markGuideSeen();
        await _settings(() => _persistGuideSeen());
        return;
      }
      await _settings(() async {
        if (_disposed || token.isCancelled) return;
        await _persistWithGuide(activateModel, true);
        if (_disposed || token.isCancelled) {
          await _persist(_selected, _enabled);
          return;
        }
        if (_selected != activateModel) _reset();
        _selected = activateModel;
        _enabled = true;
        _guidePromptSeen = true;
      });
      _schedulePrewarm();
    } catch (_) {
      if (!token.isCancelled) _error = '下载或校验失败，请检查网络和可用空间后重试';
    } finally {
      _download = null;
      _downloading = null;
      _downloadingModels = const <OcrModel>[];
      _notify();
    }
  }

  Future<void> _persistGuideSeen() async {
    if (!await _prefs.setBool(_guidePromptSeenKey, true)) {
      throw const FileSystemException('未能保存设置');
    }
  }

  void cancelDownload() => _download?.cancel();

  Future<void> disable() async {
    await initialized;
    cancelDownload();
    _enabled = false;
    _cancelPrewarm();
    _cancelReader();
    _reset();
    _error = null;
    _markGuideSeen();
    _notify();
    await _settings(() => _persistWithGuide(_selected, false));
  }

  Future<void> remove(OcrModel model) async {
    await initialized;
    if (_download != null) return;
    _error = null;
    final other = OcrModel.values
        .where((m) => m != model && _installed.contains(m))
        .firstOrNull;
    final wasSelected = _selected == model;
    try {
      if (wasSelected && _enabled && other != null) {
        await _models?.remove(model);
        _installed.remove(model);
        if (model == OcrModel.tiny) _cancelReader();
        _reset();
        await _settings(() async {
          await _persistWithGuide(other, true);
          _selected = other;
          _enabled = true;
          _guidePromptSeen = true;
        });
        _schedulePrewarm();
        _notify();
        return;
      }
      if (wasSelected) {
        _enabled = false;
        _cancelPrewarm();
        if (model == OcrModel.tiny) _cancelReader();
        _reset();
        await _models?.remove(model);
        _installed.remove(model);
        _selected = other;
        _markGuideSeen();
        await _settings(() => _persistWithGuide(other, false));
        _notify();
        return;
      }
      if (model == OcrModel.tiny) _cancelReader();
      await _models?.remove(model);
      _installed.remove(model);
      _markGuideSeen();
      await _settings(() => _persistWithGuide(_selected, _enabled));
    } on Exception {
      _error = '未能移除模型，请重试';
    }
    _notify();
  }

  Future<void> _tail = Future.value();
  Future<T> _queue<T>(Future<T> Function() work) {
    final result = _tail.then((_) => work());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<OcrDocument> test(
    Uint8List bytes, {
    required void Function(double) onProgress,
    required LlmCancelToken cancelToken,
  }) {
    final token = _generation;
    return _queue(() async {
      token.check();
      cancelToken.check();
      if (!enabled) throw StateError('请先启用端侧识别');
      final detach = token.addListener(cancelToken.cancel);
      final clock = Stopwatch()..start();
      final model = _selected!;
      try {
        final document = await _runEngine(
          _models!.directory(model),
          model,
          bytes,
          false,
          onProgress,
          cancelToken,
        );
        _recordRun(
          source: 'test',
          model: model,
          byteLength: bytes.length,
          wallMs: clock.elapsedMilliseconds,
          document: document,
        );
        return document;
      } catch (error) {
        _recordRun(
          source: 'test',
          model: model,
          byteLength: bytes.length,
          wallMs: clock.elapsedMilliseconds,
          error: error,
        );
        rethrow;
      } finally {
        detach();
      }
    });
  }

  /// Runs one sample with an installed model without changing the user's
  /// enabled state. Used by the developer OCR diagnostics panel.
  Future<OcrDocument> diagnose(
    Uint8List bytes, {
    OcrEngineConfig? config,
    String source = 'debug',
  }) async {
    await initialized;
    if (_disposed) throw StateError('OCR 服务已释放');
    final model = (_selected != null && installed(_selected!))
        ? _selected!
        : OcrModel.values.where(installed).firstOrNull;
    if (model == null || _models == null) {
      throw StateError('请先下载并安装至少一个 OCR 模型');
    }
    return _queue(() async {
      final token = LlmCancelToken();
      final clock = Stopwatch()..start();
      try {
        final document = await _runEngine(
          _models.directory(model),
          model,
          bytes,
          false,
          (_) {},
          token,
          config: config,
        );
        _recordRun(
          source: source,
          model: model,
          byteLength: bytes.length,
          wallMs: clock.elapsedMilliseconds,
          document: document,
          config: config,
        );
        return document;
      } catch (error) {
        _recordRun(
          source: source,
          model: model,
          byteLength: bytes.length,
          wallMs: clock.elapsedMilliseconds,
          error: error,
          config: config,
        );
        rethrow;
      }
    });
  }

  _Slot _slot(String url) {
    final key = forumImageKey(url);
    final entry = _slots.remove(key) ?? _Slot();
    if (_slots.length >= 32) {
      final old = _slots.keys.where((k) => _slots[k]!.unused).firstOrNull;
      if (old != null) _slots.remove(old)?.dispose();
    }
    return _slots[key] = entry;
  }

  ValueListenable<OcrState> watch(String url) => _slot(url);

  bool _tooLarge(CachedForumImage image) {
    final size = image.info.dimensions;
    return size.width * size.height > engineConfig.maxImagePixels ||
        image.bytes > engineConfig.maxImageBytes;
  }

  Future<Uint8List> _read(CachedForumImage image) async {
    if (await image.file.length() > engineConfig.maxImageBytes) {
      throw const FormatException();
    }
    return image.file.readAsBytes();
  }

  // Admit one reader job at a time to the shared serial queue. Interactive
  // requests never have to wait for an entire grid of photos.
  Future<void> _readerTail = Future.value();

  /// Index only. Neither preview coordinates nor a different model's lines
  /// may leak into the gallery's selection or the AI correction snapshot.
  Future<void> indexReaderImage(
    OcrOrigin origin,
    CachedForumImage image, {
    required bool thumbnail,
    required void Function(double) onProgress,
    required bool Function() wanted,
  }) async {
    await initialized;
    if (_disposed ||
        !readerEnabled ||
        origin.threadId.isEmpty ||
        origin.postId.isEmpty ||
        origin.url.isEmpty ||
        _tooLarge(image)) {
      return;
    }
    final token = _readerToken;
    bool current() => !token.isCancelled && !_disposed && readerEnabled;
    const model = OcrModel.tiny;
    return _readerTail = _readerTail.then(
      (_) => _queue(() async {
        final clock = Stopwatch()..start();
        try {
          if (!current() || !wanted()) return;
          final bytes = await _read(image);
          if (!current() || !wanted()) return;
          final hash = await _digest(bytes);
          if (!current() || !wanted()) return;
          Future<bool> bind([LocalImageTextRow? row]) => archive.bindReader(
            origin,
            hash,
            model.archiveId,
            thumbnail: thumbnail,
            preferredOriginalModel: OcrModel.small.archiveId,
            current: current,
            recognized: row,
          );
          final bound = await bind();
          if (bound) diagnostics.recordCacheHit();
          if (bound || !current() || !wanted()) return;
          final key = forumImageKey(origin.url);
          void report(double value) {
            if (!current()) return;
            onProgress(value);
            // If the user opened this very original during Tiny inference,
            // let the gallery show its progress while waiting for the bind.
            final slot = _slots[key];
            if (!thumbnail &&
                slot != null &&
                slot.pending != null &&
                slot.source == (model, image) &&
                slot.value.document == null) {
              slot.value = OcrState(progress: value);
            }
          }

          report(0);
          OcrDocument? doc;
          try {
            doc = await _runEngine(
              _models!.directory(model),
              model,
              bytes,
              image.info.mimeExt == 'avif',
              report,
              token,
            );
            _recordRun(
              source: 'reader',
              model: model,
              byteLength: bytes.length,
              wallMs: clock.elapsedMilliseconds,
              document: doc,
            );
          } catch (error) {
            _recordRun(
              source: 'reader',
              model: model,
              byteLength: bytes.length,
              wallMs: clock.elapsedMilliseconds,
              error: error,
            );
            rethrow;
          }
          if (!current()) return;
          final row = await prepareArchive(
            doc,
            archive.siteId,
            hash,
            model.archiveId,
          );
          if (current()) await bind(row);
        } catch (_) {
          // Evicted previews, unsupported files and cancelled scans leave the
          // previous index intact. The gallery can still retry the original.
        }
      }),
    );
  }

  Future<OcrDocument?> recognize(
    String url,
    CachedForumImage image, {
    bool force = false,
    OcrOrigin? origin,
  }) async {
    await initialized;
    if (!enabled || _disposed) return null;
    final slot = _slot(url), token = _generation, model = _selected!;
    if (origin != null &&
        forumImageKey(origin.url) == forumImageKey(url) &&
        origin.postId.isNotEmpty &&
        origin.threadId.isNotEmpty) {
      slot.origins[origin.postId] = origin;
    }
    final source = (model, image);
    if (!force && source == slot.source && slot.pending != null) {
      return slot.pending;
    }
    final reuse =
        !force && source == slot.source && slot.value.document != null;
    slot.source = source;
    if (!reuse) slot.value = const OcrState(progress: 0);
    final work = _queue(() async {
      final clock = Stopwatch()..start();
      bool current() => !token.isCancelled && slot.source == source;
      if (!current()) return null;
      try {
        if (_tooLarge(image)) {
          slot.value = const OcrState(error: '原图过大，暂时无法识别');
          return null;
        }
        final bytes = await _read(image);
        final fingerprint = await _digest(bytes);
        if (!current()) return null;
        final saved = force
            ? null
            : await archive.load(fingerprint, model.archiveId);
        if (!current()) return null;
        if (saved != null) {
          final cached =
              reuse &&
                  saved.revision == slot.revision &&
                  slot.fingerprint == fingerprint
              ? slot.value.document
              : await readArchive(saved);
          if (!current()) return null;
          if (cached != null) {
            final bound = await archive.save(
              saved,
              slot.origins.values.toList(),
              bindOnly: true,
              current: current,
            );
            if (!bound || !current()) return null;
            diagnostics.recordCacheHit();
            slot.fingerprint = fingerprint;
            slot.revision = saved.revision;
            if (slot.value.document != cached) {
              slot.value = OcrState(document: cached);
            }
            return cached;
          }
        }
        if (reuse) slot.value = const OcrState(progress: 0);
        slot.fingerprint = fingerprint;
        OcrDocument? doc;
        try {
          doc = await _runEngine(
            _models!.directory(model),
            model,
            bytes,
            image.info.mimeExt == 'avif',
            (v) {
              if (current()) slot.value = OcrState(progress: v);
            },
            token,
          );
          _recordRun(
            source: 'gallery',
            model: model,
            byteLength: bytes.length,
            wallMs: clock.elapsedMilliseconds,
            document: doc,
          );
        } catch (error) {
          _recordRun(
            source: 'gallery',
            model: model,
            byteLength: bytes.length,
            wallMs: clock.elapsedMilliseconds,
            error: error,
          );
          rethrow;
        }
        if (!current()) return null;
        await _publish(slot, model, doc, current);
        return current() ? doc : null;
      } catch (_) {
        if (current()) slot.value = const OcrState(error: '文字识别失败，请重试或重新安装模型');
        return null;
      }
    });
    slot.pending = work;
    try {
      return await work;
    } finally {
      if (slot.pending == work) slot.pending = null;
    }
  }

  Future<void> _publish(
    _Slot slot,
    OcrModel model,
    OcrDocument doc,
    bool Function() current, {
    String? expectedRevision,
  }) async {
    final row = await prepareArchive(
      doc,
      archive.siteId,
      slot.fingerprint,
      model.archiveId,
    );
    if (!current()) return;
    final saved = await archive.save(
      row,
      slot.origins.values.toList(),
      current: current,
      expectedRevision: expectedRevision,
    );
    if (!saved || !current()) return;
    // Different URLs can share the same bytes and open gallery subscribers.
    for (final other in _slots.values.toList()) {
      if (other != slot &&
          (other.fingerprint != row.imageHash ||
              other.pending != null ||
              other.value.document == null)) {
        continue;
      }
      other.revision = row.revision;
      other.value = OcrState(document: doc);
    }
  }

  AiOcrPage? page(String url) {
    final slot = _slot(url), doc = slot.value.document;
    if (!enabled || doc == null || slot.pending != null) return null;
    return AiOcrPage(
      revision: slot.revision,
      lines: doc.lines.map((l) => l.text).toList(),
    );
  }

  OcrDocument? snapshot(String url, String revision) {
    final slot = _slot(url);
    if (!enabled || slot.pending != null || slot.revision != revision) {
      return null;
    }
    return slot.value.document;
  }

  Future<void> correct(
    String url,
    String revision,
    Map<int, String> changes,
    LlmCancelToken token,
  ) => _edit(url, revision, changes, token);

  Future<void> restore(String url) async {
    try {
      await _edit(url, _slot(url).revision, null, _generation);
    } on Exception {
      final slot = _slot(url);
      slot.value = OcrState(document: slot.value.document, error: '恢复原文失败');
    }
  }

  Future<void> _edit(
    String url,
    String revision,
    Map<int, String>? changes,
    LlmCancelToken token,
  ) => _queue(() async {
    token.check();
    final doc = snapshot(url, revision);
    if (doc == null) return;
    final slot = _slot(url);
    await _publish(
      slot,
      _selected!,
      doc.edit(changes),
      () => !_disposed && !token.isCancelled && snapshot(url, revision) == doc,
      expectedRevision: revision,
    );
  });

  @override
  void dispose() {
    _disposed = true;
    _cancelPrewarm();
    unawaited(_digests?.close() ?? Future<void>.value());
    _readerToken.cancel();
    _generation.cancel();
    cancelDownload();
    _models?.close();
    diagnostics.dispose();
    if (_ownsWorker) unawaited(shutdownOcrWorker());
    for (final slot in _slots.values) {
      slot.dispose();
    }
    super.dispose();
  }
}
