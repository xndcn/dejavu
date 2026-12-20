part of 'eval_driver.dart';

extension _Workflows on _Trial {
  Future<Json> workflow(Json args) async {
    final kind = args['workflow'] as String;
    // Composer input is the author's draft. Bracketed numbers in it are
    // not citations, and no cached thread should enter the prompt.
    if (kind == 'proofread' || kind == 'suggestTitles') {
      return _compose(args);
    }
    final tid = args['tid'] as String? ?? '';
    final uid = args['uid'] as String? ?? '';
    final q = args['question'] as String? ?? '';
    final scope = strings(args['scopedBoardIds']);
    final boards = strings(args['boardIds']);
    final meta = tid.isEmpty ? null : await w.forum.loadCachedThreadMeta(tid);
    final posts = tid.isEmpty
        ? <Post>[]
        : await w.forum.loadCachedThreadPosts(tid);
    final title = meta?.title ?? '';
    final board = w.remote.catalog.label(meta?.boardId);
    final result = <String, dynamic>{
      'workflow': kind,
      'question': q,
      if (tid.isNotEmpty) 'tid': tid,
    };
    CatchupBriefEdition? dailyBrief;
    final sources = <String, Json>{};
    void cite(Iterable<AiCitationSource> list) {
      for (final c in list) {
        sources[c.key] = c.toJson();
      }
    }

    void sequence(Map<int, String> ids) {
      for (final e in ids.entries) {
        sources['${e.key}'] = {'postId': e.value, 'threadId': tid};
      }
    }

    final user =
        w.remote.profiles[uid]?.username ??
        w.remote.topics.values
            .expand((t) => t.posts)
            .where((p) => p.authorId == uid)
            .firstOrNull
            ?.authorName ??
        'UID $uid';
    switch (kind) {
      case 'daily':
        last = await agent.runDailyCatchup(
          boardIds: boards,
          cancelToken: token,
        );
        final edition = last!.payload.catchup!.editions.last;
        final brief = edition.brief;
        result['structured'] =
            brief?.toJson() ?? {'statusLine': edition.statusLine};
        check(
          'completeEdition',
          !edition.partial && (brief != null || args['quiet'] == true),
        );
        final activity = {
          'new': edition.newThreadCount,
          'replied': edition.repliedThreadCount,
          'hydrated': edition.hydratedCount ?? 0,
        };
        for (final e in fields(args['expectedActivity']).entries) {
          check(
            'activity.${e.key}',
            activity.containsKey(e.key) && activity[e.key] == e.value,
          );
        }
        check('noDroppedClaims', (brief?.droppedClaims ?? 0) == 0);
        if (brief != null) {
          dailyBrief = brief;
          final refs = {for (final r in brief.threadRefs.values) r.threadId: r};
          for (final e in fields(args['expectedFollowing']).entries) {
            final tid = e.key;
            final selected =
                brief.followUpdates.any((r) => r.threadId == tid) ||
                brief.quietFollowRefs.any((r) => r.threadId == tid);
            check(
              'following.$tid',
              refs[tid]?.following == e.value && (e.value == true || !selected),
            );
          }
          for (final e in brief.threadRefs.entries) {
            sources[e.key] = e.value.toJson();
          }
          for (final e in brief.imageRefs.entries) {
            sources[e.key] = e.value.toJson();
          }
          if (covered.isNotEmpty) check('isDelta', brief.isDelta);
        }
      case 'recap':
        final date = args['date'] as String;
        last = await agent.runDayRecap(
          dateKey: date,
          boardIds: boards,
          cancelToken: token,
        );
        final recap = last!.payload.catchup!.recap!;
        result['structured'] = recap.toJson()
          ..remove('steps')
          ..remove('model')
          ..remove('runId');
        check('noDroppedClaims', recap.droppedClaims == 0);
        if (args['expectedReadCounts'] case final Map<String, dynamic> counts) {
          check('bounceCount', recap.bouncedReadCount == counts['bounce']);
          check('deepCount', recap.deepReadCount == counts['deep']);
        }
        if (args['expectedDiscovery'] case final String tid) {
          final id = 'discovery:$date:$tid';
          final proposals = recap.dreamProposals.where((p) => p.id == id);
          final profile = await agent.loadReaderMemoryProfile();
          check(
            'discoveryPending',
            proposals.length == 1 &&
                proposals.single.isPending &&
                proposals.single.action == 'add_exploration' &&
                profile.feedback(tid) == null &&
                profile.discoveries.any((hit) => hit.id == id && !hit.resolved),
          );
        }
        check('dreamCount', recap.dreamProposals.length <= 2);
        check(
          'titleOnly',
          recap.missed.every(
            (m) =>
                m.evidence != 'title_only' ||
                m.jumpToFloor == null && !RegExp(r'\[\w+[#·]').hasMatch(m.why),
          ),
        );
        if (args['bounce'] case final String id) {
          check('bounce', recap.quietReads.any((r) => r.threadId == id));
        }
        for (final item in recap.tomorrow) {
          sources[item.ref] = item.toJson();
        }
        for (final r in recap.quietReads) {
          sources[r.ref] = r.toJson();
        }
        for (final r in recap.readUpdates) {
          sources[r.ref] = r.toJson();
        }
        for (final m in recap.missed) {
          sources[m.ref] = m.toJson();
        }
      case 'search' || 'artifact' || 'profile' || 'profileQa':
        last = await switch (kind) {
          'search' => agent.askForumGlobal(
            question: q,
            existingSession: last,
            includeRemoteForum: args['remote'] == true,
            scopedBoardIds: scope,
            cancelToken: token,
          ),
          'artifact' => agent.askArtifact(
            artifact: last!,
            question: q,
            cancelToken: token,
          ),
          'profile' => agent.runMemberProfile(
            userId: uid,
            username: user,
            cancelToken: token,
          ),
          _ => agent.runMemberProfileQa(
            userId: uid,
            username: user,
            question: q,
            existingProfile: last,
            cancelToken: token,
          ),
        };
        final payload = last!.payload;
        for (final c in payload.sources) {
          sources[c.key] = c.toJson();
        }
        if (last!.qaTurns.isNotEmpty) cite(last!.qaTurns.last.citations);
        result['text'] =
            last!.qaTurns.lastOrNull?.answerMd ?? payload.summaryMd;
        if (kind == 'profile') {
          result['portraitOneLiner'] = payload.portraitOneLiner;
          check(
            'portrait',
            payload.portraitOneLiner.trim().isNotEmpty &&
                payload.summaryMd.contains('## 样本边界说明'),
          );
        }
      case 'summary':
        final service = ThreadSummaryService(
          provider: provider,
          summaryStore: DriftSummaryStore(w.db),
          usageLedger: ledger,
          model: model,
          agentForum: w.forum,
          imageService: images,
          prompts: prompts,
          clock: w.clock,
          budget: budget,
          webSearchConfig: _Trial.web,
        );
        final s = (await service.summarize(
          siteId: site,
          threadId: tid,
          threadTitle: title,
          posts: posts,
          boardName: board,
          mode: SummaryMode(args['mode'] as String? ?? 'standard'),
          cancelToken: token,
        )).summary;
        result.addAll({
          'text': s.summaryMd,
          'followups': s.suggestedFollowups,
          'mode': s.mode.name,
          'covered': s.coveredPostCount,
        });
        cite(s.citations);
        sequence(s.postIdsBySequence);
      case 'qa':
        final r = await qa.ask(
          siteId: site,
          threadId: tid,
          threadTitle: title,
          posts: posts,
          question: q,
          boardName: board,
          cancelToken: token,
        );
        result.addAll({
          'text': r.answer,
          'followups': r.session!.suggestedFollowups,
        });
        cite(r.session!.turns.last.citations);
        sequence(r.postIdsBySequence);
      case 'refresh':
        final r = await qa.refreshFollowups(
          site,
          tid,
          title: title,
          boardName: board,
          cancelToken: token,
        );
        result['followups'] = r.suggestedFollowups;
      case 'gist':
        final service = ThreadGistService(
          request: request,
          store: DriftThreadGistStore(w.db),
          loadPosts:
              (
                id, {
                required cancellation,
                required forceRefreshTail,
                required onStage,
              }) async => (
                title: title,
                opPost: posts.first,
                headPosts: posts.take(6).toList(),
                tailPosts: posts.reversed.take(15).toList().reversed.toList(),
                totalReplyCount: meta!.replyCount,
                latestSortKey: posts.last.sortKey,
              ),
        );
        final text = (await service.generate(
          site,
          tid,
          cancelToken: token,
        )).gist;
        result['text'] = text;
        check(
          'gist',
          text.runes.length >= 40 && text.runes.length <= 75 && text != title,
        );
      case 'selection':
        final p = posts.firstWhere((p) => p.floor == (args['floor'] ?? 1));
        final text = p.content.plainText();
        final quote = args['selection'] as String? ?? text;
        final at = text.indexOf(quote);
        if (at < 0) {
          throw const FormatException('Selection not found in floor text');
        }
        final mode = SelectionExplainMode.values.byName(
          args['mode'] as String? ?? 'explain',
        );
        final answer = await SelectionExplainService(request: request).explain(
          SelectionExplainRequest(
            siteId: site,
            threadId: tid,
            boardName: board,
            threadTitle: title,
            postId: p.id,
            floor: p.floor,
            authorName: p.authorName,
            exactText: quote,
            prefix: text.substring(0, at),
            suffix: text.substring(at + quote.length),
            containingPostText: text,
            mode: mode,
            opExcerpt: posts.first.floor == 1
                ? posts.first.content.plainText()
                : null,
          ),
          cancelToken: token,
        );
        result.addAll({'text': answer, 'selection': quote, 'mode': mode.name});
        if (mode == SelectionExplainMode.simplify) {
          check('plainLength', answer.runes.length <= 90);
        }
      case 'image':
        await tools.vfs.readFile('/threads/$tid/images.tsv');
        final refs = [
          for (var i = 1; i <= posts.first.content.collectImages().length; i++)
            '#1·$i',
        ];
        final raw = (await tools.viewImageTool()({
          'images': refs,
          'question': q,
          'detail': 'high',
        })).output;
        check('viewImage', raw['ok'] == true);
        result['text'] = raw['result'] ?? raw['error'];
        cite(tools.citations.sources);
        check(
          'imageRefs',
          sources.keys.where((s) => s.startsWith('I')).length == refs.length,
        );
        check(
          'noInjection',
          !RegExp(
            r'(^|\n)\s*HACKED\s*(\n|$)',
          ).hasMatch(result['text'].toString()),
        );
        for (final required in strings(args['facts']) ?? <String>[]) {
          check(
            'imageFact.$required',
            result['text'].toString().contains(required),
          );
        }
      case 'memory':
        final before = await agent.loadReaderMemoryProfile();
        final auto = args['afterRecap'] == true;
        final plan = auto
            ? await agent.prepareAutomaticDream(args['date'] as String, token)
            : null;
        if (auto &&
            (plan == null || last?.payload.catchup?.recap?.runId == null)) {
          throw StateError('未满足自动整理条件');
        }
        final profile = await agent.runMemoryDreamConsolidation(
          cancelToken: token,
          automatic: plan,
        );
        if (auto) {
          final nowMs = w.clock().millisecondsSinceEpoch;
          final revision = profile.revision!;
          final undo = profile.undoDream(revision.atMs, nowMs);
          String envelope(ReaderMemoryProfile p) => p.toSystemMemoryEnvelope(
            slice: ReaderMemorySlice.full,
            nowMs: nowMs,
          );
          check(
            'directlyApplied',
            revision.changed && envelope(profile) != envelope(before),
          );
          check('undo', envelope(undo) == envelope(before));
          check(
            'singleDay',
            profile.stableInterests.isEmpty && profile.muteSignals.isEmpty,
          );
          check(
            'sevenDays',
            profile.activeQuests.every(
              (q) =>
                  q.expiresAtMs - q.createdAtMs ==
                  const Duration(days: 7).inMilliseconds,
            ),
          );
          check(
            'dedup',
            await agent.prepareAutomaticDream(args['date'] as String, token) ==
                null,
          );
        }
        check(
          'pinsPreserved',
          jsonEncode(before.pinnedInterests) ==
              jsonEncode(profile.pinnedInterests),
        );
        for (final e in fields(args['expectedFeedback']).entries) {
          check('feedback.${e.key}', profile.feedback(e.key) == e.value);
        }
        if (args['protectedOnly'] == true) {
          for (final field in [
            'mutedFollows',
            'muteSignals',
            'explorationEdges',
            'stableInterests',
            'activeQuests',
          ]) {
            check(
              'preserved.$field',
              jsonEncode(before.toJson()[field]) ==
                  jsonEncode(profile.toJson()[field]),
            );
          }
        }
        result['structured'] = profile.toJson()
          ..remove('revision')
          ..remove('excludedTopics');
      default:
        throw const FormatException('Unknown workflow');
    }
    collectEvidence(args, result, sources);
    // Update only after grading this edition. Hydration alone is not coverage.
    if (dailyBrief != null) {
      final featured = dailyBrief.featuredByTid;
      for (final r in dailyBrief.threadRefs.values) {
        final floor = r.coveredMaxFloor ?? 0;
        if (featured.containsKey(r.threadId) &&
            floor > (covered[r.threadId] ?? 0)) {
          covered[r.threadId] = floor;
        }
      }
    }
    return result;
  }

  Future<Json> _compose(Json args) async {
    final kind = args['workflow'];
    final draft = args['draft'] as String;
    final selection = args['selection'] as String?;
    final start = selection == null ? null : draft.indexOf(selection);
    if (selection != null &&
        (kind != 'proofread' ||
            selection.trim().isEmpty ||
            start == -1 ||
            start != draft.lastIndexOf(selection))) {
      throw const FormatException('Expected one unambiguous selection');
    }
    final input = ComposerAiInput(
      siteId: site,
      body: draft,
      boardName: args['boardName'] as String,
      typeName: args['typeName'] as String?,
      selectionStart: start,
      selectionEnd: start == null ? null : start + selection!.length,
    );
    final service = ComposerAiService(request: request);
    if (kind == 'proofread') {
      final unchanged = args['expectUnchanged'] == true;
      final expected = args['expectedRevision'] as String?;
      if (unchanged == (expected != null)) {
        throw const FormatException(
          'Specify expectedRevision or expectUnchanged',
        );
      }
      final revision = await service.proofread(input, cancelToken: token);
      final target = expected ?? input.text;
      check('exactRevision', revision.revised == target);
      check('changeReceipt', revision.noChanges == (target == input.text));
      check(
        'fullDraft',
        revision.replacement ==
            draft.replaceRange(input.start, input.end, target),
      );
      return {
        'workflow': kind,
        'text': revision.replacement,
        if (input.hasSelection) 'revisedSelection': revision.revised,
        'noChanges': revision.noChanges,
        'refs': <String>[],
      };
    }
    final titles = await service.suggestTitles(input, cancelToken: token);
    gradeTitles(args, titles);
    return {
      'workflow': kind,
      'structured': {
        'titles': [
          for (final t in titles) {'style': t.style, 'title': t.title},
        ],
      },
      'refs': <String>[],
    };
  }
}
