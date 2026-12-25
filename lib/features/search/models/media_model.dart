import 'package:safe_watch/features/search/models/cast_member_model.dart';
import 'package:safe_watch/features/search/models/episode_model.dart';
import 'package:safe_watch/features/search/models/season_model.dart';
import 'package:safe_watch/features/search/models/streaming_source_model.dart';
import 'package:safe_watch/features/search/models/trakt_ids_model.dart';
import 'package:safe_watch/features/search/models/video_model.dart';

// ============================================================================
// Safe Watch — Media Model
// ============================================================================
// Modelo de dados para séries e filmes.
// Suporta dados do TMDB, TheTVDB e Trakt via IDs cruzados.
// Fluxo: SearchTemplate → SearchController → SearchRepository → MediaModel
// ============================================================================

/// Tipo de mídia: filme ou série de TV.
enum MediaType {
  /// Filme.
  movie,

  /// Série de TV.
  tv,
}

/// Modelo de dados de uma mídia (filme ou série).
///
/// Representa dados consolidados de múltiplas APIs.
/// Imutável por design — crie novas instâncias ao invés de modificar.
///
/// IDs cruzados permitem identificar a mesma mídia em:
/// - TMDB (catálogo, imagens, busca)
/// - Trakt (tracking, histórico)
/// - TheTVDB (metadados detalhados, season orders)
/// - IMDB (referência universal)
class MediaModel {
  const MediaModel({
    required this.id,
    required this.title,
    required this.overview,
    required this.posterPath,
    required this.releaseDate,
    required this.mediaType,
    required this.voteAverage,
    this.backdropPath = '',
    this.numberOfSeasons = 0,
    this.numberOfEpisodes = 0,
    this.status = '',
    this.externalIds,
    this.seasons = const [],
    this.genres = const [],
    this.networks = const [],
    this.runtime = 0,
    this.cast = const [],
    this.trailers = const [],
    this.recommendations = const [],
    this.tmdbWatchProviders = const [],
    this.lastEpisodeToAir,
    this.nextEpisodeToAir,
  });

  /// Cria um [MediaModel] a partir do JSON de busca do TMDB.
  ///
  /// Compatível com `/search/tv`, `/search/movie` e `/search/multi`.
  factory MediaModel.fromTmdbJson(Map<String, dynamic> json, {MediaType? forceType}) {
    final type = forceType ?? (json['media_type'] == 'tv' ? MediaType.tv : MediaType.movie);
    return MediaModel(
      id: json['id'] as int,
      title: (json['title'] ?? json['name'] ?? '') as String,
      overview: (json['overview'] ?? '') as String,
      posterPath: (json['poster_path'] ?? '') as String,
      backdropPath: (json['backdrop_path'] ?? '') as String,
      releaseDate:
          (json['release_date'] ?? json['first_air_date'] ?? '') as String,
      mediaType: type,
      voteAverage: (json['vote_average'] as num?)?.toDouble() ?? 0.0,
    );
  }

  /// Cria um [MediaModel] a partir do JSON de detalhes do TMDB.
  ///
  /// Compatível com `/tv/{id}` e `/movie/{id}` (com append_to_response).
  factory MediaModel.fromTmdbDetailsJson(Map<String, dynamic> json, {required MediaType type}) {
    // Extrair external_ids se disponível.
    TraktIds? externalIds;
    if (json.containsKey('external_ids')) {
      externalIds = TraktIds.fromTmdbExternalIds(
        json['external_ids'] as Map<String, dynamic>,
        tmdbId: json['id'] as int,
      );
    }

    // Extrair temporadas se disponível.
    final seasons = (json['seasons'] as List<dynamic>?)
            ?.map((s) => SeasonModel.fromTmdbJson(s as Map<String, dynamic>))
            .toList() ??
        const [];

    // Gêneros
    final genresList = (json['genres'] as List<dynamic>?)
            ?.map((g) => ((g as Map<String, dynamic>)['name'] ?? '') as String)
            .where((n) => n.isNotEmpty)
            .toList() ??
        <String>[];
    if (json['original_language'] == 'ja' &&
        !genresList.contains('Anime') &&
        ((json['genres'] as List<dynamic>?)
                ?.any((g) => (g as Map<String, dynamic>)['id'] == 16) ??
            false)) {
      genresList.add('Anime');
    }

    // Emissoras (apenas séries)
    final networks = (json['networks'] as List<dynamic>?)
            ?.map((n) => ((n as Map<String, dynamic>)['name'] ?? '') as String)
            .where((n) => n.isNotEmpty)
            .toList() ??
        const <String>[];

    // Duração média
    int runtime = json['runtime'] as int? ?? 0;
    if (runtime == 0) {
      final runtimes = json['episode_run_time'] as List<dynamic>?;
      if (runtimes != null && runtimes.isNotEmpty) {
        runtime = runtimes.first as int? ?? 0;
      }
    }

    // Elenco (credits.cast)
    final creditsMap = json['credits'] as Map<String, dynamic>?;
    final cast = (creditsMap?['cast'] as List<dynamic>?)
            ?.take(20)
            .map((c) => CastMemberModel.fromTmdbJson(c as Map<String, dynamic>))
            .toList() ??
        const <CastMemberModel>[];

    // Trailers (videos.results)
    final videosMap = json['videos'] as Map<String, dynamic>?;
    final trailers = (videosMap?['results'] as List<dynamic>?)
            ?.map((v) => VideoModel.fromTmdbJson(v as Map<String, dynamic>))
            .where((v) => v.isYouTube)
            .toList() ??
        const <VideoModel>[];

    // Recomendações
    final recsMap = json['recommendations'] as Map<String, dynamic>?;
    final recommendations = (recsMap?['results'] as List<dynamic>?)
            ?.take(15)
            .map((r) => MediaModel.fromTmdbJson(
                  r as Map<String, dynamic>,
                  forceType: type,
                ))
            .toList() ??
        const <MediaModel>[];

    // Watch providers BR (nativo do TMDB)
    final providersRoot = json['watch/providers'] as Map<String, dynamic>?;
    final providersResults = providersRoot?['results'] as Map<String, dynamic>?;
    final brProviders = providersResults?['BR'] as Map<String, dynamic>?;
    final tmdbProviders = parseTmdbWatchProvidersMap(brProviders, region: 'BR');

    EpisodeModel? parseSummaryEpisode(dynamic raw) {
      if (raw is! Map<String, dynamic>) return null;
      if (raw['id'] == null ||
          raw['season_number'] == null ||
          raw['episode_number'] == null) {
        return null;
      }
      return EpisodeModel.fromTmdbJson(raw);
    }

    return MediaModel(
      id: json['id'] as int,
      title: (json['title'] ?? json['name'] ?? '') as String,
      overview: (json['overview'] ?? '') as String,
      posterPath: (json['poster_path'] ?? '') as String,
      backdropPath: (json['backdrop_path'] ?? '') as String,
      releaseDate:
          (json['release_date'] ?? json['first_air_date'] ?? '') as String,
      mediaType: type,
      voteAverage: (json['vote_average'] as num?)?.toDouble() ?? 0.0,
      numberOfSeasons: json['number_of_seasons'] as int? ?? 0,
      numberOfEpisodes: json['number_of_episodes'] as int? ?? 0,
      status: (json['status'] ?? '') as String,
      externalIds: externalIds,
      seasons: seasons,
      genres: genresList,
      networks: networks,
      runtime: runtime,
      cast: cast,
      trailers: trailers,
      recommendations: recommendations,
      tmdbWatchProviders: tmdbProviders,
      lastEpisodeToAir: parseSummaryEpisode(json['last_episode_to_air']),
      nextEpisodeToAir: parseSummaryEpisode(json['next_episode_to_air']),
    );
  }

  /// Cria um [MediaModel] a partir do JSON de busca do TheTVDB.
  factory MediaModel.fromTvdbJson(Map<String, dynamic> json) {
    return MediaModel(
      id: int.tryParse(json['tvdb_id']?.toString() ?? '') ?? 0,
      title: (json['name'] ?? '') as String,
      overview: (json['overview'] ?? '') as String,
      posterPath: (json['thumbnail'] ?? '') as String,
      releaseDate: (json['year'] ?? '') as String,
      mediaType: json['type'] == 'movie' ? MediaType.movie : MediaType.tv,
      voteAverage: 0.0,
    );
  }

  /// ID da mídia na API primária (TMDB por padrão).
  final int id;

  /// Título da mídia.
  final String title;

  /// Sinopse / descrição.
  final String overview;

  /// Caminho do poster (relativo ao TMDB image base URL).
  final String posterPath;

  /// Caminho do backdrop (relativo ao TMDB image base URL).
  final String backdropPath;

  /// Data de lançamento (formato ISO: "2024-01-01").
  final String releaseDate;

  /// Tipo de mídia: filme ou série.
  final MediaType mediaType;

  /// Nota média dos usuários (0.0 a 10.0).
  final double voteAverage;

  /// Número de temporadas (apenas para séries).
  final int numberOfSeasons;

  /// Número total de episódios (apenas para séries).
  final int numberOfEpisodes;

  /// Status da série (ex: "Returning Series", "Ended", "In Production").
  final String status;

  /// IDs cruzados para outras APIs (Trakt, TheTVDB, IMDB).
  final TraktIds? externalIds;

  /// Lista de temporadas (populada nos detalhes).
  final List<SeasonModel> seasons;

  /// Gêneros da mídia.
  final List<String> genres;

  /// Emissoras (para séries).
  final List<String> networks;

  /// Duração em minutos (episódio ou filme).
  final int runtime;

  /// Elenco principal.
  final List<CastMemberModel> cast;

  /// Trailers / vídeos no YouTube.
  final List<VideoModel> trailers;

  /// Títulos recomendados / "As pessoas também assistiram".
  final List<MediaModel> recommendations;

  /// Fontes de streaming retornadas diretamente pelo TMDB (BR).
  final List<StreamingSourceModel> tmdbWatchProviders;

  /// Último episódio já exibido segundo `/tv/{id}` do TMDB.
  final EpisodeModel? lastEpisodeToAir;

  /// Próximo episódio agendado segundo `/tv/{id}` do TMDB.
  final EpisodeModel? nextEpisodeToAir;

  /// Converte um mapa regional de `/watch/providers` do TMDB em lista de fontes.
  static List<StreamingSourceModel> parseTmdbWatchProvidersMap(
    Map<String, dynamic>? regionMap, {
    String region = 'BR',
  }) {
    if (regionMap == null) return const [];
    final link = (regionMap['link'] ?? '') as String;
    final out = <StreamingSourceModel>[];
    void addGroup(String key, StreamingType type) {
      final list = regionMap[key] as List<dynamic>?;
      if (list == null) return;
      for (final p in list) {
        out.add(StreamingSourceModel.fromTmdbProviderJson(
          p as Map<String, dynamic>,
          type: type,
          region: region,
          link: link,
        ));
      }
    }

    addGroup('flatrate', StreamingType.subscription);
    addGroup('free', StreamingType.free);
    addGroup('ads', StreamingType.free);
    addGroup('rent', StreamingType.rent);
    addGroup('buy', StreamingType.buy);
    return out;
  }

  /// URL completa do poster na resolução w500.
  String get fullPosterUrl {
    if (posterPath.isEmpty) return '';
    // TheTVDB retorna URL completa, TMDB retorna path relativo.
    if (posterPath.startsWith('http')) return posterPath;
    return 'https://image.tmdb.org/t/p/w500$posterPath';
  }

  /// URL completa do backdrop.
  String get fullBackdropUrl {
    if (backdropPath.isEmpty) return '';
    if (backdropPath.startsWith('http')) return backdropPath;
    return 'https://image.tmdb.org/t/p/w780$backdropPath';
  }

  /// Ano de lançamento extraído de [releaseDate].
  String get releaseYear {
    if (releaseDate.isEmpty || releaseDate.length < 4) return '';
    return releaseDate.substring(0, 4);
  }

  /// Se é uma série de TV.
  bool get isTvShow => mediaType == MediaType.tv;

  /// Converte o modelo para mapa JSON compatível com TMDB.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'overview': overview,
      'poster_path': posterPath,
      'backdrop_path': backdropPath,
      'release_date': releaseDate,
      'media_type': mediaType == MediaType.tv ? 'tv' : 'movie',
      'vote_average': voteAverage,
      'number_of_seasons': numberOfSeasons,
      'number_of_episodes': numberOfEpisodes,
      'status': status,
      if (externalIds != null) 'external_ids': externalIds!.toJson(),
    };
  }

  /// Cria cópia com valores alterados.
  MediaModel copyWith({
    int? id,
    String? title,
    String? overview,
    String? posterPath,
    String? backdropPath,
    String? releaseDate,
    MediaType? mediaType,
    double? voteAverage,
    int? numberOfSeasons,
    int? numberOfEpisodes,
    String? status,
    TraktIds? externalIds,
    List<SeasonModel>? seasons,
    List<String>? genres,
    List<String>? networks,
    int? runtime,
    List<CastMemberModel>? cast,
    List<VideoModel>? trailers,
    List<MediaModel>? recommendations,
    List<StreamingSourceModel>? tmdbWatchProviders,
    EpisodeModel? lastEpisodeToAir,
    EpisodeModel? nextEpisodeToAir,
  }) {
    return MediaModel(
      id: id ?? this.id,
      title: title ?? this.title,
      overview: overview ?? this.overview,
      posterPath: posterPath ?? this.posterPath,
      backdropPath: backdropPath ?? this.backdropPath,
      releaseDate: releaseDate ?? this.releaseDate,
      mediaType: mediaType ?? this.mediaType,
      voteAverage: voteAverage ?? this.voteAverage,
      numberOfSeasons: numberOfSeasons ?? this.numberOfSeasons,
      numberOfEpisodes: numberOfEpisodes ?? this.numberOfEpisodes,
      status: status ?? this.status,
      externalIds: externalIds ?? this.externalIds,
      seasons: seasons ?? this.seasons,
      genres: genres ?? this.genres,
      networks: networks ?? this.networks,
      runtime: runtime ?? this.runtime,
      cast: cast ?? this.cast,
      trailers: trailers ?? this.trailers,
      recommendations: recommendations ?? this.recommendations,
      tmdbWatchProviders: tmdbWatchProviders ?? this.tmdbWatchProviders,
      lastEpisodeToAir: lastEpisodeToAir ?? this.lastEpisodeToAir,
      nextEpisodeToAir: nextEpisodeToAir ?? this.nextEpisodeToAir,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MediaModel && other.id == id && other.mediaType == mediaType;
  }

  @override
  int get hashCode => id.hashCode ^ mediaType.hashCode;

  @override
  String toString() => 'MediaModel(id: $id, title: $title, type: $mediaType)';
}
