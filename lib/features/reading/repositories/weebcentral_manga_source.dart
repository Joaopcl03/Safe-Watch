import 'package:dio/dio.dart';
import 'package:safe_watch/features/reading/models/manga_chapter_model.dart';
import 'package:safe_watch/features/reading/models/manga_model.dart';
import 'package:safe_watch/features/reading/models/reading_item_model.dart';
import 'package:safe_watch/features/reading/repositories/html_parse_utils.dart';
import 'package:safe_watch/features/reading/repositories/manga_ptbr_helper.dart';
import 'package:safe_watch/features/reading/repositories/manga_source_interface.dart';

// ============================================================================
// Safe Watch — Fonte WeebCentral (EN) completa (sucessor do MangaSee123)
// ============================================================================

class WeebCentralMangaSource implements MangaSourceInterface {
  WeebCentralMangaSource({Dio? dio})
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

  static const _baseUrl = 'https://weebcentral.com';
  final Dio _dio;

  @override
  String get sourceId => 'weebcentral';

  @override
  String get displayName => 'WeebCentral (EN)';

  String? _mapIncludedType(String? langCode) => switch (langCode) {
        'ko' => 'Manhwa',
        'ja' => 'Manga',
        'zh' || 'zh-hk' => 'Manhua',
        _ => null,
      };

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
    final type = _mapIncludedType(originalLanguageFilter);
    final queries = buildProgressiveSearchQueries(query);
    for (final q in queries) {
      final params = <String, dynamic>{
        'text': q,
        'limit': limit,
        'offset': 0,
        'sort': 'Best Match',
        'order': 'Descending',
        'official': 'Any',
        'anime': 'Any',
        'adult': adultOnly ? 'True' : (allowErotica ? 'Any' : 'False'),
        'display_mode': 'Full Display',
        if (type != null) 'included_type': type,
      };
      final html = await _getHtml('/search/data', query: params);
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
    String? type;
    if (originalLanguages != null && originalLanguages.length == 1) {
      type = _mapIncludedType(originalLanguages.first);
    }
    final sort =
        orderField == 'latestUploadedChapter' ? 'Latest Updates' : 'Popularity';
    final params = <String, dynamic>{
      'limit': limit,
      'offset': 0,
      'sort': sort,
      'order': 'Descending',
      'official': 'Any',
      'anime': 'Any',
      'adult': adultOnly ? 'True' : (allowErotica ? 'Any' : 'False'),
      'display_mode': 'Full Display',
      if (type != null) 'included_type': type,
    };
    final html = await _getHtml('/search/data', query: params);
    final slice = parseSearchHtml(html).take(limit);
    return adultOnly
        ? slice.map((m) => m.copyWith(contentRating: 'erotica')).toList()
        : slice.toList();
  }

  @override
  Future<MangaModel> getMangaDetails(String mangaId) async {
    final html = await _getHtml('/series/$mangaId');
    return parseDetailsHtml(html, mangaId: mangaId);
  }

  @override
  Future<List<MangaChapterModel>> getChapters(
    String mangaId, {
    String preferredLanguage = 'both',
    bool allowErotica = false,
  }) async {
    final html = await _getHtml('/series/$mangaId/full-chapter-list');
    return parseChaptersHtml(html, mangaId: mangaId);
  }

  @override
  Future<MangaChapterPages> getChapterPages(String chapterId) async {
    final html = await _getHtml(
      '/chapters/$chapterId/images',
      query: const {
        'is_prev': 'False',
        'current_page': 1,
        'reading_style': 'long_strip',
      },
    );
    return MangaChapterPages.direct(parseChapterImagesHtml(html));
  }

  // ==========================================================================
  // Parsers estáticos (testáveis sem rede)
  // ==========================================================================

  /// Parseia os cards `<article class="bg-base-300 ...">` de `/search/data`.
  static List<MangaModel> parseSearchHtml(String html) {
    final results = <MangaModel>[];
    final seen = <String>{};
    final blocks = html.split(RegExp(r'<article\s+class="bg-base-300[^"]*">'));

    for (final block in blocks.skip(1)) {
      final idMatch =
          RegExp(r'/series/([A-Z0-9]+)/').firstMatch(block);
      if (idMatch == null) continue;
      final id = idMatch.group(1)!;
      if (!seen.add(id)) continue;

      final titleDivMatch = RegExp(
        r'<div[^>]*class="[^"]*text-ellipsis[^"]*"[^>]*>([\s\S]*?)</div>',
      ).firstMatch(block);
      final altMatch = RegExp(r'alt="([^"]+)"').firstMatch(block);
      var title = stripHtmlTags(titleDivMatch?.group(1) ?? '');
      if (title.isEmpty && altMatch != null) {
        title = decodeHtmlEntities(altMatch.group(1)!)
            .replaceFirst(RegExp(r'\s+cover$', caseSensitive: false), '')
            .trim();
      }

      String origLang = 'ja';
      final tipMatch = RegExp(r'data-tip="(Manhwa|Manhua|Manga|Comic)"',
              caseSensitive: false)
          .firstMatch(block);
      if (tipMatch != null) {
        origLang = switch (tipMatch.group(1)!.toLowerCase()) {
          'manhwa' => 'ko',
          'manhua' => 'zh',
          'manga' => 'ja',
          _ => 'en',
        };
      }

      results.add(
        MangaModel(
          id: id,
          sourceId: 'weebcentral',
          title: title.isNotEmpty ? title : id,
          coverThumbUrlOverride: 'https://temp.compsci88.com/cover/small/$id.webp',
          coverLargeUrlOverride:
              'https://temp.compsci88.com/cover/normal/$id.webp',
          originalLanguage: origLang,
          hasPtBr: false,
        ),
      );
    }

    return results;
  }

  /// Parseia sinopse, autor e tags de `/series/<ID>`.
  static MangaModel parseDetailsHtml(String html, {required String mangaId}) {
    final titleMatch = RegExp(
      r'<h1[^>]*>([\s\S]*?)</h1>',
    ).firstMatch(html);
    final title = stripHtmlTags(titleMatch?.group(1) ?? '');

    final descMatch = RegExp(
      r'Description</strong>\s*<p[^>]*>([\s\S]*?)</p>',
      caseSensitive: false,
    ).firstMatch(html);
    final description = stripHtmlTags(descMatch?.group(1) ?? '');

    final authorMatch = RegExp(
      r'Author\(s\)</strong>[\s\S]*?<a[^>]*>([\s\S]*?)</a>',
      caseSensitive: false,
    ).firstMatch(html);
    final author = stripHtmlTags(authorMatch?.group(1) ?? '');

    final tags = <String>[];
    final tagsSection = RegExp(
      r'Tags\(s\)</strong>([\s\S]*?)</li>',
      caseSensitive: false,
    ).firstMatch(html);
    if (tagsSection != null) {
      for (final m
          in RegExp(r'<a[^>]*>([\s\S]*?)</a>').allMatches(tagsSection.group(1)!)) {
        final t = stripHtmlTags(m.group(1)!);
        if (t.isNotEmpty) tags.add(translateMangaTagToPtBr(t));
      }
    }

    final altTitles = <String>[];
    final assocSection = RegExp(
      r'Associated Name\(s\)</strong>\s*<ul[^>]*>([\s\S]*?)</ul>',
      caseSensitive: false,
    ).firstMatch(html);
    if (assocSection != null) {
      final normTitle = normalizeMangaTitleKey(title);
      for (final m
          in RegExp(r'<li[^>]*>([\s\S]*?)</li>').allMatches(assocSection.group(1)!)) {
        final alt = stripHtmlTags(m.group(1)!);
        final key = normalizeMangaTitleKey(alt);
        if (alt.isNotEmpty &&
            key.isNotEmpty &&
            key != normTitle &&
            !altTitles.any((e) => normalizeMangaTitleKey(e) == key)) {
          altTitles.add(alt);
        }
      }
    }

    var status = '';
    if (RegExp(r'Status</strong>[\s\S]*?Ongoing', caseSensitive: false)
        .hasMatch(html)) {
      status = 'ongoing';
    } else if (RegExp(r'Status</strong>[\s\S]*?Complete', caseSensitive: false)
        .hasMatch(html)) {
      status = 'completed';
    } else if (RegExp(r'Status</strong>[\s\S]*?Hiatus', caseSensitive: false)
        .hasMatch(html)) {
      status = 'hiatus';
    }

    var origLang = 'ja';
    if (RegExp(r'Type</strong>[\s\S]*?Manhwa', caseSensitive: false)
        .hasMatch(html)) {
      origLang = 'ko';
    } else if (RegExp(r'Type</strong>[\s\S]*?Manhua', caseSensitive: false)
        .hasMatch(html)) {
      origLang = 'zh';
    }

    final isAdultContent = RegExp(
          r'Adult</strong>[\s\S]{0,120}?Yes',
          caseSensitive: false,
        ).hasMatch(html) ||
        tags.any((t) {
          final lower = t.toLowerCase();
          return lower == 'adult' ||
              lower == 'smut' ||
              lower == 'hentai' ||
              lower == 'erotica';
        });

    return MangaModel(
      id: mangaId,
      sourceId: 'weebcentral',
      title: title.isNotEmpty ? title : mangaId,
      description: description,
      descriptionLanguage: description.isNotEmpty ? 'en' : '',
      coverThumbUrlOverride:
          'https://temp.compsci88.com/cover/small/$mangaId.webp',
      coverLargeUrlOverride:
          'https://temp.compsci88.com/cover/normal/$mangaId.webp',
      author: author,
      status: status,
      originalLanguage: origLang,
      contentRating: isAdultContent ? 'erotica' : 'safe',
      tags: tags,
      hasPtBr: false,
      altTitles: altTitles,
    );
  }

  /// Parseia os links `/chapters/<ID>` de `/series/<ID>/full-chapter-list`.
  static List<MangaChapterModel> parseChaptersHtml(
    String html, {
    required String mangaId,
  }) {
    final byKey = <String, MangaChapterModel>{};
    final linkMatches = RegExp(
      r'<a\s+href="(?:https?://[^/]+)?/chapters/([A-Z0-9]+)"[^>]*>([\s\S]*?)</a>',
    ).allMatches(html);

    for (final m in linkMatches) {
      final chId = m.group(1)!;
      final body = m.group(2)!;
      final textMatch = RegExp(r'<span class="">([\s\S]*?)</span>')
          .firstMatch(body);
      final label = stripHtmlTags(textMatch?.group(1) ?? body);
      final number = extractChapterNumberFromText(label);
      final key = normalizeChapterKey(number);
      if (byKey.containsKey(key)) continue;

      final dtMatch = RegExp(r'datetime="([^"]+)"').firstMatch(body);
      byKey[key] = MangaChapterModel(
        id: chId,
        mangaId: mangaId,
        chapter: number,
        title: label,
        language: 'en',
        pages: -1,
        scanlationGroup: 'WeebCentral',
        publishedAt: dtMatch != null ? DateTime.tryParse(dtMatch.group(1)!) : null,
      );
    }

    final chapters = byKey.values.toList()
      ..sort((a, b) => a.numericChapter.compareTo(b.numericChapter));
    return chapters;
  }

  /// Parseia as URLs de imagens retornadas por `/chapters/<ID>/images`.
  static List<String> parseChapterImagesHtml(String html) {
    final urls = <String>[];
    final seen = <String>{};
    for (final m in RegExp(r'<img[^>]+src="(https://[^"]+)"').allMatches(html)) {
      final url = decodeHtmlEntities(m.group(1)!.trim());
      if (url.contains('/static/') || !seen.add(url)) continue;
      urls.add(url);
    }
    return urls;
  }
}
