import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:tamareeni/app/providers.dart';
import 'package:tamareeni/core/model.dart';
import 'package:tamareeni/data/database.dart';
import 'package:tamareeni/data/repository.dart';
import 'package:tamareeni/ui/glass.dart';
import 'package:tamareeni/ui/home.dart';
import 'package:timezone/data/latest.dart' as tz;

import 'visual_test.dart' show settle;

void main() {
  testWidgets(
    'liquid indicator settles after rapid changes without moving touch targets',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var current = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (c, set) => Directionality(
              textDirection: TextDirection.rtl,
              child: GlassShell(
                index: current,
                onSelected: (i) => set(() => current = i),
                child: const Scaffold(body: Text('تماريني')),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final bounds = [
        for (final id in navigationIds)
          tester.getRect(find.byKey(ValueKey('nav-$id'))),
      ];
      for (final i in [4, 1, 3, 0, 2]) {
        await tester.tap(find.byKey(ValueKey('nav-${navigationIds[i]}')));
        await tester.pump(const Duration(milliseconds: 80));
        expect(current, i);
        for (var j = 0; j < 5; j++) {
          expect(
            tester.getRect(find.byKey(ValueKey('nav-${navigationIds[j]}'))),
            bounds[j],
          );
        }
      }
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 4),
      );
      expect(tester.binding.hasScheduledFrame, false);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'weekly history shows its date range instead of all sessions in the month',
    (tester) async {
      tz.initializeTimeZones();
      await initializeDateFormatting('ar');
      final db = AppDatabase(NativeDatabase.memory());
      final repo = Repository(db);
      await repo.seed();
      final now = (await repo.read()).now();
      final week = weekStart(now);
      final from = dateKey(week),
          until = dateKey(DateTime(week.year, week.month, week.day + 7));
      final outsider =
          List.generate(
            DateTime(now.year, now.month + 1, 0).day,
            (i) => DateTime(now.year, now.month, i + 1),
          ).firstWhere(
            (d) =>
                dateKey(d).compareTo(from) < 0 ||
                dateKey(d).compareTo(until) >= 0,
          );
      for (final entry in [(now, 'inside-week'), (outsider, 'outside-week')]) {
        await repo.put('session', {
          'id': entry.$2,
          'name': entry.$2,
          'localDate': dateKey(entry.$1),
          'startedAt': entry.$1.millisecondsSinceEpoch,
          'status': 'completed',
          'exercises': <dynamic>[],
        });
      }
      await tester.pumpWidget(
        ProviderScope(
          overrides: [repositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: HistoryScreen(),
            ),
          ),
        ),
      );
      await settle(tester);
      final weekly = find.widgetWithText(ChoiceChip, 'أسبوعي');
      await tester.tap(weekly);
      await settle(tester);
      final data = tester.widgetList<ListTile>(find.byType(ListTile));
      expect(
        data.any(
          (w) => w.title is Text && (w.title as Text).data == 'outside-week',
        ),
        false,
      );
      final list = find.byType(ListView).first;
      await tester.drag(list, const Offset(0, -600));
      await settle(tester);
      expect(find.text('inside-week'), findsOneWidget);
      expect(find.text('outside-week'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
      await db.close();
    },
  );
}
