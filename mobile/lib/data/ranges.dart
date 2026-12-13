// FR-06. Safe input limits reject impossible values (typos).
// Normal ranges only FLAG a value; they never block saving.
//
// Adult blood pressure high thresholds follow WHO (140/90 mmHg); lower limits
// and resting pulse use common adult references. Pre-meal glucose uses the ADA
// target for many adults with diabetes; clinician targets may differ.

import 'types.dart';

class MeasureDef {
  const MeasureDef(this.unit, this.safeMin, this.safeMax, this.normalMin, this.normalMax);
  final String unit;
  final double safeMin;
  final double safeMax;
  final double normalMin;
  final double normalMax;
}

const measures = <MeasureKey, MeasureDef>{
  MeasureKey.systolic: MeasureDef('mmHg', 50, 260, 90, 139),
  MeasureKey.diastolic: MeasureDef('mmHg', 30, 160, 60, 89),
  MeasureKey.pulse: MeasureDef('bpm', 30, 220, 60, 100),
  MeasureKey.glucose: MeasureDef('mg/dL', 20, 600, 80, 130),
};

const measureOrder = MeasureKey.values;

/// mg/dL = mmol/L × 18
const mmolFactor = 18.0;

enum Level { normal, high, low, belowTarget }

Level? levelOf(MeasureKey k, double? v) {
  if (v == null) return null;
  final m = measures[k]!;
  if (k == MeasureKey.glucose && v >= 70 && v < m.normalMin) {
    return Level.belowTarget;
  }
  if (k == MeasureKey.glucose && v < 70) return Level.low;
  if (v > m.normalMax) return Level.high;
  if (v < m.normalMin) return Level.low;
  return Level.normal;
}

List<Level> periodLevels(MeasureKey k, double? min, double? max) {
  if (min == null || max == null) return const [];
  final m = measures[k]!;
  final levels = <Level>[
    if (k == MeasureKey.glucose && min < 70) Level.low,
    if (k == MeasureKey.glucose && min >= 70 && min < m.normalMin)
      Level.belowTarget,
    if (k != MeasureKey.glucose && min < m.normalMin) Level.low,
    if (max > m.normalMax) Level.high,
  ];
  return levels.isEmpty ? [Level.normal] : levels;
}

/// Worst level across a reading: high > low > below-target > normal.
Level readingLevel(Reading r) {
  var worst = Level.normal;
  for (final k in measureOrder) {
    final l = levelOf(k, r.valueOf(k));
    if (l == Level.high) return Level.high;
    if (l == Level.low) worst = Level.low;
    if (l == Level.belowTarget && worst == Level.normal) {
      worst = Level.belowTarget;
    }
  }
  return worst;
}

bool isOutOfRange(Reading r) => readingLevel(r) != Level.normal;
