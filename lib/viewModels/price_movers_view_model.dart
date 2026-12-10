import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../repositories/price_mover_repository.dart';
import '../repositories/providers.dart';
import '../utils/app_error.dart';

/// 漲跌榜可選的比較期間（天）。
const priceMoverPeriods = [7, 30];

class PriceMoversState {
  final int days;
  final List<PriceMover> gainers;
  final List<PriceMover> losers;
  final bool isLoading;
  final AppError? error;

  const PriceMoversState({
    this.days = 7,
    this.gainers = const [],
    this.losers = const [],
    this.isLoading = false,
    this.error,
  });
}

class PriceMoversViewModel extends Notifier<PriceMoversState> {
  // 期間切很快時，只採用最後一次請求的結果
  int _requestId = 0;
  // 已抓過的期間：切回來直接顯示，不再打一次 RPC（下拉重整才 force）
  final _cache = <int, PriceMovers>{};

  @override
  PriceMoversState build() {
    // 跟 MetaViewModel 一樣：build() return 前不能改 state，延到 microtask
    Future.microtask(() => load(state.days));
    return const PriceMoversState();
  }

  Future<void> load(int days, {bool force = false}) async {
    final requestId = ++_requestId;
    final cached = _cache[days];
    if (cached != null && !force) {
      state = PriceMoversState(days: days, gainers: cached.gainers, losers: cached.losers);
      return;
    }
    // 載入中先留著目前的清單，畫面上方顯示細進度條，不要整頁變成轉圈
    state = PriceMoversState(days: days, gainers: state.gainers, losers: state.losers, isLoading: true);
    try {
      final movers = await ref.read(priceMoverRepositoryProvider).fetchMovers(days: days);
      if (!ref.mounted) return;
      _cache[days] = movers;
      if (requestId != _requestId) return;
      state = PriceMoversState(days: days, gainers: movers.gainers, losers: movers.losers);
    } catch (e) {
      debugPrint('載入價格漲跌榜失敗: $e');
      if (!ref.mounted || requestId != _requestId) return;
      state = PriceMoversState(days: days, error: AppError(AppErrorCode.loadPriceMoversFailed, detail: '$e'));
    }
  }
}

/// autoDispose：離開漲跌榜就丟掉，下次進來重抓最新價。
final priceMoversViewModelProvider =
    NotifierProvider.autoDispose<PriceMoversViewModel, PriceMoversState>(PriceMoversViewModel.new);
