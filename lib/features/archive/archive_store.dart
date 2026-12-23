import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../core/model.dart';
import '../../data/database.dart';

const archiveChunkBytes = 4 * 1024 * 1024;
const archiveBucket = 'tamareeni-archive';
const privateAccountEmail = String.fromEnvironment(
  'TAMAREENI_OWNER_EMAIL',
  defaultValue: bool.fromEnvironment('dart.vm.product')
      ? ''
      : 'owner@example.invalid',
);

class ArchiveDigestSink implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

/// A durable local journal. Acknowledging a server upload never deletes history
/// or retained media. Auth tokens and verification codes never enter this store.
class ArchiveStore {
  final AppDatabase db;
  final Directory root;
  ArchiveStore(this.db, this.root);

  Future<List<Json>> query(String sql, [List<Object> args = const []]) async =>
      (await db
              .customSelect(
                sql,
                variables: args
                    .map<Variable>(
                      (v) => v is int
                          ? Variable<int>(v)
                          : Variable<String>(v as String),
                    )
                    .toList(),
              )
              .get())
          .map((r) => r.data)
          .toList();
  Future<void> write(String sql, [List<Object?> args = const []]) =>
      db.customStatement(sql, args);
  Future<String?> meta(String key) async {
    final rows = await query('SELECT value FROM archive_meta WHERE key=?', [
      key,
    ]);
    return rows.isEmpty ? null : rows.single['value'] as String;
  }

  Future<void> setMeta(String key, String value) => write(
    'INSERT OR REPLACE INTO archive_meta(key,value) VALUES(?,?)',
    [key, value],
  );
  Future<String> deviceId() async => (await meta('device_id'))!;

  Future<void> rememberVerifiedUser(String uid, String email) async {
    if (email.trim().toLowerCase() != privateAccountEmail || uid.isEmpty) {
      throw const FormatException('هذا الحساب غير مسموح له بالدخول.');
    }
    await db.transaction(() async {
      await setMeta('access_uid', uid);
      await setMeta('access_email', privateAccountEmail);
      await setMeta('access_verified', '1');
    });
  }

  Future<String?> cachedUser() async {
    if (await meta('access_verified') != '1' ||
        await meta('access_email') != privateAccountEmail) {
      return null;
    }
    return meta('access_uid');
  }

  Future<void> lock() => setMeta('access_verified', '0');

  bool validPath(String path) =>
      RegExp(
        r'^(photos|labels|exports)/[A-Za-z0-9_-][A-Za-z0-9_.-]*\.(jpg|jpeg|png|tamareeni|json|csv)$',
      ).hasMatch(path) &&
      !p.posix.split(path).any((v) => v == '..' || v == '.');
  File chunkFile(String hash) {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) {
      throw const FormatException('بصمة ملف غير صالحة.');
    }
    return File(p.join(root.path, 'archive-objects', '$hash.bin'));
  }

  Future<String?> captureFile(String relative) async {
    if (!validPath(relative)) {
      throw const FormatException('مسار ملف الأرشيف غير صالح.');
    }
    final file = File(p.join(root.path, p.fromUri(relative)));
    final known = await query('SELECT * FROM archive_paths WHERE path=?', [
      relative,
    ]);
    if (!await file.exists()) {
      return known.isEmpty ? null : known.single['hash'] as String;
    }
    final canonical = await file.resolveSymbolicLinks();
    final canonicalRoot = await root.resolveSymbolicLinks();
    if (!p.isWithin(canonicalRoot, canonical)) {
      throw const FormatException('الملف خارج بيانات التطبيق.');
    }
    final stat = await file.stat();
    if (known.isNotEmpty &&
        known.single['source_bytes'] == stat.size &&
        known.single['modified_ms'] == stat.modified.millisecondsSinceEpoch) {
      return known.single['hash'] as String;
    }
    final sink = ArchiveDigestSink();
    final digest = sha256.startChunkedConversion(sink);
    final parts = <Json>[];
    final folder = Directory(p.join(root.path, 'archive-objects'));
    await folder.create(recursive: true);
    final input = await file.open();
    try {
      while (true) {
        final bytes = await input.read(archiveChunkBytes);
        if (bytes.isEmpty) break;
        digest.add(bytes);
        final hash = sha256.convert(bytes).toString();
        final target = chunkFile(hash);
        if (!await target.exists()) {
          // Atomic publication; a crash cannot leave a truncated named object.
          final stage = await File(
            p.join(
              folder.path,
              '.$hash.${DateTime.now().microsecondsSinceEpoch}.tmp',
            ),
          ).create(exclusive: true);
          await stage.writeAsBytes(bytes, flush: true);
          try {
            await stage.rename(target.path);
          } catch (_) {
            if (!await target.exists() ||
                (await sha256.bind(target.openRead()).first).toString() !=
                    hash) {
              rethrow;
            }
            await stage.delete();
          }
        }
        await write(
          'INSERT OR IGNORE INTO archive_chunks(hash,bytes) VALUES(?,?)',
          [hash, bytes.length],
        );
        parts.add({'hash': hash, 'bytes': bytes.length});
      }
    } finally {
      await input.close();
      digest.close();
    }
    final after = await file.stat();
    if (after.size != stat.size || after.modified != stat.modified) {
      throw const FileSystemException('تغير الملف أثناء حفظه؛ أعد المحاولة.');
    }
    final hash = sink.value!.toString();
    final mime = relative.endsWith('.tamareeni')
        ? 'application/zip'
        : relative.endsWith('.json')
        ? 'application/json'
        : relative.endsWith('.csv')
        ? 'text/csv'
        : relative.endsWith('.png')
        ? 'image/png'
        : 'image/jpeg';
    await db.transaction(() async {
      await write(
        'INSERT OR IGNORE INTO archive_files(hash,bytes,mime,parts) VALUES(?,?,?,?)',
        [hash, stat.size, mime, jsonEncode(parts)],
      );
      await write(
        'INSERT OR REPLACE INTO archive_paths(path,hash,source_bytes,modified_ms) VALUES(?,?,?,?)',
        [relative, hash, stat.size, stat.modified.millisecondsSinceEpoch],
      );
      await write(
        'INSERT OR IGNORE INTO archive_file_links(path,hash,captured_ms) VALUES(?,?,?)',
        [relative, hash, DateTime.now().millisecondsSinceEpoch],
      );
    });
    return hash;
  }

  Future<Json> captureReferences(Json body) async {
    final names = <String>{};
    void walk(dynamic v) {
      if (v is String && validPath(v)) {
        names.add(v);
        if (v.startsWith('photos/') &&
            v.endsWith('.jpg') &&
            !v.endsWith('_thumb.jpg')) {
          names.add(v.replaceFirst('.jpg', '_thumb.jpg'));
        }
      } else if (v is Map) {
        for (final child in v.values) {
          walk(child);
        }
      } else if (v is List) {
        for (final child in v) {
          walk(child);
        }
      }
    }

    walk(body);
    final files = <String, String>{}, missing = <String>[];
    for (final name in names) {
      final hash = await captureFile(name);
      if (hash != null) {
        files[name] = hash;
      } else if (!name.endsWith('_thumb.jpg')) {
        missing.add(name);
      }
    }
    return {'files': files, 'missing': missing};
  }

  Future<void> scanFiles() async {
    for (final name in ['photos', 'labels', 'exports']) {
      final folder = Directory(p.join(root.path, name));
      if (!await folder.exists()) continue;
      await for (final entity in folder.list(followLinks: false)) {
        if (entity is File) {
          final relative = p
              .relative(entity.path, from: root.path)
              .replaceAll('\\', '/');
          if (validPath(relative)) await captureFile(relative);
        }
      }
    }
  }

  Future<void> bootstrap() async {
    if (await meta('baseline_complete') == '1') return;
    await scanFiles();
    final rows = await db.select(db.records).get();
    for (final row in rows) {
      final refs = jsonEncode(
        await captureReferences(jsonDecode(row.payload) as Json),
      );
      await write('UPDATE records SET archive_files=? WHERE id=?', [
        refs,
        row.id,
      ]);
    }
    await db.transaction(() async {
      await write(
        '''INSERT INTO archive_outbox(record_id,kind,parent,status,payload,updated,deleted,group_key,date_key,files,operation)
        SELECT r.id,r.kind,r.parent,r.status,r.payload,r.updated,r.deleted,r.group_key,r.date_key,r.archive_files,'baseline'
        FROM records r WHERE NOT EXISTS(SELECT 1 FROM archive_outbox a WHERE a.record_id=r.id)''',
      );
      await setMeta('baseline_complete', '1');
    });
  }

  Future<bool> acquireLease(String token) => db.transaction(() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final expiry = int.tryParse(await meta('lease_until') ?? '') ?? 0;
    if (expiry > now &&
        expiry <= now + 120000 &&
        await meta('lease_owner') != token) {
      return false;
    }
    await setMeta('lease_owner', token);
    await setMeta('lease_until', '${now + 120000}');
    return true;
  });
  Future<void> renewLease(String token) async {
    if (await meta('lease_owner') == token) {
      await setMeta(
        'lease_until',
        '${DateTime.now().millisecondsSinceEpoch + 120000}',
      );
    }
  }

  Future<void> releaseLease(String token) async {
    if (await meta('lease_owner') == token) await setMeta('lease_until', '0');
  }

  Future<Json> counts(String uid) async {
    Future<int> count(String table) async =>
        (await query(
              'SELECT count(*) AS n FROM $table WHERE uploaded_user<>?',
              [uid],
            )).single['n']
            as int;
    return {
      'events': await count('archive_outbox'),
      'chunks': await count('archive_chunks'),
      'files': await count('archive_files'),
      'links': await count('archive_file_links'),
    };
  }

  Future<int> missingReferences() async {
    var last = int.tryParse(await meta('missing_sequence') ?? '') ?? 0;
    final names = (jsonDecode(await meta('missing_paths') ?? '[]') as List)
        .cast<String>()
        .toSet();
    while (true) {
      final rows = await query(
        'SELECT sequence,files FROM archive_outbox WHERE sequence>? ORDER BY sequence LIMIT 500',
        [last],
      );
      if (rows.isEmpty) break;
      for (final row in rows) {
        final refs = jsonDecode(row['files'] as String) as Json;
        names.addAll((refs['missing'] as List? ?? []).cast<String>());
        last = row['sequence'] as int;
      }
    }
    for (final name in names.toList()) {
      if ((await query('SELECT 1 FROM archive_paths WHERE path=?', [
        name,
      ])).isNotEmpty) {
        names.remove(name);
      }
    }
    await db.transaction(() async {
      await setMeta('missing_paths', jsonEncode(names.toList()..sort()));
      await setMeta('missing_sequence', '$last');
    });
    return names.length;
  }
}
