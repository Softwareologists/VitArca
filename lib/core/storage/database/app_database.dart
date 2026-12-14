import 'package:drift/drift.dart';
import 'package:open_health/core/storage/database/tables.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Profiles,
    Attachments,
    Reports,
    ObservationsIndex,
    LayoutTemplates,
    SyncState,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_reports_profile_date '
        'ON reports (profile_id, report_date DESC);',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_obs_profile_code_date '
        'ON observations_index (profile_id, canonical_code, effective_date DESC);',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_obs_profile_source '
        'ON observations_index (profile_id, source_type);',
      );
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON;');
    },
  );
}
