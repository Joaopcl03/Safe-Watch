import 'dart:convert';

import 'package:safe_watch/core/services/backup_merger.dart';
import 'package:safe_watch/features/profile/models/custom_list_model.dart';
import 'package:safe_watch/features/profile/models/user_profile_model.dart';
import 'package:safe_watch/features/reading/models/custom_manga_source_config.dart';
import 'package:safe_watch/features/reading/models/reading_item_model.dart';
import 'package:safe_watch/features/reading/repositories/reading_library_repository.dart'
    show
        kPrefsReadingAllowEroticaKey,
        kPrefsReadingAutoTranslateKey,
        kPrefsReadingCustomSourcesKey,
        kPrefsReadingDataSaverKey,
        kPrefsReadingLangKey,
        kPrefsReadingLibraryKey;
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';
import 'package:safe_watch/features/watched_list/repositories/watched_list_repository_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ============================================================================
// Safe Watch — Watched List Repository (SharedPreferences, multiusuário)
// ============================================================================
// Estratégia offline-first segura:
//   - Shadow backup (`*_bak`) gravado antes de cada sobrescrita válida
//   - Parse resiliente por item (1 item inválido não zera a biblioteca)
//   - Cópia de diagnóstico (`*_corrupted`) se o JSON principal corromper
//   - Validação estrita em importBackupJson antes de alterar qualquer dado
//   - Merge inteligente disponível via importMergedBackupJson
// ============================================================================

const String kPrefsLibraryItemsKey = 'sw_library_items_v1';
const String kPrefsCustomListsKey = 'sw_custom_lists_v1';
const String kPrefsUserProfileKey = 'sw_user_profile_v1';
const String kPrefsLastDriveSyncKey = 'sw_drive_last_sync_iso';
const String kPrefsLastLocalModKey = 'sw_drive_last_local_mod_iso';

UserProfileModel _defaultProfile() => const UserProfileModel(
      displayName: 'Visitante',
      birthYear: 2000,
      gender: '',
      country: 'Brasil',
    );

class WatchedListRepository implements WatchedListRepositoryInterface {
  WatchedListRepository({SharedPreferences? prefs}) : _prefsOverride = prefs;

  final SharedPreferences? _prefsOverride;
  SharedPreferences? _prefs;
  List<WatchedItemModel>? _itemsCache;
  List<CustomListModel>? _listsCache;
  UserProfileModel? _profileCache;
  bool _initialized = false;

  /// Indica se foi detectada corrupção irrecuperável ao ler o armazenamento local.
  bool hadStorageCorruption = false;

  Future<SharedPreferences> _getPrefs() async {
    if (_prefsOverride != null) return _prefsOverride;
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    final prefs = await _getPrefs();

    _itemsCache = await _decodeListWithRecovery<WatchedItemModel>(
      prefs,
      kPrefsLibraryItemsKey,
      WatchedItemModel.fromJson,
    );
    _listsCache = await _decodeListWithRecovery<CustomListModel>(
      prefs,
      kPrefsCustomListsKey,
      CustomListModel.fromJson,
    );
    _profileCache = await _decodeProfileWithRecovery(prefs);
    _initialized = true;
  }

  Future<List<T>> _decodeListWithRecovery<T>(
    SharedPreferences prefs,
    String key,
    T Function(Map<String, dynamic>) fromJson,
  ) async {
    final raw = prefs.getString(key);
    final backupKey = '${key}_bak';
    final corruptedKey = '${key}_corrupted';

    if (raw != null && raw.isNotEmpty) {
      final parsed = _tryDecodeListSafe(raw, fromJson);
      if (parsed != null) return parsed;

      // JSON raiz corrompido: preserva bruto para diagnóstico e tenta backup.
      await prefs.setString(corruptedKey, raw);
      final bakRaw = prefs.getString(backupKey);
      if (bakRaw != null && bakRaw.isNotEmpty) {
        final bakParsed = _tryDecodeListSafe(bakRaw, fromJson);
        if (bakParsed != null) return bakParsed;
      }
      hadStorageCorruption = true;
      return [];
    }

    // Se a chave principal sumiu mas existe shadow backup, recupera dele.
    final bakRaw = prefs.getString(backupKey);
    if (bakRaw != null && bakRaw.isNotEmpty) {
      final bakParsed = _tryDecodeListSafe(bakRaw, fromJson);
      if (bakParsed != null) return bakParsed;
    }

    return [];
  }

  List<T>? _tryDecodeListSafe<T>(
    String raw,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) return null;
      final out = <T>[];
      for (final entry in decoded) {
        if (entry is! Map<String, dynamic>) continue;
        try {
          out.add(fromJson(entry));
        } catch (_) {
          // Ignora apenas o item corrompido, preservando o restante.
        }
      }
      return out;
    } catch (_) {
      return null;
    }
  }

  Future<UserProfileModel> _decodeProfileWithRecovery(
    SharedPreferences prefs,
  ) async {
    final raw = prefs.getString(kPrefsUserProfileKey);
    const backupKey = '${kPrefsUserProfileKey}_bak';
    const corruptedKey = '${kPrefsUserProfileKey}_corrupted';

    if (raw != null && raw.isNotEmpty) {
      final parsed = _tryDecodeProfile(raw);
      if (parsed != null) return parsed;
      await prefs.setString(corruptedKey, raw);
      final bakRaw = prefs.getString(backupKey);
      if (bakRaw != null && bakRaw.isNotEmpty) {
        final bakParsed = _tryDecodeProfile(bakRaw);
        if (bakParsed != null) return bakParsed;
      }
      hadStorageCorruption = true;
      return _defaultProfile();
    }

    final bakRaw = prefs.getString(backupKey);
    if (bakRaw != null && bakRaw.isNotEmpty) {
      final bakParsed = _tryDecodeProfile(bakRaw);
      if (bakParsed != null) return bakParsed;
    }
    return _defaultProfile();
  }

  UserProfileModel? _tryDecodeProfile(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return UserProfileModel.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeWithShadowBackup(
    SharedPreferences prefs,
    String key,
    String newValue,
  ) async {
    final prev = prefs.getString(key);
    if (prev != null && prev.isNotEmpty) {
      // Só atualiza o shadow backup se o valor anterior for JSON válido.
      try {
        jsonDecode(prev);
        await prefs.setString('${key}_bak', prev);
      } catch (_) {}
    }
    await prefs.setString(key, newValue);
  }

  Future<void> _persistItems(SharedPreferences prefs) async {
    final items = _itemsCache ?? const [];
    await _writeWithShadowBackup(
      prefs,
      kPrefsLibraryItemsKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _persistLists(SharedPreferences prefs) async {
    final lists = _listsCache ?? const [];
    await _writeWithShadowBackup(
      prefs,
      kPrefsCustomListsKey,
      jsonEncode(lists.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _persistProfile(SharedPreferences prefs) async {
    final profile = _profileCache ?? _defaultProfile();
    await _writeWithShadowBackup(
      prefs,
      kPrefsUserProfileKey,
      jsonEncode(profile.toJson()),
    );
  }

  Future<void> _persistAll(SharedPreferences prefs) async {
    await Future.wait([
      _persistItems(prefs),
      _persistLists(prefs),
      _persistProfile(prefs),
    ]);
  }

  // ── Leitura ───────────────────────────────────────────────────────────────

  @override
  Future<List<WatchedItemModel>> getWatchedItems() async {
    await _ensureInitialized();
    return List.unmodifiable(_itemsCache ?? const []);
  }

  @override
  Future<List<WatchedItemModel>> getItemsByStatus(WatchedStatus status) async {
    await _ensureInitialized();
    return (_itemsCache ?? const [])
        .where((item) => item.status == status)
        .toList();
  }

  @override
  Future<bool> isMediaInList(int mediaId) async {
    await _ensureInitialized();
    return (_itemsCache ?? const []).any((item) => item.mediaId == mediaId);
  }

  // ── Escrita ───────────────────────────────────────────────────────────────

  @override
  Future<void> addWatchedItem(WatchedItemModel item) async {
    await _ensureInitialized();
    final items = _itemsCache!;
    final existingIndex = items.indexWhere(
      (existing) =>
          existing.id == item.id ||
          (existing.mediaId == item.mediaId &&
              existing.mediaType == item.mediaType),
    );
    if (existingIndex != -1) {
      items[existingIndex] = item;
    } else {
      items.insert(0, item);
    }
    await _persistItems(await _getPrefs());
  }

  @override
  Future<void> removeWatchedItem(String id) async {
    await _ensureInitialized();
    _itemsCache!.removeWhere((i) => i.id == id);
    await _persistItems(await _getPrefs());
  }

  @override
  Future<void> updateWatchedItem(WatchedItemModel item) async {
    await _ensureInitialized();
    final items = _itemsCache!;
    final index = items.indexWhere((existing) => existing.id == item.id);
    if (index == -1) {
      items.insert(0, item);
    } else {
      items[index] = item;
    }
    await _persistItems(await _getPrefs());
  }

  @override
  Future<void> saveAllItems(List<WatchedItemModel> items) async {
    await _ensureInitialized();
    _itemsCache = List<WatchedItemModel>.from(items);
    await _persistItems(await _getPrefs());
  }

  // ── Listas personalizadas ─────────────────────────────────────────────────

  @override
  Future<List<CustomListModel>> getCustomLists() async {
    await _ensureInitialized();
    return List.unmodifiable(_listsCache ?? const []);
  }

  @override
  Future<void> saveCustomLists(List<CustomListModel> lists) async {
    await _ensureInitialized();
    _listsCache = List<CustomListModel>.from(lists);
    await _persistLists(await _getPrefs());
  }

  // ── Perfil ────────────────────────────────────────────────────────────────

  @override
  Future<UserProfileModel> getUserProfile() async {
    await _ensureInitialized();
    return _profileCache ?? _defaultProfile();
  }

  @override
  Future<void> saveUserProfile(UserProfileModel profile) async {
    await _ensureInitialized();
    _profileCache = profile;
    await _persistProfile(await _getPrefs());
  }

  // ── Backup & Limpeza ──────────────────────────────────────────────────────

  @override
  Future<void> clearAllLocalData() async {
    final prefs = await _getPrefs();
    for (final key in const [
      kPrefsLibraryItemsKey,
      kPrefsCustomListsKey,
      kPrefsUserProfileKey,
      kPrefsLastDriveSyncKey,
      kPrefsLastLocalModKey,
      kPrefsReadingLibraryKey,
      kPrefsReadingCustomSourcesKey,
    ]) {
      await prefs.remove(key);
      await prefs.remove('${key}_bak');
      await prefs.remove('${key}_corrupted');
    }
    _itemsCache = [];
    _listsCache = [];
    _profileCache = _defaultProfile();
    hadStorageCorruption = false;
    _initialized = true;
  }

  @override
  Future<String> exportBackupJson() async {
    await _ensureInitialized();
    final prefs = await _getPrefs();
    final rawReading = prefs.getString(kPrefsReadingLibraryKey);
    List<dynamic> readingList = const [];
    if (rawReading != null && rawReading.isNotEmpty) {
      final parsed = _tryDecodeListSafe<Map<String, dynamic>>(
        rawReading,
        (m) => m,
      );
      if (parsed != null) readingList = parsed;
    }
    final rawCustomSources = prefs.getString(kPrefsReadingCustomSourcesKey);
    List<dynamic> customSourcesList = const [];
    if (rawCustomSources != null && rawCustomSources.isNotEmpty) {
      final parsed = _tryDecodeListSafe<Map<String, dynamic>>(
        rawCustomSources,
        (m) => m,
      );
      if (parsed != null) customSourcesList = parsed;
    }

    final readingSettings = <String, dynamic>{
      'dataSaver': prefs.getBool(kPrefsReadingDataSaverKey) ?? false,
      'allowErotica': prefs.getBool(kPrefsReadingAllowEroticaKey) ?? false,
      'preferredLanguage': prefs.getString(kPrefsReadingLangKey) ?? 'both',
      'autoTranslateSynopsis':
          prefs.getBool(kPrefsReadingAutoTranslateKey) ?? false,
    };

    return jsonEncode({
      'version': 3,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'profile': (_profileCache ?? _defaultProfile()).toJson(),
      'customLists': (_listsCache ?? const []).map((e) => e.toJson()).toList(),
      'items': (_itemsCache ?? const []).map((e) => e.toJson()).toList(),
      'readingLibrary': readingList,
      'customReadingSources': customSourcesList,
      'readingSettings': readingSettings,
    });
  }

  @override
  Future<void> importBackupJson(String jsonString) async {
    final decoded = jsonDecode(jsonString);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Backup inválido: o arquivo JSON precisa conter um objeto raiz.',
      );
    }

    const validKeys = {
      'items',
      'customLists',
      'profile',
      'readingLibrary',
      'customReadingSources',
    };
    if (!decoded.keys.any(validKeys.contains)) {
      throw const FormatException(
        'Backup inválido: nenhuma seção reconhecida encontrada.',
      );
    }

    // Faz parse de tudo em variáveis temporárias antes de tocar no storage.
    final parsedItems = <WatchedItemModel>[];
    if (decoded['items'] != null) {
      if (decoded['items'] is! List<dynamic>) {
        throw const FormatException('Backup inválido: "items" deve ser lista.');
      }
      for (final entry in decoded['items'] as List<dynamic>) {
        if (entry is! Map<String, dynamic>) continue;
        try {
          parsedItems.add(WatchedItemModel.fromJson(entry));
        } catch (_) {}
      }
    }

    final parsedLists = <CustomListModel>[];
    if (decoded['customLists'] != null) {
      if (decoded['customLists'] is! List<dynamic>) {
        throw const FormatException(
          'Backup inválido: "customLists" deve ser lista.',
        );
      }
      for (final entry in decoded['customLists'] as List<dynamic>) {
        if (entry is! Map<String, dynamic>) continue;
        try {
          parsedLists.add(CustomListModel.fromJson(entry));
        } catch (_) {}
      }
    }

    UserProfileModel parsedProfile = _defaultProfile();
    if (decoded['profile'] is Map<String, dynamic>) {
      try {
        parsedProfile = UserProfileModel.fromJson(
          decoded['profile'] as Map<String, dynamic>,
        );
      } catch (_) {}
    }

    List<ReadingItemModel>? parsedReading;
    if (decoded['readingLibrary'] is List<dynamic>) {
      parsedReading = <ReadingItemModel>[];
      for (final entry in decoded['readingLibrary'] as List<dynamic>) {
        if (entry is! Map<String, dynamic>) continue;
        try {
          final item = ReadingItemModel.fromJson(entry);
          if (item.id.isNotEmpty) parsedReading.add(item);
        } catch (_) {}
      }
    }

    List<CustomMangaSourceConfig>? parsedSources;
    if (decoded['customReadingSources'] is List<dynamic>) {
      parsedSources = <CustomMangaSourceConfig>[];
      for (final entry in decoded['customReadingSources'] as List<dynamic>) {
        if (entry is! Map<String, dynamic>) continue;
        try {
          final src = CustomMangaSourceConfig.fromJson(entry);
          if (src.id.isNotEmpty && src.normalizedBaseUrl.isNotEmpty) {
            parsedSources.add(src);
          }
        } catch (_) {}
      }
    }

    final prefs = await _getPrefs();

    // Commit com shadow backup.
    _itemsCache = parsedItems;
    _listsCache = parsedLists;
    _profileCache = parsedProfile;
    await _persistAll(prefs);

    if (parsedReading != null) {
      await _writeWithShadowBackup(
        prefs,
        kPrefsReadingLibraryKey,
        jsonEncode(parsedReading.map((e) => e.toJson()).toList()),
      );
    }
    if (parsedSources != null) {
      await _writeWithShadowBackup(
        prefs,
        kPrefsReadingCustomSourcesKey,
        jsonEncode(parsedSources.map((e) => e.toJson()).toList()),
      );
    }

    if (decoded['readingSettings'] is Map<String, dynamic>) {
      final rs = decoded['readingSettings'] as Map<String, dynamic>;
      if (rs['dataSaver'] is bool) {
        await prefs.setBool(kPrefsReadingDataSaverKey, rs['dataSaver'] as bool);
      }
      if (rs['allowErotica'] is bool) {
        await prefs.setBool(
          kPrefsReadingAllowEroticaKey,
          rs['allowErotica'] as bool,
        );
      }
      if (rs['preferredLanguage'] is String) {
        final lang = rs['preferredLanguage'] as String;
        if (const {'both', 'pt-br', 'en'}.contains(lang)) {
          await prefs.setString(kPrefsReadingLangKey, lang);
        }
      }
      if (rs['autoTranslateSynopsis'] is bool) {
        await prefs.setBool(
          kPrefsReadingAutoTranslateKey,
          rs['autoTranslateSynopsis'] as bool,
        );
      }
    }

    hadStorageCorruption = false;
    _initialized = true;
  }

  @override
  Future<void> importMergedBackupJson(String jsonString) async {
    final localJson = await exportBackupJson();
    final mergedJson = mergeBackupJsonStrings(localJson, jsonString);
    await importBackupJson(mergedJson);
  }
}
