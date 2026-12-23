import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/features/nutrition/nutrition_model.dart';
import 'package:timezone/data/latest.dart' as tz;

void main() {
  test('real schema-2 database migration preserves payload and adds indexed nullable group/date columns', () async {
    tz.initializeTimeZones();
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (legacy) {
          legacy.execute(
            "CREATE TABLE records(id TEXT NOT NULL PRIMARY KEY,kind TEXT NOT NULL,parent TEXT NULL REFERENCES records(id),status TEXT NOT NULL DEFAULT '',payload TEXT NOT NULL,updated INTEGER NOT NULL,deleted INTEGER NOT NULL DEFAULT 0 CHECK(deleted IN (0,1)))",
          );
          legacy.execute(
            "INSERT INTO records(id,kind,payload,updated) VALUES(?,?,?,?)",
            [
              'profile',
              'profile',
              jsonEncode({
                'id': 'profile',
                'name': 'سجل قديم',
                'referenceGrams': 61000,
              }),
              1234,
            ],
          );
          legacy.execute('PRAGMA user_version=2');
        },
      ),
    );
    final repo = Repository(db);
    await repo.seed();
    final data = await repo.read();
    expect(data.profile['name'], 'سجل قديم');
    expect(data.profile['referenceGrams'], 61000);
    expect(data.profile['_updated'], 1234);
    expect(data.of('nutrition_food').length, 21);
    expect(data.of('nutrition_intake'), isEmpty);
    final columns = await db.customSelect('PRAGMA table_info(records)').get();
    expect(
      columns.map((c) => c.data['name']),
      containsAll(['group_key', 'date_key', 'deleted', 'archive_files']),
    );
    expect(
      (await db.customSelect('PRAGMA user_version').getSingle())
          .data
          .values
          .single,
      4,
    );
    await db.close();
  });
  test(
    'prepared label includes its milk once without adding milk calories again',
    () {
      final snapshot = recomputeSnapshot({
        'name': 'مشروب محضر وفق الملصق',
        'ingredients': [
          {
            'id': 'prepared',
            'quantity': '50',
            'unit': 'g',
            'food': {
              'id': 'preparedfood',
              'name': 'منتج',
              'state': 'prepared_label',
              'unit': 'g',
              'basis': '100',
              'includedMilkMl': '250',
              'beverage': 'none',
              'nutrients': {
                'kcal': '600',
                'protein_g': '30',
                'carbs_g': '90',
                'fat_g': '13',
                'fiber_g': null,
              },
            },
          },
        ],
      });
      expect(Nutrients.fromSnapshot(snapshot)['kcal'], Q.parse('300'));
      final fluids = beverageContributions({
        'id': 'one',
        'snapshot': snapshot,
        'localDate': '2026-12-01',
        'zone': 'Asia/Riyadh',
        'atUtc': 1,
      });
      expect(fluids.length, 1);
      expect(Q.parse(fluids.single['ml']), Q.parse('125'));
      expect(fluids.single['drink'], 'milk');
    },
  );
}
