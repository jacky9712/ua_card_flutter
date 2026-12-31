// 持有張數與缺卡計算，純 Dart。
//
// 一律以卡號合計：同一個卡號有普通、平行等多個版本，組牌時哪個版本都能用。
import 'dart:math';

import '../models/ua_card.dart';

/// 每個卡號最多記錄幾張，跟資料庫的 check 一致。
const int maxOwnedCopies = 99;

/// 牌組需要的一種卡：[price] 是單價，查不到時是 0。
typedef CardNeed = ({String cardNumber, int quantity, int price});

class DeckOwnership {
  const DeckOwnership({required this.total, required this.missing, required this.missingPrice, required this.unpricedMissing});

  final int total;

  /// 卡號 -> 還缺幾張，只含真的有缺的。
  final Map<String, int> missing;
  final int missingPrice;

  /// 缺的卡裡查不到價格的張數；大於 0 代表 [missingPrice] 低估了。
  final int unpricedMissing;

  int get missingCount => missing.values.fold(0, (sum, n) => sum + n);
  int get owned => total - missingCount;
  bool get isComplete => missing.isEmpty;
}

DeckOwnership ownershipOf(Iterable<CardNeed> needs, Map<String, int> ownedCards) {
  // 同卡號的不同版本先合併；缺的那幾張用牌組裡最便宜的版本估價。
  final merged = <String, ({int quantity, int price})>{};
  for (final need in needs) {
    final previous = merged[need.cardNumber];
    final prices = [if (previous != null) previous.price, need.price].where((p) => p > 0);
    merged[need.cardNumber] = (
      quantity: (previous?.quantity ?? 0) + need.quantity,
      price: prices.isEmpty ? 0 : prices.reduce(min),
    );
  }

  int total = 0, missingPrice = 0, unpricedMissing = 0;
  final missing = <String, int>{};
  merged.forEach((number, need) {
    total += need.quantity;
    final lack = need.quantity - (ownedCards[number] ?? 0);
    if (lack <= 0) return;
    missing[number] = lack;
    missingPrice += lack * need.price;
    if (need.price == 0) unpricedMissing += lack;
  });
  return DeckOwnership(total: total, missing: missing, missingPrice: missingPrice, unpricedMissing: unpricedMissing);
}

/// 依張數展開的卡片清單（同一張卡出現幾次就算幾張）。
List<CardNeed> cardNeedsOfCards(Iterable<UACard> cards) =>
    [for (final card in cards) (cardNumber: card.cardNumber, quantity: 1, price: card.price ?? 0)];

/// 牌組清單每一列帶的 `card_needs`：`[[卡號, 張數, 單價], ...]`，用陣列是為了讓本機快取小一點。
List<List<Object>> encodeCardNeeds(Iterable<CardNeed> needs) =>
    [for (final need in needs) [need.cardNumber, need.quantity, need.price]];

/// 清單裡某副牌組的持有狀況；沒有卡表資料（例如舊版快取）時回傳 null。
DeckOwnership? deckOwnershipOf(Map<String, dynamic> deck, Map<String, int> ownedCards) {
  final raw = deck['card_needs'];
  if (raw is! List || raw.isEmpty) return null;
  return ownershipOf([
    for (final need in raw)
      (cardNumber: need[0] as String, quantity: (need[1] as num).toInt(), price: (need[2] as num).toInt()),
  ], ownedCards);
}

/// 「這副我都有」：每個卡號至少登記到牌組需要的張數，原本更多的不會減少。
/// 只回傳需要更動的卡號。
Map<String, int> ownWholeDeck(Iterable<CardNeed> needs, Map<String, int> ownedCards) {
  final missing = ownershipOf(needs, ownedCards).missing;
  return {for (final e in missing.entries) e.key: (ownedCards[e.key] ?? 0) + e.value};
}
