import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ua_card_flutter/main.dart';
import 'package:ua_card_flutter/models/ua_card.dart';
import 'package:ua_card_flutter/repositories/card_cache_store.dart';
import 'package:ua_card_flutter/repositories/card_repository.dart';
import 'package:ua_card_flutter/repositories/collection_repository.dart';
import 'package:ua_card_flutter/repositories/owned_card_store.dart';
import 'package:ua_card_flutter/repositories/providers.dart';
import 'package:ua_card_flutter/screens/collection_screen.dart';
import 'package:ua_card_flutter/screens/deck_builder_screen.dart';
import 'package:ua_card_flutter/utils/card_collection.dart';
import 'package:ua_card_flutter/viewModels/collection_view_model.dart';
import 'package:ua_card_flutter/viewModels/deck_view_model.dart';
import 'package:ua_card_flutter/viewModels/owned_cards_view_model.dart';

import 'helpers/fake_owned_cards.dart';

UACard _card(int id, String number, {int? price, int seriesId = 1, String? color, String? name}) =>
    UACard(id: id, cardNumber: number, price: price, seriesId: seriesId, color: color, name: name);

class _FakeCollectionRepository implements CollectionRepository {
  _FakeCollectionRepository(this.cards);

  List<UACard> cards;
  final List<List<String>> requests = [];
  bool fail = false;
  Completer<void>? gate;

  @override
  Future<List<UACard>> fetchCards(List<String> cardNumbers) async {
    requests.add(cardNumbers);
    await gate?.future;
    if (fail) throw Exception('offline');
    return [for (final c in cards) if (cardNumbers.contains(c.cardNumber)) c];
  }

  @override
  Future<Map<int, String>> fetchWorkNames() async => {1: '作品甲', 2: '作品乙'};
}

class _FakeCardRepository implements CardRepository {
  _FakeCardRepository(this.pages);

  final List<List<UACard>> pages;
  int fetches = 0;
  bool failMore = false;

  @override
  Future<List<String>> fetchSeriesList() async => ['UA01BT'];

  @override
  Future<List<UACard>> fetchCards({String? series, List<String>? colors, int limit = 60, int offset = 0}) async {
    fetches++;
    if (offset > 0 && failMore) throw Exception('offline');
    final page = offset ~/ limit;
    return page < pages.length ? pages[page] : [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EmptyCardCacheStore implements CardCacheStore {
  @override
  Future<List<UACard>?> loadFirstPage() async => null;
  @override
  Future<List<String>?> loadSeries() async => null;
  @override
  Future<void> saveFirstPage(List<UACard> cards) async {}
  @override
  Future<void> saveSeries(List<String> series) async {}
}

void main() {
  group('分組與統計', () {
    test('代表版本挑有價格裡最便宜的，沒價格的排最後', () {
      expect(representativeOf([_card(3, 'A', price: 500), _card(2, 'A', price: 80), _card(1, 'A')])!.id, 2);
      expect(representativeOf([_card(2, 'A', price: 0), _card(1, 'A')])!.id, 1);
      expect(representativeOf([]), isNull);
    });

    test('依作品分組，張數多的在前，查不到作品的放最後', () {
      final groups = groupCollection(
        quantities: {'B-2': 1, 'A-1': 2, 'B-1': 4, 'X': 9},
        versions: {
          'A-1': [_card(1, 'A-1', price: 100)],
          'B-1': [_card(2, 'B-1', price: 10, seriesId: 2)],
          'B-2': [_card(3, 'B-2', seriesId: 2)],
          'X': [],
        },
        works: {1: '甲', 2: '乙'},
      );
      expect([for (final g in groups) g.work], ['乙', '甲', null]);
      expect([for (final e in groups.first.entries) e.cardNumber], ['B-1', 'B-2']);
      final totals = CollectionTotals(groups.expand((g) => g.entries));
      expect((totals.kinds, totals.copies, totals.price, totals.unpricedCopies), (4, 16, 240, 10));
    });

    test('作品名稱：同作品各彈、書卡、預組用同一個名稱', () {
      expect(
        workNamesOf([
          {'id': 57, 'series_code': 'EX02', 'name_zh': '甲作 外傳', 'franchise_id': 1},
          {'id': 1, 'series_code': 'UA01', 'name_zh': '甲作 第1彈', 'franchise_id': 1},
          {'id': 2, 'series_code': 'UA02', 'name_zh': '乙作', 'franchise_id': 2},
          {'id': 3, 'series_code': 'UA03', 'name_zh': '丙作 第 2 彈 預組', 'franchise_id': null},
          {'id': 4, 'series_code': 'UA04', 'name_zh': null, 'franchise_id': null},
        ]),
        {1: '甲作', 57: '甲作', 2: '乙作', 3: '丙作', 4: 'UA04'},
      );
    });

    test('已有的卡片套用系列、顏色、搜尋', () {
      final cards = [
        _card(1, 'UA02BT/B-1', color: 'Red', name: '炭治郎'),
        _card(2, 'UA01BT/A-2', color: 'RED', name: 'Lelouch'),
        _card(3, 'UA01BT/A-1', color: 'BLUE', name: 'Suzaku'),
      ];
      List<int?> ids(String series, Set<String> colors, String query) =>
          [for (final c in filterCollectionCards(cards, series: series, colors: colors, query: query)) c.id];
      expect(ids('', {}, ''), [3, 2, 1]);
      expect(ids('UA01BT', {}, ''), [3, 2]);
      expect(ids('', {'RED'}, ''), [2, 1]);
      expect(ids('', {}, 'lelouch'), [2]);
      expect(ids('', {}, 'b-1'), [1]);
    });
  });

  late FakeOwnedCardStore store;
  late _FakeCollectionRepository collection;
  late _FakeCardRepository library;

  setUp(() {
    store = FakeOwnedCardStore({OwnedCardStore.localKey: {'A': 2, 'B': 1}});
    collection = _FakeCollectionRepository([
      _card(1, 'A', price: 100, name: '卡片甲'),
      _card(2, 'A', price: 900, name: '卡片甲'),
      _card(3, 'B', price: 1000, seriesId: 2, name: '卡片乙'),
      _card(4, 'C', price: 5, name: '卡片丙'),
    ]);
    library = _FakeCardRepository([
      [_card(1, 'A'), _card(3, 'B'), _card(4, 'C'), _card(5, 'D')],
    ]);
  });

  ProviderContainer makeContainer() {
    final container = ProviderContainer(retry: (_, _) => null, overrides: [
      authRepositoryProvider.overrideWithValue(FakeAuth()),
      ownedCardStoreProvider.overrideWithValue(store),
      ownedCardRepositoryProvider.overrideWithValue(FakeOwnedCardRepository()),
      collectionRepositoryProvider.overrideWithValue(collection),
      cardRepositoryProvider.overrideWithValue(library),
      cardCacheStoreProvider.overrideWithValue(_EmptyCardCacheStore()),
    ]);
    addTearDown(container.dispose);
    return container;
  }

  Future<ProviderContainer> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(500, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = makeContainer();
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: kSupportedLocales,
        localizationsDelegates: kLocalizationsDelegates,
        home: home,
      ),
    ));
    for (int i = 0; i < 5; i++) {
      await tester.pump();
    }
    return container;
  }

  Map<String, int> local() => store.data[OwnedCardStore.localKey]!;
  Finder key(String k) => find.byKey(Key(k));
  Future<void> tap(WidgetTester tester, String k) async {
    await tester.tap(key(k));
    for (int i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  group('收藏頁', () {
    testWidgets('顯示總計與各作品，可以收合', (tester) async {
      await pump(tester, const CollectionScreen());
      expect(tester.widget<Text>(key('collectionSummary')).data, '2 種 · 3 張 · 估計 ¥1,200');
      expect(find.text('作品甲'), findsOneWidget);
      expect(find.text('作品乙'), findsOneWidget);
      expect(find.text('卡片甲'), findsOneWidget);
      await tap(tester, 'collectionGroup_作品甲');
      expect(find.text('卡片甲'), findsNothing);
      expect(find.text('卡片乙'), findsOneWidget);
    });

    testWidgets('減到 0 張會移除，按復原會回來', (tester) async {
      await pump(tester, const CollectionScreen());
      await tap(tester, 'collectionMinus_B');
      await tester.pump(const Duration(seconds: 1));
      expect(local(), {'A': 2});
      expect(find.text('卡片乙'), findsNothing);
      await tester.tap(find.text('復原'));
      await tester.pump();
      await tester.pump();
      expect(local(), {'A': 2, 'B': 1});
      expect(find.text('卡片乙'), findsOneWidget);
    });

    testWidgets('卡片資料載入失敗仍列出卡號與張數，重試後補上', (tester) async {
      collection.fail = true;
      await pump(tester, const CollectionScreen());
      expect(key('collectionPlus_A'), findsOneWidget);
      expect(find.text('卡片甲'), findsNothing);
      collection.fail = false;
      await tester.tap(find.text('重試'));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text('卡片甲'), findsOneWidget);
    });

    testWidgets('還沒登記時顯示登記按鈕，按下進入登記模式', (tester) async {
      store.data.clear();
      await pump(tester, const CollectionScreen());
      expect(find.text('還沒有登記任何卡片'), findsOneWidget);
      await tester.tap(key('collectionRegister'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(key('registerTotals'), findsOneWidget);
      expect(key('registerModeToggle'), findsNothing);
    });
  });

  test('載入期間又登記新卡，只補抓新的卡號', () async {
    collection.gate = Completer();
    final container = makeContainer();
    container.listen(collectionViewModelProvider, (_, _) {});
    await pumpEventQueue();
    await container.read(ownedCardsViewModelProvider.notifier).setQuantities({'C': 1});
    await pumpEventQueue();
    collection.gate!.complete();
    await pumpEventQueue();
    expect(collection.requests.last, ['C']);
    expect(container.read(collectionViewModelProvider).versions.keys, containsAll(['A', 'B', 'C']));
    expect(container.read(collectionViewModelProvider).isLoading, isFalse);
  });

  group('登記模式', () {
    testWidgets('按 ＋ 只記持有張數，不動編輯中的牌組', (tester) async {
      final container = await pump(tester, const DeckBuilderScreen());
      expect(key('registerPlus_1'), findsNothing);
      await tap(tester, 'registerModeToggle');
      // 連點兩下、中間不重畫，也要算兩張
      await tester.tap(key('registerPlus_4'));
      await tester.tap(key('registerPlus_4'));
      await tester.pump();
      await tester.pump();
      expect(local(), {'A': 2, 'B': 1, 'C': 2});
      expect(container.read(deckViewModelProvider).totalDeckCount, 0);
      expect(find.descendant(of: key('ownedBadge_4'), matching: find.text('有 2')), findsOneWidget);
      expect(tester.widget<Text>(key('registerTotals')).data, '3 種 · 5 張');
    });

    testWidgets('「還沒有的」按 ＋ 後卡片先留著，重選篩選才消失', (tester) async {
      await pump(tester, const DeckBuilderScreen(registerOnly: true));
      await tap(tester, 'ownedFilter_notOwned');
      expect(key('registerPlus_1'), findsNothing);
      expect(key('registerPlus_4'), findsOneWidget);
      await tap(tester, 'registerPlus_4');
      expect(key('registerPlus_4'), findsOneWidget);
      await tap(tester, 'ownedFilter_notOwned');
      expect(key('registerPlus_4'), findsNothing);
      expect(key('registerPlus_5'), findsOneWidget);
    });

    testWidgets('「已有的」列出收藏的所有版本', (tester) async {
      await pump(tester, const DeckBuilderScreen(registerOnly: true));
      await tap(tester, 'ownedFilter_owned');
      expect(key('registerPlus_1'), findsOneWidget);
      expect(key('registerPlus_2'), findsOneWidget); // 不在圖鑑第一頁的版本
      expect(key('registerPlus_4'), findsNothing);
    });

    testWidgets('整頁都已經有了會自動往下找；失敗不會一直重試', (tester) async {
      store.data[OwnedCardStore.localKey] = {for (int i = 0; i < 60; i++) 'P$i': 1};
      library = _FakeCardRepository([
        [for (int i = 0; i < 60; i++) _card(100 + i, 'P$i')],
        [_card(500, 'NEW')],
      ])..failMore = true;
      await pump(tester, const DeckBuilderScreen(registerOnly: true));
      await tap(tester, 'ownedFilter_notOwned');
      await tester.pump(const Duration(seconds: 1));
      expect(library.fetches, 2);
      expect(find.text('繼續找'), findsOneWidget);
      library.failMore = false;
      await tester.tap(find.text('繼續找'));
      await tester.pump();
      await tester.pump();
      expect(key('registerPlus_500'), findsOneWidget);
    });

    testWidgets('沒登記過卡片的人組牌時看不到持有篩選', (tester) async {
      store.data.clear();
      await pump(tester, const DeckBuilderScreen());
      expect(key('ownedFilter_all'), findsNothing);
      await tap(tester, 'registerModeToggle');
      expect(key('ownedFilter_all'), findsOneWidget);
    });
  });
}
