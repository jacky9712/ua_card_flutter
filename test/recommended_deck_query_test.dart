import 'package:flutter_test/flutter_test.dart';

import 'package:ua_card_flutter/utils/recommended_deck_query.dart';

void main() {
  Map<String, dynamic> deck(String name, {num? price, String? code}) =>
      {'name': name, 'total_price': price, 'series': code == null ? null : {'name_zh': null, 'series_code': code}};
  List<dynamic> names(List<Map<String, dynamic>> decks) => decks.map((d) => d['name']).toList();

  test('全形與半形符號、大小寫視為相同', () {
    final decks = [deck('ベアトリス＆スバル'), deck('恋次&ルキア'), deck('Fire bomber', code: 'UA38BT')];
    expect(names(searchRecommendedDecks(decks, '&')), ['ベアトリス＆スバル', '恋次&ルキア']);
    expect(names(searchRecommendedDecks(decks, '次＆ル')), ['恋次&ルキア']);
    expect(names(searchRecommendedDecks(decks, ' ＦＩＲＥ　B ')), ['Fire bomber']);
    expect(names(searchRecommendedDecks(decks, 'ua38')), ['Fire bomber']);
    expect(searchRecommendedDecks(decks, '  '), hasLength(3));
  });

  test('補齊最便宜：扣掉已有的卡再比，缺卡沒價格或沒卡表的排最後', () {
    Map<String, dynamic> withNeeds(String name, List<List<Object>> needs) => {'name': name, 'card_needs': needs};
    final decks = [
      deck('no list'),
      withNeeds('unpriced', [['X', 1, 0]]),
      withNeeds('expensive', [['A', 4, 1000]]),
      withNeeds('mid', [['B', 4, 100]]),
    ];
    expect(names(sortRecommendedDecks(decks, RecommendedDeckSort.completeLow)), ['mid', 'expensive', 'no list', 'unpriced']);
    expect(names(sortRecommendedDecks(decks, RecommendedDeckSort.completeLow, ownedCards: {'A': 4, 'X': 1})),
        ['unpriced', 'expensive', 'mid', 'no list']);
  });

  test('依價格排序：沒有價格的固定排最後，同價維持原順序，不改動原清單', () {
    final decks = [deck('none'), deck('b', price: 200), deck('zero', price: 0), deck('a', price: 100), deck('b2', price: 200)];
    expect(names(sortRecommendedDecks(decks, RecommendedDeckSort.priceLow)), ['a', 'b', 'b2', 'none', 'zero']);
    expect(names(sortRecommendedDecks(decks, RecommendedDeckSort.priceHigh)), ['b', 'b2', 'a', 'none', 'zero']);
    expect(names(sortRecommendedDecks(decks, RecommendedDeckSort.tier)), ['none', 'b', 'zero', 'a', 'b2']);
    expect(names(decks).first, 'none');
  });
}
