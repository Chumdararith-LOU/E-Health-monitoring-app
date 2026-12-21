// Pure-Flutter ROI crop, rotation, and contrast enhancement for OCR (Owner: Phak).
// 100% offline, zero external packages.

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Max longest edge for intermediate OCR temp PNGs (keeps ML Kit crisp while making
/// rotation, contrast enhancement, and PNG encoding 4–8× faster on mobile/emulator).
const int _maxOcrDim = 1024;

/// Crops a normalized [normRect] (0..1 in the rotated view) of [imagePath]
/// after applying [quarterTurns] (0, 1, 2, 3 clockwise 90° steps) into a temp PNG.
Future<String?> cropRectToTemp(String imagePath, ui.Rect normRect, {int quarterTurns = 0}) async {
  final bytes = await File(imagePath).readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final src = frame.image;
  try {
    final turns = ((quarterTurns % 4) + 4) % 4;
    final ui.Image oriented;
    if (turns == 0) {
      oriented = src;
    } else {
      oriented = await _rotateImage(src, turns);
    }
    try {
      final w = oriented.width.toDouble();
      final h = oriented.height.toDouble();
      final left = (normRect.left.clamp(0.0, 0.95) * w).roundToDouble();
      final top = (normRect.top.clamp(0.0, 0.95) * h).roundToDouble();
      final right = (normRect.right.clamp(0.05, 1.0) * w).roundToDouble();
      final bottom = (normRect.bottom.clamp(0.05, 1.0) * h).roundToDouble();
      final cw = right - left;
      final ch = bottom - top;
      if (cw < 24 || ch < 24) return null;

      final scale = math.min(1.0, _maxOcrDim / math.max(cw, ch));
      final outW = math.max(24, (cw * scale).round());
      final outH = math.max(24, (ch * scale).round());

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawImageRect(
        oriented,
        ui.Rect.fromLTWH(left, top, cw, ch),
        ui.Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        ui.Paint(),
      );
      final cropped = await recorder.endRecording().toImage(outW, outH);
      try {
        final png = await cropped.toByteData(format: ui.ImageByteFormat.png);
        if (png == null) return null;
        final out = File('${Directory.systemTemp.path}/ocr_crop_${DateTime.now().microsecondsSinceEpoch}.png');
        await out.writeAsBytes(png.buffer.asUint8List(), flush: true);
        return out.path;
      } finally {
        cropped.dispose();
      }
    } finally {
      if (!identical(oriented, src)) oriented.dispose();
    }
  } finally {
    src.dispose();
    codec.dispose();
  }
}

Future<ui.Image> _rotateImage(ui.Image src, int turns) async {
  final w = src.width.toDouble();
  final h = src.height.toDouble();
  final scale = math.min(1.0, _maxOcrDim / math.max(w, h));
  final sw = w * scale;
  final sh = h * scale;
  final outW = turns.isOdd ? sh : sw;
  final outH = turns.isOdd ? sw : sh;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.translate(outW / 2, outH / 2);
  canvas.rotate(turns * math.pi / 2);
  canvas.translate(-sw / 2, -sh / 2);
  canvas.drawImageRect(
    src,
    ui.Rect.fromLTWH(0, 0, w, h),
    ui.Rect.fromLTWH(0, 0, sw, sh),
    ui.Paint(),
  );
  return recorder.endRecording().toImage(outW.round(), outH.round());
}

/// Produces a high-contrast grayscale PNG (3rd–92nd percentile stretch) of [imagePath]
/// so dim gray/blue LCD digits look like crisp black text on white paper for ML Kit.
Future<String?> enhanceForOcrToTemp(String imagePath) async {
  final bytes = await File(imagePath).readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final rawSrc = frame.image;
  ui.Image src = rawSrc;
  try {
    final scale = math.min(1.0, _maxOcrDim / math.max(rawSrc.width, rawSrc.height));
    if (scale < 1.0) {
      final dw = math.max(16, (rawSrc.width * scale).round());
      final dh = math.max(16, (rawSrc.height * scale).round());
      final rec = ui.PictureRecorder();
      ui.Canvas(rec).drawImageRect(
        rawSrc,
        ui.Rect.fromLTWH(0, 0, rawSrc.width.toDouble(), rawSrc.height.toDouble()),
        ui.Rect.fromLTWH(0, 0, dw.toDouble(), dh.toDouble()),
        ui.Paint(),
      );
      src = await rec.endRecording().toImage(dw, dh);
    }
    final w = src.width;
    final h = src.height;
    if (w < 16 || h < 16) return null;
    final rgba = await src.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (rgba == null) return null;
    final raw = rgba.buffer.asUint8List();
    final n = w * h;
    final gray = Uint8List(n);
    final hist = List<int>.filled(256, 0);
    for (var i = 0; i < n; i++) {
      final p = i * 4;
      final g = (0.299 * raw[p] + 0.587 * raw[p + 1] + 0.114 * raw[p + 2]).round().clamp(0, 255);
      gray[i] = g;
      hist[g]++;
    }

    // 3rd and 92nd percentile stretch makes dark LCD segments pitch-black and LCD glass bright white.
    int percentile(double frac) {
      final target = (n * frac).round();
      var acc = 0;
      for (var i = 0; i < 256; i++) {
        acc += hist[i];
        if (acc >= target) return i;
      }
      return 255;
    }

    final lo = percentile(0.03);
    final hi = math.max(lo + 10, percentile(0.92));
    final span = (hi - lo).toDouble();
    final outRgba = Uint8List(n * 4);
    for (var i = 0; i < n; i++) {
      final v = (((gray[i] - lo) / span) * 255.0).round().clamp(0, 255);
      final p = i * 4;
      outRgba[p] = v;
      outRgba[p + 1] = v;
      outRgba[p + 2] = v;
      outRgba[p + 3] = 255;
    }

    final imm = await ui.ImmutableBuffer.fromUint8List(outRgba);
    final desc = ui.ImageDescriptor.raw(imm, width: w, height: h, pixelFormat: ui.PixelFormat.rgba8888);
    final encCodec = await desc.instantiateCodec();
    final encFrame = await encCodec.getNextFrame();
    final enhanced = encFrame.image;
    try {
      final png = await enhanced.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) return null;
      final out = File('${Directory.systemTemp.path}/ocr_enh_${DateTime.now().microsecondsSinceEpoch}.png');
      await out.writeAsBytes(png.buffer.asUint8List(), flush: true);
      return out.path;
    } finally {
      enhanced.dispose();
      encCodec.dispose();
      desc.dispose();
      imm.dispose();
    }
  } finally {
    if (!identical(src, rawSrc)) src.dispose();
    rawSrc.dispose();
    codec.dispose();
  }
}

/// Crops a pixel-space rectangle [pixelRect] of [imagePath] (clamped to image bounds) into a temp PNG.
Future<String?> cropPixelRectToTemp(String imagePath, ui.Rect pixelRect) async {
  final bytes = await File(imagePath).readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final src = frame.image;
  try {
    final w = src.width.toDouble();
    final h = src.height.toDouble();
    final left = pixelRect.left.clamp(0.0, math.max(0.0, w - 24)).roundToDouble();
    final top = pixelRect.top.clamp(0.0, math.max(0.0, h - 24)).roundToDouble();
    final right = pixelRect.right.clamp(left + 24, w).roundToDouble();
    final bottom = pixelRect.bottom.clamp(top + 24, h).roundToDouble();
    final cw = right - left;
    final ch = bottom - top;
    if (cw < 24 || ch < 24) return null;

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawImageRect(
      src,
      ui.Rect.fromLTWH(left, top, cw, ch),
      ui.Rect.fromLTWH(0, 0, cw, ch),
      ui.Paint(),
    );
    final cropped = await recorder.endRecording().toImage(cw.toInt(), ch.toInt());
    try {
      final png = await cropped.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) return null;
      final out = File('${Directory.systemTemp.path}/ocr_tok_${DateTime.now().microsecondsSinceEpoch}.png');
      await out.writeAsBytes(png.buffer.asUint8List(), flush: true);
      return out.path;
    } finally {
      cropped.dispose();
    }
  } finally {
    src.dispose();
    codec.dispose();
  }
}

/// Crops the center [fraction] (0 < fraction <= 1) of [imagePath] into a temp PNG.
Future<String?> cropCenterToTemp(String imagePath, {double fraction = 0.65}) {
  assert(fraction > 0 && fraction <= 1);
  final margin = (1.0 - fraction) / 2.0;
  return cropRectToTemp(imagePath, ui.Rect.fromLTWH(margin, margin, fraction, fraction));
}
