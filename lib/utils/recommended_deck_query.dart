// 推薦牌組的搜尋與排序，純 Dart。推薦牌組頁跟對手牌組選單共用。

enum RecommendedDeckSort { tier, priceLow, priceHigh }

/// 比對用的文字：不分大小寫、全形英數符號視同半形（來源的牌組名混用「＆」跟「&」）。
String _normalize(String text) => String.fromCharCodes([
      for (final rune in text.trim().toLowerCase().runes)
        if (rune >= 0xFF01 && rune <= 0xFF5E)
          rune - 0xFEE0
        else if (rune == 0x3000) // 全形空白
          0x20
        else
          rune,
    ]).toLowerCase();

/// 用牌組名、系列名、系列代碼搜尋；[query] 是空白時回傳全部。
List<Map<String, dynamic>> searchRecommendedDecks(List<Map<String, dynamic>> decks, String query) {
  final normalized = _normalize(query);
  if (normalized.isEmpty) return decks;
  return decks.where((deck) {
    final series = deck['series'];
    return [deck['name'], series?['name_zh'], series?['series_code']]
        .any((text) => text != null && _normalize(text.toString()).contains(normalized));
  }).toList();
}

/// [RecommendedDeckSort.tier] 就是資料庫查回來的順序，直接回傳。
/// 依價格排序時，查不到價格（0）的不管升冪降冪都排最後；同價維持原本的 Tier 順序。
List<Map<String, dynamic>> sortRecommendedDecks(List<Map<String, dynamic>> decks, RecommendedDeckSort sort) {
  if (sort == RecommendedDeckSort.tier) return decks;
  num priceOf(Map<String, dynamic> deck) => (deck['total_price'] as num?) ?? 0;

  final indexed = decks.indexed.toList()
    ..sort((a, b) {
      final pa = priceOf(a.$2), pb = priceOf(b.$2);
      if ((pa <= 0) != (pb <= 0)) return pa <= 0 ? 1 : -1;
      final byPrice = sort == RecommendedDeckSort.priceLow ? pa.compareTo(pb) : pb.compareTo(pa);
      // List.sort 不保證穩定，同價時用原本的位置當第二排序鍵。
      return byPrice != 0 ? byPrice : a.$1 - b.$1;
    });
  return [for (final (_, deck) in indexed) deck];
}
