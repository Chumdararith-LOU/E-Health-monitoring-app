// US-08 / #71: glucose parser. The first group repeats the glucose cases in
// tools/ocr-bench/tests/test_parse.py, so the app and the benchmark agree.
// Expected results of the other cases were taken from the Python parser.

import 'dart:convert';

import 'package:ehealth_mobile/screens/record/ocr/glucose_parser.dart';
import 'package:ehealth_mobile/screens/record/ocr/ocr_token.dart';
import 'package:flutter_test/flutter_test.dart';

OcrToken tk(String text, double x, double y, {double h = 40, double w = 80, double? conf = 95}) =>
    OcrToken(text, x, y, w, h, conf);

final mgdlLabel = tk('mg/dL', 200, 300, h: 14);

void main() {
  group('same cases as the Python bench', () {
    test('mg/dL screen with label and time', () {
      final r = parseGlucose([tk('GLU', 10, 10, h: 14), tk('118', 100, 100, h: 80), tk('07:05', 10, 300, h: 14), mgdlLabel]);
      expect(r.value, 118);
      expect(r.unit, GlucoseUnit.mgdl);
      expect(r.flagged, isEmpty);
      expect(r.fallback, isFalse);
    });

    test('mmol/L screen', () {
      final r = parseGlucose([tk('6.5', 100, 100, h: 80), tk('mmol/L', 200, 300, h: 14)]);
      expect(r.value, 6.5);
      expect(r.unit, GlucoseUnit.mmol);
    });

    test('unit with OCR noise is still recognised', () {
      final r = parseGlucose([tk('118', 100, 100, h: 80), tk('mg/d1', 200, 300, h: 14)]);
      expect(r.unit, GlucoseUnit.mgdl);
    });

    test('missing unit is guessed and flagged', () {
      final r = parseGlucose([tk('118', 100, 100, h: 80)]);
      expect(r.unit, GlucoseUnit.mgdl);
      expect(r.flagged, {'unit'});
    });

    test('lost decimal point (6.5 read as 65 mmol/L) falls back', () {
      final r = parseGlucose([tk('65', 100, 100, h: 80), tk('mmol/L', 200, 300, h: 14)]);
      expect(r.fallback, isTrue);
    });

    test('two equally big numbers are flagged', () {
      final r = parseGlucose([tk('118', 100, 100, h: 80), tk('120', 100, 250, h: 78), tk('mg/dL', 200, 400, h: 14)]);
      expect(r.flagged, contains('glucose'));
    });

    test('no number falls back', () {
      expect(parseGlucose([tk('GLU', 10, 10, h: 14)]).fallback, isTrue);
    });
  });

  group('more cases', () {
    test('a look-alike letter is fixed and flagged (1l8 → 118)', () {
      final r = parseGlucose([tk('1l8', 100, 100, h: 80), mgdlLabel]);
      expect(r.value, 118);
      expect(r.flagged, {'glucose'});
    });

    test('low confidence is flagged, not dropped', () {
      final r = parseGlucose([tk('118', 100, 100, h: 80, conf: 60), mgdlLabel]);
      expect(r.value, 118);
      expect(r.flagged, {'glucose'});
    });

    test('no confidence (iOS) is not flagged', () {
      final r = parseGlucose([tk('118', 100, 100, h: 80, conf: null), mgdlLabel]);
      expect(r.flagged, isEmpty);
    });

    test('values outside the safe limits are never filled (FR-06)', () {
      for (final v in ['700', '19']) {
        final r = parseGlucose([tk(v, 100, 100, h: 80), mgdlLabel]);
        expect(r.fallback, isTrue, reason: v);
        expect(r.value, isNull, reason: v);
      }
    });

    test('decimal comma is read as mmol/L', () {
      final r = parseGlucose([tk('5,4', 100, 100, h: 80), tk('mmol/L', 200, 300, h: 14)]);
      expect(r.value, 5.4);
      expect(r.unit, GlucoseUnit.mmol);
      expect(r.flagged, isEmpty);
    });

    test('decimal point without a unit is guessed as mmol/L and flagged', () {
      final r = parseGlucose([tk('6.5', 100, 100, h: 80)]);
      expect(r.unit, GlucoseUnit.mmol);
      expect(r.flagged, {'unit'});
    });

    test('"HI" on the screen is not a number → typing', () {
      expect(parseGlucose([tk('HI', 100, 100, h: 80), mgdlLabel]).fallback, isTrue);
    });

    test('small numbers (time, memory number) are ignored', () {
      final r = parseGlucose([tk('118', 100, 100, h: 80), tk('7', 10, 10, h: 20), mgdlLabel]);
      expect(r.value, 118);
      expect(r.flagged, isEmpty);
    });

    test('truncated or noisy mg/dL unit is still recognised without flagging', () {
      for (final noisy in ['mg/d1', 'mgldL', 'mg/d']) {
        final r = parseGlucose([tk('118', 100, 100, h: 80), tk(noisy, 200, 300, h: 14)]);
        expect(r.unit, GlucoseUnit.mgdl);
        expect(r.flagged, isEmpty);
      }
    });
  });

  group('hand-over to the reading form (Prefill)', () {
    test('mg/dL is handed over as is, nothing to check', () {
      final r = parseGlucose([tk('118', 100, 100, h: 80), mgdlLabel]);
      expect(r.mgdl, 118);
      expect(r.lowConfidenceFields, isEmpty);
    });

    test('mmol/L is converted to mg/dL (× 18, rounded)', () {
      final r = parseGlucose([tk('6.5', 100, 100, h: 80), tk('mmol/L', 200, 300, h: 14)]);
      expect(r.mgdl, 117);
    });

    test('a guessed unit marks the glucose field "please check"', () {
      final r = parseGlucose([tk('118', 100, 100, h: 80)]);
      expect(r.lowConfidenceFields, {'glucose'});
    });

    test('a fallback has no value to hand over', () {
      expect(parseGlucose([tk('GLU', 10, 10, h: 14)]).mgdl, isNull);
    });
  });

  test('token JSON matches what bench.py from-tokens reads', () {
    final line = jsonEncode({
      'photo': 'glu_01.jpg',
      'tokens': [tk('118', 1, 2, h: 4, w: 3, conf: 97).toJson(), tk('mg/dL', 5, 6, conf: null).toJson()],
    });
    final back = jsonDecode(line) as Map<String, dynamic>;
    final tokens = back['tokens'] as List;
    expect(tokens[0], {'text': '118', 'x': 1.0, 'y': 2.0, 'w': 3.0, 'h': 4.0, 'conf': 97.0});
    expect((tokens[1] as Map).containsKey('conf'), isFalse);
  });
}
