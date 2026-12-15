import 'dart:convert';
import 'dart:math';

import 'package:ai_core/ai_core.dart';
import 'package:test/test.dart';

class _Model implements LlmProvider, UsageLedger {
  _Model(this.output);
  String output;
  bool split = false;
  final records = <UsageRecord>[];
  final calls = <List<LlmMessage>>[];
  LlmOptions? options;
  bool disconnected = false;
  @override
  String get id => 'fixture';
  @override
  Future<void> record(UsageRecord entry) async => records.add(entry);
  @override
  Future<double> calibrationFactor(String provider, String model) async => 1;
  @override
  Future<UsageTotals> sumRange(DateTime start, DateTime end) async =>
      UsageTotals(promptTokens: records.length * 120, completionTokens: 0);
  @override
  Stream<LlmChunk> stream(
    List<LlmMessage> messages, {
    LlmOptions? opts,
    LlmCancelToken? cancelToken,
  }) async* {
    calls.add(messages);
    options = opts;
    final detach = cancelToken?.addListener(() => disconnected = true);
    try {
      if (split) {
        yield const LlmChunk(text: ' ');
        for (final rune in output.runes) {
          yield LlmChunk(text: String.fromCharCode(rune));
        }
      } else {
        yield LlmChunk(text: output);
      }
      cancelToken?.check();
      yield const LlmChunk(
        text: '',
        usage: LlmUsage(promptTokens: 120, completionTokens: 2),
      );
    } finally {
      detach?.call();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  ComposerAiService service([AiBudgetConfig budget = const AiBudgetConfig()]) =>
      ComposerAiService(
        request: EditorialRequest(
          provider: this,
          usageLedger: this,
          model: 'fixture',
          budget: budget,
        ),
      );
}

void main() {
  test('inline proofreading coalesces runs and preserves both projections', () {
    List<String> diff(String a, String b) => computeEditorialInlineDiff(
      a,
      b,
    ).map((e) => '${e.kind.name}:${e.text}').toList();
    expect(diff('老哥我在试试', '老哥我再试试'), [
      'equal:老哥我',
      'delete:在',
      'insert:再',
      'equal:试试',
    ]);
    expect(diff('买 mini12 吧', '买 pro13 吧'), [
      'equal:买 ',
      'delete:mini12',
      'insert:pro13',
      'equal: 吧',
    ]);
    expect(diff('好', '好'), ['equal:好']);
    expect(diff('', ''), isEmpty);
    expect(diff('测试', ''), ['delete:测试']);
    expect(diff('', '测试'), ['insert:测试']);
    expect(diff('一二三四', '一甲乙四'), [
      'equal:一',
      'delete:二三',
      'insert:甲乙',
      'equal:四',
    ]);
    expect(diff('甲' * 1200, '乙' * 1200), [
      'delete:${'甲' * 1200}',
      'insert:${'乙' * 1200}',
    ]);
    final random = Random(11);
    String generate() => List.generate(
      random.nextInt(28),
      (_) => ['甲', '乙', '丙', '😀', 'a', '12', ' ', '\n'][random.nextInt(8)],
    ).join();
    for (var i = 0; i < 300; i++) {
      final a = generate(), b = generate();
      final parts = computeEditorialInlineDiff(a, b);
      String without(EditorialDiffKind kind) =>
          parts.where((e) => e.kind != kind).map((e) => e.text).join();
      expect(without(EditorialDiffKind.insert), a);
      expect(without(EditorialDiffKind.delete), b);
      for (var j = 1; j < parts.length; j++) {
        expect(parts[j].kind, isNot(parts[j - 1].kind));
      }
    }
  });

  const input = ComposerAiInput(siteId: 's', body: '老哥手贱\n![图](attach:a)\n看不懂');
  test(
    'zero change, guard placeholders, syntax and full-document selection boundaries',
    () async {
      final model = _Model(input.body);
      final stages = <AiStageProgress>[];
      final service = model.service();
      expect(
        (await service.proofread(input, onProgress: stages.add)).noChanges,
        isTrue,
      );
      expect(stages.map((s) => s.stepIndex), [1, 2]);
      expect(model.options!.reasoningEffort, LlmReasoningEffort.none);
      expect(model.records.single.feature, AiFeature.composerAssist);
      expect(model.records.single.totalTokens, 122);
      for (final text in [
        '删图',
        input.body.replaceFirst('手贱', '不小心'),
        input.body.replaceFirst('attach:a', 'attach:b'),
        '**${input.body}**',
        '综上所述${input.body}',
      ]) {
        model.output = text;
        await expectLater(
          service.proofread(input),
          throwsA(isA<LlmOtherException>()),
        );
      }
      model.output = '再';
      const selection = ComposerAiInput(
        siteId: 's',
        body: '老哥我在试试',
        selectionStart: 3,
        selectionEnd: 4,
      );
      final revision = await service.proofread(selection);
      expect(revision.original, '在');
      expect(revision.replacement, '老哥我再试试');
      expect(model.calls.last.last.content, isNot(contains('老哥')));
      for (final text in [
        '[文](https://a)',
        '\x60在\x60',
        '\x60\x60\x60\n在\n\x60\x60\x60',
        '![在](attach:a)',
      ]) {
        final start = text.contains('在')
            ? text.indexOf('在')
            : text.indexOf('文');
        await expectLater(
          service.proofread(
            ComposerAiInput(
              siteId: 's',
              body: text,
              selectionStart: start,
              selectionEnd: start + 1,
            ),
          ),
          throwsA(isA<LlmOtherException>()),
        );
      }
    },
  );

  test(
    'screenshot regression: proofread plain text and unwrap only verified output',
    () async {
      const source = ComposerAiInput(
        siteId: 's',
        boardName: 'Discovery',
        body: '我给大家接受一个新客户端',
      );
      const corrected = '我给大家介绍一个新客户端';
      final model = _Model('{"board":"Discovery","text":"我给大家介绍一个新客户端"}');
      model.split = true;
      final service = model.service();
      final chunks = <String>[];
      final result = await service.proofread(source, onDelta: chunks.add);
      expect(result.replacement, corrected);
      expect(model.calls.single.last.content, source.body);
      expect(chunks, [corrected]);
      model.output = corrected;
      chunks.clear();
      await service.proofread(source, onDelta: chunks.add);
      expect(chunks.join(), ' $corrected');
      model.split = false;
      model.output = '{"text":"{"';
      await expectLater(
        service.proofread(source),
        throwsA(isA<LlmOtherException>()),
      );
      const encoded = ComposerAiInput(siteId: 's', body: '{"value":"原文"}');
      model.output = '{"text":"误删原键"}';
      await expectLater(
        service.proofread(encoded),
        throwsA(isA<LlmOtherException>()),
      );
      model.output = '{"board":"Discovery","text":"误带版块"}';
      await expectLater(
        service.runCustomInstruction(source, instruction: '生成 JSON'),
        throwsA(isA<LlmOtherException>()),
      );
      model.output = '{"value":"修正"}';
      expect((await service.proofread(encoded)).replacement, model.output);
      final cancel = LlmCancelToken();
      model.output = '{"text":"介绍"}';
      await expectLater(
        service.proofread(
          source,
          cancelToken: cancel,
          onDelta: (_) => cancel.cancel(),
        ),
        throwsA(isA<LlmCancelledException>()),
      );

      model.output =
          ' \x60\x60\x60json\n{"text":"${source.body}"}\n\x60\x60\x60\n';
      expect((await service.proofread(source)).noChanges, isTrue);
      model.output = '{"text":"介绍","selection":[4,6]}';
      expect(
        (await service.proofread(
          const ComposerAiInput(
            siteId: 's',
            body: '我给大家接受一个新客户端',
            selectionStart: 4,
            selectionEnd: 6,
          ),
        )).replacement,
        corrected,
      );
      for (final bad in [
        '{"board":"Unknown","text":"错误"}',
        '{"text":" "}',
        '{"text":null}',
        '{"board":"Discovery"}',
        '{"title":"标题","text":"错误"}',
        '{"text":"错误"',
        '{"text":"错误"} 这是我的建议',
        '校样如下：{"board":"Discovery","text":"错误"}',
        '{"text":"{\\"text\\":\\"嵌套\\"}"}',
        '{"selection":[0,1],"text":"错误"}',
        '{"text":"添加了 ![图](attach:ghost)"}',
      ]) {
        model.output = bad;
        await expectLater(
          service.proofread(source),
          throwsA(isA<LlmOtherException>()),
          reason: bad,
        );
      }
      model.output = '{"board":"Discovery","text":"修订稿"}';
      expect(
        (await service.runCustomInstruction(
          source,
          instruction: '改写',
        )).replacement,
        '修订稿',
      );
      const jsonDraft = '{"text":"这是我自己的 JSON"}';
      model.output = jsonDraft;
      expect(
        (await service.proofread(
          const ComposerAiInput(siteId: 's', body: jsonDraft),
        )).noChanges,
        isTrue,
      );
      expect(
        (await service.runCustomInstruction(
          source,
          instruction: '输出 JSON',
        )).revised,
        jsonDraft,
      );
    },
  );

  test('stream cancellation and day/month budget', () async {
    final model = _Model(input.body);
    final token = LlmCancelToken();
    await expectLater(
      model.service().proofread(
        input,
        cancelToken: token,
        onDelta: (_) => token.cancel(),
      ),
      throwsA(isA<LlmCancelledException>()),
    );
    expect(model.disconnected, isTrue);
    for (final budget in [
      const AiBudgetConfig(dailyTokenLimit: 1),
      const AiBudgetConfig(monthlyTokenLimit: 1),
    ]) {
      await expectLater(
        model.service(budget).proofread(input),
        throwsA(isA<LlmBudgetExceededException>()),
      );
    }
    expect(model.calls, hasLength(1));
  });

  test(
    'titles require three unique short GBK roundtrips and strict schema',
    () async {
      final model = _Model(
        jsonEncode({
          'titles': [
            for (final value in [
              '测试',
              '测试',
              '呀！',
              '😀',
              '甲' * 81,
              '求助',
              '丙' * 80,
            ])
              {'style': '直述', 'title': value},
          ],
        }),
      );
      final titles = await model.service().suggestTitles(input);
      expect(titles.map((t) => t.title), ['测试', '求助', '丙' * 80]);
      expect(model.options?.responseFormat?.name, 'composer_titles');
      expect(model.options?.reasoningEffort, LlmReasoningEffort.none);
      for (final bad in ['{"titles":[]}', '乱写']) {
        model.output = bad;
        await expectLater(
          model.service().suggestTitles(input),
          throwsA(isA<LlmOtherException>()),
        );
      }
    },
  );

  test(
    'custom instruction only sends the selection with reply context',
    () async {
      final model = _Model('译文');
      final deltas = <String>[];
      final r = await model.service().runCustomInstruction(
        const ComposerAiInput(
          siteId: 's',
          body: '前言word',
          selectionStart: 2,
          selectionEnd: 6,
          threadTitle: '讨论',
          boardName: '版块',
          replyExcerpt: '原楼',
        ),
        instruction: '翻译',
        onDelta: deltas.add,
      );
      expect(r.replacement, '前言译文');
      expect(deltas, ['译文']);
      for (final term in ['讨论', '原楼', '版块', '翻译', 'word', '[2,6]']) {
        expect(model.calls.single.last.content, contains(term));
      }
      for (final key in [
        AiPromptKey.composerProofread,
        AiPromptKey.composerSuggestTitles,
        AiPromptKey.composerCustomAssist,
        AiPromptKey.composerDuplicateCheck,
      ]) {
        final preview = composeFullSystemPromptPreview(
          registry: const PromptRegistry(),
          scenarioKey: key,
          webMode: FullPromptPreviewWebMode.nativeWeb,
        );
        expect(
          preview.tools.map((e) => e.name),
          key == AiPromptKey.composerDuplicateCheck
              ? ['sql', 'sh', 'forum_sync']
              : <String>[],
        );
      }
    },
  );
}
