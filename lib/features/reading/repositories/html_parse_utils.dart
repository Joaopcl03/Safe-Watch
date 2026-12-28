// ============================================================================
// Safe Watch — Utilitários leves de parsing HTML (fontes de leitura)
// ============================================================================

/// Decodifica entidades HTML nomeadas e numéricas comuns.
String decodeHtmlEntities(String input) {
  if (!input.contains('&')) return input;

  const named = <String, String>{
    '&amp;': '&',
    '&lt;': '<',
    '&gt;': '>',
    '&quot;': '"',
    '&apos;': "'",
    '&#39;': "'",
    '&#039;': "'",
    '&rsquo;': '’',
    '&lsquo;': '‘',
    '&rdquo;': '”',
    '&ldquo;': '“',
    '&nbsp;': ' ',
    '&hellip;': '…',
    '&ndash;': '–',
    '&mdash;': '—',
  };

  var out = input;
  named.forEach((entity, char) {
    if (out.contains(entity)) {
      out = out.replaceAll(entity, char);
    }
  });

  // Entidades numéricas hexadecimais (&#x27;, &#x2019;)
  out = out.replaceAllMapped(
    RegExp(r'&#x([0-9a-fA-F]+);'),
    (m) {
      final code = int.tryParse(m.group(1)!, radix: 16);
      if (code == null || code <= 0 || code > 0x10FFFF) return m.group(0)!;
      return String.fromCharCode(code);
    },
  );

  // Entidades numéricas decimais (&#39;, &#8217;)
  out = out.replaceAllMapped(
    RegExp(r'&#(\d+);'),
    (m) {
      final code = int.tryParse(m.group(1)!);
      if (code == null || code <= 0 || code > 0x10FFFF) return m.group(0)!;
      return String.fromCharCode(code);
    },
  );

  return out;
}

/// Remove tags HTML, colapsa espaços em branco e decodifica entidades.
String stripHtmlTags(String html) {
  if (html.isEmpty) return '';
  final withBreaks = html
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p\s*>', caseSensitive: false), '\n\n')
      .replaceAll(RegExp(r'<[^>]+>'), ' ');
  final decoded = decodeHtmlEntities(withBreaks);
  final lines = decoded
      .split('\n')
      .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
      .toList();
  return lines.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

/// Extrai o número de capítulo (ex.: `"321"`, `"10.5"`, `"0"`) de um texto
/// como `"Chapter 321"`, `"Cap. 10.5"`, `"Prologue"`, ou slug de URL
/// (`"omniscient-readers-viewpoint-capitulo-10-5"`).
String extractChapterNumberFromText(String text, {String? urlFallback}) {
  final clean = decodeHtmlEntities(text).trim();

  if (RegExp(r'\b(prolog|prólogo|prologue)\b', caseSensitive: false)
      .hasMatch(clean)) {
    return '0';
  }

  final textMatch = RegExp(
    r'(?:chapter|ch\.?|cap\.?|cap[ií]tulo|ep\.?|episode)\s*[:#-]?\s*(\d+(?:[.,]\d+)?)',
    caseSensitive: false,
  ).firstMatch(clean);
  if (textMatch != null) {
    return textMatch.group(1)!.replaceAll(',', '.');
  }

  final anyNum = RegExp(r'(\d+(?:[.,]\d+)?)').firstMatch(clean);
  if (anyNum != null) {
    return anyNum.group(1)!.replaceAll(',', '.');
  }

  if (urlFallback != null && urlFallback.isNotEmpty) {
    final slugMatch = RegExp(
      r'(?:capitulo|cap|chapter|ch)-(\d+)(?:-(\d+))?(?:/|$)',
      caseSensitive: false,
    ).firstMatch(urlFallback);
    if (slugMatch != null) {
      final whole = slugMatch.group(1)!;
      final frac = slugMatch.group(2);
      return frac != null ? '$whole.$frac' : whole;
    }
  }

  return '0';
}

/// Gera variações progressivas de busca para contornar buscas estritas em
/// fontes HTML que falham com apóstrofos, pontuação ou subtítulos (ex.:
/// `"Omniscient Reader's Viewpoint"` -> `"Omniscient Reader"`).
List<String> buildProgressiveSearchQueries(String rawTitle) {
  final queries = <String>[];
  final seen = <String>{};

  void addQuery(String value) {
    final normalized = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.isEmpty) return;
    final key = normalized.toLowerCase();
    if (seen.add(key)) queries.add(normalized);
  }

  final original = rawTitle.trim();
  if (original.isEmpty) return const [];

  // 1) Título original aparado.
  addQuery(original);

  // 2) Prefixo antes de `:`, `–`, `—`, `(` se tiver >= 4 caracteres.
  final prefixMatch = RegExp(r'^([^:–—(]+)').firstMatch(original);
  if (prefixMatch != null) {
    final prefix = prefixMatch.group(1)!.trim();
    if (prefix.length >= 4) addQuery(prefix);
  }

  // 3) Sem possessivo `'s` / `’s` e com pontuação trocada por espaço.
  final cleaned = original
      .replaceAll(RegExp(r"['’]s\b", caseSensitive: false), '')
      .replaceAll(RegExp(r'''['’‘"“”:,;!?()\[\]-]'''), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  addQuery(cleaned);

  // 4) Prefixo antes do primeiro apóstrofo (`'` / `’`) se tiver >= 5 chars.
  final aposIdx = original.indexOf(RegExp(r"['’]"));
  if (aposIdx >= 5) {
    addQuery(original.substring(0, aposIdx).trim());
  }

  // 5) Primeiras 3 palavras do título limpo (se > 3 palavras).
  final words = cleaned.split(' ').where((w) => w.isNotEmpty).toList();
  if (words.length > 3) {
    addQuery(words.take(3).join(' '));
  }

  // 6) Primeiras 2 palavras do título limpo (se >= 2 palavras).
  if (words.length >= 2) {
    addQuery(words.take(2).join(' '));
  }

  return queries;
}
