import 'package:flutter_test/flutter_test.dart';

import 'package:ehealth_mobile/screens/record/ocr/bp_parser.dart';
import 'package:ehealth_mobile/screens/record/ocr/ocr_token.dart';

void main() {
  OcrToken tk(String text, double x, double y, {double h = 40, double w = 80, double? conf = 95}) =>
      OcrToken(text, x, y, w, h, conf);

  List<OcrToken> bpScreen({String sys = '132', String dia = '84', String pul = '72', double conf = 95}) => [
        tk('SYS', 10, 20, h: 14, w: 40),
        tk(sys, 200, 10, h: 60, conf: conf),
        tk('DIA', 10, 120, h: 14, w: 40),
        tk(dia, 200, 110, h: 60, conf: conf),
        tk('PUL', 10, 220, h: 14, w: 40),
        tk(pul, 200, 210, h: 60, conf: conf),
      ];

  group('parseBp — same cases as the Python bench', () {
    test('clear screen', () {
      final r = parseBp(bpScreen());
      expect(r.values, {'systolic': 132, 'diastolic': 84, 'pulse': 72});
      expect(r.fallback, isFalse);
      expect(r.flagged, isEmpty);
    });

    test('no labels uses top-to-bottom order', () {
      final r = parseBp(bpScreen().where((t) => RegExp(r'^\d+$').hasMatch(t.text)).toList());
      expect(r.values, {'systolic': 132, 'diastolic': 84, 'pulse': 72});
    });

    test('labels win over vertical order', () {
      final tokens = [
        tk('PUL', 10, 20, h: 14),
        tk('72', 200, 10, h: 60),
        tk('SYS', 10, 120, h: 14),
        tk('132', 200, 110, h: 60),
        tk('DIA', 10, 220, h: 14),
        tk('84', 200, 210, h: 60),
      ];
      expect(parseBp(tokens).values, {'systolic': 132, 'diastolic': 84, 'pulse': 72});
    });

    test('low confidence field is flagged, not dropped', () {
      final tokens = bpScreen();
      tokens[5] = tk('72', 200, 210, h: 60, conf: 60);
      final r = parseBp(tokens);
      expect(r.pulse, 72);
      expect(r.flagged, {'pulse'});
      expect(r.fallback, isFalse);
    });

    test('value outside safe limits is never filled', () {
      final r = parseBp(bpScreen(sys: '432'));
      expect(r.systolic, isNull);
      expect(r.flagged, contains('systolic'));
      expect(r.fallback, isTrue);
    });

    test('systolic not above diastolic falls back', () {
      final r = parseBp(bpScreen(sys: '80', dia: '120'));
      expect(r.fallback, isTrue);
      expect(r.flagged, {'systolic', 'diastolic'});
    });

    test('two values only falls back', () {
      final r = parseBp(bpScreen().where((t) => t.text != 'DIA' && t.text != '84').toList());
      expect(r.fallback, isTrue);
      expect(r.flagged, contains('diastolic'));
    });

    test('letter for digit is fixed and flagged', () {
      final r = parseBp(bpScreen(sys: 'i20', pul: '7Z'));
      expect(r.systolic, 120);
      expect(r.pulse, 72);
      expect(r.flagged, {'systolic', 'pulse'});
    });

    test('small numbers are ignored', () {
      final tokens = [...bpScreen(), tk('24', 300, 300, h: 12)];
      expect(parseBp(tokens).values, {'systolic': 132, 'diastolic': 84, 'pulse': 72});
    });

    test('Omron layout: smaller pulse (45% height) and trailing bar are read', () {
      final tokens = [
        tk('140|', 200, 10, h: 60),
        tk('90', 200, 90, h: 60),
        tk('98', 210, 170, h: 27),
        tk('120', 300, 40, h: 14),
      ];
      final r = parseBp(tokens);
      expect(r.values, {'systolic': 140, 'diastolic': 90, 'pulse': 98});
      expect(r.fallback, isFalse);
    });

    test('nothing read falls back', () {
      final r = parseBp(const []);
      expect(r.fallback, isTrue);
      expect(r.values, isEmpty);
    });
  });
}
