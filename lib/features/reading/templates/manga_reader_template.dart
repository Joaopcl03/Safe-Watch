import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safe_watch/core/theme/theme.dart';
import 'package:safe_watch/features/reading/controllers/reading_library_controller.dart';
import 'package:safe_watch/features/reading/models/manga_chapter_model.dart';
import 'package:safe_watch/features/reading/models/manga_model.dart';

// ============================================================================
// Safe Watch — Leitor Nativo de Mangás e Manhwas (Webtoon + Páginas)
// ============================================================================

class MangaReaderArgs {
  const MangaReaderArgs({
    required this.manga,
    required this.chaptersAsc,
    required this.initialIndex,
    this.chapterSourceId,
  });

  final MangaModel manga;
  final List<MangaChapterModel> chaptersAsc;
  final int initialIndex;

  /// Fonte dos capítulos quando o usuário troca de fonte na tela de detalhes
  /// (ex.: obra aberta do MangaDex mas lida via MangaLivre ou WeebCentral).
  final String? chapterSourceId;

  String get effectiveSourceId =>
      (chapterSourceId != null && chapterSourceId!.isNotEmpty)
          ? chapterSourceId!
          : manga.sourceId;
}

class MangaReaderTemplate extends ConsumerStatefulWidget {
  const MangaReaderTemplate({required this.args, super.key});

  final MangaReaderArgs args;

  @override
  ConsumerState<MangaReaderTemplate> createState() =>
      _MangaReaderTemplateState();
}

class _MangaReaderTemplateState extends ConsumerState<MangaReaderTemplate> {
  static const double _kPlaceholderHeight = 240;

  late int _chapterIndex;
  late MangaReadingMode _mode;
  late bool _dataSaver;
  bool _showHud = true;
  bool _loading = true;
  String? _error;
  MangaChapterPages? _pages;
  List<String> _urls = const [];
  int _currentPage = 0;
  final Set<int> _failedPages = <int>{};
  final Set<int> _loadedPages = <int>{};
  int _retryGeneration = 0;

  final ScrollController _webtoonCtrl = ScrollController();
  late PageController _pageCtrl;

  MangaChapterModel get _chapter => widget.args.chaptersAsc[_chapterIndex];
  bool get _hasPrev => _chapterIndex > 0;
  bool get _hasNext => _chapterIndex < widget.args.chaptersAsc.length - 1;

  @override
  void initState() {
    super.initState();
    _chapterIndex = widget.args.initialIndex;
    final libItem = ref
        .read(readingLibraryControllerProvider.notifier)
        .findByManga(widget.args.manga.sourceId, widget.args.manga.id);
    _mode = libItem?.readingMode ?? widget.args.manga.defaultReadingMode;
    _dataSaver = ref.read(readingSettingsProvider).dataSaver;
    _pageCtrl = PageController();
    _webtoonCtrl.addListener(_onWebtoonScroll);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _loadChapter();
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _webtoonCtrl.removeListener(_onWebtoonScroll);
    _webtoonCtrl.dispose();
    _pageCtrl.dispose();
    super.dispose();
  }

  void _onWebtoonScroll() {
    if (_urls.isEmpty || !_webtoonCtrl.hasClients) return;
    final max = _webtoonCtrl.position.maxScrollExtent;
    if (max <= 0) return;
    final est = ((_webtoonCtrl.offset / max) * (_urls.length - 1))
        .round()
        .clamp(0, _urls.length - 1);
    if (est != _currentPage && mounted) {
      setState(() => _currentPage = est);
    }
  }

  Future<void> _loadChapter() async {
    setState(() {
      _loading = true;
      _error = null;
      _currentPage = 0;
      _failedPages.clear();
      _loadedPages.clear();
      _retryGeneration++;
    });
    if (_webtoonCtrl.hasClients) _webtoonCtrl.jumpTo(0);
    if (_pageCtrl.hasClients) _pageCtrl.jumpToPage(0);

    try {
      final pages = await ref
          .read(mangaSourceByIdProvider(widget.args.effectiveSourceId))
          .getChapterPages(_chapter.id);
      if (!mounted) return;
      final urls = pages.pageUrls(dataSaver: _dataSaver);
      setState(() {
        _pages = pages;
        _urls = urls;
        _loading = false;
        if (urls.isEmpty) {
          _error = 'Nenhuma página disponível para este capítulo.';
        }
      });

      // Salva o capítulo atual como último lido/em leitura sem falhar o leitor.
      if (urls.isNotEmpty) {
        try {
          await ref
              .read(readingLibraryControllerProvider.notifier)
              .markChapterRead(widget.args.manga, _chapter);
        } catch (_) {}
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Falha ao carregar páginas do capítulo.';
      });
    }
  }

  void _goToChapter(int newIndex) {
    if (newIndex < 0 || newIndex >= widget.args.chaptersAsc.length) return;
    setState(() => _chapterIndex = newIndex);
    _loadChapter();
  }

  void _toggleDataSaver() {
    setState(() {
      _dataSaver = !_dataSaver;
      if (_pages != null) {
        _urls = _pages!.pageUrls(dataSaver: _dataSaver);
      }
    });
    ref.read(readingSettingsProvider.notifier).setDataSaver(_dataSaver);
  }

  void _cycleMode() {
    final next = switch (_mode) {
      MangaReadingMode.webtoon => MangaReadingMode.pagedRtl,
      MangaReadingMode.pagedRtl => MangaReadingMode.pagedLtr,
      MangaReadingMode.pagedLtr => MangaReadingMode.webtoon,
    };
    setState(() => _mode = next);
    ref
        .read(readingLibraryControllerProvider.notifier)
        .setReadingMode('${widget.args.manga.sourceId}:${widget.args.manga.id}', next);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => setState(() => _showHud = !_showHud),
            child: _buildReaderBody(),
          ),

          // Barra superior
          if (_showHud)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: EdgeInsets.fromLTRB(
                  4,
                  MediaQuery.paddingOf(context).top + 4,
                  8,
                  8,
                ),
                color: const Color(0xCC070D14),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.arrow_back_ios_new_rounded,
                        color: SwNeutralColors.white,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.args.manga.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: SwNeutralColors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Cap. ${_chapter.shortLabel} • ${_chapter.languageBadge}',
                            style: const TextStyle(
                              color: SwBrandColors.primary,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: _dataSaver
                          ? 'Economia de dados: ON'
                          : 'Alta qualidade: ON',
                      icon: Icon(
                        _dataSaver
                            ? Icons.data_saver_on_rounded
                            : Icons.hd_rounded,
                        color: _dataSaver
                            ? SwBrandColors.upToDateAmber
                            : SwNeutralColors.white,
                      ),
                      onPressed: _toggleDataSaver,
                    ),
                    IconButton(
                      tooltip: _mode.label,
                      icon: Icon(
                        _mode == MangaReadingMode.webtoon
                            ? Icons.view_day_outlined
                            : Icons.menu_book_outlined,
                        color: SwNeutralColors.white,
                      ),
                      onPressed: _cycleMode,
                    ),
                  ],
                ),
              ),
            ),

          // Aviso não bloqueante quando as imagens do capítulo estão indisponíveis na fonte
          if (_urls.isNotEmpty &&
              _loadedPages.isEmpty &&
              _failedPages.length >= (_urls.length >= 3 ? 3 : _urls.length))
            Positioned(
              top: MediaQuery.paddingOf(context).top + 64,
              left: 12,
              right: 12,
              child: Material(
                color: SwSurfaceColors.cardElevated.withValues(alpha: 0.96),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: SwBrandColors.upToDateAmber.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.broken_image_outlined,
                            size: 18,
                            color: SwBrandColors.upToDateAmber,
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'As imagens deste capítulo estão indisponíveis no servidor externo.',
                              style: TextStyle(
                                color: SwNeutralColors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: _loadChapter,
                            child: const Text(
                              'Tentar novamente',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                          if (_hasNext)
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                backgroundColor: SwBrandColors.primary,
                                foregroundColor: const Color(0xFF05131E),
                              ),
                              onPressed: () => _goToChapter(_chapterIndex + 1),
                              child: Text(
                                'Ir para Cap. ${widget.args.chaptersAsc[_chapterIndex + 1].shortLabel}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // Barra inferior
          if (_showHud && _urls.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: EdgeInsets.fromLTRB(
                  12,
                  8,
                  12,
                  MediaQuery.paddingOf(context).bottom + 10,
                ),
                color: const Color(0xCC070D14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Text(
                          '${_currentPage + 1}/${_urls.length}',
                          style: const TextStyle(
                            color: SwNeutralColors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            value: _currentPage
                                .clamp(0, _urls.length - 1)
                                .toDouble(),
                            min: 0,
                            max: (_urls.length - 1).clamp(1, 9999).toDouble(),
                            activeColor: SwBrandColors.primary,
                            onChanged: _urls.length <= 1
                                ? null
                                : (val) {
                                    final target = val.round();
                                    setState(() => _currentPage = target);
                                    if (_mode == MangaReadingMode.webtoon) {
                                      if (_webtoonCtrl.hasClients) {
                                        final max = _webtoonCtrl
                                            .position.maxScrollExtent;
                                        _webtoonCtrl.jumpTo(
                                          (target / (_urls.length - 1)) * max,
                                        );
                                      }
                                    } else if (_pageCtrl.hasClients) {
                                      _pageCtrl.jumpToPage(target);
                                    }
                                  },
                          ),
                        ),
                        Text(
                          _mode == MangaReadingMode.webtoon
                              ? 'Webtoon'
                              : (_mode == MangaReadingMode.pagedRtl
                                  ? 'RTL'
                                  : 'LTR'),
                          style: const TextStyle(
                            color: SwNeutralColors.gray400,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton.icon(
                          onPressed: _hasPrev
                              ? () => _goToChapter(_chapterIndex - 1)
                              : null,
                          icon: const Icon(Icons.chevron_left),
                          label: const Text('Anterior'),
                        ),
                        TextButton.icon(
                          onPressed: _hasNext
                              ? () => _goToChapter(_chapterIndex + 1)
                              : null,
                          icon: const Icon(Icons.chevron_right),
                          label: const Text('Próximo'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildReaderBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.broken_image_outlined,
                size: 48,
                color: SwNeutralColors.gray500,
              ),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: SwNeutralColors.gray300),
              ),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: _loadChapter,
                child: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
      );
    }

    if (_mode == MangaReadingMode.webtoon) {
      return ListView.builder(
        key: ValueKey('webtoon_${_chapter.id}'),
        controller: _webtoonCtrl,
        padding: EdgeInsets.zero,
        itemCount: _urls.length + 1,
        itemBuilder: (context, index) {
          if (index == _urls.length) {
            return Container(
              padding: EdgeInsets.fromLTRB(
                20,
                32,
                20,
                MediaQuery.paddingOf(context).bottom + 148,
              ),
              color: SwSurfaceColors.background,
              child: Column(
                children: [
                  Text(
                    'Fim do capítulo ${_chapter.shortLabel}',
                    style: const TextStyle(
                      color: SwNeutralColors.gray300,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_hasNext)
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton.icon(
                        onPressed: () => _goToChapter(_chapterIndex + 1),
                        icon: const Icon(Icons.arrow_forward_rounded),
                        label: Text(
                          'PRÓXIMO CAPÍTULO (${widget.args.chaptersAsc[_chapterIndex + 1].shortLabel})',
                        ),
                      ),
                    )
                  else
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('VOLTAR AOS CAPÍTULOS'),
                    ),
                ],
              ),
            );
          }

          return _buildWebtoonPage(index);
        },
      );
    }

    return PageView.builder(
      controller: _pageCtrl,
      reverse: _mode == MangaReadingMode.pagedRtl,
      itemCount: _urls.length,
      onPageChanged: (i) => setState(() => _currentPage = i),
      itemBuilder: (context, index) => InteractiveViewer(
        minScale: 1.0,
        maxScale: 4.0,
        child: Center(
          child: Image.network(
            _urls[index],
            fit: BoxFit.contain,
            headers: {
              'User-Agent': 'SafeWatch/1.0',
              ...?_pages?.imageHeaders,
            },
            loadingBuilder: (context, child, progress) => progress == null
                ? child
                : const Center(child: CircularProgressIndicator()),
            errorBuilder: (_, __, ___) => const Center(
              child: Icon(
                Icons.broken_image_outlined,
                size: 42,
                color: SwNeutralColors.gray600,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFailedPagePlaceholder(int index) {
    return SizedBox(
      height: _kPlaceholderHeight,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.broken_image_outlined,
              size: 32,
              color: SwNeutralColors.gray600,
            ),
            const SizedBox(height: 6),
            Text(
              'Página ${index + 1} indisponível na fonte',
              style: const TextStyle(
                color: SwNeutralColors.gray500,
                fontSize: 12,
              ),
            ),
            TextButton(
              onPressed: () {
                setState(() {
                  _failedPages.remove(index);
                  _retryGeneration++;
                });
              },
              child: const Text(
                'Tentar novamente',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWebtoonPage(int index) {
    if (_failedPages.contains(index)) {
      return _buildFailedPagePlaceholder(index);
    }

    final currentChapterId = _chapter.id;
    return Image.network(
      _urls[index],
      key: ValueKey('${currentChapterId}_${index}_$_retryGeneration'),
      fit: BoxFit.fitWidth,
      headers: {
        'User-Agent': 'SafeWatch/1.0',
        ...?_pages?.imageHeaders,
      },
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (frame != null && !_loadedPages.contains(index)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                _chapter.id == currentChapterId &&
                _loadedPages.add(index)) {
              setState(() {});
            }
          });
        }
        return child;
      },
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return const SizedBox(
          height: _kPlaceholderHeight,
          child: Center(
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      },
      errorBuilder: (_, __, ___) {
        if (!_failedPages.contains(index)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                _chapter.id == currentChapterId &&
                _failedPages.add(index)) {
              setState(() {});
            }
          });
        }
        return _buildFailedPagePlaceholder(index);
      },
    );
  }
}
