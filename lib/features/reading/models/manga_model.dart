import 'package:safe_watch/features/reading/repositories/manga_ptbr_helper.dart';

// ============================================================================
// Safe Watch — Manga / Manhwa Model
// ============================================================================

/// Tipo de publicação de leitura.
enum MangaContentType {
  manga('Mangá'),
  manhwa('Manhwa'),
  manhua('Manhua'),
  comic('HQ');

  const MangaContentType(this.label);
  final String label;
}

/// Modo de leitura suportado pelo leitor nativo.
enum MangaReadingMode {
  webtoon('Webtoon (Vertical)'),
  pagedLtr('Páginas (Esq → Dir)'),
  pagedRtl('Mangá (Dir → Esq)');

  const MangaReadingMode(this.label);
  final String label;

  static MangaReadingMode fromName(String? raw, {String origLang = 'ja'}) {
    for (final mode in MangaReadingMode.values) {
      if (mode.name == raw) return mode;
    }
    return (origLang == 'ko' || origLang == 'zh' || origLang == 'zh-hk')
        ? MangaReadingMode.webtoon
        : MangaReadingMode.pagedRtl;
  }
}

/// Status da obra na biblioteca do usuário.
enum MangaLibraryStatus {
  reading('Lendo'),
  planToRead('Quero ler'),
  completed('Concluído'),
  onHold('Pausado'),
  dropped('Dropado');

  const MangaLibraryStatus(this.label);
  final String label;

  static MangaLibraryStatus fromName(String? raw) {
    for (final s in MangaLibraryStatus.values) {
      if (s.name == raw) return s;
    }
    return MangaLibraryStatus.planToRead;
  }
}

/// Modelo imutável de um mangá ou manhwa retornado por qualquer fonte.
class MangaModel {
  const MangaModel({
    required this.id,
    required this.sourceId,
    required this.title,
    this.description = '',
    this.descriptionLanguage = '',
    this.coverFileName = '',
    this.coverThumbUrlOverride = '',
    this.coverLargeUrlOverride = '',
    this.author = '',
    this.artist = '',
    this.status = '',
    this.originalLanguage = 'ja',
    this.contentRating = 'safe',
    this.year,
    this.tags = const [],
    this.altTitles = const [],
    this.lastChapter = '',
    this.hasPtBr,
  });

  /// Cria um [MangaModel] a partir do JSON retornado pela API do MangaDex.
  factory MangaModel.fromMangaDexJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString();
    final attrs = json['attributes'] as Map<String, dynamic>? ?? const {};
    final rels = json['relationships'] as List<dynamic>? ?? const [];

    bool isShortAcronym(String value) {
      final t = value.trim();
      if (t.length <= 4 && t == t.toUpperCase() && !t.contains(' ')) {
        return true;
      }
      return false;
    }

    String pickBestTitleCandidate(List<String> candidates) {
      if (candidates.isEmpty) return '';
      for (final c in candidates) {
        if (c.length >= 4 && !isShortAcronym(c)) return c;
      }
      return candidates.first;
    }

    String pickPreferredTitle(Map<String, dynamic> attrsMap) {
      final titleMap = attrsMap['title'];
      final alts = attrsMap['altTitles'] as List<dynamic>? ?? const [];

      // 1) Procura pt-br -> pt -> en tanto em `title` quanto em `altTitles`
      //    antes de cair em títulos romanizados como `ko-ro` / `ja-ro`.
      for (final lang in const ['pt-br', 'pt', 'en']) {
        final candidates = <String>[];
        if (titleMap is Map && titleMap[lang] != null) {
          final v = titleMap[lang].toString().trim();
          if (v.isNotEmpty) candidates.add(v);
        }
        for (final entry in alts) {
          if (entry is Map && entry[lang] != null) {
            final v = entry[lang].toString().trim();
            if (v.isNotEmpty) candidates.add(v);
          }
        }
        final picked = pickBestTitleCandidate(candidates);
        if (picked.isNotEmpty) return picked;
      }

      // 2) Fallback para qualquer valor em `attrs['title']` (ex: ko-ro, ja-ro).
      if (titleMap is Map) {
        for (final v in titleMap.values) {
          final s = v?.toString().trim() ?? '';
          if (s.isNotEmpty) return s;
        }
      }
      return '';
    }

    (String, String) pickLocalizedWithLang(dynamic rawMap) {
      if (rawMap is Map) {
        for (final lang in const ['pt-br', 'pt', 'en']) {
          final v = rawMap[lang];
          if (v != null && v.toString().trim().isNotEmpty) {
            return (v.toString().trim(), lang);
          }
        }
        for (final entry in rawMap.entries) {
          final v = entry.value?.toString().trim() ?? '';
          if (v.isNotEmpty) {
            return (v, entry.key.toString().toLowerCase());
          }
        }
      }
      return ('', '');
    }

    final title = pickPreferredTitle(attrs);
    final (description, descriptionLanguage) =
        pickLocalizedWithLang(attrs['description']);

    String coverFileName = '';
    String author = '';
    String artist = '';
    for (final rel in rels) {
      if (rel is! Map<String, dynamic>) continue;
      final type = rel['type']?.toString() ?? '';
      final relAttrs = rel['attributes'] as Map<String, dynamic>?;
      if (type == 'cover_art' && relAttrs != null && coverFileName.isEmpty) {
        coverFileName = (relAttrs['fileName'] ?? '').toString();
      } else if (type == 'author' && relAttrs != null && author.isEmpty) {
        author = (relAttrs['name'] ?? '').toString();
      } else if (type == 'artist' && relAttrs != null && artist.isEmpty) {
        artist = (relAttrs['name'] ?? '').toString();
      }
    }

    final rawTags = attrs['tags'] as List<dynamic>? ?? const [];
    final tags = <String>[];
    for (final t in rawTags) {
      if (t is! Map<String, dynamic>) continue;
      final tAttrs = t['attributes'] as Map<String, dynamic>?;
      final (rawName, _) = pickLocalizedWithLang(tAttrs?['name']);
      if (rawName.isNotEmpty) tags.add(translateMangaTagToPtBr(rawName));
    }

    final rawAvailLangs = attrs['availableTranslatedLanguages'];
    bool? hasPtBr;
    if (rawAvailLangs is List && rawAvailLangs.isNotEmpty) {
      hasPtBr = rawAvailLangs.any((e) {
        final lang = e?.toString().toLowerCase() ?? '';
        return lang == 'pt-br' || lang == 'pt';
      });
    }

    final collectedAlts = <String>[];
    final seenAltKeys = <String>{title.toLowerCase().trim()};
    void addAlt(dynamic raw) {
      final s = raw?.toString().trim() ?? '';
      if (s.length < 3) return;
      final k = s.toLowerCase();
      if (seenAltKeys.add(k)) collectedAlts.add(s);
    }

    final titleMap = attrs['title'];
    if (titleMap is Map) {
      for (final lang in const ['pt-br', 'pt', 'en', 'ko-ro', 'ja-ro']) {
        addAlt(titleMap[lang]);
      }
    }
    final rawAltList = attrs['altTitles'];
    if (rawAltList is List) {
      for (final lang in const ['pt-br', 'pt', 'en', 'ko-ro', 'ja-ro']) {
        for (final entry in rawAltList) {
          if (entry is Map) addAlt(entry[lang]);
        }
      }
    }

    return MangaModel(
      id: id,
      sourceId: 'mangadex',
      title: title.isNotEmpty ? title : 'Sem título',
      description: description,
      descriptionLanguage: descriptionLanguage,
      coverFileName: coverFileName,
      author: author,
      artist: artist,
      status: (attrs['status'] ?? '').toString(),
      originalLanguage: (attrs['originalLanguage'] ?? 'ja').toString(),
      contentRating: (attrs['contentRating'] ?? 'safe').toString(),
      year: (attrs['year'] as num?)?.toInt(),
      tags: tags,
      altTitles: collectedAlts,
      lastChapter: (attrs['lastChapter'] ?? '').toString(),
      hasPtBr: hasPtBr,
    );
  }

  final String id;
  final String sourceId;
  final String title;
  final String description;
  final String descriptionLanguage;
  final String coverFileName;
  final String coverThumbUrlOverride;
  final String coverLargeUrlOverride;
  final String author;
  final String artist;
  final String status;
  final String originalLanguage;
  final String contentRating;
  final int? year;
  final List<String> tags;
  final List<String> altTitles;
  final String lastChapter;
  final bool? hasPtBr;

  MangaContentType get contentType => switch (originalLanguage.toLowerCase()) {
        'ko' => MangaContentType.manhwa,
        'zh' || 'zh-hk' => MangaContentType.manhua,
        'ja' => MangaContentType.manga,
        _ => MangaContentType.comic,
      };

  MangaReadingMode get defaultReadingMode =>
      (originalLanguage == 'ko' ||
              originalLanguage == 'zh' ||
              originalLanguage == 'zh-hk')
          ? MangaReadingMode.webtoon
          : MangaReadingMode.pagedRtl;

  String get statusLabelPt => switch (status.toLowerCase()) {
        'ongoing' => 'Em andamento',
        'completed' => 'Concluído',
        'hiatus' => 'Em hiato',
        'cancelled' => 'Cancelado',
        _ => 'Desconhecido',
      };

  bool get isCompleted => status.toLowerCase() == 'completed';

  bool get isAdult {
    final r = contentRating.toLowerCase();
    return r == 'erotica' || r == 'pornographic';
  }

  MangaModel copyWith({
    String? contentRating,
    List<String>? altTitles,
  }) {
    return MangaModel(
      id: id,
      sourceId: sourceId,
      title: title,
      description: description,
      descriptionLanguage: descriptionLanguage,
      coverFileName: coverFileName,
      coverThumbUrlOverride: coverThumbUrlOverride,
      coverLargeUrlOverride: coverLargeUrlOverride,
      author: author,
      artist: artist,
      status: status,
      originalLanguage: originalLanguage,
      contentRating: contentRating ?? this.contentRating,
      year: year,
      tags: tags,
      altTitles: altTitles ?? this.altTitles,
      lastChapter: lastChapter,
      hasPtBr: hasPtBr,
    );
  }

  String get sourceDisplayName => switch (sourceId) {
        'mangadex' => 'MangaDex',
        'mangalivre' => 'MangaLivre',
        'weebcentral' => 'WeebCentral',
        'consumet' => 'Consumet',
        _ when sourceId.startsWith('custom:') => 'Fonte externa',
        _ => sourceId,
      };

  /// Capa leve (256px) ideal para grades e listas.
  String get coverThumbUrl {
    if (coverThumbUrlOverride.isNotEmpty) return coverThumbUrlOverride;
    if (sourceId == 'mangadex' && id.isNotEmpty && coverFileName.isNotEmpty) {
      return 'https://uploads.mangadex.org/covers/$id/$coverFileName.256.jpg';
    }
    return '';
  }

  /// Capa em maior resolução (512px) ideal para a tela de detalhes.
  String get coverLargeUrl {
    if (coverLargeUrlOverride.isNotEmpty) return coverLargeUrlOverride;
    if (sourceId == 'mangadex' && id.isNotEmpty && coverFileName.isNotEmpty) {
      return 'https://uploads.mangadex.org/covers/$id/$coverFileName.512.jpg';
    }
    return coverThumbUrl;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'sourceId': sourceId,
        'title': title,
        'description': description,
        'descriptionLanguage': descriptionLanguage,
        'coverFileName': coverFileName,
        'coverThumbUrlOverride': coverThumbUrlOverride,
        'coverLargeUrlOverride': coverLargeUrlOverride,
        'author': author,
        'artist': artist,
        'status': status,
        'originalLanguage': originalLanguage,
        'contentRating': contentRating,
        'year': year,
        'tags': tags,
        if (altTitles.isNotEmpty) 'altTitles': altTitles,
        'lastChapter': lastChapter,
        if (hasPtBr != null) 'hasPtBr': hasPtBr,
      };

  factory MangaModel.fromJson(Map<String, dynamic> json) {
    return MangaModel(
      id: (json['id'] ?? '').toString(),
      sourceId: (json['sourceId'] ?? 'mangadex').toString(),
      title: (json['title'] ?? 'Sem título').toString(),
      description: (json['description'] ?? '').toString(),
      descriptionLanguage: (json['descriptionLanguage'] ?? '').toString(),
      coverFileName: (json['coverFileName'] ?? '').toString(),
      coverThumbUrlOverride: (json['coverThumbUrlOverride'] ?? '').toString(),
      coverLargeUrlOverride: (json['coverLargeUrlOverride'] ?? '').toString(),
      author: (json['author'] ?? '').toString(),
      artist: (json['artist'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      originalLanguage: (json['originalLanguage'] ?? 'ja').toString(),
      contentRating: (json['contentRating'] ?? 'safe').toString(),
      year: (json['year'] as num?)?.toInt(),
      tags: (json['tags'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      altTitles: (json['altTitles'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      lastChapter: (json['lastChapter'] ?? '').toString(),
      hasPtBr: json['hasPtBr'] as bool?,
    );
  }
}
