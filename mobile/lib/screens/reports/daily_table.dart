// "Day by day": one table with a row for each day and a column each for blood pressure, pulse and
// blood sugar, between the period summary and the per-measure sections of Reports.

import 'package:flutter/material.dart';

import '../../data/dates.dart';
import '../../data/types.dart';
import '../../state/app_state.dart';
import '../../widgets/widgets.dart';

/// One day with its newest value of each measure.
class DailyRow {
  const DailyRow({
    required this.day,
    required this.readingId,
    this.systolic,
    this.diastolic,
    this.pulse,
    this.glucose,
    this.count = 1,
  });

  final DateTime day;

  /// The day's newest reading: tapping the row opens it.
  final String readingId;
  final double? systolic;
  final double? diastolic;
  final double? pulse;
  final double? glucose;

  /// How many readings were taken that day.
  final int count;

  bool get hasBp => systolic != null && diastolic != null;
}

/// Groups readings by day, newest day first. Blood pressure and blood sugar are often taken in
/// separate readings on the same day, so each measure comes from the newest reading that has it.
List<DailyRow> dailyRows(Iterable<Reading> readings) {
  final byDay = <String, List<Reading>>{};
  for (final r in readings) {
    byDay.putIfAbsent(dayKey(r.takenAt), () => []).add(r);
  }
  final rows = <DailyRow>[];
  for (final group in byDay.values) {
    group.sort((a, b) => b.takenAt.compareTo(a.takenAt)); // newest first
    double? first(double? Function(Reading) pick) {
      for (final r in group) {
        final v = pick(r);
        if (v != null) return v;
      }
      return null;
    }

    final withBp = group.where((r) => r.hasBp).firstOrNull;
    rows.add(DailyRow(
      day: DateTime(group.first.takenAt.year, group.first.takenAt.month, group.first.takenAt.day),
      readingId: group.first.id,
      systolic: withBp?.systolic,
      diastolic: withBp?.diastolic,
      pulse: first((r) => r.pulse),
      glucose: first((r) => r.glucose),
      count: group.length,
    ));
  }
  rows.sort((a, b) => b.day.compareTo(a.day));
  return rows;
}

class DailyTable extends StatefulWidget {
  const DailyTable({super.key, required this.readings, required this.onOpen});

  /// The readings of the chosen person in the chosen period, in any order.
  final List<Reading> readings;
  final ValueChanged<String> onOpen;

  /// Rows shown before "Show all".
  static const collapsedRows = 14;

  @override
  State<DailyTable> createState() => _DailyTableState();
}

class _DailyTableState extends State<DailyTable> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final i18n = AppScope.of(context).i18n;
    final t = i18n.t;
    final rows = dailyRows(widget.readings);
    if (rows.isEmpty) return const SizedBox.shrink();
    final shown = _all ? rows : rows.take(DailyTable.collapsedRows).toList();

    Widget head(IconData icon, String text, {int flex = 1}) => Expanded(
          flex: flex,
          child: Row(children: [
            Icon(icon, size: 16, color: C.textMuted),
            const SizedBox(width: 3),
            Flexible(child: AppText(text, variant: TextVariant.caption, color: C.textMuted, maxLines: 1)),
          ]),
        );

    Widget cell(Widget child, {int flex = 1}) => Expanded(flex: flex, child: Align(alignment: AlignmentDirectional.centerStart, child: child));
    const none = AppText('–', color: C.textMuted);

    return AppCard(padding: const EdgeInsets.symmetric(horizontal: Sp.lg, vertical: Sp.md), children: [
      Row(children: [
        const Icon(Mdi.table, size: 20, color: C.primary),
        const SizedBox(width: Sp.xs),
        Expanded(child: AppText(t('dailyTitle'), variant: TextVariant.heading)),
        InfoButton(title: t('dailyTitle'), body: t('dailyInfo')),
      ]),
      Row(children: [
        head(Mdi.calendarRange, t('date'), flex: 3),
        head(Mdi.stethoscope, t('bpShort'), flex: 4),
        head(Mdi.heartPulse, t('m_pulse'), flex: 3),
        head(Mdi.waterOutline, t('m_glucose'), flex: 3),
      ]),
      const AppDivider(),
      for (var i = 0; i < shown.length; i++) ...[
        if (i > 0) const AppDivider(),
        Builder(builder: (context) {
          final row = shown[i];
          return Semantics(
            button: true,
            label: '${i18n.date(row.day)}. ${t('tapToOpen')}',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onOpen(row.readingId),
              child: Container(
                constraints: const BoxConstraints(minHeight: Touch.min),
                padding: const EdgeInsets.symmetric(vertical: Sp.sm),
                child: Row(children: [
                  cell(
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      AppText(i18n.dateShort(row.day), weight: W.semibold),
                      AppText(i18n.dayName(row.day), variant: TextVariant.caption, color: C.textMuted),
                    ]),
                    flex: 3,
                  ),
                  cell(
                    row.hasBp
                        ? Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 1, children: [
                            ValueText(MeasureKey.systolic, row.systolic, variant: TextVariant.body),
                            const AppText('/', color: C.textMuted),
                            ValueText(MeasureKey.diastolic, row.diastolic, variant: TextVariant.body),
                          ])
                        : none,
                    flex: 4,
                  ),
                  cell(row.pulse != null ? ValueText(MeasureKey.pulse, row.pulse, variant: TextVariant.body) : none, flex: 3),
                  cell(row.glucose != null ? ValueText(MeasureKey.glucose, row.glucose, variant: TextVariant.body) : none, flex: 3),
                ]),
              ),
            ),
          );
        }),
      ],
      if (rows.length > DailyTable.collapsedRows)
        AppButton(
          compact: true,
          variant: BtnVariant.ghost,
          icon: _all ? Mdi.chevronUp : Mdi.chevronDown,
          label: _all ? t('showLess') : t('showAll', {'n': rows.length}),
          onPressed: () => setState(() => _all = !_all),
        ),
    ]);
  }
}
