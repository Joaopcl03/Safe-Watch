/// Estatísticas globais preservadas do backup GDPR do TV Time.
class ImportedStats {
  const ImportedStats({
    this.totalSeriesRuntimeSeconds = 0,
    this.totalMoviesRuntimeSeconds = 0,
    this.epWatchCount = 0,
    this.movieWatchCount = 0,
    this.seriesFollowCount = 0,
  });

  factory ImportedStats.fromJson(Map<String, dynamic> json) {
    return ImportedStats(
      totalSeriesRuntimeSeconds:
          (json['totalSeriesRuntimeSeconds'] as num?)?.toInt() ?? 0,
      totalMoviesRuntimeSeconds:
          (json['totalMoviesRuntimeSeconds'] as num?)?.toInt() ?? 0,
      epWatchCount: (json['epWatchCount'] as num?)?.toInt() ?? 0,
      movieWatchCount: (json['movieWatchCount'] as num?)?.toInt() ?? 0,
      seriesFollowCount: (json['seriesFollowCount'] as num?)?.toInt() ?? 0,
    );
  }

  final int totalSeriesRuntimeSeconds;
  final int totalMoviesRuntimeSeconds;
  final int epWatchCount;
  final int movieWatchCount;
  final int seriesFollowCount;

  Map<String, dynamic> toJson() => {
        'totalSeriesRuntimeSeconds': totalSeriesRuntimeSeconds,
        'totalMoviesRuntimeSeconds': totalMoviesRuntimeSeconds,
        'epWatchCount': epWatchCount,
        'movieWatchCount': movieWatchCount,
        'seriesFollowCount': seriesFollowCount,
      };
}

class TopEmotionEntry {
  const TopEmotionEntry({
    required this.seriesName,
    required this.emotion,
    required this.count,
  });

  factory TopEmotionEntry.fromJson(Map<String, dynamic> json) {
    return TopEmotionEntry(
      seriesName: (json['seriesName'] ?? '') as String,
      emotion: (json['emotion'] ?? 'Wow') as String,
      count: (json['count'] as num?)?.toInt() ?? 1,
    );
  }

  final String seriesName;
  final String emotion;
  final int count;

  Map<String, dynamic> toJson() => {
        'seriesName': seriesName,
        'emotion': emotion,
        'count': count,
      };
}

/// Resumo de avaliações/votos/emoções importado do backup TV Time.
class RatingsSummary {
  const RatingsSummary({
    this.tvRatingsCount = 0,
    this.ratedTvShowsCount = 0,
    this.movieRatingsCount = 0,
    this.ratedMoviesCount = 0,
    this.characterVotesCount = 0,
    this.topEmotions = const [],
  });

  factory RatingsSummary.fromJson(Map<String, dynamic> json) {
    return RatingsSummary(
      tvRatingsCount: (json['tvRatingsCount'] as num?)?.toInt() ?? 0,
      ratedTvShowsCount: (json['ratedTvShowsCount'] as num?)?.toInt() ?? 0,
      movieRatingsCount: (json['movieRatingsCount'] as num?)?.toInt() ?? 0,
      ratedMoviesCount: (json['ratedMoviesCount'] as num?)?.toInt() ?? 0,
      characterVotesCount: (json['characterVotesCount'] as num?)?.toInt() ?? 0,
      topEmotions: (json['topEmotions'] as List<dynamic>? ?? const [])
          .map((e) => TopEmotionEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  final int tvRatingsCount;
  final int ratedTvShowsCount;
  final int movieRatingsCount;
  final int ratedMoviesCount;
  final int characterVotesCount;
  final List<TopEmotionEntry> topEmotions;

  Map<String, dynamic> toJson() => {
        'tvRatingsCount': tvRatingsCount,
        'ratedTvShowsCount': ratedTvShowsCount,
        'movieRatingsCount': movieRatingsCount,
        'ratedMoviesCount': ratedMoviesCount,
        'characterVotesCount': characterVotesCount,
        'topEmotions': topEmotions.map((e) => e.toJson()).toList(),
      };
}

/// Perfil local do usuário (carregado do seed TV Time e editável na UI).
class UserProfileModel {
  const UserProfileModel({
    this.displayName = 'João Pedro',
    this.birthYear = 1995,
    this.gender = 'Homem',
    this.country = 'Brasil',
    this.avatarUrl = '',
    this.coverUrl = '',
    this.followingCount = 0,
    this.followersCount = 0,
    this.commentsCount = 0,
    this.badges = const [],
    this.importedStats = const ImportedStats(),
    this.ratingsSummary = const RatingsSummary(),
  });

  factory UserProfileModel.fromJson(Map<String, dynamic> json) {
    return UserProfileModel(
      displayName: (json['displayName'] ?? 'João Pedro') as String,
      birthYear: (json['birthYear'] as num?)?.toInt() ?? 1995,
      gender: (json['gender'] ?? 'Homem') as String,
      country: (json['country'] ?? 'Brasil') as String,
      avatarUrl: (json['avatarUrl'] ?? '') as String,
      coverUrl: (json['coverUrl'] ?? '') as String,
      followingCount: (json['followingCount'] as num?)?.toInt() ?? 0,
      followersCount: (json['followersCount'] as num?)?.toInt() ?? 0,
      commentsCount: (json['commentsCount'] as num?)?.toInt() ?? 0,
      badges: (json['badges'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      importedStats: json['importedStats'] is Map<String, dynamic>
          ? ImportedStats.fromJson(
              json['importedStats'] as Map<String, dynamic>,
            )
          : const ImportedStats(),
      ratingsSummary: json['ratingsSummary'] is Map<String, dynamic>
          ? RatingsSummary.fromJson(
              json['ratingsSummary'] as Map<String, dynamic>,
            )
          : const RatingsSummary(),
    );
  }

  final String displayName;
  final int birthYear;
  final String gender;
  final String country;
  final String avatarUrl;
  final String coverUrl;
  final int followingCount;
  final int followersCount;
  final int commentsCount;
  final List<String> badges;
  final ImportedStats importedStats;
  final RatingsSummary ratingsSummary;

  Map<String, dynamic> toJson() => {
        'displayName': displayName,
        'birthYear': birthYear,
        'gender': gender,
        'country': country,
        'avatarUrl': avatarUrl,
        'coverUrl': coverUrl,
        'followingCount': followingCount,
        'followersCount': followersCount,
        'commentsCount': commentsCount,
        'badges': badges,
        'importedStats': importedStats.toJson(),
        'ratingsSummary': ratingsSummary.toJson(),
      };

  UserProfileModel copyWith({
    String? displayName,
    int? birthYear,
    String? gender,
    String? country,
    String? avatarUrl,
    String? coverUrl,
    int? followingCount,
    int? followersCount,
    int? commentsCount,
    List<String>? badges,
    ImportedStats? importedStats,
    RatingsSummary? ratingsSummary,
  }) {
    return UserProfileModel(
      displayName: displayName ?? this.displayName,
      birthYear: birthYear ?? this.birthYear,
      gender: gender ?? this.gender,
      country: country ?? this.country,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      coverUrl: coverUrl ?? this.coverUrl,
      followingCount: followingCount ?? this.followingCount,
      followersCount: followersCount ?? this.followersCount,
      commentsCount: commentsCount ?? this.commentsCount,
      badges: badges ?? this.badges,
      importedStats: importedStats ?? this.importedStats,
      ratingsSummary: ratingsSummary ?? this.ratingsSummary,
    );
  }
}
