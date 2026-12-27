import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safe_watch/core/routes/app_route.dart';
import 'package:safe_watch/core/theme/theme.dart';
import 'package:safe_watch/features/reading/controllers/reading_library_controller.dart';
import 'package:safe_watch/features/reading/models/manga_chapter_model.dart';
import 'package:safe_watch/features/reading/models/manga_model.dart';
import 'package:safe_watch/features/reading/models/reading_item_model.dart';
import 'package:safe_watch/features/reading/templates/manga_reader_template.dart';
import 'package:safe_watch/shared/widgets/sw_media_widgets.dart';

// ============================================================================
// Safe Watch — Detalhes de Mangá / Manhwa (estilo prints manhwas-1-001)
// ============================================================================

class MangaDetailTemplate extends ConsumerStatefulWidget {
  const MangaDetailTemplate({required this.manga, super.key});

  final MangaModel manga;

  @override
  ConsumerState<MangaDetailTemplate> createState() =>
      _MangaDetailTemplateState();
}

class _MangaDetailTemplateState extends ConsumerState<MangaDetailTemplate> {
  MangaModel? _detailedManga;
  List<MangaChapterModel> _chapters = const [];
  bool _loadingChapters = true;
  String? _error;
  bool _descending = true;
  bool _isGrid = true;
  bool _expandSynopsis = false;
  late String _langFilter;
  late String _activeChapterSourceId;
  bool _userManuallySelectedSource = false;
  String? _autoFallbackMessage;
  bool _dmcaGapDetected = false;
  String? _matchedAltTitle;
  String? _nativePtBrSynopsis;
  String? _translatedSynopsis;
  bool _translatingSynopsis = false;
  bool _showOriginalSynopsis = false;
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    _langFilter = ref.read(readingSettingsProvider).preferredLanguage;
    final saved = ref
        .read(readingLibraryControllerProvider.notifier)
        .findByManga(
          widget.manga.sourceId,
          widget.manga.id,
          title: widget.manga.title,
          altTitles: widget.manga.altTitles,
        );
    if (saved != null && saved.preferredChapterSourceId.isNotEmpty) {
      _activeChapterSourceId = saved.preferredChapterSourceId;
      _userManuallySelectedSource = true;
    } else {
      _activeChapterSourceId = widget.manga.sourceId;
    }
    _loadData();
  }

  String _sourceLabel(String sourceId) {
    if (sourceId.startsWith('custom:')) {
      final rawId = sourceId.substring('custom:'.length);
      for (final c in ref.read(customMangaSourcesProvider)) {
        if (c.id == rawId || c.sourceId == sourceId) return c.name;
      }
      return 'Fonte externa';
    }
    return switch (sourceId) {
      'mangalivre' => 'MangaLivre (PT-BR)',
      'weebcentral' => 'WeebCentral (EN)',
      _ => 'MangaDex',
    };
  }

  List<String> _buildCandidateTitles(MangaModel manga, ReadingItemModel? saved) {
    final seen = <String>{};
    final result = <String>[];
    for (final raw in [
      manga.title,
      ...manga.altTitles,
      if (saved != null) ...saved.altTitles,
    ]) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      final key = trimmed.toLowerCase();
      if (seen.add(key)) result.add(trimmed);
    }
    return result;
  }

  Future<void> _maybeTranslateSynopsis(MangaModel manga, int token) async {
    if (manga.description.isEmpty) return;
    // Privacidade: nunca envia sinopses de obras privadas nem sem opt-in explícito.
    if (manga.isAdult) return;
    if (!ref.read(readingSettingsProvider).autoTranslateSynopsis) return;
    final lang = manga.descriptionLanguage.toLowerCase();
    if (lang == 'pt-br' || lang == 'pt') return;
    if (_nativePtBrSynopsis != null && _nativePtBrSynopsis!.isNotEmpty) return;
    if (_translatedSynopsis != null && _translatedSynopsis!.isNotEmpty) return;

    if (mounted) setState(() => _translatingSynopsis = true);
    final translated = await ref
        .read(mangaSynopsisTranslatorProvider)
        .translateToPtBr(
          manga.description,
          sourceLang: lang.isNotEmpty ? lang : 'en',
          cacheKey: '${manga.sourceId}:${manga.id}:${manga.description.hashCode}',
        );
    if (!mounted || token != _loadToken) return;
    setState(() {
      _translatingSynopsis = false;
      if (translated != null && translated.isNotEmpty) {
        _translatedSynopsis = translated;
      }
    });
  }

  void _switchChapterSource(String sourceId) {
    if (_activeChapterSourceId == sourceId) return;
    setState(() {
      _userManuallySelectedSource = true;
      _autoFallbackMessage = null;
      _matchedAltTitle = null;
      _activeChapterSourceId = sourceId;
    });
    _loadData();
  }

  Future<(List<MangaChapterModel>, String?, MangaModel?)>
      _loadChaptersFromAlternateSource(
    String targetSourceId,
    List<String> candidateTitles,
    bool allowErotica,
  ) async {
    final chapterSource = ref.read(mangaSourceByIdProvider(targetSourceId));
    MangaModel? matched;
    for (final title in candidateTitles) {
      final searchResults = await chapterSource.searchManga(
        title,
        allowErotica: allowErotica,
      );
      matched = swPickBestMangaMatch(searchResults, title);
      if (matched != null) break;
      if (candidateTitles.isNotEmpty && title != candidateTitles.first) {
        matched = swPickBestMangaMatch(searchResults, candidateTitles.first);
        if (matched != null) break;
      }
    }
    if (matched == null) return (const <MangaChapterModel>[], null, null);

    final chapters = await chapterSource.getChapters(
      matched.id,
      preferredLanguage: _langFilter,
      allowErotica: allowErotica,
    );

    String? ptSynopsis;
    if (targetSourceId == 'mangalivre' || targetSourceId.startsWith('custom:')) {
      try {
        final altDetails = await chapterSource.getMangaDetails(matched.id);
        if (altDetails.description.isNotEmpty) {
          ptSynopsis = altDetails.description;
        }
      } catch (_) {}
    }

    return (chapters, ptSynopsis, matched);
  }

  Future<void> _loadData() async {
    final token = ++_loadToken;
    setState(() {
      _loadingChapters = true;
      _error = null;
      _dmcaGapDetected = false;
    });

    try {
      final allowErotica = ref.read(readingSettingsProvider).allowErotica;
      final primarySource = ref.read(mangaSourceByIdProvider(widget.manga.sourceId));

      MangaModel manga = _detailedManga ?? widget.manga;
      // Sempre atualiza detalhes quando for MangaDex para corrigir títulos
      // salvos anteriormente em `ko-ro`, tags em inglês e `descriptionLanguage`.
      if (widget.manga.sourceId == 'mangadex' ||
          manga.description.isEmpty ||
          manga.tags.isEmpty) {
        try {
          manga = await primarySource.getMangaDetails(widget.manga.id);
        } catch (_) {}
      }
      final effectiveAllowErotica = allowErotica || manga.isAdult;

      if (!mounted || token != _loadToken) return;
      setState(() => _detailedManga = manga);

      var resolvedSourceId = _activeChapterSourceId;
      var autoFallbackMsg = _autoFallbackMessage;
      String? newNativePtSynopsis;
      String? newMatchedTitle;
      List<MangaChapterModel> chapters;

      if (_activeChapterSourceId == widget.manga.sourceId) {
        final chapterSource =
            ref.read(mangaSourceByIdProvider(_activeChapterSourceId));
        chapters = await chapterSource.getChapters(
          manga.id,
          preferredLanguage: _langFilter,
          allowErotica: effectiveAllowErotica,
        );
      } else {
        final saved = ref
            .read(readingLibraryControllerProvider.notifier)
            .findByManga(
              manga.sourceId,
              manga.id,
              title: manga.title,
              altTitles: manga.altTitles,
            );
        final candidateTitles = _buildCandidateTitles(manga, saved);
        final (altChapters, ptSyn, matched) =
            await _loadChaptersFromAlternateSource(
          _activeChapterSourceId,
          candidateTitles,
          effectiveAllowErotica,
        );
        chapters = altChapters;
        newNativePtSynopsis = ptSyn;
        newMatchedTitle = matched?.title;
        if (matched != null && chapters.isNotEmpty) {
          final hasPt = chapters.any((c) {
            final l = c.language.toLowerCase();
            return l == 'pt-br' || l == 'pt';
          });
          unawaited(
            ref
                .read(readingLibraryControllerProvider.notifier)
                .saveSourcePreference(
                  manga,
                  chapterSourceId: _activeChapterSourceId,
                  matchedTitle: matched.title,
                  hasPtBr: hasPt ? true : null,
                ),
          );
        }
      }

      var hasDmcaGap = false;
      if (resolvedSourceId == 'mangadex' && chapters.isNotEmpty) {
        double maxCh = 0;
        for (final ch in chapters) {
          if (ch.numericChapter > maxCh) maxCh = ch.numericChapter;
        }
        if (maxCh >= 10 && chapters.length < maxCh * 0.7) {
          hasDmcaGap = true;
        }
      }

      // Fallback automático quando o MangaDex não tem capítulos completos (DMCA)
      // e o usuário ainda não escolheu manualmente uma fonte.
      if (resolvedSourceId == 'mangadex' &&
          !_userManuallySelectedSource &&
          (chapters.isEmpty || hasDmcaGap)) {
        final dexCount = chapters.length;
        final saved = ref
            .read(readingLibraryControllerProvider.notifier)
            .findByManga(
              manga.sourceId,
              manga.id,
              title: manga.title,
              altTitles: manga.altTitles,
            );
        final candidateTitles = _buildCandidateTitles(manga, saved);
        try {
          final (mlChapters, mlSyn, mlMatched) =
              await _loadChaptersFromAlternateSource(
            'mangalivre',
            candidateTitles,
            effectiveAllowErotica,
          );
          if (mlChapters.length > dexCount) {
            resolvedSourceId = 'mangalivre';
            chapters = mlChapters;
            newNativePtSynopsis = mlSyn ?? newNativePtSynopsis;
            newMatchedTitle = mlMatched?.title;
            hasDmcaGap = false;
            autoFallbackMsg =
                'Capítulos completos carregados via MangaLivre (PT-BR)';
          }
        } catch (_) {}

        if (resolvedSourceId == 'mangadex') {
          try {
            final (wcChapters, _, wcMatched) =
                await _loadChaptersFromAlternateSource(
              'weebcentral',
              candidateTitles,
              effectiveAllowErotica,
            );
            if (wcChapters.length > dexCount) {
              resolvedSourceId = 'weebcentral';
              chapters = wcChapters;
              newMatchedTitle = wcMatched?.title;
              hasDmcaGap = false;
              autoFallbackMsg =
                  'Capítulos completos carregados via WeebCentral (EN)';
            }
          } catch (_) {}
        }
      }

      if (!mounted || token != _loadToken) return;
      setState(() {
        _activeChapterSourceId = resolvedSourceId;
        _autoFallbackMessage = autoFallbackMsg;
        _matchedAltTitle = newMatchedTitle;
        if (newNativePtSynopsis != null && newNativePtSynopsis.isNotEmpty) {
          _nativePtBrSynopsis = newNativePtSynopsis;
        }
        _chapters = chapters;
        _dmcaGapDetected = hasDmcaGap;
        _loadingChapters = false;
      });

      await ref
          .read(readingLibraryControllerProvider.notifier)
          .syncLatestChapter(manga, chapters);

      // Dispara tradução automática da sinopse em background caso necessário.
      unawaited(_maybeTranslateSynopsis(manga, token));
    } catch (e) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _loadingChapters = false;
        _error =
            'Não foi possível carregar os capítulos de ${_sourceLabel(_activeChapterSourceId)}.';
      });
    }
  }

  void _openChapter(MangaChapterModel chapter) {
    final sortedAsc = [..._chapters]
      ..sort((a, b) => a.numericChapter.compareTo(b.numericChapter));
    final idx = sortedAsc.indexWhere((c) => c.id == chapter.id);
    if (idx == -1) return;

    context.push(
      SwRoutes.mangaReader,
      extra: MangaReaderArgs(
        manga: _detailedManga ?? widget.manga,
        chaptersAsc: sortedAsc,
        initialIndex: idx,
        chapterSourceId: _activeChapterSourceId,
      ),
    );
  }

  MangaChapterModel? _targetReadChapter(ReadingItemModel? localItem) {
    if (_chapters.isEmpty) return null;
    final asc = [..._chapters]
      ..sort((a, b) => a.numericChapter.compareTo(b.numericChapter));
    if (localItem == null || localItem.lastReadChapter.isEmpty) {
      return asc.first;
    }
    final lastKey = normalizeChapterKey(localItem.lastReadChapter);
    for (final ch in asc) {
      if (normalizeChapterKey(ch.chapter) == lastKey ||
          ch.id == localItem.lastReadChapterId) {
        return ch;
      }
    }
    return asc.first;
  }

  void _showChapterOptions(
    MangaChapterModel chapter,
    ReadingItemModel? localItem,
  ) {
    final manga = _detailedManga ?? widget.manga;
    final notifier = ref.read(readingLibraryControllerProvider.notifier);
    final isRead = localItem?.isChapterRead(chapter.id, chapter.chapter) ?? false;

    final asc = [..._chapters]
      ..sort((a, b) => a.numericChapter.compareTo(b.numericChapter));
    final idx = asc.indexWhere((c) => c.id == chapter.id);
    final previousChapters = idx >= 0 ? asc.sublist(0, idx + 1) : [chapter];

    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: SwSurfaceColors.cardElevated,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
              child: Text(
                'Capítulo ${chapter.shortLabel}'
                '${chapter.title.isNotEmpty ? ' — ${chapter.title}' : ''}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: SwNeutralColors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: const Text('Ler capítulo'),
              onTap: () {
                Navigator.pop(ctx);
                _openChapter(chapter);
              },
            ),
            if (!isRead)
              ListTile(
                leading: const Icon(Icons.check_circle_outline),
                title: const Text('Marcar como lido'),
                onTap: () {
                  Navigator.pop(ctx);
                  notifier.markChapterRead(manga, chapter);
                },
              )
            else if (localItem != null)
              ListTile(
                leading: const Icon(Icons.remove_circle_outline),
                title: const Text('Desmarcar como lido'),
                onTap: () {
                  Navigator.pop(ctx);
                  notifier.unmarkChapterRead(localItem.id, chapter);
                },
              ),
            ListTile(
              leading: const Icon(Icons.done_all_rounded),
              title: Text(
                'Marcar até o cap. ${chapter.shortLabel} como lidos',
              ),
              onTap: () {
                Navigator.pop(ctx);
                notifier.markChaptersBatchRead(manga, previousChapters);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final manga = _detailedManga ?? widget.manga;
    final libItems =
        ref.watch(readingLibraryControllerProvider).valueOrNull ?? const [];
    final localItem = libItems.cast<ReadingItemModel?>().firstWhere(
          (i) => i?.sourceId == manga.sourceId && i?.mangaId == manga.id,
          orElse: () => null,
        );
    final isFav = localItem?.isFavorite ?? false;
    final targetChapter = _targetReadChapter(localItem);
    final displayChapters = [..._chapters]..sort(
        (a, b) => _descending
            ? b.numericChapter.compareTo(a.numericChapter)
            : a.numericChapter.compareTo(b.numericChapter),
      );

    return Scaffold(
      appBar: AppBar(
        backgroundColor: SwSurfaceColors.background,
        leading: IconButton(
          icon: const Icon(Icons.chevron_left, size: 30),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Detalhes da Obra',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Inverter ordem',
            icon: Icon(
              _descending
                  ? Icons.arrow_downward_rounded
                  : Icons.arrow_upward_rounded,
            ),
            onPressed: () => setState(() => _descending = !_descending),
          ),
          IconButton(
            tooltip: _isGrid ? 'Mostrar em lista' : 'Mostrar em grade',
            icon: Icon(
              _isGrid ? Icons.view_list_rounded : Icons.grid_view_rounded,
            ),
            onPressed: () => setState(() => _isGrid = !_isGrid),
          ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      width: 108,
                      height: 158,
                      child: SwPosterImage(
                        url: manga.coverLargeUrl,
                        fallbackIcon: Icons.menu_book_outlined,
                        fallbackTitle: manga.title,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          manga.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: SwNeutralColors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                        if (manga.author.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            manga.author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: SwNeutralColors.gray300,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        if (manga.tags.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            manga.tags.take(5).join(', '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: SwNeutralColors.gray400,
                              fontSize: 12,
                            ),
                          ),
                        ],
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                '${manga.statusLabelPt} • ${manga.contentType.label} • ${manga.sourceDisplayName}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: SwBrandColors.primary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (manga.isAdult) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: SwSurfaceColors.pill,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: SwSurfaceColors.cardBorder,
                                  ),
                                ),
                                child: const Text(
                                  '18+',
                                  style: TextStyle(
                                    color: SwNeutralColors.gray400,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 38,
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                    side: BorderSide(
                                      color: isFav
                                          ? SwBrandColors.upToDateAmber
                                          : SwSurfaceColors.cardBorder,
                                    ),
                                    backgroundColor: isFav
                                        ? SwBrandColors.upToDateAmber
                                            .withValues(alpha: 0.14)
                                        : SwSurfaceColors.card,
                                  ),
                                  onPressed: () => ref
                                      .read(readingLibraryControllerProvider
                                          .notifier)
                                      .toggleFavorite(manga),
                                  icon: Icon(
                                    isFav
                                        ? Icons.star_rounded
                                        : Icons.star_border_rounded,
                                    size: 18,
                                    color: SwBrandColors.upToDateAmber,
                                  ),
                                  label: Text(
                                    isFav ? 'Favorito' : 'Favoritar',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: SwNeutralColors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: SizedBox(
                                height: 38,
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    backgroundColor: SwBrandColors.primary,
                                    foregroundColor: const Color(0xFF05131E),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                  ),
                                  onPressed: targetChapter == null
                                      ? null
                                      : () => _openChapter(targetChapter),
                                  child: Text(
                                    targetChapter == null
                                        ? 'Sem caps'
                                        : 'Ler ${targetChapter.shortLabel}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          if (manga.description.isNotEmpty ||
              (_nativePtBrSynopsis != null && _nativePtBrSynopsis!.isNotEmpty))
            SliverToBoxAdapter(
              child: Builder(
                builder: (context) {
                  final hasNativePt = _nativePtBrSynopsis != null &&
                      _nativePtBrSynopsis!.isNotEmpty;
                  final hasTranslated = _translatedSynopsis != null &&
                      _translatedSynopsis!.isNotEmpty;
                  final shownText = hasNativePt && !_showOriginalSynopsis
                      ? _nativePtBrSynopsis!
                      : (hasTranslated && !_showOriginalSynopsis
                          ? _translatedSynopsis!
                          : manga.description);
                  final isAlreadyPt = hasNativePt ||
                      manga.descriptionLanguage.toLowerCase() == 'pt-br' ||
                      manga.descriptionLanguage.toLowerCase() == 'pt';

                  return InkWell(
                    onTap: () =>
                        setState(() => _expandSynopsis = !_expandSynopsis),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            shownText,
                            maxLines: _expandSynopsis ? 40 : 4,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: SwNeutralColors.gray300,
                              fontSize: 13,
                              height: 1.4,
                            ),
                          ),
                          if (hasNativePt || hasTranslated || _translatingSynopsis || !isAlreadyPt)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Row(
                                children: [
                                  if (_translatingSynopsis)
                                    const Text(
                                      'Traduzindo sinopse para PT-BR...',
                                      style: TextStyle(
                                        color: SwNeutralColors.gray500,
                                        fontSize: 11,
                                      ),
                                    )
                                  else if (hasNativePt)
                                    GestureDetector(
                                      onTap: () => setState(
                                        () => _showOriginalSynopsis =
                                            !_showOriginalSynopsis,
                                      ),
                                      child: Text(
                                        _showOriginalSynopsis
                                            ? 'Ver sinopse PT-BR (${_sourceLabel(_activeChapterSourceId)})'
                                            : 'Sinopse PT-BR (${_sourceLabel(_activeChapterSourceId)}) • Ver original',
                                        style: const TextStyle(
                                          color: SwBrandColors.primary,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    )
                                  else if (hasTranslated)
                                    GestureDetector(
                                      onTap: () => setState(
                                        () => _showOriginalSynopsis =
                                            !_showOriginalSynopsis,
                                      ),
                                      child: Text(
                                        _showOriginalSynopsis
                                            ? 'Ver sinopse em PT-BR'
                                            : 'Traduzida para PT-BR • Ver original',
                                        style: const TextStyle(
                                          color: SwBrandColors.primary,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

          SliverToBoxAdapter(
            child: Builder(
              builder: (context) {
                final customSources = ref.watch(customMangaSourcesProvider);
                final allSources = <(String, String)>[
                  const ('mangadex', 'MangaDex'),
                  const ('mangalivre', 'MangaLivre (PT-BR)'),
                  const ('weebcentral', 'WeebCentral (EN)'),
                  for (final c in customSources) (c.sourceId, c.name),
                ];
                return SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    children: [
                      for (final src in allSources)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(src.$2),
                            selected: _activeChapterSourceId == src.$1,
                            visualDensity: VisualDensity.compact,
                            selectedColor: SwBrandColors.primary,
                            backgroundColor: SwSurfaceColors.card,
                            labelStyle: TextStyle(
                              color: _activeChapterSourceId == src.$1
                                  ? const Color(0xFF05131E)
                                  : SwNeutralColors.gray300,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                            shape: const StadiumBorder(),
                            onSelected: (_) => _switchChapterSource(src.$1),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),

          if (_dmcaGapDetected)
            SliverToBoxAdapter(
              child: Container(
                margin: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: SwBrandColors.upToDateAmber.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: SwBrandColors.upToDateAmber.withValues(alpha: 0.5),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                          color: SwBrandColors.upToDateAmber,
                        ),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Capítulos incompletos no MangaDex (DMCA)',
                            style: TextStyle(
                              color: SwNeutralColors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: SwBrandColors.primary,
                            foregroundColor: const Color(0xFF05131E),
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                          ),
                          onPressed: () => _switchChapterSource('mangalivre'),
                          child: const Text(
                            'Ler no MangaLivre (PT-BR)',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                          ),
                          onPressed: () => _switchChapterSource('weebcentral'),
                          child: const Text(
                            'WeebCentral (EN)',
                            style: TextStyle(
                              color: SwNeutralColors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

          if (_matchedAltTitle != null &&
              _matchedAltTitle!.isNotEmpty &&
              _activeChapterSourceId != widget.manga.sourceId)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                child: Text(
                  'Fonte: ${_sourceLabel(_activeChapterSourceId)} • $_matchedAltTitle',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: SwNeutralColors.gray400,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),

          if (_autoFallbackMessage != null)
            SliverToBoxAdapter(
              child: Container(
                margin: const EdgeInsets.fromLTRB(14, 8, 14, 2),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: SwBrandColors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: SwBrandColors.primary.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.auto_awesome_rounded,
                      size: 15,
                      color: SwBrandColors.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _autoFallbackMessage!,
                        style: const TextStyle(
                          color: SwBrandColors.primary,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
              child: Row(
                children: [
                  Text(
                    'Capítulos (${_chapters.length})',
                    style: const TextStyle(
                      color: SwNeutralColors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  if (_activeChapterSourceId == 'mangadex')
                    for (final entry in const [
                      ('both', 'PT/EN'),
                      ('pt-br', 'PT-BR'),
                      ('en', 'EN'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: ChoiceChip(
                          label: Text(entry.$2),
                          selected: _langFilter == entry.$1,
                          visualDensity: VisualDensity.compact,
                          selectedColor: SwBrandColors.primary,
                          backgroundColor: SwSurfaceColors.card,
                          labelStyle: TextStyle(
                            color: _langFilter == entry.$1
                                ? const Color(0xFF05131E)
                                : SwNeutralColors.gray300,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                          shape: const StadiumBorder(),
                          onSelected: (_) {
                            setState(() => _langFilter = entry.$1);
                            _loadData();
                          },
                        ),
                      ),
                ],
              ),
            ),
          ),

          if (_loadingChapters)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: SwErrorState(error: _error!, onRetry: _loadData),
            )
          else if (displayChapters.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: SwEmptyState(
                icon: Icons.menu_book_outlined,
                message:
                    'Nenhuma obra correspondente encontrada em ${_sourceLabel(_activeChapterSourceId)}.',
              ),
            )
          else if (_isGrid)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 32),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 5,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.45,
                ),
                delegate: SliverChildBuilderDelegate(
                  childCount: displayChapters.length,
                  (context, index) {
                    final ch = displayChapters[index];
                    final isCurrent = targetChapter?.id == ch.id &&
                        (localItem?.lastReadChapter.isNotEmpty ?? false);
                    final isRead =
                        localItem?.isChapterRead(ch.id, ch.chapter) ?? false;

                    final bg = isCurrent
                        ? SwBrandColors.primary
                        : (isRead
                            ? SwSurfaceColors.cardBorder
                            : SwSurfaceColors.cardElevated);
                    final fg = isCurrent
                        ? const Color(0xFF05131E)
                        : (isRead
                            ? SwNeutralColors.gray400
                            : SwNeutralColors.white);

                    return Material(
                      color: bg,
                      borderRadius: BorderRadius.circular(6),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => _openChapter(ch),
                        onLongPress: () => _showChapterOptions(ch, localItem),
                        child: Center(
                          child: Text(
                            ch.shortLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: fg,
                              fontSize: 13,
                              fontWeight: isCurrent
                                  ? FontWeight.w900
                                  : FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 32),
              sliver: SliverList.separated(
                itemCount: displayChapters.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (context, index) {
                  final ch = displayChapters[index];
                  final isCurrent = targetChapter?.id == ch.id &&
                      (localItem?.lastReadChapter.isNotEmpty ?? false);
                  final isRead =
                      localItem?.isChapterRead(ch.id, ch.chapter) ?? false;

                  return Material(
                    color: isCurrent
                        ? SwBrandColors.primary.withValues(alpha: 0.16)
                        : SwSurfaceColors.cardElevated,
                    borderRadius: BorderRadius.circular(6),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => _openChapter(ch),
                      onLongPress: () => _showChapterOptions(ch, localItem),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Cap. ${ch.shortLabel}'
                                    '${ch.title.isNotEmpty ? ' — ${ch.title}' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: isCurrent
                                          ? SwBrandColors.primary
                                          : (isRead
                                              ? SwNeutralColors.gray400
                                              : SwNeutralColors.white),
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${ch.languageBadge}'
                                    '${ch.scanlationGroup.isNotEmpty ? ' • ${ch.scanlationGroup}' : ''}'
                                    '${ch.pages > 0 ? ' • ${ch.pages} págs' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: SwNeutralColors.gray500,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isRead)
                              const Icon(
                                Icons.check_circle_rounded,
                                size: 18,
                                color: SwBrandColors.watchedGreen,
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
