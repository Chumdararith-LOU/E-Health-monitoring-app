// Becoming a doctor: a licence number and a photo of the licence, reviewed by an admin.
// Module: accounts. LicenceFields is also used on the register screen.

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../data/types.dart';
import '../../state/app_state.dart';
import '../../widgets/widgets.dart';
import '../shell.dart';
import 'accounts_api.dart';

/// The picked photo. The server checks the real type again, so this is only to fail early.
class LicencePhoto {
  const LicencePhoto(this.bytes, this.mime);
  final Uint8List bytes;
  final String mime;

  String get sizeLabel => bytes.length < 1024 * 1024
      ? '${(bytes.length / 1024).ceil()} KB'
      : '${(bytes.length / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// Licence number + a button to take or choose a photo.
class LicenceFields extends StatelessWidget {
  const LicenceFields({
    super.key,
    required this.controller,
    required this.photo,
    required this.onPhoto,
    this.errorLicence,
    this.errorPhoto,
    this.onChanged,
  });

  final TextEditingController controller;
  final LicencePhoto? photo;
  final ValueChanged<LicencePhoto> onPhoto;
  final String? errorLicence;
  final String? errorPhoto;
  final VoidCallback? onChanged;

  Future<void> _pick(BuildContext context, ImageSource source) async {
    final i18n = AppScope.read(context).i18n;
    final file = await ImagePicker().pickImage(source: source, maxWidth: 2000, imageQuality: 85);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (!context.mounted) return;
    final mime = detectDocumentMime(bytes);
    if (mime == null) return showToast(context, i18n.t('docErrFile'));
    if (bytes.length > maxDocumentBytes) return showToast(context, i18n.t('docErrTooBig'));
    onPhoto(LicencePhoto(bytes, mime));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppScope.of(context).i18n.t;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppField(
        label: t('docLicence'),
        controller: controller,
        textInputAction: TextInputAction.done,
        error: errorLicence,
        onChanged: (_) => onChanged?.call(),
      ),
      const SizedBox(height: Sp.md),
      AppText(t('docPhoto'), variant: TextVariant.label, weight: W.semibold),
      const SizedBox(height: Sp.xs),
      if (photo != null) ...[
        AppBanner(kind: BannerKind.success, text: t('docAttached', {'size': photo!.sizeLabel})),
        const SizedBox(height: Sp.sm),
      ],
      Gap(children: [
        Expanded(
          child: AppButton(
            compact: true,
            variant: BtnVariant.secondary,
            icon: Mdi.camera,
            label: t('docTake'),
            onPressed: () => _pick(context, ImageSource.camera),
          ),
        ),
        Expanded(
          child: AppButton(
            compact: true,
            variant: BtnVariant.secondary,
            icon: Mdi.plus,
            label: t('docGallery'),
            onPressed: () => _pick(context, ImageSource.gallery),
          ),
        ),
      ]),
      if (errorPhoto != null) ...[
        const SizedBox(height: Sp.xs),
        AppText(errorPhoto!, variant: TextVariant.caption, color: C.danger),
      ],
    ]);
  }
}

class DoctorApplicationScreen extends StatefulWidget {
  const DoctorApplicationScreen({super.key});

  @override
  State<DoctorApplicationScreen> createState() => _DoctorApplicationScreenState();
}

class _DoctorApplicationScreenState extends State<DoctorApplicationScreen> {
  final _licence = TextEditingController();
  LicencePhoto? _photo;
  DoctorApplication? _application;
  bool _loaded = false;
  bool _isDoctor = false;
  bool _busy = false;
  String? _errLicence, _errPhoto, _errForm;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _licence.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final st = AppScope.read(context);
    final token = st.token;
    if (token == null) return;
    try {
      final me = await st.api.me(token);
      final application = await st.api.myDoctorApplication(token);
      if (!mounted) return;
      // approved since the last sign-in: the app switches to the doctor view at once
      if (me.role == Role.doctor) st.setUserRole(me.id, Role.doctor);
      setState(() {
        _isDoctor = me.role == Role.doctor;
        _application = application;
        _loaded = true;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _errForm = accountErrorText(st.i18n, e);
          _loaded = true;
        });
      }
    }
  }

  Future<void> _send() async {
    if (_busy) return;
    final st = AppScope.read(context);
    final token = st.token;
    final t = st.i18n.t;
    final photo = _photo;
    final licence = _licence.text.trim();
    if (token == null) return;
    if (licence.length < 3 || photo == null) {
      setState(() {
        _errLicence = licence.length < 3 ? t('docErrLicence') : null;
        _errPhoto = photo == null ? t('docErrPhoto') : null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _errForm = null;
    });
    try {
      final application = await st.api.applyAsDoctor(token, licenseNo: licence, bytes: photo.bytes, mime: photo.mime);
      if (!mounted) return;
      showToast(context, t('docSentDone'));
      setState(() {
        _application = application;
        _photo = null;
      });
    } catch (e) {
      if (mounted) setState(() => _errForm = accountErrorText(st.i18n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppScope.of(context).i18n.t;
    final application = _application;
    final showForm = !_isDoctor && (application == null || application.rejected);

    return StackPage(
      title: t('docBecome'),
      child: AppScreen(children: [
        if (_errForm != null) AppBanner(kind: BannerKind.error, text: _errForm!),
        if (!_loaded)
          const Center(child: CircularProgressIndicator(color: C.primary))
        else if (_isDoctor)
          AppBanner(kind: BannerKind.success, text: t('docStatusApproved'))
        else if (application != null && application.pending)
          AppBanner(text: t('docStatusPending', {'no': application.licenseNo}))
        else ...[
          if (application != null && application.rejected)
            AppBanner(
              kind: BannerKind.warning,
              text: t('docStatusRejected', {'reason': application.rejectReason ?? ''}),
            ),
          AppText(t('docIntro'), color: C.textMuted),
        ],
        if (_loaded && showForm) ...[
          LicenceFields(
            controller: _licence,
            photo: _photo,
            onPhoto: (p) => setState(() {
              _photo = p;
              _errPhoto = null;
            }),
            errorLicence: _errLicence,
            errorPhoto: _errPhoto,
            onChanged: () {
              if (_errLicence != null) setState(() => _errLicence = null);
            },
          ),
          AppButton(
            icon: Mdi.stethoscope,
            label: t(application != null && application.rejected ? 'docApplyAgain' : 'docSend'),
            loading: _busy,
            onPressed: _send,
          ),
        ],
      ]),
    );
  }
}
