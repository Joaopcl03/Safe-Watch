import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ============================================================================
// Safe Watch — Tradução PT-BR de Tags e Sinopses de Mangás / Manhwas
// ============================================================================

const kPrefsReadingSynopsisPtCacheKey = 'sw_reading_synopsis_pt_v1';
const _kMaxCachedSynopses = 200;

const _kMangaTagsPtBr = <String, String>{
  'action': 'Ação',
  'adventure': 'Aventura',
  'award winning': 'Premiado',
  'comedy': 'Comédia',
  'crime': 'Crime',
  'drama': 'Drama',
  'fantasy': 'Fantasia',
  'girls\' love': 'Girls\' Love',
  'boys\' love': 'Boys\' Love',
  'historical': 'Histórico',
  'horror': 'Terror',
  'isekai': 'Isekai',
  'magical girls': 'Garotas Mágicas',
  'mecha': 'Mecha',
  'medical': 'Médico',
  'mystery': 'Mistério',
  'philosophical': 'Filosófico',
  'psychological': 'Psicológico',
  'romance': 'Romance',
  'sci-fi': 'Ficção Científica',
  'slice of life': 'Cotidiano',
  'sports': 'Esportes',
  'superhero': 'Super-heróis',
  'superheroes': 'Super-heróis',
  'thriller': 'Suspense',
  'tragedy': 'Tragédia',
  'wuxia': 'Wuxia',
  'xianxia': 'Xianxia',
  // Temas
  'aliens': 'Alienígenas',
  'animals': 'Animais',
  'anthology': 'Antologia',
  'cooking': 'Culinária',
  'crossdressing': 'Crossdressing',
  'delinquents': 'Delinquentes',
  'demons': 'Demônios',
  'genderswap': 'Troca de Gênero',
  'ghosts': 'Fantasmas',
  'gyaru': 'Gyaru',
  'harem': 'Harém',
  'incest': 'Incesto',
  'loli': 'Loli',
  'magic': 'Magia',
  'martial arts': 'Artes Marciais',
  'mafia': 'Máfia',
  'military': 'Militar',
  'monster girls': 'Garotas Monstro',
  'monsters': 'Monstros',
  'music': 'Música',
  'ninja': 'Ninja',
  'office workers': 'Escritório',
  'police': 'Policial',
  'post-apocalyptic': 'Pós-apocalíptico',
  'reincarnation': 'Reencarnação',
  'reverse harem': 'Harém Reverso',
  'samurai': 'Samurai',
  'school life': 'Vida Escolar',
  'shota': 'Shota',
  'supernatural': 'Sobrenatural',
  'survival': 'Sobrevivência',
  'time travel': 'Viagem no Tempo',
  'traditional games': 'Jogos Tradicionais',
  'vampires': 'Vampiros',
  'video games': 'Jogos',
  'villainess': 'Vilã',
  'virtual reality': 'Realidade Virtual',
  'zombies': 'Zumbis',
  'gore': 'Violência',
  'sexual violence': 'Violência Sexual',
  'suggestive': 'Sugestivo',
  // Formatos
  '4-koma': '4-Koma',
  'adaptation': 'Adaptação',
  'doujinshi': 'Doujinshi',
  'fan colored': 'Colorido por Fãs',
  'full color': 'Colorido',
  'long strip': 'Webtoon',
  'official colored': 'Colorido Oficial',
  'oneshot': 'One-shot',
  'self-published': 'Autopublicado',
  'user created': 'Independente',
  'web comic': 'Webcomic',
  // Demografia
  'shounen': 'Shounen',
  'shoujo': 'Shoujo',
  'seinen': 'Seinen',
  'josei': 'Josei',
  // Variantes comuns do WeebCentral / MangaLivre
  'mature': 'Maduro',
  'ecchi': 'Ecchi',
  'fantasy world': 'Fantasia',
  'gender bender': 'Troca de Gênero',
  'sci fi': 'Ficção Científica',
  'game': 'Jogos',
  'games': 'Jogos',
  'system': 'Sistema',
  'dungeon': 'Masmorra',
  'dungeons': 'Masmorras',
  'regression': 'Regressão',
};

/// Traduz uma tag/gênero de mangá ou manhwa do inglês para PT-BR.
/// Caso não esteja no dicionário, retorna o texto original sem modificações.
String translateMangaTagToPtBr(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return trimmed;
  final mapped = _kMangaTagsPtBr[trimmed.toLowerCase()];
  return mapped ?? trimmed;
}

/// Tradutor gratuito de sinopses para PT-BR usando a API pública do MyMemory
/// (sem chave), com cache persistente local em `SharedPreferences`.
class MangaSynopsisTranslator {
  MangaSynopsisTranslator({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 8),
                receiveTimeout: const Duration(seconds: 12),
                headers: const {'User-Agent': 'SafeWatch/1.0'},
              ),
            );

  final Dio _dio;
  Map<String, String>? _memCache;

  Future<Map<String, String>> _loadCache() async {
    if (_memCache != null) return _memCache!;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(kPrefsReadingSynopsisPtCacheKey);
      if (raw == null || raw.isEmpty) {
        _memCache = {};
        return _memCache!;
      }
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      _memCache = decoded.map((k, v) => MapEntry(k, v.toString()));
      return _memCache!;
    } catch (_) {
      _memCache = {};
      return _memCache!;
    }
  }

  Future<void> _saveCache(Map<String, String> cache) async {
    try {
      while (cache.length > _kMaxCachedSynopses) {
        cache.remove(cache.keys.first);
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(kPrefsReadingSynopsisPtCacheKey, jsonEncode(cache));
    } catch (_) {}
  }

  /// Divide um texto longo em blocos de no máximo [maxLen] caracteres,
  /// respeitando limites de frase ou espaço.
  static List<String> splitIntoChunks(String text, {int maxLen = 450}) {
    final normalized = text.trim();
    if (normalized.length <= maxLen) return [normalized];

    final chunks = <String>[];
    var remaining = normalized;
    while (remaining.length > maxLen) {
      var cut = -1;
      // Tenta quebrar em parágrafo ou fim de frase antes do limite.
      for (final sep in const ['\n\n', '\n', '. ', '! ', '? ', '; ', ' ']) {
        final idx = remaining.lastIndexOf(sep, maxLen);
        if (idx > maxLen ~/ 3) {
          cut = idx + sep.length;
          break;
        }
      }
      if (cut <= 0) cut = maxLen;
      final part = remaining.substring(0, cut).trim();
      if (part.isNotEmpty) chunks.add(part);
      remaining = remaining.substring(cut).trim();
    }
    if (remaining.isNotEmpty) chunks.add(remaining);
    return chunks;
  }

  /// Traduz [text] de [sourceLang] (padrão `'en'`) para `'pt-BR'`.
  /// Retorna `null` em caso de erro de rede ou limite atingido.
  Future<String?> translateToPtBr(
    String text, {
    String sourceLang = 'en',
    String? cacheKey,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return null;

    final normalizedSource = sourceLang.toLowerCase();
    if (normalizedSource == 'pt-br' || normalizedSource == 'pt') {
      return clean;
    }

    final key = (cacheKey != null && cacheKey.isNotEmpty)
        ? cacheKey
        : '${normalizedSource}_${clean.hashCode}_${clean.length}';

    final cache = await _loadCache();
    final cached = cache[key];
    if (cached != null && cached.isNotEmpty) return cached;

    try {
      final langPairFrom =
          normalizedSource.isNotEmpty && normalizedSource.length <= 5
              ? normalizedSource
              : 'en';
      final chunks = splitIntoChunks(clean);
      final translatedParts = <String>[];

      for (final chunk in chunks) {
        final response = await _dio.get<Map<String, dynamic>>(
          'https://api.mymemory.translated.net/get',
          queryParameters: {
            'q': chunk,
            'langpair': '$langPairFrom|pt-BR',
          },
        );
        final data = response.data;
        if (data == null) return null;
        final status = (data['responseStatus'] as num?)?.toInt() ?? 0;
        final quotaFinished = data['quotaFinished'] == true;
        final respData = data['responseData'] as Map<String, dynamic>?;
        final part = respData?['translatedText']?.toString().trim() ?? '';

        if (quotaFinished ||
            status == 429 ||
            part.isEmpty ||
            part.toUpperCase().contains('MYMEMORY WARNING')) {
          return null;
        }
        translatedParts.add(part);
      }

      final result = translatedParts.join(' ').trim();
      if (result.isEmpty) return null;
      cache[key] = result;
      await _saveCache(cache);
      return result;
    } catch (_) {
      return null;
    }
  }
}
