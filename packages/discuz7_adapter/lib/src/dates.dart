/// Parses Discuz! 7.2 date and datetime formats (months/days may be unpadded).
abstract final class DiscuzDates {
  static final RegExp _dateTimePattern = RegExp(
    r'(\d{4})-(\d{1,2})-(\d{1,2})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?',
  );
  static final RegExp _dateOnlyPattern = RegExp(r'(\d{4})-(\d{1,2})-(\d{1,2})');

  /// Discuz server times on 4D4Y are China Standard Time (UTC+8).
  static const Duration _forumOffset = Duration(hours: 8);

  /// Parses `YYYY-M-D H:MM[:SS]` into UTC [DateTime]. Returns null if unparseable.
  static DateTime? tryParseDateTime(String raw) {
    final match = _dateTimePattern.firstMatch(raw);
    if (match == null) return null;
    final year = int.tryParse(match.group(1)!);
    final month = int.tryParse(match.group(2)!);
    final day = int.tryParse(match.group(3)!);
    final hour = int.tryParse(match.group(4)!);
    final minute = int.tryParse(match.group(5)!);
    final second = match.group(6) == null ? 0 : int.tryParse(match.group(6)!);
    if (year == null ||
        month == null ||
        day == null ||
        hour == null ||
        minute == null ||
        second == null) {
      return null;
    }
    return DateTime.utc(
      year,
      month,
      day,
      hour,
      minute,
      second,
    ).subtract(_forumOffset);
  }

  /// Parses `YYYY-M-D` into a UTC midnight date marker (list createdDate has date precision only).
  static DateTime? tryParseDateOnly(String raw) {
    final match = _dateOnlyPattern.firstMatch(raw);
    if (match == null) return null;
    final year = int.tryParse(match.group(1)!);
    final month = int.tryParse(match.group(2)!);
    final day = int.tryParse(match.group(3)!);
    if (year == null || month == null || day == null) return null;
    return DateTime.utc(year, month, day);
  }
}
