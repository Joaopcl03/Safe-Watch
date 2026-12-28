import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safe_watch/core/api/clients/tmdb_client.dart';
import 'package:safe_watch/core/api/clients/trakt_client.dart';
import 'package:safe_watch/core/config/env_config.dart';
import 'package:safe_watch/features/profile/controllers/google_drive_sync_controller.dart';
import 'package:safe_watch/features/search/models/media_model.dart';
import 'package:safe_watch/features/search/models/season_model.dart';
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';
import 'package:safe_watch/features/watched_list/repositories/trakt_repository.dart';
import 'package:safe_watch/features/watched_list/repositories/trakt_repository_interface.dart';
import 'package:safe_watch/features/watched_list/repositories/watched_list_repository.dart';
import 'package:safe_watch/features/watched_list/repositories/watched_list_repository_interface.dart';

// ============================================================================
// Safe Watch — Watched List Controller (Riverpod)
// ============================================================================

final traktClientProvider = Provider<TraktClient>((ref) => TraktClient());

final watchedListRepositoryProvider =
    Provider<WatchedListRepositoryInterface>((ref) => WatchedListRepository());

final traktRepositoryProvider = Provider<TraktRepositoryInterface?>((ref) {
  if (!EnvConfig.isTraktConfigured) return null;
  return TraktRepository(traktClient: ref.watch(traktClientProvider));
});

final watchedListControllerProvider =
    AsyncNotifierProvider<WatchedListController, List<WatchedItemModel>>(
  WatchedListController.new,
);

String _todayIsoDate() {
  final now = DateTime.now();
  return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
}

class WatchedListController extends AsyncNotifier<List<WatchedItemModel>> {
  late WatchedListRepositoryInterface _localRepository;
  TraktRepositoryInterface? _traktRepository;

  @override
  Future<List<WatchedItemModel>> build() async {
    _localRepository = ref.watch(watchedListRepositoryProvider);
    _traktRepository = ref.watch(traktRepositoryProvider);
    return _localRepository.getWatchedItems();
  }

  WatchedItemModel? findById(String id) {
    final list = state.valueOrNull ?? const [];
    for (final item in list) {
      if (item.id == id) return item;
    }
    return null;
  }

  WatchedItemModel? findByMedia(int mediaId, MediaType type) {
    final list = state.valueOrNull ?? const [];
    for (final item in list) {
      if (item.mediaId == mediaId && item.mediaType == type) return item;
    }
    return null;
  }

  Future<void> _refreshState({bool triggerDriveSync = true}) async {
    state = AsyncData(await _localRepository.getWatchedItems());
    if (triggerDriveSync) {
      ref.read(googleDriveSyncControllerProvider.notifier).scheduleAutoSync();
    }
  }

  /// Adiciona uma mídia à biblioteca (se ainda não estiver).
  Future<WatchedItemModel> addToWatched(MediaModel media) async {
    final existing = findByMedia(media.id, media.mediaType);
    if (existing != null) return existing;

    final item = WatchedItemModel.fromMedia(
      media,
      status: WatchedStatus.wantToWatch,
    );
    await _localRepository.addWatchedItem(item);

    if (_traktRepository != null) {
      try {
        await _traktRepository!.addToWatchlist([media]);
      } catch (_) {}
    }

    await _refreshState();
    return item;
  }

  /// Remove um item da biblioteca.
  Future<void> removeFromWatched(String id) async {
    await _localRepository.removeWatchedItem(id);
    await _refreshState();
  }

  /// Alterna o status de um item entre assistido e não assistido.
  Future<void> toggleStatus(String id) async {
    final item = findById(id);
    if (item == null) return;

    final newStatus = item.status == WatchedStatus.watched
        ? WatchedStatus.wantToWatch
        : WatchedStatus.watched;

    final now = DateTime.now();
    final updatedItem = item.copyWith(
      status: newStatus,
      watchedAt: newStatus == WatchedStatus.watched ? now : null,
      clearWatchedAt: newStatus != WatchedStatus.watched,
      watchCount: !item.isTvShow
          ? (newStatus == WatchedStatus.watched
              ? (item.watchCount > 0 ? item.watchCount : 1)
              : 0)
          : item.watchCount,
    );

    await _localRepository.updateWatchedItem(updatedItem);

    if (_traktRepository != null) {
      try {
        if (newStatus == WatchedStatus.watched) {
          await _traktRepository!.syncToHistory([updatedItem]);
        } else {
          await _traktRepository!.removeFromHistory([updatedItem]);
        }
      } catch (_) {}
    }

    await _refreshState();
  }

  /// Incrementa a contagem de visualizações de um filme (+1 rewatch).
  Future<void> incrementMovieRewatch(String id) async {
    final item = findById(id);
    if (item == null) return;
    final nextCount = (item.watchCount > 0 ? item.watchCount : 1) + 1;
    final updated = item.copyWith(
      status: WatchedStatus.watched,
      watchedAt: DateTime.now(),
      watchCount: nextCount,
    );
    await _localRepository.updateWatchedItem(updated);
    await _refreshState();
  }

  /// Marca um episódio como assistido (contagem >= 1).
  Future<void> markEpisodeWatched(
    String itemId,
    int season,
    int episode, {
    int? runtimeMinutes,
    MediaModel? mediaIfNew,
  }) async {
    var item = findById(itemId);
    if (item == null && mediaIfNew != null) {
      item = await addToWatched(mediaIfNew);
    }
    if (item == null) return;

    final key = WatchedItemModel.episodeKey(season, episode);
    final updatedEps = Map<String, int>.from(item.watchedEpisodes);
    if ((updatedEps[key] ?? 0) < 1) {
      updatedEps[key] = 1;
    }
    final updatedDates = Map<String, String>.from(item.episodeWatchDates);
    updatedDates[key] = _todayIsoDate();

    final isNewMax = season > item.seasonProgress ||
        (season == item.seasonProgress && episode > item.episodeProgress);
    final newCount = updatedEps.length;
    final completed = item.totalEpisodes > 0 && newCount >= item.totalEpisodes;

    final updated = item.copyWith(
      watchedEpisodes: updatedEps,
      episodeWatchDates: updatedDates,
      watchedAt: DateTime.now(),
      seasonProgress: isNewMax ? season : item.seasonProgress,
      episodeProgress: isNewMax ? episode : item.episodeProgress,
      episodeRuntime: (runtimeMinutes != null && runtimeMinutes > 0)
          ? runtimeMinutes
          : item.episodeRuntime,
      status: completed ? WatchedStatus.watched : WatchedStatus.wantToWatch,
      importedEpisodesWatched:
          newCount > item.importedEpisodesWatched ? newCount : item.importedEpisodesWatched,
    );
    await _localRepository.updateWatchedItem(updated);
    await _refreshState();
  }

  /// Marca vários episódios como assistidos em lote.
  ///
  /// **Importante:** nunca sobrescreve nem incrementa episódios que já estão
  /// marcados (`watchCount >= 1`). Apenas preenche os não assistidos com `1`.
  Future<void> markEpisodesWatchedBatch(
    String itemId,
    List<(int season, int episode)> episodes, {
    MediaModel? mediaIfNew,
  }) async {
    if (episodes.isEmpty) return;
    var item = findById(itemId);
    if (item == null && mediaIfNew != null) {
      item = await addToWatched(mediaIfNew);
    }
    if (item == null) return;

    final updatedEps = Map<String, int>.from(item.watchedEpisodes);
    final updatedDates = Map<String, String>.from(item.episodeWatchDates);
    final today = _todayIsoDate();
    var maxSeason = item.seasonProgress;
    var maxEpisode = item.episodeProgress;

    for (final (season, episode) in episodes) {
      final key = WatchedItemModel.episodeKey(season, episode);
      if ((updatedEps[key] ?? 0) == 0) {
        updatedEps[key] = 1;
        updatedDates[key] = today;
      }
      if (season > maxSeason || (season == maxSeason && episode > maxEpisode)) {
        maxSeason = season;
        maxEpisode = episode;
      }
    }

    final newCount = updatedEps.length;
    final completed = item.totalEpisodes > 0 && newCount >= item.totalEpisodes;

    final updated = item.copyWith(
      watchedEpisodes: updatedEps,
      episodeWatchDates: updatedDates,
      watchedAt: DateTime.now(),
      seasonProgress: maxSeason,
      episodeProgress: maxEpisode,
      status: completed ? WatchedStatus.watched : WatchedStatus.wantToWatch,
      importedEpisodesWatched:
          newCount > item.importedEpisodesWatched
              ? newCount
              : item.importedEpisodesWatched,
    );
    await _localRepository.updateWatchedItem(updated);
    await _refreshState();
  }

  /// Desmarca um episódio como não assistido.
  Future<void> unmarkEpisodeWatched(
    String itemId,
    int season,
    int episode,
  ) async {
    final item = findById(itemId);
    if (item == null) return;
    final key = WatchedItemModel.episodeKey(season, episode);
    final updatedEps = Map<String, int>.from(item.watchedEpisodes)..remove(key);
    final updatedDates = Map<String, String>.from(item.episodeWatchDates)
      ..remove(key);

    final updated = item.copyWith(
      watchedEpisodes: updatedEps,
      episodeWatchDates: updatedDates,
      status: WatchedStatus.wantToWatch,
      importedEpisodesWatched: updatedEps.length,
    );
    await _localRepository.updateWatchedItem(updated);
    await _refreshState();
  }

  /// Reassistido (+1): incrementa contador do episódio (×2, ×3...).
  Future<void> rewatchEpisode(String itemId, int season, int episode) async {
    final item = findById(itemId);
    if (item == null) return;
    final key = WatchedItemModel.episodeKey(season, episode);
    final updatedEps = Map<String, int>.from(item.watchedEpisodes);
    updatedEps[key] = (updatedEps[key] ?? 0) + 1;
    final updatedDates = Map<String, String>.from(item.episodeWatchDates);
    updatedDates[key] = _todayIsoDate();

    final updated = item.copyWith(
      watchedEpisodes: updatedEps,
      episodeWatchDates: updatedDates,
      watchedAt: DateTime.now(),
    );
    await _localRepository.updateWatchedItem(updated);
    await _refreshState();
  }

  /// Define contagem exata de visualizações do episódio (ex: 1 = "Assistido uma vez").
  Future<void> setEpisodeWatchCount(
    String itemId,
    int season,
    int episode,
    int count,
  ) async {
    if (count <= 0) {
      await unmarkEpisodeWatched(itemId, season, episode);
      return;
    }
    final item = findById(itemId);
    if (item == null) return;
    final key = WatchedItemModel.episodeKey(season, episode);
    final updatedEps = Map<String, int>.from(item.watchedEpisodes);
    updatedEps[key] = count;
    final updated = item.copyWith(
      watchedEpisodes: updatedEps,
      watchedAt: DateTime.now(),
    );
    await _localRepository.updateWatchedItem(updated);
    await _refreshState();
  }

  /// Marca ou desmarca todos os episódios de uma temporada.
  Future<void> toggleSeasonWatched(
    String itemId,
    int seasonNumber,
    List<int> episodeNumbers, {
    MediaModel? mediaIfNew,
  }) async {
    var item = findById(itemId);
    if (item == null && mediaIfNew != null) {
      item = await addToWatched(mediaIfNew);
    }
    if (item == null || episodeNumbers.isEmpty) return;

    final updatedEps = Map<String, int>.from(item.watchedEpisodes);
    final updatedDates = Map<String, String>.from(item.episodeWatchDates);
    final allWatched = episodeNumbers.every(
      (e) => (updatedEps[WatchedItemModel.episodeKey(seasonNumber, e)] ?? 0) > 0,
    );
    final today = _todayIsoDate();

    if (allWatched) {
      for (final ep in episodeNumbers) {
        final key = WatchedItemModel.episodeKey(seasonNumber, ep);
        updatedEps.remove(key);
        updatedDates.remove(key);
      }
    } else {
      for (final ep in episodeNumbers) {
        final key = WatchedItemModel.episodeKey(seasonNumber, ep);
        if ((updatedEps[key] ?? 0) < 1) updatedEps[key] = 1;
        updatedDates.putIfAbsent(key, () => today);
      }
    }

    final completed =
        item.totalEpisodes > 0 && updatedEps.length >= item.totalEpisodes;
    final updated = item.copyWith(
      watchedEpisodes: updatedEps,
      episodeWatchDates: updatedDates,
      watchedAt: allWatched ? item.watchedAt : DateTime.now(),
      status: completed ? WatchedStatus.watched : WatchedStatus.wantToWatch,
      importedEpisodesWatched: updatedEps.length > item.importedEpisodesWatched
          ? updatedEps.length
          : item.importedEpisodesWatched,
    );
    await _localRepository.updateWatchedItem(updated);
    await _refreshState();
  }

  /// Marca ou desmarca uma lista arbitrária de pares canônicos `(season, episode)`.
  ///
  /// Usado por temporadas virtuais (episode groups / split-cour), onde episódios
  /// da mesma temporada exibida podem ter chaves canônicas diferentes no TMDB.
  Future<void> toggleEpisodesBatch(
    String itemId,
    List<(int season, int episode)> episodes, {
    MediaModel? mediaIfNew,
  }) async {
    var item = findById(itemId);
    if (item == null && mediaIfNew != null) {
      item = await addToWatched(mediaIfNew);
    }
    if (item == null || episodes.isEmpty) return;

    final updatedEps = Map<String, int>.from(item.watchedEpisodes);
    final updatedDates = Map<String, String>.from(item.episodeWatchDates);
    final allWatched = episodes.every(
      (p) => (updatedEps[WatchedItemModel.episodeKey(p.$1, p.$2)] ?? 0) > 0,
    );
    final today = _todayIsoDate();

    if (allWatched) {
      for (final (season, ep) in episodes) {
        final key = WatchedItemModel.episodeKey(season, ep);
        updatedEps.remove(key);
        updatedDates.remove(key);
      }
    } else {
      for (final (season, ep) in episodes) {
        final key = WatchedItemModel.episodeKey(season, ep);
        if ((updatedEps[key] ?? 0) < 1) updatedEps[key] = 1;
        updatedDates.putIfAbsent(key, () => today);
      }
    }

    final completed =
        item.totalEpisodes > 0 && updatedEps.length >= item.totalEpisodes;
    final updated = item.copyWith(
      watchedEpisodes: updatedEps,
      episodeWatchDates: updatedDates,
      watchedAt: allWatched ? item.watchedAt : DateTime.now(),
      status: completed ? WatchedStatus.watched : WatchedStatus.wantToWatch,
      importedEpisodesWatched: updatedEps.length > item.importedEpisodesWatched
          ? updatedEps.length
          : item.importedEpisodesWatched,
    );
    await _localRepository.updateWatchedItem(updated);
    await _refreshState();
  }

  /// Marca todos os episódios de todas as temporadas (exceto especiais) como assistidos.
  Future<void> markAllEpisodesWatched(
    String itemId,
    List<SeasonModel> seasons, {
    MediaModel? mediaIfNew,
  }) async {
    var item = findById(itemId);
    if (item == null && mediaIfNew != null) {
      item = await addToWatched(mediaIfNew);
    }
    if (item == null) return;

    final updatedEps = Map<String, int>.from(item.watchedEpisodes);
    final updatedDates = Map<String, String>.from(item.episodeWatchDates);
    final today = _todayIsoDate();

    for (final s in seasons) {
      if (s.seasonNumber <= 0) continue;
      final count = s.episodes.isNotEmpty ? s.episodes.length : s.episodeCount;
      for (var ep = 1; ep <= count; ep++) {
        final key = WatchedItemModel.episodeKey(s.seasonNumber, ep);
        if ((updatedEps[key] ?? 0) < 1) updatedEps[key] = 1;
        updatedDates.putIfAbsent(key, () => today);
      }
    }

    final updated = item.copyWith(
      watchedEpisodes: updatedEps,
      episodeWatchDates: updatedDates,
      watchedAt: DateTime.now(),
      status: WatchedStatus.watched,
      importedEpisodesWatched: updatedEps.length,
    );
    await _localRepository.updateWatchedItem(updated);
    await _refreshState();
  }

  Future<void> toggleFavorite(String id) async {
    final item = findById(id);
    if (item == null) return;
    await _localRepository.updateWatchedItem(
      item.copyWith(isFavorite: !item.isFavorite),
    );
    await _refreshState();
  }

  Future<void> toggleWatchLater(String id) async {
    final item = findById(id);
    if (item == null) return;
    await _localRepository.updateWatchedItem(
      item.copyWith(isWatchLater: !item.isWatchLater),
    );
    await _refreshState();
  }

  Future<void> toggleArchived(String id) async {
    final item = findById(id);
    if (item == null) return;
    await _localRepository.updateWatchedItem(
      item.copyWith(isArchived: !item.isArchived),
    );
    await _refreshState();
  }

  Future<void> setCustomArtwork(
    String id, {
    String? posterUrl,
    bool clearPoster = false,
    String? backdropUrl,
    bool clearBackdrop = false,
  }) async {
    final item = findById(id);
    if (item == null) return;
    await _localRepository.updateWatchedItem(
      item.copyWith(
        customPosterUrl: posterUrl,
        clearCustomPoster: clearPoster,
        customBackdropUrl: backdropUrl,
        clearCustomBackdrop: clearBackdrop,
      ),
    );
    await _refreshState();
  }

  /// Atualiza metadados de um item com os dados frescos retornados pelo TMDB.
  Future<void> enrichItemFromTmdb(String itemId, MediaModel detailed) async {
    final item = findById(itemId);
    if (item == null) return;

    final updated = item.copyWith(
      mediaId: detailed.id > 0 ? detailed.id : item.mediaId,
      title: detailed.title.isNotEmpty ? detailed.title : item.title,
      posterPath: detailed.posterPath.isNotEmpty
          ? detailed.posterPath
          : item.posterPath,
      backdropPath: detailed.backdropPath.isNotEmpty
          ? detailed.backdropPath
          : item.backdropPath,
      overview:
          detailed.overview.isNotEmpty ? detailed.overview : item.overview,
      releaseDate: detailed.releaseDate.isNotEmpty
          ? detailed.releaseDate
          : item.releaseDate,
      showStatus:
          detailed.status.isNotEmpty ? detailed.status : item.showStatus,
      genres: detailed.genres.isNotEmpty ? detailed.genres : item.genres,
      networks:
          detailed.networks.isNotEmpty ? detailed.networks : item.networks,
      totalSeasons: detailed.numberOfSeasons > 0
          ? detailed.numberOfSeasons
          : item.totalSeasons,
      totalEpisodes: detailed.numberOfEpisodes > 0
          ? detailed.numberOfEpisodes
          : item.totalEpisodes,
      episodeRuntime: detailed.isTvShow && detailed.runtime > 0
          ? detailed.runtime
          : item.episodeRuntime,
      movieRuntime: !detailed.isTvShow && detailed.runtime > 0
          ? detailed.runtime
          : item.movieRuntime,
      voteAverage:
          detailed.voteAverage > 0 ? detailed.voteAverage : item.voteAverage,
    );
    await _localRepository.updateWatchedItem(updated);
    await _refreshState();
  }

  /// Atualiza pôsteres e metadados em lote via TMDB para itens sem poster/ID TMDB.
  Future<int> enrichBatchFromTmdb({
    required TmdbClient tmdbClient,
    int maxItems = 100,
    void Function(int done, int total, int updated)? onProgress,
  }) async {
    final items = List<WatchedItemModel>.from(state.valueOrNull ?? const []);
    final candidateIndices = <int>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (!item.hasTmdbId || item.posterPath.isEmpty) {
        candidateIndices.add(i);
      }
    }
    // Prioriza favoritos e séries já iniciadas.
    candidateIndices.sort((a, b) {
      final sa = (items[a].isFavorite ? 100 : 0) +
          (items[a].hasStarted ? 50 : 0) +
          (items[a].isTvShow ? 10 : 0);
      final sb = (items[b].isFavorite ? 100 : 0) +
          (items[b].hasStarted ? 50 : 0) +
          (items[b].isTvShow ? 10 : 0);
      return sb.compareTo(sa);
    });

    final targets = candidateIndices.take(maxItems).toList();
    var updatedCount = 0;
    for (var idx = 0; idx < targets.length; idx++) {
      final i = targets[idx];
      final item = items[i];
      try {
        Map<String, dynamic>? match;
        if (item.isTvShow && item.tvdbId != null && item.tvdbId! > 0) {
          final findRes = await tmdbClient.findByTvdbId(item.tvdbId!);
          final tvRes = findRes['tv_results'] as List<dynamic>?;
          if (tvRes != null && tvRes.isNotEmpty) {
            match = tvRes.first as Map<String, dynamic>;
          }
        }
        if (match == null) {
          final res = item.isTvShow
              ? await tmdbClient.searchTv(item.title)
              : await tmdbClient.searchMovie(item.title);
          final list = res['results'] as List<dynamic>?;
          if (list != null && list.isNotEmpty) {
            match = list.first as Map<String, dynamic>;
          }
        }
        if (match != null) {
          final m = MediaModel.fromTmdbJson(match, forceType: item.mediaType);
          items[i] = item.copyWith(
            mediaId: m.id > 0 ? m.id : item.mediaId,
            title: m.title.isNotEmpty ? m.title : item.title,
            posterPath:
                m.posterPath.isNotEmpty ? m.posterPath : item.posterPath,
            backdropPath:
                m.backdropPath.isNotEmpty ? m.backdropPath : item.backdropPath,
            overview: m.overview.isNotEmpty ? m.overview : item.overview,
            releaseDate:
                m.releaseDate.isNotEmpty ? m.releaseDate : item.releaseDate,
            voteAverage:
                m.voteAverage > 0 ? m.voteAverage : item.voteAverage,
          );
          updatedCount++;
        }
      } catch (_) {}
      onProgress?.call(idx + 1, targets.length, updatedCount);
    }

    if (updatedCount > 0) {
      await _localRepository.saveAllItems(items);
      await _refreshState();
    }
    return updatedCount;
  }

  /// Limpa todos os dados locais da biblioteca (usado no logout / reset).
  Future<void> clearAllLocalData() async {
    await _localRepository.clearAllLocalData();
    state = const AsyncData([]);
  }

  Future<String> exportBackupJson() => _localRepository.exportBackupJson();

  Future<void> importBackupJson(String jsonString) async {
    await _localRepository.importBackupJson(jsonString);
    await _refreshState(triggerDriveSync: false);
  }

  Future<void> importMergedBackupJson(String jsonString) async {
    await _localRepository.importMergedBackupJson(jsonString);
    await _refreshState(triggerDriveSync: false);
  }

  Future<void> updateProgress({
    required String id,
    required int season,
    required int episode,
  }) async {
    await markEpisodeWatched(id, season, episode);
  }

  Future<void> checkin({
    required int tmdbId,
    required MediaType mediaType,
    int? seasonNumber,
    int? episodeNumber,
  }) async {
    if (_traktRepository == null) return;
    await _traktRepository!.checkin(
      tmdbId: tmdbId,
      mediaType: mediaType,
      seasonNumber: seasonNumber,
      episodeNumber: episodeNumber,
    );
  }

  Future<void> cancelCheckin() async {
    if (_traktRepository == null) return;
    await _traktRepository!.cancelCheckin();
  }
}
