import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safe_watch/core/routes/app_route.dart';
import 'package:safe_watch/core/services/secure_storage_service.dart';
import 'package:safe_watch/features/reading/controllers/reading_library_controller.dart';
import 'package:safe_watch/main.dart';
import 'package:safe_watch/features/reading/models/custom_manga_source_config.dart';
import 'package:safe_watch/features/reading/models/manga_chapter_model.dart';
import 'package:safe_watch/features/reading/models/manga_model.dart';
import 'package:safe_watch/features/reading/models/reading_item_model.dart';
import 'package:safe_watch/features/reading/repositories/html_parse_utils.dart';
import 'package:safe_watch/features/reading/repositories/madara_manga_source.dart';
import 'package:safe_watch/features/reading/repositories/manga_ptbr_helper.dart';
import 'package:safe_watch/features/reading/repositories/manga_source_interface.dart';
import 'package:safe_watch/features/reading/repositories/mangadex_manga_source.dart';
import 'package:safe_watch/features/reading/repositories/mangalivre_manga_source.dart';
import 'package:safe_watch/features/reading/repositories/reading_library_repository.dart';
import 'package:safe_watch/features/reading/repositories/weebcentral_manga_source.dart';
import 'package:safe_watch/features/reading/services/private_area_lock_service.dart';
import 'package:safe_watch/features/reading/templates/manga_detail_template.dart';
import 'package:safe_watch/features/reading/templates/manga_reader_template.dart';
import 'package:safe_watch/features/reading/templates/reading_template.dart';
import 'package:safe_watch/features/watched_list/repositories/watched_list_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestPrivateAreaLockService extends PrivateAreaLockService {
  _TestPrivateAreaLockService()
      : super(secureStorage: SecureStorageService.inMemory());

  @override
  Future<bool> canCheckBiometrics() async => false;

  @override
  Future<bool> authenticateWithBiometrics() async => false;
}

class _FakeAltMangaSource implements MangaSourceInterface {
  _FakeAltMangaSource({
    required this.sourceId,
    required this.displayName,
    required this.chapters,
    this.searchResults = const [],
  });

  @override
  final String sourceId;
  @override
  final String displayName;
  final List<MangaChapterModel> chapters;
  final List<MangaModel> searchResults;

  @override
  Future<MangaChapterPages> getChapterPages(String chapterId) async =>
      const MangaChapterPages.direct(['https://example.com/p1.webp']);

  @override
  Future<List<MangaChapterModel>> getChapters(
    String mangaId, {
    String preferredLanguage = 'both',
    bool allowErotica = false,
  }) async =>
      chapters;

  @override
  Future<MangaModel> getMangaDetails(String mangaId) async => MangaModel(
        id: mangaId,
        sourceId: sourceId,
        title: "Omniscient Reader's Viewpoint",
        description: 'Sinopse PT-BR nativa',
        descriptionLanguage: 'pt-br',
      );

  @override
  Future<List<MangaModel>> getPopular({
    List<String>? originalLanguages,
    bool allowErotica = false,
    bool adultOnly = false,
    String preferredLanguage = 'both',
    String orderField = 'followedCount',
    int limit = 18,
  }) async =>
      const [];

  @override
  Future<List<MangaModel>> searchManga(
    String query, {
    String? originalLanguageFilter,
    bool allowErotica = false,
    bool adultOnly = false,
    String preferredLanguage = 'both',
    int limit = 20,
  }) async =>
      searchResults;
}

class _FakeTranslator extends MangaSynopsisTranslator {
  @override
  Future<String?> translateToPtBr(
    String text, {
    String sourceLang = 'en',
    String? cacheKey,
  }) async =>
      'Sinopse traduzida (PT-BR)';
}

class _FakeMangaSource implements MangaSourceInterface {
  _FakeMangaSource(this._chapters, {this.detailsTitle = 'Test Manhwa'});

  final List<MangaChapterModel> _chapters;
  final String detailsTitle;

  @override
  String get displayName => 'MangaDex';

  @override
  String get sourceId => 'mangadex';

  @override
  Future<MangaChapterPages> getChapterPages(String chapterId) async {
    return const MangaChapterPages(
      baseUrl: 'https://example.org',
      hash: 'abc123',
      dataFiles: ['1.jpg'],
      dataSaverFiles: ['1s.jpg'],
    );
  }

  @override
  Future<List<MangaChapterModel>> getChapters(
    String mangaId, {
    String preferredLanguage = 'both',
    bool allowErotica = false,
  }) async {
    return _chapters;
  }

  @override
  Future<MangaModel> getMangaDetails(String mangaId) async {
    return MangaModel(
      id: mangaId,
      sourceId: 'mangadex',
      title: detailsTitle,
      description: 'Um herói sobe de nível.',
      author: 'Autor X',
      status: 'ongoing',
      originalLanguage: 'ko',
      tags: const ['Ação', 'Fantasia'],
    );
  }

  @override
  Future<List<MangaModel>> getPopular({
    List<String>? originalLanguages,
    bool allowErotica = false,
    bool adultOnly = false,
    String preferredLanguage = 'both',
    String orderField = 'followedCount',
    int limit = 18,
  }) async =>
      const [];

  @override
  Future<List<MangaModel>> searchManga(
    String query, {
    String? originalLanguageFilter,
    bool allowErotica = false,
    bool adultOnly = false,
    String preferredLanguage = 'both',
    int limit = 20,
  }) async =>
      const [];
}

void main() {
  group('MangaDex models and chapter deduplication', () {
    test('parses MangaDex JSON preferring pt-br and building cover URLs', () {
      final manga = MangaModel.fromMangaDexJson({
        'id': '32d76d19-8a05-4db0-9fc2-e0b0648fe9d0',
        'attributes': {
          'title': {'en': 'Solo Leveling', 'pt-br': 'Solo Leveling BR'},
          'description': {'en': 'Desc EN', 'pt-br': 'Desc PT'},
          'status': 'completed',
          'originalLanguage': 'ko',
          'contentRating': 'safe',
          'lastChapter': '200',
          'tags': [
            {
              'attributes': {
                'name': {'en': 'Action', 'pt-br': 'Ação'},
              },
            },
          ],
        },
        'relationships': [
          {
            'type': 'cover_art',
            'attributes': {'fileName': 'cover.jpg'},
          },
          {
            'type': 'author',
            'attributes': {'name': 'Chugong'},
          },
        ],
      });

      expect(manga.title, 'Solo Leveling BR');
      expect(manga.description, 'Desc PT');
      expect(manga.contentType, MangaContentType.manhwa);
      expect(manga.defaultReadingMode, MangaReadingMode.webtoon);
      expect(manga.author, 'Chugong');
      expect(manga.tags, ['Ação']);
      expect(
        manga.coverThumbUrl,
        'https://uploads.mangadex.org/covers/32d76d19-8a05-4db0-9fc2-e0b0648fe9d0/cover.jpg.256.jpg',
      );
      expect(
        manga.coverLargeUrl,
        'https://uploads.mangadex.org/covers/32d76d19-8a05-4db0-9fc2-e0b0648fe9d0/cover.jpg.512.jpg',
      );
    });

    test('filters external paid chapters and deduplicates preferring pt-br', () {
      final external = MangaChapterModel.fromMangaDexJson({
        'id': 'ext1',
        'attributes': {
          'chapter': '1',
          'translatedLanguage': 'pt-br',
          'pages': 0,
          'externalUrl': 'https://br.comikey.com/read/x',
        },
      }, mangaId: 'm1');
      final enCh1 = MangaChapterModel.fromMangaDexJson({
        'id': 'en1',
        'attributes': {
          'chapter': '01',
          'translatedLanguage': 'en',
          'pages': 25,
        },
      }, mangaId: 'm1');
      final ptCh1 = MangaChapterModel.fromMangaDexJson({
        'id': 'pt1',
        'attributes': {
          'chapter': '1',
          'translatedLanguage': 'pt-br',
          'pages': 24,
        },
      }, mangaId: 'm1');

      expect(external.isReadableInApp, isFalse);
      expect(enCh1.isReadableInApp, isTrue);

      final dedup = deduplicateChaptersPreferringPtBr([enCh1, ptCh1]);
      expect(dedup.length, 1);
      expect(dedup.first.id, 'pt1');
      expect(dedup.first.language, 'pt-br');
    });

    test('builds full and data-saver page URLs from MangaDex at-home JSON', () {
      final pages = MangaChapterPages.fromMangaDexAtHomeJson({
        'baseUrl': 'https://cmd.mangadex.network',
        'chapter': {
          'hash': 'h123',
          'data': ['1.png', '2.png'],
          'dataSaver': ['1.jpg', '2.jpg'],
        },
      });
      expect(pages.pageUrls(dataSaver: false), [
        'https://cmd.mangadex.network/data/h123/1.png',
        'https://cmd.mangadex.network/data/h123/2.png',
      ]);
      expect(pages.pageUrls(dataSaver: true), [
        'https://cmd.mangadex.network/data-saver/h123/1.jpg',
        'https://cmd.mangadex.network/data-saver/h123/2.jpg',
      ]);
    });

    test('prefers English/Portuguese altTitles over ko-ro and translates tags', () {
      final manga = MangaModel.fromMangaDexJson({
        'id': 'orv-id',
        'attributes': {
          'title': {'ko-ro': 'Jeonjijeok Dokja Sijeom'},
          'altTitles': [
            {'en': 'ORV'},
            {'en': "Omniscient Reader's Viewpoint"},
            {'ko': '전지적 독자 시점'},
          ],
          'description': {'en': 'Dokja was an average office worker.'},
          'status': 'ongoing',
          'originalLanguage': 'ko',
          'contentRating': 'safe',
          'tags': [
            {
              'attributes': {
                'name': {'en': 'Award Winning'},
              },
            },
            {
              'attributes': {
                'name': {'en': 'Reincarnation'},
              },
            },
            {
              'attributes': {
                'name': {'en': 'Long Strip'},
              },
            },
          ],
        },
      });

      expect(manga.title, "Omniscient Reader's Viewpoint");
      expect(manga.descriptionLanguage, 'en');
      expect(manga.tags, ['Premiado', 'Reencarnação', 'Webtoon']);
    });

    test('supports direct page URLs and pages == -1 HTML chapters', () {
      const ch = MangaChapterModel(
        id: 'slug-321',
        mangaId: 'orv',
        chapter: '321',
        language: 'pt-br',
        pages: -1,
      );
      expect(ch.isReadableInApp, isTrue);

      const pages = MangaChapterPages.direct([
        'https://cdn.example.com/01.webp',
        'https://cdn.example.com/02.webp',
      ]);
      expect(pages.pageUrls(dataSaver: true), [
        'https://cdn.example.com/01.webp',
        'https://cdn.example.com/02.webp',
      ]);
    });
  });

  group('HTML manga sources (MangaLivre PT-BR & WeebCentral EN)', () {
    test('MangaLivre parses search, details, chapters and page images', () {
      const searchHtml = '''
      <div class="manga-card">
        <a href="https://mangalivre.blog/manga/omniscient-readers-viewpoint/">
          <img src="https://img.example.com/cover.jpg" class="manga-cover-img" alt="ORV">
          <span class="chapter-number">Cap. 321</span>
          <h3 class="manga-card-title">Omniscient Reader&#8217;s Viewpoint</h3>
        </a>
      </div>
      ''';
      final search = MangaLivreMangaSource.parseSearchHtml(searchHtml);
      expect(search.length, 1);
      expect(search.first.id, 'omniscient-readers-viewpoint');
      expect(search.first.title, 'Omniscient Reader’s Viewpoint');
      expect(search.first.lastChapter, '321');
      expect(search.first.sourceDisplayName, 'MangaLivre');

      const detailsHtml = '''
      <img src="https://img.example.com/cover.jpg" class="manga-cover-image">
      <h1 class="manga-title">Omniscient Reader’s Viewpoint</h1>
      <div class="synopsis-content"><p>Um leitor comum em um novo mundo.</p></div>
      <div class="manga-tags"><a href="#">Action</a><a href="#">Fantasy</a></div>
      ''';
      final details = MangaLivreMangaSource.parseDetailsHtml(
        detailsHtml,
        mangaId: 'omniscient-readers-viewpoint',
      );
      expect(details.descriptionLanguage, 'pt-br');
      expect(details.description, 'Um leitor comum em um novo mundo.');
      expect(details.tags, ['Ação', 'Fantasia']);

      const chHtml = '''
      <a href="https://mangalivre.blog/capitulo/orv-capitulo-321/">321</a>
      <a href="https://mangalivre.blog/capitulo/orv-capitulo-10-5/">10.5</a>
      <a href="https://mangalivre.blog/capitulo/orv-capitulo-0/">0</a>
      <a href="https://mangalivre.blog/capitulo/orv-capitulo-0/">dup</a>
      ''';
      final chapters = MangaLivreMangaSource.parseChaptersHtml(
        chHtml,
        mangaId: 'orv',
      );
      expect(chapters.map((c) => c.chapter).toList(), ['0', '10.5', '321']);
      expect(chapters.first.language, 'pt-br');

      const imgHtml = '''
      <div class="chapter-images">
        <img src="https://mangalivre.blog/wp-content/uploads/1.webp" class="chapter-image">
        <img src="https://mangalivre.blog/wp-content/uploads/2.webp" class="chapter-image">
        <img src="https://flagcdn.com/48x36/br.png" class="flag">
      </div>
      ''';
      expect(MangaLivreMangaSource.parseChapterImagesHtml(imgHtml), [
        'https://mangalivre.blog/wp-content/uploads/1.webp',
        'https://mangalivre.blog/wp-content/uploads/2.webp',
      ]);
    });

    test('WeebCentral parses search, chapters and page images', () {
      const searchHtml = '''
      <article class="bg-base-300 flex gap-4 p-4">
        <a href="https://weebcentral.com/series/01J76XYDMWWJX3T4BFWR84FQQK/Omniscient-Readers-Viewpoint">
          <img src="https://temp.compsci88.com/cover/fallback/01J76XYDMWWJX3T4BFWR84FQQK.jpg" alt="Omniscient Reader cover">
          <div class="text-ellipsis truncate text-white">Omniscient Reader</div>
          <span class="tooltip" data-tip="Manhwa"></span>
        </a>
      </article>
      ''';
      final search = WeebCentralMangaSource.parseSearchHtml(searchHtml);
      expect(search.length, 1);
      expect(search.first.id, '01J76XYDMWWJX3T4BFWR84FQQK');
      expect(search.first.title, 'Omniscient Reader');
      expect(search.first.originalLanguage, 'ko');
      expect(search.first.sourceDisplayName, 'WeebCentral');

      const chHtml = '''
      <a href="/chapters/01MAGDCHVN9SGP1VB9R1C1DZDT">
        <span class="grow"><span class="">Chapter 321</span></span>
        <time datetime="2026-12-23T02:58:47.285292Z"></time>
      </a>
      <a href="/chapters/01FIRSTCH0000000000000000">
        <span class="grow"><span class="">Prologue</span></span>
      </a>
      ''';
      final chapters = WeebCentralMangaSource.parseChaptersHtml(
        chHtml,
        mangaId: '01J76XYDMWWJX3T4BFWR84FQQK',
      );
      expect(chapters.map((c) => c.chapter).toList(), ['0', '321']);
      expect(chapters.last.language, 'en');

      const imgHtml = '''
      <section id="chapter-images">
        <img src="/static/images/logo.svg">
        <img src="https://scans.lastation.us/manga/ORV/0321-001.png">
        <img src="https://scans.lastation.us/manga/ORV/0321-002.png">
      </section>
      ''';
      expect(WeebCentralMangaSource.parseChapterImagesHtml(imgHtml), [
        'https://scans.lastation.us/manga/ORV/0321-001.png',
        'https://scans.lastation.us/manga/ORV/0321-002.png',
      ]);
    });

    test('buildProgressiveSearchQueries strips apostrophes and punctuation', () {
      final queries =
          buildProgressiveSearchQueries("Omniscient Reader's Viewpoint");
      expect(queries.first, "Omniscient Reader's Viewpoint");
      expect(queries, contains('Omniscient Reader'));
      expect(queries, contains('Omniscient Reader Viewpoint'));
    });
  });

  group('Deduplication and PT-BR separation', () {
    test('areSameMangaTitle merges equivalents without merging sequels', () {
      expect(
        areSameMangaTitle('Omniscient Reader', "Omniscient Reader's Viewpoint"),
        isTrue,
      );
      expect(
        areSameMangaTitle('Solo Leveling', 'Solo Leveling: Ragnarok'),
        isFalse,
      );
      expect(
        areSameMangaTitle('Tower of God', 'Tower of God Season 2'),
        isFalse,
      );
    });

    test('deduplicateReadingItems merges progress and flags PT-BR', () {
      final deduped = deduplicateReadingItems([
        const ReadingItemModel(
          id: 'weebcentral:orv',
          mangaId: 'orv',
          sourceId: 'weebcentral',
          title: 'Omniscient Reader',
          hasPtBr: false,
          readChapterKeys: {'1', '2'},
          lastReadChapter: '2',
          latestKnownChapter: '321',
        ),
        const ReadingItemModel(
          id: 'mangadex:orv-uuid',
          mangaId: 'orv-uuid',
          sourceId: 'mangadex',
          title: "Omniscient Reader's Viewpoint",
          hasPtBr: true,
          isFavorite: true,
          readChapterKeys: {'3'},
          lastReadChapter: '3',
          latestKnownChapter: '280',
        ),
      ]);

      expect(deduped.length, 1);
      expect(deduped.first.title, "Omniscient Reader's Viewpoint");
      expect(deduped.first.readChapterKeys, {'1', '2', '3'});
      expect(deduped.first.latestKnownChapter, '321');
      expect(deduped.first.isFavorite, isTrue);
      expect(deduped.first.isPtBrAvailable, isTrue);
    });

    test('MangaModel.fromMangaDexJson reads availableTranslatedLanguages for hasPtBr', () {
      final withPt = MangaModel.fromMangaDexJson({
        'id': 'pt1',
        'attributes': {
          'title': {'en': 'Has PT'},
          'availableTranslatedLanguages': ['en', 'pt-br'],
        },
      });
      final withoutPt = MangaModel.fromMangaDexJson({
        'id': 'en1',
        'attributes': {
          'title': {'en': 'Only EN'},
          'availableTranslatedLanguages': ['en', 'ja'],
        },
      });
      expect(withPt.hasPtBr, isTrue);
      expect(withoutPt.hasPtBr, isFalse);
    });

    testWidgets('ReadingTemplate separates PT-BR and other languages sections',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = ReadingLibraryRepository(prefs: prefs);
      await repo.saveItems([
        const ReadingItemModel(
          id: 'mangalivre:orv',
          mangaId: 'orv',
          sourceId: 'mangalivre',
          title: "Omniscient Reader's Viewpoint",
          hasPtBr: true,
          latestKnownChapter: '321',
        ),
        const ReadingItemModel(
          id: 'weebcentral:doom',
          mangaId: 'doom',
          sourceId: 'weebcentral',
          title: 'Doom Breaker',
          hasPtBr: false,
          latestKnownChapter: '101',
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            readingLibraryRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(home: ReadingTemplate()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('EM PORTUGUÊS (PT-BR) (1)'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('OUTROS IDIOMAS (1)'),
        250,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('OUTROS IDIOMAS (1)'), findsOneWidget);
    });

    test('swFilterOutAddedManga hides saved manga including cross-source matches',
        () {
      const library = [
        ReadingItemModel(
          id: 'mangadex:orv-uuid',
          mangaId: 'orv-uuid',
          sourceId: 'mangadex',
          title: "Omniscient Reader's Viewpoint",
        ),
        ReadingItemModel(
          id: 'weebcentral:doom-1',
          mangaId: 'doom-1',
          sourceId: 'weebcentral',
          title: 'Doom Breaker',
        ),
      ];
      const candidates = [
        MangaModel(
          id: 'orv-wc',
          sourceId: 'weebcentral',
          title: 'Omniscient Reader',
        ),
        MangaModel(
          id: 'doom-1',
          sourceId: 'weebcentral',
          title: 'Doom Breaker',
        ),
        MangaModel(
          id: 'new-1',
          sourceId: 'mangadex',
          title: 'Nano Machine',
        ),
      ];

      final filtered = swFilterOutAddedManga(candidates, library);
      expect(filtered.map((m) => m.title).toList(), ['Nano Machine']);
    });

    test('isAdult detects erotica/pornographic and persists through JSON and merge', () {
      const safe = MangaModel(id: '1', sourceId: 'mangadex', title: 'Safe');
      const erotica = MangaModel(
        id: '2',
        sourceId: 'mangadex',
        title: 'Mature',
        contentRating: 'erotica',
      );
      const porno = MangaModel(
        id: '3',
        sourceId: 'mangadex',
        title: 'Adult',
        contentRating: 'pornographic',
      );
      expect(safe.isAdult, isFalse);
      expect(erotica.isAdult, isTrue);
      expect(porno.isAdult, isTrue);

      final item = ReadingItemModel.fromManga(porno);
      final roundTrip = ReadingItemModel.fromJson(item.toJson());
      expect(roundTrip.isAdult, isTrue);
      expect(roundTrip.toManga().isAdult, isTrue);

      final merged = mergeReadingItems(
        ReadingItemModel.fromManga(safe),
        ReadingItemModel.fromManga(erotica).copyWith(title: 'Safe'),
      );
      expect(merged.isAdult, isTrue);
    });

    testWidgets('ReadingTemplate +18 tab gates content and separates adult library',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = ReadingLibraryRepository(prefs: prefs);
      await repo.saveItems([
        const ReadingItemModel(
          id: 'mangadex:normal',
          mangaId: 'normal',
          sourceId: 'mangadex',
          title: 'Normal Manhwa',
          hasPtBr: true,
          isAdult: false,
        ),
        const ReadingItemModel(
          id: 'mangadex:adult',
          mangaId: 'adult',
          sourceId: 'mangadex',
          title: 'Adult Manhwa',
          hasPtBr: true,
          isAdult: true,
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            privateAreaLockServiceProvider
                .overrideWithValue(_TestPrivateAreaLockService()),
            readingLibraryRepositoryProvider.overrideWithValue(repo),
            mangaSourceProvider.overrideWithValue(_FakeMangaSource(const [])),
          ],
          child: const MaterialApp(home: ReadingTemplate()),
        ),
      );
      await tester.pumpAndSettle();

      // Biblioteca normal mostra apenas a obra normal e não exibe "+18".
      expect(find.text('Normal Manhwa'), findsAtLeastNWidgets(1));
      expect(find.text('Adult Manhwa'), findsNothing);
      expect(find.text('+18'), findsNothing);

      // Abre a Área Privada pelo ícone discreto de cadeado no canto superior.
      await tester.tap(find.byTooltip('Área privada'));
      await tester.pumpAndSettle();
      expect(find.text('Criar PIN da Área Privada'), findsOneWidget);
      expect(find.text('Definir PIN e Desbloquear'), findsOneWidget);

      // Cria PIN e verifica que a obra madura aparece separada.
      await tester.enterText(
        find.widgetWithText(TextField, 'Novo PIN (4 a 6 dígitos)'),
        '1234',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Confirmar PIN'),
        '1234',
      );
      await tester.tap(find.text('Definir PIN e Desbloquear'));
      await tester.pumpAndSettle();
      expect(find.text('Biblioteca (1)'), findsOneWidget);
      expect(find.text('Adult Manhwa'), findsAtLeastNWidgets(1));
      expect(find.text('Normal Manhwa'), findsNothing);
    });
  });

  group('Custom WordPress / Madara source connector', () {
    test('normalizes URLs and parses search, details, chapters, and UTF-8 images',
        () {
      expect(
        normalizeCustomSourceUrl('example-madara.test///'),
        'https://example-madara.test',
      );
      const config = CustomMangaSourceConfig(
        id: 'test1',
        name: 'Fonte PT-BR',
        baseUrl: 'https://example-madara.test/',
        isPtBr: true,
        isPrivate: true,
      );

      const searchHtml = '''
      <body>
        <div class="page-item-detail manga">
          <div class="item-thumb">
            <a href="https://example-madara.test/manhwa/obra-exemplo/" title="Obra Exemplo PT">
              <img data-src="https://example-madara.test/uploads/capa.webp" src="https://example-madara.test/themes/madara/images/dflazy.jpg" alt="Obra Exemplo">
            </a>
          </div>
        </div>
      </body>
      ''';
      final search = MadaraMangaSource.parseSearchHtml(
        searchHtml,
        config: config,
      );
      expect(search.length, 1);
      expect(search.first.id, 'manhwa/obra-exemplo');
      expect(search.first.title, 'Obra Exemplo PT');
      expect(
        search.first.coverThumbUrl,
        'https://example-madara.test/uploads/capa.webp',
      );
      expect(search.first.isAdult, isTrue);
      expect(search.first.hasPtBr, isTrue);
      expect(search.first.sourceDisplayName, 'Fonte externa');

      const detailsHtml = '''
      <div class="post-title"><h1>Obra Exemplo PT</h1></div>
      <div class="summary_image"><img data-src="https://example-madara.test/uploads/full.webp"></div>
      <div class="summary__content"><p>Sinopse em português.</p></div>
      <div class="genres-content"><a href="#">Action</a><a href="#">Fantasy</a></div>
      ''';
      final details = MadaraMangaSource.parseDetailsHtml(
        detailsHtml,
        mangaId: 'manhwa/obra-exemplo',
        config: config,
      );
      expect(details.description, 'Sinopse em português.');
      expect(details.descriptionLanguage, 'pt-br');
      expect(details.tags, ['Ação', 'Fantasia']);

      const chHtml = '''
      <li class="wp-manga-chapter">
        <a href="https://example-madara.test/manhwa/obra-exemplo/capitulo-2/">Capítulo 2</a>
      </li>
      <li class="wp-manga-chapter">
        <a href="https://example-madara.test/manhwa/obra-exemplo/capitulo-1/">Capítulo 1</a>
      </li>
      ''';
      final chapters = MadaraMangaSource.parseChaptersHtml(
        chHtml,
        mangaId: 'manhwa/obra-exemplo',
        config: config,
      );
      expect(chapters.map((c) => c.chapter).toList(), ['1', '2']);
      expect(chapters.first.id, 'manhwa/obra-exemplo/capitulo-1');
      expect(chapters.first.language, 'pt-br');

      const readerHtml = '''
      <body>
        <div class="reading-content">
          <img id="image-0" data-src=" https://example-madara.test/wp-content/uploads/Capítulo-01-Português_1.webp" class="wp-manga-chapter-img">
          <img id="image-1" data-src="https://example-madara.test/wp-content/uploads/02.webp" class="wp-manga-chapter-img">
        </div>
      </body>
      ''';
      final imgs = MadaraMangaSource.parseChapterImagesHtml(
        readerHtml,
        baseUrl: config.normalizedBaseUrl,
      );
      expect(imgs.length, 2);
      expect(imgs.first, contains('Cap%C3%ADtulo-01-Portugu%C3%AAs_1.webp'));
      expect(imgs.last, 'https://example-madara.test/wp-content/uploads/02.webp');
    });

    test('swPickBestMangaMatch rejects unrelated titles and matches altTitles',
        () {
      const unrelated = MangaModel(
        id: 'other',
        sourceId: 'mangalivre',
        title: 'Uma Coelha Gigante Tá Gostando de Mim',
      );
      const exact = MangaModel(
        id: 'manhwa/sleep',
        sourceId: 'custom:1',
        title: 'Tenho que Dormir com uma Desconhecida?',
        altTitles: ['I Have To Sleep With A Stranger'],
      );

      // Rejeita obra sem relação (impede bug do título alternativo errado).
      expect(
        swPickBestMangaMatch(
          const [unrelated],
          'Tenho que Dormir com uma Desconhecida?',
        ),
        isNull,
      );
      // Encontra correspondência exata.
      expect(
        swPickBestMangaMatch(
          const [unrelated, exact],
          'Tenho que Dormir com uma Desconhecida?',
        )?.id,
        'manhwa/sleep',
      );
      // Reconhece pelo altTitle em inglês.
      expect(
        swPickBestMangaMatch(
          const [unrelated, exact],
          'I Have to Sleep With a Stranger?',
        )?.id,
        'manhwa/sleep',
      );
    });

    test('Madara extracts English altTitle from cover alt and merges with MangaDex',
        () {
      const config = CustomMangaSourceConfig(
        id: 'test1',
        name: 'Fonte PT-BR',
        baseUrl: 'https://example-madara.test',
        isPtBr: true,
        isPrivate: true,
      );
      const searchHtml = '''
      <body>
        <div class="page-item-detail manga">
          <div class="item-thumb">
            <a href="https://example-madara.test/manhwa/obra-pt/" title="Tenho que Dormir com uma Desconhecida?">
              <img data-src="https://example-madara.test/capa.webp" alt="I Have To Sleep With A Stranger portugues">
            </a>
          </div>
        </div>
      </body>
      ''';
      final parsed = MadaraMangaSource.parseSearchHtml(
        searchHtml,
        config: config,
      );
      expect(parsed.first.altTitles, contains('I Have To Sleep With A Stranger'));

      final deduped = deduplicateReadingItems([
        const ReadingItemModel(
          id: 'mangadex:uuid-sleep',
          mangaId: 'uuid-sleep',
          sourceId: 'mangadex',
          title: 'I Have to Sleep With a Stranger?',
          hasPtBr: false,
          isAdult: true,
        ),
        ReadingItemModel.fromManga(parsed.first),
      ]);
      expect(deduped.length, 1);
      expect(deduped.first.isPtBrAvailable, isTrue);
      expect(deduped.first.isAdult, isTrue);
      expect(
        deduped.first.allTitles.any(
          (t) => t.toLowerCase().contains('dormir com uma desconhecida'),
        ),
        isTrue,
      );
    });

    test(
        'parseChaptersHtml preserves full URL for cross-host mirrors and rewrites image origins',
        () {
      const config = CustomMangaSourceConfig(
        id: 'test1',
        name: 'Fonte PT-BR',
        baseUrl: 'https://example-madara.test',
        isPtBr: true,
        isPrivate: true,
      );
      const chHtml = '''
      <li class="wp-manga-chapter">
        <a href="https://example-madara.test/manhwa/obra/capitulo-1/">Capítulo 1</a>
      </li>
      <li class="wp-manga-chapter">
        <a href="https://mirror-madara.test/manhwa/obra-alt/capitulo-2/">Capítulo 2</a>
      </li>
      ''';
      final chapters = MadaraMangaSource.parseChaptersHtml(
        chHtml,
        mangaId: 'manhwa/obra',
        config: config,
      );
      expect(chapters.length, 2);
      expect(chapters.first.id, 'manhwa/obra/capitulo-1');
      expect(
        chapters.last.id,
        'https://mirror-madara.test/manhwa/obra-alt/capitulo-2',
      );

      final rewritten = MadaraMangaSource.rewriteImageOrigin(
        const [
          'https://mirror-madara.test/wp-content/uploads/Cap%C3%ADtulo-01_1.webp',
          'https://other-cdn.test/uploads/02.webp',
        ],
        'https://mirror-madara.test',
        'https://img.example-madara.test',
      );
      expect(
        rewritten.first,
        'https://img.example-madara.test/wp-content/uploads/Cap%C3%ADtulo-01_1.webp',
      );
      expect(rewritten.last, 'https://other-cdn.test/uploads/02.webp');
    });

    testWidgets(
        'GoRouter flow opens PrivateReadingTemplate, adds source, opens detail, and pops cleanly',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = ReadingLibraryRepository(prefs: prefs);
      await repo.saveItems([
        const ReadingItemModel(
          id: 'mangadex:priv1',
          mangaId: 'priv1',
          sourceId: 'mangadex',
          title: 'Private Test Work',
          hasPtBr: false,
          isAdult: true,
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            privateAreaLockServiceProvider
                .overrideWithValue(_TestPrivateAreaLockService()),
            readingLibraryRepositoryProvider.overrideWithValue(repo),
            mangaSourceProvider.overrideWithValue(_FakeMangaSource(const [])),
            mangaSynopsisTranslatorProvider.overrideWithValue(_FakeTranslator()),
          ],
          child: const SafeWatchApp(initialLocation: SwRoutes.reading),
        ),
      );
      await tester.pumpAndSettle();

      // Abre Área Privada via GoRouter e cria PIN
      await tester.tap(find.byTooltip('Área privada'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Novo PIN (4 a 6 dígitos)'),
        '4321',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Confirmar PIN'),
        '4321',
      );
      await tester.tap(find.text('Definir PIN e Desbloquear'));
      await tester.pumpAndSettle();
      expect(find.text('Biblioteca (1)'), findsOneWidget);

      // Troca para Descobrir e adiciona fonte fictícia
      await tester.tap(find.text('Descobrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fonte'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Nome da fonte'),
        'Fonte Teste',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'URL do site (WordPress / Madara)'),
        'https://example-madara.test',
      );
      await tester.tap(find.text('SALVAR'));
      await tester.pumpAndSettle();
      expect(find.text('Fonte Teste'), findsOneWidget);

      // Volta para Biblioteca, abre detalhes e retorna sem erros de navegação
      await tester.tap(find.text('Biblioteca (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Private Test Work').first);
      await tester.pumpAndSettle();
      expect(find.text('Detalhes da Obra'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Área Privada'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('MINHA BIBLIOTECA'), findsOneWidget);
    });
  });

  group('ReadingItemModel and backup JSON integration', () {
    test('round-trips JSON and normalizes chapter keys', () {
      expect(normalizeChapterKey('01'), '1');
      expect(normalizeChapterKey('10.5'), '10.5');

      const item = ReadingItemModel(
        id: 'mangadex:m1',
        mangaId: 'm1',
        title: 'Solo Test',
        originalLanguage: 'ko',
        libraryStatus: MangaLibraryStatus.reading,
        isFavorite: true,
        readChapterKeys: {'1', '2'},
        readChapterIds: {'c1', 'c2'},
        lastReadChapter: '2',
        lastReadChapterId: 'c2',
        latestKnownChapter: '5',
        hasNewChapters: true,
      );

      final decoded = ReadingItemModel.fromJson(item.toJson());
      expect(decoded.id, 'mangadex:m1');
      expect(decoded.isFavorite, isTrue);
      expect(decoded.isChapterRead('other-id', '02'), isTrue);
      expect(decoded.hasNewChapters, isTrue);
      expect(decoded.badgeChapterLabel, '2');
    });

    test('WatchedListRepository exports and imports readingLibrary cleanly',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final readingRepo = ReadingLibraryRepository(prefs: prefs);
      final watchedRepo = WatchedListRepository(prefs: prefs);

      await readingRepo.saveItems([
        const ReadingItemModel(
          id: 'mangadex:m99',
          mangaId: 'm99',
          title: 'Tower Test',
          lastReadChapter: '10',
          readChapterKeys: {'10'},
        ),
      ]);

      final exported = await watchedRepo.exportBackupJson();
      final parsed = jsonDecode(exported) as Map<String, dynamic>;
      expect(parsed['version'], 3);
      expect((parsed['readingLibrary'] as List).length, 1);

      await watchedRepo.clearAllLocalData();
      expect(prefs.getString(kPrefsReadingLibraryKey), isNull);

      await watchedRepo.importBackupJson(exported);
      readingRepo.invalidateCache();
      final restored = await readingRepo.loadItems();
      expect(restored.length, 1);
      expect(restored.first.title, 'Tower Test');
    });
  });

  testWidgets('MangaDetailTemplate renders header and 5-column chapter grid',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    const manga = MangaModel(
      id: 'm1',
      sourceId: 'mangadex',
      title: 'Test Manhwa',
      description: 'Sinopse do manhwa de teste.',
      author: 'Autor X',
      status: 'ongoing',
      originalLanguage: 'ko',
      tags: ['Ação', 'Fantasia'],
    );
    final chapters = [
      for (var i = 1; i <= 6; i++)
        MangaChapterModel(
          id: 'c$i',
          mangaId: 'm1',
          chapter: '$i',
          language: 'pt-br',
          pages: 20,
        ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mangaSourceProvider.overrideWithValue(_FakeMangaSource(chapters)),
          mangaSynopsisTranslatorProvider.overrideWithValue(_FakeTranslator()),
        ],
        child: const MaterialApp(
          home: MangaDetailTemplate(manga: manga),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Test Manhwa'), findsAtLeastNWidgets(1));
    expect(find.text('Autor X'), findsOneWidget);
    expect(find.text('Favoritar'), findsOneWidget);
    expect(find.text('Ler 01'), findsOneWidget);
    expect(find.text('Capítulos (6)'), findsOneWidget);
    expect(find.text('06'), findsOneWidget);
    expect(find.text('01'), findsOneWidget);
  });

  testWidgets(
      'MangaDetailTemplate auto-falls back to MangaLivre when MangaDex has DMCA gap',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    const manga = MangaModel(
      id: 'm1',
      sourceId: 'mangadex',
      title: "Omniscient Reader's Viewpoint",
      description: 'Dokja read a web novel.',
      descriptionLanguage: 'en',
      originalLanguage: 'ko',
    );
    final dexChapters = [
      for (final n in [1, 2, 3, 280])
        MangaChapterModel(
          id: 'd$n',
          mangaId: 'm1',
          chapter: '$n',
          language: 'pt-br',
          pages: 20,
        ),
    ];
    final mlChapters = [
      for (var i = 1; i <= 20; i++)
        MangaChapterModel(
          id: 'ml$i',
          mangaId: 'orv-slug',
          chapter: '$i',
          language: 'pt-br',
          pages: -1,
        ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mangaSourceProvider.overrideWithValue(
            _FakeMangaSource(
              dexChapters,
              detailsTitle: "Omniscient Reader's Viewpoint",
            ),
          ),
          mangaLivreSourceProvider.overrideWithValue(
            _FakeAltMangaSource(
              sourceId: 'mangalivre',
              displayName: 'MangaLivre (PT-BR)',
              searchResults: const [
                MangaModel(
                  id: 'orv-slug',
                  sourceId: 'mangalivre',
                  title: 'Omniscient Reader’s Viewpoint',
                  originalLanguage: 'ko',
                ),
              ],
              chapters: mlChapters,
            ),
          ),
          mangaSynopsisTranslatorProvider.overrideWithValue(_FakeTranslator()),
        ],
        child: const MaterialApp(
          home: MangaDetailTemplate(manga: manga),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Capítulos (20)'), findsOneWidget);
    expect(
      find.text('Capítulos completos carregados via MangaLivre (PT-BR)'),
      findsOneWidget,
    );
    expect(find.text('Título alternativo'), findsNothing);
    expect(find.text('BUSCAR TÍTULO ALTERNATIVO'), findsNothing);
  });

  testWidgets(
      'MangaReaderTemplate keeps end-of-chapter next button reachable when images fail',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    const manga = MangaModel(
      id: 'm-broken',
      sourceId: 'mangalivre',
      title: 'Broken Chapter Test',
      originalLanguage: 'ko',
    );
    const chapters = [
      MangaChapterModel(
        id: 'ch-22',
        mangaId: 'm-broken',
        chapter: '22',
        language: 'pt-br',
        pages: -1,
      ),
      MangaChapterModel(
        id: 'ch-23',
        mangaId: 'm-broken',
        chapter: '23',
        language: 'pt-br',
        pages: -1,
      ),
    ];

    final failingSource = _FakeBrokenPagesSource();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mangaLivreSourceProvider.overrideWithValue(failingSource),
        ],
        child: const MaterialApp(
          home: MangaReaderTemplate(
            args: MangaReaderArgs(
              manga: manga,
              chaptersAsc: chapters,
              initialIndex: 0,
              chapterSourceId: 'mangalivre',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'As imagens deste capítulo estão indisponíveis no servidor externo.',
      ),
      findsOneWidget,
    );

    // Rola até o fim do capítulo sem travar nem voltar ao topo.
    await tester.scrollUntilVisible(
      find.text('Fim do capítulo 22'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Fim do capítulo 22'), findsOneWidget);
    expect(find.text('PRÓXIMO CAPÍTULO (23)'), findsOneWidget);

    await tester.ensureVisible(find.text('PRÓXIMO CAPÍTULO (23)'));
    await tester.tap(find.text('PRÓXIMO CAPÍTULO (23)'));
    await tester.pumpAndSettle();
    expect(find.text('Cap. 23 • PT-BR'), findsOneWidget);
  });
}

class _FakeBrokenPagesSource implements MangaSourceInterface {
  @override
  String get sourceId => 'mangalivre';

  @override
  String get displayName => 'MangaLivre (PT-BR)';

  @override
  Future<MangaChapterPages> getChapterPages(String chapterId) async =>
      const MangaChapterPages.direct([
        'https://invalid.example.test/1.webp',
        'https://invalid.example.test/2.webp',
        'https://invalid.example.test/3.webp',
        'https://invalid.example.test/4.webp',
        'https://invalid.example.test/5.webp',
      ]);

  @override
  Future<List<MangaChapterModel>> getChapters(
    String mangaId, {
    String preferredLanguage = 'both',
    bool allowErotica = false,
  }) async =>
      const [];

  @override
  Future<MangaModel> getMangaDetails(String mangaId) async => MangaModel(
        id: mangaId,
        sourceId: sourceId,
        title: 'Broken Chapter Test',
      );

  @override
  Future<List<MangaModel>> getPopular({
    List<String>? originalLanguages,
    bool allowErotica = false,
    bool adultOnly = false,
    String preferredLanguage = 'both',
    String orderField = 'followedCount',
    int limit = 18,
  }) async =>
      const [];

  @override
  Future<List<MangaModel>> searchManga(
    String query, {
    String? originalLanguageFilter,
    bool allowErotica = false,
    bool adultOnly = false,
    String preferredLanguage = 'both',
    int limit = 20,
  }) async =>
      const [];
}
