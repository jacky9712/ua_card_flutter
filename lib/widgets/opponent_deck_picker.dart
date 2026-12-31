import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../l10n/l10n_ext.dart';
import '../theme/app_theme.dart';
import '../viewModels/recommended_deck_view_model.dart';

/// 選對手的牌組：從上位牌組搜尋，名單上沒有的就直接用輸入的文字。
/// 回傳牌組名稱；關掉沒選時回傳 null。
Future<String?> showOpponentDeckPicker(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (_) => const _OpponentDeckPicker(),
  );
}

class _OpponentDeckPicker extends ConsumerStatefulWidget {
  const _OpponentDeckPicker();

  @override
  ConsumerState<_OpponentDeckPicker> createState() => _OpponentDeckPickerState();
}

class _OpponentDeckPickerState extends ConsumerState<_OpponentDeckPicker> {
  String _query = '';

  bool _matches(Map<String, dynamic> deck, String query) {
    final series = deck['series'];
    return [deck['name'], series?['name_zh'], series?['series_code']]
        .any((text) => text != null && text.toString().toLowerCase().contains(query));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(recommendedDeckViewModelProvider);
    final typed = _query.trim();
    final query = typed.toLowerCase();
    final decks = query.isEmpty ? state.decks : state.decks.where((d) => _matches(d, query)).toList();
    final bool showTyped = typed.isNotEmpty && !decks.any((d) => d['name'] == typed);

    return SafeArea(
      child: Padding(
        // 鍵盤彈出時把內容往上推
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.6,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: TextField(
                  onChanged: (value) => setState(() => _query = value),
                  decoration: InputDecoration(
                    hintText: context.l10n.opponentDeckSearchHint,
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    filled: true,
                    fillColor: AppColors.surfaceHigh,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                  ),
                ),
              ),
              if (showTyped)
                ListTile(
                  leading: const Icon(Icons.edit),
                  title: Text(context.l10n.useTypedDeckName(typed)),
                  onTap: () => Navigator.pop(context, typed),
                ),
              Expanded(
                child: state.decks.isEmpty && state.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : ListView.builder(
                        itemCount: decks.length,
                        itemBuilder: (context, index) {
                          final deck = decks[index];
                          final String name = deck['name'] ?? '';
                          return ListTile(
                            title: Text(name),
                            subtitle: Text(
                              [deck['series']?['name_zh'], deck['tier']].whereType<String>().join(' · '),
                              style: const TextStyle(fontSize: 12),
                            ),
                            onTap: () => Navigator.pop(context, name),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
