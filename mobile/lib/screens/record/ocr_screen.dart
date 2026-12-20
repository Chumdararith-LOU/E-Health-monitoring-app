// OCR flow (US-07, US-08, US-09). Owner: Phak.
//  - glucose & BP monitor photos (US-08, US-07): read on the phone with ML Kit
//    (ocr/mlkit_reader.dart), parsed by ocr/glucose_parser.dart and ocr/bp_parser.dart;
//    unreadable or unsafe → typing with the photo (US-09)
//  - demo "clear" photos return the numbers printed on them (132/84, 72; 118 mg/dL)
//  - the demo "blurry" photo fails → typing, with the photo still visible
// The hand-over to the reading form is the contract in the plan:
//   ReadingFormScreen(prefill: Prefill(systolic, diastolic, pulse, glucose, photoUri, lowConfidence))
// Glucose is always handed over in mg/dL; an mmol/L reading is converted and marked "please check".

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../data/types.dart';
import '../../state/app_state.dart';
import '../../widgets/widgets.dart';
import '../shell.dart';
import 'ocr/bp_parser.dart';
import 'ocr/glucose_parser.dart';
import 'ocr/image_crop.dart';
import 'ocr/mlkit_reader.dart';
import 'ocr/ocr_token.dart';
import 'ocr/seven_seg_bp_reader.dart';
import 'ocr/tflite_cropper.dart';
import 'ocr/token_dump.dart';
import 'reading_form_screen.dart';

enum OcrDevice { bp, glucose }

enum _Phase { intro, reading, failed }

class OcrScreen extends StatefulWidget {
  const OcrScreen({super.key, required this.device, required this.patientId});
  final String patientId;
  final OcrDevice device;

  @override
  State<OcrScreen> createState() => _OcrScreenState();
}

class _OcrScreenState extends State<OcrScreen> {
  _Phase _phase = _Phase.intro;
  String? _photo;
  bool _denied = false;
  Timer? _timer;

  /// Created on first real photo, so demo photos and widget tests never start ML Kit.
  MlkitReader? _reader;
  MlkitReader get _ml => _reader ??= MlkitReader();
  TfliteCropper? _cropper;
  TfliteCropper get _yolo => _cropper ??= TfliteCropper();
  SevenSegBpReader? _sevenSeg;
  SevenSegBpReader get _bp7seg => _sevenSeg ??= SevenSegBpReader();

  /// OCR spike (#70), debug builds only.
  bool _benchRunning = false;
  int? _benchCount;

  @override
  void dispose() {
    _timer?.cancel();
    _reader?.close();
    _cropper?.close();
    _sevenSeg?.close();
    super.dispose();
  }

  void _goToForm(Prefill prefill) {
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => ReadingFormScreen(
        method: EntryMethod.ocr,
        prefill: prefill,
        patientId: widget.patientId,
      ),
    ));
  }

  /// Reads [path] with ML Kit (optional YOLO meter crop → center crop → full frame) and parses with [parse].
  Future<T?> _readWithCrop<T>(
    String path,
    T Function(List<OcrToken>) parse,
    bool Function(T) isFallback,
    String label, {
    bool useYolo = false,
  }) async {
    setState(() {
      _photo = path;
      _phase = _Phase.reading;
    });
    final temps = <String>[];
    try {
      List<OcrToken> tokens = const [];
      T? result;
      if (useYolo) {
        final yoloPath = await _yolo.cropMeter(path);
        if (yoloPath != null) {
          temps.add(yoloPath);
          tokens = await _ml.read(yoloPath);
          result = parse(tokens);
        }
      }
      if (result == null || isFallback(result)) {
        final centerPath = await cropCenterToTemp(path);
        if (centerPath != null) {
          temps.add(centerPath);
          tokens = await _ml.read(centerPath);
          result = parse(tokens);
        }
      }
      if (result == null || isFallback(result)) {
        tokens = await _ml.read(path);
        result = parse(tokens);
      }
      if (kDebugMode) {
        debugPrint('OCR $label $result from $tokens');
        await TokenDump.add(path.split(RegExp(r'[/\\]')).last, tokens);
      }
      return result;
    } catch (e) {
      if (kDebugMode) debugPrint('OCR $label failed: $e');
      return null;
    } finally {
      for (final t in temps) {
        try {
          await File(t).delete();
        } catch (_) {}
      }
    }
  }

  /// US-08: read a real glucose meter photo (ML Kit first, then offline 7-segment TFLite fallback).
  Future<void> _readGlucose(String path) async {
    var result = await _readWithCrop<GlucoseResult>(
      path,
      parseGlucose,
      (r) => r.fallback || r.mgdl == null,
      'glucose',
      useYolo: true,
    );
    if (result == null || result.fallback || result.mgdl == null) {
      final segTokens = await _bp7seg.read(path);
      if (segTokens.isNotEmpty) {
        final segResult = parseGlucose(segTokens);
        if (kDebugMode) debugPrint('OCR glucose (7seg) $segResult from $segTokens');
        if (!segResult.fallback && segResult.mgdl != null) {
          result = segResult;
        }
      }
    }
  }

  /// US-08: read a real glucose meter photo.
  Future<void> _readGlucose(String path) async {
    final result = await _readWithCrop<GlucoseResult>(
      path,
      parseGlucose,
      (r) => r.fallback || r.mgdl == null,
      'glucose',
    );
    if (!mounted) return;
    final mgdl = result?.mgdl;
    if (result == null || result.fallback || mgdl == null) {
      setState(() => _phase = _Phase.failed); // US-09
      return;
    }
    _goToForm(Prefill(glucose: mgdl, lowConfidence: result.lowConfidenceFields).withPhoto(path));
  }

  /// US-07: read a real BP monitor photo (ML Kit first, then offline 7-segment TFLite fallback).
  Future<void> _readBp(String path) async {
    var result = await _readWithCrop<BpResult>(
      path,
      parseBp,
      (r) => r.fallback || r.systolic == null || r.diastolic == null || r.pulse == null,
      'bp',
    );
    if (result == null || result.fallback || result.systolic == null || result.diastolic == null || result.pulse == null) {
      final segTokens = await _bp7seg.read(path);
      if (segTokens.isNotEmpty) {
        final segResult = parseBp(segTokens);
        if (kDebugMode) debugPrint('OCR bp (7seg) $segResult from $segTokens');
        if (!segResult.fallback && segResult.systolic != null && segResult.diastolic != null && segResult.pulse != null) {
          result = segResult;
        }
      }
    }
    if (!mounted) return;
    if (result == null || result.fallback || result.systolic == null || result.diastolic == null || result.pulse == null) {
      setState(() => _phase = _Phase.failed); // US-09
      return;
    }
    _goToForm(
      Prefill(
        systolic: result.systolic,
        diastolic: result.diastolic,
        pulse: result.pulse,
        lowConfidence: result.flagged,
      ).withPhoto(path),
    );
  }

  /// OCR spike (#70): read many glucose photos and share the ML Kit tokens
  /// for `bench.py from-tokens`. Pick the photos from the gallery; their file
  /// names must match the `photo` column of truth.csv (glu_01.jpg …).
  Future<void> _runBench() async {
    final files = await ImagePicker().pickMultiImage();
    if (files.isEmpty || !mounted) return;
    setState(() {
      _benchRunning = true;
      _benchCount = null;
    });
    await TokenDump.clear();
    for (final f in files) {
      try {
        await TokenDump.add(f.name, await _ml.read(f.path));
      } catch (e) {
        debugPrint('OCR bench: ${f.name} failed: $e');
        await TokenDump.add(f.name, const []);
      }
    }
    final n = await TokenDump.count();
    if (!mounted) return;
    setState(() {
      _benchRunning = false;
      _benchCount = n;
    });
    await TokenDump.share();
  }

  void _simulate(String uri) {
    setState(() {
      _photo = uri;
      _phase = _Phase.reading;
    });
    _timer = Timer(const Duration(milliseconds: 1400), () {
      if (!mounted) return;
      if (uri == 'demo:bp-blurry') {
        setState(() => _phase = _Phase.failed);
        return;
      }
      final st = AppScope.read(context);
      final patient = st.userById(widget.patientId);
      Prefill prefill;
      if (uri == 'demo:bp') {
        prefill = const Prefill(systolic: 132, diastolic: 84, pulse: 72);
      } else if (uri == 'demo:glucose') {
        prefill = const Prefill(glucose: 118);
      } else {
        final rs = patient == null ? const <Reading>[] : st.readingsOf(patient.id);
        final last = rs.isEmpty ? null : rs.first;
        final rnd = math.Random();
        double j(double? v, double d, double spread) => ((v ?? d) + (rnd.nextDouble() - 0.5) * spread).roundToDouble();
        prefill = widget.device == OcrDevice.bp
            ? Prefill(
                systolic: j(last?.systolic, 128, 10),
                diastolic: j(last?.diastolic, 80, 6),
                pulse: j(last?.pulse, 74, 8),
                lowConfidence: rnd.nextDouble() < 0.4 ? const {'pulse'} : const {},
              )
            : Prefill(glucose: j(last?.glucose, 110, 20));
      }
      _goToForm(prefill.withPhoto(uri));
    });
  }

  Future<void> _pickPhoto(ImageSource source) async {
    XFile? file;
    try {
      // High quality so thin 7-segment LCD digits survive JPEG compression.
      file = await ImagePicker().pickImage(source: source, imageQuality: 90);
    } catch (_) {
      setState(() => _denied = true);
      return;
    }
    if (file == null || !mounted) return;
    if (widget.device == OcrDevice.glucose) {
      await _readGlucose(file.path);
    } else {
      await _readBp(file.path);
    }
  }

  void _typeInstead() {
    final photo = _photo;
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => ReadingFormScreen(
        prefill: photo == null ? null : const Prefill().withPhoto(photo),
        patientId: widget.patientId,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final t = st.i18n.t;
    final patient = st.userById(widget.patientId);
    final identity = [
      if (patient != null && st.user?.id != widget.patientId)
        AppText('${t('recordingFor')} · ${st.i18n.name(patient)}', weight: W.semibold),
    ];
    final title = widget.device == OcrDevice.bp ? t('ocrTitleBp') : t('ocrTitleGlu');
    final photo = _photo;

    if (_phase == _Phase.reading && photo != null) {
      return StackPage(
        title: title,
        child: AppScreen(children: [
          ...identity,
          AppPhoto(uri: photo, height: 300, radius: R.lg, label: t('photo')),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const SizedBox(width: 32, height: 32, child: CircularProgressIndicator(color: C.primary)),
            const SizedBox(width: Sp.md),
            Flexible(child: Semantics(liveRegion: true, child: AppText(t('reading'), variant: TextVariant.heading))),
          ]),
        ]),
      );
    }

    if (_phase == _Phase.failed && photo != null) {
      return StackPage(
        title: title,
        child: AppScreen(
          footer: [
            AppButton(icon: Mdi.keyboardOutline, label: t('typeInstead'), onPressed: _typeInstead),
            AppButton(
              variant: BtnVariant.secondary,
              icon: Mdi.cameraRetakeOutline,
              label: t('retakePhoto'),
              onPressed: () => setState(() => _phase = _Phase.intro),
            ),
          ],
          children: [
            ...identity,
            AppPhoto(uri: photo, height: 300, radius: R.lg, label: t('photo')),
            AppCard(tone: CardTone.low, children: [
              Gap(children: [
                const Icon(Mdi.imageOffOutline, size: 32, color: C.low),
                Expanded(
                  child: Semantics(liveRegion: true, child: AppText(t('ocrFailTitle'), variant: TextVariant.heading)),
                ),
              ]),
              AppText(t('ocrFailBody')),
            ]),
          ],
        ),
      );
    }

    final demoUri = widget.device == OcrDevice.bp ? 'demo:bp' : 'demo:glucose';
    return StackPage(
      title: title,
      child: AppScreen(
        footer: [
          AppButton(icon: Mdi.camera, label: t('openCamera'), onPressed: () => _pickPhoto(ImageSource.camera)),
          AppButton(
            variant: BtnVariant.secondary,
            icon: Mdi.imageOutline,
            label: t('chooseGallery'),
            onPressed: () => _pickPhoto(ImageSource.gallery),
          ),
          AppButton(variant: BtnVariant.secondary, icon: Mdi.keyboardOutline, label: t('typeInstead'), onPressed: _typeInstead),
        ],
        children: [
          ...identity,
          if (_denied) AppBanner(kind: BannerKind.warning, text: t('cameraDenied')),
          AppCard(children: [
            AppText(t('ocrHowTo'), variant: TextVariant.heading),
            for (final (icon, text) in [
              (Mdi.phoneRotatePortrait, t('ocrTip1')),
              (Mdi.cropFree, t('ocrTip2')),
              (Mdi.whiteBalanceSunny, t('ocrTip3')),
            ])
              Gap(gap: Sp.md, children: [Icon(icon, size: 28, color: C.primary), Expanded(child: AppText(text))]),
          ]),
          AppCard(children: [
            Gap(children: [
              const Icon(Mdi.flaskOutline, size: 22, color: C.textMuted),
              AppText(t('demo'), variant: TextVariant.label, weight: W.semibold, color: C.textMuted),
            ]),
            AppText(t('demoOcrNote'), variant: TextVariant.caption, color: C.textMuted),
            AppButton(
              variant: BtnVariant.secondary,
              compact: true,
              icon: Mdi.imageOutline,
              label: t('demoPhotoClear'),
              onPressed: () => _simulate(demoUri),
            ),
            if (widget.device == OcrDevice.bp)
              AppButton(
                variant: BtnVariant.secondary,
                compact: true,
                icon: Mdi.imageBrokenVariant,
                label: t('demoPhotoBlurry'),
                onPressed: () => _simulate('demo:bp-blurry'),
              ),
          ]),
          if (kDebugMode)
            AppCard(children: [
              AppText(t('ocrBenchTitle'), variant: TextVariant.label, weight: W.semibold, color: C.textMuted),
              AppText(t('ocrBenchNote'), variant: TextVariant.caption, color: C.textMuted),
              if (_benchRunning)
                AppText(t('reading'), variant: TextVariant.caption)
              else if (_benchCount != null)
                AppText(t('ocrBenchDone', {'n': _benchCount!}), variant: TextVariant.caption),
              AppButton(
                variant: BtnVariant.secondary,
                compact: true,
                icon: Mdi.imageOutline,
                label: t('ocrBenchPick'),
                onPressed: _benchRunning ? null : _runBench,
              ),
            ]),
        ],
      ),
    );
  }
}
