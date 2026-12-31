import 'package:flutter_test/flutter_test.dart';
import 'package:ua_card_flutter/utils/owned_cards.dart';

void main() {
  CardNeed need(String number, int quantity, int price) => (cardNumber: number, quantity: quantity, price: price);

  test('算出已有張數、缺卡與補齊金額；多出來的不會抵別張', () {
    final o = ownershipOf([need('A', 4, 100), need('B', 4, 50), need('C', 2, 30)], {'A': 1, 'B': 9});
    expect((o.owned, o.total, o.missingPrice, o.unpricedMissing), (5, 10, 360, 0));
    expect(o.missing, {'A': 3, 'C': 2});
    expect(o.isComplete, isFalse);
  });

  test('同卡號的不同版本合併，缺的用最便宜的版本估價', () {
    final o = ownershipOf([need('A', 2, 5000), need('A', 2, 100)], {'A': 3});
    expect((o.owned, o.total, o.missingPrice), (3, 4, 100));
    // 其中一個版本查不到價格時，用查得到的那個
    expect(ownershipOf([need('A', 1, 0), need('A', 1, 80)], {}).missingPrice, 160);
  });

  test('查不到價格的缺卡另外計數', () {
    final o = ownershipOf([need('A', 2, 0), need('B', 1, 10)], {});
    expect((o.missingPrice, o.unpricedMissing), (10, 2));
  });

  test('清單的 card_needs 可來回轉換；沒有卡表時是 null', () {
    final deck = {'card_needs': encodeCardNeeds([need('A', 4, 100)])};
    expect(deckOwnershipOf(deck, {'A': 4})!.isComplete, isTrue);
    expect(deckOwnershipOf({'name': 'old cache'}, {}), isNull);
    expect(deckOwnershipOf({'card_needs': []}, {}), isNull);
  });

  test('這副我都有：補到需要的張數，原本更多的不減少', () {
    expect(ownWholeDeck([need('A', 4, 1), need('B', 2, 1), need('C', 1, 1)], {'A': 1, 'B': 7}), {'A': 4, 'C': 1});
  });
}
