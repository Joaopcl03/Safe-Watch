import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safe_watch/core/routes/app_route.dart';
import 'package:safe_watch/core/theme/theme.dart';
import 'package:safe_watch/features/reading/controllers/manga_discover_controller.dart';
import 'package:safe_watch/features/reading/controllers/reading_library_controller.dart';
import 'package:safe_watch/features/reading/models/manga_model.dart';
import 'package:safe_watch/features/reading/models/reading_item_model.dart';
import 'package:safe_watch/shared/widgets/sw_brand_widgets.dart';
import 'package:safe_watch/shared/widgets/sw_media_widgets.dart';

// ============================================================================
// Safe Watch — Tela de Leitura (Biblioteca + Descobrir Mangás & Manhwas)
// ============================================================================

void openMangaDetail(BuildContext context, MangaModel manga) {
  context.push(SwRoutes.mangaDetail, extra: manga);
}

/// Remove obras que já estão na biblioteca do usuário (por `(sourceId, id)`
/// ou título equivalente entre fontes).
List<MangaModel> swFilterOutAddedManga(
  List<MangaModel> candidates,
  List<ReadingItemModel> library,
) {
  if (library.isEmpty) return candidates;
  return candidates
      .where(
        (manga) => !library.any(
          (i) =>
              (i.sourceId == manga.sourceId && i.mangaId == manga.id) ||
              areSameMangaTitle(i.title, manga.title),
        ),
      )
      .toList();
}

class ReadingTemplate extends StatelessWidget {
  const ReadingTemplate({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              const SizedBox(
                height: 36,
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SwBrandIcon(size: 22),
                      SizedBox(width: 8),
                      SwBrandWordmark(height: 18),
                    ],
                  ),
                ),
              ),
              const TabBar(
                indicatorWeight: 3,
                tabs: [
                  Tab(text: 'MINHA BIBLIOTECA'),
                  Tab(text: 'DESCOBRIR'),
                ],
              ),
              const Expanded(
                child: TabBarView(
                  children: [
                    _ReadingLibraryTab(),
                    _MangaDiscoverTab(),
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

// ============================================================================
// Aba 1: Minha Biblioteca (grade 3 colunas estilo Manga Bird + paleta Safe Watch)
// ============================================================================

enum _LibrarySort { lastRead, alphabetical, updated }

class _ReadingLibraryTab extends ConsumerStatefulWidget {
  const _ReadingLibraryTab();

  @override
  ConsumerState<_ReadingLibraryTab> createState() => _ReadingLibraryTabState();
}

class _ReadingLibraryTabState extends ConsumerState<_ReadingLibraryTab>
    with AutomaticKeepAliveClientMixin {
  String _filterQuery = '';
  MangaLibraryStatus? _statusFilter;
  _LibrarySort _sort = _LibrarySort.lastRead;

  @override
  bool get wantKeepAlive => true;

  Color _barColor(ReadingItemModel item) {
    if (item.hasNewChapters) return SwBrandColors.primary;
    if (item.libraryStatus == MangaLibraryStatus.completed ||
        item.isPublicationCompleted) {
      return SwBrandColors.watchedGreen;
    }
    if (item.readChapterKeys.isNotEmpty) return SwBrandColors.upToDateAmber;
    return SwBrandColors.primary;
  }

  List<ReadingItemModel> _filtered(List<ReadingItemModel> all) {
    final q = _filterQuery.trim().toLowerCase();
    final out = all.where((item) {
      if (_statusFilter != null && item.libraryStatus != _statusFilter) {
        return false;
      }
      if (q.isNotEmpty && !item.title.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();

    switch (_sort) {
      case _LibrarySort.lastRead:
        out.sort((a, b) {
          final ad = a.lastReadAt ?? a.addedAt ?? DateTime(1970);
          final bd = b.lastReadAt ?? b.addedAt ?? DateTime(1970);
          return bd.compareTo(ad);
        });
      case _LibrarySort.alphabetical:
        out.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      case _LibrarySort.updated:
        out.sort((a, b) {
          if (a.hasNewChapters != b.hasNewChapters) {
            return a.hasNewChapters ? -1 : 1;
          }
          final ad = a.lastReadAt ?? a.addedAt ?? DateTime(1970);
          final bd = b.lastReadAt ?? b.addedAt ?? DateTime(1970);
          return bd.compareTo(ad);
        });
    }
    return out;
  }

  void _showItemSheet(ReadingItemModel item) {
    final notifier = ref.read(readingLibraryControllerProvider.notifier);
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: SwSurfaceColors.cardElevated,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
                child: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: SwNeutralColors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.menu_book_outlined),
                title: const Text('Abrir detalhes'),
                onTap: () {
                  Navigator.pop(ctx);
                  openMangaDetail(context, item.toManga());
                },
              ),
              ListTile(
                leading: Icon(
                  item.isFavorite ? Icons.star_rounded : Icons.star_border_rounded,
                  color: SwBrandColors.upToDateAmber,
                ),
                title: Text(
                  item.isFavorite
                      ? 'Remover dos favoritos'
                      : 'Marcar como favorito',
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  notifier.toggleFavorite(item.toManga());
                },
              ),
              for (final s in const [
                MangaLibraryStatus.reading,
                MangaLibraryStatus.planToRead,
                MangaLibraryStatus.completed,
                MangaLibraryStatus.onHold,
                MangaLibraryStatus.dropped,
              ])
                ListTile(
                  dense: true,
                  leading: Icon(
                    item.libraryStatus == s
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    size: 20,
                    color: item.libraryStatus == s
                        ? SwBrandColors.primary
                        : SwNeutralColors.gray500,
                  ),
                  title: Text('Mover para: ${s.label}'),
                  onTap: () {
                    Navigator.pop(ctx);
                    notifier.setLibraryStatus(item.id, s);
                  },
                ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: SwSupportColors.error,
                ),
                title: const Text(
                  'Remover da biblioteca',
                  style: TextStyle(color: SwSupportColors.error),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  notifier.removeItem(item.id);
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
    super.build(context);
    final state = ref.watch(readingLibraryControllerProvider);

    return state.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => SwErrorState(
        error: err,
        onRetry: () => ref.invalidate(readingLibraryControllerProvider),
      ),
      data: (all) {
        if (all.isEmpty) {
          return SwEmptyState(
            icon: Icons.menu_book_outlined,
            message:
                'Sua biblioteca de mangás e manhwas está vazia.\nExplore o catálogo gratuito do MangaDex na aba DESCOBRIR!',
            actionLabel: 'DESCOBRIR',
            onAction: () => DefaultTabController.of(context).animateTo(1),
          );
        }

        final items = _filtered(all);

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 38,
                      child: TextField(
                        onChanged: (v) => setState(() => _filterQuery = v),
                        style: const TextStyle(fontSize: 13),
                        decoration: InputDecoration(
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          hintText: 'Filtrar biblioteca...',
                          prefixIcon: const Icon(Icons.search, size: 18),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  PopupMenuButton<_LibrarySort>(
                    tooltip: 'Ordenar',
                    icon: const Icon(
                      Icons.sort_by_alpha_rounded,
                      color: SwBrandColors.primary,
                    ),
                    color: SwSurfaceColors.card,
                    onSelected: (v) => setState(() => _sort = v),
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: _LibrarySort.lastRead,
                        child: Text('Últimos lidos'),
                      ),
                      const PopupMenuItem(
                        value: _LibrarySort.updated,
                        child: Text('Com capítulos novos'),
                      ),
                      const PopupMenuItem(
                        value: _LibrarySort.alphabetical,
                        child: Text('Alfabética (A–Z)'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  _StatusChip(
                    label: 'Todos (${all.length})',
                    selected: _statusFilter == null,
                    onTap: () => setState(() => _statusFilter = null),
                  ),
                  for (final s in MangaLibraryStatus.values)
                    _StatusChip(
                      label: s.label,
                      selected: _statusFilter == s,
                      onTap: () => setState(() => _statusFilter = s),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: items.isEmpty
                  ? const SwEmptyState(
                      icon: Icons.filter_alt_off_outlined,
                      message: 'Nenhuma obra encontrada com esse filtro.',
                    )
                  : Builder(
                      builder: (context) {
                        final ptBrItems = items
                            .where((i) => i.isPtBrAvailable)
                            .toList();
                        final otherLangItems = items
                            .where((i) => !i.isPtBrAvailable)
                            .toList();

                        Widget sectionHeader(String label, Color color) =>
                            SliverToBoxAdapter(
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 10, 12, 6),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 4,
                                      height: 14,
                                      decoration: BoxDecoration(
                                        color: color,
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      label,
                                      style: TextStyle(
                                        color: color,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.6,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );

                        Widget sectionGrid(List<ReadingItemModel> group) =>
                            SliverPadding(
                              padding:
                                  const EdgeInsets.fromLTRB(10, 0, 10, 10),
                              sliver: SliverGrid(
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  mainAxisSpacing: 8,
                                  crossAxisSpacing: 6,
                                  childAspectRatio: 0.56,
                                ),
                                delegate: SliverChildBuilderDelegate(
                                  childCount: group.length,
                                  (context, index) {
                                    final item = group[index];
                                    return _ReadingLibraryCard(
                                      item: item,
                                      barColor: _barColor(item),
                                      onTap: () => openMangaDetail(
                                        context,
                                        item.toManga(),
                                      ),
                                      onLongPress: () => _showItemSheet(item),
                                    );
                                  },
                                ),
                              ),
                            );

                        return CustomScrollView(
                          slivers: [
                            if (ptBrItems.isNotEmpty) ...[
                              sectionHeader(
                                'EM PORTUGUÊS (PT-BR) (${ptBrItems.length})',
                                SwBrandColors.primary,
                              ),
                              sectionGrid(ptBrItems),
                            ],
                            if (otherLangItems.isNotEmpty) ...[
                              sectionHeader(
                                'OUTROS IDIOMAS (${otherLangItems.length})',
                                SwNeutralColors.gray300,
                              ),
                              sectionGrid(otherLangItems),
                            ],
                            const SliverToBoxAdapter(
                              child: SizedBox(height: 24),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        visualDensity: VisualDensity.compact,
        selectedColor: SwBrandColors.primary,
        backgroundColor: SwSurfaceColors.card,
        labelStyle: TextStyle(
          color: selected ? const Color(0xFF05131E) : SwNeutralColors.gray200,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
        shape: const StadiumBorder(),
        onSelected: (_) => onTap(),
      ),
    );
  }
}

/// Card inspirado nos prints do Drive (`manhwas-1-001`):
/// capa vertical + título na base + barra colorida com número do capítulo +
/// rodapé discreto com fonte (`MangaDex`) + badge `NEW`.
class _ReadingLibraryCard extends StatelessWidget {
  const _ReadingLibraryCard({
    required this.item,
    required this.barColor,
    required this.onTap,
    required this.onLongPress,
  });

  final ReadingItemModel item;
  final Color barColor;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SwSurfaceColors.cardElevated,
      borderRadius: BorderRadius.circular(5),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  SwPosterImage(
                    url: item.coverUrl,
                    fallbackIcon: Icons.menu_book_outlined,
                    fallbackTitle: item.title,
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.center,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Color(0xE0070D14)],
                      ),
                    ),
                  ),
                  if (item.hasNewChapters)
                    Positioned(
                      top: 5,
                      right: 5,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: SwBrandColors.primary,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'NEW',
                          style: TextStyle(
                            color: Color(0xFF05131E),
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 5,
                    right: 5,
                    bottom: 4,
                    child: Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: SwNeutralColors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                        shadows: [Shadow(blurRadius: 4, color: Colors.black)],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              height: 19,
              color: barColor,
              alignment: Alignment.center,
              child: Text(
                item.badgeChapterLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF05131E),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Container(
              height: 16,
              color: SwSurfaceColors.surface,
              alignment: Alignment.center,
              child: Text(
                '${item.isPtBrAvailable ? 'PT-BR' : 'EN/OUTRO'} • ${item.sourceDisplayName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: SwNeutralColors.gray400,
                  fontSize: 9,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// Aba 2: Descobrir & Buscar (MangaDex)
// ============================================================================

class _MangaDiscoverTab extends ConsumerStatefulWidget {
  const _MangaDiscoverTab();

  @override
  ConsumerState<_MangaDiscoverTab> createState() => _MangaDiscoverTabState();
}

class _MangaDiscoverTabState extends ConsumerState<_MangaDiscoverTab>
    with AutomaticKeepAliveClientMixin {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  String? _origLangFilter; // null = todos, 'ko' = manhwa, 'ja' = mangá

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 420), () {
      ref.read(mangaSearchControllerProvider.notifier).search(
            value,
            originalLanguageFilter: _origLangFilter,
          );
    });
    setState(() {});
  }

  void _setFilter(String? lang) {
    setState(() => _origLangFilter = lang);
    if (_searchCtrl.text.trim().isNotEmpty) {
      ref.read(mangaSearchControllerProvider.notifier).search(
            _searchCtrl.text,
            originalLanguageFilter: lang,
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isSearching = _searchCtrl.text.trim().isNotEmpty;
    final activeSourceId = ref.watch(activeDiscoverSourceIdProvider);
    final sourceLabel = switch (activeSourceId) {
      'mangalivre' => 'MangaLivre (PT-BR)',
      'weebcentral' => 'WeebCentral (EN)',
      _ => 'MangaDex',
    };

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: TextField(
            controller: _searchCtrl,
            onChanged: _onQueryChanged,
            textInputAction: TextInputAction.search,
            onSubmitted: (v) => ref
                .read(mangaSearchControllerProvider.notifier)
                .search(v, originalLanguageFilter: _origLangFilter),
            decoration: InputDecoration(
              hintText: 'Buscar em $sourceLabel...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: isSearching
                  ? IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _searchCtrl.clear();
                        ref.read(mangaSearchControllerProvider.notifier).clear();
                        setState(() {});
                      },
                    )
                  : null,
            ),
          ),
        ),
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final src in const [
                ('mangadex', 'MangaDex'),
                ('mangalivre', 'MangaLivre (PT-BR)'),
                ('weebcentral', 'WeebCentral (EN)'),
              ])
                _StatusChip(
                  label: src.$2,
                  selected: activeSourceId == src.$1,
                  onTap: () {
                    if (activeSourceId == src.$1) return;
                    ref.read(activeDiscoverSourceIdProvider.notifier).state =
                        src.$1;
                    if (_searchCtrl.text.trim().isNotEmpty) {
                      ref.read(mangaSearchControllerProvider.notifier).search(
                            _searchCtrl.text,
                            originalLanguageFilter: _origLangFilter,
                          );
                    }
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              _StatusChip(
                label: 'Todos',
                selected: _origLangFilter == null,
                onTap: () => _setFilter(null),
              ),
              _StatusChip(
                label: 'Manhwa (KR)',
                selected: _origLangFilter == 'ko',
                onTap: () => _setFilter('ko'),
              ),
              _StatusChip(
                label: 'Mangá (JP)',
                selected: _origLangFilter == 'ja',
                onTap: () => _setFilter('ja'),
              ),
              _StatusChip(
                label: 'Manhua (CN)',
                selected: _origLangFilter == 'zh',
                onTap: () => _setFilter('zh'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: isSearching
              ? _buildSearchResults(sourceLabel)
              : _buildDiscoverShelves(activeSourceId),
        ),
      ],
    );
  }

  Widget _buildSearchResults(String sourceLabel) {
    final searchState = ref.watch(mangaSearchControllerProvider);
    final libraryItems =
        ref.watch(readingLibraryControllerProvider).valueOrNull ?? const [];

    return searchState.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => SwErrorState(
        error: err,
        onRetry: () => ref
            .read(mangaSearchControllerProvider.notifier)
            .search(_searchCtrl.text, originalLanguageFilter: _origLangFilter),
      ),
      data: (results) {
        if (results.isEmpty) {
          return SwEmptyState(
            icon: Icons.search_off_rounded,
            message: 'Nenhuma obra encontrada em $sourceLabel.',
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(12),
          itemCount: results.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final manga = results[index];
            final inLib = libraryItems.any(
              (i) =>
                  (i.sourceId == manga.sourceId && i.mangaId == manga.id) ||
                  areSameMangaTitle(i.title, manga.title),
            );
            return _MangaSearchTile(manga: manga, inLibrary: inLib);
          },
        );
      },
    );
  }

  Widget _buildDiscoverShelves(String activeSourceId) {
    if (activeSourceId == 'mangalivre') {
      return ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          _MangaShelf(
            title: 'Catálogo MangaLivre (PT-BR)',
            provider: popularManhwasProvider,
          ),
          _MangaShelf(
            title: 'Adicionados recentemente (PT-BR)',
            provider: recentlyUpdatedMangaProvider,
          ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        _MangaShelf(
          title: 'Manhwas em alta',
          provider: popularManhwasProvider,
        ),
        _MangaShelf(
          title: 'Mangás populares',
          provider: popularMangasProvider,
        ),
        _MangaShelf(
          title: 'Atualizados recentemente',
          provider: recentlyUpdatedMangaProvider,
        ),
      ],
    );
  }
}

class _MangaShelf extends ConsumerWidget {
  const _MangaShelf({required this.title, required this.provider});

  final String title;
  final FutureProvider<List<MangaModel>> provider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(provider);
    final libraryItems =
        ref.watch(readingLibraryControllerProvider).valueOrNull ?? const [];

    return state.when(
      loading: () => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
            child: Text(
              title,
              style: const TextStyle(
                color: SwNeutralColors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(
            height: 192,
            child: Center(child: CircularProgressIndicator()),
          ),
        ],
      ),
      error: (_, __) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
            child: Text(
              title,
              style: const TextStyle(
                color: SwNeutralColors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          SizedBox(
            height: 192,
            child: Center(
              child: TextButton(
                onPressed: () => ref.invalidate(provider),
                child: const Text('Tentar novamente'),
              ),
            ),
          ),
        ],
      ),
      data: (items) {
        final filtered = swFilterOutAddedManga(items, libraryItems);
        if (filtered.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
              child: Text(
                title,
                style: const TextStyle(
                  color: SwNeutralColors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            SizedBox(
              height: 192,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: filtered.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final manga = filtered[index];
                  return SizedBox(
                    width: 118,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              SwPosterTile(
                                imageUrl: manga.coverThumbUrl,
                                semanticLabel: manga.title,
                                borderRadius: 6,
                                onTap: () => openMangaDetail(context, manga),
                              ),
                              Positioned(
                                top: 4,
                                right: 4,
                                child: _QuickSaveMangaButton(
                                  manga: manga,
                                  saved: false,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          manga.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: SwNeutralColors.gray200,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MangaSearchTile extends ConsumerWidget {
  const _MangaSearchTile({required this.manga, required this.inLibrary});

  final MangaModel manga;
  final bool inLibrary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Material(
      color: SwSurfaceColors.cardElevated,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => openMangaDetail(context, manga),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: SizedBox(
                  width: 66,
                  height: 96,
                  child: SwPosterImage(
                    url: manga.coverThumbUrl,
                    fallbackIcon: Icons.menu_book_outlined,
                    fallbackTitle: manga.title,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      manga.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SwNeutralColors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${manga.contentType.label} • ${manga.sourceDisplayName} • ${manga.statusLabelPt}'
                      '${manga.author.isNotEmpty ? ' • ${manga.author}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SwBrandColors.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (manga.description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        manga.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SwNeutralColors.gray400,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _QuickSaveMangaButton(manga: manga, saved: inLibrary, size: 32),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickSaveMangaButton extends ConsumerWidget {
  const _QuickSaveMangaButton({
    required this.manga,
    required this.saved,
    this.size = 26,
  });

  final MangaModel manga;
  final bool saved;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Material(
      color: saved ? SwBrandColors.primary : const Color(0xC0070D14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(5),
        side: const BorderSide(color: SwBrandColors.primary, width: 1.6),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(5),
        onTap: () async {
          final notifier = ref.read(readingLibraryControllerProvider.notifier);
          final messenger = ScaffoldMessenger.of(context);
          if (saved) {
            final existing = notifier.findByManga(
              manga.sourceId,
              manga.id,
              title: manga.title,
            );
            await notifier.removeItem(
              existing?.id ?? '${manga.sourceId}:${manga.id}',
            );
            messenger
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text('"${manga.title}" removido da biblioteca'),
                ),
              );
          } else {
            await notifier.saveToLibrary(manga);
            messenger
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text('"${manga.title}" adicionado à biblioteca!'),
                ),
              );
          }
        },
        child: SizedBox(
          width: size,
          height: size,
          child: Center(
            child: Icon(
              saved ? Icons.check : Icons.add,
              size: size * 0.65,
              color: saved ? const Color(0xFF05131E) : SwBrandColors.primary,
            ),
          ),
        ),
      ),
    );
  }
}
