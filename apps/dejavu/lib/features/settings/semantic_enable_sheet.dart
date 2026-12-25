import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/semantic_service.dart';
import 'on_device_guide_sheet.dart';

/// How long a tap waits for the number of cached floors. While the database is
/// busy the card opens without it.
const _countPatience = Duration(milliseconds: 300);

/// Services with a card on its way, so that a second tap adds none.
final _opening = Expando<bool>();

/// Turns semantic search on. When a download is needed it first shows the same
/// card as the first-run guide, which then does not come up by itself again.
Future<void> enableSemanticSearch(
  BuildContext context,
  SemanticService service,
) async {
  if (_opening[service] ?? false) return;
  _opening[service] = true;
  int? floors;
  try {
    await service.initialized;
    if (!service.installed) {
      floors = await service.cachedFloors().timeout(
        _countPatience,
        onTimeout: () => null,
      );
    }
  } finally {
    _opening[service] = null;
  }
  if (!service.installed) {
    if (!context.mounted) return;
    unawaited(service.markGuidePromptSeen());
    final choice = await showOnDeviceGuideSheet(
      context: context,
      offer: (ocr: false, semantic: true),
      cachedFloors: floors,
      showSettingsLink: false,
    );
    if (choice == null || !choice.semantic) return;
  }
  unawaited(service.enable());
}
