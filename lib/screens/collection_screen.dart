import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../l10n/l10n_ext.dart';
import '../theme/app_theme.dart';
import '../utils/card_collection.dart';
import '../utils/owned_cards.dart';
import '../viewModels/collection_view_model.dart';
import '../viewModels/owned_cards_view_model.dart';
import '../widgets/owned_cards_widgets.dart';
import '../widgets/wide_web_content.dart';
import 'card_detail_dialog.dart';
import 'deck_builder_screen.dart';

/// 我的收藏：登記過的卡片，依作品分組，附張數與估計總價。
class CollectionScreen extends ConsumerStatefulWidget {
  const CollectionScreen({super.key});

  @override
  ConsumerState<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends ConsumerState<CollectionScreen> {
  final Set<String?> _collapsed = {};

  void _register() =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => const DeckBuilderScreen(registerOnly: true)));

  String _price(CollectionTotals totals) => context.l10n
      .collectionPrice('¥${NumberFormat.decimalPattern().format(totals.price)}${totals.unpricedCopies > 0 ? '+' : ''}');

  /// 減到 0 張那一列會直接消失，給一個復原的機會。
  Future<void> _decrease(CollectionEntry entry) async {
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(ownedCardsViewModelProvider.notifier);
    final l10n = context.l10n;
    final quantity = ref.read(ownedCardsViewModelProvider).quantityOf(entry.cardNumber);
    if (quantity > 1) return changeOwnedCount(context, ref, entry.cardNumber, -1);
    if (quantity == 0) return;
    final saved = await notifier.setQuantities({entry.cardNumber: 0});
    messenger.showSnackBar(saved
        ? SnackBar(
            content: Text(l10n.removedFromCollection(entry.card?.name ?? entry.cardNumber)),
            persist: false,
            action: SnackBarAction(
              label: l10n.undo,
              onPressed: () async {
                if (!await notifier.setQuantities({entry.cardNumber: quantity})) {
                  messenger.showSnackBar(SnackBar(content: Text(l10n.errSaveOwnedCardsFailed)));
                }
              },
            ),
          )
        : SnackBar(content: Text(l10n.errSaveOwnedCardsFailed)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final owned = ref.watch(ownedCardsViewModelProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.collectionTitle, style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
      ),
      floatingActionButton: owned.quantities.isEmpty
          ? null
          : FloatingActionButton.extended(
              key: const Key('collectionRegister'),
              onPressed: _register,
              backgroundColor: AppColors.gold,
              foregroundColor: Colors.black,
              icon: const Icon(Icons.add),
              label: Text(l10n.registerCards),
            ),
      body: WideWebContent(
        child: RefreshIndicator(
          onRefresh: () async {
            await ref.read(ownedCardsViewModelProvider.notifier).refresh();
            if (mounted) await ref.read(collectionViewModelProvider.notifier).load();
          },
          child: _buildBody(owned),
        ),
      ),
    );
  }

  Widget _buildBody(OwnedCardsState owned) {
    final l10n = context.l10n;
    final collection = ref.watch(collectionViewModelProvider);
    final bool firstLoad = collection.isLoading && collection.versions.isEmpty && owned.quantities.isNotEmpty;
    if ((owned.isLoading && !owned.hasData) || firstLoad) return const Center(child: CircularProgressIndicator());

    if (owned.quantities.isEmpty) {
      // 空畫面也要能下拉重整
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 100, 24, 24),
        children: [
          const Icon(Icons.inventory_2_outlined, size: 56, color: Colors.grey),
          const SizedBox(height: 16),
          if (owned.hasData) ...[
            Text(l10n.collectionEmpty, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            Center(
              child: FilledButton.icon(
                key: const Key('collectionRegister'),
                onPressed: _register,
                icon: const Icon(Icons.add),
                label: Text(l10n.registerCards),
              ),
            ),
          ],
          const OwnedCardsError(),
        ],
      );
    }

    final groups = groupCollection(quantities: owned.quantities, versions: collection.versions, works: collection.works);
    // 攤平成一列一列，卡片再多也只建看得到的
    final rows = <Object>[
      for (final group in groups) ...[
        group,
        if (!_collapsed.contains(group.work)) ...group.entries,
      ],
    ];
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      itemCount: rows.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) return _buildSummary(CollectionTotals(groups.expand((g) => g.entries)), collection);
        return switch (rows[index - 1]) {
          final CollectionGroup group => _buildGroupHeader(group),
          final CollectionEntry entry => _buildEntry(entry, owned),
          _ => const SizedBox.shrink(),
        };
      },
    );
  }

  Widget _buildSummary(CollectionTotals totals, CollectionState collection) {
    final l10n = context.l10n;
    final error = collection.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${l10n.collectionTotals(totals.kinds, totals.copies)} · ${_price(totals)}',
          key: const Key('collectionSummary'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.gold),
        ),
        const SizedBox(height: 2),
        Text(l10n.collectionPriceHint, style: const TextStyle(fontSize: 11, color: Colors.grey)),
        const OwnedCardsError(),
        if (error != null)
          Row(
            children: [
              Expanded(child: Text(error.localize(l10n), style: const TextStyle(fontSize: 12, color: Colors.grey))),
              TextButton(
                onPressed: () => ref.read(collectionViewModelProvider.notifier).load(),
                child: Text(l10n.retry),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildGroupHeader(CollectionGroup group) {
    final l10n = context.l10n;
    final bool collapsed = _collapsed.contains(group.work);
    return InkWell(
      key: Key('collectionGroup_${group.work}'),
      onTap: () => setState(() => collapsed ? _collapsed.remove(group.work) : _collapsed.add(group.work)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 16, 0, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(group.work ?? l10n.uncategorizedSeries,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text(
                    '${l10n.collectionTotals(group.totals.kinds, group.totals.copies)} · ${_price(group.totals)}',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
            Icon(collapsed ? Icons.expand_more : Icons.expand_less, color: Colors.grey),
          ],
        ),
      ),
    );
  }

  Widget _buildEntry(CollectionEntry entry, OwnedCardsState owned) {
    final l10n = context.l10n;
    final card = entry.card;
    final imageUrl = card?.imageUrl;
    return Card(
      key: ValueKey('collection_${entry.cardNumber}'),
      color: AppColors.surface,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: card == null ? null : () => showDialog(context: context, builder: (_) => CardDetailDialog(card: card)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 2, 8),
          child: Row(
            children: [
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
                    Text(card?.name ?? entry.cardNumber,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(entry.cardNumber, style: const TextStyle(color: Colors.grey, fontSize: 12)),
                    if (entry.unitPrice > 0)
                      Text('¥${NumberFormat.decimalPattern().format(entry.unitPrice)}',
                          style: const TextStyle(color: AppColors.priceText, fontSize: 12)),
                  ],
                ),
              ),
              IconButton(
                key: Key('collectionMinus_${entry.cardNumber}'),
                icon: const Icon(Icons.remove, size: 20),
                tooltip: l10n.ownedDecrease,
                onPressed: owned.canEdit ? () => _decrease(entry) : null,
              ),
              SizedBox(
                width: 24,
                child: Text('${entry.quantity}',
                    textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
              IconButton(
                key: Key('collectionPlus_${entry.cardNumber}'),
                icon: const Icon(Icons.add, size: 20),
                tooltip: l10n.ownedIncrease,
                onPressed: owned.canEdit && entry.quantity < maxOwnedCopies
                    ? () => changeOwnedCount(context, ref, entry.cardNumber, 1)
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
