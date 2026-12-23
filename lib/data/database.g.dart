// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'database.dart';

// ignore_for_file: type=lint
class $RecordsTable extends Records
    with TableInfo<$RecordsTable, StoredRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RecordsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _parentMeta = const VerificationMeta('parent');
  @override
  late final GeneratedColumn<String> parent = GeneratedColumn<String>(
    'parent',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES records (id)',
    ),
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedMeta = const VerificationMeta(
    'updated',
  );
  @override
  late final GeneratedColumn<int> updated = GeneratedColumn<int>(
    'updated',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedMeta = const VerificationMeta(
    'deleted',
  );
  @override
  late final GeneratedColumn<bool> deleted = GeneratedColumn<bool>(
    'deleted',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("deleted" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _groupKeyMeta = const VerificationMeta(
    'groupKey',
  );
  @override
  late final GeneratedColumn<String> groupKey = GeneratedColumn<String>(
    'group_key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _dateKeyMeta = const VerificationMeta(
    'dateKey',
  );
  @override
  late final GeneratedColumn<String> dateKey = GeneratedColumn<String>(
    'date_key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _archiveFilesMeta = const VerificationMeta(
    'archiveFiles',
  );
  @override
  late final GeneratedColumn<String> archiveFiles = GeneratedColumn<String>(
    'archive_files',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    kind,
    parent,
    status,
    payload,
    updated,
    deleted,
    groupKey,
    dateKey,
    archiveFiles,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'records';
  @override
  VerificationContext validateIntegrity(
    Insertable<StoredRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('parent')) {
      context.handle(
        _parentMeta,
        parent.isAcceptableOrUnknown(data['parent']!, _parentMeta),
      );
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('updated')) {
      context.handle(
        _updatedMeta,
        updated.isAcceptableOrUnknown(data['updated']!, _updatedMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedMeta);
    }
    if (data.containsKey('deleted')) {
      context.handle(
        _deletedMeta,
        deleted.isAcceptableOrUnknown(data['deleted']!, _deletedMeta),
      );
    }
    if (data.containsKey('group_key')) {
      context.handle(
        _groupKeyMeta,
        groupKey.isAcceptableOrUnknown(data['group_key']!, _groupKeyMeta),
      );
    }
    if (data.containsKey('date_key')) {
      context.handle(
        _dateKeyMeta,
        dateKey.isAcceptableOrUnknown(data['date_key']!, _dateKeyMeta),
      );
    }
    if (data.containsKey('archive_files')) {
      context.handle(
        _archiveFilesMeta,
        archiveFiles.isAcceptableOrUnknown(
          data['archive_files']!,
          _archiveFilesMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  StoredRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StoredRecord(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      parent: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}parent'],
      ),
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      updated: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated'],
      )!,
      deleted: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}deleted'],
      )!,
      groupKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}group_key'],
      ),
      dateKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}date_key'],
      ),
      archiveFiles: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}archive_files'],
      )!,
    );
  }

  @override
  $RecordsTable createAlias(String alias) {
    return $RecordsTable(attachedDatabase, alias);
  }
}

class StoredRecord extends DataClass implements Insertable<StoredRecord> {
  final String id;
  final String kind;
  final String? parent;
  final String status;
  final String payload;
  final int updated;
  final bool deleted;
  final String? groupKey;
  final String? dateKey;
  final String archiveFiles;
  const StoredRecord({
    required this.id,
    required this.kind,
    this.parent,
    required this.status,
    required this.payload,
    required this.updated,
    required this.deleted,
    this.groupKey,
    this.dateKey,
    required this.archiveFiles,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['kind'] = Variable<String>(kind);
    if (!nullToAbsent || parent != null) {
      map['parent'] = Variable<String>(parent);
    }
    map['status'] = Variable<String>(status);
    map['payload'] = Variable<String>(payload);
    map['updated'] = Variable<int>(updated);
    map['deleted'] = Variable<bool>(deleted);
    if (!nullToAbsent || groupKey != null) {
      map['group_key'] = Variable<String>(groupKey);
    }
    if (!nullToAbsent || dateKey != null) {
      map['date_key'] = Variable<String>(dateKey);
    }
    map['archive_files'] = Variable<String>(archiveFiles);
    return map;
  }

  RecordsCompanion toCompanion(bool nullToAbsent) {
    return RecordsCompanion(
      id: Value(id),
      kind: Value(kind),
      parent: parent == null && nullToAbsent
          ? const Value.absent()
          : Value(parent),
      status: Value(status),
      payload: Value(payload),
      updated: Value(updated),
      deleted: Value(deleted),
      groupKey: groupKey == null && nullToAbsent
          ? const Value.absent()
          : Value(groupKey),
      dateKey: dateKey == null && nullToAbsent
          ? const Value.absent()
          : Value(dateKey),
      archiveFiles: Value(archiveFiles),
    );
  }

  factory StoredRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StoredRecord(
      id: serializer.fromJson<String>(json['id']),
      kind: serializer.fromJson<String>(json['kind']),
      parent: serializer.fromJson<String?>(json['parent']),
      status: serializer.fromJson<String>(json['status']),
      payload: serializer.fromJson<String>(json['payload']),
      updated: serializer.fromJson<int>(json['updated']),
      deleted: serializer.fromJson<bool>(json['deleted']),
      groupKey: serializer.fromJson<String?>(json['groupKey']),
      dateKey: serializer.fromJson<String?>(json['dateKey']),
      archiveFiles: serializer.fromJson<String>(json['archiveFiles']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'kind': serializer.toJson<String>(kind),
      'parent': serializer.toJson<String?>(parent),
      'status': serializer.toJson<String>(status),
      'payload': serializer.toJson<String>(payload),
      'updated': serializer.toJson<int>(updated),
      'deleted': serializer.toJson<bool>(deleted),
      'groupKey': serializer.toJson<String?>(groupKey),
      'dateKey': serializer.toJson<String?>(dateKey),
      'archiveFiles': serializer.toJson<String>(archiveFiles),
    };
  }

  StoredRecord copyWith({
    String? id,
    String? kind,
    Value<String?> parent = const Value.absent(),
    String? status,
    String? payload,
    int? updated,
    bool? deleted,
    Value<String?> groupKey = const Value.absent(),
    Value<String?> dateKey = const Value.absent(),
    String? archiveFiles,
  }) => StoredRecord(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    parent: parent.present ? parent.value : this.parent,
    status: status ?? this.status,
    payload: payload ?? this.payload,
    updated: updated ?? this.updated,
    deleted: deleted ?? this.deleted,
    groupKey: groupKey.present ? groupKey.value : this.groupKey,
    dateKey: dateKey.present ? dateKey.value : this.dateKey,
    archiveFiles: archiveFiles ?? this.archiveFiles,
  );
  StoredRecord copyWithCompanion(RecordsCompanion data) {
    return StoredRecord(
      id: data.id.present ? data.id.value : this.id,
      kind: data.kind.present ? data.kind.value : this.kind,
      parent: data.parent.present ? data.parent.value : this.parent,
      status: data.status.present ? data.status.value : this.status,
      payload: data.payload.present ? data.payload.value : this.payload,
      updated: data.updated.present ? data.updated.value : this.updated,
      deleted: data.deleted.present ? data.deleted.value : this.deleted,
      groupKey: data.groupKey.present ? data.groupKey.value : this.groupKey,
      dateKey: data.dateKey.present ? data.dateKey.value : this.dateKey,
      archiveFiles: data.archiveFiles.present
          ? data.archiveFiles.value
          : this.archiveFiles,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StoredRecord(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('parent: $parent, ')
          ..write('status: $status, ')
          ..write('payload: $payload, ')
          ..write('updated: $updated, ')
          ..write('deleted: $deleted, ')
          ..write('groupKey: $groupKey, ')
          ..write('dateKey: $dateKey, ')
          ..write('archiveFiles: $archiveFiles')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    parent,
    status,
    payload,
    updated,
    deleted,
    groupKey,
    dateKey,
    archiveFiles,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StoredRecord &&
          other.id == this.id &&
          other.kind == this.kind &&
          other.parent == this.parent &&
          other.status == this.status &&
          other.payload == this.payload &&
          other.updated == this.updated &&
          other.deleted == this.deleted &&
          other.groupKey == this.groupKey &&
          other.dateKey == this.dateKey &&
          other.archiveFiles == this.archiveFiles);
}

class RecordsCompanion extends UpdateCompanion<StoredRecord> {
  final Value<String> id;
  final Value<String> kind;
  final Value<String?> parent;
  final Value<String> status;
  final Value<String> payload;
  final Value<int> updated;
  final Value<bool> deleted;
  final Value<String?> groupKey;
  final Value<String?> dateKey;
  final Value<String> archiveFiles;
  final Value<int> rowid;
  const RecordsCompanion({
    this.id = const Value.absent(),
    this.kind = const Value.absent(),
    this.parent = const Value.absent(),
    this.status = const Value.absent(),
    this.payload = const Value.absent(),
    this.updated = const Value.absent(),
    this.deleted = const Value.absent(),
    this.groupKey = const Value.absent(),
    this.dateKey = const Value.absent(),
    this.archiveFiles = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RecordsCompanion.insert({
    required String id,
    required String kind,
    this.parent = const Value.absent(),
    this.status = const Value.absent(),
    required String payload,
    required int updated,
    this.deleted = const Value.absent(),
    this.groupKey = const Value.absent(),
    this.dateKey = const Value.absent(),
    this.archiveFiles = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       kind = Value(kind),
       payload = Value(payload),
       updated = Value(updated);
  static Insertable<StoredRecord> custom({
    Expression<String>? id,
    Expression<String>? kind,
    Expression<String>? parent,
    Expression<String>? status,
    Expression<String>? payload,
    Expression<int>? updated,
    Expression<bool>? deleted,
    Expression<String>? groupKey,
    Expression<String>? dateKey,
    Expression<String>? archiveFiles,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (kind != null) 'kind': kind,
      if (parent != null) 'parent': parent,
      if (status != null) 'status': status,
      if (payload != null) 'payload': payload,
      if (updated != null) 'updated': updated,
      if (deleted != null) 'deleted': deleted,
      if (groupKey != null) 'group_key': groupKey,
      if (dateKey != null) 'date_key': dateKey,
      if (archiveFiles != null) 'archive_files': archiveFiles,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RecordsCompanion copyWith({
    Value<String>? id,
    Value<String>? kind,
    Value<String?>? parent,
    Value<String>? status,
    Value<String>? payload,
    Value<int>? updated,
    Value<bool>? deleted,
    Value<String?>? groupKey,
    Value<String?>? dateKey,
    Value<String>? archiveFiles,
    Value<int>? rowid,
  }) {
    return RecordsCompanion(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      parent: parent ?? this.parent,
      status: status ?? this.status,
      payload: payload ?? this.payload,
      updated: updated ?? this.updated,
      deleted: deleted ?? this.deleted,
      groupKey: groupKey ?? this.groupKey,
      dateKey: dateKey ?? this.dateKey,
      archiveFiles: archiveFiles ?? this.archiveFiles,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (parent.present) {
      map['parent'] = Variable<String>(parent.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (updated.present) {
      map['updated'] = Variable<int>(updated.value);
    }
    if (deleted.present) {
      map['deleted'] = Variable<bool>(deleted.value);
    }
    if (groupKey.present) {
      map['group_key'] = Variable<String>(groupKey.value);
    }
    if (dateKey.present) {
      map['date_key'] = Variable<String>(dateKey.value);
    }
    if (archiveFiles.present) {
      map['archive_files'] = Variable<String>(archiveFiles.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RecordsCompanion(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('parent: $parent, ')
          ..write('status: $status, ')
          ..write('payload: $payload, ')
          ..write('updated: $updated, ')
          ..write('deleted: $deleted, ')
          ..write('groupKey: $groupKey, ')
          ..write('dateKey: $dateKey, ')
          ..write('archiveFiles: $archiveFiles, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $RecordsTable records = $RecordsTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [records];
}

typedef $$RecordsTableCreateCompanionBuilder = RecordsCompanion Function({
  required String id,
  required String kind,
  Value<String?> parent,
  Value<String> status,
  required String payload,
  required int updated,
  Value<bool> deleted,
  Value<String?> groupKey,
  Value<String?> dateKey,
  Value<String> archiveFiles,
  Value<int> rowid,
});
typedef $$RecordsTableUpdateCompanionBuilder = RecordsCompanion Function({
  Value<String> id,
  Value<String> kind,
  Value<String?> parent,
  Value<String> status,
  Value<String> payload,
  Value<int> updated,
  Value<bool> deleted,
  Value<String?> groupKey,
  Value<String?> dateKey,
  Value<String> archiveFiles,
  Value<int> rowid,
});

final class $$RecordsTableReferences
    extends BaseReferences<_$AppDatabase, $RecordsTable, StoredRecord> {
  $$RecordsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $RecordsTable _parentTable(_$AppDatabase db) =>
      db.records.createAlias('records__parent__records__id');

  $$RecordsTableProcessedTableManager? get parent {
    final $_column = $_itemColumn<String>('parent');
    if ($_column == null) return null;
    final manager = $$RecordsTableTableManager(
      $_db,
      $_db.records,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_parentTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$RecordsTableFilterComposer
    extends Composer<_$AppDatabase, $RecordsTable> {
  $$RecordsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updated => $composableBuilder(
    column: $table.updated,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get deleted => $composableBuilder(
    column: $table.deleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get groupKey => $composableBuilder(
    column: $table.groupKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dateKey => $composableBuilder(
    column: $table.dateKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get archiveFiles => $composableBuilder(
    column: $table.archiveFiles,
    builder: (column) => ColumnFilters(column),
  );

  $$RecordsTableFilterComposer get parent {
    final $$RecordsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.parent,
      referencedTable: $db.records,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordsTableFilterComposer(
            $db: $db,
            $table: $db.records,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$RecordsTableOrderingComposer
    extends Composer<_$AppDatabase, $RecordsTable> {
  $$RecordsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updated => $composableBuilder(
    column: $table.updated,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get deleted => $composableBuilder(
    column: $table.deleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get groupKey => $composableBuilder(
    column: $table.groupKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dateKey => $composableBuilder(
    column: $table.dateKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get archiveFiles => $composableBuilder(
    column: $table.archiveFiles,
    builder: (column) => ColumnOrderings(column),
  );

  $$RecordsTableOrderingComposer get parent {
    final $$RecordsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.parent,
      referencedTable: $db.records,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordsTableOrderingComposer(
            $db: $db,
            $table: $db.records,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$RecordsTableAnnotationComposer
    extends Composer<_$AppDatabase, $RecordsTable> {
  $$RecordsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<int> get updated =>
      $composableBuilder(column: $table.updated, builder: (column) => column);

  GeneratedColumn<bool> get deleted =>
      $composableBuilder(column: $table.deleted, builder: (column) => column);

  GeneratedColumn<String> get groupKey =>
      $composableBuilder(column: $table.groupKey, builder: (column) => column);

  GeneratedColumn<String> get dateKey =>
      $composableBuilder(column: $table.dateKey, builder: (column) => column);

  GeneratedColumn<String> get archiveFiles => $composableBuilder(
    column: $table.archiveFiles,
    builder: (column) => column,
  );

  $$RecordsTableAnnotationComposer get parent {
    final $$RecordsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.parent,
      referencedTable: $db.records,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordsTableAnnotationComposer(
            $db: $db,
            $table: $db.records,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$RecordsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $RecordsTable,
          StoredRecord,
          $$RecordsTableFilterComposer,
          $$RecordsTableOrderingComposer,
          $$RecordsTableAnnotationComposer,
          $$RecordsTableCreateCompanionBuilder,
          $$RecordsTableUpdateCompanionBuilder,
          (StoredRecord, $$RecordsTableReferences),
          StoredRecord,
          PrefetchHooks Function({bool parent})
        > {
  $$RecordsTableTableManager(_$AppDatabase db, $RecordsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RecordsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RecordsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RecordsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String?> parent = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<int> updated = const Value.absent(),
                Value<bool> deleted = const Value.absent(),
                Value<String?> groupKey = const Value.absent(),
                Value<String?> dateKey = const Value.absent(),
                Value<String> archiveFiles = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RecordsCompanion(
                id: id,
                kind: kind,
                parent: parent,
                status: status,
                payload: payload,
                updated: updated,
                deleted: deleted,
                groupKey: groupKey,
                dateKey: dateKey,
                archiveFiles: archiveFiles,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String kind,
                Value<String?> parent = const Value.absent(),
                Value<String> status = const Value.absent(),
                required String payload,
                required int updated,
                Value<bool> deleted = const Value.absent(),
                Value<String?> groupKey = const Value.absent(),
                Value<String?> dateKey = const Value.absent(),
                Value<String> archiveFiles = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RecordsCompanion.insert(
                id: id,
                kind: kind,
                parent: parent,
                status: status,
                payload: payload,
                updated: updated,
                deleted: deleted,
                groupKey: groupKey,
                dateKey: dateKey,
                archiveFiles: archiveFiles,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$RecordsTable, StoredRecord>(table),
                  $$RecordsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({parent = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (parent) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.parent,
                        referencedTable: $$RecordsTableReferences._parentTable(
                          db,
                        ),
                        referencedColumn: $$RecordsTableReferences
                            ._parentTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$RecordsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $RecordsTable,
      StoredRecord,
      $$RecordsTableFilterComposer,
      $$RecordsTableOrderingComposer,
      $$RecordsTableAnnotationComposer,
      $$RecordsTableCreateCompanionBuilder,
      $$RecordsTableUpdateCompanionBuilder,
      (StoredRecord, $$RecordsTableReferences),
      StoredRecord,
      PrefetchHooks Function({bool parent})
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$RecordsTableTableManager get records =>
      $$RecordsTableTableManager(_db, _db.records);
}
