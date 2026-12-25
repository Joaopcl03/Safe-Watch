import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safe_watch/core/theme/theme.dart';
import 'package:safe_watch/features/profile/controllers/custom_lists_controller.dart';
import 'package:safe_watch/features/profile/models/custom_list_model.dart';
import 'package:safe_watch/features/watched_list/controllers/watched_list_controller.dart';
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';
import 'package:safe_watch/shared/widgets/sw_media_widgets.dart';

/// Tela de detalhes de uma lista personalizada (ex: "urgentes").
class ListDetailTemplate extends ConsumerWidget {
  const ListDetailTemplate({required this.listId, super.key});

  final String listId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists =
        ref.watch(customListsControllerProvider).valueOrNull ?? const [];
    final allItems =
        ref.watch(watchedListControllerProvider).valueOrNull ?? const [];
    final list = lists.cast<CustomListModel?>().firstWhere(
          (l) => l?.id == listId,
          orElse: () => null,
        );

    if (list == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Lista')),
        body: const SwEmptyState(
          icon: Icons.playlist_remove,
          message: 'Lista não encontrada.',
        ),
      );
    }

    final itemMap = {for (final i in allItems) i.id: i};
    final items = list.itemIds
        .map((id) => itemMap[id])
        .whereType<WatchedItemModel>()
        .toList();

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.chevron_left, size: 32),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(list.name),
      ),
      body: items.isEmpty
          ? const SwEmptyState(
              icon: Icons.movie_filter_outlined,
              message:
                  'Esta lista está vazia.\nPressione e segure qualquer pôster para adicionar aqui.',
            )
          : GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 6,
                crossAxisSpacing: 5,
                childAspectRatio: 0.65,
              ),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                final movieRel = !item.isTvShow &&
                        item.status != WatchedStatus.watched
                    ? swEvaluateMovieRelease(
                        releaseDate: item.releaseDate,
                        status: item.showStatus,
                      )
                    : null;
                return SwPosterTile(
                  imageUrl: item.effectivePosterUrl,
                  semanticLabel: item.title,
                  progress: item.isTvShow && item.hasStarted
                      ? item.progressFraction
                      : null,
                  progressColor: item.isTvShow && item.hasStarted
                      ? swSeriesProgressColor(item)
                      : null,
                  overlay: movieRel?.isUnreleased == true
                      ? SwPosterCountdownOverlay(
                          daysUntil: movieRel!.daysUntil,
                          airDate: movieRel.airDate,
                        )
                      : null,
                  onTap: () => openMediaDetail(context, item.toMedia()),
                  onLongPress: () {
                    showModalBottomSheet<void>(
                      context: context,
                      useRootNavigator: true,
                      isScrollControlled: true,
                      backgroundColor: SwSurfaceColors.cardElevated,
                      builder: (ctx) => SafeArea(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                            ListTile(
                              leading: const Icon(Icons.info_outline),
                              title: const Text('Ver detalhes'),
                              onTap: () {
                                Navigator.pop(ctx);
                                openMediaDetail(context, item.toMedia());
                              },
                            ),
                            ListTile(
                              leading: const Icon(
                                Icons.remove_circle_outline,
                                color: SwSupportColors.error,
                              ),
                              title: const Text('Remover desta lista'),
                              onTap: () {
                                Navigator.pop(ctx);
                                ref
                                    .read(customListsControllerProvider.notifier)
                                    .toggleItemInList(list.id, item.id);
                              },
                            ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
    );
  }
}
