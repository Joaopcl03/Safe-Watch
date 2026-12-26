// ============================================================================
// Safe Watch — Configuração de Fonte Personalizada (WordPress / Madara)
// ============================================================================
// Mantém URLs de terceiros apenas nas preferências locais e no backup privado
// do próprio usuário (nunca no código-fonte).
// ============================================================================

/// Normaliza uma URL informada pelo usuário (garante esquema `https://` e
/// remove barra final).
String normalizeCustomSourceUrl(String raw) {
  var value = raw.trim();
  if (value.isEmpty) return '';
  if (!value.startsWith('http://') && !value.startsWith('https://')) {
    value = 'https://$value';
  }
  while (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  final uri = Uri.tryParse(value);
  if (uri == null || uri.host.isEmpty) return '';
  return '${uri.scheme}://${uri.authority}';
}

/// Configuração de uma fonte genérica compatível com o padrão WordPress/Madara.
class CustomMangaSourceConfig {
  const CustomMangaSourceConfig({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.isPtBr = true,
    this.isPrivate = true,
  });

  factory CustomMangaSourceConfig.fromJson(Map<String, dynamic> json) {
    return CustomMangaSourceConfig(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Fonte externa').toString(),
      baseUrl: normalizeCustomSourceUrl((json['baseUrl'] ?? '').toString()),
      isPtBr: json['isPtBr'] as bool? ?? true,
      isPrivate: json['isPrivate'] as bool? ?? true,
    );
  }

  final String id;
  final String name;
  final String baseUrl;
  final bool isPtBr;
  final bool isPrivate;

  /// Identificador único utilizado em `MangaModel.sourceId` e nos providers.
  String get sourceId => 'custom:$id';

  String get normalizedBaseUrl => normalizeCustomSourceUrl(baseUrl);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseUrl': normalizedBaseUrl,
        'isPtBr': isPtBr,
        'isPrivate': isPrivate,
      };
}
