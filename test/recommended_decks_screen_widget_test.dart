import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ua_card_flutter/main.dart';
import 'package:ua_card_flutter/models/ua_card.dart';
import 'package:ua_card_flutter/repositories/auth_repository.dart';
import 'package:ua_card_flutter/repositories/providers.dart';
import 'package:ua_card_flutter/repositories/recommended_deck_cache_store.dart';
import 'package:ua_card_flutter/repositories/recommended_deck_repository.dart';
import 'package:ua_card_flutter/screens/recommended_decks_screen.dart';
import 'package:ua_card_flutter/viewModels/recommended_deck_view_model.dart';

class _FakeAuthRepository implements AuthRepository {
  @override
  User? get currentUser => null;

  @override
  Stream<AuthState> get onAuthStateChange => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// 測試牌組不帶 cover_image_url，不會建出 CachedNetworkImage。
class _FakeRecommendedDeckRepository implements RecommendedDeckRepository {
  bool fail = false;
  bool failCards = false;
  int fetchCalls = 0;
  Completer<List<Map<String, dynamic>>>? fetchCompleter;
  List<Map<String, dynamic>> result = [
    {'id': 7, 'name': 'Tier 1 紅'},
  ];

  @override
  Future<List<Map<String, dynamic>>> fetchRecommendedDecks() async {
    fetchCalls++;
    if (fail) throw Exception('network down');
    if (fetchCompleter != null) return fetchCompleter!.future;
    return result;
  }

  @override
  Future<List<UACard>> fetchRecommendedDeckCards(int deckId) async {
    if (failCards) throw Exception('network down');
    return [];
  }
}

// 假的快取：widget 測試不碰 SharedPreferences 平台通道。
class _FakeRecommendedDeckCacheStore implements RecommendedDeckCacheStore {
  List<Map<String, dynamic>>? cached;
  Completer<List<Map<String, dynamic>>?>? loadCompleter;
  List<Map<String, dynamic>>? saved;

  @override
  Future<List<Map<String, dynamic>>?> loadDecks() async {
    if (loadCompleter != null) return loadCompleter!.future;
    return cached;
  }

  @override
  Future<void> saveDecks(List<Map<String, dynamic>> decks) async {
    saved = decks;
  }
}

void main() {
  late _FakeRecommendedDeckRepository repo;
  late _FakeRecommendedDeckCacheStore cache;

  setUp(() {
    repo = _FakeRecommendedDeckRepository();
    cache = _FakeRecommendedDeckCacheStore();
  });

  ProviderContainer makeContainer() {
    final container = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(_FakeAuthRepository()),
      recommendedDeckRepositoryProvider.overrideWithValue(repo),
      recommendedDeckCacheStoreProvider.overrideWithValue(cache),
    ]);
    addTearDown(container.dispose);
    return container;
  }

  Widget wrap(ProviderContainer container) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: kSupportedLocales,
        localizationsDelegates: kLocalizationsDelegates,
        home: const RecommendedDecksScreen(),
      ),
    );
  }

  testWidgets('沒快取且載入失敗顯示錯誤與重試，重試成功後顯示清單', (tester) async {
    repo.fail = true;
    final container = makeContainer();

    await tester.pumpWidget(wrap(container));
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const Key('recommendedDecksError')), findsOneWidget);
    expect(find.textContaining('載入上位卡組失敗'), findsOneWidget);
    expect(find.byKey(const Key('recommendedDecksRetryButton')), findsOneWidget);
    expect(find.text('目前尚無推薦牌組'), findsNothing);

    repo.fail = false;
    await tester.tap(find.byKey(const Key('recommendedDecksRetryButton')));
    await tester.pump();
    await tester.pump();

    expect(find.text('Tier 1 紅'), findsOneWidget);
    expect(find.byKey(const Key('recommendedDecksError')), findsNothing);
    expect(find.byKey(const Key('recommendedDecksRetryButton')), findsNothing);
  });

  testWidgets('有快取時背景更新失敗，繼續顯示快取、不顯示錯誤', (tester) async {
    cache.cached = [
      {'id': 1, 'name': '快取牌組'},
    ];
    repo.fail = true;
    final container = makeContainer();

    await tester.pumpWidget(wrap(container));
    await tester.pump();
    await tester.pump();

    expect(find.text('快取牌組'), findsOneWidget);
    expect(find.byKey(const Key('recommendedDecksError')), findsNothing);
    expect(find.byKey(const Key('recommendedDecksRetryButton')), findsNothing);
    expect(find.byKey(const Key('recommendedDecksLoadingBar')), findsNothing);
  });

  testWidgets('有快取時背景更新中頂端顯示進度條，成功後換新', (tester) async {
    cache.cached = [
      {'id': 1, 'name': '快取牌組'},
    ];
    repo.fetchCompleter = Completer();
    final container = makeContainer();

    await tester.pumpWidget(wrap(container));
    await tester.pump();
    await tester.pump();

    expect(find.text('快取牌組'), findsOneWidget);
    expect(find.byKey(const Key('recommendedDecksLoadingBar')), findsOneWidget);

    repo.fetchCompleter!.complete([
      {'id': 7, 'name': '新牌組'},
    ]);
    await tester.pump();
    await tester.pump();

    expect(find.text('新牌組'), findsOneWidget);
    expect(find.text('快取牌組'), findsNothing);
    expect(find.byKey(const Key('recommendedDecksLoadingBar')), findsNothing);
    expect(cache.saved?.map((d) => d['id']), [7]);
  });

  testWidgets('點牌組抓卡片失敗，轉圈會停並跳出提示', (tester) async {
    repo.failCards = true;
    final container = makeContainer();

    await tester.pumpWidget(wrap(container));
    await tester.pump();
    await tester.pump();

    await tester.tap(find.text('Tier 1 紅'));
    await tester.pump();
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('載入牌組卡表失敗，請稍後再試'), findsOneWidget);
    expect(tester.widget<ListTile>(find.byType(ListTile)).onTap, isNotNull);
  });

  testWidgets('下拉重新整理時只有下拉的轉圈，不再疊頂端進度條', (tester) async {
    final container = makeContainer();

    await tester.pumpWidget(wrap(container));
    await tester.pump();
    await tester.pump();
    expect(find.text('Tier 1 紅'), findsOneWidget);

    repo.fetchCompleter = Completer();
    final refresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh();
    await tester.pump();

    expect(container.read(recommendedDeckViewModelProvider).isLoading, isTrue);
    expect(find.byKey(const Key('recommendedDecksLoadingBar')), findsNothing);

    repo.fetchCompleter!.complete([
      {'id': 7, 'name': 'Tier 1 紅'},
    ]);
    await refresh;
    await tester.pump();
    expect(find.byKey(const Key('recommendedDecksLoadingBar')), findsNothing);
  });

  group('搜尋與排序', () {
    setUp(() {
      repo.result = [
        {'id': 1, 'name': 'ベアトリス＆スバル', 'tier': 'Tier1', 'total_price': 5000, 'series': {'name_zh': 'Re:Zero', 'series_code': 'UA40BT'}},
        {'id': 2, 'name': '恋次&ルキア', 'tier': 'Tier1', 'total_price': 0, 'series': {'name_zh': 'BLEACH', 'series_code': 'UA08BT'}},
        {'id': 3, 'name': 'エミリア', 'tier': 'Tier2', 'total_price': 3000, 'series': {'name_zh': 'Re:Zero', 'series_code': 'UA40BT'}},
      ];
    });

    List<String> shown(WidgetTester tester) =>
        tester.widgetList<ListTile>(find.byType(ListTile)).map((t) => (t.title! as Text).textSpan!.toPlainText(includePlaceholders: false)).toList();

    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(wrap(makeContainer()));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('用系列搜尋，清除後恢復全部；找不到時顯示提示', (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField), 're:zero');
      await tester.pump();
      expect(shown(tester), ['ベアトリス＆スバル', 'エミリア']);

      await tester.enterText(find.byType(TextField), '沒有這副');
      await tester.pump();
      expect(find.byType(ListTile), findsNothing);
      expect(find.byType(TextField), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      expect(shown(tester), hasLength(3));
    });

    testWidgets('依價格排序並跟搜尋一起套用', (tester) async {
      await open(tester);
      await tester.tap(find.byIcon(Icons.sort));
      await tester.pumpAndSettle();
      await tester.tap(find.text('價格低到高'));
      await tester.pumpAndSettle();
      expect(shown(tester), ['エミリア', 'ベアトリス＆スバル', '恋次&ルキア']);

      await tester.enterText(find.byType(TextField), 'UA40');
      await tester.pump();
      expect(shown(tester), ['エミリア', 'ベアトリス＆スバル']);
    });

    testWidgets('捲到下面後改排序，會回到最上面', (tester) async {
      repo.result = [
        for (var i = 1; i <= 40; i++) {'id': i, 'name': '牌組$i', 'total_price': i * 100},
      ];
      await open(tester);
      await tester.drag(find.byType(ListView), const Offset(0, -1500));
      await tester.pumpAndSettle();
      expect(find.text('牌組1'), findsNothing);
      await tester.tap(find.byIcon(Icons.sort));
      await tester.pumpAndSettle();
      await tester.tap(find.text('價格高到低'));
      await tester.pumpAndSettle();
      expect(shown(tester).first, '牌組40');
    });
  });

  testWidgets('顯示 NEW／↑／↓、變動前後的 Tier 與資料日期', (tester) async {
    repo.result = [
      {'id': 1, 'name': 'エミリア', 'tier': 'Tier1', 'tier_change': 'up', 'previous_tier': 'Tier2.5', 'tier_as_of': '2026-12-07'},
      {'id': 2, 'name': 'シンボリルドルフ', 'tier': 'Tier1.5', 'tier_change': 'new', 'tier_as_of': '2026-12-07'},
      {'id': 3, 'name': '迷宮攻略', 'tier': 'Tier1.5', 'tier_change': 'down', 'previous_tier': 'Tier1', 'tier_as_of': '2026-12-07'},
      {'id': 4, 'name': '白哉', 'tier': 'Tier1.5', 'tier_as_of': '2026-12-07'},
    ];
    await tester.pumpWidget(wrap(makeContainer()));
    await tester.pump();
    await tester.pump();

    expect(find.text('↑'), findsOneWidget);
    expect(find.text('NEW'), findsOneWidget);
    expect(find.text('↓'), findsOneWidget);
    expect(find.textContaining('Tier2.5 → Tier1'), findsOneWidget);
    expect(find.textContaining('Tier1 → Tier1.5'), findsOneWidget);
    expect(find.text('Tier 資料：2026/12/07'), findsOneWidget);
  });

  testWidgets('資料庫還沒有升降欄位時照常顯示，不出現標示與日期', (tester) async {
    await tester.pumpWidget(wrap(makeContainer()));
    await tester.pump();
    await tester.pump();

    expect(find.text('Tier 1 紅'), findsOneWidget);
    expect(find.text('NEW'), findsNothing);
    expect(find.textContaining('Tier 資料'), findsNothing);
  });
}
