import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ua_card_flutter/main.dart';
import 'package:ua_card_flutter/models/ua_card.dart';
import 'package:ua_card_flutter/repositories/price_mover_repository.dart';
import 'package:ua_card_flutter/repositories/providers.dart';
import 'package:ua_card_flutter/screens/price_movers_screen.dart';
import 'package:ua_card_flutter/utils/app_error.dart';
import 'package:ua_card_flutter/viewModels/price_movers_view_model.dart';

// 不帶 imageUrl，widget 測試不會建出 CachedNetworkImage。
PriceMover _mover(int id, double pct) => PriceMover(
      card: UACard(id: id, cardNumber: 'UA01BT-00$id', name: '卡$id'),
      oldPrice: 1000,
      newPrice: (1000 * (1 + pct / 100)).round(),
      changePct: pct,
    );

class _FakePriceMoverRepository implements PriceMoverRepository {
  bool fail = false;
  final calls = <(int, bool)>[];

  @override
  Future<List<PriceMover>> fetchMovers({required int days, required bool rising}) async {
    calls.add((days, rising));
    if (fail) throw Exception('rpc down');
    return rising ? [_mover(1, 50.0), _mover(2, 12.5)] : [_mover(3, -30.0)];
  }
}

void main() {
  group('mergeMovers', () {
    final cards = [UACard(id: 1, cardNumber: 'A'), UACard(id: 2, cardNumber: 'B')];

    test('照 RPC 的排名順序，價格四捨五入成整數', () {
      final movers = mergeMovers([
        {'card_id': 2, 'old_price': 999.6, 'new_price': 2000, 'change_pct': 100.0},
        {'card_id': 1, 'old_price': 1000, 'new_price': 1500, 'change_pct': 50},
      ], cards);

      expect(movers.map((m) => m.card.cardNumber), ['B', 'A']);
      expect(movers.first.oldPrice, 1000);
      expect(movers.last.changePct, 50.0);
    });

    test('查不到卡片或欄位壞掉的列略過', () {
      final movers = mergeMovers([
        {'card_id': 99, 'old_price': 100, 'new_price': 200, 'change_pct': 100},
        {'card_id': 1, 'old_price': null, 'new_price': 200, 'change_pct': 100},
        {'card_id': 2, 'old_price': 100, 'new_price': 50, 'change_pct': -50},
      ], cards);

      expect(movers.map((m) => m.card.cardNumber), ['B']);
    });
  });

  group('PriceMoversViewModel', () {
    late _FakePriceMoverRepository repo;
    late ProviderContainer container;

    setUp(() {
      repo = _FakePriceMoverRepository();
      container = ProviderContainer(overrides: [priceMoverRepositoryProvider.overrideWithValue(repo)]);
      addTearDown(container.dispose);
    });

    // 建立 provider 並等 build() 排進 microtask 的第一次載入跑完，後面手動 load 才不會被它蓋掉
    Future<void> init() async {
      final sub = container.listen(priceMoversViewModelProvider, (_, _) {});
      addTearDown(sub.close);
      await Future<void>.delayed(Duration.zero);
    }

    test('同一個期間一次抓漲幅跟跌幅', () async {
      await init();
      await container.read(priceMoversViewModelProvider.notifier).load(30);

      final state = container.read(priceMoversViewModelProvider);
      expect(state.days, 30);
      expect(state.gainers, hasLength(2));
      expect(state.losers, hasLength(1));
      expect(state.error, isNull);
      expect(repo.calls, containsAll([(30, true), (30, false)]));
    });

    test('失敗時回報 loadPriceMoversFailed', () async {
      repo.fail = true;
      await init();
      await container.read(priceMoversViewModelProvider.notifier).load(7);

      final state = container.read(priceMoversViewModelProvider);
      expect(state.isLoading, isFalse);
      expect(state.error?.code, AppErrorCode.loadPriceMoversFailed);
      expect(state.gainers, isEmpty);
    });
  });

  group('PriceMoversScreen', () {
    late _FakePriceMoverRepository repo;

    Future<void> pumpScreen(WidgetTester tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [priceMoverRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: kSupportedLocales,
          localizationsDelegates: kLocalizationsDelegates,
          home: const PriceMoversScreen(),
        ),
      ));
      await tester.pumpAndSettle();
    }

    setUp(() => repo = _FakePriceMoverRepository());

    testWidgets('漲幅榜依序顯示，切到跌幅榜顯示負的', (tester) async {
      await pumpScreen(tester);

      expect(find.text('卡1'), findsOneWidget);
      expect(find.text('+50.0%'), findsOneWidget);
      expect(find.text('¥1,000 → ¥1,500'), findsOneWidget);
      expect(tester.getTopLeft(find.text('卡1')).dy, lessThan(tester.getTopLeft(find.text('卡2')).dy));

      await tester.tap(find.text('跌幅榜'));
      await tester.pumpAndSettle();
      expect(find.text('-30.0%'), findsOneWidget);
    });

    testWidgets('切換期間會用新的天數重抓', (tester) async {
      await pumpScreen(tester);
      repo.calls.clear();

      await tester.tap(find.text('30 天'));
      await tester.pumpAndSettle();
      expect(repo.calls, containsAll([(30, true), (30, false)]));
    });

    testWidgets('失敗時顯示錯誤跟重試', (tester) async {
      repo.fail = true;
      await pumpScreen(tester);

      expect(find.textContaining('載入價格漲跌榜失敗'), findsOneWidget);
      repo.fail = false;
      await tester.tap(find.text('重試'));
      await tester.pumpAndSettle();
      expect(find.text('卡1'), findsOneWidget);
    });
  });
}
