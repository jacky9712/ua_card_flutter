import 'package:supabase_flutter/supabase_flutter.dart';

/// 正式帳號存在雲端的持有張數（卡號 -> 張數）。
abstract class OwnedCardRepository {
  Future<Map<String, int>> fetchOwnedCards(String userId);

  /// 寫入有變動的卡號；張數是 0 的會刪掉。
  Future<void> saveOwnedCards(String userId, Map<String, int> changes);
}

class SupabaseOwnedCardRepository implements OwnedCardRepository {
  final _supabase = Supabase.instance.client;

  static const int _pageSize = 1000; // PostgREST 一次最多回 1000 列

  @override
  Future<Map<String, int>> fetchOwnedCards(String userId) async {
    final result = <String, int>{};
    for (int from = 0;; from += _pageSize) {
      final rows = await _supabase
          .from('owned_cards')
          .select('card_number, quantity')
          .eq('user_id', userId)
          .order('card_number', ascending: true)
          .range(from, from + _pageSize - 1);
      for (final row in rows) {
        result[row['card_number'] as String] = row['quantity'] as int;
      }
      if (rows.length < _pageSize) return result;
    }
  }

  @override
  Future<void> saveOwnedCards(String userId, Map<String, int> changes) async {
    final rows = [
      for (final e in changes.entries)
        if (e.value > 0) {'user_id': userId, 'card_number': e.key, 'quantity': e.value},
    ];
    final removed = [for (final e in changes.entries) if (e.value <= 0) e.key];
    if (rows.isNotEmpty) await _supabase.from('owned_cards').upsert(rows, onConflict: 'user_id,card_number');
    if (removed.isNotEmpty) {
      await _supabase.from('owned_cards').delete().eq('user_id', userId).inFilter('card_number', removed);
    }
  }
}
