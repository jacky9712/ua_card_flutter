import 'package:supabase_flutter/supabase_flutter.dart';

/// 價格曲線上的一個點：某一天的收盤價（當天最後一筆報價）。
class PricePoint {
  final DateTime date; // 只有日期（當地時間 00:00）
  final int priceJpy;

  const PricePoint(this.date, this.priceJpy);

  @override
  bool operator ==(Object other) =>
      other is PricePoint && other.date == date && other.priceJpy == priceJpy;

  @override
  int get hashCode => Object.hash(date, priceJpy);

  @override
  String toString() => 'PricePoint($date, $priceJpy)';
}

/// 把 price_history 的原始列（任意順序、同一天可能多筆）整理成
/// 「一天一點、依日期由舊到新」。同一天取時間最晚的那筆，跟 latest_prices
/// view 的「最新價」口徑一致。
List<PricePoint> toDailyPoints(List<Map<String, dynamic>> rows) {
  final latestPerDay = <DateTime, ({DateTime at, int price})>{};
  for (final row in rows) {
    final rawAt = row['created_at'];
    final rawPrice = row['price_jpy'];
    if (rawAt is! String || rawPrice is! num) continue;
    final at = DateTime.tryParse(rawAt)?.toLocal();
    if (at == null) continue;
    final day = DateTime(at.year, at.month, at.day);
    final prev = latestPerDay[day];
    if (prev == null || at.isAfter(prev.at)) {
      latestPerDay[day] = (at: at, price: rawPrice.round());
    }
  }
  final days = latestPerDay.keys.toList()..sort();
  return [for (final d in days) PricePoint(d, latestPerDay[d]!.price)];
}

abstract class PriceHistoryRepository {
  /// 每日價格，由舊到新。[days] 為 null 時抓全部歷史。
  Future<List<PricePoint>> fetchDailyPrices(int cardId, {int? days});
}

class SupabasePriceHistoryRepository implements PriceHistoryRepository {
  final _supabase = Supabase.instance.client;

  @override
  Future<List<PricePoint>> fetchDailyPrices(int cardId, {int? days}) async {
    var query = _supabase.from('price_history').select('price_jpy, created_at').eq('card_id', cardId);
    if (days != null) {
      final since = DateTime.now().toUtc().subtract(Duration(days: days));
      query = query.gte('created_at', since.toIso8601String());
    }
    // 一定要「新到舊」再 limit：以前是舊到新 + limit(20)，資料超過 20 筆後
    // 永遠只拿到最舊那 20 筆，圖就不再更新了。1000 是 PostgREST 預設上限，
    // 一天一筆大約夠兩三年。
    final response = await query.order('created_at', ascending: false).limit(1000);
    return toDailyPoints(List<Map<String, dynamic>>.from(response));
  }
}
