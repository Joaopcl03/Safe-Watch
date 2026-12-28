// ============================================================================
// Safe Watch — Utilitários de Validação de URLs Seguras (HTTPS + SSRF guard)
// ============================================================================

/// Verifica se [raw] é uma URL `https://` válida apontando para um host público
/// (bloqueia `http://`, esquemas perigosos, credenciais embutidas, `localhost`
/// e faixas de IP privadas/loopback/link-local).
bool isSafePublicHttpsUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return false;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return false;
  if (uri.scheme.toLowerCase() != 'https') return false;
  if (uri.userInfo.isNotEmpty) return false;
  final host = uri.host.trim().toLowerCase();
  if (host.isEmpty) return false;
  if (_isBlockedHost(host)) return false;
  return true;
}

/// Normaliza uma URL informada pelo usuário garantindo `https://` e bloqueando
/// explicitamente `http://`, outros esquemas não-HTTPS e hosts internos/privados.
///
/// Quando [raw] não possui esquema (ex.: `"example.com"`), assume `https://`.
/// Quando [stripPath] é `true`, retorna apenas `"https://authority"`.
/// Retorna `''` se a URL for inválida ou insegura.
String normalizeSafeHttpsUrl(String raw, {bool stripPath = false}) {
  var value = raw.trim();
  if (value.isEmpty) return '';

  // Se o usuário informou um esquema explícito, apenas `https://` é aceito.
  final hasExplicitScheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(value);
  if (hasExplicitScheme) {
    if (!value.toLowerCase().startsWith('https://')) {
      return '';
    }
  } else {
    value = 'https://$value';
  }

  while (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }

  if (!isSafePublicHttpsUrl(value)) return '';

  final uri = Uri.parse(value);
  if (stripPath) {
    return 'https://${uri.authority}';
  }
  return uri.toString();
}

bool _isBlockedHost(String host) {
  // Remove colchetes de literais IPv6 (ex.: "[::1]").
  final clean = (host.startsWith('[') && host.endsWith(']'))
      ? host.substring(1, host.length - 1)
      : host;

  if (clean == 'localhost' ||
      clean.endsWith('.localhost') ||
      clean.endsWith('.local') ||
      clean.endsWith('.internal')) {
    return true;
  }

  // Checa IPv4 literal.
  final ipv4 = _parseIpv4(clean);
  if (ipv4 != null) {
    final a = ipv4[0];
    final b = ipv4[1];
    // 0.0.0.0/8, 10.0.0.0/8, 127.0.0.0/8
    if (a == 0 || a == 10 || a == 127) return true;
    // 169.254.0.0/16 (link-local / cloud metadata)
    if (a == 169 && b == 254) return true;
    // 172.16.0.0/12
    if (a == 172 && b >= 16 && b <= 31) return true;
    // 192.168.0.0/16
    if (a == 192 && b == 168) return true;
    // 100.64.0.0/10 (CGNAT)
    if (a == 100 && b >= 64 && b <= 127) return true;
    return false;
  }

  // Checa IPv6 literal (loopback, unspecified, ULA fc00::/7, link-local fe80::/10).
  if (clean.contains(':')) {
    if (clean == '::1' || clean == '::' || clean == '0:0:0:0:0:0:0:1') {
      return true;
    }
    final firstSegment = clean.split(':').first;
    final val = int.tryParse(firstSegment, radix: 16);
    if (val != null) {
      // fc00::/7 (ULA)
      if ((val & 0xfe00) == 0xfc00) return true;
      // fe80::/10 (link-local)
      if ((val & 0xffc0) == 0xfe80) return true;
    }
    // IPv4-mapped IPv6 (::ffff:127.0.0.1)
    if (clean.startsWith('::ffff:')) {
      final tail = clean.substring('::ffff:'.length);
      if (_isBlockedHost(tail)) return true;
    }
  }

  return false;
}

List<int>? _parseIpv4(String host) {
  final parts = host.split('.');
  if (parts.length != 4) return null;
  final out = <int>[];
  for (final p in parts) {
    final n = int.tryParse(p);
    if (n == null || n < 0 || n > 255) return null;
    out.add(n);
  }
  return out;
}
