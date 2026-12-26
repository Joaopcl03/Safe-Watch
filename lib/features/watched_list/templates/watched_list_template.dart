import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safe_watch/core/routes/app_route.dart';
import 'package:safe_watch/core/theme/theme.dart';
import 'package:safe_watch/features/search/controllers/search_controller.dart';
import 'package:safe_watch/features/search/models/media_model.dart';
import 'package:safe_watch/features/watched_list/controllers/watched_list_controller.dart';
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';
import 'package:safe_watch/shared/widgets/sw_brand_widgets.dart';
import 'package:safe_watch/shared/widgets/sw_media_widgets.dart';

// ============================================================================
// Safe Watch — Watched List Template (Séries / Filmes)
// ============================================================================
// Réplica fiel das telas de Séries e Filmes do TV Time:
//   - Abas "MINHA LISTA" e "EM BREVE"
//   - Seções com pílula cinza centralizada e botão amarelo de alternar grade/lista
//   - Modo Grade (3 colunas com barra amarela)
//   - Modo Lista (card escuro com thumbnail, badge "SÉRIE >", "T0X | E0Y +N",
//     botão circular de check rápido em 1 toque)
//   - Aba "EM BREVE" com agrupamento por data ("ONTEM", "HOJE", "AMANHÃ",
//     dias da semana, "DEPOIS") e contador no pôster ("1 DIA", "4 DIAS"...)
// ============================================================================

const _staleAfter = Duration(days: 30);

class WatchedListTemplate extends StatelessWidget {
  const WatchedListTemplate({required this.mediaType, super.key});

  final MediaType mediaType;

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
                  Tab(text: 'MINHA LISTA'),
                  Tab(text: 'EM BREVE'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _MyListTab(mediaType: mediaType),
                    _ComingSoonTab(mediaType: mediaType),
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
// Aba "Minha Lista"
// ============================================================================

class _Section {
  const _Section(this.label, this.items, {this.showProgress = false});

  final String label;
  final List<WatchedItemModel> items;
  final bool showProgress;
}

class _MyListTab extends ConsumerStatefulWidget {
  const _MyListTab({required this.mediaType});

  final MediaType mediaType;

  @override
  ConsumerState<_MyListTab> createState() => _MyListTabState();
}

/// Calcula o deslocamento vertical (em pixels) até o cabeçalho da seção
/// [targetIndex] em `MINHA LISTA` (exato no modo grade e estimado no modo lista).
double swEstimateSeriesSectionOffset({
  required List<int> itemCounts,
  required List<bool> showProgressFlags,
  required int targetIndex,
  required bool isGrid,
  required double viewportWidth,
}) {
  const headerHeight = 58.0; // 14 (top) + 34 (content) + 10 (bottom)
  const gridSpacing = 5.0;
  const gridHPadding = 12.0;

  var offset = 0.0;
  final end = targetIndex.clamp(0, itemCounts.length);
  for (var i = 0; i < end; i++) {
    offset += headerHeight;
    final count = itemCounts[i];
    if (count <= 0) continue;
    if (isGrid) {
      final width = (viewportWidth - 2 * gridHPadding - 2 * gridSpacing) / 3;
      final rowExtent = width * 1.5 +
          (showProgressFlags[i] ? SwPosterTile.progressBarHeight : 0);
      final rows = (count + 2) ~/ 3;
      offset += rows * rowExtent + (rows - 1) * gridSpacing;
    } else {
      offset += count * 108.0 - 10.0;
    }
  }
  return offset;
}

class _MyListTabState extends ConsumerState<_MyListTab>
    with AutomaticKeepAliveClientMixin {
  bool _isGrid = true;
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _sectionKeys = {};

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  GlobalKey _keyForSection(String label) =>
      _sectionKeys.putIfAbsent(label, GlobalKey.new);

  IconData _iconForSection(String label) => switch (label) {
        'Assistir a seguir' => Icons.play_circle_outline_rounded,
        'Sem assistir há algum tempo' => Icons.pause_circle_outline_rounded,
        'Não iniciados' => Icons.fiber_new_outlined,
        'Assistir depois' => Icons.watch_later_outlined,
        'Em dia' => Icons.schedule_rounded,
        'Concluídas' => Icons.check_circle_outline_rounded,
        _ => Icons.layers_outlined,
      };

  Future<void> _jumpToSection(
    List<_Section> sections,
    int targetIndex,
    double viewportWidth,
  ) async {
    if (targetIndex < 0 || targetIndex >= sections.length) return;
    final key = _keyForSection(sections[targetIndex].label);
    final ctx = key.currentContext;
    if (ctx != null) {
      await Scrollable.ensureVisible(
        ctx,
        alignment: 0.0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
      return;
    }
    if (!_scrollController.hasClients) return;
    final rawOffset = swEstimateSeriesSectionOffset(
      itemCounts: [for (final s in sections) s.items.length],
      showProgressFlags: [for (final s in sections) s.showProgress],
      targetIndex: targetIndex,
      isGrid: _isGrid,
      viewportWidth: viewportWidth,
    );
    final maxScroll = _scrollController.position.maxScrollExtent;
    await _scrollController.animateTo(
      rawOffset.clamp(0.0, maxScroll),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final afterCtx = key.currentContext;
      if (afterCtx != null) {
        Scrollable.ensureVisible(
          afterCtx,
          alignment: 0.0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _openSectionsSheet(List<_Section> sections, double viewportWidth) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: SwSurfaceColors.cardElevated,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(8, 2, 8, 10),
                child: Text(
                  'Ir para seção',
                  style: TextStyle(
                    color: SwNeutralColors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Divider(height: 1),
              for (var i = 0; i < sections.length; i++)
                ListTile(
                  leading: Icon(
                    _iconForSection(sections[i].label),
                    color: SwBrandColors.primary,
                  ),
                  title: Text(
                    sections[i].label,
                    style: const TextStyle(
                      color: SwNeutralColors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: SwSurfaceColors.pill,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      '${sections[i].items.length}',
                      style: const TextStyle(
                        color: SwBrandColors.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _jumpToSection(sections, i, viewportWidth);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  bool get _isTv => widget.mediaType == MediaType.tv;

  List<_Section> _buildSections(List<WatchedItemModel> all) {
    final items = all.where((i) => i.mediaType == widget.mediaType).toList();

    if (!_isTv) {
      final want = items
          .where((i) => i.status == WatchedStatus.wantToWatch)
          .toList()
        ..sort(_byAddedDesc);
      final watched = items
          .where((i) => i.status == WatchedStatus.watched)
          .toList()
        ..sort(_byWatchedDesc);
      return [
        _Section('Assistir a seguir', want),
        _Section('Assistidos', watched),
      ].where((s) => s.items.isNotEmpty).toList();
    }

    final now = DateTime.now();
    final upNext = <WatchedItemModel>[];
    final stale = <WatchedItemModel>[];
    final notStarted = <WatchedItemModel>[];
    final upToDate = <WatchedItemModel>[];
    final watchLater = <WatchedItemModel>[];
    final finished = <WatchedItemModel>[];

    for (final item in items) {
      switch (item.tvCategory(staleAfter: _staleAfter, now: now)) {
        case TvSeriesCategory.upNext:
          upNext.add(item);
        case TvSeriesCategory.stale:
          stale.add(item);
        case TvSeriesCategory.notStarted:
          notStarted.add(item);
        case TvSeriesCategory.upToDate:
          upToDate.add(item);
        case TvSeriesCategory.watchLater:
          watchLater.add(item);
        case TvSeriesCategory.finished:
          finished.add(item);
        case TvSeriesCategory.archived:
          break;
      }
    }

    upNext.sort(_byWatchedDesc);
    stale.sort(_byWatchedDesc);
    notStarted.sort(_byAddedDesc);
    upToDate.sort(_byWatchedDesc);
    watchLater.sort(_byAddedDesc);
    finished.sort(_byWatchedDesc);

    return [
      _Section('Assistir a seguir', upNext, showProgress: true),
      _Section('Sem assistir há algum tempo', stale, showProgress: true),
      _Section('Não iniciados', notStarted),
      _Section('Assistir depois', watchLater),
      _Section('Em dia', upToDate, showProgress: true),
      _Section('Concluídas', finished, showProgress: true),
    ].where((s) => s.items.isNotEmpty).toList();
  }

  static int _byWatchedDesc(WatchedItemModel a, WatchedItemModel b) {
    final ad = a.watchedAt ?? a.addedAt ?? DateTime(1970);
    final bd = b.watchedAt ?? b.addedAt ?? DateTime(1970);
    return bd.compareTo(ad);
  }

  static int _byAddedDesc(WatchedItemModel a, WatchedItemModel b) {
    final ad = a.addedAt ?? a.watchedAt ?? DateTime(1970);
    final bd = b.addedAt ?? b.watchedAt ?? DateTime(1970);
    return bd.compareTo(ad);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = ref.watch(watchedListControllerProvider);

    return state.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => SwErrorState(
        error: error,
        onRetry: () => ref.invalidate(watchedListControllerProvider),
      ),
      data: (items) {
        final sections = _buildSections(items);

        if (sections.isEmpty) {
          return SwEmptyState(
            icon: _isTv ? Icons.tv_outlined : Icons.movie_creation_outlined,
            message: _isTv
                ? 'Você ainda não adicionou nenhuma série.\nEncontre algo para assistir!'
                : 'Você ainda não adicionou nenhum filme.\nEncontre algo para assistir!',
            actionLabel: 'EXPLORAR',
            onAction: () => context.go(SwRoutes.search),
          );
        }

        final showJumpButton = _isTv && sections.length > 1;
        final scrollView = CustomScrollView(
          controller: _scrollController,
          slivers: [
            for (var i = 0; i < sections.length; i++) ...[
              SliverToBoxAdapter(
                child: _SectionHeaderRow(
                  key: _keyForSection(sections[i].label),
                  label: sections[i].label,
                  trailing: i == 0
                      ? SwGridToggleButton(
                          isGrid: _isGrid,
                          onPressed: () => setState(() => _isGrid = !_isGrid),
                        )
                      : null,
                ),
              ),
              if (_isGrid)
                _PosterGrid(section: sections[i])
              else
                _TvTimeItemList(section: sections[i]),
            ],
            SliverToBoxAdapter(
              child: SizedBox(height: showJumpButton ? 84 : SwSpacing.xl),
            ),
          ],
        );

        if (!showJumpButton) return scrollView;

        return LayoutBuilder(
          builder: (context, constraints) => Stack(
            children: [
              scrollView,
              Positioned(
                right: 14,
                bottom: 14,
                child: Material(
                  color: SwBrandColors.primary,
                  elevation: 4,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: () =>
                        _openSectionsSheet(sections, constraints.maxWidth),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.format_list_bulleted_rounded,
                            size: 18,
                            color: SwNeutralColors.black,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'Seções',
                            style: TextStyle(
                              color: SwNeutralColors.black,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SectionHeaderRow extends StatelessWidget {
  const _SectionHeaderRow({required this.label, this.trailing, super.key});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(SwSpacing.sm, 14, SwSpacing.sm, 10),
      child: SizedBox(
        height: 34,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SwSectionPill(label: label),
            if (trailing != null)
              Align(alignment: Alignment.centerRight, child: trailing),
          ],
        ),
      ),
    );
  }
}

/// Grade de pôsteres 3 colunas (screenshots #01–#05).
class _PosterGrid extends ConsumerWidget {
  const _PosterGrid({required this.section});

  final _Section section;

  static const double _spacing = 5;
  static const double _hPadding = 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: _hPadding),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final width =
              (constraints.crossAxisExtent - 2 * _hPadding - 2 * _spacing) / 3;
          final extent = width * 1.5 +
              (section.showProgress ? SwPosterTile.progressBarHeight : 0);

          return SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: _spacing,
              crossAxisSpacing: _spacing,
              mainAxisExtent: extent,
            ),
            delegate: SliverChildBuilderDelegate(
              childCount: section.items.length,
              (context, index) {
                final item = section.items[index];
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
                  progress: section.showProgress ? item.progressFraction : null,
                  progressColor:
                      section.showProgress ? swSeriesProgressColor(item) : null,
                  overlay: movieRel?.isUnreleased == true
                      ? SwPosterCountdownOverlay(
                          daysUntil: movieRel!.daysUntil,
                          airDate: movieRel.airDate,
                        )
                      : null,
                  onTap: () => openMediaDetail(context, item.toMedia()),
                  onLongPress: () => showItemOptionsSheet(context, ref, item),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// Modo Lista estilo TV Time (screenshot #55):
/// Thumbnail à esquerda, pílula `TÍTULO >`, `T0X | E0Y` + `+N`, e botão circular check.
class _TvTimeItemList extends ConsumerWidget {
  const _TvTimeItemList({required this.section});

  final _Section section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: SwSpacing.sm),
      sliver: SliverList.separated(
        itemCount: section.items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final item = section.items[index];
          final watched = item.status == WatchedStatus.watched;
          final (nextS, nextE) = item.nextEpisodeToWatch;
          final remaining = item.remainingEpisodes > 1
              ? item.remainingEpisodes - 1
              : 0;
          final unstartedRelease = item.isTvShow && !item.hasStarted
              ? swEvaluateEpisodeRelease(
                  seasonNumber: 1,
                  episodeNumber: 1,
                  showReleaseDate: item.releaseDate,
                  showStatus: item.showStatus,
                )
              : null;
          final movieRelease = !item.isTvShow && !watched
              ? swEvaluateMovieRelease(
                  releaseDate: item.releaseDate,
                  status: item.showStatus,
                )
              : null;
          final isUnreleasedShow = unstartedRelease?.isUnreleased ?? false;
          final isUnreleasedMovie = movieRelease?.isUnreleased ?? false;
          final isUnreleased = isUnreleasedShow || isUnreleasedMovie;
          final isPremiere =
              item.isTvShow && !item.isCompleted && !isUnreleasedShow && nextE == 1;

          return Material(
            color: SwSurfaceColors.cardElevated,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => openMediaDetail(context, item.toMedia()),
              onLongPress: () => showItemOptionsSheet(context, ref, item),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: SizedBox(
                        width: 78,
                        height: 78,
                        child: SwPosterImage(
                          url: item.effectiveBackdropUrl.isNotEmpty
                              ? item.effectiveBackdropUrl
                              : item.effectivePosterUrl,
                          fallbackTitle: item.title,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Outlined show title pill
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: SwNeutralColors.gray500,
                                width: 1,
                              ),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    item.title.toUpperCase(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: SwNeutralColors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                ),
                                const Icon(
                                  Icons.chevron_right,
                                  size: 14,
                                  color: SwNeutralColors.white,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Text(
                                item.isTvShow
                                    ? (isUnreleasedShow
                                        ? 'Em breve'
                                        : item.progressText)
                                    : (isUnreleasedMovie
                                        ? _formatPtBrDate(movieRelease?.airDate)
                                        : (item.releaseDate.length >= 4
                                            ? item.releaseDate.substring(0, 4)
                                            : 'Filme')),
                                style: const TextStyle(
                                  color: SwNeutralColors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if (item.isTvShow && remaining > 0) ...[
                                const SizedBox(width: 6),
                                Text(
                                  '+$remaining',
                                  style: const TextStyle(
                                    color: SwNeutralColors.gray400,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item.isTvShow
                                ? (isUnreleasedShow
                                    ? 'Ainda não estreou'
                                    : (item.hasStarted
                                        ? '${item.watchedEpisodeCount} episódios vistos'
                                        : 'Toque para começar'))
                                : (isUnreleasedMovie
                                    ? 'Estreia em breve'
                                    : (watched ? 'Assistido' : 'Não assistido')),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: SwNeutralColors.gray400,
                              fontSize: 13,
                            ),
                          ),
                          if (item.isTvShow && isPremiere) ...[
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                _TinyBadge(
                                  label: 'PREMIERE',
                                  bg: SwNeutralColors.white,
                                  fg: SwNeutralColors.black,
                                ),
                                const SizedBox(width: 4),
                                _TinyBadge(
                                  label: 'NOVO',
                                  bg: SwBrandColors.primary,
                                  fg: SwNeutralColors.black,
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (isUnreleased)
                      SwReleaseCountdownBadge(
                        daysUntil: isUnreleasedShow
                            ? unstartedRelease?.daysUntil
                            : movieRelease?.daysUntil,
                        airDate: isUnreleasedShow
                            ? unstartedRelease?.airDate
                            : movieRelease?.airDate,
                      )
                    else
                      SwEpisodeCheckButton(
                      watchCount: item.isTvShow
                          ? (item.isCompleted ? 1 : 0)
                          : (watched ? (item.watchCount > 0 ? item.watchCount : 1) : 0),
                      onTap: () {
                        final notifier =
                            ref.read(watchedListControllerProvider.notifier);
                        if (item.isTvShow) {
                          if (item.isCompleted) {
                            openMediaDetail(context, item.toMedia());
                            return;
                          }
                          notifier.markEpisodeWatched(item.id, nextS, nextE);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                '${item.title} — T${nextS.toString().padLeft(2, '0')}E${nextE.toString().padLeft(2, '0')} marcado como assistido!',
                              ),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        } else {
                          notifier.toggleStatus(item.id);
                        }
                      },
                      onLongPress: () =>
                          showItemOptionsSheet(context, ref, item),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TinyBadge extends StatelessWidget {
  const _TinyBadge({required this.label, required this.bg, required this.fg});

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

// ============================================================================
// Aba "Em breve" (screenshots #56–#58)
// ============================================================================

class _ComingSoonTab extends ConsumerStatefulWidget {
  const _ComingSoonTab({required this.mediaType});

  final MediaType mediaType;

  @override
  ConsumerState<_ComingSoonTab> createState() => _ComingSoonTabState();
}

class _ComingSoonTabState extends ConsumerState<_ComingSoonTab>
    with AutomaticKeepAliveClientMixin {
  bool _isGrid = true;

  @override
  bool get wantKeepAlive => true;

  String _groupLabel(DateTime? date, DateTime now) {
    if (date == null) return 'Depois';
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(date.year, date.month, date.day);
    final diff = d.difference(today).inDays;
    if (diff == -1) return 'Ontem';
    if (diff == 0) return 'Hoje';
    if (diff == 1) return 'Amanhã';
    if (diff > 1 && diff <= 6) {
      const weekdays = [
        'Segunda-feira',
        'Terça-feira',
        'Quarta-feira',
        'Quinta-feira',
        'Sexta-feira',
        'Sábado',
        'Domingo',
      ];
      return weekdays[d.weekday - 1];
    }
    return 'Depois';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final provider = upcomingMediaProvider(widget.mediaType);
    final state = ref.watch(provider);

    return state.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => SwErrorState(
        error: error,
        onRetry: () => ref.invalidate(provider),
      ),
      data: (items) {
        if (widget.mediaType == MediaType.movie) {
          final libraryItems =
              ref.watch(watchedListControllerProvider).valueOrNull ?? const [];
          final suggestions =
              swFilterAndSortUpcomingMovieSuggestions(items, libraryItems);

          if (suggestions.isEmpty) {
            return const SwEmptyState(
              icon: Icons.event_outlined,
              message: 'Nenhuma sugestão de lançamento futuro por enquanto.',
            );
          }

          return RefreshIndicator(
            color: SwBrandColors.primary,
            onRefresh: () => ref.refresh(provider.future),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: _SectionHeaderRow(
                    label: 'Sugestões em breve',
                    trailing: SwGridToggleButton(
                      isGrid: _isGrid,
                      onPressed: () => setState(() => _isGrid = !_isGrid),
                    ),
                  ),
                ),
                if (_isGrid)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        mainAxisSpacing: 6,
                        crossAxisSpacing: 5,
                        childAspectRatio: 0.66,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        childCount: suggestions.length,
                        (context, index) => _UpcomingPosterTile(
                          media: suggestions[index],
                          now: DateTime.now(),
                          showQuickAdd: true,
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: SwSpacing.sm),
                    sliver: SliverList.separated(
                      itemCount: suggestions.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) => _UpcomingListCard(
                        media: suggestions[index],
                        now: DateTime.now(),
                        isMovieSuggestion: true,
                      ),
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: SwSpacing.xl)),
              ],
            ),
          );
        }

        if (items.isEmpty) {
          return const SwEmptyState(
            icon: Icons.event_outlined,
            message: 'Nada previsto por enquanto.',
          );
        }

        final now = DateTime.now();
        final grouped = <String, List<MediaModel>>{};
        for (final media in items) {
          final dt = DateTime.tryParse(media.releaseDate);
          final label = _groupLabel(dt, now);
          grouped.putIfAbsent(label, () => []).add(media);
        }
        final keys = grouped.keys.toList();

        return RefreshIndicator(
          color: SwBrandColors.primary,
          onRefresh: () => ref.refresh(provider.future),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              for (var i = 0; i < keys.length; i++) ...[
                SliverToBoxAdapter(
                  child: _SectionHeaderRow(
                    label: keys[i],
                    trailing: i == 0
                        ? SwGridToggleButton(
                            isGrid: _isGrid,
                            onPressed: () =>
                                setState(() => _isGrid = !_isGrid),
                          )
                        : null,
                  ),
                ),
                if (_isGrid)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        mainAxisSpacing: 6,
                        crossAxisSpacing: 5,
                        childAspectRatio: 0.66,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        childCount: grouped[keys[i]]!.length,
                        (context, index) => _UpcomingPosterTile(
                          media: grouped[keys[i]]![index],
                          now: now,
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: SwSpacing.sm),
                    sliver: SliverList.separated(
                      itemCount: grouped[keys[i]]!.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) => _UpcomingListCard(
                        media: grouped[keys[i]]![index],
                        now: now,
                      ),
                    ),
                  ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: SwSpacing.xl)),
            ],
          ),
        );
      },
    );
  }
}

String _formatPtBrDate(String? raw) {
  if (raw == null || raw.trim().isEmpty) return 'Em breve';
  final dt = swParseAirDate(raw);
  if (dt == null) return raw;
  return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
}

class _UpcomingPosterTile extends ConsumerWidget {
  const _UpcomingPosterTile({
    required this.media,
    required this.now,
    this.showQuickAdd = false,
  });

  final MediaModel media;
  final DateTime now;
  final bool showQuickAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final release = swEvaluateMovieRelease(
      releaseDate: media.releaseDate,
      now: now,
    );

    final tile = SwPosterTile(
      imageUrl: media.fullPosterUrl,
      semanticLabel: media.title,
      onTap: () => openMediaDetail(context, media),
      overlay: release.isUnreleased
          ? SwPosterCountdownOverlay(
              daysUntil: release.daysUntil,
              airDate: release.airDate,
            )
          : null,
    );

    if (!showQuickAdd) return tile;

    return Stack(
      fit: StackFit.expand,
      children: [
        tile,
        Positioned(
          top: 5,
          right: 5,
          child: Semantics(
            button: true,
            label: 'Adicionar ${media.title} para assistir',
            child: Material(
              color: const Color(0xB8070D14),
              shape: RoundedRectangleBorder(
                side: const BorderSide(color: SwBrandColors.primary, width: 1.8),
                borderRadius: BorderRadius.circular(5),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(5),
                onTap: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final notifier =
                      ref.read(watchedListControllerProvider.notifier);
                  final added = await notifier.addToWatched(media);
                  messenger
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(
                          '"${media.title}" adicionado à lista para assistir!',
                        ),
                        duration: const Duration(seconds: 3),
                        action: SnackBarAction(
                          label: 'DESFAZER',
                          textColor: SwBrandColors.primary,
                          onPressed: () =>
                              notifier.removeFromWatched(added.id),
                        ),
                      ),
                    );
                },
                child: const SizedBox(
                  width: 26,
                  height: 26,
                  child: Center(
                    child: Icon(
                      Icons.add,
                      color: SwBrandColors.primary,
                      size: 17,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _UpcomingListCard extends ConsumerWidget {
  const _UpcomingListCard({
    required this.media,
    required this.now,
    this.isMovieSuggestion = false,
  });

  final MediaModel media;
  final DateTime now;
  final bool isMovieSuggestion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final release = swEvaluateMovieRelease(
      releaseDate: media.releaseDate,
      now: now,
    );
    final aired = !release.isUnreleased;
    final inList = (ref.watch(watchedListControllerProvider).valueOrNull ?? const [])
        .any((i) => i.mediaId == media.id && i.mediaType == media.mediaType);

    return Material(
      color: SwSurfaceColors.cardElevated,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => openMediaDetail(context, media),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  width: 82,
                  height: 62,
                  child: SwPosterImage(
                    url: media.fullBackdropUrl.isNotEmpty
                        ? media.fullBackdropUrl
                        : media.fullPosterUrl,
                    fallbackTitle: media.title,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      media.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SwNeutralColors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      media.releaseDate.isNotEmpty
                          ? _formatPtBrDate(media.releaseDate)
                          : media.releaseYear,
                      style: const TextStyle(
                        color: SwNeutralColors.gray400,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (isMovieSuggestion && release.isUnreleased)
                      SwReleaseCountdownBadge(
                        daysUntil: release.daysUntil,
                        airDate: release.airDate,
                      )
                    else
                      Row(
                        children: [
                          const _TinyBadge(
                            label: 'NOVO',
                            bg: SwBrandColors.primary,
                            fg: SwNeutralColors.black,
                          ),
                          if (aired) ...[
                            const SizedBox(width: 4),
                            const _TinyBadge(
                              label: 'EXIBIDO',
                              bg: SwBrandColors.watchedGreen,
                              fg: SwNeutralColors.white,
                            ),
                          ],
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isMovieSuggestion)
                Material(
                  color: const Color(0xB8070D14),
                  shape: RoundedRectangleBorder(
                    side: const BorderSide(
                      color: SwBrandColors.primary,
                      width: 1.8,
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final notifier =
                          ref.read(watchedListControllerProvider.notifier);
                      final added = await notifier.addToWatched(media);
                      messenger
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(
                              '"${media.title}" adicionado à lista para assistir!',
                            ),
                            duration: const Duration(seconds: 3),
                            action: SnackBarAction(
                              label: 'DESFAZER',
                              textColor: SwBrandColors.primary,
                              onPressed: () =>
                                  notifier.removeFromWatched(added.id),
                            ),
                          ),
                        );
                    },
                    child: const SizedBox(
                      width: 36,
                      height: 36,
                      child: Center(
                        child: Icon(
                          Icons.add,
                          color: SwBrandColors.primary,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                )
              else
                SwEpisodeCheckButton(
                  watchCount: inList ? 1 : 0,
                  onTap: () {
                    if (!inList) {
                      ref
                          .read(watchedListControllerProvider.notifier)
                          .addToWatched(media);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('"${media.title}" adicionado à lista!'),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
