import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

const _name = '@opencode-ai/models';
const _version = '0.0.42';
const _data = {
  'providers': {
    'sample': {
      'api': 'https://api.test/v1',
      'models': {
        'sample-1': {
          'cost': {'input': 3, 'cache_read': .5, 'output': 10},
          'limit': {'context': 65536},
        },
      },
    },
  },
};

List<int> _package({String version = _version, String? script}) {
  final archive = Archive()
    ..addFile(
      ArchiveFile.string(
        'package/package.json',
        jsonEncode({'name': _name, 'version': version}),
      ),
    )
    ..addFile(
      ArchiveFile.string(
        'package/dist/snapshot.js',
        script ??
            '''
// Generated
const data = /* @__PURE__ */ JSON.parse(${jsonEncode(jsonEncode(_data))})
export const providers = data.providers
export const generatedAt = "2026-12-15T05:30:40.558Z"
export default data
''',
      ),
    );
  return gzip.encode(TarEncoder().encodeBytes(archive));
}

void main() {
  late List<String> urls;
  late List<int> bytes;
  setUp(() {
    urls = [];
    bytes = _package();
  });
  ModelsDevPricingClient setup({
    Future<http.Response> Function()? primary,
    String? integrity,
    String name = _name,
    String? location,
    Duration timeout = const Duration(seconds: 1),
  }) => ModelsDevPricingClient(
    primaryTimeout: timeout,
    client: MockClient((req) async {
      final uri = req.url;
      urls.add(uri.toString());
      expect(req.followRedirects, isFalse);
      expect(req.headers.containsKey('Authorization'), isFalse);
      if (uri.host == 'models.dev') {
        return primary == null ? http.Response('offline', 503) : primary();
      }
      if (uri.path.endsWith('/latest')) {
        return http.Response(
          jsonEncode({
            'name': name,
            'version': _version,
            'dist': {
              'integrity':
                  integrity ??
                  'sha512-${base64Encode(sha512.convert(bytes).bytes)}',
              'tarball': 'https://not-a-mirror.invalid/other.tgz',
            },
          }),
          200,
        );
      }
      if (uri.host == 'registry.npmmirror.com') {
        return http.Response(
          '',
          302,
          headers: {
            'location': location ?? 'https://cdn.npmmirror.com/model.tgz',
          },
        );
      }
      return http.Response.bytes(bytes, 200);
    }),
  );

  test(
    'fallback uses fixed endpoints, verifies tar, decodes data and persists both dates',
    () async {
      final stages = <String>[];
      final catalog = await setup().fetch(
        onProgress: (step) => stages.add(step.title),
      );
      expect(stages, ['获取价格目录', '查询国内镜像版本', '从国内镜像下载目录', '校验并解析镜像']);
      expect(urls, [
        'https://models.dev/api.json',
        'https://registry.npmmirror.com/$_name/latest',
        'https://registry.npmmirror.com/$_name/-/models-$_version.tgz',
        'https://cdn.npmmirror.com/model.tgz',
      ]);
      final stamp = DateTime.parse(
        '2026-12-15T05:30:40.558Z',
      ).millisecondsSinceEpoch;
      final cache = ModelsDevCatalog.fromCache(
        jsonDecode(jsonEncode(catalog.toCache())) as Map<String, dynamic>,
        0,
      );
      expect(cache.syncedAtMs, catalog.syncedAtMs);
      expect(cache.snapshotAtMs, stamp);
      final price = cache.match(
        baseUrl: 'https://api.test/v1',
        modelId: 'sample-1',
      )!;
      expect(price.source, ModelPricingSource.modelsDev);
      expect(price.updatedAtMs, stamp);
      expect(price.contextWindow, 65536);
      expect(price.calculateCost(1000000, 500000, 1000000), 11.75);
      expect(price.currency, PricingCurrency.usd);
    },
  );
  test(
    'invalid primary and timeouts each request exactly one mirror release',
    () async {
      for (final response in ['<html>', '{}', '[]', null]) {
        urls.clear();
        final catalog = await setup(
          primary: () async => response == null
              ? Completer<http.Response>().future
              : http.Response(response, 200),
          timeout: const Duration(milliseconds: 50),
        ).fetch();
        expect(catalog.entries.length, 1);
        expect(urls.where((u) => u.endsWith('/latest')), hasLength(1));
      }
    },
  );
  test(
    'cancellation in each phase stops subsequent requests and does not fall back',
    () async {
      for (var stage = 1; stage <= 4; stage++) {
        urls.clear();
        final token = LlmCancelToken();
        var count = 0;
        await expectLater(
          setup().fetch(
            cancelToken: token,
            onProgress: (_) {
              if (++count == stage) token.cancel();
            },
          ),
          throwsA(isA<LlmCancelledException>()),
        );
        expect(urls.length, [0, 1, 2, 4][stage - 1]);
      }
    },
  );
  test(
    'reject invalid package identity, digest, unexpected redirects and executable content',
    () async {
      final error = throwsA(isA<LlmOtherException>());
      await expectLater(setup(name: 'other').fetch(), error);
      expect(urls.length, 2);
      await expectLater(
        setup(integrity: 'sha512-${base64Encode(List.filled(64, 0))}').fetch(),
        error,
      );
      for (final url in [
        'https://other.example/',
        'http://cdn.npmmirror.com/',
        'https://user@cdn.npmmirror.com/',
      ]) {
        await expectLater(setup(location: url).fetch(), error);
        expect(urls, isNot(contains(url)));
      }
      bytes = _package(version: '1.2.3');
      await expectLater(setup().fetch(), error);
      bytes = _package(script: 'const data=JSON.parse(loadRemote())\\n');
      await expectLater(setup().fetch(), error);
      bytes = [0, 1, 2];
      await expectLater(setup().fetch(), error);
    },
  );
  test('both sources fail without disclosing transport credentials', () async {
    final client = ModelsDevPricingClient(
      client: MockClient((r) async {
        urls.add(r.url.host);
        throw http.ClientException('Bearer secret');
      }),
    );
    await expectLater(
      client.fetch(),
      throwsA(
        isA<LlmOtherException>().having(
          (e) => e.message,
          'redacted',
          isNot(contains('secret')),
        ),
      ),
    );
    expect(urls, ['models.dev', 'registry.npmmirror.com']);
  });
}
