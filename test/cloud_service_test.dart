import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tamareeni/core/model.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/features/backup/backup_service.dart';
import 'package:tamareeni/features/cloud/cloud_config.dart';
import 'package:tamareeni/features/cloud/cloud_service.dart';
import 'package:timezone/data/latest.dart' as tz;

const owner = '11111111-1111-4111-8111-111111111111';
const other = '22222222-2222-4222-8222-222222222222';
const backupId = '33333333-3333-4333-8333-333333333333';
const config = CloudConfig(
  'https://example.supabase.co',
  'sb_publishable_test',
);

class TestPkceStorage extends GotrueAsyncStorage {
  final values = <String, String>{};
  @override
  Future<String?> getItem({required String key}) async => values[key];
  @override
  Future<void> setItem({required String key, required String value}) async {
    values[key] = value;
  }

  @override
  Future<void> removeItem({required String key}) async {
    values.remove(key);
  }
}

Json metadata({int size = 100, String? hash}) => {
  'id': backupId,
  'user_id': owner,
  'object_path': '$owner/$backupId.tamareeni',
  'sha256': hash ?? List.filled(64, 'a').join(),
  'byte_size': size,
  'includes_photos': false,
  'format_version': 2,
  'created_at': '2026-12-01T21:00:00Z',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('build config accepts only HTTPS public Supabase keys, never privileged keys', () {
    expect(config.configured, isTrue);
    for (final c in [
      const CloudConfig('', ''),
      const CloudConfig('http://example.supabase.co', 'sb_publishable_test'),
      const CloudConfig('https://example.com', 'sb_publishable_test'),
      const CloudConfig(
        'https://example.supabase.co.evil.test',
        'sb_publishable_test',
      ),
      const CloudConfig('https://example.supabase.co', 'sb_secret_admin'),
      const CloudConfig('https://example.supabase.co', 'service_role'),
      const CloudConfig(
        'https://user:password@example.supabase.co',
        'sb_publishable_test',
      ),
      const CloudConfig(
        'https://example.supabase.co?key=anything',
        'sb_publishable_test',
      ),
    ]) {
      expect(c.configured, isFalse);
    }
  });

  test('cloud metadata rejects cross-account paths, traversal, invalid hash and oversized payloads', () {
    expect(CloudBackup.parse(metadata(), owner).owner, owner);
    for (final patch in [
      {'user_id': other},
      {'object_path': '$other/$backupId.tamareeni'},
      {'object_path': '$owner/../secret'},
      {'sha256': 'bad'},
      {'byte_size': maxCloudBytes + 1},
      {'byte_size': 0},
      {'format_version': 99},
      {'created_at': 'bad'},
      {'includes_photos': 'false'},
    ]) {
      expect(
        () => CloudBackup.parse({...metadata(), ...patch}, owner),
        throwsFormatException,
      );
    }
  });

  late Directory root;
  late AppDatabase db;
  late Repository repo;
  late BackupService backup;
  late SupabaseClient client;
  late CloudService service;
  late Future<http.Response> Function(http.Request) handle;
  final calls = <http.Request>[];
  late String accountEmail;
  setUp(() async {
    tz.initializeTimeZones();
    root = await Directory.systemTemp.createTemp('tamareeni_cloud_');
    db = AppDatabase(NativeDatabase.memory());
    repo = Repository(db);
    await repo.seed();
    backup = BackupService(repo, root);
    calls.clear();
    accountEmail = 'owner@example.invalid';
    handle = (request) async => http.Response('{}', 500);
    client = SupabaseClient(
      config.url,
      config.publishableKey,
      authOptions: AuthClientOptions(
        autoRefreshToken: false,
        pkceAsyncStorage: TestPkceStorage(),
      ),
      httpClient: MockClient((request) async {
        if (request.url.path == '/auth/v1/token') {
          String part(Json value) => base64Url
              .encode(utf8.encode(jsonEncode(value)))
              .replaceAll('=', '');
          final token =
              '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': owner, 'exp': 4102444800, 'role': 'authenticated', 'email': 'owner@example.invalid'})}.test';
          return http.Response(
            jsonEncode({
              'access_token': token,
              'refresh_token': 'test-refresh',
              'expires_in': 3600,
              'token_type': 'bearer',
              'user': {
                'id': owner,
                'aud': 'authenticated',
                'email': accountEmail,
                'email_confirmed_at': '2026-12-01T00:00:00Z',
                'app_metadata': {},
                'user_metadata': {},
                'created_at': '2026-12-01T00:00:00Z',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        calls.add(request);
        final response = await handle(request);
        return http.Response.bytes(
          response.bodyBytes,
          response.statusCode,
          headers: response.headers,
          request: request,
        );
      }),
    );
    await client.auth.setSession('test-refresh');
    service = CloudService.withClient(backup, client, config: config);
  });
  tearDown(() async {
    service.dispose();
    await client.dispose();
    await db.close();
    await root.delete(recursive: true);
  });

  test('reading cloud metadata filters to signed-in owner and never changes local data or uploads', () async {
    final before = jsonEncode((await repo.read()).rows);
    handle = (request) async {
      expect(request.method, 'GET');
      expect(request.url.queryParameters['user_id'], 'eq.$owner');
      expect(request.url.queryParameters['limit'], '30');
      return http.Response(
        jsonEncode([metadata()]),
        200,
        headers: {'content-type': 'application/json'},
      );
    };
    final rows = await service.list();
    expect(rows.single.id, backupId);
    expect(calls.length, 1);
    expect(jsonEncode((await repo.read()).rows), before);
  });

  test('explicit upload uses immutable private object and owner metadata without server timestamps', () async {
    final before = jsonEncode((await repo.read()).rows);
    String? path;
    handle = (request) async {
      expect(request.method, 'POST');
      if (request.url.path.startsWith('/storage/v1/object/')) {
        path = request.url.path.split('$cloudBucket/').last;
        expect(path, startsWith('$owner/'));
        expect(request.headers['x-upsert'], 'false');
        expect(request.bodyBytes.length, greaterThan(100));
        return http.Response(
          '{"Key":"ok","Id":"ok"}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      expect(request.url.path, '/rest/v1/app_backups');
      final row = jsonDecode(request.body) as Json;
      expect(row['object_path'], path);
      expect(row['user_id'], owner);
      expect(row['object_path'], '$owner/${row['id']}.tamareeni');
      expect(row['includes_photos'], false);
      expect(row.containsKey('created_at'), false);
      return http.Response('', 201);
    };
    await service.upload(photos: false);
    expect(calls.length, 2);
    expect(jsonEncode((await repo.read()).rows), before);
    expect(await Directory('${root.path}/exports').list().length, 0);
  });

  test('corrupt downloads are rejected before backup inspection or database changes', () async {
    final before = jsonEncode((await repo.read()).rows);
    handle = (_) async => http.Response.bytes([1, 2, 3], 200);
    await expectLater(
      service.download(CloudBackup.parse(metadata(size: 3), owner)),
      throwsA(isA<CloudFailure>()),
    );
    expect(jsonEncode((await repo.read()).rows), before);
    expect(await Directory('${root.path}/cloud-cache').exists(), false);
  });

  test('verified download only stages a preview; restoring still requires a separate explicit operation', () async {
    final before = jsonEncode((await repo.read()).rows);
    final file = await backup.export(photos: false);
    final bytes = await file.readAsBytes();
    handle = (_) async => http.Response.bytes(bytes, 200);
    final row = CloudBackup.parse(
      metadata(size: bytes.length, hash: sha256.convert(bytes).toString()),
      owner,
    );
    final preview = await service.download(row);
    expect(preview.count('profile'), 1);
    expect(preview.count('photo'), 0);
    expect(jsonEncode((await repo.read()).rows), before);
    expect(await Directory('${root.path}/cloud-cache').list().length, 0);
    await preview.stage.delete(recursive: true);
  });

  test(
    'failed upload preserves pre-existing recovery exports and local records',
    () async {
      final recovery = await backup.export(photos: false);
      final before = jsonEncode((await repo.read()).rows);
      handle = (_) async => throw http.ClientException('offline');
      await expectLater(
        service.upload(photos: false),
        throwsA(isA<http.ClientException>()),
      );
      expect(await recovery.exists(), true);
      expect(jsonEncode((await repo.read()).rows), before);
    },
  );

  test(
    'concurrent local and cloud export snapshots never share a file',
    () async {
      final files = await Future.wait([
        backup.export(photos: false),
        backup.export(photos: false),
      ]);
      expect(files[0].path, isNot(files[1].path));
      for (final file in files) {
        final preview = await backup.inspect(file);
        expect(preview.count('profile'), 1);
        await preview.stage.delete(recursive: true);
      }
    },
  );
  test('only the app callback with a PKCE code or error is accepted', () {
    expect(
      isCloudAuthCallback(Uri.parse('$cloudAuthRedirect?code=one-use')),
      true,
    );
    expect(
      isCloudAuthCallback(Uri.parse('$cloudAuthRedirect?error=expired')),
      true,
    );
    for (final url in [
      'https://evil.test?code=x',
      'other://auth-callback?code=x',
      'com.yaser.tamareeni://evil?code=x',
      '$cloudAuthRedirect/other?code=x',
      '$cloudAuthRedirect#access_token=untrusted',
      cloudAuthRedirect,
    ]) {
      expect(isCloudAuthCallback(Uri.parse(url)), false);
    }
  });
  test(
    'code requests use only the specified email without a magic-link redirect',
    () async {
      handle = (request) async {
        expect(request.url.path, '/auth/v1/otp');
        expect(request.url.queryParameters['redirect_to'], isNull);
        expect(
          (jsonDecode(request.body) as Json)['email'],
          'owner@example.invalid',
        );
        return http.Response(
          '{}',
          200,
          headers: {'content-type': 'application/json'},
        );
      };
      await service.sendSignInLink('owner@example.invalid');
      expect(calls.length, 1);
    },
  );
  test('another email cannot request a verification code', () async {
    await expectLater(
      service.sendSignInLink('other@gmail.com'),
      throwsA(isA<CloudFailure>()),
    );
    expect(calls, isEmpty);
  });
  test(
    'a confirmed session for another email cannot unlock or list records',
    () async {
      accountEmail = 'other@gmail.com';
      await client.auth.setSession('test-refresh');
      handle = (r) async => http.Response('{}', 204);
      await expectLater(service.initialize(), throwsA(isA<CloudFailure>()));
      expect(service.signedIn, false);
      expect(service.accessGranted, false);
      await expectLater(service.list(), throwsA(isA<CloudFailure>()));
    },
  );
  test('Arabic OTP digits normalize before email verification', () async {
    handle = (request) async {
      expect(request.url.path, '/auth/v1/verify');
      final body = jsonDecode(request.body) as Json;
      expect(body['token'], '123456');
      expect(body['email'], 'owner@example.invalid');
      expect(body['type'], 'email');
      return http.Response(
        jsonEncode({'user': client.auth.currentUser!.toJson()}),
        200,
      );
    };
    await service.verifyCode('١٢٣٤٥٦');
    expect(service.accessGranted, true);
    calls.clear();
    await expectLater(service.verifyCode('12'), throwsA(isA<CloudFailure>()));
    expect(calls, isEmpty);
  });
}
