import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/ua_card.dart';
import '../repositories/providers.dart';
import '../utils/app_error.dart';
import 'owned_cards_view_model.dart';

class CollectionState {
  const CollectionState({this.versions = const {}, this.works = const {}, this.isLoading = false, this.error});

  /// 卡號 -> 所有版本。查過但資料庫沒有的卡號是空清單。
  final Map<String, List<UACard>> versions;

  /// series id -> 作品名稱。
  final Map<int, String> works;
  final bool isLoading;
  final AppError? error;

  CollectionState copyWith({
    Map<String, List<UACard>>? versions,
    Map<int, String>? works,
    bool? isLoading,
    AppError? error,
  }) =>
      CollectionState(
        versions: versions ?? this.versions,
        works: works ?? this.works,
        isLoading: isLoading ?? this.isLoading,
        error: error,
      );
}

/// 持有的卡號對應的卡片資料（圖、名稱、價格）。張數以 ownedCardsViewModelProvider 為準。
class CollectionViewModel extends Notifier<CollectionState> {
  bool _loading = false;

  @override
  CollectionState build() {
    ref.listen(ownedCardsViewModelProvider.select((s) => s.quantities), (_, _) => load());
    // build() return 前不能改 state，延到 microtask
    Future.microtask(() {
      if (ref.mounted) load();
    });
    return const CollectionState(isLoading: true);
  }

  Iterable<String> get _missing =>
      ref.read(ownedCardsViewModelProvider).quantities.keys.where((n) => !state.versions.containsKey(n));

  /// 只抓還沒有資料的卡號；抓的期間又登記了新卡就接著再抓。
  Future<void> load() async {
    if (_loading) return;
    _loading = true;
    try {
      final repo = ref.read(collectionRepositoryProvider);
      for (var numbers = _missing.toList(); numbers.isNotEmpty; numbers = _missing.toList()) {
        state = state.copyWith(isLoading: true);
        final (cards, works) = await (
          repo.fetchCards(numbers),
          state.works.isEmpty ? repo.fetchWorkNames() : Future.value(state.works),
        ).wait;
        if (!ref.mounted) return;
        final found = {for (final number in numbers) number: <UACard>[]};
        for (final card in cards) {
          found[card.cardNumber]?.add(card);
        }
        state = state.copyWith(versions: {...state.versions, ...found}, works: works);
      }
      state = state.copyWith(isLoading: false);
    } catch (e) {
      debugPrint('載入收藏卡片資料失敗: $e');
      if (ref.mounted) state = state.copyWith(isLoading: false, error: const AppError(AppErrorCode.dbConnectionFailed));
    } finally {
      _loading = false;
    }
  }
}

/// autoDispose：離開收藏就丟掉，下次進來重抓最新價。
final collectionViewModelProvider =
    NotifierProvider.autoDispose<CollectionViewModel, CollectionState>(CollectionViewModel.new);
