import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../repositories/providers.dart';
import '../utils/app_error.dart';

class UserAuthState {
  final User? user;
  final bool isLoading;
  final AppError? error;

  UserAuthState({this.user, this.isLoading = false, this.error});

  // 🔥 修正：檢查是否為匿名使用者
  bool get isRealUser => user != null && !user!.isAnonymous;
  bool get isLoggedIn => user != null;

  UserAuthState copyWith({User? user, bool? isLoading, AppError? error}) {
    return UserAuthState(
      user: user ?? this.user,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

class AuthViewModel extends Notifier<UserAuthState> {
  @override
  UserAuthState build() {
    final repo = ref.read(authRepositoryProvider);
    final subscription = repo.onAuthStateChange.listen((data) {
      state = state.copyWith(user: data.session?.user);
    });
    // provider 重建時 build() 會再跑一次，不取消的話舊的監聽器會一直累積。
    ref.onDispose(subscription.cancel);
    return UserAuthState(user: repo.currentUser);
  }

  Future<bool> signIn(String email, String password) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      await ref.read(authRepositoryProvider).signInWithPassword(email, password);
      state = state.copyWith(isLoading: false);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: AppError(AppErrorCode.authFailed, detail: '$e'));
      return false;
    }
  }

  Future<bool> signUp(String email, String password) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      await ref.read(authRepositoryProvider).signUp(email, password);
      state = state.copyWith(isLoading: false);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: AppError(AppErrorCode.authFailed, detail: '$e'));
      return false;
    }
  }

  Future<void> signOut() async {
    state = state.copyWith(isLoading: true);
    final repo = ref.read(authRepositoryProvider);
    // 登出前先記下是誰：登出後 currentUser 就換成新的匿名身分了。
    // 匿名使用者沒有雲端牌組快取（牌組本來就存在手機上），不用清。
    final user = repo.currentUser;
    final String? cachedUserId = (user != null && !user.isAnonymous) ? user.id : null;
    try {
      await repo.signOut();
      // 登出成功才清：登出失敗時人還是登入狀態，快取留著離線還能看。
      if (cachedUserId != null) {
        await ref.read(myDeckCacheStoreProvider).clearUser(cachedUserId);
        await ref.read(ownedCardStoreProvider).clear(cachedUserId);
      }
      // 登出後立即建立新的匿名階段，確保 App 核心功能（本地組牌）不中斷
      await repo.signInAnonymously();
      state = state.copyWith(isLoading: false, error: null);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: AppError(AppErrorCode.signOutFailed, detail: '$e'));
    }
  }
}

final authViewModelProvider = NotifierProvider<AuthViewModel, UserAuthState>(() => AuthViewModel());
