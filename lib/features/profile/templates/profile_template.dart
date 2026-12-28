import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safe_watch/core/routes/app_route.dart';
import 'package:safe_watch/core/theme/theme.dart';
import 'package:safe_watch/features/profile/controllers/custom_lists_controller.dart';
import 'package:safe_watch/features/profile/controllers/google_drive_sync_controller.dart';
import 'package:safe_watch/features/profile/controllers/user_profile_controller.dart';
import 'package:safe_watch/features/profile/models/custom_list_model.dart';
import 'package:safe_watch/features/profile/models/stats_calculator.dart';
import 'package:safe_watch/features/profile/models/user_profile_model.dart';
import 'package:safe_watch/features/reading/controllers/reading_library_controller.dart';
import 'package:safe_watch/features/search/models/media_model.dart';
import 'package:safe_watch/features/watched_list/controllers/watched_list_controller.dart';
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';
import 'package:safe_watch/shared/widgets/sw_brand_widgets.dart';
import 'package:safe_watch/shared/widgets/sw_media_widgets.dart';

// ============================================================================
// Safe Watch — Profile Template (estilo TV Time, screenshots #07–#12)
// ============================================================================

class ProfileTemplate extends ConsumerWidget {
  const ProfileTemplate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile =
        ref.watch(userProfileControllerProvider).valueOrNull ?? const UserProfileModel();
    final items =
        ref.watch(watchedListControllerProvider).valueOrNull ?? const [];
    final customLists =
        ref.watch(customListsControllerProvider).valueOrNull ?? const [];
    final readingItems =
        ref.watch(readingLibraryControllerProvider).valueOrNull ?? const [];

    final stats = StatsCalculator.compute(
      items: items,
      profile: profile,
      readingItems: readingItems,
    );
    final series = items.where((i) => i.mediaType == MediaType.tv).toList();
    final movies = items.where((i) => i.mediaType == MediaType.movie).toList();
    final favSeries = series.where((i) => i.isFavorite).toList();
    final favMovies = movies.where((i) => i.isFavorite).toList();

    final coverUrl = profile.coverUrl.isNotEmpty
        ? profile.coverUrl
        : (series.isNotEmpty
            ? (series.first.effectiveBackdropUrl.isNotEmpty
                ? series.first.effectiveBackdropUrl
                : series.first.effectivePosterUrl)
            : '');

    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          _ProfileHeader(profile: profile, coverUrl: coverUrl),

          // ── Estatísticas ─────────────────────────────────────
          SwSectionHeader(
            title: 'Estatísticas',
            onTap: () => context.push(SwRoutes.profileStats),
          ),
          _StatsCarousel(stats: stats),

          // ── Listas ───────────────────────────────────────────
          SwSectionHeader(
            title: 'Listas',
            onTap: () => context.push(SwRoutes.profileLists),
          ),
          _ListsCarousel(lists: customLists, allItems: items),

          // ── Séries ───────────────────────────────────────────
          SwSectionHeader(
            title: 'Séries',
            onTap: () => context.push(
              '${SwRoutes.profileLibrary}?type=tv&favorites=false',
            ),
          ),
          _PosterShelf(items: series, emptyMessage: 'Nenhuma série adicionada'),

          // ── Séries favoritas ─────────────────────────────────
          SwSectionHeader(
            leading: Container(
              width: 28,
              height: 28,
              decoration: const BoxDecoration(
                color: SwSupportColors.error,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.favorite,
                color: SwNeutralColors.white,
                size: 16,
              ),
            ),
            title: 'Séries favoritas',
            onTap: () => context.push(
              '${SwRoutes.profileLibrary}?type=tv&favorites=true',
            ),
          ),
          _PosterShelf(
            items: favSeries,
            emptyMessage: 'Marque suas séries favoritas pelo menu •••',
          ),

          // ── Filmes ───────────────────────────────────────────
          SwSectionHeader(
            title: 'Filmes',
            onTap: () => context.push(
              '${SwRoutes.profileLibrary}?type=movie&favorites=false',
            ),
          ),
          _PosterShelf(items: movies, emptyMessage: 'Nenhum filme adicionado'),

          // ── Filmes favoritos ─────────────────────────────────
          SwSectionHeader(
            leading: Container(
              width: 28,
              height: 28,
              decoration: const BoxDecoration(
                color: SwSupportColors.error,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.favorite,
                color: SwNeutralColors.white,
                size: 16,
              ),
            ),
            title: 'Filmes favoritos',
            onTap: () => context.push(
              '${SwRoutes.profileLibrary}?type=movie&favorites=true',
            ),
          ),
          _PosterShelf(
            items: favMovies,
            emptyMessage: 'Marque seus filmes favoritos pelo menu •••',
          ),

          const SizedBox(height: SwSpacing.xl),
          const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwBrandWordmark(height: 18),
                SizedBox(height: 4),
                Text(
                  'v1.0.0',
                  style: TextStyle(color: SwNeutralColors.gray600, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(height: SwSpacing.lg),
        ],
      ),
    );
  }
}

class _ProfileHeader extends ConsumerWidget {
  const _ProfileHeader({required this.profile, required this.coverUrl});

  final UserProfileModel profile;
  final String coverUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final topInset = MediaQuery.paddingOf(context).top;
    final name = profile.displayName.isNotEmpty ? profile.displayName : 'Usuário';

    return SizedBox(
      height: 230 + topInset,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (coverUrl.isNotEmpty)
            ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
              child: SwPosterImage(url: coverUrl),
            )
          else
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF0E3A58), Color(0xFF070D14)],
                ),
              ),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x55000000), Color(0xEE000000)],
              ),
            ),
          ),

          // Barra superior: sino amarelo + •••
          Positioned(
            top: topInset + SwSpacing.xs,
            left: SwSpacing.sm,
            right: SwSpacing.xs,
            child: Row(
              children: [
                Material(
                  color: SwBrandColors.primary,
                  shape: const CircleBorder(),
                  child: IconButton(
                    tooltip: 'Notificações',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.notifications_none,
                      color: Color(0xFF05131E),
                    ),
                    onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Nenhuma notificação no momento'),
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Mais opções',
                  icon: const Icon(
                    Icons.more_horiz,
                    color: SwNeutralColors.white,
                    size: 32,
                  ),
                  onPressed: () => _showProfileMenuSheet(context, ref, profile),
                ),
              ],
            ),
          ),

          // Avatar + nome + EDITAR
          Positioned(
            left: SwSpacing.md,
            right: SwSpacing.md,
            bottom: SwSpacing.lg,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: const BoxDecoration(
                    color: SwNeutralColors.white,
                    shape: BoxShape.circle,
                  ),
                  child: CircleAvatar(
                    radius: 36,
                    backgroundColor: SwSurfaceColors.card,
                    backgroundImage: profile.avatarUrl.isNotEmpty
                        ? NetworkImage(profile.avatarUrl)
                        : null,
                    child: profile.avatarUrl.isEmpty
                        ? Text(
                            name[0].toUpperCase(),
                            style: const TextStyle(
                              color: SwBrandColors.primary,
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                            ),
                          )
                        : null,
                  ),
                ),
                const SizedBox(width: SwSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SwNeutralColors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: 30,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            side: const BorderSide(
                              color: SwNeutralColors.white,
                              width: 1.5,
                            ),
                          ),
                          onPressed: () => context.push(SwRoutes.profileEdit),
                          child: const Text(
                            'EDITAR',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatsCarousel extends StatelessWidget {
  const _StatsCarousel({required this.stats});
  final SafeWatchStats stats;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 120,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: SwSpacing.sm),
        children: [
          _StatCard(
            icon: Icons.tv_outlined,
            title: 'Tempo vendo TV',
            child: _DurationValue(minutes: stats.tvTotalMinutes),
          ),
          _StatCard(
            icon: Icons.tv_outlined,
            title: 'Episódios assistidos',
            child: _BigNumber(value: stats.tvEpisodesWatched),
          ),
          _StatCard(
            icon: Icons.movie_creation_outlined,
            title: 'Tempo vendo filmes',
            child: _DurationValue(minutes: stats.movieTotalMinutes),
          ),
          _StatCard(
            icon: Icons.movie_creation_outlined,
            title: 'Filmes assistidos',
            child: _BigNumber(value: stats.movieWatchedCount),
          ),
          _StatCard(
            icon: Icons.menu_book_outlined,
            title: 'Capítulos lidos',
            child: _BigNumber(value: stats.reading.totalChaptersRead),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.title,
    required this.child,
  });

  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => context.push(SwRoutes.profileStats),
      child: Container(
        width: 236,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          border: Border.all(color: SwSurfaceColors.cardBorder),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          children: [
            SizedBox(
              height: 44,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: SwNeutralColors.white, size: 20),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SwNeutralColors.white,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: SwSurfaceColors.cardBorder),
            Expanded(child: Center(child: child)),
          ],
        ),
      ),
    );
  }
}

class _BigNumber extends StatelessWidget {
  const _BigNumber({required this.value});
  final int value;

  @override
  Widget build(BuildContext context) {
    return Text(
      StatsCalculator.formatNumber(value),
      style: const TextStyle(
        color: SwNeutralColors.white,
        fontSize: 24,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _DurationValue extends StatelessWidget {
  const _DurationValue({required this.minutes});
  final int minutes;

  @override
  Widget build(BuildContext context) {
    final (months, days, hours) = StatsCalculator.splitDuration(minutes);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _DurationPart(value: months, label: months == 1 ? 'MÊS' : 'MESES'),
        _DurationPart(value: days, label: days == 1 ? 'DIA' : 'DIAS'),
        _DurationPart(value: hours, label: hours == 1 ? 'HORA' : 'HORAS'),
      ],
    );
  }
}

class _DurationPart extends StatelessWidget {
  const _DurationPart({required this.value, required this.label});
  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$value',
          style: const TextStyle(
            color: SwNeutralColors.white,
            fontSize: 24,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          label,
          style: const TextStyle(
            color: SwNeutralColors.gray300,
            fontSize: 10,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
          ),
        ),
      ],
    );
  }
}

class _ListsCarousel extends StatefulWidget {
  const _ListsCarousel({required this.lists, required this.allItems});

  final List<CustomListModel> lists;
  final List<WatchedItemModel> allItems;

  @override
  State<_ListsCarousel> createState() => _ListsCarouselState();
}

class _ListsCarouselState extends State<_ListsCarousel> {
  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.lists.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: SwSpacing.md),
        child: OutlinedButton.icon(
          onPressed: () => context.push(SwRoutes.profileLists),
          icon: const Icon(Icons.add),
          label: const Text('CRIAR UMA NOVA LISTA'),
        ),
      );
    }

    return Column(
      children: [
        SizedBox(
          height: 140,
          child: PageView.builder(
            controller: _controller,
            itemCount: widget.lists.length,
            onPageChanged: (page) => setState(() => _page = page),
            itemBuilder: (context, index) {
              final list = widget.lists[index];
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: SwSpacing.md),
                child: _ListCollage(list: list, allItems: widget.allItems),
              );
            },
          ),
        ),
        if (widget.lists.length > 1) ...[
          const SizedBox(height: SwSpacing.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < widget.lists.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i == _page
                        ? SwBrandColors.primary
                        : SwNeutralColors.gray600,
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _ListCollage extends StatelessWidget {
  const _ListCollage({required this.list, required this.allItems});

  final CustomListModel list;
  final List<WatchedItemModel> allItems;

  @override
  Widget build(BuildContext context) {
    final itemMap = {for (final i in allItems) i.id: i};
    final posters = <String>[];
    for (final id in list.itemIds) {
      final url = itemMap[id]?.effectivePosterUrl ?? '';
      if (url.isNotEmpty) posters.add(url);
      if (posters.length == 4) break;
    }
    if (posters.isEmpty) {
      posters.addAll(list.fallbackPosters.take(4));
    }

    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => context.push('${SwRoutes.profileLists}/${list.id}'),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (posters.isEmpty)
              const ColoredBox(color: SwSurfaceColors.card)
            else
              Row(
                children: [
                  for (final p in posters) Expanded(child: SwPosterImage(url: p)),
                ],
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xCC000000)],
                ),
              ),
            ),
            Positioned(
              left: SwSpacing.sm,
              bottom: SwSpacing.sm,
              right: SwSpacing.sm,
              child: Text(
                list.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: SwNeutralColors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  shadows: [Shadow(blurRadius: 6, color: Colors.black)],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PosterShelf extends StatelessWidget {
  const _PosterShelf({required this.items, required this.emptyMessage});

  final List<WatchedItemModel> items;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: SwSpacing.md),
        child: Text(
          emptyMessage,
          style: const TextStyle(color: SwNeutralColors.gray600, fontSize: 14),
        ),
      );
    }

    // Prioriza itens com pôster real para a vitrine do perfil.
    final sorted = [...items]..sort((a, b) {
        final ap = a.effectivePosterUrl.isNotEmpty ? 1 : 0;
        final bp = b.effectivePosterUrl.isNotEmpty ? 1 : 0;
        if (ap != bp) return bp.compareTo(ap);
        final ad = a.watchedAt ?? a.addedAt ?? DateTime(1970);
        final bd = b.watchedAt ?? b.addedAt ?? DateTime(1970);
        return bd.compareTo(ad);
      });

    final display = sorted.take(15).toList();

    return SizedBox(
      height: 165,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: SwSpacing.md),
        itemCount: display.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final item = display[index];
          return SizedBox(
            width: 110,
            child: SwPosterTile(
              imageUrl: item.effectivePosterUrl,
              semanticLabel: item.title,
              borderRadius: 6,
              onTap: () => openMediaDetail(context, item.toMedia()),
            ),
          );
        },
      ),
    );
  }
}

/// Menu `•••` do perfil (screenshot #12).
void _showProfileMenuSheet(
  BuildContext context,
  WidgetRef ref,
  UserProfileModel profile,
) {
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: SwSurfaceColors.cardElevated,
    showDragHandle: false,
    builder: (sheetContext) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
          ListTile(
            leading:
                const Icon(Icons.settings_outlined, color: SwNeutralColors.white),
            title: const Text('Configurações'),
            onTap: () {
              Navigator.pop(sheetContext);
              context.push(SwRoutes.profileSettings);
            },
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.ios_share, color: SwNeutralColors.white),
            title: const Text('Compartilhar'),
            onTap: () {
              Navigator.pop(sheetContext);
              Clipboard.setData(
                ClipboardData(
                  text: 'Confira meu perfil ${profile.displayName} no Safe Watch!',
                ),
              );
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Link do perfil copiado!'),
                ),
              );
            },
          ),
          const Divider(height: 1),
          ListTile(
            leading:
                const Icon(Icons.help_outline, color: SwNeutralColors.white),
            title: const Text('Central de ajuda'),
            onTap: () {
              Navigator.pop(sheetContext);
              showAboutDialog(
                context: context,
                applicationName: 'Safe Watch',
                applicationVersion: '1.0.0',
                applicationIcon: const SwBrandIcon(size: 48),
                children: const [
                  Text(
                    'Safe Watch — seu tracker pessoal inspirado no TV Time.\n\n'
                    'Seus dados ficam salvos na pasta privada do seu próprio Google Drive.',
                  ),
                ],
              );
            },
          ),
          const Divider(height: 1),
          if (ref.read(googleDriveSyncControllerProvider).isSignedIn)
            ListTile(
              leading: const Icon(Icons.logout, color: SwSupportColors.error),
              title: const Text(
                'Sair da conta',
                style: TextStyle(color: SwSupportColors.error),
              ),
              onTap: () async {
                Navigator.pop(sheetContext);
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Sair da conta?'),
                    content: const Text(
                      'Antes de limpar os dados deste aparelho, tentaremos enviar '
                      'suas alterações pendentes para o Google Drive.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('CANCELAR'),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: SwSupportColors.error,
                          foregroundColor: SwNeutralColors.white,
                        ),
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('SAIR'),
                      ),
                    ],
                  ),
                );
                if (ok != true) return;
                final notifier =
                    ref.read(googleDriveSyncControllerProvider.notifier);
                final signedOut = await notifier.signOutAndClearLocal();
                if (!context.mounted) return;
                if (signedOut) {
                  context.go(SwRoutes.login);
                  return;
                }
                final force = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Falha ao sincronizar'),
                    content: const Text(
                      'Não foi possível enviar suas alterações ao Google Drive. '
                      'Se você sair agora, alterações não sincronizadas serão perdidas.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('CANCELAR'),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: SwSupportColors.error,
                          foregroundColor: SwNeutralColors.white,
                        ),
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('SAIR SEM SINCRONIZAR'),
                      ),
                    ],
                  ),
                );
                if (force == true) {
                  await notifier.signOutAndClearLocal(forceOffline: true);
                  if (context.mounted) {
                    context.go(SwRoutes.login);
                  }
                }
              },
            )
          else ...[
            ListTile(
              leading: const Icon(
                Icons.cloud_upload_outlined,
                color: SwBrandColors.primary,
              ),
              title: const Text('Conectar Google Drive'),
              subtitle: const Text(
                'Proteja seus dados locais com backup privado na nuvem',
                style: TextStyle(color: SwNeutralColors.gray400, fontSize: 12),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                context.push(SwRoutes.profileSettings);
              },
            ),
            const Divider(height: 1),
            ListTile(
              leading:
                  const Icon(Icons.login_rounded, color: SwNeutralColors.gray300),
              title: const Text('Ir para tela de login'),
              subtitle: const Text(
                'Mantém todos os seus dados salvos neste aparelho',
                style: TextStyle(color: SwNeutralColors.gray400, fontSize: 12),
              ),
              onTap: () async {
                Navigator.pop(sheetContext);
                await ref
                    .read(googleDriveSyncControllerProvider.notifier)
                    .returnToLoginWithoutClearing();
                if (context.mounted) {
                  context.go(SwRoutes.login);
                }
              },
            ),
          ],
            ],
          ),
        ),
      ),
    ),
  );
}
