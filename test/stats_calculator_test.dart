import 'package:flutter_test/flutter_test.dart';
import 'package:safe_watch/features/profile/models/stats_calculator.dart';
import 'package:safe_watch/features/profile/models/user_profile_model.dart';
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
  });
}
