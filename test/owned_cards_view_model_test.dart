import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ua_card_flutter/repositories/owned_card_store.dart';
import 'package:ua_card_flutter/repositories/providers.dart';
import 'package:ua_card_flutter/utils/app_error.dart';
import 'package:ua_card_flutter/viewModels/owned_cards_view_model.dart';

import 'helpers/fake_owned_cards.dart';

void main() {
  late FakeAuth auth;
  late FakeOwnedCardStore store;
  late FakeOwnedCardRepository repo;

  setUp(() {
    auth = FakeAuth(fakeUser('anon', isAnonymous: true));
    store = FakeOwnedCardStore();
    repo = FakeOwnedCardRepository();
  });

  Future<ProviderContainer> start() async {
    final container = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(auth),
      ownedCardStoreProvider.overrideWithValue(store),
      ownedCardRepositoryProvider.overrideWithValue(repo),
    ]);
    addTearDown(container.dispose);
    container.listen(ownedCardsViewModelProvider, (_, _) {});
    await pumpEventQueue();
    return container;
  }

  OwnedCardsState stateOf(ProviderContainer c) => c.read(ownedCardsViewModelProvider);
  OwnedCardsViewModel vmOf(ProviderContainer c) => c.read(ownedCardsViewModelProvider.notifier);

  test('匿名：存在手機上，不碰雲端；0 張會移除，張數有上限', () async {
    final c = await start();
    expect(await vmOf(c).setQuantities({'A': 2, 'B': 200}), isTrue);
    expect(store.data[OwnedCardStore.localKey], {'A': 2, 'B': 99});
    expect(await vmOf(c).setQuantities({'A': 0}), isTrue);
    expect(store.data[OwnedCardStore.localKey], {'B': 99});
    expect(repo.saves, isEmpty);
  });

  test('正式帳號：讀寫雲端並更新離線快取', () async {
    auth.currentUser = fakeUser('me');
    repo.data['me'] = {'A': 1};
    final c = await start();
    expect(stateOf(c).quantities, {'A': 1});
    await vmOf(c).setQuantities({'A': 2});
    expect(repo.saves, [{'A': 2}]);
    expect(store.data['me'], {'A': 2});
  });

  test('連點：畫面立刻更新，依序存，最後結果正確', () async {
    auth.currentUser = fakeUser('me');
    repo.data['me'] = {'Z': 1};
    final c = await start();
    repo.gate = Completer();
    final results = [for (final q in [1, 2, 3]) vmOf(c).setQuantities({'A': q})];
    expect(stateOf(c).quantityOf('A'), 3);
    await pumpEventQueue();
    repo.gate!.complete();
    expect(await Future.wait(results), [true, true, true]);
    expect(repo.data['me'], {'Z': 1, 'A': 3});
    expect(stateOf(c).quantityOf('A'), 3);
  });

  test('存失敗：退回原本張數並回傳 false', () async {
    auth.currentUser = fakeUser('me');
    repo.data['me'] = {'A': 1};
    final c = await start();
    repo.failSave = true;
    expect(await vmOf(c).setQuantities({'A': 4, 'B': 1}), isFalse);
    expect(stateOf(c).quantities, {'A': 1});
  });

  test('重新整理期間按的張數不會不見', () async {
    auth.currentUser = fakeUser('me');
    repo.data['me'] = {'A': 1};
    final c = await start();
    repo.data['me'] = {'A': 1, 'C': 5}; // 其他裝置加的
    final refreshing = vmOf(c).refresh();
    final saving = vmOf(c).setQuantities({'A': 2});
    await refreshing;
    expect(await saving, isTrue);
    expect(repo.data['me'], {'A': 2, 'C': 5});
    expect(stateOf(c).quantities, {'A': 2, 'C': 5});
  });

  test('離線：顯示快取但不能改；沒有快取時不當成 0 張', () async {
    auth.currentUser = fakeUser('me');
    repo.failFetch = true;
    store.data['me'] = {'A': 3};
    final c = await start();
    expect(stateOf(c).quantities, {'A': 3});
    expect((stateOf(c).hasData, stateOf(c).canEdit), (true, false));
    expect(stateOf(c).error?.code, AppErrorCode.loadOwnedCardsFailed);
    expect(await vmOf(c).setQuantities({'A': 4}), isFalse);
    expect(stateOf(c).quantities, {'A': 3});

    repo.failFetch = false;
    repo.data['me'] = {'A': 5};
    await vmOf(c).refresh();
    expect(stateOf(c).quantities, {'A': 5});
    expect((stateOf(c).canEdit, stateOf(c).error), (true, null));
  });

  test('離線又沒有快取：hasData 是 false', () async {
    auth.currentUser = fakeUser('me');
    repo.failFetch = true;
    expect(stateOf(await start()).hasData, isFalse);
  });

  test('登入：雲端是空的就把手機上的搬過去；雲端有資料則不動', () async {
    store.data[OwnedCardStore.localKey] = {'A': 2};
    final c = await start();
    expect(stateOf(c).quantities, {'A': 2});

    repo.data['old'] = {'Z': 1};
    auth.switchTo(fakeUser('old'));
    await pumpEventQueue();
    expect(stateOf(c).quantities, {'Z': 1});
    expect(store.data[OwnedCardStore.localKey], {'A': 2});

    auth.switchTo(fakeUser('new'));
    await pumpEventQueue();
    expect(stateOf(c).quantities, {'A': 2});
    expect(repo.data['new'], {'A': 2});
    expect(store.data.containsKey(OwnedCardStore.localKey), isFalse);
  });

  test('登入時搬移失敗：手機上的紀錄保留', () async {
    store.data[OwnedCardStore.localKey] = {'A': 2};
    auth.currentUser = fakeUser('me');
    repo.failSave = true;
    final c = await start();
    expect(stateOf(c).canEdit, isFalse);
    expect(store.data[OwnedCardStore.localKey], {'A': 2});
  });

  test('換帳號時還在排隊的修改不會寫進新帳號', () async {
    auth.currentUser = fakeUser('a');
    repo.data.addAll({'a': {'A': 1}, 'b': {'B': 1}});
    final c = await start();
    repo.gate = Completer();
    unawaited(vmOf(c).setQuantities({'A': 2}));
    await pumpEventQueue();
    unawaited(vmOf(c).setQuantities({'A': 3}));
    auth.switchTo(fakeUser('b'));
    repo.gate!.complete();
    await pumpEventQueue();
    expect(repo.data['b'], {'B': 1});
    expect(stateOf(c).quantities, {'B': 1});
  });

  test('SharedPreferences：存取、清除、損壞時當成沒有', () async {
    SharedPreferences.setMockInitialValues({'owned_cards_v1_bad': '{oops'});
    final prefs = SharedPrefsOwnedCardStore();
    await prefs.save('me', {'A': 2});
    expect(await prefs.load('me'), {'A': 2});
    expect(await prefs.load('other'), isNull);
    expect(await prefs.load('bad'), isNull);
    await prefs.clear('me');
    expect(await prefs.load('me'), isNull);
  });
}
