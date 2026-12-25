import 'package:flutter/material.dart';

// ============================================================================
// Safe Watch — Componentes de marca (ícone oficial + wordmark)
// ============================================================================

/// Ícone oficial Safe Watch (marcador duplo + triângulo play 3D).
///
/// Usa a variante clara por padrão para superfícies escuras
/// ([onDarkBackground] = `true`), ou as cores originais navy + cyan
/// para fundos claros.
class SwBrandIcon extends StatelessWidget {
  const SwBrandIcon({
    this.size = 48,
    this.onDarkBackground = true,
    super.key,
  });

  final double size;
  final bool onDarkBackground;

  static const String lightAsset = 'assets/images/app_icon.png';
  static const String darkAsset = 'assets/images/app_icon_dark.png';

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Safe Watch',
      image: true,
      child: Image.asset(
        onDarkBackground ? darkAsset : lightAsset,
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, __, ___) => Icon(
          Icons.bookmark_rounded,
          size: size,
          color: const Color(0xFF00C2E0),
        ),
      ),
    );
  }
}

/// Wordmark oficial "Safe Watch".
///
/// Usa a variante com "Safe" claro por padrão para superfícies escuras
/// ([onDarkBackground] = `true`).
class SwBrandWordmark extends StatelessWidget {
  const SwBrandWordmark({
    this.height = 24,
    this.onDarkBackground = true,
    super.key,
  });

  final double height;
  final bool onDarkBackground;

  static const String lightAsset = 'assets/images/safe_watch_wordmark.png';
  static const String darkAsset = 'assets/images/safe_watch_wordmark_dark.png';

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Safe Watch',
      image: true,
      child: Image.asset(
        onDarkBackground ? darkAsset : lightAsset,
        height: height,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, __, ___) => Text(
          'Safe Watch',
          style: TextStyle(
            color: onDarkBackground ? Colors.white : const Color(0xFF0D2137),
            fontSize: height * 0.9,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
          ),
        ),
      ),
    );
  }
}
