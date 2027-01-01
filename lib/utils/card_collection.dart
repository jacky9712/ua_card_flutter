// 「我的收藏」的分組與統計，純 Dart。跟 owned_cards.dart 一樣，一律以卡號合計。
import '../models/ua_card.dart';

class CollectionEntry {
  const CollectionEntry({required this.cardNumber, required this.quantity, this.card});

  final String cardNumber;
  final int quantity;

  /// 代表這個卡號的版本：有價格的裡面最便宜的；卡片資料庫查不到這個卡號時是 null。
  final UACard? card;

  int get unitPrice => card?.price ?? 0;
  int get totalPrice => unitPrice * quantity;
}

class CollectionTotals {
  CollectionTotals(Iterable<CollectionEntry> entries)
      : kinds = entries.length,
        copies = entries.fold(0, (sum, e) => sum + e.quantity),
        price = entries.fold(0, (sum, e) => sum + e.totalPrice),
        unpricedCopies = entries.fold(0, (sum, e) => sum + (e.unitPrice > 0 ? 0 : e.quantity));

  final int kinds;
  final int copies;
  final int price;

  /// 查不到價格的張數；大於 0 代表 [price] 低估了。
  final int unpricedCopies;
}

class CollectionGroup {
  CollectionGroup({required this.work, required this.entries}) : totals = CollectionTotals(entries);

  /// 作品名稱；查不到所屬作品時是 null。
  final String? work;
  final List<CollectionEntry> entries;
  final CollectionTotals totals;
}

/// 一個卡號的多個版本裡挑一張代表：有價格的優先、便宜的優先，同價挑 id 小的（通常是普通版）。
UACard? representativeOf(Iterable<UACard> versions) {
  UACard? best;
  for (final card in versions) {
    if (best == null || _compareVersions(card, best) < 0) best = card;
  }
  return best;
}

int _compareVersions(UACard a, UACard b) {
  int rank(UACard c) => (c.price ?? 0) > 0 ? c.price! : 1 << 40;
  final byPrice = rank(a).compareTo(rank(b));
  return byPrice != 0 ? byPrice : (a.id ?? 0).compareTo(b.id ?? 0);
}

/// 依作品分組：張數多的作品在前，查不到作品的放最後；組內照卡號排。
List<CollectionGroup> groupCollection({
  required Map<String, int> quantities,
  required Map<String, List<UACard>> versions,
  required Map<int, String> works,
}) {
  final byWork = <String?, List<CollectionEntry>>{};
  for (final number in quantities.keys.toList()..sort()) {
    final card = representativeOf(versions[number] ?? const []);
    byWork
        .putIfAbsent(works[card?.seriesId], () => [])
        .add(CollectionEntry(cardNumber: number, quantity: quantities[number]!, card: card));
  }
  return [for (final e in byWork.entries) CollectionGroup(work: e.key, entries: e.value)]
    ..sort((a, b) {
      if ((a.work == null) != (b.work == null)) return a.work == null ? 1 : -1;
      final byCopies = b.totals.copies.compareTo(a.totals.copies);
      return byCopies != 0 ? byCopies : (a.work ?? '').compareTo(b.work ?? '');
    });
}

final _volumeSuffix = RegExp(r'\s*第\s*\d+\s*彈.*$');

/// series 表的每一列 -> 所屬作品名稱（series id -> 名稱）。
///
/// 同作品的各彈、書卡、預組共用 franchise_id；franchises 表的 RLS 沒有開放讀取，
/// 所以作品名稱取該作品最早那一彈的名稱，去掉「第 N 彈」。
Map<int, String> workNamesOf(List<Map<String, dynamic>> seriesRows) {
  final rows = [...seriesRows]..sort((a, b) => (a['id'] as int).compareTo(b['id'] as int));
  final names = <Object, String>{};
  final result = <int, String>{};
  for (final row in rows) {
    final id = row['id'] as int;
    final name = ((row['name_zh'] ?? row['series_code'] ?? '') as String).replaceFirst(_volumeSuffix, '').trim();
    if (name.isEmpty) continue;
    result[id] = names.putIfAbsent(row['franchise_id'] ?? 'series-$id', () => name);
  }
  return result;
}

/// 圖鑑的持有篩選。
enum OwnedFilter { all, owned, notOwned }

/// 「已有的」不走圖鑑分頁，直接從收藏的卡片篩，條件跟圖鑑一致（系列是卡號前綴、顏色不分大小寫）。
List<UACard> filterCollectionCards(
  Iterable<UACard> cards, {
  required String series,
  required Set<String> colors,
  required String query,
}) {
  final prefix = series.toUpperCase();
  final wanted = {for (final c in colors) c.toUpperCase()};
  final q = query.toLowerCase();
  return [
    for (final card in cards)
      if (card.cardNumber.toUpperCase().startsWith(prefix) &&
          (wanted.isEmpty || wanted.contains(card.color?.toUpperCase())) &&
          (card.cardNumber.toLowerCase().contains(q) || (card.name ?? '').toLowerCase().contains(q)))
        card,
  ]..sort((a, b) {
      final byNumber = a.cardNumber.compareTo(b.cardNumber);
      return byNumber != 0 ? byNumber : (a.id ?? 0).compareTo(b.id ?? 0);
    });
}
