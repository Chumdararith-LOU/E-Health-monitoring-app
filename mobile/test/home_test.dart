import 'package:ehealth_mobile/app.dart';
import 'package:ehealth_mobile/data/people.dart';
import 'package:ehealth_mobile/data/ranges.dart';
import 'package:ehealth_mobile/data/types.dart';
import 'package:ehealth_mobile/screens/auth/accounts_api.dart';
import 'package:ehealth_mobile/screens/links/sharing_screens.dart';
import 'package:ehealth_mobile/state/app_state.dart';
import 'package:ehealth_mobile/theme/icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

AppState _signedIn(String userId) {
  final state = AppState(persist: false, enableLiveApi: false, initialData: makeSeed());
  state.ready = true; // the app shows a spinner until it is ready
  state.setSettings(state.settings.copyWith(lang: Lang.en));
  state.signInForTest(userId);
  return state;
}

Future<void> _open(WidgetTester tester, AppState state) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(EHealthApp(state: state));
  await tester.pumpAndSettle();
}

OverviewPerson _overview(String id, {bool me = false, String permission = 'read', DateTime? at, bool attention = false}) => OverviewPerson(
      id: id,
      nameEn: id,
      nameKm: id,
      isMe: me,
      permission: permission,
      latestAt: at,
      latest: at == null ? const {} : const {'systolic': 150, 'diastolic': 95},
      recordedToday: false,
      outOfRange7: attention ? 4 : 0,
      missedDays7: 0,
      needsAttention: attention,
    );

void main() {
  group('who Home shows', () {
    test('me, when I have readings of my own', () {
      final state = _signedIn('p1'); // Sok Chantha records herself
      expect(state.patient?.id, 'p1');
    });

    test('the person with the newest data, when I have none of my own', () {
      final state = _signedIn('f1'); // a family member who records nothing, and follows p1 and p2
      final newest = [for (final p in state.patients) p]..sort((a, b) {
          DateTime at(AppUser u) => state.readingsOf(u.id).first.takenAt;
          return at(b).compareTo(at(a));
        });
      expect(state.patient?.id, newest.first.id);
      expect(state.patient?.id, isNot('f1'));
    });

    test('the last person I chose, while they still share with me', () {
      final state = _signedIn('f1');
      final other = state.patients.firstWhere((p) => p.id != state.patient?.id);
      state.selectPatient(other.id);
      expect(state.patient?.id, other.id);
      state.selectPatient('someone-who-stopped-sharing');
      expect(state.patient?.id, isNot('someone-who-stopped-sharing')); // falls back
    });

    test('everyone can record for themselves, a doctor included', () {
      final state = _signedIn('d1');
      expect(state.canRecord('d1'), isTrue);
      expect(state.canRecord('p1'), isFalse); // a doctor with "view" only
      expect(state.visibleTabs, contains(AppTab.record));
    });
  });

  group('the people list', () {
    test('comes from the server overview, attention first', () {
      final state = _signedIn('d1');
      final now = DateTime.now();
      state.overview = [
        _overview('d1', me: true, permission: 'self'),
        _overview('p2', at: now.subtract(const Duration(hours: 1))),
        _overview('p3', at: now.subtract(const Duration(days: 2)), attention: true),
        _overview('p4', at: now.subtract(const Duration(hours: 5))),
      ];
      expect(state.peopleStatus.map((s) => s.person.id), ['p3', 'p2', 'p4', 'd1']);
      expect(state.peopleStatus.first.needsAttention, isTrue);
      expect(state.peopleStatus.first.level, Level.high);
    });

    test('is worked out from the phone when the server has not answered', () {
      final state = _signedIn('d1');
      expect(state.overview, isEmpty);
      final rows = state.peopleStatus;
      expect(rows.map((s) => s.person.id), containsAll(['p1', 'p2', 'p3', 'p4']));
      expect(rows.firstWhere((s) => s.person.id == 'p4').needsAttention, isTrue); // blood pressure trending up
    });

    test('worstLevel: any high beats any low beats normal', () {
      expect(worstLevel(systolic: 150, diastolic: 80), Level.high);
      expect(worstLevel(systolic: 120, diastolic: 55), Level.low);
      expect(worstLevel(systolic: 118, diastolic: 76, pulse: 70, glucose: 100), Level.normal);
      expect(worstLevel(), isNull);
    });
  });

  group('Home screen', () {
    testWidgets('a user sees themselves with an "Me" label, today and the add button', (tester) async {
      final state = _signedIn('p1');
      await _open(tester, state);
      expect(find.text('Sok Chantha · Me'), findsOneWidget);
      expect(find.text('Not recorded yet today'), findsOneWidget);
      expect(find.text('Record now'), findsOneWidget);
      expect(find.text('History'), findsWidgets);
      expect(find.text('Data sharing'), findsOneWidget);
      expect(find.textContaining('Needs attention ('), findsNothing); // that is the doctor's list
    });

    testWidgets('someone who only has view access sees the person but no add button', (tester) async {
      final state = _signedIn('f1');
      await _open(tester, state);
      expect(find.text('Record now'), findsNothing);
      expect(find.text(state.i18n.name(state.patient!)), findsWidgets);
    });

    testWidgets('the name chip switches person, and the choice is kept', (tester) async {
      final state = _signedIn('f1');
      await _open(tester, state);
      final first = state.patient!;
      final other = state.patients.firstWhere((p) => p.id != first.id);

      await tester.tap(find.byIcon(Mdi.chevronDown));
      await tester.pumpAndSettle();
      expect(find.text('Choose a person'), findsOneWidget);
      await tester.tap(find.text(state.i18n.name(other)).last);
      await tester.pumpAndSettle();

      expect(find.text('Choose a person'), findsNothing);
      expect(state.patient?.id, other.id);
      expect(state.selectedPatientId, other.id);
    });

    testWidgets('a doctor sees a list, needs-attention first, with a filter', (tester) async {
      final state = _signedIn('d1');
      await _open(tester, state);
      expect(find.text('All (4)'), findsOneWidget);
      expect(find.textContaining('Needs attention ('), findsOneWidget);
      expect(find.text('Record now'), findsNothing); // a doctor with no readings of their own
      await tester.tap(find.textContaining('Needs attention ('));
      await tester.pumpAndSettle();
      expect(find.text(state.i18n.name(state.userById('p4'))), findsOneWidget);
    });

    testWidgets('the connections icon on the top left opens data sharing, with a badge for waiting requests', (tester) async {
      final state = _signedIn('p1');
      state.pendingRequests = 2;
      await _open(tester, state);
      expect(find.byType(Badge), findsWidgets);
      await tester.tap(find.bySemanticsLabel('Connections'));
      await tester.pumpAndSettle();
      expect(find.byType(SharingScreen), findsOneWidget);
    });

    testWidgets('the "!" button explains the page', (tester) async {
      final state = _signedIn('p1');
      await _open(tester, state);
      await tester.tap(find.byIcon(Mdi.informationOutline));
      await tester.pumpAndSettle();
      expect(find.textContaining('one person at a time'), findsOneWidget);
    });
  });
}
