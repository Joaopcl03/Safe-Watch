import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safe_watch/features/reading/controllers/reading_library_controller.dart';
import 'package:safe_watch/features/reading/models/manga_model.dart';

// ============================================================================
// Safe Watch — Providers de Descoberta e Busca (Mangás / Manhwas + Área +18)
// ============================================================================

/// Prateleiras principais (sempre limpas, sem conteúdo +18).
final popularManhwasProvider = FutureProvider<List<MangaModel>>((ref) {
  final settings = ref.watch(readingSettingsProvider);
  final sourceId = ref.watch(activeDiscoverSourceIdProvider);
  return ref.watch(mangaSourceByIdProvider(sourceId)).getPopular(
        originalLanguages: const ['ko'],
        allowErotica: false,
        preferredLanguage: settings.preferredLanguage,
      );
});

final popularMangasProvider = FutureProvider<List<MangaModel>>((ref) {
  final settings = ref.watch(readingSettingsProvider);
  final sourceId = ref.watch(activeDiscoverSourceIdProvider);
  return ref.watch(mangaSourceByIdProvider(sourceId)).getPopular(
        originalLanguages: const ['ja'],
        allowErotica: false,
        preferredLanguage: settings.preferredLanguage,
      );
});

final recentlyUpdatedMangaProvider = FutureProvider<List<MangaModel>>((ref) {
  final settings = ref.watch(readingSettingsProvider);
  final sourceId = ref.watch(activeDiscoverSourceIdProvider);
  return ref.watch(mangaSourceByIdProvider(sourceId)).getPopular(
        originalLanguages: const ['ko', 'ja'],
        allowErotica: false,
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

// ============================================================================
// Área +18 (Obras Maduras / Adultas)
// ============================================================================

/// Fonte selecionada dentro da área `+18`.
final activeAdultDiscoverSourceIdProvider = StateProvider<String>(
  (ref) => 'mangadex',
);

final adultPopularManhwasProvider = FutureProvider<List<MangaModel>>((ref) {
  final settings = ref.watch(readingSettingsProvider);
  final sourceId = ref.watch(activeAdultDiscoverSourceIdProvider);
  return ref.watch(mangaSourceByIdProvider(sourceId)).getPopular(
        originalLanguages: const ['ko'],
        allowErotica: true,
        adultOnly: true,
        preferredLanguage: settings.preferredLanguage,
      );
});

final adultPopularMangasProvider = FutureProvider<List<MangaModel>>((ref) {
  final settings = ref.watch(readingSettingsProvider);
  final sourceId = ref.watch(activeAdultDiscoverSourceIdProvider);
  return ref.watch(mangaSourceByIdProvider(sourceId)).getPopular(
        originalLanguages: const ['ja'],
        allowErotica: true,
        adultOnly: true,
        preferredLanguage: settings.preferredLanguage,
      );
});

final adultRecentlyUpdatedMangaProvider =
    FutureProvider<List<MangaModel>>((ref) {
  final settings = ref.watch(readingSettingsProvider);
  final sourceId = ref.watch(activeAdultDiscoverSourceIdProvider);
  return ref.watch(mangaSourceByIdProvider(sourceId)).getPopular(
        originalLanguages: const ['ko', 'ja'],
        allowErotica: true,
        adultOnly: true,
        preferredLanguage: settings.preferredLanguage,
        orderField: 'latestUploadedChapter',
      );
});

final adultMangaSearchControllerProvider =
    AsyncNotifierProvider<AdultMangaSearchController, List<MangaModel>>(
  AdultMangaSearchController.new,
);

class AdultMangaSearchController extends AsyncNotifier<List<MangaModel>> {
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
    state = await AsyncValue.guard(() async {
      final settings = ref.read(readingSettingsProvider);
      final sourceId = ref.read(activeAdultDiscoverSourceIdProvider);
      final results =
          await ref.read(mangaSourceByIdProvider(sourceId)).searchManga(
                trimmed,
                originalLanguageFilter: originalLanguageFilter,
                allowErotica: true,
                adultOnly: false,
                preferredLanguage: settings.preferredLanguage,
              );
      return results;
    });
  }

  void clear() {
    state = const AsyncData([]);
  }
}
