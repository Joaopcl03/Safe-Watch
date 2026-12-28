import 'package:flutter_test/flutter_test.dart';
import 'package:safe_watch/features/profile/models/stats_calculator.dart';
import 'package:safe_watch/features/profile/models/user_profile_model.dart';
import 'package:safe_watch/features/reading/models/manga_model.dart';
import 'package:safe_watch/features/reading/models/reading_item_model.dart';
import 'package:safe_watch/features/search/models/media_model.dart';
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';

void main() {
  group('StatsCalculator', () {
    test('splitDuration and formatNumber match TV Time formatting', () {
      // 5 months (5*30*1440) + 15 days (15*1440) + 6 hours (6*60) = 237960 min
      expect(StatsCalculator.splitDuration(237960), (5, 15, 6));
      expect(StatsCalculator.formatNumber(8558), '8.558');
      expect(StatsCalculator.formatNumber(675), '675');
      expect(StatsCalculator.formatNumber(1028), '1.028');
    });

    test('computes TV and Movie stats, rankings, and weekly buckets', () {
      final now = DateTime.utc(2026, 7, 4);
      final items = [
        WatchedItemModel(
          id: 'tv-1',
          mediaId: 1,
          title: 'Frieren',
          posterPath: '',
          mediaType: MediaType.tv,
          status: WatchedStatus.wantToWatch,
          genres: const ['Anime', 'Fantasia'],
          networks: const ['Tokyo MX'],
          showStatus: 'Returning Series',
          episodeRuntime: 24,
          totalEpisodes: 28,
          watchedAt: now,
          watchedEpisodes: const {'1:1': 1, '1:2': 1, '1:3': 1},
          episodeWatchDates: const {
            '1:1': '2026-07-02',
            '1:2': '2026-07-02',
            '1:3': '2026-07-03',
          },
        ),
        WatchedItemModel(
          id: 'mv-1',
          mediaId: 2,
          title: 'Suzume',
          posterPath: '',
          mediaType: MediaType.movie,
          status: WatchedStatus.watched,
          genres: const ['Anime', 'Fantasia'],
          movieRuntime: 122,
          watchCount: 1,
          watchedAt: now,
        ),
        const WatchedItemModel(
          id: 'mv-2',
          mediaId: 3,
          title: 'Dune 3',
          posterPath: '',
          mediaType: MediaType.movie,
          status: WatchedStatus.wantToWatch,
          genres: ['Ficção Científica'],
          movieRuntime: 150,
        ),
      ];

      final stats = StatsCalculator.compute(
        items: items,
        profile: const UserProfileModel(),
        now: now,
      );

      expect(stats.tvSeriesAdded, 1);
      expect(stats.tvSeriesInProduction, 1);
      expect(stats.tvEpisodesWatched, 3);
      expect(stats.tvEpisodesLast7Days, 3);
      expect(stats.tvRemainingEpisodes, 25);
      expect(stats.topTvGenres.first.label, 'Anime');
      expect(stats.topNetworks.first.label, 'Tokyo MX');
      expect(stats.topMarathons.first.seriesName, 'Frieren');
      expect(stats.topMarathons.first.episodes, 2);

      expect(stats.movieAddedCount, 2);
      expect(stats.movieWatchedCount, 1);
      expect(stats.movieRemainingCount, 1);
      expect(stats.movieTotalMinutes, 122);
      expect(stats.tvWeeklyEpisodes.length, 12);
      expect(stats.tvWeeklyEpisodes.last.value, 3);
    });

    test('excludes dropped shows, removes fake pace, and uses independent movie anchor', () {
      final now = DateTime.utc(2026, 12, 26);
      final droppedShow = WatchedItemModel(
        id: 'tv-drop',
        mediaId: 10,
        title: 'Dropped Show',
        posterPath: '',
        mediaType: MediaType.tv,
        status: WatchedStatus.wantToWatch,
        isArchived: true,
        totalEpisodes: 50,
        watchedEpisodes: const {'1:1': 1},
        episodeRuntime: 40,
        watchedAt: now.subtract(const Duration(days: 120)),
      );
      final recentMovie = WatchedItemModel(
        id: 'mv-recent',
        mediaId: 20,
        title: 'Recent Movie',
        posterPath: '',
        mediaType: MediaType.movie,
        status: WatchedStatus.watched,
        movieRuntime: 120,
        watchCount: 1,
        watchedAt: now.subtract(const Duration(days: 2)),
      );
      const profileWithStaleImport = UserProfileModel(
        importedStats: ImportedStats(
          epWatchCount: 999,
          totalSeriesRuntimeSeconds: 999999,
          movieWatchCount: 500,
          totalMoviesRuntimeSeconds: 999999,
        ),
      );

      final stats = StatsCalculator.compute(
        items: [droppedShow, recentMovie],
        profile: profileWithStaleImport,
        now: now,
      );

      // Série arquivada não entra nos restantes
      expect(stats.tvStartedCount, 0);
      expect(stats.tvRemainingEpisodes, 0);
      // Sem atividade recente em TV: ritmo 0 e sem previsão inventada
      expect(stats.tvWeeklyPace, 0.0);
      expect(stats.tvCatchUpDate, isNull);
      // Usa valores reais da biblioteca local em vez de travar em importedStats
      expect(stats.tvEpisodesWatched, 1);
      expect(stats.movieWatchedCount, 1);
      // Movie anchor independente encontra o filme dos últimos 7 dias
      expect(stats.movieWatchedLast7Days, 1);
      expect(stats.movieHoursLast7Days, 2);
      expect(stats.movieWeeklyCount.last.value, 1);
    });

    test('computes ReadingStats totals, languages, status and rankings', () {
      final stats = StatsCalculator.compute(
        items: const [],
        profile: const UserProfileModel(),
        readingItems: const [
          ReadingItemModel(
            id: 'mangalivre:orv',
            mangaId: 'orv',
            sourceId: 'mangalivre',
            title: "Omniscient Reader's Viewpoint",
            originalLanguage: 'ko',
            libraryStatus: MangaLibraryStatus.reading,
            isFavorite: true,
            hasPtBr: true,
            readChapterKeys: {'1', '2', '3'},
            tags: ['Ação', 'Fantasia'],
          ),
          ReadingItemModel(
            id: 'weebcentral:doom',
            mangaId: 'doom',
            sourceId: 'weebcentral',
            title: 'Doom Breaker',
            originalLanguage: 'ko',
            libraryStatus: MangaLibraryStatus.planToRead,
            hasPtBr: false,
            lastReadChapter: '5',
            tags: ['Ação'],
          ),
        ],
      );

      expect(stats.reading.totalWorks, 2);
      expect(stats.reading.totalChaptersRead, 8);
      expect(stats.reading.favoritesCount, 1);
      expect(stats.reading.ptBrCount, 1);
      expect(stats.reading.otherLangCount, 1);
      expect(stats.reading.readingCount, 1);
      expect(stats.reading.planToReadCount, 1);
      expect(stats.reading.manhwaCount, 2);
      expect(stats.reading.topGenres.first.label, 'Ação');
      expect(stats.reading.topGenres.first.count, 2);
      expect(stats.reading.topSources.length, 2);
    });
  });
}
