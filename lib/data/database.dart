import 'package:drift/drift.dart';

import '../features/archive/archive_schema.dart';
part 'database.g.dart';

@DataClassName('StoredRecord')
class Records extends Table {
  TextColumn get id => text()();
  TextColumn get kind => text()();
  TextColumn get parent => text().nullable().references(Records, #id)();
  TextColumn get status => text().withDefault(const Constant(''))();
  TextColumn get payload => text()();
  IntColumn get updated => integer()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();
  TextColumn get groupKey => text().nullable()();
  TextColumn get dateKey => text().nullable()();
  TextColumn get archiveFiles => text().withDefault(const Constant('{}'))();
  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [Records])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);
  @override
  int get schemaVersion => 4;
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await indexes();
      await archiveTables();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) await m.addColumn(records, records.deleted);
      if (from < 3) {
        await m.addColumn(records, records.groupKey);
        await m.addColumn(records, records.dateKey);
      }
      if (from < 4) await m.addColumn(records, records.archiveFiles);
      await indexes();
      await archiveTables();
    },
    beforeOpen: (_) async {
      await customStatement('PRAGMA busy_timeout = 5000');
      await customStatement('PRAGMA foreign_keys = ON');
      await customStatement('PRAGMA journal_mode = WAL');
      await customStatement('PRAGMA synchronous = FULL');
    },
  );
  Future<void> archiveTables() async {
    for (final sql in archiveSchema) {
      await customStatement(sql);
    }
  }

  Future<void> indexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS records_group ON records(kind, group_key, deleted)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS records_date ON records(kind, date_key, deleted)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS records_kind_updated ON records(kind, deleted, updated)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS records_parent ON records(parent)',
    );
    await customStatement(
      "CREATE UNIQUE INDEX IF NOT EXISTS one_active_session ON records(kind) WHERE kind = 'session' AND status IN ('running','paused') AND deleted = 0",
    );
  }
}
