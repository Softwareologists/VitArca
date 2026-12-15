import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_health/app/app_shell.dart';
import 'package:open_health/core/utils/result.dart';
import 'package:open_health/features/parsing/presentation/learned_templates_screen.dart';
import 'package:open_health/features/profiles/domain/profile_models.dart';
import 'package:open_health/features/profiles/presentation/export_share_sheet.dart';
import 'package:open_health/features/profiles/presentation/manage_profiles_screen.dart';
import 'package:open_health/features/profiles/presentation/onboarding_profile_screen.dart';
import 'package:open_health/features/profiles/presentation/profile_switcher_sheet.dart';
import 'package:open_health/features/profiles/presentation/profiles_controller.dart';
import 'package:open_health/features/records/presentation/overview_screen.dart';
import 'package:open_health/features/records/presentation/records_screen.dart';
import 'package:open_health/features/settings/presentation/settings_screen.dart';
import 'package:open_health/features/trends/presentation/trends_screen.dart';

class _RouterRefreshNotifier extends ChangeNotifier {
  void trigger() => notifyListeners();
}

final routerProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier();
  ref.listen<AsyncValue<ProfilesSnapshot>>(
    profilesControllerProvider,
    (_, _) => refreshNotifier.trigger(),
  );

  final router = GoRouter(
    initialLocation: '/overview',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final profilesState = ref.read(profilesControllerProvider);
      if (profilesState.isLoading || profilesState.hasError) {
        return null;
      }
      final snapshot = profilesState.valueOrNull;
      if (snapshot == null) return null;

      final hasProfiles = snapshot.profiles.isNotEmpty;
      final location = state.matchedLocation;

      if (!hasProfiles && location != '/onboarding') {
        return '/onboarding';
      }
      if (hasProfiles && location == '/onboarding') {
        return '/overview';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const OnboardingProfileScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AppShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/overview',
                builder: (context, state) => const _OverviewTab(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/records',
                builder: (context, state) => const _RecordsTab(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/trends',
                builder: (context, state) => const _TrendsTab(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                builder: (context, state) => const _SettingsTab(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/profiles',
        builder: (context, state) => const ManageProfilesScreen(),
      ),
      GoRoute(
        path: '/templates',
        builder: (context, state) => const LearnedTemplatesScreen(),
      ),
    ],
  );

  ref.onDispose(() {
    refreshNotifier.dispose();
    router.dispose();
  });

  return router;
});

void _showComingSoonMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

class _OverviewTab extends ConsumerWidget {
  const _OverviewTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profilesAsync = ref.watch(profilesControllerProvider);
    if (profilesAsync.hasError) {
      return Scaffold(
        appBar: AppBar(title: const Text('Overview')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Unable to load profiles: ${profilesAsync.error}',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () =>
                      ref.read(profilesControllerProvider.notifier).refresh(),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final activeProfile = ref.watch(activeProfileProvider);
    final metricsAsync = ref.watch(activeProfileMetricOverviewsProvider);

    return OverviewScreen(
      activeProfile: activeProfile,
      metricsAsync: metricsAsync,
      onSwitchProfile: () {
        showProfileSwitcherSheet(
          context,
          onManageAllProfiles: () => context.push('/profiles'),
        );
      },
      onExport: () {
        if (activeProfile == null) return;
        showExportShareSheet(context, profile: activeProfile);
      },
      onSeeAllRecords: () => context.go('/records'),
      onSeeTrends: () => context.go('/trends'),
      onImportPdf: () => _showComingSoonMessage(
        context,
        'PDF import and review is coming next.',
      ),
    );
  }
}

class _RecordsTab extends ConsumerWidget {
  const _RecordsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfile = ref.watch(activeProfileProvider);
    final reportsAsync = ref.watch(activeProfileReportsProvider);

    return RecordsScreen(
      activeProfile: activeProfile,
      reportsAsync: reportsAsync,
      onImportPdf: () => _showComingSoonMessage(
        context,
        'PDF import and review is coming next.',
      ),
      onRefresh: () => ref.invalidate(activeProfileReportsProvider),
    );
  }
}

class _TrendsTab extends ConsumerWidget {
  const _TrendsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfile = ref.watch(activeProfileProvider);
    final metricsAsync = ref.watch(activeProfileMetricOverviewsProvider);

    return TrendsScreen(
      activeProfile: activeProfile,
      metricsAsync: metricsAsync,
      onRefresh: () => ref.invalidate(activeProfileMetricOverviewsProvider),
    );
  }
}

class _SettingsTab extends ConsumerWidget {
  const _SettingsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(profilesControllerProvider).valueOrNull;
    final activeProfile = snapshot?.activeProfile;
    final retentionAsync = ref.watch(pdfRetentionModeControllerProvider);

    return SettingsScreen(
      profileCount: snapshot?.profiles.length ?? 0,
      retentionModeAsync: retentionAsync,
      onManageProfiles: () => context.push('/profiles'),
      onOpenCloudBackup: () => _showComingSoonMessage(
        context,
        'Automatic cloud backup setup is coming soon.',
      ),
      onOpenLearnedTemplates: () => context.push('/templates'),
      onToggleKeepPdfs: (keep) async {
        final result = await ref
            .read(pdfRetentionModeControllerProvider.notifier)
            .setKeepOriginalPdfs(keep);
        if (!context.mounted) return;
        if (result is Failure<void>) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(result.error.message)));
        }
      },
      onOpenExport: () {
        if (activeProfile == null) return;
        showExportShareSheet(context, profile: activeProfile);
      },
    );
  }
}
