import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 持有張數的本機儲存。匿名使用者的正本就在這裡（[localKey]）；
/// 正式帳號則是離線時看的快取，以使用者 id 區分。
abstract class OwnedCardStore {
  static const String localKey = 'local';

  /// 沒有資料、損壞或讀不到時回傳 null，絕不丟例外。
  Future<Map<String, int>?> load(String key);

  /// 寫入失敗會丟例外：對匿名使用者來說這是正本，要讓畫面知道沒存成功。
  Future<void> save(String key, Map<String, int> cards);

  /// 絕不丟例外。
  Future<void> clear(String key);
}

class SharedPrefsOwnedCardStore implements OwnedCardStore {
  static String _prefsKey(String key) => 'owned_cards_v1_$key';

  @override
  Future<Map<String, int>?> load(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey(key));
      return raw == null ? null : Map<String, int>.from(json.decode(raw) as Map);
    } catch (e) {
      debugPrint('讀取持有卡片失敗: $e');
      return null;
    }
  }

  @override
  Future<void> save(String key, Map<String, int> cards) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_prefsKey(key), json.encode(cards))) throw Exception('寫入持有卡片失敗');
  }

  @override
  Future<void> clear(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefsKey(key));
    } catch (e) {
      debugPrint('清除持有卡片失敗: $e');
    }
  }
}
