// Step 1 of recording: choose the method. Photo first (fastest, NFR-05),
// typing always available.

import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../home/person_picker.dart';
import '../../widgets/widgets.dart';
import '../shell.dart';
import 'ocr_screen.dart';
import 'reading_form_screen.dart';

class RecordScreen extends StatelessWidget {
  const RecordScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final i18n = st.i18n;
    final t = i18n.t;
    final patient = st.recordSubject;
    if (patient == null) {
      return AppScreen(children: [EmptyState(icon: Mdi.lockOutline, title: t('cannotRecord'))]);
    }
    final today = st.todayReadingOf(patient.id);
    return AppScreen(children: [
      Gap(children: [
        Expanded(child: AppText(t('recordingFor'), variant: TextVariant.label, color: C.textMuted)),
        InfoButton(title: t('homeInfoTitle'), body: t('recordInfo')),
      ]),
      const Align(alignment: AlignmentDirectional.centerStart, child: PersonChip(forRecording: true)),
      Gap(children: [
        Icon(today != null ? Mdi.checkCircle : Mdi.clockAlertOutline, size: 22, color: today != null ? C.ok : C.low),
        Flexible(
          child: AppText(
            today != null ? t('recordedToday', {'time': i18n.time(today.takenAt)}) : t('notRecordedToday'),
            weight: W.semibold,
            color: today != null ? C.ok : C.low,
          ),
        ),
      ]),
      AppCard(children: [
        ListRow(
          icon: Mdi.camera,
          title: t('recBp'),
          onTap: () => push(context, OcrScreen(patientId: patient.id, device: OcrDevice.bp)),
        ),
        const AppDivider(),
        ListRow(
          icon: Mdi.cameraOutline,
          title: t('recSugar'),
          onTap: () => push(context, OcrScreen(patientId: patient.id, device: OcrDevice.glucose)),
        ),
        const AppDivider(),
        ListRow(
          icon: Mdi.keyboardOutline,
          title: t('recType'),
          onTap: () => push(context, ReadingFormScreen(patientId: patient.id)),
        ),
      ]),
    ]);
  }
}
