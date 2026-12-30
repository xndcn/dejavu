import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import '../ai_studio/ai_studio_ui_bridge.dart';
import '../ai_studio/streaming_markdown.dart';
import 'composer_ai_proof.dart';
import 'composer_ai_controls.dart';

enum _Command { proofread, titles, custom }

class ComposerAiDrawer extends StatefulWidget {
  const ComposerAiDrawer({
    required this.input,
    required this.proof,
    required this.clean,
    required this.onProof,
    required this.effort,
    required this.onEffort,
    required this.body,
    required this.showTitles,
    required this.onClose,
    required this.onAccept,
    required this.onTitle,
    required this.onResult,
    required this.offline,
    required this.desktop,
    required this.request,
    this.instructionHint,
    super.key,
  });
  final ComposerAiInput Function() input;
  final ComposerProof? proof;
  final bool clean;
  final void Function(ComposerProof?, {bool clean}) onProof;
  final LlmReasoningEffort effort;
  final ValueChanged<LlmReasoningEffort> onEffort;
  final TextEditingController body;
  final bool showTitles, offline, desktop;
  final EditorialRequest? Function() request;
  final String? instructionHint;
  final VoidCallback onClose, onResult;
  final bool Function(ComposerRevision revision, bool append) onAccept;
  final ValueChanged<String> onTitle;

  @override
  State<ComposerAiDrawer> createState() => ComposerAiDrawerState();
}

class ComposerAiDrawerState extends State<ComposerAiDrawer> {
  final _instruction = TextEditingController();
  final _focus = FocusNode();
  final _stream = AiTextBuffer();
  LlmCancelToken? _token;
  AiStageProgress? _stage;
  _Command? _command;
  String _lastInstruction = '';
  String? _error;
  bool _noChanges = false;
  List<ComposerTitle> _titles = const [];
  ComposerAiInput? _snapshot;

  @override
  void initState() {
    super.initState();
    if (widget.desktop) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  void cancel() {
    _token?.cancel();
    _token = null;
    _stream.clear();
  }

  @override
  void dispose() {
    cancel();
    _stream.dispose();
    _focus.dispose();
    _instruction.dispose();
    super.dispose();
  }

  void _stop() {
    cancel();
    setState(() {
      _stage = null;
      _snapshot = null;
    });
  }

  Future<void> _run(_Command command, {String instruction = ''}) async {
    if (_token != null) return;
    final input = widget.input();
    final token = LlmCancelToken();
    widget.onProof(null);
    _stream.clear();
    setState(() {
      _snapshot = input;
      _token = token;
      _command = command;
      _lastInstruction = instruction;
      _noChanges = false;
      _titles = const [];
      _error = null;
    });
    if (widget.desktop) {
      _focus.requestFocus();
    } else {
      _focus.unfocus();
    }
    void progress(AiStageProgress stage) {
      if (mounted && !token.isCancelled) setState(() => _stage = stage);
    }

    try {
      if (widget.offline) throw const LlmNetworkException('当前离线，联网后可使用书写坞 AI');
      final request = widget.request();
      if (request == null) {
        throw const LlmAuthException(composerAiNotConfigured);
      }
      final service = ComposerAiService(
        request: request,
        effort: widget.effort,
      );
      if (command == _Command.titles) {
        final titles = await service.suggestTitles(
          input,
          cancelToken: token,
          onProgress: progress,
        );
        token.check();
        _titles = titles;
      } else {
        final revision = command == _Command.proofread
            ? await service.proofread(
                input,
                cancelToken: token,
                onDelta: _stream.append,
                onProgress: progress,
              )
            : await service.runCustomInstruction(
                input,
                instruction: instruction,
                cancelToken: token,
                onDelta: _stream.append,
                onProgress: progress,
              );
        token.check();
        if (command == _Command.proofread &&
            !revision.noChanges &&
            _structure(input.body) != _structure(revision.replacement)) {
          throw const LlmOtherException('校样改变了 Markdown 结构，已保留原文');
        }
        if (widget.body.text != input.body) {
          throw const LlmOtherException('草稿已变化，请重新校对');
        }
        _noChanges = revision.noChanges;
        if (!_noChanges) widget.onProof(ComposerProof(revision));
      }
    } catch (e) {
      if (!token.isCancelled) _error = composerAiError(e);
    } finally {
      if (mounted && _token == token) {
        setState(() {
          _stage = null;
          _token = null;
        });
        widget.onResult();
      }
    }
  }

  void _preview(bool clean) {
    widget.onProof(widget.proof, clean: clean);
    // A desktop pointer click outside the TextField releases its focus.
    // Return Enter to the command after switching the proof view.
    if (widget.desktop) _focus.requestFocus();
  }

  void _chooseTitle(String title) {
    final current = widget.input();
    final snapshot = _snapshot;
    if (snapshot == null ||
        !widget.showTitles ||
        snapshot.body != current.body ||
        snapshot.threadTitle != current.threadTitle ||
        snapshot.typeName != current.typeName) {
      setState(() => _error = '草稿已变化，请根据当前内容重新拟标题');
      return;
    }
    widget.onTitle(title);
  }

  void _accept([bool append = false]) {
    final revision = widget.proof?.revision;
    if (revision == null || revision.noChanges) return;
    if (_command == _Command.custom) {
      final current = widget.input();
      if (revision.input.replyExcerpt != current.replyExcerpt ||
          revision.input.threadTitle != current.threadTitle ||
          revision.input.typeName != current.typeName) {
        widget.onProof(null);
        setState(() => _error = '发帖或回复语境已变化，请重试');
        return;
      }
    }
    if (!widget.onAccept(revision, append)) {
      widget.onProof(null);
      setState(() => _error = '草稿或附件引用已变化，请重新校对');
    }
  }

  void _retry() => _run(_command!, instruction: _lastInstruction);

  void _submitInstruction(String value) {
    if (_token != null) return;
    if (value.trim().isNotEmpty) {
      _run(_Command.custom, instruction: value.trim());
    } else if (_command == _Command.proofread) {
      _accept();
    }
  }

  void _discard() {
    widget.onProof(null);
    setState(() {
      _snapshot = null;
      _noChanges = false;
      _titles = const [];
      _error = null;
      _command = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final busy = _token != null;
    return Container(
      key: const Key('composer_ai_drawer'),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.borderSubtle)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: ValueListenableBuilder(
              valueListenable: widget.body,
              builder: (context, value, _) {
                final input = _snapshot ?? widget.input();
                final stale = _snapshot != null && input.body != value.text;
                final error = _error ?? (!busy && stale ? '草稿已变化，请重新校对' : null);
                final proof = error == null ? widget.proof : null;
                final selection =
                    input.hasSelection && _command != _Command.titles;
                final scope = selection
                    ? '局部选区 · ${input.text.runes.length} 字'
                    : proof != null
                    ? '${proof.changeCount} 处修改'
                    : _titles.isNotEmpty
                    ? '标题候选'
                    : '书写助手';
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _reviewBar(scope, proof != null, busy),
                    if (error != null || _noChanges || _titles.isNotEmpty)
                      Flexible(
                        child: SingleChildScrollView(
                          primary: false,
                          child: error != null
                              ? EditorialStatusBanner(
                                  message: error,
                                  tone: EditorialBannerTone.warn,
                                  wrapActionOnNarrow: true,
                                  actionLabel: '重试',
                                  onAction: _retry,
                                )
                              : _noChanges
                              ? Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      _command == _Command.proofread
                                          ? '✓ 通读完毕，未发现明显错别字或语病（完整保留原有表达与语气）'
                                          : '✓ 内容与原文一致',
                                      style: type.uiLabel.copyWith(
                                        color: t.semanticPositive,
                                      ),
                                    ),
                                    ComposerAiAction(
                                      '好的 (Esc)',
                                      widget.onClose,
                                      quiet: true,
                                    ),
                                  ],
                                )
                              : Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (final title in _titles)
                                      _titleChoice(title),
                                  ],
                                ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          _commandDock(busy),
          if (busy)
            const SizedBox(
              height: 2,
              child: EditorialAiHairline(
                phase: EditorialAiProgressPhase.streaming,
              ),
            ),
        ],
      ),
    );
  }

  Widget _reviewBar(String scope, bool reviewing, bool busy) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final proofread = _command == _Command.proofread;
    final actions = Wrap(
      spacing: 4,
      alignment: WrapAlignment.end,
      children: [
        ComposerAiAction('放弃', _discard, quiet: true),
        if (!proofread)
          ComposerAiAction('插在末尾', () => _accept(true), quiet: true),
        ComposerAiAction(
          proofread ? '采纳纠错' : '采纳替换',
          _accept,
          icon: FLucideIcons.check,
          active: true,
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        final stacked =
            box.maxWidth <
            MediaQuery.textScalerOf(context).scale(proofread ? 396 : 482);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Row(
              children: [
                if (reviewing) ...[
                  for (final clean in [false, true])
                    ComposerAiAction(
                      clean ? '净稿' : '校样',
                      () => _preview(clean),
                      quiet: true,
                      underline: true,
                      active: widget.clean == clean,
                    ),
                  const SizedBox(width: 9),
                ],
                if (busy && _stage != null)
                  Expanded(
                    child: ValueListenableBuilder(
                      valueListenable: _stream,
                      // Only show the count until the response and Markdown
                      // have passed validation. A partial envelope is not prose.
                      builder: (_, text, stage) => Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          stage!,
                          if (text.isNotEmpty)
                            Text(
                              '已收到 ${text.runes.length} 字',
                              style: type.metaMono.copyWith(
                                fontSize: 11,
                                color: t.inkMuted,
                              ),
                            ),
                        ],
                      ),
                      child: ComposerAiStage(_stage!),
                    ),
                  )
                else
                  Expanded(
                    child: Text(
                      scope,
                      style: type.uiLabel.copyWith(
                        color: reviewing ? t.inkMuted : t.inkSecondary,
                        fontWeight: FontWeight.w500,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                if (busy)
                  Text(
                    widget.effort.shortLabel,
                    style: type.metaMono.copyWith(
                      color: t.accentAi,
                      fontSize: 11,
                    ),
                  ),
                if (reviewing || _titles.isNotEmpty && _error == null)
                  ComposerAiAction(
                    proofread ? '重查' : '重试',
                    _retry,
                    icon: FLucideIcons.rotateCw,
                    iconOnly: true,
                    quiet: true,
                  ),
                if (reviewing && !stacked) actions,
                ComposerAiAction(
                  '关闭校样',
                  widget.onClose,
                  icon: FLucideIcons.x,
                  iconOnly: true,
                  quiet: true,
                ),
              ],
            ),
            if (reviewing && stacked) actions,
          ],
        );
      },
    );
  }

  Widget _commandDock(bool busy) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([_focus, _instruction]),
      builder: (context, _) {
        final ready = _instruction.text.trim().isNotEmpty;
        return AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : DejavuMotion.micro(context),
          curve: DejavuMotion.microCurve,
          decoration: BoxDecoration(
            color: t.bgCanvas,
            borderRadius: BorderRadius.circular(DejavuThemeTokens.rMd),
            border: Border.all(
              color: _focus.hasFocus
                  ? t.accentAi
                  : ready
                  ? t.borderStrong
                  : t.borderSubtle,
              width: _focus.hasFocus ? 1.25 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Focus(
                onKeyEvent: (node, event) {
                  if (event is KeyDownEvent &&
                      (event.logicalKey == LogicalKeyboardKey.enter ||
                          event.logicalKey == LogicalKeyboardKey.numpadEnter) &&
                      !_instruction.value.composing.isValid &&
                      !HardwareKeyboard.instance.isShiftPressed &&
                      !HardwareKeyboard.instance.isControlPressed &&
                      !HardwareKeyboard.instance.isMetaPressed) {
                    _submitInstruction(_instruction.text);
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: TextField(
                  selectionControls: composerSelectionControls(),
                  key: const Key('composer_ai_instruction'),
                  controller: _instruction,
                  focusNode: _focus,
                  readOnly: busy,
                  minLines: 1,
                  maxLines: 4,
                  keyboardType: TextInputType.multiline,
                  textInputAction: widget.desktop
                      ? TextInputAction.newline
                      : TextInputAction.send,
                  onSubmitted: _submitInstruction,
                  cursorColor: t.accentAi,
                  style: type.uiLabel.copyWith(
                    fontSize: 13.5,
                    height: 1.45,
                    color: t.inkPrimary,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: false,
                    hintText: widget.instructionHint ?? '自由指令，例如「翻译成英文」',
                    hintMaxLines: 1,
                    hintStyle: type.uiLabel.copyWith(
                      fontSize: 12.5,
                      color: t.inkMuted,
                      overflow: TextOverflow.ellipsis,
                    ),
                    contentPadding: const EdgeInsets.fromLTRB(12, 10, 12, 9),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
              ),
              Divider(height: 1, color: t.borderSubtle),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final icons =
                        box.maxWidth >=
                        MediaQuery.textScalerOf(context).scale(285);
                    return Row(
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 2,
                            children: [
                              ComposerAiAction(
                                '纠错',
                                busy ? null : () => _run(_Command.proofread),
                                icon: icons ? FLucideIcons.spellCheck : null,
                                quiet: true,
                              ),
                              if (widget.showTitles)
                                ComposerAiAction(
                                  '帮拟标题',
                                  busy ? null : () => _run(_Command.titles),
                                  icon: icons ? FLucideIcons.type : null,
                                  quiet: true,
                                ),
                            ],
                          ),
                        ),
                        AiEffortSplitSendButton(
                          selected: widget.effort,
                          isLocalOverride:
                              widget.effort != LlmReasoningEffort.none,
                          onEffortChanged: widget.onEffort,
                          canSend: ready,
                          generating: busy,
                          effortKey: const Key('composer_ai_effort'),
                          sendKey: const Key('composer_ai_send'),
                          stopKey: const Key('composer_ai_stop'),
                          onSend: () => _submitInstruction(_instruction.text),
                          onStop: _stop,
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _titleChoice(ComposerTitle title) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return InkWell(
      onTap: () => _chooseTitle(title.title),
      child: Container(
        constraints: const BoxConstraints(minHeight: 34),
        padding: const EdgeInsets.symmetric(vertical: 2.5),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: t.borderSubtle)),
        ),
        child: Row(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 68),
              child: Text(
                title.style,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.uiLabel.copyWith(fontSize: 11, color: t.accentAi),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title.title,
                style: type.uiLabel.copyWith(
                  color: t.inkPrimary,
                  fontSize: 12.5,
                  height: 1.22,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${title.title.runes.length}/80',
              style: type.metaMono.copyWith(fontSize: 11, color: t.inkMuted),
            ),
          ],
        ),
      ),
    );
  }
}

// The raw guard in ai_core protects literal markup. Compare parsed elements
// too, since a single whitespace change can turn a code block into prose.
String _structure(String text) {
  final document = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  );
  final out = StringBuffer();
  void visit(md.Node node) {
    if (node is! md.Element) return;
    final tag = node.tag;
    out.write('<$tag>');
    if (const {'a', 'img', 'code', 'pre'}.contains(tag)) {
      out
        ..write(node.attributes)
        ..write(node.textContent);
    } else {
      node.children?.forEach(visit);
    }
    out.write('</$tag>');
  }

  document.parseLines(text.replaceAll('\r\n', '\n').split('\n')).forEach(visit);
  return out.toString();
}
