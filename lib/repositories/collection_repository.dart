import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/ua_card.dart';
import '../utils/card_collection.dart';
import 'card_columns.dart';

/// 「我的收藏」需要的卡片資料。
abstract class CollectionRepository {
  /// 這些卡號的所有版本。
  Future<List<UACard>> fetchCards(List<String> cardNumbers);

  /// series id -> 作品名稱。
  Future<Map<int, String>> fetchWorkNames();
}

class SupabaseCollectionRepository implements CollectionRepository {
  final _supabase = Supabase.instance.client;

  // 卡號放在網址裡，一次太多會超過長度上限；分批也避開 PostgREST 一次 1000 列的上限。
  static const int _chunkSize = 100;
  static const int _parallel = 4;

  @override
  Future<List<UACard>> fetchCards(List<String> cardNumbers) async {
    final chunks = [
      for (int i = 0; i < cardNumbers.length; i += _chunkSize)
        cardNumbers.sublist(i, (i + _chunkSize).clamp(0, cardNumbers.length)),
    ];
    final result = <UACard>[];
    for (int i = 0; i < chunks.length; i += _parallel) {
      final pages = await Future.wait(chunks.skip(i).take(_parallel).map(
            (chunk) => _supabase.from('cards').select(cardSelectColumns).inFilter('card_number', chunk),
          ));
      for (final rows in pages) {
        result.addAll(rows.map(UACard.fromJson));
      }
    }
    return result;
  }

  @override
  Future<Map<int, String>> fetchWorkNames() async =>
      workNamesOf(await _supabase.from('series').select('id, series_code, name_zh, franchise_id'));
}
