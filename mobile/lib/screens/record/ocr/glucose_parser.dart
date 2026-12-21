// US-08 / #71: read the glucose value and unit from OCR tokens (Owner: Phak).
//
// A port of parse_glucose() in tools/ocr-bench/ocrbench/parse.py. Keep the two
// in step: the benchmark scores the parser, so a rule changed here and not there
// makes the benchmark result wrong.
//
// Rules (FR-06, FR-08, US-09):
//  - the reading is the tallest number on the screen; small ones (time, date) are ignored
//  - a value outside the safe limits is never pre-filled → fallback to typing
//  - a field the engine was unsure about is flagged → the form says "please check"
//  - the unit is read from the screen ("mg/dL", "mmol/L"); if it is not seen it
//    is guessed from the decimal point and flagged

import '../../../data/ranges.dart';
import '../../../data/types.dart';
import 'ocr_token.dart';

/// Below this confidence (0–100) a field is flagged "please check".
const double lowConfidence = 80;

/// Numbers smaller than this share of the tallest number are ignored.
const double tallRatio = 0.55;

enum GlucoseUnit { mgdl, mmol }

class GlucoseResult {
  const GlucoseResult({this.value, this.unit, this.flagged = const <String>{}, this.fallback = false, this.reason = ''});

  /// As shown on the meter, in [unit].
  final double? value;
  final GlucoseUnit? unit;

  /// 'glucose' and/or 'unit'.
  final Set<String> flagged;

  /// True → manual entry with the photo still visible (US-09).
  final bool fallback;
  final String reason;

  /// The value in mg/dL, the unit the reading form and the API store.
  double? get mgdl {
    final v = value;
    if (v == null) return null;
    return unit == GlucoseUnit.mmol ? (v * mmolFactor).roundToDouble() : v;
  }

  /// Fields the reading form should mark "please check" (Prefill.lowConfidence).
  /// A guessed unit makes the value itself doubtful, so it flags 'glucose' too.
  Set<String> get lowConfidenceFields => flagged.isEmpty ? const <String>{} : const <String>{'glucose'};

  @override
  String toString() => 'GlucoseResult(value: $value, unit: $unit, flagged: $flagged, fallback: $fallback, reason: $reason)';
}

final _num = RegExp(r'^\d{1,3}(?:[.,]\d)?$');
final _lookalikeChars = RegExp(r'^[0-9OoDQlIi|SsBZ.,]{1,4}$');
final _hasDigit = RegExp(r'\d');
const _lookalike = {
  'O': '0', 'o': '0', 'D': '0', 'Q': '0', //
  'l': '1', 'I': '1', 'i': '1', '|': '1',
  'S': '5', 's': '5', 'B': '8', 'Z': '2',
};
final _mmol = RegExp(r'mm[o0]l');
final _mgdl = RegExp(r'm\s*g\s*[/l]?\s*d\s*[l1i]?');

class _Num {
  const _Num(this.token, this.value, this.corrected);
  final OcrToken token;
  final double value;

  /// A look-alike letter was swapped for a digit (O → 0, l → 1, …).
  final bool corrected;
}

_Num? _number(OcrToken tok) {
  final t = tok.text.trim();
  if (_num.hasMatch(t)) return _Num(tok, double.parse(t.replaceAll(',', '.')), false);
  if (_lookalikeChars.hasMatch(t) && _hasDigit.hasMatch(t)) {
    final fixed = t.split('').map((c) => _lookalike[c] ?? c).join();
    if (_num.hasMatch(fixed)) return _Num(tok, double.parse(fixed.replaceAll(',', '.')), true);
  }
  return null;
}

List<_Num> _tallNumbers(List<OcrToken> tokens) {
  final found = [for (final t in tokens) _number(t)].whereType<_Num>().toList();
  if (found.isEmpty) return found;
  final tallest = found.map((n) => n.token.h).reduce((a, b) => a > b ? a : b);
  return found.where((n) => n.token.h >= tallRatio * tallest).toList();
}

bool _unsure(_Num n) => n.corrected || (n.token.conf != null && n.token.conf! < lowConfidence);

double _round1(double v) => (v * 10).round() / 10;

GlucoseResult parseGlucose(List<OcrToken> tokens) {
  final nums = _tallNumbers(tokens);
  if (nums.isEmpty) return const GlucoseResult(fallback: true, reason: 'no number found');

  nums.sort((a, b) => b.token.h.compareTo(a.token.h));
  final best = nums.first;
  final flagged = <String>{};
  if (nums.length > 1 && nums[1].token.h >= 0.9 * best.token.h) {
    flagged.add('glucose'); // two numbers of the same size: which one is the reading?
  }

  final text = tokens.map((t) => t.text.toLowerCase()).join(' ');
  final GlucoseUnit unit;
  if (_mmol.hasMatch(text)) {
    unit = GlucoseUnit.mmol;
  } else if (_mgdl.hasMatch(text)) {
    unit = GlucoseUnit.mgdl;
  } else {
    final raw = best.token.text;
    unit = raw.contains('.') || raw.contains(',') ? GlucoseUnit.mmol : GlucoseUnit.mgdl;
    flagged.add('unit'); // the unit was not seen on the screen, we guessed
  }

  final safe = measures[MeasureKey.glucose]!;
  final lo = unit == GlucoseUnit.mmol ? _round1(safe.safeMin / mmolFactor) : safe.safeMin;
  final hi = unit == GlucoseUnit.mmol ? _round1(safe.safeMax / mmolFactor) : safe.safeMax;
  if (best.value < lo || best.value > hi) {
    return GlucoseResult(
      unit: unit,
      flagged: {...flagged, 'glucose'},
      fallback: true,
      reason: '${best.value} ${unit.name} is outside $lo to $hi',
    );
  }

  if (_unsure(best)) flagged.add('glucose');
  return GlucoseResult(value: best.value, unit: unit, flagged: flagged);
}
