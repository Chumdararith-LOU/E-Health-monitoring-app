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
import 'ocr/roi_crop_view.dart';
import 'ocr/seven_seg_bp_reader.dart';
import 'ocr/token_dump.dart';
import 'reading_form_screen.dart';

enum OcrDevice { bp, glucose }

enum _Phase { intro, crop, reading, failed }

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
  Rect _roi = const Rect.fromLTRB(0.2, 0.25, 0.8, 0.65);
  int _quarterTurns = 0;
  bool _denied = false;
  Timer? _timer;

  /// Created on first real photo, so demo photos and widget tests never start ML Kit.
  MlkitReader? _reader;
  MlkitReader get _ml => _reader ??= MlkitReader();
  SevenSegBpReader? _sevenSeg;
  SevenSegBpReader get _bp7seg => _sevenSeg ??= SevenSegBpReader();

  /// OCR spike (#70), debug builds only.
  bool _benchRunning = false;
  int? _benchCount;

  @override
  void dispose() {
    _timer?.cancel();
    _reader?.close();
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

  /// Reads [path] with ML Kit (lazy fast path: raw → center crop → contrast-enhanced) and parses with [parse].
  /// Keeps trying candidates if a result has low-confidence flags, returning the cleanest result + all seen tokens.
  Future<({T? result, List<OcrToken> tokens, String? yoloPath})> _readWithCrop<T>(
    String path,
    T Function(List<OcrToken>) parse,
    bool Function(T) isFallback,
    bool Function(T) isClean,
    String label, {
    bool useCenterCrop = true,
    bool keepMeterCrop = false,
  }) async {
    setState(() {
      _photo = _photo ?? path;
      _phase = _Phase.reading;
    });
    final temps = <String>[];
    String? keptCrop;
    try {
      final allTokens = <OcrToken>[];
      List<OcrToken> bestTokens = const [];
      String? tokenCropSource;
      List<OcrToken> tokenCropList = const [];
      T? bestResult;

      Future<bool> tryImage(String img) async {
        final tokens = await _ml.read(img);
        allTokens.addAll(tokens);
        if (keepMeterCrop && tokenCropSource == null && tokens.length >= 2 && _unitTokensOnly(tokens).isNotEmpty) {
          tokenCropSource = img;
          tokenCropList = tokens;
        }
        final parsed = parse(tokens);
        final parsedOk = !isFallback(parsed);
        final prev = bestResult;
        final bestOk = prev != null && !isFallback(prev);
        if (prev == null || (parsedOk && !bestOk) || (parsedOk && isClean(parsed) && !isClean(prev))) {
          bestResult = parsed;
          bestTokens = tokens;
        }
        return parsedOk && isClean(parsed);
      }

      // 1. Raw image first (zero PNG encode overhead; fast path for clear photos).
      var done = await tryImage(path);
      // 2. Center crop (strips cluttered background).
      String? centerPath;
      if (!done && useCenterCrop) {
        centerPath = await cropCenterToTemp(path);
        if (centerPath != null) {
          temps.add(centerPath);
          done = await tryImage(centerPath);
        }
      }
      // 3. Contrast-enhanced pass only if still not clean (helps dim/blue LCDs).
      if (!done) {
        final enhTarget = centerPath ?? path;
        final enh = await enhanceForOcrToTemp(enhTarget);
        if (enh != null) {
          temps.add(enh);
          await tryImage(enh);
        }
      }

      if (keepMeterCrop && tokenCropSource != null && tokenCropList.length >= 2) {
        final minX = tokenCropList.map((t) => t.x).reduce(math.min);
        final minY = tokenCropList.map((t) => t.y).reduce(math.min);
        final maxX = tokenCropList.map((t) => t.x + t.w).reduce(math.max);
        final maxY = tokenCropList.map((t) => t.y + t.h).reduce(math.max);
        final padX = (maxX - minX) * 0.10;
        final padY = (maxY - minY) * 0.10;
        keptCrop = await cropPixelRectToTemp(
          tokenCropSource!,
          Rect.fromLTRB(minX - padX, minY - padY, maxX + padX, maxY + padY),
        );
      }
      if (kDebugMode) {
        debugPrint('OCR $label $bestResult from $bestTokens');
        await TokenDump.add(path.split(RegExp(r'[/\\]')).last, bestTokens);
      }
      return (result: bestResult, tokens: allTokens, yoloPath: keptCrop);
    } catch (e) {
      if (kDebugMode) debugPrint('OCR $label failed: $e');
      return (result: null, tokens: const <OcrToken>[], yoloPath: keptCrop);
    } finally {
      for (final t in temps) {
        try {
          await File(t).delete();
        } catch (_) {}
      }
    }
  }

  /// Extracts unit-only tokens (mg/dL, mmol/L) from ML Kit so 7-segment digits inherit the real meter unit.
  List<OcrToken> _unitTokensOnly(List<OcrToken> tokens) {
    final unitRe = RegExp(r'(mg\s*/?\s*d|mmol)', caseSensitive: false);
    return tokens.where((t) => unitRe.hasMatch(t.text)).toList();
  }

  /// Runs the full automatic offline pipeline for [path]:
  /// 1) ML Kit across 0°, 90°, 270° (with YOLO/center crop + contrast enhancement).
  /// 2) For glucose: if ML Kit misses or only gets a low-confidence reading, tries 7-seg TFLite on YOLO crop.
  /// 3) For BP: falls back to offline 7-segment TFLite on 0° if ML Kit misses.
  Future<void> _autoRead(String path) async {
    setState(() {
      _photo = path;
      _quarterTurns = 0;
      _phase = _Phase.reading;
    });
    GlucoseResult? bestFlaggedGlucose;
    for (final turns in const [0, 1, 3]) {
      String? rotPath;
      try {
        final target = turns == 0
            ? path
            : (rotPath = await cropRectToTemp(path, const Rect.fromLTRB(0, 0, 1, 1), quarterTurns: turns)) ?? path;
        if (widget.device == OcrDevice.glucose) {
          final res = await _readGlucoseCandidate(target, isAuto: true, allowSevenSeg: true);
          if (!mounted) return;
          if (res != null && !res.fallback && res.mgdl != null) {
            if (res.lowConfidenceFields.isEmpty) {
              _goToForm(Prefill(glucose: res.mgdl, lowConfidence: res.lowConfidenceFields).withPhoto(path));
              return;
            }
            bestFlaggedGlucose ??= res;
          }
        } else {
          final ok = await _tryReadBp(target, path, isAuto: true, allowSevenSeg: false);
          if (ok || !mounted) return;
        }
      } finally {
        if (rotPath != null) {
          try {
            await File(rotPath).delete();
          } catch (_) {}
        }
      }
    }
    if (widget.device == OcrDevice.glucose && bestFlaggedGlucose != null && mounted) {
      _goToForm(
        Prefill(
          glucose: bestFlaggedGlucose.mgdl,
          lowConfidence: bestFlaggedGlucose.lowConfidenceFields,
        ).withPhoto(path),
      );
      return;
    }
    if (widget.device == OcrDevice.bp && mounted) {
      if (await _tryReadBp(path, path, isAuto: true, allowSevenSeg: true, mlKitFirst: false)) return;
    }
    if (!mounted) return;
    setState(() => _phase = _Phase.failed); // US-09 (offers Frame display / Type / Retake)
  }

  /// US-08: reads a glucose meter image with ML Kit and optional 7-segment TFLite fallback on YOLO/ROI crop.
  Future<GlucoseResult?> _readGlucoseCandidate(
    String ocrPath, {
    required bool isAuto,
    required bool allowSevenSeg,
  }) async {
    final read = await _readWithCrop<GlucoseResult>(
      ocrPath,
      parseGlucose,
      (r) => r.fallback || r.mgdl == null,
      (r) => r.lowConfidenceFields.isEmpty,
      'glucose',
      useCenterCrop: isAuto,
      keepMeterCrop: isAuto && allowSevenSeg,
    );
    var result = read.result;
    final yoloPath = read.yoloPath;
    try {
      final needsSevenSeg = result == null || result.fallback || result.mgdl == null || result.lowConfidenceFields.isNotEmpty;
      // In auto mode only run 7-seg on a YOLO meter crop (never on raw cluttered backgrounds).
      final segTarget = isAuto ? yoloPath : ocrPath;
      if (allowSevenSeg && needsSevenSeg && segTarget != null) {
        final segTokens = await _bp7seg.read(segTarget, singleValue: true);
        if (segTokens.isNotEmpty) {
          final combined = [...segTokens, ..._unitTokensOnly(read.tokens)];
          final segResult = parseGlucose(combined);
          if (kDebugMode) debugPrint('OCR glucose (7seg) $segResult from $combined');
          if (!segResult.fallback && segResult.mgdl != null) {
            final curInvalid = result == null || result.fallback || result.mgdl == null;
            final segCleaner = segResult.lowConfidenceFields.length < (result?.lowConfidenceFields.length ?? 99);
            if (curInvalid || segCleaner) {
              result = segResult;
            }
          }
        }
      }
      return result;
    } finally {
      if (yoloPath != null) {
        try {
          await File(yoloPath).delete();
        } catch (_) {}
      }
    }
  }

  /// US-08: try reading a glucose meter image. Returns true if it navigated to the form.
  Future<bool> _tryReadGlucose(
    String ocrPath,
    String originalPhoto, {
    required bool isAuto,
    required bool allowSevenSeg,
  }) async {
    final result = await _readGlucoseCandidate(ocrPath, isAuto: isAuto, allowSevenSeg: allowSevenSeg);
    if (!mounted) return false;
    final mgdl = result?.mgdl;
    if (result == null || result.fallback || mgdl == null) return false;
    _goToForm(Prefill(glucose: mgdl, lowConfidence: result.lowConfidenceFields).withPhoto(originalPhoto));
    return true;
  }

  /// US-07: try reading a BP monitor image. Returns true if it navigated to the form.
  Future<bool> _tryReadBp(
    String ocrPath,
    String originalPhoto, {
    required bool isAuto,
    required bool allowSevenSeg,
    bool mlKitFirst = true,
  }) async {
    BpResult? result;
    if (mlKitFirst) {
      final read = await _readWithCrop<BpResult>(
        ocrPath,
        parseBp,
        (r) => r.fallback || r.systolic == null || r.diastolic == null || r.pulse == null,
        (r) => r.flagged.isEmpty,
        'bp',
        useCenterCrop: isAuto,
      );
      result = read.result;
    }
    if (allowSevenSeg &&
        (result == null || result.fallback || result.systolic == null || result.diastolic == null || result.pulse == null)) {
      final segResult = await _readBpSevenSegMultiScale(ocrPath, tryCrops: isAuto);
      if (segResult != null) {
        result = segResult;
      }
    }
    if (!mounted) return false;
    if (result == null || result.fallback || result.systolic == null || result.diastolic == null || result.pulse == null) {
      return false;
    }
    _goToForm(
      Prefill(
        systolic: result.systolic,
        diastolic: result.diastolic,
        pulse: result.pulse,
        lowConfidence: result.flagged,
      ).withPhoto(originalPhoto),
    );
    return true;
  }

  /// Runs offline 7-segment BP OCR on [ocrPath], and in auto mode also tries 65% and 50%
  /// center crops so full-frame desk photos of a BP monitor isolate the LCD automatically.
  Future<BpResult?> _readBpSevenSegMultiScale(String ocrPath, {required bool tryCrops}) async {
    final temps = <String>[];
    try {
      final candidates = <String>[ocrPath];
      if (tryCrops) {
        for (final frac in const [0.65, 0.50]) {
          final crop = await cropCenterToTemp(ocrPath, fraction: frac);
          if (crop != null) {
            temps.add(crop);
            candidates.add(crop);
          }
        }
      }
      for (final target in candidates) {
        final segTokens = await _bp7seg.read(target);
        if (segTokens.isEmpty) continue;
        final segResult = parseBp(segTokens);
        if (kDebugMode) debugPrint('OCR bp (7seg) $segResult from $segTokens');
        if (!segResult.fallback &&
            segResult.systolic != null &&
            segResult.diastolic != null &&
            segResult.pulse != null) {
          return segResult;
        }
      }
      return null;
    } finally {
      for (final t in temps) {
        try {
          await File(t).delete();
        } catch (_) {}
      }
    }
  }

  Future<void> _confirmRoi() async {
    final photo = _photo;
    if (photo == null) return;
    setState(() => _phase = _Phase.reading);
    String? roiPath;
    try {
      roiPath = await cropRectToTemp(photo, _roi, quarterTurns: _quarterTurns);
      final target = roiPath ?? photo;
      final ok = widget.device == OcrDevice.glucose
          ? await _tryReadGlucose(target, photo, isAuto: false, allowSevenSeg: true)
          : await _tryReadBp(target, photo, isAuto: false, allowSevenSeg: true);
      if (!ok && mounted) setState(() => _phase = _Phase.failed);
    } finally {
      if (roiPath != null) {
        try {
          await File(roiPath).delete();
        } catch (_) {}
      }
    }
  }

  /// OCR benchmark (#70 / US-07): read many photos and share the OCR tokens
  /// for `bench.py from-tokens`. Uses ML Kit + offline 7-segment TFLite fallback for BP.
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
        var tokens = await _ml.read(f.path);
        if (widget.device == OcrDevice.bp && parseBp(tokens).fallback) {
          final seg = await _bp7seg.read(f.path);
          if (seg.isNotEmpty) tokens = seg;
        }
        await TokenDump.add(f.name, tokens);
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
    _roi = widget.device == OcrDevice.glucose
        ? const Rect.fromLTRB(0.20, 0.25, 0.80, 0.65)
        : const Rect.fromLTRB(0.20, 0.15, 0.80, 0.85);
    await _autoRead(file.path);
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

    if (_phase == _Phase.crop && photo != null) {
      return StackPage(
        title: t('ocrCropTitle'),
        child: AppScreen(
          footer: [
            AppButton(icon: Mdi.cropFree, label: t('ocrReadNow'), onPressed: _confirmRoi),
            AppButton(
              variant: BtnVariant.secondary,
              icon: Mdi.phoneRotatePortrait,
              label: t('ocrRotate'),
              onPressed: () => setState(() => _quarterTurns = (_quarterTurns + 1) % 4),
            ),
            AppButton(
              variant: BtnVariant.secondary,
              icon: Mdi.cameraRetakeOutline,
              label: t('retakePhoto'),
              onPressed: () => setState(() => _phase = _Phase.intro),
            ),
          ],
          children: [
            ...identity,
            RoiCropView(
              imagePath: photo,
              initialRect: _roi,
              quarterTurns: _quarterTurns,
              showBpGuides: widget.device == OcrDevice.bp,
              onChanged: (r) => _roi = r,
            ),
            AppText(t('ocrCropHint'), variant: TextVariant.caption, color: C.textMuted),
          ],
        ),
      );
    }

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
            if (!photo.startsWith('demo:'))
              AppButton(
                variant: BtnVariant.secondary,
                icon: Mdi.cropFree,
                label: t('ocrCropTitle'),
                onPressed: () => setState(() => _phase = _Phase.crop),
              ),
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
