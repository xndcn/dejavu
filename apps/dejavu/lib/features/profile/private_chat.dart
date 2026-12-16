import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:material_ui/material_ui.dart';

import '../compose/editorial_composer.dart';
import '../compose/private_media.dart';
import 'inbox_controller.dart';

class PrivateChat extends ConsumerStatefulWidget {
  const PrivateChat({
    super.key,
    required this.uid,
    required this.name,
    required this.refreshRevision,
  });
  final String uid, name;
  final int refreshRevision;
  @override
  ConsumerState<PrivateChat> createState() => _Chat();
}

class _Chat extends ConsumerState<PrivateChat> {
  late final TextEditingController input;
  final focus = FocusNode();
  final scroll = ScrollController();
  late final InboxState box;
  String get uid => widget.uid;
  int? divider;

  bool get sending => box.sending.contains(uid);
  bool restored = false;
  String? error;
  late final AppLifecycleListener lifecycle;
  Future<void> load({bool refresh = false, bool next = false}) async {
    if (!mounted || box.disposed) return;
    await box.open(uid, widget.name, refresh: refresh, next: next);
    if (!mounted || !box.ready(uid)) return;
    final messages = box.threads[uid]!;
    final first = messages.indexWhere((item) => item.unread);
    setState(() {
      divider = first >= 0 ? first : null;
      error = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.of(context)?.isCurrent != false) {
        box.displayed(uid);
      }
    });
  }

  Future<void> restore() async {
    try {
      await box.restore(uid);
    } catch (_) {
      if (mounted) error = '读取草稿失败';
    }
    if (!mounted) return;
    setState(() {
      input.text = box.drafts[uid] ?? '';
      restored = true;
    });
  }

  bool end = true;
  bool get pending => box.pending.contains(uid);
  @override
  void initState() {
    super.initState();
    box = ref.read(inboxProvider);
    input = TextEditingController(text: box.drafts[uid] ?? '');
    lifecycle = AppLifecycleListener(
      onPause: () => box.flush(uid),
      onHide: () => box.flush(uid),
    );
    unawaited(restore());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(load());
    });
    scroll.addListener(() {
      final near = scroll.position.pixels < 110;
      if (near != end) setState(() => end = near);
    });
  }

  @override
  void didUpdateWidget(PrivateChat oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshRevision != oldWidget.refreshRevision) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(load(refresh: true));
      });
    }
  }

  @override
  void dispose() {
    lifecycle.dispose();
    box.flush(uid);
    scroll.dispose();
    input.dispose();
    focus.dispose();
    super.dispose();
  }

  void bottom() {
    if (scroll.hasClients) {
      if (MediaQuery.disableAnimationsOf(context)) {
        scroll.jumpTo(0);
      } else {
        unawaited(
          scroll.animateTo(
            0,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          ),
        );
      }
    }
  }

  Future<void> send() async {
    if (!restored || sending || pending || !input.value.composing.isCollapsed) {
      return;
    }
    try {
      final success = await box.send(uid, input.text);
      if (!mounted || !success) return;
      input.clear();
      setState(() {
        divider = null;
        error = null;
      });
      bottom();
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    }
  }

  bool _openingEditor = false;
  Future<void> expandComposer() async {
    if (sending || pending || _openingEditor) return;
    _openingEditor = true;
    // Use the stored timestamp only for a real draft. The input remains
    // authoritative if the last write is still pending or storage failed.
    box.flush(uid);
    ComposeDraft? saved;
    try {
      saved = await box.store.getDraft(box.draftKey(uid));
    } catch (_) {
      if (mounted) setState(() => error = '读取草稿失败，已保留输入内容');
    } finally {
      _openingEditor = false;
    }
    if (!mounted || box.disposed || sending || pending) return;
    final captured = input.value.copyWith(composing: TextRange.empty);
    focus.unfocus();
    final compact = MediaQuery.sizeOf(context).width < 760;
    final draft = saved ?? box.draft(uid, '');
    var latest = captured;
    Widget page(BuildContext ctx) {
      void close() => Navigator.of(ctx).pop(false);
      final editor = EditorialComposerWorkspace(
        kind: ComposeDraftKind.reply,
        boardId: 'private',
        boardName: '私信',
        initialDraft: draft,
        isMobile: compact,
        allowSplit: !compact,
        isExpanded: compact,
        isFullModal: !compact,
        onToggleExpand: compact ? close : null,
        autofocus: true,
        onClose: close,
        privateTarget: (
          name: widget.name,
          initial: captured,
          offline: !box.ready(uid),
          changed: (value) {
            latest = value.copyWith(composing: TextRange.empty);
          },
          submit: () => Navigator.of(ctx).pop(true),
        ),
      );
      if (!compact) return editor;
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: LayoutBuilder(
          builder: (_, bounds) => MobileReplyDock(
            availableBodyHeight: bounds.maxHeight,
            isWide: false,
            isExpanded: true,
            onCollapse: close,
            child: editor,
          ),
        ),
      );
    }

    final submit = compact
        ? await showModalBottomSheet<bool>(
            context: context,
            useRootNavigator: true,
            useSafeArea: true,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            elevation: 0,
            enableDrag: false,
            builder: page,
          )
        : await showReplyEditorDialog<bool>(
            context: context,
            title: '私信 · ${widget.name}',
            builder: page,
          );
    if (!mounted || box.disposed) return;
    input.value = latest;
    if (latest.text != captured.text) box.changeDraft(uid, latest.text);
    if (submit == true) await send();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(inboxProvider);
    final t = DejavuTypography.of(context);
    final c = DejavuThemeTokens.of(context);
    final messages = box.threads[uid] ?? <PrivateMessage>[];
    final loading = box.loading.contains(uid);
    final offline = !box.ready(uid);
    final failed = box.failed.contains(uid);
    Widget date(String text, {bool hot = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(child: Divider(color: c.borderSubtle)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              text,
              style: t.uiLabel.copyWith(
                fontSize: 11,
                color: hot ? c.accentPrimary : c.inkMuted,
              ),
            ),
          ),
          Expanded(child: Divider(color: c.borderSubtle)),
        ],
      ),
    );
    Widget bubble(int index) {
      final msg = messages[index];
      final mine = msg.mine;
      final time = msg.time.split(' ').last;
      final same = index > 0 && messages[index - 1].mine == mine;
      return Column(
        crossAxisAlignment: mine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          if (msg.time.contains(' ') &&
              (index == 0 ||
                  messages[index - 1].time.split(' ').first !=
                      msg.time.split(' ').first))
            date(msg.time.split(' ').first),
          if (index == divider && index > 0) date('以下是新消息', hot: true),
          Padding(
            padding: EdgeInsets.only(top: same ? 3 : 7),
            child: FractionallySizedBox(
              widthFactor: .86,
              alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
              child: Align(
                alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: mine
                        ? Color.alphaBlend(
                            c.accentPrimary.withValues(
                              alpha: c.isDark ? 0.115 : 0.065,
                            ),
                            c.bgSurface,
                          )
                        : c.bgSurface,
                    border: Border.all(
                      color: mine
                          ? Color.lerp(c.borderSubtle, c.accentPrimary, .32)!
                          : c.borderSubtle,
                    ),
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(mine ? 12 : 3),
                      topRight: Radius.circular(mine ? 3 : 12),
                      bottomLeft: const Radius.circular(12),
                      bottomRight: const Radius.circular(12),
                    ),
                  ),
                  child: SelectionArea(
                    child: PrivateContent(
                      key: ValueKey(msg.id),
                      content: msg.content,
                      id: '$uid-${msg.id}',
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 4, 2, 6),
            child: Text(
              mine ? '我 · $time' : time,
              style: t.metaMono.copyWith(fontSize: 10.5, color: c.inkMuted),
            ),
          ),
        ],
      );
    }

    final editor = TextField(
      key: const Key('privateDraft'),
      controller: input,
      focusNode: focus,
      readOnly: !restored || pending || sending,
      minLines: 1,
      maxLines: 4,
      textAlignVertical: TextAlignVertical.center,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      onChanged: (text) => box.changeDraft(uid, text),
      style: t.readingBody.copyWith(fontSize: 15, height: 1.55),
      decoration: InputDecoration(
        filled: true,
        fillColor: c.bgCanvas,
        isDense: true,
        hintText: '写给 ${widget.name}…',
        hintStyle: t.uiLabel.copyWith(color: c.inkMuted, fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(
          vertical: 12,
          horizontal: 12,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(7),
          borderSide: BorderSide(color: c.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(7),
          borderSide: BorderSide(color: c.accentPrimary),
        ),
      ),
    );
    final sendButton = ValueListenableBuilder<TextEditingValue>(
      valueListenable: input,
      builder: (ctx, v, _) {
        final enabled =
            restored &&
            !loading &&
            !sending &&
            !offline &&
            !pending &&
            v.text.trim().isNotEmpty &&
            v.composing.isCollapsed;
        return Tooltip(
          message: '发送私信 · Ctrl + Enter',
          child: Material(
            color: enabled ? c.accentPrimary : c.bgSubtle,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              key: const Key('sendPrivate'),
              borderRadius: BorderRadius.circular(8),
              onTap: enabled ? send : null,
              child: SizedBox.square(
                dimension: 44,
                child: Icon(
                  sending ? FLucideIcons.ellipsis : FLucideIcons.sendHorizontal,
                  size: 18,
                  color: enabled ? c.inkOnAccent : c.inkMuted,
                ),
              ),
            ),
          ),
        );
      },
    );
    final toggleButton = IconButton(
      tooltip: '展开编辑器',
      onPressed: !restored || pending || sending ? null : expandComposer,
      icon: Icon(FLucideIcons.expand, size: 16, color: c.inkSecondary),
    );
    final body = Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              if (messages.isEmpty && loading)
                const Center(child: CircularProgressIndicator())
              else if (messages.isEmpty && failed)
                const Center(child: Text('暂时无法读取会话'))
              else if (messages.isEmpty)
                const Center(
                  child: SingleChildScrollView(
                    child: EditorialEmptyState(
                      title: '写下第一封私信',
                      subtitle: '消息仅发送给当前联系人。',
                      icon: FLucideIcons.mail,
                    ),
                  ),
                )
              else
                Positioned.fill(
                  child: ListView.builder(
                    controller: scroll,
                    reverse: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    itemCount:
                        messages.length + (box.more.contains(uid) ? 1 : 0),
                    itemBuilder: (_, i) => i == messages.length
                        ? TextButton(
                            onPressed: loading ? null : () => load(next: true),
                            child: const Text('加载更多'),
                          )
                        : bubble(messages.length - i - 1),
                  ),
                ),
              if (!end)
                Positioned(
                  right: 14,
                  bottom: 12,
                  child: EditorialButton(
                    label: '回到最新',
                    icon: FLucideIcons.arrowDown,
                    compact: true,
                    onPressed: bottom,
                  ),
                ),
            ],
          ),
        ),
        if (box.draftErrors.contains(uid))
          const EditorialStatusBanner(
            message: '本机草稿未能更新，请检查存储空间。',
            tone: EditorialBannerTone.warn,
          ),
        if (loading) const LinearProgressIndicator(minHeight: 2),
        if (pending || failed || error != null)
          Container(
            color: c.bgSubtle,
            padding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    error ?? (failed ? '更新失败，草稿保留在本机' : '发送结果未知，请刷新核对，避免重复发送'),
                    style: t.uiLabel.copyWith(
                      color: c.semanticWarning,
                      fontSize: 12,
                    ),
                  ),
                ),
                EditorialButton(
                  label: error != null
                      ? '知道了'
                      : pending
                      ? '核对记录'
                      : '重试',
                  compact: true,
                  onPressed: loading
                      ? null
                      : () async {
                          if (error != null) {
                            setState(() => error = null);
                            return;
                          }
                          await load(refresh: true);
                          if (mounted && box.ready(uid) && pending) {
                            box.pending.remove(uid);
                            setState(() => error = '请对照记录。若已送达，清空草稿即可。');
                            box.touch();
                          }
                        },
                ),
              ],
            ),
          ),
        Container(
          decoration: BoxDecoration(
            color: c.bgSurface,
            border: Border(top: BorderSide(color: c.borderSubtle)),
          ),
          padding: const EdgeInsets.fromLTRB(3, 10, 12, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              toggleButton,
              Expanded(child: editor),
              const SizedBox(width: 8),
              sendButton,
            ],
          ),
        ),
      ],
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): send,
        const SingleActivator(LogicalKeyboardKey.escape): focus.unfocus,
      },
      child: Align(
        alignment: Alignment.center,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: body,
        ),
      ),
    );
  }
}
