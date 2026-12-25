import 'package:forum_core/forum_core.dart';
import 'package:test/test.dart';

void main() {
  test(
    'board scope preserves exact IDs, empty selections and the all sentinel',
    () {
      expect(BoardScope.decode('6').includes('63'), isFalse);
      expect(BoardScope.decode('all').isAll, isTrue);
      expect(BoardScope.decode('[section').ids, {'[section'});
      final both = BoardScope.only(['63', '6', '63']);
      expect(BoardScope.decode(both.encode()).ids, {'6', '63'});
      for (final id in ['all', '[section', '摄影,镜头']) {
        final restored = BoardScope.decode(BoardScope.only([id]).encode());
        expect(restored.isAll, isFalse);
        expect(restored.ids, {id});
      }
      expect(
        BoardScope.decode(BoardScope.only([]).encode()).includes('6'),
        isFalse,
      );
    },
  );

  test(
    'BoardCatalog.resolveBoardId resolves canonical IDs, names, subtitles, and prefixes',
    () {
      final catalog = siteBoardCatalog('4d4y');
      expect(catalog.defaultVisibleRootIds, ['2']);
      expect(catalog.resolveBoardId('2'), '2');
      expect(catalog.resolveBoardId('Discovery'), '2');
      expect(catalog.resolveBoardId('  discovery  '), '2');
      expect(catalog.resolveBoardId('发现与讨论'), '2');
      expect(catalog.resolveBoardId('Buy & Sell'), '6');
      expect(catalog.resolveBoardId('buy&sell'), '6');
      expect(catalog.resolveBoardId('fid=6'), '6');
      expect(catalog.resolveBoardId('版块 #64'), '64');
      expect(catalog.resolveBoardId('只讨论2.0'), '64');
      expect(catalog.resolveBoardId(''), isNull);
      expect(catalog.resolveBoardId('nonexistent'), isNull);
    },
  );

  test('ForumLinkTarget value equality and hashCode hold across variants', () {
    final uri = Uri.parse('https://www.4d4y.com/forum/viewthread.php?tid=10');
    final tA = ThreadLinkTarget(canonicalUri: uri, threadId: '10', page: 2);
    final tB = ThreadLinkTarget(canonicalUri: uri, threadId: '10', page: 2);
    expect(tA, tB);
    expect(tA.hashCode, tB.hashCode);

    final pA = PostOnlyLinkTarget(canonicalUri: uri, postId: '99');
    final pB = PostOnlyLinkTarget(canonicalUri: uri, postId: '99');
    expect(pA, pB);
    expect(pA.hashCode, pB.hashCode);

    final bA = BoardLinkTarget(canonicalUri: uri, boardId: '6', mode: 'digest');
    final bB = BoardLinkTarget(canonicalUri: uri, boardId: '6', mode: 'digest');
    expect(bA, bB);
    expect(bA.hashCode, bB.hashCode);

    final mA = MemberLinkTarget(canonicalUri: uri, userId: '42');
    final mB = MemberLinkTarget(canonicalUri: uri, userId: '42');
    expect(mA, mB);
    expect(mA.hashCode, mB.hashCode);
  });

  group('Content IR & helpers', () {
    test('collects referencedPostIds, images, and fallback presence', () {
      final content = Content(<Block>[
        QuoteBlock(
          <Block>[
            TextBlock(<Inline>[const TextRun('Quoted')]),
            const ImageBlock(url: 'https://img.example.com/q.jpg'),
          ],
          authorName: 'alice',
          postId: '100',
          postedAt: DateTime.utc(2026, 11, 26, 10, 0),
        ),
        TextBlock(<Inline>[
          const PostRefInline(
            postId: '100',
            label: '回复 1#',
            authorName: 'alice',
          ),
          const TextRun(' '),
          const PostRefInline(postId: '102', label: '回复 3#'),
          const TextRun(' hello'),
        ]),
        const ImageBlock(
          url: 'https://img.example.com/a.jpg',
          thumbUrl: 'https://img.example.com/a.thumb.jpg',
          attachmentId: '42',
          width: 800,
          height: 600,
        ),
        const EmbedBlock(
          kind: EmbedKind.video,
          platform: VideoPlatform.bilibili,
          url: 'https://www.bilibili.com/video/BV1xx411c7mD',
          title: 'Demo video',
          mediaId: 'BV1xx411c7mD',
        ),
        const FallbackBlock(source: 'table', text: 'a\tb'),
      ]);

      expect(content.isEmpty, isFalse);
      expect(content.referencedPostIds(), <String>['100', '102']);
      expect(content.collectImages().length, 2);
      expect(content.hasFallback, isTrue);
      expect(content.validate(), isEmpty);
    });

    test('detects FallbackInline in hasFallback', () {
      final content = Content(<Block>[
        TextBlock(<Inline>[
          const FallbackInline(source: 'marquee', text: 'scroll'),
        ]),
      ]);
      expect(content.hasFallback, isTrue);
      expect(
        Content(<Block>[
          TextBlock(<Inline>[const TextRun('clean')]),
        ]).hasFallback,
        isFalse,
      );
    });
  });

  group('ContentCodec round-trip & unknown tag fallback', () {
    test(
      'round-trips all 8 block types and 5 inline types deterministically',
      () {
        final original = Content(<Block>[
          TextBlock(
            <Inline>[
              const TextRun('Plain '),
              const TextRun(
                'styled',
                marks: Marks.bold | Marks.italic,
                size: TextSize.large,
                color: 0xFFB83E28,
                href: 'https://example.com/#sec',
              ),
              const EmojiInline(
                code: '72',
                url: 'https://img.example.com/e.gif',
              ),
              const PostRefInline(
                postId: '500',
                label: '回复 5#',
                authorName: 'bob',
              ),
              const MentionInline(userId: '7', name: 'carol'),
              const FallbackInline(source: 'custom', text: 'raw'),
            ],
            heading: 2,
            list: const ListMark(ordered: true, level: 1),
            align: BlockAlign.center,
          ),
          const ImageBlock(
            url: 'https://img.example.com/1.jpg',
            thumbUrl: 'https://img.example.com/1.thumb.jpg',
            attachmentId: '99',
            width: 1200,
            height: 800,
          ),
          QuoteBlock(
            <Block>[
              TextBlock(<Inline>[const TextRun('Inside quote')]),
            ],
            authorName: 'dave',
            postId: '10',
            postedAt: DateTime.utc(2026, 11, 26, 8, 30),
          ),
          const CodeBlock(code: 'void main() {}\n', language: 'dart'),
          const FileBlock(
            attachmentId: '12',
            filename: 'spec.pdf',
            sizeBytes: 2048,
          ),
          const EmbedBlock(
            kind: EmbedKind.video,
            platform: VideoPlatform.youtube,
            url: 'https://youtu.be/dQw4w9WgXcQ',
            title: 'YT Clip',
            mediaId: 'dQw4w9WgXcQ',
            thumbnailUrl: 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
          ),
          const NoticeBlock(kind: NoticeKind.blocked, text: '内容自动屏蔽'),
          const FallbackBlock(source: 'table', text: 'c1\tc2'),
        ]);

        final json1 = ContentCodec.encode(original);
        final decoded = ContentCodec.decode(json1);
        final json2 = ContentCodec.encode(decoded);

        expect(decoded, equals(original));
        expect(decoded.hashCode, equals(original.hashCode));
        expect(json2, equals(json1));
        expect(decoded.validate(), isEmpty);
      },
    );

    test('downgrades unknown block and inline tags without throwing', () {
      const raw =
          '{"v":1,"b":[["poll",{"id":1},"Vote text"],["p",[["future_tag","hello"]]]]}';
      final decoded = ContentCodec.decode(raw);
      expect(
        decoded.blocks[0],
        const FallbackBlock(source: 'poll', text: 'Vote text'),
      );
      expect(
        decoded.blocks[1],
        TextBlock(<Inline>[
          const FallbackInline(source: 'future_tag', text: 'hello'),
        ]),
      );
    });

    test('rejects invalid schema versions and malformed payloads', () {
      expect(() => ContentCodec.decode('[]'), throwsFormatException);
      expect(
        () => ContentCodec.decode('{"v":2,"b":[]}'),
        throwsFormatException,
      );
      expect(
        () => ContentCodec.decode('{"v":1,"b":"bad"}'),
        throwsFormatException,
      );
      expect(
        () => ContentCodec.decode('{"v":1,"b":[["p","bad"]]}'),
        throwsFormatException,
      );
      expect(
        () => ContentCodec.decode(
          '{"v":1,"b":[["quote",[],{"t":"not-a-date"}]]}',
        ),
        throwsFormatException,
      );
      expect(
        () => ContentCodec.decode('{"v":1,"b":[["note","bogus","hi"]]}'),
        throwsFormatException,
      );
    });
  });

  group('Content validation & plainText', () {
    test('flags canonical invariant violations', () {
      final invalid = Content(<Block>[
        TextBlock(<Inline>[]),
        TextBlock(
          <Inline>[
            const TextRun(' leading'),
            const TextRun(''),
            const TextRun('a  b\t\nc\n\nd', marks: 999, href: 'ftp://bad'),
            const TextRun('same'),
            const TextRun('same'),
            const EmojiInline(code: '', url: 'javascript:alert(1)'),
            const PostRefInline(postId: '', label: ''),
            const MentionInline(userId: '', name: ''),
            const FallbackInline(source: '', text: 'x'),
          ],
          heading: 5,
          list: const ListMark(ordered: false, level: 9),
        ),
        const ImageBlock(url: 'not-a-url', thumbUrl: 'file:///x'),
        QuoteBlock(<Block>[]),
        QuoteBlock(<Block>[
          QuoteBlock(<Block>[
            QuoteBlock(<Block>[
              TextBlock(<Inline>[const TextRun('too deep')]),
            ]),
          ]),
        ]),
        const CodeBlock(code: 'a\r\nb'),
        const FileBlock(attachmentId: '', filename: ''),
        const EmbedBlock(
          kind: EmbedKind.video,
          url: 'bad',
          thumbnailUrl: 'bad2',
        ),
        const NoticeBlock(kind: NoticeKind.system, text: '   '),
        const FallbackBlock(source: '', text: 'x'),
      ]);

      final issues = invalid.validate();
      expect(issues.length, greaterThanOrEqualTo(18));
    });

    test('renders canonical plainText across all nodes', () {
      final content = Content(<Block>[
        QuoteBlock(<Block>[
          TextBlock(<Inline>[const TextRun('line1\nline2')]),
        ]),
        TextBlock(<Inline>[
          const PostRefInline(postId: '1', label: '回复 1#', authorName: 'alice'),
          const TextRun(' '),
          const MentionInline(userId: '2', name: 'bob'),
          const EmojiInline(code: '1'),
          const TextRun(' ok '),
          const FallbackInline(source: 's', text: 'fb'),
        ]),
        const ImageBlock(url: 'https://img.example.com/1.jpg'),
        const FileBlock(attachmentId: '1', filename: 'a.zip'),
        const CodeBlock(code: 'x = 1'),
        const EmbedBlock(
          kind: EmbedKind.video,
          url: 'https://youtu.be/abc',
          title: 'Clip',
        ),
        const NoticeBlock(kind: NoticeKind.blocked, text: '屏蔽'),
        const FallbackBlock(source: 'table', text: 't'),
      ]);

      expect(
        content.plainText(),
        '> line1\n> line2\n\n'
        '回复 1# alice @bob ok fb\n\n'
        '[图片]\n\n'
        '[附件: a.zip]\n\n'
        'x = 1\n\n'
        'Clip\n\n'
        '屏蔽\n\n'
        't',
      );
    });
  });

  group('TradeSignalExtractor & Domain Models', () {
    test('extracts sell, buy, sold, price, and free shipping signals', () {
      expect(
        TradeSignalExtractor.extract('[出] ThinkPad X1 Carbon ¥4800 包邮'),
        const TradeSignal(
          kind: TradeKind.sell,
          priceText: '¥4800',
          isFreeShipping: true,
        ),
      );
      expect(
        TradeSignalExtractor.extract('求购一台 Mac mini 2500元'),
        const TradeSignal(kind: TradeKind.buy, priceText: '¥2500'),
      );
      expect(
        TradeSignalExtractor.extract('[已出] iPhone 15 Pro 5000包邮'),
        const TradeSignal(
          kind: TradeKind.sold,
          priceText: '¥5000',
          isFreeShipping: true,
        ),
      );
      expect(TradeSignalExtractor.extract('普通讨论帖没有交易信息'), isNull);
      expect(TradeSignalExtractor.extract('   '), isNull);
    });

    test('supports value equality for models, locators, and exceptions', () {
      final now = DateTime.utc(2026, 11, 26);
      const b1 = Board(id: '2', name: 'Discovery');
      const b2 = Board(id: '2', name: 'Discovery');
      expect(b1, equals(b2));
      expect(b1.hashCode, equals(b2.hashCode));

      final s1 = Session(
        siteId: '4d4y',
        userId: '1',
        username: 'u',
        restoredAt: now,
      );
      expect(
        s1,
        Session(siteId: '4d4y', userId: '1', username: 'u', restoredAt: now),
      );

      final summary = ThreadSummary(
        id: '10',
        boardId: '2',
        title: 'T',
        authorName: 'A',
        authorId: '1',
        createdDate: now,
        replyCount: 3,
        viewCount: 100,
        lastPostAt: now,
        lastPosterName: 'B',
      );
      final listPage = ThreadListPage(
        boardId: '2',
        page: 1,
        totalPages: 5,
        threads: <ThreadSummary>[summary],
      );
      expect(
        listPage,
        ThreadListPage(
          boardId: '2',
          page: 1,
          totalPages: 5,
          threads: <ThreadSummary>[summary],
        ),
      );
      final richListPage = ThreadListPage(
        boardId: '6',
        page: 1,
        totalPages: 5,
        mode: ThreadListMode.hot,
        subforums: const <Board>[
          Board(
            id: '66',
            name: '镜头交易',
            subtitle: '摄影器材',
            isSubforum: true,
            parentId: '6',
          ),
        ],
        threads: <ThreadSummary>[
          ThreadSummary(
            id: '11',
            boardId: '6',
            title: '[出] 相机 ¥4800 包邮',
            typeLabel: '二手',
            authorName: 'A',
            authorId: '1',
            createdDate: now,
            replyCount: 3,
            viewCount: 100,
            lastPostAt: now,
            lastPosterName: 'B',
            isSticky: true,
            hasImage: true,
            hasAttachment: true,
            isDigest: true,
            isRated: true,
            titleStyle: const ThreadTitleStyle(
              color: 0x3C9D40,
              bold: true,
              italic: true,
              underline: true,
            ),
            tradeSignal: const TradeSignal(
              kind: TradeKind.sell,
              priceText: '¥4800',
              isFreeShipping: true,
            ),
          ),
        ],
      );
      expect(ThreadListPage.fromJson(richListPage.toJson()), richListPage);

      final post = Post(
        id: '99',
        sortKey: 99,
        floor: 1,
        authorName: 'A',
        authorId: '1',
        postedAt: now,
        content: Content(<Block>[
          TextBlock(<Inline>[const TextRun('hi')]),
        ]),
        rawHtml: '<p>hi</p>',
        contentHash: 'abc',
      );
      expect(post.copyWith(isDeleted: true).isDeleted, isTrue);
      final threadPage = ThreadPage(
        threadId: '10',
        title: 'T',
        page: 1,
        totalPages: 1,
        posts: <Post>[post],
      );
      expect(
        threadPage,
        ThreadPage(
          threadId: '10',
          title: 'T',
          page: 1,
          totalPages: 1,
          posts: <Post>[post],
        ),
      );

      expect(const PageNumber(2), equals(const PageNumber(2)));
      expect(const LastPage(), equals(const LastPage()));
      expect(const ContainingPost('9'), equals(const ContainingPost('9')));
      expect(
        const AuthRequiredException().toString(),
        contains('AuthRequiredException'),
      );
      expect(const ChallengeRequiredException().message, isNotEmpty);
      expect(const ChallengeRequiredException().kind, ChallengeKind.cloudflare);
      expect(
        const ChallengeRequiredException(
          '验证码',
          null,
          ChallengeKind.loginCaptcha,
        ).kind,
        ChallengeKind.loginCaptcha,
      );
      expect(const RateLimitedException().message, isNotEmpty);
      expect(const ForbiddenException().message, isNotEmpty);
      expect(const ParseException('bad').message, 'bad');
      expect(const NetworkException().message, isNotEmpty);
      expect(const LoginRequest(username: 'u', password: 'p').questionId, 0);
      expect(const ReplyRequest(threadId: '1', body: 'hi').threadId, '1');
      expect(
        const CreateThreadRequest(boardId: '2', title: 't', body: 'b').boardId,
        '2',
      );

      final preview = AuthorPreview(
        userId: '141634',
        username: 'hummer1114',
        userGroup: '西方失落～',
        rankLevel: 7,
        isOnline: true,
        postCount: 36527,
        digestCount: 1,
        credits: 1,
        readAccess: 10,
        onlineHours: 14544,
        registeredAt: DateTime.utc(2005, 1, 25),
        lastVisitAt: DateTime.utc(2026, 11, 24),
      );
      expect(
        preview,
        equals(
          AuthorPreview(
            userId: '141634',
            username: 'hummer1114',
            userGroup: '西方失落～',
            rankLevel: 7,
            isOnline: true,
            postCount: 36527,
            digestCount: 1,
            credits: 1,
            readAccess: 10,
            onlineHours: 14544,
            registeredAt: DateTime.utc(2005, 1, 25),
            lastVisitAt: DateTime.utc(2026, 11, 24),
          ),
        ),
      );
      expect(preview.hashCode, isNonZero);

      final fromPreview = UserProfile.fromPreview(preview, now);
      expect(fromPreview.displayTitle, '西方失落～');
      expect(fromPreview.tenureYears(DateTime.utc(2026, 11, 27)), 21);

      final fullProfile = UserProfile(
        userId: '1',
        username: 'testuser',
        fetchedAt: now,
        avatarUrl: 'https://img02.4d4y.com/avatar.jpg',
        userGroup: '初级会员',
        postLevelTitle: '刚开始',
        rankLevel: 1,
        gender: '保密',
        bioFields: const <String, String>{'来自': '上海'},
        postCount: 57,
        postsPerDay: 0.01,
        digestCount: 0,
        pageViews: 4200,
        readAccess: 10,
        credits: 0,
        extCredits: const <String, int>{'威望': 0, '金钱': 0},
        buyerCredit: 0,
        sellerCredit: 0,
        onlineHours: 224.17,
        monthlyOnlineHours: 13.33,
        upgradeRemainingHours: 16,
        registeredAt: DateTime.utc(2012, 7, 23),
        lastVisitAt: now,
        lastPostAt: now,
        threadsSearchPath: 'search.php?srchuid=1',
      );
      final roundTrip = UserProfile.fromJson(fullProfile.toJson());
      expect(roundTrip.userId, '1');
      expect(roundTrip.username, 'testuser');
      expect(roundTrip.bioFields['来自'], '上海');
      expect(roundTrip.extCredits['威望'], 0);
      expect(roundTrip.onlineHours, 224.17);
      expect(roundTrip.monthlyOnlineHours, 13.33);
      expect(roundTrip.upgradeRemainingHours, 16);

      final utPage = UserThreadsPage(
        userId: '141634',
        page: 1,
        totalPages: 14,
        totalCount: 300,
        nextPagePath: 'search.php?searchid=415&page=2',
        items: <UserThreadItem>[
          UserThreadItem(
            threadId: '3259384',
            title: '苏州旅游汇总',
            boardId: '2',
            boardName: 'Discovery',
            authorId: '141634',
            authorName: 'hummer1114',
            createdDate: now,
            replyCount: 329,
            viewCount: 15915,
            lastPostAt: now,
            lastPosterName: 'moondust',
            isDigest: true,
            hasImage: true,
          ),
        ],
      );
      expect(utPage.hasMore, isTrue);
      expect(utPage.items.single.isDigest, isTrue);
    });
  });
  test(
    'LoginForm exposes selectable security questions and value equality',
    () {
      const q0 = SecurityQuestion(id: 0, label: '安全提问');
      const q7 = SecurityQuestion(id: 7, label: '驾驶执照的最后四位数字');
      const form = LoginForm(
        formhash: '00000000',
        sid: 'abc',
        questions: <SecurityQuestion>[q0, q7],
        captchaRequired: true,
      );
      expect(form.selectableQuestions, <SecurityQuestion>[q7]);
      expect(q7, const SecurityQuestion(id: 7, label: '驾驶执照的最后四位数字'));
      expect(
        q7.hashCode,
        const SecurityQuestion(id: 7, label: '驾驶执照的最后四位数字').hashCode,
      );
      expect(q7.toString(), contains('驾驶执照'));
      expect(form.captchaRequired, isTrue);
    },
  );
}
