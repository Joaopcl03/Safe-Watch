import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Provider global do armazenamento criptografado (Keystore / Keychain).
final secureStorageServiceProvider = Provider<SecureStorageService>(
  (ref) => SecureStorageService.instance,
);

/// Wrapper sobre [FlutterSecureStorage] para segredos, tokens OAuth, API keys e
/// hash de PIN da Área Privada.
///
/// Em testes sem canal nativo (`MissingPluginException`), usa fallback em
/// memória (nunca grava segredos em texto puro em [SharedPreferences]).
class SecureStorageService {
  SecureStorageService({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            ),
        _inMemoryOnly = false;

  SecureStorageService.inMemory([Map<String, String>? initial])
      : _storage = null,
        _inMemoryOnly = true {
    if (initial != null) _memoryFallback.addAll(initial);
  }

  static final SecureStorageService instance = SecureStorageService();

  final FlutterSecureStorage? _storage;
  final bool _inMemoryOnly;
  final Map<String, String> _memoryFallback = <String, String>{};
  bool _pluginUnavailable = false;

  Future<String?> read(String key) async {
    if (_inMemoryOnly || _pluginUnavailable) {
      return _memoryFallback[key];
    }
    try {
      return await _storage!.read(key: key);
    } on MissingPluginException {
      _pluginUnavailable = true;
      return _memoryFallback[key];
    }
  }

  Future<void> write(String key, String value) async {
    if (_inMemoryOnly || _pluginUnavailable) {
      _memoryFallback[key] = value;
      return;
    }
    try {
      await _storage!.write(key: key, value: value);
    } on MissingPluginException {
      _pluginUnavailable = true;
      _memoryFallback[key] = value;
    }
  }

  Future<void> delete(String key) async {
    if (_inMemoryOnly || _pluginUnavailable) {
      _memoryFallback.remove(key);
      return;
    }
    try {
      await _storage!.delete(key: key);
    } on MissingPluginException {
      _pluginUnavailable = true;
      _memoryFallback.remove(key);
    }
  }

  /// Migra um valor legado armazenado em texto puro no [SharedPreferences]
  /// para o armazenamento seguro e remove a chave antiga imediatamente.
  Future<String?> migrateFromSharedPreferences(
    SharedPreferences prefs,
    String legacyKey,
    String secureKey,
  ) async {
    final legacyValue = prefs.getString(legacyKey);
    if (legacyValue != null) {
      final trimmed = legacyValue.trim();
      if (trimmed.isNotEmpty) {
        await write(secureKey, trimmed);
      }
      await prefs.remove(legacyKey);
      return trimmed.isNotEmpty ? trimmed : null;
    }
    return read(secureKey);
  }
}
