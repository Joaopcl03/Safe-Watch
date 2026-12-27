import 'package:safe_watch/features/reading/models/manga_model.dart';
import 'package:safe_watch/features/reading/repositories/manga_ptbr_helper.dart';

// ============================================================================
// Safe Watch — Reading Item Model (Biblioteca de Leitura)
// ============================================================================

/// Normaliza uma chave de capítulo (`"01"` / `"1.0"` -> `"1"`, `"10.5"` -> `"10.5"`).
String normalizeChapterKey(String raw) {
  final trimmed = raw.trim();
  final parsed = double.tryParse(trimmed);
  if (parsed == null) return trimmed.toLowerCase();
  if (parsed == parsed.truncateToDouble()) return parsed.toInt().toString();
  return parsed.toString();
}

/// Modelo persistido localmente e no backup do Google Drive para uma obra salva.
class ReadingItemModel {
  const ReadingItemModel({
    required this.id,
    required this.mangaId,
    required this.title,
    this.sourceId = 'mangadex',
    this.coverUrl = '',
    this.coverLargeUrl = '',
    this.author = '',
    this.description = '',
    this.tags = const [],
    this.altTitles = const [],
    this.preferredChapterSourceId = '',
    this.preferredAltSearchTitle = '',
    this.publicationStatus = '',
    this.originalLanguage = 'ko',
    this.libraryStatus = MangaLibraryStatus.planToRead,
    this.isFavorite = false,
    this.readChapterKeys = const {},
    this.readChapterIds = const {},
    this.lastReadChapter = '',
    this.lastReadChapterId = '',
    this.lastReadPage = 0,
    this.latestKnownChapter = '',
    this.hasNewChapters = false,
    this.readingMode = MangaReadingMode.webtoon,
    this.hasPtBr,
    this.isAdult = false,
    this.addedAt,
    this.lastReadAt,
  });

  factory ReadingItemModel.fromManga(
    MangaModel manga, {
    MangaLibraryStatus status = MangaLibraryStatus.planToRead,
    bool isFavorite = false,
  }) {
    return ReadingItemModel(
      id: '${manga.sourceId}:${manga.id}',
      mangaId: manga.id,
      sourceId: manga.sourceId,
      title: manga.title,
      coverUrl: manga.coverThumbUrl,
      coverLargeUrl: manga.coverLargeUrl,
      author: manga.author,
      description: manga.description,
      tags: manga.tags,
      altTitles: manga.altTitles,
      publicationStatus: manga.status,
      originalLanguage: manga.originalLanguage,
      libraryStatus: status,
      isFavorite: isFavorite,
      latestKnownChapter: manga.lastChapter,
      readingMode: manga.defaultReadingMode,
      hasPtBr: manga.hasPtBr ?? (manga.sourceId == 'mangalivre' ? true : null),
      isAdult: manga.isAdult,
      addedAt: DateTime.now(),
    );
  }

  factory ReadingItemModel.fromJson(Map<String, dynamic> json) {
    final origLang = (json['originalLanguage'] ?? 'ko').toString();
    return ReadingItemModel(
      id: (json['id'] ?? '').toString(),
      mangaId: (json['mangaId'] ?? '').toString(),
      sourceId: (json['sourceId'] ?? 'mangadex').toString(),
      title: (json['title'] ?? 'Sem título').toString(),
      coverUrl: (json['coverUrl'] ?? '').toString(),
      coverLargeUrl: (json['coverLargeUrl'] ?? '').toString(),
      author: (json['author'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      tags: (json['tags'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      altTitles: (json['altTitles'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      preferredChapterSourceId:
          (json['preferredChapterSourceId'] ?? '').toString(),
      preferredAltSearchTitle:
          (json['preferredAltSearchTitle'] ?? '').toString(),
      publicationStatus: (json['publicationStatus'] ?? '').toString(),
      originalLanguage: origLang,
      libraryStatus:
          MangaLibraryStatus.fromName(json['libraryStatus']?.toString()),
      isFavorite: json['isFavorite'] as bool? ?? false,
      readChapterKeys: (json['readChapterKeys'] as List<dynamic>? ?? const [])
          .map((e) => normalizeChapterKey(e.toString()))
          .toSet(),
      readChapterIds: (json['readChapterIds'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toSet(),
      lastReadChapter: (json['lastReadChapter'] ?? '').toString(),
      lastReadChapterId: (json['lastReadChapterId'] ?? '').toString(),
      lastReadPage: (json['lastReadPage'] as num?)?.toInt() ?? 0,
      latestKnownChapter: (json['latestKnownChapter'] ?? '').toString(),
      hasNewChapters: json['hasNewChapters'] as bool? ?? false,
      readingMode: MangaReadingMode.fromName(
        json['readingMode']?.toString(),
        origLang: origLang,
      ),
      hasPtBr: json['hasPtBr'] as bool?,
      isAdult: json['isAdult'] as bool? ?? false,
      addedAt: json['addedAt'] != null
          ? DateTime.tryParse(json['addedAt'].toString())
          : null,
      lastReadAt: json['lastReadAt'] != null
          ? DateTime.tryParse(json['lastReadAt'].toString())
          : null,
    );
  }

  final String id;
  final String mangaId;
  final String sourceId;
  final String title;
  final String coverUrl;
  final String coverLargeUrl;
  final String author;
  final String description;
  final List<String> tags;
  final List<String> altTitles;
  final String preferredChapterSourceId;
  final String preferredAltSearchTitle;
  final String publicationStatus;

  /// Todos os nomes conhecidos da obra (título principal + alternativos).
  List<String> get allTitles => [title, ...altTitles];
  final String originalLanguage;
  final MangaLibraryStatus libraryStatus;
  final bool isFavorite;
  final Set<String> readChapterKeys;
  final Set<String> readChapterIds;
  final String lastReadChapter;
  final String lastReadChapterId;
  final int lastReadPage;
  final String latestKnownChapter;
  final bool hasNewChapters;
  final MangaReadingMode readingMode;
  final bool? hasPtBr;
  final bool isAdult;
  final DateTime? addedAt;
  final DateTime? lastReadAt;

  /// Indica se a obra possui capítulos conhecidos em português (`PT-BR`).
  bool get isPtBrAvailable => hasPtBr ?? (sourceId == 'mangalivre');

  bool isChapterRead(String chapterId, String chapterNumber) {
    if (readChapterIds.contains(chapterId)) return true;
    return readChapterKeys.contains(normalizeChapterKey(chapterNumber));
  }

  String get sourceDisplayName => switch (sourceId) {
        'mangadex' => 'MangaDex',
        'mangalivre' => 'MangaLivre',
        'weebcentral' => 'WeebCentral',
        'consumet' => 'Consumet',
        _ when sourceId.startsWith('custom:') => 'Fonte externa',
        _ => sourceId,
      };

  MangaContentType get contentType => switch (originalLanguage.toLowerCase()) {
        'ko' => MangaContentType.manhwa,
        'zh' || 'zh-hk' => MangaContentType.manhua,
        'ja' => MangaContentType.manga,
        _ => MangaContentType.comic,
      };

  bool get isPublicationCompleted =>
      publicationStatus.toLowerCase() == 'completed';

  /// Texto exibido na barra inferior colorida do card na grade 3 colunas.
  String get badgeChapterLabel {
    if (lastReadChapter.isNotEmpty) return lastReadChapter;
    if (latestKnownChapter.isNotEmpty) return latestKnownChapter;
    return '${readChapterKeys.length}';
  }

  MangaModel toManga() => MangaModel(
        id: mangaId,
        sourceId: sourceId,
        title: title,
        description: description,
        coverThumbUrlOverride: coverUrl,
        coverLargeUrlOverride:
            coverLargeUrl.isNotEmpty ? coverLargeUrl : coverUrl,
        author: author,
        status: publicationStatus,
        originalLanguage: originalLanguage,
        tags: tags.map(translateMangaTagToPtBr).toList(),
        altTitles: altTitles,
        lastChapter: latestKnownChapter,
        hasPtBr: hasPtBr,
        contentRating: isAdult ? 'erotica' : 'safe',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'mangaId': mangaId,
        'sourceId': sourceId,
        'title': title,
        'coverUrl': coverUrl,
        'coverLargeUrl': coverLargeUrl,
        'author': author,
        'description': description,
        'tags': tags,
        if (altTitles.isNotEmpty) 'altTitles': altTitles,
        if (preferredChapterSourceId.isNotEmpty)
          'preferredChapterSourceId': preferredChapterSourceId,
        if (preferredAltSearchTitle.isNotEmpty)
          'preferredAltSearchTitle': preferredAltSearchTitle,
        'publicationStatus': publicationStatus,
        'originalLanguage': originalLanguage,
        'libraryStatus': libraryStatus.name,
        'isFavorite': isFavorite,
        'readChapterKeys': readChapterKeys.toList(),
        'readChapterIds': readChapterIds.toList(),
        'lastReadChapter': lastReadChapter,
        'lastReadChapterId': lastReadChapterId,
        'lastReadPage': lastReadPage,
        'latestKnownChapter': latestKnownChapter,
        'hasNewChapters': hasNewChapters,
        'readingMode': readingMode.name,
        if (hasPtBr != null) 'hasPtBr': hasPtBr,
        if (isAdult) 'isAdult': true,
        'addedAt': addedAt?.toUtc().toIso8601String(),
        'lastReadAt': lastReadAt?.toUtc().toIso8601String(),
      };

  ReadingItemModel copyWith({
    String? title,
    String? coverUrl,
    String? coverLargeUrl,
    String? author,
    String? description,
    List<String>? tags,
    List<String>? altTitles,
    String? preferredChapterSourceId,
    String? preferredAltSearchTitle,
    String? publicationStatus,
    String? originalLanguage,
    MangaLibraryStatus? libraryStatus,
    bool? isFavorite,
    Set<String>? readChapterKeys,
    Set<String>? readChapterIds,
    String? lastReadChapter,
    String? lastReadChapterId,
    int? lastReadPage,
    String? latestKnownChapter,
    bool? hasNewChapters,
    MangaReadingMode? readingMode,
    bool? hasPtBr,
    bool? isAdult,
    DateTime? addedAt,
    DateTime? lastReadAt,
  }) {
    return ReadingItemModel(
      id: id,
      mangaId: mangaId,
      sourceId: sourceId,
      title: title ?? this.title,
      coverUrl: coverUrl ?? this.coverUrl,
      coverLargeUrl: coverLargeUrl ?? this.coverLargeUrl,
      author: author ?? this.author,
      description: description ?? this.description,
      tags: tags ?? this.tags,
      altTitles: altTitles ?? this.altTitles,
      preferredChapterSourceId:
          preferredChapterSourceId ?? this.preferredChapterSourceId,
      preferredAltSearchTitle:
          preferredAltSearchTitle ?? this.preferredAltSearchTitle,
      publicationStatus: publicationStatus ?? this.publicationStatus,
      originalLanguage: originalLanguage ?? this.originalLanguage,
      libraryStatus: libraryStatus ?? this.libraryStatus,
      isFavorite: isFavorite ?? this.isFavorite,
      readChapterKeys: readChapterKeys ?? this.readChapterKeys,
      readChapterIds: readChapterIds ?? this.readChapterIds,
      lastReadChapter: lastReadChapter ?? this.lastReadChapter,
      lastReadChapterId: lastReadChapterId ?? this.lastReadChapterId,
      lastReadPage: lastReadPage ?? this.lastReadPage,
      latestKnownChapter: latestKnownChapter ?? this.latestKnownChapter,
      hasNewChapters: hasNewChapters ?? this.hasNewChapters,
      readingMode: readingMode ?? this.readingMode,
      hasPtBr: hasPtBr ?? this.hasPtBr,
      isAdult: isAdult ?? this.isAdult,
      addedAt: addedAt ?? this.addedAt,
      lastReadAt: lastReadAt ?? this.lastReadAt,
    );
  }
}

// ============================================================================
// Deduplicação de obras entre fontes (MangaDex / MangaLivre / WeebCentral)
// ============================================================================

const _kSpinOffTokens = <String>{
  'ragnarok',
  'season',
  'part',
  'vol',
  'side',
  'story',
  'gaiden',
  'sequel',
  'spin',
  'spinoff',
  're',
  'zero',
  'next',
  'new',
  'returns',
  'reloaded',
  'after',
  'before',
  'origin',
  'origins',
  'chronicles',
  'extra',
  'special',
  'ex',
  'ova',
  '2',
  '3',
  '4',
  '5',
  'ii',
  'iii',
  'iv',
  'v',
  'book',
  'arc',
  'stories',
  'tales',
  'remake',
  'reboot',
  'dark',
  'black',
  'red',
  'blue',
};

/// Normaliza um título para comparação segura entre fontes diferentes.
String normalizeMangaTitleKey(String title) {
  var s = title.toLowerCase();
  const accents = <String, String>{
    'á': 'a',
    'à': 'a',
    'ã': 'a',
    'â': 'a',
    'ä': 'a',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'í': 'i',
    'ì': 'i',
    'î': 'i',
    'ï': 'i',
    'ó': 'o',
    'ò': 'o',
    'õ': 'o',
    'ô': 'o',
    'ö': 'o',
    'ú': 'u',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
    'ñ': 'n',
  };
  accents.forEach((from, to) {
    if (s.contains(from)) s = s.replaceAll(from, to);
  });
  s = s
      .replaceAll(RegExp(r"['’]s\b"), '')
      .replaceAll(RegExp(r"['’]"), '')
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return s;
}

/// Retorna `true` quando dois títulos representam a mesma obra (ex.:
/// `"Omniscient Reader"` e `"Omniscient Reader's Viewpoint"`), mas evita
/// mesclar continuações/spin-offs (ex.: `"Solo Leveling"` vs `"Solo Leveling: Ragnarok"`).
bool areSameMangaTitle(String a, String b) {
  final ka = normalizeMangaTitleKey(a);
  final kb = normalizeMangaTitleKey(b);
  if (ka.isEmpty || kb.isEmpty) return false;
  if (ka == kb) return true;

  final shorter = ka.length <= kb.length ? ka : kb;
  final longer = ka.length <= kb.length ? kb : ka;

  final shorterWords = shorter.split(' ').where((w) => w.isNotEmpty).toList();
  if (shorterWords.length < 2 || shorter.length < 10) return false;
  if (!longer.startsWith('$shorter ')) return false;

  final suffix = longer.substring(shorter.length).trim();
  final suffixTokens = suffix.split(' ').where((w) => w.isNotEmpty).toSet();
  if (suffixTokens.length != 1 || (shorter.length / longer.length) < 0.55) {
    return false;
  }
  if (suffixTokens.intersection(_kSpinOffTokens).isNotEmpty) {
    return false;
  }
  return true;
}

/// Une duas listas de aliases removendo duplicatas normalizadas e excluindo
/// o título principal.
List<String> mergeAltTitles(
  Iterable<String> first,
  Iterable<String> second, {
  String excludePrimary = '',
}) {
  final out = <String>[];
  final seen = <String>{};
  final excludeKey = normalizeMangaTitleKey(excludePrimary);
  if (excludeKey.isNotEmpty) seen.add(excludeKey);
  for (final raw in [...first, ...second]) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    final key = normalizeMangaTitleKey(trimmed);
    if (key.isEmpty || !seen.add(key)) continue;
    out.add(trimmed);
  }
  return out;
}

/// Verifica se existe qualquer correspondência equivalente entre dois conjuntos
/// de títulos/aliases.
bool matchesAnyMangaTitle(Iterable<String> a, Iterable<String> b) {
  for (final ta in a) {
    if (ta.trim().isEmpty) continue;
    for (final tb in b) {
      if (tb.trim().isEmpty) continue;
      if (areSameMangaTitle(ta, tb)) return true;
    }
  }
  return false;
}

const _kMatchStopWords = <String>{
  'uma',
  'uns',
  'umas',
  'com',
  'que',
  'para',
  'por',
  'dos',
  'das',
  'the',
  'and',
  'for',
  'with',
  'from',
  'into',
  'have',
  'has',
  'are',
  'was',
};

/// Seleciona a melhor correspondência entre [results] e [targetTitle],
/// comparando também `altTitles` e exigindo similaridade mínima para evitar
/// retornar obras completamente diferentes.
MangaModel? swPickBestMangaMatch(
  List<MangaModel> results,
  String targetTitle,
) {
  if (results.isEmpty) return null;
  final normTarget = normalizeMangaTitleKey(targetTitle);
  if (normTarget.isEmpty) return null;

  final targetWords = normTarget
      .split(' ')
      .where((w) => w.length >= 3 && !_kMatchStopWords.contains(w))
      .toSet();

  MangaModel? best;
  var bestScore = 0;

  for (final candidate in results) {
    final allNames = [candidate.title, ...candidate.altTitles];
    for (final name in allNames) {
      final normCand = normalizeMangaTitleKey(name);
      if (normCand.isEmpty) continue;

      var score = 0;
      if (normCand == normTarget) {
        score = 1000;
      } else if (areSameMangaTitle(normCand, normTarget)) {
        score = 800 - (normCand.length - normTarget.length).abs();
      } else if (normCand.length >= 8 &&
          normTarget.length >= 8 &&
          (normCand.contains(normTarget) || normTarget.contains(normCand))) {
        score = 500 - (normCand.length - normTarget.length).abs();
      } else if (targetWords.isNotEmpty) {
        final candWords = normCand
            .split(' ')
            .where((w) => w.length >= 3 && !_kMatchStopWords.contains(w))
            .toSet();
        final overlap = targetWords.intersection(candWords).length;
        final ratio = overlap / targetWords.length;
        final minOverlap = targetWords.length >= 2 ? 2 : 1;
        if (overlap >= minOverlap && ratio >= 0.5) {
          score = (ratio * 300).round() + overlap * 20;
        }
      }

      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }
  }

  return bestScore > 0 ? best : null;
}

int _sourceRank(String sourceId) => switch (sourceId) {
      'mangalivre' => 3,
      'mangadex' => 2,
      'weebcentral' => 1,
      _ => 0,
    };

double _chapterNumOrNeg(String raw) => double.tryParse(raw.trim()) ?? -1.0;

/// Mescla duas entradas da mesma obra preservando o maior progresso e a
/// melhor fonte/metadados.
ReadingItemModel mergeReadingItems(ReadingItemModel a, ReadingItemModel b) {
  int comparePriority(ReadingItemModel x, ReadingItemModel y) {
    final readCountCmp = x.readChapterKeys.length.compareTo(y.readChapterKeys.length);
    if (readCountCmp != 0) return readCountCmp;
    final lastReadCmp =
        _chapterNumOrNeg(x.lastReadChapter).compareTo(_chapterNumOrNeg(y.lastReadChapter));
    if (lastReadCmp != 0) return lastReadCmp;
    if (x.isPtBrAvailable != y.isPtBrAvailable) {
      return x.isPtBrAvailable ? 1 : -1;
    }
    return _sourceRank(x.sourceId).compareTo(_sourceRank(y.sourceId));
  }

  final primary = comparePriority(a, b) >= 0 ? a : b;
  final secondary = identical(primary, a) ? b : a;

  final mergedKeys = {...primary.readChapterKeys, ...secondary.readChapterKeys};
  final mergedIds = {...primary.readChapterIds, ...secondary.readChapterIds};

  final usePrimaryLastRead = _chapterNumOrNeg(primary.lastReadChapter) >=
      _chapterNumOrNeg(secondary.lastReadChapter);
  final usePrimaryLatest = _chapterNumOrNeg(primary.latestKnownChapter) >=
      _chapterNumOrNeg(secondary.latestKnownChapter);

  final bestTitle = (primary.title.length >= secondary.title.length &&
          primary.title.isNotEmpty &&
          primary.title != 'Sem título')
      ? primary.title
      : (secondary.title.isNotEmpty && secondary.title != 'Sem título'
          ? secondary.title
          : primary.title);

  bool? mergedHasPtBr;
  if (primary.hasPtBr == true || secondary.hasPtBr == true) {
    mergedHasPtBr = true;
  } else if (primary.hasPtBr == false && secondary.hasPtBr == false) {
    mergedHasPtBr = false;
  } else {
    mergedHasPtBr = primary.hasPtBr ?? secondary.hasPtBr;
  }

  DateTime? pickLatestDate(DateTime? d1, DateTime? d2) {
    if (d1 == null) return d2;
    if (d2 == null) return d1;
    return d1.isAfter(d2) ? d1 : d2;
  }

  DateTime? pickEarliestDate(DateTime? d1, DateTime? d2) {
    if (d1 == null) return d2;
    if (d2 == null) return d1;
    return d1.isBefore(d2) ? d1 : d2;
  }

  final mergedAlts = mergeAltTitles(
    [primary.title, ...primary.altTitles],
    [secondary.title, ...secondary.altTitles],
    excludePrimary: bestTitle,
  );
  final prefSource = primary.preferredChapterSourceId.isNotEmpty
      ? primary.preferredChapterSourceId
      : secondary.preferredChapterSourceId;
  final prefAltSearch = primary.preferredAltSearchTitle.isNotEmpty
      ? primary.preferredAltSearchTitle
      : secondary.preferredAltSearchTitle;

  return primary.copyWith(
    title: bestTitle,
    altTitles: mergedAlts,
    preferredChapterSourceId: prefSource,
    preferredAltSearchTitle: prefAltSearch,
    coverUrl: primary.coverUrl.isNotEmpty ? primary.coverUrl : secondary.coverUrl,
    coverLargeUrl: primary.coverLargeUrl.isNotEmpty
        ? primary.coverLargeUrl
        : secondary.coverLargeUrl,
    author: primary.author.isNotEmpty ? primary.author : secondary.author,
    description: primary.description.isNotEmpty
        ? primary.description
        : secondary.description,
    tags: primary.tags.isNotEmpty ? primary.tags : secondary.tags,
    publicationStatus: primary.publicationStatus.isNotEmpty
        ? primary.publicationStatus
        : secondary.publicationStatus,
    isFavorite: primary.isFavorite || secondary.isFavorite,
    readChapterKeys: mergedKeys,
    readChapterIds: mergedIds,
    lastReadChapter: usePrimaryLastRead
        ? primary.lastReadChapter
        : secondary.lastReadChapter,
    lastReadChapterId: usePrimaryLastRead
        ? primary.lastReadChapterId
        : secondary.lastReadChapterId,
    lastReadPage: usePrimaryLastRead
        ? primary.lastReadPage
        : secondary.lastReadPage,
    latestKnownChapter: usePrimaryLatest
        ? primary.latestKnownChapter
        : secondary.latestKnownChapter,
    hasNewChapters: primary.hasNewChapters || secondary.hasNewChapters,
    hasPtBr: mergedHasPtBr,
    isAdult: primary.isAdult || secondary.isAdult,
    addedAt: pickEarliestDate(primary.addedAt, secondary.addedAt),
    lastReadAt: pickLatestDate(primary.lastReadAt, secondary.lastReadAt),
  );
}

/// Remove e mescla obras duplicadas por `id` ou qualquer título/alias equivalente.
List<ReadingItemModel> deduplicateReadingItems(List<ReadingItemModel> items) {
  final result = <ReadingItemModel>[];
  for (final item in items) {
    final matchIdx = result.indexWhere(
      (existing) =>
          existing.id == item.id ||
          matchesAnyMangaTitle(existing.allTitles, item.allTitles),
    );
    if (matchIdx == -1) {
      result.add(item);
    } else {
      result[matchIdx] = mergeReadingItems(result[matchIdx], item);
    }
  }
  return result;
}
