/// Deliberately uses SQLite features available in Android 8's system SQLite.
/// Notification actions write through the same triggers as Drift; no JSON1 or
/// modern UPSERT syntax is required by these triggers.
const archiveSchema = <String>[
  '''CREATE TABLE IF NOT EXISTS archive_meta (
    key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)''',
  '''INSERT OR IGNORE INTO archive_meta(key,value)
    VALUES('device_id',lower(hex(randomblob(16))))''',
  '''CREATE TABLE IF NOT EXISTS archive_outbox (
    sequence INTEGER PRIMARY KEY AUTOINCREMENT,
    event_id TEXT NOT NULL UNIQUE DEFAULT (lower(hex(randomblob(16)))),
    record_id TEXT NOT NULL, kind TEXT NOT NULL, parent TEXT,
    status TEXT NOT NULL, payload TEXT NOT NULL, updated INTEGER NOT NULL,
    deleted INTEGER NOT NULL, group_key TEXT, date_key TEXT,
    files TEXT NOT NULL DEFAULT '{}', operation TEXT NOT NULL,
    captured_ms INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER)*1000),
    uploaded_user TEXT NOT NULL DEFAULT '')''',
  'CREATE INDEX IF NOT EXISTS archive_pending ON archive_outbox(uploaded_user,sequence)',
  'CREATE INDEX IF NOT EXISTS archive_record_history ON archive_outbox(record_id,sequence)',
  '''CREATE TABLE IF NOT EXISTS archive_chunks (
    hash TEXT PRIMARY KEY NOT NULL, bytes INTEGER NOT NULL,
    uploaded_user TEXT NOT NULL DEFAULT '')''',
  '''CREATE TABLE IF NOT EXISTS archive_files (
    hash TEXT PRIMARY KEY NOT NULL, bytes INTEGER NOT NULL, mime TEXT NOT NULL,
    parts TEXT NOT NULL, uploaded_user TEXT NOT NULL DEFAULT '')''',
  '''CREATE TABLE IF NOT EXISTS archive_paths (
    path TEXT PRIMARY KEY NOT NULL, hash TEXT NOT NULL,
    source_bytes INTEGER NOT NULL, modified_ms INTEGER NOT NULL)''',
  '''CREATE TABLE IF NOT EXISTS archive_file_links (
    path TEXT NOT NULL, hash TEXT NOT NULL, captured_ms INTEGER NOT NULL,
    uploaded_user TEXT NOT NULL DEFAULT '', PRIMARY KEY(path,hash))''',
  '''CREATE TRIGGER IF NOT EXISTS records_archive_insert AFTER INSERT ON records
    BEGIN INSERT INTO archive_outbox(record_id,kind,parent,status,payload,updated,
    deleted,group_key,date_key,files,operation) VALUES(NEW.id,NEW.kind,NEW.parent,
    NEW.status,NEW.payload,NEW.updated,NEW.deleted,NEW.group_key,NEW.date_key,
    NEW.archive_files,'put'); END''',
  '''CREATE TRIGGER IF NOT EXISTS records_archive_update AFTER UPDATE ON records
    WHEN NEW.kind IS NOT OLD.kind OR NEW.parent IS NOT OLD.parent OR
    NEW.status IS NOT OLD.status OR NEW.payload IS NOT OLD.payload OR
    NEW.updated IS NOT OLD.updated OR NEW.deleted IS NOT OLD.deleted OR
    NEW.group_key IS NOT OLD.group_key OR NEW.date_key IS NOT OLD.date_key OR
    NEW.archive_files IS NOT OLD.archive_files
    BEGIN INSERT INTO archive_outbox(record_id,kind,parent,status,payload,updated,
    deleted,group_key,date_key,files,operation) VALUES(NEW.id,NEW.kind,NEW.parent,
    NEW.status,NEW.payload,NEW.updated,NEW.deleted,NEW.group_key,NEW.date_key,
    NEW.archive_files,'put'); END''',
  '''CREATE TRIGGER IF NOT EXISTS records_archive_delete AFTER DELETE ON records
    BEGIN INSERT INTO archive_outbox(record_id,kind,parent,status,payload,updated,
    deleted,group_key,date_key,files,operation) VALUES(OLD.id,OLD.kind,OLD.parent,
    OLD.status,OLD.payload,OLD.updated,OLD.deleted,OLD.group_key,OLD.date_key,
    OLD.archive_files,'erase'); END''',
];
