// Home. One person at a time, with a name chip to switch between everyone who shares with you
// (the last choice is remembered). A doctor sees a list of everyone instead, needs-attention first.
// Anything that needs explaining is behind the "!" button.

import 'package:flutter/material.dart';

import '../../data/people.dart';
import '../../data/ranges.dart';
import '../../data/types.dart';
import '../../state/app_state.dart';
import '../../widgets/widgets.dart';
import '../links/sharing_screens.dart';
import '../shell.dart';
import 'patient_detail_screen.dart';
import 'person_picker.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    // fresh numbers whenever the app opens on Home
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.read(context).refreshOverview();
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = AppScope.of(context).user;
    if (user == null) return const SizedBox.shrink();
    return user.role == Role.doctor ? const _DoctorHome() : const _UserHome();
  }
}

PersonStatus? _statusOf(AppState st, String? id) {
  for (final s in st.peopleStatus) {
    if (s.person.id == id) return s;
  }
  return null;
}

void _record(BuildContext context, PersonStatus status) {
  AppScope.read(context).selectPatient(status.person.id);
  goToTab(context, AppTab.record);
}

/// Today's state of one person: how they are doing, and the button to add a reading.
class _SubjectCard extends StatelessWidget {
  const _SubjectCard(this.status);
  final PersonStatus status;

  @override
  Widget build(BuildContext context) {
    final i18n = AppScope.of(context).i18n;
    final t = i18n.t;
    final latestAt = status.latestAt;
    final done = status.recordedToday && latestAt != null;

    Widget measure(MeasureKey key, double? value, String unit) => Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 4,
          children: [
            ValueText(key, value, variant: TextVariant.heading),
            AppText(unit, variant: TextVariant.caption, color: C.textMuted),
          ],
        );

    return AppCard(children: [
      Gap(gap: Sp.md, children: [
        Icon(
          !status.hasData ? Mdi.clipboardTextOutline : (done ? Mdi.checkCircle : Mdi.clockAlertOutline),
          size: 28,
          color: done ? C.ok : C.textMuted,
        ),
        Expanded(
          child: AppText(
            !status.hasData ? t('homeNoReadings') : (done ? t('recordedToday', {'time': i18n.time(latestAt)}) : t('notRecordedToday')),
            variant: TextVariant.heading,
            color: done ? C.ok : C.text,
          ),
        ),
      ]),
      if (status.hasData) ...[
        Wrap(spacing: Sp.lg, runSpacing: Sp.sm, crossAxisAlignment: WrapCrossAlignment.end, children: [
          if (status.hasBp) ...[
            Wrap(crossAxisAlignment: WrapCrossAlignment.end, spacing: 2, children: [
              ValueText(MeasureKey.systolic, status.systolic, variant: TextVariant.display),
              const AppText('/', variant: TextVariant.heading, color: C.textMuted),
              ValueText(MeasureKey.diastolic, status.diastolic, variant: TextVariant.display),
              AppText(' mmHg', variant: TextVariant.caption, color: C.textMuted),
            ]),
          ],
          if (status.glucose != null) measure(MeasureKey.glucose, status.glucose, 'mg/dL'),
          if (status.pulse != null) measure(MeasureKey.pulse, status.pulse, 'bpm'),
        ]),
        Gap(children: [
          Expanded(
            child: AppText(
              '${i18n.dateRelative(latestAt!)} · ${i18n.time(latestAt)}',
              variant: TextVariant.label,
              color: C.textMuted,
            ),
          ),
          if (status.level != null) StatusBadge(badgeOf(status.level!), small: true),
        ]),
      ],
      if (status.canWrite)
        AppButton(
          icon: Mdi.plus,
          label: t(done ? 'addAnother' : 'recordNow'),
          variant: done ? BtnVariant.secondary : BtnVariant.primary,
          onPressed: () => _record(context, status),
        ),
    ]);
  }
}

/// A big tap target: an icon and one word.
class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.label, required this.onTap, this.badge = 0});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      semanticLabel: label,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Badge(
          isLabelVisible: badge > 0,
          label: Text('$badge'),
          child: Icon(icon, size: 40, color: C.primary),
        ),
        AppText(label, weight: W.semibold, align: TextAlign.center),
      ],
    );
  }
}

class _UserHome extends StatelessWidget {
  const _UserHome();

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final t = st.i18n.t;
    final status = _statusOf(st, st.patient?.id);
    return AppScreen(children: [
      Gap(children: [
        const Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child: PersonChip())),
        InfoButton(title: t('homeInfoTitle'), body: t('homeInfoUser')),
      ]),
      if (status != null) _SubjectCard(status),
      // equal height, so a long label in one language does not make the tiles uneven
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: _Tile(icon: Mdi.chartLine, label: t('tab_history'), onTap: () => goToTab(context, AppTab.history))),
          const SizedBox(width: Sp.md),
          Expanded(
            child: _Tile(
              icon: Mdi.accountGroup,
              label: t('shrTitle'),
              badge: st.pendingRequests,
              onTap: () => push(context, const SharingScreen()),
            ),
          ),
        ]),
      ),
    ]);
  }
}

/// A doctor's home: everyone they can see, the ones who need attention first.
class _DoctorHome extends StatefulWidget {
  const _DoctorHome();

  @override
  State<_DoctorHome> createState() => _DoctorHomeState();
}

class _DoctorHomeState extends State<_DoctorHome> {
  bool _flaggedOnly = false;

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final i18n = st.i18n;
    final t = i18n.t;
    final all = st.peopleStatus;
    final me = all.where((s) => s.isMe).firstOrNull;
    final others = all.where((s) => !s.isMe).toList();
    final flagged = others.where((s) => s.needsAttention).length;
    final shown = others.where((s) => !_flaggedOnly || s.needsAttention);

    return AppScreen(children: [
      // a doctor's own readings, only when they record some
      if (me != null && me.hasData) _SubjectCard(me),
      Gap(children: [
        Expanded(
          child: Segmented<bool>(
            label: t('dashboardTitle'),
            value: _flaggedOnly,
            onChanged: (value) => setState(() => _flaggedOnly = value),
            options: [
              SegOption(false, '${t('filterAll')} (${i18n.n(others.length)})'),
              SegOption(true, '${t('needsAttention')} (${i18n.n(flagged)})'),
            ],
          ),
        ),
        InfoButton(title: t('homeInfoTitle'), body: t('homeInfoDoctor')),
      ]),
      if (_flaggedOnly && flagged == 0 && others.isNotEmpty) EmptyState(icon: Mdi.checkCircleOutline, title: t('noResults')),
      for (final s in shown) _PersonRow(s),
      if (others.isEmpty)
        EmptyState(
          icon: Mdi.accountMultiplePlusOutline,
          title: t('noLinkedPatients'),
          action: AppButton(label: t('shrAdd'), icon: Mdi.accountPlus, onPressed: () => push(context, const AddPersonScreen())),
        ),
    ]);
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow(this.status);
  final PersonStatus status;

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final i18n = st.i18n;
    final t = i18n.t;
    final p = status.person;
    final age = p.age == null ? null : t('age', {'n': p.age!});
    return AppCard(
      semanticLabel: '${i18n.name(p)}. ${t('tapToOpen')}',
      onTap: () {
        st.selectPatient(p.id);
        push(context, PatientDetailScreen(patientId: p.id));
      },
      children: [
        Gap(gap: Sp.md, children: [
          Icon(status.needsAttention ? Mdi.alertCircle : Mdi.accountCircle, size: 36, color: status.needsAttention ? C.high : C.primary),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AppText(i18n.name(p), variant: TextVariant.heading),
              if (age != null) AppText(age, variant: TextVariant.caption, color: C.textMuted),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (status.hasBp)
              Wrap(crossAxisAlignment: WrapCrossAlignment.end, spacing: 2, children: [
                ValueText(MeasureKey.systolic, status.systolic, variant: TextVariant.title),
                const AppText('/', variant: TextVariant.heading, color: C.textMuted),
                ValueText(MeasureKey.diastolic, status.diastolic, variant: TextVariant.title),
              ])
            else if (status.glucose != null)
              ValueText(MeasureKey.glucose, status.glucose, variant: TextVariant.title)
            else
              AppText(t('noData'), color: C.textMuted),
            if (status.latestAt != null)
              AppText(i18n.dateRelative(status.latestAt!), variant: TextVariant.caption, color: C.textMuted),
          ]),
        ]),
        if (status.hasData)
          Wrap(spacing: Sp.sm, runSpacing: Sp.sm, children: [
            if (status.level != null && status.level != Level.normal) StatusBadge(badgeOf(status.level!), small: true),
            if (status.outOfRange7 > 0)
              FlagPill(icon: Mdi.alert, text: t('outOfRangeDays', {'n': status.outOfRange7}), fg: C.high, bg: C.highSoft),
            if (status.missed7 > 0)
              FlagPill(icon: Mdi.calendarRemove, text: t('missedDays', {'n': status.missed7}), fg: C.missed, bg: C.missedSoft),
            if (!status.needsAttention && status.level == Level.normal && status.outOfRange7 == 0 && status.missed7 == 0)
              const StatusBadge(BadgeLevel.normal, small: true),
          ]),
      ],
    );
  }
}
