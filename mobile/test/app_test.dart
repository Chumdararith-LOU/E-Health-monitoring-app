import 'package:ehealth_mobile/app.dart';
import 'package:ehealth_mobile/data/ranges.dart';
import 'package:ehealth_mobile/data/seed.dart';
import 'package:ehealth_mobile/data/stats.dart';
import 'package:ehealth_mobile/data/types.dart';
import 'package:ehealth_mobile/l10n/en.dart';
import 'package:ehealth_mobile/l10n/km.dart';
import 'package:ehealth_mobile/l10n/modules/accounts.dart';
import 'package:ehealth_mobile/l10n/modules/ocr.dart';
import 'package:ehealth_mobile/l10n/modules/readings.dart';
import 'package:ehealth_mobile/l10n/modules/reports.dart';
import 'package:ehealth_mobile/l10n/modules/shared.dart';
import 'package:ehealth_mobile/l10n/strings.dart';
import 'package:ehealth_mobile/state/app_state.dart';
import 'package:ehealth_mobile/widgets/controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
      'Khmer and English have the same string keys in every module without duplicates',
      () {
    final modules = [
      ('shared', sharedKm, sharedEn),
      ('accounts', accountsKm, accountsEn),
      ('readings', readingsKm, readingsEn),
      ('ocr', ocrKm, ocrEn),
      ('reports', reportsKm, reportsEn),
    ];

    final seen = <String, String>{};
    for (final (name, modKm, modEn) in modules) {
      expect(modKm.keys.toSet(), modEn.keys.toSet(),
          reason: '$name key mismatch');
      for (final key in modKm.keys) {
        expect(seen.containsKey(key), isFalse,
            reason: 'duplicate key "$key" in $name and ${seen[key]}');
        seen[key] = name;
        expect(modKm[key]!.trim(), isNotEmpty,
            reason: 'empty km value for $key');
        expect(modEn[key]!.trim(), isNotEmpty,
            reason: 'empty en value for $key');
      }
    }

    expect(km.keys.toSet(), en.keys.toSet());
    expect(seen.length, km.length);
  });

  test('Khmer numerals convert round-trip', () {
    expect(toKhmerDigits('120/80'), '១២០/៨០');
    expect(fromKhmerDigits('១២០/៨០'), '120/80');
  });

  test('Khmer and English have matching {placeholder} tokens in every key', () {
    final re = RegExp(r'\{[a-zA-Z0-9_]+\}');
    List<String> tokens(String s) =>
        re.allMatches(s).map((m) => m.group(0)!).toList()..sort();
    for (final key in km.keys) {
      expect(tokens(km[key]!), tokens(en[key]!),
          reason: 'placeholder mismatch for $key');
    }
  });

  test('default language is Khmer and language/numeral settings round-trip',
      () {
    const defaults = Settings();
    expect(defaults.lang, Lang.km);
    expect(defaults.numerals, Numerals.western);

    final switched = defaults.copyWith(lang: Lang.en, numerals: Numerals.khmer);
    final restored =
        Settings.fromJson(Map<String, dynamic>.from(switched.toJson()));
    expect(restored.lang, Lang.en);
    expect(restored.numerals, Numerals.khmer);

    final kmI18n = I18n(Lang.km, Numerals.khmer);
    expect(kmI18n.t('last7Days', {'n': 7}), '៧ ថ្ងៃចុងក្រោយ');
    final enI18n = I18n(Lang.en, Numerals.western);
    expect(enI18n.t('last7Days', {'n': 7}), 'Last 7 days');
  });

  test('seed random numbers match the JavaScript prototype', () {
    final r = seedRandom(1000);
    final got = [for (var i = 0; i < 5; i++) r().toStringAsFixed(12)];
    expect(got, [
      '0.795194906881',
      '0.827687913552',
      '0.691516105784',
      '0.880575214280',
      '0.017807392636'
    ]);
  });

  test('demo data matches the demo story', () {
    final now = DateTime(2026, 11, 25, 9);
    final data = makeSeed(now);
    List<Reading> of(String id) =>
        data.readings.where((r) => r.patientId == id).toList()
          ..sort((a, b) => b.takenAt.compareTo(a.takenAt));
    // p1 has not recorded today, p3 missed the last 3 days, p4 is flagged for the doctor
    expect(of('p1').first.takenAt.day, isNot(25));
    expect(missedDays(of('p3'), 7, now), greaterThanOrEqualTo(2));
    expect(summarize(of('p4'), now).attentionScore, greaterThan(0));
    expect(makeSeed(now).readings.length, data.readings.length);
  });

  test(
      'adult blood pressure, resting pulse, and pre-breakfast glucose levels follow their references',
      () {
    expect(levelOf(MeasureKey.systolic, 89), Level.low);
    expect(levelOf(MeasureKey.systolic, 139), Level.normal);
    expect(levelOf(MeasureKey.systolic, 140), Level.high);
    expect(levelOf(MeasureKey.diastolic, 90), Level.high);
    expect(levelOf(MeasureKey.glucose, 69), Level.low);
    expect(levelOf(MeasureKey.glucose, 70), Level.belowTarget);
    expect(levelOf(MeasureKey.glucose, 79), Level.belowTarget);
    expect(levelOf(MeasureKey.glucose, 80), Level.normal);
    expect(levelOf(MeasureKey.glucose, 130), Level.normal);
    expect(levelOf(MeasureKey.glucose, 131), Level.high);
    expect(levelOf(MeasureKey.pulse, 72), Level.normal);
    expect(periodLevels(MeasureKey.systolic, 80, 145), [Level.low, Level.high]);
    expect(periodLevels(MeasureKey.systolic, 95, 130), [Level.normal]);
    expect(periodLevels(MeasureKey.glucose, 75, 120), [Level.belowTarget]);
    expect(periodLevels(MeasureKey.systolic, null, null), isEmpty);
  });

  testWidgets('sign in as the demo patient and see today\'s status',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);

    final state = AppState(persist: false, enableLiveApi: false);
    await state.load();
    await tester.pumpWidget(EHealthApp(state: state));
    await tester.pumpAndSettle();

    expect(find.text('ចូលគណនី'), findsWidgets);
    state.setSettings(state.settings.copyWith(lang: Lang.en));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Patient').hitTestable(), 300, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Patient'));
    await tester.pumpAndSettle();
    expect(find.text('Not recorded yet today'), findsOneWidget);
    expect(find.text('Record now'), findsOneWidget);

    await tester.tap(find.text('Record now'));
    await tester.pumpAndSettle();
    expect(find.text('How do you want to record?'), findsOneWidget);
  });

  testWidgets('photo review keeps the original caretaker patient and opens glucose first', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState(persist: false, enableLiveApi: false);
    await state.load();
    state.setSettings(state.settings.copyWith(lang: Lang.en));
    state.signIn('c1');
    state.setTab(AppTab.record);
    final original = state.patient!;
    final other = state.patients.firstWhere((p) => p.id != original.id);
    await tester.pumpWidget(EHealthApp(state: state));
    await tester.pumpAndSettle();
    await tester.tap(find.text(state.i18n.t('methodPhotoGlu')));
    await tester.pumpAndSettle();
    state.selectPatient(other.id);
    await tester.pumpAndSettle();
    final sample = find.text(state.i18n.t('demoPhotoClear'));
    await tester.ensureVisible(sample);
    await tester.pumpAndSettle();
    await tester.tap(sample);
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();
    expect(find.text(state.i18n.name(original)), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller?.text, '118');
  });

  testWidgets('doctor can filter patients and switch to a tablet layout', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final state = AppState(persist: false, enableLiveApi: false);
    await state.load();
    state.setSettings(state.settings.copyWith(lang: Lang.en));
    state.signIn('d1');
    await tester.pumpWidget(EHealthApp(state: state));
    await tester.pumpAndSettle();
    expect(find.text('Record'), findsNothing);
    final filter = find.textContaining('Needs attention (');
    await tester.tap(filter);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(filter).style?.fontWeight, FontWeight.w600);
    expect(find.text('Reports'), findsNothing);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    expect(find.text('Record'), findsNothing);
    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();
    expect(state.tab, AppTab.reports);
    expect(find.byType(Drawer), findsNothing);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    expect(state.tab, AppTab.reports);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Patients'));
    await tester.pumpAndSettle();
    expect(state.tab, AppTab.home);
    expect(tester.widget<Text>(filter).style?.fontWeight, FontWeight.w600);
    tester.view.physicalSize = const Size(960, 1100);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(tester.widget<Text>(filter).style?.fontWeight, FontWeight.w600);
  });

  testWidgets(
      'reports summarize period averages instead of repeating the latest reading',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final state = AppState(persist: false, enableLiveApi: false);
    await state.load();
    await tester.pumpWidget(EHealthApp(state: state));
    await tester.pumpAndSettle();

    state.setSettings(state.settings.copyWith(lang: Lang.en));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Patient').hitTestable(), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Patient'));
    await tester.pumpAndSettle();

    final periodReadings = inRange(state.readingsOf('p1'), lastNDays(30));
    final systolicAverage = statOf(periodReadings, (r) => r.systolic).avg;
    final diastolicAverage = statOf(periodReadings, (r) => r.diastolic).avg;
    final glucoseAverage = statOf(periodReadings, (r) => r.glucose).avg;
    final pulseAverage = statOf(periodReadings, (r) => r.pulse).avg;
    state.setTab(AppTab.reports);
    await tester.pumpAndSettle();

    final i18n = I18n(Lang.en, Numerals.western);
    expect(find.text('Period overview'), findsOneWidget);
    expect(find.text('At a glance'), findsNothing);
    expect(find.text('Blood pressure'), findsWidgets);
    expect(find.text('Blood sugar'), findsWidgets);
    expect(find.text('Pulse'), findsWidgets);
    expect(find.text('${i18n.n(systolicAverage)}/${i18n.n(diastolicAverage)}'),
        findsOneWidget);
    expect(find.text(i18n.n(glucoseAverage)), findsOneWidget);
    expect(find.text(i18n.n(pulseAverage)), findsOneWidget);
    expect(find.byType(StatusBadge), findsWidgets);
    expect(find.textContaining('meal timing'), findsNothing);
  });
}
