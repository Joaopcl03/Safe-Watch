import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:safe_watch/core/api/auth/trakt_auth_service.dart';
import 'package:safe_watch/core/api/clients/trakt_client.dart';
import 'package:safe_watch/core/services/backup_merger.dart';
import 'package:safe_watch/core/services/google_drive_sync_service.dart';
import 'package:safe_watch/core/services/secure_storage_service.dart';
import 'package:safe_watch/core/utils/url_security.dart';
import 'package:safe_watch/features/profile/controllers/google_drive_sync_controller.dart';
import 'package:safe_watch/features/profile/models/user_profile_model.dart';
import 'package:safe_watch/features/reading/models/reading_item_model.dart';
import 'package:safe_watch/features/reading/repositories/reading_library_repository.dart';
import 'package:safe_watch/features/reading/services/private_area_lock_service.dart';
import 'package:safe_watch/features/search/models/media_model.dart';
import 'package:safe_watch/features/watched_list/controllers/watched_list_controller.dart';
import 'package:safe_watch/features/watched_list/models/watched_item_model.dart';
import 'package:safe_watch/features/watched_list/repositories/watched_list_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTraktClient extends TraktClient {
  String? lastCode;
  String? lastVerifier;
  String? lastAccessToken;

  @override
  void updateAccessToken(String token) {
    lastAccessToken = token;
  }

  @override
  Future<Map<String, dynamic>> exchangeCodeForToken(
    String code, {
    String? codeVerifier,
  }) async {
    lastCode = code;
    lastVerifier = codeVerifier;
    return {
      'access_token': 'acc-123',
      'refresh_token': 'ref-456',
      'created_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'expires_in': 7776000,
    };
  }
}

class _FakeDriveService extends GoogleDriveSyncService {
  _FakeDriveService({
    this.token,
    this.uploadShouldFail = false,
  });

  final String? token;
  final bool uploadShouldFail;
  int uploadCalls = 0;
  int signOutCalls = 0;

  @override
  Future<GoogleSignInAccount?> signInSilently() async => null;

  @override
  Future<String?> getAccessToken() async => token;

  @override
  Future<DriveBackupMetadata?> findBackupFile(String accessToken) async => null;

  @override
  Future<String> downloadBackup(String accessToken, String fileId) async => '{}';

  @override
  Future<DriveBackupMetadata> uploadBackup(
    String accessToken,
    String jsonContent, {
    String? existingFileId,
  }) async {
    uploadCalls++;
    if (uploadShouldFail) {
      throw Exception('network_error');
    }
    return DriveBackupMetadata(
      fileId: existingFileId ?? 'file-1',
      modifiedTime: DateTime.now().toUtc(),
      sizeBytes: jsonContent.length,
    );
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
  }
}

void main() {
  group('URL security validation', () {
    test('allows valid public HTTPS URLs and normalizes bare hostnames', () {
      expect(isSafePublicHttpsUrl('https://example.com/path'), isTrue);
      expect(
        normalizeSafeHttpsUrl('example-madara.test///', stripPath: true),
        'https://example-madara.test',
      );
    });

    test('rejects HTTP, dangerous schemes, credentials, localhost and private IPs', () {
      for (final bad in const [
        'http://example.com',
        'javascript:alert(1)',
        'file:///etc/passwd',
        'https://user:pass@example.com',
        'https://localhost/api',
        'https://foo.local',
        'https://bar.internal',
        'https://127.0.0.1/admin',
        'https://10.0.0.1/secret',
        'https://172.16.0.5',
        'https://192.168.1.10',
        'https://169.254.169.254/latest/meta-data',
        'https://[::1]/test',
        'https://[fc00::1]/test',
        'https://[fe80::1]/test',
      ]) {
        expect(isSafePublicHttpsUrl(bad), isFalse, reason: 'Should reject $bad');
        expect(normalizeSafeHttpsUrl(bad), '', reason: 'Should normalize to empty: $bad');
      }
    });
  });

  group('UserProfileModel & Manga deduplication hardening', () {
    test('UserProfileModel defaults do not contain hardcoded personal data', () {
      const profile = UserProfileModel();
      expect(profile.displayName, 'Visitante');
      expect(profile.birthYear, 2000);
      expect(profile.gender, '');
      expect(profile.country, 'Brasil');

      final fromEmpty = UserProfileModel.fromJson(const {});
      expect(fromEmpty.displayName, 'Visitante');
      expect(fromEmpty.birthYear, 2000);
      expect(fromEmpty.gender, '');
    });

    test('areSameMangaTitle prevents merging distinct long-suffix titles', () {
      expect(
        areSameMangaTitle('Omniscient Reader', "Omniscient Reader's Viewpoint"),
        isTrue,
      );
      expect(
        areSameMangaTitle('The Beginning After', 'The Beginning After The End'),
        isFalse,
      );
      expect(
        areSameMangaTitle('Solo Leveling', 'Solo Leveling: Re'),
        isFalse,
      );
      expect(
        areSameMangaTitle('Tower of God', 'Tower of God Returns'),
        isFalse,
      );
    });
  });

  group('Backup merger', () {
    test('merges items, episodes (max count), lists, reading, sources, and profile without data loss', () {
      final local = {
        'version': 3,
        'profile': {
          'displayName': 'Visitante',
          'country': 'Brasil',
        },
        'items': [
          const WatchedItemModel(
            id: 'watched-1-tv',
            mediaId: 1,
            title: 'Show A',
            posterPath: '',
            mediaType: MediaType.tv,
            status: WatchedStatus.wantToWatch,
            totalEpisodes: 10,
            watchedEpisodes: {'1:1': 2, '1:2': 1},
          ).toJson(),
          const WatchedItemModel(
            id: 'watched-2-movie',
            mediaId: 2,
            title: 'Local Movie',
            posterPath: '',
            mediaType: MediaType.movie,
            status: WatchedStatus.watched,
            watchCount: 1,
          ).toJson(),
        ],
        'customLists': [
          {
            'id': 'l1',
            'name': 'Favoritos',
            'itemIds': ['watched-1-tv'],
          },
        ],
        'readingLibrary': [
          const ReadingItemModel(
            id: 'mangadex:m1',
            mangaId: 'm1',
            title: 'Manhwa One',
            readChapterKeys: {'1', '2'},
          ).toJson(),
        ],
        'customReadingSources': [
          {
            'id': 's1',
            'name': 'Safe Source',
            'baseUrl': 'https://safe.example.com',
          },
          {
            'id': 'bad',
            'name': 'Insecure Source',
            'baseUrl': 'http://insecure.example.com',
          },
        ],
      };

      final remote = {
        'version': 3,
        'profile': {
          'displayName': 'Maria',
          'avatarUrl': 'https://example.com/avatar.png',
        },
        'items': [
          const WatchedItemModel(
            id: 'watched-1-tv',
            mediaId: 1,
            title: 'Show A',
            posterPath: '/poster.jpg',
            mediaType: MediaType.tv,
            status: WatchedStatus.wantToWatch,
            totalEpisodes: 10,
            watchedEpisodes: {'1:1': 1, '1:3': 1},
          ).toJson(),
          const WatchedItemModel(
            id: 'watched-3-movie',
            mediaId: 3,
            title: 'Remote Movie',
            posterPath: '',
            mediaType: MediaType.movie,
            status: WatchedStatus.watched,
            watchCount: 1,
          ).toJson(),
        ],
        'customLists': [
          {
            'id': 'l1',
            'name': 'Favoritos',
            'itemIds': ['watched-3-movie'],
          },
        ],
        'readingLibrary': [
          const ReadingItemModel(
            id: 'mangadex:m1',
            mangaId: 'm1',
            title: 'Manhwa One',
            readChapterKeys: {'3'},
          ).toJson(),
        ],
        'customReadingSources': [
          {
            'id': 's2',
            'name': 'Remote Source',
            'baseUrl': 'https://remote.example.com',
          },
        ],
      };

      final merged = mergeBackupMaps(local, remote);
      expect(merged['version'], 3);
      expect((merged['profile'] as Map)['displayName'], 'Maria');

      final items = (merged['items'] as List)
          .map((e) => WatchedItemModel.fromJson(e as Map<String, dynamic>))
          .toList();
      expect(items.length, 3);
      final showA = items.firstWhere((i) => i.id == 'watched-1-tv');
      expect(showA.watchedEpisodes, {'1:1': 2, '1:2': 1, '1:3': 1});
      expect(showA.posterPath, '/poster.jpg');

      final lists = merged['customLists'] as List;
      expect((lists.first as Map)['itemIds'], ['watched-1-tv', 'watched-3-movie']);

      final reading = (merged['readingLibrary'] as List)
          .map((e) => ReadingItemModel.fromJson(e as Map<String, dynamic>))
          .toList();
      expect(reading.length, 1);
      expect(reading.first.readChapterKeys, {'1', '2', '3'});

      final sources = merged['customReadingSources'] as List;
      expect(sources.length, 2); // unsafe http source dropped
    });
  });

  group('Repository corruption recovery & backup validation', () {
    test('WatchedListRepository skips only malformed item without wiping valid items', () async {
      final validJson = const WatchedItemModel(
        id: 'watched-1-tv',
        mediaId: 1,
        title: 'Valid Show',
        posterPath: '',
        mediaType: MediaType.tv,
        status: WatchedStatus.wantToWatch,
      ).toJson();

      SharedPreferences.setMockInitialValues({
        kPrefsLibraryItemsKey: jsonEncode([
          validJson,
          {'bad': 'item-without-id'},
        ]),
      });
      final prefs = await SharedPreferences.getInstance();
      final repo = WatchedListRepository(prefs: prefs);
      final items = await repo.getWatchedItems();

      expect(items.length, 1);
      expect(items.first.title, 'Valid Show');
      expect(repo.hadStorageCorruption, isFalse);
    });

    test('WatchedListRepository recovers from shadow backup when primary JSON is corrupted', () async {
      final validListJson = jsonEncode([
        const WatchedItemModel(
          id: 'watched-99-tv',
          mediaId: 99,
          title: 'Shadow Recovered Show',
          posterPath: '',
          mediaType: MediaType.tv,
          status: WatchedStatus.wantToWatch,
        ).toJson(),
      ]);

      SharedPreferences.setMockInitialValues({
        kPrefsLibraryItemsKey: '{not valid json!!!',
        '${kPrefsLibraryItemsKey}_bak': validListJson,
      });
      final prefs = await SharedPreferences.getInstance();
      final repo = WatchedListRepository(prefs: prefs);
      final items = await repo.getWatchedItems();

      expect(items.length, 1);
      expect(items.first.title, 'Shadow Recovered Show');
      expect(prefs.getString('${kPrefsLibraryItemsKey}_corrupted'), '{not valid json!!!');
    });

    test('importBackupJson rejects invalid JSON without wiping existing data', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = WatchedListRepository(prefs: prefs);

      await repo.addWatchedItem(
        const WatchedItemModel(
          id: 'watched-5-movie',
          mediaId: 5,
          title: 'Keep Me',
          posterPath: '',
          mediaType: MediaType.movie,
          status: WatchedStatus.watched,
        ),
      );

      expect(
        () => repo.importBackupJson('{"unrelated": true}'),
        throwsFormatException,
      );
      final items = await repo.getWatchedItems();
      expect(items.length, 1);
      expect(items.first.title, 'Keep Me');
    });

    test('export/import v3 backup preserves readingSettings', () async {
      SharedPreferences.setMockInitialValues({
        kPrefsReadingDataSaverKey: true,
        kPrefsReadingAutoTranslateKey: true,
        kPrefsReadingLangKey: 'pt-br',
      });
      final prefs = await SharedPreferences.getInstance();
      final repo = WatchedListRepository(prefs: prefs);

      final exported = await repo.exportBackupJson();
      final decoded = jsonDecode(exported) as Map<String, dynamic>;
      expect(decoded['version'], 3);
      expect((decoded['readingSettings'] as Map)['autoTranslateSynopsis'], isTrue);

      await prefs.setBool(kPrefsReadingAutoTranslateKey, false);
      await prefs.setBool(kPrefsReadingDataSaverKey, false);

      await repo.importBackupJson(exported);
      expect(prefs.getBool(kPrefsReadingAutoTranslateKey), isTrue);
      expect(prefs.getBool(kPrefsReadingDataSaverKey), isTrue);
      expect(prefs.getString(kPrefsReadingLangKey), 'pt-br');
    });

    test('ReadingLibraryRepository recovers from shadow backup on corrupt JSON', () async {
      final valid = jsonEncode([
        const ReadingItemModel(
          id: 'mangadex:keep',
          mangaId: 'keep',
          title: 'Recovered Manhwa',
        ).toJson(),
      ]);
      SharedPreferences.setMockInitialValues({
        kPrefsReadingLibraryKey: 'BROKEN',
        '${kPrefsReadingLibraryKey}_bak': valid,
      });
      final prefs = await SharedPreferences.getInstance();
      final repo = ReadingLibraryRepository(prefs: prefs);
      final items = await repo.loadItems();
      expect(items.length, 1);
      expect(items.first.title, 'Recovered Manhwa');
    });
  });

  group('GoogleDriveSyncController safety guards', () {
    test('offline signOutAndClearLocal returns false and preserves local data; forceOffline clears', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = WatchedListRepository(prefs: prefs);
      await repo.addWatchedItem(
        const WatchedItemModel(
          id: 'watched-1-tv',
          mediaId: 1,
          title: 'Important Show',
          posterPath: '',
          mediaType: MediaType.tv,
          status: WatchedStatus.wantToWatch,
        ),
      );
      final fakeDrive = _FakeDriveService(
        token: 'tok',
        uploadShouldFail: true,
      );

      final container = ProviderContainer(
        overrides: [
          watchedListRepositoryProvider.overrideWithValue(repo),
          googleDriveSyncServiceProvider.overrideWithValue(fakeDrive),
        ],
      );
      addTearDown(container.dispose);

      await container.read(watchedListControllerProvider.future);
      final notifier = container.read(googleDriveSyncControllerProvider.notifier);
      // Simula sessão logada.
      notifier.state = notifier.state.copyWith(isSignedIn: true, cloudBackupExists: true);

      final ok = await notifier.signOutAndClearLocal();
      expect(ok, isFalse);
      expect((await repo.getWatchedItems()).length, 1);
      expect(fakeDrive.signOutCalls, 0);

      final forced = await notifier.signOutAndClearLocal(forceOffline: true);
      expect(forced, isTrue);
      expect((await repo.getWatchedItems()), isEmpty);
      expect(fakeDrive.signOutCalls, 1);
    });

    test('uploadNow refuses to overwrite existing cloud backup with empty local library', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = WatchedListRepository(prefs: prefs);
      final fakeDrive = _FakeDriveService(token: 'tok');

      final container = ProviderContainer(
        overrides: [
          watchedListRepositoryProvider.overrideWithValue(repo),
          googleDriveSyncServiceProvider.overrideWithValue(fakeDrive),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(googleDriveSyncControllerProvider.notifier);
      notifier.state = notifier.state.copyWith(
        isSignedIn: true,
        cloudBackupExists: true,
      );

      final ok = await notifier.uploadNow();
      expect(ok, isFalse);
      expect(fakeDrive.uploadCalls, 0);

      await notifier.onLocalDataCleared();
      expect(notifier.state.autoSyncPaused, isTrue);
    });
  });

  group('SecureStorageService & TraktAuthService PKCE/CSRF', () {
    test('migrates legacy plaintext key from SharedPreferences and deletes it', () async {
      SharedPreferences.setMockInitialValues({
        'safewatch_tmdb_api_key': 'legacy-secret-token',
      });
      final prefs = await SharedPreferences.getInstance();
      final secure = SecureStorageService.inMemory();

      final migrated = await secure.migrateFromSharedPreferences(
        prefs,
        'safewatch_tmdb_api_key',
        'safewatch_tmdb_api_key',
      );
      expect(migrated, 'legacy-secret-token');
      expect(await secure.read('safewatch_tmdb_api_key'), 'legacy-secret-token');
      expect(prefs.getString('safewatch_tmdb_api_key'), isNull);
    });

    test('clearStaleKeychainOnFreshIosInstall clears secrets only on fresh iOS install', () async {
      // 1) Instalação nova no iOS (SharedPreferences vazio) limpa Keychain residual.
      SharedPreferences.setMockInitialValues({});
      final freshPrefs = await SharedPreferences.getInstance();
      final secureFresh = SecureStorageService.inMemory({
        'safewatch_tmdb_api_key': 'stale-key',
        'trakt_access_token': 'stale-token',
        'sw_private_pin_hash_v1': 'stale-pin',
      });
      final cleared = await secureFresh.clearStaleKeychainOnFreshIosInstall(
        freshPrefs,
        isIosOverride: true,
      );
      expect(cleared, isTrue);
      expect(await secureFresh.read('safewatch_tmdb_api_key'), isNull);
      expect(await secureFresh.read('trakt_access_token'), isNull);
      expect(await secureFresh.read('sw_private_pin_hash_v1'), isNull);
      expect(freshPrefs.getBool(SecureStorageService.iosInstallFlagKey), isTrue);

      // Execução seguinte preserva novos segredos gravados.
      await secureFresh.write('safewatch_tmdb_api_key', 'new-key');
      final clearedAgain = await secureFresh.clearStaleKeychainOnFreshIosInstall(
        freshPrefs,
        isIosOverride: true,
      );
      expect(clearedAgain, isFalse);
      expect(await secureFresh.read('safewatch_tmdb_api_key'), 'new-key');

      // 2) Upgrade no iOS (SharedPreferences já tem dados) preserva Keychain.
      SharedPreferences.setMockInitialValues({'sw_auth_mode_v1': 'google'});
      final upgradePrefs = await SharedPreferences.getInstance();
      final secureUpgrade = SecureStorageService.inMemory({
        'safewatch_tmdb_api_key': 'existing-key',
      });
      final clearedUpgrade = await secureUpgrade.clearStaleKeychainOnFreshIosInstall(
        upgradePrefs,
        isIosOverride: true,
      );
      expect(clearedUpgrade, isFalse);
      expect(await secureUpgrade.read('safewatch_tmdb_api_key'), 'existing-key');
      expect(upgradePrefs.getBool(SecureStorageService.iosInstallFlagKey), isTrue);

      // 3) Fora do iOS nunca limpa Keychain.
      SharedPreferences.setMockInitialValues({});
      final androidPrefs = await SharedPreferences.getInstance();
      final secureAndroid = SecureStorageService.inMemory({
        'safewatch_tmdb_api_key': 'android-key',
      });
      final clearedAndroid = await secureAndroid.clearStaleKeychainOnFreshIosInstall(
        androidPrefs,
        isIosOverride: false,
      );
      expect(clearedAndroid, isFalse);
      expect(await secureAndroid.read('safewatch_tmdb_api_key'), 'android-key');
    });

    test('handleAuthCallback rejects mismatched/missing state and accepts matching state with PKCE verifier', () async {
      SharedPreferences.setMockInitialValues({});
      final secure = SecureStorageService.inMemory({
        'trakt_oauth_state': 'expected-state',
        'trakt_pkce_verifier': 'pkce-verifier-xyz',
      });
      final client = _FakeTraktClient();
      final service = TraktAuthService(traktClient: client, secureStorage: secure);

      // Rejeita state incorreto e consome state armazenado.
      expect(await service.handleAuthCallback('code-1', state: 'wrong'), isFalse);
      expect(client.lastCode, isNull);
      expect(await secure.read('trakt_oauth_state'), isNull);

      // Repopula e valida fluxo legítimo.
      await secure.write('trakt_oauth_state', 'good-state');
      await secure.write('trakt_pkce_verifier', 'pkce-ok');
      expect(await service.handleAuthCallback('code-2', state: 'good-state'), isTrue);
      expect(client.lastCode, 'code-2');
      expect(client.lastVerifier, 'pkce-ok');
      expect(await secure.read('trakt_access_token'), 'acc-123');
    });
  });

  group('PrivateAreaLockService', () {
    test('rejects invalid PIN, hashes with random salt, verifies and clears cleanly', () async {
      final secure1 = SecureStorageService.inMemory();
      final secure2 = SecureStorageService.inMemory();
      final lock1 = PrivateAreaLockService(secureStorage: secure1);
      final lock2 = PrivateAreaLockService(secureStorage: secure2);

      expect(await lock1.hasPin(), isFalse);
      expect(() => lock1.setPin('12'), throwsFormatException);
      expect(() => lock1.setPin('abcd'), throwsFormatException);

      await lock1.setPin('1234');
      await lock2.setPin('1234');

      expect(await lock1.hasPin(), isTrue);
      expect(await lock1.verifyPin('1234'), isTrue);
      expect(await lock1.verifyPin('9999'), isFalse);

      // Salts aleatórios garantem hashes distintos para o mesmo PIN.
      final h1 = await secure1.read('sw_private_pin_hash_v1');
      final h2 = await secure2.read('sw_private_pin_hash_v1');
      expect(h1, isNot(equals(h2)));

      await lock1.clearPin();
      expect(await lock1.hasPin(), isFalse);
    });
  });
}
