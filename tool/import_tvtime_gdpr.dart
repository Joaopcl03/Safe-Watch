import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Offline importer that reads a TV Time GDPR CSV export,
/// enriches series and movies via the TMDB API (reading `TMDB_API_KEY` from
/// `.env.local.json` or `.vscode/launch.json`), and writes a seed JSON file.
///
/// Usage:
///   `dart run tool/import_tvtime_gdpr.dart <gdpr_extracted_dir> [output_json_path]`
Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'Usage: dart run tool/import_tvtime_gdpr.dart <gdpr_extracted_dir> [output_json_path]',
    );
    exit(1);
  }
  final gdprDir = args[0];
  final outputPath =
      args.length > 1 ? args[1] : 'backup_pessoal/tvtime_seed.json';

  final token = _loadTmdbToken();
  if (token == null || token.isEmpty) {
    stderr.writeln(
      'ERROR: TMDB_API_KEY not found in .env.local.json or .vscode/launch.json',
    );
    exit(1);
  }
  stdout.writeln('Loaded TMDB token (${token.length} chars).');
  stdout.writeln('Reading GDPR CSVs from: $gdprDir');

  final importer = _TvTimeImporter(gdprDir: gdprDir, tmdbToken: token);
  final seed = await importer.buildSeed();

  final outFile = File(outputPath);
  await outFile.parent.create(recursive: true);
  final encoded = jsonEncode(seed);
  await outFile.writeAsString(encoded);
  stdout.writeln(
    'Wrote $outputPath (${(encoded.length / 1024).toStringAsFixed(1)} KB) '
    'with ${(seed['items'] as List).length} items and '
    '${(seed['customLists'] as List).length} custom lists.',
  );
  importer.close();
}

String? _loadTmdbToken() {
  final envFile = File('.env.local.json');
  if (envFile.existsSync()) {
    try {
      final data = jsonDecode(envFile.readAsStringSync()) as Map<String, dynamic>;
      final key = (data['TMDB_API_KEY'] as String?)?.trim();
      if (key != null && key.isNotEmpty) return key;
    } catch (_) {}
  }
  final launchFile = File('.vscode/launch.json');
  if (!launchFile.existsSync()) return null;
  final content = launchFile.readAsStringSync();
  final match =
      RegExp(r'--dart-define=TMDB_API_KEY=([^"\s]+)').firstMatch(content);
  return match?.group(1);
}

class _TvTimeImporter {
  _TvTimeImporter({required this.gdprDir, required this.tmdbToken});

  final String gdprDir;
  final String tmdbToken;
  final HttpClient _http = HttpClient()..maxConnectionsPerHost = 12;

  static const Map<int, String> _tvGenres = {
    10759: 'Ação e Aventura',
    16: 'Animação',
    35: 'Comédia',
    80: 'Crime',
    99: 'Documentário',
    18: 'Drama',
    10751: 'Família',
    10762: 'Kids',
    9648: 'Mistério',
    10763: 'Notícias',
    10764: 'Reality',
    10765: 'Ficção Científica e Fantasia',
    10766: 'Novela',
    10767: 'Talk Show',
    10768: 'Guerra e Política',
    37: 'Faroeste',
  };

  static const Map<int, String> _movieGenres = {
    28: 'Ação',
    12: 'Aventura',
    16: 'Animação',
    35: 'Comédia',
    80: 'Crime',
    99: 'Documentário',
    18: 'Drama',
    10751: 'Família',
    14: 'Fantasia',
    36: 'História',
    27: 'Terror',
    10402: 'Música',
    9648: 'Mistério',
    10749: 'Romance',
    878: 'Ficção Científica',
    10770: 'Cinema TV',
    53: 'Suspense',
    10752: 'Guerra',
    37: 'Faroeste',
  };

  static const Map<int, String> _emotionNames = {
    1: 'Happy',
    2: 'Sad',
    3: 'Wow',
    4: 'Angry',
    5: 'Confused',
    6: 'Good',
    7: 'Disappointed',
    13: 'Wow',
    18: 'Excited',
    19: 'Funny',
    28: 'Sad',
    33: 'Loved',
  };

  void close() => _http.close(force: true);

  List<Map<String, String>> _readCsv(String fileName) {
    final file = File('$gdprDir${Platform.pathSeparator}$fileName');
    if (!file.existsSync()) return const [];
    final raw = utf8.decode(file.readAsBytesSync(), allowMalformed: true);
    final rows = _parseCsv(raw);
    if (rows.isEmpty) return const [];
    final headers = rows.first;
    final out = <Map<String, String>>[];
    for (var i = 1; i < rows.length; i++) {
      final row = rows[i];
      if (row.isEmpty || (row.length == 1 && row[0].isEmpty)) continue;
      final map = <String, String>{};
      for (var j = 0; j < headers.length; j++) {
        map[headers[j]] = j < row.length ? row[j] : '';
      }
      out.add(map);
    }
    return out;
  }

  Future<Map<String, dynamic>> buildSeed() async {
    // 1. Profile
    final socialRows = _readCsv('user_social_data.csv');
    final personalRows = _readCsv('user_personal_data.csv');
    final friendRows = _readCsv('friend.csv');
    final badgeRows = _readCsv('user_badge.csv');

    String displayName = 'Usuário';
    int birthYear = 2000;
    String gender = '';
    String country = 'Brasil';
    if (socialRows.isNotEmpty) {
      final s = socialRows.first;
      if ((s['screen_name'] ?? '').isNotEmpty) displayName = s['screen_name']!;
      final bd = s['birthday'] ?? '';
      if (bd.length >= 4) birthYear = int.tryParse(bd.substring(0, 4)) ?? 1930;
      final g = (s['gender'] ?? '').toLowerCase();
      gender = g == 'male' ? 'Homem' : (g == 'female' ? 'Mulher' : g);
    }
    for (final p in personalRows) {
      if (p['name'] == 'country-code' && p['value'] == 'br') {
        country = 'Brasil';
      }
    }

    // 2. Ratings / Emotions / Character votes summary
    final tvRatingRows = _readCsv('ratings-3-prod-episode_votes.csv');
    final movieRatingRows = _readCsv('ratings-live-votes.csv');
    final ratingsV2Rows = _readCsv('ratings-v2-prod-votes.csv');
    final emotionCounts = _readCsv('tv_show_user_emotion_count.csv');
    final charVotes = _readCsv('show_character_episode_vote.csv');

    final ratedTvShows = <String>{};
    for (final r in tvRatingRows) {
      final s = r['series_name'] ?? '';
      if (s.isNotEmpty) ratedTvShows.add(s);
    }
    final ratedMovies = <String>{};
    for (final r in movieRatingRows) {
      final m = r['movie_name'] ?? '';
      if (m.isNotEmpty) ratedMovies.add(m);
    }
    for (final r in ratingsV2Rows) {
      final m = r['movie_name'] ?? '';
      final s = r['series_name'] ?? '';
      if (m.isNotEmpty) ratedMovies.add(m);
      if (s.isNotEmpty) ratedTvShows.add(s);
    }

    final topEmotions = <Map<String, dynamic>>[];
    final sortedEmotions = [...emotionCounts]
      ..sort((a, b) => (int.tryParse(b['count'] ?? '') ?? 0)
          .compareTo(int.tryParse(a['count'] ?? '') ?? 0));
    for (final e in sortedEmotions.take(10)) {
      final emotionId = int.tryParse(e['emotion_id'] ?? '') ?? 3;
      topEmotions.add({
        'seriesName': e['tv_show_name'] ?? '',
        'emotion': _emotionNames[emotionId] ?? 'Wow',
        'count': int.tryParse(e['count'] ?? '') ?? 1,
      });
    }

    // 3. Parse custom posters
    final customPostersByTvdb = <int, String>{};
    for (final row in _readCsv('users-customization-prod-data.csv')) {
      final entityType = row['entity_type'] ?? '';
      final id = int.tryParse(row['entity_id'] ?? '');
      final posterMap = row['poster'] ?? '';
      if (entityType == 'series' && id != null) {
        final urlMatch = RegExp(r'url:(\S+)').firstMatch(posterMap);
        final url = urlMatch?.group(1)?.replaceAll(']', '');
        if (url != null && url.startsWith('http')) {
          customPostersByTvdb[id] = url;
        }
      }
    }

    // 4. Parse lists-prod-lists.csv
    final listRows = _readCsv('lists-prod-lists.csv');
    final favTvdbIds = <int>{};
    final favMovieUuids = <String>{};
    final listMetaByKey = <String, Map<String, dynamic>>{};
    final customListRaw = <Map<String, dynamic>>[];

    for (final row in listRows) {
      final sKey = row['s_key'] ?? '';
      if (sKey == 'collection') {
        final listsStr = row['lists'] ?? '';
        for (final entry in _splitGoMaps(listsStr)) {
          final key = _extractGoField(entry, 's_key');
          final name = _extractGoField(entry, 'name');
          final posters = _extractGoUrlList(entry, 'posters');
          if (key != null) {
            listMetaByKey[key] = {'name': name ?? '', 'posters': posters};
          }
        }
      }
    }

    for (final row in listRows) {
      final sKey = row['s_key'] ?? '';
      if (sKey == 'collection' || sKey.isEmpty) continue;
      final objects = _splitGoMaps(row['objects'] ?? '');
      if (sKey == 'favorite-series') {
        for (final obj in objects) {
          final id = int.tryParse(_extractGoField(obj, 'id') ?? '');
          if (id != null) favTvdbIds.add(id);
        }
      } else if (sKey == 'favorite-movies') {
        for (final obj in objects) {
          final uuid = _extractGoField(obj, 'uuid');
          if (uuid != null && uuid.isNotEmpty) favMovieUuids.add(uuid);
        }
      } else {
        final meta = listMetaByKey[sKey];
        final rawName = (row['name'] ?? '').trim();
        final metaName = (meta?['name'] as String? ?? '').trim();
        final name = rawName.isNotEmpty ? rawName : metaName;
        final posters = (meta?['posters'] as List<String>?) ?? const <String>[];
        final tvdbIds = <int>[];
        final movieUuids = <String>[];
        for (final obj in objects) {
          final t = _extractGoField(obj, 'type');
          if (t == 'series') {
            final id = int.tryParse(_extractGoField(obj, 'id') ?? '');
            if (id != null) tvdbIds.add(id);
          } else if (t == 'movie') {
            final uuid = _extractGoField(obj, 'uuid');
            if (uuid != null && uuid.isNotEmpty) movieUuids.add(uuid);
          }
        }
        if (name.isNotEmpty) {
          customListRaw.add({
            'id': sKey,
            'name': name,
            'tvdbIds': tvdbIds,
            'movieUuids': movieUuids,
            'fallbackPosters': posters,
            'createdAt': row['created_at'] ?? '',
          });
        }
      }
    }

    // 5. Parse TV series from tracking-prod-records-v2.csv
    final v2Rows = _readCsv('tracking-prod-records-v2.csv');
    final showsByTvdb = <int, _ShowDraft>{};
    int baselineSeriesRuntimeSec = 0;
    int baselineMoviesRuntimeSec = 0;
    int baselineEpCount = 0;
    int baselineMovieCount = 0;
    int baselineSeriesFollowCount = 0;

    for (final row in v2Rows) {
      final key = row['key'] ?? '';
      if (key == 'tracking-stats') {
        baselineSeriesRuntimeSec =
            int.tryParse(row['total_series_runtime'] ?? '') ?? 0;
        baselineMoviesRuntimeSec =
            int.tryParse(row['total_movies_runtime'] ?? '') ?? 0;
        baselineEpCount = int.tryParse(row['ep_watch_count'] ?? '') ?? 0;
        baselineMovieCount = int.tryParse(row['movie_watch_count'] ?? '') ?? 0;
        baselineSeriesFollowCount =
            int.tryParse(row['series_follow_count'] ?? '') ?? 0;
        continue;
      }

      final tvdbId = int.tryParse(row['s_id'] ?? '');
      if (tvdbId == null || tvdbId <= 0) continue;

      final draft = showsByTvdb.putIfAbsent(
        tvdbId,
        () => _ShowDraft(
          tvdbId: tvdbId,
          name: (row['series_name'] ?? '').trim(),
        ),
      );
      if (draft.name.isEmpty && (row['series_name'] ?? '').trim().isNotEmpty) {
        draft.name = row['series_name']!.trim();
      }

      if (key.startsWith('user-series-')) {
        draft.isFollowed = row['is_followed'] == 'true';
        draft.isArchived = row['is_archived'] == 'true';
        draft.isWatchLater = row['is_for_later'] == 'true';
        final upd = row['updated_at'] ?? '';
        if (upd.isNotEmpty) draft.updatedAt = upd;
        final fol = row['followed_at'] ?? '';
        if (fol.isNotEmpty) draft.addedAt = fol;
        final recent = row['most_recent_ep_watched'] ?? '';
        if (recent.isNotEmpty) {
          final sNo = _parseGoNumber(recent, 's_no');
          final eNo = _parseGoNumber(recent, 'ep_no');
          if (sNo != null && eNo != null) {
            if (sNo > draft.lastSeason ||
                (sNo == draft.lastSeason && eNo > draft.lastEpisode)) {
              draft.lastSeason = sNo;
              draft.lastEpisode = eNo;
            }
          }
          final wDateMicros = _parseGoNumberDouble(recent, 'watch_date');
          if (wDateMicros != null && wDateMicros > 1e12) {
            final dt = DateTime.fromMicrosecondsSinceEpoch(
              wDateMicros.round(),
              isUtc: true,
            );
            draft.setLatestWatch(dt.toIso8601String());
          }
        }
      } else if (key.startsWith('watch-episode-')) {
        final sNo = int.tryParse(row['season_number'] ?? '') ??
            int.tryParse(row['s_no'] ?? '');
        final eNo = int.tryParse(row['episode_number'] ?? '') ??
            int.tryParse(row['ep_no'] ?? '');
        if (sNo != null && eNo != null) {
          final epKey = '$sNo:$eNo';
          final prev = draft.watchedEpisodes[epKey] ?? 0;
          if (prev < 1) draft.watchedEpisodes[epKey] = 1;
          final created = row['created_at'] ?? '';
          if (created.length >= 10) {
            draft.episodeWatchDates[epKey] = created.substring(0, 10);
            draft.setLatestWatch(_isoFromSpaceDate(created));
          }
          if (sNo > draft.lastSeason ||
              (sNo == draft.lastSeason && eNo > draft.lastEpisode)) {
            draft.lastSeason = sNo;
            draft.lastEpisode = eNo;
          }
        }
        final runtimeSec = int.tryParse(row['runtime'] ?? '') ?? 0;
        if (runtimeSec > 0) {
          draft.runtimeSeconds += runtimeSec;
          draft.runtimeCount++;
        }
      } else if (key.startsWith('rewatch-episode-')) {
        final sNo = int.tryParse(row['season_number'] ?? '') ??
            int.tryParse(row['s_no'] ?? '');
        final eNo = int.tryParse(row['episode_number'] ?? '') ??
            int.tryParse(row['ep_no'] ?? '');
        if (sNo != null && eNo != null) {
          final epKey = '$sNo:$eNo';
          final prev = draft.watchedEpisodes[epKey] ?? 1;
          draft.watchedEpisodes[epKey] = prev + 1;
        }
      }
    }

    // Merge followed_tv_show.csv & user_tv_show_data.csv & show_seen_episode_latest.csv
    for (final row in _readCsv('followed_tv_show.csv')) {
      final tvdbId = int.tryParse(row['tv_show_id'] ?? '');
      if (tvdbId == null || tvdbId <= 0) continue;
      final draft = showsByTvdb.putIfAbsent(
        tvdbId,
        () => _ShowDraft(tvdbId: tvdbId, name: (row['tv_show_name'] ?? '').trim()),
      );
      if (draft.name.isEmpty) draft.name = (row['tv_show_name'] ?? '').trim();
      draft.isFollowed = true;
      if (row['archived'] == '1') draft.isArchived = true;
      final ca = row['created_at'] ?? '';
      if (draft.addedAt.isEmpty && ca.isNotEmpty) draft.addedAt = _isoFromSpaceDate(ca);
    }

    for (final row in _readCsv('user_tv_show_data.csv')) {
      final tvdbId = int.tryParse(row['tv_show_id'] ?? '');
      if (tvdbId == null || tvdbId <= 0) continue;
      final draft = showsByTvdb.putIfAbsent(
        tvdbId,
        () => _ShowDraft(tvdbId: tvdbId, name: (row['tv_show_name'] ?? '').trim()),
      );
      if (draft.name.isEmpty) draft.name = (row['tv_show_name'] ?? '').trim();
      if (row['is_followed'] == '1') draft.isFollowed = true;
      if (row['is_favorited'] == '1') draft.isFavorite = true;
      draft.nbEpisodesSeen = int.tryParse(row['nb_episodes_seen'] ?? '') ?? 0;
    }

    for (final row in _readCsv('show_seen_episode_latest.csv')) {
      final tvdbId = int.tryParse(row['tv_show_id'] ?? '');
      if (tvdbId == null || tvdbId <= 0) continue;
      final draft = showsByTvdb[tvdbId];
      if (draft != null) {
        final ua = row['updated_at'] ?? '';
        if (ua.isNotEmpty) draft.setLatestWatch(_isoFromSpaceDate(ua));
      }
    }

    // Apply favorite & custom poster flags
    for (final tvdbId in favTvdbIds) {
      showsByTvdb[tvdbId]?.isFavorite = true;
    }
    for (final entry in customPostersByTvdb.entries) {
      showsByTvdb[entry.key]?.customPosterUrl = entry.value;
    }

    // Keep followed, started, favorited, or in custom lists
    final urgentTvdbIds = <int>{
      for (final l in customListRaw) ...(l['tvdbIds'] as List<int>),
    };
    final activeShows = showsByTvdb.values
        .where((s) =>
            s.name.isNotEmpty &&
            (s.isFollowed ||
                s.watchedEpisodes.isNotEmpty ||
                s.nbEpisodesSeen > 0 ||
                s.isFavorite ||
                urgentTvdbIds.contains(s.tvdbId)))
        .toList();

    stdout.writeln('Parsed ${activeShows.length} active TV series.');

    // 6. Parse Movies from tracking-prod-records.csv
    final v1Rows = _readCsv('tracking-prod-records.csv');
    final moviesByUuid = <String, _MovieDraft>{};
    for (final row in v1Rows) {
      if (row['entity_type'] != 'movie') continue;
      final uuid = (row['uuid'] ?? '').trim();
      if (uuid.isEmpty) continue;
      final type = row['type'] ?? '';
      final name = (row['movie_name'] ?? '').trim();
      final draft = moviesByUuid.putIfAbsent(
        uuid,
        () => _MovieDraft(uuid: uuid, name: name),
      );
      if (draft.name.isEmpty && name.isNotEmpty) draft.name = name;

      final rel = row['release_date'] ?? '';
      if (rel.isNotEmpty && !rel.startsWith('0001-')) {
        draft.releaseDate = rel.substring(0, rel.length >= 10 ? 10 : rel.length);
      }
      final rt = int.tryParse(row['runtime'] ?? '') ?? 0;
      if (rt > 0) draft.runtimeSeconds = rt;

      final created = row['created_at'] ?? '';
      if (type == 'follow') {
        if (created.isNotEmpty) draft.addedAt = _isoFromSpaceDate(created);
      } else if (type == 'watch') {
        draft.watched = true;
        final wd = row['watch_date'] ?? '';
        final ts = wd.isNotEmpty && !wd.startsWith('0001-') ? wd : created;
        if (ts.isNotEmpty) draft.watchedAt = _isoFromSpaceDate(ts);
        final rc = int.tryParse(row['rewatch_count'] ?? '') ?? 0;
        if (rc > draft.rewatchCount) draft.rewatchCount = rc;
      } else if (type == 'rewatch') {
        draft.rewatchCount++;
        draft.watched = true;
      } else if (type == 'rewatch_count') {
        final wc = int.tryParse(row['watch_count'] ?? '') ?? 0;
        if (wc > draft.watchCountOverride) draft.watchCountOverride = wc;
      } else if (type == 'towatch') {
        draft.inToWatch = true;
        if (draft.addedAt.isEmpty && created.isNotEmpty) {
          draft.addedAt = _isoFromSpaceDate(created);
        }
      }
    }
    for (final uuid in favMovieUuids) {
      moviesByUuid[uuid]?.isFavorite = true;
    }
    final activeMovies = moviesByUuid.values
        .where((m) => m.name.isNotEmpty && (m.watched || m.inToWatch || m.isFavorite))
        .toList();
    stdout.writeln('Parsed ${activeMovies.length} movies.');

    // 7. Preflight TMDB check; if unavailable, fall back to TVMaze for top 120 priority shows.
    final tmdbOk = await _checkTmdbAvailable();
    if (tmdbOk) {
      stdout.writeln('TMDB API available. Enriching TV series via TMDB...');
      var tvResolved = 0;
      var tvDetailsFetched = 0;
      await _runPool<List<_ShowDraft>, void>(
        _chunk(activeShows, 1),
        concurrency: 14,
        task: (chunk) async {
          final show = chunk.first;
          await _enrichShow(show);
          if (show.tmdbId != null) tvResolved++;
        },
        onProgress: (done, total) {
          if (done % 100 == 0 || done == total) {
            stdout.writeln('  TV find: $done/$total (resolved: $tvResolved)');
          }
        },
      );

      final showsForDetails = activeShows
          .where((s) => s.tmdbId != null)
          .toList()
        ..sort((a, b) => _showPriority(b, urgentTvdbIds)
            .compareTo(_showPriority(a, urgentTvdbIds)));

      final detailTargets = showsForDetails.take(400).toList();
      stdout.writeln(
          'Fetching full TMDB details for ${detailTargets.length} priority TV series...');
      await _runPool<List<_ShowDraft>, void>(
        _chunk(detailTargets, 1),
        concurrency: 14,
        task: (chunk) async {
          if (await _enrichShowDetails(chunk.first)) tvDetailsFetched++;
        },
        onProgress: (done, total) {
          if (done % 100 == 0 || done == total) {
            stdout.writeln('  TV details: $done/$total (ok: $tvDetailsFetched)');
          }
        },
      );

      // 8. Enrich Movies via TMDB
      stdout.writeln('Enriching movies via TMDB...');
      var moviesResolved = 0;
      await _runPool<List<_MovieDraft>, void>(
        _chunk(activeMovies, 1),
        concurrency: 14,
        task: (chunk) async {
          final movie = chunk.first;
          await _enrichMovie(movie);
          if (movie.tmdbId != null) moviesResolved++;
        },
        onProgress: (done, total) {
          if (done % 150 == 0 || done == total) {
            stdout.writeln(
                '  Movies search: $done/$total (resolved: $moviesResolved)');
          }
        },
      );
    } else {
      stdout.writeln(
        'TMDB API unavailable (401/network). Falling back to TVMaze for top 120 priority TV series...',
      );
      final priorityShows = [...activeShows]
        ..sort((a, b) => _showPriority(b, urgentTvdbIds)
            .compareTo(_showPriority(a, urgentTvdbIds)));
      final tvmazeTargets = priorityShows.take(120).toList();
      var tvMazeResolved = 0;
      await _runPool<List<_ShowDraft>, void>(
        _chunk(tvmazeTargets, 1),
        concurrency: 2,
        task: (chunk) async {
          if (await _enrichShowFromTvMaze(chunk.first)) tvMazeResolved++;
          await Future<void>.delayed(const Duration(milliseconds: 550));
        },
        onProgress: (done, total) {
          if (done % 20 == 0 || done == total) {
            stdout.writeln(
                '  TVMaze lookup: $done/$total (resolved: $tvMazeResolved)');
          }
        },
      );
    }

    // Apply fallback posters from lists-prod-lists.csv collection entries if missing.
    final favShowPosters =
        (listMetaByKey['favorite-series']?['posters'] as List<String>?) ??
            const <String>[];
    var favShowIdx = 0;
    for (final s in activeShows) {
      if (s.isFavorite &&
          s.posterPath.isEmpty &&
          s.customPosterUrl == null &&
          favShowIdx < favShowPosters.length) {
        s.posterPath = favShowPosters[favShowIdx++];
      }
    }
    final favMoviePosters =
        (listMetaByKey['favorite-movies']?['posters'] as List<String>?) ??
            const <String>[];
    var favMovieIdx = 0;
    for (final m in activeMovies) {
      if (m.isFavorite &&
          m.posterPath.isEmpty &&
          favMovieIdx < favMoviePosters.length) {
        m.posterPath = favMoviePosters[favMovieIdx++];
      }
    }

    // 9. Build deduplicated items JSON & ID maps for custom lists
    final items = <Map<String, dynamic>>[];
    final seenIds = <String>{};
    final tvdbToItemId = <int, String>{};
    final movieUuidToItemId = <String, String>{};

    for (final s in activeShows) {
      final mediaId = s.tmdbId ?? (10000000 + s.tvdbId);
      final itemId = 'watched-$mediaId-tv';
      tvdbToItemId[s.tvdbId] = itemId;
      if (!seenIds.add(itemId)) continue;

      final epCount = s.watchedEpisodes.isNotEmpty
          ? s.watchedEpisodes.length
          : s.nbEpisodesSeen;
      final avgEpMin = s.runtimeCount > 0
          ? ((s.runtimeSeconds / s.runtimeCount) / 60).round().clamp(1, 180)
          : (s.episodeRuntime > 0 ? s.episodeRuntime : 24);
      final importedMin = s.runtimeSeconds > 0
          ? (s.runtimeSeconds / 60).round()
          : epCount * avgEpMin;

      final isCompleted = s.totalEpisodes > 0 && epCount >= s.totalEpisodes;
      final status = isCompleted ? 'watched' : 'wantToWatch';

      items.add({
        'id': itemId,
        'mediaId': mediaId,
        'tvdbId': s.tvdbId,
        'title': s.title.isNotEmpty ? s.title : s.name,
        'posterPath': s.posterPath,
        'backdropPath': s.backdropPath,
        if (s.customPosterUrl != null) 'customPosterUrl': s.customPosterUrl,
        'overview': s.overview,
        'releaseDate': s.releaseDate,
        'mediaType': 'tv',
        'status': status,
        'watchedAt': s.latestWatchIso.isNotEmpty ? s.latestWatchIso : null,
        'addedAt': s.addedAt.isNotEmpty
            ? s.addedAt
            : (s.updatedAt.isNotEmpty ? _isoFromSpaceDate(s.updatedAt) : null),
        'seasonProgress': s.lastSeason,
        'episodeProgress': s.lastEpisode,
        'totalSeasons': s.totalSeasons,
        'totalEpisodes': s.totalEpisodes,
        'voteAverage': s.voteAverage,
        'showStatus': s.showStatus,
        'genres': s.genres,
        'networks': s.networks,
        'episodeRuntime': avgEpMin,
        'isFavorite': s.isFavorite,
        'isArchived': s.isArchived,
        'isWatchLater': s.isWatchLater,
        'importedEpisodesWatched': epCount,
        'importedRuntimeMinutes': importedMin,
        'watchedEpisodes': s.watchedEpisodes,
        'episodeWatchDates': s.episodeWatchDates,
      });
    }

    for (final m in activeMovies) {
      final hashId = m.uuid.hashCode & 0x0FFFFFFF;
      final mediaId = m.tmdbId ?? (20000000 + hashId);
      final itemId = 'watched-$mediaId-movie';
      movieUuidToItemId[m.uuid] = itemId;
      if (!seenIds.add(itemId)) continue;

      final wc = m.watched
          ? (m.watchCountOverride > 0
              ? m.watchCountOverride
              : (1 + m.rewatchCount))
          : 0;
      final rtMin = m.runtimeSeconds > 0
          ? (m.runtimeSeconds / 60).round().clamp(1, 400)
          : 110;

      items.add({
        'id': itemId,
        'mediaId': mediaId,
        'title': m.title.isNotEmpty ? m.title : m.name,
        'posterPath': m.posterPath,
        'backdropPath': m.backdropPath,
        'overview': m.overview,
        'releaseDate': m.releaseDate,
        'mediaType': 'movie',
        'status': m.watched ? 'watched' : 'wantToWatch',
        'watchedAt': m.watchedAt.isNotEmpty ? m.watchedAt : null,
        'addedAt': m.addedAt.isNotEmpty ? m.addedAt : null,
        'voteAverage': m.voteAverage,
        'genres': m.genres,
        'movieRuntime': rtMin,
        'watchCount': wc,
        'isFavorite': m.isFavorite,
        'importedRuntimeMinutes': m.watched ? rtMin * (wc > 0 ? wc : 1) : 0,
      });
    }

    // Build custom lists
    final customLists = <Map<String, dynamic>>[];
    for (final l in customListRaw) {
      final itemIds = <String>[];
      for (final tvdbId in (l['tvdbIds'] as List<int>)) {
        final id = tvdbToItemId[tvdbId];
        if (id != null && !itemIds.contains(id)) itemIds.add(id);
      }
      for (final uuid in (l['movieUuids'] as List<String>)) {
        final id = movieUuidToItemId[uuid];
        if (id != null && !itemIds.contains(id)) itemIds.add(id);
      }
      customLists.add({
        'id': l['id'],
        'name': l['name'],
        'itemIds': itemIds,
        'fallbackPosters': l['fallbackPosters'],
        'createdAt': _isoFromSpaceDate(l['createdAt'] as String? ?? ''),
      });
    }

    return {
      'version': 1,
      'generatedAt': DateTime.now().toUtc().toIso8601String(),
      'profile': {
        'displayName': displayName,
        'birthYear': birthYear,
        'gender': gender,
        'country': country,
        'followingCount': friendRows.length,
        'followersCount': 1,
        'commentsCount': 0,
        'badges': badgeRows
            .map((b) => b['badge_id'] ?? '')
            .where((b) => b.isNotEmpty)
            .toList(),
        'importedStats': {
          'totalSeriesRuntimeSeconds': baselineSeriesRuntimeSec,
          'totalMoviesRuntimeSeconds': baselineMoviesRuntimeSec,
          'epWatchCount': baselineEpCount,
          'movieWatchCount': baselineMovieCount,
          'seriesFollowCount': baselineSeriesFollowCount,
        },
        'ratingsSummary': {
          'tvRatingsCount': tvRatingRows.length,
          'ratedTvShowsCount': ratedTvShows.length,
          'movieRatingsCount': movieRatingRows.length,
          'ratedMoviesCount': ratedMovies.length,
          'characterVotesCount': charVotes.length,
          'topEmotions': topEmotions,
        },
      },
      'customLists': customLists,
      'items': items,
    };
  }

  static const Map<String, String> _tvMazeGenresPt = {
    'Action': 'Ação',
    'Adventure': 'Aventura',
    'Anime': 'Anime',
    'Comedy': 'Comédia',
    'Crime': 'Crime',
    'Drama': 'Drama',
    'Espionage': 'Espionagem',
    'Family': 'Família',
    'Fantasy': 'Fantasia',
    'History': 'História',
    'Horror': 'Terror',
    'Legal': 'Jurídico',
    'Medical': 'Médico',
    'Music': 'Música',
    'Mystery': 'Mistério',
    'Romance': 'Romance',
    'Science-Fiction': 'Ficção Científica',
    'Sports': 'Esportes',
    'Supernatural': 'Sobrenatural',
    'Thriller': 'Suspense',
    'War': 'Guerra',
    'Western': 'Faroeste',
  };

  int _showPriority(_ShowDraft s, Set<int> urgentTvdbIds) {
    var score = 0;
    if (s.isFavorite) score += 10000;
    if (urgentTvdbIds.contains(s.tvdbId)) score += 5000;
    if (s.latestWatchIso.isNotEmpty) {
      if (s.latestWatchIso.compareTo('2025-01-01') >= 0) {
        score += 3000;
      } else {
        score += 1000;
      }
    }
    if (s.watchedEpisodes.isNotEmpty) score += 500;
    if (s.nbEpisodesSeen > 0) score += 200;
    if (!s.isArchived) score += 100;
    return score;
  }

  Future<bool> _checkTmdbAvailable() async {
    final res = await _tmdbGet('/configuration');
    return res != null;
  }

  Future<bool> _enrichShowFromTvMaze(_ShowDraft show) async {
    final uri = Uri.https(
      'api.tvmaze.com',
      '/lookup/shows',
      {'thetvdb': '${show.tvdbId}'},
    );
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final req = await _http.getUrl(uri);
        req.followRedirects = true;
        req.headers.set('Accept', 'application/json');
        final res = await req.close().timeout(const Duration(seconds: 10));
        final body = await utf8.decoder.bind(res).join();
        if (res.statusCode == 429) {
          await Future<void>.delayed(Duration(seconds: 2 + attempt * 2));
          continue;
        }
        if (res.statusCode != 200) return false;
        final data = jsonDecode(body) as Map<String, dynamic>;
        final img = data['image'] as Map<String, dynamic>?;
        final poster = (img?['medium'] ?? img?['original'] ?? '') as String;
        if (poster.isNotEmpty) show.posterPath = poster;
        final original = (img?['original'] ?? '') as String;
        if (original.isNotEmpty && show.backdropPath.isEmpty) {
          show.backdropPath = original;
        }
        final rawGenres = (data['genres'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList();
        final genres = <String>[
          for (final g in rawGenres) _tvMazeGenresPt[g] ?? g,
        ];
        final type = (data['type'] ?? '') as String;
        if (type == 'Animation' && !genres.contains('Animação')) {
          genres.add('Animação');
        }
        if (data['language'] == 'Japanese' &&
            type == 'Animation' &&
            !genres.contains('Anime')) {
          genres.add('Anime');
        }
        if (genres.isNotEmpty) show.genres = genres;

        final networkMap = data['network'] as Map<String, dynamic>?;
        final webMap = data['webChannel'] as Map<String, dynamic>?;
        final netName = (networkMap?['name'] ?? webMap?['name'] ?? '') as String;
        if (netName.isNotEmpty) show.networks = [netName];

        final status = (data['status'] ?? '') as String;
        if (status.isNotEmpty) show.showStatus = status;

        final avgRt = data['averageRuntime'] as int? ?? data['runtime'] as int? ?? 0;
        if (avgRt > 0) show.episodeRuntime = avgRt;

        final premiered = (data['premiered'] ?? '') as String;
        if (premiered.isNotEmpty) show.releaseDate = premiered;

        final ratingMap = data['rating'] as Map<String, dynamic>?;
        final avg = (ratingMap?['average'] as num?)?.toDouble() ?? 0.0;
        if (avg > 0) show.voteAverage = avg;

        final summary = (data['summary'] ?? '') as String;
        if (summary.isNotEmpty) {
          show.overview = summary
              .replaceAll(RegExp(r'<[^>]*>'), '')
              .replaceAll('&amp;', '&')
              .replaceAll('&quot;', '"')
              .replaceAll('&#39;', "'")
              .trim();
        }
        return true;
      } catch (_) {
        await Future<void>.delayed(Duration(milliseconds: 500 * (attempt + 1)));
      }
    }
    return false;
  }

  Future<Map<String, dynamic>?> _tmdbGet(
    String path, {
    Map<String, String> query = const {},
  }) async {
    final uri = Uri.https('api.themoviedb.org', '/3$path', query);
    for (var attempt = 0; attempt < 4; attempt++) {
      try {
        final req = await _http.getUrl(uri);
        req.headers.set('Authorization', 'Bearer $tmdbToken');
        req.headers.set('Accept', 'application/json');
        final res = await req.close().timeout(const Duration(seconds: 12));
        final body = await utf8.decoder.bind(res).join();
        if (res.statusCode == 200) {
          return jsonDecode(body) as Map<String, dynamic>;
        }
        if (res.statusCode == 429) {
          final retryAfter =
              int.tryParse(res.headers.value('retry-after') ?? '') ?? 2;
          await Future<void>.delayed(Duration(seconds: retryAfter));
          continue;
        }
        return null;
      } catch (_) {
        await Future<void>.delayed(Duration(milliseconds: 300 * (attempt + 1)));
      }
    }
    return null;
  }

  Future<void> _enrichShow(_ShowDraft show) async {
    final findRes = await _tmdbGet(
      '/find/${show.tvdbId}',
      query: {'external_source': 'tvdb_id', 'language': 'pt-BR'},
    );
    Map<String, dynamic>? match;
    final tvResults = findRes?['tv_results'] as List<dynamic>?;
    if (tvResults != null && tvResults.isNotEmpty) {
      match = tvResults.first as Map<String, dynamic>;
    }

    if (match == null && show.name.isNotEmpty) {
      final searchRes = await _tmdbGet(
        '/search/tv',
        query: {'query': show.name, 'language': 'pt-BR'},
      );
      final results = searchRes?['results'] as List<dynamic>?;
      if (results != null && results.isNotEmpty) {
        match = results.first as Map<String, dynamic>;
      }
    }

    if (match == null) return;
    show.tmdbId = match['id'] as int?;
    final name = (match['name'] ?? match['original_name'] ?? '') as String;
    if (name.isNotEmpty) show.title = name;
    show.posterPath = (match['poster_path'] ?? '') as String;
    show.backdropPath = (match['backdrop_path'] ?? '') as String;
    show.overview = (match['overview'] ?? '') as String;
    show.releaseDate = (match['first_air_date'] ?? '') as String;
    show.voteAverage = (match['vote_average'] as num?)?.toDouble() ?? 0.0;

    final genreIds = (match['genre_ids'] as List<dynamic>? ?? const [])
        .map((e) => e as int)
        .toList();
    final genres = <String>[
      for (final gid in genreIds)
        if (_tvGenres.containsKey(gid)) _tvGenres[gid]!,
    ];
    if (genreIds.contains(16) && match['original_language'] == 'ja') {
      genres.add('Anime');
    }
    show.genres = genres;
  }

  Future<bool> _enrichShowDetails(_ShowDraft show) async {
    if (show.tmdbId == null) return false;
    final detail = await _tmdbGet(
      '/tv/${show.tmdbId}',
      query: {'language': 'pt-BR'},
    );
    if (detail == null) return false;
    show.totalSeasons = detail['number_of_seasons'] as int? ?? show.totalSeasons;
    show.totalEpisodes =
        detail['number_of_episodes'] as int? ?? show.totalEpisodes;
    show.showStatus = (detail['status'] ?? '') as String;
    final runtimes = detail['episode_run_time'] as List<dynamic>?;
    if (runtimes != null && runtimes.isNotEmpty) {
      final rt = runtimes.first as int?;
      if (rt != null && rt > 0) show.episodeRuntime = rt;
    }
    final networks = detail['networks'] as List<dynamic>?;
    if (networks != null) {
      show.networks = networks
          .map((n) => ((n as Map<String, dynamic>)['name'] ?? '') as String)
          .where((n) => n.isNotEmpty)
          .toList();
    }
    final genresList = detail['genres'] as List<dynamic>?;
    if (genresList != null && genresList.isNotEmpty) {
      final names = genresList
          .map((g) => ((g as Map<String, dynamic>)['name'] ?? '') as String)
          .where((n) => n.isNotEmpty)
          .toList();
      if (detail['original_language'] == 'ja' &&
          !names.contains('Anime') &&
          genresList.any((g) => (g as Map<String, dynamic>)['id'] == 16)) {
        names.add('Anime');
      }
      show.genres = names;
    }
    if ((detail['poster_path'] as String? ?? '').isNotEmpty) {
      show.posterPath = detail['poster_path'] as String;
    }
    if ((detail['backdrop_path'] as String? ?? '').isNotEmpty) {
      show.backdropPath = detail['backdrop_path'] as String;
    }
    if ((detail['overview'] as String? ?? '').isNotEmpty) {
      show.overview = detail['overview'] as String;
    }
    return true;
  }

  Future<void> _enrichMovie(_MovieDraft movie) async {
    final query = <String, String>{
      'query': movie.name,
      'language': 'pt-BR',
    };
    if (movie.releaseDate.length >= 4) {
      final yr = int.tryParse(movie.releaseDate.substring(0, 4));
      if (yr != null && yr >= 1900 && yr <= 2035) {
        query['year'] = yr.toString();
      }
    }
    var res = await _tmdbGet('/search/movie', query: query);
    var results = res?['results'] as List<dynamic>?;
    if ((results == null || results.isEmpty) && query.containsKey('year')) {
      query.remove('year');
      res = await _tmdbGet('/search/movie', query: query);
      results = res?['results'] as List<dynamic>?;
    }
    if (results == null || results.isEmpty) return;
    final match = results.first as Map<String, dynamic>;
    movie.tmdbId = match['id'] as int?;
    final title = (match['title'] ?? match['original_title'] ?? '') as String;
    if (title.isNotEmpty) movie.title = title;
    movie.posterPath = (match['poster_path'] ?? '') as String;
    movie.backdropPath = (match['backdrop_path'] ?? '') as String;
    movie.overview = (match['overview'] ?? '') as String;
    final rel = (match['release_date'] ?? '') as String;
    if (rel.isNotEmpty) movie.releaseDate = rel;
    movie.voteAverage = (match['vote_average'] as num?)?.toDouble() ?? 0.0;
    final genreIds = (match['genre_ids'] as List<dynamic>? ?? const [])
        .map((e) => e as int)
        .toList();
    movie.genres = [
      for (final gid in genreIds)
        if (_movieGenres.containsKey(gid)) _movieGenres[gid]!,
    ];
  }
}

class _ShowDraft {
  _ShowDraft({required this.tvdbId, required this.name});

  final int tvdbId;
  String name;
  int? tmdbId;
  String title = '';
  String posterPath = '';
  String backdropPath = '';
  String? customPosterUrl;
  String overview = '';
  String releaseDate = '';
  double voteAverage = 0.0;
  String showStatus = '';
  List<String> genres = const [];
  List<String> networks = const [];
  int totalSeasons = 0;
  int totalEpisodes = 0;
  int episodeRuntime = 0;
  int runtimeSeconds = 0;
  int runtimeCount = 0;
  int nbEpisodesSeen = 0;
  int lastSeason = 0;
  int lastEpisode = 0;
  bool isFollowed = false;
  bool isArchived = false;
  bool isWatchLater = false;
  bool isFavorite = false;
  String addedAt = '';
  String updatedAt = '';
  String latestWatchIso = '';
  final Map<String, int> watchedEpisodes = {};
  final Map<String, String> episodeWatchDates = {};

  void setLatestWatch(String iso) {
    if (iso.isEmpty) return;
    if (latestWatchIso.isEmpty || iso.compareTo(latestWatchIso) > 0) {
      latestWatchIso = iso;
    }
  }
}

class _MovieDraft {
  _MovieDraft({required this.uuid, required this.name});

  final String uuid;
  String name;
  int? tmdbId;
  String title = '';
  String posterPath = '';
  String backdropPath = '';
  String overview = '';
  String releaseDate = '';
  double voteAverage = 0.0;
  List<String> genres = const [];
  int runtimeSeconds = 0;
  bool watched = false;
  bool inToWatch = false;
  bool isFavorite = false;
  int rewatchCount = 0;
  int watchCountOverride = 0;
  String addedAt = '';
  String watchedAt = '';
}

String _isoFromSpaceDate(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return '';
  if (s.contains('T')) return s;
  if (s.length >= 19) return '${s.substring(0, 10)}T${s.substring(11, 19)}Z';
  if (s.length >= 10) return '${s.substring(0, 10)}T00:00:00Z';
  return s;
}

List<String> _splitGoMaps(String raw) {
  final result = <String>[];
  var depth = 0;
  var start = -1;
  for (var i = 0; i < raw.length; i++) {
    if (i + 4 <= raw.length && raw.substring(i, i + 4) == 'map[') {
      if (depth == 0) start = i;
      depth++;
      i += 3;
    } else if (raw[i] == '[' && depth > 0) {
      depth++;
    } else if (raw[i] == ']' && depth > 0) {
      depth--;
      if (depth == 0 && start != -1) {
        result.add(raw.substring(start, i + 1));
        start = -1;
      }
    }
  }
  return result;
}

String? _extractGoField(String mapStr, String key) {
  final m = RegExp('(?:^|[\\s\\[])$key:([^\\s\\]]+)').firstMatch(mapStr);
  if (m != null) {
    final val = m.group(1)!;
    if (val == '<nil>') return null;
    // Handle multi-word name field for list names
    if (key == 'name') {
      final nm = RegExp(
        r'name:(.*?)\s+(?:order|posters|s_key|type|updated_at|user_id|description|fanart|is_public):',
      ).firstMatch(mapStr);
      if (nm != null) return nm.group(1)!.trim();
    }
    return val;
  }
  return null;
}

List<String> _extractGoUrlList(String mapStr, String key) {
  final m = RegExp('$key:\\[([^\\]]*)\\]').firstMatch(mapStr);
  if (m == null) return const [];
  return m
      .group(1)!
      .split(RegExp(r'\s+'))
      .where((u) => u.startsWith('http'))
      .toList();
}

int? _parseGoNumber(String mapStr, String key) {
  final val = _extractGoField(mapStr, key);
  if (val == null) return null;
  final d = double.tryParse(val);
  return d?.round();
}

double? _parseGoNumberDouble(String mapStr, String key) {
  final val = _extractGoField(mapStr, key);
  if (val == null) return null;
  return double.tryParse(val);
}

List<List<String>> _parseCsv(String input) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var inQuotes = false;

  for (var i = 0; i < input.length; i++) {
    final ch = input[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < input.length && input[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        field.write(ch);
      }
    } else {
      if (ch == '"') {
        inQuotes = true;
      } else if (ch == ',') {
        row.add(field.toString());
        field.clear();
      } else if (ch == '\r') {
        // skip
      } else if (ch == '\n') {
        row.add(field.toString());
        field.clear();
        rows.add(row);
        row = <String>[];
      } else {
        field.write(ch);
      }
    }
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return rows;
}

List<List<T>> _chunk<T>(List<T> items, int size) {
  final chunks = <List<T>>[];
  for (var i = 0; i < items.length; i += size) {
    chunks.add(items.sublist(i, (i + size).clamp(0, items.length)));
  }
  return chunks;
}

Future<void> _runPool<T, R>(
  List<T> items, {
  required int concurrency,
  required Future<R> Function(T item) task,
  void Function(int done, int total)? onProgress,
}) async {
  var index = 0;
  var done = 0;
  Future<void> worker() async {
    while (true) {
      final current = index++;
      if (current >= items.length) break;
      await task(items[current]);
      done++;
      onProgress?.call(done, items.length);
    }
  }

  await Future.wait(List.generate(concurrency, (_) => worker()));
}
