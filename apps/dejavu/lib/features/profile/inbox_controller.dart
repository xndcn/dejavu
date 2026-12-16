import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:forum_core/forum_core.dart';
import 'package:forum_store/forum_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/providers.dart';

final inboxProvider = ChangeNotifierProvider<InboxState>((ref) {
  final identity = ref.watch(
    currentSessionProvider.select((s) => (s?.siteId, s?.userId)),
  );
  final repo = ref.watch(forumRepositoryProvider);
  return InboxState(
    repo,
    ref.watch(composeDraftStoreProvider),
    identity.$1 == repo.siteId ? identity.$2 : null,
    prefs: ref.watch(appDependenciesProvider).prefs,
  );
});

/// One account per instance. Conversation bodies and reply forms stay in memory.
class InboxState extends ChangeNotifier {
  InboxState(this.repo, this.store, String? user, {this.prefs})
    : owner = user ?? '' {
    final source = repo.adapter;
    if (source is InboxForumAdapter && available) {
      _messages = prefs?.getInt('$account:messageCount') ?? 0;
      replies = prefs?.getInt('$account:replyCount') ?? 0;
      privacy = prefs?.getBool('$account:privacy') ?? false;
      _observe(source.latestInboxHint);
      _subscription = source.inboxHints.listen(_observe);
    }
  }
  final ForumRepository repo;
  final ComposeDraftStore store;
  final String owner;
  final SharedPreferences? prefs;
  bool get available =>
      repo.adapter is InboxForumAdapter && owner.isNotEmpty && owner != '0';
  bool canMessage(String uid) =>
      available && uid != owner && RegExp(r'^[1-9]\d*$').hasMatch(uid);
  String get account => 'pm:${repo.siteId}:$owner';
  String draftKey(String uid) => '$account:$uid';
  late final _scope = 'pm-${identityHashCode(this)}';
  late final _cancel = repo.scheduler.scopeSignal(_scope);
  StreamSubscription<InboxHint>? _subscription;
  bool disposed = false;
  VoidCallback? closeConversation;

  final unread = <String>{};
  int _messages = 0;
  int replies = 0;
  int get messageCount => _messages > unread.length ? _messages : unread.length;
  int get total => messageCount + replies;
  String get description => [
    if (messageCount > 0)
      unread.length == messageCount
          ? '$messageCount 个未读会话'
          : '$messageCount 条消息提醒',
    if (replies > 0) '$replies 条帖子提醒',
  ].join('，');
  String get summary => total == 0
      ? '消息与回复'
      : replies > 0 && messageCount > 0
      ? '消息 $messageCount · 回复 $replies'
      : description;
  void _observe(InboxHint? hint) {
    if (disposed || hint == null || hint.owner != owner) return;
    final before = (messageCount, replies);
    // A menu can reset merely by listing messages. Only the explicit list
    // and a successfully displayed conversation retire the corresponding flag.
    if (hint.messages > 0) _messages = hint.messages;
    if (hint.replies > 0) replies = hint.replies;
    if (before != (messageCount, replies)) touch();
  }

  bool privacy = false;
  void togglePrivacy() {
    privacy = !privacy;
    prefs?.setBool('$account:privacy', privacy).ignore();
    touch();
  }

  bool onlyNew = false;
  void touch() {
    if (disposed) return;
    final settings = prefs;
    if (settings != null && available) {
      // Counts survive a menu reset and restart, without persisting the sender list.
      if (settings.getInt('$account:messageCount') != messageCount) {
        settings.setInt('$account:messageCount', messageCount).ignore();
      }
      if (settings.getInt('$account:replyCount') != replies) {
        settings.setInt('$account:replyCount', replies).ignore();
      }
    }
    notifyListeners();
  }

  final drafts = <String, String>{};
  final names = <String, String>{};
  final order = <String>[];
  final summaries = <String, ConversationSummary>{};
  final notices = <ThreadNotice>[];
  final threads = <String, List<PrivateMessage>>{};
  final _targets = <String, PrivateReplyTarget>{};
  final pending = <String>{};
  final sending = <String>{};
  final loading = <Object>{};
  final failed = <Object>{};
  final more = <Object>{};
  final _pages = <Object, int>{};
  final _readSinceList = <String>{};

  Future<void> load(bool pm, {bool next = false, bool refresh = false}) async {
    if (!available || disposed || !loading.add(pm)) return;
    final page = next ? (_pages[pm] ?? 0) + 1 : 1;
    failed.remove(pm);
    if (pm) _readSinceList.clear();
    if (pm && !next) unawaited(_restoreDraftList());
    touch();
    try {
      if (pm) {
        final response = await repo.loadConversations(
          owner,
          page: page,
          refresh: refresh,
          cancellation: _cancel,
        );
        if (disposed) return;
        if (!next) {
          order.clear();
          summaries.clear();
          unread.clear();
        }
        for (final item in response.items) {
          final uid = item.uid;
          names[uid] = item.name;
          summaries[uid] = item;
          if (!order.contains(uid)) order.add(uid);
          if (item.unread && !_readSinceList.contains(uid)) unread.add(uid);
        }
        if (!response.hasMore) _messages = 0;
        _page(pm, page, response.hasMore);
        for (final uid in {...threads.keys, ...drafts.keys}) {
          if (!order.contains(uid) &&
              (threads[uid]?.isNotEmpty == true ||
                  drafts[uid]?.trim().isNotEmpty == true)) {
            order.add(uid);
          }
        }
      } else {
        final response = await repo.loadThreadNotices(
          owner,
          page: page,
          refresh: refresh,
          cancellation: _cancel,
        );
        if (disposed) return;
        if (!next) notices.clear();
        notices.addAll(response.items.where((item) => !notices.contains(item)));
        replies = 0;
        _page(pm, page, response.hasMore);
      }
    } catch (_) {
      failed.add(pm);
    } finally {
      loading.remove(pm);
      touch();
    }
  }

  void _page(Object key, int page, bool hasMore) {
    _pages[key] = page;
    if (hasMore) {
      more.add(key);
    } else {
      more.remove(key);
    }
  }

  bool ready(String uid) => _targets.containsKey(uid) && !failed.contains(uid);
  // A user can close and reopen the sheet while the first history GET is
  // still marking mail read on the server. Both views await the same result.
  final _opening = <String, Future<void>>{};
  Future<void> open(
    String uid,
    String name, {
    bool next = false,
    bool refresh = false,
  }) => _opening.putIfAbsent(
    uid,
    () =>
        _loadHistory(uid, name, next: next, refresh: refresh).whenComplete(() {
          _opening.remove(uid);
        }),
  );

  Future<void> _loadHistory(
    String uid,
    String name, {
    required bool next,
    required bool refresh,
  }) async {
    if (disposed ||
        !canMessage(uid) ||
        sending.contains(uid) ||
        !loading.add(uid)) {
      return;
    }
    names[uid] = name;
    final page = next ? (_pages[uid] ?? 0) + 1 : 1;
    failed.remove(uid);
    touch();
    try {
      final result = await repo.loadConversation(
        owner,
        uid,
        page: page,
        refresh: refresh,
        cancellation: _cancel,
      );
      if (disposed) return;
      if (result.target.owner != owner || result.target.uid != uid) {
        throw const ParseException('收件人不符');
      }
      if (!next) _targets[uid] = result.target;
      // The first history response can lag behind an accepted send.
      _merge(uid, result.messages);
      _page(uid, page, result.hasMore);
    } catch (_) {
      failed.add(uid);
    } finally {
      loading.remove(uid);
      touch();
    }
  }

  void _merge(String uid, List<PrivateMessage> messages) {
    final byId = {
      for (final item in [...?threads[uid], ...messages]) item.id: item,
    };
    threads[uid] = byId.values.toList()
      ..sort((a, b) => int.parse(a.id).compareTo(int.parse(b.id)));
    if (byId.isNotEmpty && !order.contains(uid)) order.insert(0, uid);
  }

  void displayed(String uid) {
    if (!ready(uid) || disposed) return;
    final firstRead = _readSinceList.add(uid);
    if (unread.remove(uid) ||
        (firstRead &&
            !summaries.containsKey(uid) &&
            threads[uid]!.any((m) => m.unread))) {
      if (_messages > 0) _messages--;
      touch();
    }
  }

  ComposeDraft draft(String uid, String text) {
    final now = DateTime.now().toUtc();
    return ComposeDraft(
      id: draftKey(uid),
      siteId: account,
      kind: ComposeDraftKind.reply,
      boardId: 'private',
      boardName: names[uid] ?? '',
      markdownBody: text,
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<void> _restoreDraftList() async {
    try {
      final saved = await store.searchDrafts(account, '', boardId: 'private');
      if (disposed) return;
      for (final item in saved) {
        final uid = item.id.split(':').last;
        if (!canMessage(uid) ||
            drafts.containsKey(uid) ||
            item.boardName.isEmpty) {
          continue;
        }
        names.putIfAbsent(uid, () => item.boardName);
        drafts[uid] = item.markdownBody;
        if (!order.contains(uid)) order.add(uid);
      }
      if (saved.isNotEmpty) touch();
    } catch (_) {
      // Failure to enumerate local drafts must not suppress incoming messages.
    }
  }

  Future<void> restore(String uid) async {
    if (drafts.containsKey(uid) || disposed) return;
    final saved = await store.getDraft(draftKey(uid));
    if (saved != null && !disposed) {
      drafts.putIfAbsent(uid, () => saved.markdownBody);
    }
  }

  final draftErrors = <String>{};
  final _debounce = <String, Timer>{};
  void changeDraft(String uid, String text) {
    if (disposed) return;
    drafts[uid] = text;
    if (text.trim().isNotEmpty && !order.contains(uid)) order.insert(0, uid);
    if (text.trim().isEmpty &&
        !summaries.containsKey(uid) &&
        threads[uid]?.isNotEmpty != true) {
      order.remove(uid);
    }
    _debounce.remove(uid)?.cancel();
    _debounce[uid] = Timer(const Duration(milliseconds: 350), () => flush(uid));
    touch();
  }

  void flush(String uid) {
    if (!_debounce.containsKey(uid)) return;
    _debounce.remove(uid)?.cancel();
    final text = drafts[uid] ?? '';
    unawaited(_save(uid, text));
  }

  Future<void> _save(String uid, String text) async {
    try {
      if (text.trim().isEmpty) {
        await store.deleteDraft(draftKey(uid));
      } else {
        await store.upsertDraft(draft(uid, text));
      }
      if (draftErrors.remove(uid)) touch();
    } catch (_) {
      draftErrors.add(uid);
      touch();
    }
  }

  Future<bool> send(String uid, String text) async {
    final target = _targets[uid];
    if (disposed ||
        target == null ||
        !ready(uid) ||
        pending.contains(uid) ||
        text.trim().isEmpty ||
        loading.contains(uid) ||
        !sending.add(uid)) {
      return false;
    }
    flush(uid);
    touch();
    try {
      final receipt = await repo.sendPrivateMessage(
        target,
        text,
        cancellation: _cancel,
      );
      if (disposed) return false;
      _merge(uid, [receipt]);
      order.remove(uid);
      order.insert(0, uid);
      drafts[uid] = '';
      try {
        await store.deleteDraft(draftKey(uid));
      } catch (_) {
        // The server has confirmed delivery. Never mark a local disk
        // failure as an uncertain network write.
        draftErrors.add(uid);
      }
      return true;
    } on FormatException {
      rethrow;
    } catch (_) {
      pending.add(uid);
      return false;
    } finally {
      sending.remove(uid);
      touch();
    }
  }

  @override
  void dispose() {
    disposed = true;
    for (final uid in _debounce.keys.toList()) {
      flush(uid);
    }
    unawaited(_subscription?.cancel());
    repo.scheduler.cancelScope(_scope);
    super.dispose();
  }
}
