import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/model.dart';
import '../../data/repository.dart' show ids;
import '../cloud/cloud_service.dart';
import 'archive_store.dart';

/// Immutable, acknowledged uploads. A failed or interrupted batch remains local.
class ArchiveSync extends ChangeNotifier {
  final ArchiveStore store;
  final CloudService cloud;
  Timer? _timer;
  Future<void>? _running;
  bool _disposed = false;
  bool busy = false;
  String? error;
  Json pending = {};
  String? lastSync;
  int missingFiles = 0;
  ArchiveSync(this.store, this.cloud);

  void start() {
    _timer ??= Timer.periodic(
      const Duration(seconds: 12),
      (_) => unawaited(sync()),
    );
    unawaited(sync());
  }

  Future<void> sync() => _running ??= _sync()
      .catchError((Object e) {
        error = cloudError(e);
        busy = false;
        changed();
      })
      .whenComplete(() => _running = null);
  void changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _sync() async {
    if (!cloud.signedIn || !cloud.accessGranted) return;
    final uid = cloud.owner;
    final lease = ids.v4();
    if (!await store.acquireLease(lease)) return;
    busy = true;
    error = null;
    changed();
    final deadline = DateTime.now().add(const Duration(seconds: 80));
    void authorized() {
      if (!cloud.signedIn || !cloud.accessGranted || cloud.owner != uid) {
        throw const CloudFailure('توقف الرفع لأن الحساب مقفل.');
      }
    }

    Future<void> commit(String kind, List<Json> rows) async {
      if (rows.isEmpty) return;
      authorized();
      final result = await cloud.client
          .rpc(
            'archive_commit',
            params: {
              'p_kind': kind,
              'p_device': await store.deviceId(),
              'p_rows': rows,
            },
          )
          .timeout(const Duration(seconds: 30));
      if (result is! Map || result['accepted'] != rows.length) {
        throw const CloudFailure('لم يؤكد الخادم حفظ الدفعة؛ ستُعاد المحاولة.');
      }
      authorized();
    }

    try {
      await store.bootstrap();
      final now = DateTime.now().millisecondsSinceEpoch;
      final scanned =
          int.tryParse(await store.meta('last_file_scan') ?? '') ?? 0;
      if (now - scanned >= 60000 || now < scanned) {
        await store.scanFiles();
        await store.setMeta('last_file_scan', '$now');
      }
      missingFiles = await store.missingReferences();
      final storage = cloud.client.storage.from(archiveBucket);
      while (DateTime.now().isBefore(deadline)) {
        authorized();
        await store.renewLease(lease);
        final chunks = await store.query(
          'SELECT * FROM archive_chunks WHERE uploaded_user<>? LIMIT 1',
          [uid],
        );
        if (chunks.isNotEmpty) {
          final row = chunks.single;
          final hash = row['hash'] as String;
          final file = store.chunkFile(hash);
          if (!await file.exists() ||
              await file.length() != row['bytes'] ||
              (await sha256.bind(file.openRead()).first).toString() != hash) {
            throw const CloudFailure(
              'تعذر فحص جزء من الأرشيف المحلي. لم يُحذف أي سجل.',
            );
          }
          final path = '$uid/chunks/$hash.bin';
          try {
            await storage
                .upload(
                  path,
                  file,
                  fileOptions: const FileOptions(
                    upsert: false,
                    contentType: 'application/octet-stream',
                  ),
                )
                .timeout(const Duration(seconds: 45));
          } on StorageException catch (e) {
            if (e.statusCode != '409' && e.error != 'Duplicate') rethrow;
            final bytes = await storage
                .download(path)
                .timeout(const Duration(seconds: 30));
            if (bytes.length != row['bytes'] ||
                sha256.convert(bytes).toString() != hash) {
              throw const CloudFailure('تعارض في بصمة الملف السحابي.');
            }
          }
          authorized();
          await store.write(
            'UPDATE archive_chunks SET uploaded_user=? WHERE hash=?',
            [uid, hash],
          );
          continue;
        }
        final files = await store.query(
          'SELECT hash,bytes,mime,parts FROM archive_files WHERE uploaded_user<>? LIMIT 30',
          [uid],
        );
        if (files.isNotEmpty) {
          await commit(
            'file',
            files
                .map((r) => {...r, 'parts': jsonDecode(r['parts'] as String)})
                .toList(),
          );
          for (final r in files) {
            await store.write(
              'UPDATE archive_files SET uploaded_user=? WHERE hash=?',
              [uid, r['hash']],
            );
          }
          continue;
        }
        final links = await store.query(
          'SELECT path,hash,captured_ms FROM archive_file_links WHERE uploaded_user<>? LIMIT 50',
          [uid],
        );
        if (links.isNotEmpty) {
          await commit('link', links);
          for (final r in links) {
            await store.write(
              'UPDATE archive_file_links SET uploaded_user=? WHERE path=? AND hash=?',
              [uid, r['path'], r['hash']],
            );
          }
          continue;
        }
        final events = await store.query(
          'SELECT * FROM archive_outbox WHERE uploaded_user<>? ORDER BY sequence LIMIT 60',
          [uid],
        );
        if (events.isEmpty) break;
        final device = await store.deviceId();
        final batch = <Json>[];
        var size = 0;
        for (final r in events) {
          final body = jsonEncode({
            'version': 1,
            'device': device,
            'event': r['event_id'],
            'sequence': r['sequence'],
            'operation': r['operation'],
            'captured_ms': r['captured_ms'],
            'record': {
              for (final key in [
                'record_id',
                'kind',
                'parent',
                'status',
                'payload',
                'updated',
                'deleted',
                'group_key',
                'date_key',
                'files',
              ])
                key: r[key],
            },
          });
          final bytes = utf8.encode(body);
          if (batch.isNotEmpty && size + bytes.length > 1024 * 1024) break;
          batch.add({'body': body, 'sha256': sha256.convert(bytes).toString()});
          size += bytes.length;
        }
        await commit('event', batch);
        authorized();
        // Mark only the immutable events acknowledged by this RPC. New writes
        // for the same record stay pending even if they arrived in flight.
        final accepted = events
            .take(batch.length)
            .map((e) => e['event_id'])
            .toList();
        await store.write(
          'UPDATE archive_outbox SET uploaded_user=? WHERE event_id IN (${List.filled(accepted.length, '?').join(',')})',
          [uid, ...accepted],
        );
      }
      authorized();
      pending = await store.counts(uid);
      if (pending.values.every((v) => v == 0)) {
        lastSync = DateTime.now().toIso8601String();
        await store.setMeta('last_sync', lastSync!);
      }
    } catch (e) {
      error = cloudError(e);
      pending = await store.counts(uid);
    } finally {
      await store.releaseLease(lease);
      lastSync ??= await store.meta('last_sync');
      busy = false;
      changed();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
