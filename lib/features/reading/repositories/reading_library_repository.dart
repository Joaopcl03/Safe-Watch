import 'dart:convert';

import 'package:safe_watch/features/reading/models/custom_manga_source_config.dart';
import 'package:safe_watch/features/reading/models/reading_item_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ============================================================================
// Safe Watch — Repositório local da biblioteca de Leitura
// ============================================================================

const String kPrefsReadingLibraryKey = 'sw_reading_library_v1';
const String kPrefsReadingCustomSourcesKey = 'sw_reading_custom_sources_v1';
const String kPrefsReadingDataSaverKey = 'sw_reading_data_saver_v1';
const String kPrefsReadingAllowEroticaKey = 'sw_reading_allow_erotica_v1';
const String kPrefsReadingLangKey = 'sw_reading_lang_v1';

class ReadingLibraryRepository {
  ReadingLibraryRepository({SharedPreferences? prefs}) : _prefsOverride = prefs;

  final SharedPreferences? _prefsOverride;
  SharedPreferences? _prefs;
  List<ReadingItemModel>? _cache;

  Future<SharedPreferences> _getPrefs() async {
    if (_prefsOverride != null) return _prefsOverride;
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  Future<List<ReadingItemModel>> loadItems() async {
    if (_cache != null) return List.unmodifiable(_cache!);
    final prefs = await _getPrefs();
    final raw = prefs.getString(kPrefsReadingLibraryKey);
    if (raw == null || raw.isEmpty) {
      _cache = [];
      return const [];
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      _cache = list
          .whereType<Map<String, dynamic>>()
          .map(ReadingItemModel.fromJson)
          .toList();
    } catch (_) {
      _cache = [];
    }
    return List.unmodifiable(_cache!);
  }

  Future<void> saveItems(List<ReadingItemModel> items) async {
    _cache = List<ReadingItemModel>.from(items);
    final prefs = await _getPrefs();
    await prefs.setString(
      kPrefsReadingLibraryKey,
      jsonEncode(_cache!.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> upsertItem(ReadingItemModel item) async {
    final current = List<ReadingItemModel>.from(await loadItems());
    final idx = current.indexWhere((e) => e.id == item.id);
    if (idx == -1) {
      current.insert(0, item);
    } else {
      current[idx] = item;
    }
    await saveItems(current);
  }

  Future<void> removeItem(String id) async {
    final current = List<ReadingItemModel>.from(await loadItems())
      ..removeWhere((e) => e.id == id);
    await saveItems(current);
  }

  void invalidateCache() => _cache = null;

  Future<void> clear() async {
    _cache = [];
    final prefs = await _getPrefs();
    await prefs.remove(kPrefsReadingLibraryKey);
  }

  // ── Fontes Personalizadas (configuradas pelo usuário) ────────────────────

  Future<List<CustomMangaSourceConfig>> loadCustomSources() async {
    final prefs = await _getPrefs();
    final raw = prefs.getString(kPrefsReadingCustomSourcesKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(CustomMangaSourceConfig.fromJson)
          .where((c) => c.id.isNotEmpty && c.normalizedBaseUrl.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveCustomSources(List<CustomMangaSourceConfig> sources) async {
    final prefs = await _getPrefs();
    await prefs.setString(
      kPrefsReadingCustomSourcesKey,
      jsonEncode(sources.map((e) => e.toJson()).toList()),
    );
  }
}
