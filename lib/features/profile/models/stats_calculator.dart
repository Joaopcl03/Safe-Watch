import 'package:safe_watch/features/profile/models/user_profile_model.dart';
import 'package:safe_watch/features/reading/models/manga_model.dart';
import 'package:safe_watch/features/reading/models/reading_item_model.dart';
import 'package:safe_watch/features/search/models/media_model.dart';
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';

/// Ponto de um gráfico de barras semanal.
class WeeklyBarPoint {
  const WeeklyBarPoint({
    required this.weekLabel,
    required this.value,
  });

  final String weekLabel;
  final int value;
}

/// Linha de "Maiores maratonas".
class MarathonEntry {
  const MarathonEntry({
    required this.seriesName,
    required this.episodes,
    required this.hours,
  });

  final String seriesName;
  final int episodes;
  final int hours;
}

/// Entrada de ranking (gêneros, emissoras, fontes).
class RankingEntry {
  const RankingEntry({required this.label, required this.count});

  final String label;
  final int count;
}

/// Estatísticas da biblioteca de leitura (Mangás & Manhwas).
class ReadingStats {
  const ReadingStats({
    required this.totalWorks,
    required this.totalChaptersRead,
    required this.favoritesCount,
    required this.ptBrCount,
    required this.otherLangCount,
    required this.readingCount,
    required this.planToReadCount,
    required this.completedCount,
    required this.onHoldCount,
    required this.droppedCount,
    required this.manhwaCount,
    required this.mangaCount,
    required this.manhuaCount,
    required this.topGenres,
    required this.topSources,
  });

  const ReadingStats.empty()
      : totalWorks = 0,
        totalChaptersRead = 0,
        favoritesCount = 0,
        ptBrCount = 0,
        otherLangCount = 0,
        readingCount = 0,
        planToReadCount = 0,
        completedCount = 0,
        onHoldCount = 0,
        droppedCount = 0,
        manhwaCount = 0,
        mangaCount = 0,
        manhuaCount = 0,
        topGenres = const [],
        topSources = const [];

  final int totalWorks;
  final int totalChaptersRead;
  final int favoritesCount;
  final int ptBrCount;
  final int otherLangCount;
  final int readingCount;
  final int planToReadCount;
  final int completedCount;
  final int onHoldCount;
  final int droppedCount;
  final int manhwaCount;
  final int mangaCount;
  final int manhuaCount;
  final List<RankingEntry> topGenres;
  final List<RankingEntry> topSources;
}

/// Estatísticas consolidadas (abas SÉRIES, FILMES e LEITURA).
class SafeWatchStats {
  const SafeWatchStats({
    required this.tvTotalMinutes,
    required this.tvHoursLast7Days,
    required this.tvEpisodesWatched,
    required this.tvEpisodesLast7Days,
    required this.tvSeriesAdded,
    required this.tvSeriesInProduction,
    required this.tvStartedCount,
    required this.tvRemainingEpisodes,
    required this.tvRemainingHours,
    required this.tvWeeklyPace,
    required this.tvCatchUpDate,
    required this.tvWeeklyHours,
    required this.tvWeeklyEpisodes,
    required this.topMarathons,
    required this.topTvGenres,
    required this.topNetworks,
    required this.movieTotalMinutes,
    required this.movieHoursLast7Days,
    required this.movieWatchedCount,
    required this.movieWatchedLast7Days,
    required this.movieAddedCount,
    required this.movieRemainingCount,
    required this.movieRemainingHours,
    required this.movieWeeklyPace,
    required this.movieCatchUpDate,
    required this.movieWeeklyHours,
    required this.movieWeeklyCount,
    required this.topMovieGenres,
    this.reading = const ReadingStats.empty(),
  });

  // TV
  final int tvTotalMinutes;
  final int tvHoursLast7Days;
  final int tvEpisodesWatched;
  final int tvEpisodesLast7Days;
  final int tvSeriesAdded;
  final int tvSeriesInProduction;
  final int tvStartedCount;
  final int tvRemainingEpisodes;
  final int tvRemainingHours;
  final double tvWeeklyPace;
  final DateTime? tvCatchUpDate;
  final List<WeeklyBarPoint> tvWeeklyHours;
  final List<WeeklyBarPoint> tvWeeklyEpisodes;
  final List<MarathonEntry> topMarathons;
  final List<RankingEntry> topTvGenres;
  final List<RankingEntry> topNetworks;

  // Movies
  final int movieTotalMinutes;
  final int movieHoursLast7Days;
  final int movieWatchedCount;
  final int movieWatchedLast7Days;
  final int movieAddedCount;
  final int movieRemainingCount;
  final int movieRemainingHours;
  final double movieWeeklyPace;
  final DateTime? movieCatchUpDate;
  final List<WeeklyBarPoint> movieWeeklyHours;
  final List<WeeklyBarPoint> movieWeeklyCount;
  final List<RankingEntry> topMovieGenres;

  // Reading
  final ReadingStats reading;
}

/// Calculadora pura de estatísticas a partir da biblioteca local.
abstract final class StatsCalculator {
  static SafeWatchStats compute({
    required List<WatchedItemModel> items,
    required UserProfileModel profile,
    List<ReadingItemModel> readingItems = const [],
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    final series = items.where((i) => i.mediaType == MediaType.tv).toList();
    final movies = items.where((i) => i.mediaType == MediaType.movie).toList();
    final imp = profile.importedStats;

    // ── TV Stats ────────────────────────────────────────────────────────────
    var computedEpisodes = 0;
    var computedTvMinutes = 0;
    var tvInProduction = 0;
    var tvStarted = 0;
    var tvRemainingEps = 0;
    var tvRemainingMin = 0;
    final tvGenreCounts = <String, int>{};
    final networkCounts = <String, int>{};
    final marathonsByDay = <String, (String name, int eps, int mins)>{};

    // Data-âncora independente para Séries
    final allTvDates = <DateTime>[];
    for (final s in series) {
      if (s.watchedAt != null) allTvDates.add(s.watchedAt!);
      for (final dateStr in s.episodeWatchDates.values) {
        final dt = DateTime.tryParse(dateStr);
        if (dt != null) allTvDates.add(dt);
      }
    }
    final tvAnchorDate = _resolveAnchorDate(allTvDates, refNow);

    final tvWeekEps = List<int>.filled(12, 0);
    final tvWeekMins = List<int>.filled(12, 0);
    var tvEpsLast7 = 0;
    var tvMinsLast7 = 0;
    var tvEpsLast60 = 0;

    for (final s in series) {
      computedEpisodes += s.watchedEpisodeCount;
      computedTvMinutes += s.effectiveWatchedMinutes;
      if (s.isInProduction) tvInProduction++;
      if (!s.isArchived && s.hasStarted) {
        tvStarted++;
        if (s.remainingEpisodes > 0) {
          tvRemainingEps += s.remainingEpisodes;
          final rt = s.episodeRuntime > 0 ? s.episodeRuntime : 24;
          tvRemainingMin += s.remainingEpisodes * rt;
        }
      }
      for (final g in s.genres) {
        tvGenreCounts[g] = (tvGenreCounts[g] ?? 0) + 1;
      }
      for (final n in s.networks) {
        networkCounts[n] = (networkCounts[n] ?? 0) + 1;
      }

      final epMin = s.episodeRuntime > 0 ? s.episodeRuntime : 24;
      final perDay = <String, int>{};
      s.episodeWatchDates.forEach((epKey, dateStr) {
        perDay[dateStr] = (perDay[dateStr] ?? 0) + 1;
        final dt = DateTime.tryParse(dateStr);
        if (dt == null) return;
        final diffDays = tvAnchorDate.difference(dt).inDays;
        if (diffDays >= 0 && diffDays < 7) {
          tvEpsLast7++;
          tvMinsLast7 += epMin;
        }
        if (diffDays >= 0 && diffDays < 60) {
          tvEpsLast60++;
        }
        final weekIdx = 11 - (diffDays ~/ 7);
        if (weekIdx >= 0 && weekIdx < 12) {
          tvWeekEps[weekIdx]++;
          tvWeekMins[weekIdx] += epMin;
        }
      });

      perDay.forEach((dateStr, count) {
        final key = '${s.id}|$dateStr';
        marathonsByDay[key] = (s.title, count, count * epMin);
      });
    }

    // Usa sempre a soma local quando há séries carregadas; só usa importedStats
    // como fallback quando a biblioteca local ainda está vazia.
    final tvTotalMinutes = series.isNotEmpty
        ? computedTvMinutes
        : (imp.totalSeriesRuntimeSeconds > 0
            ? imp.totalSeriesRuntimeSeconds ~/ 60
            : 0);
    final tvEpisodesWatched =
        series.isNotEmpty ? computedEpisodes : imp.epWatchCount;

    final tvPace = tvEpsLast60 > 0 ? (tvEpsLast60 / 8.57) : 0.0;
    final tvCatchUp = (tvRemainingEps > 0 && tvPace > 0)
        ? refNow.add(Duration(days: ((tvRemainingEps / tvPace) * 7).round()))
        : null;

    final sortedMarathons = marathonsByDay.values.toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
    final topMarathons = sortedMarathons
        .take(5)
        .map((m) => MarathonEntry(
              seriesName: m.$1,
              episodes: m.$2,
              hours: (m.$3 / 60).round(),
            ))
        .toList();

    final topTvGenres = _topEntries(tvGenreCounts, 5);
    final topNetworks = _topEntries(networkCounts, 5);
    final tvWeekLabels = _buildWeekLabels(tvAnchorDate);

    // ── Movie Stats ─────────────────────────────────────────────────────────
    var movieWatched = 0;
    var movieMinutes = 0;
    var movieRemaining = 0;
    var movieRemainingMin = 0;
    final movieGenreCounts = <String, int>{};

    // Data-âncora independente para Filmes
    final allMovieDates = <DateTime>[];
    for (final m in movies) {
      if (m.status == WatchedStatus.watched && m.watchedAt != null) {
        allMovieDates.add(m.watchedAt!);
      }
    }
    final movieAnchorDate = _resolveAnchorDate(allMovieDates, refNow);

    final movieWeekCount = List<int>.filled(12, 0);
    final movieWeekMins = List<int>.filled(12, 0);
    var movieLast7 = 0;
    var movieMinsLast7 = 0;
    var movieLast60 = 0;

    for (final m in movies) {
      for (final g in m.genres) {
        movieGenreCounts[g] = (movieGenreCounts[g] ?? 0) + 1;
      }
      if (m.status == WatchedStatus.watched) {
        movieWatched++;
        final mins = m.effectiveWatchedMinutes;
        movieMinutes += mins;
        final dt = m.watchedAt;
        if (dt != null) {
          final diffDays = movieAnchorDate.difference(dt).inDays;
          if (diffDays >= 0 && diffDays < 7) {
            movieLast7++;
            movieMinsLast7 += mins;
          }
          if (diffDays >= 0 && diffDays < 60) {
            movieLast60++;
          }
          final weekIdx = 11 - (diffDays ~/ 7);
          if (weekIdx >= 0 && weekIdx < 12) {
            movieWeekCount[weekIdx]++;
            movieWeekMins[weekIdx] += mins;
          }
        }
      } else {
        movieRemaining++;
        movieRemainingMin += m.movieRuntime > 0 ? m.movieRuntime : 110;
      }
    }

    final movieTotalMinutes = movies.isNotEmpty
        ? movieMinutes
        : (imp.totalMoviesRuntimeSeconds > 0
            ? imp.totalMoviesRuntimeSeconds ~/ 60
            : 0);
    final movieWatchedTotal =
        movies.isNotEmpty ? movieWatched : imp.movieWatchCount;

    final moviePace = movieLast60 > 0 ? (movieLast60 / 8.57) : 0.0;
    final movieCatchUp = (movieRemaining > 0 && moviePace > 0)
        ? refNow.add(Duration(days: ((movieRemaining / moviePace) * 7).round()))
        : null;
    final movieWeekLabels = _buildWeekLabels(movieAnchorDate);

    // ── Reading Stats ───────────────────────────────────────────────────────
    final readingStats = _computeReadingStats(readingItems);

    return SafeWatchStats(
      tvTotalMinutes: tvTotalMinutes,
      tvHoursLast7Days: (tvMinsLast7 / 60).round(),
      tvEpisodesWatched: tvEpisodesWatched,
      tvEpisodesLast7Days: tvEpsLast7,
      tvSeriesAdded: series.length,
      tvSeriesInProduction: tvInProduction,
      tvStartedCount: tvStarted,
      tvRemainingEpisodes: tvRemainingEps,
      tvRemainingHours: (tvRemainingMin / 60).round(),
      tvWeeklyPace: tvPace,
      tvCatchUpDate: tvCatchUp,
      tvWeeklyHours: [
        for (var i = 0; i < 12; i++)
          WeeklyBarPoint(
            weekLabel: tvWeekLabels[i],
            value: (tvWeekMins[i] / 60).round(),
          ),
      ],
      tvWeeklyEpisodes: [
        for (var i = 0; i < 12; i++)
          WeeklyBarPoint(
            weekLabel: tvWeekLabels[i],
            value: tvWeekEps[i],
          ),
      ],
      topMarathons: topMarathons,
      topTvGenres: topTvGenres,
      topNetworks: topNetworks,
      movieTotalMinutes: movieTotalMinutes,
      movieHoursLast7Days: (movieMinsLast7 / 60).round(),
      movieWatchedCount: movieWatchedTotal,
      movieWatchedLast7Days: movieLast7,
      movieAddedCount: movies.length,
      movieRemainingCount: movieRemaining,
      movieRemainingHours: (movieRemainingMin / 60).round(),
      movieWeeklyPace: moviePace,
      movieCatchUpDate: movieCatchUp,
      movieWeeklyHours: [
        for (var i = 0; i < 12; i++)
          WeeklyBarPoint(
            weekLabel: movieWeekLabels[i],
            value: (movieWeekMins[i] / 60).round(),
          ),
      ],
      movieWeeklyCount: [
        for (var i = 0; i < 12; i++)
          WeeklyBarPoint(
            weekLabel: movieWeekLabels[i],
            value: movieWeekCount[i],
          ),
      ],
      topMovieGenres: _topEntries(movieGenreCounts, 5),
      reading: readingStats,
    );
  }

  static DateTime _resolveAnchorDate(List<DateTime> dates, DateTime refNow) {
    if (dates.isEmpty) return refNow;
    dates.sort();
    final newest = dates.last;
    if (refNow.difference(newest).inDays > 45) return newest;
    return refNow;
  }

  static List<String> _buildWeekLabels(DateTime anchorDate) {
    return List<String>.generate(12, (i) {
      final d = anchorDate.subtract(Duration(days: (11 - i) * 7));
      final weekOfYear =
          ((d.difference(DateTime(d.year, 1, 1)).inDays) ~/ 7) + 1;
      return '$weekOfYear';
    });
  }

  static ReadingStats _computeReadingStats(List<ReadingItemModel> items) {
    if (items.isEmpty) return const ReadingStats.empty();

    var totalChaptersRead = 0;
    var favorites = 0;
    var ptBr = 0;
    var otherLang = 0;
    var reading = 0;
    var planToRead = 0;
    var completed = 0;
    var onHold = 0;
    var dropped = 0;
    var manhwa = 0;
    var manga = 0;
    var manhua = 0;
    final genreCounts = <String, int>{};
    final sourceCounts = <String, int>{};

    for (final item in items) {
      if (item.readChapterKeys.isNotEmpty) {
        totalChaptersRead += item.readChapterKeys.length;
      } else {
        final fallback = double.tryParse(item.lastReadChapter.trim());
        if (fallback != null && fallback > 0) {
          totalChaptersRead += fallback.floor();
        }
      }
      if (item.isFavorite) favorites++;
      if (item.isPtBrAvailable) {
        ptBr++;
      } else {
        otherLang++;
      }
      switch (item.libraryStatus) {
        case MangaLibraryStatus.reading:
          reading++;
        case MangaLibraryStatus.planToRead:
          planToRead++;
        case MangaLibraryStatus.completed:
          completed++;
        case MangaLibraryStatus.onHold:
          onHold++;
        case MangaLibraryStatus.dropped:
          dropped++;
      }
      switch (item.contentType) {
        case MangaContentType.manhwa:
          manhwa++;
        case MangaContentType.manga:
          manga++;
        case MangaContentType.manhua:
          manhua++;
        case MangaContentType.comic:
          break;
      }
      for (final g in item.tags) {
        if (g.trim().isNotEmpty) {
          genreCounts[g] = (genreCounts[g] ?? 0) + 1;
        }
      }
      final src = item.sourceDisplayName;
      sourceCounts[src] = (sourceCounts[src] ?? 0) + 1;
    }

    return ReadingStats(
      totalWorks: items.length,
      totalChaptersRead: totalChaptersRead,
      favoritesCount: favorites,
      ptBrCount: ptBr,
      otherLangCount: otherLang,
      readingCount: reading,
      planToReadCount: planToRead,
      completedCount: completed,
      onHoldCount: onHold,
      droppedCount: dropped,
      manhwaCount: manhwa,
      mangaCount: manga,
      manhuaCount: manhua,
      topGenres: _topEntries(genreCounts, 5),
      topSources: _topEntries(sourceCounts, 5),
    );
  }

  static List<RankingEntry> _topEntries(Map<String, int> map, int limit) {
    final entries = map.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries
        .take(limit)
        .map((e) => RankingEntry(label: e.key, count: e.value))
        .toList();
  }

  /// Formata minutos como `(months, days, hours)`.
  static (int months, int days, int hours) splitDuration(int minutes) {
    const minutesPerDay = 24 * 60;
    const minutesPerMonth = 30 * minutesPerDay;
    final months = minutes ~/ minutesPerMonth;
    final days = (minutes % minutesPerMonth) ~/ minutesPerDay;
    final hours = (minutes % minutesPerDay) ~/ 60;
    return (months, days, hours);
  }

  /// Formata inteiro com separador de milhar brasileiro (`8.558`).
  static String formatNumber(int value) {
    final digits = value.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }
}
