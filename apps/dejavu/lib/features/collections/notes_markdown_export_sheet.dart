import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/providers.dart';

/// Result returned after saving a `.md` notes export file.
final class MarkdownExportSaveResult {
  const MarkdownExportSaveResult({
    required this.fileName,
    required this.locationLabel,
    this.path,
  });

  final String fileName;
  final String locationLabel;
  final String? path;
}

/// Platform-abstracted `.md` file save & clipboard bridge so Linux desktop
/// (`file_selector`), Android (`dejavu/attachments` `saveToDownloads`), and
/// widget tests can all exercise the exact same export sheet deterministically.
abstract interface class NotesMarkdownExportBridge {
  Future<void> copyMarkdown(String markdown);

  /// Saves [markdown] as a UTF-8 `.md` file. Returns `null` if the user
  /// cancelled the save dialog.
  Future<MarkdownExportSaveResult?> saveMarkdownFile({
    required String markdown,
    required String suggestedFileName,
  });
}

/// Production implementation:
/// - Linux desktop: native save dialog via `file_selector` + UTF-8 write.
/// - Android: writes temp UTF-8 file inside app cacheDir and commits to
///   `Download/Dejavu/` via `dejavu/attachments` `saveToDownloads`, then
///   cleans up the temp file in `finally`.
final class PlatformNotesMarkdownExportBridge
    implements NotesMarkdownExportBridge {
  PlatformNotesMarkdownExportBridge({
    bool? android,
    Future<Directory> Function()? temporaryDirectory,
    MethodChannel attachmentChannel = const MethodChannel('dejavu/attachments'),
  }) : _android = android ?? Platform.isAndroid,
       _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory,
       _attachmentChannel = attachmentChannel;

  final bool _android;
  final Future<Directory> Function() _temporaryDirectory;
  final MethodChannel _attachmentChannel;

  @override
  Future<void> copyMarkdown(String markdown) =>
      Clipboard.setData(ClipboardData(text: markdown));

  @override
  Future<MarkdownExportSaveResult?> saveMarkdownFile({
    required String markdown,
    required String suggestedFileName,
  }) async {
    if (_android) {
      final tempDir = await _temporaryDirectory();
      final stageDir = Directory(p.join(tempDir.path, 'dejavu_md_export'));
      if (!stageDir.existsSync()) {
        stageDir.createSync(recursive: true);
      }
      final ts = DateTime.now().microsecondsSinceEpoch;
      final tempFile = File(p.join(stageDir.path, 'export_$ts.md'));
      try {
        await tempFile.writeAsBytes(utf8.encode(markdown), flush: true);
        final raw = await _attachmentChannel.invokeMapMethod<String, Object?>(
          'saveToDownloads',
          <String, Object?>{
            'tempPath': tempFile.path,
            'fileName': suggestedFileName,
            'mimeType': 'text/markdown',
          },
        );
        if (raw == null) return null;
        final savedName = raw['fileName']?.toString() ?? suggestedFileName;
        final savedDir = raw['directory']?.toString() ?? 'Download/Dejavu';
        final savedPath = raw['path']?.toString();
        return MarkdownExportSaveResult(
          fileName: savedName,
          locationLabel: savedDir,
          path: savedPath,
        );
      } finally {
        if (tempFile.existsSync()) {
          try {
            tempFile.deleteSync();
          } catch (_) {}
        }
      }
    }

    final location = await getSaveLocation(
      suggestedName: suggestedFileName,
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(label: 'Markdown', extensions: <String>['md']),
      ],
    );
    if (location == null) return null;
    final outFile = File(location.path);
    await outFile.writeAsBytes(utf8.encode(markdown), flush: true);
    return MarkdownExportSaveResult(
      fileName: p.basename(outFile.path),
      locationLabel: p.dirname(outFile.path),
      path: outFile.path,
    );
  }
}

final notesMarkdownExportBridgeProvider = Provider<NotesMarkdownExportBridge>(
  (ref) => PlatformNotesMarkdownExportBridge(),
);

/// Opens the single canonical M3-A (no `==`) Markdown export sheet for a
/// thread's saved floors and highlights, offering strictly two actions:
/// `复制 Markdown` and `保存 .md`.
Future<void> showThreadNotesMarkdownExportSheet({
  required BuildContext context,
  required WidgetRef ref,
  required String threadId,
  required String threadTitle,
  required String boardName,
  List<LocalPostNoteWithHighlights>? preloadedEntries,
}) async {
  final store = ref.read(collectionsStoreProvider);
  final adapter = ref.read(forumAdapterProvider);
  final entries =
      preloadedEntries ?? await store.loadThreadNotesWithHighlights(threadId);
  if (!context.mounted) return;

  final sourceUrl = adapter.threadWebUri(threadId).toString();
  final now = DateTime.now().toUtc();
  final markdown = ThreadNotesMarkdownExporter.exportThread(
    threadId: threadId,
    threadTitle: threadTitle,
    boardName: boardName,
    sourceUrl: sourceUrl,
    floors: <ThreadExportFloorEntry>[
      for (final item in entries)
        ThreadExportFloorEntry(note: item.note, highlights: item.highlights),
    ],
    exportedAt: now,
  );
  final fileName = ThreadNotesMarkdownExporter.suggestedFileName(
    threadTitle: threadTitle,
    threadId: threadId,
    exportedAt: now,
  );
  final totalHighlights = entries.fold<int>(
    0,
    (sum, item) => sum + item.highlights.length,
  );

  await showEditorialAdaptiveSheet<void>(
    context: context,
    desktopMaxWidth: 640,
    builder: (sheetCtx, _) => _ThreadNotesMarkdownExportSheetBody(
      markdown: markdown,
      suggestedFileName: fileName,
      floorCount: entries.length,
      highlightCount: totalHighlights,
    ),
  );
}

class _ThreadNotesMarkdownExportSheetBody extends ConsumerStatefulWidget {
  const _ThreadNotesMarkdownExportSheetBody({
    required this.markdown,
    required this.suggestedFileName,
    required this.floorCount,
    required this.highlightCount,
  });

  final String markdown;
  final String suggestedFileName;
  final int floorCount;
  final int highlightCount;

  @override
  ConsumerState<_ThreadNotesMarkdownExportSheetBody> createState() =>
      _ThreadNotesMarkdownExportSheetBodyState();
}

class _ThreadNotesMarkdownExportSheetBodyState
    extends ConsumerState<_ThreadNotesMarkdownExportSheetBody> {
  bool _copied = false;
  bool _saving = false;
  String? _statusMessage;
  bool _statusIsError = false;
  Timer? _copiedResetTimer;

  @override
  void dispose() {
    _copiedResetTimer?.cancel();
    super.dispose();
  }

  Future<void> _copyMarkdown() async {
    final bridge = ref.read(notesMarkdownExportBridgeProvider);
    await bridge.copyMarkdown(widget.markdown);
    unawaited(HapticFeedback.lightImpact());
    if (!mounted) return;
    _copiedResetTimer?.cancel();
    setState(() {
      _copied = true;
      _statusMessage = '已复制 Markdown 到剪贴板';
      _statusIsError = false;
    });
    _copiedResetTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  Future<void> _saveMarkdown() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _statusMessage = null;
      _statusIsError = false;
    });
    try {
      final bridge = ref.read(notesMarkdownExportBridgeProvider);
      final saved = await bridge.saveMarkdownFile(
        markdown: widget.markdown,
        suggestedFileName: widget.suggestedFileName,
      );
      if (!mounted) return;
      if (saved == null) {
        setState(() => _saving = false);
        return;
      }
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _saving = false;
        _statusMessage = '已保存 ${saved.fileName}（${saved.locationLabel}）';
        _statusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _statusMessage = '保存失败：$e';
        _statusIsError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final maxCodeHeight = (MediaQuery.sizeOf(context).height * 0.48).clamp(
      180.0,
      400.0,
    );
    final subtitle = widget.highlightCount > 0
        ? '${widget.floorCount} 楼 · ${widget.highlightCount} 条划线 · ${widget.suggestedFileName}'
        : '${widget.floorCount} 楼 · ${widget.suggestedFileName}';

    return EditorialSheetContainer(
      key: const Key('notes_markdown_export_sheet'),
      title: '导出 Markdown',
      subtitle: subtitle,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            key: const Key('notes_markdown_export_preview'),
            constraints: BoxConstraints(maxHeight: maxCodeHeight),
            decoration: BoxDecoration(
              color: tokens.bgSubtle,
              borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: SelectableText(
                widget.markdown,
                style: type.metaMono.copyWith(
                  fontSize: 12,
                  height: 1.55,
                  color: tokens.inkPrimary,
                ),
              ),
            ),
          ),
          if (_statusMessage != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _statusMessage!,
              key: const Key('notes_markdown_export_status'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: type.metaMono.copyWith(
                fontSize: 11,
                color: _statusIsError
                    ? tokens.semanticDanger
                    : tokens.semanticPositive,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              EditorialButton(
                key: const Key('notes_markdown_copy_btn'),
                label: _copied ? '已复制' : '复制 Markdown',
                icon: _copied ? FLucideIcons.check : FLucideIcons.copy,
                variant: EditorialButtonVariant.subtle,
                onPressed: _copyMarkdown,
              ),
              EditorialButton(
                key: const Key('notes_markdown_save_btn'),
                label: _saving ? '保存中…' : '保存 .md',
                icon: FLucideIcons.download,
                variant: EditorialButtonVariant.primary,
                onPressed: _saving ? null : _saveMarkdown,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
