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

  test('依價格排序：沒有價格的固定排最後，同價維持原順序，不改動原清單', () {
    final decks = [deck('none'), deck('b', price: 200), deck('zero', price: 0), deck('a', price: 100), deck('b2', price: 200)];
    expect(names(sortRecommendedDecks(decks, RecommendedDeckSort.priceLow)), ['a', 'b', 'b2', 'none', 'zero']);
    expect(names(sortRecommendedDecks(decks, RecommendedDeckSort.priceHigh)), ['b', 'b2', 'a', 'none', 'zero']);
    expect(names(sortRecommendedDecks(decks, RecommendedDeckSort.tier)), ['none', 'b', 'zero', 'a', 'b2']);
    expect(names(decks).first, 'none');
  });
}
