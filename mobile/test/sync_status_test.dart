import 'package:ehealth_mobile/data/types.dart';
import 'package:ehealth_mobile/screens/reports/reports_screen.dart';
import 'package:ehealth_mobile/state/app_state.dart';
import 'package:ehealth_mobile/theme/icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

void main() {
  Future<void> show(WidgetTester tester, bool synced) async {
    final state = AppState(persist: false, enableLiveApi: false, initialData: makeSeed());
    state.setSettings(state.settings.copyWith(lang: Lang.en));
    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(home: Scaffold(body: SyncStatus(synced: synced))),
    ));
  }

  testWidgets('a tick and one word when synced', (tester) async {
    await show(tester, true);
    expect(find.byIcon(Mdi.checkCircle), findsOneWidget);
    expect(find.text('Synced'), findsOneWidget);
    expect(find.byIcon(Mdi.closeCircle), findsNothing);
  });

  testWidgets('a cross and one word when not synced, and no technical wording', (tester) async {
    await show(tester, false);
    expect(find.byIcon(Mdi.closeCircle), findsOneWidget);
    expect(find.text('Not synced'), findsOneWidget);
    expect(find.textContaining('API'), findsNothing);
  });
}
