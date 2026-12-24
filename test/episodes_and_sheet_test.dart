import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safe_watch/features/profile/models/custom_list_model.dart';
import 'package:safe_watch/features/profile/models/user_profile_model.dart';
import 'package:safe_watch/features/search/models/media_model.dart';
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
}
