import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safe_watch/features/reading/controllers/reading_library_controller.dart';
import 'package:safe_watch/features/reading/models/manga_model.dart';

// ============================================================================
// Safe Watch — Providers de Descoberta e Busca (Mangás / Manhwas)
// ============================================================================

final popularManhwasProvider = FutureProvider<List<MangaModel>>((ref) {
  final settings = ref.watch(readingSettingsProvider);
  final sourceId = ref.watch(activeDiscoverSourceIdProvider);
  return ref.watch(mangaSourceByIdProvider(sourceId)).getPopular(
        originalLanguages: const ['ko'],
        allowErotica: settings.allowErotica,
        preferredLanguage: settings.preferredLanguage,
      );
});

final popularMangasProvider = FutureProvider<List<MangaModel>>((ref) {
  final settings = ref.watch(readingSettingsProvider);
  final sourceId = ref.watch(activeDiscoverSourceIdProvider);
  return ref.watch(mangaSourceByIdProvider(sourceId)).getPopular(
        originalLanguages: const ['ja'],
        allowErotica: settings.allowErotica,
        preferredLanguage: settings.preferredLanguage,
      );
});

final recentlyUpdatedMangaProvider = FutureProvider<List<MangaModel>>((ref) {
  final settings = ref.watch(readingSettingsProvider);
  final sourceId = ref.watch(activeDiscoverSourceIdProvider);
  return ref.watch(mangaSourceByIdProvider(sourceId)).getPopular(
        originalLanguages: const ['ko', 'ja'],
        allowErotica: settings.allowErotica,
        preferredLanguage: settings.preferredLanguage,
        orderField: 'latestUploadedChapter',
      );
});

final mangaSearchControllerProvider =
    AsyncNotifierProvider<MangaSearchController, List<MangaModel>>(
  MangaSearchController.new,
);

class MangaSearchController extends AsyncNotifier<List<MangaModel>> {
  @override
  Future<List<MangaModel>> build() async => const [];

  Future<void> search(
    String query, {
    String? originalLanguageFilter,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      state = const AsyncData([]);
      return;
    }
    state = const AsyncLoading();
    state = await AsyncValue.guard(() {
      final settings = ref.read(readingSettingsProvider);
      final sourceId = ref.read(activeDiscoverSourceIdProvider);
      return ref.read(mangaSourceByIdProvider(sourceId)).searchManga(
            trimmed,
            originalLanguageFilter: originalLanguageFilter,
            allowErotica: settings.allowErotica,
            preferredLanguage: settings.preferredLanguage,
          );
    });
  }

  void clear() {
    state = const AsyncData([]);
  }
}
