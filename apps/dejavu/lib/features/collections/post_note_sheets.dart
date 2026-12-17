import 'dart:async';
import 'dart:math' as math;

import 'package:ai_core/ai_core.dart' show SelectionExplainMode;
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../gallery/image_gallery_page.dart';
import '../reader/content_view.dart';
import '../reader/highlight_widgets.dart';
import '../reader/selection_explanation.dart';
import 'notes_markdown_export_sheet.dart';

/// Shows the minimal L1 single-field annotation editor.
///
/// - On desktop/wide viewports (`>= mediumBreakpoint`) when [anchorRect] is
///   provided, opens a lightweight anchored popover right below (or flipping
///   above) the floor bookmark icon matching the `Aa` optical language.
/// - On compact mobile screens (or when no anchor is supplied), opens
///   `showEditorialAdaptiveSheet` with full IME keyboard-inset safety.
///
/// Used from:
/// - Secondary click on a bookmarked floor icon (with or without existing note)
/// - Quick-toast `[+ 写批注]`
/// - Tapping the warm annotation strip under a post
/// - Context / long-press menu「写一句批注 / 编辑此楼批注」
Future<void> showPostNoteEditorSheet({
  required BuildContext context,
  required CollectionsStore store,
  required LocalPostNote note,
  required bool showDeleteGuardrail,
  int highlightCount = 0,
  Rect? anchorRect,
  VoidCallback? onDeletedWithUndo,
  VoidCallback? onUnbookmarkedKeepingHighlights,
  ValueChanged<String>? onSaved,
}) async {
  final floorLabel = note.floor != null ? '#${note.floor}' : '该楼';
  final profile = DejavuLayoutProfile.of(context);
  final isWide =
      profile.usesMasterDetail && !profile.prefersFullscreenCompactModals;
  final popoverTitle = note.hasNote
      ? '$floorLabel 本机快照 · 编辑批注'
      : '$floorLabel 本机快照 · 添加批注';
  if (isWide && anchorRect != null) {
    await showEditorialAnchoredPopover<void>(
      context: context,
      anchorRect: anchorRect,
      width: 316,
      margin: 12,
      gap: 6,
      align: EditorialPopoverHorizontalAlign.right,
      barrierLabel: '关闭批注浮层',
      surfaceKey: const Key('post_note_anchored_popover'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      builder: (popCtx, close) => _PostNotePopoverBody(
        store: store,
        note: note,
        title: popoverTitle,
        showRemoveButton: showDeleteGuardrail,
        highlightCount: highlightCount,
        onClose: close,
        onDeletedWithUndo: onDeletedWithUndo,
        onUnbookmarkedKeepingHighlights: onUnbookmarkedKeepingHighlights,
        onSaved: onSaved,
      ),
    );
    return;
  }

  await showEditorialAdaptiveSheet<void>(
    context: context,
    desktopMaxWidth: 460,
    builder: (sheetCtx, _) => _PostNoteEditorSheetBody(
      store: store,
      note: note,
      title: note.hasNote ? '编辑批注 · $floorLabel' : '添加批注 · $floorLabel',
      subtitle: note.authorName,
      showDeleteGuardrail: showDeleteGuardrail,
      highlightCount: highlightCount,
      onDeletedWithUndo: onDeletedWithUndo,
      onUnbookmarkedKeepingHighlights: onUnbookmarkedKeepingHighlights,
      onSaved: onSaved,
    ),
  );
}

class _PostNotePopoverBody extends StatefulWidget {
  const _PostNotePopoverBody({
    required this.store,
    required this.note,
    required this.title,
    required this.showRemoveButton,
    required this.highlightCount,
    required this.onClose,
    this.onDeletedWithUndo,
    this.onUnbookmarkedKeepingHighlights,
    this.onSaved,
  });

  final CollectionsStore store;
  final LocalPostNote note;
  final String title;
  final bool showRemoveButton;
  final int highlightCount;
  final VoidCallback onClose;
  final VoidCallback? onDeletedWithUndo;
  final VoidCallback? onUnbookmarkedKeepingHighlights;
  final ValueChanged<String>? onSaved;
  @override
  State<_PostNotePopoverBody> createState() => _PostNotePopoverBodyState();
}

class _PostNotePopoverBodyState extends State<_PostNotePopoverBody> {
  late final TextEditingController _ctrl;
  final FocusNode _focusNode = FocusNode();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.note.noteText);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final text = _ctrl.text.trim();
    try {
      await widget.store.updateNoteText(widget.note.postId, text);
      widget.onSaved?.call(text);
      if (mounted) widget.onClose();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeBookmark() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      if (widget.highlightCount > 0) {
        await widget.store.setExplicitBookmark(widget.note.postId, false);
        if (mounted) {
          widget.onClose();
          widget.onUnbookmarkedKeepingHighlights?.call();
        }
      } else {
        await widget.store.deletePostNote(widget.note.postId);
        if (mounted) {
          widget.onClose();
          widget.onDeletedWithUndo?.call();
        }
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): _save,
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              EditorialBookmarkGlyph(
                saved: true,
                hasNote: widget.note.hasNote,
                size: 13,
                cutoutColor: tokens.bgSurface,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.uiLabel.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              IconButton(
                key: const Key('post_note_popover_close'),
                tooltip: '关闭 (Esc)',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                onPressed: _saving ? null : widget.onClose,
                icon: Icon(FLucideIcons.x, size: 14, color: tokens.inkMuted),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('post_note_editor_field'),
            controller: _ctrl,
            focusNode: _focusNode,
            minLines: 2,
            maxLines: 4,
            style: type.readingBody.copyWith(
              fontSize: 13.5,
              height: 1.5,
              color: tokens.inkPrimary,
            ),
            decoration: InputDecoration(
              hintText: '记一句眉批或待办…',
              hintStyle: type.uiLabel.copyWith(
                fontSize: 12.5,
                color: tokens.inkMuted,
              ),
              filled: true,
              fillColor: tokens.bgSubtle,
              contentPadding: const EdgeInsets.all(9),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                borderSide: BorderSide(color: tokens.borderSubtle),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                borderSide: BorderSide(color: tokens.borderSubtle),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                borderSide: BorderSide(color: tokens.accentPrimary),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              if (widget.showRemoveButton)
                TextButton.icon(
                  key: const Key('post_note_guardrail_remove'),
                  style: TextButton.styleFrom(
                    foregroundColor: tokens.semanticDanger,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: _saving ? null : _removeBookmark,
                  icon: Icon(
                    widget.highlightCount > 0
                        ? FLucideIcons.bookmarkMinus
                        : FLucideIcons.trash2,
                    size: 13,
                  ),
                  label: Text(
                    widget.highlightCount > 0 ? '取消整楼书签' : '移除快照',
                    style: type.uiLabel.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: tokens.semanticDanger,
                    ),
                  ),
                )
              else
                const SizedBox.shrink(),
              const Spacer(),
              EditorialButton(
                key: const Key('post_note_editor_cancel'),
                label: '取消',
                variant: EditorialButtonVariant.ghost,
                compact: true,
                onPressed: _saving ? null : widget.onClose,
              ),
              const SizedBox(width: 6),
              EditorialButton(
                key: const Key('post_note_editor_save'),
                label: '保存批注',
                variant: EditorialButtonVariant.primary,
                compact: true,
                onPressed: _saving ? null : _save,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PostNoteEditorSheetBody extends StatefulWidget {
  const _PostNoteEditorSheetBody({
    required this.store,
    required this.note,
    required this.title,
    required this.subtitle,
    required this.showDeleteGuardrail,
    required this.highlightCount,
    this.onDeletedWithUndo,
    this.onUnbookmarkedKeepingHighlights,
    this.onSaved,
  });

  final CollectionsStore store;
  final LocalPostNote note;
  final String title;
  final String subtitle;
  final bool showDeleteGuardrail;
  final int highlightCount;
  final VoidCallback? onDeletedWithUndo;
  final VoidCallback? onUnbookmarkedKeepingHighlights;
  final ValueChanged<String>? onSaved;
  @override
  State<_PostNoteEditorSheetBody> createState() =>
      _PostNoteEditorSheetBodyState();
}

class _PostNoteEditorSheetBodyState extends State<_PostNoteEditorSheetBody> {
  late final TextEditingController _ctrl;
  final FocusNode _focusNode = FocusNode();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.note.noteText);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final text = _ctrl.text.trim();
    try {
      await widget.store.updateNoteText(widget.note.postId, text);
      widget.onSaved?.call(text);
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeBookmark() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      if (widget.highlightCount > 0) {
        await widget.store.setExplicitBookmark(widget.note.postId, false);
        if (mounted) {
          Navigator.of(context).pop();
          widget.onUnbookmarkedKeepingHighlights?.call();
        }
      } else {
        await widget.store.deletePostNote(widget.note.postId);
        if (mounted) {
          Navigator.of(context).pop();
          widget.onDeletedWithUndo?.call();
        }
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final hasBoundedH = constraints.maxHeight.isFinite;
          final innerMaxH = hasBoundedH
              ? (constraints.maxHeight - 132).clamp(96.0, 420.0)
              : 380.0;
          return EditorialSheetContainer(
            title: widget.title,
            subtitle: widget.subtitle,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: CallbackShortcuts(
              bindings: <ShortcutActivator, VoidCallback>{
                const SingleActivator(LogicalKeyboardKey.enter, control: true):
                    _save,
                const SingleActivator(LogicalKeyboardKey.enter, meta: true):
                    _save,
              },
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: innerMaxH),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            if (widget.showDeleteGuardrail &&
                                (widget.note.hasNote ||
                                    widget.highlightCount > 0)) ...<Widget>[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.bgSubtle,
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rSm,
                                  ),
                                  border: Border.all(
                                    color: tokens.borderSubtle,
                                  ),
                                ),
                                child: Text(
                                  widget.highlightCount > 0
                                      ? '此楼含 ${widget.highlightCount} 条句级划线，取消整楼书签将保留全部划线与批注。'
                                      : '此楼已写有批注，为避免误删已展开编辑；如需移除可点左下「移除快照」。',
                                  style: type.uiLabel.copyWith(
                                    fontSize: 11.5,
                                    color: tokens.inkSecondary,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            TextField(
                              key: const Key('post_note_editor_field'),
                              controller: _ctrl,
                              focusNode: _focusNode,
                              minLines: 1,
                              maxLines: 3,
                              style: type.readingBody.copyWith(
                                fontSize: 14.5,
                                height: 1.5,
                                color: tokens.inkPrimary,
                              ),
                              decoration: InputDecoration(
                                hintText: '记一句眉批或待办…',
                                hintStyle: type.uiLabel.copyWith(
                                  fontSize: 13.5,
                                  color: tokens.inkMuted,
                                ),
                                filled: true,
                                fillColor: tokens.bgSubtle,
                                contentPadding: const EdgeInsets.all(10),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rSm,
                                  ),
                                  borderSide: BorderSide(
                                    color: tokens.borderSubtle,
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rSm,
                                  ),
                                  borderSide: BorderSide(
                                    color: tokens.borderSubtle,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rSm,
                                  ),
                                  borderSide: BorderSide(
                                    color: tokens.accentPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: <Widget>[
                        if (widget.showDeleteGuardrail)
                          TextButton.icon(
                            key: const Key('post_note_guardrail_remove'),
                            style: TextButton.styleFrom(
                              foregroundColor: tokens.semanticDanger,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 4,
                              ),
                              minimumSize: const Size(0, 32),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: _saving ? null : _removeBookmark,
                            icon: Icon(
                              widget.highlightCount > 0
                                  ? FLucideIcons.bookmarkMinus
                                  : FLucideIcons.trash2,
                              size: 13.5,
                            ),
                            label: Text(
                              widget.highlightCount > 0 ? '取消整楼书签' : '移除快照',
                              style: type.uiLabel.copyWith(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: tokens.semanticDanger,
                              ),
                            ),
                          )
                        else if (_ctrl.text.isNotEmpty)
                          EditorialButton(
                            label: '清空批注',
                            variant: EditorialButtonVariant.ghost,
                            compact: true,
                            onPressed: _saving
                                ? null
                                : () {
                                    _ctrl.clear();
                                    setState(() {});
                                  },
                          )
                        else
                          const SizedBox.shrink(),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            EditorialButton(
                              key: const Key('post_note_editor_cancel'),
                              label: '取消',
                              variant: EditorialButtonVariant.ghost,
                              compact: true,
                              onPressed: _saving
                                  ? null
                                  : () => Navigator.of(context).pop(),
                            ),
                            const SizedBox(width: 8),
                            EditorialButton(
                              key: const Key('post_note_editor_save'),
                              label: '保存批注',
                              variant: EditorialButtonVariant.primary,
                              compact: true,
                              onPressed: _saving ? null : _save,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// B1 three-stop (`54% / 76% / 93%`) mobile bottom drawer (or adaptive desktop
/// preview sheet when invoked from the reader minimap on an uncached page).
///
/// Reuses 100% of [PostContentView], displays sibling saved floors for the same
/// thread, renders live `edited`/`deleted` snapshot badges, and includes an
/// expanding multiline annotation dock that adapts cleanly to soft keyboard insets.
Future<void> showPostNoteSnapshotSheet({
  required BuildContext context,
  required LocalPostNote initialNote,
  required List<LocalPostNote> siblingNotes,
  required ValueChanged<LocalPostNote> onJumpToLivePost,
  String? jumpLabelOverride,
  VoidCallback? onDeleted,
  String? initialExpandedHighlightId,
}) async {
  final profile = DejavuLayoutProfile.of(context);
  final isWide =
      profile.usesMasterDetail && !profile.prefersFullscreenCompactModals;
  if (isWide) {
    await showEditorialAdaptiveSheet<void>(
      context: context,
      desktopMaxWidth: 720,
      builder: (ctx, _) => SizedBox(
        height: math.min(
          760.0,
          math.max(240.0, MediaQuery.sizeOf(ctx).height * 0.82),
        ),
        child: PostNoteSnapshotDetailPane(
          initialNote: initialNote,
          siblingNotes: siblingNotes,
          initialExpandedHighlightId: initialExpandedHighlightId,
          onJumpToLivePost: (note) {
            Navigator.of(ctx).pop();
            onJumpToLivePost(note);
          },
          jumpLabelOverride: jumpLabelOverride,
          onClose: () => Navigator.of(ctx).pop(),
          onDeleted: () {
            Navigator.of(ctx).pop();
            onDeleted?.call();
          },
          isSheet: true,
        ),
      ),
    );
    return;
  }

  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final viewInsetsBottom = MediaQuery.viewInsetsOf(ctx).bottom;
      final keyboardOpen = viewInsetsBottom > 40;
      final detailPane = PostNoteSnapshotDetailPane(
        initialNote: initialNote,
        siblingNotes: siblingNotes,
        initialExpandedHighlightId: initialExpandedHighlightId,
        onJumpToLivePost: (note) {
          Navigator.of(ctx).pop();
          onJumpToLivePost(note);
        },
        jumpLabelOverride: jumpLabelOverride,
        onClose: () => Navigator.of(ctx).pop(),
        onDeleted: () {
          Navigator.of(ctx).pop();
          onDeleted?.call();
        },
        isSheet: true,
      );
      return AnimatedPadding(
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        padding: EdgeInsets.only(bottom: viewInsetsBottom),
        child: LayoutBuilder(
          builder: (layoutCtx, box) {
            if (keyboardOpen) {
              return SizedBox(
                key: const Key('b1_snapshot_draggable_sheet'),
                height: box.maxHeight.isFinite
                    ? box.maxHeight.clamp(220.0, 620.0)
                    : 320.0,
                child: detailPane,
              );
            }
            return DraggableScrollableSheet(
              key: const Key('b1_snapshot_draggable_sheet'),
              initialChildSize: 0.76,
              minChildSize: 0.42,
              maxChildSize: 0.93,
              snap: true,
              snapSizes: const <double>[0.54, 0.76, 0.93],
              expand: false,
              builder: (sheetCtx, scrollController) =>
                  PostNoteSnapshotDetailPane(
                    initialNote: initialNote,
                    siblingNotes: siblingNotes,
                    scrollController: scrollController,
                    initialExpandedHighlightId: initialExpandedHighlightId,
                    onJumpToLivePost: (note) {
                      Navigator.of(ctx).pop();
                      onJumpToLivePost(note);
                    },
                    jumpLabelOverride: jumpLabelOverride,
                    onClose: () => Navigator.of(ctx).pop(),
                    onDeleted: () {
                      Navigator.of(ctx).pop();
                      onDeleted?.call();
                    },
                    isSheet: true,
                  ),
            );
          },
        ),
      );
    },
  );
}

/// Full editorial reading canvas for a [LocalPostNote] snapshot, shared by:
/// - Mobile B1 3-stop bottom sheet (`isSheet: true`)
/// - Desktop Master-Detail right reading desk (`isSheet: false`, 680px golden measure)
/// - Minimap uncached snapshot offline preview sheet
class PostNoteSnapshotDetailPane extends ConsumerStatefulWidget {
  const PostNoteSnapshotDetailPane({
    super.key,
    required this.initialNote,
    required this.siblingNotes,
    required this.onJumpToLivePost,
    this.scrollController,
    this.jumpLabelOverride,
    this.onClose,
    this.onDeleted,
    this.onSelectSibling,
    this.onPreviousItem,
    this.onNextItem,
    this.isSheet = false,
    this.initialExpandedHighlightId,
    this.onExportMarkdown,
  });

  final LocalPostNote initialNote;
  final List<LocalPostNote> siblingNotes;
  final ValueChanged<LocalPostNote> onJumpToLivePost;
  final ScrollController? scrollController;
  final String? jumpLabelOverride;
  final VoidCallback? onClose;
  final VoidCallback? onDeleted;
  final ValueChanged<LocalPostNote>? onSelectSibling;
  final VoidCallback? onPreviousItem;
  final VoidCallback? onNextItem;
  final bool isSheet;
  final String? initialExpandedHighlightId;
  final VoidCallback? onExportMarkdown;

  @override
  ConsumerState<PostNoteSnapshotDetailPane> createState() =>
      PostNoteSnapshotDetailPaneState();
}

class PostNoteSnapshotDetailPaneState
    extends ConsumerState<PostNoteSnapshotDetailPane>
    with SelectionExplanation<PostNoteSnapshotDetailPane> {
  Timer? _noticeTimer;
  String? _notice;
  VoidCallback? _undo;

  @override
  List<LocalPostHighlight> get savedExplanationRows => _threadHighlights;
  @override
  void displayExplanation(String? id) {
    _expandedHighlightId = id;
    _editingHighlightId = null;
    _quickActionHighlightId = null;
  }

  @override
  void explanationMessage(String message, {VoidCallback? undo}) {
    _noticeTimer?.cancel();
    setState(() {
      _notice = message;
      _undo = undo;
    });
    _noticeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  Future<void> _deleteHighlightWithUndo(LocalPostHighlight hl) async {
    final store = ref.read(collectionsStoreProvider);
    final result = await store.deleteHighlight(hl.id);
    if (!mounted || result == null) return;
    explanationMessage(
      '已移除划线',
      undo: () {
        setState(() => _notice = null);
        unawaited(store.restoreHighlight(result.highlight));
      },
    );
  }

  void _explain({
    ResolvedHighlightSelection? selection,
    LocalPostHighlight? existing,
    SelectionExplainMode mode = SelectionExplainMode.explain,
  }) {
    final note = _activeNote;
    unawaited(
      explainSelection(
        threadId: note.threadId,
        threadTitle: note.threadTitle,
        boardId: note.boardId,
        boardName: note.boardName,
        snapshot: note,
        opExcerpt: widget.siblingNotes
            .where((n) => n.threadId == note.threadId && n.floor == 1)
            .firstOrNull
            ?.plainText,
        selection: selection,
        existing: existing,
        mode: mode,
      ),
    );
  }

  late LocalPostNote _activeNote;
  bool _editingNote = false;
  bool _savingNote = false;
  bool _showLiveDiff = false;
  String? _liveCachedText;
  final TextEditingController _noteCtrl = TextEditingController();
  final FocusNode _noteFocus = FocusNode();
  List<LocalPostHighlight> _threadHighlights = const <LocalPostHighlight>[];
  StreamSubscription<List<LocalPostHighlight>>? _threadHighlightsSub;
  String? _expandedHighlightId;
  String? _editingHighlightId;
  String? _quickActionHighlightId;
  String _selectedText = '';
  final HighlightSelectionTracker _selectionTracker =
      HighlightSelectionTracker();
  bool get isEditingNote => _editingNote;

  bool cancelEditingIfActive() {
    if (_editingNote) {
      setState(() {
        _editingNote = false;
        _noteCtrl.text = _activeNote.noteText;
      });
      _noteFocus.unfocus();
      return true;
    }
    if (_expandedHighlightId != null || _quickActionHighlightId != null) {
      cancelExplanation();
      setState(() {
        _expandedHighlightId = null;
        _editingHighlightId = null;
        _quickActionHighlightId = null;
      });
      return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _activeNote = widget.initialNote;
    _noteCtrl.text = _activeNote.noteText;
    _expandedHighlightId = widget.initialExpandedHighlightId;
    _watchThreadHighlights();
    _maybeLoadLiveText();
  }

  @override
  void didUpdateWidget(covariant PostNoteSnapshotDetailPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final threadChanged =
        oldWidget.initialNote.threadId != widget.initialNote.threadId;
    if (oldWidget.initialNote.postId != widget.initialNote.postId) {
      cancelExplanation();
      _activeNote = widget.initialNote;
      _editingNote = false;
      _showLiveDiff = false;
      _liveCachedText = null;
      _noteCtrl.text = _activeNote.noteText;
      _expandedHighlightId = widget.initialExpandedHighlightId;
      _editingHighlightId = null;
      _quickActionHighlightId = null;
      _selectedText = '';
      _selectionTracker.clearAll();
      if (threadChanged) _watchThreadHighlights();
      _maybeLoadLiveText();
    } else {
      if (oldWidget.initialExpandedHighlightId !=
              widget.initialExpandedHighlightId &&
          widget.initialExpandedHighlightId != null) {
        _expandedHighlightId = widget.initialExpandedHighlightId;
        _editingHighlightId = null;
        _quickActionHighlightId = null;
      }
      if (oldWidget.initialNote.noteText != widget.initialNote.noteText &&
          !_editingNote) {
        cancelExplanation();
        _activeNote = widget.initialNote;
        _noteCtrl.text = _activeNote.noteText;
      } else if (oldWidget.initialNote.liveStatus !=
          widget.initialNote.liveStatus) {
        cancelExplanation();
        _activeNote = widget.initialNote;
        _maybeLoadLiveText();
      }
    }
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    unawaited(_threadHighlightsSub?.cancel());
    _noteCtrl.dispose();
    _noteFocus.dispose();
    super.dispose();
  }

  void _watchThreadHighlights() {
    unawaited(_threadHighlightsSub?.cancel());
    final store = ref.read(collectionsStoreProvider);
    final threadId = _activeNote.threadId;
    _threadHighlightsSub = store.watchHighlightsForThread(threadId).listen((
      items,
    ) {
      if (!mounted || _activeNote.threadId != threadId) return;
      setState(() {
        _threadHighlights = items;
        reconcileExplanation(items);
      });
    });
  }

  HighlightColor get _lastBrushColor =>
      HighlightColor.parse(ref.read(appSettingsProvider).lastHighlightColorKey);

  Future<void> _createHighlightOnSnapshot({
    required HighlightColor color,
    required bool openNoteEditor,
    required String selectedText,
    ExactBlockHighlightSelection? exactOverride,
  }) async {
    final exact =
        exactOverride ??
        _selectionTracker.primarySelectionForPost(_activeNote.postId);
    final int blockIndex;
    final int startOffset;
    final int endOffset;
    final String exactText;
    final String prefix;
    final String suffix;

    if (exact != null) {
      blockIndex = exact.blockIndex;
      startOffset = exact.startOffset;
      endOffset = exact.endOffset;
      exactText = exact.exactText;
      prefix = exact.prefix;
      suffix = exact.suffix;
    } else {
      final resolved = resolveHighlightSelectionInContent(
        _activeNote.content,
        selectedText,
      );
      if (resolved == null) return;
      blockIndex = resolved.blockIndex;
      startOffset = resolved.startOffset;
      endOffset = resolved.endOffset;
      exactText = resolved.exactText;
      prefix = resolved.prefix;
      suffix = resolved.suffix;
    }
    unawaited(HapticFeedback.selectionClick());
    unawaited(
      ref
          .read(appSettingsProvider.notifier)
          .setLastHighlightColorKey(color.key),
    );
    final created = await ref
        .read(collectionsStoreProvider)
        .upsertHighlightOnSnapshot(
          id: generateLocalHighlightId(_activeNote.postId),
          note: _activeNote,
          color: color,
          blockIndex: blockIndex,
          startOffset: startOffset,
          endOffset: endOffset,
          exactText: exactText,
          prefix: prefix,
          suffix: suffix,
        );
    if (!mounted) return;
    setState(() {
      _selectedText = '';
      _selectionTracker.clearAll();
      if (openNoteEditor) {
        cancelExplanation();
        _expandedHighlightId = created.id;
        _editingHighlightId = created.id;
        _quickActionHighlightId = null;
      }
    });
  }

  void _openExportSheet() {
    if (widget.onExportMarkdown != null) {
      widget.onExportMarkdown!();
      return;
    }
    unawaited(
      showThreadNotesMarkdownExportSheet(
        context: context,
        ref: ref,
        threadId: _activeNote.threadId,
        threadTitle: _activeNote.threadTitle,
        boardName: _activeNote.boardName,
      ),
    );
  }

  Future<void> _maybeLoadLiveText() async {
    if (_activeNote.liveStatus != LocalPostNoteLiveStatus.edited) return;
    final store = ref.read(collectionsStoreProvider);
    final live = await store.loadLiveCachedPlainText(_activeNote.postId);
    if (mounted) {
      setState(() => _liveCachedText = live);
    }
  }

  void _switchSibling(LocalPostNote sibling) {
    if (sibling.postId == _activeNote.postId) return;
    setState(() {
      cancelExplanation();
      _activeNote = sibling;
      _editingNote = false;
      _showLiveDiff = false;
      _liveCachedText = null;
      _noteCtrl.text = sibling.noteText;
      _expandedHighlightId = null;
      _editingHighlightId = null;
      _quickActionHighlightId = null;
      _selectedText = '';
    });
    widget.onSelectSibling?.call(sibling);
    unawaited(_maybeLoadLiveText());
  }

  void _beginEditNote() {
    setState(() {
      _editingNote = true;
      _noteCtrl.text = _activeNote.noteText;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _noteFocus.requestFocus();
    });
  }

  Future<void> _saveNote() async {
    if (_savingNote) return;
    setState(() => _savingNote = true);
    final text = _noteCtrl.text.trim();
    try {
      await ref
          .read(collectionsStoreProvider)
          .updateNoteText(_activeNote.postId, text);
      if (mounted) {
        setState(() {
          _activeNote = _activeNote.copyWith(
            noteText: text,
            updatedAt: DateTime.now().toUtc(),
          );
          _editingNote = false;
        });
        _noteFocus.unfocus();
      }
    } finally {
      if (mounted) setState(() => _savingNote = false);
    }
  }

  void _openImageGallery(String heroTag, ImageBlock tapped) {
    final images = _activeNote.content.collectImages();
    if (images.isEmpty) return;
    final idx = images.indexWhere((b) => b.url == tapped.url);
    final deps = ref.read(appDependenciesProvider);
    final adapter = ref.read(forumAdapterProvider);
    final referer = adapter.threadWebUri(
      _activeNote.threadId,
      postId: _activeNote.postId,
    );
    final items = <GalleryImageItem>[
      for (var i = 0; i < images.length; i++)
        GalleryImageItem(
          ocrOrigin: (
            url: images[i].url,
            threadId: _activeNote.threadId,
            postId: _activeNote.postId,
            floor: _activeNote.floor,
            imageIndex: i + 1,
          ),
          url: images[i].url,
          thumbUrl: images[i].thumbUrl,
          heroTag: 'snapshot_${_activeNote.postId}_$i',
          postId: _activeNote.postId,
          authorName: _activeNote.authorName,
          floor: _activeNote.floor,
          attachmentId: images[i].attachmentId,
          referer: referer,
        ),
    ];
    unawaited(
      ImageGalleryPage.open(
        context,
        items: items,
        initialIndex: idx < 0 ? 0 : idx,
        store: deps.imageStore,
        saver: deps.imageSaveService,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final settings = ref.watch(appSettingsProvider);
    final deps = ref.watch(appDependenciesProvider);
    final note = _activeNote;
    final floorLabel = note.floor != null ? '#${note.floor}' : '楼层快照';
    final siblings = widget.siblingNotes;
    final jumpLabel = widget.jumpLabelOverride ?? '原楼 ↗';

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Drag handle for mobile B1 bottom drawer
        if (widget.isSheet)
          Padding(
            padding: const EdgeInsets.only(top: 9, bottom: 4),
            child: Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: tokens.borderStrong,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),

        // Top editorial header bar
        Container(
          padding: EdgeInsets.fromLTRB(16, widget.isSheet ? 6 : 12, 12, 10),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        if (note.boardName.isNotEmpty) ...<Widget>[
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.bgSubtle,
                                borderRadius: BorderRadius.circular(
                                  DejavuThemeTokens.rXs,
                                ),
                              ),
                              child: Text(
                                note.boardName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.metaMono.copyWith(
                                  fontSize: 10,
                                  color: tokens.inkSecondary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Text(
                          floorLabel,
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: tokens.accentPrimary,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Icon(
                          FLucideIcons.shieldCheck,
                          size: 11.5,
                          color: tokens.inkMuted,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            '本机永久快照',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.metaMono.copyWith(
                              fontSize: 10,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      note.threadTitle.isEmpty
                          ? '主题 #${note.threadId}'
                          : note.threadTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.uiLabel.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Builder(
                builder: (headerCtx) {
                  final narrowHeader =
                      MediaQuery.sizeOf(headerCtx).width < 420 ||
                      MediaQuery.textScalerOf(headerCtx).scale(14) > 17;
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (!widget.isSheet &&
                          (widget.onPreviousItem != null ||
                              widget.onNextItem != null)) ...<Widget>[
                        IconButton(
                          tooltip: '上一条 (K)',
                          onPressed: widget.onPreviousItem,
                          icon: Icon(
                            FLucideIcons.chevronUp,
                            size: 16,
                            color: widget.onPreviousItem != null
                                ? tokens.inkSecondary
                                : tokens.inkMuted.withValues(alpha: 0.35),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        IconButton(
                          tooltip: '下一条 (J)',
                          onPressed: widget.onNextItem,
                          icon: Icon(
                            FLucideIcons.chevronDown,
                            size: 16,
                            color: widget.onNextItem != null
                                ? tokens.inkSecondary
                                : tokens.inkMuted.withValues(alpha: 0.35),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                      if (narrowHeader)
                        IconButton(
                          key: const Key('snapshot_export_md_btn'),
                          tooltip: '导出 .md',
                          onPressed: _openExportSheet,
                          icon: Icon(
                            FLucideIcons.download,
                            size: 15,
                            color: tokens.inkSecondary,
                          ),
                          visualDensity: VisualDensity.compact,
                        )
                      else
                        EditorialButton(
                          key: const Key('snapshot_export_md_btn'),
                          label: '导出 .md',
                          icon: FLucideIcons.download,
                          variant: EditorialButtonVariant.subtle,
                          compact: true,
                          onPressed: _openExportSheet,
                        ),
                      const SizedBox(width: 4),
                      EditorialButton(
                        key: const Key('snapshot_jump_live_btn'),
                        label: jumpLabel,
                        variant: EditorialButtonVariant.subtle,
                        compact: true,
                        onPressed: () => widget.onJumpToLivePost(note),
                      ),
                      if (widget.onClose != null) ...<Widget>[
                        const SizedBox(width: 2),
                        IconButton(
                          tooltip: '关闭',
                          onPressed: widget.onClose,
                          icon: Icon(
                            FLucideIcons.x,
                            size: 17,
                            color: tokens.inkSecondary,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),

        // Same-thread sibling floor switcher strip when >= 2 notes exist for this thread
        if (siblings.length >= 2)
          Container(
            key: const Key('snapshot_sibling_strip'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: tokens.bgSubtle.withValues(alpha: 0.55),
              border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  for (final sib in siblings) ...<Widget>[
                    _SiblingFloorChip(
                      note: sib,
                      highlightColors: <HighlightColor>[
                        for (final c in HighlightColor.values)
                          if (_threadHighlights.any(
                            (h) => h.postId == sib.postId && h.color == c,
                          ))
                            c,
                      ],
                      selected: sib.postId == note.postId,
                      onTap: () => _switchSibling(sib),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
          ),

        // Scrollable 680px golden-measure PostContentView body
        Expanded(
          child: SingleChildScrollView(
            controller: widget.scrollController,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: DejavuThemeTokens.maxReadingWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Live status notice (edited / deleted)
                    if (note.liveStatus ==
                        LocalPostNoteLiveStatus.deleted) ...<Widget>[
                      Container(
                        key: const Key('snapshot_deleted_banner'),
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.semanticDangerSoft,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rSm,
                          ),
                          border: Border.all(
                            color: tokens.semanticDangerBorder,
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              FLucideIcons.shieldAlert,
                              size: 14,
                              color: tokens.semanticDanger,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '原楼已删 · 本机快照完整保留，仍可离线阅读与批注',
                                style: type.uiLabel.copyWith(
                                  fontSize: 12,
                                  color: tokens.semanticDanger,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else if (note.liveStatus ==
                        LocalPostNoteLiveStatus.edited) ...<Widget>[
                      Container(
                        key: const Key('snapshot_edited_banner'),
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.semanticWarningSoft,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rSm,
                          ),
                          border: Border.all(
                            color: tokens.semanticWarningBorder,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Icon(
                                  FLucideIcons.fileDiff,
                                  size: 14,
                                  color: tokens.semanticWarning,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '原楼已编辑 · 当前展示收楼时原始快照',
                                    style: type.uiLabel.copyWith(
                                      fontSize: 12,
                                      color: tokens.semanticWarning,
                                    ),
                                  ),
                                ),
                                if (_liveCachedText != null)
                                  GestureDetector(
                                    onTap: () => setState(
                                      () => _showLiveDiff = !_showLiveDiff,
                                    ),
                                    child: Text(
                                      _showLiveDiff ? '收起对比' : '查看新版',
                                      style: type.metaMono.copyWith(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: tokens.semanticWarning,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            if (_showLiveDiff &&
                                _liveCachedText != null) ...<Widget>[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: tokens.bgSurface,
                                  borderRadius: BorderRadius.circular(
                                    DejavuThemeTokens.rXs,
                                  ),
                                  border: Border.all(
                                    color: tokens.borderSubtle,
                                  ),
                                ),
                                child: Text(
                                  _liveCachedText!,
                                  maxLines: 6,
                                  overflow: TextOverflow.ellipsis,
                                  style: type.uiLabel.copyWith(
                                    fontSize: 12,
                                    height: 1.45,
                                    color: tokens.inkSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],

                    // Author masthead row
                    Row(
                      children: <Widget>[
                        MonogramAvatar(
                          name: note.authorName,
                          seed: note.authorId,
                          size: 28,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Flexible(
                                    child: Text(
                                      note.authorName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: type.uiLabel.copyWith(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (note.isOp) ...<Widget>[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: tokens.accentPrimarySoft,
                                        borderRadius: BorderRadius.circular(
                                          DejavuThemeTokens.rXs,
                                        ),
                                        border: Border.all(
                                          color: tokens.accentPrimaryBorder,
                                        ),
                                      ),
                                      child: Text(
                                        '楼主',
                                        style: type.metaMono.copyWith(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: tokens.accentPrimary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 1),
                              Text(
                                '发于 ${_formatFullDateTime(note.postedAt)} · 收于 ${_formatFullDateTime(note.savedAt)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.metaMono.copyWith(
                                  fontSize: 11,
                                  color: tokens.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // 100% reused PostContentView with SelectionArea + full highlight editing
                    SelectionArea(
                      onSelectionChanged: (content) {
                        final next = content?.plainText.trim() ?? '';
                        _selectedText = next;
                        if (next.isEmpty) {
                          _selectionTracker.clearAll();
                        }
                      },
                      contextMenuBuilder: (ctx, selectableRegionState) {
                        final exact = _selectionTracker.primarySelectionForPost(
                          note.postId,
                        );
                        final selected =
                            exact?.exactText ?? _selectedText.trim();
                        final canHighlight =
                            exact != null ||
                            (selected.isNotEmpty &&
                                resolveHighlightSelectionInContent(
                                      note.content,
                                      selected,
                                    ) !=
                                    null);
                        if (selected.isNotEmpty && canHighlight) {
                          final anchors =
                              selectableRegionState.contextMenuAnchors;
                          return TextSelectionToolbar(
                            anchorAbove: anchors.primaryAnchor,
                            anchorBelow:
                                anchors.secondaryAnchor ??
                                anchors.primaryAnchor,
                            toolbarBuilder: (_, child) => child,
                            children: <Widget>[
                              HighlightSelectionFloatingBar(
                                activeColor: _lastBrushColor,
                                onExplainAi: () {
                                  final range =
                                      exact ??
                                      resolveHighlightSelectionInContent(
                                        note.content,
                                        selected,
                                      );
                                  selectableRegionState.hideToolbar();
                                  selectableRegionState.clearSelection();
                                  _explain(selection: range);
                                },
                                onPickColor: (color) {
                                  selectableRegionState.hideToolbar();
                                  selectableRegionState.clearSelection();
                                  unawaited(
                                    _createHighlightOnSnapshot(
                                      color: color,
                                      openNoteEditor: false,
                                      selectedText: selected,
                                      exactOverride: exact,
                                    ),
                                  );
                                },
                                onAnnotate: () {
                                  selectableRegionState.hideToolbar();
                                  selectableRegionState.clearSelection();
                                  unawaited(
                                    _createHighlightOnSnapshot(
                                      color: _lastBrushColor,
                                      openNoteEditor: true,
                                      selectedText: selected,
                                      exactOverride: exact,
                                    ),
                                  );
                                },
                                onCopy: () {
                                  unawaited(
                                    Clipboard.setData(
                                      ClipboardData(text: selected),
                                    ),
                                  );
                                  selectableRegionState.hideToolbar();
                                  selectableRegionState.clearSelection();
                                  _selectedText = '';
                                  _selectionTracker.clearAll();
                                },
                              ),
                            ],
                          );
                        }
                        return AdaptiveTextSelectionToolbar.buttonItems(
                          anchors: selectableRegionState.contextMenuAnchors,
                          buttonItems:
                              selectableRegionState.contextMenuButtonItems,
                        );
                      },
                      child: PostContentView(
                        content: note.content,
                        postId: note.postId,
                        threadId: note.threadId,
                        imageTagPrefix: 'snapshot_${note.postId}_',
                        dimImagesInDarkMode: settings.dimImagesInDarkMode,
                        mergeConsecutiveImages: settings.mergeConsecutiveImages,
                        highlights: withPreview(
                          note.postId,
                          _threadHighlights
                              .where((h) => h.postId == note.postId)
                              .toList(),
                        ),
                        explanation: streamFor(note.postId),
                        onExplainAi: (hl, mode) =>
                            _explain(existing: hl, mode: mode),
                        onEscalateToStudio: (hl) {
                          prepareStudio(hl, note.floor);
                          widget.onJumpToLivePost(note);
                        },
                        inlineNoteDisplayMode:
                            settings.readerInlineNoteDisplayMode,
                        expandedHighlightId: _expandedHighlightId,
                        editingHighlightId: _editingHighlightId,
                        quickActionHighlightId: _quickActionHighlightId,
                        selectionTracker: _selectionTracker,
                        onTapHighlight: (hl) => setState(() {
                          final close = previewId == hl.id;
                          cancelExplanation();
                          if (close) {
                            displayExplanation(null);
                            return;
                          }
                          if (hl.hasNote) {
                            if (_expandedHighlightId == hl.id &&
                                _editingHighlightId != hl.id) {
                              _expandedHighlightId = null;
                              _editingHighlightId = null;
                            } else {
                              _expandedHighlightId = hl.id;
                              _editingHighlightId = null;
                              _quickActionHighlightId = null;
                            }
                          } else {
                            if (_quickActionHighlightId == hl.id) {
                              _quickActionHighlightId = null;
                            } else {
                              _quickActionHighlightId = hl.id;
                              _expandedHighlightId = null;
                              _editingHighlightId = null;
                            }
                          }
                        }),
                        onChangeHighlightColor: (hl, color) => unawaited(
                          ref
                              .read(collectionsStoreProvider)
                              .updateHighlightColor(hl.id, color),
                        ),
                        onSaveHighlightNote: (hl, text) async {
                          await ref
                              .read(collectionsStoreProvider)
                              .updateHighlightNote(hl.id, text);
                          if (mounted) {
                            setState(() {
                              _editingHighlightId = null;
                              if (text.trim().isEmpty) {
                                _expandedHighlightId = null;
                              }
                            });
                          }
                        },
                        onCopyHighlight: copyHighlight,
                        onDeleteHighlight: (hl) =>
                            unawaited(_deleteHighlightWithUndo(hl)),
                        onOpenHighlightAnnotate: (hl) => setState(() {
                          _expandedHighlightId = hl.id;
                          _editingHighlightId = hl.id;
                          _quickActionHighlightId = null;
                        }),
                        onCollapseHighlightOverlay: () => setState(() {
                          cancelExplanation();
                          _expandedHighlightId = null;
                          _editingHighlightId = null;
                          _quickActionHighlightId = null;
                        }),
                        imageEnvironment: (
                          store: deps.imageStore,
                          saver: deps.imageSaveService,
                          network: deps.networkPolicy,
                          mode: settings.autoFullImageMode,
                          referer: ref
                              .read(forumAdapterProvider)
                              .threadWebUri(note.threadId, postId: note.postId),
                        ),
                        onLocatePost: (_) => widget.onJumpToLivePost(note),
                        onOpenImage: _openImageGallery,
                      ),
                    ),

                    if (note.clientTag != null &&
                        note.clientTag!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(
                        note.clientTag!,
                        style: type.metaMono.copyWith(
                          fontSize: 11,
                          color: tokens.inkMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),

        if (_notice != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  _notice!,
                  style: type.uiLabel.copyWith(color: tokens.inkSecondary),
                ),
                if (_undo != null)
                  EditorialButton(
                    label: '撤销',
                    variant: EditorialButtonVariant.ghost,
                    compact: true,
                    onPressed: _undo,
                  ),
              ],
            ),
          ),
        // Adaptive multiline annotation dock (warm vermilion note strip -> expanding editor)
        _buildAnnotationDock(tokens, type, note),
      ],
    );

    if (widget.isSheet) {
      return Container(
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(DejavuThemeTokens.rLg),
          ),
          border: Border(
            top: BorderSide(
              color: tokens.isDark
                  ? tokens.floatingTopHighlight
                  : tokens.borderSubtle,
            ),
          ),
        ),
        child: body,
      );
    }

    return ColoredBox(color: tokens.bgCanvas, child: body);
  }

  Widget _buildAnnotationDock(
    DejavuThemeTokens tokens,
    DejavuTypography type,
    LocalPostNote note,
  ) {
    return Container(
      key: const Key('snapshot_annotation_dock'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(top: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: DejavuThemeTokens.maxReadingWidth,
          ),
          child: _editingNote
              ? CallbackShortcuts(
                  bindings: <ShortcutActivator, VoidCallback>{
                    const SingleActivator(
                      LogicalKeyboardKey.enter,
                      control: true,
                    ): _saveNote,
                    const SingleActivator(LogicalKeyboardKey.enter, meta: true):
                        _saveNote,
                    const SingleActivator(LogicalKeyboardKey.escape):
                        cancelEditingIfActive,
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      TextField(
                        key: const Key('snapshot_annotation_input'),
                        controller: _noteCtrl,
                        focusNode: _noteFocus,
                        minLines: 1,
                        maxLines: 3,
                        style: type.readingBody.copyWith(
                          fontSize: 14,
                          height: 1.5,
                          color: tokens.inkPrimary,
                        ),
                        decoration: InputDecoration(
                          hintText: '写一句批注…（Ctrl+Enter 保存，清空只删批注保留快照）',
                          hintStyle: type.uiLabel.copyWith(
                            fontSize: 12.5,
                            color: tokens.inkMuted,
                          ),
                          filled: true,
                          fillColor: tokens.bgSubtle,
                          contentPadding: const EdgeInsets.all(10),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rSm,
                            ),
                            borderSide: BorderSide(color: tokens.borderSubtle),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              DejavuThemeTokens.rSm,
                            ),
                            borderSide: BorderSide(color: tokens.accentPrimary),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 8,
                        runSpacing: 6,
                        children: <Widget>[
                          EditorialButton(
                            key: const Key('snapshot_annotation_clear'),
                            label: '清空',
                            variant: EditorialButtonVariant.ghost,
                            compact: true,
                            onPressed: _savingNote
                                ? null
                                : () {
                                    _noteCtrl.clear();
                                    unawaited(_saveNote());
                                  },
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              EditorialButton(
                                label: '取消',
                                variant: EditorialButtonVariant.ghost,
                                compact: true,
                                onPressed: _savingNote
                                    ? null
                                    : cancelEditingIfActive,
                              ),
                              const SizedBox(width: 6),
                              EditorialButton(
                                key: const Key('snapshot_annotation_save'),
                                label: '保存',
                                variant: EditorialButtonVariant.primary,
                                compact: true,
                                onPressed: _savingNote ? null : _saveNote,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              : InkWell(
                  key: const Key('snapshot_annotation_strip'),
                  onTap: _beginEditNote,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
                    decoration: BoxDecoration(
                      color: tokens.bgSubtle,
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rSm,
                      ),
                      border: Border(
                        left: BorderSide(
                          color: note.hasNote
                              ? tokens.accentPrimary
                              : tokens.borderStrong,
                          width: 2.5,
                        ),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            FLucideIcons.penLine,
                            size: 13.5,
                            color: note.hasNote
                                ? tokens.accentPrimary
                                : tokens.inkMuted,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            note.hasNote ? note.noteText : '轻点写一句批注…',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: type.uiLabel.copyWith(
                              fontSize: 13,
                              height: 1.45,
                              fontWeight: FontWeight.w400,
                              color: note.hasNote
                                  ? tokens.inkPrimary
                                  : tokens.inkMuted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          note.hasNote ? '编辑' : '写批注',
                          style: type.metaMono.copyWith(
                            fontSize: 11,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  static String _formatFullDateTime(DateTime dt) {
    final l = dt.toLocal();
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${p2(l.month)}-${p2(l.day)} ${p2(l.hour)}:${p2(l.minute)}';
  }
}

class _SiblingFloorChip extends StatelessWidget {
  const _SiblingFloorChip({
    required this.note,
    required this.selected,
    required this.onTap,
    this.highlightColors = const <HighlightColor>[],
  });

  final LocalPostNote note;
  final List<HighlightColor> highlightColors;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final floorText = note.floor != null ? '#${note.floor}' : '#?';

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: selected ? tokens.accentPrimarySoft : tokens.bgSurface,
          borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
          border: Border.all(
            color: selected ? tokens.accentPrimaryBorder : tokens.borderSubtle,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              floorText,
              style: type.metaMono.copyWith(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? tokens.accentPrimary : tokens.inkSecondary,
              ),
            ),
            if (highlightColors.isNotEmpty) ...<Widget>[
              const SizedBox(width: 4),
              for (final color in highlightColors) ...<Widget>[
                Container(
                  width: 4.5,
                  height: 4.5,
                  margin: const EdgeInsets.only(right: 2),
                  decoration: BoxDecoration(
                    color: resolveHighlightBrushColor(tokens, color),
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ] else if (note.explicitBookmark) ...<Widget>[
              const SizedBox(width: 4),
              EditorialBookmarkGlyph(
                saved: true,
                hasNote: note.hasNote,
                size: 10,
                cutoutColor: selected
                    ? tokens.accentPrimarySoft
                    : tokens.bgSurface,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
