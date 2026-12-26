import 'dart:convert';

import 'package:safe_watch/features/profile/models/custom_list_model.dart';
import 'package:safe_watch/features/profile/models/user_profile_model.dart';
import 'package:safe_watch/features/reading/repositories/reading_library_repository.dart'
    show kPrefsReadingCustomSourcesKey, kPrefsReadingLibraryKey;
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';
import 'package:safe_watch/features/watched_list/repositories/watched_list_repository_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ============================================================================
// Safe Watch — Watched List Repository (SharedPreferences, multiusuário)
// ============================================================================
// Estratégia offline-first limpa (sem dados pessoais embutidos no APK):
//   - Novos usuários começam com biblioteca vazia e perfil padrão
//   - Dados ficam salvos localmente em SharedPreferences (JSON)
//   - Backup/restauração automática via Google Drive (appDataFolder)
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

  Future<SharedPreferences> _getPrefs() async {
    if (_prefsOverride != null) return _prefsOverride;
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    final prefs = await _getPrefs();

    final rawItems = prefs.getString(kPrefsLibraryItemsKey);
    if (rawItems != null) {
      try {
        final decoded = jsonDecode(rawItems) as List<dynamic>;
        _itemsCache = decoded
            .map((e) => WatchedItemModel.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        _itemsCache = [];
      }
      _listsCache = _decodeLists(prefs.getString(kPrefsCustomListsKey));
      _profileCache = _decodeProfile(prefs.getString(kPrefsUserProfileKey));
    } else {
      _itemsCache = [];
      _listsCache = [];
      _profileCache = _defaultProfile();
    }
    _initialized = true;
  }

  List<CustomListModel> _decodeLists(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => CustomListModel.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  UserProfileModel _decodeProfile(String? raw) {
    if (raw == null || raw.isEmpty) return _defaultProfile();
    try {
      return UserProfileModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return _defaultProfile();
    }
  }

  Future<void> _persistItems(SharedPreferences prefs) async {
    final items = _itemsCache ?? const [];
    await prefs.setString(
      kPrefsLibraryItemsKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _persistLists(SharedPreferences prefs) async {
    final lists = _listsCache ?? const [];
    await prefs.setString(
      kPrefsCustomListsKey,
      jsonEncode(lists.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _persistProfile(SharedPreferences prefs) async {
    final profile = _profileCache ?? _defaultProfile();
    await prefs.setString(kPrefsUserProfileKey, jsonEncode(profile.toJson()));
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
    await prefs.remove(kPrefsLibraryItemsKey);
    await prefs.remove(kPrefsCustomListsKey);
    await prefs.remove(kPrefsUserProfileKey);
    await prefs.remove(kPrefsLastDriveSyncKey);
    await prefs.remove(kPrefsLastLocalModKey);
    await prefs.remove(kPrefsReadingLibraryKey);
    await prefs.remove(kPrefsReadingCustomSourcesKey);
    _itemsCache = [];
    _listsCache = [];
    _profileCache = _defaultProfile();
    _initialized = true;
  }

  @override
  Future<String> exportBackupJson() async {
    await _ensureInitialized();
    final prefs = await _getPrefs();
    final rawReading = prefs.getString(kPrefsReadingLibraryKey);
    List<dynamic> readingList = const [];
    if (rawReading != null && rawReading.isNotEmpty) {
      try {
        readingList = jsonDecode(rawReading) as List<dynamic>;
      } catch (_) {}
    }
    final rawCustomSources = prefs.getString(kPrefsReadingCustomSourcesKey);
    List<dynamic> customSourcesList = const [];
    if (rawCustomSources != null && rawCustomSources.isNotEmpty) {
      try {
        customSourcesList = jsonDecode(rawCustomSources) as List<dynamic>;
      } catch (_) {}
    }
    return jsonEncode({
      'version': 2,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'profile': (_profileCache ?? _defaultProfile()).toJson(),
      'customLists': (_listsCache ?? const []).map((e) => e.toJson()).toList(),
      'items': (_itemsCache ?? const []).map((e) => e.toJson()).toList(),
      'readingLibrary': readingList,
      'customReadingSources': customSourcesList,
    });
  }

  @override
  Future<void> importBackupJson(String jsonString) async {
    final data = jsonDecode(jsonString) as Map<String, dynamic>;
    final prefs = await _getPrefs();
    _itemsCache = (data['items'] as List<dynamic>? ?? const [])
        .map((e) => WatchedItemModel.fromJson(e as Map<String, dynamic>))
        .toList();
    _listsCache = (data['customLists'] as List<dynamic>? ?? const [])
        .map((e) => CustomListModel.fromJson(e as Map<String, dynamic>))
        .toList();
    if (data['profile'] is Map<String, dynamic>) {
      _profileCache =
          UserProfileModel.fromJson(data['profile'] as Map<String, dynamic>);
    } else {
      _profileCache = _defaultProfile();
    }
    if (data['readingLibrary'] is List<dynamic>) {
      await prefs.setString(
        kPrefsReadingLibraryKey,
        jsonEncode(data['readingLibrary']),
      );
    }
    if (data['customReadingSources'] is List<dynamic>) {
      await prefs.setString(
        kPrefsReadingCustomSourcesKey,
        jsonEncode(data['customReadingSources']),
      );
    }
    _initialized = true;
    await _persistAll(prefs);
  }
}
