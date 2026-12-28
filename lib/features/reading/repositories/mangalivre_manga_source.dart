import 'package:dio/dio.dart';
import 'package:safe_watch/features/reading/models/manga_chapter_model.dart';
import 'package:safe_watch/features/reading/models/manga_model.dart';
import 'package:safe_watch/features/reading/models/reading_item_model.dart';
import 'package:safe_watch/features/reading/repositories/html_parse_utils.dart';
import 'package:safe_watch/features/reading/repositories/manga_ptbr_helper.dart';
import 'package:safe_watch/features/reading/repositories/manga_source_interface.dart';

// ============================================================================
// Safe Watch — Fonte MangaLivre (PT-BR) sem lacunas de DMCA
// ============================================================================

class MangaLivreMangaSource implements MangaSourceInterface {
  MangaLivreMangaSource({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: _baseUrl,
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 20),
                headers: const {
                  'User-Agent': 'SafeWatch/1.0',
                  'Accept': 'text/html,application/xhtml+xml',
                },
                responseType: ResponseType.plain,
              ),
            );

  static const _baseUrl = 'https://mangalivre.blog';
  final Dio _dio;

  @override
  String get sourceId => 'mangalivre';

  @override
  String get displayName => 'MangaLivre (PT-BR)';

  Future<String> _getHtml(String path, {Map<String, dynamic>? query}) async {
    final response = await _dio.get<String>(
      path,
      queryParameters: query,
      options: Options(responseType: ResponseType.plain),
    );
    return response.data ?? '';
  }

  @override
  Future<List<MangaModel>> searchManga(
    String query, {
    String? originalLanguageFilter,
    bool allowErotica = false,
    bool adultOnly = false,
    String preferredLanguage = 'both',
    int limit = 20,
  }) async {
    final queries = buildProgressiveSearchQueries(query);
    for (final q in queries) {
      final html = await _getHtml('/', query: {'s': q});
      final parsed = parseSearchHtml(html);
      if (parsed.isNotEmpty) {
        final slice = parsed.take(limit);
        return adultOnly
            ? slice.map((m) => m.copyWith(contentRating: 'erotica')).toList()
            : slice.toList();
      }
    }
    return const [];
  }

  @override
  Future<List<MangaModel>> getPopular({
    List<String>? originalLanguages,
    bool allowErotica = false,
    bool adultOnly = false,
    String preferredLanguage = 'both',
    String orderField = 'followedCount',
    int limit = 18,
  }) async {
    // `?s=a` retorna 24 cards `.manga-card` com capas válidas; `/manga/` serve
    // como fallback caso a busca retorne vazia.
    final html = orderField == 'latestUploadedChapter'
        ? await _getHtml('/manga/')
        : await _getHtml('/', query: {'s': 'a'});
    var parsed = parseSearchHtml(html);
    if (parsed.isEmpty && orderField != 'latestUploadedChapter') {
      final fallbackHtml = await _getHtml('/manga/');
      parsed = parseSearchHtml(fallbackHtml);
    }
    final slice = parsed.take(limit);
    return adultOnly
        ? slice.map((m) => m.copyWith(contentRating: 'erotica')).toList()
        : slice.toList();
  }

  @override
  Future<MangaModel> getMangaDetails(String mangaId) async {
    final html = await _getHtml('/manga/$mangaId/');
    return parseDetailsHtml(html, mangaId: mangaId);
  }

  @override
  Future<List<MangaChapterModel>> getChapters(
    String mangaId, {
    String preferredLanguage = 'both',
    bool allowErotica = false,
  }) async {
    final html = await _getHtml('/manga/$mangaId/');
    return parseChaptersHtml(html, mangaId: mangaId);
  }

  @override
  Future<MangaChapterPages> getChapterPages(String chapterId) async {
    final html = await _getHtml('/capitulo/$chapterId/');
    final urls = parseChapterImagesHtml(html);
    return MangaChapterPages.direct(urls);
  }

  // ==========================================================================
  // Parsers estáticos (testáveis sem rede)
  // ==========================================================================

  /// Parseia cards `.manga-card` (busca) e `.home-manga-card` (catálogo).
  static List<MangaModel> parseSearchHtml(String html) {
    final results = <MangaModel>[];
    final seen = <String>{};

    // Formato 1: `<div class="manga-card"> ...` (resultados de busca)
    final searchBlocks = html.split(RegExp(r'<div\s+class="manga-card">'));
    if (searchBlocks.length > 1) {
      for (final block in searchBlocks.skip(1)) {
        final slugMatch = RegExp(
          r'href="https?://[^/]+/manga/([a-zA-Z0-9_-]+)/?"',
        ).firstMatch(block);
        if (slugMatch == null) continue;
        final slug = slugMatch.group(1)!;
        if (slug == 'feed' || !seen.add(slug)) continue;

        final imgMatch =
            RegExp(r'<img[^>]+src="([^"]+)"[^>]*>').firstMatch(block);
        final cover = imgMatch?.group(1)?.trim() ?? '';

        final titleMatch = RegExp(
          r'<h3[^>]*class="manga-card-title"[^>]*>([\s\S]*?)</h3>',
        ).firstMatch(block);
        final altMatch =
            RegExp(r'alt="([^"]+)"').firstMatch(imgMatch?.group(0) ?? '');
        final title = stripHtmlTags(
          titleMatch?.group(1) ?? altMatch?.group(1) ?? slug,
        );

        final chMatch = RegExp(
          r'<span[^>]*class="chapter-number"[^>]*>([\s\S]*?)</span>',
        ).firstMatch(block);
        final lastChapter = chMatch != null
            ? extractChapterNumberFromText(stripHtmlTags(chMatch.group(1)!))
            : '';

        results.add(
          MangaModel(
            id: slug,
            sourceId: 'mangalivre',
            title: title.isNotEmpty ? title : slug,
            coverThumbUrlOverride: cover,
            coverLargeUrlOverride: cover,
            originalLanguage: 'ko',
            lastChapter: lastChapter,
            hasPtBr: true,
          ),
        );
      }
      if (results.isNotEmpty) return results;
    }

    // Formato 2: `<article class="home-manga-card"> ...` (`/manga/`)
    final archiveBlocks =
        html.split(RegExp(r'<article\s+class="home-manga-card">'));
    if (archiveBlocks.length > 1) {
      for (final block in archiveBlocks.skip(1)) {
        final slugMatch = RegExp(
          r'href="https?://[^/]+/manga/([a-zA-Z0-9_-]+)/?"',
        ).firstMatch(block);
        if (slugMatch == null) continue;
        final slug = slugMatch.group(1)!;
        if (slug == 'feed' || !seen.add(slug)) continue;

        final imgMatch =
            RegExp(r'<img[^>]+src="([^"]+)"[^>]*>').firstMatch(block);
        final cover = imgMatch?.group(1)?.trim() ?? '';
        final titleMatch = RegExp(
          r'<h3[^>]*>[\s\S]*?<a[^>]*>([\s\S]*?)</a>',
        ).firstMatch(block);
        final altMatch =
            RegExp(r'alt="([^"]+)"').firstMatch(imgMatch?.group(0) ?? '');
        final title = stripHtmlTags(
          titleMatch?.group(1) ?? altMatch?.group(1) ?? slug,
        );

        final isMangaBadge =
            RegExp(r'◆\s*MANGA', caseSensitive: false).hasMatch(block);

        results.add(
          MangaModel(
            id: slug,
            sourceId: 'mangalivre',
            title: title.isNotEmpty ? title : slug,
            coverThumbUrlOverride: cover,
            coverLargeUrlOverride: cover,
            originalLanguage: isMangaBadge ? 'ja' : 'ko',
            hasPtBr: true,
          ),
        );
      }
    }

    return results;
  }

  /// Parseia detalhes da página `/manga/<slug>/`.
  static MangaModel parseDetailsHtml(String html, {required String mangaId}) {
    final coverMatch = RegExp(
      r'<img[^>]+src="([^"]+)"[^>]*class="[^"]*manga-cover-image[^"]*"',
    ).firstMatch(html);
    final coverMatchAlt = RegExp(
      r'<img[^>]+class="[^"]*manga-cover-image[^"]*"[^>]+src="([^"]+)"',
    ).firstMatch(html);
    final cover = (coverMatch?.group(1) ?? coverMatchAlt?.group(1) ?? '').trim();

    final titleMatch = RegExp(
      r'<h1[^>]*class="[^"]*manga-title[^"]*"[^>]*>([\s\S]*?)</h1>',
    ).firstMatch(html);
    final title = stripHtmlTags(titleMatch?.group(1) ?? '');

    final synMatch = RegExp(
      r'<div[^>]*class="[^"]*synopsis-content[^"]*"[^>]*>([\s\S]*?)</div>',
    ).firstMatch(html);
    final description = stripHtmlTags(synMatch?.group(1) ?? '');

    final tagsBlockMatch = RegExp(
      r'<div[^>]*class="[^"]*manga-tags[^"]*"[^>]*>([\s\S]*?)</div>',
    ).firstMatch(html);
    final tags = <String>[];
    if (tagsBlockMatch != null) {
      for (final m in RegExp(r'<a[^>]*>([\s\S]*?)</a>')
          .allMatches(tagsBlockMatch.group(1)!)) {
        final t = stripHtmlTags(m.group(1)!);
        if (t.isNotEmpty) tags.add(translateMangaTagToPtBr(t));
      }
    }

    return MangaModel(
      id: mangaId,
      sourceId: 'mangalivre',
      title: title.isNotEmpty ? title : mangaId,
      description: description,
      descriptionLanguage: description.isNotEmpty ? 'pt-br' : '',
      coverThumbUrlOverride: cover,
      coverLargeUrlOverride: cover,
      originalLanguage: 'ko',
      tags: tags,
      hasPtBr: true,
    );
  }

  /// Parseia todos os links `/capitulo/<slug>/` na página da obra.
  static List<MangaChapterModel> parseChaptersHtml(
    String html, {
    required String mangaId,
  }) {
    final byKey = <String, MangaChapterModel>{};
    final matches = RegExp(
      r'href="https?://[^/]+/capitulo/([a-zA-Z0-9_-]+)/?"',
    ).allMatches(html);

    for (final m in matches) {
      final slug = m.group(1)!;
      final number = extractChapterNumberFromText('', urlFallback: slug);
      final key = normalizeChapterKey(number);
      if (byKey.containsKey(key)) continue;

      byKey[key] = MangaChapterModel(
        id: slug,
        mangaId: mangaId,
        chapter: number,
        language: 'pt-br',
        pages: -1,
        scanlationGroup: 'MangaLivre',
      );
    }

    final chapters = byKey.values.toList()
      ..sort((a, b) => a.numericChapter.compareTo(b.numericChapter));
    return chapters;
  }

  /// Parseia as URLs de páginas dentro do leitor `.chapter-images`.
  static List<String> parseChapterImagesHtml(String html) {
    final sectionStart = html.indexOf('class="chapter-images"');
    final scope = sectionStart >= 0 ? html.substring(sectionStart) : html;

    final urls = <String>[];
    final seen = <String>{};

    // Prioriza `<img ... class="chapter-image" ...>`
    final imgTags = RegExp(r'<img[^>]+>').allMatches(scope);
    for (final tagMatch in imgTags) {
      final tag = tagMatch.group(0)!;
      if (!tag.contains('chapter-image') && sectionStart < 0) continue;
      if (sectionStart >= 0 &&
          tag.contains('flagcdn') ) {
        continue;
      }

      final srcMatch = RegExp(r'data-src="([^"]+)"').firstMatch(tag) ??
          RegExp(r'src="([^"]+)"').firstMatch(tag);
      final url = srcMatch?.group(1)?.trim() ?? '';
      if (url.isEmpty ||
          !url.startsWith('http') ||
          url.startsWith('data:') ||
          !seen.add(url)) {
        continue;
      }
      if (!tag.contains('chapter-image')) {
        // Quando saímos da área de páginas (ex: rodapé/comentários), para.
        if (urls.isNotEmpty) break;
        continue;
      }
      urls.add(url);
    }

    return urls;
  }
}
