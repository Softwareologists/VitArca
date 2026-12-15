import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:open_health/features/parsing/presentation/learned_templates_screen.dart';
import 'package:open_health/features/records/presentation/home_placeholder_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const HomePlaceholderScreen(),
      ),
      GoRoute(
        path: '/templates',
        builder: (context, state) => const LearnedTemplatesScreen(),
      ),
    ],
  );
});
