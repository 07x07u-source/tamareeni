import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:intl/date_symbol_data_local.dart';
import 'package:tamareeni/app/providers.dart';
import 'package:tamareeni/core/model.dart';
import 'package:tamareeni/core/platform.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/features/backup/backup_service.dart';
import 'package:tamareeni/ui/photo_journal.dart';
import 'package:timezone/data/latest.dart' as tz;

import 'visual_test.dart' show settle;

class PickerFixture extends AndroidBridge {
  String? picked;
  @override
  Future<String?> pick({bool image = false}) async => picked;
}

void main() {
  late Directory root;
  late AppDatabase db;
  late Repository repo;
  late PickerFixture picker;
  setUp(() async {
    tz.initializeTimeZones();
    await initializeDateFormatting('ar');
    root = await Directory.systemTemp.createTemp('tamareeni_weekly_');
    db = AppDatabase(NativeDatabase.memory());
    repo = Repository(db);
    picker = PickerFixture();
    await repo.seed();
  });
  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });
  Widget app() => ProviderScope(
    overrides: [
      repositoryProvider.overrideWithValue(repo),
      rootProvider.overrideWithValue(root),
      bridgeProvider.overrideWithValue(picker),
    ],
    child: MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: const PhotoJournalScreen(),
    ),
  );

  testWidgets(
    'picker to preview to weekly persistence; two distinct photos compare by slider',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final picked = File('${root.path}/picked-cache.png');
      await tester.runAsync(
        () => picked.writeAsBytes(
          img.encodePng(img.Image(width: 24, height: 32)),
        ),
      );
      picker.picked = picked.path;
      await tester.pumpWidget(app());
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('add-weekly-photo')));
      // The add button remains busy beneath the non-opaque preview sheet until
      // that sheet closes, so settling all animations would wait forever.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
      expect(find.byType(PhotoDraftSheet), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'جانب'));
      await tester.enterText(
        find.byKey(const ValueKey('photo-note')),
        'الأسبوع الأول',
      );
      final save = find.byKey(const ValueKey('save-photo-draft'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump(const Duration(milliseconds: 100));
        if ((await tester.runAsync(() => repo.read()))!
            .of('photo')
            .isNotEmpty) {
          break;
        }
      }
      await settle(tester);
      final data = (await tester.runAsync(() => repo.read()))!;
      final photo = data.of('photo').single;
      expect(photo['date'], dateKey(data.now()));
      expect(photo['pose'], 'side');
      expect(photo['note'], 'الأسبوع الأول');
      expect(await tester.runAsync(() => picked.exists()), false);
      expect(
        await tester.runAsync(
          () => File('${root.path}/${photo['file']}').exists(),
        ),
        true,
      );
      final oldCopy = File('${root.path}/older.png');
      await tester.runAsync(() async {
        await oldCopy.writeAsBytes(
          img.encodePng(img.Image(width: 24, height: 32)),
        );
        await BackupService(repo, root).addPhoto(
          oldCopy,
          dateKey(data.now().subtract(const Duration(days: 14))),
          'قديم',
          pose: 'side',
        );
      });
      await settle(tester);
      final compare = find.byKey(const ValueKey('compare-progress-photos'));
      await tester.ensureVisible(compare);
      await tester.tap(compare);
      await settle(tester);
      expect(find.byType(PhotoComparisonScreen), findsOneWidget);
      expect(find.byType(ProgressPhoto), findsNWidgets(2));
      final rendered = tester
          .widgetList<ProgressPhoto>(find.byType(ProgressPhoto))
          .map((p) => p.photo['id'])
          .toSet();
      expect(rendered.length, 2);
      await tester.tap(find.text('سحب للمقارنة'));
      await settle(tester);
      final slider = find.byKey(const ValueKey('photo-comparison-slider'));
      final canvas = find.byKey(const ValueKey('photo-comparison-canvas'));
      await tester.ensureVisible(canvas);
      await tester.drag(canvas, const Offset(-36, 0));
      await tester.pump();
      expect(tester.widget<Slider>(slider).value, greaterThan(.5));
      await tester.ensureVisible(slider);
      await tester.drag(slider, const Offset(-70, 0));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(slider).value, isNot(.5));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
    },
  );

  testWidgets(
    'cancelling image selection adds nothing and leaves add action available',
    (tester) async {
      await tester.pumpWidget(app());
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('add-weekly-photo')));
      await settle(tester);
      expect(find.byType(PhotoDraftSheet), findsNothing);
      expect((await tester.runAsync(() => repo.read()))!.of('photo'), isEmpty);
      expect(find.text('أضف صورة هذا الأسبوع'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
    },
  );
}
