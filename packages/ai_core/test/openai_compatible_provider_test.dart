import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:test/test.dart';

class _Observer implements LlmTraceObserver {
  final events = <LlmTraceEvent>[];
  @override
  void onTrace(LlmTraceEvent event) => events.add(event);
}

void main() {
  late _Observer observer;
  setUp(() => observer = _Observer());
  late HttpServer server;
  late String baseUrl;
  late Future<void> Function(HttpRequest request) handler;

  setUp(() async {
    handler = (req) async {
      req.response.statusCode = 404;
      await req.response.close();
    };
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://${server.address.host}:${server.port}/v1';
    server.listen((req) => handler(req));
  });

  tearDown(() async {
    await server.close(force: true);
  });

  for (final mode in [LlmApiMode.chatCompletions, LlmApiMode.responses]) {
    test(
      'gist effort is none on the wire and never falls back to deep reasoning ${mode.name}',
      () async {
        final bodies = <Map<String, dynamic>>[];
        handler = (req) async {
          bodies.add(
            jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>,
          );
          req.response.headers.contentType = ContentType.json;
          req.response.statusCode = 400;
          req.response.write(
            jsonEncode({
              'error': {'message': 'unsupported parameter reasoning_effort'},
            }),
          );
          await req.response.close();
        };
        final provider = OpenAiCompatibleProvider(
          apiKey: 'fake',
          baseUrl: baseUrl,
          model: 'main',
          apiMode: mode,
          reasoningEffort: LlmReasoningEffort.high,
        );
        addTearDown(provider.close);
        await expectLater(
          provider.chat(
            const [LlmMessage.user('供电故障')],
            opts: const LlmOptions(
              maxTokens: 200,
              reasoningEffort: LlmReasoningEffort.none,
            ),
          ),
          throwsA(isA<LlmException>()),
        );
        final body = bodies.single;
        if (mode == LlmApiMode.responses) {
          expect(body['reasoning'], containsPair('effort', 'none'));
          expect(body['max_output_tokens'], 200);
        } else {
          expect(body['reasoning_effort'], 'none');
          expect(body['max_tokens'], 200);
        }
      },
    );

    test(
      'isolated image request, trace and negotiation ${mode.name}',
      () async {
        var error = '', status = 400, calls = 0;
        final bodies = <Map<String, dynamic>>[];
        handler = (req) async {
          calls++;
          bodies.add(
            jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>,
          );
          req.response.headers.contentType = ContentType.json;
          if (error.isNotEmpty) {
            req.response.statusCode = status;
            req.response.write(
              jsonEncode({
                'error': {'message': error},
              }),
            );
          } else if (mode == LlmApiMode.responses) {
            req.response.write(
              jsonEncode({
                'id': 'resp1',
                'object': 'response',
                'created_at': 1700000000,
                'status': 'completed',
                'output': [
                  {
                    'type': 'message',
                    'id': 'o1',
                    'role': 'assistant',
                    'content': [
                      {'type': 'output_text', 'text': 'OK'},
                    ],
                  },
                ],
              }),
            );
          } else {
            req.response.write(
              jsonEncode({
                'id': 'cmpl',
                'object': 'chat.completion',
                'model': 'main',
                'created': 1700000000,
                'choices': [
                  {
                    'index': 0,
                    'message': {'role': 'assistant', 'content': 'OK'},
                    'finish_reason': 'stop',
                  },
                ],
              }),
            );
          }
          await req.response.close();
        };
        final negotiated = <bool>[];
        final provider = OpenAiCompatibleProvider(
          apiKey: 'private-key',
          baseUrl: baseUrl,
          model: 'main',
          apiMode: mode,
          traceObserver: observer,
          onVisionNegotiated: (url, model, ok) => negotiated.add(ok),
        );
        addTearDown(provider.close);
        const data = 'c2VjcmV0cGl4ZWxz';
        Future<LlmResponse> inspect() async => provider.inspectImages(
          system: 'rules',
          question: 'check',
          images: const [
            LlmImageAttachment(
              mimeType: 'image/jpeg',
              base64Data: data,
              width: 100,
              height: 45,
              detail: LlmImageDetail.high,
            ),
          ],
          opts: const LlmOptions(runId: 'image_run', stageLabel: '读图'),
        );
        expect((await inspect()).text, 'OK');
        final body = bodies.single;
        expect(body.containsKey('tools'), isFalse);
        expect(jsonEncode(body), contains('data:image/jpeg;base64,$data'));
        final messages = (body['input'] ?? body['messages']) as List;
        expect(
          messages.whereType<Map<String, dynamic>>().where(
            (m) => m['role'] == 'user',
          ),
          hasLength(1),
        );
        expect(
          jsonEncode(body),
          contains(mode == LlmApiMode.responses ? 'input_image' : 'image_url'),
        );
        final trace = jsonEncode(observer.events.single.toJson());
        expect(trace, isNot(contains(data)));
        expect(trace, contains('100×45'));
        expect(trace, contains('image_run'));
        for (error in [
          'unsupported image format',
          'unsupported parameter reasoning_effort on vision model',
          'image_url: unsupported detail',
          'image input resolution not supported',
          'vision model does not support custom parameters',
        ]) {
          await expectLater(inspect(), throwsA(isA<LlmOtherException>()));
          expect(provider.visionSupported, isTrue, reason: error);
        }
        status = 401;
        error = 'model does not support image_url';
        await expectLater(inspect(), throwsA(isA<LlmAuthException>()));
        expect(provider.visionSupported, isTrue);
        status = 429;
        await expectLater(inspect(), throwsA(isA<LlmRateLimitException>()));
        expect(provider.visionSupported, isTrue);
        status = 400;
        await expectLater(
          inspect(),
          throwsA(isA<LlmVisionUnsupportedException>()),
        );
        expect(negotiated, [false]);
        final before = calls;
        await expectLater(
          inspect(),
          throwsA(isA<LlmVisionUnsupportedException>()),
        );
        expect(calls, before);
        error = '';
        await provider.testConnection();
        expect(provider.visionSupported, isTrue);
      },
    );
  }
  test('chat, testConnection, listModels, and token-limit negotiation', () async {
    final bodies = <Map<String, dynamic>>[];
    var rejectMaxTokensOnce = true;

    handler = (req) async {
      if (req.uri.path.endsWith('/models')) {
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          jsonEncode(<String, Object?>{
            'object': 'list',
            'data': <Map<String, Object?>>[
              <String, Object?>{'id': 'gpt-6.1-terra', 'object': 'model'},
              <String, Object?>{'id': 'deepseek-chat', 'object': 'model'},
            ],
          }),
        );
        await req.response.close();
        return;
      }
      final rawBody = await utf8.decodeStream(req);
      final body = jsonDecode(rawBody) as Map<String, dynamic>;
      bodies.add(body);
      if (rejectMaxTokensOnce && body.containsKey('max_tokens')) {
        rejectMaxTokensOnce = false;
        req.response.statusCode = 400;
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          jsonEncode(<String, Object?>{
            'error': <String, Object?>{
              'message':
                  "Unsupported parameter: 'max_tokens' is not supported with this model. Use 'max_completion_tokens' instead.",
            },
          }),
        );
        await req.response.close();
        return;
      }
      req.response.headers.contentType = ContentType.json;
      req.response.write(
        jsonEncode(<String, Object?>{
          'id': 'cmpl-1',
          'object': 'chat.completion',
          'created': 1700000000,
          'model': 'gpt-6.1-terra',
          'choices': <Map<String, Object?>>[
            <String, Object?>{
              'index': 0,
              'message': <String, Object?>{
                'role': 'assistant',
                'content': 'OK',
              },
              'finish_reason': 'stop',
            },
          ],
          'usage': <String, Object?>{
            'prompt_tokens': 12,
            'completion_tokens': 2,
            'total_tokens': 14,
            'prompt_tokens_details': <String, Object?>{'cached_tokens': 4},
          },
        }),
      );
      await req.response.close();
    };

    final provider = OpenAiCompatibleProvider(
      traceObserver: observer,
      apiKey: 'sk-super-secret-123',
      baseUrl: baseUrl,
      model: 'gpt-6.1-terra',
      apiMode: LlmApiMode.chatCompletions,
    );
    addTearDown(provider.close);

    final models = await provider.listModels();
    expect(models, <String>['gpt-6.1-terra', 'deepseek-chat']);

    final elapsed = await provider.testConnection();
    expect(elapsed.inMicroseconds, greaterThanOrEqualTo(0));
    // Negotiated fallback occurred on first call, cached for subsequent calls.
    expect(bodies.length, 2);
    expect(bodies[0]['max_tokens'], 256);
    expect(bodies[1]['max_completion_tokens'], 256);

    final resp = await provider.chat(const <LlmMessage>[
      LlmMessage.system('sys'),
      LlmMessage.user('hi Bearer hidden sk-super-secret-123'),
      LlmMessage.assistant('prev'),
    ], opts: const LlmOptions(maxTokens: 100));
    expect(resp.text, 'OK');
    expect(resp.usage?.totalTokens, 14);
    expect(resp.usage?.cachedTokens, 4);
    expect(bodies[2]['max_completion_tokens'], 100);
    expect(observer.events.map((e) => e.operation), [
      'listModels',
      'testConnection',
      'chat',
    ]);
    expect(
      observer.events[1].parameterNegotiation,
      'fallback: max_tokens -> max_completion_tokens',
    );
    expect(observer.events.last.redactedMessages, isNot(contains('hidden')));
    expect(
      observer.events.last.redactedMessages,
      isNot(contains('super-secret')),
    );
    expect(observer.events.last.actualUsage?.totalTokens, 14);
  });

  test(
    'streams SSE deltas + usage and supports immediate mid-stream cancel',
    () async {
      handler = (req) async {
        req.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        req.response.write(
          'data: ${jsonEncode(<String, Object?>{
            'id': 'c1',
            'object': 'chat.completion.chunk',
            'created': 1700000000,
            'model': 'm',
            'choices': <Map<String, Object?>>[
              <String, Object?>{
                'index': 0,
                'delta': <String, Object?>{'content': '你好'},
              },
            ],
          })}\n\n',
        );
        await req.response.flush();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        req.response.write(
          'data: ${jsonEncode(<String, Object?>{
            'id': 'c1',
            'object': 'chat.completion.chunk',
            'created': 1700000000,
            'model': 'm',
            'choices': <Map<String, Object?>>[
              <String, Object?>{
                'index': 0,
                'delta': <String, Object?>{'content': '世界'},
                'finish_reason': 'stop',
              },
            ],
            'usage': <String, Object?>{'prompt_tokens': 20, 'completion_tokens': 5, 'total_tokens': 25},
          })}\n\n',
        );
        req.response.write('data: [DONE]\n\n');
        await req.response.close();
      };

      final provider = OpenAiCompatibleProvider(
        traceObserver: observer,
        apiKey: 'sk-test-key',
        baseUrl: baseUrl,
        model: 'm',
      );
      addTearDown(provider.close);

      final chunks = await provider.stream(const <LlmMessage>[
        LlmMessage.user('hello'),
      ]).toList();
      expect(chunks.map((c) => c.text).join(), '你好世界');
      expect(chunks.last.usage?.totalTokens, 25);
      expect(chunks.last.finishReason, 'stop');

      expect(observer.events.single.chunkCount, 2);
      expect(observer.events.single.ttftMs, isNotNull);
      expect(observer.events.single.outputPreview, '你好世界');
      // Mid-stream cancel aborts with LlmCancelledException.
      final cancelToken = LlmCancelToken();
      await expectLater(() async {
        await for (final chunk in provider.stream(const <LlmMessage>[
          LlmMessage.user('hello'),
        ], cancelToken: cancelToken)) {
          if (chunk.text.isNotEmpty) cancelToken.cancel();
        }
      }, throwsA(isA<LlmCancelledException>()));
      expect(observer.events.last.status, 'cancelled');
    },
  );

  test(
    'maps 401, 429, context overflow, 404 models, and redacts secrets',
    () async {
      var mode = '401';
      handler = (req) async {
        if (req.uri.path.endsWith('/models')) {
          req.response.statusCode = 404;
          await req.response.close();
          return;
        }
        req.response.headers.contentType = ContentType.json;
        switch (mode) {
          case '401':
            req.response.statusCode = 401;
            req.response.write(
              jsonEncode(<String, Object?>{
                'error': <String, Object?>{
                  'message':
                      'Invalid key sk-secret-xyz and Bearer abc123 (sk-proj-******tail)',
                },
              }),
            );
          case '429':
            req.response.statusCode = 429;
            req.response.write(
              jsonEncode(<String, Object?>{
                'error': <String, Object?>{'message': 'rate limit'},
              }),
            );
          case 'overflow':
            req.response.statusCode = 400;
            req.response.write(
              jsonEncode(<String, Object?>{
                'error': <String, Object?>{
                  'code': 'context_length_exceeded',
                  'message': 'maximum context length exceeded',
                },
              }),
            );
          default:
            req.response.statusCode = 500;
            req.response.write(
              jsonEncode(<String, Object?>{
                'error': <String, Object?>{'message': 'boom'},
              }),
            );
        }
        await req.response.close();
      };

      final provider = OpenAiCompatibleProvider(
        traceObserver: observer,
        apiKey: 'sk-secret-xyz',
        baseUrl: baseUrl,
        model: 'm',
      );
      addTearDown(provider.close);

      expect(await provider.listModels(), isEmpty);

      try {
        await provider.chat(const <LlmMessage>[LlmMessage.user('x')]);
        fail('expected LlmAuthException');
      } on LlmAuthException catch (e) {
        expect(e.message, isNot(contains('sk-secret-xyz')));
        expect(e.message, isNot(contains('abc123')));
        expect(e.message, contains('AI 引擎设置'));
        expect(e.message, isNot(contains('tail')));
        expect(provider.redactSecrets('sk-proj-******tail'), '[REDACTED]');
      }

      mode = '429';
      await expectLater(
        () => provider.chat(const <LlmMessage>[LlmMessage.user('x')]),
        throwsA(isA<LlmRateLimitException>()),
      );

      mode = 'overflow';
      await expectLater(
        () => provider.chat(const <LlmMessage>[LlmMessage.user('x')]),
        throwsA(isA<LlmContextOverflow>()),
      );

      mode = '500';
      await expectLater(
        () => provider.chat(const <LlmMessage>[LlmMessage.user('x')]),
        throwsA(isA<LlmOtherException>()),
      );

      expect(LlmEndpointPreset.all.length, greaterThanOrEqualTo(5));
      expect(
        LlmEndpointPreset.all.firstWhere((p) => p.id == 'deepseek').baseUrl,
        'https://api.deepseek.com/v1',
      );
      expect(
        const LlmUsage(promptTokens: 3, completionTokens: 2) +
            const LlmUsage(
              promptTokens: 4,
              completionTokens: 5,
              cachedTokens: 1,
            ),
        isA<LlmUsage>(),
      );
    },
  );

  test(
    'Responses-first auto probe, 404 fallback, testConnection re-probe, and initialResolvedProtocol',
    () async {
      OpenAiCompatibleProvider.clearNegotiatedCapabilities();
      var supportResponses = true;
      final seenPaths = <String>[];

      handler = (req) async {
        seenPaths.add(req.uri.path);
        await utf8.decodeStream(req);
        req.response.headers.contentType = ContentType.json;
        if (req.uri.path.endsWith('/responses')) {
          if (!supportResponses) {
            req.response.statusCode = 404;
            req.response.write(
              jsonEncode({
                'error': {'message': 'Unknown URL /v1/responses'},
              }),
            );
            await req.response.close();
            return;
          }
          req.response.write(
            jsonEncode({
              'id': 'resp_probe_1',
              'object': 'response',
              'created_at': 1700000000,
              'status': 'completed',
              'output': [
                {
                  'type': 'message',
                  'id': 'msg_1',
                  'role': 'assistant',
                  'content': [
                    {'type': 'output_text', 'text': 'OK'},
                  ],
                },
              ],
              'usage': {
                'input_tokens': 5,
                'output_tokens': 2,
                'total_tokens': 7,
              },
            }),
          );
          await req.response.close();
          return;
        }
        req.response.write(
          jsonEncode({
            'id': 'chat_probe_1',
            'object': 'chat.completion',
            'created': 1700000000,
            'model': 'demo-model',
            'choices': [
              {
                'index': 0,
                'message': {'role': 'assistant', 'content': 'OK'},
                'finish_reason': 'stop',
              },
            ],
            'usage': {
              'prompt_tokens': 5,
              'completion_tokens': 2,
              'total_tokens': 7,
            },
          }),
        );
        await req.response.close();
      };

      final persisted = <LlmResolvedProtocol>[];
      final provider = OpenAiCompatibleProvider(
        apiKey: 'sk-probe',
        baseUrl: baseUrl,
        model: 'demo-model',
        apiMode: LlmApiMode.auto,
        onProtocolNegotiated: (_, _, p) => persisted.add(p),
      );
      addTearDown(provider.close);

      // 1. Fresh probe hits /v1/responses directly and caches responses.
      await provider.testConnection();
      expect(seenPaths, ['/v1/responses']);
      expect(provider.resolvedProtocol, LlmResolvedProtocol.responses);
      expect(provider.didAutoFallback, isFalse);
      expect(persisted, [LlmResolvedProtocol.responses]);

      // 2. Switching server to 404 and calling testConnection() clears cache & re-probes.
      supportResponses = false;
      seenPaths.clear();
      await provider.testConnection();
      expect(seenPaths, ['/v1/responses', '/v1/chat/completions']);
      expect(provider.resolvedProtocol, LlmResolvedProtocol.chatCompletions);
      expect(provider.didAutoFallback, isTrue);
      expect(persisted, [
        LlmResolvedProtocol.responses,
        LlmResolvedProtocol.chatCompletions,
      ]);

      // 3. After process cache clear, hydrating initialResolvedProtocol skips /v1/responses.
      OpenAiCompatibleProvider.clearNegotiatedCapabilities();
      seenPaths.clear();
      final hydrated = OpenAiCompatibleProvider(
        apiKey: 'sk-probe',
        baseUrl: baseUrl,
        model: 'demo-model',
        apiMode: LlmApiMode.auto,
        initialResolvedProtocol: LlmResolvedProtocol.chatCompletions,
      );
      addTearDown(hydrated.close);
      final chatResp = await hydrated.chat(const [LlmMessage.user('hi')]);
      expect(chatResp.text, 'OK');
      expect(seenPaths, ['/v1/chat/completions']);
    },
  );

  test(
    'retries without temperature when Responses API rejects temperature',
    () async {
      final seenTemps = <Object?>[];
      handler = (req) async {
        final rawBody = await utf8.decodeStream(req);
        final body = jsonDecode(rawBody) as Map<String, dynamic>;
        seenTemps.add(body['temperature']);
        if (body.containsKey('temperature')) {
          req.response.statusCode = 400;
          req.response.headers.contentType = ContentType.json;
          req.response.write(
            jsonEncode(<String, Object?>{
              'error': <String, Object?>{
                'message':
                    'Unsupported parameter: temperature is not supported with this model.',
              },
            }),
          );
          await req.response.close();
          return;
        }
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          jsonEncode(<String, Object?>{
            'id': 'resp_1',
            'object': 'response',
            'created_at': 1700000000,
            'status': 'completed',
            'model': 'gpt-6.1-terra',
            'output': <Map<String, Object?>>[
              <String, Object?>{
                'type': 'message',
                'id': 'msg_1',
                'status': 'completed',
                'role': 'assistant',
                'content': <Map<String, Object?>>[
                  <String, Object?>{
                    'type': 'output_text',
                    'text': '{"ok":true}',
                    'annotations': <Object?>[],
                  },
                ],
              },
            ],
            'usage': <String, Object?>{
              'input_tokens': 10,
              'output_tokens': 5,
              'total_tokens': 15,
            },
          }),
        );
        await req.response.close();
      };

      final provider = OpenAiCompatibleProvider(
        apiKey: 'sk-test',
        baseUrl: baseUrl,
        model: 'gpt-6.1-terra',
        apiMode: LlmApiMode.responses,
      );
      addTearDown(provider.close);

      final res = await provider.chat(const [
        LlmMessage.user('hi'),
      ], opts: const LlmOptions(temperature: 0.2));
      expect(res.text, '{"ok":true}');
      expect(seenTemps, [0.2, null]);
    },
  );
}
