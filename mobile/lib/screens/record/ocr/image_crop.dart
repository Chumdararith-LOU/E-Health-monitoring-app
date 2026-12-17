// Pure-Flutter center-crop helper for OCR (Owner: Phak).
// Strips outer background and printed brand logos before passing to ML Kit.

import 'dart:io';
import 'dart:ui' as ui;

/// Crops the center [fraction] (0 < fraction <= 1) of [imagePath] into a temp PNG.
/// Returns the temp file path, or null if the image cannot be decoded.
Future<String?> cropCenterToTemp(String imagePath, {double fraction = 0.65}) async {
  assert(fraction > 0 && fraction <= 1);
  final bytes = await File(imagePath).readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final src = frame.image;
  try {
    final w = src.width.toDouble();
    final h = src.height.toDouble();
    final cw = (w * fraction).roundToDouble();
    final ch = (h * fraction).roundToDouble();
    if (cw < 32 || ch < 32) return null;

    final left = (w - cw) / 2;
    final top = (h - ch) / 2;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawImageRect(
      src,
      ui.Rect.fromLTWH(left, top, cw, ch),
      ui.Rect.fromLTWH(0, 0, cw, ch),
      ui.Paint(),
    );
    final picture = recorder.endRecording();
    final cropped = await picture.toImage(cw.toInt(), ch.toInt());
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
    src.dispose();
    codec.dispose();
  }
}
