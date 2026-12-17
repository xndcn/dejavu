import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_core/ai_core.dart';
import 'package:forum_core/forum_core.dart';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'model_price_catalog_file.dart';
import 'network_policy_monitor.dart';

enum SecretFallbackMode { secure, memoryOnly, file0600 }

/// Desktop presentation mode for the reader's right-edge semantic minimap rail.
enum ReaderMinimapDesktopMode { always, hover }

/// Default resting visibility of sentence-level highlight notes beneath paragraphs.
/// - [hidden]: zero vertical footprint below paragraphs; annotated highlights show double underline.
/// - [peek]: N5 compact single-line hairline preview strip beneath paragraphs with notes.
enum ReaderInlineNoteDisplayMode { hidden, peek }

abstract interface class SecretStore {
  Future<String?> readApiKey();
  Future<void> writeApiKey(String value);
  Future<void> deleteApiKey();
}

final class SecureStorageUnavailableException implements Exception {
  const SecureStorageUnavailableException(this.message);
  final String message;

  @override
  String toString() => 'SecureStorageUnavailableException: $message';
}

class PlatformSecretStore implements SecretStore {
  PlatformSecretStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _keyName = 'dejavu_llm_api_key';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> readApiKey() async {
    try {
      return await _storage.read(key: _keyName);
    } catch (e) {
      throw SecureStorageUnavailableException(e.toString());
    }
  }

  @override
  Future<void> writeApiKey(String value) async {
    try {
      if (value.isEmpty) {
        await _storage.delete(key: _keyName);
      } else {
        await _storage.write(key: _keyName, value: value);
      }
    } catch (e) {
      throw SecureStorageUnavailableException(e.toString());
    }
  }

  @override
  Future<void> deleteApiKey() async {
    try {
      await _storage.delete(key: _keyName);
    } catch (e) {
      throw SecureStorageUnavailableException(e.toString());
    }
  }
}

class MemorySecretStore implements SecretStore {
  String? _value;

  @override
  Future<String?> readApiKey() async => _value;

  @override
  Future<void> writeApiKey(String value) async {
    _value = value.isEmpty ? null : value;
  }

  @override
  Future<void> deleteApiKey() async => _value = null;
}

class File0600SecretStore implements SecretStore {
  File0600SecretStore(this.supportDirPath);

  final String supportDirPath;

  File get _file => File(p.join(supportDirPath, 'llmApiKey.secret'));
  Future<bool> hasPrivateFile() async =>
      await FileSystemEntity.type(_file.path, followLinks: false) ==
          FileSystemEntityType.file &&
      ((await _file.stat()).mode & 511) == 384;

  @override
  Future<String?> readApiKey() async {
    if (!_file.existsSync()) return null;
    final text = (await _file.readAsString()).trim();
    return text.isEmpty ? null : text;
  }

  @override
  Future<void> writeApiKey(String value) async {
    if (value.isEmpty) {
      await deleteApiKey();
      return;
    }
    await _file.parent.create(recursive: true);
    await _file.writeAsString(value, flush: true);
    if (!Platform.isWindows) {
      try {
        await Process.run('chmod', <String>['600', _file.path]);
      } catch (_) {}
    }
  }

  @override
  Future<void> deleteApiKey() async {
    if (_file.existsSync()) {
      await _file.delete();
    }
  }
}

typedef LlmProviderBuilder = LlmProvider? Function(AppSettings settings);

bool tradeExtensionPreference(SharedPreferences prefs) =>
    prefs.getBool('tradeExtensionEnabled') ?? true;

extension MonthlyBudgetPresets on PricingCurrency {
  List<int> get monthlyBudgets => switch (this) {
    PricingCurrency.usd => const [2, 5, 15],
    PricingCurrency.cny => const [10, 30, 80],
  };
}

typedef CatalogStamp = ({int syncedAtMs, int? snapshotAtMs});

class AppSettings {
  static const defaultReasoningEffort = LlmReasoningEffort.medium;
  static const defaultDailyTokens = 300000;
  static const defaultMonthlyTokens = 5000000;
  static const minimumOutputTokens = 200;
  static int maximumOutputTokens(int contextWindow) =>
      TokenEstimator.maximumOutputForWindow(
        contextWindow,
      ).clamp(minimumOutputTokens, 4000);

  const AppSettings({
    this.themePreference = DejavuThemePreference.system,
    this.bodyFontSize = 15.5,
    this.readingRhythm = DejavuReadingRhythm.standard,
    this.dimImagesInDarkMode = true,
    this.mergeConsecutiveImages = true,
    this.autoFullImageMode = AutoFullImageMode.wifiOrEthernet,
    this.useSerifHeadings = true,
    this.readerMinimapEnabled = true,
    this.readerMinimapDesktopMode = ReaderMinimapDesktopMode.always,
    this.readerMinimapDwellPrefetch = true,
    this.tradeExtensionEnabled = true,
    this.resumeReadingPosition = true,
    this.feedGistEnabled = false,
    this.readerInlineNoteDisplayMode = ReaderInlineNoteDisplayMode.hidden,
    this.lastHighlightColorKey = 'c2',
    this.masterPaneWidth = 384,
    this.aiPaneWidth = 392,
    this.developerDebugEnabled = false,
    this.debugHudEnabled = false,
    this.aiEnabled = true,
    this.threadSummaryEnabled = true,
    this.llmPresetId = 'openai',
    this.llmBaseUrl = 'https://api.openai.com/v1',
    this.llmModel = '',
    this.llmApiMode = LlmApiMode.auto,
    this.llmReasoningEffort = defaultReasoningEffort,
    this.visionExpiry = const {},
    this.negotiatedProtocols = const <String, LlmResolvedProtocol>{},
    this.contextWindow = 128000,
    this.maxOutputTokens = AiBudgetConfig.defaultMaxOutputTokens,
    this.dailyTokenLimit = defaultDailyTokens,
    this.monthlyTokenLimit = defaultMonthlyTokens,
    BudgetGuardrailMode? budgetGuardrailMode,
    this.dailyCostLimit = 0,
    double? monthlyCostLimit,
    this.modelPricingOverrides = const {},
    this.endpointPricing = const {},
    this.catalogStamp,
    this.legacyUntilMs,
    this.inputPricePerMillion,
    this.outputPricePerMillion,
    this.webSearchMode = AiWebSearchMode.auto,
    this.searxngUrl = '',
    this.allowJinaReader = false,
    this.lastExternalAiPackage = '',
    this.lastExternalAiName = '',
    this.aiSearchIncludeRemote = false,
    this.enabledRootBoardsBySite = const <String, List<String>>{},
    this.apiKey = '',
    this.secretFallbackMode = SecretFallbackMode.secure,
    this.secureStorageFailed = false,
  }) : _guardrailMode = budgetGuardrailMode,
       _monthlyCostLimit = monthlyCostLimit;

  final DejavuThemePreference themePreference;
  final double bodyFontSize;
  final DejavuReadingRhythm readingRhythm;
  final bool dimImagesInDarkMode;
  final bool mergeConsecutiveImages;
  final AutoFullImageMode autoFullImageMode;
  final bool useSerifHeadings;
  final bool readerMinimapEnabled;
  final ReaderMinimapDesktopMode readerMinimapDesktopMode;
  final bool readerMinimapDwellPrefetch;
  final bool tradeExtensionEnabled;
  final bool resumeReadingPosition;
  final bool feedGistEnabled;
  final ReaderInlineNoteDisplayMode readerInlineNoteDisplayMode;
  final String lastHighlightColorKey;
  final double masterPaneWidth;
  final double aiPaneWidth;

  final bool developerDebugEnabled, debugHudEnabled;
  final bool aiEnabled;
  final bool threadSummaryEnabled;
  final String llmPresetId;
  final String llmBaseUrl;
  final String llmModel;
  final LlmApiMode llmApiMode;
  final LlmReasoningEffort llmReasoningEffort;
  final Map<String, int> visionExpiry;
  DateTime? textOnlyUntil(String url, String model) {
    final ms =
        visionExpiry[OpenAiCompatibleProvider.negotiationKey(url, model)];
    return ms == null || ms <= DateTime.now().millisecondsSinceEpoch
        ? null
        : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  final Map<String, LlmResolvedProtocol> negotiatedProtocols;
  final int contextWindow;
  final int maxOutputTokens;
  final int dailyTokenLimit;
  final int monthlyTokenLimit;
  final BudgetGuardrailMode? _guardrailMode;
  final double dailyCostLimit;
  final double? _monthlyCostLimit;

  // Older connection saves also wrote the default Token limits.
  BudgetGuardrailMode get budgetGuardrailMode {
    if (_guardrailMode != null) return _guardrailMode;
    if (dailyTokenLimit != defaultDailyTokens ||
        monthlyTokenLimit != defaultMonthlyTokens ||
        isLocalFreeEndpoint(llmBaseUrl, providerId: llmPresetId)) {
      return BudgetGuardrailMode.tokens;
    }
    return BudgetGuardrailMode.cost;
  }

  // A missing limit follows the model. An explicit zero means unlimited.
  double get monthlyCostLimit =>
      _monthlyCostLimit ??
      (activeModelPricing?.currency ?? PricingCurrency.usd).monthlyBudgets.last
          .toDouble();

  final Map<String, ModelPricing> modelPricingOverrides;
  final Map<String, ModelPricing> endpointPricing;
  final CatalogStamp? catalogStamp;
  final int? legacyUntilMs;
  final double? inputPricePerMillion;
  final double? outputPricePerMillion;
  final AiWebSearchMode webSearchMode;
  final String searxngUrl;
  final bool allowJinaReader;
  final String lastExternalAiPackage;
  final String lastExternalAiName;
  final bool aiSearchIncludeRemote;
  final Map<String, List<String>> enabledRootBoardsBySite;

  final String apiKey;
  final SecretFallbackMode secretFallbackMode;
  final bool secureStorageFailed;

  bool get isLlmConfigured =>
      llmBaseUrl.trim().isNotEmpty && llmModel.trim().isNotEmpty;

  /// Returns the cached auto-negotiated wire protocol for `(baseUrl, model)`,
  /// or `null` if not yet probed or expired.
  LlmResolvedProtocol? negotiatedProtocolFor(String baseUrl, String model) {
    if (baseUrl.trim().isEmpty || model.trim().isEmpty) return null;
    return negotiatedProtocols[OpenAiCompatibleProvider.negotiationKey(
      baseUrl,
      model,
    )];
  }

  /// Resolves the ordered list of visible root boards for [siteId].
  ///
  /// Filters out unknown IDs, deduplicates while preserving user order, and
  /// uses site defaults when the saved selection has no valid roots.
  List<Board> resolveVisibleRootBoards(BoardCatalog catalog, String siteId) {
    final roots = catalog.roots;
    if (roots.isEmpty) return const <Board>[];
    final byId = <String, Board>{for (final b in roots) b.id: b};
    for (final ids in [
      enabledRootBoardsBySite[siteId] ?? const <String>[],
      catalog.defaultVisibleRootIds,
    ]) {
      final resolved = ids
          .map((id) => byId[id.trim()])
          .whereType<Board>()
          .toSet();
      if (resolved.isNotEmpty) return List<Board>.unmodifiable(resolved);
    }
    return List<Board>.unmodifiable(roots);
  }

  int? get modelsDevSyncedAtMs => catalogStamp?.syncedAtMs;

  String get ledgerProviderId {
    if (llmPresetId == 'ollama') return 'ollama';
    final url = normalizePricingEndpoint(llmBaseUrl);
    return url.isEmpty ? llmPresetId : url;
  }

  ModelPricing? pricingFor(
    String endpoint,
    String model, {
    String? providerId,
  }) {
    if (isLocalFreeEndpoint(endpoint, providerId: providerId)) {
      return ModelPricing.localFree;
    }
    final key = modelPricingKey(endpoint, model);
    return modelPricingOverrides[key] ?? endpointPricing[key];
  }

  ModelPricing? get activeModelPricing =>
      pricingFor(llmBaseUrl, llmModel, providerId: llmPresetId);

  AiBudgetConfig toBudgetConfig() {
    final prices = {...endpointPricing, ...modelPricingOverrides};
    // Pre-upgrade rows use a preset id. New rows retain the normalized endpoint.
    final aliases = {
      for (final p in LlmEndpointPreset.all)
        if (p.baseUrl.isNotEmpty) normalizePricingEndpoint(p.baseUrl): p.id,
    };
    for (final key in prices.keys.toList()) {
      final parts = key.split('|');
      final alias = aliases[parts.first];
      if (alias != null) {
        prices.putIfAbsent(
          modelPricingKey(alias, parts.last),
          () => prices[key]!,
        );
      }
    }
    final active = activeModelPricing;
    if (active != null) {
      prices[modelPricingKey(ledgerProviderId, llmModel)] = active;
    }
    return AiBudgetConfig(
      ledgerProvider: ledgerProviderId,
      activeModelPricing: active,
      pricingByModel: prices,
      legacyUntilMs: legacyUntilMs,
      guardrailMode: budgetGuardrailMode,
      dailyCostLimit: dailyCostLimit,
      monthlyCostLimit: monthlyCostLimit,
      contextWindow: contextWindow,
      maxOutputTokens: maxOutputTokens,
      dailyTokenLimit: dailyTokenLimit,
      monthlyTokenLimit: monthlyTokenLimit,
      inputPricePerMillion: inputPricePerMillion,
      outputPricePerMillion: outputPricePerMillion,
    );
  }

  AiWebSearchConfig toWebSearchConfig({bool? sessionEnabled}) =>
      AiWebSearchConfig(
        mode: sessionEnabled == false ? AiWebSearchMode.off : webSearchMode,
        searxngUrl: searxngUrl.trim(),
        allowJinaReader: allowJinaReader,
      );

  AppSettings copyWith({
    DejavuThemePreference? themePreference,
    double? bodyFontSize,
    DejavuReadingRhythm? readingRhythm,
    bool? dimImagesInDarkMode,
    bool? mergeConsecutiveImages,
    AutoFullImageMode? autoFullImageMode,
    bool? useSerifHeadings,
    bool? readerMinimapEnabled,
    ReaderMinimapDesktopMode? readerMinimapDesktopMode,
    bool? readerMinimapDwellPrefetch,
    bool? tradeExtensionEnabled,
    bool? resumeReadingPosition,
    bool? feedGistEnabled,
    ReaderInlineNoteDisplayMode? readerInlineNoteDisplayMode,
    String? lastHighlightColorKey,
    double? masterPaneWidth,
    double? aiPaneWidth,
    bool? developerDebugEnabled,
    bool? debugHudEnabled,
    bool? aiEnabled,
    bool? threadSummaryEnabled,
    String? llmPresetId,
    String? llmBaseUrl,
    String? llmModel,
    LlmApiMode? llmApiMode,
    LlmReasoningEffort? llmReasoningEffort,
    Map<String, int>? visionExpiry,
    Map<String, LlmResolvedProtocol>? negotiatedProtocols,
    int? contextWindow,
    int? maxOutputTokens,
    int? dailyTokenLimit,
    int? monthlyTokenLimit,
    BudgetGuardrailMode? budgetGuardrailMode,
    double? dailyCostLimit,
    double? monthlyCostLimit,
    Map<String, ModelPricing>? modelPricingOverrides,
    Map<String, ModelPricing>? endpointPricing,
    CatalogStamp? catalogStamp,
    int? legacyUntilMs,
    double? inputPricePerMillion,
    bool clearInputPrice = false,
    double? outputPricePerMillion,
    bool clearOutputPrice = false,
    AiWebSearchMode? webSearchMode,
    String? searxngUrl,
    bool? allowJinaReader,
    String? lastExternalAiPackage,
    String? lastExternalAiName,
    bool? aiSearchIncludeRemote,
    Map<String, List<String>>? enabledRootBoardsBySite,
    String? apiKey,
    SecretFallbackMode? secretFallbackMode,
    bool? secureStorageFailed,
  }) {
    return AppSettings(
      themePreference: themePreference ?? this.themePreference,
      bodyFontSize: bodyFontSize ?? this.bodyFontSize,
      readingRhythm: readingRhythm ?? this.readingRhythm,
      dimImagesInDarkMode: dimImagesInDarkMode ?? this.dimImagesInDarkMode,
      mergeConsecutiveImages:
          mergeConsecutiveImages ?? this.mergeConsecutiveImages,
      autoFullImageMode: autoFullImageMode ?? this.autoFullImageMode,
      useSerifHeadings: useSerifHeadings ?? this.useSerifHeadings,
      readerMinimapEnabled: readerMinimapEnabled ?? this.readerMinimapEnabled,
      readerMinimapDesktopMode:
          readerMinimapDesktopMode ?? this.readerMinimapDesktopMode,
      readerMinimapDwellPrefetch:
          readerMinimapDwellPrefetch ?? this.readerMinimapDwellPrefetch,
      tradeExtensionEnabled:
          tradeExtensionEnabled ?? this.tradeExtensionEnabled,
      feedGistEnabled: feedGistEnabled ?? this.feedGistEnabled,
      resumeReadingPosition:
          resumeReadingPosition ?? this.resumeReadingPosition,
      readerInlineNoteDisplayMode:
          readerInlineNoteDisplayMode ?? this.readerInlineNoteDisplayMode,
      lastHighlightColorKey:
          lastHighlightColorKey ?? this.lastHighlightColorKey,
      masterPaneWidth: masterPaneWidth ?? this.masterPaneWidth,
      aiPaneWidth: aiPaneWidth ?? this.aiPaneWidth,
      developerDebugEnabled:
          developerDebugEnabled ?? this.developerDebugEnabled,
      debugHudEnabled: debugHudEnabled ?? this.debugHudEnabled,
      aiEnabled: aiEnabled ?? this.aiEnabled,
      threadSummaryEnabled: threadSummaryEnabled ?? this.threadSummaryEnabled,
      llmPresetId: llmPresetId ?? this.llmPresetId,
      llmBaseUrl: llmBaseUrl ?? this.llmBaseUrl,
      llmModel: llmModel ?? this.llmModel,
      llmApiMode: llmApiMode ?? this.llmApiMode,
      llmReasoningEffort: llmReasoningEffort ?? this.llmReasoningEffort,
      visionExpiry: visionExpiry ?? this.visionExpiry,
      negotiatedProtocols: negotiatedProtocols ?? this.negotiatedProtocols,
      contextWindow: contextWindow ?? this.contextWindow,
      maxOutputTokens: maxOutputTokens ?? this.maxOutputTokens,
      dailyTokenLimit: dailyTokenLimit ?? this.dailyTokenLimit,
      monthlyTokenLimit: monthlyTokenLimit ?? this.monthlyTokenLimit,
      budgetGuardrailMode: budgetGuardrailMode ?? _guardrailMode,
      dailyCostLimit: dailyCostLimit ?? this.dailyCostLimit,
      monthlyCostLimit: monthlyCostLimit ?? _monthlyCostLimit,
      modelPricingOverrides:
          modelPricingOverrides ?? this.modelPricingOverrides,
      endpointPricing: endpointPricing ?? this.endpointPricing,
      catalogStamp: catalogStamp ?? this.catalogStamp,
      legacyUntilMs: legacyUntilMs ?? this.legacyUntilMs,
      inputPricePerMillion: clearInputPrice
          ? null
          : (inputPricePerMillion ?? this.inputPricePerMillion),
      outputPricePerMillion: clearOutputPrice
          ? null
          : (outputPricePerMillion ?? this.outputPricePerMillion),
      webSearchMode: webSearchMode ?? this.webSearchMode,
      searxngUrl: searxngUrl ?? this.searxngUrl,
      allowJinaReader: allowJinaReader ?? this.allowJinaReader,
      lastExternalAiPackage:
          lastExternalAiPackage ?? this.lastExternalAiPackage,
      lastExternalAiName: lastExternalAiName ?? this.lastExternalAiName,
      aiSearchIncludeRemote:
          aiSearchIncludeRemote ?? this.aiSearchIncludeRemote,
      enabledRootBoardsBySite:
          enabledRootBoardsBySite ?? this.enabledRootBoardsBySite,
      apiKey: apiKey ?? this.apiKey,
      secretFallbackMode: secretFallbackMode ?? this.secretFallbackMode,
      secureStorageFailed: secureStorageFailed ?? this.secureStorageFailed,
    );
  }
}

class AppSettingsController extends Notifier<AppSettings> {
  AppSettingsController({
    required this.prefs,
    required SecretStore initialSecretStore,
    this.supportDirPath,
    DateTime Function()? clock,
  }) : _initialSecretStore = initialSecretStore,
       _secretStore = initialSecretStore,
       _clock = clock ?? DateTime.now;

  final SharedPreferences prefs;
  final String? supportDirPath;
  late final _catalogFile = supportDirPath == null || supportDirPath!.isEmpty
      ? null
      : ModelPriceCatalogFile(supportDirPath!);
  Future<void> _pendingPrices = Future.value();
  final SecretStore _initialSecretStore;
  final DateTime Function() _clock;
  SecretStore _secretStore;
  static const _modePreference = 'secretFallbackMode';
  static const String negotiatedProtocolsPrefKey = 'llmNegotiatedProtocols';
  static const Duration negotiatedProtocolTtl = Duration(days: 14);
  static const int maxNegotiatedProtocolEntries = 32;
  static const String enabledRootBoardsPrefKey = 'enabledRootBoardsBySite';

  static Map<String, List<String>> readEnabledRootBoards(
    SharedPreferences prefs,
  ) {
    final raw = prefs.getString(enabledRootBoardsPrefKey);
    if (raw == null || raw.isEmpty) {
      return const <String, List<String>>{};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const <String, List<String>>{};
      }
      final result = <String, List<String>>{};
      for (final entry in decoded.entries) {
        final v = entry.value;
        if (v is! List) continue;
        final ids = <String>[];
        final seen = <String>{};
        for (final item in v) {
          final id = item?.toString().trim() ?? '';
          if (id.isNotEmpty && seen.add(id)) {
            ids.add(id);
          }
        }
        if (ids.isNotEmpty) {
          result[entry.key] = List<String>.unmodifiable(ids);
        }
      }
      return Map<String, List<String>>.unmodifiable(result);
    } catch (_) {
      return const <String, List<String>>{};
    }
  }

  static Map<String, ({LlmResolvedProtocol protocol, int ts})>
  _readNegotiatedEntriesRaw(SharedPreferences prefs, {DateTime? now}) {
    final raw = prefs.getString(negotiatedProtocolsPrefKey);
    if (raw == null || raw.isEmpty) {
      return <String, ({LlmResolvedProtocol protocol, int ts})>{};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return <String, ({LlmResolvedProtocol protocol, int ts})>{};
      }
      final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
      final minValidMs = nowMs - negotiatedProtocolTtl.inMilliseconds;
      final maxValidMs = nowMs + const Duration(days: 1).inMilliseconds;
      final result = <String, ({LlmResolvedProtocol protocol, int ts})>{};
      for (final entry in decoded.entries) {
        final v = entry.value;
        if (v is! Map<String, dynamic>) continue;
        final pName = v['p'];
        final ts = v['ts'];
        if (pName is! String || ts is! num) continue;
        final tsMs = ts.toInt();
        if (tsMs < minValidMs || tsMs > maxValidMs) continue;
        final protocol = LlmResolvedProtocol.values
            .where((e) => e.name == pName)
            .firstOrNull;
        if (protocol == null) continue;
        result[entry.key] = (protocol: protocol, ts: tsMs);
      }
      return result;
    } catch (_) {
      return <String, ({LlmResolvedProtocol protocol, int ts})>{};
    }
  }

  static Map<String, LlmResolvedProtocol> readNegotiatedProtocols(
    SharedPreferences prefs, {
    DateTime? now,
  }) {
    final raw = _readNegotiatedEntriesRaw(prefs, now: now);
    return Map<String, LlmResolvedProtocol>.unmodifiable({
      for (final entry in raw.entries) entry.key: entry.value.protocol,
    });
  }

  static Future<Map<String, LlmResolvedProtocol>> writeNegotiatedProtocol(
    SharedPreferences prefs, {
    required String baseUrl,
    required String model,
    required LlmResolvedProtocol protocol,
    DateTime? now,
  }) async {
    if (baseUrl.trim().isEmpty || model.trim().isEmpty) {
      return readNegotiatedProtocols(prefs, now: now);
    }
    final currentTime = now ?? DateTime.now();
    final entries = _readNegotiatedEntriesRaw(prefs, now: currentTime);
    final key = OpenAiCompatibleProvider.negotiationKey(baseUrl, model);
    entries[key] = (protocol: protocol, ts: currentTime.millisecondsSinceEpoch);

    final sorted = entries.entries.toList(growable: false)
      ..sort((a, b) => b.value.ts.compareTo(a.value.ts));
    final kept = sorted.take(maxNegotiatedProtocolEntries);
    final encoded = <String, Map<String, Object>>{
      for (final e in kept)
        e.key: <String, Object>{'p': e.value.protocol.name, 'ts': e.value.ts},
    };
    await prefs.setString(negotiatedProtocolsPrefKey, jsonEncode(encoded));
    return Map<String, LlmResolvedProtocol>.unmodifiable({
      for (final e in kept) e.key: e.value.protocol,
    });
  }

  static Future<Map<String, LlmResolvedProtocol>> deleteNegotiatedProtocol(
    SharedPreferences prefs, {
    required String baseUrl,
    required String model,
    DateTime? now,
  }) async {
    final currentTime = now ?? DateTime.now();
    final entries = _readNegotiatedEntriesRaw(prefs, now: currentTime);
    final key = OpenAiCompatibleProvider.negotiationKey(baseUrl, model);
    if (entries.remove(key) != null) {
      if (entries.isEmpty) {
        await prefs.remove(negotiatedProtocolsPrefKey);
      } else {
        final encoded = <String, Map<String, Object>>{
          for (final e in entries.entries)
            e.key: <String, Object>{
              'p': e.value.protocol.name,
              'ts': e.value.ts,
            },
        };
        await prefs.setString(negotiatedProtocolsPrefKey, jsonEncode(encoded));
      }
    }
    return Map<String, LlmResolvedProtocol>.unmodifiable({
      for (final e in entries.entries) e.key: e.value.protocol,
    });
  }

  static const _visionKey = 'llmNegotiatedVision';
  Map<String, int> _readVision() {
    try {
      final map =
          jsonDecode(prefs.getString(_visionKey) ?? '{}')
              as Map<String, dynamic>;
      return {
        for (final e in map.entries)
          if (e.value is int &&
              (e.value as int) > _clock().millisecondsSinceEpoch)
            e.key: e.value as int,
      };
    } on Object {
      return {};
    }
  }

  Future<void> recordVision(String url, String model, bool supported) async {
    final key = OpenAiCompatibleProvider.negotiationKey(url, model);
    final updated = _readVision()..remove(key);
    if (!supported) {
      updated[key] = _clock().add(negotiatedProtocolTtl).millisecondsSinceEpoch;
    }
    while (updated.length > maxNegotiatedProtocolEntries) {
      updated.remove(updated.keys.first);
    }
    state = state.copyWith(visionExpiry: updated);
    await prefs.setString(_visionKey, jsonEncode(updated));
  }

  Future<void> recordNegotiatedProtocol(
    String baseUrl,
    String model,
    LlmResolvedProtocol protocol,
  ) async {
    final updated = await writeNegotiatedProtocol(
      prefs,
      baseUrl: baseUrl,
      model: model,
      protocol: protocol,
      now: _clock(),
    );
    state = state.copyWith(negotiatedProtocols: updated);
  }

  Future<void> clearNegotiatedProtocol(String baseUrl, String model) async {
    final updated = await deleteNegotiatedProtocol(
      prefs,
      baseUrl: baseUrl,
      model: model,
      now: _clock(),
    );
    state = state.copyWith(negotiatedProtocols: updated);
  }

  @override
  AppSettings build() => _loadSync();

  static DejavuThemePreference parseThemePreference(String? raw) {
    return switch (raw) {
      'xuanPaper' || 'paper' => DejavuThemePreference.xuanPaper,
      'songYan' => DejavuThemePreference.songYan,
      'xuanQi' || 'obsidian' => DejavuThemePreference.xuanQi,
      'system' || null || _ => DejavuThemePreference.system,
    };
  }

  Map<String, ModelPricing> _readPrices(String name) {
    final prices = <String, ModelPricing>{};
    try {
      final data =
          jsonDecode(prefs.getString(name) ?? '{}') as Map<String, dynamic>;
      for (final e in data.entries) {
        try {
          prices[e.key] = ModelPricing.fromJson(
            e.value as Map<String, dynamic>,
          );
        } catch (_) {
          continue;
        }
      }
    } catch (_) {
      return {};
    }
    return prices;
  }

  // Keep just the date label available in the budget editor. Neither startup
  // nor reading the ledger requires the catalog file.
  CatalogStamp? _readCatalogStamp() {
    final dates = prefs.getStringList('priceCatalogDates');
    if (dates == null || dates.isEmpty) return null;
    final time = int.tryParse(dates.first);
    if (time == null) return null;
    return (
      syncedAtMs: time,
      snapshotAtMs: dates.length > 1 ? int.tryParse(dates[1]) : null,
    );
  }

  Future<ModelsDevCatalog?> readPriceCatalog() async => _catalogFile?.read();

  // Serialize changes to the same saved quotes. Never let a slow file read
  // publish an older model or overwrite a manual edit.
  Future<T> _withPriceWrite<T>(Future<T> Function() change) {
    final result = _pendingPrices.then((_) => change());
    _pendingPrices = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  String? _providerFor(String endpoint) {
    if (normalizePricingEndpoint(state.llmBaseUrl) == endpoint) {
      return state.llmPresetId;
    }
    return LlmEndpointPreset.all
        .where(
          (p) =>
              p.baseUrl.isNotEmpty &&
              normalizePricingEndpoint(p.baseUrl) == endpoint,
        )
        .firstOrNull
        ?.id;
  }

  Future<void> _savePrices(Map<String, ModelPricing> prices) async {
    if (!await prefs.setString('modelPricingOverrides', jsonEncode(prices))) {
      throw const LlmOtherException('模型单价保存失败');
    }
  }

  Map<String, ModelPricing> _refreshCatalogPrices(ModelsDevCatalog catalog) {
    final prices = {...state.modelPricingOverrides};
    final keys = {
      for (final e in prices.entries)
        if (e.value.source == ModelPricingSource.modelsDev && !e.value.locked)
          e.key,
      if (state.llmBaseUrl.trim().isNotEmpty &&
          state.llmModel.trim().isNotEmpty)
        modelPricingKey(state.llmBaseUrl, state.llmModel),
    };
    for (final key in keys) {
      final old = prices[key];
      if (old != null &&
          (old.locked || old.source != ModelPricingSource.modelsDev)) {
        continue;
      }
      if (state.endpointPricing.containsKey(key)) continue;
      final split = key.indexOf('|');
      if (split < 1) continue;
      final endpoint = key.substring(0, split);
      final provider = _providerFor(endpoint);
      if (isLocalFreeEndpoint(endpoint, providerId: provider)) continue;
      final price = catalog.match(
        baseUrl: endpoint,
        providerId: provider,
        modelId: key.substring(split + 1),
      );
      // Missing or ambiguous matches never erase an existing quote.
      if (price != null) prices[key] = price;
    }
    return prices;
  }

  Future<void> saveCatalog(
    ModelsDevCatalog catalog, {
    LlmCancelToken? cancelToken,
  }) => _withPriceWrite(() async {
    final file = _catalogFile;
    if (file == null) throw const LlmOtherException('价格目录存储不可用');
    final old = state.modelPricingOverrides;
    Map<String, ModelPricing>? changed;
    try {
      await file.replace(
        catalog,
        cancelToken: cancelToken,
        beforeCommit: (prepared) async {
          final prices = _refreshCatalogPrices(prepared);
          changed = prices;
          await _savePrices(prices);
        },
      );
    } catch (error) {
      if (changed != null) await _savePrices(old);
      if (error is LlmCancelledException) rethrow;
      throw const LlmOtherException('价格目录保存失败');
    }
    final stamp = (
      syncedAtMs: catalog.syncedAtMs,
      snapshotAtMs: catalog.snapshotAtMs,
    );
    if (ref.mounted) {
      state = state.copyWith(
        modelPricingOverrides: changed,
        catalogStamp: stamp,
      );
    }
    try {
      await prefs.setStringList('priceCatalogDates', [
        '${stamp.syncedAtMs}',
        if (stamp.snapshotAtMs != null) '${stamp.snapshotAtMs}',
      ]);
    } on Exception {
      // The display label is optional. The catalog and prices already committed.
    }
  });

  Future<void> saveEndpointPrices(
    String baseUrl,
    Map<String, ModelPricing> entries,
  ) => _withPriceWrite(() async {
    if (entries.isEmpty) return;
    // Store a second quote only while a lock hides the native price.
    final native = {...state.endpointPricing};
    final prices = {...state.modelPricingOverrides};
    for (final entry in entries.entries) {
      final key = modelPricingKey(baseUrl, entry.key);
      if (prices[key]?.locked == true) {
        native[key] = entry.value;
      } else {
        prices[key] = entry.value;
      }
    }
    state = state.copyWith(
      endpointPricing: native,
      modelPricingOverrides: prices,
    );
    await Future.wait([
      prefs.setString('endpointPricing', jsonEncode(native)),
      prefs.setString('modelPricingOverrides', jsonEncode(prices)),
    ]);
  });

  Future<void> setModelPricing(
    String endpoint,
    String model,
    ModelPricing? price,
  ) => _withPriceWrite(() async {
    if (model.trim().isEmpty || endpoint.trim().isEmpty) return;
    final key = modelPricingKey(endpoint, model);
    final prices = {...state.modelPricingOverrides};
    final native = {...state.endpointPricing};
    final old = prices[key];
    if (price == null) {
      prices.remove(key);
      final provider = _providerFor(normalizePricingEndpoint(endpoint));
      final nativePrice = native.remove(key);
      if (nativePrice != null) {
        prices[key] = nativePrice;
      } else if (!isLocalFreeEndpoint(endpoint, providerId: provider)) {
        final price = (await readPriceCatalog())?.match(
          baseUrl: endpoint,
          providerId: provider,
          modelId: model,
        );
        if (price != null) prices[key] = price;
      }
    } else {
      if (old?.source == ModelPricingSource.endpointNative) native[key] = old!;
      prices[key] = price.withLock();
    }
    state = state.copyWith(
      modelPricingOverrides: prices,
      endpointPricing: native,
    );
    await Future.wait([
      prefs.setString('modelPricingOverrides', jsonEncode(prices)),
      prefs.setString('endpointPricing', jsonEncode(native)),
    ]);
  });

  Future<void> setGuardrails({
    BudgetGuardrailMode? mode,
    double? dailyCost,
    double? monthlyCost,
    int? dailyTokens,
    int? monthlyTokens,
  }) async {
    state = state.copyWith(
      budgetGuardrailMode: mode,
      dailyCostLimit: dailyCost,
      monthlyCostLimit: monthlyCost,
      dailyTokenLimit: dailyTokens,
      monthlyTokenLimit: monthlyTokens,
    );
    await Future.wait([
      if (mode != null) prefs.setString('budgetGuardrailMode', mode.name),
      if (dailyCost != null) prefs.setDouble('dailyCostLimit', dailyCost),
      if (monthlyCost != null) prefs.setDouble('monthlyCostLimit', monthlyCost),
      if (dailyTokens != null) prefs.setInt('dailyTokenLimit', dailyTokens),
      if (monthlyTokens != null)
        prefs.setInt('monthlyTokenLimit', monthlyTokens),
    ]);
  }

  AppSettings _loadSync() {
    final prices = _readPrices('modelPricingOverrides');
    var cutoff = prefs.getInt('legacyPricingUntilMs');
    if (cutoff == null &&
        (prefs.containsKey('inputPricePerMillion') ||
            prefs.containsKey('outputPricePerMillion'))) {
      cutoff = _clock().millisecondsSinceEpoch;
      final model = prefs.getString('llmModel') ?? '';
      final url = prefs.getString('llmBaseUrl') ?? 'https://api.openai.com/v1';
      if (model.isNotEmpty && !isLocalFreeEndpoint(url)) {
        prices.putIfAbsent(
          modelPricingKey(url, model),
          () => ModelPricing(
            currency: PricingCurrency.usd,
            inputPerMillion: prefs.getDouble('inputPricePerMillion') ?? 0,
            outputPerMillion: prefs.getDouble('outputPricePerMillion') ?? 0,
            source: ModelPricingSource.manual,
            locked: true,
          ),
        );
        unawaited(prefs.setString('modelPricingOverrides', jsonEncode(prices)));
      }
      unawaited(prefs.setInt('legacyPricingUntilMs', cutoff));
    }
    final themePref = parseThemePreference(prefs.getString('themePreference'));
    final mode =
        SecretFallbackMode.values
            .where((m) => m.name == prefs.getString(_modePreference))
            .firstOrNull ??
        SecretFallbackMode.secure;
    _selectSecretStore(mode);
    final contextWindow = (prefs.getInt('contextWindow') ?? 128000).clamp(
      4000,
      1000000,
    );
    return AppSettings(
      developerDebugEnabled: prefs.getBool('developerDebugEnabled') ?? false,
      debugHudEnabled: prefs.getBool('debugHudEnabled') ?? false,
      secretFallbackMode: mode,
      themePreference: themePref,
      bodyFontSize: (prefs.getDouble('bodyFontSize') ?? 15.5).clamp(14.0, 19.0),
      readingRhythm: DejavuReadingRhythm.values.firstWhere(
        (rhythm) => rhythm.name == prefs.get('readingRhythm'),
        orElse: () => DejavuReadingRhythm.standard,
      ),
      dimImagesInDarkMode: prefs.get('dimImagesInDarkMode') != false,
      mergeConsecutiveImages: prefs.get('mergeConsecutiveImages') != false,
      autoFullImageMode: AutoFullImageMode.values.firstWhere(
        (mode) => mode.name == prefs.get('autoFullImageMode'),
        orElse: () => AutoFullImageMode.wifiOrEthernet,
      ),
      useSerifHeadings: prefs.getBool('useSerifHeadings') ?? true,
      readerMinimapEnabled: prefs.getBool('readerMinimapEnabled') ?? true,
      readerMinimapDesktopMode: ReaderMinimapDesktopMode.values.firstWhere(
        (m) => m.name == prefs.getString('readerMinimapDesktopMode'),
        orElse: () => ReaderMinimapDesktopMode.always,
      ),
      readerMinimapDwellPrefetch:
          prefs.getBool('readerMinimapDwellPrefetch') ?? true,
      tradeExtensionEnabled: tradeExtensionPreference(prefs),
      feedGistEnabled: prefs.getBool('dejavu_feed_gist_enabled') ?? false,
      resumeReadingPosition: prefs.getBool('resumeReadingPosition') ?? true,
      readerInlineNoteDisplayMode: ReaderInlineNoteDisplayMode.values
          .firstWhere(
            (m) => m.name == prefs.getString('readerInlineNoteDisplayMode'),
            orElse: () => ReaderInlineNoteDisplayMode.hidden,
          ),
      lastHighlightColorKey: prefs.getString('lastHighlightColorKey') ?? 'c2',
      masterPaneWidth: (prefs.getDouble('masterPaneWidth') ?? 384).clamp(
        320.0,
        480.0,
      ),
      aiPaneWidth: (prefs.getDouble('aiPaneWidth') ?? 392).clamp(340.0, 460.0),
      aiEnabled: prefs.getBool('aiEnabled') ?? true,
      threadSummaryEnabled: prefs.getBool('threadSummaryEnabled') ?? true,
      llmPresetId: prefs.getString('llmPresetId') ?? 'openai',
      llmBaseUrl: prefs.getString('llmBaseUrl') ?? 'https://api.openai.com/v1',
      llmModel: prefs.getString('llmModel') ?? '',
      llmApiMode: LlmApiMode.values.firstWhere(
        (m) => m.name == prefs.getString('llmApiMode'),
        orElse: () => LlmApiMode.auto,
      ),
      llmReasoningEffort: LlmReasoningEffort.values.firstWhere(
        (e) => e.name == prefs.getString('llmReasoningEffort'),
        orElse: () => AppSettings.defaultReasoningEffort,
      ),
      visionExpiry: _readVision(),
      negotiatedProtocols: readNegotiatedProtocols(prefs, now: _clock()),
      contextWindow: contextWindow,
      maxOutputTokens:
          (prefs.getInt('maxOutputTokens') ??
                  AiBudgetConfig.defaultMaxOutputTokens)
              .clamp(
                AppSettings.minimumOutputTokens,
                AppSettings.maximumOutputTokens(contextWindow),
              ),
      legacyUntilMs: cutoff,
      modelPricingOverrides: prices,
      endpointPricing: _readPrices('endpointPricing'),
      catalogStamp: _readCatalogStamp(),
      budgetGuardrailMode: switch (prefs.getString('budgetGuardrailMode')) {
        'cost' => BudgetGuardrailMode.cost,
        'tokens' => BudgetGuardrailMode.tokens,
        _ => null,
      },
      dailyCostLimit: prefs.getDouble('dailyCostLimit') ?? 0,
      monthlyCostLimit: prefs.getDouble('monthlyCostLimit'),
      dailyTokenLimit:
          prefs.getInt('dailyTokenLimit') ?? AppSettings.defaultDailyTokens,
      monthlyTokenLimit:
          prefs.getInt('monthlyTokenLimit') ?? AppSettings.defaultMonthlyTokens,
      inputPricePerMillion: prefs.getDouble('inputPricePerMillion'),
      outputPricePerMillion: prefs.getDouble('outputPricePerMillion'),
      webSearchMode: AiWebSearchMode.values.firstWhere(
        (m) => m.name == prefs.getString('aiWebSearchMode'),
        orElse: () => AiWebSearchMode.auto,
      ),
      searxngUrl: prefs.getString('aiSearxngUrl') ?? '',
      allowJinaReader: prefs.getBool('aiAllowJinaReader') ?? false,
      lastExternalAiPackage: prefs.getString('lastExternalAiPackage') ?? '',
      lastExternalAiName: prefs.getString('lastExternalAiName') ?? '',
      aiSearchIncludeRemote: prefs.getBool('aiSearchIncludeRemote') ?? false,
      enabledRootBoardsBySite: readEnabledRootBoards(prefs),
    );
  }

  Future<void> setDeveloperDebug(bool enabled) async {
    state = state.copyWith(
      developerDebugEnabled: enabled,
      debugHudEnabled: enabled ? null : false,
    );
    await Future.wait([
      prefs.setBool('developerDebugEnabled', enabled),
      if (!enabled) prefs.setBool('debugHudEnabled', false),
    ]);
  }

  Future<void> setDebugHud(bool enabled) async {
    state = state.copyWith(debugHudEnabled: enabled);
    await prefs.setBool('debugHudEnabled', enabled);
  }

  Future<void> loadSecret() async {
    // Legacy Linux profiles recorded the user's explicit file fallback only
    // through the private file itself. Give a working keyring precedence.
    String? key;
    var unavailable = false;
    try {
      key = await _secretStore.readApiKey();
    } on SecureStorageUnavailableException {
      unavailable = true;
    }
    if ((key == null || key.isEmpty) &&
        Platform.isLinux &&
        supportDirPath != null &&
        state.secretFallbackMode == SecretFallbackMode.secure &&
        !prefs.containsKey(_modePreference)) {
      final legacy = File0600SecretStore(supportDirPath!);
      if (await legacy.hasPrivateFile()) {
        final saved = await legacy.readApiKey();
        if (saved != null && saved.isNotEmpty) {
          _secretStore = legacy;
          state = state.copyWith(
            apiKey: saved,
            secureStorageFailed: false,
            secretFallbackMode: SecretFallbackMode.file0600,
          );
          await prefs.setString(
            _modePreference,
            SecretFallbackMode.file0600.name,
          );
          return;
        }
      }
    }
    state = state.copyWith(apiKey: key ?? '', secureStorageFailed: unavailable);
  }

  void _selectSecretStore(SecretFallbackMode mode) {
    switch (mode) {
      case SecretFallbackMode.secure:
        _secretStore = _initialSecretStore;
      case SecretFallbackMode.memoryOnly:
        _secretStore = MemorySecretStore();
      case SecretFallbackMode.file0600:
        if (supportDirPath != null) {
          _secretStore = File0600SecretStore(supportDirPath!);
        }
    }
  }

  Future<void> switchSecretFallback(SecretFallbackMode mode) async {
    _selectSecretStore(mode);
    await prefs.setString(_modePreference, mode.name);
    state = state.copyWith(
      secretFallbackMode: mode,
      secureStorageFailed: false,
    );
    await loadSecret();
  }

  Future<void> updateAppearance({
    DejavuThemePreference? themePreference,
    double? bodyFontSize,
    DejavuReadingRhythm? readingRhythm,
    bool? dimImagesInDarkMode,
    bool? mergeConsecutiveImages,
    AutoFullImageMode? autoFullImageMode,
    bool? useSerifHeadings,
    bool? readerMinimapEnabled,
    ReaderMinimapDesktopMode? readerMinimapDesktopMode,
    bool? readerMinimapDwellPrefetch,
    ReaderInlineNoteDisplayMode? readerInlineNoteDisplayMode,
  }) async {
    final next = state.copyWith(
      themePreference: themePreference,
      bodyFontSize: bodyFontSize?.clamp(14.0, 19.0),
      readingRhythm: readingRhythm,
      dimImagesInDarkMode: dimImagesInDarkMode,
      mergeConsecutiveImages: mergeConsecutiveImages,
      autoFullImageMode: autoFullImageMode,
      useSerifHeadings: useSerifHeadings,
      readerMinimapEnabled: readerMinimapEnabled,
      readerMinimapDesktopMode: readerMinimapDesktopMode,
      readerMinimapDwellPrefetch: readerMinimapDwellPrefetch,
      readerInlineNoteDisplayMode: readerInlineNoteDisplayMode,
    );
    state = next;
    await Future.wait([
      if (themePreference != null)
        prefs.setString('themePreference', themePreference.name),
      if (bodyFontSize != null)
        prefs.setDouble('bodyFontSize', next.bodyFontSize),
      if (useSerifHeadings != null)
        prefs.setBool('useSerifHeadings', useSerifHeadings),
      if (readerMinimapEnabled != null)
        prefs.setBool('readerMinimapEnabled', readerMinimapEnabled),
      if (readerMinimapDesktopMode != null)
        prefs.setString(
          'readerMinimapDesktopMode',
          readerMinimapDesktopMode.name,
        ),
      if (readerMinimapDwellPrefetch != null)
        prefs.setBool('readerMinimapDwellPrefetch', readerMinimapDwellPrefetch),
      if (readerInlineNoteDisplayMode != null)
        prefs.setString(
          'readerInlineNoteDisplayMode',
          readerInlineNoteDisplayMode.name,
        ),
      if (readingRhythm != null)
        prefs.setString('readingRhythm', readingRhythm.name),
      if (dimImagesInDarkMode != null)
        prefs.setBool('dimImagesInDarkMode', dimImagesInDarkMode),
      if (mergeConsecutiveImages != null)
        prefs.setBool('mergeConsecutiveImages', mergeConsecutiveImages),
      if (autoFullImageMode != null)
        prefs.setString('autoFullImageMode', autoFullImageMode.name),
    ]);
  }

  Future<void> setTradeExtensionEnabled(bool enabled) async {
    state = state.copyWith(tradeExtensionEnabled: enabled);
    await prefs.setBool('tradeExtensionEnabled', enabled);
  }

  Future<void> toggleFeedGistEnabled() =>
      setFeedGistEnabled(!state.feedGistEnabled);

  Future<void> setFeedGistEnabled(bool enabled) async {
    state = state.copyWith(feedGistEnabled: enabled);
    await prefs.setBool('dejavu_feed_gist_enabled', enabled);
  }

  Future<void> setResumeReadingPosition(bool enabled) async {
    state = state.copyWith(resumeReadingPosition: enabled);
    await prefs.setBool('resumeReadingPosition', enabled);
  }

  Future<void> setReaderInlineNoteDisplayMode(
    ReaderInlineNoteDisplayMode mode,
  ) async {
    state = state.copyWith(readerInlineNoteDisplayMode: mode);
    await prefs.setString('readerInlineNoteDisplayMode', mode.name);
  }

  Future<void> setLastHighlightColorKey(String colorKey) async {
    state = state.copyWith(lastHighlightColorKey: colorKey);
    await prefs.setString('lastHighlightColorKey', colorKey);
  }

  Future<void> setAiEnabled(bool enabled) async {
    state = state.copyWith(aiEnabled: enabled);
    await prefs.setBool('aiEnabled', enabled);
  }

  /// Legacy `aiUserInterests` text retained only for one-time migration into
  /// `ReaderMemoryProfile.pinnedInterests`.
  String get legacyAiUserInterests => prefs.getString('aiUserInterests') ?? '';

  Future<void> clearLegacyAiUserInterests() async {
    await prefs.remove('aiUserInterests');
  }

  Future<void> setLastExternalAiTarget({
    required String packageName,
    required String displayName,
  }) async {
    final pkg = packageName.trim();
    final name = displayName.trim();
    state = state.copyWith(
      lastExternalAiPackage: pkg,
      lastExternalAiName: name,
    );
    await prefs.setString('lastExternalAiPackage', pkg);
    await prefs.setString('lastExternalAiName', name);
  }

  Future<void> updateBudgetAndPricing({
    required int dailyTokenLimit,
    required int monthlyTokenLimit,
    double? inputPricePerMillion,
    double? outputPricePerMillion,
  }) async {
    final safeDaily = dailyTokenLimit < 0 ? 0 : dailyTokenLimit;
    final safeMonthly = monthlyTokenLimit < 0 ? 0 : monthlyTokenLimit;
    state = state.copyWith(
      dailyTokenLimit: safeDaily,
      monthlyTokenLimit: safeMonthly,
      inputPricePerMillion: inputPricePerMillion,
      clearInputPrice: inputPricePerMillion == null,
      outputPricePerMillion: outputPricePerMillion,
      clearOutputPrice: outputPricePerMillion == null,
    );
    await prefs.setInt('dailyTokenLimit', safeDaily);
    await prefs.setInt('monthlyTokenLimit', safeMonthly);
    if (inputPricePerMillion != null) {
      await prefs.setDouble('inputPricePerMillion', inputPricePerMillion);
    } else {
      await prefs.remove('inputPricePerMillion');
    }
    if (outputPricePerMillion != null) {
      await prefs.setDouble('outputPricePerMillion', outputPricePerMillion);
    } else {
      await prefs.remove('outputPricePerMillion');
    }
  }

  Future<void> toggleThemeQuick({bool? currentlyDark}) async {
    final next = switch (state.themePreference) {
      DejavuThemePreference.xuanPaper => DejavuThemePreference.songYan,
      DejavuThemePreference.songYan => DejavuThemePreference.xuanQi,
      DejavuThemePreference.xuanQi => DejavuThemePreference.xuanPaper,
      DejavuThemePreference.system =>
        (currentlyDark ?? false)
            ? DejavuThemePreference.xuanPaper
            : DejavuThemePreference.xuanQi,
    };
    await updateAppearance(themePreference: next);
  }

  Future<void> setAiSearchIncludeRemote(bool enabled) async {
    if (state.aiSearchIncludeRemote == enabled) return;
    state = state.copyWith(aiSearchIncludeRemote: enabled);
    await prefs.setBool('aiSearchIncludeRemote', enabled);
  }

  Future<void> _persistEnabledRootBoards(
    Map<String, List<String>> nextMap,
  ) async {
    final encoded = <String, List<String>>{
      for (final e in nextMap.entries) e.key: List<String>.of(e.value),
    };
    await prefs.setString(enabledRootBoardsPrefKey, jsonEncode(encoded));
  }

  /// Enables or disables a root board for [siteId].
  ///
  /// Refuses to disable the last remaining enabled root board and returns
  /// `false` so callers can provide gentle haptic/visual feedback.
  Future<bool> setBoardEnabled(
    String siteId,
    String boardId,
    bool enabled,
    BoardCatalog catalog,
  ) async {
    final roots = catalog.roots;
    if (roots.isEmpty) return false;
    final validIds = <String>{for (final b in roots) b.id};
    if (!validIds.contains(boardId)) return false;
    final current = state
        .resolveVisibleRootBoards(catalog, siteId)
        .map((b) => b.id)
        .toList();
    if (enabled) {
      if (current.contains(boardId)) return true;
      current.add(boardId);
    } else {
      if (!current.contains(boardId)) return true;
      if (current.length <= 1) return false;
      current.remove(boardId);
    }
    final nextMap = Map<String, List<String>>.of(state.enabledRootBoardsBySite)
      ..[siteId] = List<String>.unmodifiable(current);
    final frozen = Map<String, List<String>>.unmodifiable(nextMap);
    state = state.copyWith(enabledRootBoardsBySite: frozen);
    await _persistEnabledRootBoards(frozen);
    return true;
  }

  /// Persists a new ordering of enabled root boards for [siteId].
  /// The first board becomes the cold-start default entry board.
  Future<void> reorderEnabledBoards(
    String siteId,
    List<String> orderedIds,
    BoardCatalog catalog,
  ) async {
    final validIds = <String>{for (final b in catalog.roots) b.id};
    final cleaned = <String>[];
    final seen = <String>{};
    for (final raw in orderedIds) {
      final id = raw.trim();
      if (validIds.contains(id) && seen.add(id)) {
        cleaned.add(id);
      }
    }
    if (cleaned.isEmpty) return;
    final nextMap = Map<String, List<String>>.of(state.enabledRootBoardsBySite)
      ..[siteId] = List<String>.unmodifiable(cleaned);
    final frozen = Map<String, List<String>>.unmodifiable(nextMap);
    state = state.copyWith(enabledRootBoardsBySite: frozen);
    await _persistEnabledRootBoards(frozen);
  }

  Future<void> updatePaneWidths({double? masterWidth, double? aiWidth}) async {
    final next = state.copyWith(
      masterPaneWidth: masterWidth?.clamp(320.0, 480.0),
      aiPaneWidth: aiWidth?.clamp(340.0, 460.0),
    );
    final masterChanged = next.masterPaneWidth != state.masterPaneWidth;
    final aiChanged = next.aiPaneWidth != state.aiPaneWidth;
    if (!masterChanged && !aiChanged) return;
    state = next;
    if (masterChanged) {
      await prefs.setDouble('masterPaneWidth', next.masterPaneWidth);
    }
    if (aiChanged) await prefs.setDouble('aiPaneWidth', next.aiPaneWidth);
  }

  /// Persists non-secret LLM config first, then writes API key to active [SecretStore].
  Future<bool> saveLlmConfig({
    required bool aiEnabled,
    required bool threadSummaryEnabled,
    required String presetId,
    required String baseUrl,
    required String model,
    required int contextWindow,
    required int maxOutputTokens,
    required int dailyTokenLimit,
    required int monthlyTokenLimit,
    double? inputPricePerMillion,
    double? outputPricePerMillion,
    LlmApiMode? llmApiMode,
    LlmReasoningEffort? llmReasoningEffort,
    AiWebSearchMode? webSearchMode,
    String? searxngUrl,
    bool? allowJinaReader,
    String? lastExternalAiPackage,
    String? lastExternalAiName,
    String? apiKey,
  }) => _withPriceWrite(() async {
    final window = contextWindow.clamp(4000, 1000000);
    final trimmedUrl = baseUrl.trim();
    final trimmedModel = model.trim();
    Map<String, ModelPricing>? newPrices;
    final changedModel =
        state.llmPresetId != presetId ||
        modelPricingKey(state.llmBaseUrl, state.llmModel) !=
            modelPricingKey(trimmedUrl, trimmedModel);
    if (changedModel &&
        trimmedUrl.isNotEmpty &&
        trimmedModel.isNotEmpty &&
        state.pricingFor(trimmedUrl, trimmedModel, providerId: presetId) ==
            null) {
      final price = (await readPriceCatalog())?.match(
        baseUrl: trimmedUrl,
        providerId: presetId,
        modelId: trimmedModel,
      );
      if (price != null) {
        newPrices = {
          ...state.modelPricingOverrides,
          modelPricingKey(trimmedUrl, trimmedModel): price,
        };
        await _savePrices(newPrices);
      }
    }
    final next = state.copyWith(
      modelPricingOverrides: newPrices,
      aiEnabled: aiEnabled,
      threadSummaryEnabled: threadSummaryEnabled,
      llmPresetId: presetId,
      llmBaseUrl: trimmedUrl,
      llmModel: trimmedModel,
      llmApiMode: llmApiMode ?? state.llmApiMode,
      llmReasoningEffort: llmReasoningEffort ?? state.llmReasoningEffort,
      contextWindow: window,
      maxOutputTokens: maxOutputTokens.clamp(
        AppSettings.minimumOutputTokens,
        AppSettings.maximumOutputTokens(window),
      ),
      dailyTokenLimit: dailyTokenLimit < 0 ? 0 : dailyTokenLimit,
      monthlyTokenLimit: monthlyTokenLimit < 0 ? 0 : monthlyTokenLimit,
      inputPricePerMillion: inputPricePerMillion,
      clearInputPrice: inputPricePerMillion == null,
      outputPricePerMillion: outputPricePerMillion,
      clearOutputPrice: outputPricePerMillion == null,
      webSearchMode: webSearchMode ?? state.webSearchMode,
      searxngUrl: searxngUrl?.trim() ?? state.searxngUrl,
      allowJinaReader: allowJinaReader ?? state.allowJinaReader,
      apiKey: apiKey ?? state.apiKey,
    );
    state = next;

    await prefs.setInt('maxOutputTokens', next.maxOutputTokens);
    await prefs.setBool('aiEnabled', next.aiEnabled);
    await prefs.setBool('threadSummaryEnabled', next.threadSummaryEnabled);
    await prefs.setString('llmPresetId', next.llmPresetId);
    await prefs.setString('llmBaseUrl', next.llmBaseUrl);
    await prefs.setString('llmModel', next.llmModel);
    await prefs.setString('llmApiMode', next.llmApiMode.name);
    await prefs.setString('llmReasoningEffort', next.llmReasoningEffort.name);
    await prefs.setInt('contextWindow', next.contextWindow);
    await prefs.setInt('dailyTokenLimit', next.dailyTokenLimit);
    await prefs.setInt('monthlyTokenLimit', next.monthlyTokenLimit);
    await prefs.setString('aiWebSearchMode', next.webSearchMode.name);
    await prefs.setString('aiSearxngUrl', next.searxngUrl);
    await prefs.setBool('aiAllowJinaReader', next.allowJinaReader);
    if (next.inputPricePerMillion != null) {
      await prefs.setDouble('inputPricePerMillion', next.inputPricePerMillion!);
    } else {
      await prefs.remove('inputPricePerMillion');
    }
    if (next.outputPricePerMillion != null) {
      await prefs.setDouble(
        'outputPricePerMillion',
        next.outputPricePerMillion!,
      );
    } else {
      await prefs.remove('outputPricePerMillion');
    }

    if (apiKey != null) {
      try {
        await _secretStore.writeApiKey(apiKey.trim());
        state = state.copyWith(
          apiKey: apiKey.trim(),
          secureStorageFailed: false,
        );
        return true;
      } on SecureStorageUnavailableException {
        state = state.copyWith(secureStorageFailed: true);
        return false;
      }
    }
    return true;
  });
}
