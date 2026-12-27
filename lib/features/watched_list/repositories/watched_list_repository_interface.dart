import 'package:safe_watch/features/profile/models/custom_list_model.dart';
import 'package:safe_watch/features/profile/models/user_profile_model.dart';
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';

// ============================================================================
// Safe Watch — Watched List Repository Interface
// ============================================================================
// Contrato abstrato para persistência local da biblioteca, listas
// personalizadas e perfil do usuário.
// ============================================================================

abstract interface class WatchedListRepositoryInterface {
  /// Retorna todos os itens da biblioteca.
  Future<List<WatchedItemModel>> getWatchedItems();

  /// Retorna itens filtrados por status.
  Future<List<WatchedItemModel>> getItemsByStatus(WatchedStatus status);

  /// Adiciona ou atualiza um item na biblioteca.
  Future<void> addWatchedItem(WatchedItemModel item);

  /// Remove um item da biblioteca pelo ID.
  Future<void> removeWatchedItem(String id);

  /// Atualiza um item existente.
  Future<void> updateWatchedItem(WatchedItemModel item);

  /// Salva a lista completa de itens (útil após enriquecimento em lote).
  Future<void> saveAllItems(List<WatchedItemModel> items);

  /// Verifica se uma mídia já está na biblioteca.
  Future<bool> isMediaInList(int mediaId);

  /// Carrega as listas personalizadas do usuário.
  Future<List<CustomListModel>> getCustomLists();

  /// Salva as listas personalizadas do usuário.
  Future<void> saveCustomLists(List<CustomListModel> lists);

  /// Carrega o perfil do usuário.
  Future<UserProfileModel> getUserProfile();

  /// Salva o perfil do usuário.
  Future<void> saveUserProfile(UserProfileModel profile);

  /// Limpa todos os dados locais do aparelho (biblioteca, listas, perfil e timestamps de sync).
  Future<void> clearAllLocalData();

  /// Exporta biblioteca, listas, perfil, leitura e preferências como JSON.
  Future<String> exportBackupJson();

  /// Importa backup JSON e substitui os dados locais (valida antes de gravar).
  Future<void> importBackupJson(String jsonString);

  /// Mescla o backup JSON informado com os dados locais sem perder progresso.
  Future<void> importMergedBackupJson(String jsonString);
}
