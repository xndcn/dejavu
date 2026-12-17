import 'dart:async';
import 'dart:math' as math;

import 'llm_provider.dart';

enum PricingCurrency {
  usd(r'$', 'USD'),
  cny('¥', 'CNY');

  const PricingCurrency(this.symbol, this.code);
  final String symbol, code;
  String formatAmount(double amount) {
    final n = amount.abs();
    final digits = n == 0 || n >= 1
        ? 2
        : n >= .01
        ? 4
        : 6;
    final value = n > 0 && n < .000001
        ? amount.toStringAsPrecision(3)
        : amount
              .toStringAsFixed(digits)
              .replaceFirstMapped(RegExp(r'(\.\d\d\d*?)0+$'), (m) => m[1]!);
    return '$symbol$value';
  }
}

enum ModelPricingSource {
  endpointNative,
  modelsDev,
  // Persisted source of previously accepted prices. Read only.
  aiVerified,
  manual,
  localFree,
}

enum BudgetGuardrailMode { cost, tokens }

String normalizePricingEndpoint(String endpoint) {
  final value = endpoint.trim().toLowerCase().replaceFirst(RegExp(r'/+$'), '');
  final uri = Uri.tryParse(value);
  if (uri == null || !uri.hasAuthority) return value;
  return uri
      .replace(userInfo: '', query: '', fragment: '')
      .toString()
      .split(RegExp('[?#]'))
      .first
      .replaceFirst(RegExp(r'/+$'), '');
}

String modelPricingKey(String endpoint, String model) =>
    '${normalizePricingEndpoint(endpoint)}|${model.trim().toLowerCase()}';

bool isLocalFreeEndpoint(String endpoint, {String? providerId}) {
  final normalized = normalizePricingEndpoint(endpoint);
  final host = Uri.tryParse(
    normalized.contains('://') ? normalized : 'http://$normalized',
  )?.host;
  return providerId?.toLowerCase() == 'ollama' ||
      normalized == 'ollama' ||
      normalized == '::1' ||
      const {'localhost', '127.0.0.1', '::1'}.contains(host);
}

double? parseUnitPrice(Object? raw) {
  final n = double.tryParse('$raw');
  return n != null && n.isFinite && n >= 0 ? n : null;
}

final class ModelPricing {
  const ModelPricing({
    required this.currency,
    required this.inputPerMillion,
    this.cacheReadPerMillion,
    required this.outputPerMillion,
    required this.source,
    this.locked = false,
    this.sourceUrl,
    this.updatedAtMs,
    this.contextWindow,
  });
  static const localFree = ModelPricing(
    currency: PricingCurrency.usd,
    inputPerMillion: 0,
    outputPerMillion: 0,
    source: ModelPricingSource.localFree,
  );
  final PricingCurrency currency;
  final double inputPerMillion, outputPerMillion;
  final double? cacheReadPerMillion;
  final ModelPricingSource source;
  final bool locked;
  final String? sourceUrl;
  final int? updatedAtMs, contextWindow;
  @override
  bool operator ==(Object other) =>
      other is ModelPricing &&
      currency == other.currency &&
      inputPerMillion == other.inputPerMillion &&
      cacheReadPerMillion == other.cacheReadPerMillion &&
      outputPerMillion == other.outputPerMillion &&
      source == other.source &&
      locked == other.locked &&
      sourceUrl == other.sourceUrl &&
      updatedAtMs == other.updatedAtMs &&
      contextWindow == other.contextWindow;
  @override
  int get hashCode => Object.hash(
    currency,
    inputPerMillion,
    cacheReadPerMillion,
    outputPerMillion,
    source,
    locked,
    sourceUrl,
    updatedAtMs,
    contextWindow,
  );
  bool get isFree =>
      inputPerMillion == 0 &&
      outputPerMillion == 0 &&
      (cacheReadPerMillion ?? 0) == 0;
  double get cacheRate => cacheReadPerMillion ?? inputPerMillion;
  double calculateCost(
    int promptTokens,
    int? cachedTokens,
    int completionTokens,
  ) {
    final input = math.max(0, promptTokens);
    final cached = (cachedTokens ?? 0).clamp(0, input);
    return ((input - cached) * inputPerMillion +
            cached * cacheRate +
            math.max(0, completionTokens) * outputPerMillion) /
        1e6;
  }

  double calculateCacheSavings(int cachedTokens) =>
      math.max(0, cachedTokens) * (inputPerMillion - cacheRate) / 1e6;
  ModelPricing withLock() => ModelPricing(
    currency: currency,
    inputPerMillion: inputPerMillion,
    cacheReadPerMillion: cacheReadPerMillion,
    outputPerMillion: outputPerMillion,
    source: source,
    locked: true,
    sourceUrl: sourceUrl,
    updatedAtMs: updatedAtMs,
    contextWindow: contextWindow,
  );
  Map<String, Object?> toJson() => {
    'currency': currency.code,
    'input': inputPerMillion,
    'cacheRead': ?cacheReadPerMillion,
    'output': outputPerMillion,
    'source': source.name,
    'locked': locked,
    'sourceUrl': ?sourceUrl,
    'updatedAtMs': ?updatedAtMs,
    'contextWindow': ?contextWindow,
  };
  factory ModelPricing.fromJson(Map<String, dynamic> data) => ModelPricing(
    currency: PricingCurrency.values.byName(
      (data['currency'] as String).toLowerCase(),
    ),
    inputPerMillion: parseUnitPrice(data['input'])!,
    outputPerMillion: parseUnitPrice(data['output'])!,
    cacheReadPerMillion: parseUnitPrice(data['cacheRead']),
    source: ModelPricingSource.values.byName(data['source'] as String),
    locked: data['locked'] == true,
    sourceUrl: data['sourceUrl'] as String?,
    updatedAtMs: data['updatedAtMs'] as int?,
    contextWindow: data['contextWindow'] as int?,
  );
}

final class DiscoveredModelInfo {
  const DiscoveredModelInfo({
    required this.id,
    this.pricing,
    this.contextWindow,
  });
  final String id;
  final ModelPricing? pricing;
  final int? contextWindow;
  factory DiscoveredModelInfo.fromJson(Map<String, dynamic> data) {
    final window = int.tryParse('${data['context_length']}');
    ModelPricing? price;
    if (data['pricing'] case final Map<String, dynamic> raw) {
      final input = parseUnitPrice(raw['prompt']);
      final output = parseUnitPrice(raw['completion']);
      final cache = parseUnitPrice(raw['input_cache_read']);
      if (input != null &&
          output != null &&
          (input * 1e6).isFinite &&
          (output * 1e6).isFinite) {
        price = ModelPricing(
          currency: PricingCurrency.usd,
          inputPerMillion: input * 1e6,
          outputPerMillion: output * 1e6,
          cacheReadPerMillion: cache == null || !(cache * 1e6).isFinite
              ? null
              : cache * 1e6,
          source: ModelPricingSource.endpointNative,
          contextWindow: window,
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        );
      }
    }
    return DiscoveredModelInfo(
      id: data['id'] as String,
      pricing: price,
      contextWindow: window,
    );
  }
}

/// Race cancellation even if a test transport, DNS lookup or response stalls.
Future<T> cancellablePricingRequest<T>(
  LlmCancelToken? token,
  Future<T> Function() run, {
  void Function()? abort,
}) async {
  if (token == null) return run();
  if (token.isCancelled) throw const LlmCancelledException();
  final cancelled = Completer<T>();
  final detach = token.addListener(() {
    cancelled.completeError(const LlmCancelledException());
    abort?.call();
  });
  try {
    return await Future.any([cancelled.future, Future.sync(run)]);
  } finally {
    detach();
  }
}

final class ModelsDevCatalog {
  ModelsDevCatalog._(
    this.entries,
    this.syncedAtMs,
    this.hosts,
    this.snapshotAtMs,
  );

  /// Only mirror packages have an explicit upstream generation time.
  final int? snapshotAtMs;
  final Map<String, ModelPricing> entries;
  final Map<String, String> hosts;
  final int syncedAtMs;
  static final _date = RegExp(r'-\d{4}-\d\d-\d\d$');
  static String _alias(String id) => id
      .replaceFirst(RegExp(r'[-:]latest$'), '')
      .replaceAll(RegExp('[._-]'), '');
  Map<String, ModelPricing?>? _aliasIndex;
  Map<String, ModelPricing?> get _aliases => _aliasIndex ??= _index();

  /// Prepare on the decoding isolate before handing a large catalog to the UI.
  void prepareForMatching() {
    _aliasIndex ??= _index();
  }

  Map<String, ModelPricing?> _index() {
    final index = <String, ModelPricing?>{};
    for (final entry in entries.entries) {
      final parts = entry.key.split('|');
      final model = parts.last.split('/').last.replaceFirst(_date, '');
      for (final k in {
        '${parts.first}|$model',
        '|$model',
        '${parts.first}|${_alias(model)}',
        '|${_alias(model)}',
      }) {
        if (!index.containsKey(k)) {
          index[k] = entry.value;
        } else if (index[k] != entry.value) {
          index[k] = null;
        }
      }
    }
    return index;
  }

  ModelPricing? match({
    String baseUrl = '',
    String? providerId,
    required String modelId,
  }) {
    final host = Uri.tryParse(baseUrl)?.host ?? '';
    if (modelId.trim().isEmpty) return null;
    final id = modelId.trim().toLowerCase();
    final short = id.replaceFirst(_date, '');
    final bare = short.split('/').last;
    final providers = {
      if (hosts[host]?.isNotEmpty == true) hosts[host]!,
      if (host.isNotEmpty)
        ...host.split('.').where((s) => s != 'api' && s != 'com'),
      if (providerId != null) providerId.toLowerCase(),
      if (id.contains('/')) id.split('/').first,
      if (!baseUrl.contains('://')) baseUrl.toLowerCase(),
    };
    for (final name in {id, short, id.split('/').last, bare}) {
      for (final p in providers) {
        final price = entries['$p|$name'];
        if (price != null) return price;
      }
    }
    for (final name in {bare, _alias(bare)}) {
      for (final p in providers) {
        final price = _aliases['$p|$name'];
        if (price != null) return price;
      }
      final unique = _aliases['|$name'];
      if (unique != null) return unique;
    }
    return null;
  }

  factory ModelsDevCatalog.fromJson(
    Map<String, dynamic> json, {
    int? syncedAtMs,
    int? snapshotAtMs,
  }) {
    final prices = <String, ModelPricing>{};
    final hosts = <String, String>{};
    final time = syncedAtMs ?? DateTime.now().millisecondsSinceEpoch;
    for (final provider in json.entries) {
      if (provider.value case final Map<String, dynamic> data) {
        final id = provider.key.toLowerCase();
        final host = Uri.tryParse('${data['api']}')?.host;
        if (host != null && host.isNotEmpty) {
          // More than one catalog provider can share the same upstream host.
          hosts.update(
            host,
            (previous) => previous == id ? id : '',
            ifAbsent: () => id,
          );
        }
        if (data['models'] case final Map<String, dynamic> models) {
          for (final entry in models.entries) {
            if (entry.value case {'cost': final Map<String, dynamic> cost}) {
              final input = parseUnitPrice(cost['input']),
                  output = parseUnitPrice(cost['output']);
              if (input == null || output == null) continue;
              final limit = (entry.value as Map<String, dynamic>)['limit'];
              prices[modelPricingKey(id, entry.key)] = ModelPricing(
                currency: PricingCurrency.usd,
                inputPerMillion: input,
                cacheReadPerMillion: parseUnitPrice(cost['cache_read']),
                outputPerMillion: output,
                source: ModelPricingSource.modelsDev,
                updatedAtMs: snapshotAtMs ?? time,
                contextWindow: limit is Map<String, dynamic>
                    ? int.tryParse('${limit['context']}')
                    : null,
              );
            }
          }
        }
      }
    }
    return ModelsDevCatalog._(
      Map.unmodifiable(prices),
      time,
      hosts,
      snapshotAtMs,
    );
  }
  Map<String, Object> toCache() => {
    'hosts': hosts,
    'snapshotAtMs': ?snapshotAtMs,
    'syncedAtMs': syncedAtMs,
    'entries': {
      for (final e in entries.entries)
        e.key: [
          e.value.inputPerMillion,
          e.value.cacheReadPerMillion,
          e.value.outputPerMillion,
          e.value.contextWindow,
        ],
    },
  };
  factory ModelsDevCatalog.fromCache(Map<String, dynamic> data, int time) {
    final prices = <String, ModelPricing>{};
    for (final e in (data['entries'] as Map<String, dynamic>).entries) {
      if (e.value case [
        final num input,
        final num? cache,
        final num output,
        final int? window,
      ]) {
        if (!input.isFinite ||
            input < 0 ||
            !output.isFinite ||
            output < 0 ||
            (cache != null && (!cache.isFinite || cache < 0))) {
          continue;
        }
        prices[e.key] = ModelPricing(
          currency: PricingCurrency.usd,
          inputPerMillion: input.toDouble(),
          cacheReadPerMillion: cache?.toDouble(),
          outputPerMillion: output.toDouble(),
          source: ModelPricingSource.modelsDev,
          updatedAtMs:
              data['snapshotAtMs'] as int? ??
              (data['syncedAtMs'] as int? ?? time),
          contextWindow: window,
        );
      }
    }
    return ModelsDevCatalog._(
      Map.unmodifiable(prices),
      data['syncedAtMs'] as int? ?? time,
      Map<String, String>.from(data['hosts'] as Map<String, dynamic>),
      data['snapshotAtMs'] as int?,
    );
  }
}

final class BudgetTranslationHelper {
  BudgetTranslationHelper(
    this.pricing, {
    int promptTokens = 0,
    int cachedTokens = 0,
    int completionTokens = 0,
  }) : perMillion = promptTokens + completionTokens > 0
           ? pricing.calculateCost(
                   promptTokens,
                   cachedTokens,
                   completionTokens,
                 ) *
                 1e6 /
                 (promptTokens + completionTokens)
           : pricing.inputPerMillion * .45 +
                 pricing.cacheRate * .35 +
                 pricing.outputPerMillion * .20;
  final ModelPricing pricing;
  final double perMillion;
  double costForTokens(num tokens) => tokens * perMillion / 1e6;
  int? tokensForCost(double cost) {
    if (perMillion <= 0) return null;
    final tokens = cost * 1e6 / perMillion;
    return tokens.isFinite ? tokens.round() : null;
  }

  int summariesForTokens(int tokens) => (tokens / 24000).round();
}
