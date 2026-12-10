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

typedef PriceMovers = ({List<PriceMover> gainers, List<PriceMover> losers});

/// 把 card_price_movers RPC 的列跟另外查回來的卡片接起來，依 rising 分成漲、跌兩榜，
/// 各自依變動幅度排序（RPC 的 UNION ALL 不保證順序）；查不到卡片或欄位壞掉的列略過。
PriceMovers mergeMovers(List<Map<String, dynamic>> rows, List<UACard> cards) {
  final byId = {for (final c in cards) if (c.id != null) c.id!: c};
  final gainers = <PriceMover>[];
  final losers = <PriceMover>[];
  for (final row in rows) {
    final card = byId[row['card_id']];
    if (card == null) continue;
    if ((row['old_price'], row['new_price'], row['change_pct'], row['rising'])
        case (num oldP, num newP, num pct, bool rising)) {
      final mover = PriceMover(card: card, oldPrice: oldP.round(), newPrice: newP.round(), changePct: pct.toDouble());
      (rising ? gainers : losers).add(mover);
    }
  }
  gainers.sort((a, b) => b.changePct.compareTo(a.changePct));
  losers.sort((a, b) => a.changePct.compareTo(b.changePct));
  return (gainers: gainers, losers: losers);
}

abstract class PriceMoverRepository {
  /// [days] 天內漲幅、跌幅最大的卡，依變動幅度排序。
  Future<PriceMovers> fetchMovers({required int days});
}

class SupabasePriceMoverRepository implements PriceMoverRepository {
  final _supabase = Supabase.instance.client;

  @override
  Future<PriceMovers> fetchMovers({required int days}) async {
    final rows = List<Map<String, dynamic>>.from(await _supabase.rpc('card_price_movers', params: {'p_days': days}));
    if (rows.isEmpty) return (gainers: <PriceMover>[], losers: <PriceMover>[]);
    final ids = {for (final r in rows) r['card_id']}.toList();
    final response = await _supabase.from('cards').select(cardSelectColumns).inFilter('id', ids);
    final cards = (response as List).map((json) => UACard.fromJson(json)).toList();
    return mergeMovers(rows, cards);
  }
}
