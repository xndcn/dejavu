/// Normalize a copy. Property names (including "type" and "items") are data,
/// so only visit schema positions, never enum values or instance examples.
Map<String, Object?> normalizeStrictJsonSchema(Map<String, Object?> schema) {
  final result = Map.of(schema);
  for (final key in [
    'properties',
    'definitions',
    r'$defs',
    'patternProperties',
  ]) {
    if (schema[key] case final Map<String, Object?> entries) {
      result[key] = entries.map(
        (name, child) => MapEntry(
          name,
          child is Map<String, Object?>
              ? normalizeStrictJsonSchema(child)
              : child,
        ),
      );
    }
  }
  for (final key in ['items', 'not', 'contains', 'if', 'then', 'else']) {
    if (schema[key] case final Map<String, Object?> child) {
      result[key] = normalizeStrictJsonSchema(child);
    }
  }
  for (final key in ['oneOf', 'allOf', 'anyOf', 'prefixItems']) {
    if (schema[key] case final List<Object?> children) {
      result[key] = [
        for (final child in children)
          child is Map<String, Object?>
              ? normalizeStrictJsonSchema(child)
              : child,
      ];
    }
  }
  final type = schema['type'];
  bool includes(String name) =>
      type == name || type is List && type.contains(name);
  if (includes('object')) {
    final properties =
        result['properties'] as Map<String, Object?>? ?? const {};
    result['properties'] = properties;
    result['required'] = properties.keys.toList();
    result['additionalProperties'] = false;
  }
  if (includes('array')) result['items'] ??= const <String, Object?>{};
  return result;
}

const _string = {'type': 'string'};
const _int = {'type': 'integer'};
const _bool = {'type': 'boolean'};
const _strings = {'type': 'array', 'items': _string};
Map<String, Object?> _object(Map<String, Object?> properties) =>
    normalizeStrictJsonSchema({'type': 'object', 'properties': properties});
Map<String, Object?> _rows(Map<String, Object?> properties) => {
  'type': 'array',
  'items': {'type': 'object', 'properties': properties},
};

final kComposerTitlesJsonSchema = _object({
  'titles': {
    ..._rows({'style': _string, 'title': _string}),
    'minItems': 3,
    'maxItems': 3,
  },
});

final kComposerDuplicateJsonSchema = _object({
  'has_duplicates': _bool,
  'verdict': _string,
  'matches': _rows({
    'ref': _string,
    'thread_id': _string,
    'title': _string,
    'reason': _string,
    'jump_floor': _int,
  }),
});

// Order follows PromptRegistry and the reading order of the live edition.
final kDailyBriefJsonSchema = _object({
  'pulse': _string,
  'follow_updates': _rows({
    'ref': _string,
    'update': _string,
    'jump_floor': _int,
  }),
  'quiet_follows': _strings,
  'lead_stories': _rows({
    'kicker': _string,
    'headline': _string,
    'tag': _string,
    'is_update': _bool,
    'threads': _strings,
    'prose': _string,
    'takeaway': _string,
    'sides': _rows({'label': _string, 'view': _string}),
    'picks': _rows({'ref': _string, 'label': _string, 'jump_floor': _int}),
  }),
  'fresh_threads': _rows({
    'ref': _string,
    'threads': _strings,
    'tag': _string,
    'gist': _string,
    'jump_floor': _int,
  }),
  'quick_scan': _rows({
    'ref': _string,
    'tag': _string,
    'one_liner': _string,
    'jump_floor': _int,
  }),
  'serendipity': _rows({
    'ref': _string,
    'threads': _strings,
    'angle': _string,
    'topic': _string,
    'why_outside': _string,
    'jump_floor': _int,
  }),
});

final kDayRecapJsonSchema = _object({
  'journal_title': _string,
  'journal_prose': _string,
  'day_line': _string,
  'closures': _rows({
    'ref': _string,
    'badge': _string,
    'verdict': _string,
    'conclusion': _string,
    'jump_floor': _int,
  }),
  'worth_picking_up': _rows({
    'ref': _string,
    'slot': _string,
    'evidence': _string,
    'reason': _string,
    'hook': _string,
    'jump_floor': {
      'type': ['integer', 'null'],
    },
  }),
  'tomorrow': _rows({'ref': _string, 'text': _string}),
  'dream_proposals': _rows({
    'action': _string,
    'label': _string,
    'because': _string,
    'ttl_days': _int,
  }),
});

final kDailyTriageJsonSchema = _object({
  'cards': _strings,
  'topics': _rows({
    'headline': _string,
    'threads': _strings,
    'reason': _string,
  }),
});

const _floors = {'type': 'array', 'items': _int};
final kDailyCardJsonSchema = _object({
  'verdict': _string,
  'gist': _string,
  'points': _rows({'text': _string, 'floors': _floors}),
  'positions': _rows({
    'stance': _string,
    'floors': _floors,
    'quote': _string,
    'minority': _bool,
  }),
  'turn': {
    'type': ['string', 'null'],
  },
  'jump_to': _int,
});

final kReaderMemoryDreamJsonSchema = _object({
  'summary_line': _string,
  'stable_interests': _rows({
    'topic': _string,
    'why': _string,
    'confidence': _string,
    'evidence': _strings,
  }),
  'active_quests': _rows({
    'quest': _string,
    'ttl_days': _int,
    'evidence': _strings,
  }),
  'exploration_edges': _rows({
    'direction': _string,
    'bridge': _string,
    'evidence': _strings,
  }),
  'mute_signals': _rows({
    'pattern': _string,
    'reason': _string,
    'evidence': _strings,
  }),
});
