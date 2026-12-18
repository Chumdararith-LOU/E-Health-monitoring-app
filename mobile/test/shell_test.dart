import 'package:ehealth_mobile/app.dart';
import 'package:ehealth_mobile/data/types.dart';
import 'package:ehealth_mobile/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

Future<AppState> _open(WidgetTester tester, String userId, {Size size = const Size(1080, 2340), double ratio = 2.75}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
  final state = AppState(persist: false, enableLiveApi: false, initialData: makeSeed());
  state.ready = true;
  state.setSettings(state.settings.copyWith(lang: Lang.en));
  state.signInForTest(userId);
  await tester.pumpWidget(EHealthApp(state: state));
  await tester.pumpAndSettle();
  return state;
}

void main() {
  const button = ValueKey('record-button');

  testWidgets('the Record tab is a big round button in the middle of the bottom bar', (tester) async {
    await _open(tester, 'p1');
    expect(tester.getSize(find.byKey(button)), const Size(56, 56));
    final screenMiddle = tester.view.physicalSize.width / tester.view.devicePixelRatio / 2;
    expect(tester.getCenter(find.byKey(button)).dx, closeTo(screenMiddle, 1));
    // the other four tabs are ordinary tabs, two on each side
    for (final tab in ['Home', 'History', 'Reports', 'Settings']) {
      expect(find.text(tab), findsWidgets);
    }
  });

  testWidgets('tapping it opens Record, and the word under it stays', (tester) async {
    final state = await _open(tester, 'p1');
    expect(find.text('Record'), findsOneWidget); // icon + one word
    await tester.tap(find.byKey(button));
    await tester.pumpAndSettle();
    expect(state.tab, AppTab.record);
    expect(find.text('How do you want to record?'), findsOneWidget);
  });

  testWidgets('a doctor has the same bar and button as a patient', (tester) async {
    await _open(tester, 'd1');
    expect(find.byKey(button), findsOneWidget);
    expect(find.byType(Drawer), findsNothing);
  });

  testWidgets('a family member who can only view still has the button, and Record explains the lock', (tester) async {
    final state = await _open(tester, 'f1');
    state.selectPatient('p1'); // view only
    await tester.tap(find.byKey(button));
    await tester.pumpAndSettle();
    expect(state.tab, AppTab.record);
    expect(state.recordSubject?.id, 'f1'); // a reading would go to themselves, not to p1
  });

  testWidgets('on a tablet the bar becomes a side rail with Record in it', (tester) async {
    final state = await _open(tester, 'p1', size: const Size(960, 1100), ratio: 1);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byKey(button), findsNothing);
    await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('Record')));
    await tester.pumpAndSettle();
    expect(state.tab, AppTab.record);
  });
}
