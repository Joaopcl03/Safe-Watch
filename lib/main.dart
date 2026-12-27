import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safe_watch/core/api/api_config.dart';
import 'package:safe_watch/core/routes/app_route.dart';
import 'package:safe_watch/core/services/secure_storage_service.dart';
import 'package:safe_watch/core/theme/theme.dart';
import 'package:safe_watch/features/profile/controllers/google_drive_sync_controller.dart';
import 'package:safe_watch/features/watched_list/repositories/watched_list_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Chave usada em [SharedPreferences] para override da chave TMDB.
const String kPrefsTmdbApiKey = 'safewatch_tmdb_api_key';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String initialLocation = SwRoutes.login;
  try {
    final prefs = await SharedPreferences.getInstance();
    await SecureStorageService.instance
        .clearStaleKeychainOnFreshIosInstall(prefs);
    final savedKey = await SecureStorageService.instance
        .migrateFromSharedPreferences(prefs, kPrefsTmdbApiKey, kPrefsTmdbApiKey);
    if (savedKey != null && savedKey.trim().isNotEmpty) {
      ApiConfig.runtimeTmdbApiKey = savedKey.trim();
    }

    var authMode = prefs.getString(kPrefsAuthModeKey);
    if (authMode == null) {
      // Migração transparente para quem já usava o app antes da tela de login.
      if (prefs.getString(kPrefsLastDriveSyncKey) != null) {
        authMode = 'google';
        await prefs.setString(kPrefsAuthModeKey, authMode);
      } else if (prefs.getString(kPrefsLibraryItemsKey) != null) {
        authMode = 'guest';
        await prefs.setString(kPrefsAuthModeKey, authMode);
      }
    }
    initialLocation = authMode != null ? SwRoutes.series : SwRoutes.login;
  } catch (_) {
    // Segue para login se SharedPreferences não estiver disponível.
  }

  runApp(
    ProviderScope(
      child: SafeWatchApp(initialLocation: initialLocation),
    ),
  );
}

/// Root widget do aplicativo Safe Watch.
class SafeWatchApp extends ConsumerStatefulWidget {
  const SafeWatchApp({
    this.initialLocation = SwRoutes.login,
    super.key,
  });

  final String initialLocation;

  @override
  ConsumerState<SafeWatchApp> createState() => _SafeWatchAppState();
}

class _SafeWatchAppState extends ConsumerState<SafeWatchApp> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = createAppRouter(initialLocation: widget.initialLocation);
  }

  @override
  Widget build(BuildContext context) {
    // Inicia restauração da sessão e sync bidirecional do Google Drive ao abrir o app.
    ref.read(googleDriveSyncControllerProvider);

    return MaterialApp.router(
      title: 'Safe Watch',
      debugShowCheckedModeBanner: false,
      theme: SwTheme.lightTheme,
      darkTheme: SwTheme.darkTheme,
      themeMode: ThemeMode.dark,
      routerConfig: _router,
    );
  }
}
