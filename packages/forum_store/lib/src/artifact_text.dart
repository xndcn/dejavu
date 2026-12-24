import 'dart:convert';

import 'package:ai_core/ai_core.dart';

/// Inline sources such as `[T2#5楼]`. They mean nothing outside the page.
final _reference = RegExp(r'\[[TIRM]\d+(?:#\d+楼?)?\]');

/// The readable text of an AI document for local search: its [brief], then
/// everything the reader sees in the body, one item per line and the newest
/// edition first. A damaged payload leaves the brief.
String artifactText(String brief, String payloadJson) {
  final lines = <String>[brief];
  try {
    if (jsonDecode(payloadJson) case final Map<String, dynamic> json) {
      lines.addAll(_payload(LivingArtifactPayload.fromJson(json)));
    }
  } on Object {
    // Neither a broken payload nor an unknown older shape may end a search.
  }
  final seen = <String>{};
  return [
    for (final line in lines)
      if (line.replaceAll(_reference, '').trim() case final text
          when text.isNotEmpty && seen.add(text))
        text,
  ].join('\n');
}

List<String> _payload(LivingArtifactPayload payload) => [
  payload.summaryMd,
  payload.consensusMd,
  payload.minorityMd,
  for (final entry in payload.timelineEntries) entry.markdown,
  if (payload.catchup case final catchup?) ...[
    for (final edition in catchup.editions.reversed) ..._edition(edition),
    if (catchup.recap case final recap?) ..._recap(recap),
  ],
];

List<String> _edition(CatchupEdition edition) => [
  if (edition.brief case final brief?) ...[
    brief.pulse,
    for (final item in brief.followUpdates) '${item.title} ${item.update}',
    for (final story in brief.leadStories)
      [
        story.headline,
        story.prose,
        if (story.takeaway.isNotEmpty) story.takeaway,
        for (final side in story.sides) '${side.label} ${side.view}',
      ].join(' '),
    for (final item in brief.freshThreads) '${item.title} ${item.gist}',
    for (final item in brief.quickScan) '${item.title} ${item.oneLiner}',
    for (final item in brief.serendipity) '${item.title} ${item.angle}',
  ] else ...[
    // Editions from before the brief show cards instead.
    for (final topic in edition.topics) '${topic.headline} ${topic.reason}',
    for (final card in edition.cards)
      [
        card.title,
        ?card.gist,
        ?card.turn,
        for (final point in card.points) point.text,
      ].join(' '),
  ],
];

List<String> _recap(DayRecap recap) => [
  recap.dayLine,
  recap.journalTitle,
  recap.journalProse,
  for (final item in recap.readUpdates) '${item.title} ${item.after}',
  for (final item in recap.missed) '${item.title} ${item.why} ${item.angle}',
  for (final item in recap.tomorrow) '${item.title} ${item.text}',
];
