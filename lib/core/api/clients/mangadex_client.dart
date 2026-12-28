import 'dart:async';

import 'package:dio/dio.dart';

// ============================================================================
// Safe Watch — MangaDex API Client (gratuita, sem API Key)
// ============================================================================
// Respeita o limite oficial de 5 requisições/segundo com throttle sequencial
// (mínimo 220ms entre chamadas) e envia User-Agent personalizado.
// ============================================================================

class MangaDexClient {
  MangaDexClient({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: 'https://api.mangadex.org',
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 18),
                headers: const {
                  'User-Agent':
                      'SafeWatch/1.0 (https://github.com/Joaopcl03/Safe-Watch)',
                  'Accept': 'application/json',
                },
              ),
            );

  final Dio _dio;
  DateTime _lastRequestAt = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void> _queue = Future.value();

  static const Duration _minSpacing = Duration(milliseconds: 220);

  Future<T> _throttled<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      final elapsed = DateTime.now().difference(_lastRequestAt);
      if (elapsed < _minSpacing) {
        await Future<void>.delayed(_minSpacing - elapsed);
      }
      _lastRequestAt = DateTime.now();
      try {
        final result = await action();
        completer.complete(result);
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Lista ou busca obras no catálogo público do MangaDex.
  Future<Map<String, dynamic>> searchManga({
    String? title,
    List<String> languages = const ['pt-br', 'en'],
    List<String>? originalLanguages,
    List<String> contentRatings = const ['safe', 'suggestive'],
    String orderField = 'followedCount',
    String orderDir = 'desc',
    int limit = 20,
    int offset = 0,
  }) {
    return _throttled(() async {
      final response = await _dio.get<Map<String, dynamic>>(
        '/manga',
        queryParameters: <String, dynamic>{
          if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
          'limit': limit,
          'offset': offset,
          'includes[]': const ['cover_art', 'author', 'artist'],
          'availableTranslatedLanguage[]': languages,
          if (originalLanguages != null && originalLanguages.isNotEmpty)
            'originalLanguage[]': originalLanguages,
          'contentRating[]': contentRatings,
          'order[$orderField]': orderDir,
        },
      );
      return response.data ?? const {};
    });
  }

  /// Retorna detalhes completos de uma obra.
  Future<Map<String, dynamic>> getMangaDetails(String mangaId) {
    return _throttled(() async {
      final response = await _dio.get<Map<String, dynamic>>(
        '/manga/$mangaId',
        queryParameters: const {
          'includes[]': ['cover_art', 'author', 'artist'],
        },
      );
      return response.data ?? const {};
    });
  }

  /// Busca metadados atualizados de várias obras em lote (até 100 IDs).
  Future<Map<String, dynamic>> getMangaByIds(List<String> ids) {
    return _throttled(() async {
      if (ids.isEmpty) return const {};
      final response = await _dio.get<Map<String, dynamic>>(
        '/manga',
        queryParameters: <String, dynamic>{
          'ids[]': ids.take(100).toList(),
          'limit': ids.length.clamp(1, 100),
          'includes[]': const ['cover_art', 'author', 'artist'],
          'contentRating[]': const [
            'safe',
            'suggestive',
            'erotica',
            'pornographic',
          ],
        },
      );
      return response.data ?? const {};
    });
  }

  /// Lista capítulos hospedados internamente (ignora links externos pagos).
  Future<Map<String, dynamic>> getMangaFeed(
    String mangaId, {
    List<String> languages = const ['pt-br', 'en'],
    List<String> contentRatings = const ['safe', 'suggestive', 'erotica'],
    int limit = 100,
    int offset = 0,
    String order = 'asc',
  }) {
    return _throttled(() async {
      final response = await _dio.get<Map<String, dynamic>>(
        '/manga/$mangaId/feed',
        queryParameters: <String, dynamic>{
          'translatedLanguage[]': languages,
          'contentRating[]': contentRatings,
          'includes[]': const ['scanlation_group'],
          'includeExternalUrl': 0,
          'includeEmptyPages': 0,
          'order[chapter]': order,
          'limit': limit,
          'offset': offset,
        },
      );
      return response.data ?? const {};
    });
  }

  /// Obtém servidor base, hash e nomes de arquivos das páginas do capítulo.
  Future<Map<String, dynamic>> getChapterPages(String chapterId) {
    return _throttled(() async {
      final response = await _dio.get<Map<String, dynamic>>(
        '/at-home/server/$chapterId',
      );
      return response.data ?? const {};
    });
  }
}
