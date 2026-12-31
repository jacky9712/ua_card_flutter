import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:translator/translator.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../models/ua_card.dart';
import '../l10n/l10n_ext.dart';
import '../repositories/price_history_repository.dart';
import '../repositories/providers.dart';
import '../theme/app_theme.dart';
import '../widgets/owned_cards_widgets.dart';

/// 價格圖的時間範圍；days 為 null 代表全部。
enum PriceRange {
  month1(30),
  month3(90),
  year1(365),
  all(null);

  final int? days;
  const PriceRange(this.days);
}

/// 只留 [range] 內的點（以 [now] 的日期往回算）。
List<PricePoint> filterPriceRange(List<PricePoint> points, PriceRange range, DateTime now) {
  final days = range.days;
  if (days == null) return points;
  final cutoff = DateTime(now.year, now.month, now.day).subtract(Duration(days: days));
  return points.where((p) => !p.date.isBefore(cutoff)).toList();
}

class CardDetailDialog extends ConsumerStatefulWidget {
  final UACard card;

  const CardDetailDialog({super.key, required this.card});

  @override
  ConsumerState<CardDetailDialog> createState() => _CardDetailDialogState();
}

class _CardDetailDialogState extends ConsumerState<CardDetailDialog> {
  final _translator = GoogleTranslator();

  bool _isTranslating = false;
  bool _showTranslation = false;
  String? _translatedEffect;
  String? _translatedTrigger;

  // 歷史價格：一天一點，由舊到新
  List<PricePoint> _priceHistory = [];
  bool _isLoadingHistory = true;
  PriceRange _priceRange = PriceRange.all;

  @override
  void initState() {
    super.initState();
    _fetchPriceHistory(); // 🔥 Dialog 一打開就開始抓價格歷史
  }

  Future<void> _fetchPriceHistory() async {
    final cardId = widget.card.id;
    if (cardId == null) {
      _isLoadingHistory = false;
      return;
    }
    try {
      final points = await ref.read(priceHistoryRepositoryProvider).fetchDailyPrices(cardId);
      if (!mounted) return;
      setState(() {
        _priceHistory = points;
        _isLoadingHistory = false;
      });
    } catch (e) {
      debugPrint('抓取歷史價格失敗: $e');
      if (mounted) setState(() => _isLoadingHistory = false);
    }
  }

  // 卡片原文是日文：介面是日文就不需要翻譯，其他語言翻成介面語言
  String? _translateTarget(BuildContext context) {
    switch (Localizations.localeOf(context).languageCode) {
      case 'ja':
        return null;
      case 'en':
        return 'en';
      default:
        return 'zh-tw';
    }
  }

  Future<void> _translateTexts() async {
    final target = _translateTarget(context);
    if (target == null) return;
    final l10n = context.l10n;
    if (_translatedEffect != null || _translatedTrigger != null) {
      setState(() => _showTranslation = !_showTranslation);
      return;
    }
    setState(() => _isTranslating = true);
    try {
      if (widget.card.effectText != null && widget.card.effectText!.isNotEmpty) {
        final effectResult = await _translator.translate(widget.card.effectText!, to: target);
        _translatedEffect = effectResult.text;
      }
      if (widget.card.triggerText != null && widget.card.triggerText!.isNotEmpty) {
        final triggerResult = await _translator.translate(widget.card.triggerText!, to: target);
        _translatedTrigger = triggerResult.text;
      }
      if (mounted) setState(() => _showTranslation = true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.translationFailed)));
      }
    } finally {
      if (mounted) setState(() => _isTranslating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Container(
        color: Theme.of(context).colorScheme.surface,
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85), // 稍微拉高一點放圖表
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (_translateTarget(context) == null)
                  const SizedBox.shrink()
                else
                Padding(
                  padding: const EdgeInsets.only(left: 8.0),
                  child: TextButton.icon(
                    onPressed: _isTranslating ? null : _translateTexts,
                    icon: _isTranslating
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : Icon(_showTranslation ? Icons.g_translate : Icons.translate),
                    label: Text(_showTranslation ? context.l10n.showOriginal : context.l10n.translateCardText),
                  ),
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.of(context).pop()),
              ],
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.card.imageUrl != null)
                      Center(
                        child: SizedBox(
                          height: 280,
                          child: CachedNetworkImage(
                            imageUrl: widget.card.imageUrl!,
                            fit: BoxFit.contain,
                            placeholder: (context, url) => const Center(child: CircularProgressIndicator()),
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    Text(widget.card.name ?? context.l10n.unknownName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                    Text(widget.card.cardNumber, style: const TextStyle(fontSize: 14, color: Colors.grey)),
                    const Divider(height: 24),
                    OwnedCardStepper(cardNumber: widget.card.cardNumber),
                    const Divider(height: 24),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _buildStatBadge('BP', widget.card.bp?.toString() ?? '-'),
                        _buildStatBadge(context.l10n.apCost, widget.card.apCost?.toString() ?? '-'),
                        _buildStatBadge(context.l10n.colorLabel, widget.card.color ?? '-'),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // ⚔️ 效果區
                    if (widget.card.effectText != null) ...[
                      Text(context.l10n.effect, style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blue)),
                      const SizedBox(height: 4),
                      Text(_showTranslation ? (_translatedEffect ?? '') : widget.card.effectText!, style: const TextStyle(height: 1.4)),
                      const SizedBox(height: 16),
                    ],

                    // ⚡ 觸發區
                    if (widget.card.triggerText != null) ...[
                      Text(context.l10n.trigger, style: TextStyle(fontWeight: FontWeight.bold, color: Colors.red)),
                      const SizedBox(height: 4),
                      Text(_showTranslation ? (_translatedTrigger ?? '') : widget.card.triggerText!, style: const TextStyle(height: 1.4)),
                      const SizedBox(height: 16),
                    ],

                    // 📈 價格趨勢區：標題 → 最新價/漲跌 → 範圍切換 → 圖表，各自一行，窄螢幕才不會擠
                    const Divider(),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8.0),
                      child: Row(
                        children: [
                          const Icon(Icons.trending_up, color: AppColors.amber, size: 20),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(context.l10n.priceTrend, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          ),
                        ],
                      ),
                    ),
                    if (!_isLoadingHistory && _priceHistory.isNotEmpty) ...[
                      _buildPriceSummary(_visibleHistory),
                      const SizedBox(height: 8),
                      _buildRangeSelector(),
                      const SizedBox(height: 4),
                    ],
                    _isLoadingHistory
                        ? const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()))
                        : _buildPriceChart(_visibleHistory),

                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<PricePoint> get _visibleHistory => filterPriceRange(_priceHistory, _priceRange, DateTime.now());

  Widget _buildRangeSelector() {
    final l10n = context.l10n;
    String label(PriceRange r) => switch (r) {
          PriceRange.month1 => l10n.priceRange1Month,
          PriceRange.month3 => l10n.priceRange3Months,
          PriceRange.year1 => l10n.priceRange1Year,
          PriceRange.all => l10n.priceRangeAll,
        };
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final r in PriceRange.values)
          ChoiceChip(
            label: Text(label(r), style: const TextStyle(fontSize: 12)),
            showCheckmark: false, // 打勾會把選中的 chip 撐寬，四個排一行時會跳動
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            labelPadding: const EdgeInsets.symmetric(horizontal: 6),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            selectedColor: AppColors.amberTint,
            selected: _priceRange == r,
            onSelected: (_) => setState(() => _priceRange = r),
          ),
      ],
    );
  }

  // 最新價 + 所選區間漲跌（台灣習慣：紅漲綠跌）
  Widget _buildPriceSummary(List<PricePoint> history) {
    if (history.isEmpty) return const SizedBox.shrink();
    final yen = NumberFormat.decimalPattern();
    final latest = history.last.priceJpy;
    final first = history.first.priceJpy;
    final diff = latest - first;
    final children = <Widget>[
      Text('¥${yen.format(latest)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 22, color: AppColors.priceText)),
    ];
    if (history.length > 1) {
      final color = diff > 0 ? AppColors.cardRed : (diff < 0 ? AppColors.cardGreen : Colors.grey);
      final arrow = diff > 0 ? '▲' : (diff < 0 ? '▼' : '－');
      final pct = first == 0 ? '' : ' (${(diff / first * 100).toStringAsFixed(1)}%)';
      children.add(
        Text('$arrow ${yen.format(diff.abs())}$pct', style: TextStyle(fontSize: 13, color: color, fontWeight: FontWeight.bold)),
      );
    }
    // Wrap：價格很高、百分比很長時自動換到下一行，不會溢出
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: children,
    );
  }

  // X 軸用「距離第一天的天數」，沒抓到價格的日子不會被擠掉，間距才是真實時間
  Widget _buildPriceChart(List<PricePoint> history) {
    if (history.isEmpty) {
      return SizedBox(
        height: 150,
        child: Center(child: Text(context.l10n.noPriceHistory, style: const TextStyle(color: Colors.grey))),
      );
    }

    final origin = history.first.date;
    double dayOf(DateTime d) => d.difference(origin).inHours / 24.0;
    final spots = [for (final p in history) FlSpot(dayOf(p.date).roundToDouble(), p.priceJpy.toDouble())];

    final minPrice = spots.map((s) => s.y).reduce((a, b) => a < b ? a : b);
    final maxPrice = spots.map((s) => s.y).reduce((a, b) => a > b ? a : b);
    final rangePadding = (maxPrice - minPrice) < 10 ? 10.0 : (maxPrice - minPrice) * 0.2;

    // 只有一個點時讓它落在中間，不然 minX == maxX 會畫不出來
    final spanDays = spots.last.x;
    final minX = spanDays == 0 ? -1.0 : 0.0;
    final maxX = spanDays == 0 ? 1.0 : spanDays;
    // 日期標籤大約 4 個，平均分布
    final labelInterval = spanDays <= 3 ? 1.0 : (spanDays / 3).ceilToDouble();
    // 跨度超過半年時改標年月，不然 MM/dd 看不出是哪一年
    final dateFmt = spanDays > 180 ? DateFormat('yy/MM') : DateFormat('MM/dd');
    final tooltipFmt = DateFormat('yyyy/MM/dd');
    final yen = NumberFormat.compact();

    return Container(
      height: 200,
      padding: const EdgeInsets.only(right: 16, top: 10),
      child: LineChart(
        LineChartData(
          minX: minX,
          maxX: maxX,
          minY: (minPrice - rangePadding).clamp(0, double.infinity),
          maxY: maxPrice + rangePadding,
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              tooltipBgColor: Colors.amber.shade800,
              getTooltipItems: (touchedSpots) => touchedSpots.map((spot) {
                final p = history[spot.spotIndex];
                return LineTooltipItem(
                  '${tooltipFmt.format(p.date)}\n¥${NumberFormat.decimalPattern().format(p.priceJpy)}',
                  const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                );
              }).toList(),
            ),
          ),
          gridData: const FlGridData(show: false),
          titlesData: FlTitlesData(
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 44,
                getTitlesWidget: (value, meta) {
                  // 上下界是補出來的留白，不標
                  if (value == meta.min || value == meta.max) return const SizedBox.shrink();
                  return Text(
                    yen.format(value),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.clip,
                    style: const TextStyle(fontSize: 10, color: Colors.grey),
                  );
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: labelInterval,
                getTitlesWidget: (value, meta) {
                  if (value < 0 || value > spanDays) return const SizedBox.shrink();
                  final date = origin.add(Duration(days: value.round()));
                  return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(dateFmt.format(date), style: const TextStyle(fontSize: 10)),
                  );
                },
              ),
            ),
          ),
          borderData: FlBorderData(show: false),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              preventCurveOverShooting: true, // 曲線不要衝出實際最高/最低價
              color: AppColors.amber,
              barWidth: 3,
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [AppColors.amber.withValues(alpha: 0.3), AppColors.amber.withValues(alpha: 0)],
                ),
              ),
              // 點少的時候把點畫出來，不然只有一兩天資料時看不出在哪
              dotData: FlDotData(show: spots.length <= 7),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatBadge(String label, String value) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      ],
    );
  }
}