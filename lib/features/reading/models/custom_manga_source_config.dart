import 'package:safe_watch/core/utils/url_security.dart';

// ============================================================================
// Safe Watch — Configuração de Fonte Personalizada (WordPress / Madara)
// ============================================================================
// Mantém URLs de terceiros apenas nas preferências locais e no backup privado
// do próprio usuário (nunca no código-fonte). Aceita apenas HTTPS público.
// ============================================================================

/// Normaliza uma URL informada pelo usuário (exige `https://` e bloqueia
/// `http://`, `localhost` e faixas de IP privadas/internas).
String normalizeCustomSourceUrl(String raw) =>
    normalizeSafeHttpsUrl(raw, stripPath: true);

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
