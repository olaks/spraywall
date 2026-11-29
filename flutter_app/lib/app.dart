import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'photos/add_photo.dart';
import 'providers/app_providers.dart';
import 'providers/theme_provider.dart';
import 'screens/not_found_screen.dart';
import 'screens/photos/holds_screen.dart';
import 'screens/photos/photo_viewer_screen.dart';
import 'screens/photos/photos_screen.dart';
import 'screens/problems/problem_editor_screen.dart';
import 'screens/problems/problem_view_screen.dart';
import 'screens/settings/settings_screen.dart';
import 'screens/walls/past_layouts_screen.dart';
import 'screens/walls/wall_list_screen.dart';
import 'screens/walls/wall_screen.dart';
import 'theme/app_theme.dart';

/// Plain stack navigation with the wall list as the root. Routes nest, so the
/// back stack — and a web reload — follows the hierarchy.
GoRouter buildRouter() => GoRouter(
  errorBuilder: (_, _) => const NotFoundScreen(),
  routes: [
    GoRoute(
      path: '/',
      builder: (_, _) => const WallListScreen(),
      routes: [
        GoRoute(path: 'settings', builder: (_, _) => const SettingsScreen()),
        GoRoute(
          path: 'walls/:wallId',
          builder: (_, state) =>
              WallScreen(wallId: state.pathParameters['wallId']!),
          routes: [
            GoRoute(
              path: 'problems/new',
              builder: (_, state) =>
                  ProblemEditorScreen(wallId: state.pathParameters['wallId']!),
            ),
            GoRoute(
              path: 'problems/:problemId',
              builder: (_, state) => ProblemViewScreen(
                wallId:    state.pathParameters['wallId']!,
                problemId: state.pathParameters['problemId']!,
              ),
              routes: [
                GoRoute(
                  path: 'edit',
                  builder: (_, state) => ProblemEditorScreen(
                    wallId:    state.pathParameters['wallId']!,
                    problemId: state.pathParameters['problemId']!,
                    photoId:   state.uri.queryParameters['photo'],
                  ),
                ),
              ],
            ),
            GoRoute(
              path: 'layouts',
              builder: (_, state) =>
                  PastLayoutsScreen(wallId: state.pathParameters['wallId']!),
              routes: [
                GoRoute(
                  path: ':layoutId',
                  builder: (_, state) => WallScreen(
                    wallId:   state.pathParameters['wallId']!,
                    layoutId: state.pathParameters['layoutId']!,
                  ),
                  routes: [
                    // Under the archived layout, so Back returns to it.
                    GoRoute(
                      path: 'problems/:problemId',
                      builder: (_, state) => ProblemViewScreen(
                        wallId:    state.pathParameters['wallId']!,
                        problemId: state.pathParameters['problemId']!,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            GoRoute(
              path: 'photos',
              builder: (_, state) =>
                  PhotosScreen(wallId: state.pathParameters['wallId']!),
              routes: [
                GoRoute(
                  path: ':photoId',
                  builder: (_, state) => PhotoViewerScreen(
                    wallId:  state.pathParameters['wallId']!,
                    photoId: state.pathParameters['photoId']!,
                  ),
                  routes: [
                    GoRoute(
                      path: 'holds',
                      builder: (_, state) => HoldsScreen(
                          photoId: state.pathParameters['photoId']!),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    ),
  ],
);

class SpraywallApp extends ConsumerStatefulWidget {
  const SpraywallApp({super.key});

  @override
  ConsumerState<SpraywallApp> createState() => _SpraywallAppState();
}

class _SpraywallAppState extends ConsumerState<SpraywallApp> {
  // One router per app instance, so each widget test starts at '/'.
  late final GoRouter _router = buildRouter();
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (await recoverLostPhoto(ref)) {
        _messenger.currentState?.showSnackBar(const SnackBar(
            content: Text('Added the wall photo you took before the app closed')));
      }
    });
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final idx = ref.watch(themeIndexProvider);
    // Finds the walls' holds in the background while the app runs.
    ref.watch(holdDetectorProvider);
    return MaterialApp.router(
      title:                      'Spraywall',
      theme:                      buildTheme(themeAccents[idx].color),
      routerConfig:               _router,
      scaffoldMessengerKey:       _messenger,
      debugShowCheckedModeBanner: false,
    );
  }
}
