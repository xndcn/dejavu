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

class NoticeHistoryCursor {
  NoticeHistoryCursor(this.threadId, this.filter);
  final String threadId;
  NoticeFilter filter;
  int page = 1;
  bool oldestFirst = false;
  String query = '';
  String? anchorKey;
  double offset = 0;
}

/// One account per instance. Conversation bodies and reply forms stay in memory.
class InboxState extends ChangeNotifier {
  InboxState(this.repo, this.store, String? user, {this.prefs})
    : owner = user ?? '' {
    final source = repo.adapter;
    if (source is InboxForumAdapter && available) {
      _messages = prefs?.getInt('$account:messageCount') ?? 0;
      _replyHint = prefs?.getInt('$account:replyCount') ?? 0;
      _localReplies = prefs?.getInt('$account:localReplies') ?? 0;
      _systemHint = prefs?.getInt('$account:systemCount') ?? 0;
      _localSystems = prefs?.getInt('$account:localSystems') ?? 0;
      _systemSynced = prefs?.getBool('$account:systemSynced') ?? false;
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
  int _replyHint = 0;
  int _localReplies = 0;
  int get replies => _replyHint > _localReplies ? _replyHint : _localReplies;
  int get _chats => _messages > unread.length ? _messages : unread.length;
  int get messageCount => _chats + systems;
  int get total => messageCount + replies;
  String get description => [
    if (_chats > 0) unread.length == _chats ? '$_chats 个未读会话' : '$_chats 条消息提醒',
    if (systems > 0) '$systems 条系统消息',
    if (replies > 0) '$replies 条帖子提醒',
  ].join('，');
  String get summary => total == 0
      ? '消息与回复'
      : replies > 0 && messageCount > 0
      ? '消息 $messageCount · 回复 $replies'
      : _chats > 0 && systems > 0
      ? '私信 $_chats · 系统 $systems'
      : description;
  void _observe(InboxHint? hint) {
    if (disposed || hint == null || hint.owner != owner) return;
    final before = (messageCount, _replyHint, _systemHint);
    // A menu can reset merely by listing messages. Only the explicit list
    // and a successfully displayed conversation retire the corresponding flag.
    if (hint.messages > 0) _messages = hint.messages;
    if (hint.replies > 0) _replyHint = hint.replies;
    if (hint.systems > 0) _systemHint = hint.systems;
    if (before != (messageCount, _replyHint, _systemHint)) touch();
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
      if (settings.getInt('$account:messageCount') != _chats) {
        settings.setInt('$account:messageCount', _chats).ignore();
      }
      if (settings.getInt('$account:systemCount') != _systemHint) {
        settings.setInt('$account:systemCount', _systemHint).ignore();
      }
      if (settings.getInt('$account:localSystems') != _localSystems) {
        settings.setInt('$account:localSystems', _localSystems).ignore();
      }
      if (settings.getInt('$account:replyCount') != _replyHint) {
        settings.setInt('$account:replyCount', _replyHint).ignore();
      }
      if (settings.getInt('$account:localReplies') != _localReplies) {
        settings.setInt('$account:localReplies', _localReplies).ignore();
      }
    }
    notifyListeners();
  }

  final drafts = <String, String>{};
  final names = <String, String>{};
  final order = <String>[];
  final summaries = <String, ConversationSummary>{};
  // Account-scoped view state survives a desktop round trip to the reader.
  List<NoticeGroup> noticeGroups = const [];
  bool onlyNewReplies = false;
  String? selectedNotice;
  NoticeHistoryCursor? history;
  bool resumeReplies = false;
  double noticeOffset = 0;
  int _topicLimit = 50;
  int _catalogGeneration = 0;
  int noticeRevision = 0;
  bool _moreLocal = false;
  bool get hasMoreLocalTopics => _moreLocal;
  bool _moreRemote = false;
  final _unsaved = <String, ThreadNotice>{};
  bool get noticeSaveFailed => _unsaved.isNotEmpty;

  Future<void> toggleNewReplies() async {
    onlyNewReplies = !onlyNewReplies;
    selectedNotice = null;
    history = null;
    noticeOffset = 0;
    _topicLimit = 50;
    try {
      await _readLocalNotices();
    } catch (_) {
      failed.add(false);
      touch();
    }
  }

  Future<void> _readLocalNotices() async {
    final generation = ++_catalogGeneration;
    final result = await repo.loadNoticeGroups(
      owner,
      limit: _topicLimit,
      onlyNew: onlyNewReplies,
    );
    final count = await repo.unreadNoticeCount(owner);
    if (disposed || generation != _catalogGeneration) return;
    _localReplies = count;
    noticeGroups = result.items;
    _moreLocal = result.hasMore;
    if (_moreLocal || _moreRemote) {
      more.add(false);
    } else {
      more.remove(false);
    }
    _includeUnsaved();
    noticeRevision++;
    touch();
  }

  // Keep the only copy visible if the database rejected the batch. The
  // next successful sync retries it with its original local NEW flag.
  void _includeUnsaved() {
    if (_unsaved.isEmpty) return;
    final groups = {for (final g in noticeGroups) g.latest.threadId: g};
    for (final item in _unsaved.values) {
      if (onlyNewReplies && !item.isNew) continue;
      final g = groups[item.threadId];
      if (g != null &&
          g.preview.any((e) => e.notice.noticeKey == item.noticeKey)) {
        continue;
      }
      final preview =
          <NoticeEntry>[
            ...?g?.preview,
            (notice: item, floor: null, excerpt: ''),
          ]..sort(
            (a, b) =>
                (b.notice.postedAtMs ?? 0).compareTo(a.notice.postedAtMs ?? 0),
          );
      final unread = (g?.unread ?? 0) + (item.isNew ? 1 : 0);
      groups[item.threadId] = NoticeGroup(
        latest: (g?.latest.postedAtMs ?? 0) > (item.postedAtMs ?? 0)
            ? g!.latest
            : item,
        total: (g?.total ?? 0) + 1,
        unread: unread,
        preview: preview
            .where((e) => unread == 0 || e.notice.isNew)
            .take(2)
            .toList(),
      );
    }
    noticeGroups = groups.values.toList()
      ..sort(
        (a, b) =>
            (b.latest.postedAtMs ?? 0).compareTo(a.latest.postedAtMs ?? 0),
      );
    final visible = noticeGroups.fold<int>(0, (n, g) => n + g.unread);
    if (visible > _localReplies) _localReplies = visible;
  }

  Future<void> threadDisplayed(String threadId) async {
    if (!available || disposed) return;
    try {
      final count = await repo.acknowledgeThreadNotices(
        owner,
        threadId,
        pendingHint: _replyHint > 0 || loading.contains(false),
      );
      if (disposed) return;
      _unsaved.updateAll(
        (_, item) => item.threadId == threadId ? item.withNew(false) : item,
      );
      _localReplies = count;
      if (history?.threadId == threadId &&
          history?.filter == NoticeFilter.unread) {
        history!.filter = NoticeFilter.all;
      }
      if (onlyNewReplies && (count == 0 || history?.threadId == threadId)) {
        onlyNewReplies = false;
      }
      if (loading.contains(false) ||
          noticeGroups.any((g) => g.latest.threadId == threadId)) {
        await _readLocalNotices();
      } else {
        touch();
      }
    } catch (_) {
      // A failed acknowledgement must not silently clear local NEW flags.
    }
  }

  // Forum notices behave as one more conversation, kept in the database.
  static const Object systemKey = #system;
  List<SystemNoticeEntry> systemNotices = const [];
  int _systemHint = 0;
  int _localSystems = 0;
  bool _systemSynced = false;
  bool resumeSystem = false;
  int get systems => _systemHint > _localSystems ? _systemHint : _localSystems;
  bool get hasSystem => available && (systemNotices.isNotEmpty || systems > 0);

  /// Nothing fetched since launch, or the menu reports something newer.
  bool get systemStale => !_pages.containsKey(systemKey) || _systemHint > 0;

  int get systemPending => _systemHint;

  Future<void> _readSystem() async {
    final rows = await repo.cachedSystemNotices(owner);
    if (disposed) return;
    systemNotices = rows;
    _localSystems = rows.where((e) => e.isNew).length;
    touch();
  }

  Future<void> loadSystem({bool next = false}) async {
    if (!available || disposed || !loading.add(systemKey)) return;
    failed.remove(systemKey);
    touch();
    final page = next ? (_pages[systemKey] ?? 0) + 1 : 1;
    try {
      if (!next) await _readSystem();
      if (disposed) return;
      final response = await repo.loadSystemNotices(
        owner,
        page: page,
        refresh: true,
        cancellation: _cancel,
      );
      if (disposed) return;
      // Only the count tells which rows are new. The page may know more than the
      // last menu. Keep it if saving fails, the forum returns the rows again.
      if (response.unread > _systemHint) _systemHint = response.unread;
      final count = next ? 0 : _systemHint;
      await repo.saveSystemNotices(owner, response.items, unread: count);
      if (disposed) return;
      if (!next && _systemHint == count) _systemHint = 0;
      _systemSynced = true;
      prefs?.setBool('$account:systemSynced', true).ignore();
      _page(systemKey, page, response.hasMore);
      await _readSystem();
    } catch (_) {
      failed.add(systemKey);
    } finally {
      loading.remove(systemKey);
      touch();
    }
  }

  Future<void> systemDisplayed() async {
    if (_localSystems == 0 || disposed) return;
    try {
      await repo.acknowledgeSystemNotices(owner);
      if (!disposed) await _readSystem();
    } catch (_) {
      // Keep the unread marks when the database rejects the change.
    }
  }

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
    if (pm || !next || !_moreLocal) failed.remove(pm);
    if (pm) _readSinceList.clear();
    if (pm && !next) {
      unawaited(_restoreDraftList());
      unawaited(_readSystem().catchError((_) {}));
    }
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
        if (next && _moreLocal) {
          _topicLimit += 50;
          await _readLocalNotices();
          return;
        }
        // The post cache can be edited or evicted while the inbox is closed.
        // Refresh the projection even if the remote request later fails.
        if (!next) {
          await _readLocalNotices();
          if (disposed) return;
        }
        final response = await repo.loadThreadNotices(
          owner,
          page: page,
          refresh: refresh,
          cancellation: _cancel,
        );
        if (disposed) return;
        _replyHint = 0;
        _moreRemote = response.hasMore;
        _page(pm, page, _moreLocal || _moreRemote);
        for (final item in response.items) {
          final pending = _unsaved[item.noticeKey];
          _unsaved[item.noticeKey] = pending == null
              ? item
              : item.withNew(pending.isNew);
        }
        final changed = _unsaved.isNotEmpty;
        try {
          await repo.saveThreadNotices(
            owner,
            _unsaved.values.toList(),
            lastPage: !response.hasMore,
          );
          if (disposed) return;
          _unsaved.clear();
        } catch (_) {
          if (disposed) return;
          _includeUnsaved();
          return;
        }
        if (changed) await _readLocalNotices();
      }
    } catch (_) {
      failed.add(pm);
    } finally {
      loading.remove(pm);
      touch();
    }
    // The page just read carried a current menu count. Ask for system notices
    // only when it reports some, plus once per account for existing history.
    if (pm &&
        !next &&
        !failed.contains(pm) &&
        (_systemHint > 0 || !_systemSynced)) {
      await loadSystem();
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
