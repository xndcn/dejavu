import 'board_catalog.dart';

/// Lightweight Buy & Sell trade signal extracted deterministically (0 tokens).
enum TradeKind { sell, buy, sold, trade }

final class TradeSignal {
  const TradeSignal({this.kind, this.priceText, this.isFreeShipping = false});

  final TradeKind? kind;
  final String? priceText;
  final bool isFreeShipping;

  bool get isEmpty => kind == null && priceText == null && !isFreeShipping;

  Map<String, Object?> toJson() => <String, Object?>{
    if (kind != null) 'kind': kind!.name,
    if (priceText != null) 'priceText': priceText,
    if (isFreeShipping) 'isFreeShipping': true,
  };

  factory TradeSignal.fromJson(Map<String, Object?> json) {
    final kindName = json['kind'] as String?;
    TradeKind? parsedKind;
    if (kindName != null) {
      for (final value in TradeKind.values) {
        if (value.name == kindName) {
          parsedKind = value;
          break;
        }
      }
    }
    return TradeSignal(
      kind: parsedKind,
      priceText: json['priceText'] as String?,
      isFreeShipping: json['isFreeShipping'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TradeSignal &&
      other.kind == kind &&
      other.priceText == priceText &&
      other.isFreeShipping == isFreeShipping;

  @override
  int get hashCode => Object.hash(kind, priceText, isFreeShipping);
}

/// Pure deterministic regex extractor for Buy & Sell thread titles.
abstract final class TradeSignalExtractor {
  static final RegExp _soldPattern = RegExp(r'(已出|已售|封贴|封帖|已收|撤出|出掉了|已出完)');
  static final RegExp _buyPattern = RegExp(r'(^|[\[【(\s])(收|求购|求收|求)');
  static final RegExp _sellPattern = RegExp(r'(^|[\[【(\s])(出|转|卖|包邮出|明盘)');
  static final RegExp _pricePattern = RegExp(
    r'(?:[¥￥]\s*(\d{2,6}(?:\.\d{1,2})?))|(?:(\d{2,6})\s*(?:元|块|rmb|RMB|包邮|顺丰))',
  );

  static TradeSignal? extract(String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return null;

    TradeKind? kind;
    if (_soldPattern.hasMatch(trimmed)) {
      kind = TradeKind.sold;
    } else if (_buyPattern.hasMatch(trimmed)) {
      kind = TradeKind.buy;
    } else if (_sellPattern.hasMatch(trimmed)) {
      kind = TradeKind.sell;
    }

    String? priceText;
    final priceMatch = _pricePattern.firstMatch(trimmed);
    if (priceMatch != null) {
      final rawAmount = priceMatch.group(1) ?? priceMatch.group(2);
      if (rawAmount != null) {
        priceText = '¥$rawAmount';
      }
    }

    final freeShipping = trimmed.contains('包邮');
    final signal = TradeSignal(
      kind: kind,
      priceText: priceText,
      isFreeShipping: freeShipping,
    );
    return signal.isEmpty ? null : signal;
  }
}

/// Compiled trade extension, activated by both user preference and site binding.
class TradeExtension {
  static const id = 'trade';
  const TradeExtension(this.catalog, {this.enabled = true});
  final BoardCatalog catalog;
  final bool enabled;
  bool applies(String? boardId) => enabled && catalog.supports(id, boardId);
  TradeSignal? signal(String boardId, String title, {TradeSignal? parsed}) =>
      applies(boardId) ? parsed ?? TradeSignalExtractor.extract(title) : null;
}
