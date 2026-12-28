import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safe_watch/core/routes/app_route.dart';
import 'package:safe_watch/features/profile/models/custom_list_model.dart';
import 'package:safe_watch/features/profile/models/user_profile_model.dart';
import 'package:safe_watch/features/search/models/media_model.dart';
import 'package:safe_watch/features/watched_list/controllers/watched_list_controller.dart';
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';
import 'package:safe_watch/features/watched_list/repositories/watched_list_repository_interface.dart';
import 'package:safe_watch/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeWatchedListRepository implements WatchedListRepositoryInterface {
  final List<WatchedItemModel> _items = [
    WatchedItemModel(
      id: 'watched-1-tv',
      mediaId: 1,
      title: 'Silo',
      posterPath: '',
      mediaType: MediaType.tv,
      status: WatchedStatus.wantToWatch,
      totalSeasons: 3,
      totalEpisodes: 30,
      watchedAt: DateTime.now(),
      watchedEpisodes: const {'1:1': 1, '1:2': 1},
    ),
    const WatchedItemModel(
      id: 'watched-2-movie',
      mediaId: 2,
      title: 'Interstellar',
      posterPath: '',
      mediaType: MediaType.movie,
      status: WatchedStatus.watched,
      watchCount: 1,
    ),
  ];

  final List<CustomListModel> _lists = const [
    CustomListModel(id: 'l1', name: 'urgentes', itemIds: ['watched-1-tv']),
  ];

  UserProfileModel _profile = const UserProfileModel(displayName: 'João Pedro');

  @override
  Future<void> addWatchedItem(WatchedItemModel item) async => _items.add(item);

  @override
  Future<String> exportBackupJson() async => '{}';

  @override
  Future<List<CustomListModel>> getCustomLists() async => _lists;

  @override
  Future<List<WatchedItemModel>> getItemsByStatus(WatchedStatus status) async =>
      _items.where((i) => i.status == status).toList();

  @override
  Future<UserProfileModel> getUserProfile() async => _profile;

  @override
  Future<List<WatchedItemModel>> getWatchedItems() async => _items;

  @override
  Future<void> importBackupJson(String jsonString) async {}

  @override
  Future<void> importMergedBackupJson(String jsonString) async {}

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
  Future<void> saveUserProfile(UserProfileModel profile) async {
    _profile = profile;
  }

  @override
  Future<void> updateWatchedItem(WatchedItemModel item) async {}
}

void main() {
  testWidgets('SafeWatchApp renders 5 bottom nav tabs and navigates cleanly',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          watchedListRepositoryProvider
              .overrideWithValue(_FakeWatchedListRepository()),
        ],
        child: const SafeWatchApp(initialLocation: SwRoutes.series),
      ),
    );
    await tester.pumpAndSettle();

    // Bottom nav items
    expect(find.text('Séries'), findsOneWidget);
    expect(find.text('Filmes'), findsOneWidget);
    expect(find.text('Leitura'), findsOneWidget);
    expect(find.text('Explorar'), findsOneWidget);
    expect(find.text('Perfil'), findsOneWidget);

    // Tabs on Séries screen & seeded TV show
    expect(find.text('MINHA LISTA'), findsOneWidget);
    expect(find.text('EM BREVE'), findsOneWidget);
    expect(find.text('Silo'), findsOneWidget);

    // Toggle grid/list on Séries
    await tester.tap(find.bySemanticsLabel('Mostrar em lista'));
    await tester.pumpAndSettle();
    expect(find.text('T01 | E03'), findsOneWidget);

    // Navigate to Filmes
    await tester.tap(find.text('Filmes'));
    await tester.pumpAndSettle();
    expect(find.text('Interstellar'), findsOneWidget);

    // Navigate to Perfil
    await tester.tap(find.text('Perfil'));
    await tester.pumpAndSettle();
    expect(find.text('João Pedro'), findsOneWidget);
    expect(find.text('EDITAR'), findsOneWidget);
    expect(find.text('Estatísticas'), findsOneWidget);
    expect(find.text('Listas'), findsOneWidget);
    await tester.drag(find.text('Estatísticas'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('urgentes'), findsOneWidget);
  });

  testWidgets('Android back button returns to Séries from top-level tabs and pops sub-screens first',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          watchedListRepositoryProvider
              .overrideWithValue(_FakeWatchedListRepository()),
        ],
        child: const SafeWatchApp(initialLocation: SwRoutes.series),
      ),
    );
    await tester.pumpAndSettle();

    // Go to Filmes -> Back returns to Séries
    await tester.tap(find.text('Filmes'));
    await tester.pumpAndSettle();
    expect(find.text('Interstellar'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Silo'), findsOneWidget);

    // Go to Perfil -> open EDITAR sub-screen -> Back pops to Perfil -> Back returns to Séries
    await tester.tap(find.text('Perfil'));
    await tester.pumpAndSettle();
    expect(find.text('João Pedro'), findsOneWidget);

    await tester.tap(find.text('EDITAR'));
    await tester.pumpAndSettle();
    expect(find.text('Editar perfil'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('João Pedro'), findsOneWidget);
    expect(find.text('EDITAR'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Silo'), findsOneWidget);
  });

  testWidgets('Fresh install opens on LoginTemplate and Guest enters empty Séries',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      const ProviderScope(
        child: SafeWatchApp(initialLocation: SwRoutes.login),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ENTRAR COM GOOGLE'), findsOneWidget);
    expect(find.text('CONTINUAR SEM CONTA'), findsOneWidget);

    await tester.tap(find.text('CONTINUAR SEM CONTA'));
    await tester.pumpAndSettle();

    expect(find.text('MINHA LISTA'), findsOneWidget);
    expect(find.text('EXPLORAR'), findsOneWidget);
  });
}
