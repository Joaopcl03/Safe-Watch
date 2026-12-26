import 'package:safe_watch/features/search/models/episode_model.dart';

// ============================================================================
// Safe Watch — Season Model
// ============================================================================
// Modelo de dados para temporadas de séries.
// Fluxo: Template → Controller → Repository → TMDB API → SeasonModel
// ============================================================================

/// Modelo de dados de uma temporada de série.
///
/// Contém metadados da temporada e lista de episódios.
class SeasonModel {
  const SeasonModel({
    required this.id,
    required this.seasonNumber,
    required this.episodeCount,
    required this.name,
    this.overview = '',
    this.posterPath = '',
    this.airDate = '',
    this.episodes = const [],
  });

  /// Cria [SeasonModel] a partir do JSON do TMDB.
  ///
  /// JSON da lista de temporadas em `/tv/{id}`:
  /// ```json
  /// {"id": 3572, "name": "Season 1", "season_number": 1, "episode_count": 7}
  /// ```
  factory SeasonModel.fromTmdbJson(Map<String, dynamic> json) {
    return SeasonModel(
      id: json['id'] as int,
      seasonNumber: json['season_number'] as int,
      episodeCount: json['episode_count'] as int? ?? 0,
      name: (json['name'] ?? '') as String,
      overview: (json['overview'] ?? '') as String,
      posterPath: (json['poster_path'] ?? '') as String,
      airDate: (json['air_date'] ?? '') as String,
      episodes: (json['episodes'] as List<dynamic>?)
              ?.map((e) => EpisodeModel.fromTmdbJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
    );
  }

  /// Cria [SeasonModel] a partir do JSON do TheTVDB.
  factory SeasonModel.fromTvdbJson(Map<String, dynamic> json) {
    return SeasonModel(
      id: json['id'] as int,
      seasonNumber: json['number'] as int? ?? 0,
      episodeCount: 0, // TheTVDB não retorna count diretamente na lista
      name: 'Season ${json['number'] ?? 0}',
      posterPath: (json['image'] ?? '') as String,
    );
  }

  /// ID da temporada na API.
  final int id;

  /// Número da temporada (0 = specials).
  final int seasonNumber;

  /// Número total de episódios.
  final int episodeCount;

  /// Nome da temporada (ex: "Season 1").
  final String name;

  /// Sinopse da temporada.
  final String overview;

  /// Caminho do poster da temporada.
  final String posterPath;

  /// Data de estreia da temporada.
  final String airDate;

  /// Lista de episódios (populada ao buscar detalhes da temporada).
  final List<EpisodeModel> episodes;

  /// Ano de estreia extraído de [airDate].
  String get airYear {
    if (airDate.isEmpty || airDate.length < 4) return '';
    return airDate.substring(0, 4);
  }

  /// Cria cópia com valores alterados.
  SeasonModel copyWith({
    int? id,
    int? seasonNumber,
    int? episodeCount,
    String? name,
    String? overview,
    String? posterPath,
    String? airDate,
    List<EpisodeModel>? episodes,
  }) {
    return SeasonModel(
      id: id ?? this.id,
      seasonNumber: seasonNumber ?? this.seasonNumber,
      episodeCount: episodeCount ?? this.episodeCount,
      name: name ?? this.name,
      overview: overview ?? this.overview,
      posterPath: posterPath ?? this.posterPath,
      airDate: airDate ?? this.airDate,
      episodes: episodes ?? this.episodes,
    );
  }

  @override
  String toString() => 'SeasonModel(id: $id, season: $seasonNumber, episodes: $episodeCount)';
}

/// Seleciona o melhor `episode_group` do TMDB para dividir séries que vieram
/// em uma única temporada (ex: animes *split-cour* ou séries em partes).
///
/// Prioridade por tipo TMDB: `6` (Seasons/TV) > `1` (Original Air Date) >
/// `4` (Digital/Parts) > `5` (Story Arcs). Ignora grupos regionais/dublados
/// quando existe uma opção neutra equivalente.
Map<String, dynamic>? swPickBestEpisodeGroup(
  List<dynamic>? rawGroups,
  int expectedEpisodes,
) {
  if (rawGroups == null || rawGroups.isEmpty) return null;

  int typeScore(int type) => switch (type) {
        6 => 400, // TV / Seasons
        1 => 300, // Original Air Date
        4 => 200, // Digital / Parts
        5 => 100, // Story Arcs
        _ => -100, // Absolute (2), DVD (3), Production (7)
      };

  const regionalTokens = [
    'italian',
    'español',
    'espanol',
    'spanish',
    'french',
    'français',
    'german',
    'deutsch',
    'russian',
    'polish',
    'turkish',
    'arabic',
    'dub',
  ];
  const preferredTokens = [
    'season',
    'temporada',
    'air date',
    'original parts',
  ];

  final minEps = expectedEpisodes > 0 ? (expectedEpisodes * 0.65).floor() : 1;

  Map<String, dynamic>? best;
  int bestScore = -1000000;
  int bestDiff = 1000000;

  for (final raw in rawGroups) {
    if (raw is! Map<String, dynamic>) continue;
    final id = raw['id']?.toString() ?? '';
    final groupCount = (raw['group_count'] as num?)?.toInt() ?? 0;
    final epCount = (raw['episode_count'] as num?)?.toInt() ?? 0;
    final type = (raw['type'] as num?)?.toInt() ?? 0;
    final name = (raw['name'] ?? '').toString().toLowerCase();

    if (id.isEmpty || groupCount < 2 || epCount < minEps) continue;
    final baseType = typeScore(type);
    if (baseType < 0) continue;

    var score = baseType;
    if (regionalTokens.any(name.contains)) score -= 80;
    if (preferredTokens.any(name.contains)) score += 20;

    final diff = expectedEpisodes > 0 ? (epCount - expectedEpisodes).abs() : 0;
    if (score > bestScore || (score == bestScore && diff < bestDiff)) {
      best = raw;
      bestScore = score;
      bestDiff = diff;
    }
  }

  return best;
}

/// Converte o retorno de `/tv/episode_group/{id}` em [SeasonModel]s prontos
/// para exibição, preservando `seasonNumber`/`episodeNumber` canônicos em cada
/// [EpisodeModel] e preenchendo `displaySeasonNumber`/`displayEpisodeNumber`.
List<SeasonModel> swParseTmdbEpisodeGroupSeasons(
  Map<String, dynamic> groupJson,
) {
  final rawSubGroups = groupJson['groups'] as List<dynamic>?;
  if (rawSubGroups == null || rawSubGroups.isEmpty) return const [];

  final sortedGroups = rawSubGroups
      .whereType<Map<String, dynamic>>()
      .toList()
    ..sort(
      (a, b) => ((a['order'] as num?)?.toInt() ?? 0)
          .compareTo((b['order'] as num?)?.toInt() ?? 0),
    );

  final regularSeasons = <SeasonModel>[];
  final specialEpisodes = <EpisodeModel>[];
  var nextDisplaySeason = 1;

  for (final sub in sortedGroups) {
    final order = (sub['order'] as num?)?.toInt() ?? 0;
    final name = (sub['name'] ?? '').toString().trim();
    final lowerName = name.toLowerCase();
    final rawEpisodes = (sub['episodes'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList()
      ..sort((a, b) {
        final oa = (a['order'] as num?)?.toInt() ?? 0;
        final ob = (b['order'] as num?)?.toInt() ?? 0;
        if (oa != ob) return oa.compareTo(ob);
        final sa = (a['season_number'] as num?)?.toInt() ?? 0;
        final sb = (b['season_number'] as num?)?.toInt() ?? 0;
        if (sa != sb) return sa.compareTo(sb);
        final ea = (a['episode_number'] as num?)?.toInt() ?? 0;
        final eb = (b['episode_number'] as num?)?.toInt() ?? 0;
        return ea.compareTo(eb);
      });

    if (rawEpisodes.isEmpty) continue;

    final parsedAll = rawEpisodes
        .where((e) =>
            e['id'] != null &&
            e['season_number'] != null &&
            e['episode_number'] != null)
        .map(EpisodeModel.fromTmdbJson)
        .toList();
    if (parsedAll.isEmpty) continue;

    final isSpecialGroup = order == 0 ||
        lowerName.contains('special') ||
        lowerName.contains('especial') ||
        parsedAll.every((e) => e.seasonNumber == 0);

    if (isSpecialGroup) {
      specialEpisodes.addAll(parsedAll);
      continue;
    }

    final regularRaw = <EpisodeModel>[];
    for (final ep in parsedAll) {
      if (ep.seasonNumber == 0) {
        specialEpisodes.add(ep);
      } else {
        regularRaw.add(ep);
      }
    }
    if (regularRaw.isEmpty) continue;

    final displaySeason = nextDisplaySeason++;
    final mappedEpisodes = [
      for (var i = 0; i < regularRaw.length; i++)
        regularRaw[i].copyWith(
          displaySeasonNumber: displaySeason,
          displayEpisodeNumber: i + 1,
        ),
    ];

    final firstAirDate = mappedEpisodes
        .map((e) => e.airDate.trim())
        .firstWhere((d) => d.isNotEmpty, orElse: () => '');

    regularSeasons.add(
      SeasonModel(
        id: sub['id'].hashCode.abs(),
        seasonNumber: displaySeason,
        episodeCount: mappedEpisodes.length,
        name: name.isNotEmpty ? name : 'Temporada $displaySeason',
        airDate: firstAirDate,
        episodes: mappedEpisodes,
      ),
    );
  }

  if (specialEpisodes.isNotEmpty) {
    final seenSpecials = <int>{};
    final dedupSpecials = specialEpisodes
        .where((e) => seenSpecials.add(e.id))
        .toList()
      ..sort((a, b) => a.episodeNumber.compareTo(b.episodeNumber));
    final firstAirDate = dedupSpecials
        .map((e) => e.airDate.trim())
        .firstWhere((d) => d.isNotEmpty, orElse: () => '');
    regularSeasons.add(
      SeasonModel(
        id: 0,
        seasonNumber: 0,
        episodeCount: dedupSpecials.length,
        name: 'Especiais',
        airDate: firstAirDate,
        episodes: dedupSpecials,
      ),
    );
  }

  return regularSeasons;
}

/// Fallback: divide uma temporada única em temporadas virtuais quando há
/// intervalos >= [minGapDays] dias entre episódios consecutivos.
List<SeasonModel> swSplitSeasonByAirDateGaps(
  SeasonModel season, {
  int minGapDays = 90,
}) {
  if (season.seasonNumber <= 0 || season.episodes.length < 2) {
    return [season];
  }

  final sorted = [...season.episodes]
    ..sort((a, b) => a.episodeNumber.compareTo(b.episodeNumber));

  DateTime? parseDay(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final dt = DateTime.tryParse(trimmed);
    if (dt == null) return null;
    return DateTime(dt.year, dt.month, dt.day);
  }

  final chunks = <List<EpisodeModel>>[];
  var current = <EpisodeModel>[sorted.first];
  var prevDate = parseDay(sorted.first.airDate);

  for (var i = 1; i < sorted.length; i++) {
    final ep = sorted[i];
    final curDate = parseDay(ep.airDate);
    if (prevDate != null &&
        curDate != null &&
        curDate.difference(prevDate).inDays >= minGapDays) {
      chunks.add(current);
      current = [ep];
    } else {
      current.add(ep);
    }
    if (curDate != null) prevDate = curDate;
  }
  chunks.add(current);

  if (chunks.length < 2) return [season];

  return [
    for (var i = 0; i < chunks.length; i++)
      SeasonModel(
        id: season.id * 100 + i + 1,
        seasonNumber: i + 1,
        episodeCount: chunks[i].length,
        name: 'Temporada ${i + 1}',
        posterPath: season.posterPath,
        airDate: chunks[i]
            .map((e) => e.airDate.trim())
            .firstWhere((d) => d.isNotEmpty, orElse: () => ''),
        episodes: [
          for (var j = 0; j < chunks[i].length; j++)
            chunks[i][j].copyWith(
              displaySeasonNumber: i + 1,
              displayEpisodeNumber: j + 1,
            ),
        ],
      ),
  ];
}
