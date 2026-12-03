import 'package:forum_core/forum_core.dart';

import 'prompt_registry.dart';
import 'stores.dart';
import 'trade_intelligence.dart';

abstract interface class BoardAiExtension {
  String get id;
  bool get enabled;
  List<AiPromptDefinition> get prompts;
  List<String> starterQuestions(String? board);
  String evidence(ThreadSummary thread);
  String editionInstruction(AiPromptKey key, Iterable<EditionSource> sources);
  Set<String> get sectionTitles;
}

class BoardIntelligence {
  BoardIntelligence(this.catalog, List<BoardAiExtension> extensions)
    : extensions = List.unmodifiable(extensions),
      definitions = List.unmodifiable([
        ...PromptRegistry.generalDefinitions,
        for (final extension in extensions) ...extension.prompts,
      ]) {
    final ids = <String>{}, keys = <AiPromptKey>{}, modes = <SummaryMode>{};
    for (final extension in extensions) {
      if (!ids.add(extension.id)) {
        throw ArgumentError('重复的扩展 ID ${extension.id}');
      }
    }
    for (final def in definitions) {
      if (!keys.add(def.key)) throw ArgumentError('重复的提示词键 ${def.key.name}');
      final mode = def.summaryMode;
      if (mode != null && !modes.add(mode)) {
        throw ArgumentError('重复的摘要视角 ${mode.name}');
      }
    }
  }
  final BoardCatalog catalog;
  final List<BoardAiExtension> extensions;
  final List<AiPromptDefinition> definitions;
  Iterable<BoardAiExtension> get _enabled => extensions.where((e) => e.enabled);
  PromptRegistry prompts({
    PromptOverrideStore? store,
    String userInterests = '',
  }) => PromptRegistry(
    definitions: definitions,
    store: store,
    userInterests: userInterests,
  );

  List<AiPromptDefinition> get availablePrompts => [
    ...PromptRegistry.generalDefinitions,
    for (final extension in _enabled)
      if (catalog.bindings[extension.id]?.isNotEmpty == true)
        ...extension.prompts,
  ];

  List<SummaryMode> lenses(String? board) => [
    for (final def in PromptRegistry.generalDefinitions) ?def.summaryMode,
    for (final extension in _enabled)
      if (catalog.supports(extension.id, board))
        for (final def in extension.prompts) ?def.summaryMode,
  ];
  SummaryMode defaultLens(String? board) {
    final id = catalog.defaultLens(board);
    return lenses(board).where((mode) => mode.name == id).firstOrNull ??
        SummaryMode.standard;
  }

  List<String> starterQuestions(String? board) => [
    for (final extension in _enabled) ...extension.starterQuestions(board),
  ];
  String evidence(ThreadSummary thread) => [
    for (final extension in _enabled) extension.evidence(thread),
  ].where((s) => s.isNotEmpty).join(' ');
  String editionInstruction(AiPromptKey key, Iterable<EditionSource> sources) =>
      [
        for (final extension in _enabled)
          extension.editionInstruction(key, sources),
      ].where((s) => s.isNotEmpty).join('\n');
  Future<String> resolveEditionInstruction(
    AiPromptKey key,
    Iterable<EditionSource> sources,
    PromptRegistry prompts,
  ) async {
    final parts = <String>[];
    for (final extension in _enabled) {
      final text = extension is TradeIntelligence
          ? await extension.resolveEditionInstruction(key, sources, prompts)
          : extension.editionInstruction(key, sources);
      if (text.trim().isNotEmpty) parts.add(text.trim());
    }
    return parts.join(String.fromCharCode(10));
  }

  Set<String> get sectionTitles => {
    for (final extension in _enabled) ...extension.sectionTitles,
  };
}
