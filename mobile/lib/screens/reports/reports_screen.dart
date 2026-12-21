// FR-10, FR-11 / US-10, US-11: max / min / average per period, and a chart
// per measure with normal-range bands.
// Fetches live /summary + /series from the API when signed in with a dev token,
// falling back cleanly to local demo readings when the API is offline or empty.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../api/api_models.dart';
import '../../api/reports_repository.dart';
import '../../data/dates.dart';
import '../../data/ranges.dart';
import '../../data/stats.dart';
import '../../data/types.dart';
import '../../state/app_state.dart';
import '../../widgets/widgets.dart';
import '../history/reading_detail_screen.dart';
import '../home/person_picker.dart';
import 'all_chart.dart';
import '../shell.dart';

/// 7, 30, 90 days; -1 = custom.
const _custom = -1;

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  int _period = 30;
  DayRange? _customRange;

  String? _lastQueryKey;
  int _reqId = 0;
  LivePatientReport? _liveReport;
  ApiClientException? _apiError;
  bool _apiLoading = false;

  DayRange _currentRange() => _period == _custom && _customRange != null
      ? _customRange!
      : lastNDays(_period == _custom ? 30 : _period);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncLiveReport(AppScope.of(context));
  }

  void _syncLiveReport(AppState st, {bool force = false}) {
    final patient = st.patient;
    final token = st.token;
    if (patient == null || token == null || !st.canView(patient.id)) {
      _lastQueryKey = null;
      _reqId++;
      _liveReport = null;
      _apiError = null;
      _apiLoading = false;
      return;
    }

    final range = _currentRange();
    final apiDays = range.days.clamp(1, 365);
    final isCustom = _period == _custom && _customRange != null;
    final apiFrom = isCustom ? dayKey(range.from) : null;
    final apiTo = isCustom ? dayKey(range.to) : null;
    final fieldKeys = [
      for (final k in measureOrder) k.name,
      for (final f in st.data.fields) f.id,
    ];
    final queryKey =
        '$token|${patient.id}|$apiDays|$apiFrom|$apiTo|${fieldKeys.join(",")}';
    if (!force && queryKey == _lastQueryKey) return;

    _lastQueryKey = queryKey;
    final currentReq = ++_reqId;
    _apiLoading = true;
    _apiError = null;

    unawaited(
      st.reportsRepo
          .fetchPatientReport(
        patient.id,
        fieldKeys: fieldKeys,
        days: apiDays,
        token: token,
        from: apiFrom,
        to: apiTo,
      )
          .then((report) {
        if (!mounted || currentReq != _reqId) return;
        setState(() {
          _liveReport = report;
          _apiError = null;
          _apiLoading = false;
        });
      }).catchError((Object err) {
        if (!mounted || currentReq != _reqId) return;
        setState(() {
          _liveReport = null;
          _apiError = err is ApiClientException
              ? err
              : const ApiClientException(
                  status: 0,
                  code: 'unknown',
                  messageKey: 'errors.internal_error');
          _apiLoading = false;
        });
      }),
    );
  }

  Future<void> _pickRange() async {
    final c = _customRange;
    final r = await showDateRangeSheet(context,
        initial: c == null ? null : (c.from, c.to));
    if (r != null) {
      setState(() {
        _customRange = customRange(r.$1, r.$2);
        _period = _custom;
        _syncLiveReport(AppScope.read(context));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final i18n = st.i18n;
    final t = i18n.t;
    final patient = st.patient;
    if (patient == null) {
      return AppScreen(children: [
        EmptyState(icon: Mdi.chartLine, title: t('noLinkedPatients'))
      ]);
    }

    final range = _currentRange();
    final apiDays = range.days.clamp(1, 365);
    final readings =
        inRange(st.readingsOf(patient.id), range).reversed.toList();
    final fields = st.data.fields;
    final liveSummary = _liveReport?.summary;
    final liveSeries = _liveReport?.series;

    Stat statFor(MeasureKey key) => pickFieldStat(
        liveSummary, key.name, statOf(readings, (r) => r.valueOf(key)));
    final measureStats = {for (final key in measureOrder) key: statFor(key)};
    final rows = [
      for (final k in measureOrder)
        (
          t('m_${k.name}'),
          measures[k]!.unit,
          measureStats[k]!,
          0,
        ),
      for (final f in fields)
        (
          i18n.name(f),
          f.unit,
          pickFieldStat(
              liveSummary, f.id, statOf(readings, (r) => r.extra[f.id])),
          f.decimals,
        ),
    ];
    final overviewRows = [
      (
        t('m_glucose'),
        measures[MeasureKey.glucose]!.unit,
        measureStats[MeasureKey.glucose]!,
        0
      ),
      (
        t('m_pulse'),
        measures[MeasureKey.pulse]!.unit,
        measureStats[MeasureKey.pulse]!,
        0
      ),
      ...rows.skip(measureOrder.length),
    ];

    List<ChartPoint> demoPts(double? Function(Reading) get) => [
          for (final r in readings)
            if (get(r) != null) ChartPoint(r.takenAt, get(r)!, r.id),
        ];
    List<ChartPoint> pts(String fieldKey, double? Function(Reading) get) =>
        pickChartPoints(liveSeries, fieldKey, demoPts(get));
    final glucosePoints = pts('glucose', (r) => r.glucose);
    (double, double) band(MeasureKey k) =>
        (measures[k]!.normalMin, measures[k]!.normalMax);

    final from = range.from;
    final now = DateTime.now();
    final to = DateTime.fromMillisecondsSinceEpoch(
        math.min(range.to.millisecondsSinceEpoch, now.millisecondsSinceEpoch));

    final charts = [
      (
        t('bp'),
        'mmHg',
        0,
        [
          ChartSeries(
            key: 'sys',
            label: t('m_systolic'),
            color: C.series1,
            points: pts('systolic', (r) => r.systolic),
            band: band(MeasureKey.systolic),
          ),
          ChartSeries(
            key: 'dia',
            label: t('m_diastolic'),
            color: C.series2,
            points: pts('diastolic', (r) => r.diastolic),
            band: band(MeasureKey.diastolic),
          ),
        ]
      ),
      (
        t('m_glucose'),
        'mg/dL',
        0,
        [
          ChartSeries(
            key: 'glu',
            label: t('m_glucose'),
            color: C.series1,
            points: glucosePoints,
            band: band(MeasureKey.glucose),
          ),
        ]
      ),
      (
        t('m_pulse'),
        'bpm',
        0,
        [
          ChartSeries(
            key: 'pul',
            label: t('m_pulse'),
            color: C.series1,
            points: pts('pulse', (r) => r.pulse),
            band: band(MeasureKey.pulse),
          ),
        ]
      ),
      for (final f in fields)
        (
          i18n.name(f),
          f.unit,
          f.decimals,
          [
            ChartSeries(
                key: f.id,
                label: i18n.name(f),
                color: C.series1,
                points: pts(f.id, (r) => r.extra[f.id])),
          ]
        ),
    ];

    void openReading(String id) {
      final match = st.readingById(id) ??
          readings.where((r) => r.takenAt.toIso8601String() == id).firstOrNull;
      if (match != null) {
        push(context, ReadingDetailScreen(id: match.id));
      }
    }

    final recordedDays = liveSummary != null && liveSummary.fields.isNotEmpty
        ? math.max(0, apiDays - liveSummary.missedDays)
        : daysWithReadings(readings);

    final systolic = measureStats[MeasureKey.systolic]!;
    final diastolic = measureStats[MeasureKey.diastolic]!;
    final glucoseLevelsObserved = <Level>{};
    final glucoseStat = measureStats[MeasureKey.glucose]!;
    final hasLiveGlucoseSummary =
        liveSummary?.fields.any((field) => field.fieldKey == 'glucose') ??
            false;
    final hasLiveGlucoseSeries =
        liveSeries?['glucose']?.points.isNotEmpty ?? false;
    if (hasLiveGlucoseSummary && !hasLiveGlucoseSeries) {
      glucoseLevelsObserved.addAll(
        periodLevels(MeasureKey.glucose, glucoseStat.min, glucoseStat.max),
      );
    } else {
      for (final point in glucosePoints) {
        final level = levelOf(MeasureKey.glucose, point.v);
        if (level != null) glucoseLevelsObserved.add(level);
      }
    }
    final glucoseLevels = <Level>[
      if (glucoseLevelsObserved.contains(Level.low)) Level.low,
      if (glucoseLevelsObserved.contains(Level.belowTarget)) Level.belowTarget,
      if (glucoseLevelsObserved.contains(Level.high)) Level.high,
      if (glucoseLevelsObserved.isEmpty && glucosePoints.isNotEmpty)
        Level.normal,
    ];
    final systolicLevels =
        periodLevels(MeasureKey.systolic, systolic.min, systolic.max);
    final diastolicLevels =
        periodLevels(MeasureKey.diastolic, diastolic.min, diastolic.max);
    final bpOutOfRange = {
      if (systolicLevels.contains(Level.low) ||
          diastolicLevels.contains(Level.low))
        Level.low,
      if (systolicLevels.contains(Level.high) ||
          diastolicLevels.contains(Level.high))
        Level.high,
    };
    final bpLevels = <Level>[
      if (bpOutOfRange.contains(Level.low)) Level.low,
      if (bpOutOfRange.contains(Level.high)) Level.high,
      if (bpOutOfRange.isEmpty && systolic.count > 0 && diastolic.count > 0)
        Level.normal,
    ];

    String statusNames(List<Level> levels, {bool glucose = false}) => levels
        .map((level) => t(switch (level) {
              Level.normal => glucose ? 'glucoseInTarget' : 'lvl_normal',
              Level.high => 'lvl_high',
              Level.low => 'lvl_low',
              Level.belowTarget => 'glucoseBelowTarget',
            }))
        .join(', ');

    Widget rangeValues(Stat stat, int decimals) => Wrap(
          spacing: Sp.xs,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Mdi.arrowDownBold, size: 13, color: C.textMuted),
              const SizedBox(width: 3),
              AppText(i18n.n(stat.min, decimals),
                  variant: TextVariant.caption, color: C.textMuted),
            ]),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Mdi.arrowUpBold, size: 13, color: C.textMuted),
              const SizedBox(width: 3),
              AppText(i18n.n(stat.max, decimals),
                  variant: TextVariant.caption, color: C.textMuted),
            ]),
          ],
        );

    Widget overviewRow(
            IconData icon,
            Color iconColor,
            String label,
            String average,
            String unit,
            Widget range,
            List<Level> statuses,
            String accessibleSummary) =>
        Semantics(
          label: statuses.isEmpty
              ? accessibleSummary
              : '$accessibleSummary, ${statusNames(statuses, glucose: label == t('m_glucose'))}',
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Sp.sm),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                    color: C.primarySoft,
                    borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, size: 22, color: iconColor),
              ),
              const SizedBox(width: Sp.sm),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        Expanded(
                            child: AppText(label,
                                variant: TextVariant.label,
                                weight: W.semibold,
                                maxLines: 1)),
                        AppText(average,
                            variant: TextVariant.title, weight: W.bold),
                        const SizedBox(width: Sp.xs),
                        AppText(unit,
                            variant: TextVariant.caption, color: C.textMuted),
                      ]),
                      if (statuses.isNotEmpty)
                        Wrap(
                          spacing: Sp.xs,
                          runSpacing: Sp.xs,
                          children: [
                            for (final level in statuses)
                              if (label == t('m_glucose') &&
                                  level == Level.normal)
                                FlagPill(
                                  icon: Mdi.checkCircle,
                                  text: t('glucoseInTarget'),
                                  fg: C.ok,
                                  bg: C.okSoft,
                                )
                              else
                                StatusBadge(badgeOf(level), small: true),
                          ],
                        ),
                      const SizedBox(height: 2),
                      range,
                    ]),
              ),
            ]),
          ),
        );

    return AppScreen(children: [
      const PersonChip(),
      Segmented<int>(
        label: t('period'),
        value: _period,
        onChanged: (p) {
          if (p == _custom) {
            _pickRange();
          } else {
            setState(() {
              _period = p;
              _syncLiveReport(st);
            });
          }
        },
        options: [
          SegOption(7, t('nDays', {'n': 7})),
          SegOption(30, t('nDays', {'n': 30})),
          SegOption(90, t('nDays', {'n': 90})),
          SegOption(_custom, t('filterCustom')),
        ],
      ),
      if (_apiError != null) ...[
        AppBanner(
          kind: BannerKind.error,
          icon: _apiError!.status == 403
              ? Mdi.lockOutline
              : Mdi.alertCircleOutline,
          text: i18n.apiError(_apiError!.messageKey),
        ),
        if (_apiError!.status != 403)
          AppButton(
            variant: BtnVariant.secondary,
            compact: true,
            label: t('retry'),
            onPressed: () => setState(() => _syncLiveReport(st, force: true)),
          ),
      ] else if (st.token != null && !_apiLoading && liveSummary != null)
        SyncStatus(synced: st.pendingSyncCount == 0),
      AppCard(children: [
        Row(children: [
          const Icon(Mdi.chartLine, size: 20, color: C.primary),
          const SizedBox(width: Sp.xs),
          Expanded(child: AppText(t('summary'), variant: TextVariant.heading)),
        ]),
        const SizedBox(height: Sp.xs),
        Row(children: [
          const Icon(Mdi.calendarRange, size: 16, color: C.textMuted),
          const SizedBox(width: Sp.xs),
          Expanded(
            child: AppText('${i18n.date(range.from)} – ${i18n.date(range.to)}',
                variant: TextVariant.caption, color: C.textMuted, maxLines: 1),
          ),
          Semantics(
            label: t('daysRecorded', {'n': recordedDays, 'total': range.days}),
            excludeSemantics: true,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Mdi.checkCircleOutline, size: 16, color: C.ok),
              const SizedBox(width: 3),
              AppText('$recordedDays/${range.days}',
                  variant: TextVariant.caption, color: C.textMuted),
            ]),
          ),
        ]),
        const AppDivider(),
        overviewRow(
          Mdi.stethoscope,
          C.series1,
          t('bp'),
          '${i18n.n(measureStats[MeasureKey.systolic]!.avg)}/${i18n.n(measureStats[MeasureKey.diastolic]!.avg)}',
          measures[MeasureKey.systolic]!.unit,
          Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText(t('m_systolic'),
                        variant: TextVariant.caption,
                        color: C.textMuted,
                        maxLines: 1),
                    rangeValues(measureStats[MeasureKey.systolic]!, 0),
                  ]),
            ),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText(t('m_diastolic'),
                        variant: TextVariant.caption,
                        color: C.textMuted,
                        maxLines: 1),
                    rangeValues(measureStats[MeasureKey.diastolic]!, 0),
                  ]),
            ),
          ]),
          bpLevels,
          '${t('bp')}, ${t('avg')} ${i18n.n(measureStats[MeasureKey.systolic]!.avg)}/'
              '${i18n.n(measureStats[MeasureKey.diastolic]!.avg)} ${measures[MeasureKey.systolic]!.unit}, '
              '${t('m_systolic')} ${t('min')} ${i18n.n(measureStats[MeasureKey.systolic]!.min)} '
              '${t('max')} ${i18n.n(measureStats[MeasureKey.systolic]!.max)}, '
              '${t('m_diastolic')} ${t('min')} ${i18n.n(measureStats[MeasureKey.diastolic]!.min)} '
              '${t('max')} ${i18n.n(measureStats[MeasureKey.diastolic]!.max)}',
        ),
        const AppDivider(),
        for (var i = 0; i < overviewRows.length; i++) ...[
          overviewRow(
            i == 0
                ? Mdi.waterOutline
                : i == 1
                    ? Mdi.heartPulse
                    : Mdi.chartLine,
            i == 0 ? C.series2 : C.series1,
            overviewRows[i].$1,
            i18n.n(overviewRows[i].$3.avg, overviewRows[i].$4),
            overviewRows[i].$2,
            rangeValues(overviewRows[i].$3, overviewRows[i].$4),
            overviewRows[i].$1 == t('m_glucose')
                ? glucoseLevels
                : overviewRows[i].$1 == t('m_pulse')
                    ? periodLevels(MeasureKey.pulse, overviewRows[i].$3.min,
                        overviewRows[i].$3.max)
                    : const [],
            '${overviewRows[i].$1}, ${t('avg')} ${i18n.n(overviewRows[i].$3.avg, overviewRows[i].$4)} '
            '${overviewRows[i].$2}, ${t('min')} ${i18n.n(overviewRows[i].$3.min, overviewRows[i].$4)}, '
            '${t('max')} ${i18n.n(overviewRows[i].$3.max, overviewRows[i].$4)}',
          ),
          if (i < overviewRows.length - 1) const AppDivider(),
        ],
      ]),
      AllChart(
        key: ValueKey('all-$_period-${from.millisecondsSinceEpoch}'),
        series: [
          ChartSeries(
              key: 'sys', label: t('m_systolic'), color: C.series1, points: pts('systolic', (r) => r.systolic)),
          ChartSeries(
              key: 'dia', label: t('m_diastolic'), color: C.series2, points: pts('diastolic', (r) => r.diastolic)),
          ChartSeries(
              key: 'pul', label: t('m_pulse'), color: const Color(0xFF0F7F80), points: pts('pulse', (r) => r.pulse)),
          ChartSeries(
              key: 'glu', label: t('m_glucose'), color: const Color(0xFF7A3DB5), points: glucosePoints),
        ],
        from: from,
        to: to,
        onOpen: openReading,
      ),
      for (final (title, unit, dec, series) in charts)
        _ChartCard(
          key: ValueKey('$title-$_period-${from.millisecondsSinceEpoch}'),
          title: title,
          unit: unit,
          series: series,
          from: from,
          to: to,
          decimals: dec,
          onOpen: openReading,
        ),
      AppButton(
        variant: BtnVariant.ghost,
        icon: Mdi.filePdfBox,
        label: t('exportPdf'),
        onPressed: () => showToast(context, t('exportSoon'), info: true),
      ),
    ]);
  }
}

class _ChartCard extends StatefulWidget {
  const _ChartCard({
    super.key,
    required this.title,
    required this.unit,
    required this.series,
    required this.from,
    required this.to,
    required this.decimals,
    required this.onOpen,
  });

  final String title;
  final String unit;
  final List<ChartSeries> series;
  final DateTime from, to;
  final int decimals;
  final ValueChanged<String> onOpen;

  @override
  State<_ChartCard> createState() => _ChartCardState();
}

class _ChartCardState extends State<_ChartCard> {
  bool _asTable = false;

  @override
  Widget build(BuildContext context) {
    final i18n = AppScope.of(context).i18n;
    final t = i18n.t;
    final series = widget.series;
    final empty = series.every((s) => s.points.isEmpty);

    Widget table() {
      Widget cell(String s,
              {int flex = 10,
              bool head = false,
              TextAlign align = TextAlign.right}) =>
          Expanded(
            flex: flex,
            child: AppText(
              s,
              variant: head ? TextVariant.caption : TextVariant.label,
              weight: head ? W.semibold : null,
              color: head ? C.textMuted : C.text,
              align: align,
              maxLines: head ? 1 : null,
            ),
          );
      return Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: Sp.sm),
          child: Gap(children: [
            cell(t('date'), flex: 14, head: true, align: TextAlign.left),
            for (final s in series) cell(s.label, head: true),
          ]),
        ),
        for (final p in series.first.points.reversed) ...[
          const AppDivider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Sp.sm),
            child: Gap(children: [
              cell(i18n.dateShort(p.t), flex: 14, align: TextAlign.left),
              for (final s in series)
                cell(i18n.n(s.points.where((q) => q.id == p.id).firstOrNull?.v,
                    widget.decimals)),
            ]),
          ),
        ],
      ]);
    }

    return AppCard(children: [
      Row(children: [
        Expanded(child: AppText(widget.title, variant: TextVariant.heading)),
        AppText(widget.unit, variant: TextVariant.caption, color: C.textMuted),
      ]),
      if (empty)
        AppText(t('noData'), color: C.textMuted)
      else if (_asTable)
        table()
      else
        LineChart(
          series: series,
          from: widget.from,
          to: widget.to,
          decimals: widget.decimals,
          onOpen: widget.onOpen,
        ),
      if (!empty)
        AppButton(
          variant: BtnVariant.ghost,
          compact: true,
          icon: _asTable ? Mdi.chartLine : Mdi.table,
          label: _asTable ? t('chartView') : t('tableView'),
          onPressed: () => setState(() => _asTable = !_asTable),
        ),
    ]);
  }
}

/// A tick when the phone and the server hold the same data, a cross when not.
class SyncStatus extends StatelessWidget {
  const SyncStatus({super.key, required this.synced});

  final bool synced;

  @override
  Widget build(BuildContext context) {
    final t = AppScope.of(context).i18n.t;
    final color = synced ? C.ok : C.danger;
    return Gap(children: [
      Icon(synced ? Mdi.checkCircle : Mdi.closeCircle, size: 20, color: color),
      Expanded(child: AppText(t(synced ? 'synced' : 'notSynced'), variant: TextVariant.label, color: color)),
      InfoButton(title: t(synced ? 'synced' : 'notSynced'), body: t('syncInfo')),
    ]);
  }
}
