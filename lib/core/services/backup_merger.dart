import 'dart:convert';

import 'package:safe_watch/core/utils/url_security.dart';
import 'package:safe_watch/features/profile/models/custom_list_model.dart';
import 'package:safe_watch/features/profile/models/user_profile_model.dart';
import 'package:safe_watch/features/reading/models/custom_manga_source_config.dart';
import 'package:safe_watch/features/reading/models/reading_item_model.dart';
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';

// ============================================================================
// Safe Watch — Merge inteligente de backups (evita perda entre dispositivos)
// ============================================================================

/// Mescla dois backups JSON em formato string, preservando o máximo progresso
/// e unindo listas, biblioteca de leitura e fontes personalizadas.
String mergeBackupJsonStrings(String localJson, String remoteJson) {
  final localMap = _decodeBackupMap(localJson);
  final remoteMap = _decodeBackupMap(remoteJson);
  return jsonEncode(mergeBackupMaps(localMap, remoteMap));
}

Map<String, dynamic> _decodeBackupMap(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return const {};
  final decoded = jsonDecode(trimmed);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Backup JSON inválido: esperado objeto raiz.');
  }
  return decoded;
}

/// Mescla dois mapas de backup (local + remoto) sem descartar itens de nenhum lado.
Map<String, dynamic> mergeBackupMaps(
  Map<String, dynamic> local,
  Map<String, dynamic> remote,
) {
  final mergedItems = _mergeWatchedItems(
    _parseWatchedItems(local['items']),
    _parseWatchedItems(remote['items']),
  );

  final mergedLists = _mergeCustomLists(
    _parseCustomLists(local['customLists']),
    _parseCustomLists(remote['customLists']),
  );

  final mergedReading = deduplicateReadingItems([
    ..._parseReadingItems(local['readingLibrary']),
    ..._parseReadingItems(remote['readingLibrary']),
  ]);

  final mergedSources = _mergeCustomSources(
    _parseCustomSources(local['customReadingSources']),
    _parseCustomSources(remote['customReadingSources']),
  );

  final mergedProfile = _mergeProfile(
    _parseProfile(local['profile']),
    _parseProfile(remote['profile']),
  );

  final mergedReadingSettings = _mergeReadingSettings(
    local['readingSettings'],
    remote['readingSettings'],
  );

  return {
    'version': 3,
    'exportedAt': DateTime.now().toUtc().toIso8601String(),
    'profile': mergedProfile.toJson(),
    'customLists': mergedLists.map((e) => e.toJson()).toList(),
    'items': mergedItems.map((e) => e.toJson()).toList(),
    'readingLibrary': mergedReading.map((e) => e.toJson()).toList(),
    'customReadingSources': mergedSources.map((e) => e.toJson()).toList(),
    if (mergedReadingSettings.isNotEmpty)
      'readingSettings': mergedReadingSettings,
  };
}

List<WatchedItemModel> _parseWatchedItems(dynamic raw) {
  if (raw is! List<dynamic>) return const [];
  final out = <WatchedItemModel>[];
  for (final entry in raw) {
    if (entry is! Map<String, dynamic>) continue;
    try {
      out.add(WatchedItemModel.fromJson(entry));
    } catch (_) {}
  }
  return out;
}

List<CustomListModel> _parseCustomLists(dynamic raw) {
  if (raw is! List<dynamic>) return const [];
  final out = <CustomListModel>[];
  for (final entry in raw) {
    if (entry is! Map<String, dynamic>) continue;
    try {
      out.add(CustomListModel.fromJson(entry));
    } catch (_) {}
  }
  return out;
}

List<ReadingItemModel> _parseReadingItems(dynamic raw) {
  if (raw is! List<dynamic>) return const [];
  final out = <ReadingItemModel>[];
  for (final entry in raw) {
    if (entry is! Map<String, dynamic>) continue;
    try {
      final parsed = ReadingItemModel.fromJson(entry);
      if (parsed.id.isNotEmpty) out.add(parsed);
    } catch (_) {}
  }
  return out;
}

List<CustomMangaSourceConfig> _parseCustomSources(dynamic raw) {
  if (raw is! List<dynamic>) return const [];
  final out = <CustomMangaSourceConfig>[];
  for (final entry in raw) {
    if (entry is! Map<String, dynamic>) continue;
    try {
      final parsed = CustomMangaSourceConfig.fromJson(entry);
      if (parsed.id.isNotEmpty && isSafePublicHttpsUrl(parsed.baseUrl)) {
        out.add(parsed);
      }
    } catch (_) {}
  }
  return out;
}

UserProfileModel _parseProfile(dynamic raw) {
  if (raw is Map<String, dynamic>) {
    try {
      return UserProfileModel.fromJson(raw);
    } catch (_) {}
  }
  return const UserProfileModel();
}

List<WatchedItemModel> _mergeWatchedItems(
  List<WatchedItemModel> local,
  List<WatchedItemModel> remote,
) {
  final result = <WatchedItemModel>[...local];

  for (final rItem in remote) {
    final idx = result.indexWhere(
      (lItem) =>
          lItem.id == rItem.id ||
          (lItem.mediaId > 0 &&
              rItem.mediaId > 0 &&
              lItem.mediaId == rItem.mediaId &&
              lItem.mediaType == rItem.mediaType),
    );
    if (idx == -1) {
      result.add(rItem);
    } else {
      result[idx] = _mergeTwoWatchedItems(result[idx], rItem);
    }
  }

  return result;
}

WatchedItemModel _mergeTwoWatchedItems(
  WatchedItemModel a,
  WatchedItemModel b,
) {
  // Episódios: união mantendo a maior contagem de rewatches por chave.
  final mergedEps = Map<String, int>.from(a.watchedEpisodes);
  b.watchedEpisodes.forEach((key, count) {
    final current = mergedEps[key] ?? 0;
    if (count > current) mergedEps[key] = count;
  });

  // Datas de episódios: mantém a data ISO mais recente por chave.
  final mergedDates = Map<String, String>.from(a.episodeWatchDates);
  b.episodeWatchDates.forEach((key, date) {
    final current = mergedDates[key];
    if (current == null || date.compareTo(current) > 0) {
      mergedDates[key] = date;
    }
  });

  DateTime? pickLatest(DateTime? d1, DateTime? d2) {
    if (d1 == null) return d2;
    if (d2 == null) return d1;
    return d1.isAfter(d2) ? d1 : d2;
  }

  DateTime? pickEarliest(DateTime? d1, DateTime? d2) {
    if (d1 == null) return d2;
    if (d2 == null) return d1;
    return d1.isBefore(d2) ? d1 : d2;
  }

  final aTime = a.watchedAt ?? a.addedAt;
  final bTime = b.watchedAt ?? b.addedAt;
  final bIsNewer = aTime != null && bTime != null
      ? bTime.isAfter(aTime)
      : (aTime == null && bTime != null);
  final timesTie = aTime == bTime;

  final primary = bIsNewer ? b : a;
  final secondary = bIsNewer ? a : b;

  final totalSeasons =
      a.totalSeasons >= b.totalSeasons ? a.totalSeasons : b.totalSeasons;
  final totalEpisodes =
      a.totalEpisodes >= b.totalEpisodes ? a.totalEpisodes : b.totalEpisodes;
  final watchCount = a.watchCount >= b.watchCount ? a.watchCount : b.watchCount;

  final useBSkipped = b.seasonProgress > a.seasonProgress ||
      (b.seasonProgress == a.seasonProgress &&
          b.episodeProgress > a.episodeProgress);
  final seasonProgress = useBSkipped ? b.seasonProgress : a.seasonProgress;
  final episodeProgress = useBSkipped ? b.episodeProgress : a.episodeProgress;

  final isCompleted = primary.isTvShow
      ? (totalEpisodes > 0 && mergedEps.length >= totalEpisodes)
      : (watchCount > 0 ||
          a.status == WatchedStatus.watched ||
          b.status == WatchedStatus.watched);

  final mergedStatus = isCompleted
      ? WatchedStatus.watched
      : (a.status == WatchedStatus.watched || b.status == WatchedStatus.watched
          ? (primary.isTvShow ? primary.status : WatchedStatus.watched)
          : WatchedStatus.wantToWatch);

  return primary.copyWith(
    tvdbId: primary.tvdbId ?? secondary.tvdbId,
    title: primary.title.isNotEmpty ? primary.title : secondary.title,
    posterPath: primary.posterPath.isNotEmpty
        ? primary.posterPath
        : secondary.posterPath,
    backdropPath: primary.backdropPath.isNotEmpty
        ? primary.backdropPath
        : secondary.backdropPath,
    customPosterUrl:
        (primary.customPosterUrl != null && primary.customPosterUrl!.isNotEmpty)
            ? primary.customPosterUrl
            : secondary.customPosterUrl,
    customBackdropUrl: (primary.customBackdropUrl != null &&
            primary.customBackdropUrl!.isNotEmpty)
        ? primary.customBackdropUrl
        : secondary.customBackdropUrl,
    overview:
        primary.overview.isNotEmpty ? primary.overview : secondary.overview,
    releaseDate: primary.releaseDate.isNotEmpty
        ? primary.releaseDate
        : secondary.releaseDate,
    showStatus: primary.showStatus.isNotEmpty
        ? primary.showStatus
        : secondary.showStatus,
    genres: primary.genres.isNotEmpty ? primary.genres : secondary.genres,
    networks:
        primary.networks.isNotEmpty ? primary.networks : secondary.networks,
    status: mergedStatus,
    watchedAt: pickLatest(a.watchedAt, b.watchedAt),
    addedAt: pickEarliest(a.addedAt, b.addedAt),
    seasonProgress: seasonProgress,
    episodeProgress: episodeProgress,
    totalSeasons: totalSeasons,
    totalEpisodes: totalEpisodes,
    episodeRuntime: primary.episodeRuntime > 0
        ? primary.episodeRuntime
        : secondary.episodeRuntime,
    movieRuntime: primary.movieRuntime > 0
        ? primary.movieRuntime
        : secondary.movieRuntime,
    voteAverage:
        primary.voteAverage > 0 ? primary.voteAverage : secondary.voteAverage,
    isFavorite: timesTie ? (a.isFavorite || b.isFavorite) : primary.isFavorite,
    isArchived: timesTie ? primary.isArchived : primary.isArchived,
    isWatchLater: timesTie ? primary.isWatchLater : primary.isWatchLater,
    watchCount: watchCount,
    watchedEpisodes: mergedEps,
    episodeWatchDates: mergedDates,
    importedEpisodesWatched: a.importedEpisodesWatched >= b.importedEpisodesWatched
        ? a.importedEpisodesWatched
        : b.importedEpisodesWatched,
    importedRuntimeMinutes: a.importedRuntimeMinutes >= b.importedRuntimeMinutes
        ? a.importedRuntimeMinutes
        : b.importedRuntimeMinutes,
  );
}

List<CustomListModel> _mergeCustomLists(
  List<CustomListModel> local,
  List<CustomListModel> remote,
) {
  final byId = <String, CustomListModel>{};
  final order = <String>[];

  for (final list in [...local, ...remote]) {
    if (!byId.containsKey(list.id)) {
      byId[list.id] = list;
      order.add(list.id);
    } else {
      final existing = byId[list.id]!;
      final mergedIds = <String>[...existing.itemIds];
      for (final id in list.itemIds) {
        if (!mergedIds.contains(id)) mergedIds.add(id);
      }
      final mergedPosters = <String>[...existing.fallbackPosters];
      for (final p in list.fallbackPosters) {
        if (!mergedPosters.contains(p)) mergedPosters.add(p);
      }
      byId[list.id] = existing.copyWith(
        name: existing.name.isNotEmpty ? existing.name : list.name,
        itemIds: mergedIds,
        fallbackPosters: mergedPosters,
      );
    }
  }

  return [for (final id in order) byId[id]!];
}

List<CustomMangaSourceConfig> _mergeCustomSources(
  List<CustomMangaSourceConfig> local,
  List<CustomMangaSourceConfig> remote,
) {
  final result = <CustomMangaSourceConfig>[];
  final seenIds = <String>{};
  final seenUrls = <String>{};

  for (final src in [...local, ...remote]) {
    final normUrl = normalizeSafeHttpsUrl(src.baseUrl, stripPath: true);
    if (normUrl.isEmpty) continue;
    final lowerUrl = normUrl.toLowerCase();
    if (seenIds.contains(src.id) || seenUrls.contains(lowerUrl)) continue;
    seenIds.add(src.id);
    seenUrls.add(lowerUrl);
    result.add(
      CustomMangaSourceConfig(
        id: src.id,
        name: src.name,
        baseUrl: normUrl,
        isPtBr: src.isPtBr,
        isPrivate: src.isPrivate,
      ),
    );
  }
  return result;
}

UserProfileModel _mergeProfile(UserProfileModel local, UserProfileModel remote) {
  final localIsDefault =
      local.displayName.trim().isEmpty || local.displayName == 'Visitante';
  final remoteIsDefault =
      remote.displayName.trim().isEmpty || remote.displayName == 'Visitante';

  final primary = (localIsDefault && !remoteIsDefault) ? remote : local;
  final secondary = identical(primary, local) ? remote : local;

  int maxInt(int a, int b) => a >= b ? a : b;

  return primary.copyWith(
    displayName: primary.displayName.isNotEmpty
        ? primary.displayName
        : secondary.displayName,
    gender: primary.gender.isNotEmpty ? primary.gender : secondary.gender,
    country: primary.country.isNotEmpty ? primary.country : secondary.country,
    avatarUrl:
        primary.avatarUrl.isNotEmpty ? primary.avatarUrl : secondary.avatarUrl,
    coverUrl:
        primary.coverUrl.isNotEmpty ? primary.coverUrl : secondary.coverUrl,
    followingCount: maxInt(local.followingCount, remote.followingCount),
    followersCount: maxInt(local.followersCount, remote.followersCount),
    commentsCount: maxInt(local.commentsCount, remote.commentsCount),
    badges: primary.badges.isNotEmpty ? primary.badges : secondary.badges,
    importedStats: ImportedStats(
      totalSeriesRuntimeSeconds: maxInt(
        local.importedStats.totalSeriesRuntimeSeconds,
        remote.importedStats.totalSeriesRuntimeSeconds,
      ),
      totalMoviesRuntimeSeconds: maxInt(
        local.importedStats.totalMoviesRuntimeSeconds,
        remote.importedStats.totalMoviesRuntimeSeconds,
      ),
      epWatchCount: maxInt(
        local.importedStats.epWatchCount,
        remote.importedStats.epWatchCount,
      ),
      movieWatchCount: maxInt(
        local.importedStats.movieWatchCount,
        remote.importedStats.movieWatchCount,
      ),
      seriesFollowCount: maxInt(
        local.importedStats.seriesFollowCount,
        remote.importedStats.seriesFollowCount,
      ),
    ),
    ratingsSummary: RatingsSummary(
      tvRatingsCount: maxInt(
        local.ratingsSummary.tvRatingsCount,
        remote.ratingsSummary.tvRatingsCount,
      ),
      ratedTvShowsCount: maxInt(
        local.ratingsSummary.ratedTvShowsCount,
        remote.ratingsSummary.ratedTvShowsCount,
      ),
      movieRatingsCount: maxInt(
        local.ratingsSummary.movieRatingsCount,
        remote.ratingsSummary.movieRatingsCount,
      ),
      ratedMoviesCount: maxInt(
        local.ratingsSummary.ratedMoviesCount,
        remote.ratingsSummary.ratedMoviesCount,
      ),
      characterVotesCount: maxInt(
        local.ratingsSummary.characterVotesCount,
        remote.ratingsSummary.characterVotesCount,
      ),
      topEmotions: primary.ratingsSummary.topEmotions.isNotEmpty
          ? primary.ratingsSummary.topEmotions
          : secondary.ratingsSummary.topEmotions,
    ),
  );
}

Map<String, dynamic> _mergeReadingSettings(dynamic localRaw, dynamic remoteRaw) {
  final out = <String, dynamic>{};
  if (remoteRaw is Map<String, dynamic>) {
    out.addAll(remoteRaw);
  }
  if (localRaw is Map<String, dynamic>) {
    localRaw.forEach((key, value) {
      if (value != null) out[key] = value;
    });
  }
  return out;
}
