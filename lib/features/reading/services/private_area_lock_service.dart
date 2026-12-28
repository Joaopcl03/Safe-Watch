import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:safe_watch/core/services/secure_storage_service.dart';

// ============================================================================
// Safe Watch — Bloqueio Real da Área Privada (PIN com salt + Biometria)
// ============================================================================

/// Serviço de autenticação local da Área Privada.
///
/// Armazena apenas o salt aleatório e o hash SHA-256 iterado (10.000×) do PIN
/// no [SecureStorageService] (Keystore/Keychain).
class PrivateAreaLockService {
  PrivateAreaLockService({
    required SecureStorageService secureStorage,
    LocalAuthentication? localAuth,
  })  : _secureStorage = secureStorage,
        _localAuth = localAuth ?? LocalAuthentication();

  final SecureStorageService _secureStorage;
  final LocalAuthentication _localAuth;

  static const String _kPinHashKey = 'sw_private_pin_hash_v1';
  static const String _kPinSaltKey = 'sw_private_pin_salt_v1';
  static const String _kBiometricEnabledKey = 'sw_private_biometric_v1';
  static const int _kHashIterations = 10000;

  static bool isValidPinFormat(String pin) =>
      RegExp(r'^\d{4,6}$').hasMatch(pin.trim());

  static String _generateSaltHex([int byteLength = 16]) {
    final rng = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static String _hashPin(String pin, String saltHex) {
    List<int> bytes = utf8.encode('$saltHex:${pin.trim()}');
    for (var i = 0; i < _kHashIterations; i++) {
      bytes = sha256.convert(bytes).bytes;
    }
    return base64Encode(bytes);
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

  Future<bool> hasPin() async {
    final hash = await _secureStorage.read(_kPinHashKey);
    final salt = await _secureStorage.read(_kPinSaltKey);
    return (hash != null && hash.isNotEmpty) && (salt != null && salt.isNotEmpty);
  }

  Future<void> setPin(String pin) async {
    final trimmed = pin.trim();
    if (!isValidPinFormat(trimmed)) {
      throw const FormatException('O PIN deve conter de 4 a 6 dígitos numéricos.');
    }
    final salt = _generateSaltHex();
    final hash = _hashPin(trimmed, salt);
    await _secureStorage.write(_kPinSaltKey, salt);
    await _secureStorage.write(_kPinHashKey, hash);
  }

  Future<bool> verifyPin(String pin) async {
    final trimmed = pin.trim();
    if (!isValidPinFormat(trimmed)) return false;
    final storedHash = await _secureStorage.read(_kPinHashKey);
    final storedSalt = await _secureStorage.read(_kPinSaltKey);
    if (storedHash == null ||
        storedHash.isEmpty ||
        storedSalt == null ||
        storedSalt.isEmpty) {
      return false;
    }
    final candidate = _hashPin(trimmed, storedSalt);
    return _constantTimeEquals(candidate, storedHash);
  }

  Future<void> clearPin() async {
    await _secureStorage.delete(_kPinHashKey);
    await _secureStorage.delete(_kPinSaltKey);
    await _secureStorage.delete(_kBiometricEnabledKey);
  }

  Future<bool> isBiometricEnabled() async {
    final val = await _secureStorage.read(_kBiometricEnabledKey);
    return val == 'true';
  }

  Future<void> setBiometricEnabled(bool enabled) async {
    await _secureStorage.write(_kBiometricEnabledKey, enabled ? 'true' : 'false');
  }

  Future<bool> canCheckBiometrics() async {
    try {
      final supported = await _localAuth
          .isDeviceSupported()
          .timeout(const Duration(seconds: 2), onTimeout: () => false);
      if (!supported) return false;
      final canCheck = await _localAuth
          .canCheckBiometrics
          .timeout(const Duration(seconds: 2), onTimeout: () => false);
      return canCheck;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticateWithBiometrics() async {
    try {
      final available = await canCheckBiometrics();
      if (!available) return false;
      return await _localAuth.authenticate(
        localizedReason: 'Autentique para acessar a Área Privada',
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
        ),
      );
    } catch (_) {
      return false;
    }
  }
}

final privateAreaLockServiceProvider = Provider<PrivateAreaLockService>(
  (ref) => PrivateAreaLockService(
    secureStorage: ref.watch(secureStorageServiceProvider),
  ),
);

/// Estado de desbloqueio em memória (sempre inicia bloqueado ao abrir o app).
final privateAreaUnlockedProvider = StateProvider<bool>((ref) => false);
