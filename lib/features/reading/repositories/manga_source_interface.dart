import 'package:safe_watch/features/reading/models/manga_chapter_model.dart';
import 'package:safe_watch/features/reading/models/manga_model.dart';

// ============================================================================
// Safe Watch — Interface para múltiplas fontes de leitura
// ============================================================================
// Permite plugar novos provedores (ex: Consumet self-hosted) no futuro sem
// alterar nenhuma tela ou controller.
// ============================================================================

abstract interface class MangaSourceInterface {
  String get sourceId;
  String get displayName;

  Future<List<MangaModel>> searchManga(
    String query, {
    String? originalLanguageFilter,
    bool allowErotica = false,
    bool adultOnly = false,
    String preferredLanguage = 'both',
    int limit = 20,
  });

  Future<List<MangaModel>> getPopular({
    List<String>? originalLanguages,
    bool allowErotica = false,
    bool adultOnly = false,
    String preferredLanguage = 'both',
    String orderField = 'followedCount',
    int limit = 18,
  });

  Future<MangaModel> getMangaDetails(String mangaId);

  Future<List<MangaChapterModel>> getChapters(
    String mangaId, {
    String preferredLanguage = 'both',
    bool allowErotica = false,
  });

  Future<MangaChapterPages> getChapterPages(String chapterId);
}
