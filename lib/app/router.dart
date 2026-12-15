import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vitarca/app/app_shell.dart';
import 'package:vitarca/core/normalization/unit_preferences_providers.dart';
import 'package:vitarca/core/utils/result.dart';
import 'package:vitarca/features/backup/presentation/backup_controller.dart';
import 'package:vitarca/features/backup/presentation/backup_restore_screen.dart';
import 'package:vitarca/features/backup/presentation/cloud_backup_controller.dart';
import 'package:vitarca/features/backup/presentation/cloud_backup_screen.dart';
import 'package:vitarca/features/health_sync/presentation/health_sync_screen.dart';
import 'package:vitarca/features/import/domain/import_review_models.dart';
import 'package:vitarca/features/import/presentation/pdf_import_review_screen.dart';
import 'package:vitarca/features/parsing/presentation/learned_templates_controller.dart';
import 'package:vitarca/features/parsing/presentation/learned_templates_screen.dart';
import 'package:vitarca/features/pdf_report/domain/pdf_report_models.dart';
import 'package:vitarca/features/pdf_report/presentation/pdf_report_screen.dart';
import 'package:vitarca/features/profiles/domain/profile_models.dart';
import 'package:vitarca/features/profiles/presentation/export_share_sheet.dart';
import 'package:vitarca/features/profiles/presentation/manage_profiles_screen.dart';
import 'package:vitarca/features/profiles/presentation/onboarding_profile_screen.dart';
import 'package:vitarca/features/profiles/presentation/profile_switcher_sheet.dart';
import 'package:vitarca/features/profiles/presentation/profiles_controller.dart';
import 'package:vitarca/features/qr_transfer/presentation/qr_receive_screen.dart';
import 'package:vitarca/features/qr_transfer/presentation/qr_send_screen.dart';
import 'package:vitarca/features/records/domain/records_models.dart';
import 'package:vitarca/features/records/presentation/overview_screen.dart';
import 'package:vitarca/features/records/presentation/records_controller.dart';
import 'package:vitarca/features/records/presentation/records_screen.dart';
import 'package:vitarca/features/records/presentation/report_detail_screen.dart';
import 'package:vitarca/features/security/presentation/app_lock_controller.dart';
import 'package:vitarca/features/security/presentation/app_lock_settings_screen.dart';
import 'package:vitarca/features/settings/presentation/settings_screen.dart';
import 'package:vitarca/features/trends/domain/trend_models.dart';
import 'package:vitarca/features/trends/presentation/metric_trend_detail_screen.dart';
import 'package:vitarca/features/trends/presentation/trends_controller.dart';
import 'package:vitarca/features/trends/presentation/trends_screen.dart';

class _RouterRefreshNotifier extends ChangeNotifier {
  void trigger() => notifyListeners();
}

final routerProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier();
  ref.listen<AsyncValue<ProfilesSnapshot>>(profilesControllerProvider, (
    previous,
    next,
  ) {
    final prevHas = previous?.valueOrNull?.profiles.isNotEmpty;
    final nextHas = next.valueOrNull?.profiles.isNotEmpty;
    if (prevHas != nextHas) {
      refreshNotifier.trigger();
    }
  });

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
      GoRoute(
        path: '/settings/security',
        builder: (context, state) => const AppLockSettingsScreen(),
      ),
      GoRoute(
        path: '/settings/backup',
        builder: (context, state) => const _BackupRestoreRoute(),
      ),
      GoRoute(
        path: '/settings/cloud-backup',
        builder: (context, state) => const _CloudBackupRoute(),
      ),
      GoRoute(
        path: '/settings/health-sync',
        builder: (context, state) => const _HealthSyncRoute(),
      ),
      GoRoute(
        path: '/qr/send',
        builder: (context, state) => _QrSendRoute(args: state.extra),
      ),
      GoRoute(
        path: '/qr/receive',
        builder: (context, state) => const _QrReceiveRoute(),
      ),
      GoRoute(
        path: '/export/pdf',
        builder: (context, state) => _PdfReportRoute(args: state.extra),
      ),
      GoRoute(
        path: '/records/:reportId',
        builder: (context, state) =>
            _ReportDetailRoute(reportId: state.pathParameters['reportId']!),
      ),
      GoRoute(
        path: '/trends/metric/:code',
        builder: (context, state) => _MetricTrendDetailRoute(
          canonicalCode: Uri.decodeComponent(state.pathParameters['code']!),
        ),
      ),
      GoRoute(
        path: '/import',
        builder: (context, state) => _ImportPdfRoute(
          initialProfile: state.extra is ProfileSummary
              ? state.extra as ProfileSummary
              : null,
        ),
      ),
    ],
  );

  ref.onDispose(() {
    refreshNotifier.dispose();
    router.dispose();
  });

  return router;
});

Future<void> _refreshAfterHealthDataImport(WidgetRef ref) async {
  await ref.read(profilesControllerProvider.notifier).refresh();
  ref.invalidate(activeProfileReportsProvider);
  ref.invalidate(recordsTimelineEntriesProvider);
  ref.invalidate(activeProfileMetricOverviewsProvider);
  ref.invalidate(trendsOverviewProvider);
  ref.invalidate(metricTrendDetailProvider);
  ref.invalidate(learnedTemplatesControllerProvider);
}

void _openExportShareSheetForProfile(
  BuildContext context,
  WidgetRef ref,
  ProfileSummary activeProfile,
) {
  showExportShareSheet(
    context,
    profile: activeProfile,
    filePort: ref.read(backupFilePortProvider),
    onExportScopedBundle: (scope) async {
      try {
        return await ref
            .read(fhirBundleServicePortProvider)
            .exportProfileBundle(profileId: activeProfile.id, scope: scope);
      } on UnimplementedError {
        return ref
            .read(fhirRecordRepositoryPortProvider)
            .exportProfileBundle(activeProfile.id);
      }
    },
    onShareViaDynamicQr: (scope) => context.push(
      '/qr/send',
      extra: _QrSendRouteArgs(profile: activeProfile, scope: scope),
    ),
    onOpenPdfReport: (scope) => context.push(
      '/export/pdf',
      extra: _PdfReportRouteArgs(profile: activeProfile, scope: scope),
    ),
    onScanQrToReceive: () => context.push('/qr/receive'),
    onOpenLocalBackup: () => context.push('/settings/backup'),
  );
}

Future<void> _launchPdfImport(BuildContext context, WidgetRef ref) async {
  final activeProfile = ref.read(activeProfileProvider);
  if (activeProfile == null) return;

  final committed = await context.push<CommittedReportImport?>(
    '/import',
    extra: activeProfile,
  );
  if (!context.mounted || committed == null) return;

  await ref.read(profilesControllerProvider.notifier).refresh();
  ref.invalidate(activeProfileReportsProvider);
  ref.invalidate(recordsTimelineEntriesProvider);
  ref.invalidate(activeProfileMetricOverviewsProvider);
  ref.invalidate(trendsOverviewProvider);
  ref.invalidate(metricTrendDetailProvider);
  ref.invalidate(learnedTemplatesControllerProvider);

  if (!context.mounted) return;
  final message = committed.templateLearned
      ? 'Saved ${committed.report.title} · Lab format remembered'
      : 'Saved ${committed.report.title} (${committed.observationCount} results)';
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

class _ImportPdfRoute extends ConsumerStatefulWidget {
  const _ImportPdfRoute({this.initialProfile});

  final ProfileSummary? initialProfile;

  @override
  ConsumerState<_ImportPdfRoute> createState() => _ImportPdfRouteState();
}

class _ImportPdfRouteState extends ConsumerState<_ImportPdfRoute> {
  ProfileSummary? _latchedProfile;

  @override
  Widget build(BuildContext context) {
    _latchedProfile ??=
        widget.initialProfile ?? ref.read(activeProfileProvider);
    final target = _latchedProfile;
    if (target == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Import PDF')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('Select a profile before importing a lab report.'),
          ),
        ),
      );
    }
    return PdfImportReviewScreen(
      targetProfile: target,
      onClose: (result) => context.pop(result),
    );
  }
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
        _openExportShareSheetForProfile(context, ref, activeProfile);
      },
      onSeeAllRecords: () => context.go('/records'),
      onOpenLatestReport: activeProfile?.latestReportId != null
          ? () => context.push('/records/${activeProfile!.latestReportId}')
          : null,
      onSeeTrends: () => context.go('/trends'),
      onOpenMetric: (code) =>
          context.push('/trends/metric/${Uri.encodeComponent(code)}'),
      onImportPdf: () => unawaited(_launchPdfImport(context, ref)),
    );
  }
}

class _RecordsTab extends ConsumerWidget {
  const _RecordsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfile = ref.watch(activeProfileProvider);
    if (activeProfile == null) {
      return RecordsScreen(
        activeProfile: null,
        allEntriesAsync: const AsyncValue.data(<RecordTimelineEntry>[]),
        filteredGroupsAsync: const AsyncValue.data(<RecordMonthGroup>[]),
        filter: const RecordsSearchFilter(),
        onQueryChanged: (_) {},
        onToggleFlaggedOnly: () {},
        onSourceTypeChanged: (_) {},
        onDateRangeChanged: (_) {},
        onCustomDateRangeChanged: (_, _) {},
        onClearFilters: () {},
        onOpenReport: (_) {},
        onImportPdf: () => unawaited(_launchPdfImport(context, ref)),
        onRefresh: () {},
      );
    }

    final profileId = activeProfile.id;
    final allEntriesAsync = ref.watch(
      recordsTimelineEntriesProvider(profileId),
    );
    final filteredGroupsAsync = ref.watch(
      filteredRecordGroupsProvider(profileId),
    );
    final filter = ref.watch(recordsFilterProvider(profileId));
    final filterNotifier = ref.read(recordsFilterProvider(profileId).notifier);

    return RecordsScreen(
      activeProfile: activeProfile,
      allEntriesAsync: allEntriesAsync,
      filteredGroupsAsync: filteredGroupsAsync,
      filter: filter,
      onQueryChanged: filterNotifier.setQuery,
      onToggleFlaggedOnly: filterNotifier.toggleFlaggedOnly,
      onSourceTypeChanged: filterNotifier.setSourceType,
      onDateRangeChanged: filterNotifier.setDateRange,
      onCustomDateRangeChanged: filterNotifier.setCustomDateRange,
      onClearFilters: filterNotifier.clearAll,
      onOpenReport: (reportId) => context.push('/records/$reportId'),
      onImportPdf: () => unawaited(_launchPdfImport(context, ref)),
      onRefresh: () =>
          ref.invalidate(recordsTimelineEntriesProvider(profileId)),
    );
  }
}

class _ReportDetailRoute extends ConsumerWidget {
  const _ReportDetailRoute({required this.reportId});

  final String reportId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfile = ref.watch(activeProfileProvider);
    if (activeProfile == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Report Detail')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('Select a profile to view report details.'),
          ),
        ),
      );
    }
    return ReportDetailScreen(
      profileId: activeProfile.id,
      reportId: reportId,
      profileDisplayName: activeProfile.displayName,
    );
  }
}

class _TrendsTab extends ConsumerWidget {
  const _TrendsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfile = ref.watch(activeProfileProvider);
    if (activeProfile == null) {
      return TrendsScreen(
        activeProfile: null,
        overviewAsync: const AsyncValue.data(
          TrendsOverviewData(
            panels: [],
            totalMetricCount: 0,
            flaggedMetricCount: 0,
          ),
        ),
        filter: TrendFilterMode.all,
        onFilterChanged: (_) {},
        onOpenMetric: (_) {},
        onRefresh: () {},
      );
    }

    final profileId = activeProfile.id;
    final overviewAsync = ref.watch(trendsOverviewProvider(profileId));
    final filter = ref.watch(trendsFilterProvider(profileId));

    return TrendsScreen(
      activeProfile: activeProfile,
      overviewAsync: overviewAsync,
      filter: filter,
      onFilterChanged: (mode) =>
          ref.read(trendsFilterProvider(profileId).notifier).setFilter(mode),
      onOpenMetric: (code) =>
          context.push('/trends/metric/${Uri.encodeComponent(code)}'),
      onRefresh: () => ref.invalidate(trendsOverviewProvider(profileId)),
    );
  }
}

class _MetricTrendDetailRoute extends ConsumerWidget {
  const _MetricTrendDetailRoute({required this.canonicalCode});

  final String canonicalCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfile = ref.watch(activeProfileProvider);
    if (activeProfile == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Metric Trend')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('Select a profile to view metric trends.'),
          ),
        ),
      );
    }

    return MetricTrendDetailScreen(
      profileId: activeProfile.id,
      canonicalCode: canonicalCode,
      profileDisplayName: activeProfile.displayName,
      onOpenReport: (reportId) => context.push('/records/$reportId'),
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
    final unitPreferences = ref.watch(effectiveUnitPreferencesProvider);
    final lockState = ref.watch(appLockControllerProvider).valueOrNull;
    final cloudBackupState = ref
        .watch(cloudBackupControllerProvider)
        .valueOrNull;
    final cloudSettings = cloudBackupState?.settings;
    final cloudBadge = cloudSettings != null && cloudSettings.isConnected
        ? (cloudSettings.autoBackupEnabled
              ? '${cloudSettings.backend.label} · Auto'
              : cloudSettings.backend.label)
        : 'Not set up';

    return SettingsScreen(
      profileCount: snapshot?.profiles.length ?? 0,
      retentionModeAsync: retentionAsync,
      unitPreferences: unitPreferences,
      appLockEnabled: lockState?.isLockEnabled ?? false,
      cloudBackupBadge: cloudBadge,
      onOpenAppLock: () => context.push('/settings/security'),
      onUnitSystemChanged: (system) async {
        final result = await ref
            .read(unitPreferencesControllerProvider.notifier)
            .setDefaultSystem(system);
        if (!context.mounted) return;
        if (result is Failure<void>) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(result.error.message)));
        }
      },
      onClearUnitOverrides: () async {
        final result = await ref
            .read(unitPreferencesControllerProvider.notifier)
            .clearAllOverrides();
        if (!context.mounted) return;
        if (result is Failure<void>) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(result.error.message)));
        }
      },
      onManageProfiles: () => context.push('/profiles'),
      onOpenCloudBackup: () => context.push('/settings/cloud-backup'),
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
        _openExportShareSheetForProfile(context, ref, activeProfile);
      },
      onOpenLocalBackup: () => context.push('/settings/backup'),
      onOpenHealthSync: () => context.push('/settings/health-sync'),
    );
  }
}

class _HealthSyncRoute extends ConsumerWidget {
  const _HealthSyncRoute();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfile = ref.watch(activeProfileProvider);
    if (activeProfile == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Health Sync')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('Select a profile before syncing health data.'),
          ),
        ),
      );
    }
    return HealthSyncScreen(
      profileId: activeProfile.id,
      onDataSynced: () => _refreshAfterHealthDataImport(ref),
    );
  }
}

class _BackupRestoreRoute extends ConsumerWidget {
  const _BackupRestoreRoute();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfile = ref.watch(activeProfileProvider);
    return BackupRestoreScreen(
      activeProfileId: activeProfile?.id,
      onDataImported: () => _refreshAfterHealthDataImport(ref),
    );
  }
}

class _CloudBackupRoute extends ConsumerWidget {
  const _CloudBackupRoute();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return CloudBackupScreen(
      onDataImported: () => _refreshAfterHealthDataImport(ref),
    );
  }
}

class _QrReceiveRoute extends ConsumerWidget {
  const _QrReceiveRoute();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProfile = ref.watch(activeProfileProvider);
    return QrReceiveScreen(
      activeProfileId: activeProfile?.id,
      onDataImported: () => _refreshAfterHealthDataImport(ref),
    );
  }
}

class _QrSendRouteArgs {
  const _QrSendRouteArgs({required this.profile, required this.scope});

  final ProfileSummary profile;
  final ExportScope scope;
}

class _QrSendRoute extends ConsumerWidget {
  const _QrSendRoute({this.args});

  final Object? args;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parsed = args is _QrSendRouteArgs ? args as _QrSendRouteArgs : null;
    final profile = parsed?.profile ?? ref.watch(activeProfileProvider);
    if (profile == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Dynamic QR Transfer')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('Select a profile before sharing via QR.'),
          ),
        ),
      );
    }
    return QrSendScreen(
      profile: profile,
      initialScope: parsed?.scope ?? ExportScope.latestSummary,
    );
  }
}

class _PdfReportRouteArgs {
  const _PdfReportRouteArgs({required this.profile, required this.scope});

  final ProfileSummary profile;
  final ExportScope scope;
}

class _PdfReportRoute extends ConsumerWidget {
  const _PdfReportRoute({this.args});

  final Object? args;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parsed = args is _PdfReportRouteArgs
        ? args as _PdfReportRouteArgs
        : null;
    final profile = parsed?.profile ?? ref.watch(activeProfileProvider);
    if (profile == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Doctor Summary PDF')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('Select a profile before generating a PDF report.'),
          ),
        ),
      );
    }

    final scope = parsed?.scope ?? ExportScope.latestSummary;
    final initialMode = scope == ExportScope.latestSummary
        ? PdfReportMode.latestSnapshot
        : PdfReportMode.trendSummary;
    final initialRange = scope == ExportScope.last12Months
        ? PdfReportDateRange.last12Months
        : PdfReportDateRange.allTime;

    return PdfReportScreen(
      profileId: profile.id,
      profileDisplayName: profile.displayName,
      initialMode: initialMode,
      initialDateRange: initialRange,
    );
  }
}
