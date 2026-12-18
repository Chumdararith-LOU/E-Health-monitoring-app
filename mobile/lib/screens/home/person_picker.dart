// "Whose data am I looking at": the name chip at the top of Home, History, Reports and Record,
// and the sheet that switches person. The choice is remembered.

import 'package:flutter/material.dart';

import '../../data/types.dart';
import '../../state/app_state.dart';
import '../../widgets/widgets.dart';

String personLabel(AppState st, AppUser person) {
  final name = st.i18n.name(person);
  return person.id == st.userId ? '$name · ${st.i18n.t('homeMe')}' : name;
}

class PersonChip extends StatelessWidget {
  const PersonChip({super.key, this.forRecording = false});

  /// On the Record screen: shows who a new reading is for, and locks people who only allowed "view".
  final bool forRecording;

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final person = forRecording ? st.recordSubject : st.patient;
    if (person == null) return const SizedBox.shrink();
    final several = st.people.length > 1;
    return Semantics(
      button: several,
      label: personLabel(st, person),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: several ? () => showPersonPicker(context, forRecording: forRecording) : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: Touch.min),
          padding: const EdgeInsets.symmetric(horizontal: Sp.md),
          decoration: BoxDecoration(
            color: C.primarySoft,
            borderRadius: BorderRadius.circular(R.lg),
            border: Border.all(color: C.border),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Mdi.accountCircle, size: 26, color: C.primary),
            const SizedBox(width: Sp.sm),
            Flexible(child: AppText(personLabel(st, person), variant: TextVariant.heading, maxLines: 1)),
            if (several) ...[
              const SizedBox(width: Sp.xs),
              const Icon(Mdi.chevronDown, size: 26, color: C.primary),
            ],
          ]),
        ),
      ),
    );
  }
}

Future<void> showPersonPicker(BuildContext context, {bool forRecording = false}) {
  final st = AppScope.read(context);
  final i18n = st.i18n;
  final t = i18n.t;
  return showSheet<void>(
    context,
    title: t('homePeople'),
    builder: (sheet) {
      final chosen = (forRecording ? st.recordSubject : st.patient)?.id;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final status in st.peopleStatus)
          Semantics(
            button: true,
            selected: status.person.id == chosen,
            enabled: !forRecording || status.canWrite,
            label: personLabel(st, status.person),
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // when recording, a person who only allowed "view" cannot be picked
              onTap: forRecording && !status.canWrite
                  ? null
                  : () {
                      st.selectPatient(status.person.id);
                      Navigator.of(sheet).pop();
                    },
              child: Container(
                constraints: const BoxConstraints(minHeight: Touch.min),
                padding: const EdgeInsets.symmetric(vertical: Sp.sm),
                child: Row(children: [
                  Icon(
                    forRecording && !status.canWrite
                        ? Mdi.lockOutline
                        : (status.needsAttention ? Mdi.alertCircle : Mdi.accountCircle),
                    size: 28,
                    color: forRecording && !status.canWrite ? C.textMuted : (status.needsAttention ? C.high : C.primary),
                  ),
                  const SizedBox(width: Sp.md),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      AppText(
                        personLabel(st, status.person),
                        weight: W.semibold,
                        color: forRecording && !status.canWrite ? C.textMuted : C.text,
                      ),
                      AppText(
                        forRecording && !status.canWrite
                            ? t('shrRead')
                            : (status.latestAt == null
                                ? t('noData')
                                : '${i18n.dateRelative(status.latestAt!)} · ${i18n.time(status.latestAt!)}'),
                        variant: TextVariant.caption,
                        color: C.textMuted,
                      ),
                    ]),
                  ),
                  if (status.person.id == chosen) const Icon(Mdi.check, size: 26, color: C.primary),
                ]),
              ),
            ),
          ),
      ]);
    },
  );
}
