import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:workmanager/workmanager.dart';

import '../../data/database.dart';
import '../../data/repository.dart';
import '../backup/backup_service.dart';
import '../cloud/cloud_service.dart';
import 'archive_sync.dart';

@pragma('vm:entry-point')
void archiveDispatcher() {
  Workmanager().executeTask((task, input) async {
    WidgetsFlutterBinding.ensureInitialized();
    final root = await getApplicationSupportDirectory();
    final db = AppDatabase(
      NativeDatabase(File(p.join(root.path, 'tamareeni.sqlite'))),
    );
    final repo = Repository(db, archiveRoot: root);
    final cloud = CloudService(BackupService(repo, root));
    final sync = ArchiveSync(repo.archive!, cloud);
    try {
      if (await repo.archive!.cachedUser() == null) return true;
      await cloud.initialize();
      if (!cloud.signedIn) return true;
      await sync.sync();
      return sync.error == null;
    } catch (_) {
      return false;
    } finally {
      sync.dispose();
      cloud.dispose();
      await db.close();
    }
  });
}

Future<void> scheduleArchive() async {
  if (!Platform.isAndroid) return;
  await Workmanager().initialize(archiveDispatcher);
  await Workmanager().registerPeriodicTask(
    'tamareeni-private-archive',
    'archive',
    frequency: const Duration(minutes: 15),
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );
}
