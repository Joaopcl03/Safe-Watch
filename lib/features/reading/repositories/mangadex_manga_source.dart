import 'package:safe_watch/core/api/clients/mangadex_client.dart';
import 'package:safe_watch/features/reading/models/manga_chapter_model.dart';
import 'package:safe_watch/features/reading/models/manga_model.dart';
import 'package:safe_watch/features/reading/models/reading_item_model.dart';
import 'package:safe_watch/features/reading/repositories/manga_source_interface.dart';

// ============================================================================
// Safe Watch — Implementação da fonte MangaDex
// ============================================================================

class MangaDexMangaSource implements MangaSourceInterface {
  MangaDexMangaSource(this._client);

  final MangaDexClient _client;

  @override
  String get sourceId => 'mangadex';

  @override
  String get displayName => 'MangaDex';

  List<String> _langsFor(String preferredLanguage) => switch (preferredLanguage) {
        'pt-br' => const ['pt-br'],
        'en' => const ['en'],
        _ => const ['pt-br', 'en'],
      };

  List<String> _ratingsFor(bool allowErotica, {bool adultOnly = false}) {
    if (adultOnly) return const ['erotica', 'pornographic'];
    return allowErotica
        ? const ['safe', 'suggestive', 'erotica', 'pornographic']
        : const ['safe', 'suggestive'];
  }

  List<MangaModel> _parseMangaList(Map<String, dynamic> response) {
    final data = response['data'] as List<dynamic>? ?? const [];
    return data
        .whereType<Map<String, dynamic>>()
        .map(MangaModel.fromMangaDexJson)
        .toList();
  }

  @override
  Future<List<MangaModel>> searchManga(
    String query, {
    String? originalLanguageFilter,
    bool allowErotica = false,
    bool adultOnly = false,
    String preferredLanguage = 'both',
    int limit = 20,
  }) async {
    final response = await _client.searchManga(
      title: query,
      languages: _langsFor(preferredLanguage),
      originalLanguages:
          originalLanguageFilter != null && originalLanguageFilter.isNotEmpty
              ? [originalLanguageFilter]
              : null,
      contentRatings: _ratingsFor(allowErotica, adultOnly: adultOnly),
      orderField: 'relevance',
      limit: limit,
    );
    return _parseMangaList(response);
  }

  @override
  Future<List<MangaModel>> getPopular({
    List<String>? originalLanguages,
    bool allowErotica = false,
    bool adultOnly = false,
    String preferredLanguage = 'both',
    String orderField = 'followedCount',
    int limit = 18,
  }) async {
    final response = await _client.searchManga(
      languages: _langsFor(preferredLanguage),
      originalLanguages: originalLanguages,
      contentRatings: _ratingsFor(allowErotica, adultOnly: adultOnly),
      orderField: orderField,
      limit: limit,
    );
    return _parseMangaList(response);
  }

  @override
  Future<MangaModel> getMangaDetails(String mangaId) async {
    final response = await _client.getMangaDetails(mangaId);
    final data = response['data'] as Map<String, dynamic>? ?? const {};
    return MangaModel.fromMangaDexJson(data);
  }

  @override
  Future<List<MangaChapterModel>> getChapters(
    String mangaId, {
    String preferredLanguage = 'both',
    bool allowErotica = false,
  }) async {
    final langs = _langsFor(preferredLanguage);
    final ratings = _ratingsFor(allowErotica);
    final all = <MangaChapterModel>[];

    // Pagina até 500 capítulos legíveis internamente.
    for (var offset = 0; offset < 500; offset += 100) {
      final response = await _client.getMangaFeed(
        mangaId,
        languages: langs,
        contentRatings: ratings,
        limit: 100,
        offset: offset,
      );
      final data = response['data'] as List<dynamic>? ?? const [];
      for (final raw in data) {
        if (raw is! Map<String, dynamic>) continue;
        final ch = MangaChapterModel.fromMangaDexJson(raw, mangaId: mangaId);
        if (ch.isReadableInApp) {
          all.add(ch);
        }
      }
      final total = (response['total'] as num?)?.toInt() ?? all.length;
      if (data.length < 100 || offset + 100 >= total) break;
    }

    return deduplicateChaptersPreferringPtBr(all);
  }

  @override
  Future<MangaChapterPages> getChapterPages(String chapterId) async {
    final response = await _client.getChapterPages(chapterId);
    return MangaChapterPages.fromMangaDexAtHomeJson(response);
  }
}

/// Remove duplicatas de capítulo pelo número normalizado, priorizando `pt-br`
/// sobre `en` (e depois o capítulo mais recente com mais páginas).
List<MangaChapterModel> deduplicateChaptersPreferringPtBr(
  List<MangaChapterModel> chapters,
) {
  int langRank(String lang) => switch (lang.toLowerCase()) {
        'pt-br' => 3,
        'pt' => 2,
        'en' => 1,
        _ => 0,
      };

  final byKey = <String, MangaChapterModel>{};
  for (final ch in chapters) {
    final key = normalizeChapterKey(ch.chapter);
    final existing = byKey[key];
    if (existing == null) {
      byKey[key] = ch;
      continue;
    }
    final curRank = langRank(ch.language);
    final prevRank = langRank(existing.language);
    if (curRank > prevRank ||
        (curRank == prevRank && ch.pages > existing.pages)) {
      byKey[key] = ch;
    }
  }

  final out = byKey.values.toList()
    ..sort((a, b) => a.numericChapter.compareTo(b.numericChapter));
  return out;
}
