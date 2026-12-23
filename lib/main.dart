import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:timezone/data/latest.dart' as tz;

import 'app/app.dart';
import 'app/providers.dart';
import 'core/platform.dart';
import 'data/database.dart';
import 'data/repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Exercise preview photos · Public domain',
    ], await rootBundle.loadString('assets/posters/UNLICENSE.txt'));
  });
  tz.initializeTimeZones();
  await initializeDateFormatting('ar');
  try {
    final root = await getApplicationSupportDirectory();
    await root.create(recursive: true);
    final db = AppDatabase(
      NativeDatabase.createInBackground(
        File(p.join(root.path, 'tamareeni.sqlite')),
      ),
    );
    final repo = Repository(
      db,
      clockSource: AndroidBridge().clock,
      archiveRoot: root,
    );
    await repo.archive!.bootstrap();
    await repo.seed();
    await repo.ensureSchedules();
    runApp(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          rootProvider.overrideWithValue(root),
        ],
        child: const TamareeniApp(),
      ),
    );
  } catch (e) {
    runApp(
      MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('تعذر فتح البيانات. لم يتم حذف سجلك.'),
                  Text('$e'),
                  FilledButton(
                    onPressed: main,
                    child: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
