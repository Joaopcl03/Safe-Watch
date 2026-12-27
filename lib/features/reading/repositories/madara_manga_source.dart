import 'package:dio/dio.dart';
import 'package:safe_watch/core/utils/url_security.dart';
import 'package:safe_watch/features/reading/models/custom_manga_source_config.dart';
import 'package:safe_watch/features/reading/models/manga_chapter_model.dart';
import 'package:safe_watch/features/reading/models/manga_model.dart';
import 'package:safe_watch/features/reading/models/reading_item_model.dart';
import 'package:safe_watch/features/reading/repositories/html_parse_utils.dart';
import 'package:safe_watch/features/reading/repositories/manga_ptbr_helper.dart';
import 'package:safe_watch/features/reading/repositories/manga_source_interface.dart';

// ============================================================================
// Safe Watch — Conector Genérico WordPress / Madara (configurado pelo usuário)
// ============================================================================

class MadaraMangaSource implements MangaSourceInterface {
  MadaraMangaSource(this.config, {Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: config.normalizedBaseUrl,
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 22),
                headers: {
                  'User-Agent': 'SafeWatch/1.0',
                  'Accept': 'text/html,application/xhtml+xml',
                  'Referer': '${config.normalizedBaseUrl}/',
                },
                responseType: ResponseType.plain,
              ),
            );

  final CustomMangaSourceConfig config;
  final Dio _dio;

  @override
  String get sourceId => config.sourceId;

  @override
  String get displayName => config.name;

  Future<(String, Uri)> _getHtmlWithUri(
    String pathOrUrl, {
    Map<String, dynamic>? query,
  }) async {
    final target = _isAbsoluteHttpUrl(pathOrUrl)
        ? pathOrUrl
        : (pathOrUrl.startsWith('/') ? pathOrUrl : '/$pathOrUrl');
    final targetUri = _isAbsoluteHttpUrl(target) ? Uri.tryParse(target) : null;
    final referer = (targetUri != null && targetUri.hasScheme)
        ? '${_originOf(targetUri)}/'
        : '${config.normalizedBaseUrl}/';
    final response = await _dio.get<String>(
      target,
      queryParameters: query,
      options: Options(
        responseType: ResponseType.plain,
        headers: {'Referer': referer},
      ),
    );
    return (response.data ?? '', response.realUri);
  }

  Future<String> _getHtml(String path, {Map<String, dynamic>? query}) async {
    final (html, _) = await _getHtmlWithUri(path, query: query);
    return html;
  }

  Future<String> _postHtml(String pathOrUrl) async {
    final target = _isAbsoluteHttpUrl(pathOrUrl)
        ? pathOrUrl
        : (pathOrUrl.startsWith('/') ? pathOrUrl : '/$pathOrUrl');
    final targetUri = _isAbsoluteHttpUrl(target) ? Uri.tryParse(target) : null;
    final referer = (targetUri != null && targetUri.hasScheme)
        ? '${_originOf(targetUri)}/'
        : '${config.normalizedBaseUrl}/';
    final response = await _dio.post<String>(
      target,
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          'X-Requested-With': 'XMLHttpRequest',
          'Referer': referer,
        },
      ),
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
      final html = await _getHtml(
        '/',
        query: {'s': q, 'post_type': 'wp-manga'},
      );
      final parsed = parseSearchHtml(html, config: config);
      if (parsed.isNotEmpty) {
        return parsed.take(limit).toList();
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
    var html = await _getHtml('/');
    var parsed = parseSearchHtml(html, config: config);
    if (parsed.isEmpty) {
      html = await _getHtml(
        '/',
        query: {
          's': '',
          'post_type': 'wp-manga',
          'm_orderby': orderField == 'latestUploadedChapter'
              ? 'latest'
              : 'views',
        },
      );
      parsed = parseSearchHtml(html, config: config);
    }
    return parsed.take(limit).toList();
  }

  @override
  Future<MangaModel> getMangaDetails(String mangaId) async {
    final (html, _) = await _getHtmlWithUri(_resolveRequestUrl(mangaId));
    return parseDetailsHtml(html, mangaId: mangaId, config: config);
  }

  @override
  Future<List<MangaChapterModel>> getChapters(
    String mangaId, {
    String preferredLanguage = 'both',
    bool allowErotica = false,
  }) async {
    final (html, realUri) = await _getHtmlWithUri(_resolveRequestUrl(mangaId));
    var chapters = parseChaptersHtml(html, mangaId: mangaId, config: config);
    if (chapters.isEmpty) {
      try {
        final ajaxTarget = realUri.hasScheme
            ? _resolveRequestUrl(realUri.toString(), suffix: 'ajax/chapters')
            : _resolveRequestUrl(mangaId, suffix: 'ajax/chapters');
        final ajaxHtml = await _postHtml(ajaxTarget);
        chapters =
            parseChaptersHtml(ajaxHtml, mangaId: mangaId, config: config);
      } catch (_) {}
    }
    return chapters;
  }

  Future<List<String>> _resolveImageHostRedirects(
    List<String> urls, {
    required String refererOrigin,
  }) async {
    if (urls.isEmpty) return urls;
    final firstUri = Uri.tryParse(urls.first);
    if (firstUri == null || !firstUri.hasScheme) return urls;

    final initialOrigin = _originOf(firstUri);
    var currentOrigin = initialOrigin;
    var probeUrl = urls.first;

    for (var hop = 0; hop < 3; hop++) {
      try {
        final resp = await _dio.head<void>(
          probeUrl,
          options: Options(
            followRedirects: false,
            validateStatus: (s) => s != null && s < 500,
            receiveTimeout: const Duration(seconds: 5),
            headers: {
              'User-Agent': 'SafeWatch/1.0',
              'Referer': '$refererOrigin/',
            },
          ),
        );
        final status = resp.statusCode ?? 0;
        if (status == 301 ||
            status == 302 ||
            status == 303 ||
            status == 307 ||
            status == 308) {
          final loc = resp.headers.value('location')?.trim() ?? '';
          final match = RegExp(r'^https://[^/\s]+', caseSensitive: false)
              .firstMatch(loc);
          if (match == null) break;
          final nextOrigin = match.group(0)!;
          if (!isSafePublicHttpsUrl(nextOrigin)) break;
          if (nextOrigin.toLowerCase() == currentOrigin.toLowerCase()) break;
          probeUrl =
              rewriteImageOrigin([probeUrl], currentOrigin, nextOrigin).first;
          currentOrigin = nextOrigin;
        } else {
          break;
        }
      } catch (_) {
        break;
      }
    }

    if (currentOrigin.toLowerCase() != initialOrigin.toLowerCase()) {
      return rewriteImageOrigin(urls, initialOrigin, currentOrigin);
    }
    return urls;
  }

  @override
  Future<MangaChapterPages> getChapterPages(String chapterId) async {
    final (html, realUri) = await _getHtmlWithUri(_resolveRequestUrl(chapterId));
    final effectiveBaseUrl =
        realUri.hasScheme ? _originOf(realUri) : config.normalizedBaseUrl;
    final rawUrls = parseChapterImagesHtml(html, baseUrl: effectiveBaseUrl);
    final urls = await _resolveImageHostRedirects(
      rawUrls,
      refererOrigin: effectiveBaseUrl,
    );
    return MangaChapterPages.direct(
      urls,
      imageHeaders: {
        'User-Agent': 'SafeWatch/1.0',
        'Referer': '$effectiveBaseUrl/',
      },
    );
  }

  // ==========================================================================
  // Parsers estáticos (testáveis sem rede)
  // ==========================================================================

  static String _trimSlashes(String value) {
    var v = value.trim();
    while (v.startsWith('/')) {
      v = v.substring(1);
    }
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    return v;
  }

  static bool _isAbsoluteHttpUrl(String value) {
    final lower = value.trim().toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  static String _originOf(Uri uri) =>
      '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';

  static String _resolveRequestUrl(String idOrUrl, {String suffix = ''}) {
    if (_isAbsoluteHttpUrl(idOrUrl)) {
      var trimmed = idOrUrl.trim();
      while (trimmed.endsWith('/')) {
        trimmed = trimmed.substring(0, trimmed.length - 1);
      }
      return suffix.isNotEmpty ? '$trimmed/$suffix/' : '$trimmed/';
    }
    final clean = _trimSlashes(idOrUrl);
    return suffix.isNotEmpty ? '/$clean/$suffix/' : '/$clean/';
  }

  /// Reescreve a origem inicial de uma lista de URLs de imagem preservando
  /// caminhos já codificados em UTF-8.
  static List<String> rewriteImageOrigin(
    List<String> urls,
    String fromOrigin,
    String toOrigin,
  ) {
    var from = fromOrigin.trim();
    var to = toOrigin.trim();
    while (from.endsWith('/')) {
      from = from.substring(0, from.length - 1);
    }
    while (to.endsWith('/')) {
      to = to.substring(0, to.length - 1);
    }
    if (from.isEmpty || to.isEmpty || from.toLowerCase() == to.toLowerCase()) {
      return urls;
    }
    final prefix = '$from/';
    final lowerPrefix = prefix.toLowerCase();
    return [
      for (final u in urls)
        u.toLowerCase().startsWith(lowerPrefix)
            ? '$to/${u.substring(prefix.length)}'
            : u,
    ];
  }

  static String _toRelativePath(String href, String baseUrl) {
    final cleaned = decodeHtmlEntities(href).trim();
    final uri = Uri.tryParse(cleaned);
    if (uri == null) return _trimSlashes(cleaned);
    if (uri.hasScheme) {
      final baseUri = Uri.tryParse(baseUrl);
      if (uri.host.toLowerCase() == (baseUri?.host.toLowerCase() ?? '')) {
        return _trimSlashes(uri.path);
      }
      final path = _trimSlashes(uri.path);
      final origin = _originOf(uri);
      return path.isEmpty ? origin : '$origin/$path';
    }
    return _trimSlashes(cleaned);
  }

  static String _encodeImageUrl(String raw, String baseUrl) {
    var url = decodeHtmlEntities(raw).trim();
    if (url.isEmpty || url.startsWith('data:')) return '';
    if (url.startsWith('//')) {
      url = 'https:$url';
    } else if (url.startsWith('/')) {
      url = '$baseUrl$url';
    }
    if (!url.startsWith('https://')) return '';
    // Codifica espaços e caracteres UTF-8 acentuados sem quebrar `%` existentes.
    final encoded = Uri.encodeFull(url);
    return isSafePublicHttpsUrl(encoded) ? encoded : '';
  }

  static String _cleanAltTitle(String raw) {
    var value = decodeHtmlEntities(raw).trim();
    if (value.isEmpty) return '';
    // Remove sufixos comuns de SEO / idioma usados em atributos `alt` de capas.
    value = value
        .replaceAll(
          RegExp(
            r'\b(portugu[eê]s|pt-?br|pt\s+br|cover|capa|manhwa|mang[aá]|manhua|online|ler|scan)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'[-–—_|]+$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return value.length >= 4 ? value : '';
  }

  static void _addUniqueAlt(List<String> list, String raw, String primaryTitle) {
    final cleaned = _cleanAltTitle(raw);
    if (cleaned.isEmpty) return;
    final key = normalizeMangaTitleKey(cleaned);
    if (key.isEmpty || key == normalizeMangaTitleKey(primaryTitle)) return;
    if (list.any((e) => normalizeMangaTitleKey(e) == key)) return;
    list.add(cleaned);
  }

  static String _extractImgUrl(String imgTag, String baseUrl) {
    for (final attr in const ['data-src', 'data-lazy-src', 'data-cfsrc', 'src']) {
      final m = RegExp('$attr="([^"]+)"', caseSensitive: false).firstMatch(imgTag);
      if (m == null) continue;
      final candidate = m.group(1)!.trim();
      if (candidate.isEmpty ||
          candidate.startsWith('data:') ||
          candidate.toLowerCase().contains('dflazy')) {
        continue;
      }
      final encoded = _encodeImageUrl(candidate, baseUrl);
      if (encoded.isNotEmpty) return encoded;
    }
    return '';
  }

  /// Parseia cards padrão Madara (`page-item-detail` e `c-tabs-item__content`).
  static List<MangaModel> parseSearchHtml(
    String html, {
    required CustomMangaSourceConfig config,
  }) {
    final results = <MangaModel>[];
    final seen = <String>{};
    final bodyIdx = html.indexOf('<body');
    final body = bodyIdx >= 0 ? html.substring(bodyIdx) : html;
    final baseUrl = config.normalizedBaseUrl;

    List<String> blocks =
        body.split(RegExp(r'<div[^>]+class="[^"]*page-item-detail[^"]*"[^>]*>'));
    if (blocks.length <= 1) {
      blocks = body
          .split(RegExp(r'<div[^>]+class="[^"]*c-tabs-item__content[^"]*"[^>]*>'));
    }
    if (blocks.length <= 1) return const [];

    for (final rawBlock in blocks.skip(1)) {
      // Limita ao tamanho razoável de um card para evitar vazar para outro item.
      final block = rawBlock.length > 4000 ? rawBlock.substring(0, 4000) : rawBlock;

      final linkMatch = RegExp(
        r'<a[^>]+href="(https?://[^"]+|/[^"]+)"(?:\s+title="([^"]*)")?[^>]*>',
        caseSensitive: false,
      ).firstMatch(block);
      if (linkMatch == null) continue;

      final href = linkMatch.group(1)!;
      final relPath = _toRelativePath(href, baseUrl);
      if (relPath.isEmpty ||
          relPath.contains('?') ||
          relPath.contains('#') ||
          !seen.add(relPath)) {
        continue;
      }

      var title = decodeHtmlEntities(linkMatch.group(2) ?? '').trim();
      if (title.isEmpty) {
        final headingMatch = RegExp(
          r'<h[23][^>]*>[\s\S]*?<a[^>]*>([\s\S]*?)</a>',
          caseSensitive: false,
        ).firstMatch(block);
        title = stripHtmlTags(headingMatch?.group(1) ?? '');
      }

      final imgMatch = RegExp(r'<img[^>]+>', caseSensitive: false).firstMatch(block);
      final cover =
          imgMatch != null ? _extractImgUrl(imgMatch.group(0)!, baseUrl) : '';
      final altMatch = imgMatch != null
          ? RegExp(r'alt="([^"]+)"', caseSensitive: false)
              .firstMatch(imgMatch.group(0)!)
          : null;
      final rawImgAlt = altMatch != null ? decodeHtmlEntities(altMatch.group(1)!) : '';
      if (title.isEmpty && rawImgAlt.isNotEmpty) {
        title = _cleanAltTitle(rawImgAlt);
        if (title.isEmpty) title = rawImgAlt.trim();
      }
      final altTitles = <String>[];
      if (rawImgAlt.isNotEmpty) {
        _addUniqueAlt(altTitles, rawImgAlt, title);
      }

      var origLang = 'ko';
      if (relPath.startsWith('manga/') || relPath.startsWith('mangas/')) {
        origLang = 'ja';
      } else if (relPath.startsWith('manhua/')) {
        origLang = 'zh';
      }

      results.add(
        MangaModel(
          id: relPath,
          sourceId: config.sourceId,
          title: title.isNotEmpty ? title : relPath,
          coverThumbUrlOverride: cover,
          coverLargeUrlOverride: cover,
          originalLanguage: origLang,
          contentRating: config.isPrivate ? 'erotica' : 'safe',
          hasPtBr: config.isPtBr,
          altTitles: altTitles,
        ),
      );
    }

    return results;
  }

  /// Parseia detalhes de uma obra padrão Madara.
  static MangaModel parseDetailsHtml(
    String html, {
    required String mangaId,
    required CustomMangaSourceConfig config,
  }) {
    final baseUrl = config.normalizedBaseUrl;

    String title = '';
    final postTitleMatch = RegExp(
      r'<div[^>]+class="[^"]*post-title[^"]*"[^>]*>[\s\S]*?<h1[^>]*>([\s\S]*?)</h1>',
      caseSensitive: false,
    ).firstMatch(html);
    if (postTitleMatch != null) {
      title = stripHtmlTags(postTitleMatch.group(1)!);
    }
    if (title.isEmpty) {
      final ogTitle = RegExp(
        r'<meta[^>]+property="og:title"[^>]+content="([^"]+)"',
        caseSensitive: false,
      ).firstMatch(html);
      title = decodeHtmlEntities(ogTitle?.group(1) ?? '').trim();
    }

    String cover = '';
    final altTitles = <String>[];
    final imgBox = RegExp(
      r'<div[^>]+class="[^"]*summary_image[^"]*"[^>]*>([\s\S]*?)</div>',
      caseSensitive: false,
    ).firstMatch(html);
    if (imgBox != null) {
      final imgTag = RegExp(r'<img[^>]+>', caseSensitive: false).firstMatch(imgBox.group(1)!);
      if (imgTag != null) {
        cover = _extractImgUrl(imgTag.group(0)!, baseUrl);
        final altMatch = RegExp(r'alt="([^"]+)"', caseSensitive: false)
            .firstMatch(imgTag.group(0)!);
        if (altMatch != null) {
          _addUniqueAlt(altTitles, altMatch.group(1)!, title);
        }
      }
    }
    if (cover.isEmpty) {
      final ogImg = RegExp(
        r'<meta[^>]+property="og:image"[^>]+content="([^"]+)"',
        caseSensitive: false,
      ).firstMatch(html);
      if (ogImg != null) cover = _encodeImageUrl(ogImg.group(1)!, baseUrl);
    }

    // Extrai nomes alternativos declarados em linhas `post-content_item`.
    final altItems = RegExp(
      r'<div[^>]+class="[^"]*post-content_item[^"]*"[^>]*>([\s\S]*?)</div>\s*</div>',
      caseSensitive: false,
    ).allMatches(html);
    for (final item in altItems) {
      final text = item.group(1)!;
      if (!RegExp(r'(alternativ|outro|sin[oô]nimo)', caseSensitive: false)
          .hasMatch(text)) {
        continue;
      }
      final valMatch = RegExp(
        r'<div[^>]+class="[^"]*summary-content[^"]*"[^>]*>([\s\S]*?)</div>',
        caseSensitive: false,
      ).firstMatch(text);
      if (valMatch == null) continue;
      final parts = stripHtmlTags(valMatch.group(1)!)
          .split(RegExp(r'[,;/|\n]+'));
      for (final p in parts) {
        _addUniqueAlt(altTitles, p, title);
      }
    }

    String description = '';
    final synMatch = RegExp(
      r'<div[^>]+class="[^"]*(?:summary__content|description-summary)[^"]*"[^>]*>([\s\S]*?)</div>',
      caseSensitive: false,
    ).firstMatch(html);
    if (synMatch != null) {
      description = stripHtmlTags(synMatch.group(1)!);
    }

    final tags = <String>[];
    final genresMatch = RegExp(
      r'<div[^>]+class="[^"]*genres-content[^"]*"[^>]*>([\s\S]*?)</div>',
      caseSensitive: false,
    ).firstMatch(html);
    if (genresMatch != null) {
      for (final m in RegExp(r'<a[^>]*>([\s\S]*?)</a>', caseSensitive: false)
          .allMatches(genresMatch.group(1)!)) {
        final t = stripHtmlTags(m.group(1)!);
        if (t.isNotEmpty) tags.add(translateMangaTagToPtBr(t));
      }
    }

    final origLang = mangaId.startsWith('manga/')
        ? 'ja'
        : (mangaId.startsWith('manhua/') ? 'zh' : 'ko');

    return MangaModel(
      id: mangaId,
      sourceId: config.sourceId,
      title: title.isNotEmpty ? title : mangaId,
      description: description,
      descriptionLanguage: description.isNotEmpty && config.isPtBr ? 'pt-br' : '',
      coverThumbUrlOverride: cover,
      coverLargeUrlOverride: cover,
      originalLanguage: origLang,
      contentRating: config.isPrivate ? 'erotica' : 'safe',
      tags: tags,
      hasPtBr: config.isPtBr,
      altTitles: altTitles,
    );
  }

  /// Parseia a lista de capítulos `li.wp-manga-chapter`.
  static List<MangaChapterModel> parseChaptersHtml(
    String html, {
    required String mangaId,
    required CustomMangaSourceConfig config,
  }) {
    final byKey = <String, MangaChapterModel>{};
    final baseUrl = config.normalizedBaseUrl;
    final items = RegExp(
      r'<li[^>]+class="[^"]*wp-manga-chapter[^"]*"[^>]*>([\s\S]*?)</li>',
      caseSensitive: false,
    ).allMatches(html);

    for (final item in items) {
      final body = item.group(1)!;
      final aMatch = RegExp(
        r'<a[^>]+href="([^"]+)"[^>]*>([\s\S]*?)</a>',
        caseSensitive: false,
      ).firstMatch(body);
      if (aMatch == null) continue;

      final relChapterPath = _toRelativePath(aMatch.group(1)!, baseUrl);
      if (relChapterPath.isEmpty) continue;
      final label = stripHtmlTags(aMatch.group(2)!);
      final number = extractChapterNumberFromText(
        label,
        urlFallback: relChapterPath,
      );
      final key = normalizeChapterKey(number);
      if (byKey.containsKey(key)) continue;

      byKey[key] = MangaChapterModel(
        id: relChapterPath,
        mangaId: mangaId,
        chapter: number,
        title: label,
        language: config.isPtBr ? 'pt-br' : 'en',
        pages: -1,
        scanlationGroup: config.name,
      );
    }

    final chapters = byKey.values.toList()
      ..sort((a, b) => a.numericChapter.compareTo(b.numericChapter));
    return chapters;
  }

  /// Parseia as URLs de páginas de `img.wp-manga-chapter-img` (ou dentro de
  /// `.reading-content`).
  static List<String> parseChapterImagesHtml(
    String html, {
    required String baseUrl,
  }) {
    final urls = <String>[];
    final seen = <String>{};

    final bodyIdx = html.indexOf('<body');
    final body = bodyIdx >= 0 ? html.substring(bodyIdx) : html;

    final chImgs = RegExp(
      r'<img[^>]+class="[^"]*wp-manga-chapter-img[^"]*"[^>]*>',
      caseSensitive: false,
    ).allMatches(body);

    for (final m in chImgs) {
      final url = _extractImgUrl(m.group(0)!, baseUrl);
      if (url.isNotEmpty && seen.add(url)) {
        urls.add(url);
      }
    }
    if (urls.isNotEmpty) return urls;

    // Fallback: busca imagens dentro de `class="reading-content"`.
    final rcIdx = body.indexOf('class="reading-content"');
    if (rcIdx >= 0) {
      final scope = body.substring(rcIdx);
      for (final m in RegExp(r'<img[^>]+>', caseSensitive: false).allMatches(scope)) {
        final url = _extractImgUrl(m.group(0)!, baseUrl);
        if (url.isNotEmpty && seen.add(url)) {
          urls.add(url);
        }
      }
    }

    return urls;
  }
}
