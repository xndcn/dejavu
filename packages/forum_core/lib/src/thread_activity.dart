import 'models.dart';

/// Discuz list dates are UTC midnight markers for a calendar day. Other
/// timestamps represent instants and follow the local reading calendar.
String threadCreationDay(DateTime created) {
  final utc = created.toUtc();
  final date = utc.microsecondsSinceEpoch % Duration.microsecondsPerDay == 0
      ? utc
      : utc.toLocal();
  return date.toIso8601String().substring(0, 10);
}

/// Classifies an already active topic. The caller selects the comparison
/// window and supplies only evidence available in its current snapshot.
/// Null means there is no decisive evidence, including no comparable IDs.
bool? inferNewThread({
  required ThreadSummary thread,
  required bool knownBefore,
  required String? fromDay,
  required int? previousMaxTid,
  bool? firstPostInWindow,
  String? throughDay,
}) {
  if (firstPostInWindow != null) return firstPostInWindow;
  if (knownBefore) return false;
  if (fromDay != null && thread.createdDate.millisecondsSinceEpoch > 0) {
    final day = threadCreationDay(thread.createdDate);
    if (throughDay != null && day.compareTo(throughDay) > 0) return false;
    if (day != fromDay) return day.compareTo(fromDay) > 0;
  }
  final tid = int.tryParse(thread.id);
  if (previousMaxTid == null ||
      previousMaxTid <= 0 ||
      tid == null ||
      tid <= 0) {
    return null;
  }
  return tid > previousMaxTid;
}
