import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safe_watch/core/theme/theme.dart';
import 'package:safe_watch/features/search/models/media_model.dart';
import 'package:safe_watch/features/watched_list/controllers/watched_list_controller.dart';
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';
import 'package:safe_watch/shared/widgets/sw_media_widgets.dart';

// ============================================================================
// Safe Watch — Grade Filtrável da Biblioteca (screenshots #33–#38)
// ============================================================================

enum _SortOption {
  lastWatched('Últimos assistidos'),
  lastAdded('Últimos adicionados'),
  alphabetical('Alfabética');

  const _SortOption(this.label);
  final String label;
}

enum _ProgressFilter {
  all('Tudo'),
  watching('Assistindo'),
  notStarted('Não comecei'),
  upToDate('Em dia'),
  watched('Assistido'),
  unwatched('Não assistido'),
  archived('Interrompidas');

  const _ProgressFilter(this.label);
  final String label;
}

class LibraryGridTemplate extends ConsumerStatefulWidget {
  const LibraryGridTemplate({
    required this.mediaType,
    this.favoritesOnly = false,
    super.key,
  });

  final MediaType mediaType;
  final bool favoritesOnly;

  @override
  ConsumerState<LibraryGridTemplate> createState() =>
      _LibraryGridTemplateState();
}

class _LibraryGridTemplateState extends ConsumerState<LibraryGridTemplate> {
  _SortOption _sort = _SortOption.lastWatched;
  Set<_ProgressFilter> _selectedFilters = {};

  bool get _isTv => widget.mediaType == MediaType.tv;
  bool get _showProgressFilter => _isTv || !widget.favoritesOnly;

  bool _matchesFilter(WatchedItemModel i, _ProgressFilter f) => switch (f) {
        _ProgressFilter.all => true,
        _ProgressFilter.watching =>
          i.hasStarted && !i.isCompleted && !i.isArchived,
        _ProgressFilter.notStarted => !i.hasStarted && !i.isArchived,
        _ProgressFilter.upToDate => i.isCompleted && i.isInProduction,
        _ProgressFilter.watched =>
          _isTv ? i.isCompleted : i.status == WatchedStatus.watched,
        _ProgressFilter.unwatched => i.status != WatchedStatus.watched,
        _ProgressFilter.archived => i.isArchived,
      };

  List<WatchedItemModel> _apply(List<WatchedItemModel> all) {
    var list = all.where((i) {
      if (i.mediaType != widget.mediaType) return false;
      if (widget.favoritesOnly && !i.isFavorite) return false;
      return true;
    }).toList();

    if (_showProgressFilter && _selectedFilters.isNotEmpty) {
      list = list
          .where((i) => _selectedFilters.any((f) => _matchesFilter(i, f)))
          .toList();
    }

    switch (_sort) {
      case _SortOption.lastWatched:
        list.sort((a, b) {
          final ad = a.watchedAt ?? a.addedAt ?? DateTime(1970);
          final bd = b.watchedAt ?? b.addedAt ?? DateTime(1970);
          return bd.compareTo(ad);
        });
      case _SortOption.lastAdded:
        list.sort((a, b) {
          final ad = a.addedAt ?? a.watchedAt ?? DateTime(1970);
          final bd = b.addedAt ?? b.watchedAt ?? DateTime(1970);
          return bd.compareTo(ad);
        });
      case _SortOption.alphabetical:
        list.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
    }

    return list;
  }

  Future<void> _openFilterSheet() async {
    var tempSort = _sort;
    var tempFilters = Set<_ProgressFilter>.from(_selectedFilters);

    final options = _isTv
        ? const [
            _ProgressFilter.all,
            _ProgressFilter.watching,
            _ProgressFilter.notStarted,
            _ProgressFilter.upToDate,
            _ProgressFilter.watched,
            _ProgressFilter.archived,
          ]
        : const [
            _ProgressFilter.all,
            _ProgressFilter.watched,
            _ProgressFilter.unwatched,
          ];

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: SwSurfaceColors.cardElevated,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                const Text(
                  'Ordenar por',
                  style: TextStyle(
                    color: SwNeutralColors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final opt in _SortOption.values) ...[
                        ChoiceChip(
                          label: Text(opt.label),
                          selected: tempSort == opt,
                          selectedColor: SwBrandColors.primary,
                          backgroundColor: SwNeutralColors.gray300,
                          labelStyle: TextStyle(
                            color: SwNeutralColors.black,
                            fontWeight: FontWeight.w700,
                          ),
                          shape: const StadiumBorder(),
                          onSelected: (_) =>
                              setModalState(() => tempSort = opt),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                if (_showProgressFilter) ...[
                  const SizedBox(height: 20),
                  const Text(
                    'Progresso',
                    style: TextStyle(
                      color: SwNeutralColors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final f in options)
                    Builder(
                      builder: (_) {
                        final isAll = f == _ProgressFilter.all;
                        final isSelected = isAll
                            ? tempFilters.isEmpty
                            : tempFilters.contains(f);
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: Text(
                            f.label,
                            style: const TextStyle(
                              color: SwNeutralColors.white,
                              fontSize: 16,
                            ),
                          ),
                          trailing: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              shape: isAll
                                  ? BoxShape.circle
                                  : BoxShape.rectangle,
                              borderRadius: isAll
                                  ? null
                                  : BorderRadius.circular(6),
                              color: isSelected
                                  ? SwBrandColors.primary
                                  : Colors.transparent,
                              border: Border.all(
                                color: isSelected
                                    ? SwBrandColors.primary
                                    : SwNeutralColors.gray500,
                                width: 1.5,
                              ),
                            ),
                            child: isSelected
                                ? const Icon(
                                    Icons.check,
                                    size: 16,
                                    color: SwNeutralColors.black,
                                  )
                                : null,
                          ),
                          onTap: () => setModalState(() {
                            if (isAll) {
                              tempFilters.clear();
                            } else if (tempFilters.contains(f)) {
                              tempFilters.remove(f);
                            } else {
                              tempFilters.add(f);
                            }
                          }),
                        );
                      },
                    ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          setState(() {
                            _sort = _SortOption.lastWatched;
                            _selectedFilters = {};
                          });
                          Navigator.pop(ctx);
                        },
                        child: const Text('REDEFINIR'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () {
                          setState(() {
                            _sort = tempSort;
                            _selectedFilters = tempFilters;
                          });
                          Navigator.pop(ctx);
                        },
                        child: const Text('APLICAR'),
                      ),
                    ),
                  ],
                ),
              ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all =
        ref.watch(watchedListControllerProvider).valueOrNull ?? const [];
    final items = _apply(all);
    final title = widget.favoritesOnly
        ? (_isTv ? 'Séries favoritas' : 'Filmes favoritos')
        : (_isTv ? 'Séries' : 'Filmes');

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.chevron_left, size: 32),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(title),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: SwBrandColors.primary,
        foregroundColor: SwNeutralColors.black,
        shape: const StadiumBorder(),
        onPressed: _openFilterSheet,
        icon: Icon(_showProgressFilter ? Icons.tune : Icons.sort_rounded),
        label: Text(
          _showProgressFilter
              ? (_selectedFilters.isEmpty
                  ? 'FILTROS'
                  : 'FILTROS (${_selectedFilters.length})')
              : 'ORDENAR',
          style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.6),
        ),
      ),
      body: items.isEmpty
          ? const SwEmptyState(
              icon: Icons.filter_alt_off_outlined,
              message: 'Nenhum item encontrado com esses filtros.',
            )
          : CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Center(
                      child: SwSectionPill(
                        label: _showProgressFilter
                            ? (_selectedFilters.isEmpty
                                ? 'Tudo (${items.length})'
                                : '${_selectedFilters.map((f) => f.label).join(' + ')} (${items.length})')
                            : 'Favoritos (${items.length})',
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 92),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 6,
                      crossAxisSpacing: 5,
                      childAspectRatio: 0.64,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      childCount: items.length,
                      (context, index) {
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
                          progress: _isTv && item.hasStarted
                              ? item.progressFraction
                              : null,
                          progressColor: _isTv && item.hasStarted
                              ? swSeriesProgressColor(item)
                              : null,
                          overlay: movieRel?.isUnreleased == true
                              ? SwPosterCountdownOverlay(
                                  daysUntil: movieRel!.daysUntil,
                                  airDate: movieRel.airDate,
                                )
                              : null,
                          onTap: () => openMediaDetail(context, item.toMedia()),
                          onLongPress: () =>
                              showItemOptionsSheet(context, ref, item),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
