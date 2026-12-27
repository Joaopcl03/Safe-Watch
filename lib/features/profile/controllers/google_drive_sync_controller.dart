import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safe_watch/core/services/google_drive_sync_service.dart';
import 'package:safe_watch/features/profile/controllers/custom_lists_controller.dart';
import 'package:safe_watch/features/profile/controllers/user_profile_controller.dart';
import 'package:safe_watch/features/reading/controllers/reading_library_controller.dart';
import 'package:safe_watch/features/watched_list/controllers/watched_list_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kPrefsAuthModeKey = 'sw_auth_mode_v1';
const String _kPrefsLastDriveSync = 'sw_drive_last_sync_iso';
const String _kPrefsLastLocalModified = 'sw_drive_last_local_mod_iso';

final googleDriveSyncServiceProvider = Provider<GoogleDriveSyncService>(
  (ref) => GoogleDriveSyncService(),
);

class GoogleDriveSyncState {
  const GoogleDriveSyncState({
    this.isSignedIn = false,
    this.email,
    this.displayName,
    this.photoUrl,
    this.isSyncing = false,
    this.lastSyncedAt,
    this.errorMessage,
    this.cloudBackupExists = false,
    this.cloudBackupModifiedAt,
    this.autoSyncPaused = false,
  });

  final bool isSignedIn;
  final String? email;
  final String? displayName;
  final String? photoUrl;
  final bool isSyncing;
  final DateTime? lastSyncedAt;
  final String? errorMessage;
  final bool cloudBackupExists;
  final DateTime? cloudBackupModifiedAt;

  /// Quando `true`, o auto-sync fica pausado (ex.: após limpar dados locais)
  /// para evitar sobrescrever acidentalmente o backup completo no Google Drive.
  final bool autoSyncPaused;

  GoogleDriveSyncState copyWith({
    bool? isSignedIn,
    String? email,
    bool clearAccount = false,
    String? displayName,
    String? photoUrl,
    bool? isSyncing,
    DateTime? lastSyncedAt,
    String? errorMessage,
    bool clearError = false,
    bool? cloudBackupExists,
    DateTime? cloudBackupModifiedAt,
    bool? autoSyncPaused,
  }) {
    return GoogleDriveSyncState(
      isSignedIn: isSignedIn ?? this.isSignedIn,
      email: clearAccount ? null : (email ?? this.email),
      displayName: clearAccount ? null : (displayName ?? this.displayName),
      photoUrl: clearAccount ? null : (photoUrl ?? this.photoUrl),
      isSyncing: isSyncing ?? this.isSyncing,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      cloudBackupExists: cloudBackupExists ?? this.cloudBackupExists,
      cloudBackupModifiedAt:
          cloudBackupModifiedAt ?? this.cloudBackupModifiedAt,
      autoSyncPaused: autoSyncPaused ?? this.autoSyncPaused,
    );
  }
}

final googleDriveSyncControllerProvider =
    NotifierProvider<GoogleDriveSyncController, GoogleDriveSyncState>(
  GoogleDriveSyncController.new,
);

/// Controla login Google, upload/download em `appDataFolder`, merge seguro
/// entre dispositivos, proteção contra sobrescrita vazia e logout seguro.
class GoogleDriveSyncController extends Notifier<GoogleDriveSyncState> {
  Timer? _autoSyncTimer;
  String? _cachedFileId;
  Future<void>? _restoreFuture;

  @override
  GoogleDriveSyncState build() {
    ref.onDispose(() => _autoSyncTimer?.cancel());
    _restoreFuture = _restoreSession();
    return const GoogleDriveSyncState();
  }

  GoogleDriveSyncService get _service =>
      ref.read(googleDriveSyncServiceProvider);

  static bool _isEmptyBackupJson(String jsonStr) {
    try {
      final decoded = jsonDecode(jsonStr);
      if (decoded is! Map<String, dynamic>) return true;
      final items = decoded['items'];
      final lists = decoded['customLists'];
      final reading = decoded['readingLibrary'];
      final hasItems = items is List && items.isNotEmpty;
      final hasLists = lists is List && lists.isNotEmpty;
      final hasReading = reading is List && reading.isNotEmpty;
      return !hasItems && !hasLists && !hasReading;
    } catch (_) {
      return true;
    }
  }

  Future<bool> _hasAnyLocalData() async {
    final json =
        await ref.read(watchedListRepositoryProvider).exportBackupJson();
    return !_isEmptyBackupJson(json);
  }

  Future<void> _reloadAllControllers() async {
    await ref.read(customListsControllerProvider.notifier).reload();
    await ref.read(userProfileControllerProvider.notifier).reload();
    await ref.read(readingLibraryControllerProvider.notifier).reload();
    await ref.read(customMangaSourcesProvider.notifier).reload();
    await ref.read(readingSettingsProvider.notifier).reload();
  }

  Future<void> _restoreSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastIso = prefs.getString(_kPrefsLastDriveSync);
      final lastLocalIso = prefs.getString(_kPrefsLastLocalModified);
      final lastDt =
          lastIso != null ? DateTime.tryParse(lastIso)?.toUtc() : null;
      final lastLocalDt = lastLocalIso != null
          ? DateTime.tryParse(lastLocalIso)?.toUtc()
          : null;

      final account = await _service.signInSilently();
      if (account == null) {
        if (lastDt != null) {
          state = state.copyWith(lastSyncedAt: lastDt.toLocal());
        }
        return;
      }

      state = state.copyWith(
        isSignedIn: true,
        email: account.email,
        displayName: account.displayName,
        photoUrl: account.photoUrl,
        lastSyncedAt: lastDt?.toLocal(),
        clearError: true,
      );

      final auth = await account.authentication;
      final token = auth.accessToken;
      if (token == null || token.isEmpty) return;

      final backup = await _service.findBackupFile(token);
      _cachedFileId = backup?.fileId;
      final cloudDt = backup?.modifiedTime?.toUtc();

      state = state.copyWith(
        cloudBackupExists: backup != null,
        cloudBackupModifiedAt: cloudDt?.toLocal(),
      );

      final hasPendingLocal = lastLocalDt != null &&
          (lastDt == null || lastLocalDt.isAfter(lastDt));
      final cloudChanged = cloudDt != null &&
          (lastDt == null || cloudDt.difference(lastDt).inSeconds > 5);

      if (cloudChanged && hasPendingLocal) {
        // Alterações em ambos os lados: faz merge seguro e reenvia resultado.
        final mergedOk = await restoreFromDrive(mergeWithLocal: true);
        if (mergedOk) {
          await uploadNow(allowEmptyOverwrite: true);
        }
      } else if (cloudChanged) {
        final hasLocal = await _hasAnyLocalData();
        await restoreFromDrive(mergeWithLocal: hasLocal);
      } else if (hasPendingLocal || backup == null) {
        await uploadNow(allowEmptyOverwrite: backup == null);
      }
    } catch (_) {
      // Sem sessão anterior ou Play Services indisponível — segue em modo local.
    }
  }

  /// Fluxo principal da tela de Login:
  /// - Faz login com Google
  /// - Se já existe backup nessa conta Drive, mescla com dados locais (ou restaura se local estiver vazio)
  /// - Se é um usuário novo, preserva dados locais existentes, atualiza perfil se padrão e envia backup inicial
  Future<bool> signInFromLoginScreen() async {
    state = state.copyWith(isSyncing: true, clearError: true);
    try {
      final account = await _service.signIn();
      if (account == null) {
        state = state.copyWith(isSyncing: false);
        return false;
      }
      final auth = await account.authentication;
      final token = auth.accessToken;
      if (token == null || token.isEmpty) {
        state = state.copyWith(
          isSyncing: false,
          errorMessage: 'Não foi possível obter token de acesso do Google Drive.',
        );
        return false;
      }

      final backup = await _service.findBackupFile(token);
      _cachedFileId = backup?.fileId;
      state = state.copyWith(
        isSignedIn: true,
        email: account.email,
        displayName: account.displayName,
        photoUrl: account.photoUrl,
        cloudBackupExists: backup != null,
        cloudBackupModifiedAt: backup?.modifiedTime?.toLocal(),
        autoSyncPaused: false,
        clearError: true,
      );

      final hasLocal = await _hasAnyLocalData();
      if (backup != null) {
        final ok = await restoreFromDrive(mergeWithLocal: hasLocal);
        if (ok && hasLocal) {
          await uploadNow(allowEmptyOverwrite: true);
        }
      } else {
        // Nunca apaga dados locais criados em modo visitante ao conectar uma conta nova.
        final repo = ref.read(watchedListRepositoryProvider);
        final currentProfile = await repo.getUserProfile();
        final isDefaultProfile = currentProfile.displayName.trim().isEmpty ||
            currentProfile.displayName == 'Visitante';
        if (isDefaultProfile) {
          final newProfile = currentProfile.copyWith(
            displayName: (account.displayName?.trim().isNotEmpty ?? false)
                ? account.displayName!.trim()
                : account.email.split('@').first,
            avatarUrl: currentProfile.avatarUrl.isNotEmpty
                ? currentProfile.avatarUrl
                : (account.photoUrl ?? ''),
            country: currentProfile.country.isNotEmpty
                ? currentProfile.country
                : 'Brasil',
          );
          await repo.saveUserProfile(newProfile);
        }
        await _reloadAllControllers();
        await uploadNow(allowEmptyOverwrite: true);
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(kPrefsAuthModeKey, 'google');
      state = state.copyWith(isSyncing: false, clearError: true);
      return true;
    } catch (e) {
      state = state.copyWith(
        isSyncing: false,
        errorMessage: _friendlyError(e),
      );
      return false;
    }
  }

  /// Entra sem conta Google (modo visitante/offline local).
  Future<void> continueAsGuest() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kPrefsAuthModeKey, 'guest');
  }

  /// Faz login a partir da tela de Configurações e verifica se há backup no Drive.
  Future<bool?> signInAndCheckBackup() async {
    state = state.copyWith(isSyncing: true, clearError: true);
    try {
      final account = await _service.signIn();
      if (account == null) {
        state = state.copyWith(isSyncing: false);
        return null;
      }
      final auth = await account.authentication;
      final token = auth.accessToken;
      if (token == null || token.isEmpty) {
        state = state.copyWith(
          isSyncing: false,
          errorMessage: 'Não foi possível obter token de acesso do Google Drive.',
        );
        return null;
      }
      final backup = await _service.findBackupFile(token);
      _cachedFileId = backup?.fileId;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(kPrefsAuthModeKey, 'google');
      state = state.copyWith(
        isSignedIn: true,
        email: account.email,
        displayName: account.displayName,
        photoUrl: account.photoUrl,
        isSyncing: false,
        cloudBackupExists: backup != null,
        cloudBackupModifiedAt: backup?.modifiedTime?.toLocal(),
        autoSyncPaused: false,
        clearError: true,
      );
      if (backup == null) {
        await uploadNow(allowEmptyOverwrite: true);
        return false;
      }
      return true;
    } catch (e) {
      state = state.copyWith(
        isSyncing: false,
        errorMessage: _friendlyError(e),
      );
      return null;
    }
  }

  /// Deve ser chamado após "Limpar dados locais" para pausar o auto-sync e
  /// impedir que um novo item sobrescreva o backup completo na nuvem.
  Future<void> onLocalDataCleared() async {
    _autoSyncTimer?.cancel();
    if (state.isSignedIn) {
      state = state.copyWith(autoSyncPaused: true, clearError: true);
    }
  }

  /// Envia os dados locais atuais para `appDataFolder/safewatch_backup.json`.
  ///
  /// Recusa sobrescrever um backup existente na nuvem com uma biblioteca local
  /// vazia, a menos que [allowEmptyOverwrite] seja `true`.
  Future<bool> uploadNow({bool allowEmptyOverwrite = false}) async {
    state = state.copyWith(isSyncing: true, clearError: true);
    try {
      final token = await _service.getAccessToken();
      if (token == null || token.isEmpty) {
        state = state.copyWith(
          isSyncing: false,
          errorMessage: 'Conecte uma conta Google primeiro.',
        );
        return false;
      }
      final json =
          await ref.read(watchedListRepositoryProvider).exportBackupJson();

      if (!allowEmptyOverwrite &&
          state.cloudBackupExists &&
          _isEmptyBackupJson(json)) {
        state = state.copyWith(
          isSyncing: false,
          errorMessage:
              'Envio bloqueado para proteger seu backup na nuvem: a biblioteca local está vazia.',
        );
        return false;
      }

      _cachedFileId ??= (await _service.findBackupFile(token))?.fileId;
      final meta = await _service.uploadBackup(
        token,
        json,
        existingFileId: _cachedFileId,
      );
      _cachedFileId = meta.fileId;
      final nowUtc = meta.modifiedTime?.toUtc() ?? DateTime.now().toUtc();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kPrefsLastDriveSync, nowUtc.toIso8601String());
      state = state.copyWith(
        isSyncing: false,
        lastSyncedAt: nowUtc.toLocal(),
        cloudBackupExists: true,
        cloudBackupModifiedAt: nowUtc.toLocal(),
        autoSyncPaused: false,
        clearError: true,
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        isSyncing: false,
        errorMessage: _friendlyError(e),
      );
      return false;
    }
  }

  /// Baixa o backup do Google Drive e restaura localmente.
  ///
  /// Quando [mergeWithLocal] é `true`, faz merge inteligente em vez de
  /// substituir todos os dados locais.
  Future<bool> restoreFromDrive({bool mergeWithLocal = false}) async {
    state = state.copyWith(isSyncing: true, clearError: true);
    try {
      final token = await _service.getAccessToken();
      if (token == null || token.isEmpty) {
        state = state.copyWith(
          isSyncing: false,
          errorMessage: 'Conecte uma conta Google primeiro.',
        );
        return false;
      }
      final backup = await _service.findBackupFile(token);
      if (backup == null) {
        state = state.copyWith(
          isSyncing: false,
          cloudBackupExists: false,
          errorMessage: 'Nenhum backup encontrado neste Google Drive.',
        );
        return false;
      }
      _cachedFileId = backup.fileId;
      final json = await _service.downloadBackup(token, backup.fileId);
      final watchedNotifier = ref.read(watchedListControllerProvider.notifier);
      if (mergeWithLocal) {
        await watchedNotifier.importMergedBackupJson(json);
      } else {
        await watchedNotifier.importBackupJson(json);
      }
      await _reloadAllControllers();

      final nowUtc = backup.modifiedTime?.toUtc() ?? DateTime.now().toUtc();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kPrefsLastDriveSync, nowUtc.toIso8601String());
      state = state.copyWith(
        isSyncing: false,
        lastSyncedAt: nowUtc.toLocal(),
        cloudBackupExists: true,
        cloudBackupModifiedAt: nowUtc.toLocal(),
        autoSyncPaused: false,
        clearError: true,
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        isSyncing: false,
        errorMessage: _friendlyError(e),
      );
      return false;
    }
  }

  /// Agenda sincronização silenciosa (debounce de 3s) após alterações locais.
  void scheduleAutoSync() {
    if (state.autoSyncPaused) return;

    final nowIso = DateTime.now().toUtc().toIso8601String();
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setString(_kPrefsLastLocalModified, nowIso))
        .catchError((_) => false);

    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer(const Duration(seconds: 3), () async {
      final restore = _restoreFuture;
      if (restore != null) {
        try {
          await restore;
        } catch (_) {}
      }
      if (state.isSignedIn && !state.isSyncing && !state.autoSyncPaused) {
        await uploadNow();
      }
    });
  }

  /// Volta para a tela de login sem apagar os dados locais (para visitantes).
  Future<void> returnToLoginWithoutClearing() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kPrefsAuthModeKey);
  }

  /// Faz logout seguro:
  /// - Tenta enviar alterações pendentes antes de limpar os dados locais
  /// - Se o upload falhar e [forceOffline] for `false`, retorna `false` sem
  ///   apagar dados locais nem desconectar a conta
  Future<bool> signOutAndClearLocal({bool forceOffline = false}) async {
    _autoSyncTimer?.cancel();
    if (state.isSignedIn && !state.autoSyncPaused) {
      final uploaded = await uploadNow();
      if (!uploaded && !forceOffline) {
        state = state.copyWith(
          errorMessage:
              'Não foi possível sincronizar suas alterações antes de sair. '
              'Verifique sua conexão ou confirme sair sem sincronizar.',
        );
        return false;
      }
    }
    _cachedFileId = null;
    try {
      await _service.signOut();
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kPrefsAuthModeKey);
    await ref.read(watchedListControllerProvider.notifier).clearAllLocalData();
    await _reloadAllControllers();
    state = const GoogleDriveSyncState();
    return true;
  }

  Future<bool> signOut() => signOutAndClearLocal();

  static String _friendlyError(Object e) {
    final msg = e.toString();
    if (msg.contains('IOS_GOOGLE_CLIENT_ID_MISSING')) {
      return 'Login Google no iOS ainda não configurado neste build. '
          'Adicione o secret IOS_GOOGLE_CLIENT_ID no GitHub Actions e gere um novo IPA.';
    }
    if (msg.contains('ApiException: 10') || msg.contains('DEVELOPER_ERROR')) {
      return 'OAuth Android não autorizado (erro 10). '
          'Verifique o pacote com.safewatch.safe_watch e o SHA-1 no Google Cloud Console.';
    }
    if (msg.contains('network_error') || msg.contains('SocketException')) {
      return 'Sem conexão com a internet para sincronizar.';
    }
    return 'Falha na sincronização com o Google Drive: $msg';
  }
}
