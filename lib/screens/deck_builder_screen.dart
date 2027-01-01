// lib/screens/deck_builder_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../viewModels/card_library_view_model.dart';
import '../viewModels/collection_view_model.dart';
import '../viewModels/deck_view_model.dart';
import '../viewModels/owned_cards_view_model.dart';
import '../models/ua_card.dart';
import 'card_detail_dialog.dart';
import 'deck_detail_screen.dart';
import '../l10n/l10n_ext.dart';
import '../theme/app_theme.dart';
import '../widgets/deck_health_summary.dart';
import '../widgets/owned_cards_widgets.dart';
import '../utils/card_collection.dart';
import '../utils/owned_cards.dart';
import '../utils/wide_web_layout.dart';

SliverGridDelegate _cardGridDelegate(int crossAxisCount, double? mainAxisExtent) => SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: crossAxisCount,
      childAspectRatio: 0.54,
      mainAxisExtent: mainAxisExtent,
      crossAxisSpacing: 8,
      mainAxisSpacing: 8,
    );

class DeckBuilderScreen extends ConsumerStatefulWidget {
  const DeckBuilderScreen({super.key, this.registerOnly = false});

  /// true：從「我的收藏」進來登記卡片，＋／－ 記的是持有張數，不碰編輯中的牌組。
  final bool registerOnly;

  @override
  ConsumerState<DeckBuilderScreen> createState() => _DeckBuilderScreenState();
}

class _DeckBuilderScreenState extends ConsumerState<DeckBuilderScreen> {
  // 對應 AppColors.cardColor 支援的五色，標籤給顏色篩選器顯示用（跟著介面語言）
  Map<String, String> get _colorLabels => {
    'RED': context.l10n.colorRed,
    'BLUE': context.l10n.colorBlue,
    'GREEN': context.l10n.colorGreen,
    'YELLOW': context.l10n.colorYellow,
    'PURPLE': context.l10n.colorPurple,
  };

  late TextEditingController _searchController;

  // 登記模式：卡圖下方的 ＋／－ 改成記錄持有張數。
  late bool _registering = widget.registerOnly;

  OwnedFilter _ownedFilter = OwnedFilter.all;
  // 選篩選那一刻持有的卡號。用當下的張數即時篩的話，在「還沒有的」按一下 ＋ 卡片就消失，沒辦法接著記第 2 張。
  Set<String> _ownedAtFilter = const {};
  // 「還沒有的」篩完太少、自動往下載過的那批卡；載入失敗時清單不變，就不會一直重試。
  List<UACard>? _autoLoadedFrom;

  void _selectOwnedFilter(OwnedFilter filter) => setState(() {
        _ownedFilter = filter;
        _ownedAtFilter = ref.read(ownedCardsViewModelProvider).quantities.keys.toSet();
        _autoLoadedFrom = null;
      });

  List<UACard> _visibleCards(CardLibraryState library, CollectionState? collection) => switch (_ownedFilter) {
        OwnedFilter.all => library.filteredCards,
        OwnedFilter.notOwned => [
            for (final card in library.filteredCards)
              if (!_ownedAtFilter.contains(card.cardNumber)) card,
          ],
        OwnedFilter.owned => filterCollectionCards(
            [for (final number in _ownedAtFilter) ...?collection?.versions[number]],
            series: library.selectedSeries,
            colors: library.selectedColors,
            query: library.searchQuery,
          ),
      };

  /// 一頁 60 張篩掉已有的之後可能不滿一個畫面，捲不動就觸發不了載入下一頁，所以自動補。
  void _fillNotOwned(CardLibraryState library, int visibleCount) {
    if (_ownedFilter != OwnedFilter.notOwned || visibleCount >= 40) return;
    if (!library.hasMore || library.isLoading || library.isLoadingMore) return;
    if (identical(_autoLoadedFrom, library.allCards)) return;
    _autoLoadedFrom = library.allCards;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(cardLibraryViewModelProvider.notifier).loadMore();
    });
  }

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: ref.read(cardLibraryViewModelProvider).searchQuery);
    // 卡片預載失敗、或系列清單還是空的話，打開組牌頁時各重抓一次；
    // 在 initState/build 期間改 provider 會丟例外，所以延到這一幀畫完。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final vm = ref.read(cardLibraryViewModelProvider.notifier);
      vm.retryIfInitialLoadFailed();
      vm.retrySeriesIfEmpty();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _navigateToPreview(DeckState deckState) {
    Navigator.push(context, MaterialPageRoute(builder: (context) => DeckDetailScreen(
      deckName: context.l10n.newDeckPreview,
      cardsInDeck: deckState.expandedCards,
      onSavePressed: () => _showSaveDialog(),
    )));
  }

  @override
  Widget build(BuildContext context) {
    // 搜尋失敗時 filteredCards 還是上一次的結果，空狀態文字不會出現，所以用 SnackBar 提示。
    // copyWith 每次都會把 error 重設成 null，所以每次新的失敗都是 null → 非 null。
    ref.listen(cardLibraryViewModelProvider.select((s) => s.error), (prev, next) {
      if (next != null && prev == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(next.localize(context.l10n)), backgroundColor: Colors.redAccent),
        );
      }
    });

    final libraryState = ref.watch(cardLibraryViewModelProvider);
    final deckState = ref.watch(deckViewModelProvider);
    final ownedState = ref.watch(ownedCardsViewModelProvider);
    final bool showingOwned = _ownedFilter == OwnedFilter.owned;
    final collection = showingOwned ? ref.watch(collectionViewModelProvider) : null;
    final cards = _visibleCards(libraryState, collection);
    _fillNotOwned(libraryState, cards.length);
    final bool isWide = isWideWebLayout(context, ref);
    final double windowWidth = MediaQuery.sizeOf(context).width;
    final int gridCount = isWide ? wideWebCardGridCount(windowWidth) : 3;
    final double? gridExtent = isWide ? wideWebCardCellExtent(windowWidth, gridCount) : null;

    final Color appBarColor = AppColors.surface;
    final Color textColor = Colors.white;

    return Scaffold(
      // 移除手動背景色，交給 MaterialApp 處理
      appBar: AppBar(
        title: Text(_registering ? context.l10n.registerCards : context.l10n.deckBuilderMode, style: TextStyle(fontWeight: FontWeight.w900, color: textColor, fontSize: 18)),
        backgroundColor: appBarColor,
        elevation: 0,
        actions: [
          if (!widget.registerOnly)
            IconButton(
              key: const Key('registerModeToggle'),
              icon: Icon(_registering ? Icons.inventory_2 : Icons.inventory_2_outlined),
              color: _registering ? AppColors.gold : null,
              tooltip: context.l10n.registerCards,
              onPressed: () => setState(() => _registering = !_registering),
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    style: TextStyle(color: textColor),
                    decoration: InputDecoration(
                      hintText: context.l10n.searchHint,
                      filled: true,
                      fillColor: AppColors.surfaceHigh,
                      prefixIcon: const Icon(Icons.search, size: 18),
                      suffixIcon: _searchController.text.isNotEmpty 
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18, color: Colors.grey),
                            onPressed: () {
                              _searchController.clear();
                              ref.read(cardLibraryViewModelProvider.notifier).updateSearchQuery('');
                            },
                          )
                        : null,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    onChanged: (text) => ref.read(cardLibraryViewModelProvider.notifier).updateSearchQuery(text),
                  ),
                ),
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.palette_outlined),
                      onPressed: () => _showColorPicker(),
                    ),
                    if (libraryState.selectedColors.isNotEmpty)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(color: Colors.amber, shape: BoxShape.circle),
                        ),
                      ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.menu),
                  onPressed: () => _showSeriesPicker(),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: _registering ? _buildRegisterSummary(ownedState) : _buildBottomSettlement(deckState),
      // 🔥 核心修正：始終保持 GridView 結構，不再使用 Center()
      body: libraryState.isLoading && libraryState.allCards.isEmpty
          ? _buildSkeletonGrid(gridCount, gridExtent) // 第一次載入顯示骨架
          : Column(
              children: [
                // 已經有卡片時重新查詢（換系列/顏色、搜尋、背景刷新快取）不會進骨架，
                // 頂端一條細進度條讓使用者知道還在載入。
                if (libraryState.isLoading)
                  const LinearProgressIndicator(key: Key('cardLibraryLoadingBar'), minHeight: 2),
                // 沒登記過卡片的人組牌時不顯示篩選，登記模式則一直都在
                if (ownedState.hasData && (_registering || ownedState.quantities.isNotEmpty || _ownedFilter != OwnedFilter.all))
                  _buildOwnedFilters(),
                Expanded(
                  child: cards.isEmpty
                      ? _buildNoCards(libraryState, collection)
                      : NotificationListener<ScrollNotification>(
                          // 捲到接近底部（剩 300px 內）就載入下一頁；loadMore() 內部
                          // 自己擋 isLoadingMore/hasMore，這裡不用另外 debounce。
                          onNotification: (notification) {
                            if (showingOwned) return false; // 已有的卡一次就全部列出來，沒有下一頁
                            if (notification.metrics.pixels >= notification.metrics.maxScrollExtent - 300) {
                              ref.read(cardLibraryViewModelProvider.notifier).loadMore();
                            }
                            return false;
                          },
                          child: GridView.builder(
                            padding: const EdgeInsets.all(10),
                            physics: const AlwaysScrollableScrollPhysics(),
                            gridDelegate: _cardGridDelegate(gridCount, gridExtent),
                            itemCount: cards.length,
                            itemBuilder: (context, index) {
                              final card = cards[index];
                              final qty = deckState.deckMap[card.id] ?? 0;
                              return _buildCardItem(card, qty, ownedState);
                            },
                          ),
                        ),
                ),
                if (libraryState.isLoadingMore && !showingOwned)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
              ],
            ),
    );
  }

  // 🦴 骨架屏：完全模擬真實卡片的佈局結構
  Widget _buildSkeletonGrid(int crossAxisCount, double? mainAxisExtent) {
    return _SkeletonShimmer(
      child: GridView.builder(
        padding: const EdgeInsets.all(10),
        physics: const AlwaysScrollableScrollPhysics(), // 保持捲軸物理效果一致
        gridDelegate: _cardGridDelegate(crossAxisCount, mainAxisExtent),
        itemCount: crossAxisCount * 3,
        itemBuilder: (context, index) => Container(
          // 1. 完全一致的外框裝飾（包含 2px 邊框預留）
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.transparent, width: 2), // 👈 關鍵：必須預留這 2px
          ),
          child: Column(
            children: [
              // 2. 模擬圖片區域
              Expanded(
                child: Container(
                  margin: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              // 3. 模擬底部按鈕區域 (固定高度)
              const SizedBox(
                height: 48, // 預留給 Row (IconButton + Text) 的高度
                child: Center(
                  child: SizedBox(
                    width: 40, height: 10,
                    child: DecoratedBox(decoration: BoxDecoration(color: Colors.black12, borderRadius: BorderRadius.all(Radius.circular(10)))),
                  ),
                ),
              )
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOwnedFilters() {
    final l10n = context.l10n;
    final labels = {
      OwnedFilter.all: l10n.filterAllCards,
      OwnedFilter.owned: l10n.filterOwned,
      OwnedFilter.notOwned: l10n.filterNotOwned,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          spacing: 8,
          children: [
            for (final e in labels.entries)
              ChoiceChip(
                key: Key('ownedFilter_${e.key.name}'),
                label: Text(e.value),
                selected: _ownedFilter == e.key,
                onSelected: (_) => _selectOwnedFilter(e.key),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoCards(CardLibraryState library, CollectionState? collection) {
    final l10n = context.l10n;
    if ((collection?.isLoading ?? false) || (_ownedFilter == OwnedFilter.notOwned && library.isLoadingMore)) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = collection?.error;
    final VoidCallback? retry = error != null
        ? () => ref.read(collectionViewModelProvider.notifier).load()
        : _ownedFilter == OwnedFilter.notOwned && library.hasMore
            ? () => ref.read(cardLibraryViewModelProvider.notifier).loadMore()
            : null;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(error?.localize(l10n) ?? l10n.noCardsFound),
          if (retry != null) TextButton(onPressed: retry, child: Text(error != null ? l10n.retry : l10n.loadMoreCards)),
        ],
      ),
    );
  }

  Widget _buildRegisterSummary(OwnedCardsState ownedState) {
    final copies = ownedState.quantities.values.fold(0, (sum, n) => sum + n);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: Colors.grey.withValues(alpha: 0.2))),
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (ownedState.hasData)
              Text(
                context.l10n.collectionTotals(ownedState.quantities.length, copies),
                key: const Key('registerTotals'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.gold),
              ),
            Text(
              '${context.l10n.registerCardsHint} · ${context.l10n.ownedCountHint}',
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
            const OwnedCardsError(),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomSettlement(DeckState deckState) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface, 
        border: Border(top: BorderSide(color: Colors.grey.withValues(alpha: 0.2)))
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DeckHealthSummary(cards: deckState.expandedCards),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(context.l10n.currentCardCount(deckState.totalDeckCount), style: TextStyle(color: deckState.totalDeckCount > 50 ? Colors.red : Colors.grey)),
                    Text(context.l10n.totalPrice('${deckState.totalDeckPrice}'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.amber)),
                  ],
                ),
                ElevatedButton(
                  onPressed: deckState.totalDeckCount == 50 ? () => _navigateToPreview(deckState) : null,
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.amber, foregroundColor: Colors.black),
                  child: Text(context.l10n.previewAndSave),
                )
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCardItem(UACard card, int qty, OwnedCardsState ownedState) {
    final color = AppColors.cardColor(card.color);
    final owned = ownedState.quantityOf(card.cardNumber);
    final bool highlighted = (_registering ? owned : qty) > 0;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: highlighted ? color : Colors.transparent, width: 2),
      ),
      child: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                InkWell(
                  onTap: () => showDialog(context: context, builder: (_) => CardDetailDialog(card: card)),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    // 💡 使用 AspectRatio 強制鎖定圖片區域的寬高比
                    child: AspectRatio(
                      aspectRatio: 1 / 1.4, // 根據你實際卡片的比例調整 (寬 / 高)
                      child: CachedNetworkImage(
                        imageUrl: card.imageUrl ?? '',
                        fit: BoxFit.cover, // 🔥 建議改用 cover 或 fill，配合強制比例更完美
                        placeholder: (context, url) => Container(
                          color: Colors.white.withValues(alpha: 0.05),
                          child: const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 1))),
                        ),
                        errorWidget: (context, url, error) => const Icon(Icons.broken_image, color: Colors.grey),
                      ),
                    ),
                  ),
                ),
                if (qty > 0) Positioned(top: 0, left: 0, child: Container(padding: const EdgeInsets.all(4), color: color, child: Text('x$qty', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)))),
                if (owned > 0)
                  Positioned(
                    top: 4,
                    right: 4,
                    child: Container(
                      key: Key('ownedBadge_${card.id}'),
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      decoration: BoxDecoration(color: AppColors.gold, borderRadius: BorderRadius.circular(4)),
                      child: Text(
                        context.l10n.ownedCopies(owned),
                        style: const TextStyle(color: Colors.black, fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),

                // 💰 價格顯示
                if (card.price != null && card.price! > 0)
                  Positioned(
                    bottom: 4,
                    right: 4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: AppColors.gold.withValues(alpha: 0.6), width: 0.8),
                      ),
                      child: Text(
                        '¥${card.price}',
                        style: const TextStyle(color: AppColors.priceText, fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (_registering)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                IconButton(
                  key: Key('registerMinus_${card.id}'),
                  icon: const Icon(Icons.remove, size: 20),
                  tooltip: context.l10n.ownedDecrease,
                  onPressed: ownedState.canEdit && owned > 0 ? () => changeOwnedCount(context, ref, card.cardNumber, -1) : null,
                ),
                Text(ownedState.hasData ? '$owned' : '-', style: const TextStyle(fontWeight: FontWeight.bold)),
                IconButton(
                  key: Key('registerPlus_${card.id}'),
                  icon: const Icon(Icons.add, size: 20),
                  tooltip: context.l10n.ownedIncrease,
                  onPressed: ownedState.canEdit && owned < maxOwnedCopies
                      ? () => changeOwnedCount(context, ref, card.cardNumber, 1)
                      : null,
                ),
              ],
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                IconButton(icon: const Icon(Icons.remove, size: 20), onPressed: qty > 0 ? () => ref.read(deckViewModelProvider.notifier).updateCardQuantity(card, -1) : null),
                Text('$qty', style: const TextStyle(fontWeight: FontWeight.bold)),
                IconButton(icon: const Icon(Icons.add, size: 20), onPressed: qty < 4 ? () => ref.read(deckViewModelProvider.notifier).updateCardQuantity(card, 1) : null),
              ],
            ),
        ],
      ),
    );
  }

  void _showSeriesPicker() {
    // 系列清單還是空的（預載失敗）就重抓一次；sheet 會 watch provider，資料回來選單跟著更新。
    ref.read(cardLibraryViewModelProvider.notifier).retrySeriesIfEmpty();

    // 「全部系列」這個字串同時拿來判斷是不是「不篩選」，
    // 所以整個函式用同一個變數，不能各自再去翻譯一次。
    final allSeries = context.l10n.allSeries;

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => Consumer(builder: (ctx, sheetRef, _) {
        final libState = sheetRef.watch(cardLibraryViewModelProvider);

        // 1. 複製一份清單並進行排序 (字母順序)
        List<String> sortedSeries = List.from(libState.availableSeries);
        sortedSeries.sort((a, b) => a.compareTo(b));

        // 2. 在最前面插入「全部系列」
        final List<String> displayList = [allSeries, ...sortedSeries];

        return Container(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.selectSeries, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              if (libState.isLoadingSeries && libState.availableSeries.isEmpty)
                Padding(
                  key: const Key('seriesPickerLoading'),
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(children: [
                    const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: 8),
                    Text(context.l10n.loadingSeries, style: const TextStyle(fontSize: 12, color: Colors.white70)),
                  ]),
                ),
              const SizedBox(height: 16),
              Flexible(
                child: GridView.builder(
                  shrinkWrap: true,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3, 
                    childAspectRatio: 2.5,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10
                  ),
                  itemCount: displayList.length,
                  itemBuilder: (ctx, i) {
                    final series = displayList[i];
                    final bool isSelected = libState.selectedSeries == series || (series == allSeries && libState.selectedSeries.isEmpty);
                    
                    return ActionChip(
                      label: Center(child: Text(series, style: TextStyle(
                        fontSize: 12, 
                        color: isSelected ? Colors.black : Colors.white70,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      ))),
                      backgroundColor: isSelected ? Colors.amber : AppColors.surfaceHigh,
                      side: BorderSide.none,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      onPressed: () {
                        final value = (series == allSeries) ? '' : series;
                        ref.read(cardLibraryViewModelProvider.notifier).updateSelectedSeries(value);
                        Navigator.pop(ctx);
                      }
                    );
                  },
                ),
              ),
            ],
          ),
        );
      }),
    );
  }

  void _showColorPicker() {
    final notifier = ref.read(cardLibraryViewModelProvider.notifier);
    final Set<String> tempSelected = Set.from(ref.read(cardLibraryViewModelProvider).selectedColors);

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Container(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.selectColor, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: _colorLabels.entries.map((entry) {
                  final String colorKey = entry.key;
                  final bool isSelected = tempSelected.contains(colorKey);

                  return FilterChip(
                    avatar: CircleAvatar(backgroundColor: AppColors.cardColor(colorKey), radius: 6),
                    label: Text(entry.value, style: TextStyle(
                      fontSize: 12,
                      color: isSelected ? Colors.black : Colors.white70,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    )),
                    selected: isSelected,
                    showCheckmark: false,
                    backgroundColor: AppColors.surfaceHigh,
                    selectedColor: Colors.amber,
                    side: BorderSide.none,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    onSelected: (selected) {
                      setModalState(() {
                        if (selected) {
                          tempSelected.add(colorKey);
                        } else {
                          tempSelected.remove(colorKey);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => setModalState(() => tempSelected.clear()),
                      child: Text(context.l10n.allColors),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.amber, foregroundColor: Colors.black),
                      onPressed: () {
                        notifier.updateSelectedColors(tempSelected);
                        Navigator.pop(ctx);
                      },
                      child: Text(context.l10n.done),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSaveDialog() {
    final controller = TextEditingController();
    showDialog(context: context, builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text(context.l10n.saveDeck, style: TextStyle(fontWeight: FontWeight.bold)),
      content: TextField(
        controller: controller, 
        autofocus: true,
        decoration: InputDecoration(hintText: context.l10n.deckNameHint, border: OutlineInputBorder()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(context.l10n.cancel)),
        ElevatedButton(
          onPressed: () async {
            final deckName = controller.text.trim();
            if (deckName.isEmpty) return;

            // dialog（ctx）自己的 Navigator/Messenger 要在 await 前先取出來，
            // 不然 await 之後直接用 ctx 會被 lint 當成「context 可能已經失效」。
            final dialogNavigator = Navigator.of(ctx);
            final dialogMessenger = ScaffoldMessenger.of(ctx);
            // 編輯頁自己的 Navigator/Messenger/ViewModel 也先取好：成功後這一頁會被 pop 掉，
            // pop 之後就不該再用這頁的 context 和 ref。
            final navigator = Navigator.of(context);
            final messenger = ScaffoldMessenger.of(context);
            final l10n = context.l10n;
            final deckViewModel = ref.read(deckViewModelProvider.notifier);

            // 1. 呼叫 ViewModel 執行儲存
            final success = await deckViewModel.saveCurrentDeck(deckName);

            if (success && mounted) {
              // 2. ✨ 核心修正：連退三步
              // 第一步：關閉對話框 (ctx)
              dialogNavigator.pop();

              // 第二步：關閉預覽頁面 (DeckDetailScreen)
              navigator.pop();

              // 第三步：關閉編輯頁面 (DeckBuilderScreen)
              navigator.pop();

              messenger.showSnackBar(
                SnackBar(content: Text(l10n.deckSaved(deckName)), backgroundColor: Colors.green),
              );

              // 3. 重新整理我的牌組列表
              deckViewModel.fetchMyDecks();
            } else if (!success && mounted) {
              // 🔥 儲存失敗時原本完全沒有任何提示，對話框只是卡住不動。
              // 把 ViewModel 回報的錯誤秀出來，至少讓使用者知道發生什麼事。
              final errorMessage = ref.read(deckViewModelProvider).error?.localize(context.l10n);
              dialogMessenger.showSnackBar(
                SnackBar(content: Text(errorMessage ?? context.l10n.saveFailed), backgroundColor: Colors.red),
              );
            }
          },
          style: ElevatedButton.styleFrom(backgroundColor: Colors.amber, foregroundColor: Colors.black),
          child: Text(context.l10n.confirmSave),
        ),
      ],
    ));
  }
}

// 骨架上一道淡淡的亮光由左往右掃過，讓等待時看得出畫面還在動。
class _SkeletonShimmer extends StatefulWidget {
  const _SkeletonShimmer({required this.child});

  final Widget child;

  @override
  State<_SkeletonShimmer> createState() => _SkeletonShimmerState();
}

class _SkeletonShimmerState extends State<_SkeletonShimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) => ShaderMask(
        key: const Key('cardSkeletonShimmer'),
        blendMode: BlendMode.srcATop, // 只畫在骨架格子上，空白處不會亮
        shaderCallback: (bounds) => LinearGradient(
          colors: [Colors.transparent, Colors.white.withValues(alpha: 0.08), Colors.transparent],
          stops: const [0.35, 0.5, 0.65],
          // 亮帶從畫面左外側（-width）移到右外側（+width）
          transform: _SlideGradient(bounds.width * (2 * _controller.value - 1)),
        ).createShader(bounds),
        child: child,
      ),
    );
  }
}

class _SlideGradient extends GradientTransform {
  const _SlideGradient(this.dx);

  final double dx;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) => Matrix4.translationValues(dx, 0, 0);
}
