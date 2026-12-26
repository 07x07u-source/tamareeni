import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tamareeni/core/model.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/features/backup/backup_service.dart';
import 'package:tamareeni/features/archive/archive_sync.dart';
import 'package:tamareeni/features/cloud/cloud_service.dart';

class ArchiveCloudFixture extends CloudService {
  final SupabaseClient api;
  bool allowed = true;
  ArchiveCloudFixture(super.backup, this.api) {
    accessGranted = true;
  }
  @override
  bool get signedIn => allowed;
  @override
  String get owner => '11111111-1111-4111-8111-111111111111';
  @override
  SupabaseClient get client => api;
}

void main() {
  late Directory root;
  late AppDatabase db;
  late Repository repo;
  late SupabaseClient client;
  late ArchiveCloudFixture cloud;
  late ArchiveSync sync;
  final calls = <http.Request>[];
  late Future<http.Response> Function(http.Request) handle;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('tamareeni_sync_');
    db = AppDatabase(NativeDatabase.memory());
    repo = Repository(db, archiveRoot: root);
    calls.clear();
    handle = (r) async {
      if (r.url.path.endsWith('/archive_commit')) {
        final payload = jsonDecode(r.body) as Json;
        return http.Response(
          jsonEncode({'accepted': (payload['p_rows'] as List).length}),
          200,
        );
      }
      return http.Response('{"Key":"test-upload","Id":"test-id"}', 200);
    };
    client = SupabaseClient(
      'https://example.supabase.co',
      'public-test',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((r) async {
        calls.add(r);
        final response = await handle(r);
        return http.Response.bytes(
          response.bodyBytes,
          response.statusCode,
          headers: {'content-type': 'application/json'},
          request: r,
        );
      }),
    );
    cloud = ArchiveCloudFixture(BackupService(repo, root), client);
    sync = ArchiveSync(repo.archive!, cloud);
  });
  tearDown(() async {
    sync.dispose();
    cloud.dispose();
    await client.dispose();
    await db.close();
    await root.delete(recursive: true);
  });
  test('PPL snapshot sync acknowledges exact event IDs and drains concurrent edits', () async {
    tz.initializeTimeZones();
    await repo.seed();
    final id = await repo.start((await repo.read()).days.first);
    final seen = <String>{};
    var changed = false;
    final effects = <Json>[];
    handle = (r) async {
      final batch = jsonDecode(r.body) as Json;
      final rows = maps(batch['p_rows']);
      for (final row in rows) {
        final event = jsonDecode(row['body']) as Json;
        expect(seen.add(event['event']), isTrue);
        if (event['record']['record_id'] == id) {
          effects.add(jsonDecode(event['record']['payload']));
        }
      }
      if (!changed) {
        changed = true;
        await repo.change(id, (s) => s['exerciseIndex'] = 2);
      }
      return http.Response(jsonEncode({'accepted': rows.length}), 200);
    };
    await sync.sync();
    expect(sync.error, isNull);
    expect(effects.length, 2);
    expect(effects.first['templateId'], pplTemplate);
    expect(effects.last['exerciseIndex'], 2);
    final n = calls.length;
    await sync.sync();
    expect(calls.length, n);
  });

  test('media precedes its manifest, links and complete event; success retains local history', () async {
    final file = File('${root.path}/photos/p.jpg');
    await file.parent.create();
    await file.writeAsBytes([1, 2, 3]);
    await repo.put('photo', {
      'id': 'p',
      'file': 'photos/p.jpg',
      'note': 'تقدم',
    });
    await sync.sync();
    expect(sync.error, isNull);
    expect(sync.pending.values.every((v) => v == 0), true);
    expect(sync.lastSync, isNotNull);
    final rpc = calls
        .where((r) => r.url.path.endsWith('/archive_commit'))
        .map((r) => jsonDecode(r.body) as Json)
        .toList();
    expect(rpc.map((r) => r['p_kind']), ['file', 'link', 'event']);
    expect(
      calls.first.url.path,
      contains('/storage/v1/object/tamareeni-archive/'),
    );
    final event = (rpc.last['p_rows'] as List).first as Json;
    expect(
      event['sha256'],
      sha256.convert(utf8.encode(event['body'] as String)).toString(),
    );
    final frame = jsonDecode(event['body'] as String) as Json;
    expect(jsonDecode(frame['record']['payload'] as String)['note'], 'تقدم');
    expect(
      (await repo.archive!.query('SELECT * FROM archive_outbox')).isNotEmpty,
      true,
    );
    calls.clear();
    await sync.sync();
    expect(calls, isEmpty);
  });
  test(
    'failed batches remain pending and retry without losing older edits',
    () async {
      await repo.put('settings', {'id': 'one', 'value': 1});
      await repo.put('settings', {'id': 'one', 'value': 2});
      final ok = handle;
      handle = (r) async =>
          http.Response('{"message":"offline","code":"42501"}', 403);
      await sync.sync();
      expect(sync.error, isNotNull);
      expect(sync.pending['events'], 2);
      expect(sync.lastSync, isNull);
      handle = ok;
      await sync.sync();
      expect(sync.error, isNull);
      expect(sync.pending['events'], 0);
      expect(
        (await repo.archive!.query('SELECT * FROM archive_outbox')).length,
        2,
      );
    },
  );
  test('incomplete server acknowledgements do not mark events saved', () async {
    await repo.put('timer', {'id': 'timer', 'remaining': 10});
    handle = (r) async => http.Response('{"accepted":0}', 200);
    await sync.sync();
    expect(sync.error, isNotNull);
    expect(sync.pending['events'], 1);
    expect(sync.lastSync, isNull);
  });
  test('lock during upload and an active background lease prevent acknowledgements', () async {
    await repo.put('settings', {'id': 'one'});
    expect(await repo.archive!.acquireLease('background'), true);
    await sync.sync();
    expect(calls, isEmpty);
    await repo.archive!.releaseLease('background');
    handle = (r) async {
      cloud.allowed = false;
      return http.Response('{"accepted":1}', 200);
    };
    await sync.sync();
    expect(sync.error, isNotNull);
    expect((await repo.archive!.counts(cloud.owner))['events'], 1);
    calls.clear();
    await sync.sync();
    expect(calls, isEmpty);
  });
  test('a chunk uploaded before a crash is verified before acknowledging the retry', () async {
    final file = File('${root.path}/photos/retry.jpg');
    await file.parent.create();
    await file.writeAsBytes([1, 2, 3]);
    await repo.put('photo', {'id': 'retry', 'file': 'photos/retry.jpg'});
    final ok = handle;
    handle = (r) async {
      if (r.url.path.contains('/storage/v1/object/')) {
        if (r.method == 'GET') return http.Response.bytes([1, 2, 3], 200);
        return http.Response(
          '{"statusCode":409,"error":"Duplicate","message":"The resource already exists"}',
          409,
        );
      }
      return ok(r);
    };
    await sync.sync();
    expect(sync.error, isNull);
    expect(sync.pending['chunks'], 0);
    expect(sync.pending['events'], 0);
    expect(
      calls.any(
        (r) => r.method == 'GET' && r.url.path.contains('/storage/v1/object/'),
      ),
      true,
    );
  });
}
