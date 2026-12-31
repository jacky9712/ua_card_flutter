import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ua_card_flutter/main.dart';
import 'package:ua_card_flutter/models/ua_card.dart';
import 'package:ua_card_flutter/repositories/deck_share_code_repository.dart';
import 'package:ua_card_flutter/repositories/owned_card_store.dart';
import 'package:ua_card_flutter/repositories/providers.dart';
import 'package:ua_card_flutter/screens/deck_detail_screen.dart';
import 'package:ua_card_flutter/widgets/owned_cards_widgets.dart';

import 'helpers/fake_owned_cards.dart';

class _NoShareCode implements DeckShareCodeRepository {
  @override
  Future<DeckShareCode?> findMyShareCode(String deckString) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late FakeOwnedCardStore store;
  late FakeOwnedCardRepository repo;
  late FakeAuth auth;

  setUp(() {
    store = FakeOwnedCardStore();
    repo = FakeOwnedCardRepository();
    auth = FakeAuth();
  });

  Future<void> pump(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        ownedCardStoreProvider.overrideWithValue(store),
        ownedCardRepositoryProvider.overrideWithValue(repo),
        deckShareCodeRepositoryProvider.overrideWithValue(_NoShareCode()),
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: kSupportedLocales,
        localizationsDelegates: kLocalizationsDelegates,
        home: home,
      ),
    ));
    await tester.pump();
    await tester.pump();
  }

  Map<String, int>? local() => store.data[OwnedCardStore.localKey];
  List<UACard> copies(String number, int n, int price) =>
      [for (int i = 0; i < n; i++) UACard(id: number.hashCode, cardNumber: number, price: price)];

  testWidgets('＋／－ 記錄張數，0 張時不能再減', (tester) async {
    await pump(tester, const Scaffold(body: OwnedCardStepper(cardNumber: 'A')));
    IconButton minus() => tester.widget(find.byKey(const Key('ownedCardMinus')));
    expect(minus().onPressed, isNull);
    await tester.tap(find.byKey(const Key('ownedCardPlus')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('ownedCardPlus')));
    await tester.pump();
    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ownedCardMinus')));
    await tester.pump();
    expect(local(), {'A': 1});
  });

  testWidgets('載入失敗：不顯示 0 張、不能改，可以重試', (tester) async {
    auth.currentUser = fakeUser('me');
    repo.failFetch = true;
    await pump(tester, const Scaffold(body: OwnedCardStepper(cardNumber: 'A')));
    expect(find.text('-'), findsOneWidget);
    expect(tester.widget<IconButton>(find.byKey(const Key('ownedCardPlus'))).onPressed, isNull);
    repo.failFetch = false;
    repo.data['me'] = {'A': 3};
    await tester.tap(find.text('重試'));
    await tester.pump();
    await tester.pump();
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('牌組詳情：進度、只看缺的、這副我都有與復原', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    store.data[OwnedCardStore.localKey] = {'A': 4, 'B': 1};
    await pump(
      tester,
      DeckDetailScreen(deckName: 'T', cardsInDeck: [...copies('A', 4, 100), ...copies('B', 4, 800)]),
    );
    expect(find.text('已有 5/8 · 補齊約 ¥2,400'), findsOneWidget);
    expect(find.text('缺 3'), findsOneWidget);
    expect(find.text('x4'), findsNWidgets(2));

    await tester.tap(find.byKey(const Key('deckOnlyMissing')));
    await tester.pump();
    expect(find.text('x4'), findsOneWidget);

    await tester.tap(find.byKey(const Key('deckOwnAll')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(local(), {'A': 4, 'B': 4});
    expect(find.text('已有 8/8 · 已齊'), findsOneWidget);
    expect(find.text('已登記 3 張'), findsOneWidget);

    await tester.tap(find.text('復原'));
    await tester.pump();
    await tester.pump();
    expect(local(), {'A': 4, 'B': 1});
  });

  testWidgets('清單列：登記過卡片才顯示', (tester) async {
    const deck = {'card_needs': [['A', 4, 100]]};
    await pump(tester, const Scaffold(body: DeckOwnershipLine(deck: deck)));
    expect(find.textContaining('已有'), findsNothing);
  });

  testWidgets('清單列：顯示進度，缺卡沒價格時金額加「+」', (tester) async {
    store.data[OwnedCardStore.localKey] = {'A': 1};
    const deck = {'card_needs': [['A', 4, 100], ['B', 1, 0]]};
    await pump(tester, const Scaffold(body: DeckOwnershipLine(deck: deck)));
    expect(find.text('已有 1/5 · 補齊約 ¥300+'), findsOneWidget);
  });
}
