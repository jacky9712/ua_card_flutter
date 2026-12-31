import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../repositories/owned_card_store.dart';
import '../repositories/providers.dart';
import '../utils/app_error.dart';
import '../utils/owned_cards.dart';
import 'auth_view_model.dart';

class OwnedCardsState {
  const OwnedCardsState({
    this.quantities = const {},
    this.isLoading = false,
    this.hasData = false,
    this.canEdit = false,
    this.error,
  });

  /// 卡號 -> 張數，只含大於 0 的。
  final Map<String, int> quantities;
  final bool isLoading;

  /// false 代表還不知道持有哪些卡（載入中或載入失敗），這時不能當成 0 張顯示。
  final bool hasData;

  /// 只有拿到最新資料才能改：用離線快取的舊數字去改，會蓋掉其他裝置的紀錄。
  final bool canEdit;
  final AppError? error;

  int quantityOf(String cardNumber) => quantities[cardNumber] ?? 0;

  OwnedCardsState copyWith({Map<String, int>? quantities, bool? isLoading, AppError? error}) => OwnedCardsState(
        quantities: quantities ?? this.quantities,
        isLoading: isLoading ?? this.isLoading,
        hasData: hasData,
        canEdit: canEdit,
        error: error,
      );
}

class OwnedCardsViewModel extends Notifier<OwnedCardsState> {
  // 換帳號時 build() 會重跑並 +1；舊帳號還沒完成的讀寫看到號碼不同就放棄。
  int _generation = 0;
  // 已經確定存好的內容。畫面先更新、存失敗時退回這裡。
  Map<String, int> _saved = {};
  // 讀寫排成一列依序執行，連點 ＋ 的時候才不會後發先至。
  Future<void> _queue = Future.value();

  @override
  OwnedCardsState build() {
    ref.watch(authViewModelProvider.select((auth) => auth.user?.id));
    _generation++;
    _saved = {};
    _queue = Future.value();
    // build() 不能同步呼叫會馬上改 state 的 async function，見 recommended_deck_view_model.dart。
    final generation = _generation;
    Future.microtask(() {
      if (_isCurrent(generation)) refresh();
    });
    return const OwnedCardsState(isLoading: true);
  }

  bool _isCurrent(int generation) => ref.mounted && generation == _generation;

  /// 正式帳號的 id；匿名或沒登入時是 null，代表存在手機上。
  String? get _cloudUserId {
    final user = ref.read(authRepositoryProvider).currentUser;
    return user == null || user.isAnonymous ? null : user.id;
  }

  Future<T> _enqueue<T>(Future<T> Function() job) {
    final result = _queue.then((_) => job());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<void> refresh() {
    final generation = _generation;
    return _enqueue(() => _load(generation));
  }

  Future<void> _load(int generation) async {
    if (!_isCurrent(generation)) return;
    final store = ref.read(ownedCardStoreProvider);
    final userId = _cloudUserId;
    state = state.copyWith(isLoading: true);
    try {
      final Map<String, int> loaded;
      if (userId == null) {
        loaded = await store.load(OwnedCardStore.localKey) ?? {};
      } else {
        loaded = await _loadCloud(generation, userId);
      }
      if (!_isCurrent(generation)) return;
      // 載入期間使用者又按的張數還在排隊等著存，要留著。
      // 不能改的時候畫面上是離線快取，跟 _saved 不同是正常的，不是使用者改的。
      final current = state.canEdit ? state.quantities : _saved;
      final pending = {
        for (final number in {...current.keys, ..._saved.keys})
          if (current[number] != _saved[number]) number: current[number] ?? 0,
      };
      _saved = loaded;
      state = OwnedCardsState(quantities: _merge(loaded, pending), hasData: true, canEdit: true);
      if (userId != null) await _saveCache(userId);
    } catch (e) {
      debugPrint('載入持有卡片失敗: $e');
      final cached = userId == null ? null : await store.load(userId);
      if (!_isCurrent(generation)) return;
      if (state.canEdit) {
        // 之前已經載入成功過，這次只是重新整理失敗，保留原本的內容。
        state = state.copyWith(isLoading: false);
      } else {
        state = OwnedCardsState(
          quantities: cached ?? const {},
          hasData: cached != null,
          error: const AppError(AppErrorCode.loadOwnedCardsFailed),
        );
      }
    }
  }

  /// 雲端還是空的、手機上有登入前記的張數時，搬到這個帳號。
  Future<Map<String, int>> _loadCloud(int generation, String userId) async {
    final repo = ref.read(ownedCardRepositoryProvider);
    final store = ref.read(ownedCardStoreProvider);
    final cloud = await repo.fetchOwnedCards(userId);
    if (cloud.isNotEmpty) return cloud;
    final local = await store.load(OwnedCardStore.localKey);
    if (local == null || local.isEmpty || !_isCurrent(generation)) return cloud;
    await repo.saveOwnedCards(userId, local);
    await store.clear(OwnedCardStore.localKey);
    return local;
  }

  /// 設定張數（卡號 -> 新的張數）。畫面立刻更新，存失敗會退回並回傳 false。
  Future<bool> setQuantities(Map<String, int> changes) {
    if (!state.canEdit) return Future.value(false);
    final clamped = {for (final e in changes.entries) e.key: e.value.clamp(0, maxOwnedCopies)};
    state = state.copyWith(quantities: _merge(state.quantities, clamped));
    final generation = _generation;
    return _enqueue(() => _flush(generation, clamped.keys));
  }

  Future<bool> _flush(int generation, Iterable<String> numbers) async {
    if (!_isCurrent(generation)) return false;
    final changes = {
      for (final number in numbers)
        if (state.quantities[number] != _saved[number]) number: state.quantityOf(number),
    };
    if (changes.isEmpty) return true; // 前一次已經連同這次的一起存了
    final next = _merge(_saved, changes);
    final userId = _cloudUserId;
    try {
      if (userId == null) {
        await ref.read(ownedCardStoreProvider).save(OwnedCardStore.localKey, next);
      } else {
        await ref.read(ownedCardRepositoryProvider).saveOwnedCards(userId, changes);
      }
    } catch (e) {
      debugPrint('儲存持有卡片失敗: $e');
      if (_isCurrent(generation)) {
        state = state.copyWith(
          quantities: _merge(state.quantities, {for (final number in changes.keys) number: _saved[number] ?? 0}),
        );
      }
      return false;
    }
    if (!_isCurrent(generation)) return true;
    _saved = next;
    if (userId != null) await _saveCache(userId);
    return true;
  }

  Future<void> _saveCache(String userId) async {
    try {
      await ref.read(ownedCardStoreProvider).save(userId, _saved);
    } catch (e) {
      debugPrint('寫入持有卡片快取失敗: $e');
    }
  }

  static Map<String, int> _merge(Map<String, int> base, Map<String, int> changes) =>
      {...base, ...changes}..removeWhere((_, quantity) => quantity <= 0);
}

final ownedCardsViewModelProvider =
    NotifierProvider<OwnedCardsViewModel, OwnedCardsState>(() => OwnedCardsViewModel());
