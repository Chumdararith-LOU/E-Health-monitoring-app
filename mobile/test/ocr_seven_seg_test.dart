import 'package:flutter_test/flutter_test.dart';

import 'package:ehealth_mobile/screens/record/ocr/seven_seg_bp_reader.dart';

void main() {
  group('7-segment row grouping & filtering', () {
    test('groups 3 BP rows top-to-bottom and sorts digits left-to-right', () {
      const boxes = [
        DigitBox(120, 140, 20, 32), // PUL second digit
        DigitBox(90, 140, 20, 32), // PUL first digit
        DigitBox(115, 20, 24, 44), // SYS third digit
        DigitBox(60, 20, 10, 44), // SYS first digit ("1")
        DigitBox(82, 20, 24, 44), // SYS second digit
        DigitBox(82, 80, 24, 44), // DIA first digit
        DigitBox(115, 80, 24, 44), // DIA second digit
      ];
      final rows = groupDigitRows(boxes);
      expect(rows.length, 3);
      expect(rows[0].map((b) => b.x).toList(), [60, 82, 115]);
      expect(rows[1].map((b) => b.x).toList(), [82, 115]);
      expect(rows[2].map((b) => b.x).toList(), [90, 120]);
    });

    test('drops small label/icon boxes in the same row', () {
      const raw = [
        DigitBox(20, 35, 18, 12), // small "SYS." label
        DigitBox(80, 20, 10, 44),
        DigitBox(98, 20, 24, 44),
        DigitBox(130, 20, 24, 44),
      ];
      final cleaned = cleanRowBoxes(raw);
      expect(cleaned.length, 3);
      expect(cleaned.first.x, 80);
    });

    test('trims far-left BP indicator bar separated by wide gap (88 vs 288)', () {
      const raw = [
        DigitBox(15, 80, 10, 44), // far-left vertical indicator bar
        DigitBox(95, 80, 24, 44), // "8"
        DigitBox(126, 80, 24, 44), // "8"
      ];
      final cleaned = cleanRowBoxes(raw);
      expect(cleaned.length, 2);
      expect(cleaned.map((b) => b.x).toList(), [95, 126]);
    });

    test('caps row at 3 digits by dropping the widest-gap outlier', () {
      const raw = [
        DigitBox(35, 20, 12, 44), // outlier on left
        DigitBox(70, 20, 10, 44),
        DigitBox(88, 20, 24, 44),
        DigitBox(118, 20, 24, 44),
      ];
      final cleaned = cleanRowBoxes(raw);
      expect(cleaned.length, 3);
      expect(cleaned.map((b) => b.x).toList(), [70, 88, 118]);
    });

    test('picks centered 3-digit cluster from noisy 6-box meter crop (110)', () {
      const raw = [
        DigitBox(8, 50, 22, 52), // floral blob on far left
        DigitBox(42, 48, 18, 58), // left meter bezel
        DigitBox(82, 50, 10, 52), // "1"
        DigitBox(102, 50, 10, 52), // "1"
        DigitBox(122, 50, 24, 52), // "0"
        DigitBox(182, 48, 18, 58), // right meter bezel
      ];
      final cleaned = cleanRowBoxes(raw, imageWidth: 220);
      expect(cleaned.length, 3);
      expect(cleaned.map((b) => b.x).toList(), [82, 102, 122]);
    });

    test('merges vertically split 7-segment digit 7 without merging rows', () {
      const boxes = [
        DigitBox(110, 30, 26, 55), // SYS digit (full height, only 8px above DIA)
        DigitBox(110, 93, 24, 24), // top hook of DIA "7"
        DigitBox(126, 122, 8, 22), // bottom bar of DIA "7" (5px gap)
      ];
      final merged = mergeVerticalFragments(boxes, imageHeight: 240, maxH: 115);
      expect(merged.length, 2);
      expect(merged[0].h, 55);
      expect(merged[1].y, 93);
      expect(merged[1].h, 51);
    });

    test('drops leading heart icon separated by wider gap than the 2-digit pulse (694 -> 94)', () {
      const raw = [
        DigitBox(60, 180, 18, 34), // heart icon
        DigitBox(105, 178, 22, 38), // "9" (gap=27 > 0.45*38 and > 1.8*6)
        DigitBox(133, 178, 22, 38), // "4" (gap=6)
      ];
      final cleaned = cleanRowBoxes(raw);
      expect(cleaned.length, 2);
      expect(cleaned.map((b) => b.x).toList(), [105, 133]);
    });

    test('clips mmHg bleed on top or bottom of a digit back to the row baseline', () {
      const row = [
        DigitBox(139, 105, 23, 57), // clean "7" (y=105..162)
        DigitBox(170, 106, 27, 68), // "9" with mmHg glued at bottom (y=106..174)
      ];
      final aligned = alignRowBaseline(row);
      expect(aligned[0].h, 57);
      expect(aligned[1].y, 106);
      expect(aligned[1].h, lessThanOrEqualTo(61));
    });

    test('identifies narrow 7-segment digit 1', () {
      expect(isNarrowOne(const DigitBox(60, 20, 10, 44)), isTrue);
      expect(isNarrowOne(const DigitBox(82, 20, 24, 44)), isFalse);
    });
  });
}
