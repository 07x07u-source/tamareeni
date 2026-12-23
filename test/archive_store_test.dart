import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/features/archive/archive_store.dart';

void main() {
  late Directory root;
  late AppDatabase db;
  late Repository repo;
  late ArchiveStore store;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('tamareeni_archive_');
    db = AppDatabase(NativeDatabase.memory());
    repo = Repository(db, archiveRoot: root);
    store = repo.archive!;
    await store.bootstrap();
  });
  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });

  test(
    'journal preserves original data, updates, tombstones and physical deletes',
    () async {
      await repo.put('settings', {
        'id': 'one',
        'value': 'before',
      }, updated: 100);
      await repo.put('settings', {'id': 'one', 'value': 'after'}, updated: 101);
      await repo.remove('one');
      await store.write("DELETE FROM records WHERE id='one'");
      final events = await store.query(
        'SELECT * FROM archive_outbox ORDER BY sequence',
      );
      expect(events.length, 4);
      expect(jsonDecode(events[0]['payload'] as String)['value'], 'before');
      expect(jsonDecode(events[1]['payload'] as String)['value'], 'after');
      expect(events[2]['deleted'], 1);
      expect(events[3]['operation'], 'erase');
      expect(events.map((e) => e['event_id']).toSet().length, 4);
    },
  );
  test('native-style SQLite update is captured atomically; rollback and identical writes add no events', () async {
    await repo.put('settings', {'id': 'one', 'value': 1}, updated: 100);
    await store.write('UPDATE records SET payload=?, updated=? WHERE id=?', [
      jsonEncode({'id': 'one', 'value': 2}),
      101,
      'one',
    ]);
    await store.write('UPDATE records SET payload=payload WHERE id=?', ['one']);
    expect((await store.query('SELECT * FROM archive_outbox')).length, 2);
    await expectLater(
      db.transaction(() async {
        await store.write('DELETE FROM records WHERE id=?', ['one']);
        throw StateError('rollback');
      }),
      throwsStateError,
    );
    expect((await store.query('SELECT * FROM archive_outbox')).length, 2);
    expect((await repo.get('one'))['value'], 2);
  });
  test(
    'large files retain verifiable chunks across overwrite, delete and retry',
    () async {
      final file = File('${root.path}/photos/progress.jpg');
      await file.parent.create();
      final bytes = List<int>.generate(archiveChunkBytes + 57, (i) => i % 251);
      await file.writeAsBytes(bytes, flush: true);
      final first = await store.captureFile('photos/progress.jpg');
      final manifest = (await store.query('SELECT * FROM archive_files'))
          .single;
      final parts = jsonDecode(manifest['parts'] as String) as List;
      expect(parts.length, 2);
      expect(first, sha256.convert(bytes).toString());
      final restored = <int>[];
      for (final part in parts) {
        restored.addAll(
          await store.chunkFile(part['hash'] as String).readAsBytes(),
        );
      }
      expect(sha256.convert(restored).toString(), first);
      await file.writeAsBytes([1, 2, 3], flush: true);
      final second = await store.captureFile('photos/progress.jpg');
      expect(second, isNot(first));
      await file.delete();
      expect(await store.captureFile('photos/progress.jpg'), second);
      expect((await store.query('SELECT * FROM archive_files')).length, 2);
      expect((await store.query('SELECT * FROM archive_file_links')).length, 2);
    },
  );
  test('photo deletion keeps the original bytes and reports missing historical references', () async {
    final file = File('${root.path}/photos/p.jpg');
    await file.parent.create();
    await file.writeAsBytes([1, 2, 3]);
    await repo.put('photo', {'id': 'p', 'file': 'photos/p.jpg'});
    await file.delete();
    await repo.remove('p');
    final events = await store.query(
      'SELECT files FROM archive_outbox ORDER BY sequence',
    );
    expect(
      jsonDecode(events.last['files'] as String)['files']['photos/p.jpg'],
      isNotNull,
    );
    final refs = await store.captureReferences({'file': 'photos/old.jpg'});
    expect(refs['missing'], ['photos/old.jpg']);
    expect(await store.captureReferences({'file': '../../private.key'}), {
      'files': {},
      'missing': [],
    });
  });
  test('baseline retains unreferenced exports, remains idempotent and survives reopening', () async {
    final file = File('${root.path}/exports/recovery.tamareeni');
    await file.parent.create();
    await file.writeAsBytes([5, 6]);
    await store.setMeta('baseline_complete', '0');
    await repo.put('timer', {'id': 'timer', 'remaining': 99});
    await store.bootstrap();
    final id = await store.deviceId();
    final count = (await store.query('SELECT * FROM archive_outbox')).length;
    await ArchiveStore(db, root).bootstrap();
    expect(await store.deviceId(), id);
    expect((await store.query('SELECT * FROM archive_outbox')).length, count);
    expect(
      (await store.query('SELECT * FROM archive_paths')).single['path'],
      'exports/recovery.tamareeni',
    );
  });
  test('acknowledgements keep history and another owner has a full pending journal', () async {
    await repo.put('settings', {'id': 'one'});
    await store.write("UPDATE archive_outbox SET uploaded_user='uid-one'");
    expect((await store.counts('uid-one'))['events'], 0);
    expect((await store.counts('uid-two'))['events'], 1);
    expect((await store.query('SELECT * FROM archive_outbox')).length, 1);
  });
  test('only the specified email can cache access and locking preserves all user data', () async {
    await expectLater(
      store.rememberVerifiedUser('uid', 'other@gmail.com'),
      throwsFormatException,
    );
    expect(await store.cachedUser(), isNull);
    await repo.put('settings', {'id': 'one'});
    await store.rememberVerifiedUser('uid', privateAccountEmail.toUpperCase());
    expect(await ArchiveStore(db, root).cachedUser(), 'uid');
    await store.lock();
    expect(await store.cachedUser(), isNull);
    expect((await repo.get('one'))['id'], 'one');
  });
  test('lease excludes another uploader, recovers stale clocks and releases only its owner', () async {
    expect(await store.acquireLease('first'), true);
    expect(await store.acquireLease('second'), false);
    await store.releaseLease('second');
    expect(await store.acquireLease('second'), false);
    await store.releaseLease('first');
    expect(await store.acquireLease('second'), true);
    await store.setMeta('lease_until', '1');
    expect(await store.acquireLease('third'), true);
    await store.setMeta(
      'lease_until',
      '${DateTime.now().millisecondsSinceEpoch + 99999999}',
    );
    expect(await store.acquireLease('fourth'), true);
  });
  test('archive paths reject traversal, nested directories, unrelated files and invalid hashes', () async {
    for (final name in [
      '../photos/a.jpg',
      'photos/../a.jpg',
      'photos/a/b.jpg',
      'auth/token.json',
      '/photos/a.jpg',
      'photos/a.exe',
    ]) {
      expect(store.validPath(name), false);
      await expectLater(store.captureFile(name), throwsFormatException);
    }
    expect(() => store.chunkFile('../key'), throwsFormatException);
  });
  test('disk restart preserves event identities, access proof and retained image objects', () async {
    final file = File('${root.path}/restart.sqlite');
    final first = AppDatabase(NativeDatabase(file));
    final firstRepo = Repository(first, archiveRoot: root);
    await firstRepo.archive!.bootstrap();
    await firstRepo.put('settings', {'id': 'restarted', 'value': 42});
    await firstRepo.archive!.rememberVerifiedUser('owner', privateAccountEmail);
    final device = await firstRepo.archive!.deviceId();
    final event = (await firstRepo.archive!.query(
      'SELECT event_id FROM archive_outbox',
    )).single['event_id'];
    await first.close();
    final second = AppDatabase(NativeDatabase(file));
    try {
      final reopened = Repository(second, archiveRoot: root);
      expect(await reopened.archive!.deviceId(), device);
      expect(await reopened.archive!.cachedUser(), 'owner');
      expect((await reopened.get('restarted'))['value'], 42);
      expect(
        (await reopened.archive!.query('SELECT event_id FROM archive_outbox'))
            .single['event_id'],
        event,
      );
      expect((await reopened.archive!.counts('owner'))['events'], 1);
    } finally {
      await second.close();
    }
  });
}
