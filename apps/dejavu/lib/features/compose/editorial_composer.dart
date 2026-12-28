import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/compose_image_processor.dart';
import '../../core/providers.dart';
import '../reader/content_view.dart';
import 'composer_ai_controls.dart';
import 'composer_ai_drawer.dart';
import 'composer_ai_proof.dart';
import 'composer_duplicate_strip.dart';
import 'composer_send_status.dart';
import 'post_delivery.dart';
import 'private_media.dart';
import 'smiley_image.dart';
import 'smiley_panel.dart';

/// Dock presentation state for Scheme A reply composer.
enum ReplyDockMode {
  /// A2 / M2 resting state (floating pen capsule).
  resting,

  /// Compact quick-reply dock anchored at bottom of reading canvas.
  compact,

  /// Expanded resizable split-preview dock (desktop) or 92% drawer (mobile).
  expanded,

  /// Minimized draft pill at bottom edge allowing user to scroll/browse freely.
  minimized,

  /// Centered full broadsheet modal editor.
  fullModal,
}

/// Private mode uses the reply editor without ever obtaining a public form.
typedef PrivateComposerTarget = ({
  String name,
  TextEditingValue initial,
  ValueChanged<TextEditingValue> changed,
  VoidCallback submit,
  bool offline,
});

/// Core reusable Scheme A editorial composer surface shared by:
/// 1. Desktop bottom-docked reply composer (compact / expanded split / modal)
/// 2. Mobile透视快回 bottom dock & 92% fullscreen sheet
/// 3. Centered broadsheet new-thread composer modal
class EditorialComposerWorkspace extends ConsumerStatefulWidget {
  const EditorialComposerWorkspace({
    required this.kind,
    this.privateTarget,
    required this.boardId,
    required this.boardName,
    super.key,
    this.threadId,
    this.threadTitle = '',
    this.postId,
    this.editPage = 1,
    this.isFirstPostEdit,
    this.initialDraft,
    this.initialTarget,
    this.initialTargetMode = ReplyTargetMode.reply,
    this.compact = false,
    this.isMobile = false,
    this.allowSplit = false,
    this.onSubmitted,
    this.onDraftSaved,
    this.onDiscardDraft,
    this.onMinimize,
    this.onToggleExpand,
    this.onClose,
    this.isExpanded = false,
    this.isFullModal = false,
    this.autofocus = true,
  });
  final ComposeDraftKind kind;
  final PrivateComposerTarget? privateTarget;
  final String boardId;
  final String boardName;
  final String? threadId;
  final String threadTitle;
  final String? postId;
  final int editPage;
  final bool? isFirstPostEdit;
  final ComposeDraft? initialDraft;
  final ComposeTarget? initialTarget;
  final ReplyTargetMode initialTargetMode;
  final bool compact;
  final bool isMobile;
  final bool allowSplit;
  final ValueChanged<PostSubmitResult>? onSubmitted;
  final ValueChanged<ComposeDraft?>? onDraftSaved;
  final VoidCallback? onDiscardDraft;
  final VoidCallback? onMinimize;
  final VoidCallback? onToggleExpand;
  final VoidCallback? onClose;
  final bool isExpanded;
  final bool isFullModal;
  final bool autofocus;
  @override
  ConsumerState<EditorialComposerWorkspace> createState() =>
      EditorialComposerWorkspaceState();
}

class EditorialComposerWorkspaceState
    extends ConsumerState<EditorialComposerWorkspace> {
  late String _draftId;
  late String _siteId;
  late ComposeDraftStore _draftStore;
  late ComposeImageProcessor _imageProcessor;
  late DateTime _createdAt;
  late final AppLifecycleListener _lifecycleListener;
  bool _submittedOrDiscarded = false;
  bool _hasUnsavedChanges = false;
  bool _persistedInStore = false;
  bool _suppressTextListener = false;
  String _lastSubjectText = '';
  String _lastBodyText = '';
  late final TextEditingController _subjectController;
  late final MarkdownHighlightController _bodyController;
  final UndoHistoryController _undoController = UndoHistoryController();
  final FocusNode _bodyFocus = FocusNode();
  final FocusNode _subjectFocus = FocusNode();
  // IME insets can move these fields into the short viewport scroll view.
  // Preserve the input connection, composing region and undo history.
  final _bodyFieldKey = GlobalKey();
  final _subjectRowKey = GlobalKey();
  final _reviewFocus = FocusNode(skipTraversal: true);
  int _formSpecRequestGen = 0;
  ComposeCancellation? _formSpecCancel;

  ComposeTarget? _target;
  ReplyTargetMode _targetMode = ReplyTargetMode.reply;
  String? _selectedTypeId;
  List<ComposeAttachment> _attachments = <ComposeAttachment>[];
  ComposeOptions _optionsValue = const ComposeOptions();
  ComposeOptions get _options => _optionsValue;
  set _options(ComposeOptions next) {
    _optionsValue = next;
    _bodyController.showInlineTokens = !next.disableSmilies;
  }

  ComposeFormSpec? _formSpec;
  bool _loadingForm = false;
  String? _formError;
  bool _isOffline = false;

  ComposerViewMode _viewMode = ComposerViewMode.write;
  bool _showCompactFormatting = false;
  bool _optimizeImages = true;

  DateTime? _lastSavedAt;
  // Edit-post mode state: dual-track Markdown / BBCode source & existing attachments.
  bool _bbcodeMode = false;
  bool _matchedLocalMarkdown = false;
  String? _serverPrefilledBbcode;
  String? _matchedLocalMarkdownText;
  bool _editHydratedFromServer = false;
  List<ExistingPostAttachment> _existingAttachments =
      const <ExistingPostAttachment>[];
  final Set<String> _deletedExistingAids = <String>{};
  bool _deletingPost = false;

  bool _submitting = false;
  ComposerSendStage _sendStage = ComposerSendStage.preparing;
  int _uploadIndex = 0;
  String? _submitError;
  EditorialBannerTone _submitErrorTone = EditorialBannerTone.danger;

  /// Replaces the send label after an interrupted submission.
  String? _resendLabel;

  /// A post without a confirmation. It is looked up again on request, and
  /// always before it is sent again. Kept until the forum confirms one or the
  /// text changes, even when a later attempt fails or is cancelled.
  PostDelivery? _unconfirmed;

  /// Whether the last look could not tell if the post exists.
  bool _canRecheck = false;
  late final PostDeliveries _deliveries;
  PostDelivery? _following;

  /// Still preparing or uploading; closing the composer now ends it.
  bool get isUploading => _submitting && !_awaitsConfirmation;
  ComposeCancellation? _activeCancellation;

  int _cooldownSeconds = 0;
  Timer? _cooldownTimer;

  ComposerProof? _proof;
  bool _cleanProof = false;
  LlmReasoningEffort _writingEffort = LlmReasoningEffort.none;
  final _drawerKey = GlobalKey<ComposerAiDrawerState>();
  final _duplicateKey = GlobalKey<ComposerDuplicateStripState>();
  bool _aiOpen = false, _checking = false;
  bool _smiliesOpen = false;

  /// Runs while the keyboard slides over the panel it replaces.
  Timer? _smiliesLeaving;
  Timer? _undoTimer;
  ({TextEditingController controller, TextEditingValue before, String after})?
  _undoAi;
  bool _peeledAi = false;

  String? get _typeName => _formSpec?.availableTypes
      .where((t) => t.id == _selectedTypeId)
      .firstOrNull
      ?.name;

  ComposerAiInput _aiInput() {
    final selection = _bodyController.selection;
    final isPrivate = widget.privateTarget != null;
    return ComposerAiInput(
      siteId: ref.read(forumAdapterProvider).siteId,
      boardName: isPrivate ? '私信' : widget.boardName,
      typeName: isPrivate ? null : _typeName,
      body: _bodyController.text,
      threadTitle: isPrivate
          ? ''
          : showsSubjectRow
          ? _subjectController.text
          : widget.threadTitle,
      replyExcerpt: isPrivate ? null : _target?.excerpt,
      selectionStart: selection.start,
      selectionEnd: selection.end,
    );
  }

  void _setProof(ComposerProof? proof, {bool clean = false}) {
    setState(() {
      _proof = proof;
      _cleanProof = clean;
    });
  }

  void _cancelAi() {
    _proof = null;
    _drawerKey.currentState?.cancel();
    _duplicateKey.currentState?.cancel();
    _checking = false;
  }

  void _showDrawerInShortViewport() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final drawer = _drawerKey.currentContext;
      if (drawer != null && mounted && _aiOpen) {
        Scrollable.ensureVisible(
          drawer,
          alignment: 1,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  void _toggleAi() {
    if (_submitting) return;
    if (_aiOpen) _drawerKey.currentState?.cancel();
    setState(() {
      _aiOpen = !_aiOpen;
      _smiliesOpen = false;
      _proof = null;
      if (_aiOpen && _viewMode == ComposerViewMode.preview) {
        _viewMode = ComposerViewMode.write;
      }
    });
    if (!_aiOpen) {
      // During review the editor is still excluded from focus until the next
      // layout. Requesting focus before that frame drops the first input.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_aiOpen && !_submitting) _bodyFocus.requestFocus();
      });
    } else if (widget.isMobile) {
      // Leave the selection in the controller, but give its keyboard space
      // back to the draft and the proof. Custom instructions opt back in.
      _reviewFocus.requestFocus();
      _showDrawerInShortViewport();
    }
  }

  void _toggleSmilies() {
    if (_submitting) return;
    if (_aiOpen) _drawerKey.currentState?.cancel();
    setState(() {
      _smiliesOpen = !_smiliesOpen;
      _aiOpen = false;
      _proof = null;
      if (_viewMode == ComposerViewMode.preview) {
        _viewMode = ComposerViewMode.write;
      }
    });
    // On phones the panel takes the place of the keyboard. The controller
    // keeps the caret, and tapping the draft brings the keyboard back.
    if (_smiliesOpen && widget.isMobile) {
      _smiliesLeaving?.cancel();
      _smiliesLeaving = null;
      _reviewFocus.requestFocus();
    } else {
      if (!_smiliesOpen) _leaveToKeyboard();
      _bodyFocus.requestFocus();
    }
  }

  void _leaveToKeyboard() {
    if (!widget.isMobile) return;
    _smiliesLeaving?.cancel();
    _smiliesLeaving = Timer(const Duration(milliseconds: 400), () {
      if (mounted) setState(() => _smiliesLeaving = null);
    });
  }

  void _onKeyboardFocus() {
    if (widget.isMobile &&
        _smiliesOpen &&
        (_bodyFocus.hasFocus || _subjectFocus.hasFocus)) {
      setState(() => _smiliesOpen = false);
      _leaveToKeyboard();
    }
  }

  static final _endsInUrl = RegExp(r'https?://[^\s<>\[\]()]+$');

  void _insertFromPanel(String item) => _editFromPanel((controller) {
    final sel = controller.selection;
    final before = sel.isValid
        ? controller.text.substring(0, sel.start)
        : controller.text;
    // Right after an address it would become part of it.
    controller.insertText(_endsInUrl.hasMatch(before) ? ' $item' : item);
  });

  void _editFromPanel(void Function(MarkdownHighlightController) edit) {
    if (_submitting) return;
    edit(_bodyController);
    if (!widget.isMobile) _bodyFocus.requestFocus();
  }

  // Focus shortcuts and the desktop shell both receive the same Escape.
  bool handleAiEscape() {
    if (_peeledAi) return true;
    if (!_aiOpen && !_checking && !_smiliesOpen) return false;
    _peeledAi = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _peeledAi = false;
    });
    if (_checking) _duplicateKey.currentState?.stop();
    if (_aiOpen) _toggleAi();
    if (_smiliesOpen) {
      setState(() => _smiliesOpen = false);
      // The shell drops the focus on the same Escape. Without it the next
      // letters would be shortcuts.
      if (!widget.isMobile) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_submitting) _bodyFocus.requestFocus();
        });
      }
    }
    return true;
  }

  Future<bool> _saveBeforeNavigation() async {
    if (_submitting || _submittedOrDiscarded) return false;
    final draft = _buildDraftSnapshot();
    if (!_hasPersistableContent(draft)) return false;
    // Attachments are replaced as a list whenever staging changes. A
    // completed write only acknowledges exactly the state it captured.
    final attachments = _attachments;
    await _draftStore.upsertDraft(draft);
    if (!mounted ||
        _submitting ||
        _submittedOrDiscarded ||
        draft.id != _draftId) {
      return false;
    }
    _persistedInStore = true;
    if (attachments != _attachments ||
        draft.options != _options ||
        draft.typeId != _selectedTypeId ||
        draft.subject != _subjectController.text ||
        draft.markdownBody != _bodyController.text) {
      return false;
    }
    _lastSavedAt = draft.updatedAt;
    _hasUnsavedChanges = false;
    widget.onDraftSaved?.call(draft);
    return true;
  }

  bool _closeSavedDraft() {
    if (_hasUnsavedChanges ||
        _submitting ||
        _submittedOrDiscarded ||
        ModalRoute.isCurrentOf(context) == false) {
      return false;
    }
    _cancelAi();
    widget.onClose?.call();
    return true;
  }

  void _applyAi(TextEditingController controller, String text, int caret) {
    if (_submitting) return;
    final before = controller.value;
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret),
    );
    _undoTimer?.cancel();
    _undoAi = (controller: controller, before: before, after: text);
    _undoTimer = Timer(const Duration(seconds: 8), () {
      if (mounted) setState(() => _undoAi = null);
    });
    _toggleAi();
  }

  bool _acceptRevision(ComposerRevision revision, bool append) {
    final original = revision.input.body;
    if (_submitting || _bodyController.text != original) return false;
    final candidate = append
        ? [if (original.isNotEmpty) original, revision.revised].join('\n')
        : revision.replacement;
    final before = MarkdownComposeCompiler.extractReferencedAttachmentIds(
      original,
    );
    final after = MarkdownComposeCompiler.extractReferencedAttachmentIds(
      candidate,
    );
    if (!preservesComposerAttachments(original, candidate) ||
        before.length != after.length ||
        !before.containsAll(after)) {
      return false;
    }
    _applyAi(
      _bodyController,
      candidate,
      append
          ? candidate.length
          : revision.input.start + revision.revised.length,
    );
    return true;
  }

  Widget _aiArea(double maxHeight) {
    final t = DejavuThemeTokens.of(context);
    final undo = _undoAi;
    final child = Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: DejavuThemeTokens.maxReadingWidth,
          // At keyboard heights the surrounding scroll view takes over.
          maxHeight: math.max(280, maxHeight),
        ),
        child: _aiOpen
            ? ComposerAiDrawer(
                key: _drawerKey,
                input: _aiInput,
                request: () => widget.privateTarget == null
                    ? ref.read(
                        quickEditorialRequestProvider(AiFeature.composerAssist),
                      )
                    : ref.read(privateComposerRequestProvider),
                instructionHint: widget.privateTarget == null
                    ? null
                    : '自由指令 · 执行时将选区或正文发给 AI',
                proof: _proof,
                clean: _cleanProof,
                onProof: _setProof,
                effort: _writingEffort,
                onEffort: (effort) => setState(() => _writingEffort = effort),
                body: _bodyController,
                desktop: !widget.isMobile,
                offline: _isOffline,
                showTitles: showsSubjectRow,
                onClose: _toggleAi,
                onResult: _showDrawerInShortViewport,
                onAccept: _acceptRevision,
                onTitle: (title) =>
                    _applyAi(_subjectController, title, title.length),
              )
            : undo != null
            ? Row(
                children: [
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '已采纳',
                      style: DejavuTypography.of(
                        context,
                      ).uiLabel.copyWith(color: t.semanticPositive),
                    ),
                  ),
                  ComposerAiAction('撤回原文', () {
                    if (undo.controller.text == undo.after) {
                      undo.controller.value = undo.before.copyWith(
                        composing: TextRange.empty,
                      );
                    }
                    setState(() => _undoAi = null);
                    if (undo.controller == _bodyController) {
                      _bodyFocus.requestFocus();
                    } else {
                      _subjectFocus.requestFocus();
                    }
                  }, icon: FLucideIcons.rotateCcw),
                  const SizedBox(width: 8),
                ],
              )
            : const SizedBox.shrink(),
      ),
    );
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSize(
      duration: DejavuMotion.standard(context),
      curve: DejavuMotion.standardCurve,
      alignment: Alignment.bottomCenter,
      onEnd: _showDrawerInShortViewport,
      child: child,
    );
  }

  bool get isNewThread => widget.kind == ComposeDraftKind.newThread;
  bool get isEditPost => widget.kind == ComposeDraftKind.editPost;
  bool get isEditingFirstPost =>
      isEditPost && (_formSpec?.isFirstPost ?? widget.isFirstPostEdit ?? false);
  bool get showsSubjectRow => isNewThread || isEditingFirstPost;
  String get _effectiveEditPostId =>
      (widget.postId ?? widget.initialDraft?.target?.postId ?? '').trim();

  /// Updates the reply/quote target in-place without disturbing the user's
  /// already-typed Markdown body.
  void setReplyTarget(ComposeTarget? target, {ReplyTargetMode? mode}) {
    if (_submitting) return;
    _cancelAi();
    _aiOpen = false;
    setState(() {
      _target = target;
      if (mode != null) {
        _targetMode = mode;
      }
      _formSpec = null; // re-fetch form spec for the new target post
      _hasUnsavedChanges = true;
    });
    unawaited(_loadFormSpec());
    if (mounted) {
      _bodyFocus.requestFocus();
    }
  }

  /// Appends a quoted excerpt from selected text in the reader.
  void quoteSelection({
    required ComposeTarget target,
    required String selectedText,
  }) {
    setReplyTarget(
      target.copyWith(excerpt: selectedText.trim()),
      mode: ReplyTargetMode.quote,
    );
  }

  /// Flushes the current in-memory draft to SQLite immediately (e.g. before
  /// closing, leaving, or handing off to full modal mode).
  Future<ComposeDraft?> flushDraftNow() async {
    if (_submitting || _submittedOrDiscarded) return null;
    if (_aiOpen || _checking) {
      _cancelAi();
      _aiOpen = false;
    }
    if (!_hasUnsavedChanges) {
      final snap = _buildDraftSnapshot();
      return _persistedInStore && _hasPersistableContent(snap) ? snap : null;
    }
    await _persistDraftNow(silent: true);
    final snap = _buildDraftSnapshot();
    return _persistedInStore && _hasPersistableContent(snap) ? snap : null;
  }

  void focusEditor() {
    if (mounted) _bodyFocus.requestFocus();
  }

  @override
  void initState() {
    super.initState();
    _siteId = widget.privateTarget == null
        ? ref.read(forumAdapterProvider).siteId
        : widget.initialDraft!.siteId;
    _draftStore = ref.read(composeDraftStoreProvider);
    _imageProcessor = ref.read(composeImageProcessorProvider);
    _deliveries = ref.read(postDeliveriesProvider);
    _subjectController = TextEditingController();
    _bodyController = MarkdownHighlightController(
      inlineTokens: (text) => [
        for (final code in DiscuzSmilies.codesIn(text))
          TextRange(start: code.start, end: code.end),
      ],
      inlineTokenBuilder: (_, code) {
        final smiley = DiscuzSmilies.byCode(code)!;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 1),
          child: SmileyImage(smiley, size: smiley.set.pixels > 20 ? 28 : 20),
        );
      },
    );
    _bodyFocus.addListener(_onKeyboardFocus);
    _subjectFocus.addListener(_onKeyboardFocus);
    _loadInitialState();
    _subjectController.addListener(_onTextChanged);
    _bodyController.addListener(_onTextChanged);
    _lifecycleListener = AppLifecycleListener(
      onPause: _pauseWorkspace,
      onHide: _pauseWorkspace,
      onDetach: _pauseWorkspace,
    );

    unawaited(_loadFormSpec());
  }

  void _loadInitialState() {
    // Before the text changes: an edit forgets an unconfirmed post.
    _unconfirmed = null;
    _clearSubmitError();
    _cancelAi();
    _aiOpen = false;
    _smiliesOpen = false;
    _writingEffort = LlmReasoningEffort.none;
    _undoAi = null;
    _undoTimer?.cancel();
    _draftId =
        widget.initialDraft?.id ??
        (isEditPost
            ? ComposeDraft.editPostDraftId(_siteId, _effectiveEditPostId)
            : isNewThread
            ? ComposeDraft.newThreadDraftId(_siteId, widget.boardId)
            : ComposeDraft.replyDraftId(_siteId, widget.threadId ?? ''));
    // A post of this draft that is still under way continues here, with the
    // text that was sent.
    final delivery = widget.privateTarget == null
        ? _deliveries[_draftId]
        : null;
    final underWay = delivery != null && !delivery.settled;
    final draft = underWay ? delivery.sent.draft : widget.initialDraft;
    _createdAt = draft?.createdAt ?? DateTime.now().toUtc();
    _submittedOrDiscarded = false;
    _hasUnsavedChanges = false;
    _persistedInStore = draft != null;
    _subjectController.text = draft?.subject ?? '';
    _bodyController.text = draft?.markdownBody ?? '';
    if (widget.privateTarget case final target?) {
      _bodyController.value = target.initial.copyWith(
        composing: TextRange.empty,
      );
      _persistedInStore = draft?.hasContent ?? false;
      _hasUnsavedChanges = target.initial.text != (draft?.markdownBody ?? '');
    }
    _lastSubjectText = _subjectController.text;
    _lastBodyText = _bodyController.text;
    _target = isEditPost
        ? (draft?.target ??
              (_effectiveEditPostId.isNotEmpty
                  ? ComposeTarget(
                      postId: _effectiveEditPostId,
                      authorName: '',
                      floor: widget.isFirstPostEdit == true ? 1 : null,
                    )
                  : null))
        : (underWay ? draft?.target : widget.initialTarget ?? draft?.target);
    _targetMode = widget.initialTarget != null && !underWay
        ? widget.initialTargetMode
        : (draft?.targetMode ?? widget.initialTargetMode);
    _selectedTypeId = draft?.typeId;
    _attachments = List<ComposeAttachment>.from(
      draft?.attachments ?? const <ComposeAttachment>[],
    );
    _options = draft?.options ?? const ComposeOptions();
    _lastSavedAt = _persistedInStore ? draft?.updatedAt : null;
    _formSpec = null;
    _formError = null;
    _bbcodeMode = false;
    _matchedLocalMarkdown = false;
    _serverPrefilledBbcode = null;
    _matchedLocalMarkdownText = null;
    _editHydratedFromServer =
        isEditPost && draft != null && draft.markdownBody.trim().isNotEmpty;
    _existingAttachments = const <ExistingPostAttachment>[];
    _deletedExistingAids.clear();
    _deletingPost = false;
    if (delivery != null && (underWay || delivery.sameText(draft))) {
      _bbcodeMode = delivery.sent.rawBbcode;
      unawaited(_follow(delivery));
    }
  }

  @override
  void didUpdateWidget(covariant EditorialComposerWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.allowSplit && _viewMode == ComposerViewMode.split) {
      _viewMode = ComposerViewMode.write;
    }
    final switchedScope =
        oldWidget.kind != widget.kind ||
        oldWidget.boardId != widget.boardId ||
        oldWidget.threadId != widget.threadId ||
        oldWidget.postId != widget.postId ||
        (oldWidget.initialDraft?.id != widget.initialDraft?.id &&
            widget.initialDraft?.id != _draftId);
    final hydratedLateDraft =
        oldWidget.initialDraft == null &&
        widget.initialDraft != null &&
        !_submitting &&
        !_hasUnsavedChanges &&
        !_persistedInStore;
    if (switchedScope) {
      _persistOnLeave();
      _releaseSubmission();
      _loadInitialState();
      unawaited(_loadFormSpec());
    } else if (hydratedLateDraft) {
      _loadInitialState();
      unawaited(_loadFormSpec());
    }
  }

  @override
  void dispose() {
    _cancelAi();
    _undoTimer?.cancel();
    _lifecycleListener.dispose();
    _cooldownTimer?.cancel();
    _formSpecCancel?.cancel();
    // Auto-save draft when closing or leaving the composer.
    _persistOnLeave();
    _releaseSubmission();
    _subjectController.dispose();
    _bodyController.dispose();
    _smiliesLeaving?.cancel();
    _undoController.dispose();
    _bodyFocus.dispose();
    _subjectFocus.dispose();
    _reviewFocus.dispose();
    super.dispose();
  }

  bool _hasPersistableContent(ComposeDraft draft) =>
      draft.subject.trim().isNotEmpty ||
      draft.markdownBody.trim().isNotEmpty ||
      draft.attachments.isNotEmpty;

  void _pauseWorkspace() {
    final refresh = _aiOpen || _checking;
    _persistOnLeave();
    if (mounted && refresh) setState(() {});
  }

  void _persistOnLeave() {
    if (_aiOpen || _checking) {
      _cancelAi();
      _aiOpen = false;
    }
    if (_submitting || _submittedOrDiscarded || !_hasUnsavedChanges) return;

    final snapshot = _buildDraftSnapshot();
    _hasUnsavedChanges = false;
    if (_hasPersistableContent(snapshot)) {
      _persistedInStore = true;
      _lastSavedAt = snapshot.updatedAt;
      widget.onDraftSaved?.call(snapshot);
      unawaited(_draftStore.upsertDraft(snapshot));
    } else if (_persistedInStore) {
      _persistedInStore = false;
      _lastSavedAt = null;
      widget.onDraftSaved?.call(null);
      unawaited(_draftStore.deleteDraft(_draftId));
      if (widget.privateTarget == null) {
        unawaited(_imageProcessor.cleanupDraftFiles(_draftId));
      }
    }
  }

  void _onTextChanged() {
    if (_suppressTextListener) return;
    final subjectChanged = _subjectController.text != _lastSubjectText;
    final bodyChanged = _bodyController.text != _lastBodyText;
    if (bodyChanged || _bodyController.selection.isValid) {
      widget.privateTarget?.changed(_bodyController.value);
    }
    if (!subjectChanged && !bodyChanged) return;
    if (_undoAi case final undo?) {
      if (undo.controller.text != undo.after) _undoAi = null;
    }
    _lastSubjectText = _subjectController.text;
    _lastBodyText = _bodyController.text;
    setState(() {
      _hasUnsavedChanges = true;
      _deliveries.forget(_unconfirmed);
      _unconfirmed = null;
      _clearSubmitError();
    });
  }

  ComposeDraft _buildDraftSnapshot() {
    final now = DateTime.now().toUtc();
    return ComposeDraft(
      id: _draftId,
      siteId: _siteId,
      kind: widget.kind,
      boardId: widget.boardId,
      boardName: widget.privateTarget?.name ?? widget.boardName,
      threadId: widget.threadId,
      threadTitle: widget.threadTitle,
      typeId: _selectedTypeId,
      subject: _subjectController.text,
      markdownBody: _bodyController.text,
      target: _target,
      targetMode: _targetMode,
      attachments: _attachments,
      options: _options,
      updatedAt: now,
      createdAt: _createdAt,
    );
  }

  Future<void> _persistDraftNow({bool silent = false}) async {
    final snapshot = _buildDraftSnapshot();
    if (!_hasPersistableContent(snapshot)) {
      _hasUnsavedChanges = false;
      if (_persistedInStore) {
        try {
          await _draftStore.deleteDraft(_draftId);
          if (widget.privateTarget == null) {
            await _imageProcessor.cleanupDraftFiles(_draftId);
          }
        } catch (_) {
          return;
        }
        _persistedInStore = false;
        _lastSavedAt = null;
        widget.onDraftSaved?.call(null);
        if (!silent && mounted) {
          setState(() {});
        }
      }
      return;
    }
    try {
      await _draftStore.upsertDraft(snapshot);
    } catch (_) {
      return;
    }
    _hasUnsavedChanges = false;
    _persistedInStore = true;
    _lastSavedAt = snapshot.updatedAt;
    widget.onDraftSaved?.call(snapshot);
    if (!silent && mounted) {
      setState(() {});
    }
  }

  Future<void> _loadFormSpec() async {
    if (widget.privateTarget != null) return;
    final adapter = ref.read(forumAdapterProvider);
    if (isEditPost) {
      if (adapter is! EditableForumAdapter) {
        setState(() {
          _loadingForm = false;
          _formError = '当前论坛适配器暂不支持编辑帖子';
        });
        return;
      }
    } else if (adapter is! WritableForumAdapter) {
      return;
    }
    if (!mounted) return;
    _formSpecCancel?.cancel();
    final gen = ++_formSpecRequestGen;
    final cancel = ComposeCancellation();
    _formSpecCancel = cancel;
    setState(() {
      _loadingForm = true;
      _formError = null;
      _isOffline = false;
    });
    try {
      final ComposeFormSpec spec;
      if (isEditPost) {
        final editable = adapter as EditableForumAdapter;
        spec = await editable.prepareEditPost(
          threadId: widget.threadId ?? '',
          postId: _effectiveEditPostId,
          boardId: widget.boardId.isNotEmpty ? widget.boardId : null,
          page: widget.editPage,
          cancellation: cancel,
        );
      } else {
        final writable = adapter as WritableForumAdapter;
        spec = isNewThread
            ? await writable.prepareNewThread(
                widget.boardId,
                cancellation: cancel,
              )
            : await writable.prepareReply(
                widget.threadId ?? '',
                boardId: widget.boardId,
                targetPostId: _target?.postId,
                mode: _target != null ? _targetMode : null,
                cancellation: cancel,
              );
      }
      if (!mounted || gen != _formSpecRequestGen || cancel.isCancelled) return;

      AuthoredPostSource? localSource;
      if (isEditPost && _effectiveEditPostId.isNotEmpty) {
        try {
          localSource = await ref
              .read(myActivityStoreProvider)
              .getAuthoredSource(_siteId, _effectiveEditPostId);
        } catch (_) {}
      }
      if (!mounted || gen != _formSpecRequestGen || cancel.isCancelled) return;

      setState(() {
        _formSpec = spec;
        _loadingForm = false;
        _isOffline = false;
        if (isNewThread &&
            widget.initialDraft == null &&
            spec.defaultWatchReplies &&
            !_options.watchReplies) {
          _options = _options.copyWith(watchReplies: true);
        }
        if (isEditPost) {
          _existingAttachments = spec.existingAttachments;
          final serverBbcode = spec.prefilledMessage ?? '';
          _serverPrefilledBbcode = serverBbcode;
          final serverHash = MyActivityStore.normalizeAndHashBbcode(
            serverBbcode,
          );
          final matchedLocal =
              localSource != null &&
              localSource.markdownBody.trim().isNotEmpty &&
              (localSource.bbcodeHash.isEmpty ||
                  localSource.bbcodeHash == serverHash);
          _matchedLocalMarkdown = matchedLocal;
          _matchedLocalMarkdownText = matchedLocal
              ? localSource.markdownBody
              : null;

          if (!_editHydratedFromServer) {
            _editHydratedFromServer = true;
            _bbcodeMode = !matchedLocal;
            _suppressTextListener = true;
            try {
              if (spec.initialSubject != null &&
                  _subjectController.text.trim().isEmpty) {
                _subjectController.text = spec.initialSubject!;
                _lastSubjectText = _subjectController.text;
              }
              if (_selectedTypeId == null && spec.initialTypeId != null) {
                _selectedTypeId = spec.initialTypeId;
              }
              if (spec.initialOptions != null && widget.initialDraft == null) {
                _options = spec.initialOptions!;
              }
              final nextBody = matchedLocal
                  ? localSource.markdownBody
                  : serverBbcode;
              _bodyController.text = nextBody;
              _lastBodyText = nextBody;
              _hasUnsavedChanges = false;
            } finally {
              _suppressTextListener = false;
            }
          } else {
            // Restored from an edit draft: infer BBCode mode if body contains raw BBCode tags
            if (!matchedLocal &&
                RegExp(
                  r'\[(?:b|i|u|url|img|quote|code|color|size|attachimg|list)\b',
                  caseSensitive: false,
                ).hasMatch(_bodyController.text)) {
              _bbcodeMode = true;
            }
          }
        }
      });
    } on NetworkException {
      if (!mounted || gen != _formSpecRequestGen || cancel.isCancelled) return;
      setState(() {
        _loadingForm = false;
        _isOffline = true;
      });
    } on ForumException catch (e) {
      if (!mounted || gen != _formSpecRequestGen || cancel.isCancelled) return;
      setState(() {
        _loadingForm = false;
        _formError = e.message;
      });
    } catch (e) {
      if (!mounted || gen != _formSpecRequestGen || cancel.isCancelled) return;
      setState(() {
        _loadingForm = false;
        _formError = isEditPost ? '加载编辑表单失败：$e' : '准备发帖表单失败：$e';
      });
    }
  }

  Future<void> _privateImages() async {
    _bodyFocus.unfocus();
    final choice = await choosePrivateImage(context);
    if (!mounted || choice == null) return;
    if (choice.startsWith('https://')) {
      if (_aiOpen) _toggleAi();
      final current = _bodyController.value;
      final sel = current.selection;
      final from = sel.isValid ? sel.start : current.text.length;
      final to = sel.isValid ? sel.end : current.text.length;
      final token = '\n![图片]($choice)\n';
      _bodyController.value = TextEditingValue(
        text: current.text.replaceRange(from, to, token),
        selection: TextSelection.collapsed(offset: from + token.length),
      );
      _bodyFocus.requestFocus();
      return;
    }
  }

  Future<void> _pickImages() async {
    const typeGroup = XTypeGroup(
      label: '图片',
      extensions: <String>[
        'jpg',
        'jpeg',
        'png',
        'gif',
        'webp',
        'bmp',
        'heic',
        'heif',
      ],
    );
    final files = await openFiles(acceptedTypeGroups: <XTypeGroup>[typeGroup]);
    if (files.isEmpty || !mounted) return;

    final processor = ref.read(composeImageProcessorProvider);
    final maxBytes =
        _formSpec?.maxAttachBytes ?? ComposeImageProcessor.defaultMaxBytes;
    final allowedExts =
        _formSpec?.allowedImageExtensions.toSet() ??
        ComposeImageProcessor.defaultAllowedExtensions;

    for (final file in files) {
      await _stageSingleImage(
        processor: processor,
        sourcePath: file.path,
        optimize: _optimizeImages,
        maxBytes: maxBytes,
        allowedExts: allowedExts,
      );
    }
  }

  Future<void> _stageSingleImage({
    required ComposeImageProcessor processor,
    required String sourcePath,
    required bool optimize,
    required int maxBytes,
    required Set<String> allowedExts,
  }) async {
    try {
      final result = await processor.prepareImage(
        draftId: _draftId,
        sourcePath: sourcePath,
        optimize: optimize,
        maxBytes: maxBytes,
        allowedExtensions: allowedExts,
      );
      if (!mounted) return;
      setState(() {
        _attachments = <ComposeAttachment>[..._attachments, result.attachment];
        _hasUnsavedChanges = true;
      });
    } on ComposeImageValidationException catch (e) {
      if (!mounted) return;
      if (e.canAutoConvert) {
        final convert = await _askConvertToJpeg(e.message);
        if (convert == true && mounted) {
          await _stageSingleImage(
            processor: processor,
            sourcePath: sourcePath,
            optimize: true,
            maxBytes: maxBytes,
            allowedExts: allowedExts,
          );
        }
      } else {
        setState(() => _submitError = e.message);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitError = '图片处理失败：$e');
    }
  }

  Future<bool?> _askConvertToJpeg(String reason) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return showEditorialAdaptiveSheet<bool>(
      context: context,
      desktopMaxWidth: 420,
      builder: (sheetCtx, isDialog) => EditorialSheetContainer(
        title: '图片超出原图直传限制',
        subtitle: '可一键转为干净的 JPG 并智能压缩至 8MB 内',
        isDialog: isDialog,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              reason,
              style: type.readingBody.copyWith(
                fontSize: 14,
                color: tokens.inkSecondary,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                EditorialButton(
                  label: '取消',
                  variant: EditorialButtonVariant.subtle,
                  onPressed: () => Navigator.of(sheetCtx).pop(false),
                ),
                const SizedBox(width: 8),
                EditorialButton(
                  label: '一键转 JPG 修复',
                  icon: FLucideIcons.shieldCheck,
                  onPressed: () => Navigator.of(sheetCtx).pop(true),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _toggleInlineAttachment(String localId) {
    if (_submitting) return;
    final referenced = MarkdownComposeCompiler.extractReferencedAttachmentIds(
      _bodyController.text,
    );
    if (referenced.contains(localId)) {
      _bodyController.removeAttachmentToken(localId);
    } else {
      final att = _attachments.where((a) => a.localId == localId).firstOrNull;
      final alt = att?.filename.split('.').first ?? '图片';
      _bodyController.insertAttachmentToken(localId, alt: alt);
    }
  }

  Future<void> _removeAttachment(String localId) async {
    if (_submitting) return;
    final target = _attachments.where((a) => a.localId == localId).firstOrNull;
    _bodyController.removeAttachmentToken(localId);
    setState(() {
      _attachments = _attachments.where((a) => a.localId != localId).toList();
      _hasUnsavedChanges = true;
    });
    if (target != null) {
      await ref
          .read(composeImageProcessorProvider)
          .deleteStagedFile(target.filePath);
    }
  }

  void _startCooldown(Duration duration) {
    _cooldownTimer?.cancel();
    setState(() => _cooldownSeconds = duration.inSeconds.clamp(1, 600));
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(() => _cooldownSeconds--);
      }
    });
  }

  /// The text on screen is the text being sent. Rejecting input here instead
  /// of using `readOnly` keeps the keyboard, and so the layout, in place.
  late final TextInputFormatter _sendLock = TextInputFormatter.withFunction(
    (before, after) => _submitting ? before : after,
  );

  void _applyFormat(MarkdownFormatAction action) {
    if (_submitting) return;
    _bodyController.applyFormat(action);
  }

  bool get _awaitsConfirmation =>
      _submitting &&
      (_sendStage == ComposerSendStage.posting ||
          _sendStage == ComposerSendStage.checking);

  /// Whether [cancel]'s submission still drives what is on screen. It does not
  /// after the user cancelled it, closed the composer or moved to another
  /// draft.
  bool _owns(ComposeCancellation cancel) =>
      mounted && identical(_activeCancellation, cancel);

  /// Leaves the running submission behind.
  ///
  /// Once the post itself is on its way, it finishes and clears its own draft.
  /// Dropping the answer would leave a draft of something already published.
  void _releaseSubmission() {
    if (!_awaitsConfirmation) _activeCancellation?.cancel();
    _activeCancellation = null;
    _following?.attended = false;
    _following = null;
    _submitting = false;
  }

  void _clearSubmitError() {
    _submitError = null;
    _submitErrorTone = EditorialBannerTone.danger;
    _resendLabel = null;
    _canRecheck = false;
  }

  void _cancelActiveSubmit() {
    // The post may already be on the forum. The running submission ends the
    // wait and looks it up before it reports anything.
    if (_awaitsConfirmation) {
      _activeCancellation?.cancel();
      return;
    }
    _activeCancellation?.cancel();
    _activeCancellation = null;
    if (mounted) {
      setState(() {
        _submitting = false;
        _submitError = '已取消发送，正文与已上传图片已保留';
        _submitErrorTone = EditorialBannerTone.warn;
        _resetUnfinishedUploads();
      });
    }
  }

  void _resetUnfinishedUploads() {
    _attachments = <ComposeAttachment>[
      for (final att in _attachments)
        att.status == ComposeAttachmentStatus.uploading
            ? att.copyWith(
                status: ComposeAttachmentStatus.pending,
                progress: 0,
                clearError: true,
              )
            : att,
    ];
  }

  ComposerSendState get _sendState {
    if (_sendStage != ComposerSendStage.uploading || _attachments.isEmpty) {
      return ComposerSendState(_sendStage, editing: isEditPost);
    }
    final index = math.min(_uploadIndex, _attachments.length - 1);
    var sent = 0.0;
    var total = 0;
    for (final att in _attachments) {
      final size = math.max(1, att.sizeBytes);
      total += size;
      sent += size * (att.isUploaded ? 1 : att.progress.clamp(0, 1));
    }
    return ComposerSendState(
      ComposerSendStage.uploading,
      image: index + 1,
      imageCount: _attachments.length,
      imageSent: _attachments[index].progress >= 1,
      progress: sent / total,
    );
  }

  /// Shows a delivery until its outcome is known. Another composer may have
  /// started it.
  Future<void> _follow(PostDelivery delivery) async {
    final run = delivery.cancellation;
    void onStage() {
      if (_owns(run)) setState(() => _sendStage = delivery.stage.value);
    }

    _following = delivery..attended = true;
    _activeCancellation = run;
    _submitting = true;
    _sendStage = delivery.stage.value;
    delivery.stage.addListener(onStage);
    final PostOutcome outcome;
    try {
      outcome = await delivery.outcome;
    } finally {
      delivery.stage.removeListener(onStage);
    }
    if (!_owns(run)) return;
    _activeCancellation = null;
    _following = null;
    switch (outcome) {
      case PostConfirmed(:final result):
        _showConfirmed(result);
      case PostUnconfirmed():
        _showUnconfirmed(delivery, outcome);
      case PostFailed(:final error):
        _deliveries.dropFailed(delivery);
        _unconfirmed = delivery.previous;
        _showSendError(error, stopped: run.isCancelled);
    }
  }

  void _showConfirmed(PostSubmitResult result) {
    _unconfirmed = null;
    _submittedOrDiscarded = true;
    _hasUnsavedChanges = false;
    _persistedInStore = false;
    _lastSavedAt = null;
    widget.onDraftSaved?.call(null);
    if (widget.kind == ComposeDraftKind.reply) {
      ref.read(readerMemoryRevisionProvider.notifier).bump();
    }
    unawaited(HapticFeedback.lightImpact());
    setState(() => _submitting = false);
    widget.onSubmitted?.call(result);
  }

  void _showUnconfirmed(PostDelivery delivery, PostUnconfirmed outcome) {
    final what = isNewThread ? '这个主题' : '这条回复';
    final again = isNewThread ? '重新发布' : '重新发送';
    setState(() {
      _submitting = false;
      _submitErrorTone = EditorialBannerTone.warn;
      _resendLabel = again;
      _unconfirmed = delivery;
      _canRecheck = !outcome.absent;
      _submitError = outcome.absent
          ? '${outcome.stopped ? '已停止等待' : '没收到论坛的确认'}，'
                '论坛里也没有查到$what。内容和图片都在，$again前会再查一次。'
          : '没收到论坛的确认，也没能核对。$what可能已经发出，'
                '请先看一下${isNewThread ? '版块' : '帖子'}，再决定要不要重发。';
    });
  }

  Future<void> _recheckSubmission() async {
    final delivery = _unconfirmed;
    if (delivery == null || _submitting) return;
    setState(() {
      _submitting = true;
      _clearSubmitError();
    });
    unawaited(delivery.recheck());
    await _follow(delivery);
  }

  void _toggleDeleteExistingAttachment(String aid) {
    if (_submitting) return;
    setState(() {
      if (_deletedExistingAids.contains(aid)) {
        _deletedExistingAids.remove(aid);
      } else {
        _deletedExistingAids.add(aid);
      }
      _hasUnsavedChanges = true;
    });
  }

  void _insertExistingAttachmentIntoBody(ExistingPostAttachment att) {
    if (_submitting) return;
    final token = _bbcodeMode
        ? (att.isImage
              ? '[attachimg]${att.aid}[/attachimg]'
              : '[attach]${att.aid}[/attach]')
        : '![${att.filename}](attach:${att.aid})';
    final sel = _bodyController.selection;
    final text = _bodyController.text;
    final pos = sel.isValid && sel.start >= 0 ? sel.start : text.length;
    final next = '${text.substring(0, pos)}$token${text.substring(pos)}';
    _bodyController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: pos + token.length),
    );
    _bodyFocus.requestFocus();
  }

  void _switchEditSourceMode(bool toBbcode) {
    if (!isEditPost || _submitting || _bbcodeMode == toBbcode) return;
    setState(() {
      _bbcodeMode = toBbcode;
      _suppressTextListener = true;
      try {
        if (toBbcode && _serverPrefilledBbcode != null && !_hasUnsavedChanges) {
          _bodyController.text = _serverPrefilledBbcode!;
          _lastBodyText = _bodyController.text;
        } else if (!toBbcode &&
            _matchedLocalMarkdownText != null &&
            !_hasUnsavedChanges) {
          _bodyController.text = _matchedLocalMarkdownText!;
          _lastBodyText = _bodyController.text;
        }
      } finally {
        _suppressTextListener = false;
      }
    });
  }

  Future<void> _confirmDeletePost() async {
    if (!isEditPost || _submitting || _deletingPost) return;
    final adapter = ref.read(forumAdapterProvider);
    if (adapter is! EditableForumAdapter) return;
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final firstPost = isEditingFirstPost;
    final confirmed = await showEditorialAdaptiveSheet<bool>(
      context: context,
      desktopMaxWidth: 400,
      builder: (sheetCtx, isDialog) => EditorialSheetContainer(
        title: firstPost ? '确认删除此主题？' : '确认删除此楼回帖？',
        subtitle: '操作将直接提交至 4D4Y 服务端且无法撤销',
        isDialog: isDialog,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              firstPost
                  ? '仅无回复的主题允许删除。确认后将向 4D4Y 提交删除请求并清除本机对应编辑草稿。'
                  : '确认后将向 4D4Y 删除本条回帖（pid=$_effectiveEditPostId）并同步移除本机草稿与发言镜像记录。',
              style: type.readingBody.copyWith(
                fontSize: 13.5,
                color: tokens.inkSecondary,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                EditorialButton(
                  label: '取消',
                  variant: EditorialButtonVariant.subtle,
                  onPressed: () => Navigator.of(sheetCtx).pop(false),
                ),
                const SizedBox(width: 8),
                EditorialButton(
                  key: const Key('composer_confirm_delete_post_btn'),
                  label: firstPost ? '确认删除主题' : '确认删除回帖',
                  icon: FLucideIcons.trash2,
                  variant: EditorialButtonVariant.primary,
                  onPressed: () => Navigator.of(sheetCtx).pop(true),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    final cancel = ComposeCancellation();
    _activeCancellation = cancel;
    setState(() {
      _deletingPost = true;
      _submitting = true;
      _sendStage = ComposerSendStage.deleting;
      _clearSubmitError();
    });
    try {
      final spec =
          _formSpec ??
          await adapter.prepareEditPost(
            threadId: widget.threadId ?? '',
            postId: _effectiveEditPostId,
            boardId: widget.boardId.isNotEmpty ? widget.boardId : null,
            page: widget.editPage,
            cancellation: cancel,
          );
      final result = await adapter.editPost(
        EditPostRequest(
          boardId: spec.boardId ?? widget.boardId,
          threadId: widget.threadId ?? '',
          postId: _effectiveEditPostId,
          page: spec.page ?? widget.editPage,
          subject: _subjectController.text.trim(),
          typeId: _selectedTypeId,
          body: _bodyController.text.trim(),
          formSpec: spec,
          options: _options,
          deletePost: true,
        ),
        cancellation: cancel,
      );
      _submittedOrDiscarded = true;
      _hasUnsavedChanges = false;
      _persistedInStore = false;
      _lastSavedAt = null;
      widget.onDraftSaved?.call(null);
      await _draftStore.deleteDraft(_draftId);
      if (widget.privateTarget == null) {
        await _imageProcessor.cleanupDraftFiles(_draftId);
      }
      final activityStore = ref.read(myActivityStoreProvider);
      await activityStore.deleteAuthoredSource(_siteId, _effectiveEditPostId);
      if (firstPost && (widget.threadId?.isNotEmpty ?? false)) {
        await activityStore.removeMirroredThread(_siteId, widget.threadId!);
      } else {
        await activityStore.removeMirroredPost(_siteId, _effectiveEditPostId);
      }
      unawaited(HapticFeedback.mediumImpact());
      if (!mounted) return;
      setState(() {
        _deletingPost = false;
        _submitting = false;
      });
      widget.onSubmitted?.call(
        PostSubmitResult(
          threadId: result.threadId.isNotEmpty
              ? result.threadId
              : (widget.threadId ?? ''),
          postId: _effectiveEditPostId,
          boardId: result.boardId ?? spec.boardId ?? widget.boardId,
          page: result.page ?? spec.page ?? widget.editPage,
          redirectUrl: result.redirectUrl,
          message: result.message ?? (firstPost ? '主题已删除' : '回帖已删除'),
          deleted: true,
        ),
      );
    } on ForumException catch (e) {
      if (!mounted) return;
      setState(() {
        _deletingPost = false;
        _submitting = false;
        _submitError = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _deletingPost = false;
        _submitting = false;
        _submitError = '删除失败：$e';
      });
    } finally {
      if (_activeCancellation == cancel) {
        _activeCancellation = null;
      }
    }
  }

  Future<void> _submit() async {
    if (_submitting || _cooldownSeconds > 0) return;
    if (widget.privateTarget case final target?) {
      if (_proof != null ||
          (_bodyController.text.trim().isEmpty && _attachments.isEmpty) ||
          !_bodyController.value.composing.isCollapsed) {
        return;
      }
      _persistOnLeave();
      if (target.offline) {
        widget.onClose?.call();
        return;
      }
      target.submit();
      return;
    }
    if (_isOffline) {
      await _persistDraftNow();
      return;
    }

    final adapter = ref.read(forumAdapterProvider);
    if (isEditPost) {
      if (adapter is! EditableForumAdapter) {
        setState(() => _submitError = '当前论坛适配器未启用编辑能力');
        return;
      }
    } else if (adapter is! WritableForumAdapter) {
      setState(() => _submitError = '当前论坛适配器未启用发帖能力');
      return;
    }

    final subject = _subjectController.text.trim();
    final rawBody = _bodyController.text.trim();
    final minChars = _formSpec?.minChars ?? 5;
    final keptExistingCount = _existingAttachments
        .where((a) => !_deletedExistingAids.contains(a.aid))
        .length;

    if (showsSubjectRow && subject.isEmpty) {
      setState(() => _submitError = '请先填写主题标题');
      _subjectFocus.requestFocus();
      return;
    }
    if (showsSubjectRow &&
        (_formSpec?.typeRequired ?? false) &&
        (_selectedTypeId == null || _selectedTypeId!.isEmpty)) {
      setState(() => _submitError = '该版块必须选择主题分类后才能发布');
      return;
    }
    if (rawBody.runes.length < minChars &&
        _attachments.isEmpty &&
        keptExistingCount == 0) {
      setState(() => _submitError = '正文至少需要 $minChars 个字符');
      _bodyFocus.requestFocus();
      return;
    }

    _cancelAi();
    final unconfirmed = _unconfirmed;
    // Whether the user already knows that nobody can tell.
    final warned = _canRecheck;
    final cancel = ComposeCancellation();
    _activeCancellation = cancel;
    setState(() {
      _aiOpen = false;
      _undoAi = null;
      _submitting = true;
      _sendStage = ComposerSendStage.preparing;
      _clearSubmitError();
      // Restart a failed image from the beginning.
      _attachments = <ComposeAttachment>[
        for (final att in _attachments)
          att.isUploaded
              ? att
              : att.copyWith(
                  status: ComposeAttachmentStatus.pending,
                  progress: 0,
                  clearError: true,
                ),
      ];
    });
    // Leaving during a long upload must not lose unsaved text.
    if (_hasUnsavedChanges) await _persistDraftNow(silent: true);
    if (!_owns(cancel)) return;

    try {
      if (unconfirmed != null) {
        // A slow forum may have stored the earlier attempt in the meantime.
        setState(() => _sendStage = ComposerSendStage.checking);
        _following = unconfirmed..attended = true;
        final outcome = await unconfirmed.recheck(once: true);
        if (!_owns(cancel)) return;
        if (outcome is PostConfirmed) return await _follow(unconfirmed);
        _following = null;
        if (outcome is PostUnconfirmed && !outcome.absent && !warned) {
          return _showUnconfirmed(unconfirmed, outcome);
        }
        setState(() => _sendStage = ComposerSendStage.preparing);
      }

      // Ensure we have a fresh form spec matching current target.
      var spec = _formSpec;
      if (spec == null) {
        if (isEditPost) {
          spec = await (adapter as EditableForumAdapter).prepareEditPost(
            threadId: widget.threadId ?? '',
            postId: _effectiveEditPostId,
            boardId: widget.boardId.isNotEmpty ? widget.boardId : null,
            page: widget.editPage,
            cancellation: cancel,
          );
        } else {
          final writable = adapter as WritableForumAdapter;
          spec = isNewThread
              ? await writable.prepareNewThread(
                  widget.boardId,
                  cancellation: cancel,
                )
              : await writable.prepareReply(
                  widget.threadId ?? '',
                  boardId: widget.boardId,
                  targetPostId: _target?.postId,
                  mode: _target != null ? _targetMode : null,
                  cancellation: cancel,
                );
        }
      }
      if (!_owns(cancel)) return;
      setState(() => _formSpec = spec);

      // Upload any newly staged attachments not yet uploaded.
      final writableAdapter = adapter as WritableForumAdapter;
      final localToAid = <String, String>{};
      final attachDescs = <String, String>{};
      // Include kept existing attachment IDs so `attach:<aid>` maps cleanly in Markdown mode.
      for (final existing in _existingAttachments) {
        if (_deletedExistingAids.contains(existing.aid)) continue;
        localToAid[existing.aid] = existing.aid;
      }
      for (var i = 0; i < _attachments.length; i++) {
        if (!_owns(cancel)) return;
        setState(() {
          _sendStage = ComposerSendStage.uploading;
          _uploadIndex = i;
        });
        var att = _attachments[i];
        if (att.isUploaded) {
          localToAid[att.localId] = att.remoteAid!;
          attachDescs[att.remoteAid!] = att.description;
          continue;
        }
        if (!spec.canUploadImages) {
          throw const ForbiddenException('当前版块或账号未开启图片上传权限');
        }
        _updateAttachment(
          att.localId,
          att.copyWith(
            status: ComposeAttachmentStatus.uploading,
            progress: 0,
            clearError: true,
          ),
        );
        final file = File(att.filePath);
        if (!await file.exists()) {
          throw ForbiddenException('暂存图片丢失（${att.filename}），请重新选择');
        }
        final bytes = await file.readAsBytes();
        final mime = att.filename.toLowerCase().endsWith('.png')
            ? 'image/png'
            : att.filename.toLowerCase().endsWith('.gif')
            ? 'image/gif'
            : 'image/jpeg';
        var shownPercent = 0;
        try {
          final uploaded = await writableAdapter.uploadImage(
            UploadImageRequest(
              filename: att.filename,
              bytes: bytes,
              mimeType: mime,
              uploadUid: spec.uploadUid!,
              uploadHash: spec.uploadHash!,
              boardId: spec.boardId ?? widget.boardId,
              threadId: widget.threadId,
            ),
            cancellation: cancel,
            onProgress: (sent, total) {
              if (total <= 0 || cancel.isCancelled) return;
              final percent = sent * 100 ~/ total;
              if (percent == shownPercent) return;
              shownPercent = percent;
              _updateAttachment(
                att.localId,
                att.copyWith(
                  status: ComposeAttachmentStatus.uploading,
                  progress: (sent / total).clamp(0.0, 1.0),
                ),
              );
            },
          );
          att = att.copyWith(
            remoteAid: uploaded.aid,
            uploadHash: spec.uploadHash,
            status: ComposeAttachmentStatus.uploaded,
            progress: 1.0,
            clearError: true,
          );
          _updateAttachment(att.localId, att);
          localToAid[att.localId] = uploaded.aid;
          attachDescs[uploaded.aid] = att.description;
          unawaited(_persistDraftNow(silent: true));
        } catch (uploadErr) {
          if (cancel.isCancelled) rethrow;
          _updateAttachment(
            att.localId,
            att.copyWith(
              status: ComposeAttachmentStatus.failed,
              errorMessage: uploadErr is ForumException
                  ? uploadErr.message
                  : '上传失败',
            ),
          );
          rethrow;
        }
      }

      // Compile Markdown -> BBCode unless editing in raw BBCode safe mode.
      String finalBbcode;
      if (isEditPost && _bbcodeMode) {
        finalBbcode = rawBody;
        // Resolve any newly inserted `attach:<localId>` placeholders if user added images in BBCode mode.
        for (final entry in localToAid.entries) {
          finalBbcode = finalBbcode.replaceAll(
            RegExp('!\\[[^\\]]*\\]\\(attach:${RegExp.escape(entry.key)}\\)'),
            '[attachimg]${entry.value}[/attachimg]',
          );
        }
        // Strip deleted existing attachment tags cleanly so dead `[attachimg]aid[/attachimg]` aren't left behind.
        for (final delAid in _deletedExistingAids) {
          finalBbcode = finalBbcode.replaceAll(
            RegExp(
              '\\[attach(?:img)?\\]$delAid\\[/attach(?:img)?\\]',
              caseSensitive: false,
            ),
            '',
          );
        }
        finalBbcode = finalBbcode.trim();
      } else {
        var mdSource = rawBody;
        for (final delAid in _deletedExistingAids) {
          mdSource = mdSource.replaceAll(
            RegExp('!\\[[^\\]]*\\]\\(attach:$delAid\\)'),
            '',
          );
        }
        final compiled = MarkdownComposeCompiler.compileToBbcode(
          mdSource.trim(),
          localIdToAid: localToAid,
        );
        finalBbcode = compiled.bbcode;
      }

      if (!_owns(cancel)) return;
      final form = spec;
      final deps = ref.read(appDependenciesProvider);
      // An earlier attempt with the same text counts as well.
      final since =
          unconfirmed?.since ?? PendingSubmission.formTime(form.posttime);
      final Future<PostSubmitResult> Function() send;
      final PendingSubmission? pending;
      if (isEditPost) {
        final request = EditPostRequest(
          boardId: form.boardId ?? widget.boardId,
          threadId: widget.threadId ?? '',
          postId: _effectiveEditPostId,
          page: form.page ?? widget.editPage,
          subject: isEditingFirstPost ? subject : '',
          typeId: isEditingFirstPost ? _selectedTypeId : null,
          body: finalBbcode,
          formSpec: form,
          attachmentDescriptions: attachDescs,
          deleteAttachmentIds: _deletedExistingAids.toList(growable: false),
          options: _options,
        );
        send = () => (adapter as EditableForumAdapter).editPost(
          request,
          cancellation: cancel,
        );
        pending = null;
      } else if (isNewThread) {
        final request = CreateThreadRequest(
          boardId: widget.boardId,
          title: subject,
          body: finalBbcode,
          typeId: _selectedTypeId,
          formSpec: form,
          attachmentDescriptions: attachDescs,
          options: _options,
        );
        send = () =>
            writableAdapter.createThread(request, cancellation: cancel);
        pending = PendingSubmission.thread(
          boardId: widget.boardId,
          title: subject,
          author: ref.read(currentSessionProvider)?.username,
          since: since,
        );
      } else {
        final request = ReplyRequest(
          threadId: widget.threadId ?? '',
          boardId: widget.boardId,
          body: finalBbcode,
          target: _target,
          targetMode: _targetMode,
          formSpec: form,
          attachmentDescriptions: attachDescs,
          options: _options,
        );
        send = () => writableAdapter.createReply(request, cancellation: cancel);
        pending = PendingSubmission.reply(
          threadId: widget.threadId ?? '',
          body: finalBbcode,
          since: since,
        );
      }
      final delivery = PostDelivery(
        sent: SentPost(
          draft: _buildDraftSnapshot(),
          editedPostId: isEditPost ? _effectiveEditPostId : null,
          firstPost: showsSubjectRow,
          rawBbcode: isEditPost && _bbcodeMode,
          bbcode: finalBbcode,
          localToAid: localToAid,
          sentAt: ref.read(forumRepositoryProvider).now,
        ),
        cancellation: cancel,
        stores: (
          drafts: _draftStore,
          images: _imageProcessor,
          activity: ref.read(myActivityStoreProvider),
          artifacts: ref.read(livingArtifactStoreProvider),
        ),
        send: send,
        checker: pending == null
            ? null
            : SubmissionChecker(adapter: adapter, scheduler: deps.scheduler),
        pending: pending,
        previous: unconfirmed,
      );
      _deliveries.start(delivery);
      setState(() => _sendStage = ComposerSendStage.posting);
      await _follow(delivery);
    } catch (error) {
      if (_owns(cancel)) _showSendError(error, stopped: cancel.isCancelled);
    } finally {
      if (_activeCancellation == cancel) {
        _activeCancellation = null;
      }
    }
  }

  void _showSendError(Object error, {required bool stopped}) {
    final offline = ref.read(appDependenciesProvider).networkPolicy.isOffline;
    setState(() {
      _submitting = false;
      _resetUnfinishedUploads();
      switch (error) {
        case NetworkException() when stopped:
          _submitErrorTone = EditorialBannerTone.warn;
          _submitError = error.mayHaveSucceeded && isEditPost
              ? '已停止等待。修改可能已经保存，再保存一次也不会重复'
              : '已取消发送，正文与已上传图片已保留';
        case NetworkException() when _sendStage == ComposerSendStage.uploading:
          final count = _attachments.length;
          final which = count > 1 ? '图片 ${_uploadIndex + 1}/$count' : '图片';
          _submitError =
              '$which 没传完：${error.message}。'
              '${count > 1 ? '已传好的不用重传，' : ''}点「继续发送」再试';
          _resendLabel = '继续发送';
          _isOffline = offline;
        case NetworkException(mayHaveSucceeded: true):
          _submitErrorTone = EditorialBannerTone.warn;
          _submitError = '没收到论坛的确认，修改可能已经保存。再保存一次也不会重复';
          _isOffline = offline;
        case NetworkException():
          _submitError = '${error.message}（草稿与已上传图片已保留，可稍后重试）';
          _isOffline = true;
        case ForumException():
          _submitError = error.message;
        default:
          _submitError = isEditPost ? '保存修改失败：$error' : '发送失败：$error';
      }
    });
    if (error is RateLimitedException) {
      _startCooldown(error.retryAfter ?? const Duration(seconds: 15));
    } else if (!stopped) {
      unawaited(_persistDraftNow(silent: true));
    }
  }

  void _updateAttachment(String localId, ComposeAttachment updated) {
    if (!mounted) return;
    setState(() {
      _attachments = _attachments
          .map((a) => a.localId == localId ? updated : a)
          .toList();
    });
  }

  Future<void> _confirmDiscard() async {
    final hasAny = _buildDraftSnapshot().hasContent;
    if (!hasAny) {
      widget.onDiscardDraft?.call();
      widget.onClose?.call();
      return;
    }
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final confirm = await showEditorialAdaptiveSheet<bool>(
      context: context,
      desktopMaxWidth: 380,
      builder: (sheetCtx, isDialog) => EditorialSheetContainer(
        title: '丢弃当前草稿？',
        subtitle: widget.privateTarget != null
            ? '清空这封私信的草稿'
            : '正文与本地暂存配图将被清空且无法恢复',
        isDialog: isDialog,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              widget.privateTarget != null
                  ? '想稍后再写，可以收起编辑器。草稿会留在当前会话。'
                  : '如果稍后还想继续编辑，可直接收起书写坞，草稿会自动保存在「我的 → 发言 → 本地草稿」。',
              style: type.readingBody.copyWith(
                fontSize: 13.5,
                color: tokens.inkSecondary,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                EditorialButton(
                  label: '保留草稿',
                  variant: EditorialButtonVariant.subtle,
                  onPressed: () => Navigator.of(sheetCtx).pop(false),
                ),
                const SizedBox(width: 8),
                EditorialButton(
                  label: '确认丢弃',
                  icon: FLucideIcons.trash2,
                  variant: EditorialButtonVariant.primary,
                  onPressed: () => Navigator.of(sheetCtx).pop(true),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (confirm != true || !mounted) return;
    _deliveries.forget(_deliveries[_draftId]);
    _unconfirmed = null;
    _submittedOrDiscarded = true;
    _hasUnsavedChanges = false;
    _persistedInStore = false;
    _lastSavedAt = null;
    widget.onDraftSaved?.call(null);
    await _draftStore.deleteDraft(_draftId);
    if (widget.privateTarget == null) {
      await _imageProcessor.cleanupDraftFiles(_draftId);
    }
    _subjectController.clear();
    _bodyController.clear();
    setState(() {
      _attachments = <ComposeAttachment>[];
      _target = null;
    });
    widget.onDiscardDraft?.call();
    widget.onClose?.call();
  }

  void _openOptionsSheet() {
    showEditorialAdaptiveSheet<void>(
      context: context,
      desktopMaxWidth: 380,
      builder: (sheetCtx, isDialog) => EditorialSheetContainer(
        title: '发帖附加选项',
        subtitle: '随本次提交发送至 4D4Y',
        isDialog: isDialog,
        child: StatefulBuilder(
          builder: (ctx, setSheetState) {
            void update(ComposeOptions next) {
              setState(() {
                _options = next;
                _hasUnsavedChanges = true;
              });
              setSheetState(() {});
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _OptionRow(
                  label: '使用个人签名',
                  value: _options.useSignature,
                  onChanged: (v) => update(_options.copyWith(useSignature: v)),
                ),
                _OptionRow(
                  label: '关注此主题的新回复',
                  value: _options.watchReplies,
                  onChanged: (v) => update(_options.copyWith(watchReplies: v)),
                ),
                if (showsSubjectRow)
                  _OptionRow(
                    label: '倒序看帖',
                    value: _options.reverseOrder,
                    onChanged: (v) =>
                        update(_options.copyWith(reverseOrder: v)),
                  ),
                _OptionRow(
                  label: '禁用 URL 自动识别',
                  value: _options.disableUrlParse,
                  onChanged: (v) =>
                      update(_options.copyWith(disableUrlParse: v)),
                ),
                _OptionRow(
                  label: '禁用论坛表情解析',
                  value: _options.disableSmilies,
                  onChanged: (v) =>
                      update(_options.copyWith(disableSmilies: v)),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildPreviewCanvas(DejavuThemeTokens tokens, DejavuTypography type) {
    final settings = ref.watch(appSettingsProvider);
    final previewAttachments = <ComposeAttachment>[
      ..._attachments,
      for (final ex in _existingAttachments)
        if (!_deletedExistingAids.contains(ex.aid) &&
            ex.isImage &&
            ex.thumbnailUrl != null &&
            ex.thumbnailUrl!.isNotEmpty)
          ComposeAttachment(
            localId: ex.aid,
            filePath: ex.thumbnailUrl!,
            filename: ex.filename,
            sizeBytes: 0,
            remoteAid: ex.aid,
            status: ComposeAttachmentStatus.uploaded,
          ),
    ];
    final previewSource = (isEditPost && _bbcodeMode)
        ? _bbcodeToPreviewMarkdown(_bodyController.text)
        : _bodyController.text;
    final compiled = MarkdownComposeCompiler.compileToContent(
      previewSource,
      target: isEditPost ? null : _target,
      mode: _targetMode,
      attachments: previewAttachments,
      threadId: widget.threadId,
      smilies: !_options.disableSmilies,
    );
    if (compiled.content.isEmpty) {
      return Center(
        child: Text(
          isEditPost && _bbcodeMode
              ? '尚无正文内容 · 切换至「撰写」编辑 BBCode 源码'
              : '尚无正文内容 · 切换至「撰写」开始输入 Markdown',
          style: type.uiLabel.copyWith(color: tokens.inkMuted),
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: DejavuThemeTokens.maxReadingWidth,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (showsSubjectRow &&
                  _subjectController.text.trim().isNotEmpty) ...[
                Text(
                  _subjectController.text.trim(),
                  style: type.threadHeroTitle,
                ),
                const SizedBox(height: 12),
                Divider(height: 1, color: tokens.borderSubtle),
                const SizedBox(height: 12),
              ],
              if (widget.privateTarget != null)
                PrivateContent(
                  content: compiled.content,
                  id: 'preview_$_draftId',
                )
              else
                PostContentView(
                  content: compiled.content,
                  postId: 'compose_preview_$_draftId',
                  threadId: widget.threadId,
                  dimImagesInDarkMode: settings.dimImagesInDarkMode,
                  mergeConsecutiveImages: settings.mergeConsecutiveImages,
                  onLocatePost: (_) {},
                  onOpenImage: (_, _) {},
                  imageWidgetBuilder: (ctx, block, w, h) {
                    if (block.url.startsWith('file://')) {
                      final localFile = File(Uri.parse(block.url).toFilePath());
                      Widget imgWidget = Image.file(
                        localFile,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => ColoredBox(
                          color: tokens.bgSubtle,
                          child: Center(
                            child: Icon(
                              FLucideIcons.imageOff,
                              size: 20,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ),
                      );
                      if (tokens.isDark && settings.dimImagesInDarkMode) {
                        imgWidget = ColorFiltered(
                          colorFilter: DejavuThemeTokens.darkPhotoFilter,
                          child: imgWidget,
                        );
                      }
                      return imgWidget;
                    }
                    return Image.network(
                      block.url,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => ColoredBox(
                        color: tokens.bgSubtle,
                        child: Center(
                          child: Icon(
                            FLucideIcons.imageOff,
                            size: 20,
                            color: tokens.inkMuted,
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEditorField(DejavuThemeTokens tokens, DejavuTypography type) {
    final hint = widget.privateTarget != null
        ? '写给 ${widget.privateTarget!.name}…（支持 Markdown，Ctrl+Enter 发送）'
        : isEditPost
        ? (_bbcodeMode
              ? '正在以 BBCode 无损模式编辑原帖正文（保留既有标签与排版）…'
              : '正在以 Markdown 模式编辑原帖正文…')
        : isNewThread
        ? '正文支持 Markdown（加粗、引用、代码块、链接与配图）…'
        : (_target != null
              ? '回复 ${_target!.authorName}…（支持 Markdown）'
              : '写下你的回复…（支持 Markdown，Ctrl+Enter 发送）');
    final style = type.readingBody.copyWith(
      color: tokens.inkPrimary,
      height: 1.72,
    );
    const padding = EdgeInsets.symmetric(horizontal: 14, vertical: 10);
    final proof = _proof;
    final reviewing =
        _aiOpen &&
        proof != null &&
        proof.revision.input.body == _bodyController.text;
    final field = Focus(
      key: _bodyFieldKey,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.enter &&
            !HardwareKeyboard.instance.isControlPressed &&
            !HardwareKeyboard.instance.isMetaPressed &&
            !HardwareKeyboard.instance.isShiftPressed &&
            !HardwareKeyboard.instance.isAltPressed &&
            !_bodyController.value.composing.isValid) {
          if (widget.privateTarget == null &&
              _bodyController.handleEnterListContinuation()) {
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.enter, control: true):
              _submit,
          const SingleActivator(LogicalKeyboardKey.enter, meta: true): _submit,
          const SingleActivator(LogicalKeyboardKey.keyB, control: true): () =>
              _applyFormat(MarkdownFormatAction.bold),
          const SingleActivator(LogicalKeyboardKey.keyB, meta: true): () =>
              _applyFormat(MarkdownFormatAction.bold),
          const SingleActivator(LogicalKeyboardKey.keyI, control: true): () =>
              _applyFormat(MarkdownFormatAction.italic),
          const SingleActivator(LogicalKeyboardKey.keyI, meta: true): () =>
              _applyFormat(MarkdownFormatAction.italic),
          const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
              _applyFormat(MarkdownFormatAction.link),
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
              _applyFormat(MarkdownFormatAction.link),
          if (widget.privateTarget == null) ...{
            const SingleActivator(LogicalKeyboardKey.keyE, control: true): () =>
                _applyFormat(MarkdownFormatAction.inlineCode),
            const SingleActivator(LogicalKeyboardKey.keyE, meta: true): () =>
                _applyFormat(MarkdownFormatAction.inlineCode),
          },
        },
        child: Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(
              context,
            ).colorScheme.copyWith(primary: tokens.accentPrimary),
            textSelectionTheme: TextSelectionThemeData(
              cursorColor: tokens.accentPrimary,
              selectionHandleColor: tokens.accentPrimary,
              selectionColor: tokens.accentPrimary.withValues(alpha: 0.22),
            ),
          ),
          child: InlineTokenEditing(
            controller: _bodyController,
            child: TextField(
              key: const Key('composer_markdown_input'),
              controller: _bodyController,
              undoController: _undoController,
              focusNode: _bodyFocus,
              inputFormatters: [_sendLock],
              autofocus: widget.autofocus && !isNewThread,
              maxLines: null,
              expands: !widget.compact,
              minLines: widget.compact ? (_aiOpen ? 1 : 3) : null,
              keyboardType: TextInputType.multiline,
              textAlignVertical: TextAlignVertical.top,
              style: style,
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: type.readingBody.copyWith(
                  color: tokens.inkMuted,
                  height: 1.72,
                ),
                border: InputBorder.none,
                isCollapsed: false,
                contentPadding: padding,
              ),
            ),
          ),
        ),
      ),
    );

    final editor = Stack(
      fit: StackFit.passthrough,
      children: [
        ExcludeFocus(
          excluding: reviewing,
          child: IgnorePointer(
            ignoring: reviewing,
            child: Opacity(opacity: reviewing ? 0 : 1, child: field),
          ),
        ),
        if (reviewing)
          ComposerProofView(
            proof: proof,
            clean: _cleanProof,
            style: style,
            padding: padding,
          ),
      ],
    );
    if ((widget.isFullModal || widget.compact) &&
        _viewMode == ComposerViewMode.write) {
      return Center(
        heightFactor: widget.compact ? 1 : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: DejavuThemeTokens.maxReadingWidth,
          ),
          child: editor,
        ),
      );
    }
    return editor;
  }

  Widget _buildTypeSelector(DejavuThemeTokens tokens, DejavuTypography type) {
    final spec = _formSpec;
    final types = spec?.availableTypes ?? const <BoardThreadType>[];
    if (types.isEmpty) return const SizedBox.shrink();
    final required = spec?.typeRequired ?? false;

    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Text(
            required ? '分类 *' : '分类',
            style: type.uiLabel.copyWith(
              fontSize: 12,
              color: required && (_selectedTypeId == null)
                  ? tokens.accentPrimary
                  : tokens.inkMuted,
              fontWeight: required ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  for (final t in types) ...<Widget>[
                    InkWell(
                      borderRadius: BorderRadius.circular(
                        DejavuThemeTokens.rPill,
                      ),
                      onTap: () {
                        if (_submitting) return;
                        setState(() {
                          _selectedTypeId = _selectedTypeId == t.id
                              ? (required ? t.id : null)
                              : t.id;
                          _submitError = null;
                          _hasUnsavedChanges = true;
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _selectedTypeId == t.id
                              ? tokens.accentPrimarySoft
                              : tokens.bgSubtle,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rPill,
                          ),
                          border: Border.all(
                            color: _selectedTypeId == t.id
                                ? tokens.accentPrimaryBorder
                                : tokens.borderSubtle,
                          ),
                        ),
                        child: Text(
                          t.name,
                          style: type.uiLabel.copyWith(
                            fontSize: 12,
                            color: _selectedTypeId == t.id
                                ? tokens.accentPrimary
                                : tokens.inkSecondary,
                            fontWeight: _selectedTypeId == t.id
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: !_aiOpen && !_checking && !_smiliesOpen,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          if (widget.privateTarget != null) _persistOnLeave();
          _cancelAi();
        } else {
          handleAiEscape();
        }
      },
      child: CallbackShortcuts(
        bindings: {
          if (!widget.isMobile)
            const SingleActivator(LogicalKeyboardKey.keyJ, control: true):
                _toggleAi,
          if (!_aiOpen && !_smiliesOpen && widget.privateTarget != null)
            const SingleActivator(LogicalKeyboardKey.escape): () {
              _persistOnLeave();
              widget.onClose?.call();
            },
          if (_aiOpen || _checking || _smiliesOpen)
            const SingleActivator(LogicalKeyboardKey.escape): handleAiEscape,
        },
        child: Focus(focusNode: _reviewFocus, child: _buildWorkspace(context)),
      ),
    );
  }

  /// The forum website shows 4-byte emoji as their codes. Replies and threads
  /// still send them, as DéjàVu reads them back.
  Widget? _emojiBanner(GbkCompatibilityReport report) {
    if (!report.hasAstralEmoji) return null;
    final sample = report.astralChars.take(4).join();
    final replaceable =
        !_options.disableSmilies &&
        DiscuzSmilies.hasReplaceableEmoji(_bodyController.text);
    final private = widget.privateTarget != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: EditorialStatusBanner(
        key: const Key('composer_emoji_banner'),
        message: private
            ? '私信暂不支持 $sample，发送前请替换或移除'
            : '$sample 在论坛网页上会显示成代码，DéjàVu 里正常',
        tone: EditorialBannerTone.warn,
        actionLabel: replaceable
            ? '换成论坛表情'
            : private
            ? '一键清理'
            : null,
        wrapActionOnNarrow: true,
        onAction: replaceable
            ? () => _rewriteBody(DiscuzSmilies.replaceEmoji)
            : private
            ? () => _rewriteBody(stripAstralEmoji)
            : null,
      ),
    );
  }

  Widget? _smileyLimitBanner() {
    final quoted = _targetMode == ReplyTargetMode.quote
        ? _target?.excerpt ?? ''
        : '';
    if (_options.disableSmilies ||
        !DiscuzSmilies.exceedsLimit(_bodyController.text, quoted: quoted)) {
      return null;
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: EditorialStatusBanner(
        key: const Key('composer_smiley_limit_banner'),
        message: '同一个表情每帖最多显示 ${DiscuzSmilies.maxPerSmiley} 个，多出的会变成代码',
        tone: EditorialBannerTone.warn,
        actionLabel: '删掉多余的',
        wrapActionOnNarrow: true,
        onAction: () => _rewriteBody(
          (text) => DiscuzSmilies.removeSurplus(text, quoted: quoted),
        ),
      ),
    );
  }

  void _rewriteBody(String Function(String text) rewrite) {
    if (_submitting) return;
    final text = rewrite(_bodyController.text);
    _bodyController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    if (!widget.isMobile) _bodyFocus.requestFocus();
  }

  Widget _buildWorkspace(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final gbkReport = inspectGbkCompatibility(
      '${_subjectController.text}\u000A${_bodyController.text}',
    );
    final referencedIds =
        MarkdownComposeCompiler.extractReferencedAttachmentIds(
          _bodyController.text,
        );
    final minChars = widget.privateTarget != null
        ? 1
        : _formSpec?.minChars ?? 5;
    final bodyLen = _bodyController.text.trim().runes.length;
    final needsType =
        showsSubjectRow &&
        (_formSpec?.typeRequired ?? false) &&
        (_selectedTypeId == null || _selectedTypeId!.isEmpty);
    final keptExistingCount = _existingAttachments
        .where((a) => !_deletedExistingAids.contains(a.aid))
        .length;
    final canSend =
        !_submitting &&
        !(isEditPost && _loadingForm && !_editHydratedFromServer) &&
        _cooldownSeconds == 0 &&
        !needsType &&
        (!showsSubjectRow || _subjectController.text.trim().isNotEmpty) &&
        (bodyLen >= minChars ||
            _attachments.isNotEmpty ||
            keptExistingCount > 0);
    final trailingToolbar = <Widget>[
      if (widget.onMinimize != null)
        _SmallIconAction(
          icon: FLucideIcons.minus,
          tooltip: '最小化为草稿胶囊',
          onTap: () {
            _persistOnLeave();
            widget.onMinimize!();
          },
        ),
      if (widget.onToggleExpand != null)
        _SmallIconAction(
          icon: widget.isExpanded
              ? FLucideIcons.minimize2
              : FLucideIcons.maximize2,
          tooltip: widget.isExpanded ? '还原高度' : '展开书写坞',
          onTap: widget.onToggleExpand!,
        ),
      if (widget.onClose != null)
        _SmallIconAction(
          icon: FLucideIcons.x,
          tooltip: '关闭（草稿自动保存）',
          onTap: () {
            _persistOnLeave();
            widget.onClose!();
          },
        ),
    ];

    final attachmentItems = _attachments
        .map(
          (a) => EditorialAttachmentItem(
            localId: a.localId,
            filePath: a.filePath,
            filename: a.filename,
            sizeLabel: ComposeImageProcessor.formatBytes(a.sizeBytes),
            insertedInBody: referencedIds.contains(a.localId),
            optimized: a.optimized,
            exifStripped: a.exifStripped,
            queued: _submitting && a.status == ComposeAttachmentStatus.pending,
            uploading: a.status == ComposeAttachmentStatus.uploading,
            uploaded: a.isUploaded,
            failed: a.status == ComposeAttachmentStatus.failed,
            progress: a.progress,
            errorText: a.errorMessage,
          ),
        )
        .toList();

    final hasDraftContent =
        _subjectController.text.trim().isNotEmpty ||
        _bodyController.text.trim().isNotEmpty ||
        _attachments.isNotEmpty;
    final savedLabel = _hasUnsavedChanges
        ? (hasDraftContent ? '离开时存草稿' : '草稿已清空')
        : _lastSavedAt != null
        ? '已存草稿 · ${_formatHms(_lastSavedAt!.toLocal())}'
        : '离开时存草稿';
    return LayoutBuilder(
      builder: (context, boxConstraints) {
        final ultraShort =
            boxConstraints.maxHeight.isFinite && boxConstraints.maxHeight < 310;
        final height = boxConstraints.hasBoundedHeight
            ? boxConstraints.maxHeight
            : 540.0;
        final topSections = <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 10, 5),
            child: EditorialComposerToolbar(
              viewMode: _viewMode,
              privateMessage: widget.privateTarget != null,
              compact: widget.compact,
              showFormatting: _showCompactFormatting,
              onToggleFormatting: widget.compact
                  ? () => setState(
                      () => _showCompactFormatting = !_showCompactFormatting,
                    )
                  : null,
              allowSplit: widget.allowSplit,
              canAttach: _formSpec?.allowAttach ?? true,
              attachmentCount: _attachments.length,
              onViewModeChanged: (m) {
                if (_aiOpen && m == ComposerViewMode.preview) _toggleAi();
                setState(() {
                  _viewMode = m;
                  if (m == ComposerViewMode.preview) _smiliesOpen = false;
                });
              },
              onFormatAction: (a) {
                _applyFormat(a);
                _bodyFocus.requestFocus();
              },
              onPickImage: _submitting
                  ? null
                  : widget.privateTarget != null
                  ? _privateImages
                  : _pickImages,
              aiActive: _aiOpen,
              aiAvailable: !_submitting,
              onToggleAi: _toggleAi,
              smiliesActive: _smiliesOpen,
              onToggleSmilies: _toggleSmilies,
              trailingActions: trailingToolbar,
            ),
          ),
          Divider(height: 1, color: tokens.borderSubtle),

          // New-thread subject + category row
          // Edit-post dual-track source banner (Markdown lossless vs BBCode safe mode)
          if (isEditPost) _buildEditSourceBanner(tokens, type),

          // New-thread or first-post-edit subject + category row
          if (showsSubjectRow) ...<Widget>[
            Builder(
              key: _subjectRowKey,
              builder: (subjectCtx) {
                final shortSubject = DejavuLayoutProfile.of(
                  subjectCtx,
                ).isShortViewport;
                return Padding(
                  padding: shortSubject
                      ? const EdgeInsets.fromLTRB(16, 6, 16, 4)
                      : const EdgeInsets.fromLTRB(16, 12, 16, 6),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: widget.isFullModal
                            ? DejavuThemeTokens.maxReadingWidth
                            : double.infinity,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          TextField(
                            key: const Key('composer_subject_input'),
                            controller: _subjectController,
                            focusNode: _subjectFocus,
                            autofocus: widget.autofocus,
                            maxLength: 80,
                            inputFormatters: [_sendLock],
                            style: type.threadHeroTitle.copyWith(
                              fontSize: shortSubject ? 16 : 20,
                            ),
                            decoration: InputDecoration(
                              counterText: '',
                              hintText: '输入主题标题…',
                              hintStyle: type.threadHeroTitle.copyWith(
                                fontSize: shortSubject ? 16 : 20,
                                color: tokens.inkMuted,
                              ),
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                          _buildTypeSelector(tokens, type),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            Divider(height: 1, color: tokens.borderSubtle),
          ],

          if (isNewThread)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: DejavuThemeTokens.maxReadingWidth,
                    maxHeight: math.min(228, math.max(96, height * .37)),
                  ),
                  child: ComposerDuplicateStrip(
                    key: _duplicateKey,
                    draftId: _draftId,
                    createdAt: _createdAt,
                    boardId: widget.boardId,
                    subject: _subjectController.text,
                    body: _bodyController.text,
                    typeName: _typeName,
                    offline: _isOffline,
                    onSave: _saveBeforeNavigation,
                    closeSavedDraft: _closeSavedDraft,
                    onRunning: (running) {
                      if (running) _reviewFocus.requestFocus();
                      setState(() => _checking = running);
                    },
                  ),
                ),
              ),
            ),

          // Structured Reply ↔ Quote target bar
          if (!isNewThread && !isEditPost && _target != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
              child: EditorialReplyTargetBar(
                authorName: _target!.authorName,
                floor: _target!.floor,
                isQuote: _targetMode == ReplyTargetMode.quote,
                excerpt: _target!.excerpt,
                onModeChanged: (quote) {
                  if (_submitting) return;
                  setState(() {
                    _targetMode = quote
                        ? ReplyTargetMode.quote
                        : ReplyTargetMode.reply;
                    _formSpec = null;
                    _hasUnsavedChanges = true;
                  });
                  unawaited(_loadFormSpec());
                },
                onExcerptChanged: (val) {
                  if (_submitting) return;
                  setState(() {
                    _target = _target!.copyWith(excerpt: val);
                    _hasUnsavedChanges = true;
                  });
                },
                onClear: () {
                  if (_submitting) return;
                  setState(() {
                    _target = null;
                    _formSpec = null;
                    _hasUnsavedChanges = true;
                  });
                  unawaited(_loadFormSpec());
                },
              ),
            ),

          // Status banners: offline / astral emoji warning / cooldown / errors
          if (_isOffline)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: EditorialStatusBanner(
                message: '离线撰写模式 · 内容与配图将安全保存在本地草稿箱',
                tone: EditorialBannerTone.warn,
                actionLabel: '重连',
                onAction: _loadFormSpec,
                wrapActionOnNarrow: true,
              ),
            ),
          if (isEditPost && _loadingForm && !_editHydratedFromServer)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: tokens.bgSubtle,
                  borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        color: tokens.accentPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '正在读取 4D4Y 原帖内容与附件列表…',
                        style: type.uiLabel.copyWith(
                          fontSize: 12,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_formError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: EditorialStatusBanner(
                message: _formError!,
                tone: EditorialBannerTone.danger,
                actionLabel: '重试',
                onAction: _loadFormSpec,
                wrapActionOnNarrow: true,
              ),
            ),
          // Beside the open panel a short composer has room for the draft only.
          if (!ultraShort || !_smiliesOpen) ...[
            ?_emojiBanner(gbkReport),
            ?_smileyLimitBanner(),
          ],
          if (_submitError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: EditorialStatusBanner(
                message: _cooldownSeconds > 0
                    ? '发帖冷却中 · $_cooldownSeconds 秒后可一键重试（正文与已传图片已完整保留）'
                    : _submitError!,
                tone: _cooldownSeconds > 0
                    ? EditorialBannerTone.warn
                    : _submitErrorTone,
                actionLabel: _canRecheck ? '再核对一次' : null,
                onAction: _canRecheck ? _recheckSubmission : null,
                wrapActionOnNarrow: true,
              ),
            ),
        ];
        final editorWidget = switch (_viewMode) {
          ComposerViewMode.write => _buildEditorField(tokens, type),
          ComposerViewMode.preview => _buildPreviewCanvas(tokens, type),
          ComposerViewMode.split => Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(child: _buildEditorField(tokens, type)),
              VerticalDivider(width: 1, color: tokens.borderSubtle),
              Expanded(child: _buildPreviewCanvas(tokens, type)),
            ],
          ),
        };
        final available = height - 69;
        final hasAttachments =
            _attachments.isNotEmpty ||
            (isEditPost && _existingAttachments.isNotEmpty);
        // Reserve room for two-line title candidates on scaled phones.
        // The remaining space always belongs to the original draft.
        final (topShare, bottomShare) = switch ((_aiOpen, hasAttachments)) {
          (false, true) when _smiliesOpen => (.27, .22),
          (false, false) when _smiliesOpen => (.35, .14),
          (true, true) => (.29, .56),
          (true, false) when widget.compact => (.32, .54),
          (true, false) when showsSubjectRow && height >= 520 => (.35, .58),
          (true, false) => (.39, .47),
          (false, true) => (.44, .32),
          (false, false) => (.74, .14),
        };
        final attachmentSections = <Widget>[
          _aiArea(available * bottomShare),
          // Existing server attachments bar (edit-post mode: mark/undo delete or insert tag)
          if (isEditPost && _existingAttachments.isNotEmpty) ...<Widget>[
            Divider(height: 1, color: tokens.borderSubtle),
            _buildExistingAttachmentsBar(tokens, type),
          ],
          // Attachment strip (when attachments exist or in expanded/newThread mode)
          if (_attachments.isNotEmpty) ...<Widget>[
            Divider(height: 1, color: tokens.borderSubtle),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: EditorialAttachmentStrip(
                items: attachmentItems,
                optimizeEnabled: _optimizeImages,
                onToggleOptimize: (v) => setState(() => _optimizeImages = v),
                onInsertOrRemoveInline: _toggleInlineAttachment,
                onRemove: _removeAttachment,
                onRetryUpload: _submitting ? null : (_) => unawaited(_submit()),
                dimInDarkMode: ref
                    .watch(appSettingsProvider)
                    .dimImagesInDarkMode,
              ),
            ),
          ],
        ];
        // In short composers the draft keeps at least a toolbar and one line.
        final panelHeight = math.min(
          widget.isMobile ? 264.0 : 206.0,
          ultraShort ? height - 140 : available * .5,
        );
        final smiliesPanel = _smiliesOpen || _smiliesLeaving != null
            ? KeyboardSlot(
                height: math.max(118, panelHeight),
                enabled: widget.isMobile,
                child: IgnorePointer(
                  ignoring: !_smiliesOpen,
                  child: SmileyPanel(
                    key: const Key('composer_smiley_panel'),
                    prefs: ref.read(appDependenciesProvider).prefs,
                    showEmoji: widget.privateTarget == null,
                    onInsert: _insertFromPanel,
                    onBackspace: () =>
                        _editFromPanel((c) => c.deleteBackward()),
                  ),
                ),
              )
            : null;
        final pinPanel = panelHeight >= 118;
        final footerWidgets = <Widget>[
          // Bottom action footer. While sending, its divider is the progress
          // line; the padding gives back the extra pixel so nothing moves.
          if (_submitting)
            EditorialAiHairline(
              key: const Key('composer_send_progress'),
              phase: EditorialAiProgressPhase.tooling,
              determinateProgress: _sendState.progress,
              color: tokens.accentPrimary,
            )
          else
            Divider(height: 1, color: tokens.borderSubtle),
          Padding(
            padding:
                (DejavuLayoutProfile.of(context).isShortViewport
                    ? const EdgeInsets.fromLTRB(12, 4, 12, 5)
                    : const EdgeInsets.fromLTRB(12, 7, 12, 8)) -
                EdgeInsets.only(top: _submitting ? 1 : 0),
            child: LayoutBuilder(
              builder: (context, footerConstraints) {
                final textScale =
                    MediaQuery.textScalerOf(context).scale(11) / 11;
                final ultraNarrow =
                    footerConstraints.maxWidth < 330 ||
                    (footerConstraints.maxWidth < 390 && textScale > 1.25);
                final compactLabel = _hasUnsavedChanges
                    ? (hasDraftContent ? '退存草稿' : '已清空')
                    : _lastSavedAt != null
                    ? '已存草稿'
                    : '退存草稿';
                final statusText = ultraNarrow
                    ? '$compactLabel·$bodyLen字'
                    : '$savedLabel · $bodyLen 字${_loadingForm ? ' · 校验表单…' : ''}';
                if (_submitting) {
                  return Row(
                    children: <Widget>[
                      Expanded(
                        child: ComposerSendStatus(
                          state: _sendState,
                          compact: ultraNarrow,
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Keep the footer height while there is nothing to stop.
                      Visibility(
                        visible: _sendStage != ComposerSendStage.checking,
                        maintainSize: true,
                        maintainAnimation: true,
                        maintainState: true,
                        child: EditorialButton(
                          key: const Key('composer_cancel_send'),
                          label: _deletingPost
                              ? '删除中…'
                              : _sendStage == ComposerSendStage.posting
                              ? '停止等待'
                              : '取消发送',
                          icon: FLucideIcons.square,
                          variant: EditorialButtonVariant.subtle,
                          compact: true,
                          onPressed: _deletingPost ? null : _cancelActiveSubmit,
                        ),
                      ),
                    ],
                  );
                }
                return Row(
                  children: <Widget>[
                    // Draft status + char counter
                    Container(
                      key: const Key('composer_draft_status_dot'),
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _hasUnsavedChanges && hasDraftContent
                            ? tokens.semanticWarning
                            : _lastSavedAt != null && !_hasUnsavedChanges
                            ? tokens.semanticPositive
                            : tokens.inkMuted,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        statusText,
                        key: const Key('composer_draft_status_text'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.metaMono.copyWith(
                          fontSize: 11,
                          color: bodyLen > 0 && bodyLen < minChars
                              ? tokens.semanticWarning
                              : tokens.inkMuted,
                        ),
                      ),
                    ),
                    if (!widget.isMobile &&
                        !widget.isFullModal &&
                        _cooldownSeconds == 0 &&
                        DejavuLayoutProfile.of(
                          context,
                        ).showKeyboardHints) ...<Widget>[
                      const KeyCapBadge('Ctrl+Enter'),
                      const SizedBox(width: 8),
                    ],
                    const SizedBox(width: 4),
                    if (widget.privateTarget == null)
                      _SmallIconAction(
                        icon: FLucideIcons.slidersHorizontal,
                        tooltip: '发帖选项（签名/关注回复等）',
                        onTap: _openOptionsSheet,
                      ),
                    if (isEditPost && (_persistedInStore || _hasUnsavedChanges))
                      _SmallIconAction(
                        key: const Key('composer_discard_edit_draft_btn'),
                        icon: FLucideIcons.rotateCcw,
                        tooltip: '放弃本次编辑草稿',
                        onTap: _confirmDiscard,
                      ),
                    if (isEditPost && (_formSpec?.canDelete ?? false))
                      _SmallIconAction(
                        key: const Key('composer_delete_post_btn'),
                        icon: FLucideIcons.trash2,
                        tooltip: isEditingFirstPost
                            ? '删除此主题（需二次确认）'
                            : '删除此楼回帖（需二次确认）',
                        color: tokens.semanticDanger,
                        onTap: _confirmDeletePost,
                      )
                    else if (!isEditPost)
                      _SmallIconAction(
                        icon: FLucideIcons.trash2,
                        tooltip: '丢弃草稿',
                        onTap: _confirmDiscard,
                      ),
                    const SizedBox(width: 6),
                    EditorialButton(
                      key: const Key('composer_submit_button'),
                      label: widget.privateTarget != null
                          ? (widget.privateTarget!.offline ? '存草稿' : '发私信')
                          : _isOffline
                          ? '暂存离线草稿'
                          : _cooldownSeconds > 0
                          ? '冷却 ${_cooldownSeconds}s'
                          : _resendLabel != null
                          ? _resendLabel!
                          : isEditPost
                          ? '保存修改'
                          : (isNewThread ? '发布主题' : '发送回复'),
                      icon:
                          (_isOffline || widget.privateTarget?.offline == true)
                          ? FLucideIcons.save
                          : (isEditPost
                                ? FLucideIcons.check
                                : FLucideIcons.send),
                      compact: true,
                      onPressed:
                          (_isOffline || canSend) &&
                              (widget.privateTarget == null || _proof == null)
                          ? _submit
                          : null,
                    ),
                  ],
                );
              },
            ),
          ),
        ];

        if (ultraShort) {
          final scrollableBody = SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ...topSections,
                SizedBox(height: 68, child: editorWidget),
                ...attachmentSections,
                if (!pinPanel) ?smiliesPanel,
              ],
            ),
          );
          if (boxConstraints.maxHeight < 84) {
            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  ...topSections,
                  SizedBox(height: 68, child: editorWidget),
                  ...attachmentSections,
                  ...footerWidgets,
                ],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(child: scrollableBody),
              if (pinPanel) ?smiliesPanel,
              ...footerWidgets,
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: widget.compact ? MainAxisSize.min : MainAxisSize.max,
          children: <Widget>[
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: available * topShare),
              child: SingleChildScrollView(
                primary: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: topSections,
                ),
              ),
            ),
            if (widget.compact)
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 60,
                    maxHeight: 152,
                  ),
                  child: editorWidget,
                ),
              )
            else
              Expanded(child: editorWidget),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: available * bottomShare),
              child: SingleChildScrollView(
                primary: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: attachmentSections,
                ),
              ),
            ),
            ?smiliesPanel,
            ...footerWidgets,
          ],
        );
      },
    );
  }

  static String _formatHms(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  Widget _buildEditSourceBanner(
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final isMd = !_bbcodeMode;
    final bg = isMd ? tokens.semanticPositiveSoft : tokens.semanticWarningSoft;
    final fg = isMd ? tokens.semanticPositive : tokens.semanticWarning;
    final message = isMd
        ? (_matchedLocalMarkdown
              ? '已命中本机 Markdown 源码 · 保存时将无损编译为 BBCode'
              : 'Markdown 撰写模式 · 保存时将编译为 Discuz BBCode')
        : 'BBCode 无损保护模式 · 保留原帖标签与排印，支持增删附图';
    return Container(
      key: const Key('composer_edit_source_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            isMd ? FLucideIcons.fileCode : FLucideIcons.shieldCheck,
            size: 13.5,
            color: fg,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: type.uiLabel.copyWith(fontSize: 11.5, color: fg),
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            key: const Key('composer_toggle_source_mode_btn'),
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
            onTap: () => _switchEditSourceMode(!_bbcodeMode),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                borderRadius: BorderRadius.circular(DejavuThemeTokens.rPill),
                border: Border.all(color: tokens.borderSubtle),
              ),
              child: Text(
                isMd ? '切到 BBCode' : '切到 Markdown',
                style: type.metaMono.copyWith(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExistingAttachmentsBar(
    DejavuThemeTokens tokens,
    DejavuTypography type,
  ) {
    final delCount = _deletedExistingAids.length;
    return Container(
      key: const Key('composer_existing_attachments_bar'),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      color: tokens.bgCanvas,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Flexible(
                child: Text(
                  '原帖既有附件 (${_existingAttachments.length})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.microCaps.copyWith(color: tokens.inkMuted),
                ),
              ),
              if (delCount > 0) ...<Widget>[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '保存时将删除 $delCount 项',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.metaMono.copyWith(
                      fontSize: 10.5,
                      color: tokens.semanticDanger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                for (final att in _existingAttachments) ...<Widget>[
                  Builder(
                    builder: (context) {
                      final markedDel = _deletedExistingAids.contains(att.aid);
                      return Container(
                        key: Key('existing_att_chip_${att.aid}'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: markedDel
                              ? tokens.semanticDangerSoft
                              : tokens.bgSurface,
                          borderRadius: BorderRadius.circular(
                            DejavuThemeTokens.rSm,
                          ),
                          border: Border.all(
                            color: markedDel
                                ? tokens.semanticDangerBorder
                                : tokens.borderSubtle,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              att.isImage
                                  ? FLucideIcons.image
                                  : FLucideIcons.paperclip,
                              size: 13,
                              color: markedDel
                                  ? tokens.semanticDanger
                                  : tokens.accentPrimary,
                            ),
                            const SizedBox(width: 5),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 160),
                              child: Text(
                                att.filename,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.uiLabel.copyWith(
                                  fontSize: 11.5,
                                  color: markedDel
                                      ? tokens.semanticDanger
                                      : tokens.inkPrimary,
                                  decoration: markedDel
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                            ),
                            if (!markedDel) ...<Widget>[
                              const SizedBox(width: 4),
                              Tooltip(
                                message: '插入到光标处',
                                child: InkWell(
                                  onTap: () =>
                                      _insertExistingAttachmentIntoBody(att),
                                  child: Padding(
                                    padding: const EdgeInsets.all(2),
                                    child: Icon(
                                      FLucideIcons.plus,
                                      size: 12,
                                      color: tokens.inkSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(width: 4),
                            Tooltip(
                              message: markedDel ? '撤销删除' : '标记提交时删除',
                              child: InkWell(
                                key: Key('existing_att_toggle_del_${att.aid}'),
                                onTap: () =>
                                    _toggleDeleteExistingAttachment(att.aid),
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: Icon(
                                    markedDel
                                        ? FLucideIcons.rotateCcw
                                        : FLucideIcons.x,
                                    size: 12.5,
                                    color: markedDel
                                        ? tokens.semanticDanger
                                        : tokens.inkMuted,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _bbcodeToPreviewMarkdown(String rawBbcode) {
    var out = rawBbcode.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    out = out.replaceAllMapped(
      RegExp(r'\[attachimg\](\d+)\[/attachimg\]', caseSensitive: false),
      (m) => '![附图 #${m.group(1)}](attach:${m.group(1)})',
    );
    out = out.replaceAllMapped(
      RegExp(r'\[b\](.*?)\[/b\]', caseSensitive: false, dotAll: true),
      (m) => '**${m.group(1)}**',
    );
    out = out.replaceAllMapped(
      RegExp(r'\[i\](.*?)\[/i\]', caseSensitive: false, dotAll: true),
      (m) => '*${m.group(1)}*',
    );
    out = out.replaceAllMapped(
      RegExp(
        r'\[url=([^\]]+)\](.*?)\[/url\]',
        caseSensitive: false,
        dotAll: true,
      ),
      (m) => '[${m.group(2)}](${m.group(1)})',
    );
    out = out.replaceAllMapped(
      RegExp(r'\[quote\](.*?)\[/quote\]', caseSensitive: false, dotAll: true),
      (m) => m.group(1)!.trim().split('\n').map((line) => '> $line').join('\n'),
    );
    out = out.replaceAllMapped(
      RegExp(r'\[code\](.*?)\[/code\]', caseSensitive: false, dotAll: true),
      (m) => '```\n${m.group(1)!.trim()}\n```',
    );
    out = out.replaceAll(
      RegExp(
        r'\[/?(?:color|size|font|align|list)[^\]]*\]',
        caseSensitive: false,
      ),
      '',
    );
    out = out.replaceAll('[*]', '- ');
    return out;
  }
}

class _SmallIconAction extends StatelessWidget {
  const _SmallIconAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rXs),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, size: 15, color: color ?? tokens.inkSecondary),
        ),
      ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final type = DejavuTypography.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(label, style: type.uiLabel)),
          EditorialSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// Opens the centered broadsheet modal for creating a new thread (or editing a
/// saved new-thread draft). Returns [PostSubmitResult] on successful publish.
/// Closes the composer's own route with [result]. The answer may arrive while
/// that route is already closing, or below another sheet.
void closeComposerRoute(BuildContext context, PostSubmitResult result) {
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return;
  Navigator.of(context)
    ..popUntil((other) => identical(other, route))
    ..pop(result);
}

Future<PostSubmitResult?> openNewThreadComposerModal(
  BuildContext context, {
  required String boardId,
  required String boardName,
  ComposeDraft? initialDraft,
}) {
  final profile = DejavuLayoutProfile.of(context);
  if (profile.prefersFullscreenCompactModals && profile.isPhoneLandscape) {
    return Navigator.of(context, rootNavigator: true).push<PostSubmitResult>(
      MaterialPageRoute<PostSubmitResult>(
        builder: (pageCtx) => _FullscreenCompactComposerPage(
          pageKey: const Key('landscape_new_thread_composer_page'),
          title: '发布新主题 · $boardName',
          child: EditorialComposerWorkspace(
            kind: ComposeDraftKind.newThread,
            boardId: boardId,
            boardName: boardName,
            initialDraft: initialDraft,
            compact: false,
            isMobile: true,
            allowSplit: false,
            isFullModal: true,
            onSubmitted: (res) => closeComposerRoute(pageCtx, res),
            onClose: () => Navigator.of(pageCtx).pop(),
          ),
        ),
      ),
    );
  }
  if (profile.prefersFullscreenCompactModals) {
    return showModalBottomSheet<PostSubmitResult>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final tokens = DejavuThemeTokens.of(sheetCtx);
        final media = MediaQuery.of(sheetCtx);
        return LayoutBuilder(
          builder: (layoutCtx, constraints) {
            final kb = media.viewInsets.bottom;
            // `useSafeArea: true` already insets the top status bar / cutout.
            // Keep a modest top breathing margin above the sheet while never
            // exceeding the remaining height above the IME.
            final maxAboveIme = (constraints.maxHeight - kb).clamp(
              0.0,
              constraints.maxHeight,
            );
            final topGap = maxAboveIme > 320 ? 12.0 : 0.0;
            final maxSheetHeight = (maxAboveIme - topGap).clamp(
              0.0,
              maxAboveIme,
            );
            final targetHeight = (constraints.maxHeight * 0.92).clamp(
              0.0,
              maxSheetHeight,
            );
            return Padding(
              padding: EdgeInsets.only(bottom: kb),
              child: SizedBox(
                key: const Key('mobile_new_thread_composer_sheet'),
                height: targetHeight,
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(DejavuThemeTokens.rLg),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.bgSurface,
                      border: Border(
                        top: BorderSide(
                          color: tokens.isDark
                              ? tokens.borderStrong
                              : tokens.borderSubtle,
                        ),
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Column(
                        children: <Widget>[
                          Center(
                            child: Container(
                              width: 36,
                              height: 4,
                              margin: const EdgeInsets.only(top: 8, bottom: 2),
                              decoration: BoxDecoration(
                                color: tokens.borderStrong,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          Expanded(
                            child: EditorialComposerWorkspace(
                              kind: ComposeDraftKind.newThread,
                              boardId: boardId,
                              boardName: boardName,
                              initialDraft: initialDraft,
                              compact: false,
                              isMobile: true,
                              allowSplit: false,
                              onSubmitted: (res) =>
                                  closeComposerRoute(sheetCtx, res),
                              onClose: () => Navigator.of(sheetCtx).pop(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  return showDialog<PostSubmitResult>(
    context: context,
    useRootNavigator: true,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    builder: (dialogCtx) {
      final tokens = DejavuThemeTokens.of(dialogCtx);
      final type = DejavuTypography.of(dialogCtx);
      final size = MediaQuery.sizeOf(dialogCtx);
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 28),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 880,
            maxHeight: math.min(780.0, math.max(280.0, size.height - 64)),
          ),
          child: DejavuSurface(
            elevated: true,
            borderRadius: DejavuThemeTokens.rLg,
            borderColor: tokens.isDark
                ? tokens.borderStrong
                : tokens.borderSubtle,
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        FLucideIcons.penLine,
                        size: 15,
                        color: tokens.accentPrimary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '发布新主题 · $boardName',
                        style: type.uiLabel.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (DejavuLayoutProfile.of(
                        dialogCtx,
                      ).showKeyboardHints) ...<Widget>[
                        const Spacer(),
                        const KeyCapBadge('Ctrl+Enter 发送'),
                      ],
                    ],
                  ),
                ),
                Divider(height: 1, color: tokens.borderSubtle),
                Expanded(
                  child: EditorialComposerWorkspace(
                    kind: ComposeDraftKind.newThread,
                    boardId: boardId,
                    boardName: boardName,
                    initialDraft: initialDraft,
                    compact: false,
                    isMobile: false,
                    allowSplit: true,
                    isFullModal: true,
                    onSubmitted: (res) => closeComposerRoute(dialogCtx, res),
                    onClose: () => Navigator.of(dialogCtx).pop(),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Opens the shared centered broadsheet modal (desktop) or 92% bottom sheet
/// (mobile) for editing an existing thread first post or reply.
///
/// Returns [PostSubmitResult] on successful edit or deletion (`result.deleted`).
Future<PostSubmitResult?> openEditPostComposerModal(
  BuildContext context, {
  required String boardId,
  required String boardName,
  required String threadId,
  required String postId,
  int page = 1,
  String threadTitle = '',
  bool? isFirstPost,
  ComposeDraft? initialDraft,
}) {
  final profile = DejavuLayoutProfile.of(context);
  final titleLabel = isFirstPost == true
      ? '编辑主题 · ${boardName.isNotEmpty ? boardName : threadTitle}'
      : '编辑回帖 · ${threadTitle.isNotEmpty ? threadTitle : '#$postId'}';

  if (profile.prefersFullscreenCompactModals && profile.isPhoneLandscape) {
    return Navigator.of(context, rootNavigator: true).push<PostSubmitResult>(
      MaterialPageRoute<PostSubmitResult>(
        builder: (pageCtx) => _FullscreenCompactComposerPage(
          pageKey: const Key('landscape_edit_post_composer_page'),
          title: titleLabel,
          child: EditorialComposerWorkspace(
            kind: ComposeDraftKind.editPost,
            boardId: boardId,
            boardName: boardName,
            threadId: threadId,
            threadTitle: threadTitle,
            postId: postId,
            editPage: page,
            isFirstPostEdit: isFirstPost,
            initialDraft: initialDraft,
            compact: false,
            isMobile: true,
            allowSplit: false,
            isFullModal: true,
            onSubmitted: (res) => closeComposerRoute(pageCtx, res),
            onClose: () => Navigator.of(pageCtx).pop(),
          ),
        ),
      ),
    );
  }
  if (profile.prefersFullscreenCompactModals) {
    return showModalBottomSheet<PostSubmitResult>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final tokens = DejavuThemeTokens.of(sheetCtx);
        final type = DejavuTypography.of(sheetCtx);
        final media = MediaQuery.of(sheetCtx);
        return LayoutBuilder(
          builder: (layoutCtx, constraints) {
            final kb = media.viewInsets.bottom;
            final maxAboveIme = (constraints.maxHeight - kb).clamp(
              0.0,
              constraints.maxHeight,
            );
            final topGap = maxAboveIme > 320 ? 12.0 : 0.0;
            final maxSheetHeight = (maxAboveIme - topGap).clamp(
              0.0,
              maxAboveIme,
            );
            final targetHeight = (constraints.maxHeight * 0.92).clamp(
              0.0,
              maxSheetHeight,
            );
            return Padding(
              padding: EdgeInsets.only(bottom: kb),
              child: SizedBox(
                key: const Key('mobile_edit_post_composer_sheet'),
                height: targetHeight,
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(DejavuThemeTokens.rLg),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.bgSurface,
                      border: Border(
                        top: BorderSide(
                          color: tokens.isDark
                              ? tokens.borderStrong
                              : tokens.borderSubtle,
                        ),
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Column(
                        children: <Widget>[
                          Center(
                            child: Container(
                              width: 36,
                              height: 4,
                              margin: const EdgeInsets.only(top: 8, bottom: 4),
                              decoration: BoxDecoration(
                                color: tokens.borderStrong,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                            child: Row(
                              children: <Widget>[
                                Icon(
                                  FLucideIcons.penLine,
                                  size: 13.5,
                                  color: tokens.accentPrimary,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    titleLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: type.uiLabel.copyWith(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.inkPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Divider(height: 1, color: tokens.borderSubtle),
                          Expanded(
                            child: EditorialComposerWorkspace(
                              kind: ComposeDraftKind.editPost,
                              boardId: boardId,
                              boardName: boardName,
                              threadId: threadId,
                              threadTitle: threadTitle,
                              postId: postId,
                              editPage: page,
                              isFirstPostEdit: isFirstPost,
                              initialDraft: initialDraft,
                              compact: false,
                              isMobile: true,
                              allowSplit: false,
                              onSubmitted: (res) =>
                                  closeComposerRoute(sheetCtx, res),
                              onClose: () => Navigator.of(sheetCtx).pop(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  return showDialog<PostSubmitResult>(
    context: context,
    useRootNavigator: true,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    builder: (dialogCtx) {
      final tokens = DejavuThemeTokens.of(dialogCtx);
      final type = DejavuTypography.of(dialogCtx);
      final size = MediaQuery.sizeOf(dialogCtx);
      return Dialog(
        key: const Key('desktop_edit_post_composer_dialog'),
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 28),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 880,
            maxHeight: math.min(780.0, math.max(280.0, size.height - 64)),
          ),
          child: DejavuSurface(
            elevated: true,
            borderRadius: DejavuThemeTokens.rLg,
            borderColor: tokens.isDark
                ? tokens.borderStrong
                : tokens.borderSubtle,
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        FLucideIcons.penLine,
                        size: 15,
                        color: tokens.accentPrimary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          titleLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.uiLabel.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (DejavuLayoutProfile.of(
                        dialogCtx,
                      ).showKeyboardHints) ...<Widget>[
                        const SizedBox(width: 8),
                        const KeyCapBadge('Ctrl+Enter 保存'),
                      ],
                    ],
                  ),
                ),
                Divider(height: 1, color: tokens.borderSubtle),
                Expanded(
                  child: EditorialComposerWorkspace(
                    kind: ComposeDraftKind.editPost,
                    boardId: boardId,
                    boardName: boardName,
                    threadId: threadId,
                    threadTitle: threadTitle,
                    postId: postId,
                    editPage: page,
                    isFirstPostEdit: isFirstPost,
                    initialDraft: initialDraft,
                    compact: false,
                    isMobile: false,
                    allowSplit: true,
                    isFullModal: true,
                    onSubmitted: (res) => closeComposerRoute(dialogCtx, res),
                    onClose: () => Navigator.of(dialogCtx).pop(),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Full-screen compact editorial composer route for phone landscape / short
/// touch viewports: 4-side [SafeArea], single 38px header bar, centered 680px
/// editor measure, and automatic keyboard avoidance.
class _FullscreenCompactComposerPage extends StatelessWidget {
  const _FullscreenCompactComposerPage({
    required this.pageKey,
    required this.title,
    required this.child,
  });

  final Key pageKey;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    return Scaffold(
      key: pageKey,
      backgroundColor: tokens.bgSurface,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        bottom: viewInsetsBottom == 0,
        child: Column(
          children: <Widget>[
            Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: tokens.bgSurface,
                border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
              ),
              child: Row(
                children: <Widget>[
                  InkWell(
                    key: const Key('landscape_composer_cancel_btn'),
                    onTap: () => Navigator.of(context).pop(),
                    borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      child: Text(
                        '取消',
                        style: type.uiLabel.copyWith(
                          fontSize: 12.5,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    FLucideIcons.penLine,
                    size: 13.5,
                    color: tokens.accentPrimary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.uiLabel.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: DejavuThemeTokens.maxReadingWidth,
                  ),
                  child: child,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The reply dock owns the safe area, drag handle and IME height cap.
class MobileReplyDock extends StatelessWidget {
  const MobileReplyDock({
    required this.availableBodyHeight,
    required this.isExpanded,
    required this.isWide,
    required this.onCollapse,
    this.onExpand,
    required this.child,
    super.key,
  });
  final double availableBodyHeight;
  final bool isWide, isExpanded;
  final VoidCallback onCollapse;
  final VoidCallback? onExpand;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final tokens = DejavuThemeTokens.of(context);
    final media = MediaQuery.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final profile = DejavuLayoutProfile.of(context);
    // Mobile & short-viewport touch: perspective quick-reply dock pinned
    // above IME or expanded sheet capped to the exact remaining body height.
    final maxAvail = availableBodyHeight.isFinite
        ? math.max(0.0, availableBodyHeight)
        : media.size.height * 0.90;
    final compactCap = math.min(
      maxAvail,
      math.max(
        profile.isShortViewport ? 100.0 : 220.0,
        availableBodyHeight * (profile.isShortViewport ? 0.92 : 0.62),
      ),
    );
    // The compact column hugs its content. With the IME hidden, leave
    // enough headroom for two proof lines plus the command and action rows.
    final reviewCap = media.viewInsets.bottom == 0
        ? math.max(compactCap, math.min(maxAvail * .84, 460.0))
        : compactCap;
    final targetHeight = isExpanded ? maxAvail : reviewCap;
    return AnimatedContainer(
      key: const Key('mobile_reply_dock'),
      duration: reduce ? Duration.zero : DejavuMotion.standard(context),
      curve: DejavuMotion.standardCurve,
      height: isExpanded ? targetHeight : null,
      constraints: BoxConstraints(maxHeight: targetHeight),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(DejavuThemeTokens.rLg),
        ),
        border: Border(
          top: BorderSide(
            color: tokens.isDark ? tokens.borderStrong : tokens.borderSubtle,
          ),
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: tokens.floatingShadowColor,
            blurRadius: tokens.isDark ? 24 : 18,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        left: !isWide,
        right: !profile.isDesktopPlatform,
        bottom: media.viewInsets.bottom == 0,
        child: Column(
          mainAxisSize: isExpanded ? MainAxisSize.max : MainAxisSize.min,
          children: <Widget>[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragEnd: (details) {
                final v = details.primaryVelocity ?? 0;
                if (v < -250 && !isExpanded) onExpand?.call();
                if (v > 250) onCollapse();
              },
              child: Padding(
                padding: const EdgeInsets.only(top: 7, bottom: 2),
                child: Center(
                  child: Container(
                    width: 34,
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: tokens.borderStrong,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),
            Flexible(
              fit: isExpanded ? FlexFit.tight : FlexFit.loose,
              child: child,
            ),
          ],
        ),
      ),
    );
  }
}

/// Both replies and private messages use this full-size desktop editor.
Future<T?> showReplyEditorDialog<T>({
  required BuildContext context,
  required String title,
  required WidgetBuilder builder,
}) => showDialog<T>(
  context: context,
  barrierColor: Colors.black.withValues(alpha: 0.42),
  builder: (dialogCtx) {
    final tokens = DejavuThemeTokens.of(dialogCtx);
    final type = DejavuTypography.of(dialogCtx);
    final size = MediaQuery.sizeOf(dialogCtx);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 28),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 880,
          maxHeight: (size.height * 0.86).clamp(440, 780),
        ),
        child: DejavuSurface(
          elevated: true,
          borderRadius: DejavuThemeTokens.rLg,
          borderColor: tokens.isDark
              ? tokens.borderStrong
              : tokens.borderSubtle,
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                child: Row(
                  children: <Widget>[
                    Icon(
                      FLucideIcons.penLine,
                      size: 15,
                      color: tokens.accentPrimary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.uiLabel.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const KeyCapBadge('Ctrl+Enter 发送'),
                  ],
                ),
              ),
              Divider(height: 1, color: tokens.borderSubtle),
              Expanded(child: builder(dialogCtx)),
            ],
          ),
        ),
      ),
    );
  },
);
