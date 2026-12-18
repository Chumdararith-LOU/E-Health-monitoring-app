import 'package:ehealth_mobile/app.dart';
import 'package:ehealth_mobile/data/types.dart';
import 'package:ehealth_mobile/state/app_state.dart';
import 'package:ehealth_mobile/theme/icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

AppState _signedIn(String userId, {AppTab tab = AppTab.home}) {
  final state = AppState(persist: false, enableLiveApi: false, initialData: makeSeed());
  state.ready = true;
  state.setSettings(state.settings.copyWith(lang: Lang.en));
  state.signInForTest(userId);
  state.setTab(tab);
  return state;
}

Future<void> _open(WidgetTester tester, AppState state) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(EHealthApp(state: state));
  await tester.pumpAndSettle();
}

void main() {
  group('who a new reading is for', () {
    test('the chosen person, when I may add readings for them', () {
      final state = _signedIn('c1'); // a caretaker who records for p2 and p4
      state.selectPatient('p4');
      expect(state.recordSubject?.id, 'p4');
    });

    test('me, when the chosen person only allowed "view"', () {
      final state = _signedIn('f1');
      state.selectPatient('p1'); // a relative who f1 can only look at
      expect(state.patient?.id, 'p1');
      expect(state.canRecord('p1'), isFalse);
      expect(state.recordSubject?.id, 'f1');
    });

    test('choosing a different person does not change who a reading goes to unless it is allowed', () {
      final state = _signedIn('f1');
      state.selectPatient('p2');
      expect(state.recordSubject?.id, 'f1');
      expect(state.patient?.id, 'p2'); // History and Reports still follow the dropdown
    });
  });

  group('the person dropdown on every tab', () {
    for (final tab in [AppTab.home, AppTab.history, AppTab.reports, AppTab.record]) {
      testWidgets('is on ${tab.name}, with the name of the chosen person', (tester) async {
        final state = _signedIn('f1', tab: tab);
        await _open(tester, state);
        final shown = tab == AppTab.record ? state.recordSubject! : state.patient!;
        expect(find.textContaining(state.i18n.name(shown)), findsWidgets);
        expect(find.byIcon(Mdi.chevronDown), findsWidgets); // more than one person: it opens
      });
    }

    testWidgets('a choice made on History is the one Home and Reports show', (tester) async {
      final state = _signedIn('f1', tab: AppTab.history);
      await _open(tester, state);
      final other = state.patients.firstWhere((p) => p.id != state.patient?.id);

      await tester.tap(find.byIcon(Mdi.chevronDown).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(state.i18n.name(other)).last);
      await tester.pumpAndSettle();

      expect(state.patient?.id, other.id);
      state.setTab(AppTab.reports);
      await tester.pumpAndSettle();
      expect(find.textContaining(state.i18n.name(other)), findsWidgets);
    });

    testWidgets('on Record, a "view only" person is locked and cannot be picked', (tester) async {
      final state = _signedIn('f1', tab: AppTab.record);
      await _open(tester, state);
      expect(find.text('Sok Sreyleak · Me'), findsOneWidget);

      await tester.tap(find.byIcon(Mdi.chevronDown).first);
      await tester.pumpAndSettle();
      expect(find.byIcon(Mdi.lockOutline), findsWidgets);
      final locked = state.i18n.name(state.userById('p1'));
      await tester.tap(find.text(locked).last);
      await tester.pumpAndSettle();

      expect(state.recordSubject?.id, 'f1'); // nothing changed
      expect(find.text('Choose a person'), findsOneWidget); // and the sheet stays open
    });

    testWidgets('on Record, a person I may add readings for can be picked', (tester) async {
      final state = _signedIn('c1', tab: AppTab.record);
      await _open(tester, state);
      await tester.tap(find.byIcon(Mdi.chevronDown).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(state.i18n.name(state.userById('p4'))).last);
      await tester.pumpAndSettle();
      expect(state.recordSubject?.id, 'p4');
      expect(find.text('Choose a person'), findsNothing);
    });
  });
}
