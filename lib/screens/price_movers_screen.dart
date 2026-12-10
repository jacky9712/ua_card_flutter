import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../l10n/l10n_ext.dart';
import '../repositories/price_mover_repository.dart';
import '../theme/app_theme.dart';
import '../viewModels/price_movers_view_model.dart';
import '../widgets/wide_web_content.dart';
import 'card_detail_dialog.dart';

/// 價格漲跌榜：漲幅 / 跌幅兩個分頁，上方切換比較期間。
class PriceMoversScreen extends ConsumerWidget {
  const PriceMoversScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(priceMoversViewModelProvider);
    final notifier = ref.read(priceMoversViewModelProvider.notifier);

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.priceMoversTitle, style: const TextStyle(fontWeight: FontWeight.bold)),
          backgroundColor: Colors.transparent,
          elevation: 0,
          centerTitle: true,
          bottom: TabBar(
            indicatorColor: AppColors.gold,
            labelColor: AppColors.gold,
            unselectedLabelColor: Colors.grey,
            tabs: [
              Tab(icon: const Icon(Icons.trending_up, color: AppColors.priceUp), text: l10n.priceGainers),
              Tab(icon: const Icon(Icons.trending_down, color: AppColors.priceDown), text: l10n.priceLosers),
            ],
          ),
        ),
        body: WideWebContent(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(
                  children: [
                    for (final days in priceMoverPeriods)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(l10n.pricePeriodDays(days)),
                          selected: state.days == days,
                          onSelected: (_) {
                            if (state.days != days) notifier.load(days);
                          },
                        ),
                      ),
                  ],
                ),
              ),
              // 切期間時舊清單留著，只在上方顯示細進度條
              SizedBox(
                height: 2,
                child: state.isLoading && (state.gainers.isNotEmpty || state.losers.isNotEmpty)
                    ? const LinearProgressIndicator(color: AppColors.gold, backgroundColor: Colors.transparent)
                    : null,
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _MoverList(state: state, movers: state.gainers, onRetry: () => notifier.load(state.days, force: true)),
                    _MoverList(state: state, movers: state.losers, onRetry: () => notifier.load(state.days, force: true)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MoverList extends StatelessWidget {
  const _MoverList({required this.state, required this.movers, required this.onRetry});

  final PriceMoversState state;
  final List<PriceMover> movers;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (state.isLoading && movers.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = state.error;
    return RefreshIndicator(
      onRefresh: onRetry,
      child: movers.isEmpty
          // 沒資料也要能下拉重整，所以包成可捲的 ListView
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(40),
              children: [
                if (error != null) ...[
                  Center(child: Text(error.localize(l10n), style: const TextStyle(color: Colors.grey))),
                  TextButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh, size: 18), label: Text(l10n.retry)),
                ] else
                  Center(child: Text(l10n.noPriceMovers, style: const TextStyle(color: Colors.grey))),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              itemCount: movers.length,
              itemBuilder: (context, index) => _MoverTile(rank: index + 1, mover: movers[index]),
            ),
    );
  }
}

class _MoverTile extends StatelessWidget {
  const _MoverTile({required this.rank, required this.mover});

  final int rank;
  final PriceMover mover;

  @override
  Widget build(BuildContext context) {
    final card = mover.card;
    final rising = mover.changePct > 0;
    final changeColor = rising ? AppColors.priceUp : AppColors.priceDown;
    final yen = NumberFormat.decimalPattern();
    final imageUrl = card.imageUrl;

    return Card(
      key: ValueKey('priceMover_${card.id}'),
      color: AppColors.surface,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showDialog(context: context, builder: (_) => CardDetailDialog(card: card)),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              SizedBox(
                width: 28,
                child: Text(
                  '$rank',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w900, color: rank <= 3 ? AppColors.gold : Colors.grey),
                ),
              ),
              const SizedBox(width: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  width: 40,
                  height: 56,
                  child: imageUrl == null
                      ? const ColoredBox(color: AppColors.surfaceHigh)
                      : CachedNetworkImage(
                          imageUrl: imageUrl,
                          fit: BoxFit.cover,
                          errorWidget: (_, _, _) => const ColoredBox(color: AppColors.surfaceHigh),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(card.name ?? card.cardNumber,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 2),
                    Text(card.cardNumber, style: const TextStyle(color: Colors.grey, fontSize: 12)),
                    const SizedBox(height: 2),
                    Text('¥${yen.format(mover.oldPrice)} → ¥${yen.format(mover.newPrice)}',
                        style: const TextStyle(color: AppColors.priceText, fontSize: 12)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${rising ? '+' : ''}${mover.changePct.toStringAsFixed(1)}%',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: changeColor),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
