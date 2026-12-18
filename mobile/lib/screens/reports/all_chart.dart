// One graph with every measure in it: blood pressure, pulse and blood sugar together.
// They share one axis because their numbers sit in about the same range (60 to 160).

import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../../widgets/widgets.dart';

class AllChart extends StatelessWidget {
  const AllChart({super.key, required this.series, required this.from, required this.to, required this.onOpen});

  final List<ChartSeries> series;
  final DateTime from, to;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final t = AppScope.of(context).i18n.t;
    if (series.every((s) => s.points.isEmpty)) return const SizedBox.shrink();
    return AppCard(children: [
      Gap(children: [
        Expanded(child: AppText(t('allTitle'), variant: TextVariant.heading)),
        InfoButton(title: t('allTitle'), body: t('allInfo')),
      ]),
      LineChart(series: series, from: from, to: to, height: 240, onOpen: onOpen),
    ]);
  }
}
