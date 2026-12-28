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
const String kPrefsReadingAutoTranslateKey = 'sw_reading_auto_translate_v1';

class ReadingLibraryRepository {
  ReadingLibraryRepository({SharedPreferences? prefs}) : _prefsOverride = prefs;

  final SharedPreferences? _prefsOverride;
  SharedPreferences? _prefs;
  List<ReadingItemModel>? _cache;

  /// Indica se houve corrupção irrecuperável na última leitura.
  bool hadStorageCorruption = false;

  Future<SharedPreferences> _getPrefs() async {
    if (_prefsOverride != null) return _prefsOverride;
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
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
          // Ignora apenas o item inválido para preservar o restante.
        }
      }
      return out;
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
      try {
        jsonDecode(prev);
        await prefs.setString('${key}_bak', prev);
      } catch (_) {}
    }
    await prefs.setString(key, newValue);
  }

  Future<List<ReadingItemModel>> loadItems() async {
    if (_cache != null) return List.unmodifiable(_cache!);
    final prefs = await _getPrefs();
    final raw = prefs.getString(kPrefsReadingLibraryKey);
    const backupKey = '${kPrefsReadingLibraryKey}_bak';
    const corruptedKey = '${kPrefsReadingLibraryKey}_corrupted';

    if (raw != null && raw.isNotEmpty) {
      final parsed = _tryDecodeListSafe<ReadingItemModel>(
        raw,
        ReadingItemModel.fromJson,
      );
      if (parsed != null) {
        _cache = parsed.where((i) => i.id.isNotEmpty).toList();
        return List.unmodifiable(_cache!);
      }
      await prefs.setString(corruptedKey, raw);
      final bakRaw = prefs.getString(backupKey);
      if (bakRaw != null && bakRaw.isNotEmpty) {
        final bakParsed = _tryDecodeListSafe<ReadingItemModel>(
          bakRaw,
          ReadingItemModel.fromJson,
        );
        if (bakParsed != null) {
          _cache = bakParsed.where((i) => i.id.isNotEmpty).toList();
          return List.unmodifiable(_cache!);
        }
      }
      hadStorageCorruption = true;
      _cache = [];
      return const [];
    }

    final bakRaw = prefs.getString(backupKey);
    if (bakRaw != null && bakRaw.isNotEmpty) {
      final bakParsed = _tryDecodeListSafe<ReadingItemModel>(
        bakRaw,
        ReadingItemModel.fromJson,
      );
      if (bakParsed != null) {
        _cache = bakParsed.where((i) => i.id.isNotEmpty).toList();
        return List.unmodifiable(_cache!);
      }
    }

    _cache = [];
    return const [];
  }

  Future<void> saveItems(List<ReadingItemModel> items) async {
    _cache = List<ReadingItemModel>.from(items);
    final prefs = await _getPrefs();
    await _writeWithShadowBackup(
      prefs,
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
    await prefs.remove('${kPrefsReadingLibraryKey}_bak');
    await prefs.remove('${kPrefsReadingLibraryKey}_corrupted');
  }

  // ── Fontes Personalizadas (configuradas pelo usuário) ────────────────────

  Future<List<CustomMangaSourceConfig>> loadCustomSources() async {
    final prefs = await _getPrefs();
    final raw = prefs.getString(kPrefsReadingCustomSourcesKey);
    const backupKey = '${kPrefsReadingCustomSourcesKey}_bak';

    List<CustomMangaSourceConfig>? decode(String source) {
      final list = _tryDecodeListSafe<CustomMangaSourceConfig>(
        source,
        CustomMangaSourceConfig.fromJson,
      );
      return list
          ?.where((c) => c.id.isNotEmpty && c.normalizedBaseUrl.isNotEmpty)
          .toList();
    }

    if (raw != null && raw.isNotEmpty) {
      final parsed = decode(raw);
      if (parsed != null) return parsed;
      await prefs.setString('${kPrefsReadingCustomSourcesKey}_corrupted', raw);
      final bak = prefs.getString(backupKey);
      if (bak != null && bak.isNotEmpty) {
        return decode(bak) ?? const [];
      }
      return const [];
    }

    final bak = prefs.getString(backupKey);
    if (bak != null && bak.isNotEmpty) {
      return decode(bak) ?? const [];
    }
    return const [];
  }

  Future<void> saveCustomSources(List<CustomMangaSourceConfig> sources) async {
    final prefs = await _getPrefs();
    await _writeWithShadowBackup(
      prefs,
      kPrefsReadingCustomSourcesKey,
      jsonEncode(sources.map((e) => e.toJson()).toList()),
    );
  }
}
