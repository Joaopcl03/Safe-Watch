import 'package:safe_watch/features/search/models/media_model.dart';

// ============================================================================
// Safe Watch — Watched Item Model
// ============================================================================
// Modelo completo de dados para séries e filmes na biblioteca local,
// suportando histórico episódio-por-episódio, rewatches (×2, ×3...),
// favoritos, listas personalizadas, arte customizada e dados importados
// do backup GDPR do TV Time.
// ============================================================================

/// Status principal de um item na lista do usuário.
enum WatchedStatus {
  /// Item marcado como já assistido / concluído.
  watched,

  /// Item ainda não concluído ("quero assistir" / "assistindo").
  wantToWatch,
}

/// Categoria de exibição de uma série na aba Séries (estilo TV Time).
enum TvSeriesCategory {
  upNext,
  stale,
  notStarted,
  upToDate,
  finished,
  watchLater,
  archived,
}

/// Modelo de dados para um item na biblioteca do usuário.
class WatchedItemModel {
  const WatchedItemModel({
    required this.id,
    required this.mediaId,
    required this.title,
    required this.posterPath,
    required this.mediaType,
    required this.status,
    this.tvdbId,
    this.backdropPath = '',
    this.customPosterUrl,
    this.customBackdropUrl,
    this.overview = '',
    this.releaseDate = '',
    this.showStatus = '',
    this.genres = const [],
    this.networks = const [],
    this.watchedAt,
    this.addedAt,
    this.seasonProgress = 0,
    this.episodeProgress = 0,
    this.totalSeasons = 0,
    this.totalEpisodes = 0,
    this.episodeRuntime = 0,
    this.movieRuntime = 0,
    this.voteAverage = 0.0,
    this.isFavorite = false,
    this.isArchived = false,
    this.isWatchLater = false,
    this.watchCount = 0,
    this.watchedEpisodes = const {},
    this.episodeWatchDates = const {},
    this.importedEpisodesWatched = 0,
    this.importedRuntimeMinutes = 0,
  });

  /// Cria um [WatchedItemModel] a partir de um [MediaModel].
  factory WatchedItemModel.fromMedia(
    MediaModel media, {
    WatchedStatus status = WatchedStatus.wantToWatch,
  }) {
    final now = DateTime.now();
    return WatchedItemModel(
      id: 'watched-${media.id}-${media.mediaType.name}',
      mediaId: media.id,
      tvdbId: media.externalIds?.tvdb,
      title: media.title,
      posterPath: media.posterPath,
      backdropPath: media.backdropPath,
      overview: media.overview,
      releaseDate: media.releaseDate,
      showStatus: media.status,
      genres: media.genres,
      networks: media.networks,
      mediaType: media.mediaType,
      status: status,
      addedAt: now,
      watchedAt: status == WatchedStatus.watched ? now : null,
      totalSeasons: media.numberOfSeasons,
      totalEpisodes: media.numberOfEpisodes,
      episodeRuntime: media.isTvShow ? media.runtime : 0,
      movieRuntime: media.isTvShow ? 0 : media.runtime,
      voteAverage: media.voteAverage,
      watchCount: !media.isTvShow && status == WatchedStatus.watched ? 1 : 0,
    );
  }

  /// Desserializa a partir de JSON salvo localmente ou do seed do TV Time.
  factory WatchedItemModel.fromJson(Map<String, dynamic> json) {
    final mediaTypeStr = (json['mediaType'] ?? 'tv') as String;
    final statusStr = (json['status'] ?? 'wantToWatch') as String;

    final rawEpMap = json['watchedEpisodes'] as Map<String, dynamic>?;
    final watchedEps = <String, int>{};
    if (rawEpMap != null) {
      rawEpMap.forEach((k, v) {
        final count = (v as num?)?.toInt() ?? 1;
        if (count > 0) watchedEps[k] = count;
      });
    }

    final rawDates = json['episodeWatchDates'] as Map<String, dynamic>?;
    final epDates = <String, String>{};
    if (rawDates != null) {
      rawDates.forEach((k, v) {
        if (v != null && v.toString().isNotEmpty) {
          epDates[k] = v.toString();
        }
      });
    }

    DateTime? parseDate(dynamic raw) {
      if (raw == null) return null;
      final str = raw.toString().trim();
      if (str.isEmpty) return null;
      return DateTime.tryParse(str);
    }

    return WatchedItemModel(
      id: json['id'] as String,
      mediaId: (json['mediaId'] as num?)?.toInt() ?? 0,
      tvdbId: (json['tvdbId'] as num?)?.toInt(),
      title: (json['title'] ?? '') as String,
      posterPath: (json['posterPath'] ?? '') as String,
      backdropPath: (json['backdropPath'] ?? '') as String,
      customPosterUrl: json['customPosterUrl'] as String?,
      customBackdropUrl: json['customBackdropUrl'] as String?,
      overview: (json['overview'] ?? '') as String,
      releaseDate: (json['releaseDate'] ?? '') as String,
      showStatus: (json['showStatus'] ?? '') as String,
      genres: (json['genres'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      networks: (json['networks'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      mediaType: mediaTypeStr == 'movie' ? MediaType.movie : MediaType.tv,
      status: statusStr == 'watched'
          ? WatchedStatus.watched
          : WatchedStatus.wantToWatch,
      watchedAt: parseDate(json['watchedAt']),
      addedAt: parseDate(json['addedAt']),
      seasonProgress: (json['seasonProgress'] as num?)?.toInt() ?? 0,
      episodeProgress: (json['episodeProgress'] as num?)?.toInt() ?? 0,
      totalSeasons: (json['totalSeasons'] as num?)?.toInt() ?? 0,
      totalEpisodes: (json['totalEpisodes'] as num?)?.toInt() ?? 0,
      episodeRuntime: (json['episodeRuntime'] as num?)?.toInt() ?? 0,
      movieRuntime: (json['movieRuntime'] as num?)?.toInt() ?? 0,
      voteAverage: (json['voteAverage'] as num?)?.toDouble() ?? 0.0,
      isFavorite: json['isFavorite'] as bool? ?? false,
      isArchived: json['isArchived'] as bool? ?? false,
      isWatchLater: json['isWatchLater'] as bool? ?? false,
      watchCount: (json['watchCount'] as num?)?.toInt() ?? 0,
      watchedEpisodes: watchedEps,
      episodeWatchDates: epDates,
      importedEpisodesWatched:
          (json['importedEpisodesWatched'] as num?)?.toInt() ?? 0,
      importedRuntimeMinutes:
          (json['importedRuntimeMinutes'] as num?)?.toInt() ?? 0,
    );
  }

  final String id;
  final int mediaId;
  final int? tvdbId;
  final String title;
  final String posterPath;
  final String backdropPath;
  final String? customPosterUrl;
  final String? customBackdropUrl;
  final String overview;
  final String releaseDate;
  final String showStatus;
  final List<String> genres;
  final List<String> networks;
  final MediaType mediaType;
  final WatchedStatus status;
  final DateTime? watchedAt;
  final DateTime? addedAt;
  final int seasonProgress;
  final int episodeProgress;
  final int totalSeasons;
  final int totalEpisodes;
  final int episodeRuntime;
  final int movieRuntime;
  final double voteAverage;
  final bool isFavorite;
  final bool isArchived;
  final bool isWatchLater;
  final int watchCount;

  /// Mapa de episódios assistidos: `"season:episode" -> quantidade de vezes`.
  final Map<String, int> watchedEpisodes;

  /// Mapa de datas de exibição/marcação: `"season:episode" -> "YYYY-MM-DD"`.
  final Map<String, String> episodeWatchDates;

  /// Quantidade de episódios assistidos vinda do backup caso o mapa esteja vazio.
  final int importedEpisodesWatched;

  /// Tempo total assistido (em minutos) vindo do backup GDPR.
  final int importedRuntimeMinutes;

  // ── Identidade & URLs ───────────────────────────────────────────────────

  /// Indica se [mediaId] já é um ID real do TMDB (IDs sintéticos >= 10_000_000).
  bool get hasTmdbId => mediaId > 0 && mediaId < 10000000;

  /// Se o item é uma série de TV.
  bool get isTvShow => mediaType == MediaType.tv;

  /// URL completa do poster padrão (suporta URLs absolutas e paths do TMDB).
  String get fullPosterUrl {
    if (posterPath.isEmpty) return '';
    if (posterPath.startsWith('http')) return posterPath;
    return 'https://image.tmdb.org/t/p/w500$posterPath';
  }

  /// URL efetiva do pôster (prioriza arte personalizada do usuário).
  String get effectivePosterUrl {
    final custom = customPosterUrl?.trim() ?? '';
    if (custom.isNotEmpty) return custom;
    return fullPosterUrl;
  }

  /// URL efetiva do banner/backdrop (prioriza arte personalizada do usuário).
  String get effectiveBackdropUrl {
    final custom = customBackdropUrl?.trim() ?? '';
    if (custom.isNotEmpty) return custom;
    if (backdropPath.isEmpty) return '';
    if (backdropPath.startsWith('http')) return backdropPath;
    return 'https://image.tmdb.org/t/p/w780$backdropPath';
  }

  // ── Progresso & Episódios ───────────────────────────────────────────────

  /// Chave canônica do episódio no mapa [watchedEpisodes].
  static String episodeKey(int season, int episode) => '$season:$episode';

  /// Quantas vezes o episódio foi assistido (0 = não assistido).
  int episodeWatchCount(int season, int episode) =>
      watchedEpisodes[episodeKey(season, episode)] ?? 0;

  /// Se o episódio já foi assistido ao menos uma vez.
  bool isEpisodeWatched(int season, int episode) =>
      episodeWatchCount(season, episode) > 0;

  /// Quantos episódios distintos de uma temporada foram assistidos.
  int watchedCountInSeason(int season) {
    final prefix = '$season:';
    var count = 0;
    watchedEpisodes.forEach((key, value) {
      if (key.startsWith(prefix) && value > 0) count++;
    });
    return count;
  }

  /// Total de episódios únicos assistidos.
  int get watchedEpisodeCount => watchedEpisodes.isNotEmpty
      ? watchedEpisodes.length
      : importedEpisodesWatched;

  /// Total de visualizações de episódios (incluindo rewatches).
  int get totalEpisodeWatches {
    if (watchedEpisodes.isEmpty) return importedEpisodesWatched;
    var sum = 0;
    for (final c in watchedEpisodes.values) {
      sum += c;
    }
    return sum;
  }

  /// Se a série já teve algum episódio assistido.
  bool get hasStarted =>
      watchedEpisodeCount > 0 || seasonProgress > 0 || episodeProgress > 0;

  /// Se a série está em produção/retornando.
  bool get isInProduction {
    final s = showStatus.toLowerCase();
    return s.contains('returning') ||
        s.contains('running') ||
        s.contains('in production') ||
        s.contains('development');
  }

  /// Se o item foi totalmente concluído.
  bool get isCompleted {
    if (!isTvShow) return status == WatchedStatus.watched;
    if (totalEpisodes > 0) {
      return watchedEpisodeCount >= totalEpisodes;
    }
    if (totalSeasons > 0 && seasonProgress >= totalSeasons && status == WatchedStatus.watched) {
      return true;
    }
    return status == WatchedStatus.watched && !hasStarted;
  }

  /// Quantos episódios faltam para alcançar o total conhecido.
  int get remainingEpisodes {
    if (!isTvShow || totalEpisodes <= 0) return 0;
    final rem = totalEpisodes - watchedEpisodeCount;
    return rem > 0 ? rem : 0;
  }

  /// Próximo episódio estimado `(season, episode)` para continuar assistindo.
  (int season, int episode) get nextEpisodeToWatch {
    if (watchedEpisodes.isEmpty) {
      if (seasonProgress > 0) {
        return (seasonProgress, episodeProgress + 1);
      }
      return (1, 1);
    }

    var maxSeason = 0;
    var maxEp = 0;
    for (final key in watchedEpisodes.keys) {
      final parts = key.split(':');
      if (parts.length != 2) continue;
      final s = int.tryParse(parts[0]) ?? 0;
      final e = int.tryParse(parts[1]) ?? 0;
      if (s <= 0) continue; // ignora especiais
      if (s > maxSeason || (s == maxSeason && e > maxEp)) {
        maxSeason = s;
        maxEp = e;
      }
    }
    if (maxSeason == 0) return (1, 1);
    return (maxSeason, maxEp + 1);
  }

  /// Texto de progresso formatado (ex: "T02 | E05").
  String get progressText {
    if (!isTvShow) return '';
    if (!hasStarted) return 'Não iniciado';
    final (s, e) = nextEpisodeToWatch;
    return 'T${s.toString().padLeft(2, '0')} | E${e.toString().padLeft(2, '0')}';
  }

  /// Fração de progresso (0.0 a 1.0) exibida na barra amarela.
  double get progressFraction {
    if (!isTvShow) return status == WatchedStatus.watched ? 1.0 : 0.0;
    if (isCompleted) return 1.0;
    if (totalEpisodes > 0 && watchedEpisodeCount > 0) {
      return (watchedEpisodeCount / totalEpisodes).clamp(0.0, 1.0);
    }
    if (totalSeasons > 0 && seasonProgress > 0) {
      return (seasonProgress / totalSeasons).clamp(0.0, 1.0);
    }
    return hasStarted ? 0.35 : 0.0;
  }

  /// Classificação da série nas seções do TV Time.
  TvSeriesCategory tvCategory({
    Duration staleAfter = const Duration(days: 30),
    DateTime? now,
  }) {
    if (isArchived) return TvSeriesCategory.archived;
    if (isWatchLater) return TvSeriesCategory.watchLater;
    if (isCompleted) {
      return isInProduction
          ? TvSeriesCategory.upToDate
          : TvSeriesCategory.finished;
    }
    if (!hasStarted) return TvSeriesCategory.notStarted;
    final refNow = now ?? DateTime.now();
    final last = watchedAt;
    if (last != null && refNow.difference(last) > staleAfter) {
      return TvSeriesCategory.stale;
    }
    return TvSeriesCategory.upNext;
  }

  /// Tempo efetivo assistido (minutos) para estatísticas.
  int get effectiveWatchedMinutes {
    if (isTvShow) {
      if (importedRuntimeMinutes > 0 && watchedEpisodes.length <= importedEpisodesWatched) {
        return importedRuntimeMinutes;
      }
      final avg = episodeRuntime > 0 ? episodeRuntime : 24;
      return totalEpisodeWatches * avg;
    } else {
      if (status != WatchedStatus.watched) return 0;
      final times = watchCount > 0 ? watchCount : 1;
      if (movieRuntime > 0) return movieRuntime * times;
      if (importedRuntimeMinutes > 0) return importedRuntimeMinutes;
      return 110 * times;
    }
  }

  /// Converte para um [MediaModel] básico (para navegar aos detalhes).
  MediaModel toMedia() {
    return MediaModel(
      id: mediaId,
      title: title,
      overview: overview,
      posterPath: effectivePosterUrl,
      backdropPath: effectiveBackdropUrl,
      releaseDate: releaseDate,
      mediaType: mediaType,
      voteAverage: voteAverage,
      numberOfSeasons: totalSeasons,
      numberOfEpisodes: totalEpisodes,
      status: showStatus,
      genres: genres,
      networks: networks,
      runtime: isTvShow ? episodeRuntime : movieRuntime,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'mediaId': mediaId,
      if (tvdbId != null) 'tvdbId': tvdbId,
      'title': title,
      'posterPath': posterPath,
      'backdropPath': backdropPath,
      if (customPosterUrl != null) 'customPosterUrl': customPosterUrl,
      if (customBackdropUrl != null) 'customBackdropUrl': customBackdropUrl,
      'overview': overview,
      'releaseDate': releaseDate,
      'showStatus': showStatus,
      'genres': genres,
      'networks': networks,
      'mediaType': mediaType == MediaType.movie ? 'movie' : 'tv',
      'status': status == WatchedStatus.watched ? 'watched' : 'wantToWatch',
      'watchedAt': watchedAt?.toIso8601String(),
      'addedAt': addedAt?.toIso8601String(),
      'seasonProgress': seasonProgress,
      'episodeProgress': episodeProgress,
      'totalSeasons': totalSeasons,
      'totalEpisodes': totalEpisodes,
      'episodeRuntime': episodeRuntime,
      'movieRuntime': movieRuntime,
      'voteAverage': voteAverage,
      'isFavorite': isFavorite,
      'isArchived': isArchived,
      'isWatchLater': isWatchLater,
      'watchCount': watchCount,
      'watchedEpisodes': watchedEpisodes,
      'episodeWatchDates': episodeWatchDates,
      'importedEpisodesWatched': importedEpisodesWatched,
      'importedRuntimeMinutes': importedRuntimeMinutes,
    };
  }

  WatchedItemModel copyWith({
    String? id,
    int? mediaId,
    int? tvdbId,
    String? title,
    String? posterPath,
    String? backdropPath,
    String? customPosterUrl,
    bool clearCustomPoster = false,
    String? customBackdropUrl,
    bool clearCustomBackdrop = false,
    String? overview,
    String? releaseDate,
    String? showStatus,
    List<String>? genres,
    List<String>? networks,
    MediaType? mediaType,
    WatchedStatus? status,
    DateTime? watchedAt,
    bool clearWatchedAt = false,
    DateTime? addedAt,
    int? seasonProgress,
    int? episodeProgress,
    int? totalSeasons,
    int? totalEpisodes,
    int? episodeRuntime,
    int? movieRuntime,
    double? voteAverage,
    bool? isFavorite,
    bool? isArchived,
    bool? isWatchLater,
    int? watchCount,
    Map<String, int>? watchedEpisodes,
    Map<String, String>? episodeWatchDates,
    int? importedEpisodesWatched,
    int? importedRuntimeMinutes,
  }) {
    return WatchedItemModel(
      id: id ?? this.id,
      mediaId: mediaId ?? this.mediaId,
      tvdbId: tvdbId ?? this.tvdbId,
      title: title ?? this.title,
      posterPath: posterPath ?? this.posterPath,
      backdropPath: backdropPath ?? this.backdropPath,
      customPosterUrl:
          clearCustomPoster ? null : (customPosterUrl ?? this.customPosterUrl),
      customBackdropUrl: clearCustomBackdrop
          ? null
          : (customBackdropUrl ?? this.customBackdropUrl),
      overview: overview ?? this.overview,
      releaseDate: releaseDate ?? this.releaseDate,
      showStatus: showStatus ?? this.showStatus,
      genres: genres ?? this.genres,
      networks: networks ?? this.networks,
      mediaType: mediaType ?? this.mediaType,
      status: status ?? this.status,
      watchedAt: clearWatchedAt ? null : (watchedAt ?? this.watchedAt),
      addedAt: addedAt ?? this.addedAt,
      seasonProgress: seasonProgress ?? this.seasonProgress,
      episodeProgress: episodeProgress ?? this.episodeProgress,
      totalSeasons: totalSeasons ?? this.totalSeasons,
      totalEpisodes: totalEpisodes ?? this.totalEpisodes,
      episodeRuntime: episodeRuntime ?? this.episodeRuntime,
      movieRuntime: movieRuntime ?? this.movieRuntime,
      voteAverage: voteAverage ?? this.voteAverage,
      isFavorite: isFavorite ?? this.isFavorite,
      isArchived: isArchived ?? this.isArchived,
      isWatchLater: isWatchLater ?? this.isWatchLater,
      watchCount: watchCount ?? this.watchCount,
      watchedEpisodes: watchedEpisodes ?? this.watchedEpisodes,
      episodeWatchDates: episodeWatchDates ?? this.episodeWatchDates,
      importedEpisodesWatched:
          importedEpisodesWatched ?? this.importedEpisodesWatched,
      importedRuntimeMinutes:
          importedRuntimeMinutes ?? this.importedRuntimeMinutes,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is WatchedItemModel && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() =>
      'WatchedItemModel(id: $id, title: $title, status: $status)';
}
