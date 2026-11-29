import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';

/// Persistência local da sessão e preferências do usuário.
/// Utiliza FlutterSecureStorage para tokens/segredos e SharedPreferences para preferências não sensíveis.
class SessionStore {
  SessionStore(this._prefs, this._secure);

  final SharedPreferences _prefs;
  final FlutterSecureStorage _secure;

  String? _accessToken;
  String? _refreshToken;
  String? _cfClientId;
  String? _cfClientSecret;

  static const _kBaseUrl = 'baseURL';
  static const _kAccess = 'access_token';
  static const _kRefresh = 'refresh_token';
  static const _kPermissions = 'permissions';
  static const _kLastEmail = 'last_email';
  static const _kThemeMode = 'theme_mode';
  static const _kOnboardingDone = 'onboarding_done';
  static const _kCfClientId = 'cf_access_client_id';
  static const _kCfClientSecret = 'cf_access_client_secret';
  static const _kCachePrefix = 'cache::';

  static Future<SessionStore> create() async {
    final prefs = await SharedPreferences.getInstance();
    const secure = FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true),
    );
    final store = SessionStore(prefs, secure);
    await store._loadSecrets();
    return store;
  }

  /// Carrega tokens do SecureStorage com migração transparente do SharedPreferences
  /// e recuperação resiliente em caso de corrupção do Android Keystore.
  Future<void> _loadSecrets() async {
    try {
      // 1. Migração transparente de versões anteriores (SharedPreferences -> SecureStorage)
      for (final key in [_kAccess, _kRefresh, _kCfClientId, _kCfClientSecret]) {
        final legacy = _prefs.getString(key);
        if (legacy != null && legacy.isNotEmpty) {
          await _secure.write(key: key, value: legacy);
          await _prefs.remove(key);
        }
      }
      // 2. Hidratação em memória
      _accessToken = await _secure.read(key: _kAccess);
      _refreshToken = await _secure.read(key: _kRefresh);
      _cfClientId = await _secure.read(key: _kCfClientId);
      _cfClientSecret = await _secure.read(key: _kCfClientSecret);
    } catch (_) {
      // Se o Keystore do Android corromper (ex: restore de backup), limpa o cofre sem crashar o app
      try {
        await _secure.deleteAll();
      } catch (_) {}
      _accessToken = null;
      _refreshToken = null;
      _cfClientId = null;
      _cfClientSecret = null;
    }
  }

  String? get baseUrl => _prefs.getString(_kBaseUrl);
  Future<void> setBaseUrl(String value) => _prefs.setString(_kBaseUrl, value);

  bool get hasCustomCfAccessCredentials =>
      (_cfClientId ?? '').trim().isNotEmpty && (_cfClientSecret ?? '').trim().isNotEmpty;

  String get cfAccessClientId =>
      hasCustomCfAccessCredentials ? _cfClientId!.trim() : AppConfig.defaultCfAccessClientId.trim();

  String get cfAccessClientSecret =>
      hasCustomCfAccessCredentials ? _cfClientSecret!.trim() : AppConfig.defaultCfAccessClientSecret.trim();

  bool get hasCfAccessToken =>
      cfAccessClientId.isNotEmpty && cfAccessClientSecret.isNotEmpty;

  Future<void> setCfAccessCredentials({required String clientId, required String clientSecret}) async {
    final id = clientId.trim();
    final secret = clientSecret.trim();
    if (id.isEmpty && secret.isEmpty) {
      _cfClientId = null;
      _cfClientSecret = null;
      await _secure.delete(key: _kCfClientId);
      await _secure.delete(key: _kCfClientSecret);
    } else {
      _cfClientId = id;
      _cfClientSecret = secret;
      await _secure.write(key: _kCfClientId, value: id);
      await _secure.write(key: _kCfClientSecret, value: secret);
    }
  }

  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;
  bool get hasSession => (_accessToken ?? '').isNotEmpty;

  Future<void> saveTokens({required String access, String? refresh}) async {
    _accessToken = access;
    await _secure.write(key: _kAccess, value: access);
    if (refresh != null && refresh.isNotEmpty) {
      _refreshToken = refresh;
      await _secure.write(key: _kRefresh, value: refresh);
    }
  }

  Map<String, dynamic> get permissions {
    final raw = _prefs.getString(_kPermissions);
    if (raw == null) return const {};
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return const {};
    }
  }

  Future<void> savePermissions(Map<String, dynamic> value) =>
      _prefs.setString(_kPermissions, jsonEncode(value));

  String? get lastEmail => _prefs.getString(_kLastEmail);
  Future<void> setLastEmail(String value) => _prefs.setString(_kLastEmail, value);

  String? get themeMode => _prefs.getString(_kThemeMode);
  Future<void> setThemeMode(String value) => _prefs.setString(_kThemeMode, value);

  bool get onboardingDone => _prefs.getBool(_kOnboardingDone) ?? false;
  Future<void> setOnboardingDone() => _prefs.setBool(_kOnboardingDone, true);

  /// Encerra a sessão mantendo URL do servidor, último e-mail e tema.
  Future<void> clearSession() async {
    _accessToken = null;
    _refreshToken = null;
    try {
      await _secure.delete(key: _kAccess);
      await _secure.delete(key: _kRefresh);
    } catch (_) {}
    await _prefs.remove(_kPermissions);
    await clearCache();
  }

  // ---- Cache offline de respostas GET ----

  String? readCache(String key) => _prefs.getString('$_kCachePrefix$key');

  Future<void> writeCache(String key, String value) async {
    try {
      await _prefs.setString('$_kCachePrefix$key', value);
    } catch (_) {
      // Armazenamento cheio (web) — o cache é opcional.
    }
  }

  Future<void> clearCache() async {
    final keys = _prefs.getKeys().where((k) => k.startsWith(_kCachePrefix)).toList();
    for (final k in keys) {
      await _prefs.remove(k);
    }
  }
}
