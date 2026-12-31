// 推薦牌組跟上一次 Tier 表相比的變動，純 Dart。

enum TierChange { newDeck, up, down }

/// 沒有變動、或資料庫還沒有這個欄位時回傳 null。
TierChange? tierChangeOf(Map<String, dynamic> deck) => switch (deck['tier_change']) {
      'new' => TierChange.newDeck,
      'up' => TierChange.up,
      'down' => TierChange.down,
      _ => null,
    };

/// 有升降時是「Tier2.5 → Tier1」，其他情況就是目前的 Tier（沒有 Tier 時是空字串）。
String tierLabelOf(Map<String, dynamic> deck) {
  final tier = (deck['tier'] ?? '').toString();
  final previous = (deck['previous_tier'] ?? '').toString();
  final change = tierChangeOf(deck);
  final bool moved = change == TierChange.up || change == TierChange.down;
  return moved && previous.isNotEmpty && tier.isNotEmpty ? '$previous → $tier' : tier;
}

/// 清單裡最新的資料日期；都沒有時回傳 null。
DateTime? latestTierDate(List<Map<String, dynamic>> decks) {
  DateTime? latest;
  for (final deck in decks) {
    final date = DateTime.tryParse((deck['tier_as_of'] ?? '').toString());
    if (date != null && (latest == null || date.isAfter(latest))) latest = date;
  }
  return latest;
}
