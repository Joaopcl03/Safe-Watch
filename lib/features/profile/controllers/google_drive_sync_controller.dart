import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safe_watch/core/services/google_drive_sync_service.dart';
import 'package:safe_watch/features/profile/controllers/custom_lists_controller.dart';
import 'package:safe_watch/features/profile/controllers/user_profile_controller.dart';
import 'package:safe_watch/features/profile/models/user_profile_model.dart';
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
    );
  }
}

final googleDriveSyncControllerProvider =
    NotifierProvider<GoogleDriveSyncController, GoogleDriveSyncState>(
  GoogleDriveSyncController.new,
);

/// Controla login Google, upload/download em `appDataFolder`, modo visitante,
/// auto-sync bidirecional e logout completo com limpeza local.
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

      if (cloudDt != null &&
          (lastDt == null || cloudDt.difference(lastDt).inSeconds > 5) &&
          (lastLocalDt == null ||
              cloudDt.difference(lastLocalDt).inSeconds > 5)) {
        await restoreFromDrive();
      } else if (hasPendingLocal || backup == null) {
        await uploadNow();
      }
    } catch (_) {
      // Sem sessão anterior ou Play Services indisponível — segue em modo local.
    }
  }

  /// Fluxo principal da tela de Login:
  /// - Faz login com Google
  /// - Se já existe backup nessa conta Drive, restaura automaticamente
  /// - Se é um usuário novo, limpa dados locais, cria perfil com nome/foto Google e envia backup inicial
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
        clearError: true,
      );

      if (backup != null) {
        await restoreFromDrive();
      } else {
        await ref.read(watchedListControllerProvider.notifier).clearAllLocalData();
        final newProfile = UserProfileModel(
          displayName: (account.displayName?.trim().isNotEmpty ?? false)
              ? account.displayName!.trim()
              : account.email.split('@').first,
          avatarUrl: account.photoUrl ?? '',
          country: 'Brasil',
        );
        await ref
            .read(watchedListRepositoryProvider)
            .saveUserProfile(newProfile);
        await ref.read(customListsControllerProvider.notifier).reload();
        await ref.read(userProfileControllerProvider.notifier).reload();
        await uploadNow();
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
        clearError: true,
      );
      if (backup == null) {
        await uploadNow();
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

  /// Envia os dados locais atuais para `appDataFolder/safewatch_backup.json`.
  Future<bool> uploadNow() async {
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
      _cachedFileId ??= (await _service.findBackupFile(token))?.fileId;
      final json =
          await ref.read(watchedListRepositoryProvider).exportBackupJson();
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

  /// Baixa o backup do Google Drive e substitui os dados locais do aparelho.
  Future<bool> restoreFromDrive() async {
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
      await ref
          .read(watchedListControllerProvider.notifier)
          .importBackupJson(json);
      await ref.read(customListsControllerProvider.notifier).reload();
      await ref.read(userProfileControllerProvider.notifier).reload();
      await ref.read(readingLibraryControllerProvider.notifier).reload();
      await ref.read(customMangaSourcesProvider.notifier).reload();

      final nowUtc = backup.modifiedTime?.toUtc() ?? DateTime.now().toUtc();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kPrefsLastDriveSync, nowUtc.toIso8601String());
      state = state.copyWith(
        isSyncing: false,
        lastSyncedAt: nowUtc.toLocal(),
        cloudBackupExists: true,
        cloudBackupModifiedAt: nowUtc.toLocal(),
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
      if (state.isSignedIn && !state.isSyncing) {
        await uploadNow();
      }
    });
  }

  /// Faz logout completo: tenta enviar alterações pendentes ao Drive,
  /// desconecta a conta Google e limpa os dados locais do aparelho para
  /// não misturar contas.
  Future<void> signOutAndClearLocal() async {
    _autoSyncTimer?.cancel();
    if (state.isSignedIn) {
      try {
        await uploadNow();
      } catch (_) {
        // Segue o logout mesmo offline.
      }
    }
    _cachedFileId = null;
    try {
      await _service.signOut();
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kPrefsAuthModeKey);
    await ref.read(watchedListControllerProvider.notifier).clearAllLocalData();
    await ref.read(customListsControllerProvider.notifier).reload();
    await ref.read(userProfileControllerProvider.notifier).reload();
    await ref.read(readingLibraryControllerProvider.notifier).reload();
    await ref.read(customMangaSourcesProvider.notifier).reload();
    state = const GoogleDriveSyncState();
  }

  Future<void> signOut() => signOutAndClearLocal();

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
