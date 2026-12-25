import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safe_watch/core/api/api_config.dart';
import 'package:safe_watch/core/theme/theme.dart';
import 'package:safe_watch/features/profile/models/custom_list_model.dart';
import 'package:safe_watch/features/profile/models/user_profile_model.dart';
import 'package:safe_watch/features/profile/templates/library_grid_template.dart';
import 'package:safe_watch/features/search/controllers/search_controller.dart';
import 'package:safe_watch/features/search/models/episode_model.dart';
import 'package:safe_watch/features/search/models/media_model.dart';
import 'package:safe_watch/features/search/models/season_model.dart';
import 'package:safe_watch/features/search/templates/media_detail_template.dart';
import 'package:safe_watch/features/search/templates/search_template.dart';
import 'package:safe_watch/features/watched_list/controllers/watched_list_controller.dart';
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';
import 'package:safe_watch/features/watched_list/repositories/watched_list_repository_interface.dart';
import 'package:safe_watch/shared/widgets/sw_media_widgets.dart';

class _InMemoryRepo implements WatchedListRepositoryInterface {
  _InMemoryRepo(this._items);
  final List<WatchedItemModel> _items;

  @override
  Future<void> addWatchedItem(WatchedItemModel item) async => _items.add(item);

  @override
  Future<String> exportBackupJson() async => '{}';

  @override
  Future<List<CustomListModel>> getCustomLists() async => const [];

  @override
  Future<List<WatchedItemModel>> getItemsByStatus(WatchedStatus status) async =>
      _items.where((i) => i.status == status).toList();

  @override
  Future<UserProfileModel> getUserProfile() async => const UserProfileModel();

  @override
  Future<List<WatchedItemModel>> getWatchedItems() async =>
      List.unmodifiable(_items);

  @override
  Future<void> importBackupJson(String jsonString) async {}

  @override
  Future<bool> isMediaInList(int mediaId) async =>
      _items.any((i) => i.mediaId == mediaId);

  @override
  Future<void> removeWatchedItem(String id) async =>
      _items.removeWhere((i) => i.id == id);

  @override
  Future<void> clearAllLocalData() async => _items.clear();

  @override
  Future<void> saveAllItems(List<WatchedItemModel> items) async {}

  @override
  Future<void> saveCustomLists(List<CustomListModel> lists) async {}

  @override
  Future<void> saveUserProfile(UserProfileModel profile) async {}

  @override
  Future<void> updateWatchedItem(WatchedItemModel item) async {
    final idx = _items.indexWhere((e) => e.id == item.id);
    if (idx != -1) _items[idx] = item;
  }
}

void main() {
  test('markEpisodesWatchedBatch fills only unwatched episodes and preserves watch counts', () async {
    const initial = WatchedItemModel(
      id: 'watched-10-tv',
      mediaId: 10,
      title: 'Test Show',
      posterPath: '',
      mediaType: MediaType.tv,
      status: WatchedStatus.wantToWatch,
      totalEpisodes: 5,
      watchedEpisodes: {'1:1': 2, '1:3': 1},
    );
    final repo = _InMemoryRepo([initial]);
    final container = ProviderContainer(
      overrides: [watchedListRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);

    await container.read(watchedListControllerProvider.future);
    await container
        .read(watchedListControllerProvider.notifier)
        .markEpisodesWatchedBatch(
          'watched-10-tv',
          const [(1, 1), (1, 2), (1, 3), (1, 4), (1, 5)],
        );

    final updated =
        container.read(watchedListControllerProvider.notifier).findById('watched-10-tv')!;
    expect(updated.episodeWatchCount(1, 1), 2); // preserved rewatch ×2
    expect(updated.episodeWatchCount(1, 2), 1); // filled
    expect(updated.episodeWatchCount(1, 3), 1); // preserved ×1
    expect(updated.episodeWatchCount(1, 4), 1); // filled
    expect(updated.episodeWatchCount(1, 5), 1); // filled
    expect(updated.status, WatchedStatus.watched);
  });

  testWidgets('showItemOptionsSheet renders without overflow on 360x640 viewport',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const item = WatchedItemModel(
      id: 'watched-10-tv',
      mediaId: 10,
      title: 'Test Show',
      posterPath: '',
      mediaType: MediaType.tv,
      status: WatchedStatus.wantToWatch,
      watchedEpisodes: {'1:1': 1},
      totalEpisodes: 10,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          watchedListRepositoryProvider.overrideWithValue(_InMemoryRepo([item])),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Center(
                child: ElevatedButton(
                  onPressed: () => showItemOptionsSheet(context, ref, item),
                  child: const Text('OPEN'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();

    expect(find.text('Personalizar'), findsOneWidget);
    expect(find.text('Compartilhar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('NextEpisodeResolution and progressText', () {
    test('jumps from end of season 1 (T01E12) to T02E01 instead of T01E13', () {
      final s1Watched = {for (var e = 1; e <= 12; e++) '1:$e': 1};
      final item = WatchedItemModel(
        id: 'watched-1-tv',
        mediaId: 1,
        title: 'Two Season Show',
        posterPath: '',
        mediaType: MediaType.tv,
        status: WatchedStatus.wantToWatch,
        totalSeasons: 2,
        totalEpisodes: 22,
        watchedEpisodes: s1Watched,
      );
      const seasons = [
        SeasonModel(id: 1, seasonNumber: 1, episodeCount: 12, name: 'S1'),
        SeasonModel(id: 2, seasonNumber: 2, episodeCount: 10, name: 'S2'),
      ];

      final res = WatchedItemModel.resolveNextEpisodeForMedia(
        item,
        seasons,
        now: DateTime(2026, 12, 25),
      );
      expect(res.hasNextEpisode, isTrue);
      expect(res.season, 2);
      expect(res.episode, 1);
    });

    test('returns no next episode when all episodes are watched', () {
      final allWatched = {
        for (var e = 1; e <= 12; e++) '1:$e': 1,
        for (var e = 1; e <= 10; e++) '2:$e': 1,
      };
      final item = WatchedItemModel(
        id: 'watched-2-tv',
        mediaId: 2,
        title: 'Finished Show',
        posterPath: '',
        mediaType: MediaType.tv,
        status: WatchedStatus.watched,
        showStatus: 'Ended',
        totalSeasons: 2,
        totalEpisodes: 22,
        watchedEpisodes: allWatched,
      );
      const seasons = [
        SeasonModel(id: 1, seasonNumber: 1, episodeCount: 12, name: 'S1'),
        SeasonModel(id: 2, seasonNumber: 2, episodeCount: 10, name: 'S2'),
      ];

      final res = WatchedItemModel.resolveNextEpisodeForMedia(
        item,
        seasons,
        now: DateTime(2026, 12, 25),
      );
      expect(res.hasNextEpisode, isFalse);
      expect(res.hasUpcomingEpisode, isFalse);
      expect(item.progressText, 'Tudo assistido');
    });

    test('ignores future un-aired episodes and sets upcoming metadata', () {
      const item = WatchedItemModel(
        id: 'watched-3-tv',
        mediaId: 3,
        title: 'Ongoing Show',
        posterPath: '',
        mediaType: MediaType.tv,
        status: WatchedStatus.watched,
        showStatus: 'Returning Series',
        totalSeasons: 1,
        totalEpisodes: 2,
        watchedEpisodes: {'1:1': 1, '1:2': 1},
      );
      const seasons = [
        SeasonModel(
          id: 1,
          seasonNumber: 1,
          episodeCount: 3,
          name: 'S1',
          episodes: [
            EpisodeModel(
              id: 101,
              episodeNumber: 1,
              seasonNumber: 1,
              name: 'Ep 1',
              airDate: '2026-12-01',
            ),
            EpisodeModel(
              id: 102,
              episodeNumber: 2,
              seasonNumber: 1,
              name: 'Ep 2',
              airDate: '2026-12-10',
            ),
            EpisodeModel(
              id: 103,
              episodeNumber: 3,
              seasonNumber: 1,
              name: 'Ep 3',
              airDate: '2027-01-15',
            ),
          ],
        ),
      ];

      final res = WatchedItemModel.resolveNextEpisodeForMedia(
        item,
        seasons,
        now: DateTime(2026, 12, 25),
      );
      expect(res.hasNextEpisode, isFalse);
      expect(res.hasUpcomingEpisode, isTrue);
      expect(res.nextAirDate, '2027-01-15');
      expect(item.progressText, 'Continua...');
    });
  });

  group('LibraryGridTemplate movie filter sheet', () {
    const favMovie = WatchedItemModel(
      id: 'watched-100-movie',
      mediaId: 100,
      title: 'Fav Movie',
      posterPath: '',
      mediaType: MediaType.movie,
      status: WatchedStatus.watched,
      isFavorite: true,
    );

    testWidgets('favoritesOnly movies hides Progresso and Não assistido',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            watchedListRepositoryProvider
                .overrideWithValue(_InMemoryRepo([favMovie])),
          ],
          child: const MaterialApp(
            home: LibraryGridTemplate(
              mediaType: MediaType.movie,
              favoritesOnly: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ORDENAR'), findsOneWidget);
      await tester.tap(find.text('ORDENAR'));
      await tester.pumpAndSettle();

      expect(find.text('Ordenar por'), findsOneWidget);
      expect(find.text('Progresso'), findsNothing);
      expect(find.text('Não assistido'), findsNothing);
    });

    testWidgets('all movies still shows Progresso and Não assistido',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            watchedListRepositoryProvider
                .overrideWithValue(_InMemoryRepo([favMovie])),
          ],
          child: const MaterialApp(
            home: LibraryGridTemplate(
              mediaType: MediaType.movie,
              favoritesOnly: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('FILTROS'), findsOneWidget);
      await tester.tap(find.text('FILTROS'));
      await tester.pumpAndSettle();

      expect(find.text('Ordenar por'), findsOneWidget);
      expect(find.text('Progresso'), findsOneWidget);
      expect(find.text('Não assistido'), findsOneWidget);
    });
  });

  test('swSeriesProgressColor returns distinct colors for watching, continuing, and finished', () {
    const watching = WatchedItemModel(
      id: 'watched-1-tv',
      mediaId: 1,
      title: 'Watching Show',
      posterPath: '',
      mediaType: MediaType.tv,
      status: WatchedStatus.wantToWatch,
      showStatus: 'Returning Series',
      totalEpisodes: 10,
      watchedEpisodes: {'1:1': 1, '1:2': 1},
    );
    const continuing = WatchedItemModel(
      id: 'watched-2-tv',
      mediaId: 2,
      title: 'Continuing Show',
      posterPath: '',
      mediaType: MediaType.tv,
      status: WatchedStatus.watched,
      showStatus: 'Returning Series',
      totalEpisodes: 2,
      watchedEpisodes: {'1:1': 1, '1:2': 1},
    );
    const ended = WatchedItemModel(
      id: 'watched-3-tv',
      mediaId: 3,
      title: 'Ended Show',
      posterPath: '',
      mediaType: MediaType.tv,
      status: WatchedStatus.watched,
      showStatus: 'Ended',
      totalEpisodes: 2,
      watchedEpisodes: {'1:1': 1, '1:2': 1},
    );
    const canceled = WatchedItemModel(
      id: 'watched-4-tv',
      mediaId: 4,
      title: 'Canceled Show',
      posterPath: '',
      mediaType: MediaType.tv,
      status: WatchedStatus.watched,
      showStatus: 'Canceled',
      totalEpisodes: 2,
      watchedEpisodes: {'1:1': 1, '1:2': 1},
    );

    expect(swSeriesProgressColor(watching), SwBrandColors.primary);
    expect(swSeriesProgressColor(continuing), SwBrandColors.upToDateAmber);
    expect(swSeriesProgressColor(ended), SwBrandColors.watchedGreen);
    expect(swSeriesProgressColor(canceled), SwBrandColors.watchedGreen);
  });

  group('Unreleased episodes and countdown formatting', () {
    test('swFormatTimeUntilRelease formats days, months, years, and fallback', () {
      expect(swFormatTimeUntilRelease(null), 'EM BREVE');
      expect(swFormatTimeUntilRelease(0), 'HOJE');
      expect(swFormatTimeUntilRelease(1), '1 DIA');
      expect(swFormatTimeUntilRelease(14), '14 DIAS');
      expect(swFormatTimeUntilRelease(45), '1 MÊS');
      expect(swFormatTimeUntilRelease(75), '2 MESES');
      expect(swFormatTimeUntilRelease(400), '1 ANO');
      expect(swFormatTimeUntilRelease(800), '2 ANOS');
    });

    test('unreleased show with future releaseDate never returns a checkable T01E01', () {
      final now = DateTime(2026, 12, 25);
      final resEmpty = WatchedItemModel.resolveNextEpisodeForMedia(
        null,
        const [],
        showReleaseDate: '2027-01-08',
        showStatus: 'Planned',
        now: now,
      );
      expect(resEmpty.hasNextEpisode, isFalse);
      expect(resEmpty.hasUpcomingEpisode, isTrue);
      expect(resEmpty.nextAirDate, '2027-01-08');
      expect(resEmpty.nextAirDaysUntil, 14);

      const nextEp = EpisodeModel(
        id: 901,
        episodeNumber: 1,
        seasonNumber: 1,
        name: 'Pilot',
        airDate: '2027-01-04',
      );
      const seasons = [
        SeasonModel(id: 1, seasonNumber: 1, episodeCount: 8, name: 'S1'),
      ];
      final resWithNext = WatchedItemModel.resolveNextEpisodeForMedia(
        null,
        seasons,
        showStatus: 'In Production',
        lastEpisodeToAir: null,
        nextEpisodeToAir: nextEp,
        now: now,
      );
      expect(resWithNext.hasNextEpisode, isFalse);
      expect(resWithNext.hasUpcomingEpisode, isTrue);
      expect(resWithNext.upcomingSeason, 1);
      expect(resWithNext.upcomingEpisode, 1);
      expect(resWithNext.nextAirDaysUntil, 10);
    });

    test('ongoing show marks lastEpisodeToAir released and nextEpisodeToAir unreleased', () {
      final now = DateTime(2026, 12, 25);
      const lastEp = EpisodeModel(
        id: 502,
        episodeNumber: 2,
        seasonNumber: 1,
        name: 'Ep 2',
        airDate: '2026-12-20',
      );
      const nextEp = EpisodeModel(
        id: 503,
        episodeNumber: 3,
        seasonNumber: 1,
        name: 'Ep 3',
        airDate: '2027-01-04',
      );

      final ep2 = swEvaluateEpisodeRelease(
        seasonNumber: 1,
        episodeNumber: 2,
        showStatus: 'Returning Series',
        lastEpisodeToAir: lastEp,
        nextEpisodeToAir: nextEp,
        now: now,
      );
      final ep3 = swEvaluateEpisodeRelease(
        seasonNumber: 1,
        episodeNumber: 3,
        showStatus: 'Returning Series',
        lastEpisodeToAir: lastEp,
        nextEpisodeToAir: nextEp,
        now: now,
      );

      expect(ep2.isUnreleased, isFalse);
      expect(ep3.isUnreleased, isTrue);
      expect(ep3.daysUntil, 10);
      expect(ep3.airDate, '2027-01-04');
    });
  });

  testWidgets(
      'Recommendations hide already-added items and + box adds as wantToWatch',
      (tester) async {
    final prevKey = ApiConfig.runtimeTmdbApiKey;
    ApiConfig.runtimeTmdbApiKey = '';
    addTearDown(() => ApiConfig.runtimeTmdbApiKey = prevKey);

    const recWatched = MediaModel(
      id: 201,
      title: 'Already Watched Movie',
      overview: '',
      posterPath: '',
      releaseDate: '2024-01-01',
      mediaType: MediaType.movie,
      voteAverage: 7.5,
    );
    const recWant = MediaModel(
      id: 202,
      title: 'Already Queued Movie',
      overview: '',
      posterPath: '',
      releaseDate: '2024-02-01',
      mediaType: MediaType.movie,
      voteAverage: 7.2,
    );
    const recNew = MediaModel(
      id: 203,
      title: 'Brand New Recommendation',
      overview: '',
      posterPath: '',
      releaseDate: '2025-03-01',
      mediaType: MediaType.movie,
      voteAverage: 8.1,
    );
    const currentMovie = MediaModel(
      id: 200,
      title: 'Current Watched Movie',
      overview: 'Overview text',
      posterPath: '',
      releaseDate: '2023-05-01',
      mediaType: MediaType.movie,
      voteAverage: 8.0,
      recommendations: [recWatched, recWant, recNew],
    );

    final repo = _InMemoryRepo([
      const WatchedItemModel(
        id: 'watched-200-movie',
        mediaId: 200,
        title: 'Current Watched Movie',
        posterPath: '',
        mediaType: MediaType.movie,
        status: WatchedStatus.watched,
      ),
      const WatchedItemModel(
        id: 'watched-201-movie',
        mediaId: 201,
        title: 'Already Watched Movie',
        posterPath: '',
        mediaType: MediaType.movie,
        status: WatchedStatus.watched,
      ),
      const WatchedItemModel(
        id: 'watched-202-movie',
        mediaId: 202,
        title: 'Already Queued Movie',
        posterPath: '',
        mediaType: MediaType.movie,
        status: WatchedStatus.wantToWatch,
      ),
    ]);

    final container = ProviderContainer(
      overrides: [watchedListRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: MediaDetailTemplate(media: currentMovie),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('As pessoas também assistiram'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Already Watched Movie'), findsNothing);
    expect(find.text('Already Queued Movie'), findsNothing);
    expect(find.text('Brand New Recommendation'), findsOneWidget);

    final addButton = find.byIcon(Icons.add);
    expect(addButton, findsOneWidget);

    await tester.tap(addButton);
    await tester.pumpAndSettle();

    final added = container
        .read(watchedListControllerProvider.notifier)
        .findByMedia(203, MediaType.movie);
    expect(added, isNotNull);
    expect(added!.status, WatchedStatus.wantToWatch);
    expect(find.text('As pessoas também assistiram'), findsNothing);

    // Drena o timer de debounce (3s) do auto-sync antes de encerrar o teste.
    await tester.pump(const Duration(seconds: 4));
  });

  group('MediaDetailTemplate bottom watchlist bar', () {
    testWidgets('toggles add -> remove for movie and hides once watched',
        (tester) async {
      final prevKey = ApiConfig.runtimeTmdbApiKey;
      ApiConfig.runtimeTmdbApiKey = '';
      addTearDown(() => ApiConfig.runtimeTmdbApiKey = prevKey);

      const movie = MediaModel(
        id: 301,
        title: 'New Movie',
        overview: 'Sinopse teste',
        posterPath: '',
        releaseDate: '2025-05-01',
        mediaType: MediaType.movie,
        voteAverage: 7.8,
      );

      final container = ProviderContainer(
        overrides: [
          watchedListRepositoryProvider.overrideWithValue(_InMemoryRepo([])),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: MediaDetailTemplate(media: movie),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('ADICIONAR À LISTA PARA ASSISTIR'));
      await tester.pumpAndSettle();

      final added = container
          .read(watchedListControllerProvider.notifier)
          .findByMedia(301, MediaType.movie);
      expect(added, isNotNull);
      expect(added!.status, WatchedStatus.wantToWatch);
      expect(find.text('REMOVER DA LISTA'), findsOneWidget);

      await tester.tap(find.text('REMOVER DA LISTA'));
      await tester.pumpAndSettle();

      expect(
        container
            .read(watchedListControllerProvider.notifier)
            .findByMedia(301, MediaType.movie),
        isNull,
      );
      expect(find.text('ADICIONAR À LISTA PARA ASSISTIR'), findsOneWidget);

      // Re-adiciona e marca como assistido -> barra deve sumir.
      await tester.tap(find.text('ADICIONAR À LISTA PARA ASSISTIR'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('MARCAR ASSISTIDO'));
      await tester.pumpAndSettle();

      expect(find.text('ADICIONAR À LISTA PARA ASSISTIR'), findsNothing);
      expect(find.text('REMOVER DA LISTA'), findsNothing);

      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('toggles add -> remove for unstarted TV series',
        (tester) async {
      final prevKey = ApiConfig.runtimeTmdbApiKey;
      ApiConfig.runtimeTmdbApiKey = '';
      addTearDown(() => ApiConfig.runtimeTmdbApiKey = prevKey);

      const show = MediaModel(
        id: 302,
        title: 'New Series',
        overview: 'Sinopse série',
        posterPath: '',
        releaseDate: '2025-06-01',
        mediaType: MediaType.tv,
        voteAverage: 8.2,
      );

      final container = ProviderContainer(
        overrides: [
          watchedListRepositoryProvider.overrideWithValue(_InMemoryRepo([])),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: MediaDetailTemplate(media: show),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('ADICIONAR À LISTA PARA ASSISTIR'));
      await tester.pumpAndSettle();

      final added = container
          .read(watchedListControllerProvider.notifier)
          .findByMedia(302, MediaType.tv);
      expect(added, isNotNull);
      expect(added!.status, WatchedStatus.wantToWatch);
      expect(find.text('REMOVER DA LISTA'), findsOneWidget);

      await tester.tap(find.text('REMOVER DA LISTA'));
      await tester.pumpAndSettle();
      expect(find.text('ADICIONAR À LISTA PARA ASSISTIR'), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));
    });
  });

  testWidgets('Explorar check button toggles removal of queued item',
      (tester) async {
    const media = MediaModel(
      id: 501,
      title: 'Explore Movie',
      overview: 'Test',
      posterPath: '',
      releaseDate: '2025-01-01',
      mediaType: MediaType.movie,
      voteAverage: 7.0,
    );
    const queued = WatchedItemModel(
      id: 'watched-501-movie',
      mediaId: 501,
      title: 'Explore Movie',
      posterPath: '',
      mediaType: MediaType.movie,
      status: WatchedStatus.wantToWatch,
    );

    final container = ProviderContainer(
      overrides: [
        watchedListRepositoryProvider.overrideWithValue(_InMemoryRepo([queued])),
        trendingMediaProvider(null)
            .overrideWith((ref) async => const [media]),
        trendingMediaProvider(MediaType.movie)
            .overrideWith((ref) async => const [media]),
        trendingMediaProvider(MediaType.tv)
            .overrideWith((ref) async => const [media]),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SearchTemplate()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.check), findsOneWidget);
    await tester.tap(find.byIcon(Icons.check));
    await tester.pumpAndSettle();

    expect(
      container
          .read(watchedListControllerProvider.notifier)
          .findByMedia(501, MediaType.movie),
      isNull,
    );
    expect(find.byIcon(Icons.add), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
  });

  group('Favorite option hidden for unwatched movies', () {
    testWidgets('movie detail hides heart until marked watched', (tester) async {
      final prevKey = ApiConfig.runtimeTmdbApiKey;
      ApiConfig.runtimeTmdbApiKey = '';
      addTearDown(() => ApiConfig.runtimeTmdbApiKey = prevKey);

      const movie = MediaModel(
        id: 401,
        title: 'Unwatched Movie',
        overview: 'Sinopse',
        posterPath: '',
        releaseDate: '2025-01-01',
        mediaType: MediaType.movie,
        voteAverage: 7.4,
      );
      final repo = _InMemoryRepo([
        const WatchedItemModel(
          id: 'watched-401-movie',
          mediaId: 401,
          title: 'Unwatched Movie',
          posterPath: '',
          mediaType: MediaType.movie,
          status: WatchedStatus.wantToWatch,
        ),
      ]);
      final container = ProviderContainer(
        overrides: [watchedListRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: MediaDetailTemplate(media: movie),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('Favorito'), findsNothing);
      expect(find.byIcon(Icons.favorite_border), findsNothing);

      await tester.tap(find.text('MARCAR ASSISTIDO'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Favorito'), findsOneWidget);
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('showItemOptionsSheet hides favorite for unwatched movie and shows for watched',
        (tester) async {
      const unwatchedMovie = WatchedItemModel(
        id: 'watched-402-movie',
        mediaId: 402,
        title: 'Queued Movie',
        posterPath: '',
        mediaType: MediaType.movie,
        status: WatchedStatus.wantToWatch,
      );
      const watchedMovie = WatchedItemModel(
        id: 'watched-403-movie',
        mediaId: 403,
        title: 'Seen Movie',
        posterPath: '',
        mediaType: MediaType.movie,
        status: WatchedStatus.watched,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            watchedListRepositoryProvider
                .overrideWithValue(_InMemoryRepo([unwatchedMovie, watchedMovie])),
          ],
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => Column(
                  children: [
                    ElevatedButton(
                      onPressed: () =>
                          showItemOptionsSheet(context, ref, unwatchedMovie),
                      child: const Text('OPEN_UNWATCHED'),
                    ),
                    ElevatedButton(
                      onPressed: () =>
                          showItemOptionsSheet(context, ref, watchedMovie),
                      child: const Text('OPEN_WATCHED'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OPEN_UNWATCHED'));
      await tester.pumpAndSettle();
      expect(find.text('Adicionar aos favoritos'), findsNothing);
      Navigator.of(tester.element(find.text('Personalizar'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('OPEN_WATCHED'));
      await tester.pumpAndSettle();
      expect(find.text('Adicionar aos favoritos'), findsOneWidget);
    });
  });

  group('Upcoming movies countdown and pure sorted suggestions', () {
    test('swEvaluateMovieRelease detects future, released, and TBA planned movies', () {
      final now = DateTime(2026, 12, 25);

      final future = swEvaluateMovieRelease(releaseDate: '2027-01-08', now: now);
      expect(future.isUnreleased, isTrue);
      expect(future.daysUntil, 14);
      expect(future.airDate, '2027-01-08');

      final past = swEvaluateMovieRelease(releaseDate: '2026-12-01', now: now);
      expect(past.isUnreleased, isFalse);

      final today = swEvaluateMovieRelease(releaseDate: '2026-12-25', now: now);
      expect(today.isUnreleased, isFalse);

      final tba = swEvaluateMovieRelease(status: 'Planned', now: now);
      expect(tba.isUnreleased, isTrue);
      expect(tba.daysUntil, isNull);
    });

    test('swFilterAndSortUpcomingMovieSuggestions hides released/added and sorts closest first', () {
      final now = DateTime(2026, 12, 25);
      const candidates = [
        MediaModel(
          id: 1,
          title: 'Released Movie',
          overview: '',
          posterPath: '',
          releaseDate: '2026-11-01',
          mediaType: MediaType.movie,
          voteAverage: 7.0,
        ),
        MediaModel(
          id: 2,
          title: 'Far Future Movie',
          overview: '',
          posterPath: '',
          releaseDate: '2027-06-15',
          mediaType: MediaType.movie,
          voteAverage: 7.5,
        ),
        MediaModel(
          id: 3,
          title: 'Already Queued Future',
          overview: '',
          posterPath: '',
          releaseDate: '2027-01-05',
          mediaType: MediaType.movie,
          voteAverage: 8.0,
        ),
        MediaModel(
          id: 4,
          title: 'Closest Movie',
          overview: '',
          posterPath: '',
          releaseDate: '2027-01-10',
          mediaType: MediaType.movie,
          voteAverage: 7.8,
        ),
        MediaModel(
          id: 5,
          title: 'Mid Future Movie',
          overview: '',
          posterPath: '',
          releaseDate: '2027-03-01',
          mediaType: MediaType.movie,
          voteAverage: 7.2,
        ),
      ];
      const library = [
        WatchedItemModel(
          id: 'watched-3-movie',
          mediaId: 3,
          title: 'Already Queued Future',
          posterPath: '',
          mediaType: MediaType.movie,
          status: WatchedStatus.wantToWatch,
        ),
      ];

      final result = swFilterAndSortUpcomingMovieSuggestions(
        candidates,
        library,
        now: now,
      );
      expect(result.map((m) => m.id).toList(), [4, 5, 2]);
    });

    testWidgets('unreleased movie detail shows ESTREIA EM countdown instead of MARCAR ASSISTIDO',
        (tester) async {
      final prevKey = ApiConfig.runtimeTmdbApiKey;
      ApiConfig.runtimeTmdbApiKey = '';
      addTearDown(() => ApiConfig.runtimeTmdbApiKey = prevKey);

      final futureDate = DateTime.now().add(const Duration(days: 10));
      final iso =
          '${futureDate.year}-${futureDate.month.toString().padLeft(2, '0')}-${futureDate.day.toString().padLeft(2, '0')}';

      final movie = MediaModel(
        id: 601,
        title: 'Future Blockbuster',
        overview: 'Ainda nos cinemas em breve',
        posterPath: '',
        releaseDate: iso,
        mediaType: MediaType.movie,
        voteAverage: 0.0,
      );

      final container = ProviderContainer(
        overrides: [
          watchedListRepositoryProvider.overrideWithValue(_InMemoryRepo([])),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: MediaDetailTemplate(media: movie),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('MARCAR ASSISTIDO'), findsNothing);
      expect(find.textContaining('ESTREIA EM'), findsOneWidget);
    });
  });
}
