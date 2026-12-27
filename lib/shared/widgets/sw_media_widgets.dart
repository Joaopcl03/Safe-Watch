import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safe_watch/core/routes/app_route.dart';
import 'package:safe_watch/core/theme/theme.dart';
import 'package:safe_watch/core/utils/url_security.dart';
import 'package:safe_watch/features/profile/controllers/custom_lists_controller.dart';
import 'package:safe_watch/features/search/models/media_model.dart';
import 'package:safe_watch/features/watched_list/controllers/watched_list_controller.dart';
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';

// ============================================================================
// Safe Watch — Componentes visuais de mídia (estilo TV Time)
// ============================================================================

/// Abre a tela de detalhes de uma mídia por cima do bottom nav.
void openMediaDetail(BuildContext context, MediaModel media) {
  context.push(SwRoutes.mediaDetail, extra: media);
}

/// Imagem de rede com placeholder elegante (gradiente escuro + título opcional).
class SwPosterImage extends StatelessWidget {
  const SwPosterImage({
    required this.url,
    this.fit = BoxFit.cover,
    this.fallbackIcon = Icons.movie_outlined,
    this.fallbackTitle,
    super.key,
  });

  final String url;
  final BoxFit fit;
  final IconData fallbackIcon;
  final String? fallbackTitle;

  Widget _buildPlaceholder() {
    final title = fallbackTitle?.trim() ?? '';
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF132436), Color(0xFF08111B)],
        ),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: title.isNotEmpty
              ? Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: SwNeutralColors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                )
              : Icon(fallbackIcon, color: SwNeutralColors.gray700, size: 32),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final placeholder = _buildPlaceholder();
    if (url.isEmpty) return placeholder;

    return Image.network(
      url,
      fit: fit,
      errorBuilder: (_, __, ___) => placeholder,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : placeholder,
    );
  }
}

/// Cor da barra de progresso de uma série conforme o estado:
/// - Assistindo (em andamento): ciano [SwBrandColors.primary]
/// - Assistida, mas continua (Em dia): âmbar [SwBrandColors.upToDateAmber]
/// - Assistida e finalizada (Concluída): verde [SwBrandColors.watchedGreen]
Color swSeriesProgressColor(WatchedItemModel item, {String? statusOverride}) {
  if (!item.isTvShow) {
    return item.status == WatchedStatus.watched
        ? SwBrandColors.watchedGreen
        : SwBrandColors.primary;
  }
  if (!item.isCompleted) return SwBrandColors.primary;
  final raw = (statusOverride != null && statusOverride.isNotEmpty
          ? statusOverride
          : item.showStatus)
      .toLowerCase();
  final continuing = raw.contains('returning') ||
      raw.contains('running') ||
      raw.contains('in production') ||
      raw.contains('development') ||
      raw.contains('planned') ||
      raw.contains('pilot');
  return continuing
      ? SwBrandColors.upToDateAmber
      : SwBrandColors.watchedGreen;
}

/// Pôster 2:3 com barra de progresso opcional logo abaixo.
class SwPosterTile extends StatelessWidget {
  const SwPosterTile({
    required this.imageUrl,
    required this.semanticLabel,
    this.progress,
    this.progressColor,
    this.onTap,
    this.onLongPress,
    this.borderRadius = 2,
    this.overlay,
    super.key,
  });

  static const double progressBarHeight = 6;

  final String imageUrl;
  final String semanticLabel;
  final double? progress;
  final Color? progressColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double borderRadius;
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: semanticLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(borderRadius),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  SwPosterImage(
                    url: imageUrl,
                    fallbackTitle: semanticLabel,
                  ),
                  if (overlay != null) overlay!,
                  Material(
                    type: MaterialType.transparency,
                    child: InkWell(onTap: onTap, onLongPress: onLongPress),
                  ),
                ],
              ),
            ),
          ),
          if (progress != null)
            SizedBox(
              height: progressBarHeight,
              child: LinearProgressIndicator(
                value: progress!.clamp(0.0, 1.0),
                backgroundColor: SwSurfaceColors.progressTrack,
                color: progressColor ?? SwBrandColors.primary,
              ),
            ),
        ],
      ),
    );
  }
}

/// Botão circular de check estilo TV Time:
/// - `watchCount == 0`: círculo branco com ✓ preto/cinza
/// - `watchCount == 1`: círculo verde com ✓ branco
/// - `watchCount >= 2`: círculo verde com `×N`
class SwEpisodeCheckButton extends StatelessWidget {
  const SwEpisodeCheckButton({
    required this.watchCount,
    required this.onTap,
    this.onLongPress,
    this.size = 38,
    super.key,
  });

  final int watchCount;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final double size;

  @override
  Widget build(BuildContext context) {
    final watched = watchCount > 0;
    final bgColor =
        watched ? SwBrandColors.watchedGreen : SwNeutralColors.white;
    final fgColor = watched ? SwNeutralColors.white : SwNeutralColors.gray800;

    return Semantics(
      button: true,
      label: watched
          ? (watchCount > 1 ? 'Assistido $watchCount vezes' : 'Assistido')
          : 'Marcar como assistido',
      child: Material(
        color: bgColor,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          onLongPress: onLongPress,
          child: SizedBox(
            width: size,
            height: size,
            child: Center(
              child: watchCount >= 2
                  ? Text(
                      '×$watchCount',
                      style: TextStyle(
                        color: fgColor,
                        fontSize: size * 0.36,
                        fontWeight: FontWeight.w800,
                      ),
                    )
                  : Icon(
                      Icons.check,
                      color: fgColor,
                      size: size * 0.58,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pílula compacta exibindo o tempo restante até o lançamento no lugar do check.
class SwReleaseCountdownBadge extends StatelessWidget {
  const SwReleaseCountdownBadge({
    this.daysUntil,
    this.airDate,
    this.onTap,
    super.key,
  });

  final int? daysUntil;
  final String? airDate;
  final VoidCallback? onTap;

  String? _shortDate(String? raw) {
    if (raw == null) return null;
    final dt = swParseAirDate(raw);
    if (dt == null) return null;
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final yy = (dt.year % 100).toString().padLeft(2, '0');
    return '$dd/$mm/$yy';
  }

  String _fullMessage() {
    if (airDate != null) {
      final dt = swParseAirDate(airDate!);
      if (dt != null) {
        final dd = dt.day.toString().padLeft(2, '0');
        final mm = dt.month.toString().padLeft(2, '0');
        final full = '$dd/$mm/${dt.year}';
        if (daysUntil != null && daysUntil! > 0) {
          return 'Estreia prevista para $full (em $daysUntil ${daysUntil == 1 ? 'dia' : 'dias'}).';
        }
        return 'Estreia prevista para $full.';
      }
    }
    return 'Data de estreia ainda não anunciada.';
  }

  @override
  Widget build(BuildContext context) {
    final label = swFormatTimeUntilRelease(daysUntil);
    final shortDate = _shortDate(airDate);

    return Semantics(
      label: _fullMessage(),
      child: Material(
        color: SwBrandColors.upToDateAmber.withValues(alpha: 0.14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: SwBrandColors.upToDateAmber.withValues(alpha: 0.55),
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap ??
              () => ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(_fullMessage()),
                      duration: const Duration(seconds: 2),
                    ),
                  ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.schedule_rounded,
                      size: 12,
                      color: SwBrandColors.upToDateAmber,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      label,
                      style: const TextStyle(
                        color: SwBrandColors.upToDateAmber,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ],
                ),
                if (shortDate != null) ...[
                  const SizedBox(height: 1),
                  Text(
                    shortDate,
                    style: const TextStyle(
                      color: SwNeutralColors.gray300,
                      fontSize: 9,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Overlay compacto no rodapé do pôster indicando quanto tempo falta para lançar.
class SwPosterCountdownOverlay extends StatelessWidget {
  const SwPosterCountdownOverlay({
    this.daysUntil,
    this.airDate,
    super.key,
  });

  final int? daysUntil;
  final String? airDate;

  String? _shortDate(String? raw) {
    if (raw == null) return null;
    final dt = swParseAirDate(raw);
    if (dt == null) return null;
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final yy = (dt.year % 100).toString().padLeft(2, '0');
    return '$dd/$mm/$yy';
  }

  @override
  Widget build(BuildContext context) {
    final label = swFormatTimeUntilRelease(daysUntil);
    final shortDate = _shortDate(airDate);

    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.center,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Color(0xE6070D14)],
        ),
      ),
      child: Align(
        alignment: Alignment.bottomLeft,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.schedule_rounded,
                    size: 11,
                    color: SwBrandColors.upToDateAmber,
                  ),
                  const SizedBox(width: 3),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SwBrandColors.upToDateAmber,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ],
              ),
              if (shortDate != null)
                Text(
                  shortDate,
                  style: const TextStyle(
                    color: SwNeutralColors.gray200,
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Rótulo cinza arredondado usado como cabeçalho de seção ("ASSISTIR A SEGUIR").
class SwSectionPill extends StatelessWidget {
  const SwSectionPill({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      decoration: BoxDecoration(
        color: SwSurfaceColors.pill,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label.toUpperCase(),
        style: const TextStyle(
          color: SwNeutralColors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.7,
        ),
      ),
    );
  }
}

/// Botão amarelo quadrado para alternar entre grade e lista.
class SwGridToggleButton extends StatelessWidget {
  const SwGridToggleButton({
    required this.isGrid,
    required this.onPressed,
    super.key,
  });

  final bool isGrid;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: isGrid ? 'Mostrar em lista' : 'Mostrar em grade',
      child: Material(
        color: SwSurfaceColors.background,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: SwBrandColors.primary, width: 2),
          borderRadius: BorderRadius.circular(4),
        ),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            width: 32,
            height: 32,
            child: Icon(
              isGrid ? Icons.grid_view_rounded : Icons.view_list_rounded,
              color: SwBrandColors.primary,
              size: 22,
            ),
          ),
        ),
      ),
    );
  }
}

/// Título de seção grande com chevron opcional ("Estatísticas  >").
class SwSectionHeader extends StatelessWidget {
  const SwSectionHeader({
    required this.title,
    this.leading,
    this.onTap,
    super.key,
  });

  final String title;
  final Widget? leading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          SwSpacing.md,
          SwSpacing.lg,
          SwSpacing.sm,
          SwSpacing.sm,
        ),
        child: Row(
          children: [
            if (leading != null) ...[
              leading!,
              const SizedBox(width: SwSpacing.xs),
            ],
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  color: SwNeutralColors.white,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (onTap != null)
              const Icon(Icons.chevron_right,
                  color: SwNeutralColors.white, size: 28),
          ],
        ),
      ),
    );
  }
}

/// Estado vazio padrão (ícone + mensagem + ação opcional).
class SwEmptyState extends StatelessWidget {
  const SwEmptyState({
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(SwSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: SwNeutralColors.gray700),
            const SizedBox(height: SwSpacing.md),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: SwNeutralColors.gray500, fontSize: 15),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: SwSpacing.lg),
              ElevatedButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Estado de erro padrão com botão "Tentar novamente".
class SwErrorState extends StatelessWidget {
  const SwErrorState({required this.error, this.onRetry, super.key});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final text = error.toString();
    final isApiKeyError = text.contains('API') || text.contains('401');

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(SwSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isApiKeyError ? Icons.key_off_outlined : Icons.wifi_off_rounded,
              size: 56,
              color:
                  isApiKeyError ? SwBrandColors.primary : SwSupportColors.error,
            ),
            const SizedBox(height: SwSpacing.md),
            Text(
              isApiKeyError
                  ? 'API Key do TMDB inválida ou ausente'
                  : 'Não foi possível carregar',
              style: const TextStyle(
                color: SwNeutralColors.white,
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: SwSpacing.xs),
            Text(
              isApiKeyError
                  ? 'Configure uma chave válida em Perfil → ••• → Configurações.'
                  : text,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: SwNeutralColors.gray500, fontSize: 12),
              textAlign: TextAlign.center,
            ),
            if (onRetry != null) ...[
              const SizedBox(height: SwSpacing.lg),
              OutlinedButton(
                  onPressed: onRetry, child: const Text('Tentar novamente')),
            ],
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// Bottom Sheets compartilhados estilo TV Time (screenshots #47, #51–#53, #59–#61)
// ============================================================================

/// Abre o menu de opções de uma série/filme (long-press no pôster ou `•••`).
Future<void> showItemOptionsSheet(
  BuildContext context,
  WidgetRef ref,
  WatchedItemModel item,
) {
  final notifier = ref.read(watchedListControllerProvider.notifier);

  String statusLabel() {
    if (!item.isTvShow) {
      return item.status == WatchedStatus.watched
          ? (item.watchCount >= 2 ? 'Assistido ×${item.watchCount}' : 'Assistido')
          : 'Não assistido';
    }
    if (item.isArchived) return 'Interrompida';
    if (item.isCompleted) return 'Concluída';
    if (item.isWatchLater) return 'Assistir depois';
    if (item.hasStarted) return 'Assistindo';
    return 'Não iniciada';
  }

  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: SwSurfaceColors.cardElevated,
    showDragHandle: false,
    builder: (sheetContext) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
                child: Text(
                  statusLabel(),
                  style: const TextStyle(
                    color: SwNeutralColors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
          LinearProgressIndicator(
            value: item.isTvShow
                ? item.progressFraction
                : (item.status == WatchedStatus.watched ? 1.0 : 0.0),
            minHeight: 2,
            backgroundColor: SwSurfaceColors.divider,
            color: swSeriesProgressColor(item),
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined, color: SwNeutralColors.white),
            title: const Text('Personalizar'),
            onTap: () {
              Navigator.pop(sheetContext);
              _showCustomizeArtworkSheet(context, ref, item);
            },
          ),
          const Divider(height: 1),
          if (item.isTvShow ||
              item.status == WatchedStatus.watched ||
              item.isFavorite) ...[
            ListTile(
              leading: Icon(
                item.isFavorite ? Icons.favorite : Icons.favorite_border,
                color: item.isFavorite
                    ? SwSupportColors.error
                    : SwNeutralColors.white,
              ),
              title: Text(
                item.isFavorite
                    ? 'Remover dos favoritos'
                    : 'Adicionar aos favoritos',
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                notifier.toggleFavorite(item.id);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      item.isFavorite
                          ? '"${item.title}" removido dos favoritos'
                          : '"${item.title}" adicionado aos favoritos',
                    ),
                  ),
                );
              },
            ),
            const Divider(height: 1),
          ],
          ListTile(
            leading: const Icon(Icons.playlist_add, color: SwNeutralColors.white),
            title: const Text('Adicionar à lista'),
            onTap: () {
              Navigator.pop(sheetContext);
              showCustomListPickerSheet(context, ref, item.id, item.title);
            },
          ),
          const Divider(height: 1),
          if (item.isTvShow) ...[
            ListTile(
              leading: Icon(
                item.isWatchLater ? Icons.watch_later : Icons.schedule,
                color: item.isWatchLater
                    ? SwBrandColors.primary
                    : SwNeutralColors.white,
              ),
              title: Text(
                item.isWatchLater
                    ? 'Remover de assistir depois'
                    : 'Assistir depois',
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                notifier.toggleWatchLater(item.id);
              },
            ),
            const Divider(height: 1),
            ListTile(
              leading: Icon(
                item.isArchived ? Icons.unarchive_outlined : Icons.archive_outlined,
                color: SwNeutralColors.white,
              ),
              title: Text(
                item.isArchived ? 'Reativar série' : 'Interromper / arquivar / dropar',
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                notifier.toggleArchived(item.id);
              },
            ),
            const Divider(height: 1),
          ],
          ListTile(
            leading: const Icon(Icons.indeterminate_check_box_outlined,
                color: SwNeutralColors.white),
            title: Text(item.isTvShow ? 'Remover série' : 'Remover filme'),
            onTap: () {
              Navigator.pop(sheetContext);
              notifier.removeFromWatched(item.id);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('"${item.title}" removido da lista')),
              );
            },
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.ios_share, color: SwNeutralColors.white),
            title: const Text('Compartilhar'),
            onTap: () {
              Navigator.pop(sheetContext);
              final text =
                  'Estou acompanhando "${item.title}" no Safe Watch! (${item.progressText})';
              Clipboard.setData(ClipboardData(text: text));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Texto copiado para a área de transferência!'),
                ),
              );
            },
          ),
        ],
          ),
        ),
      ),
    ),
  );
}

void _showCustomizeArtworkSheet(
  BuildContext context,
  WidgetRef ref,
  WatchedItemModel item,
) {
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: SwSurfaceColors.cardElevated,
    showDragHandle: false,
    builder: (sheetContext) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 18, 20, 14),
                child: Text(
                  'Personalizar',
                  style: TextStyle(
                    color: SwNeutralColors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
          const Divider(height: 1),
          ListTile(
            title: const Text('Alterar pôster'),
            onTap: () {
              Navigator.pop(sheetContext);
              _showArtworkUrlDialog(context, ref, item, isPoster: true);
            },
          ),
          const Divider(height: 1),
          ListTile(
            title: const Text('Alterar banner'),
            onTap: () {
              Navigator.pop(sheetContext);
              _showArtworkUrlDialog(context, ref, item, isPoster: false);
            },
          ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> _showArtworkUrlDialog(
  BuildContext context,
  WidgetRef ref,
  WatchedItemModel item, {
  required bool isPoster,
}) async {
  final controller = TextEditingController(
    text: isPoster
        ? (item.customPosterUrl ?? '')
        : (item.customBackdropUrl ?? ''),
  );
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(isPoster ? 'URL do pôster' : 'URL do banner'),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: const InputDecoration(
          hintText: 'https://...',
          helperText: 'Deixe vazio para restaurar o padrão',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('CANCELAR'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(ctx, controller.text.trim()),
          child: const Text('SALVAR'),
        ),
      ],
    ),
  );
  controller.dispose();
  if (result == null) return;
  if (result.isNotEmpty && !isSafePublicHttpsUrl(result)) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Informe apenas uma URL HTTPS pública válida.'),
        ),
      );
    }
    return;
  }
  final notifier = ref.read(watchedListControllerProvider.notifier);
  if (isPoster) {
    await notifier.setCustomArtwork(
      item.id,
      posterUrl: result.isEmpty ? null : result,
      clearPoster: result.isEmpty,
    );
  } else {
    await notifier.setCustomArtwork(
      item.id,
      backdropUrl: result.isEmpty ? null : result,
      clearBackdrop: result.isEmpty,
    );
  }
}

/// Seletor para adicionar/remover um item em listas personalizadas.
Future<void> showCustomListPickerSheet(
  BuildContext context,
  WidgetRef ref,
  String itemId,
  String itemTitle,
) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: SwSurfaceColors.cardElevated,
    builder: (sheetContext) => Consumer(
      builder: (ctx, ref, _) {
        final lists = ref.watch(customListsControllerProvider).valueOrNull ?? const [];
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Text(
                  'Adicionar "$itemTitle" à lista',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: SwNeutralColors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (lists.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'Você ainda não criou nenhuma lista personalizada.',
                    style: TextStyle(color: SwNeutralColors.gray500),
                  ),
                )
              else
                for (final list in lists) ...[
                  CheckboxListTile(
                    activeColor: SwBrandColors.primary,
                    checkColor: SwNeutralColors.black,
                    title: Text(list.name),
                    subtitle: Text('${list.itemIds.length} itens'),
                    value: list.itemIds.contains(itemId),
                    onChanged: (_) => ref
                        .read(customListsControllerProvider.notifier)
                        .toggleItemInList(list.id, itemId),
                  ),
                ],
              Padding(
                padding: const EdgeInsets.all(SwSpacing.md),
                child: ElevatedButton.icon(
                  onPressed: () async {
                    final nameCtrl = TextEditingController();
                    final created = await showDialog<String>(
                      context: ctx,
                      builder: (dCtx) => AlertDialog(
                        title: const Text('Nova lista'),
                        content: TextField(
                          controller: nameCtrl,
                          autofocus: true,
                          decoration: const InputDecoration(
                            hintText: 'Ex: Para maratonar',
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(dCtx),
                            child: const Text('CANCELAR'),
                          ),
                          ElevatedButton(
                            onPressed: () =>
                                Navigator.pop(dCtx, nameCtrl.text.trim()),
                            child: const Text('CRIAR'),
                          ),
                        ],
                      ),
                    );
                    nameCtrl.dispose();
                    if (created != null && created.isNotEmpty) {
                      final newList = await ref
                          .read(customListsControllerProvider.notifier)
                          .createList(created);
                      await ref
                          .read(customListsControllerProvider.notifier)
                          .toggleItemInList(newList.id, itemId);
                    }
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('CRIAR NOVA LISTA'),
                ),
              ),
            ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Bottom sheet "Marcar como..." para episódios (screenshots #59 e #61).
Future<void> showEpisodeStatusSheet(
  BuildContext context, {
  required int currentCount,
  required VoidCallback onUnwatched,
  required VoidCallback onRewatch,
  required VoidCallback onWatchedOnce,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: SwSurfaceColors.cardElevated,
    showDragHandle: false,
    builder: (sheetContext) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 18, 20, 14),
                child: Text(
                  'Marcar como...',
                  style: TextStyle(
                    color: SwNeutralColors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.visibility_off_outlined,
                color: SwNeutralColors.white),
            title: const Text('Não assistido'),
            onTap: () {
              Navigator.pop(sheetContext);
              onUnwatched();
            },
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.add_box_outlined,
                color: SwNeutralColors.white),
            title: const Text('Reassistido'),
            onTap: () {
              Navigator.pop(sheetContext);
              onRewatch();
            },
          ),
          if (currentCount >= 2) ...[
            const Divider(height: 1),
            ListTile(
              leading: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  border: Border.all(color: SwNeutralColors.white, width: 1.5),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: const Center(
                  child: Text(
                    '1',
                    style: TextStyle(
                      color: SwNeutralColors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              title: const Text('Assistido uma vez'),
              onTap: () {
                Navigator.pop(sheetContext);
                onWatchedOnce();
              },
            ),
          ],
            ],
          ),
        ),
      ),
    ),
  );
}
