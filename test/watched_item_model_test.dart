import 'package:flutter_test/flutter_test.dart';
import 'package:safe_watch/features/search/models/media_model.dart';
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';

void main() {
  group('WatchedItemModel', () {
    test('JSON round-trip preserves all TV Time fields', () {
      final original = WatchedItemModel(
        id: 'watched-123-tv',
        mediaId: 123,
        tvdbId: 71503,
        title: 'Teen Titans',
        posterPath: 'https://static.tvmaze.com/uploads/images/medium_portrait/6/15165.jpg',
        backdropPath: 'https://static.tvmaze.com/uploads/images/original_untouched/6/15165.jpg',
        customPosterUrl: 'https://example.com/custom.jpg',
        overview: 'Hero team.',
        releaseDate: '2003-07-19',
        showStatus: 'Ended',
        genres: const ['Ação', 'Animação'],
        networks: const ['Cartoon Network'],
        mediaType: MediaType.tv,
        status: WatchedStatus.wantToWatch,
        watchedAt: DateTime.utc(2026, 7, 1),
        addedAt: DateTime.utc(2020, 10, 14),
        seasonProgress: 2,
        episodeProgress: 3,
        totalSeasons: 5,
        totalEpisodes: 65,
        episodeRuntime: 22,
        voteAverage: 8.1,
        isFavorite: true,
        watchedEpisodes: const {'1:1': 1, '1:2': 2, '2:1': 1},
        episodeWatchDates: const {'1:1': '2026-06-28', '1:2': '2026-06-29'},
      );

      final decoded = WatchedItemModel.fromJson(original.toJson());
      expect(decoded.id, original.id);
      expect(decoded.tvdbId, 71503);
      expect(decoded.isFavorite, isTrue);
      expect(decoded.effectivePosterUrl, 'https://example.com/custom.jpg');
      expect(decoded.watchedEpisodeCount, 3);
      expect(decoded.totalEpisodeWatches, 4);
      expect(decoded.episodeWatchCount(1, 2), 2);
      expect(decoded.watchedCountInSeason(1), 2);
      expect(decoded.watchedCountInSeason(2), 1);
      expect(decoded.nextEpisodeToWatch, (2, 2));
      expect(decoded.hasTmdbId, isTrue);
    });

    test('tvCategory classifies upNext, stale, notStarted, upToDate, finished, archived', () {
      final now = DateTime.utc(2026, 7, 4);

      const notStarted = WatchedItemModel(
        id: '1',
        mediaId: 1,
        title: 'A',
        posterPath: '',
        mediaType: MediaType.tv,
        status: WatchedStatus.wantToWatch,
      );
      expect(notStarted.tvCategory(now: now), TvSeriesCategory.notStarted);

      final upNext = notStarted.copyWith(
        watchedEpisodes: const {'1:1': 1},
        totalEpisodes: 10,
        watchedAt: now.subtract(const Duration(days: 5)),
      );
      expect(upNext.tvCategory(now: now), TvSeriesCategory.upNext);

      final stale = upNext.copyWith(
        watchedAt: now.subtract(const Duration(days: 60)),
      );
      expect(stale.tvCategory(now: now), TvSeriesCategory.stale);

      final finished = upNext.copyWith(
        watchedEpisodes: const {
          '1:1': 1,
          '1:2': 1,
        },
        totalEpisodes: 2,
        showStatus: 'Ended',
      );
      expect(finished.tvCategory(now: now), TvSeriesCategory.finished);

      final upToDate = finished.copyWith(showStatus: 'Returning Series');
      expect(upToDate.tvCategory(now: now), TvSeriesCategory.upToDate);

      final archived = upNext.copyWith(isArchived: true);
      expect(archived.tvCategory(now: now), TvSeriesCategory.archived);
    });
  });
}
