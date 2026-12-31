import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ua_card_flutter/repositories/auth_repository.dart';
import 'package:ua_card_flutter/repositories/owned_card_repository.dart';
import 'package:ua_card_flutter/repositories/owned_card_store.dart';

/// 可以在測試中途換人的登入狀態。
class FakeAuth implements AuthRepository {
  FakeAuth([this.currentUser]);

  @override
  User? currentUser;
  final _controller = StreamController<AuthState>.broadcast(sync: true);

  @override
  Stream<AuthState> get onAuthStateChange => _controller.stream;

  void switchTo(User user) {
    currentUser = user;
    _controller.add(AuthState(
      AuthChangeEvent.signedIn,
      Session(accessToken: 'x', tokenType: 'bearer', user: user),
    ));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

User fakeUser(String id, {bool isAnonymous = false}) => User(
    id: id, appMetadata: const {}, userMetadata: const {}, aud: 'authenticated', createdAt: '', isAnonymous: isAnonymous);

class FakeOwnedCardStore implements OwnedCardStore {
  FakeOwnedCardStore([Map<String, Map<String, int>>? data]) : data = data ?? {};

  final Map<String, Map<String, int>> data;
  bool failSave = false;

  @override
  Future<Map<String, int>?> load(String key) async => data[key];

  @override
  Future<void> save(String key, Map<String, int> cards) async {
    if (failSave) throw Exception('disk full');
    data[key] = Map.of(cards);
  }

  @override
  Future<void> clear(String key) async => data.remove(key);
}

class FakeOwnedCardRepository implements OwnedCardRepository {
  final Map<String, Map<String, int>> data = {};
  final List<Map<String, int>> saves = [];
  bool failFetch = false;
  bool failSave = false;
  Completer<void>? gate; // 設了就卡住 save，直到 complete

  @override
  Future<Map<String, int>> fetchOwnedCards(String userId) async {
    if (failFetch) throw Exception('offline');
    return Map.of(data[userId] ?? {});
  }

  @override
  Future<void> saveOwnedCards(String userId, Map<String, int> changes) async {
    await gate?.future;
    if (failSave) throw Exception('offline');
    saves.add(changes);
    data[userId] = {...?data[userId], ...changes}..removeWhere((_, q) => q <= 0);
  }
}
