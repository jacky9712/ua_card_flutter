import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/ua_card.dart';
import '../repositories/providers.dart';
import 'auth_view_model.dart';
import '../utils/app_error.dart';
import '../utils/deck_qr_codec.dart';
import '../utils/owned_cards.dart';

class DeckState {
  final Map<int, int> deckMap;
  final Map<int, UACard> deckCardDetails;
  final List<Map<String, dynamic>> myDecks;
  final bool isLoading;
  final AppError? error;
  final int? editingDeckId; // 🔥 追蹤目前正在編輯的牌組 ID
  final bool isOffline; // 雲端牌組抓取失敗，清單裡的雲端部分來自上次同步的快取
  final bool offlineWithoutCache; // 離線而且這個帳號從沒同步過，清單裡沒有任何雲端牌組

  DeckState({
    this.deckMap = const {},
    this.deckCardDetails = const {},
    this.myDecks = const [],
    this.isLoading = false,
    this.error,
    this.editingDeckId,
    this.isOffline = false,
    this.offlineWithoutCache = false,
  });

  int get totalDeckCount => deckMap.values.fold(0, (sum, qty) => sum + qty);
  
  int get totalDeckPrice {
    int total = 0;
    deckMap.forEach((id, qty) {
      final card = deckCardDetails[id];
      if (card?.price != null) total += card!.price! * qty;
    });
    return total;
  }

  /// 把 deckMap 依張數展開成卡片清單（給預覽畫面用）；沒有詳細資料的卡跳過。
  List<UACard> get expandedCards {
    final List<UACard> expandedCards = [];
    deckMap.forEach((cardId, quantity) {
      final card = deckCardDetails[cardId];
      if (card != null) {
        for (int i = 0; i < quantity; i++) {
          expandedCards.add(card);
        }
      }
    });
    return expandedCards;
  }

  DeckState copyWith({
    Map<int, int>? deckMap,
    Map<int, UACard>? deckCardDetails,
    List<Map<String, dynamic>>? myDecks,
    bool? isLoading,
    AppError? error,
    int? editingDeckId,
    bool clearEditingId = false, // 用於手動重置
    bool? isOffline,
    bool? offlineWithoutCache,
  }) {
    return DeckState(
      deckMap: deckMap ?? this.deckMap,
      deckCardDetails: deckCardDetails ?? this.deckCardDetails,
      myDecks: myDecks ?? this.myDecks,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      editingDeckId: clearEditingId ? null : (editingDeckId ?? this.editingDeckId),
      isOffline: isOffline ?? this.isOffline,
      offlineWithoutCache: offlineWithoutCache ?? this.offlineWithoutCache,
    );
  }
}

class DeckViewModel extends Notifier<DeckState> {
  @override
  DeckState build() {
    // 監聽 Auth 狀態，一旦使用者更換，就重新整理牌組清單
    ref.listen(authViewModelProvider, (previous, next) {
      if (previous?.user?.id != next.user?.id) {
        fetchMyDecks();
      }
    });
    return DeckState();
  }

  void updateCardQuantity(UACard card, int delta) {
    final cardId = card.id!;
    final currentQty = state.deckMap[cardId] ?? 0;
    final newQty = (currentQty + delta).clamp(0, 4);

    final newDeckMap = Map<int, int>.from(state.deckMap);
    final newDetails = Map<int, UACard>.from(state.deckCardDetails);

    if (newQty == 0) {
      newDeckMap.remove(cardId);
      newDetails.remove(cardId);
    } else {
      newDeckMap[cardId] = newQty;
      newDetails[cardId] = card;
    }
    state = state.copyWith(deckMap: newDeckMap, deckCardDetails: newDetails);
  }

  // 🔥 修改：載入編輯時紀錄 ID (改為 int? 以相容預覽模式)
  void loadDeckForEditing(int? deckId, List<UACard> cards) {
    final Map<int, int> newMap = {};
    final Map<int, UACard> newDetails = {};
    for (var card in cards) {
      if (card.id != null) {
        newMap[card.id!] = (newMap[card.id!] ?? 0) + 1;
        newDetails[card.id!] = card;
      }
    }
    state = state.copyWith(
      deckMap: newMap,
      deckCardDetails: newDetails,
      editingDeckId: deckId,
    );
  }

  // 清空編輯狀態（例如手動點擊「新增牌組」時）
  void clearEditor() {
    state = state.copyWith(
      deckMap: {},
      deckCardDetails: {},
      clearEditingId: true,
    );
  }

  // 🔥 將一組卡片（例如上位卡組推薦）載入編輯器，並視為「全新牌組」（不覆蓋任何既有牌組）
  void loadCardsForNewDeck(List<UACard> cards) {
    final Map<int, int> newMap = {};
    final Map<int, UACard> newDetails = {};
    for (var card in cards) {
      if (card.id != null) {
        newMap[card.id!] = (newMap[card.id!] ?? 0) + 1;
        newDetails[card.id!] = card;
      }
    }
    state = state.copyWith(
      deckMap: newMap,
      deckCardDetails: newDetails,
      clearEditingId: true,
    );
  }

  int _calculateLocalDeckPrice(Map<String, dynamic> deck) {
    final List<dynamic> cards = deck['cards'] ?? [];
    int total = 0;
    for (final item in cards) {
      final int qty = (item['quantity'] ?? 0) as int;
      final price = item['card_data']?['price'];
      if (price != null) total += (price as num).toInt() * qty;
    }
    return total;
  }

  /// 讓本機牌組也帶 card_needs，清單算持有張數時跟雲端牌組同一種格式。
  List<List<Object>> _localDeckNeeds(Map<String, dynamic> deck) => encodeCardNeeds([
        for (final item in (deck['cards'] ?? []) as List)
          if (item['card_data']?['card_number'] != null)
            (
              cardNumber: item['card_data']['card_number'] as String,
              quantity: (item['quantity'] ?? 0) as int,
              price: ((item['card_data']['price'] ?? 0) as num).toInt(),
            ),
      ]);

  Future<void> fetchMyDecks() async {
    state = state.copyWith(isLoading: true);
    final deckRepo = ref.read(deckRepositoryProvider);
    final authRepo = ref.read(authRepositoryProvider);
    final user = authRepo.currentUser;

    try {
      final rawLocalDecks = await deckRepo.fetchLocalDecks();
      final localDecks = rawLocalDecks
          .map((deck) => {...deck, 'total_price': _calculateLocalDeckPrice(deck), 'card_needs': _localDeckNeeds(deck)})
          .toList();
      List<Map<String, dynamic>> remoteDecks = [];
      bool isOffline = false;
      bool offlineWithoutCache = false;
      if (user != null && !user.isAnonymous) {
        // 快取的 load/save 絕不丟例外，所以內層 catch 只會接到雲端錯誤
        final cache = ref.read(myDeckCacheStoreProvider);
        try {
          remoteDecks = await deckRepo.fetchRemoteDecks(user.id);
          await cache.saveDecks(user.id, remoteDecks);
        } catch (e) {
          debugPrint('抓取雲端牌組失敗，改用快取: $e');
          isOffline = true;
          final cached = await cache.loadDecks(user.id);
          offlineWithoutCache = cached == null;
          remoteDecks = cached ?? [];
        }
      }
      state = state.copyWith(
        myDecks: [...localDecks, ...remoteDecks],
        isLoading: false,
        isOffline: isOffline,
        offlineWithoutCache: offlineWithoutCache,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        isOffline: false,
        offlineWithoutCache: false,
        error: const AppError(AppErrorCode.loadDecksFailed),
      );
    }
  }

  Future<bool> saveCurrentDeck(String deckName) async {
    if (state.totalDeckCount != 50) {
      state = state.copyWith(error: const AppError(AppErrorCode.deckMustBe50));
      return false;
    }

    final deckRepo = ref.read(deckRepositoryProvider);
    final authRepo = ref.read(authRepositoryProvider);
    final user = authRepo.currentUser;
    final bool isRealUser = user != null && !user.isAnonymous;

    try {
      state = state.copyWith(isLoading: true, error: null);
      
      // 1. 如果是「編輯舊牌組」，儲存前先刪除舊的 (或之後實作 Update RPC)
      if (state.editingDeckId != null) {
        await deleteDeck(state.editingDeckId!);
      }

      int? detectedSeriesId;
      String? coverCardUrl;
      if (state.deckMap.isNotEmpty) {
        final firstCard = state.deckCardDetails.values.first;
        detectedSeriesId = firstCard.seriesId;
        coverCardUrl = firstCard.imageUrl;
      }

      if (!isRealUser) {
        final List<Map<String, dynamic>> localCards = [];
        state.deckMap.forEach((id, qty) {
          final c = state.deckCardDetails[id]!;
          localCards.add({
            'quantity': qty,
            'card_data': {
              'id': c.id, 'card_number': c.cardNumber, 'name': c.name, 
              'image_url': c.imageUrl, 'color': c.color, 'energy_req': c.energyReq,
              'trigger_text': c.triggerText, 'price': c.price, 'series_id': c.seriesId,
              'effect_text': c.effectText,
            }
          });
        });
        await deckRepo.saveLocalDeck({'name': deckName, 'series_id': detectedSeriesId, 'cover_card_url': coverCardUrl, 'cards': localCards});
      } else {
        final List<Map<String, dynamic>> cardsJson = [];
        state.deckMap.forEach((id, qty) => cardsJson.add({'card_id': id, 'quantity': qty}));
        await deckRepo.saveRemoteDeck(name: deckName, seriesId: detectedSeriesId, coverCardUrl: coverCardUrl, cards: cardsJson);
      }

      // 🔥 2. 關鍵：儲存後自動觸發重新整理
      await fetchMyDecks();

      // 3. 重置編輯器
      state = state.copyWith(isLoading: false, deckMap: {}, deckCardDetails: {}, clearEditingId: true);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: AppError(AppErrorCode.saveDeckFailed, detail: '$e'));
      return false;
    }
  }

  Future<bool> deleteDeck(int deckId) async {
    final deckRepo = ref.read(deckRepositoryProvider);
    try {
      if (deckId < 0) {
        await deckRepo.deleteLocalDeck(deckId);
      } else {
        await deckRepo.deleteRemoteDeck(deckId);
      }
      // 刪除後也自動重新整理
      await fetchMyDecks();
      return true;
    } catch (e) {
      return false;
    }
  }

  Future<List<UACard>> fetchCardsForDeck(int deckId) async {
    final deckRepo = ref.read(deckRepositoryProvider);
    try {
      if (deckId < 0) {
        final deck = state.myDecks.firstWhere((d) => d['id'] == deckId);
        final List<dynamic> cards = deck['cards'] ?? [];
        final List<UACard> expanded = [];
        for (var item in cards) {
          final cardData = item['card_data'];
          final card = UACard(
            id: cardData['id'], cardNumber: cardData['card_number'],
            name: cardData['name'], imageUrl: cardData['image_url'],
            color: cardData['color'], energyReq: cardData['energy_req'],
            triggerText: cardData['trigger_text'], price: cardData['price'],
            seriesId: cardData['series_id'],
            effectText: cardData['effect_text'],
          );
          for (int i = 0; i < item['quantity']; i++) {
            expanded.add(card);
          }
        }
        return expanded;
      }
      final user = ref.read(authRepositoryProvider).currentUser;
      final bool canCache = user != null && !user.isAnonymous;
      final cache = ref.read(myDeckCacheStoreProvider);
      try {
        final cards = await deckRepo.fetchRemoteDeckCards(deckId);
        if (canCache && cards.isNotEmpty) await cache.saveDeckCards(user.id, deckId, cards);
        return cards;
      } catch (e) {
        debugPrint('抓取雲端牌組卡表失敗，改用快取: $e');
        if (!canCache) return [];
        return await cache.loadDeckCards(user.id, deckId) ?? [];
      }
    } catch (e) {
      return [];
    }
  }

  Future<bool> importDeckFromQR(String qrData) async {
    final targetCounts = DeckQrCodec.decode(qrData);
    if (targetCounts == null) {
      state = state.copyWith(error: const AppError(AppErrorCode.importDeckFailed));
      return false;
    }
    state = state.copyWith(isLoading: true, error: null);
    try {
      final cardRepo = ref.read(cardRepositoryProvider);
      final List<UACard> cards = await cardRepo.fetchCardsByNumbers(targetCounts.keys.toList());
      final Map<int, int> newDeckMap = {};
      final Map<int, UACard> newDetails = {};
      final Set<String> processedNumbers = {};
      for (var card in cards) {
        if (processedNumbers.contains(card.cardNumber)) continue;
        final int? qty = targetCounts[card.cardNumber];
        if (card.id != null && qty != null) {
          newDeckMap[card.id!] = qty;
          newDetails[card.id!] = card;
          processedNumbers.add(card.cardNumber);
        }
      }
      if (newDeckMap.isEmpty) {
        // 沒有任何卡對得上：視為失敗，保留目前正在編輯的牌組
        state = state.copyWith(isLoading: false, error: const AppError(AppErrorCode.importDeckFailed));
        return false;
      }
      state = state.copyWith(deckMap: newDeckMap, deckCardDetails: newDetails, isLoading: false, clearEditingId: true);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: AppError(AppErrorCode.importDeckFailed, detail: '$e'));
      return false;
    }
  }
}

final deckViewModelProvider = NotifierProvider<DeckViewModel, DeckState>(() => DeckViewModel());
