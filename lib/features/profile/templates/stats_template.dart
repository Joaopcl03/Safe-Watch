import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safe_watch/core/theme/theme.dart';
import 'package:safe_watch/features/profile/controllers/user_profile_controller.dart';
import 'package:safe_watch/features/profile/models/stats_calculator.dart';
import 'package:safe_watch/features/profile/models/user_profile_model.dart';
import 'package:safe_watch/features/watched_list/controllers/watched_list_controller.dart';

// ============================================================================
// Safe Watch — Estatísticas (screenshots #14–#30)
// ============================================================================

class StatsTemplate extends ConsumerWidget {
  const StatsTemplate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile =
        ref.watch(userProfileControllerProvider).valueOrNull ?? const UserProfileModel();
    final items =
        ref.watch(watchedListControllerProvider).valueOrNull ?? const [];
    final stats = StatsCalculator.compute(items: items, profile: profile);

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.chevron_left, size: 32),
            onPressed: () => Navigator.pop(context),
          ),
          title: const Text('Estatísticas'),
          bottom: const TabBar(
            indicatorWeight: 3,
            tabs: [
              Tab(text: 'SÉRIES'),
              Tab(text: 'FILMES'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _SeriesStatsTab(stats: stats, profile: profile),
            _MoviesStatsTab(stats: stats, profile: profile),
          ],
        ),
      ),
    );
  }
}

class _SeriesStatsTab extends StatelessWidget {
  const _SeriesStatsTab({required this.stats, required this.profile});

  final SafeWatchStats stats;
  final UserProfileModel profile;

  @override
  Widget build(BuildContext context) {
    final (months, days, hours) =
        StatsCalculator.splitDuration(stats.tvTotalMinutes);
    final ratings = profile.ratingsSummary;
    final catchUpStr = stats.tvCatchUpDate != null
        ? '${stats.tvCatchUpDate!.year}-'
            '${stats.tvCatchUpDate!.month.toString().padLeft(2, '0')}-'
            '${stats.tvCatchUpDate!.day.toString().padLeft(2, '0')}'
        : '—';

    return ListView(
      padding: const EdgeInsets.all(SwSpacing.sm),
      children: [
        _StatsPanel(
          title: 'Tempo gasto assistindo episódios',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DurationInline(months: months, days: days, hours: hours),
              const SizedBox(height: 6),
              Text(
                '${stats.tvHoursLast7Days} HORAS NOS ÚLTIMOS 7 DIAS',
                style: const TextStyle(
                  color: SwNeutralColors.gray300,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        _StatsPanel(
          title: 'Tempo gasto assistindo episódios',
          child: _WeeklyBarChart(
            points: stats.tvWeeklyHours,
            yLabel: 'HORAS',
            footerLabel: 'POR SEMANA',
          ),
        ),
        _StatsPanel(
          title: 'Total de episódios assistidos',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                StatsCalculator.formatNumber(stats.tvEpisodesWatched),
                style: _bigNumberStyle,
              ),
              const SizedBox(height: 4),
              Text(
                '${stats.tvEpisodesLast7Days} NOS ÚLTIMOS 7 DIAS',
                style: _subStyle,
              ),
            ],
          ),
        ),
        _StatsPanel(
          title: 'Episódios assistidos',
          child: _WeeklyBarChart(
            points: stats.tvWeeklyEpisodes,
            yLabel: 'EPISÓDIOS',
            footerLabel: 'POR SEMANA',
          ),
        ),
        if (stats.topMarathons.isNotEmpty)
          _StatsPanel(
            title: 'Maiores maratonas',
            child: Column(
              children: [
                const Row(
                  children: [
                    Expanded(
                      child: Text('SÉRIE', style: _tableHeaderStyle),
                    ),
                    SizedBox(
                      width: 72,
                      child: Text(
                        'EPISÓDIOS',
                        textAlign: TextAlign.right,
                        style: _tableHeaderStyle,
                      ),
                    ),
                    SizedBox(
                      width: 58,
                      child: Text(
                        'HORAS',
                        textAlign: TextAlign.right,
                        style: _tableHeaderStyle,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (final m in stats.topMarathons)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            m.seriesName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                        SizedBox(
                          width: 72,
                          child: Text(
                            '${m.episodes}',
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                        SizedBox(
                          width: 58,
                          child: Text(
                            '${m.hours}',
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        _StatsPanel(
          title: 'Séries adicionadas',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                StatsCalculator.formatNumber(stats.tvSeriesAdded),
                style: _bigNumberStyle,
              ),
              const SizedBox(height: 4),
              Text(
                '${stats.tvSeriesInProduction} AINDA EM PRODUÇÃO',
                style: _subStyle,
              ),
            ],
          ),
        ),
        if (stats.topTvGenres.isNotEmpty)
          _StatsPanel(
            title: 'Principais gêneros de séries',
            child: _RankingTable(
              leftHeader: 'GÊNERO',
              rightHeader: 'SÉRIES',
              entries: stats.topTvGenres,
            ),
          ),
        if (stats.topNetworks.isNotEmpty)
          _StatsPanel(
            title: 'Principais emissoras de séries',
            child: _RankingTable(
              leftHeader: 'EMISSORA',
              rightHeader: 'SÉRIES',
              entries: stats.topNetworks,
            ),
          ),
        _StatsPanel(
          title: 'Avaliações votadas',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${ratings.tvRatingsCount}', style: _bigNumberStyle),
              const SizedBox(height: 4),
              Text('EM ${ratings.ratedTvShowsCount} SÉRIES', style: _subStyle),
            ],
          ),
        ),
        if (ratings.topEmotions.isNotEmpty)
          _StatsPanel(
            title: 'Avaliação mais votada por série',
            child: Column(
              children: [
                for (final e in ratings.topEmotions.take(5))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            e.seriesName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                        Text(
                          '${e.emotion} (x${e.count})',
                          style: const TextStyle(
                            color: SwNeutralColors.gray300,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        _StatsPanel(
          title: 'Episódios restantes',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                StatsCalculator.formatNumber(stats.tvRemainingEpisodes),
                style: _bigNumberStyle,
              ),
              const SizedBox(height: 4),
              Text('EM ${stats.tvStartedCount} SÉRIES INICIADAS', style: _subStyle),
            ],
          ),
        ),
        _StatsPanel(
          title: 'Com que velocidade você está alcançando...',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${stats.tvWeeklyPace.toStringAsFixed(2)} episódios/semana',
                style: _bigNumberStyle.copyWith(fontSize: 26),
              ),
              const SizedBox(height: 4),
              const Text(
                'COM BASE NOS EPISÓDIOS QUE VOCÊ ASSISTIU NOS ÚLTIMOS DOIS MESES',
                style: _subStyle,
              ),
            ],
          ),
        ),
        _StatsPanel(
          title: 'Tempo para assistir tudo',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                StatsCalculator.formatNumber(stats.tvRemainingHours),
                style: _bigNumberStyle,
              ),
              const SizedBox(height: 4),
              const Text('HORAS', style: _subStyle),
            ],
          ),
        ),
        _StatsPanel(
          title: 'Quando você vai alcançar seus episódios',
          child: Text(catchUpStr, style: _bigNumberStyle),
        ),
        _StatsPanel(
          title: 'Emblemas conquistados',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${profile.badges.length}', style: _bigNumberStyle),
              const SizedBox(height: 10),
              if (profile.badges.isEmpty)
                const Text(
                  'Continue assistindo para desbloquear emblemas!',
                  style: TextStyle(color: SwNeutralColors.gray500),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final b in profile.badges.take(12))
                      Chip(
                        avatar: const Icon(
                          Icons.workspace_premium,
                          color: SwBrandColors.primary,
                          size: 18,
                        ),
                        label: Text(
                          _prettyBadgeName(b),
                          style: const TextStyle(fontSize: 11),
                        ),
                        backgroundColor: SwSurfaceColors.card,
                      ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: SwSpacing.xl),
      ],
    );
  }

  static String _prettyBadgeName(String raw) {
    final parts = raw.split('-');
    if (parts.length >= 2 && int.tryParse(parts.first) != null) {
      return parts.sublist(1).join(' ');
    }
    return raw.replaceAll('-', ' ');
  }
}

class _MoviesStatsTab extends StatelessWidget {
  const _MoviesStatsTab({required this.stats, required this.profile});

  final SafeWatchStats stats;
  final UserProfileModel profile;

  @override
  Widget build(BuildContext context) {
    final (months, days, hours) =
        StatsCalculator.splitDuration(stats.movieTotalMinutes);
    final ratings = profile.ratingsSummary;
    final catchUpStr = stats.movieCatchUpDate != null
        ? '${stats.movieCatchUpDate!.year}-'
            '${stats.movieCatchUpDate!.month.toString().padLeft(2, '0')}-'
            '${stats.movieCatchUpDate!.day.toString().padLeft(2, '0')}'
        : '—';

    return ListView(
      padding: const EdgeInsets.all(SwSpacing.sm),
      children: [
        _StatsPanel(
          title: 'Tempo total assistindo filmes',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DurationInline(months: months, days: days, hours: hours),
              const SizedBox(height: 6),
              Text(
                '${stats.movieHoursLast7Days} HORAS NOS ÚLTIMOS 7 DIAS',
                style: _subStyle,
              ),
            ],
          ),
        ),
        _StatsPanel(
          title: 'Tempo total assistindo filmes',
          child: _WeeklyBarChart(
            points: stats.movieWeeklyHours,
            yLabel: 'HORAS',
            footerLabel: 'POR SEMANA',
          ),
        ),
        _StatsPanel(
          title: 'Total de filmes assistidos',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                StatsCalculator.formatNumber(stats.movieWatchedCount),
                style: _bigNumberStyle,
              ),
              const SizedBox(height: 4),
              Text(
                '${stats.movieWatchedLast7Days} NOS ÚLTIMOS 7 DIAS',
                style: _subStyle,
              ),
            ],
          ),
        ),
        _StatsPanel(
          title: 'Filmes assistidos',
          child: _WeeklyBarChart(
            points: stats.movieWeeklyCount,
            yLabel: 'FILMES',
            footerLabel: 'POR SEMANA',
          ),
        ),
        _StatsPanel(
          title: 'Adicionou filmes',
          child: Text(
            StatsCalculator.formatNumber(stats.movieAddedCount),
            style: _bigNumberStyle,
          ),
        ),
        if (stats.topMovieGenres.isNotEmpty)
          _StatsPanel(
            title: 'Principais gêneros de filmes',
            child: _RankingTable(
              leftHeader: 'GÊNERO',
              rightHeader: 'FILMES',
              entries: stats.topMovieGenres,
            ),
          ),
        _StatsPanel(
          title: 'Avaliações votadas',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${ratings.movieRatingsCount}', style: _bigNumberStyle),
              const SizedBox(height: 4),
              Text('EM ${ratings.ratedMoviesCount} FILMES', style: _subStyle),
            ],
          ),
        ),
        _StatsPanel(
          title: 'Votos em personagens',
          child: Text('${ratings.characterVotesCount}', style: _bigNumberStyle),
        ),
        _StatsPanel(
          title: 'Filmes restantes',
          child: Text(
            StatsCalculator.formatNumber(stats.movieRemainingCount),
            style: _bigNumberStyle,
          ),
        ),
        _StatsPanel(
          title: 'Com que velocidade você está alcançando...',
          child: Text(
            '${stats.movieWeeklyPace.toStringAsFixed(2)} filmes/semana',
            style: _bigNumberStyle.copyWith(fontSize: 24),
          ),
        ),
        _StatsPanel(
          title: 'Tempo para assistir tudo',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                StatsCalculator.formatNumber(stats.movieRemainingHours),
                style: _bigNumberStyle,
              ),
              const SizedBox(height: 4),
              const Text('HORAS', style: _subStyle),
            ],
          ),
        ),
        _StatsPanel(
          title: 'Quando você vai alcançar seus filmes',
          child: Text(catchUpStr, style: _bigNumberStyle),
        ),
        const SizedBox(height: SwSpacing.xl),
      ],
    );
  }
}

const TextStyle _bigNumberStyle = TextStyle(
  color: SwNeutralColors.white,
  fontSize: 32,
  fontWeight: FontWeight.w800,
);

const TextStyle _subStyle = TextStyle(
  color: SwNeutralColors.gray300,
  fontSize: 12,
  fontWeight: FontWeight.w600,
);

const TextStyle _tableHeaderStyle = TextStyle(
  color: SwNeutralColors.gray400,
  fontSize: 11,
  fontWeight: FontWeight.w700,
  letterSpacing: 0.5,
);

class _StatsPanel extends StatelessWidget {
  const _StatsPanel({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(SwSpacing.md),
      decoration: BoxDecoration(
        color: SwSurfaceColors.cardElevated,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: SwNeutralColors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, color: SwSurfaceColors.divider),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _DurationInline extends StatelessWidget {
  const _DurationInline({
    required this.months,
    required this.days,
    required this.hours,
  });

  final int months;
  final int days;
  final int hours;

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(
        style: const TextStyle(color: SwNeutralColors.white),
        children: [
          TextSpan(
            text: '$months ',
            style: _bigNumberStyle,
          ),
          TextSpan(
            text: months == 1 ? 'mês  ' : 'meses  ',
            style: const TextStyle(fontSize: 14, color: SwNeutralColors.gray300),
          ),
          TextSpan(text: '$days ', style: _bigNumberStyle),
          TextSpan(
            text: days == 1 ? 'dia  ' : 'dias  ',
            style: const TextStyle(fontSize: 14, color: SwNeutralColors.gray300),
          ),
          TextSpan(text: '$hours ', style: _bigNumberStyle),
          TextSpan(
            text: hours == 1 ? 'hora' : 'horas',
            style: const TextStyle(fontSize: 14, color: SwNeutralColors.gray300),
          ),
        ],
      ),
    );
  }
}

class _WeeklyBarChart extends StatelessWidget {
  const _WeeklyBarChart({
    required this.points,
    required this.yLabel,
    required this.footerLabel,
  });

  final List<WeeklyBarPoint> points;
  final String yLabel;
  final String footerLabel;

  @override
  Widget build(BuildContext context) {
    final maxVal = points.fold<int>(
      1,
      (prev, p) => p.value > prev ? p.value : prev,
    );

    return Column(
      children: [
        SizedBox(
          height: 130,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              RotatedBox(
                quarterTurns: 3,
                child: Text(
                  yLabel,
                  style: const TextStyle(
                    color: SwNeutralColors.gray500,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final p in points)
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              '${p.value}',
                              style: const TextStyle(
                                color: SwNeutralColors.gray300,
                                fontSize: 10,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Container(
                              height: p.value > 0
                                  ? (p.value / maxVal * 76).clamp(4.0, 76.0)
                                  : 2,
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              decoration: BoxDecoration(
                                color: p.value > 0
                                    ? SwNeutralColors.gray400
                                    : SwSurfaceColors.divider,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              p.weekLabel,
                              style: const TextStyle(
                                color: SwNeutralColors.gray500,
                                fontSize: 10,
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
        ),
        const SizedBox(height: 10),
        Text(
          footerLabel,
          style: const TextStyle(
            color: SwNeutralColors.gray300,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _RankingTable extends StatelessWidget {
  const _RankingTable({
    required this.leftHeader,
    required this.rightHeader,
    required this.entries,
  });

  final String leftHeader;
  final String rightHeader;
  final List<RankingEntry> entries;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: Text(leftHeader, style: _tableHeaderStyle)),
            Text(rightHeader, style: _tableHeaderStyle),
          ],
        ),
        const SizedBox(height: 10),
        for (final e in entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    e.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
                Text(
                  '${e.count}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
