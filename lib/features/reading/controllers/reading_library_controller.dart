import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safe_watch/core/api/clients/mangadex_client.dart';
import 'package:safe_watch/features/profile/controllers/google_drive_sync_controller.dart';
import 'package:safe_watch/features/reading/models/custom_manga_source_config.dart';
import 'package:safe_watch/features/reading/models/manga_chapter_model.dart';
import 'package:safe_watch/features/reading/models/manga_model.dart';
import 'package:safe_watch/features/reading/models/reading_item_model.dart';
import 'package:safe_watch/features/reading/repositories/madara_manga_source.dart';
import 'package:safe_watch/features/reading/repositories/manga_ptbr_helper.dart';
import 'package:safe_watch/features/reading/repositories/manga_source_interface.dart';
import 'package:safe_watch/features/reading/repositories/mangadex_manga_source.dart';
import 'package:safe_watch/features/reading/repositories/mangalivre_manga_source.dart';
import 'package:safe_watch/features/reading/repositories/reading_library_repository.dart';
import 'package:safe_watch/features/reading/repositories/weebcentral_manga_source.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ============================================================================
// Safe Watch — Providers & Controller da Biblioteca de Leitura
// ============================================================================

final mangaDexClientProvider = Provider<MangaDexClient>(
  (ref) => MangaDexClient(),
);

final mangaSourceProvider = Provider<MangaSourceInterface>(
  (ref) => MangaDexMangaSource(ref.watch(mangaDexClientProvider)),
);

final mangaLivreSourceProvider = Provider<MangaSourceInterface>(
  (ref) => MangaLivreMangaSource(),
);

final weebCentralSourceProvider = Provider<MangaSourceInterface>(
  (ref) => WeebCentralMangaSource(),
);

/// Fontes personalizadas (WordPress / Madara) configuradas pelo usuário.
final customMangaSourcesProvider =
    NotifierProvider<CustomMangaSourcesController, List<CustomMangaSourceConfig>>(
  CustomMangaSourcesController.new,
);

class CustomMangaSourcesController
    extends Notifier<List<CustomMangaSourceConfig>> {
  @override
  List<CustomMangaSourceConfig> build() {
    _load();
    return const [];
  }

  ReadingLibraryRepository get _repo =>
      ref.read(readingLibraryRepositoryProvider);

  Future<void> _load() async {
    state = await _repo.loadCustomSources();
  }

  Future<void> reload() async {
    state = await _repo.loadCustomSources();
  }

  Future<CustomMangaSourceConfig?> addSource({
    required String name,
    required String baseUrl,
    bool isPtBr = true,
    bool isPrivate = true,
  }) async {
    final normalized = normalizeCustomSourceUrl(baseUrl);
    if (normalized.isEmpty) return null;
    final cleanName = name.trim().isNotEmpty
        ? name.trim()
        : (Uri.tryParse(normalized)?.host ?? 'Fonte externa');
    final id = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
    final config = CustomMangaSourceConfig(
      id: id,
      name: cleanName,
      baseUrl: normalized,
      isPtBr: isPtBr,
      isPrivate: isPrivate,
    );
    final next = [...state, config];
    state = next;
    await _repo.saveCustomSources(next);
    ref.read(googleDriveSyncControllerProvider.notifier).scheduleAutoSync();
    return config;
  }

  Future<void> removeSource(String id) async {
    final next = state.where((c) => c.id != id).toList();
    state = next;
    await _repo.saveCustomSources(next);
    ref.read(googleDriveSyncControllerProvider.notifier).scheduleAutoSync();
  }
}

final mangaSourceByIdProvider = Provider.family<MangaSourceInterface, String>(
  (ref, sourceId) {
    if (sourceId.startsWith('custom:')) {
      final rawId = sourceId.substring('custom:'.length);
      final customList = ref.watch(customMangaSourcesProvider);
      for (final config in customList) {
        if (config.id == rawId || config.sourceId == sourceId) {
          return MadaraMangaSource(config);
        }
      }
    }
    return switch (sourceId) {
      'mangalivre' => ref.watch(mangaLivreSourceProvider),
      'weebcentral' => ref.watch(weebCentralSourceProvider),
      _ => ref.watch(mangaSourceProvider),
    };
  },
);

/// Fonte selecionada na aba `DESCOBRIR` (`mangadex`, `mangalivre`, `weebcentral`).
final activeDiscoverSourceIdProvider = StateProvider<String>(
  (ref) => 'mangadex',
);

final mangaSynopsisTranslatorProvider = Provider<MangaSynopsisTranslator>(
  (ref) => MangaSynopsisTranslator(),
);

final readingLibraryRepositoryProvider = Provider<ReadingLibraryRepository>(
  (ref) => ReadingLibraryRepository(),
);

/// Preferências globais da seção Leitura.
class ReadingSettings {
  const ReadingSettings({
    this.dataSaver = false,
    this.allowErotica = false,
    this.preferredLanguage = 'both',
    this.autoTranslateSynopsis = false,
  });

  final bool dataSaver;
  final bool allowErotica;

  /// `'both'` (`PT-BR` + fallback `EN`), `'pt-br'`, ou `'en'`.
  final String preferredLanguage;

  /// Envia sinopses em inglês de obras NÃO privadas ao serviço MyMemory.
  final bool autoTranslateSynopsis;

  ReadingSettings copyWith({
    bool? dataSaver,
    bool? allowErotica,
    String? preferredLanguage,
    bool? autoTranslateSynopsis,
  }) {
    return ReadingSettings(
      dataSaver: dataSaver ?? this.dataSaver,
      allowErotica: allowErotica ?? this.allowErotica,
      preferredLanguage: preferredLanguage ?? this.preferredLanguage,
      autoTranslateSynopsis:
          autoTranslateSynopsis ?? this.autoTranslateSynopsis,
    );
  }
}

final readingSettingsProvider =
    NotifierProvider<ReadingSettingsController, ReadingSettings>(
  ReadingSettingsController.new,
);

class ReadingSettingsController extends Notifier<ReadingSettings> {
  @override
  ReadingSettings build() {
    _load();
    return const ReadingSettings();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = ReadingSettings(
      dataSaver: prefs.getBool(kPrefsReadingDataSaverKey) ?? false,
      allowErotica: prefs.getBool(kPrefsReadingAllowEroticaKey) ?? false,
      preferredLanguage: prefs.getString(kPrefsReadingLangKey) ?? 'both',
      autoTranslateSynopsis:
          prefs.getBool(kPrefsReadingAutoTranslateKey) ?? false,
    );
  }

  Future<void> reload() => _load();

  Future<void> setDataSaver(bool value) async {
    state = state.copyWith(dataSaver: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kPrefsReadingDataSaverKey, value);
    ref.read(googleDriveSyncControllerProvider.notifier).scheduleAutoSync();
  }

  Future<void> setAllowErotica(bool value) async {
    state = state.copyWith(allowErotica: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kPrefsReadingAllowEroticaKey, value);
    ref.read(googleDriveSyncControllerProvider.notifier).scheduleAutoSync();
  }

  Future<void> setPreferredLanguage(String lang) async {
    state = state.copyWith(preferredLanguage: lang);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kPrefsReadingLangKey, lang);
    ref.read(googleDriveSyncControllerProvider.notifier).scheduleAutoSync();
  }

  Future<void> setAutoTranslateSynopsis(bool value) async {
    state = state.copyWith(autoTranslateSynopsis: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kPrefsReadingAutoTranslateKey, value);
    ref.read(googleDriveSyncControllerProvider.notifier).scheduleAutoSync();
  }
}

final readingLibraryControllerProvider =
    AsyncNotifierProvider<ReadingLibraryController, List<ReadingItemModel>>(
  ReadingLibraryController.new,
);

class ReadingLibraryController extends AsyncNotifier<List<ReadingItemModel>> {
  bool _metadataRefreshScheduled = false;

  @override
  Future<List<ReadingItemModel>> build() async {
    final loaded = await ref.read(readingLibraryRepositoryProvider).loadItems();
    final deduped = deduplicateReadingItems(loaded);
    if (deduped.length != loaded.length) {
      await ref.read(readingLibraryRepositoryProvider).saveItems(deduped);
    }
    if (!_metadataRefreshScheduled) {
      _metadataRefreshScheduled = true;
      unawaited(_refreshMangaDexLibraryMetadata(deduped));
    }
    return deduped;
  }

  /// Atualiza em background títulos antigos (`ko-ro`), tags em inglês e o
  /// status `hasPtBr` de obras salvas do MangaDex, deduplicando em seguida.
  Future<void> _refreshMangaDexLibraryMetadata(
    List<ReadingItemModel> currentItems,
  ) async {
    final dexIds = currentItems
        .where((i) => i.sourceId == 'mangadex' && i.mangaId.isNotEmpty)
        .map((i) => i.mangaId)
        .toSet()
        .toList();
    if (dexIds.isEmpty) return;

    try {
      final client = ref.read(mangaDexClientProvider);
      final updatedById = <String, MangaModel>{};

      for (var i = 0; i < dexIds.length; i += 50) {
        final chunk = dexIds.sublist(i, (i + 50).clamp(0, dexIds.length));
        final resp = await client.getMangaByIds(chunk);
        final data = resp['data'] as List<dynamic>? ?? const [];
        for (final raw in data) {
          if (raw is! Map<String, dynamic>) continue;
          final parsed = MangaModel.fromMangaDexJson(raw);
          if (parsed.id.isNotEmpty) updatedById[parsed.id] = parsed;
        }
      }

      if (updatedById.isEmpty) return;

      final latestList = await _repo.loadItems();
      var changed = false;
      final refreshed = latestList.map((item) {
        if (item.sourceId != 'mangadex') return item;
        final meta = updatedById[item.mangaId];
        if (meta == null) return item;

        final newTitle = (meta.title.isNotEmpty && meta.title != 'Sem título')
            ? meta.title
            : item.title;
        final newTags = meta.tags.isNotEmpty ? meta.tags : item.tags;
        final newHasPtBr = (item.hasPtBr == true)
            ? true
            : (meta.hasPtBr ?? item.hasPtBr);
        final newDesc = meta.description.isNotEmpty
            ? meta.description
            : item.description;
        final newAuthor = meta.author.isNotEmpty ? meta.author : item.author;
        final newIsAdult = item.isAdult || meta.isAdult;
        final newAlts = mergeAltTitles(
          item.altTitles,
          meta.altTitles,
          excludePrimary: newTitle,
        );

        final itemChanged = newTitle != item.title ||
            newTags.join('|') != item.tags.join('|') ||
            newHasPtBr != item.hasPtBr ||
            newDesc != item.description ||
            newAuthor != item.author ||
            newIsAdult != item.isAdult ||
            newAlts.join('|') != item.altTitles.join('|');
        if (!itemChanged) return item;
        changed = true;
        return item.copyWith(
          title: newTitle,
          tags: newTags,
          altTitles: newAlts,
          hasPtBr: newHasPtBr,
          description: newDesc,
          author: newAuthor,
          isAdult: newIsAdult,
        );
      }).toList();

      final deduped = deduplicateReadingItems(refreshed);
      if (changed || deduped.length != latestList.length) {
        await _repo.saveItems(deduped);
        state = AsyncData(deduped);
      }
    } catch (_) {}
  }

  ReadingLibraryRepository get _repo =>
      ref.read(readingLibraryRepositoryProvider);

  ReadingItemModel? findByManga(
    String sourceId,
    String mangaId, {
    String? title,
    List<String> altTitles = const [],
  }) {
    final targetId = '$sourceId:$mangaId';
    final items = state.valueOrNull ?? const [];
    for (final item in items) {
      if (item.id == targetId) return item;
    }
    final queryTitles = <String>[
      if (title != null && title.trim().isNotEmpty) title.trim(),
      ...altTitles,
    ];
    if (queryTitles.isNotEmpty) {
      for (final item in items) {
        if (matchesAnyMangaTitle(item.allTitles, queryTitles)) return item;
      }
    }
    return null;
  }

  Future<void> _refreshAndSync() async {
    final items = await _repo.loadItems();
    final deduped = deduplicateReadingItems(items);
    if (deduped.length != items.length) {
      await _repo.saveItems(deduped);
    }
    state = AsyncData(deduped);
    ref.read(googleDriveSyncControllerProvider.notifier).scheduleAutoSync();
  }

  Future<void> reload() async {
    _repo.invalidateCache();
    final loaded = await _repo.loadItems();
    final deduped = deduplicateReadingItems(loaded);
    if (deduped.length != loaded.length) {
      await _repo.saveItems(deduped);
    }
    state = AsyncData(deduped);
  }

  Future<ReadingItemModel> saveToLibrary(
    MangaModel manga, {
    MangaLibraryStatus status = MangaLibraryStatus.planToRead,
    bool isFavorite = true,
  }) async {
    final existing = findByManga(
      manga.sourceId,
      manga.id,
      title: manga.title,
      altTitles: manga.altTitles,
    );
    if (existing != null) {
      final newHasPtBr = (existing.hasPtBr == true || manga.hasPtBr == true)
          ? true
          : (manga.hasPtBr ?? existing.hasPtBr);
      final bestTitle = manga.title.length >= existing.title.length &&
              manga.title != 'Sem título'
          ? manga.title
          : existing.title;
      final mergedAlts = mergeAltTitles(
        [existing.title, ...existing.altTitles],
        [manga.title, ...manga.altTitles],
        excludePrimary: bestTitle,
      );
      final updated = existing.copyWith(
        title: bestTitle,
        altTitles: mergedAlts,
        coverUrl: existing.coverUrl.isNotEmpty
            ? existing.coverUrl
            : manga.coverThumbUrl,
        coverLargeUrl: existing.coverLargeUrl.isNotEmpty
            ? existing.coverLargeUrl
            : manga.coverLargeUrl,
        author: manga.author.isNotEmpty ? manga.author : existing.author,
        description: manga.description.isNotEmpty
            ? manga.description
            : existing.description,
        tags: manga.tags.isNotEmpty ? manga.tags : existing.tags,
        publicationStatus: manga.status.isNotEmpty
            ? manga.status
            : existing.publicationStatus,
        hasPtBr: newHasPtBr,
        isAdult: existing.isAdult || manga.isAdult,
        isFavorite: isFavorite ? true : existing.isFavorite,
      );
      await _repo.upsertItem(updated);
      await _refreshAndSync();
      return updated;
    }

    final item = ReadingItemModel.fromManga(
      manga,
      status: status,
      isFavorite: isFavorite,
    );
    await _repo.upsertItem(item);
    await _refreshAndSync();
    return item;
  }

  Future<void> toggleFavorite(MangaModel manga) async {
    final existing = findByManga(manga.sourceId, manga.id, title: manga.title);
    if (existing == null) {
      await saveToLibrary(manga, isFavorite: true);
      return;
    }
    final updated = existing.copyWith(isFavorite: !existing.isFavorite);
    await _repo.upsertItem(updated);
    await _refreshAndSync();
  }

  Future<void> setLibraryStatus(String id, MangaLibraryStatus status) async {
    final items = state.valueOrNull ?? const [];
    final idx = items.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    await _repo.upsertItem(items[idx].copyWith(libraryStatus: status));
    await _refreshAndSync();
  }

  Future<void> setReadingMode(String id, MangaReadingMode mode) async {
    final items = state.valueOrNull ?? const [];
    final idx = items.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    await _repo.upsertItem(items[idx].copyWith(readingMode: mode));
    await _refreshAndSync();
  }

  Future<void> setAdultFlag(String id, bool isAdult) async {
    final items = state.valueOrNull ?? const [];
    final idx = items.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    await _repo.upsertItem(items[idx].copyWith(isAdult: isAdult));
    await _refreshAndSync();
  }

  Future<void> markChapterRead(
    MangaModel manga,
    MangaChapterModel chapter, {
    int pageIndex = 0,
    bool updateHasNew = true,
  }) async {
    final base = findByManga(manga.sourceId, manga.id, title: manga.title) ??
        ReadingItemModel.fromManga(
          manga,
          status: MangaLibraryStatus.reading,
        );

    final keys = Set<String>.from(base.readChapterKeys)
      ..add(normalizeChapterKey(chapter.chapter));
    final ids = Set<String>.from(base.readChapterIds)..add(chapter.id);

    final lastNum = double.tryParse(base.latestKnownChapter) ?? -1;
    final chNum = chapter.numericChapter;
    final hasNew = updateHasNew
        ? (lastNum > chNum && chNum >= 0 ? base.hasNewChapters : false)
        : base.hasNewChapters;

    final chIsPtBr = chapter.language.toLowerCase() == 'pt-br' ||
        chapter.language.toLowerCase() == 'pt';
    final nextHasPtBr = (base.hasPtBr == true || chIsPtBr || manga.hasPtBr == true)
        ? true
        : (manga.hasPtBr ?? base.hasPtBr);

    final nextStatus =
        base.libraryStatus == MangaLibraryStatus.planToRead ||
                base.libraryStatus == MangaLibraryStatus.onHold
            ? MangaLibraryStatus.reading
            : base.libraryStatus;

    final updated = base.copyWith(
      libraryStatus: nextStatus,
      readChapterKeys: keys,
      readChapterIds: ids,
      lastReadChapter: chapter.chapter,
      lastReadChapterId: chapter.id,
      lastReadPage: pageIndex,
      hasNewChapters: hasNew,
      hasPtBr: nextHasPtBr,
      lastReadAt: DateTime.now(),
    );
    await _repo.upsertItem(updated);
    await _refreshAndSync();
  }

  Future<void> markChaptersBatchRead(
    MangaModel manga,
    List<MangaChapterModel> chapters,
  ) async {
    if (chapters.isEmpty) return;
    final base = findByManga(manga.sourceId, manga.id, title: manga.title) ??
        ReadingItemModel.fromManga(
          manga,
          status: MangaLibraryStatus.reading,
        );

    final keys = Set<String>.from(base.readChapterKeys);
    final ids = Set<String>.from(base.readChapterIds);
    MangaChapterModel highest = chapters.first;
    for (final ch in chapters) {
      keys.add(normalizeChapterKey(ch.chapter));
      ids.add(ch.id);
      if (ch.numericChapter >= highest.numericChapter) {
        highest = ch;
      }
    }

    final updated = base.copyWith(
      libraryStatus: base.libraryStatus == MangaLibraryStatus.planToRead
          ? MangaLibraryStatus.reading
          : base.libraryStatus,
      readChapterKeys: keys,
      readChapterIds: ids,
      lastReadChapter: highest.chapter,
      lastReadChapterId: highest.id,
      lastReadAt: DateTime.now(),
    );
    await _repo.upsertItem(updated);
    await _refreshAndSync();
  }

  Future<void> unmarkChapterRead(
    String id,
    MangaChapterModel chapter,
  ) async {
    final items = state.valueOrNull ?? const [];
    final idx = items.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    final base = items[idx];
    final keys = Set<String>.from(base.readChapterKeys)
      ..remove(normalizeChapterKey(chapter.chapter));
    final ids = Set<String>.from(base.readChapterIds)..remove(chapter.id);
    await _repo.upsertItem(
      base.copyWith(
        readChapterKeys: keys,
        readChapterIds: ids,
      ),
    );
    await _refreshAndSync();
  }

  /// Atualiza o último capítulo conhecido, sinaliza o selo `NEW` se houver
  /// novidade e corrige metadados locais (ex.: título que antes vinha em
  /// `ko-ro`, tags em inglês ou sinopse atualizada).
  Future<void> syncLatestChapter(
    MangaModel manga,
    List<MangaChapterModel> chapters,
  ) async {
    final existing = findByManga(
      manga.sourceId,
      manga.id,
      title: manga.title,
      altTitles: manga.altTitles,
    );
    if (existing == null) return;

    var latestChapter = existing.latestKnownChapter;
    var hasNew = existing.hasNewChapters;
    var hasPtInChapters = false;
    if (chapters.isNotEmpty) {
      MangaChapterModel latest = chapters.first;
      for (final ch in chapters) {
        if (ch.numericChapter >= latest.numericChapter) latest = ch;
        final lang = ch.language.toLowerCase();
        if (lang == 'pt-br' || lang == 'pt') hasPtInChapters = true;
      }
      final latestNum = latest.numericChapter;
      final readNum = double.tryParse(existing.lastReadChapter) ?? -1;
      latestChapter = latest.chapter;
      hasNew = latestNum > readNum &&
          !existing.isChapterRead(latest.id, latest.chapter);
    }

    final newHasPtBr = (existing.hasPtBr == true ||
            hasPtInChapters ||
            manga.hasPtBr == true)
        ? true
        : (manga.hasPtBr ?? existing.hasPtBr);

    final newTitle = (manga.title.isNotEmpty && manga.title != 'Sem título')
        ? manga.title
        : existing.title;
    final newTags = manga.tags.isNotEmpty ? manga.tags : existing.tags;
    final newDesc = manga.description.isNotEmpty
        ? manga.description
        : existing.description;
    final newAuthor = manga.author.isNotEmpty ? manga.author : existing.author;
    final newIsAdult = existing.isAdult || manga.isAdult;
    final newAlts = mergeAltTitles(
      [existing.title, ...existing.altTitles],
      [manga.title, ...manga.altTitles],
      excludePrimary: newTitle,
    );

    final tagsChanged = newTags.join('|') != existing.tags.join('|');
    if (existing.latestKnownChapter == latestChapter &&
        existing.hasNewChapters == hasNew &&
        existing.title == newTitle &&
        !tagsChanged &&
        existing.description == newDesc &&
        existing.author == newAuthor &&
        existing.hasPtBr == newHasPtBr &&
        existing.isAdult == newIsAdult &&
        newAlts.join('|') == existing.altTitles.join('|')) {
      return;
    }

    await _repo.upsertItem(
      existing.copyWith(
        title: newTitle,
        tags: newTags,
        altTitles: newAlts,
        description: newDesc,
        author: newAuthor,
        hasPtBr: newHasPtBr,
        isAdult: newIsAdult,
        latestKnownChapter: latestChapter,
        hasNewChapters: hasNew,
      ),
    );
    state = AsyncData(await _repo.loadItems());
  }

  /// Salva a fonte de capítulos preferida e o título alternativo para uma obra,
  /// adicionando o nome correspondente em `altTitles` (e mesclando duplicatas).
  Future<void> saveSourcePreference(
    MangaModel manga, {
    required String chapterSourceId,
    String? altSearchTitle,
    String? matchedTitle,
    bool? hasPtBr,
  }) async {
    final existing = findByManga(
      manga.sourceId,
      manga.id,
      title: manga.title,
      altTitles: [
        ...manga.altTitles,
        if (matchedTitle != null && matchedTitle.isNotEmpty) matchedTitle,
      ],
    );
    if (existing == null) return;

    final nextAlts = mergeAltTitles(
      existing.altTitles,
      [
        ...manga.altTitles,
        if (altSearchTitle != null && altSearchTitle.trim().isNotEmpty)
          altSearchTitle.trim(),
        if (matchedTitle != null && matchedTitle.trim().isNotEmpty)
          matchedTitle.trim(),
      ],
      excludePrimary: existing.title,
    );
    final updated = existing.copyWith(
      altTitles: nextAlts,
      preferredChapterSourceId: chapterSourceId,
      preferredAltSearchTitle: altSearchTitle?.trim() ??
          existing.preferredAltSearchTitle,
      hasPtBr: (existing.hasPtBr == true || hasPtBr == true)
          ? true
          : (hasPtBr ?? existing.hasPtBr),
    );
    await _repo.upsertItem(updated);
    await _refreshAndSync();
  }

  /// Mescla manualmente duas entradas da biblioteca em uma única obra.
  Future<void> mergeItemsById(String primaryId, String secondaryId) async {
    if (primaryId == secondaryId) return;
    final current = List<ReadingItemModel>.from(await _repo.loadItems());
    final idxA = current.indexWhere((e) => e.id == primaryId);
    final idxB = current.indexWhere((e) => e.id == secondaryId);
    if (idxA == -1 || idxB == -1) return;

    final merged = mergeReadingItems(current[idxA], current[idxB]);
    current.removeWhere((e) => e.id == primaryId || e.id == secondaryId);
    current.insert(0, merged);
    await _repo.saveItems(current);
    await _refreshAndSync();
  }

  Future<void> removeItem(String id) async {
    await _repo.removeItem(id);
    await _refreshAndSync();
  }

  Future<void> restoreItem(ReadingItemModel item) async {
    await _repo.upsertItem(item);
    await _refreshAndSync();
  }
}
