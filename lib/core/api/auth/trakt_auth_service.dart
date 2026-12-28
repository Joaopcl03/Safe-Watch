import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:safe_watch/core/api/api_config.dart';
import 'package:safe_watch/core/api/clients/trakt_client.dart';
import 'package:safe_watch/core/services/secure_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

// ============================================================================
// Safe Watch — Trakt OAuth 2.0 Service (PKCE + CSRF state + SecureStorage)
// ============================================================================

/// Serviço de autenticação OAuth 2.0 do Trakt.tv com PKCE (S256), validação
/// de `state` anti-CSRF e armazenamento criptografado via [SecureStorageService].
class TraktAuthService {
  TraktAuthService({
    required TraktClient traktClient,
    SecureStorageService? secureStorage,
  })  : _traktClient = traktClient,
        _secureStorage = secureStorage ?? SecureStorageService.instance;

  final TraktClient _traktClient;
  final SecureStorageService _secureStorage;

  static const _keyAccessToken = 'trakt_access_token';
  static const _keyRefreshToken = 'trakt_refresh_token';
  static const _keyExpiresAt = 'trakt_expires_at';
  static const _keyOauthState = 'trakt_oauth_state';
  static const _keyPkceVerifier = 'trakt_pkce_verifier';

  static String _randomUrlSafeToken([int byteLength = 32]) {
    final rng = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  static String _computeCodeChallenge(String verifier) {
    final digest = sha256.convert(ascii.encode(verifier));
    return base64UrlEncode(digest.bytes).replaceAll('=', '');
  }

  static bool _constantTimeEquals(String a, String b) {
    final ab = utf8.encode(a);
    final bb = utf8.encode(b);
    if (ab.length != bb.length) return false;
    var diff = 0;
    for (var i = 0; i < ab.length; i++) {
      diff |= ab[i] ^ bb[i];
    }
    return diff == 0;
  }

  Future<void> _migrateLegacyPrefsIfNeeded() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await _secureStorage.migrateFromSharedPreferences(
        prefs,
        _keyAccessToken,
        _keyAccessToken,
      );
      await _secureStorage.migrateFromSharedPreferences(
        prefs,
        _keyRefreshToken,
        _keyRefreshToken,
      );
      final legacyExp = prefs.getInt(_keyExpiresAt);
      if (legacyExp != null) {
        await _secureStorage.write(_keyExpiresAt, legacyExp.toString());
        await prefs.remove(_keyExpiresAt);
      }
    } catch (_) {
      // Ignora caso SharedPreferences não esteja disponível.
    }
  }

  /// Abre o browser para o usuário autorizar o app usando PKCE + state anti-CSRF.
  Future<bool> startAuthFlow() async {
    final state = _randomUrlSafeToken(32);
    final verifier = _randomUrlSafeToken(32);
    final challenge = _computeCodeChallenge(verifier);

    await _secureStorage.write(_keyOauthState, state);
    await _secureStorage.write(_keyPkceVerifier, verifier);

    final url = Uri.parse(
      ApiConfig.buildTraktAuthUrl(
        state: state,
        codeChallenge: challenge,
      ),
    );
    if (await canLaunchUrl(url)) {
      return launchUrl(url, mode: LaunchMode.externalApplication);
    }
    return false;
  }

  /// Processa o callback OAuth validando `state` (anti-CSRF) e trocando o
  /// `code` usando o `code_verifier` PKCE armazenado.
  Future<bool> handleAuthCallback(String code, {String? state}) async {
    final expectedState = await _secureStorage.read(_keyOauthState);
    final verifier = await _secureStorage.read(_keyPkceVerifier);
    // Descarta imediatamente após leitura (uso único).
    await _secureStorage.delete(_keyOauthState);
    await _secureStorage.delete(_keyPkceVerifier);

    if (state == null ||
        state.isEmpty ||
        expectedState == null ||
        expectedState.isEmpty ||
        !_constantTimeEquals(state, expectedState)) {
      return false;
    }

    try {
      final tokenData = await _traktClient.exchangeCodeForToken(
        code,
        codeVerifier: verifier,
      );
      await _persistTokens(tokenData);
      _traktClient.updateAccessToken(tokenData['access_token'] as String);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Verifica se o usuário está autenticado no Trakt.
  Future<bool> isAuthenticated() async {
    await _migrateLegacyPrefsIfNeeded();
    final accessToken = await _secureStorage.read(_keyAccessToken);
    final expiresAtStr = await _secureStorage.read(_keyExpiresAt);
    final expiresAt = expiresAtStr != null ? int.tryParse(expiresAtStr) : null;

    if (accessToken == null || accessToken.isEmpty) return false;

    if (expiresAt != null) {
      final expiryDate = DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000);
      if (DateTime.now().isAfter(expiryDate)) {
        return _tryRefreshToken();
      }
    }

    _traktClient.updateAccessToken(accessToken);
    return true;
  }

  /// Restaura o access token persistido no client.
  Future<String?> restoreSession() async {
    await _migrateLegacyPrefsIfNeeded();
    final accessToken = await _secureStorage.read(_keyAccessToken);

    if (accessToken != null && accessToken.isNotEmpty) {
      final expiresAtStr = await _secureStorage.read(_keyExpiresAt);
      final expiresAt = expiresAtStr != null ? int.tryParse(expiresAtStr) : null;
      if (expiresAt != null) {
        final expiryDate = DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000);
        if (DateTime.now()
            .isAfter(expiryDate.subtract(const Duration(days: 7)))) {
          await _tryRefreshToken();
          return _secureStorage.read(_keyAccessToken);
        }
      }
      _traktClient.updateAccessToken(accessToken);
      return accessToken;
    }
    return null;
  }

  /// Realiza logout: revoga token e limpa persistência segura.
  Future<void> logout() async {
    final accessToken = await _secureStorage.read(_keyAccessToken);

    if (accessToken != null && accessToken.isNotEmpty) {
      try {
        await _traktClient.revokeToken(accessToken);
      } catch (_) {}
    }

    await _clearTokens();
    _traktClient.updateAccessToken('');
  }

  Future<bool> _tryRefreshToken() async {
    final refreshToken = await _secureStorage.read(_keyRefreshToken);
    if (refreshToken == null || refreshToken.isEmpty) return false;

    try {
      final tokenData = await _traktClient.refreshAccessToken(refreshToken);
      await _persistTokens(tokenData);
      _traktClient.updateAccessToken(tokenData['access_token'] as String);
      return true;
    } catch (_) {
      await _clearTokens();
      return false;
    }
  }

  Future<void> _persistTokens(Map<String, dynamic> tokenData) async {
    await _secureStorage.write(
      _keyAccessToken,
      tokenData['access_token'] as String,
    );
    await _secureStorage.write(
      _keyRefreshToken,
      tokenData['refresh_token'] as String,
    );
    final createdAt = tokenData['created_at'] as int;
    final expiresIn = tokenData['expires_in'] as int;
    await _secureStorage.write(_keyExpiresAt, (createdAt + expiresIn).toString());
  }

  Future<void> _clearTokens() async {
    await _secureStorage.delete(_keyAccessToken);
    await _secureStorage.delete(_keyRefreshToken);
    await _secureStorage.delete(_keyExpiresAt);
    await _secureStorage.delete(_keyOauthState);
    await _secureStorage.delete(_keyPkceVerifier);
  }
}
