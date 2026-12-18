import 'package:ehealth_mobile/app.dart';
import 'package:ehealth_mobile/data/types.dart';
import 'package:ehealth_mobile/screens/reports/daily_table.dart';
import 'package:ehealth_mobile/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

Reading _reading(String id, DateTime at, {double? sys, double? dia, double? pulse, double? glucose}) => Reading(
      id: id,
      patientId: 'p',
      takenAt: at,
      systolic: sys,
      diastolic: dia,
      pulse: pulse,
      glucose: glucose,
      enteredBy: 'p',
      method: EntryMethod.manual,
    );

void main() {
  group('dailyRows', () {
    test('one row per day, newest day first', () {
      final rows = dailyRows([
        _reading('a', DateTime(2026, 12, 10, 7), sys: 120, dia: 80),
        _reading('c', DateTime(2026, 12, 12, 7), sys: 130, dia: 85),
        _reading('b', DateTime(2026, 12, 11, 7), sys: 125, dia: 82),
      ]);
      expect(rows.map((r) => r.day.day), [12, 11, 10]);
      expect(rows.map((r) => r.readingId), ['c', 'b', 'a']);
    });

    test('blood pressure and glucose taken separately on one day make one full row', () {
      final rows = dailyRows([
        _reading('bp', DateTime(2026, 12, 10, 7), sys: 122, dia: 78, pulse: 70),
        _reading('glucose', DateTime(2026, 12, 10, 8), glucose: 105),
      ]);
      expect(rows, hasLength(1));
      final row = rows.single;
      expect(row.systolic, 122);
      expect(row.diastolic, 78);
      expect(row.pulse, 70);
      expect(row.glucose, 105);
      expect(row.count, 2);
      expect(row.readingId, 'glucose'); // the newest reading of the day is the one that opens
    });

    test('a measure comes from the newest reading that has it', () {
      final rows = dailyRows([
        _reading('early', DateTime(2026, 12, 10, 7), sys: 150, dia: 95, glucose: 140),
        _reading('late', DateTime(2026, 12, 10, 19), sys: 128, dia: 80),
      ]);
      final row = rows.single;
      expect(row.systolic, 128); // evening blood pressure
      expect(row.glucose, 140); // the evening reading has none, so the morning one stands
    });

    test('a day with no value for a measure leaves it empty', () {
      final row = dailyRows([_reading('only', DateTime(2026, 12, 10, 7), glucose: 99)]).single;
      expect(row.hasBp, isFalse);
      expect(row.systolic, isNull);
      expect(row.pulse, isNull);
      expect(row.glucose, 99);
    });

    test('nothing in, nothing out', () => expect(dailyRows(const []), isEmpty));
  });

  group('Reports screen', () {
    Future<AppState> open(WidgetTester tester, String userId) async {
      tester.view.physicalSize = const Size(1080, 30000); // tall, so every card is built
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final state = AppState(persist: false, enableLiveApi: false, initialData: makeSeed());
      state.ready = true;
      state.setSettings(state.settings.copyWith(lang: Lang.en));
      state.signInForTest(userId);
      state.setTab(AppTab.reports);
      await tester.pumpWidget(EHealthApp(state: state));
      await tester.pumpAndSettle();
      return state;
    }

    testWidgets('shows the day-by-day table between the summary and the per-measure sections', (tester) async {
      final state = await open(tester, 'p1');
      final summary = tester.getTopLeft(find.text('Period overview')).dy;
      final table = tester.getTopLeft(find.text('Day by day')).dy;
      final afterCharts = tester.getTopLeft(find.text(state.i18n.t('exportPdf'))).dy;
      expect(summary, lessThan(table));
      expect(table, lessThan(afterCharts));
      // and the sections for each measure come after the table
      expect(tester.getTopLeft(find.text('Systolic').last).dy, greaterThan(table));
    });

    testWidgets('has a column each for blood pressure, pulse and blood sugar', (tester) async {
      await open(tester, 'p1');
      for (final heading in ['Date', 'BP', 'Pulse', 'Blood sugar']) {
        expect(find.text(heading), findsWidgets);
      }
    });

    testWidgets('shows the newest 14 days and expands with "Show all"', (tester) async {
      final state = await open(tester, 'p1'); // 7 days is the default period
      await tester.tap(find.text('90 days'));
      await tester.pumpAndSettle();
      final days = dailyRows(state.readingsOf('p1').where((r) => r.takenAt.isAfter(DateTime.now().subtract(const Duration(days: 90))))).length;
      expect(days, greaterThan(DailyTable.collapsedRows));
      expect(find.text('Show all ($days)'), findsOneWidget);
      await tester.tap(find.text('Show all ($days)'));
      await tester.pumpAndSettle();
      expect(find.text('Show less'), findsOneWidget);
    });

    testWidgets('follows the person chosen in the dropdown', (tester) async {
      final state = await open(tester, 'f1');
      final other = state.patients.firstWhere((p) => p.id != state.patient?.id);
      state.selectPatient(other.id);
      await tester.pumpAndSettle();
      expect(find.text('Day by day'), findsOneWidget);
      expect(state.patient?.id, other.id);
    });
  });
}
