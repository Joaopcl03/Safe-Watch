import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safe_watch/features/profile/controllers/google_drive_sync_controller.dart';
import 'package:safe_watch/features/profile/models/user_profile_model.dart';
import 'package:safe_watch/features/watched_list/controllers/watched_list_controller.dart';
import 'package:safe_watch/features/watched_list/repositories/watched_list_repository_interface.dart';

final userProfileControllerProvider =
    AsyncNotifierProvider<UserProfileController, UserProfileModel>(
  UserProfileController.new,
);

/// Gerencia o perfil local do usuário (nome, ano de nascimento, gênero, país, imagens).
class UserProfileController extends AsyncNotifier<UserProfileModel> {
  late WatchedListRepositoryInterface _repo;

  @override
  Future<UserProfileModel> build() async {
    _repo = ref.watch(watchedListRepositoryProvider);
    return _repo.getUserProfile();
  }

  Future<void> updateProfile(UserProfileModel updated) async {
    await _repo.saveUserProfile(updated);
    state = AsyncData(updated);
    ref.read(googleDriveSyncControllerProvider.notifier).scheduleAutoSync();
  }

  Future<void> reload() async {
    state = AsyncData(await _repo.getUserProfile());
  }
}
