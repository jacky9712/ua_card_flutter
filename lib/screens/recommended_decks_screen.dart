import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:intl/intl.dart';
import '../models/ua_card.dart';
import '../viewModels/card_library_view_model.dart';
import '../viewModels/deck_view_model.dart';
import '../viewModels/owned_cards_view_model.dart';
import '../viewModels/recommended_deck_view_model.dart';
import 'deck_detail_screen.dart';
import 'deck_builder_screen.dart';
import '../l10n/l10n_ext.dart';
import '../theme/app_theme.dart';
import '../utils/recommended_deck_query.dart';
import '../utils/recommended_deck_tier_change.dart';
import '../utils/wide_web_layout.dart';
import '../widgets/owned_cards_widgets.dart';
import '../widgets/wide_web_content.dart';

class RecommendedDecksScreen extends ConsumerStatefulWidget {
  const RecommendedDecksScreen({super.key});

  @override
  ConsumerState<RecommendedDecksScreen> createState() => _RecommendedDecksScreenState();
}

class _RecommendedDecksScreenState extends ConsumerState<RecommendedDecksScreen> {
  int? _openingDeckId;
  // 下拉重新整理時 RefreshIndicator 自己會轉圈，這段期間不要再疊一條頂端進度條。
  bool _pullRefreshing = false;

  // 篩選條件：系列/顏色/T級都是 null 或空集合代表「不篩選」，跟 CardLibraryViewModel
  // 的篩選欄位同一套習慣。「只看我的卡組」則是額外的布林開關。
  String? _selectedSeriesCode;
  Set<String> _selectedColors = {};
  String? _selectedTier;
  bool _onlyMySeries = false;

  // 搜尋文字直接讀 controller，跟篩選條件同時套用。
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  RecommendedDeckSort _sort = RecommendedDeckSort.tier;

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// 搜尋或排序改變後回到清單最上面，不然會停在捲到一半的位置、看不到第一筆。
  void _backToTop() {
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  // 跟 deck_builder_screen.dart 用同一套顏色/標籤對照，維持全站一致。
  Map<String, String> get _colorLabels => {
    'RED': context.l10n.colorRed,
    'BLUE': context.l10n.colorBlue,
    'GREEN': context.l10n.colorGreen,
    'YELLOW': context.l10n.colorYellow,
    'PURPLE': context.l10n.colorPurple,
  };

  bool get _hasActiveFilter =>
      _selectedSeriesCode != null || _selectedColors.isNotEmpty || _selectedTier != null || _onlyMySeries;

  // 對應來源網站的 "Tier1" / "Tier1.5" / "Tier2" ... 分級字串
  Color _tierColor(String tier) {
    final match = RegExp(r'(\d+(\.\d+)?)').firstMatch(tier);
    final double rank = match != null ? double.tryParse(match.group(1)!) ?? 99 : 99;
    if (rank <= 1) return AppColors.tier1;
    if (rank <= 2) return AppColors.tier2;
    if (rank <= 3) return AppColors.tier3;
    return Colors.grey;
  }

  double _tierRank(String tier) {
    final match = RegExp(r'(\d+(\.\d+)?)').firstMatch(tier);
    return match != null ? double.tryParse(match.group(1)!) ?? 99 : 99;
  }

  /// 從目前已載入的推薦牌組裡反推可選的系列清單（(series_id, code, name_zh)），
  /// 只列出真的有牌組的系列，不用另外去查全系列表。
  List<Map<String, dynamic>> _availableSeries(List<Map<String, dynamic>> decks) {
    final Map<int, Map<String, dynamic>> byId = {};
    for (final deck in decks) {
      final int? seriesId = deck['series_id'] as int?;
      final series = deck['series'];
      if (seriesId == null || series == null) continue;
      byId[seriesId] = {
        'id': seriesId,
        'code': series['series_code'] ?? '',
        'name': series['name_zh'] ?? series['series_code'] ?? context.l10n.uncategorized,
      };
    }
    final list = byId.values.toList();
    list.sort((a, b) => (a['code'] as String).compareTo(b['code'] as String));
    return list;
  }

  List<String> _availableTiers(List<Map<String, dynamic>> decks) {
    final Set<String> tiers = {};
    for (final deck in decks) {
      final tier = (deck['tier'] ?? '').toString();
      if (tier.isNotEmpty) tiers.add(tier);
    }
    final list = tiers.toList();
    list.sort((a, b) => _tierRank(a).compareTo(_tierRank(b)));
    return list;
  }

  /// 「只看我的卡組」比對的是系列 id：我的牌組(本地+雲端)不管哪個來源，
  /// 存檔時都會帶 series_id（見 deck_view_model.dart 的 saveCurrentDeck），
  /// 這裡直接拿來跟推薦牌組的 series_id 對。
  Set<int> _mySeriesIds(List<Map<String, dynamic>> myDecks) {
    return myDecks.map((d) => d['series_id'] as int?).whereType<int>().toSet();
  }

  List<Map<String, dynamic>> _applyFilters(List<Map<String, dynamic>> decks, Set<int> mySeriesIds) {
    return decks.where((deck) {
      if (_selectedSeriesCode != null &&
          (deck['series']?['series_code'] ?? '') != _selectedSeriesCode) {
        return false;
      }
      if (_selectedTier != null && (deck['tier'] ?? '').toString() != _selectedTier) {
        return false;
      }
      if (_selectedColors.isNotEmpty) {
        final List<dynamic> deckColors = deck['colors'] ?? [];
        final hasOverlap = deckColors.any((c) => _selectedColors.contains(c));
        if (!hasOverlap) return false;
      }
      if (_onlyMySeries) {
        final int? seriesId = deck['series_id'] as int?;
        if (seriesId == null || !mySeriesIds.contains(seriesId)) return false;
      }
      return true;
    }).toList();
  }

  void _showFilterSheet(List<Map<String, dynamic>> decks) {
    final seriesOptions = _availableSeries(decks);
    final tierOptions = _availableTiers(decks);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(context.l10n.filter, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          TextButton(
                            onPressed: () {
                              setSheetState(() {
                                _selectedSeriesCode = null;
                                _selectedColors = {};
                                _selectedTier = null;
                                _onlyMySeries = false;
                              });
                              setState(() {});
                            },
                            child: Text(context.l10n.clearFilters),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(context.l10n.onlyMySeries, style: TextStyle(fontSize: 14)),
                        subtitle: Text(context.l10n.onlyMySeriesHint, style: TextStyle(fontSize: 11, color: Colors.grey)),
                        value: _onlyMySeries,
                        onChanged: (v) {
                          setSheetState(() => _onlyMySeries = v);
                          setState(() => _onlyMySeries = v);
                        },
                      ),
                      const SizedBox(height: 8),
                      Text(context.l10n.series, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: seriesOptions.map((s) {
                          final String code = s['code'];
                          final bool selected = _selectedSeriesCode == code;
                          return ChoiceChip(
                            label: Text(s['name']),
                            selected: selected,
                            onSelected: (_) {
                              final newValue = selected ? null : code;
                              setSheetState(() => _selectedSeriesCode = newValue);
                              setState(() => _selectedSeriesCode = newValue);
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                      Text(context.l10n.colorLabel, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _colorLabels.entries.map((entry) {
                          final bool selected = _selectedColors.contains(entry.key);
                          return ChoiceChip(
                            avatar: CircleAvatar(backgroundColor: AppColors.cardColor(entry.key), radius: 6),
                            label: Text(entry.value),
                            selected: selected,
                            onSelected: (_) {
                              final newColors = Set<String>.from(_selectedColors);
                              if (selected) {
                                newColors.remove(entry.key);
                              } else {
                                newColors.add(entry.key);
                              }
                              setSheetState(() => _selectedColors = newColors);
                              setState(() => _selectedColors = newColors);
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                      Text(context.l10n.tier, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: tierOptions.map((tier) {
                          final bool selected = _selectedTier == tier;
                          return ChoiceChip(
                            avatar: CircleAvatar(backgroundColor: _tierColor(tier), radius: 6),
                            label: Text(tier),
                            selected: selected,
                            onSelected: (_) {
                              final newValue = selected ? null : tier;
                              setSheetState(() => _selectedTier = newValue);
                              setState(() => _selectedTier = newValue);
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    final sortLabels = {
      RecommendedDeckSort.tier: context.l10n.sortByTier,
      RecommendedDeckSort.priceLow: context.l10n.sortByPriceLow,
      RecommendedDeckSort.priceHigh: context.l10n.sortByPriceHigh,
      RecommendedDeckSort.completeLow: context.l10n.sortByCompleteLow,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onChanged: (_) {
                setState(() {});
                _backToTop();
              },
              decoration: InputDecoration(
                hintText: context.l10n.recommendedDeckSearchHint,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        tooltip: context.l10n.clear,
                        onPressed: () {
                          setState(_searchController.clear);
                          _backToTop();
                        },
                      ),
                isDense: true,
                filled: true,
                fillColor: AppColors.surfaceHigh,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
              ),
            ),
          ),
          PopupMenuButton<RecommendedDeckSort>(
            // 不是預設排序時換顏色，提醒目前的順序不是 Tier
            icon: Icon(Icons.sort, color: _sort == RecommendedDeckSort.tier ? null : Colors.amber),
            tooltip: context.l10n.sortTooltip,
            initialValue: _sort,
            onSelected: (sort) {
              setState(() => _sort = sort);
              _backToTop();
            },
            itemBuilder: (_) => [
              for (final MapEntry(key: sort, value: label) in sortLabels.entries)
                CheckedPopupMenuItem(value: sort, checked: sort == _sort, child: Text(label)),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _onPullRefresh() async {
    setState(() => _pullRefreshing = true);
    try {
      // 持有卡片自己更新，不讓下拉的轉圈等它
      unawaited(ref.read(ownedCardsViewModelProvider.notifier).refresh());
      await ref.read(recommendedDeckViewModelProvider.notifier).fetchRecommendedDecks();
    } finally {
      if (mounted) setState(() => _pullRefreshing = false);
    }
  }

  Future<void> _openDeck(Map<String, dynamic> deck) async {
    final int deckId = deck['id'];
    // await 之後畫面可能已經重建，先取好 messenger 與 l10n。
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    setState(() => _openingDeckId = deckId);

    final List<UACard> cards;
    try {
      cards = await ref.read(recommendedDeckViewModelProvider.notifier).fetchCardsForDeck(deckId);
    } catch (e) {
      debugPrint('載入推薦牌組卡表失敗: $e');
      if (!mounted) return;
      setState(() => _openingDeckId = null);
      messenger.showSnackBar(SnackBar(content: Text(l10n.errLoadDeckCardsFailed)));
      return;
    }

    if (!mounted) return;
    setState(() => _openingDeckId = null);

    if (cards.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.deckListIncomplete)),
      );
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DeckDetailScreen(
          deckName: deck['name'] ?? context.l10n.recommendedDeck,
          cardsInDeck: cards,
          saveButtonLabel: context.l10n.copyToDeckBuilder,
          onSavePressed: () {
            ref.read(deckViewModelProvider.notifier).loadCardsForNewDeck(cards);

            // 複製過去的牌組通常整組都是同一系列，組牌頁面預設顯示「全部系列」
            // 反而要使用者自己再找一次系列，這裡直接把卡池篩選對齊該牌組的系列。
            final String seriesCode = (deck['series']?['series_code'] ?? '').toString().toUpperCase();
            if (seriesCode.isNotEmpty) {
              ref.read(cardLibraryViewModelProvider.notifier).updateSelectedSeries(seriesCode);
            }

            // 牌組本身可能是雙色，直接從已經抓到的卡表推導顏色集合，一併套用篩選。
            final Set<String> colors = cards
                .map((c) => (c.color ?? '').toUpperCase())
                .where((c) => c.isNotEmpty)
                .toSet();
            if (colors.isNotEmpty) {
              ref.read(cardLibraryViewModelProvider.notifier).updateSelectedColors(colors);
            }

            Navigator.push(context, MaterialPageRoute(builder: (_) => const DeckBuilderScreen()));
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(recommendedDeckViewModelProvider);
    // 「只看我的卡組」要跟「我的牌組」頁面的系列比對，這裡直接讀同一個 provider，
    // 不用另外開一支查詢——decks 頁面本來就會被逛過、資料通常已經在了。
    final myDecks = ref.watch(deckViewModelProvider).myDecks;
    final mySeriesIds = _mySeriesIds(myDecks);
    final tierDate = latestTierDate(state.decks);
    final filteredDecks = sortRecommendedDecks(
      searchRecommendedDecks(_applyFilters(state.decks, mySeriesIds), _searchController.text),
      _sort,
      ownedCards: ref.watch(ownedCardsViewModelProvider.select((s) => s.quantities)),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.topDecksTitle, style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        actions: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              IconButton(
                icon: const Icon(Icons.filter_list),
                tooltip: context.l10n.filter,
                onPressed: () => _showFilterSheet(state.decks),
              ),
              if (_hasActiveFilter)
                Positioned(
                  top: 10,
                  right: 10,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(color: Colors.amber, shape: BoxShape.circle),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: WideWebContent(maxWidth: wideWebListMaxWidth, child: Column(
        children: [
          // 已經有牌組時重新整理（下拉或背景更新快取）不會整頁轉圈，頂端顯示細進度條。
          if (state.isLoading && state.decks.isNotEmpty && !_pullRefreshing)
            const LinearProgressIndicator(key: Key('recommendedDecksLoadingBar'), minHeight: 2),
          if (state.decks.isNotEmpty) _buildSearchBar(context),
          if (tierDate != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  context.l10n.tierDataAsOf(DateFormat('yyyy/MM/dd').format(tierDate)),
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _onPullRefresh,
              child: state.isLoading && state.decks.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : state.decks.isEmpty && state.error != null
                      // 第一次載入沒快取又失敗：顯示錯誤與重試（用 ListView 讓下拉重新整理也能用）。
                      ? ListView(
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(40),
                              child: Column(
                                children: [
                                  Text(
                                    state.error!.localize(context.l10n),
                                    key: const Key('recommendedDecksError'),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: Colors.grey),
                                  ),
                                  const SizedBox(height: 16),
                                  ElevatedButton(
                                    key: const Key('recommendedDecksRetryButton'),
                                    onPressed: () => ref.read(recommendedDeckViewModelProvider.notifier).fetchRecommendedDecks(),
                                    child: Text(context.l10n.retry),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                  : state.decks.isEmpty
                      ? ListView(
                          children: [
                            Padding(
                              padding: EdgeInsets.all(40),
                              child: Center(child: Text(context.l10n.noRecommendedDecks, style: TextStyle(color: Colors.grey))),
                            ),
                          ],
                        )
                      : filteredDecks.isEmpty
                          ? ListView(
                              children: [
                                Padding(
                                  padding: EdgeInsets.all(40),
                                  child: Center(child: Text(context.l10n.noDecksMatchFilter, style: TextStyle(color: Colors.grey))),
                                ),
                              ],
                            )
                          : isWideWebLayout(context, ref)
                              ? GridView.builder(
                                  key: const Key('recommendedDecksWideGrid'),
                                  controller: _scrollController,
                                  padding: const EdgeInsets.all(16),
                                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: wideWebDeckColumnCount(MediaQuery.sizeOf(context).width),
                                    mainAxisExtent: 92,
                                    crossAxisSpacing: 12,
                                  ),
                                  itemCount: filteredDecks.length,
                                  itemBuilder: (context, index) => _buildDeckCard(context, filteredDecks[index], wide: true),
                                )
                              : ListView.builder(
                                  controller: _scrollController,
                                  padding: const EdgeInsets.all(16),
                                  itemCount: filteredDecks.length,
                                  itemBuilder: (context, index) => _buildDeckCard(context, filteredDecks[index], wide: false),
                                ),
            ),
          ),
        ],
      )),
    );
  }

  Widget _buildTierChangeBadge(BuildContext context, TierChange change) {
    // 顏色跟價格漲跌榜一致：上升紅、下降綠
    final (label, semantics, color) = switch (change) {
      TierChange.newDeck => ('NEW', context.l10n.tierChangeNew, AppColors.amber),
      TierChange.up => ('↑', context.l10n.tierChangeUp, AppColors.priceUp),
      TierChange.down => ('↓', context.l10n.tierChangeDown, AppColors.priceDown),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(4)),
      child: Text(
        label,
        semanticsLabel: semantics,
        style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w900),
      ),
    );
  }

  Widget _buildDeckCard(BuildContext context, Map<String, dynamic> deck, {required bool wide}) {
    final String tier = (deck['tier'] ?? '').toString();
    // 圓形徽章空間有限，"Tier1.5" 這種字串只取數字部分顯示
    final tierMatch = RegExp(r'(\d+(\.\d+)?)').firstMatch(tier);
    final String tierBadge = tierMatch?.group(1) ?? '?';
    final String seriesName = deck['series']?['name_zh'] ?? context.l10n.uncategorizedSeries;
    final winRate = deck['win_rate'];
    final int totalPrice = deck['total_price'] ?? 0;
    final int deckId = deck['id'];
    final bool opening = _openingDeckId == deckId;
    final tierChange = tierChangeOf(deck);
    final tierLabel = tierLabelOf(deck);
    final String? coverImageUrl = deck['cover_image_url'];

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        onTap: opening ? null : () => _openDeck(deck),
        leading: SizedBox(
          width: 48,
          height: 48,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: coverImageUrl != null && coverImageUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: coverImageUrl,
                        width: 48,
                        height: 48,
                        fit: BoxFit.cover,
                        placeholder: (context, url) => Container(
                          color: Colors.white.withValues(alpha: 0.05),
                        ),
                        errorWidget: (context, url, error) => Container(
                          width: 48,
                          height: 48,
                          color: Colors.white.withValues(alpha: 0.05),
                          child: const Icon(Icons.style, color: Colors.grey, size: 20),
                        ),
                      )
                    : Container(
                        width: 48,
                        height: 48,
                        color: Colors.white.withValues(alpha: 0.05),
                        child: const Icon(Icons.style, color: Colors.grey, size: 20),
                      ),
              ),
              Positioned(
                bottom: -4,
                right: -4,
                child: Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _tierColor(tier),
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.surface, width: 1.5),
                  ),
                  child: Text(
                    tierBadge,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 9),
                  ),
                ),
              ),
            ],
          ),
        ),
        title: Text.rich(
          TextSpan(
            children: [
              // 標示放在名稱前面：寬版只有一行，名稱太長被截斷時標示還看得到
              if (tierChange != null)
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(padding: const EdgeInsets.only(right: 6), child: _buildTierChangeBadge(context, tierChange)),
                ),
              TextSpan(text: deck['name'] ?? context.l10n.unnamedDeck),
            ],
          ),
          style: const TextStyle(fontWeight: FontWeight.bold),
          maxLines: wide ? 1 : null,
          overflow: wide ? TextOverflow.ellipsis : null,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$seriesName'
              '${tierLabel.isNotEmpty ? ' · $tierLabel' : ''}'
              '${winRate != null ? ' · ${context.l10n.winRateValue('$winRate')}' : ''}',
              style: const TextStyle(fontSize: 12),
              // 寬版每格高度固定，留一行給持有狀況
              maxLines: wide ? 1 : null,
              overflow: wide ? TextOverflow.ellipsis : null,
            ),
            DeckOwnershipLine(deck: deck),
          ],
        ),
        trailing: opening
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '¥ $totalPrice',
                    style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.w900),
                  ),
                  const Icon(Icons.chevron_right, size: 18, color: Colors.grey),
                ],
              ),
      ),
    );
  }
}
