import 'package:safe_watch/core/api/clients/tmdb_client.dart';
import 'package:safe_watch/core/api/clients/watchmode_client.dart';
import 'package:safe_watch/features/search/models/media_model.dart';
import 'package:safe_watch/features/search/models/season_model.dart';
import 'package:safe_watch/features/search/models/streaming_source_model.dart';
import 'package:safe_watch/features/search/repositories/search_repository_interface.dart';

// ============================================================================
// Safe Watch — Search Repository (TMDB + Watchmode)
// ============================================================================
// Implementação real do repositório de busca usando:
//   - TMDB API: catálogo, busca, detalhes, temporadas
//   - Watchmode API: disponibilidade em streaming
//
// Fluxo de dados:
//   SearchTemplate → SearchController → SearchRepository
//     → TmdbClient / WatchmodeClient → API → JSON → Model
// ============================================================================

/// Implementação do [SearchRepositoryInterface] usando TMDB + Watchmode.
///
/// Usa [TmdbClient] para busca e metadados de catálogo,
/// e [WatchmodeClient] para disponibilidade em streaming.
class SearchRepository implements SearchRepositoryInterface {
  SearchRepository({
    required TmdbClient tmdbClient,
    WatchmodeClient? watchmodeClient,
  })  : _tmdbClient = tmdbClient,
        _watchmodeClient = watchmodeClient;

  final TmdbClient _tmdbClient;
  final WatchmodeClient? _watchmodeClient;

  @override
  Future<List<MediaModel>> searchMedia(String query) async {
    if (query.trim().isEmpty) return [];

    // Busca multi no TMDB (séries + filmes + pessoas).
    // Filtra apenas TV e Movie (ignora Person).
    final response = await _tmdbClient.searchMulti(query);
    final results = response['results'] as List<dynamic>;

    return results
        .where((item) {
          final type = item['media_type'] as String?;
          return type == 'tv' || type == 'movie';
        })
        .map((item) => MediaModel.fromTmdbJson(item as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<List<MediaModel>> searchTv(String query) async {
    if (query.trim().isEmpty) return [];

    final response = await _tmdbClient.searchTv(query);
    final results = response['results'] as List<dynamic>;

    return results
        .map((item) => MediaModel.fromTmdbJson(
              item as Map<String, dynamic>,
              forceType: MediaType.tv,
            ))
        .toList();
  }

  @override
  Future<List<MediaModel>> searchMovies(String query) async {
    if (query.trim().isEmpty) return [];

    final response = await _tmdbClient.searchMovie(query);
    final results = response['results'] as List<dynamic>;

    return results
        .map((item) => MediaModel.fromTmdbJson(
              item as Map<String, dynamic>,
              forceType: MediaType.movie,
            ))
        .toList();
  }

  @override
  Future<MediaModel> getTvDetails(int tmdbId) async {
    // Busca detalhes completos com créditos, trailers, recomendações, providers
    // e episode_groups (usado para separar séries que vieram em temporada única).
    final response = await _tmdbClient.getTvDetails(
      tmdbId,
      appendToResponse:
          'external_ids,credits,videos,recommendations,watch/providers,episode_groups',
    );

    var media = MediaModel.fromTmdbDetailsJson(response, type: MediaType.tv);

    final regular = media.seasons
        .where((s) => s.seasonNumber > 0 && s.episodeCount > 0)
        .toList();
    if (regular.length == 1 && regular.first.episodeCount >= 14) {
      final originalSpecials =
          media.seasons.where((s) => s.seasonNumber == 0).toList();
      final totalEps = regular.first.episodeCount;

      List<SeasonModel>? resolvedSeasons;

      // 1. Tenta agrupamento nativo de temporadas via TMDB episode_groups.
      final groupsRoot = response['episode_groups'] as Map<String, dynamic>?;
      final bestGroup = swPickBestEpisodeGroup(
        groupsRoot?['results'] as List<dynamic>?,
        totalEps,
      );
      if (bestGroup != null && bestGroup['id'] != null) {
        try {
          final groupDetails = await _tmdbClient.getTvEpisodeGroup(
            bestGroup['id'].toString(),
          );
          final parsed = swParseTmdbEpisodeGroupSeasons(groupDetails);
          final parsedRegular =
              parsed.where((s) => s.seasonNumber > 0).toList();
          if (parsedRegular.length >= 2) {
            final hasSpecials = parsed.any((s) => s.seasonNumber == 0);
            resolvedSeasons = [
              ...parsedRegular,
              if (hasSpecials)
                ...parsed.where((s) => s.seasonNumber == 0)
              else
                ...originalSpecials,
            ];
          }
        } catch (_) {}
      }

      // 2. Fallback: divide a temporada única por hiatos >= 90 dias.
      if (resolvedSeasons == null) {
        try {
          final s1Json = await _tmdbClient.getSeasonDetails(
            tmdbId,
            regular.first.seasonNumber,
          );
          final s1 = SeasonModel.fromTmdbJson(s1Json);
          final split = swSplitSeasonByAirDateGaps(s1, minGapDays: 90);
          if (split.length >= 2) {
            resolvedSeasons = [...split, ...originalSpecials];
          }
        } catch (_) {}
      }

      if (resolvedSeasons != null) {
        final regularCount =
            resolvedSeasons.where((s) => s.seasonNumber > 0).length;
        media = media.copyWith(
          seasons: resolvedSeasons,
          numberOfSeasons: regularCount,
        );
      }
    }

    return media;
  }

  @override
  Future<MediaModel> getMovieDetails(int tmdbId) async {
    final response = await _tmdbClient.getMovieDetails(
      tmdbId,
      appendToResponse:
          'external_ids,credits,videos,recommendations,watch/providers',
    );

    return MediaModel.fromTmdbDetailsJson(response, type: MediaType.movie);
  }

  @override
  Future<SeasonModel> getSeasonDetails(int tmdbId, int seasonNumber) async {
    final response = await _tmdbClient.getSeasonDetails(tmdbId, seasonNumber);
    return SeasonModel.fromTmdbJson(response);
  }

  @override
  Future<List<StreamingSourceModel>> getStreamingSources(
    int tmdbId,
    MediaType mediaType, {
    String region = 'BR',
  }) async {
    // 1. Tenta Watchmode se configurado.
    if (_watchmodeClient != null) {
      try {
        final searchType =
            mediaType == MediaType.tv ? 'tmdb_tv_id' : 'tmdb_movie_id';
        final searchResult = await _watchmodeClient.searchByTmdbId(
          tmdbId,
          type: searchType,
        );

        final titleResults = searchResult['title_results'] as List<dynamic>?;
        if (titleResults != null && titleResults.isNotEmpty) {
          final watchmodeId =
              (titleResults.first as Map<String, dynamic>)['id'] as int;
          final sources = await _watchmodeClient.getSourcesForTitle(
            watchmodeId,
            regions: region,
          );
          if (sources.isNotEmpty) {
            return sources
                .map((s) => StreamingSourceModel.fromWatchmodeJson(
                      s as Map<String, dynamic>,
                    ))
                .toList();
          }
        }
      } catch (_) {
        // Continua para o fallback nativo do TMDB.
      }
    }

    // 2. Fallback nativo: TMDB watch/providers (JustWatch).
    try {
      final response = mediaType == MediaType.tv
          ? await _tmdbClient.getTvWatchProviders(tmdbId)
          : await _tmdbClient.getMovieWatchProviders(tmdbId);
      final results = response['results'] as Map<String, dynamic>?;
      final regionMap = results?[region] as Map<String, dynamic>?;
      return MediaModel.parseTmdbWatchProvidersMap(regionMap, region: region);
    } catch (_) {
      return [];
    }
  }

  @override
  Future<List<MediaModel>> getTrending({MediaType? mediaType}) async {
    final typePath = switch (mediaType) {
      MediaType.tv => 'tv',
      MediaType.movie => 'movie',
      null => 'all',
    };
    final response = await _tmdbClient.getTrending(mediaType: typePath);
    return _parseResults(response, forceType: mediaType);
  }

  @override
  Future<List<MediaModel>> getUpcoming(MediaType mediaType) async {
    if (mediaType == MediaType.movie) {
      final page1 = await _tmdbClient.getUpcomingMovies(page: 1);
      final combined = <MediaModel>[
        ..._parseResults(page1, forceType: MediaType.movie),
      ];
      try {
        final page2 = await _tmdbClient.getUpcomingMovies(page: 2);
        combined.addAll(_parseResults(page2, forceType: MediaType.movie));
      } catch (_) {}
      final seen = <int>{};
      return combined.where((m) => seen.add(m.id)).toList();
    }
    final response = await _tmdbClient.getOnTheAirTv();
    return _parseResults(response, forceType: mediaType);
  }

  @override
  Future<List<MediaModel>> getPopular(MediaType mediaType) async {
    final response = await _tmdbClient.getPopular(
      mediaType: mediaType == MediaType.tv ? 'tv' : 'movie',
    );
    return _parseResults(response, forceType: mediaType);
  }

  /// Converte a lista `results` do TMDB em [MediaModel], ignorando pessoas.
  List<MediaModel> _parseResults(
    Map<String, dynamic> response, {
    MediaType? forceType,
  }) {
    final results = response['results'] as List<dynamic>? ?? const [];
    return results
        .cast<Map<String, dynamic>>()
        .where((item) {
          if (forceType != null) return true;
          final type = item['media_type'] as String?;
          return type == 'tv' || type == 'movie';
        })
        .map((item) => MediaModel.fromTmdbJson(item, forceType: forceType))
        .toList();
  }
}
