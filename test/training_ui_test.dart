import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tamareeni/app/app.dart';
import 'package:tamareeni/app/providers.dart';
import 'package:tamareeni/core/model.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/ui/home.dart';
import 'package:timezone/data/latest.dart' as tz;

import 'visual_test.dart' show settle;

void main() {
  late Repository repo;
  late AppDatabase db;
  late Directory root;
  setUpAll(() async {
    tz.initializeTimeZones();
    await initializeDateFormatting('ar');
    await (FontLoader(
      'Cairo',
    )..addFont(rootBundle.load('assets/fonts/Cairo.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = Repository(db);
    await repo.seed();
    root = await Directory.systemTemp.createTemp('training_ui_');
    await repo.change('settings', (s) {
      s['reduced'] = true;
      s['onboarded'] = true;
    });
  });
  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });
  Future<GoRouter> mount(WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          rootProvider.overrideWithValue(root),
        ],
        child: const TamareeniApp.forTesting(),
      ),
    );
    await settle(tester);
    return GoRouter.of(tester.element(find.byType(HomeScreen)));
  }

  testWidgets(
    'kg configuration refreshes untouched fields and preserves a typed Arabic draft',
    (tester) async {
      final data = await repo.read();
      final e = {
        ...data.of('exercise').firstWhere((e) => e['id'] == 'chest_press'),
        'targetSets': 2,
      };
      final id = await repo.start({
        ...data.days.first,
        'exercises': [e],
      });
      final router = await mount(tester);
      router.go('/session/$id');
      await settle(tester);
      Future<void> configure(String weight) async {
        final settings = find.byTooltip('إعداد الحمل بالكيلوجرام');
        await tester.ensureVisible(settings);
        await settle(tester);
        await tester.tap(settings);
        await settle(tester);
        await tester.enterText(
          find.widgetWithText(TextFormField, 'وزن البداية (كجم)'),
          weight,
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'أصغر زيادة متاحة (كجم)'),
          '١٫٢٥',
        );
        await tester.tap(find.text('مراجعة الحمل'));
        await settle(tester);
        await tester.tap(find.text('اعتماد الحمل'));
        await settle(tester);
      }

      await configure('١٥');
      final input = find.widgetWithText(TextField, 'وزن الجهاز (كجم)').first;
      await tester.ensureVisible(input);
      expect(tester.widget<TextField>(input).controller!.text, '15');
      expect(setsOf(await repo.get(id)).map((s) => s['grams']), [15000, 15000]);
      await tester.enterText(input, '٧٫٥');
      await settle(tester);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await settle(tester);
      await configure('٢٠');
      await tester.ensureVisible(input);
      expect(tester.widget<TextField>(input).controller!.text, '٧٫٥');
      expect(setsOf(await repo.get(id)).map((s) => s['grams']), [7500, 20000]);
      expect(find.text('رقم الجهاز'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
    },
  );
  testWidgets('daily custom task must be checked before explicit day closure', (
    tester,
  ) async {
    final date = dateKey((await repo.read()).now());
    await repo.editDaily(date, (r) => r['recovery'] = true);
    final router = await mount(tester);
    router.go('/tasks');
    await settle(tester);
    await tester.tap(find.byTooltip('مهمة خاصة لليوم'));
    await settle(tester);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'عنوان قصير وواضح'),
      'جهز حقيبة النادي',
    );
    await tester.tap(find.text('إضافة'));
    await settle(tester);
    expect((await repo.read()).find('daily_$date')!['closed'], false);
    for (final title in [
      'التزم بيوم الراحة',
      'راجع موعدك القادم',
      'راجع سجل يومك',
      'جهز حقيبة النادي',
    ]) {
      final checkbox = find.widgetWithText(CheckboxListTile, title);
      await tester.ensureVisible(checkbox);
      await tester.tap(checkbox);
      await settle(tester);
    }
    final close = find.text('إغلاق اليوم');
    await tester.ensureVisible(close);
    await tester.tap(close);
    await settle(tester);
    expect((await repo.read()).find('daily_$date')!['closed'], true);
    expect((await repo.read()).sessions, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });
}
