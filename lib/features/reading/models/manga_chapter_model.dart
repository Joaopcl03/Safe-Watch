// ============================================================================
// Safe Watch — Manga Chapter & Pages Models
// ============================================================================

/// Representa um capítulo disponível para leitura.
class MangaChapterModel {
  const MangaChapterModel({
    required this.id,
    required this.mangaId,
    required this.chapter,
    required this.language,
    required this.pages,
    this.volume = '',
    this.title = '',
    this.scanlationGroup = '',
    this.publishedAt,
    this.externalUrl,
  });

  factory MangaChapterModel.fromMangaDexJson(
    Map<String, dynamic> json, {
    required String mangaId,
  }) {
    final attrs = json['attributes'] as Map<String, dynamic>? ?? const {};
    final rels = json['relationships'] as List<dynamic>? ?? const [];

    String scanName = '';
    for (final rel in rels) {
      if (rel is! Map<String, dynamic>) continue;
      if (rel['type'] == 'scanlation_group') {
        final rAttrs = rel['attributes'] as Map<String, dynamic>?;
        scanName = (rAttrs?['name'] ?? '').toString();
        if (scanName.isNotEmpty) break;
      }
    }

    final rawCh = attrs['chapter']?.toString().trim() ?? '';
    return MangaChapterModel(
      id: (json['id'] ?? '').toString(),
      mangaId: mangaId,
      chapter: rawCh.isNotEmpty ? rawCh : '0',
      volume: (attrs['volume'] ?? '').toString().trim(),
      title: (attrs['title'] ?? '').toString().trim(),
      language: (attrs['translatedLanguage'] ?? 'en').toString().toLowerCase(),
      pages: (attrs['pages'] as num?)?.toInt() ?? 0,
      scanlationGroup: scanName,
      publishedAt: DateTime.tryParse(
        (attrs['publishAt'] ?? attrs['readableAt'] ?? '').toString(),
      ),
      externalUrl: attrs['externalUrl']?.toString().trim(),
    );
  }

  final String id;
  final String mangaId;
  final String chapter;
  final String volume;
  final String title;
  final String language;
  final int pages;
  final String scanlationGroup;
  final DateTime? publishedAt;
  final String? externalUrl;

  /// Apenas capítulos com páginas hospedadas internamente (sem link pago externo).
  /// `pages == -1` indica fonte HTML onde a contagem só é conhecida ao abrir.
  bool get isReadableInApp =>
      (pages > 0 || pages == -1) &&
      (externalUrl == null || externalUrl!.isEmpty);

  /// Valor numérico do capítulo para ordenação (`"10.5"` -> `10.5`).
  double get numericChapter => double.tryParse(chapter) ?? -1.0;

  /// Rótulo compacto para grade 5 colunas (ex: `"01"`, `"10.5"`, `"120"`).
  String get shortLabel {
    final parsed = double.tryParse(chapter);
    if (parsed == null) return chapter;
    if (parsed == parsed.truncateToDouble()) {
      final n = parsed.toInt();
      return n < 10 ? n.toString().padLeft(2, '0') : '$n';
    }
    return chapter;
  }

  /// Rótulo do idioma em caixa alta (`"PT-BR"`, `"EN"`).
  String get languageBadge => language.toUpperCase();
}

/// Páginas (URLs de imagens) de um capítulo retornadas por qualquer fonte.
class MangaChapterPages {
  const MangaChapterPages({
    required this.baseUrl,
    required this.hash,
    required this.dataFiles,
    required this.dataSaverFiles,
    this.directUrls = const [],
    this.imageHeaders = const {},
  });

  const MangaChapterPages.direct(
    List<String> urls, {
    this.imageHeaders = const {},
  })  : baseUrl = '',
        hash = '',
        dataFiles = const [],
        dataSaverFiles = const [],
        directUrls = urls;

  factory MangaChapterPages.fromMangaDexAtHomeJson(Map<String, dynamic> json) {
    final chapter = json['chapter'] as Map<String, dynamic>? ?? const {};
    return MangaChapterPages(
      baseUrl: (json['baseUrl'] ?? '').toString(),
      hash: (chapter['hash'] ?? '').toString(),
      dataFiles: (chapter['data'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      dataSaverFiles: (chapter['dataSaver'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }

  final String baseUrl;
  final String hash;
  final List<String> dataFiles;
  final List<String> dataSaverFiles;
  final List<String> directUrls;
  final Map<String, String> imageHeaders;

  /// Retorna as URLs finais das páginas conforme modo economia de dados.
  List<String> pageUrls({bool dataSaver = false}) {
    if (directUrls.isNotEmpty) return directUrls;
    final useSaver = dataSaver && dataSaverFiles.isNotEmpty;
    final files = useSaver ? dataSaverFiles : dataFiles;
    final quality = useSaver ? 'data-saver' : 'data';
    if (baseUrl.isEmpty || hash.isEmpty || files.isEmpty) return const [];
    final normalizedBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return [for (final f in files) '$normalizedBase/$quality/$hash/$f'];
  }
}
