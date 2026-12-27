import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safe_watch/core/routes/app_route.dart';
import 'package:safe_watch/core/theme/theme.dart';
import 'package:safe_watch/features/profile/controllers/custom_lists_controller.dart';
import 'package:safe_watch/features/profile/models/custom_list_model.dart';
import 'package:safe_watch/features/watched_list/controllers/watched_list_controller.dart';
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';
import 'package:safe_watch/shared/widgets/sw_media_widgets.dart';

// ============================================================================
// Safe Watch — Minhas Listas (screenshot #32)
// ============================================================================

class ListsTemplate extends ConsumerStatefulWidget {
  const ListsTemplate({super.key});

  @override
  ConsumerState<ListsTemplate> createState() => _ListsTemplateState();
}

class _ListsTemplateState extends ConsumerState<ListsTemplate> {
  bool _sortAlpha = false;

  Future<void> _createList() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Criar nova lista'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Ex: Urgentes, Clássicos'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('CANCELAR'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('CRIAR'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name != null && name.isNotEmpty) {
      await ref.read(customListsControllerProvider.notifier).createList(name);
    }
  }

  Future<void> _showListMenu(CustomListModel list) async {
    await showModalBottomSheet<void>(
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
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Renomear'),
              onTap: () async {
                Navigator.pop(ctx);
                final ctrl = TextEditingController(text: list.name);
                final newName = await showDialog<String>(
                  context: context,
                  builder: (dCtx) => AlertDialog(
                    title: const Text('Renomear lista'),
                    content: TextField(controller: ctrl, autofocus: true),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dCtx),
                        child: const Text('CANCELAR'),
                      ),
                      ElevatedButton(
                        onPressed: () =>
                            Navigator.pop(dCtx, ctrl.text.trim()),
                        child: const Text('SALVAR'),
                      ),
                    ],
                  ),
                );
                ctrl.dispose();
                if (newName != null && newName.isNotEmpty) {
                  await ref
                      .read(customListsControllerProvider.notifier)
                      .renameList(list.id, newName);
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: SwSupportColors.error),
              title: const Text(
                'Excluir lista',
                style: TextStyle(color: SwSupportColors.error),
              ),
              onTap: () async {
                Navigator.pop(ctx);
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (dCtx) => AlertDialog(
                    title: Text('Excluir lista "${list.name}"?'),
                    content: const Text(
                      'A lista será removida, mas os filmes e séries continuarão na sua biblioteca.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dCtx, false),
                        child: const Text('CANCELAR'),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: SwSupportColors.error,
                          foregroundColor: SwNeutralColors.white,
                        ),
                        onPressed: () => Navigator.pop(dCtx, true),
                        child: const Text('EXCLUIR'),
                      ),
                    ],
                  ),
                );
                if (confirm == true) {
                  await ref
                      .read(customListsControllerProvider.notifier)
                      .deleteList(list.id);
                }
              },
            ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lists = [
      ...(ref.watch(customListsControllerProvider).valueOrNull ?? const []),
    ];
    final allItems =
        ref.watch(watchedListControllerProvider).valueOrNull ?? const [];
    final itemMap = {for (final i in allItems) i.id: i};

    if (_sortAlpha) {
      lists.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.chevron_left, size: 32),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Listas'),
        actions: [
          IconButton(
            tooltip: 'Ordenar',
            icon: const Icon(Icons.swap_vert),
            onPressed: () => setState(() => _sortAlpha = !_sortAlpha),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(SwSpacing.md),
        children: [
          Center(
            child: ElevatedButton(
              onPressed: _createList,
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 14,
                ),
              ),
              child: const Text(
                'CRIAR UMA NOVA LISTA',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
          const SizedBox(height: SwSpacing.lg),
          if (lists.isEmpty)
            const SwEmptyState(
              icon: Icons.playlist_play,
              message: 'Nenhuma lista personalizada criada ainda.',
            )
          else
            for (final list in lists) ...[
              _ListBannerCard(
                list: list,
                itemMap: itemMap,
                onTap: () => context.push('${SwRoutes.profileLists}/${list.id}'),
                onMoreTap: () => _showListMenu(list),
              ),
              const SizedBox(height: 12),
            ],
        ],
      ),
    );
  }
}

class _ListBannerCard extends StatelessWidget {
  const _ListBannerCard({
    required this.list,
    required this.itemMap,
    required this.onTap,
    required this.onMoreTap,
  });

  final CustomListModel list;
  final Map<String, WatchedItemModel> itemMap;
  final VoidCallback onTap;
  final VoidCallback onMoreTap;

  @override
  Widget build(BuildContext context) {
    final posters = <String>[];
    for (final id in list.itemIds) {
      final url = itemMap[id]?.effectivePosterUrl ?? '';
      if (url.isNotEmpty) posters.add(url);
      if (posters.length == 4) break;
    }
    if (posters.isEmpty) {
      posters.addAll(list.fallbackPosters.take(4));
    }

    return SizedBox(
      height: 150,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (posters.isEmpty)
                const ColoredBox(color: SwSurfaceColors.card)
              else
                Row(
                  children: [
                    for (final p in posters)
                      Expanded(child: SwPosterImage(url: p)),
                  ],
                ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x33000000), Color(0xCC000000)],
                  ),
                ),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: IconButton(
                  icon: const Icon(Icons.more_horiz, color: SwNeutralColors.white),
                  onPressed: onMoreTap,
                ),
              ),
              Positioned(
                left: SwSpacing.md,
                bottom: SwSpacing.sm,
                right: SwSpacing.md,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      list.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SwNeutralColors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        shadows: [Shadow(blurRadius: 6, color: Colors.black)],
                      ),
                    ),
                    Text(
                      '${list.itemIds.length} ${list.itemIds.length == 1 ? 'item' : 'itens'}',
                      style: const TextStyle(
                        color: SwNeutralColors.gray200,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
