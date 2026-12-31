import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ua_card_flutter/main.dart';
import 'package:ua_card_flutter/models/ua_card.dart';
import 'package:ua_card_flutter/repositories/price_history_repository.dart';
import 'package:ua_card_flutter/repositories/providers.dart';
import 'package:ua_card_flutter/screens/card_detail_dialog.dart';

import 'helpers/fake_owned_cards.dart';

class _FakePriceHistoryRepository implements PriceHistoryRepository {
  final List<PricePoint> points;
  int? requestedCardId;
  int? requestedDays = -1;
  _FakePriceHistoryRepository(this.points);

  @override
  Future<List<PricePoint>> fetchDailyPrices(int cardId, {int? days}) async {
    requestedCardId = cardId;
    requestedDays = days;
    return points;
  }
}

String _at(DateTime local) => local.toUtc().toIso8601String();

void main() {
  group('toDailyPoints', () {
    test('同一天多筆取最晚那筆，結果依日期由舊到新', () {
      final rows = [
        {'price_jpy': 300, 'created_at': _at(DateTime(2026, 12, 3, 9))},
        {'price_jpy': 120, 'created_at': _at(DateTime(2026, 12, 1, 8))},
        {'price_jpy': 150, 'created_at': _at(DateTime(2026, 12, 1, 20))},
        {'price_jpy': 100, 'created_at': _at(DateTime(2026, 12, 1, 10))},
      ];
      expect(toDailyPoints(rows), [
        PricePoint(DateTime(2026, 12, 1), 150),
        PricePoint(DateTime(2026, 12, 3), 300),
      ]);
    });

    test('price_jpy 是 REAL 時四捨五入；壞資料略過', () {
      final rows = <Map<String, dynamic>>[
        {'price_jpy': 199.6, 'created_at': _at(DateTime(2026, 12, 2, 12))},
        {'price_jpy': null, 'created_at': _at(DateTime(2026, 12, 4, 12))},
        {'price_jpy': 50, 'created_at': 'not-a-date'},
        {'price_jpy': 50},
      ];
      expect(toDailyPoints(rows), [PricePoint(DateTime(2026, 12, 2), 200)]);
    });

    test('空資料回空清單', () {
      expect(toDailyPoints(const []), isEmpty);
    });
  });

  group('filterPriceRange', () {
    final now = DateTime(2026, 12, 10, 15);
    final points = [
      PricePoint(DateTime(2025, 8, 1), 100),
      PricePoint(DateTime(2026, 6, 1), 200),
      PricePoint(DateTime(2026, 11, 1), 300),
      PricePoint(DateTime(2026, 12, 9), 400),
    ];
    test('全部不過濾', () {
      expect(filterPriceRange(points, PriceRange.all, now), points);
    });
    test('1年 / 3個月 / 1個月 依天數往回切', () {
      expect(filterPriceRange(points, PriceRange.year1, now).map((p) => p.priceJpy), [200, 300, 400]);
      expect(filterPriceRange(points, PriceRange.month3, now).map((p) => p.priceJpy), [300, 400]);
      expect(filterPriceRange(points, PriceRange.month1, now).map((p) => p.priceJpy), [400]);
    });
  });

  group('CardDetailDialog 價格區', () {
    Future<_FakePriceHistoryRepository> pump(WidgetTester tester, List<PricePoint> points) async {
      final repo = _FakePriceHistoryRepository(points);
      await tester.pumpWidget(ProviderScope(
        overrides: [priceHistoryRepositoryProvider.overrideWithValue(repo), authRepositoryProvider.overrideWithValue(FakeAuth()), ownedCardStoreProvider.overrideWithValue(FakeOwnedCardStore())],
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: kSupportedLocales,
          localizationsDelegates: kLocalizationsDelegates,
          home: Scaffold(body: CardDetailDialog(card: UACard(id: 42, cardNumber: 'UA01BT/TST-1-001'))),
        ),
      ));
      await tester.pumpAndSettle();
      return repo;
    }

    testWidgets('顯示最新價與區間漲跌', (tester) async {
      final repo = await pump(tester, [
        PricePoint(DateTime(2026, 11, 1), 1000),
        PricePoint(DateTime(2026, 11, 20), 900),
        PricePoint(DateTime(2026, 12, 9), 1200),
      ]);
      expect(repo.requestedCardId, 42);
      expect(find.text('¥1,200'), findsOneWidget);
      expect(find.text('▲ 200 (20.0%)'), findsOneWidget);
    });

    testWidgets('下跌顯示 ▼', (tester) async {
      await pump(tester, [
        PricePoint(DateTime(2026, 12, 1), 500),
        PricePoint(DateTime(2026, 12, 9), 400),
      ]);
      expect(find.text('▼ 100 (-20.0%)'), findsOneWidget);
    });

    testWidgets('預設顯示全部歷史，切到 1個月 只算近期漲跌', (tester) async {
      final today = DateTime.now();
      final d = DateTime(today.year, today.month, today.day);
      final repo = await pump(tester, [
        PricePoint(d.subtract(const Duration(days: 400)), 500),
        PricePoint(d.subtract(const Duration(days: 10)), 800),
        PricePoint(d, 1000),
      ]);
      expect(repo.requestedDays, isNull); // 一次抓全部
      expect(find.text('▲ 500 (100.0%)'), findsOneWidget);

      await tester.tap(find.text('1個月'));
      await tester.pumpAndSettle();
      expect(find.text('¥1,000'), findsOneWidget);
      expect(find.text('▲ 200 (25.0%)'), findsOneWidget);
    });

    testWidgets('手機窄螢幕（320 寬）大金額 + 長百分比不溢出', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final today = DateTime.now();
      final d = DateTime(today.year, today.month, today.day);
      await pump(tester, [
        PricePoint(d.subtract(const Duration(days: 500)), 1234),
        PricePoint(d, 1234567),
      ]);
      expect(find.text('¥1,234,567'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // 四個範圍按鈕都看得到
      for (final t in ['1個月', '3個月', '1年', '全部']) {
        expect(find.text(t), findsOneWidget);
      }
    });

    testWidgets('沒有歷史價格顯示提示', (tester) async {
      await pump(tester, const []);
      expect(find.text('暫無歷史價格數據'), findsOneWidget);
    });

    testWidgets('只有一天資料也能畫，不顯示漲跌', (tester) async {
      await pump(tester, [PricePoint(DateTime(2026, 12, 9), 800)]);
      expect(find.text('¥800'), findsOneWidget);
      expect(find.textContaining('▲'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
