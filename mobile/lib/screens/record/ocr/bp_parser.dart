// US-07: read SYS / DIA / PULSE from BP monitor OCR tokens (Owner: Phak).
//
// A port of parse_bp() in tools/ocr-bench/ocrbench/parse.py. Keep the two
// in step: the benchmark scores the parser, so a rule changed here and not there
// makes the benchmark result wrong.

import 'dart:math' as math;

import '../../../data/ranges.dart';
import '../../../data/types.dart';
import 'glucose_parser.dart' show lowConfidence;
import 'ocr_token.dart';

/// Pulse on Omron/Microlife BP monitors is ~40–50% the height of SYS/DIA.
const double _bpTallRatio = 0.35;

class BpResult {
  const BpResult({
    this.systolic,
    this.diastolic,
    this.pulse,
    this.flagged = const <String>{},
    this.fallback = false,
    this.reason = '',
  });

  final double? systolic;
  final double? diastolic;
  final double? pulse;

  /// Subset of {'systolic', 'diastolic', 'pulse'}.
  final Set<String> flagged;

  /// True → manual entry with the photo still visible (US-09).
  final bool fallback;
  final String reason;

  Map<String, double> get values => {
        if (systolic != null) 'systolic': systolic!,
        if (diastolic != null) 'diastolic': diastolic!,
        if (pulse != null) 'pulse': pulse!,
      };

  @override
  String toString() =>
      'BpResult(sys: $systolic, dia: $diastolic, pulse: $pulse, flagged: $flagged, fallback: $fallback, reason: $reason)';
}

final _num = RegExp(r'^\d{1,3}(?:[.,]\d)?$');
final _lookalikeChars = RegExp(r'^[0-9OoDQlIi|SsBZ.,]{1,4}$');
final _hasDigit = RegExp(r'\d');
const _lookalike = {
  'O': '0', 'o': '0', 'D': '0', 'Q': '0', //
  'l': '1', 'I': '1', 'i': '1', '|': '1',
  'S': '5', 's': '5', 'B': '8', 'Z': '2',
};

final _labels = <String, RegExp>{
  'systolic': RegExp(r'^sys\w*$', caseSensitive: false),
  'diastolic': RegExp(r'^dia\w*$', caseSensitive: false),
  'pulse': RegExp(r'^(pul\w*|pr)$', caseSensitive: false),
};

class _Num {
  const _Num(this.token, this.value, this.corrected);
  final OcrToken token;
  final double value;
  final bool corrected;
}

_Num? _number(OcrToken tok) {
  final t = tok.text.trim().replaceAll(RegExp(r'[.,:|]+$'), '');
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
  final tallest = found.map((n) => n.token.h).reduce(math.max);
  return found.where((n) => n.token.h >= _bpTallRatio * tallest).toList();
}

bool _overlap(OcrToken a, OcrToken b) => math.min(a.y + a.h, b.y + b.h) - math.max(a.y, b.y) > 0;

bool _unsure(_Num n) => n.corrected || (n.token.conf != null && n.token.conf! < lowConfidence);

BpResult parseBp(List<OcrToken> tokens) {
  final nums = _tallNumbers(tokens);
  final assigned = <String, int>{};

  for (final entry in _labels.entries) {
    final label = tokens.cast<OcrToken?>().firstWhere(
          (t) => entry.value.hasMatch(t!.text.trim().replaceAll(RegExp(r'^[ .:/]+|[ .:/]+$'), '')),
          orElse: () => null,
        );
    if (label == null) continue;
    final rows = [
      for (var i = 0; i < nums.length; i++)
        if (!assigned.containsValue(i) && _overlap(label, nums[i].token)) i,
    ];
    if (rows.isNotEmpty) {
      rows.sort((a, b) => (nums[a].token.cy - label.cy).abs().compareTo((nums[b].token.cy - label.cy).abs()));
      assigned[entry.key] = rows.first;
    }
  }

  // Labels missing or misaligned: take the 3 tallest numbers, top to bottom = SYS, DIA, PULSE.
  if (assigned.length < 3 && nums.length >= 3) {
    final top3 = [for (var i = 0; i < nums.length; i++) i]
      ..sort((a, b) => nums[b].token.h.compareTo(nums[a].token.h));
    final order = top3.take(3).toList()..sort((a, b) => nums[a].token.cy.compareTo(nums[b].token.cy));
    assigned
      ..clear()
      ..['systolic'] = order[0]
      ..['diastolic'] = order[1]
      ..['pulse'] = order[2];
  }

  final outValues = <String, double>{};
  final flagged = <String>{};
  const keys = {
    'systolic': MeasureKey.systolic,
    'diastolic': MeasureKey.diastolic,
    'pulse': MeasureKey.pulse,
  };

  for (final entry in keys.entries) {
    final name = entry.key;
    final idx = assigned[name];
    if (idx == null) {
      flagged.add(name);
      continue;
    }
    final n = nums[idx];
    final safe = measures[entry.value]!;
    if (n.value < safe.safeMin || n.value > safe.safeMax) {
      flagged.add(name);
      continue;
    }
    outValues[name] = n.value;
    if (_unsure(n)) flagged.add(name);
  }

  final sys = outValues['systolic'];
  final dia = outValues['diastolic'];
  var fallback = false;
  var reason = '';
  if (sys != null && dia != null && sys <= dia) {
    flagged.addAll(const ['systolic', 'diastolic']);
    fallback = true;
    reason = 'systolic is not above diastolic';
  } else if (outValues.length < 3) {
    fallback = true;
    reason = 'read ${outValues.length} of 3 values';
  }

  return BpResult(
    systolic: sys,
    diastolic: dia,
    pulse: outValues['pulse'],
    flagged: flagged,
    fallback: fallback,
    reason: reason,
  );
}
