import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safe_watch/core/api/api_config.dart';
import 'package:safe_watch/core/theme/theme.dart';
import 'package:safe_watch/core/utils/url_security.dart';
import 'package:safe_watch/features/search/controllers/search_controller.dart';
import 'package:safe_watch/features/search/models/episode_model.dart';
import 'package:safe_watch/features/search/models/media_model.dart';
import 'package:safe_watch/features/search/models/season_model.dart';
import 'package:safe_watch/features/search/models/streaming_source_model.dart';
import 'package:safe_watch/features/watched_list/controllers/watched_list_controller.dart';
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';
import 'package:safe_watch/shared/widgets/sw_brand_widgets.dart';
import 'package:safe_watch/shared/widgets/sw_media_widgets.dart';
import 'package:url_launcher/url_launcher.dart';

// ============================================================================
// Safe Watch — Media Detail Template (estilo TV Time)
// ============================================================================

class MediaDetailTemplate extends ConsumerStatefulWidget {
  const MediaDetailTemplate({required this.media, super.key});

  final MediaModel media;

  @override
  ConsumerState<MediaDetailTemplate> createState() =>
      _MediaDetailTemplateState();
}

class _MediaDetailTemplateState extends ConsumerState<MediaDetailTemplate> {
  MediaModel? _detailedMedia;
  List<StreamingSourceModel> _streamingSources = [];
  bool _isLoadingDetails = true;
  String? _detailsError;
  late String _itemId;

  @override
  void initState() {
    super.initState();
    _itemId = 'watched-${widget.media.id}-${widget.media.mediaType.name}';
    _loadDetails();
  }

  Future<void> _loadDetails() async {
    if (!ApiConfig.hasTmdbApiKey) {
      if (mounted) {
        setState(() {
          _isLoadingDetails = false;
          _detailsError = 'Configure uma chave válida do TMDB em Configurações.';
        });
      }
      return;
    }

    try {
      final controller = ref.read(searchMediaControllerProvider.notifier);
      final tmdbClient = ref.read(tmdbClientProvider);
      final localItem = ref
          .read(watchedListControllerProvider.notifier)
          .findByMedia(widget.media.id, widget.media.mediaType);

      var resolvedTmdbId = widget.media.id;
      final isRealTmdb = resolvedTmdbId > 0 && resolvedTmdbId < 10000000;

      if (!isRealTmdb) {
        Map<String, dynamic>? match;
        if (widget.media.isTvShow && localItem?.tvdbId != null) {
          final found = await tmdbClient.findByTvdbId(localItem!.tvdbId!);
          final tvResults = found['tv_results'] as List<dynamic>?;
          if (tvResults != null && tvResults.isNotEmpty) {
            match = tvResults.first as Map<String, dynamic>;
          }
        }
        if (match == null) {
          final searchRes = widget.media.isTvShow
              ? await tmdbClient.searchTv(widget.media.title)
              : await tmdbClient.searchMovie(widget.media.title);
          final results = searchRes['results'] as List<dynamic>?;
          if (results != null && results.isNotEmpty) {
            match = results.first as Map<String, dynamic>;
          }
        }
        if (match != null && match['id'] is int) {
          resolvedTmdbId = match['id'] as int;
        } else {
          if (mounted) {
            setState(() {
              _isLoadingDetails = false;
              _detailsError = 'Título não encontrado no TMDB.';
            });
          }
          return;
        }
      }

      final details = widget.media.isTvShow
          ? await controller.getTvDetails(resolvedTmdbId)
          : await controller.getMovieDetails(resolvedTmdbId);

      // Persiste metadados atualizados se já estiver na biblioteca.
      if (localItem != null) {
        await ref
            .read(watchedListControllerProvider.notifier)
            .enrichItemFromTmdb(localItem.id, details);
      }

      if (mounted) {
        setState(() {
          _detailedMedia = details;
          _streamingSources = details.tmdbWatchProviders;
          _isLoadingDetails = false;
          _detailsError = null;
        });
      }

      // Opcional: enriquece streaming via Watchmode se configurado.
      if (details.tmdbWatchProviders.isEmpty) {
        final sources = await controller.getStreamingSources(
          resolvedTmdbId,
          widget.media.mediaType,
        );
        if (mounted && sources.isNotEmpty) {
          setState(() => _streamingSources = sources);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingDetails = false;
          _detailsError = e.toString().contains('401')
              ? 'Chave do TMDB inválida (401). Atualize em Perfil → ••• → Configurações.'
              : 'Não foi possível carregar detalhes do TMDB.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final allItems =
        ref.watch(watchedListControllerProvider).valueOrNull ?? const [];
    final localItem = allItems.cast<WatchedItemModel?>().firstWhere(
          (i) =>
              i != null &&
              (i.id == _itemId ||
                  (_detailedMedia != null &&
                      i.mediaId == _detailedMedia!.id &&
                      i.mediaType == widget.media.mediaType)),
          orElse: () => null,
        );

    final media = _detailedMedia ?? widget.media;
    final inLibrary = localItem != null;
    final backdropUrl = (localItem?.effectiveBackdropUrl.isNotEmpty ?? false)
        ? localItem!.effectiveBackdropUrl
        : (media.fullBackdropUrl.isNotEmpty
            ? media.fullBackdropUrl
            : media.fullPosterUrl);

    final progress = localItem != null
        ? localItem.progressFraction
        : (media.isTvShow ? 0.0 : 0.0);

    final networkText = media.networks.isNotEmpty
        ? media.networks.first
        : (localItem?.networks.isNotEmpty == true
            ? localItem!.networks.first
            : '');
    final subtitleParts = <String>[
      if (media.isTvShow && (media.numberOfSeasons > 0 || (localItem?.totalSeasons ?? 0) > 0))
        '${media.numberOfSeasons > 0 ? media.numberOfSeasons : localItem!.totalSeasons} '
            '${(media.numberOfSeasons > 0 ? media.numberOfSeasons : localItem!.totalSeasons) == 1 ? 'temporada' : 'temporadas'}',
      if (!media.isTvShow && media.releaseYear.isNotEmpty) media.releaseYear,
      if (networkText.isNotEmpty) networkText,
    ];
    final scorePercent = media.voteAverage > 0
        ? (media.voteAverage * 10).round().clamp(0, 100)
        : 0;

    if (!media.isTvShow) {
      return _MovieDetailScaffold(
        media: media,
        localItem: localItem,
        backdropUrl: backdropUrl,
        subtitle: subtitleParts.join(' • '),
        scorePercent: scorePercent,
        streamingSources: _streamingSources,
        isLoadingDetails: _isLoadingDetails,
        detailsError: _detailsError,
      );
    }

    final showWatchlistBar = localItem == null || !localItem.hasStarted;

    return DefaultTabController(
      length: 2,
      initialIndex: inLibrary ? 1 : 0,
      child: Scaffold(
        bottomNavigationBar: showWatchlistBar
            ? _WatchlistBottomBar(media: media, localItem: localItem)
            : null,
        body: NestedScrollView(
          headerSliverBuilder: (context, innerScrolled) => [
            SliverAppBar(
              expandedHeight: 245,
              pinned: true,
              backgroundColor: SwSurfaceColors.background,
              leading: IconButton(
                icon: const Icon(Icons.keyboard_arrow_down, size: 32),
                onPressed: () => Navigator.of(context).pop(),
              ),
              actions: [
                IconButton(
                  icon: const Icon(Icons.more_horiz, size: 28),
                  onPressed: () async {
                    final target = localItem ??
                        await ref
                            .read(watchedListControllerProvider.notifier)
                            .addToWatched(media);
                    if (context.mounted) {
                      showItemOptionsSheet(context, ref, target);
                    }
                  },
                ),
              ],
              flexibleSpace: FlexibleSpaceBar(
                background: Stack(
                  fit: StackFit.expand,
                  children: [
                    SwPosterImage(
                      url: backdropUrl,
                      fallbackTitle: media.title,
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0.0, 0.4, 1.0],
                          colors: [
                            Color(0x66000000),
                            Colors.transparent,
                            Color(0xF2000000),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: SwSpacing.md,
                      right: SwSpacing.md,
                      bottom: 14,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            media.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: SwNeutralColors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              shadows: [
                                Shadow(blurRadius: 10, color: Colors.black),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  subtitleParts.join(' • '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: SwNeutralColors.gray200,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (scorePercent > 0) ...[
                                const SizedBox(width: 8),
                                _ScoreBadge(percent: scorePercent),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 5,
                backgroundColor: SwSurfaceColors.progressTrack,
                color: localItem != null
                    ? swSeriesProgressColor(
                        localItem,
                        statusOverride: media.status,
                      )
                    : SwBrandColors.primary,
              ),
            ),
            const SliverPersistentHeader(
              pinned: true,
              delegate: _TabBarHeaderDelegate(
                TabBar(
                  indicatorWeight: 3,
                  tabs: [
                    Tab(text: 'SOBRE'),
                    Tab(text: 'EPISÓDIOS'),
                  ],
                ),
              ),
            ),
          ],
          body: TabBarView(
            children: [
              _AboutTab(
                media: media,
                localItem: localItem,
                streamingSources: _streamingSources,
                isLoadingDetails: _isLoadingDetails,
                detailsError: _detailsError,
              ),
              _EpisodesTab(
                media: media,
                localItem: localItem,
                isLoadingDetails: _isLoadingDetails,
                detailsError: _detailsError,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScoreBadge extends StatelessWidget {
  const _ScoreBadge({required this.percent});
  final int percent;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SwBrandIcon(size: 18),
        const SizedBox(width: 4),
        Text(
          '$percent%',
          style: const TextStyle(
            color: SwNeutralColors.white,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _TabBarHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _TabBarHeaderDelegate(this.tabBar);
  final TabBar tabBar;

  @override
  double get minExtent => tabBar.preferredSize.height;
  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return ColoredBox(
      color: SwSurfaceColors.background,
      child: tabBar,
    );
  }

  @override
  bool shouldRebuild(covariant _TabBarHeaderDelegate oldDelegate) => false;
}

// ============================================================================
// Aba EPISÓDIOS (screenshots #39–#46, #59–#61)
// ============================================================================

class _EpisodesTab extends ConsumerStatefulWidget {
  const _EpisodesTab({
    required this.media,
    required this.localItem,
    required this.isLoadingDetails,
    required this.detailsError,
  });

  final MediaModel media;
  final WatchedItemModel? localItem;
  final bool isLoadingDetails;
  final String? detailsError;

  @override
  ConsumerState<_EpisodesTab> createState() => _EpisodesTabState();
}

class _EpisodesTabState extends ConsumerState<_EpisodesTab> {
  final Set<int> _expandedSeasons = {};
  final Map<int, SeasonModel> _loadedSeasons = {};
  final Set<int> _loadingSeasons = {};

  Future<void> _toggleSeasonExpand(SeasonModel season) async {
    final sNum = season.seasonNumber;
    if (_expandedSeasons.contains(sNum)) {
      setState(() => _expandedSeasons.remove(sNum));
      return;
    }
    setState(() => _expandedSeasons.add(sNum));

    if (_loadedSeasons.containsKey(sNum) ||
        season.episodes.isNotEmpty ||
        !ApiConfig.hasTmdbApiKey ||
        !widget.media.id.isFinite ||
        widget.media.id >= 10000000) {
      return;
    }

    setState(() => _loadingSeasons.add(sNum));
    try {
      final detailed = await ref
          .read(searchMediaControllerProvider.notifier)
          .getSeasonDetails(widget.media.id, sNum);
      if (mounted) {
        setState(() {
          _loadedSeasons[sNum] = detailed;
          _loadingSeasons.remove(sNum);
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingSeasons.remove(sNum));
    }
  }

  List<EpisodeModel> _effectiveEpisodesForSeason(SeasonModel season) {
    final loaded = _loadedSeasons[season.seasonNumber];
    if (loaded != null && loaded.episodes.isNotEmpty) return loaded.episodes;
    if (season.episodes.isNotEmpty) return season.episodes;
    return List.generate(
      season.episodeCount,
      (i) => EpisodeModel(
        id: season.id * 1000 + i + 1,
        seasonNumber: season.seasonNumber,
        episodeNumber: i + 1,
        name: 'Episódio ${i + 1}',
      ),
    );
  }

  String _formatAirDate(String raw) {
    final parsed = DateTime.tryParse(raw.trim());
    if (parsed == null) return raw;
    final dd = parsed.day.toString().padLeft(2, '0');
    final mm = parsed.month.toString().padLeft(2, '0');
    return '$dd/$mm/${parsed.year}';
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.localItem;
    final notifier = ref.read(watchedListControllerProvider.notifier);
    final seasons = widget.media.seasons;
    final hasStarted = item?.hasStarted ?? false;
    final targetId =
        item?.id ?? 'watched-${widget.media.id}-${widget.media.mediaType.name}';

    // Ordena temporadas regulares primeiro, especiais por último.
    final sortedSeasons = [...seasons]..sort((a, b) {
        if (a.seasonNumber == 0 && b.seasonNumber != 0) return 1;
        if (b.seasonNumber == 0 && a.seasonNumber != 0) return -1;
        return a.seasonNumber.compareTo(b.seasonNumber);
      });

    // Substitui pelos detalhes já carregados (com airDate/nome dos episódios).
    final mergedSeasons = [
      for (final s in sortedSeasons) _loadedSeasons[s.seasonNumber] ?? s,
    ];
    final resolution = WatchedItemModel.resolveNextEpisodeForMedia(
      item,
      mergedSeasons,
      showReleaseDate: widget.media.releaseDate,
      showStatus: widget.media.status,
      lastEpisodeToAir: widget.media.lastEpisodeToAir,
      nextEpisodeToAir: widget.media.nextEpisodeToAir,
    );

    // Avalia se existe ao menos um episódio já lançado para liberar "Marcar tudo".
    final releasedSeasonsForMarkAll = <SeasonModel>[];
    for (final s in mergedSeasons) {
      if (s.seasonNumber <= 0) continue;
      final hasDetailed =
          _loadedSeasons.containsKey(s.seasonNumber) || s.episodes.isNotEmpty;
      final eps = _effectiveEpisodesForSeason(s);
      final releasedEps = eps
          .where(
            (ep) => !swEvaluateEpisodeRelease(
              seasonNumber: ep.seasonNumber,
              episodeNumber: ep.episodeNumber,
              episodeAirDate: ep.airDate,
              seasonAirDate: s.airDate,
              showReleaseDate: widget.media.releaseDate,
              showStatus: widget.media.status,
              lastEpisodeToAir: widget.media.lastEpisodeToAir,
              nextEpisodeToAir: widget.media.nextEpisodeToAir,
              hasDetailedAirDate: hasDetailed,
            ).isUnreleased,
          )
          .toList();
      if (releasedEps.isNotEmpty) {
        releasedSeasonsForMarkAll.add(
          s.copyWith(episodes: releasedEps, episodeCount: releasedEps.length),
        );
      }
    }

    Widget buildHeaderCard() {
      if (resolution.hasNextEpisode) {
        final nextS = resolution.season!;
        final nextE = resolution.episode!;
        final dispS = resolution.effectiveDisplaySeason!;
        final dispE = resolution.effectiveDisplayEpisode!;
        final epName = resolution.details?.name.trim() ?? '';
        final subtitle = hasStarted
            ? (epName.isNotEmpty
                ? '${item!.watchedEpisodeCount} vistos • $epName'
                : '${item!.watchedEpisodeCount} vistos')
            : (epName.isNotEmpty ? epName : 'Primeiro episódio');

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SwSpacing.md,
                SwSpacing.lg,
                SwSpacing.md,
                SwSpacing.sm,
              ),
              child: Text(
                hasStarted ? 'Continuar acompanhando' : 'Começar a acompanhar',
                style: const TextStyle(
                  color: SwNeutralColors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: SwSpacing.md),
              child: Material(
                color: SwSurfaceColors.cardElevated,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: SizedBox(
                          width: 100,
                          height: 62,
                          child: SwPosterImage(
                            url: item?.effectiveBackdropUrl.isNotEmpty == true
                                ? item!.effectiveBackdropUrl
                                : widget.media.fullBackdropUrl,
                            fallbackTitle: widget.media.title,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'T${dispS.toString().padLeft(2, '0')} | E${dispE.toString().padLeft(2, '0')}',
                              style: const TextStyle(
                                color: SwNeutralColors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: SwNeutralColors.gray400,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SwEpisodeCheckButton(
                        watchCount: item?.episodeWatchCount(nextS, nextE) ?? 0,
                        onTap: () => notifier.markEpisodeWatched(
                          targetId,
                          nextS,
                          nextE,
                          mediaIfNew: widget.media,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      }

      // Série que ainda não começou a lançar nenhum episódio.
      if (!hasStarted && resolution.hasUpcomingEpisode) {
        final upS = resolution.effectiveUpcomingDisplaySeason;
        final upE = resolution.effectiveUpcomingDisplayEpisode;
        final codeLabel = (upS != null && upE != null)
            ? 'T${upS.toString().padLeft(2, '0')} | E${upE.toString().padLeft(2, '0')}'
            : 'Ainda não estreou';
        final subtitle = resolution.nextAirDate != null
            ? 'Estreia prevista para ${_formatAirDate(resolution.nextAirDate!)}'
            : 'Data de estreia ainda não anunciada.';

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(
                SwSpacing.md,
                SwSpacing.lg,
                SwSpacing.md,
                SwSpacing.sm,
              ),
              child: Text(
                'Em breve',
                style: TextStyle(
                  color: SwNeutralColors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: SwSpacing.md),
              child: Material(
                color: SwSurfaceColors.cardElevated,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: SizedBox(
                          width: 100,
                          height: 62,
                          child: Opacity(
                            opacity: 0.72,
                            child: SwPosterImage(
                              url: item?.effectiveBackdropUrl.isNotEmpty == true
                                  ? item!.effectiveBackdropUrl
                                  : widget.media.fullBackdropUrl,
                              fallbackTitle: widget.media.title,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              codeLabel,
                              style: const TextStyle(
                                color: SwNeutralColors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: SwNeutralColors.gray400,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SwReleaseCountdownBadge(
                        daysUntil: resolution.nextAirDaysUntil,
                        airDate: resolution.nextAirDate,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      }

      // Todos os episódios disponíveis já foram assistidos — banner contextual.
      final rawStatus = (widget.media.status.isNotEmpty
              ? widget.media.status
              : (item?.showStatus ?? ''))
          .toLowerCase();
      final isContinuing = resolution.hasUpcomingEpisode ||
          rawStatus.contains('returning') ||
          rawStatus.contains('running') ||
          rawStatus.contains('in production') ||
          rawStatus.contains('planned') ||
          rawStatus.contains('pilot') ||
          rawStatus.contains('development');
      final isCanceled =
          rawStatus.contains('canceled') || rawStatus.contains('cancelled');
      final isEnded = rawStatus.contains('ended');

      final String title;
      final String subtitle;
      final IconData icon;
      final Color accent;

      if (isContinuing) {
        title = 'Continua...';
        subtitle = resolution.nextAirDate != null
            ? 'Você está em dia! Próximo episódio previsto para ${_formatAirDate(resolution.nextAirDate!)}.'
            : 'Você está em dia! Aguardando novos episódios.';
        icon = Icons.schedule_rounded;
        accent = SwBrandColors.upToDateAmber;
      } else if (isCanceled) {
        title = 'Tudo assistido';
        subtitle =
            'Série cancelada — todos os episódios disponíveis foram assistidos.';
        icon = Icons.check_circle_rounded;
        accent = SwBrandColors.watchedGreen;
      } else if (isEnded) {
        title = 'Tudo assistido';
        subtitle = 'Série concluída — você assistiu todos os episódios!';
        icon = Icons.check_circle_rounded;
        accent = SwBrandColors.watchedGreen;
      } else {
        title = 'Tudo assistido';
        subtitle = 'Você assistiu todos os episódios disponíveis.';
        icon = Icons.check_circle_rounded;
        accent = SwBrandColors.watchedGreen;
      }

      final watchedCount = item?.watchedEpisodeCount ?? 0;

      return Padding(
        padding: const EdgeInsets.fromLTRB(
          SwSpacing.md,
          SwSpacing.md,
          SwSpacing.md,
          0,
        ),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: accent.withValues(alpha: 0.45)),
          ),
          child: Row(
            children: [
              Icon(icon, color: accent, size: 30),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: accent,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: SwNeutralColors.gray200,
                        fontSize: 13,
                        height: 1.3,
                      ),
                    ),
                    if (watchedCount > 0) ...[
                      const SizedBox(height: 6),
                      Text(
                        '$watchedCount episódios assistidos',
                        style: const TextStyle(
                          color: SwNeutralColors.gray400,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 60),
      children: [
        // ── Continuar / Começar a acompanhar ou Banner de Status ────────
        buildHeaderCard(),

        // ── Todos os episódios ──────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SwSpacing.md,
            SwSpacing.lg,
            SwSpacing.sm,
            SwSpacing.xs,
          ),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Todos os episódios',
                  style: TextStyle(
                    color: SwNeutralColors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (releasedSeasonsForMarkAll.isNotEmpty)
                IconButton(
                  tooltip: 'Marcar todos os episódios lançados',
                  icon: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: SwNeutralColors.white),
                    ),
                    child: const Icon(Icons.check, size: 16),
                  ),
                  onPressed: () async {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Marcar tudo como assistido?'),
                        content: Text(
                          'Todos os episódios já lançados de "${widget.media.title}" serão marcados como assistidos.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('CANCELAR'),
                          ),
                          ElevatedButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('CONFIRMAR'),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true) {
                      final pairs = <(int, int)>[
                        for (final s in releasedSeasonsForMarkAll)
                          for (final ep in s.episodes)
                            (ep.seasonNumber, ep.episodeNumber),
                      ];
                      await notifier.markEpisodesWatchedBatch(
                        targetId,
                        pairs,
                        mediaIfNew: widget.media,
                      );
                    }
                  },
                ),
            ],
          ),
        ),

        if (widget.isLoadingDetails && sortedSeasons.isEmpty)
          const Padding(
            padding: EdgeInsets.all(SwSpacing.xl),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (sortedSeasons.isEmpty)
          Padding(
            padding: const EdgeInsets.all(SwSpacing.md),
            child: Container(
              padding: const EdgeInsets.all(SwSpacing.md),
              decoration: BoxDecoration(
                color: SwSurfaceColors.cardElevated,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.detailsError ??
                        'Lista completa de episódios indisponível offline.',
                    style: const TextStyle(color: SwNeutralColors.gray300),
                  ),
                  if (item != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Progresso salvo: ${item.watchedEpisodeCount} episódios assistidos.',
                      style: const TextStyle(
                        color: SwBrandColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          )
        else
          for (final season in sortedSeasons) ...[
            _buildSeasonBlock(season, mergedSeasons, item, targetId),
          ],
      ],
    );
  }

  Widget _buildSeasonBlock(
    SeasonModel season,
    List<SeasonModel> orderedDisplaySeasons,
    WatchedItemModel? item,
    String targetId,
  ) {
    final notifier = ref.read(watchedListControllerProvider.notifier);
    final sNum = season.seasonNumber;
    final expanded = _expandedSeasons.contains(sNum);
    final loading = _loadingSeasons.contains(sNum);
    final seasonEpisodes = _effectiveEpisodesForSeason(season);
    final total = seasonEpisodes.isNotEmpty ? seasonEpisodes.length : season.episodeCount;
    final watchedInSeason = seasonEpisodes
        .where(
          (ep) => item?.isEpisodeWatched(ep.seasonNumber, ep.episodeNumber) ?? false,
        )
        .length;
    final seasonFraction = total > 0 ? (watchedInSeason / total).clamp(0.0, 1.0) : 0.0;
    final complete = total > 0 && watchedInSeason >= total;
    final seasonLabel = sNum == 0 ? 'Especiais' : 'Temporada $sNum';
    final hasDetailed = _loadedSeasons.containsKey(sNum) || season.episodes.isNotEmpty;
    final releaseMap = <String, EpisodeReleaseInfo>{
      for (final ep in seasonEpisodes)
        WatchedItemModel.episodeKey(ep.seasonNumber, ep.episodeNumber):
            swEvaluateEpisodeRelease(
          seasonNumber: ep.seasonNumber,
          episodeNumber: ep.episodeNumber,
          episodeAirDate: ep.airDate,
          seasonAirDate: season.airDate,
          showReleaseDate: widget.media.releaseDate,
          showStatus: widget.media.status,
          lastEpisodeToAir: widget.media.lastEpisodeToAir,
          nextEpisodeToAir: widget.media.nextEpisodeToAir,
          hasDetailedAirDate: hasDetailed,
        ),
    };
    final releasedEps = seasonEpisodes
        .where((ep) => !(releaseMap[
                WatchedItemModel.episodeKey(ep.seasonNumber, ep.episodeNumber)]
            ?.isUnreleased ??
            false))
        .toList();
    final seasonNotStarted =
        watchedInSeason == 0 && releasedEps.isEmpty && seasonEpisodes.isNotEmpty;
    final firstSeasonRelease = seasonNotStarted
        ? releaseMap[WatchedItemModel.episodeKey(
            seasonEpisodes.first.seasonNumber,
            seasonEpisodes.first.episodeNumber,
          )]
        : null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: SwSpacing.md, vertical: 5),
      child: Column(
        children: [
          Material(
            color: SwSurfaceColors.cardElevated,
            borderRadius: BorderRadius.circular(6),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => _toggleSeasonExpand(season),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                    child: Row(
                      children: [
                        Text(
                          seasonLabel,
                          style: const TextStyle(
                            color: SwNeutralColors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          expanded
                              ? Icons.keyboard_arrow_up
                              : Icons.keyboard_arrow_down,
                          color: SwNeutralColors.white,
                        ),
                        const Spacer(),
                        if (loading)
                          const Padding(
                            padding: EdgeInsets.only(right: 12),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        Text(
                          '$watchedInSeason/$total',
                          style: const TextStyle(
                            color: SwNeutralColors.gray300,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 12),
                        if (seasonNotStarted)
                          SwReleaseCountdownBadge(
                            daysUntil: firstSeasonRelease?.daysUntil,
                            airDate: firstSeasonRelease?.airDate,
                          )
                        else
                          SwEpisodeCheckButton(
                            size: 36,
                            watchCount: complete ? 1 : 0,
                            onTap: () {
                              final pairs = [
                                for (final e in releasedEps)
                                  (e.seasonNumber, e.episodeNumber),
                              ];
                              notifier.toggleEpisodesBatch(
                                targetId,
                                pairs,
                                mediaIfNew: widget.media,
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                  ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(6),
                    ),
                    child: LinearProgressIndicator(
                      value: seasonFraction,
                      minHeight: 3,
                      backgroundColor: SwSurfaceColors.progressTrack,
                      color: complete
                          ? SwBrandColors.watchedGreen
                          : SwBrandColors.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            for (final ep in seasonEpisodes)
              _EpisodeRow(
                episode: ep,
                releaseInfo: releaseMap[WatchedItemModel.episodeKey(
                      ep.seasonNumber,
                      ep.episodeNumber,
                    )] ??
                    const EpisodeReleaseInfo(isUnreleased: false),
                watchCount:
                    item?.episodeWatchCount(ep.seasonNumber, ep.episodeNumber) ??
                        0,
                onCheckTap: () async {
                  final count =
                      item?.episodeWatchCount(ep.seasonNumber, ep.episodeNumber) ??
                          0;
                  if (count == 0) {
                    // Encontra episódios anteriores já lançados e ainda NÃO assistidos
                    // seguindo a ordem exibida das temporadas (suporta episode groups).
                    final unwatchedAbove = <(int, int)>[];
                    if (sNum == 0) {
                      for (final prev in seasonEpisodes) {
                        if (prev.id == ep.id) break;
                        if (prev.episodeNumber >= ep.episodeNumber &&
                            prev.seasonNumber == ep.seasonNumber) {
                          break;
                        }
                        if ((item?.episodeWatchCount(
                                  prev.seasonNumber,
                                  prev.episodeNumber,
                                ) ??
                                0) ==
                            0) {
                          unwatchedAbove.add(
                            (prev.seasonNumber, prev.episodeNumber),
                          );
                        }
                      }
                    } else {
                      var reached = false;
                      for (final s in orderedDisplaySeasons) {
                        if (s.seasonNumber <= 0 || reached) continue;
                        final prevSeasonDetailed =
                            _loadedSeasons.containsKey(s.seasonNumber) ||
                                s.episodes.isNotEmpty;
                        for (final prevEp in _effectiveEpisodesForSeason(s)) {
                          if (s.seasonNumber == sNum &&
                              prevEp.seasonNumber == ep.seasonNumber &&
                              prevEp.episodeNumber == ep.episodeNumber) {
                            reached = true;
                            break;
                          }
                          final prevRel = swEvaluateEpisodeRelease(
                            seasonNumber: prevEp.seasonNumber,
                            episodeNumber: prevEp.episodeNumber,
                            episodeAirDate: prevEp.airDate,
                            seasonAirDate: s.airDate,
                            showReleaseDate: widget.media.releaseDate,
                            showStatus: widget.media.status,
                            lastEpisodeToAir: widget.media.lastEpisodeToAir,
                            nextEpisodeToAir: widget.media.nextEpisodeToAir,
                            hasDetailedAirDate: prevSeasonDetailed,
                          );
                          if (prevRel.isUnreleased) continue;
                          if ((item?.episodeWatchCount(
                                    prevEp.seasonNumber,
                                    prevEp.episodeNumber,
                                  ) ??
                                  0) ==
                              0) {
                            unwatchedAbove.add(
                              (prevEp.seasonNumber, prevEp.episodeNumber),
                            );
                          }
                        }
                      }
                    }

                    if (unwatchedAbove.isEmpty) {
                      await notifier.markEpisodeWatched(
                        targetId,
                        ep.seasonNumber,
                        ep.episodeNumber,
                        runtimeMinutes: ep.runtime,
                        mediaIfNew: widget.media,
                      );
                      return;
                    }

                    final choice = await showDialog<String>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Marcar todos acima?'),
                        content: Text(
                          'Existem ${unwatchedAbove.length} '
                          '${unwatchedAbove.length == 1 ? 'episódio anterior não assistido' : 'episódios anteriores não assistidos'}. '
                          'Deseja marcá-los como assistidos também?\n\n'
                          'Episódios já marcados não serão alterados.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, 'cancel'),
                            child: const Text('CANCELAR'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, 'single'),
                            child: const Text('APENAS ESTE'),
                          ),
                          ElevatedButton(
                            onPressed: () => Navigator.pop(ctx, 'all'),
                            child: const Text('MARCAR TODOS'),
                          ),
                        ],
                      ),
                    );

                    if (choice == 'single') {
                      await notifier.markEpisodeWatched(
                        targetId,
                        ep.seasonNumber,
                        ep.episodeNumber,
                        runtimeMinutes: ep.runtime,
                        mediaIfNew: widget.media,
                      );
                    } else if (choice == 'all') {
                      await notifier.markEpisodesWatchedBatch(
                        targetId,
                        [...unwatchedAbove, (ep.seasonNumber, ep.episodeNumber)],
                        mediaIfNew: widget.media,
                      );
                    }
                  } else {
                    showEpisodeStatusSheet(
                      context,
                      currentCount: count,
                      onUnwatched: () => notifier.unmarkEpisodeWatched(
                        targetId,
                        ep.seasonNumber,
                        ep.episodeNumber,
                      ),
                      onRewatch: () => notifier.rewatchEpisode(
                        targetId,
                        ep.seasonNumber,
                        ep.episodeNumber,
                      ),
                      onWatchedOnce: () => notifier.setEpisodeWatchCount(
                        targetId,
                        ep.seasonNumber,
                        ep.episodeNumber,
                        1,
                      ),
                    );
                  }
                },
              ),
        ],
      ),
    );
  }
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({
    required this.episode,
    required this.releaseInfo,
    required this.watchCount,
    required this.onCheckTap,
  });

  final EpisodeModel episode;
  final EpisodeReleaseInfo releaseInfo;
  final int watchCount;
  final VoidCallback onCheckTap;

  @override
  Widget build(BuildContext context) {
    final watched = watchCount > 0;
    final showCountdown = !watched && releaseInfo.isUnreleased;
    final stillUrl = ApiConfig.tmdbStillUrl(episode.stillPath);

    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: SwSurfaceColors.surface,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              width: 100,
              height: 58,
              child: Opacity(
                opacity: watched ? 0.55 : (showCountdown ? 0.72 : 1.0),
                child: SwPosterImage(
                  url: stillUrl,
                  fallbackIcon: Icons.play_arrow_outlined,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'T${episode.effectiveDisplaySeason.toString().padLeft(2, '0')} | '
                  'E${episode.effectiveDisplayEpisode.toString().padLeft(2, '0')}',
                  style: TextStyle(
                    color: (watched || showCountdown)
                        ? SwNeutralColors.gray400
                        : SwNeutralColors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  episode.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: watched
                        ? SwNeutralColors.gray500
                        : (showCountdown
                            ? SwNeutralColors.gray300
                            : SwNeutralColors.gray200),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (showCountdown)
            SwReleaseCountdownBadge(
              daysUntil: releaseInfo.daysUntil,
              airDate: releaseInfo.airDate,
            )
          else
            SwEpisodeCheckButton(
              watchCount: watchCount,
              size: 36,
              onTap: onCheckTap,
              onLongPress: onCheckTap,
            ),
        ],
      ),
    );
  }
}

// ============================================================================
// Aba SOBRE (screenshots #48–#50)
// ============================================================================

class _AboutTab extends ConsumerWidget {
  const _AboutTab({
    required this.media,
    required this.localItem,
    required this.streamingSources,
    required this.isLoadingDetails,
    required this.detailsError,
  });

  final MediaModel media;
  final WatchedItemModel? localItem;
  final List<StreamingSourceModel> streamingSources;
  final bool isLoadingDetails;
  final String? detailsError;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final genres =
        media.genres.isNotEmpty ? media.genres : (localItem?.genres ?? const []);
    final status =
        media.status.isNotEmpty ? media.status : (localItem?.showStatus ?? '');
    final runtime = media.runtime > 0
        ? media.runtime
        : (localItem != null
            ? (media.isTvShow
                ? localItem!.episodeRuntime
                : localItem!.movieRuntime)
            : 0);
    final libraryItems =
        ref.watch(watchedListControllerProvider).valueOrNull ?? const [];
    final filteredRecommendations = media.recommendations.where((rec) {
      if (rec.id == media.id && rec.mediaType == media.mediaType) {
        return false;
      }
      final recTitle = rec.title.trim().toLowerCase();
      return !libraryItems.any(
        (i) =>
            i.mediaType == rec.mediaType &&
            (i.mediaId == rec.id ||
                (recTitle.isNotEmpty &&
                    i.title.trim().toLowerCase() == recTitle)),
      );
    }).toList();
    final starScore = media.voteAverage / 2.0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(SwSpacing.md, SwSpacing.lg, SwSpacing.md, 60),
      children: [
        if (detailsError != null)
          Container(
            margin: const EdgeInsets.only(bottom: SwSpacing.md),
            padding: const EdgeInsets.all(SwSpacing.sm),
            decoration: BoxDecoration(
              color: SwSurfaceColors.card,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: SwBrandColors.primary.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline,
                    color: SwBrandColors.primary, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    detailsError!,
                    style: const TextStyle(
                        color: SwNeutralColors.gray300, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),

        // ── Onde assistir ───────────────────────────────────────────────
        const Text(
          'Onde assistir',
          style: TextStyle(
            color: SwNeutralColors.white,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: SwSpacing.xs),
        if (streamingSources.isEmpty)
          const Text(
            'Não disponível',
            style: TextStyle(color: SwNeutralColors.gray500, fontSize: 14),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: streamingSources.map((s) {
              return Chip(
                avatar: s.fullLogoUrl.isNotEmpty
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Image.network(s.fullLogoUrl, width: 22, height: 22),
                      )
                    : const Icon(Icons.play_circle_outline,
                        color: SwBrandColors.primary, size: 18),
                label: Text(
                  s.name,
                  style: const TextStyle(
                    color: SwNeutralColors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                backgroundColor: SwSurfaceColors.cardElevated,
                side: const BorderSide(color: SwSurfaceColors.cardBorder),
              );
            }).toList(),
          ),

        const SizedBox(height: SwSpacing.lg),

        // ── Informações da série / filme ────────────────────────────────
        Text(
          media.isTvShow ? 'Informações da série' : 'Informações do filme',
          style: const TextStyle(
            color: SwNeutralColors.white,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        if (status.isNotEmpty || genres.isNotEmpty)
          Text(
            [if (status.isNotEmpty) status, ...genres].join(' • '),
            style: const TextStyle(color: SwNeutralColors.gray300, fontSize: 13),
          ),
        if (media.voteAverage > 0) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              const SwBrandIcon(size: 18),
              const SizedBox(width: 8),
              for (var i = 1; i <= 5; i++)
                Icon(
                  starScore >= i
                      ? Icons.star_rounded
                      : (starScore >= i - 0.5
                          ? Icons.star_half_rounded
                          : Icons.star_outline_rounded),
                  color: SwBrandColors.primary,
                  size: 20,
                ),
              const SizedBox(width: 8),
              Text(
                '${starScore.toStringAsFixed(1)}/5',
                style: const TextStyle(
                  color: SwNeutralColors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
        if (media.overview.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            media.overview,
            style: const TextStyle(
              color: SwNeutralColors.gray200,
              fontSize: 15,
              height: 1.5,
            ),
          ),
        ],

        // ── Botão Assistir Trailer ──────────────────────────────────────
        if (media.trailers.isNotEmpty) ...[
          const SizedBox(height: SwSpacing.md),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              final url = media.trailers.first.youtubeUrl;
              if (!isSafePublicHttpsUrl(url)) return;
              launchUrl(
                Uri.parse(url),
                mode: LaunchMode.externalApplication,
              );
            },
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: SwSurfaceColors.cardElevated,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Container(
                    width: 86,
                    height: 52,
                    decoration: BoxDecoration(
                      color: SwSurfaceColors.cardBorder,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Icon(
                      Icons.play_circle_outline,
                      color: SwNeutralColors.white,
                      size: 32,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Assistir trailer',
                          style: TextStyle(
                            color: SwNeutralColors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          media.trailers.first.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: SwNeutralColors.gray400,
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
        ],

        if (runtime > 0) ...[
          const SizedBox(height: SwSpacing.md),
          Row(
            children: [
              const Icon(Icons.schedule, color: SwNeutralColors.gray400, size: 18),
              const SizedBox(width: 6),
              Text(
                '$runtime min',
                style: const TextStyle(color: SwNeutralColors.gray200, fontSize: 14),
              ),
            ],
          ),
        ],

        // ── Elenco ──────────────────────────────────────────────────────
        if (media.cast.isNotEmpty) ...[
          const SizedBox(height: SwSpacing.lg),
          const Text(
            'Elenco',
            style: TextStyle(
              color: SwNeutralColors.white,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: SwSpacing.sm),
          SizedBox(
            height: 196,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: media.cast.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, i) {
                final c = media.cast[i];
                return SizedBox(
                  width: 118,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: SwPosterImage(
                            url: c.fullProfileUrl,
                            fallbackIcon: Icons.person_outline,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SwNeutralColors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        c.character,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SwNeutralColors.gray400,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],

        // ── As pessoas também assistiram ────────────────────────────────
        if (filteredRecommendations.isNotEmpty) ...[
          const SizedBox(height: SwSpacing.lg),
          const Text(
            'As pessoas também assistiram',
            style: TextStyle(
              color: SwNeutralColors.white,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: SwSpacing.sm),
          SizedBox(
            height: 165,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: filteredRecommendations.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final rec = filteredRecommendations[i];
                return SizedBox(
                  width: 110,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      SwPosterTile(
                        imageUrl: rec.fullPosterUrl,
                        semanticLabel: rec.title,
                        borderRadius: 6,
                        onTap: () => openMediaDetail(context, rec),
                      ),
                      Positioned(
                        top: 5,
                        right: 5,
                        child: _QuickAddPosterButton(
                          title: rec.title,
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(context);
                            final notifier = ref
                                .read(watchedListControllerProvider.notifier);
                            final added = await notifier.addToWatched(rec);
                            messenger
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                SnackBar(
                                  content: Text(
                                    '"${rec.title}" adicionado à lista para assistir!',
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
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],

        // ── Avaliações da comunidade ────────────────────────────────────
        if (media.isTvShow && media.voteAverage > 0) ...[
          const SizedBox(height: SwSpacing.lg),
          const Text(
            'Avaliações da comunidade',
            style: TextStyle(
              color: SwNeutralColors.white,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: SwSpacing.sm),
          SizedBox(
            height: 120,
            child: CustomPaint(
              painter: _CommunityRatingLinePainter(
                baseRating: (media.voteAverage / 2.0).clamp(1.0, 5.0),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ],

        if (isLoadingDetails)
          const Padding(
            padding: EdgeInsets.all(SwSpacing.md),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
      ],
    );
  }
}

class _CommunityRatingLinePainter extends CustomPainter {
  _CommunityRatingLinePainter({required this.baseRating});
  final double baseRating;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = SwSurfaceColors.divider
      ..strokeWidth = 1;
    final textPainter = TextPainter(textDirection: TextDirection.ltr);

    for (var i = 0; i <= 5; i++) {
      final y = size.height - (i / 5.0) * (size.height - 16) - 8;
      canvas.drawLine(Offset(20, y), Offset(size.width, y), gridPaint);
      textPainter.text = TextSpan(
        text: '$i',
        style: const TextStyle(color: SwNeutralColors.gray500, fontSize: 10),
      );
      textPainter.layout();
      textPainter.paint(canvas, Offset(2, y - 6));
    }

    final pts = <Offset>[];
    final count = 10;
    const offsets = [0.0, -0.1, 0.25, 0.05, 0.1, -0.05, 0.15, -0.2, 0.1, 0.2];
    for (var i = 0; i < count; i++) {
      final x = 28 + (i / (count - 1)) * (size.width - 36);
      final v = (baseRating + offsets[i]).clamp(0.5, 5.0);
      final y = size.height - (v / 5.0) * (size.height - 16) - 8;
      pts.add(Offset(x, y));
    }

    final linePaint = Paint()
      ..color = SwNeutralColors.gray200
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }
    canvas.drawPath(path, linePaint);

    for (var i = 0; i < pts.length; i++) {
      final color = i == 2
          ? SwBrandColors.watchedGreen
          : (i == 7 ? SwSupportColors.error : SwNeutralColors.white);
      canvas.drawCircle(pts[i], i == 2 || i == 7 ? 5 : 3.5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _CommunityRatingLinePainter oldDelegate) =>
      oldDelegate.baseRating != baseRating;
}

// ============================================================================
// Scaffold de Filme (estilo TV Time)
// ============================================================================

class _MovieDetailScaffold extends ConsumerWidget {
  const _MovieDetailScaffold({
    required this.media,
    required this.localItem,
    required this.backdropUrl,
    required this.subtitle,
    required this.scorePercent,
    required this.streamingSources,
    required this.isLoadingDetails,
    required this.detailsError,
  });

  final MediaModel media;
  final WatchedItemModel? localItem;
  final String backdropUrl;
  final String subtitle;
  final int scorePercent;
  final List<StreamingSourceModel> streamingSources;
  final bool isLoadingDetails;
  final String? detailsError;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(watchedListControllerProvider.notifier);
    final watched = localItem?.status == WatchedStatus.watched;
    final movieRelease = swEvaluateMovieRelease(
      releaseDate: media.releaseDate.isNotEmpty
          ? media.releaseDate
          : (localItem?.releaseDate ?? ''),
      status: media.status.isNotEmpty
          ? media.status
          : (localItem?.showStatus ?? ''),
    );
    final isUnreleasedMovie = !watched && movieRelease.isUnreleased;
    String? releaseDatePtBr;
    if (movieRelease.airDate != null) {
      final dt = swParseAirDate(movieRelease.airDate!);
      if (dt != null) {
        releaseDatePtBr =
            '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
      }
    }

    final showWatchlistBar =
        localItem == null || localItem!.status == WatchedStatus.wantToWatch;

    return Scaffold(
      bottomNavigationBar: showWatchlistBar
          ? _WatchlistBottomBar(media: media, localItem: localItem)
          : null,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 245,
            pinned: true,
            backgroundColor: SwSurfaceColors.background,
            leading: IconButton(
              icon: const Icon(Icons.keyboard_arrow_down, size: 32),
              onPressed: () => Navigator.of(context).pop(),
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.more_horiz, size: 28),
                onPressed: () async {
                  final target = localItem ?? await notifier.addToWatched(media);
                  if (context.mounted) {
                    showItemOptionsSheet(context, ref, target);
                  }
                },
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  SwPosterImage(url: backdropUrl, fallbackTitle: media.title),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.0, 0.4, 1.0],
                        colors: [
                          Color(0x66000000),
                          Colors.transparent,
                          Color(0xF2000000),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: SwSpacing.md,
                    right: SwSpacing.md,
                    bottom: 14,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          media.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: SwNeutralColors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                subtitle,
                                style: const TextStyle(
                                  color: SwNeutralColors.gray200,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            if (scorePercent > 0) _ScoreBadge(percent: scorePercent),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                SwSpacing.md,
                SwSpacing.md,
                SwSpacing.md,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: isUnreleasedMovie
                        ? Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: SwBrandColors.upToDateAmber
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: SwBrandColors.upToDateAmber
                                    .withValues(alpha: 0.55),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.schedule_rounded,
                                  color: SwBrandColors.upToDateAmber,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    movieRelease.daysUntil != null
                                        ? 'ESTREIA EM ${swFormatTimeUntilRelease(movieRelease.daysUntil)}${releaseDatePtBr != null ? ' • $releaseDatePtBr' : ''}'
                                        : 'ESTREIA EM BREVE',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: SwBrandColors.upToDateAmber,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.3,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: watched
                                  ? SwBrandColors.watchedGreen
                                  : SwBrandColors.primary,
                              foregroundColor: watched
                                  ? SwNeutralColors.white
                                  : SwNeutralColors.black,
                            ),
                            onPressed: () async {
                              final target = localItem ??
                                  await notifier.addToWatched(media);
                              await notifier.toggleStatus(target.id);
                            },
                            icon: Icon(
                              watched
                                  ? Icons.check
                                  : Icons.check_circle_outline,
                            ),
                            label: Text(
                              watched
                                  ? (localItem!.watchCount >= 2
                                      ? 'ASSISTIDO ×${localItem!.watchCount}'
                                      : 'ASSISTIDO')
                                  : 'MARCAR ASSISTIDO',
                            ),
                          ),
                  ),
                  if (watched && localItem != null) ...[
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () =>
                          notifier.incrementMovieRewatch(localItem!.id),
                      child: const Text('+1'),
                    ),
                  ],
                  const SizedBox(width: 8),
                  if (watched || localItem?.isFavorite == true)
                    IconButton(
                      tooltip: 'Favorito',
                      icon: Icon(
                        localItem?.isFavorite == true
                            ? Icons.favorite
                            : Icons.favorite_border,
                        color: localItem?.isFavorite == true
                            ? SwSupportColors.error
                            : SwNeutralColors.white,
                      ),
                      onPressed: () async {
                        final target =
                            localItem ?? await notifier.addToWatched(media);
                        await notifier.toggleFavorite(target.id);
                      },
                    ),
                  IconButton(
                    tooltip: 'Adicionar à lista',
                    icon: const Icon(Icons.playlist_add),
                    onPressed: () async {
                      final target =
                          localItem ?? await notifier.addToWatched(media);
                      if (context.mounted) {
                        showCustomListPickerSheet(
                          context,
                          ref,
                          target.id,
                          target.title,
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          SliverFillRemaining(
            hasScrollBody: true,
            child: _AboutTab(
              media: media,
              localItem: localItem,
              streamingSources: streamingSources,
              isLoadingDetails: isLoadingDetails,
              detailsError: detailsError,
            ),
          ),
        ],
      ),
    );
  }
}

/// Box compacta "+" no canto superior direito do pôster de recomendação.
class _QuickAddPosterButton extends StatelessWidget {
  const _QuickAddPosterButton({
    required this.title,
    required this.onPressed,
  });

  final String title;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Adicionar $title para assistir',
      child: Material(
        color: const Color(0xB8070D14),
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: SwBrandColors.primary, width: 1.8),
          borderRadius: BorderRadius.circular(5),
        ),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(5),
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
    );
  }
}

/// Barra fixa inferior exibida quando o título ainda não está na lista
/// ou está apenas em "Assistir a seguir" (ainda não assistido/iniciado).
class _WatchlistBottomBar extends ConsumerWidget {
  const _WatchlistBottomBar({
    required this.media,
    required this.localItem,
  });

  final MediaModel media;
  final WatchedItemModel? localItem;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queued = localItem != null;

    return Container(
      decoration: const BoxDecoration(
        color: SwSurfaceColors.surface,
        border: Border(
          top: BorderSide(color: SwSurfaceColors.divider, width: 1),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SwSpacing.md,
            vertical: SwSpacing.sm,
          ),
          child: SizedBox(
            height: 48,
            width: double.infinity,
            child: queued
                ? OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: SwSupportColors.error,
                      side: const BorderSide(
                        color: SwSupportColors.error,
                        width: 1.5,
                      ),
                    ),
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final notifier =
                          ref.read(watchedListControllerProvider.notifier);
                      await notifier.removeFromWatched(localItem!.id);
                      messenger
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text('"${media.title}" removido da lista'),
                            duration: const Duration(seconds: 3),
                            action: SnackBarAction(
                              label: 'DESFAZER',
                              textColor: SwBrandColors.primary,
                              onPressed: () => notifier.addToWatched(media),
                            ),
                          ),
                        );
                    },
                    icon: const Icon(Icons.remove_circle_outline, size: 22),
                    label: const Text(
                      'REMOVER DA LISTA',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                      ),
                    ),
                  )
                : ElevatedButton.icon(
                    onPressed: () async {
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
                    icon: const Icon(Icons.add_rounded, size: 22),
                    label: const Text(
                      'ADICIONAR À LISTA PARA ASSISTIR',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
