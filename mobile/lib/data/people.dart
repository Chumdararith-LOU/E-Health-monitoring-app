// The people one account can look at (itself, and everyone who shares with it), each with the
// numbers Home needs. Built from the server's overview, or from the phone's own readings when
// the server has not answered yet.

import 'ranges.dart';
import 'types.dart';

class PersonStatus {
  const PersonStatus({
    required this.person,
    required this.isMe,
    required this.canWrite,
    this.latestAt,
    this.systolic,
    this.diastolic,
    this.pulse,
    this.glucose,
    this.level,
    this.recordedToday = false,
    this.outOfRange7 = 0,
    this.missed7 = 0,
    this.needsAttention = false,
  });

  final AppUser person;
  final bool isMe;

  /// I may add readings for them.
  final bool canWrite;

  /// When their newest reading was taken; null when there is none.
  final DateTime? latestAt;
  final double? systolic;
  final double? diastolic;
  final double? pulse;
  final double? glucose;

  /// How the newest reading rates: high, low or normal.
  final Level? level;
  final bool recordedToday;
  final int outOfRange7;
  final int missed7;
  final bool needsAttention;

  bool get hasData => latestAt != null;
  bool get hasBp => systolic != null && diastolic != null;
}

/// The worst of the values: any high beats any low beats normal. Null when there are none.
Level? worstLevel({double? systolic, double? diastolic, double? pulse, double? glucose}) {
  final levels = <Level>[
    for (final entry in {
      MeasureKey.systolic: systolic,
      MeasureKey.diastolic: diastolic,
      MeasureKey.pulse: pulse,
      MeasureKey.glucose: glucose,
    }.entries)
      if (levelOf(entry.key, entry.value) case final level?) level,
  ];
  if (levels.isEmpty) return null;
  if (levels.contains(Level.high)) return Level.high;
  if (levels.contains(Level.low)) return Level.low;
  return levels.contains(Level.belowTarget) ? Level.belowTarget : Level.normal;
}

/// Attention first, then the newest data, people with no data last. Same order as the server.
int comparePeople(PersonStatus a, PersonStatus b) {
  if (a.needsAttention != b.needsAttention) return a.needsAttention ? -1 : 1;
  final x = a.latestAt;
  final y = b.latestAt;
  if (x != null && y != null) {
    final byTime = y.compareTo(x);
    if (byTime != 0) return byTime;
  } else if (x != null || y != null) {
    return x != null ? -1 : 1;
  }
  return a.person.nameEn.compareTo(b.person.nameEn);
}
