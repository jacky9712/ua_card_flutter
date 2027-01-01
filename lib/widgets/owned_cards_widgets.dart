import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../l10n/l10n_ext.dart';
import '../models/ua_card.dart';
import '../theme/app_theme.dart';
import '../utils/owned_cards.dart';
import '../viewModels/owned_cards_view_model.dart';

/// 「已有 38/50 · 補齊約 ¥2,400」，補齊了就只顯示張數與「已齊」。
String deckOwnershipLabel(BuildContext context, DeckOwnership ownership) {
  final l10n = context.l10n;
  final progress = l10n.deckOwnedProgress(ownership.owned, ownership.total);
  if (ownership.isComplete) return '$progress · ${l10n.deckComplete}';
  // 有缺卡查不到價格時加上「+」，表示實際會更貴
  final price = '¥${NumberFormat.decimalPattern().format(ownership.missingPrice)}${ownership.unpricedMissing > 0 ? '+' : ''}';
  return '$progress · ${l10n.deckMissingCost(price)}';
}

/// 牌組清單裡的一行持有狀況。完全沒登記過卡片的人不顯示，不然每副都是 0 張。
class DeckOwnershipLine extends ConsumerWidget {
  const DeckOwnershipLine({super.key, required this.deck});

  final Map<String, dynamic> deck;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owned = ref.watch(ownedCardsViewModelProvider.select((s) => s.quantities));
    final ownership = owned.isEmpty ? null : deckOwnershipOf(deck, owned);
    if (ownership == null) return const SizedBox.shrink();
    return Text(
      deckOwnershipLabel(context, ownership),
      style: TextStyle(fontSize: 12, color: ownership.isComplete ? AppColors.priceDown : AppColors.amber),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// 載入失敗時的說明與重試；正常時不佔空間。
class OwnedCardsError extends ConsumerWidget {
  const OwnedCardsError({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final error = ref.watch(ownedCardsViewModelProvider.select((s) => s.error));
    if (error == null) return const SizedBox.shrink();
    return Row(
      children: [
        Expanded(child: Text(error.localize(context.l10n), style: const TextStyle(fontSize: 12, color: Colors.grey))),
        TextButton(
          onPressed: () => ref.read(ownedCardsViewModelProvider.notifier).refresh(),
          child: Text(context.l10n.retry),
        ),
      ],
    );
  }
}

/// ＋／－ 一張。張數在按下的當下才讀，連點很快時才不會用到舊的數字。
Future<void> changeOwnedCount(BuildContext context, WidgetRef ref, String cardNumber, int delta) async {
  final messenger = ScaffoldMessenger.of(context);
  final failed = context.l10n.errSaveOwnedCardsFailed;
  final quantity = ref.read(ownedCardsViewModelProvider).quantityOf(cardNumber);
  final saved = await ref.read(ownedCardsViewModelProvider.notifier).setQuantities({cardNumber: quantity + delta});
  if (!saved) messenger.showSnackBar(SnackBar(content: Text(failed)));
}

/// 卡片詳情裡的「我有的張數」＋／－。
class OwnedCardStepper extends ConsumerWidget {
  const OwnedCardStepper({super.key, required this.cardNumber});

  final String cardNumber;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(ownedCardsViewModelProvider);
    final quantity = state.quantityOf(cardNumber);

    Future<void> change(int delta) => changeOwnedCount(context, ref, cardNumber, delta);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.l10n.ownedCount, style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text(context.l10n.ownedCountHint, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                ],
              ),
            ),
            IconButton(
              key: const Key('ownedCardMinus'),
              icon: const Icon(Icons.remove_circle_outline),
              tooltip: context.l10n.ownedDecrease,
              onPressed: state.canEdit && quantity > 0 ? () => change(-1) : null,
            ),
            SizedBox(
              width: 28,
              child: Text(
                state.hasData ? '$quantity' : '-',
                key: const Key('ownedCardCount'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              key: const Key('ownedCardPlus'),
              icon: const Icon(Icons.add_circle_outline),
              tooltip: context.l10n.ownedIncrease,
              onPressed: state.canEdit && quantity < maxOwnedCopies ? () => change(1) : null,
            ),
          ],
        ),
        const OwnedCardsError(),
      ],
    );
  }
}

/// 牌組詳情的持有狀況：進度、「這副我都有」、「只看缺的」。
class DeckOwnershipPanel extends ConsumerWidget {
  const DeckOwnershipPanel({super.key, required this.cards, required this.onlyMissing, required this.onOnlyMissingChanged});

  final List<UACard> cards;
  final bool onlyMissing;
  final ValueChanged<bool> onOnlyMissingChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(ownedCardsViewModelProvider);
    final needs = cardNeedsOfCards(cards);
    final ownership = ownershipOf(needs, state.quantities);

    Future<void> ownAll() async {
      // 復原按鈕可能在離開這頁之後才按，先取好 notifier 與文字。
      final messenger = ScaffoldMessenger.of(context);
      final notifier = ref.read(ownedCardsViewModelProvider.notifier);
      final l10n = context.l10n;
      final changes = ownWholeDeck(needs, state.quantities);
      final before = {for (final number in changes.keys) number: state.quantityOf(number)};
      final saved = await notifier.setQuantities(changes);
      messenger.showSnackBar(
        saved
            ? SnackBar(
                content: Text(l10n.ownWholeDeckDone(ownership.missingCount)),
                persist: false,
                action: SnackBarAction(
                  label: l10n.undo,
                  onPressed: () async {
                    if (!await notifier.setQuantities(before)) {
                      messenger.showSnackBar(SnackBar(content: Text(l10n.errSaveOwnedCardsFailed)));
                    }
                  },
                ),
              )
            : SnackBar(content: Text(l10n.errSaveOwnedCardsFailed)),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (state.hasData) ...[
            Text(
              deckOwnershipLabel(context, ownership),
              key: const Key('deckOwnershipLabel'),
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: ownership.isComplete ? AppColors.priceDown : AppColors.amber,
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              children: [
                FilterChip(
                  key: const Key('deckOnlyMissing'),
                  label: Text(context.l10n.onlyMissingCards),
                  selected: onlyMissing,
                  onSelected: onOnlyMissingChanged,
                ),
                if (!ownership.isComplete)
                  ActionChip(
                    key: const Key('deckOwnAll'),
                    avatar: const Icon(Icons.done_all, size: 16),
                    label: Text(context.l10n.ownWholeDeck),
                    onPressed: state.canEdit ? ownAll : null,
                  ),
              ],
            ),
          ],
          const OwnedCardsError(),
        ],
      ),
    );
  }
}
