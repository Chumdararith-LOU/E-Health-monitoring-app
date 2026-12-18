import 'package:ehealth_mobile/app.dart';
import 'package:ehealth_mobile/data/types.dart';
import 'package:ehealth_mobile/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

void main() {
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

  testWidgets('Reports has one graph with every measure, between the summary and the single graphs', (tester) async {
    final state = await open(tester, 'p1');
    final summary = tester.getTopLeft(find.text('Period overview')).dy;
    final all = tester.getTopLeft(find.text('All in one')).dy;
    final after = tester.getTopLeft(find.text(state.i18n.t('exportPdf'))).dy;
    expect(summary, lessThan(all));
    expect(all, lessThan(after));
    expect(find.text('Day by day'), findsNothing); // the day-by-day list belongs to History
    // the graph's key names all four measures
    for (final name in ['Systolic', 'Diastolic', 'Pulse', 'Blood sugar']) {
      expect(find.text(name), findsWidgets);
    }
  });

  testWidgets('the graph follows the person chosen in the dropdown', (tester) async {
    final state = await open(tester, 'f1');
    final other = state.patients.firstWhere((p) => p.id != state.patient?.id);
    state.selectPatient(other.id);
    await tester.pumpAndSettle();
    expect(find.text('All in one'), findsOneWidget);
    expect(state.patient?.id, other.id);
  });

  testWidgets('no readings, no graph', (tester) async {
    final state = await open(tester, 'p1');
    state.data = state.data.copyWith(readings: const []);
    state.selectPatient('p1');
    await tester.pumpAndSettle();
    expect(find.text('All in one'), findsNothing);
  });
}
