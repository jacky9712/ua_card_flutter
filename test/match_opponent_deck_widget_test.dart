import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ua_card_flutter/l10n/app_localizations.dart';
import 'package:ua_card_flutter/repositories/auth_repository.dart';
import 'package:ua_card_flutter/repositories/deck_repository.dart';
import 'package:ua_card_flutter/repositories/match_record_repository.dart';
import 'package:ua_card_flutter/repositories/my_deck_cache_store.dart';
import 'package:ua_card_flutter/repositories/opponent_repository.dart';
import 'package:ua_card_flutter/repositories/providers.dart';
import 'package:ua_card_flutter/repositories/recommended_deck_cache_store.dart';
import 'package:ua_card_flutter/repositories/recommended_deck_repository.dart';
import 'package:ua_card_flutter/screens/create_match_record_screen.dart';
import 'package:ua_card_flutter/screens/match_records_screen.dart';

class _Auth implements AuthRepository {
  @override
  User? get currentUser =>
      User(id: 'me', appMetadata: const {}, userMetadata: const {}, aud: 'authenticated', createdAt: '');
  @override
  Stream<AuthState> get onAuthStateChange => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Matches implements MatchRecordRepository {
  _Matches([this.records = const []]);
  final List<Map<String, dynamic>> records;
  Map<String, dynamic>? created;

  @override
  Future<List<Map<String, dynamic>>> fetchMyMatchRecords() async => records;

  @override
  Future<void> createMatchRecord({
    String? opponentId,
    String? opponentNameText,
    int? playerDeckId,
    String? deckNameSnapshot,
    String? deckTier,
    String? opponentDeckName,
    bool? wentFirst,
    required String result,
    String? note,
    int? meetupPostId,
  }) async {
    created = {'opponent': opponentNameText, 'deck': opponentDeckName, 'first': wentFirst};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Opponents implements OpponentRepository {
  @override
  Future<List<Map<String, dynamic>>> fetchKnownOpponents() async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Decks implements DeckRepository {
  @override
  Future<List<Map<String, dynamic>>> fetchRemoteDecks(String userId) async => [];
  @override
  Future<List<Map<String, dynamic>>> fetchLocalDecks() async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DeckCache implements MyDeckCacheStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<Never>.error(Exception('no cache'));
}

class _Recommended implements RecommendedDeckRepository {
  @override
  Future<List<Map<String, dynamic>>> fetchRecommendedDecks() async => [
        {'id': 1, 'name': 'エミリア', 'tier': 'Tier1', 'series': {'name_zh': 'Re:Zero', 'series_code': 'UA40BT'}},
        {'id': 2, 'name': 'シモン・カミナ', 'tier': 'Tier1', 'series': {'name_zh': '天元突破', 'series_code': 'UA57BT'}},
      ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecommendedCache implements RecommendedDeckCacheStore {
  @override
  Future<List<Map<String, dynamic>>?> loadDecks() async => null;
  @override
  Future<void> saveDecks(List<Map<String, dynamic>> decks) async {}
}

Future<void> _pump(WidgetTester tester, Widget screen, _Matches matches, {String locale = 'zh'}) async {
  // 一般手機的寬度
  tester.view.physicalSize = const Size(360, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authRepositoryProvider.overrideWithValue(_Auth()),
      matchRecordRepositoryProvider.overrideWithValue(matches),
      opponentRepositoryProvider.overrideWithValue(_Opponents()),
      deckRepositoryProvider.overrideWithValue(_Decks()),
      myDeckCacheStoreProvider.overrideWithValue(_DeckCache()),
      recommendedDeckRepositoryProvider.overrideWithValue(_Recommended()),
      recommendedDeckCacheStoreProvider.overrideWithValue(_RecommendedCache()),
    ],
    child: MaterialApp(
      theme: ThemeData.dark(),
      locale: Locale(locale),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: screen,
    ),
  ));
  await tester.pumpAndSettle();
}

Finder get _searchField => find.widgetWithIcon(TextField, Icons.search);

void main() {
  Future<void> openPicker(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField).first, '阿明');
    await tester.tap(find.text('選擇或輸入對手的牌組'));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.ensureVisible(find.byType(ElevatedButton));
    await tester.tap(find.byType(ElevatedButton));
    await tester.pump();
  }

  testWidgets('用系列名搜尋上位牌組並選先攻，存檔時一起送出', (tester) async {
    final matches = _Matches();
    await _pump(tester, const CreateMatchRecordScreen(), matches);
    await openPicker(tester);
    await tester.enterText(_searchField, '天元');
    await tester.pumpAndSettle();
    expect(find.text('エミリア'), findsNothing);
    await tester.tap(find.text('シモン・カミナ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('先攻'));
    await save(tester);

    expect(matches.created, {'opponent': '阿明', 'deck': 'シモン・カミナ', 'first': true});
  });

  testWidgets('名單上沒有的牌組可以直接輸入；先後攻再點一次會取消', (tester) async {
    final matches = _Matches();
    await _pump(tester, const CreateMatchRecordScreen(), matches);
    await openPicker(tester);
    await tester.enterText(_searchField, ' 自創牌組 ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('使用「自創牌組」'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('後攻'));
    await tester.pump();
    await tester.tap(find.text('後攻'));
    await save(tester);

    expect(matches.created, {'opponent': '阿明', 'deck': '自創牌組', 'first': null});
  });

  final records = <Map<String, dynamic>>[
    {
      'id': 1, 'player_id': 'me', 'opponent_name_text': '阿明', 'result': 'loss',
      'deck_name_snapshot': 'エミリア', 'opponent_deck_name': 'シモン・カミナ', 'went_first': true,
    },
    {
      'id': 2, 'player_id': 'other', 'opponent_id': 'me', 'player_profile': {'display_name': '小華'}, 'result': 'loss',
      'deck_name_snapshot': '白哉', 'deck_tier': 'Tier1.5', 'went_first': true,
    },
  ];

  testWidgets('紀錄列表顯示雙方牌組；別人記我的紀錄，他的牌組標成對手牌組', (tester) async {
    await _pump(tester, const MatchRecordsScreen(), _Matches(records));

    expect(find.text('エミリア vs シモン・カミナ · 先攻'), findsOneWidget);
    expect(find.text('vs 白哉(Tier1.5) · 後攻'), findsOneWidget);
    expect(find.text('先攻 0% (0勝 1敗 0和)'), findsOneWidget);
    expect(find.text('後攻 100% (1勝 0敗 0和)'), findsOneWidget);
  });

  testWidgets('點我的牌組會列出對上各牌組的戰績', (tester) async {
    await _pump(tester, const MatchRecordsScreen(), _Matches(records));
    await tester.tap(find.text('依牌組'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('エミリア'));
    await tester.pumpAndSettle();

    expect(find.text('「エミリア」對上各牌組'), findsOneWidget);
    expect(find.text('シモン・カミナ'), findsOneWidget);
    expect(find.text('白哉'), findsNothing);
  });

  testWidgets('舊紀錄沒有新欄位時照常顯示，不出現先後攻統計', (tester) async {
    await _pump(tester, const MatchRecordsScreen(), _Matches([
      {'id': 1, 'player_id': 'me', 'opponent_name_text': '阿明', 'deck_name_snapshot': 'エミリア', 'result': 'win'},
    ]));

    expect(find.text('エミリア'), findsOneWidget);
    expect(find.textContaining('先攻'), findsNothing);
  });

  for (final locale in ['ja', 'en']) {
    testWidgets('$locale 介面在窄螢幕不會溢位', (tester) async {
      await _pump(tester, const MatchRecordsScreen(), _Matches(records), locale: locale);
      expect(tester.takeException(), isNull);
    });
  }
}
