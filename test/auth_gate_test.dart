import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamareeni/app/app.dart';
import 'package:tamareeni/app/providers.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/features/archive/archive_store.dart';
import 'package:tamareeni/ui/glass.dart';
import 'package:tamareeni/ui/login.dart';
import 'package:timezone/data/latest.dart' as tz;

void main() {
  late Directory root;
  late AppDatabase db;
  late Repository repo;
  setUp(() async {
    tz.initializeTimeZones();
    root = await Directory.systemTemp.createTemp('tamareeni_gate_');
    db = AppDatabase(NativeDatabase.memory());
    repo = Repository(db);
    await repo.seed();
  });
  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });
  testWidgets(
    'production root fails closed without cloud config and shows no private navigation',
    (t) async {
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(repo),
            rootProvider.overrideWithValue(root),
          ],
          child: const TamareeniApp(),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.text(privateAccountEmail), findsOneWidget);
      expect(find.byType(TamareeniNav), findsNothing);
      expect(find.textContaining('ثبّت النسخة المرتبطة'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 1));
    },
  );
}
