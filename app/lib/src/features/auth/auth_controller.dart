import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/crypto_utils.dart';
import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../journals/journals_controller.dart';

class AuthState {
  const AuthState({this.user, this.loading = false});

  final User? user;
  final bool loading;

  bool get isLoggedIn => user != null;
  User? get currentUser => user;
}

class AuthController extends Notifier<AuthState> {
  static const _sessionKey = 'auth_user_id';

  AppDatabase get _db => ref.read(databaseProvider);
  bool _restoring = false;

  @override
  AuthState build() => const AuthState();

  Future<User?> _findByUsername(String username) async {
    final rows = await (_db.select(_db.users)
          ..where((t) => t.username.equals(username)))
        .get();
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> _persistSession(int userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_sessionKey, userId);
  }

  Future<void> register(String username, String password) async {
    if (username.trim().isEmpty) {
      throw StateError('用户名不能为空');
    }
    if (await _findByUsername(username) != null) {
      throw StateError('用户名已存在');
    }
    final id = await _db.into(_db.users).insert(UsersCompanion.insert(
          username: username,
          passwordEnc: CryptoUtils.encrypt(password),
          createdAt: DateTime.now(),
        ));
    await ensureDefaultJournal(_db, id);
    await _persistSession(id);
    final user = await (_db.select(_db.users)
          ..where((t) => t.id.equals(id)))
        .getSingle();
    state = AuthState(user: user);
  }

  Future<void> login(String username, String password) async {
    final user = await _findByUsername(username);
    if (user == null || CryptoUtils.decrypt(user.passwordEnc) != password) {
      throw StateError('用户名或密码错误');
    }
    await ensureDefaultJournal(_db, user.id);
    await _persistSession(user.id);
    state = AuthState(user: user);
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionKey);
    state = const AuthState();
  }

  Future<void> restoreSession() async {
    if (state.isLoggedIn || _restoring) return;
    _restoring = true;
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getInt(_sessionKey);
    if (userId == null) return;
    final rows = await (_db.select(_db.users)
          ..where((t) => t.id.equals(userId)))
        .get();
    if (rows.isEmpty) {
      await prefs.remove(_sessionKey);
      return;
    }
    state = AuthState(user: rows.first);
  }
}