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

  @override
  PriceMoversState build() {
    // 跟 MetaViewModel 一樣：build() return 前不能改 state，延到 microtask
    Future.microtask(() => load(state.days));
    return const PriceMoversState();
  }

  Future<void> load(int days) async {
    final requestId = ++_requestId;
    state = PriceMoversState(days: days, gainers: state.gainers, losers: state.losers, isLoading: true);
    try {
      final repo = ref.read(priceMoverRepositoryProvider);
      // Future.wait 而不是 record 的 .wait：後者會把錯誤包成 ParallelWaitError，detail 不好讀
      final [gainers, losers] = await Future.wait([
        repo.fetchMovers(days: days, rising: true),
        repo.fetchMovers(days: days, rising: false),
      ]);
      if (!ref.mounted || requestId != _requestId) return;
      state = PriceMoversState(days: days, gainers: gainers, losers: losers);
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
