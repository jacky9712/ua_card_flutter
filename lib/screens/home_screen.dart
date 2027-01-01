import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../viewModels/auth_view_model.dart';
import '../viewModels/card_library_view_model.dart';
import '../viewModels/deck_view_model.dart';
import '../viewModels/meta_view_model.dart';
import '../viewModels/profile_view_model.dart';
import '../viewModels/recommended_deck_view_model.dart';
import 'login_screen.dart';
import 'location_hub_screen.dart';
import 'match_records_screen.dart';
import 'meta_environment_screen.dart';
import 'collection_screen.dart';
import 'price_movers_screen.dart';
import 'profile_setup_dialog.dart';
import 'my_qr_code_screen.dart';
import 'qr_scanner_screen.dart';
import 'my_decks_screen.dart';
import 'recommended_decks_screen.dart';
import 'deck_builder_screen.dart';
import '../theme/app_theme.dart';
import '../utils/wide_web_layout.dart';
import '../l10n/app_localizations.dart';
import '../viewModels/locale_view_model.dart';

typedef _HomeEntry = ({IconData icon, String label, VoidCallback onTap});

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  // 「消息」直接連到 UNION ARENA 官網最新情報頁，不在 App 內另外維護一份消息列表。
  static final Uri _officialNewsUri = Uri.parse('https://www.unionarena-tcg.com/jp/news/');

  Future<void> _openOfficialNews(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    // 沒有瀏覽器可開時 launchUrl 會回 false 或丟例外，兩種都要讓使用者知道，不然看起來像按了沒反應
    bool opened;
    try {
      opened = await launchUrl(_officialNewsUri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!opened) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.openNewsFailed)));
    }
  }

  void _handleProfileClick(BuildContext context, WidgetRef ref, UserAuthState authState, AuthViewModel authNotifier) {
    final l10n = AppLocalizations.of(context);
    // 🔥 訪客（匿名）帳號以前是直接強制跳登入頁，完全沒有「只是設個暱稱」的路徑——
    // 但「分享位置」「紀錄勝敗」這些功能訪客也該能用（掃 QR 加對手不需要正式帳號），
    // 所以改成先給選擇，不再無條件強制跳轉。
    if (!authState.isRealUser) {
      showDialog(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(l10n.guestDialogTitle),
          content: Text(l10n.guestDialogBody),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                Navigator.push(context, MaterialPageRoute(builder: (context) => const MyQrCodeScreen()));
              },
              child: Text(l10n.myQrCard),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                showDialog(context: context, builder: (_) => const ProfileSetupDialog());
              },
              child: Text(l10n.setNickname),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                Navigator.push(context, MaterialPageRoute(builder: (context) => const LoginScreen()));
              },
              child: Text(l10n.loginOrRegister),
            ),
          ],
        ),
      );
      return;
    }

    // 已登入（真實使用者）顯示會員中心
    final displayName = ref.read(profileViewModelProvider).displayName;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.memberCenter),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.accountLabel(authState.user?.email ?? '')),
            const SizedBox(height: 8),
            Text(l10n.nicknameLabel(displayName ?? l10n.nicknameNotSet)),
            const SizedBox(height: 20),
            ListTile(
              leading: const Icon(Icons.badge_outlined, color: AppColors.gold),
              title: Text(l10n.editNickname),
              onTap: () {
                Navigator.pop(context);
                showDialog(context: context, builder: (_) => const ProfileSetupDialog());
              },
            ),
            ListTile(
              leading: const Icon(Icons.qr_code, color: AppColors.gold),
              title: Text(l10n.myQrCard),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(context, MaterialPageRoute(builder: (context) => const MyQrCodeScreen()));
              },
            ),
            ListTile(
              leading: const Icon(Icons.logout, color: Colors.red),
              title: Text(l10n.signOut),
              onTap: () async {
                // 1. 執行登出邏輯
                await authNotifier.signOut();
                if (context.mounted) {
                  // 2. 關閉會員中心對話框
                  Navigator.pop(context);

                  // 3. 立即跳轉至登入介面
                  Navigator.push(context, MaterialPageRoute(builder: (context) => const LoginScreen()));

                  // 4. 顯示提示
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n.signedOut)),
                  );
                }
              },
            )
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authViewModelProvider);
    final metaState = ref.watch(metaViewModelProvider);
    // 首頁一顯示就建立（非 autoDispose 的）卡片庫與推薦牌組 provider，在背景先載第一頁卡片
    // 與推薦牌組清單，使用者點進組牌頁／推薦牌組頁時不用從零開始等；用 listen 而不是 watch，
    // 首頁不會跟著卡片庫與推薦牌組狀態重建。
    ref.listen(cardLibraryViewModelProvider, (_, _) {});
    ref.listen(recommendedDeckViewModelProvider, (_, _) {});

    if (isWideWebLayout(context, ref)) return _buildWideScaffold(context, ref, authState, metaState);

    return Scaffold(
      // 移除手動背景色，交給 MaterialApp 的 theme 處理
      // 「出品」浮動按鈕已拿掉，建新牌組統一走快捷入口的「智能組牌」
      bottomNavigationBar: BottomAppBar(
        child: SizedBox(
          height: 60,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: _buildNavItems(context, ref, authState),
          ),
        ),
      ),

      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            await ref.read(metaViewModelProvider.notifier).fetchMetaEnvironment();
          },
          child: SingleChildScrollView(
            // 內容不滿一頁時預設不能捲，下拉更新就拉不動
            physics: const AlwaysScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(context, ref),
                _buildSearchArea(context, ref),
                _buildBanner(context),
                _buildQuickActions(context),
                _buildHomeMetaPreview(context, ref, metaState),
                ..._buildHomeLinks(context),
                const SizedBox(height: 100),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWideScaffold(BuildContext context, WidgetRef ref, UserAuthState authState, MetaState metaState) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _buildWideTopNav(context, ref, authState),
            const Divider(height: 1, color: AppColors.surfaceHigh),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  await ref.read(metaViewModelProvider.notifier).fetchMetaEnvironment();
                },
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1280),
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                key: const Key('homeWideMain'),
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // 搜尋列上方留白 8、右側欄 16，補齊讓兩欄上緣對齊
                                  const SizedBox(height: 8),
                                  _buildSearchArea(context, ref),
                                  _buildBanner(context),
                                  _buildWidePrimaryEntries(context),
                                  _buildWideQuickActions(context),
                                ],
                              ),
                            ),
                            const SizedBox(width: 24),
                            SizedBox(
                              key: const Key('homeWideSidebar'),
                              width: 340,
                              child: Column(
                                children: [
                                  _buildHomeMetaPreview(context, ref, metaState),
                                  ..._buildHomeLinks(context),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWideTopNav(BuildContext context, WidgetRef ref, UserAuthState authState) {
    return SizedBox(
      key: const Key('homeWideTopNav'),
      height: 72,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Row(
          children: [
            ..._brandItems,
            const SizedBox(width: 32),
            for (final item in _buildNavItems(context, ref, authState))
              Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: item),
            const Spacer(),
            _buildLanguageMenu(context, ref),
          ],
        ),
      ),
    );
  }

  Widget _buildWidePrimaryEntries(BuildContext context) {
    final [_, deckBuilder, myDecks, topDecks, _, _] = _homeEntries(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        key: const Key('homeWidePrimaryEntries'),
        children: [
          Expanded(child: _primaryEntryCard(deckBuilder, deckBuilder.label)),
          const SizedBox(width: 12),
          Expanded(child: _primaryEntryCard(myDecks, myDecks.label)),
          const SizedBox(width: 12),
          // 寬版標籤用「推薦牌組」，入口本身就是快捷入口的「上位卡組」
          Expanded(child: _primaryEntryCard(topDecks, AppLocalizations.of(context).recommendedDeck)),
        ],
      ),
    );
  }

  Widget _primaryEntryCard(_HomeEntry entry, String label) {
    // 底色放在 Ink：放在 InkWell 裡面的 Container 會蓋住水波紋和滑鼠懸停效果
    return Ink(
      height: 120,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.35)),
      ),
      child: InkWell(
        onTap: entry.onTap,
        borderRadius: BorderRadius.circular(15),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(entry.icon, color: AppColors.gold, size: 36),
            const SizedBox(height: 10),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }

  Widget _buildWideQuickActions(BuildContext context) {
    final [meta, _, _, _, matchRecords, location] = _homeEntries(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        key: const Key('homeWideQuickActions'),
        children: [
          for (final e in [meta, matchRecords, location])
            Expanded(child: _quickButton(e.icon, e.label, e.onTap)),
        ],
      ),
    );
  }

  List<Widget> _buildNavItems(BuildContext context, WidgetRef ref, UserAuthState authState) {
    final l10n = AppLocalizations.of(context);
    return [
      _buildNavIcon(context, Icons.home, l10n.navHome, true, () {}),
      _buildNavIcon(context, Icons.style_outlined, l10n.navDecks, false,
        () => Navigator.push(context, MaterialPageRoute(builder: (context) => const MyDecksScreen()))),
      _buildNavIcon(context, Icons.newspaper, l10n.navMessages, false, () => _openOfficialNews(context)),
      _buildNavIcon(context, authState.isRealUser ? Icons.person : Icons.person_outline, l10n.navProfile, false,
        () => _handleProfileClick(context, ref, authState, ref.read(authViewModelProvider.notifier))),
    ];
  }

  static const List<Widget> _brandItems = [
    Icon(Icons.diamond, color: AppColors.gold, size: 20),
    SizedBox(width: 8),
    Text('UA DECK', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 2, color: AppColors.gold)),
  ];

  Widget _buildHeader(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        children: [..._brandItems, const Spacer(), _buildLanguageMenu(context, ref)],
      ),
    );
  }

  Widget _buildLanguageMenu(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return PopupMenuButton<String>(
      tooltip: '',
      position: PopupMenuPosition.under,
      color: AppColors.surface,
      onSelected: (code) => ref.read(localeViewModelProvider.notifier).setLocale(Locale(code)),
      // 選項名稱固定用各語言自己的寫法，切錯語言時才找得回來
      itemBuilder: (context) {
        final current = Localizations.localeOf(context).languageCode;
        return [
          for (final (code, name) in const [('zh', '繁體中文'), ('ja', '日本語'), ('en', 'English')])
            CheckedPopupMenuItem<String>(value: code, checked: code == current, child: Text(name)),
        ];
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border.all(color: AppColors.gold.withValues(alpha: 0.4)),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: [
            const Icon(Icons.language, size: 16, color: AppColors.gold),
            Text(' ${l10n.languageName}', style: const TextStyle(fontSize: 12)),
            const Icon(Icons.arrow_drop_down, size: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchArea(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              onSubmitted: (text) {
                final query = text.trim();
                if (query.isEmpty) return;
                // 直接跳組牌頁面會把打好的關鍵字丟掉、要使用者重打一次，
                // 這裡先把查詢字串灌進共用的 CardLibraryViewModel，組牌頁面
                // initState 會從同一個 provider 讀回搜尋框內容，兩邊就對得上。
                ref.read(cardLibraryViewModelProvider.notifier).updateSearchQuery(query);
                Navigator.push(context, MaterialPageRoute(builder: (context) => const DeckBuilderScreen()));
              },
              // 底色交給 app_theme 的 inputDecorationTheme，這裡只改成膠囊形 + 聚焦金框
              decoration: InputDecoration(
                hintText: AppLocalizations.of(context).searchHint,
                prefixIcon: const Icon(Icons.search, color: AppColors.gold),
                contentPadding: EdgeInsets.zero,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(30)),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(30),
                  borderSide: const BorderSide(color: AppColors.surfaceHigh),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(30),
                  borderSide: const BorderSide(color: AppColors.gold, width: 1.5),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          // QR 掃描導入按鈕
          InkWell(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const QrScannerScreen())),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [AppColors.gold, AppColors.amber]),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  const Icon(Icons.qr_code_scanner, color: Colors.black, size: 18),
                  Text(AppLocalizations.of(context).qrImport, style: const TextStyle(color: Colors.black, fontSize: 9, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBanner(BuildContext context) {
    // 金色漸層外框 + 深色內層，做出卡框的感覺
    return Container(
      margin: const EdgeInsets.all(16),
      height: 110,
      padding: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.gold, Color(0xFF8A6D00), AppColors.amber],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(15),
        boxShadow: [BoxShadow(color: AppColors.gold.withValues(alpha: 0.15), blurRadius: 16)],
      ),
      child: Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF26222E), AppColors.surface],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(13.5),
        ),
        child: Center(
          child: Text(AppLocalizations.of(context).bannerPlaceholder, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: AppColors.gold, letterSpacing: 1)),
        ),
      ),
    );
  }

  List<_HomeEntry> _homeEntries(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return [
      (icon: Icons.analytics_outlined, label: l10n.actionMeta, onTap: () {
        Navigator.push(context, MaterialPageRoute(builder: (context) => const MetaEnvironmentScreen()));
      }),
      (icon: Icons.dashboard_customize_outlined, label: l10n.actionDeckBuilder, onTap: () {
        // 原本由「出品」按鈕負責清空編輯器；拿掉按鈕後改在這裡清。不清的話，編輯過既有牌組後
        // 編輯器還留著那副牌組的 editingId，從這裡進去組新牌一儲存就會覆蓋掉舊牌組。
        ProviderScope.containerOf(context, listen: false).read(deckViewModelProvider.notifier).clearEditor();
        Navigator.push(context, MaterialPageRoute(builder: (context) => const DeckBuilderScreen()));
      }),
      (icon: Icons.style_outlined, label: l10n.actionMyDecks, onTap: () {
        Navigator.push(context, MaterialPageRoute(builder: (context) => const MyDecksScreen()));
      }),
      (icon: Icons.emoji_events_outlined, label: l10n.actionTopDecks, onTap: () {
        Navigator.push(context, MaterialPageRoute(builder: (context) => const RecommendedDecksScreen()));
      }),
      (icon: Icons.military_tech_outlined, label: l10n.actionMatchRecords, onTap: () {
        Navigator.push(context, MaterialPageRoute(builder: (context) => const MatchRecordsScreen()));
      }),
      (icon: Icons.location_on_outlined, label: l10n.actionMeetup, onTap: () {
        Navigator.push(context, MaterialPageRoute(builder: (context) => const LocationHubScreen()));
      }),
    ];
  }

  Widget _buildQuickActions(BuildContext context) {
    // 拿掉「主題活動」之後剩 6 個入口，改用 3 欄排成剛好 2 整排，
    // 不會像 4 欄那樣第二排只填一半、看起來像漏東西。
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12.0, horizontal: 16.0),
      child: GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 12,
        childAspectRatio: 0.95,
        children: [for (final e in _homeEntries(context)) _quickButton(e.icon, e.label, e.onTap)],
      ),
    );
  }

  Widget _quickButton(IconData icon, String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(15),
      child: Column(
        children: [
          Container(
            width: 55, height: 55,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: AppColors.gold.withValues(alpha: 0.35)),
            ),
            child: Icon(icon, color: AppColors.gold, size: 28),
          ),
          const SizedBox(height: 8),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _buildHomeMetaPreview(BuildContext context, WidgetRef ref, MetaState metaState) {
    final l10n = AppLocalizations.of(context);
    if (metaState.isLoading) {
      return const Padding(padding: EdgeInsets.all(24.0), child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    }
    final previewList = metaState.metaData.take(3).toList();
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Text(l10n.metaTitle, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Theme.of(context).textTheme.bodyLarge?.color)),
                  const SizedBox(width: 6),
                  const Icon(Icons.circle, color: Colors.green, size: 8),
                ],
              ),
              InkWell(
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (context) => const MetaEnvironmentScreen())),
                child: Text(l10n.seeMore, style: const TextStyle(fontSize: 12, color: Colors.grey)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.surfaceHigh),
            ),
            child: previewList.isEmpty && metaState.loadFailed
                ? _MetaLoadError(onRetry: () => ref.read(metaViewModelProvider.notifier).fetchMetaEnvironment())
                : previewList.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24.0),
                    child: Center(child: Text(l10n.metaEmpty, style: const TextStyle(color: Colors.grey, fontSize: 12))),
                  )
                : ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: previewList.length,
              separatorBuilder: (context, index) => const Divider(height: 1, color: AppColors.surfaceHigh),
              itemBuilder: (context, index) {
                final item = previewList[index];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
                  child: Row(
                    children: [
                      Text('#${index + 1}', style: TextStyle(fontWeight: FontWeight.w900, color: index == 0 ? AppColors.gold : Colors.white.withValues(alpha: 0.7))),
                      const SizedBox(width: 16),
                      Expanded(child: Text('${item['name_zh'] ?? l10n.unknownSeries}', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold), maxLines: 1, overflow: TextOverflow.ellipsis)),
                      Text('${item['share_rate']}%', style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.bold)),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // 我的收藏、價格漲跌榜入口：快捷入口剛好排滿 3x2，不再塞第 7 個，改放在對戰環境預覽下面
  List<Widget> _buildHomeLinks(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return [
      _homeLink(context, const Key('homeCollectionLink'), Icons.inventory_2_outlined, l10n.collectionTitle,
          l10n.collectionSubtitle, const CollectionScreen()),
      const SizedBox(height: 12),
      _homeLink(context, const Key('homePriceMoversLink'), Icons.show_chart, l10n.priceMoversTitle,
          '${l10n.priceGainers} / ${l10n.priceLosers}', const PriceMoversScreen()),
    ];
  }

  Widget _homeLink(BuildContext context, Key key, IconData icon, String title, String subtitle, Widget screen) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Ink(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.surfaceHigh),
        ),
        child: ListTile(
          key: key,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          leading: Icon(icon, color: AppColors.gold),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          subtitle: Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 12)),
          trailing: const Icon(Icons.chevron_right, color: Colors.grey),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (context) => screen)),
        ),
      ),
    );
  }

  Widget _buildNavIcon(BuildContext context, IconData icon, String label, bool isActive, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: isActive ? AppColors.gold : Colors.grey, size: 28),
          Text(label, style: TextStyle(fontSize: 10, color: isActive ? AppColors.gold : Colors.grey)),
        ],
      ),
    );
  }
}

class _MetaLoadError extends StatelessWidget {
  const _MetaLoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16.0),
      child: Column(
        children: [
          Text(l10n.loadFailed, style: const TextStyle(color: Colors.grey, fontSize: 12)),
          TextButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh, size: 18), label: Text(l10n.retry)),
        ],
      ),
    );
  }
}
