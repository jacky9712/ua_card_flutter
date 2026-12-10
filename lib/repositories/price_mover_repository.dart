import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/ua_card.dart';
import 'card_columns.dart';

/// 漲跌榜上的一張卡：[oldPrice] 是期間起點的價格，[newPrice] 是最新價。
class PriceMover {
  final UACard card;
  final int oldPrice;
  final int newPrice;
  final double changePct;

  const PriceMover({required this.card, required this.oldPrice, required this.newPrice, required this.changePct});
}

/// 把 card_price_movers RPC 的排名列跟另外查回來的卡片接起來，保持 RPC 的排名順序；
/// 查不到卡片（被刪掉）或欄位壞掉的列直接略過。
List<PriceMover> mergeMovers(List<Map<String, dynamic>> rows, List<UACard> cards) {
  final byId = {for (final c in cards) if (c.id != null) c.id!: c};
  return [
    for (final row in rows)
      if (byId[row['card_id']] case final card?)
        if ((row['old_price'], row['new_price'], row['change_pct']) case (num oldP, num newP, num pct))
          PriceMover(card: card, oldPrice: oldP.round(), newPrice: newP.round(), changePct: pct.toDouble()),
  ];
}

abstract class PriceMoverRepository {
  /// [days] 天內漲幅（[rising] 為 true）或跌幅最大的卡，依變動幅度排序。
  Future<List<PriceMover>> fetchMovers({required int days, required bool rising});
}

class SupabasePriceMoverRepository implements PriceMoverRepository {
  final _supabase = Supabase.instance.client;

  @override
  Future<List<PriceMover>> fetchMovers({required int days, required bool rising}) async {
    final rows = List<Map<String, dynamic>>.from(
      await _supabase.rpc('card_price_movers', params: {'p_days': days, 'p_rising': rising}),
    );
    if (rows.isEmpty) return [];
    final ids = [for (final r in rows) r['card_id']];
    final response = await _supabase.from('cards').select(cardSelectColumns).inFilter('id', ids);
    final cards = (response as List).map((json) => UACard.fromJson(json)).toList();
    return mergeMovers(rows, cards);
  }
}
