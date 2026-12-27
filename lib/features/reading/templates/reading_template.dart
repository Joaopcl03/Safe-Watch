import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safe_watch/core/routes/app_route.dart';
import 'package:safe_watch/core/theme/theme.dart';
import 'package:safe_watch/features/reading/controllers/manga_discover_controller.dart';
import 'package:safe_watch/features/reading/controllers/reading_library_controller.dart';
import 'package:safe_watch/features/reading/models/manga_model.dart';
import 'package:safe_watch/features/reading/models/reading_item_model.dart';
import 'package:safe_watch/features/reading/services/private_area_lock_service.dart';
import 'package:safe_watch/features/reading/templates/manga_detail_template.dart';
import 'package:safe_watch/shared/widgets/sw_brand_widgets.dart';
import 'package:safe_watch/shared/widgets/sw_media_widgets.dart';

// ============================================================================
// Safe Watch — Tela de Leitura (Biblioteca + Descobrir Mangás & Manhwas)
// ============================================================================

void openMangaDetail(BuildContext context, MangaModel manga) {
  if (GoRouter.maybeOf(context) != null) {
    context.push(SwRoutes.mangaDetail, extra: manga);
  } else {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MangaDetailTemplate(manga: manga),
      ),
    );
  }
}

/// Abre o diálogo para cadastrar uma fonte personalizada compatível com
/// WordPress / Madara (URL salva apenas localmente e no backup privado).
Future<void> showAddCustomMangaSourceDialog(
  BuildContext context,
  WidgetRef ref, {
  bool defaultPrivate = true,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _AddCustomSourceDialog(defaultPrivate: defaultPrivate),
  );
}

class _AddCustomSourceDialog extends ConsumerStatefulWidget {
  const _AddCustomSourceDialog({required this.defaultPrivate});

  final bool defaultPrivate;

  @override
  ConsumerState<_AddCustomSourceDialog> createState() =>
      _AddCustomSourceDialogState();
}

class _AddCustomSourceDialogState
    extends ConsumerState<_AddCustomSourceDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _urlCtrl;
  bool _isPtBr = true;
  late bool _isPrivate;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
    _urlCtrl = TextEditingController();
    _isPrivate = widget.defaultPrivate;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Adicionar fonte personalizada'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Nome da fonte',
                hintText: 'Ex.: Minha Fonte PT-BR',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _urlCtrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'URL do site (WordPress / Madara)',
                hintText: 'https://exemplo.com',
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Idioma PT-BR'),
              value: _isPtBr,
              onChanged: (v) => setState(() => _isPtBr = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Restrito à Área Privada'),
              value: _isPrivate,
              onChanged: (v) => setState(() => _isPrivate = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('CANCELAR'),
        ),
        ElevatedButton(
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            final saved = await ref
                .read(customMangaSourcesProvider.notifier)
                .addSource(
                  name: _nameCtrl.text,
                  baseUrl: _urlCtrl.text,
                  isPtBr: _isPtBr,
                  isPrivate: _isPrivate,
                );
            if (!mounted) return;
            if (saved == null) {
              messenger.showSnackBar(
                const SnackBar(
                  content: Text(
                    'Informe uma URL válida (ex.: https://exemplo.com).',
                  ),
                ),
              );
              return;
            }
            Navigator.of(this.context).pop();
            messenger.showSnackBar(
              SnackBar(content: Text('Fonte "${saved.name}" adicionada!')),
            );
          },
          child: const Text('SALVAR'),
        ),
      ],
    );
  }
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
              matchesAnyMangaTitle(
                i.allTitles,
                [manga.title, ...manga.altTitles],
              ),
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
              SizedBox(
                height: 36,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SwBrandIcon(size: 22),
                        SizedBox(width: 8),
                        SwBrandWordmark(height: 18),
                      ],
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        tooltip: 'Área privada',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(
                          Icons.lock_outline_rounded,
                          size: 18,
                          color: SwNeutralColors.gray600,
                        ),
                        onPressed: () {
                          if (GoRouter.maybeOf(context) != null) {
                            context.push(SwRoutes.readingPrivate);
                          } else {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const PrivateReadingTemplate(),
                              ),
                            );
                          }
                        },
                      ),
                    ),
                  ],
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
  const _ReadingLibraryTab({this.adultOnly = false});

  final bool adultOnly;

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

  Future<void> _showMergeDialog(ReadingItemModel source) async {
    final all = ref.read(readingLibraryControllerProvider).valueOrNull ?? const [];
    final candidates = all
        .where((i) => i.id != source.id && i.isAdult == widget.adultOnly)
        .toList();
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não há outra obra nesta seção para mesclar.')),
      );
      return;
    }

    final target = await showDialog<ReadingItemModel>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Mesclar "${source.title}" com:'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: candidates.length,
            itemBuilder: (_, idx) {
              final cand = candidates[idx];
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  cand.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${cand.isPtBrAvailable ? 'PT-BR' : 'EN/Outro'} • ${cand.sourceDisplayName}',
                  style: const TextStyle(
                    color: SwNeutralColors.gray400,
                    fontSize: 11,
                  ),
                ),
                onTap: () => Navigator.pop(ctx, cand),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('CANCELAR'),
          ),
        ],
      ),
    );

    if (target == null || !mounted) return;
    await ref
        .read(readingLibraryControllerProvider.notifier)
        .mergeItemsById(source.id, target.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Obras mescladas: "${target.title}"')),
    );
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
                  Icons.merge_type_rounded,
                  color: SwNeutralColors.gray400,
                ),
                title: const Text('Mesclar com outra obra'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showMergeDialog(item);
                },
              ),
              ListTile(
                leading: Icon(
                  item.isAdult
                      ? Icons.lock_open_rounded
                      : Icons.lock_outline_rounded,
                  color: SwNeutralColors.gray400,
                ),
                title: Text(
                  item.isAdult
                      ? 'Mover para biblioteca principal'
                      : 'Mover para área privada',
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  notifier.setAdultFlag(item.id, !item.isAdult);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: SwSupportColors.error,
                ),
                title: const Text(
                  'Remover da biblioteca',
                  style: TextStyle(color: SwSupportColors.error),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  final hasProgress = item.readChapterKeys.isNotEmpty ||
                      item.lastReadChapter.isNotEmpty;
                  if (hasProgress) {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (dCtx) => AlertDialog(
                        title: Text('Remover "${item.title}"?'),
                        content: const Text(
                          'Você já tem capítulos marcados como lidos nesta obra.',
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
                            child: const Text('REMOVER'),
                          ),
                        ],
                      ),
                    );
                    if (confirm != true) return;
                  }
                  final removedSnapshot = item;
                  await notifier.removeItem(item.id);
                  if (!mounted) return;
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text('"${item.title}" removido da biblioteca'),
                        duration: const Duration(seconds: 4),
                        action: SnackBarAction(
                          label: 'DESFAZER',
                          textColor: SwBrandColors.primary,
                          onPressed: () => notifier.restoreItem(removedSnapshot),
                        ),
                      ),
                    );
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
      data: (rawAll) {
        final all = rawAll
            .where((i) => widget.adultOnly ? i.isAdult : !i.isAdult)
            .toList();
        if (all.isEmpty) {
          return SwEmptyState(
            icon: widget.adultOnly
                ? Icons.lock_outline_rounded
                : Icons.menu_book_outlined,
            message: widget.adultOnly
                ? 'Nenhuma obra na área privada ainda.\nUse "Descobrir" acima para adicionar.'
                : 'Sua biblioteca de mangás e manhwas está vazia.\nExplore o catálogo gratuito do MangaDex na aba DESCOBRIR!',
            actionLabel: widget.adultOnly ? null : 'DESCOBRIR',
            onAction: widget.adultOnly
                ? null
                : () => DefaultTabController.of(context).animateTo(1),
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
  const _MangaDiscoverTab({this.adultOnly = false});

  final bool adultOnly;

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

  void _runSearch(String query, {String? lang}) {
    if (widget.adultOnly) {
      ref.read(adultMangaSearchControllerProvider.notifier).search(
            query,
            originalLanguageFilter: lang ?? _origLangFilter,
          );
    } else {
      ref.read(mangaSearchControllerProvider.notifier).search(
            query,
            originalLanguageFilter: lang ?? _origLangFilter,
          );
    }
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 420), () {
      _runSearch(value);
    });
    setState(() {});
  }

  void _setFilter(String? lang) {
    setState(() => _origLangFilter = lang);
    if (_searchCtrl.text.trim().isNotEmpty) {
      _runSearch(_searchCtrl.text, lang: lang);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isSearching = _searchCtrl.text.trim().isNotEmpty;
    final customSources = ref.watch(customMangaSourcesProvider);
    final visibleCustomSources = widget.adultOnly
        ? customSources
        : customSources.where((c) => !c.isPrivate).toList();
    final activeSourceId = widget.adultOnly
        ? ref.watch(activeAdultDiscoverSourceIdProvider)
        : ref.watch(activeDiscoverSourceIdProvider);

    String resolveSourceLabel(String id) {
      if (id.startsWith('custom:')) {
        final rawId = id.substring('custom:'.length);
        for (final c in customSources) {
          if (c.id == rawId || c.sourceId == id) return c.name;
        }
        return 'Fonte externa';
      }
      return switch (id) {
        'mangalivre' => 'MangaLivre (PT-BR)',
        'weebcentral' => 'WeebCentral (EN)',
        _ => 'MangaDex',
      };
    }

    final sourceLabel = resolveSourceLabel(activeSourceId);
    final sourceChips = <(String, String)>[
      const ('mangadex', 'MangaDex'),
      const ('mangalivre', 'MangaLivre (PT-BR)'),
      const ('weebcentral', 'WeebCentral (EN)'),
      for (final c in visibleCustomSources) (c.sourceId, c.name),
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: TextField(
            controller: _searchCtrl,
            onChanged: _onQueryChanged,
            textInputAction: TextInputAction.search,
            onSubmitted: (v) => _runSearch(v),
            decoration: InputDecoration(
              hintText: widget.adultOnly
                  ? 'Buscar na área privada ($sourceLabel)...'
                  : 'Buscar em $sourceLabel...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: isSearching
                  ? IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _searchCtrl.clear();
                        if (widget.adultOnly) {
                          ref
                              .read(adultMangaSearchControllerProvider.notifier)
                              .clear();
                        } else {
                          ref
                              .read(mangaSearchControllerProvider.notifier)
                              .clear();
                        }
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
              for (final src in sourceChips)
                _StatusChip(
                  label: src.$2,
                  selected: activeSourceId == src.$1,
                  onTap: () {
                    if (activeSourceId == src.$1) return;
                    if (widget.adultOnly) {
                      ref
                          .read(activeAdultDiscoverSourceIdProvider.notifier)
                          .state = src.$1;
                    } else {
                      ref.read(activeDiscoverSourceIdProvider.notifier).state =
                          src.$1;
                    }
                    if (_searchCtrl.text.trim().isNotEmpty) {
                      _runSearch(_searchCtrl.text);
                    }
                  },
                ),
              if (widget.adultOnly)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    avatar: const Icon(Icons.add, size: 15),
                    label: const Text('Fonte'),
                    visualDensity: VisualDensity.compact,
                    backgroundColor: SwSurfaceColors.card,
                    labelStyle: const TextStyle(
                      color: SwBrandColors.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                    shape: const StadiumBorder(),
                    onPressed: () => showAddCustomMangaSourceDialog(
                      context,
                      ref,
                      defaultPrivate: true,
                    ),
                  ),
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
              : _buildDiscoverShelves(activeSourceId, sourceLabel),
        ),
      ],
    );
  }

  Widget _buildSearchResults(String sourceLabel) {
    final searchState = widget.adultOnly
        ? ref.watch(adultMangaSearchControllerProvider)
        : ref.watch(mangaSearchControllerProvider);
    final libraryItems =
        ref.watch(readingLibraryControllerProvider).valueOrNull ?? const [];

    return searchState.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => SwErrorState(
        error: err,
        onRetry: () => _runSearch(_searchCtrl.text),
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
            final rawManga = results[index];
            final manga = (widget.adultOnly && !rawManga.isAdult)
                ? rawManga.copyWith(contentRating: 'erotica')
                : rawManga;
            final inLib = libraryItems.any(
              (i) =>
                  (i.sourceId == manga.sourceId && i.mangaId == manga.id) ||
                  matchesAnyMangaTitle(
                    i.allTitles,
                    [manga.title, ...manga.altTitles],
                  ),
            );
            return _MangaSearchTile(
              manga: manga,
              inLibrary: inLib,
              forceAdultOnSave: widget.adultOnly,
            );
          },
        );
      },
    );
  }

  Widget _buildDiscoverShelves(String activeSourceId, String sourceLabel) {
    if (activeSourceId == 'mangalivre' || activeSourceId.startsWith('custom:')) {
      return ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          _MangaShelf(
            title: 'Catálogo $sourceLabel',
            provider: widget.adultOnly
                ? adultPopularManhwasProvider
                : popularManhwasProvider,
            forceAdultOnSave: widget.adultOnly,
          ),
          _MangaShelf(
            title: 'Recentes ($sourceLabel)',
            provider: widget.adultOnly
                ? adultRecentlyUpdatedMangaProvider
                : recentlyUpdatedMangaProvider,
            forceAdultOnSave: widget.adultOnly,
          ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        _MangaShelf(
          title: 'Manhwas em alta',
          provider: widget.adultOnly
              ? adultPopularManhwasProvider
              : popularManhwasProvider,
          forceAdultOnSave: widget.adultOnly,
        ),
        _MangaShelf(
          title: 'Mangás populares',
          provider: widget.adultOnly
              ? adultPopularMangasProvider
              : popularMangasProvider,
          forceAdultOnSave: widget.adultOnly,
        ),
        _MangaShelf(
          title: 'Atualizados recentemente',
          provider: widget.adultOnly
              ? adultRecentlyUpdatedMangaProvider
              : recentlyUpdatedMangaProvider,
          forceAdultOnSave: widget.adultOnly,
        ),
      ],
    );
  }
}

// ============================================================================
// Área Privada (acesso discreto pelo ícone de cadeado em Leitura)
// ============================================================================

class PrivateReadingTemplate extends ConsumerStatefulWidget {
  const PrivateReadingTemplate({super.key});

  @override
  ConsumerState<PrivateReadingTemplate> createState() =>
      _PrivateReadingTemplateState();
}

class _PrivateReadingTemplateState
    extends ConsumerState<PrivateReadingTemplate>
    with WidgetsBindingObserver {
  int _subTab = 0; // 0 = Biblioteca, 1 = Descobrir
  bool _checkingLock = true;
  bool _hasPin = false;
  bool _biometricAvailable = false;
  bool _biometricEnabled = false;
  bool _enableBioOnSetup = false;
  bool _hideForAppSwitcher = false;
  String? _pinError;
  int _failedAttempts = 0;
  DateTime? _cooldownUntil;

  final TextEditingController _pinCtrl = TextEditingController();
  final TextEditingController _confirmPinCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadLockMetadata();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pinCtrl.dispose();
    _confirmPinCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      // Oculta capas/títulos da Área Privada na miniatura do app switcher iOS
      // sem interromper o prompt do Face ID.
      if (!_hideForAppSwitcher && mounted) {
        setState(() => _hideForAppSwitcher = true);
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_hideForAppSwitcher && mounted) {
        setState(() => _hideForAppSwitcher = false);
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      // Bloqueia automaticamente ao minimizar ou alternar de aplicativo.
      ref.read(privateAreaUnlockedProvider.notifier).state = false;
      _pinCtrl.clear();
      _confirmPinCtrl.clear();
      if (_hideForAppSwitcher && mounted) {
        setState(() => _hideForAppSwitcher = false);
      }
    }
  }

  Future<void> _loadLockMetadata() async {
    final lock = ref.read(privateAreaLockServiceProvider);
    final hasPin = await lock.hasPin();
    final canBio = await lock.canCheckBiometrics();
    final bioEnabled = await lock.isBiometricEnabled();
    if (!mounted) return;
    setState(() {
      _hasPin = hasPin;
      _biometricAvailable = canBio;
      _biometricEnabled = bioEnabled;
      _enableBioOnSetup = canBio;
      _checkingLock = false;
    });
  }

  Future<void> _setupPinAndUnlock() async {
    final pin = _pinCtrl.text.trim();
    final confirm = _confirmPinCtrl.text.trim();
    if (!PrivateAreaLockService.isValidPinFormat(pin)) {
      setState(() => _pinError = 'Informe um PIN numérico de 4 a 6 dígitos.');
      return;
    }
    if (pin != confirm) {
      setState(() => _pinError = 'Os PINs digitados não coincidem.');
      return;
    }
    final lock = ref.read(privateAreaLockServiceProvider);
    await lock.setPin(pin);
    await lock.setBiometricEnabled(_biometricAvailable && _enableBioOnSetup);
    await ref.read(readingSettingsProvider.notifier).setAllowErotica(true);
    _pinCtrl.clear();
    _confirmPinCtrl.clear();
    if (!mounted) return;
    setState(() {
      _hasPin = true;
      _biometricEnabled = _biometricAvailable && _enableBioOnSetup;
      _pinError = null;
      _failedAttempts = 0;
    });
    ref.read(privateAreaUnlockedProvider.notifier).state = true;
  }

  Future<void> _unlockWithPin() async {
    final now = DateTime.now();
    if (_cooldownUntil != null && now.isBefore(_cooldownUntil!)) {
      final secs = _cooldownUntil!.difference(now).inSeconds + 1;
      setState(
        () => _pinError = 'Muitas tentativas. Aguarde ${secs}s para tentar novamente.',
      );
      return;
    }
    final pin = _pinCtrl.text.trim();
    if (!PrivateAreaLockService.isValidPinFormat(pin)) {
      setState(() => _pinError = 'Digite um PIN de 4 a 6 dígitos.');
      return;
    }
    final ok = await ref.read(privateAreaLockServiceProvider).verifyPin(pin);
    if (!mounted) return;
    if (ok) {
      _pinCtrl.clear();
      await ref.read(readingSettingsProvider.notifier).setAllowErotica(true);
      setState(() {
        _pinError = null;
        _failedAttempts = 0;
        _cooldownUntil = null;
      });
      ref.read(privateAreaUnlockedProvider.notifier).state = true;
    } else {
      final nextFails = _failedAttempts + 1;
      setState(() {
        _failedAttempts = nextFails;
        if (nextFails >= 5) {
          _cooldownUntil = DateTime.now().add(const Duration(seconds: 30));
          _failedAttempts = 0;
          _pinError = 'Muitas tentativas incorretas. Aguarde 30s.';
        } else {
          _pinError = 'PIN incorreto ($nextFails/5 tentativas).';
        }
      });
    }
  }

  Future<void> _unlockWithBiometrics() async {
    final ok =
        await ref.read(privateAreaLockServiceProvider).authenticateWithBiometrics();
    if (!mounted) return;
    if (ok) {
      await ref.read(readingSettingsProvider.notifier).setAllowErotica(true);
      setState(() {
        _pinError = null;
        _failedAttempts = 0;
      });
      ref.read(privateAreaUnlockedProvider.notifier).state = true;
    }
  }

  void _lockNow() {
    ref.read(privateAreaUnlockedProvider.notifier).state = false;
    _pinCtrl.clear();
    _confirmPinCtrl.clear();
    setState(() => _pinError = null);
  }

  Future<void> _showChangePinDialog() async {
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? error;
    await showDialog<void>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Alterar PIN da Área Privada'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: currentCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  decoration: const InputDecoration(labelText: 'PIN atual'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: newCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Novo PIN (4 a 6 dígitos)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: confirmCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  decoration: const InputDecoration(labelText: 'Confirmar novo PIN'),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    error!,
                    style: const TextStyle(
                      color: SwSupportColors.error,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx),
              child: const Text('CANCELAR'),
            ),
            ElevatedButton(
              onPressed: () async {
                final lock = ref.read(privateAreaLockServiceProvider);
                final validCurrent = await lock.verifyPin(currentCtrl.text);
                if (!validCurrent) {
                  setDialogState(() => error = 'PIN atual incorreto.');
                  return;
                }
                final nextPin = newCtrl.text.trim();
                if (!PrivateAreaLockService.isValidPinFormat(nextPin)) {
                  setDialogState(
                    () => error = 'Novo PIN deve ter de 4 a 6 dígitos.',
                  );
                  return;
                }
                if (nextPin != confirmCtrl.text.trim()) {
                  setDialogState(() => error = 'Os novos PINs não coincidem.');
                  return;
                }
                await lock.setPin(nextPin);
                if (dCtx.mounted) Navigator.pop(dCtx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('PIN atualizado com sucesso!')),
                  );
                }
              },
              child: const Text('SALVAR'),
            ),
          ],
        ),
      ),
    );
    currentCtrl.dispose();
    newCtrl.dispose();
    confirmCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(readingSettingsProvider);
    final isUnlocked = ref.watch(privateAreaUnlockedProvider);
    final showPrivateContent = settings.allowErotica && isUnlocked;
    final allItems =
        ref.watch(readingLibraryControllerProvider).valueOrNull ?? const [];
    final privateCount = allItems.where((i) => i.isAdult).length;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: SwSurfaceColors.background,
        leading: IconButton(
          icon: const Icon(Icons.chevron_left, size: 30),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Área Privada',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        actions: [
          if (showPrivateContent) ...[
            IconButton(
              tooltip: 'Alterar PIN',
              icon: const Icon(
                Icons.pin_outlined,
                size: 20,
                color: SwNeutralColors.gray400,
              ),
              onPressed: _showChangePinDialog,
            ),
            IconButton(
              tooltip: 'Bloquear área privada',
              icon: const Icon(
                Icons.lock_outline_rounded,
                size: 20,
                color: SwNeutralColors.gray400,
              ),
              onPressed: _lockNow,
            ),
          ],
        ],
      ),
      body: _checkingLock
          ? const Center(child: CircularProgressIndicator())
          : !showPrivateContent
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: SwSurfaceColors.cardElevated,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: SwSurfaceColors.cardBorder),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.lock_outline_rounded,
                            size: 44,
                            color: SwNeutralColors.gray400,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _hasPin
                                ? 'Área Privada Bloqueada'
                                : 'Criar PIN da Área Privada',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: SwNeutralColors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _hasPin
                                ? 'Digite seu PIN ou use biometria para acessar o conteúdo oculto.'
                                : 'Proteja obras maduras com um PIN salvo com criptografia neste aparelho.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: SwNeutralColors.gray400,
                              fontSize: 13,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 18),
                          TextField(
                            controller: _pinCtrl,
                            obscureText: true,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(6),
                            ],
                            decoration: InputDecoration(
                              labelText: _hasPin
                                  ? 'Digite seu PIN'
                                  : 'Novo PIN (4 a 6 dígitos)',
                            ),
                            onSubmitted: (_) {
                              if (_hasPin) _unlockWithPin();
                            },
                          ),
                          if (!_hasPin) ...[
                            const SizedBox(height: 12),
                            TextField(
                              controller: _confirmPinCtrl,
                              obscureText: true,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(6),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Confirmar PIN',
                              ),
                              onSubmitted: (_) => _setupPinAndUnlock(),
                            ),
                            if (_biometricAvailable) ...[
                              const SizedBox(height: 8),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text(
                                  'Permitir desbloqueio por biometria',
                                  style: TextStyle(fontSize: 13),
                                ),
                                value: _enableBioOnSetup,
                                onChanged: (v) =>
                                    setState(() => _enableBioOnSetup = v),
                              ),
                            ],
                          ],
                          if (_pinError != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              _pinError!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: SwSupportColors.error,
                                fontSize: 12,
                              ),
                            ),
                          ],
                          const SizedBox(height: 18),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: SwBrandColors.primary,
                                foregroundColor: const Color(0xFF05131E),
                              ),
                              onPressed: _hasPin
                                  ? _unlockWithPin
                                  : _setupPinAndUnlock,
                              icon: const Icon(Icons.lock_open_rounded, size: 18),
                              label: Text(
                                _hasPin
                                    ? 'Desbloquear'
                                    : 'Definir PIN e Desbloquear',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          if (_hasPin &&
                              _biometricAvailable &&
                              _biometricEnabled) ...[
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: _unlockWithBiometrics,
                                icon: const Icon(Icons.fingerprint_rounded),
                                label: const Text('Usar biometria'),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                )
              : _hideForAppSwitcher
                  ? const ColoredBox(
                      color: SwSurfaceColors.background,
                      child: Center(
                        child: Icon(
                          Icons.lock_outline_rounded,
                          size: 48,
                          color: SwNeutralColors.gray400,
                        ),
                      ),
                    )
                  : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                  child: Row(
                    children: [
                      _StatusChip(
                        label: 'Biblioteca ($privateCount)',
                        selected: _subTab == 0,
                        onTap: () => setState(() => _subTab = 0),
                      ),
                      _StatusChip(
                        label: 'Descobrir',
                        selected: _subTab == 1,
                        onTap: () => setState(() => _subTab = 1),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: IndexedStack(
                    index: _subTab,
                    children: const [
                      _ReadingLibraryTab(adultOnly: true),
                      _MangaDiscoverTab(adultOnly: true),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _MangaShelf extends ConsumerWidget {
  const _MangaShelf({
    required this.title,
    required this.provider,
    this.forceAdultOnSave = false,
  });

  final String title;
  final FutureProvider<List<MangaModel>> provider;
  final bool forceAdultOnSave;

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
                                  forceAdultOnSave: forceAdultOnSave,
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
  const _MangaSearchTile({
    required this.manga,
    required this.inLibrary,
    this.forceAdultOnSave = false,
  });

  final MangaModel manga;
  final bool inLibrary;
  final bool forceAdultOnSave;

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
              _QuickSaveMangaButton(
                manga: manga,
                saved: inLibrary,
                size: 32,
                forceAdultOnSave: forceAdultOnSave,
              ),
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
    this.forceAdultOnSave = false,
  });

  final MangaModel manga;
  final bool saved;
  final double size;
  final bool forceAdultOnSave;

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
            final hasProgress = existing != null &&
                (existing.readChapterKeys.isNotEmpty ||
                    existing.lastReadChapter.isNotEmpty);
            if (hasProgress) {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (dCtx) => AlertDialog(
                  title: Text('Remover "${manga.title}"?'),
                  content: const Text(
                    'Você já tem progresso de leitura salvo nesta obra.',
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
                      child: const Text('REMOVER'),
                    ),
                  ],
                ),
              );
              if (confirm != true) return;
            }
            await notifier.removeItem(
              existing?.id ?? '${manga.sourceId}:${manga.id}',
            );
            messenger
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text('"${manga.title}" removido da biblioteca'),
                  duration: const Duration(seconds: 4),
                  action: existing != null
                      ? SnackBarAction(
                          label: 'DESFAZER',
                          textColor: SwBrandColors.primary,
                          onPressed: () => notifier.restoreItem(existing),
                        )
                      : null,
                ),
              );
          } else {
            final toSave = (forceAdultOnSave && !manga.isAdult)
                ? manga.copyWith(contentRating: 'erotica')
                : manga;
            await notifier.saveToLibrary(toSave);
            messenger
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text(
                    toSave.isAdult
                        ? '"${manga.title}" salvo na área privada'
                        : '"${manga.title}" adicionado à biblioteca!',
                  ),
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
