// lib/screens/match_records_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../utils/app_error.dart';
import '../utils/match_record_stats.dart';
import '../viewModels/match_record_view_model.dart';
import 'create_match_record_screen.dart';
import '../l10n/l10n_ext.dart';
import '../theme/app_theme.dart';
import '../widgets/wide_web_content.dart';

class MatchRecordsScreen extends ConsumerWidget {
  const MatchRecordsScreen({super.key});

  String _opponentNameFromMyPerspective(BuildContext context, Map<String, dynamic> record, String myUserId) {
    if (record['player_id'] == myUserId) {
      // 自行輸入名字的對手沒有帳號、也就沒有 opponent_profile 可以 join，退回文字欄位。
      return record['opponent_profile']?['display_name'] ?? record['opponent_name_text'] ?? context.l10n.unnamedPlayer;
    }
    return record['player_profile']?['display_name'] ?? context.l10n.unnamedPlayer;
  }

  Color _resultColor(String result) {
    switch (result) {
      case 'win':
        return Colors.green;
      case 'loss':
        return Colors.redAccent;
      default:
        return Colors.grey;
    }
  }

  String _resultLabel(BuildContext context, String result) {
    switch (result) {
      case 'win':
        return context.l10n.win;
      case 'loss':
        return context.l10n.loss;
      default:
        return context.l10n.draw;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final matchState = ref.watch(matchRecordViewModelProvider);
    final myUserId = matchState.myUserId;

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.l10n.actionMatchRecords, style: TextStyle(fontWeight: FontWeight.bold)),
          backgroundColor: Colors.transparent,
          elevation: 0,
          centerTitle: true,
          bottom: TabBar(
            // 四個分頁在窄螢幕放不下，日文會被切掉
            isScrollable: true,
            tabAlignment: TabAlignment.center,
            tabs: [
              Tab(text: context.l10n.matchTabRecords),
              Tab(text: context.l10n.matchTabByDeck),
              Tab(text: context.l10n.matchTabByOpponentDeck),
              Tab(text: context.l10n.matchTabByOpponent),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton(
          backgroundColor: Colors.amber,
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CreateMatchRecordScreen())),
          child: const Icon(Icons.add, color: Colors.black),
        ),
        body: WideWebContent(child: matchState.isLoading && matchState.records.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  _buildRecordsTab(context, ref, matchState, myUserId),
                  _buildGroupTab(
                    context,
                    ref,
                    matchState.statsByDeck,
                    isDeck: true,
                    onTap: (group) => _showDeckMatchups(context, matchState, group),
                  ),
                  _buildGroupTab(context, ref, matchState.statsByOpponentDeck, isDeck: true),
                  _buildGroupTab(context, ref, matchState.statsByOpponent, isDeck: false),
                ],
              )),
      ),
    );
  }

  Widget _buildRecordsTab(BuildContext context, WidgetRef ref, MatchRecordState matchState, String? myUserId) {
    return RefreshIndicator(
      onRefresh: () => ref.read(matchRecordViewModelProvider.notifier).fetchMyMatchRecords(),
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _buildStatsHeader(context, matchState)),
          if (matchState.records.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(40),
                child: Center(
                  child: matchState.error?.code == AppErrorCode.loadMatchesFailed
                      ? Column(
                          children: [
                            Text(matchState.error!.localize(context.l10n), style: TextStyle(color: Colors.grey)),
                            TextButton.icon(
                              onPressed: () => ref.read(matchRecordViewModelProvider.notifier).fetchMyMatchRecords(),
                              icon: const Icon(Icons.refresh, size: 18),
                              label: Text(context.l10n.retry),
                            ),
                          ],
                        )
                      : Text(context.l10n.noMatchRecords, style: TextStyle(color: Colors.grey)),
                ),
              ),
            )
          else if (myUserId != null)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final record = matchState.records[index];
                    return _buildRecordTile(context, ref, record, myUserId);
                  },
                  childCount: matchState.records.length,
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 80)),
        ],
      ),
    );
  }

  Widget _buildGroupTab(
    BuildContext context,
    WidgetRef ref,
    List<MatchStatsGroup> groups, {
    required bool isDeck,
    void Function(MatchStatsGroup group)? onTap,
  }) {
    return RefreshIndicator(
      onRefresh: () => ref.read(matchRecordViewModelProvider.notifier).fetchMyMatchRecords(),
      // AlwaysScrollableScrollPhysics：內容不滿一頁（或空清單）時仍可下拉刷新。
      child: groups.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: Text(context.l10n.noMatchRecords, style: TextStyle(color: Colors.grey))),
                ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
              itemCount: groups.length,
              itemBuilder: (context, index) => _buildGroupTile(
                context,
                groups[index],
                isDeck: isDeck,
                onTap: onTap == null ? null : () => onTap(groups[index]),
              ),
            ),
    );
  }

  /// 點「依牌組」的一列：這副牌組對上各種對手牌組的戰績。
  void _showDeckMatchups(BuildContext context, MatchRecordState matchState, MatchStatsGroup deck) {
    final matchups = matchState.matchupsOfDeck(deck.key);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.background,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                ctx.l10n.deckMatchupsTitle(deck.label ?? ctx.l10n.unspecifiedDeck),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 12),
              for (final matchup in matchups) _buildGroupTile(ctx, matchup, isDeck: true),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGroupTile(
    BuildContext context,
    MatchStatsGroup group, {
    required bool isDeck,
    VoidCallback? onTap,
  }) {
    final stats = group.stats;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        onTap: onTap,
        title: Text(
          group.label ?? (isDeck ? context.l10n.unspecifiedDeck : context.l10n.unnamedPlayer),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(context.l10n.matchWinLossDraw(stats.win, stats.loss, stats.draw), style: const TextStyle(fontSize: 12)),
        trailing: Text(
          '${context.l10n.winRate} ${stats.winRate.toStringAsFixed(0)}%',
          style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Widget _buildStatsHeader(BuildContext context, MatchRecordState state) {
    return Container(
      padding: const EdgeInsets.all(20),
      color: AppColors.surface,
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildStatItem(context.l10n.totalMatches, '${state.totalCount}'),
              _buildStatItem(context.l10n.win, '${state.winCount}', color: Colors.green),
              _buildStatItem(context.l10n.loss, '${state.lossCount}', color: Colors.redAccent),
              _buildStatItem(context.l10n.winRate, '${state.winRate.toStringAsFixed(0)}%', color: Colors.amber),
            ],
          ),
          // 沒有任何一場記過先後攻時不顯示，免得兩個 0% 佔位子
          if (state.statsGoingFirst.total + state.statsGoingSecond.total > 0) ...[
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 16,
              runSpacing: 4,
              children: [
                _buildTurnOrderStat(context, context.l10n.goingFirst, state.statsGoingFirst),
                _buildTurnOrderStat(context, context.l10n.goingSecond, state.statsGoingSecond),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTurnOrderStat(BuildContext context, String label, MatchStats stats) {
    return Text(
      '$label ${stats.winRate.toStringAsFixed(0)}% (${context.l10n.matchWinLossDraw(stats.win, stats.loss, stats.draw)})',
      style: const TextStyle(fontSize: 12, color: Colors.grey),
    );
  }

  Widget _buildStatItem(String label, String value, {Color? color}) {
    return Column(
      children: [
        Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: color ?? (Colors.white))),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)),
      ],
    );
  }

  /// (我的牌組, 對手牌組)。deck_tier 是記錄者自評的，跟著記錄者的牌組顯示。
  (String?, String?) _deckLabels(Map<String, dynamic> record, String myUserId) {
    final tier = (record['deck_tier'] as String?) ?? '';
    final bool recordedByMe = record['player_id'] == myUserId;
    String? label(String? name, {required bool isRecorder}) =>
        name != null && isRecorder && tier.isNotEmpty ? '$name($tier)' : name;
    return (
      label(myDeckFromMyPerspective(record, myUserId), isRecorder: recordedByMe),
      label(opponentDeckFromMyPerspective(record, myUserId), isRecorder: !recordedByMe),
    );
  }

  Widget _buildRecordTile(BuildContext context, WidgetRef ref, Map<String, dynamic> record, String myUserId) {
    final result = resultFromMyPerspective(record, myUserId);
    final opponentName = _opponentNameFromMyPerspective(context, record, myUserId);
    final playedAt = DateTime.tryParse(record['played_at'] ?? '');
    final note = record['note'] as String?;
    final (myDeck, opponentDeck) = _deckLabels(record, myUserId);
    final wentFirst = wentFirstFromMyPerspective(record, myUserId);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        onTap: () => _showRecordDetail(context, ref, record, myUserId),
        leading: CircleAvatar(
          backgroundColor: _resultColor(result).withValues(alpha: 0.15),
          child: Text(_resultLabel(context, result), style: TextStyle(color: _resultColor(result), fontWeight: FontWeight.bold)),
        ),
        title: Text('vs $opponentName', style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(
          [
            if (myDeck != null || opponentDeck != null)
              [?myDeck, if (opponentDeck != null) 'vs $opponentDeck'].join(' '),
            if (wentFirst != null) wentFirst ? context.l10n.goingFirst : context.l10n.goingSecond,
            if (playedAt != null) DateFormat('yyyy/MM/dd HH:mm').format(playedAt.toLocal()),
            if (note != null && note.isNotEmpty) note,
          ].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12),
        ),
      ),
    );
  }

  void _showRecordDetail(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> record,
    String myUserId,
  ) {
    final result = resultFromMyPerspective(record, myUserId);
    final opponentName = _opponentNameFromMyPerspective(context, record, myUserId);
    final playedAt = DateTime.tryParse(record['played_at'] ?? '');
    final note = record['note'] as String?;
    final (myDeck, opponentDeck) = _deckLabels(record, myUserId);
    final wentFirst = wentFirstFromMyPerspective(record, myUserId);
    // 只有記錄的那個人（player）能刪；被記錄的對手是唯讀身分，見 match_records 的 RLS。
    final canDelete = record['player_id'] == myUserId;
    final recordId = record['id'] as int;

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: _resultColor(result).withValues(alpha: 0.15),
                      child: Text(_resultLabel(context, result),
                          style: TextStyle(color: _resultColor(result), fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text('vs $opponentName',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (myDeck != null) ...[
                  _detailRow(Icons.style_outlined, context.l10n.deckUsed, myDeck),
                  const SizedBox(height: 8),
                ],
                if (opponentDeck != null) ...[
                  _detailRow(Icons.style, context.l10n.opponentDeck, opponentDeck),
                  const SizedBox(height: 8),
                ],
                if (wentFirst != null) ...[
                  _detailRow(Icons.swap_vert, context.l10n.turnOrder,
                      wentFirst ? context.l10n.goingFirst : context.l10n.goingSecond),
                  const SizedBox(height: 8),
                ],
                if (playedAt != null) ...[
                  _detailRow(Icons.event, context.l10n.playedAt, DateFormat('yyyy/MM/dd HH:mm').format(playedAt.toLocal())),
                  const SizedBox(height: 8),
                ],
                if (note != null && note.isNotEmpty) ...[
                  _detailRow(Icons.notes, context.l10n.note, note),
                  const SizedBox(height: 8),
                ],
                const SizedBox(height: 12),
                if (canDelete)
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: Colors.redAccent),
                      icon: const Icon(Icons.delete_outline),
                      label: Text(context.l10n.deleteThisRecord),
                      onPressed: () async {
                        final confirmed = await showDialog<bool>(
                          context: ctx,
                          builder: (dialogCtx) => AlertDialog(
                            title: Text(context.l10n.deleteRecordTitle),
                            content: Text(context.l10n.deleteRecordConfirm),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(dialogCtx, false), child: Text(context.l10n.cancel)),
                              TextButton(
                                onPressed: () => Navigator.pop(dialogCtx, true),
                                child: Text(context.l10n.delete, style: TextStyle(color: Colors.redAccent)),
                              ),
                            ],
                          ),
                        );
                        if (confirmed != true) return;
                        final success = await ref.read(matchRecordViewModelProvider.notifier).deleteMatchRecord(recordId);
                        if (!ctx.mounted) return;
                        if (success) {
                          Navigator.pop(ctx);
                        } else {
                          // 刪除失敗就留在選單上並提示，原本不管成功與否都直接關掉。
                          final error = ref.read(matchRecordViewModelProvider).error!.localize(context.l10n);
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(content: Text(error), backgroundColor: Colors.redAccent),
                          );
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _detailRow(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: Colors.grey),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)),
              Text(value, style: const TextStyle(fontSize: 14)),
            ],
          ),
        ),
      ],
    );
  }
}
