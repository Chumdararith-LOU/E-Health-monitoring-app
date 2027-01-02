import 'package:ehealth_mobile/data/types.dart';
import 'package:ehealth_mobile/screens/record/ocr/roi_crop_view.dart';
import 'package:ehealth_mobile/screens/record/ocr_screen.dart';
import 'package:ehealth_mobile/screens/record/reading_form_screen.dart';
import 'package:ehealth_mobile/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

Future<AppState> _makeState({Lang lang = Lang.en}) async {
  final state = AppState(persist: false, enableLiveApi: false, initialData: makeSeed());
  await state.load();
  state.setSettings(state.settings.copyWith(lang: lang));
  state.signInForTest('p1');
  return state;
}

Widget _wrap(AppState state, Widget child) => AppScope(
      state: state,
      child: MaterialApp(home: child),
    );

void main() {
  testWidgets('US-07: BP OCR screen shows camera/gallery buttons and pre-fills 132/84/72 on clear demo photo',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 900);
    addTearDown(tester.view.reset);

    final state = await _makeState(lang: Lang.en);
    await tester.pumpWidget(_wrap(state, const OcrScreen(device: OcrDevice.bp, patientId: 'p1')));
    await tester.pumpAndSettle();

    expect(find.text(state.i18n.t('ocrTitleBp')), findsOneWidget);
    expect(find.text(state.i18n.t('openCamera')), findsOneWidget);
    expect(find.text(state.i18n.t('chooseGallery')), findsOneWidget);

    final clearBtn = find.text(state.i18n.t('demoPhotoClear'));
    await tester.ensureVisible(clearBtn);
    await tester.pumpAndSettle();
    await tester.tap(clearBtn);
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();

    expect(find.byType(ReadingFormScreen), findsOneWidget);
    final texts = tester
        .widgetList<TextField>(find.byType(TextField))
        .map((f) => f.controller?.text)
        .toList();
    expect(texts, containsAll(['132', '84', '72']));
  });

  testWidgets('US-09: BP OCR blurry photo shows fallback and lets user type numbers with photo visible',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 900);
    addTearDown(tester.view.reset);

    final state = await _makeState(lang: Lang.en);
    await tester.pumpWidget(_wrap(state, const OcrScreen(device: OcrDevice.bp, patientId: 'p1')));
    await tester.pumpAndSettle();

    final blurryBtn = find.text(state.i18n.t('demoPhotoBlurry'));
    await tester.ensureVisible(blurryBtn);
    await tester.pumpAndSettle();
    await tester.tap(blurryBtn);
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();

    expect(find.text(state.i18n.t('ocrFailTitle')), findsOneWidget);
    await tester.tap(find.text(state.i18n.t('typeInstead')));
    await tester.pumpAndSettle();

    expect(find.byType(ReadingFormScreen), findsOneWidget);
  });

  testWidgets('US-08: Glucose OCR screen pre-fills 118 mg/dL on clear demo photo', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 900);
    addTearDown(tester.view.reset);

    final state = await _makeState(lang: Lang.en);
    await tester.pumpWidget(_wrap(state, const OcrScreen(device: OcrDevice.glucose, patientId: 'p1')));
    await tester.pumpAndSettle();

    expect(find.text(state.i18n.t('ocrTitleGlu')), findsOneWidget);
    final clearBtn = find.text(state.i18n.t('demoPhotoClear'));
    await tester.ensureVisible(clearBtn);
    await tester.pumpAndSettle();
    await tester.tap(clearBtn);
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();

    expect(find.byType(ReadingFormScreen), findsOneWidget);
    final texts = tester
        .widgetList<TextField>(find.byType(TextField))
        .map((f) => f.controller?.text)
        .toList();
    expect(texts, contains('118'));
  });

  testWidgets('US-15: BP OCR screen renders default Khmer labels cleanly', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 900);
    addTearDown(tester.view.reset);

    final state = await _makeState(lang: Lang.km);
    await tester.pumpWidget(_wrap(state, const OcrScreen(device: OcrDevice.bp, patientId: 'p1')));
    await tester.pumpAndSettle();

    expect(find.text(state.i18n.t('ocrTitleBp')), findsOneWidget);
    expect(find.text(state.i18n.t('chooseGallery')), findsOneWidget);
    expect(find.text(state.i18n.t('openCamera')), findsOneWidget);
  });

  testWidgets('RoiCropView renders BP 3-row viewfinder guides and updates rect on drag', (tester) async {
    Rect latest = const Rect.fromLTRB(0.2, 0.2, 0.8, 0.8);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RoiCropView(
            imagePath: '/nonexistent/sample.png',
            initialRect: latest,
            quarterTurns: 1,
            showBpGuides: true,
            onChanged: (r) => latest = r,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(RoiCropView), findsOneWidget);
    final rotated = tester.widget<RotatedBox>(find.byType(RotatedBox));
    expect(rotated.quarterTurns, 1);

    // Drag the center of the crop box rightwards and verify onChanged fires.
    final center = tester.getCenter(find.byType(RoiCropView));
    await tester.dragFrom(center, const Offset(30, 0));
    await tester.pump();
    expect(latest.left, greaterThan(0.2));
  });
}
