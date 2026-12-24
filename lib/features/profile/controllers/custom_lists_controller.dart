import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safe_watch/features/profile/controllers/google_drive_sync_controller.dart';
import 'package:safe_watch/features/profile/models/custom_list_model.dart';
import 'package:safe_watch/features/watched_list/controllers/watched_list_controller.dart';
import 'package:safe_watch/features/watched_list/repositories/watched_list_repository_interface.dart';

final customListsControllerProvider =
    AsyncNotifierProvider<CustomListsController, List<CustomListModel>>(
  CustomListsController.new,
);

/// Gerencia listas personalizadas (criar, renomear, excluir e adicionar/remover itens).
class CustomListsController extends AsyncNotifier<List<CustomListModel>> {
  late WatchedListRepositoryInterface _repo;

  @override
  Future<List<CustomListModel>> build() async {
    _repo = ref.watch(watchedListRepositoryProvider);
    return _repo.getCustomLists();
  }

  Future<void> _save(List<CustomListModel> lists) async {
    await _repo.saveCustomLists(lists);
    state = AsyncData(List.unmodifiable(lists));
    ref.read(googleDriveSyncControllerProvider.notifier).scheduleAutoSync();
  }

  Future<CustomListModel> createList(String name) async {
    final trimmed = name.trim();
    final current = List<CustomListModel>.from(state.valueOrNull ?? const []);
    final newList = CustomListModel(
      id: 'list-${DateTime.now().millisecondsSinceEpoch}',
      name: trimmed,
      createdAt: DateTime.now(),
    );
    current.add(newList);
    await _save(current);
    return newList;
  }

  Future<void> renameList(String listId, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    final current = List<CustomListModel>.from(state.valueOrNull ?? const []);
    final idx = current.indexWhere((l) => l.id == listId);
    if (idx == -1) return;
    current[idx] = current[idx].copyWith(name: trimmed);
    await _save(current);
  }

  Future<void> deleteList(String listId) async {
    final current = List<CustomListModel>.from(state.valueOrNull ?? const [])
      ..removeWhere((l) => l.id == listId);
    await _save(current);
  }

  Future<void> toggleItemInList(String listId, String itemId) async {
    final current = List<CustomListModel>.from(state.valueOrNull ?? const []);
    final idx = current.indexWhere((l) => l.id == listId);
    if (idx == -1) return;
    final list = current[idx];
    final ids = List<String>.from(list.itemIds);
    if (ids.contains(itemId)) {
      ids.remove(itemId);
    } else {
      ids.add(itemId);
    }
    current[idx] = list.copyWith(itemIds: ids);
    await _save(current);
  }

  Future<void> reload() async {
    state = AsyncData(await _repo.getCustomLists());
  }
}
