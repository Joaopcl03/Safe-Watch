import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:safe_watch/features/auth/templates/login_template.dart';
import 'package:safe_watch/features/profile/templates/edit_profile_template.dart';
import 'package:safe_watch/features/profile/templates/library_grid_template.dart';
import 'package:safe_watch/features/profile/templates/list_detail_template.dart';
import 'package:safe_watch/features/profile/templates/lists_template.dart';
import 'package:safe_watch/features/profile/templates/profile_template.dart';
import 'package:safe_watch/features/profile/templates/settings_template.dart';
import 'package:safe_watch/features/profile/templates/stats_template.dart';
import 'package:safe_watch/features/reading/models/manga_model.dart';
import 'package:safe_watch/features/reading/templates/manga_detail_template.dart';
import 'package:safe_watch/features/reading/templates/manga_reader_template.dart';
import 'package:safe_watch/features/reading/templates/reading_template.dart';
import 'package:safe_watch/features/search/models/media_model.dart';
import 'package:safe_watch/features/search/templates/media_detail_template.dart';
import 'package:safe_watch/features/search/templates/search_template.dart';
import 'package:safe_watch/features/watched_list/templates/watched_list_template.dart';
import 'package:safe_watch/shared/widgets/sw_bottom_nav_shell.dart';

// ============================================================================
// Safe Watch — Rotas do Aplicativo (go_router)
// ============================================================================

abstract final class SwRoutes {
  static const String login = '/login';
  static const String series = '/series';
  static const String movies = '/movies';
  static const String reading = '/reading';
  static const String readingPrivate = '/reading-private';
  static const String search = '/search';
  static const String profile = '/profile';
  static const String mediaDetail = '/media-detail';
  static const String mangaDetail = '/manga-detail';
  static const String mangaReader = '/manga-reader';

  static const String profileEdit = '/profile/edit';
  static const String profileStats = '/profile/stats';
  static const String profileLists = '/profile/lists';
  static const String profileLibrary = '/profile/library';
  static const String profileSettings = '/profile/settings';

  static const String watchedList = series;
}

GoRouter createAppRouter({String initialLocation = SwRoutes.login}) {
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: initialLocation,
    debugLogDiagnostics: kDebugMode,
    routes: <RouteBase>[
      GoRoute(
        path: SwRoutes.login,
        name: 'login',
        builder: (context, state) => const LoginTemplate(),
      ),
      GoRoute(
        path: SwRoutes.mediaDetail,
        name: 'media-detail',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final media = state.extra as MediaModel;
          return MediaDetailTemplate(media: media);
        },
      ),
      GoRoute(
        path: SwRoutes.readingPrivate,
        name: 'reading-private',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const PrivateReadingTemplate(),
      ),
      GoRoute(
        path: SwRoutes.mangaDetail,
        name: 'manga-detail',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final manga = state.extra as MangaModel;
          return MangaDetailTemplate(manga: manga);
        },
      ),
      GoRoute(
        path: SwRoutes.mangaReader,
        name: 'manga-reader',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final args = state.extra as MangaReaderArgs;
          return MangaReaderTemplate(args: args);
        },
      ),
      GoRoute(
        path: SwRoutes.profileEdit,
        name: 'profile-edit',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const EditProfileTemplate(),
      ),
      GoRoute(
        path: SwRoutes.profileStats,
        name: 'profile-stats',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const StatsTemplate(),
      ),
      GoRoute(
        path: SwRoutes.profileLists,
        name: 'profile-lists',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const ListsTemplate(),
      ),
      GoRoute(
        path: '${SwRoutes.profileLists}/:id',
        name: 'profile-list-detail',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            ListDetailTemplate(listId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: SwRoutes.profileLibrary,
        name: 'profile-library',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final typeParam = state.uri.queryParameters['type'] ?? 'tv';
          final favParam = state.uri.queryParameters['favorites'] == 'true';
          return LibraryGridTemplate(
            mediaType: typeParam == 'movie' ? MediaType.movie : MediaType.tv,
            favoritesOnly: favParam,
          );
        },
      ),
      GoRoute(
        path: SwRoutes.profileSettings,
        name: 'profile-settings',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const SettingsTemplate(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return SwBottomNavShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: SwRoutes.series,
                name: 'series',
                builder: (context, state) =>
                    const WatchedListTemplate(mediaType: MediaType.tv),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: SwRoutes.movies,
                name: 'movies',
                builder: (context, state) =>
                    const WatchedListTemplate(mediaType: MediaType.movie),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: SwRoutes.reading,
                name: 'reading',
                builder: (context, state) => const ReadingTemplate(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: SwRoutes.search,
                name: 'search',
                builder: (context, state) => const SearchTemplate(),
                routes: [
                  GoRoute(
                    path: 'detail',
                    name: 'search-detail',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, state) {
                      final media = state.extra as MediaModel;
                      return MediaDetailTemplate(media: media);
                    },
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: SwRoutes.profile,
                name: 'profile',
                builder: (context, state) => const ProfileTemplate(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

final GoRouter appRouter = createAppRouter(initialLocation: SwRoutes.series);
