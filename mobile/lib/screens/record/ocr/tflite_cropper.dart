// Offline YOLOv8n TFLite meter detector (Owner: Phak).
// Detects the glucometer bounding box using assets/models/glucometer_crop.tflite
// and crops it to a temp PNG before passing to ML Kit.

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:tflite_flutter/tflite_flutter.dart';

class TfliteCropper {
  static const _asset = 'assets/models/glucometer_crop.tflite';
  static const _inputSize = 320;
  static const _minConf = 0.35;

  Interpreter? _interpreter;
  bool _loadFailed = false;

  Future<Interpreter?> _getInterpreter() async {
    if (_interpreter != null) return _interpreter;
    if (_loadFailed) return null;
    try {
      _interpreter = await Interpreter.fromAsset(_asset);
      return _interpreter;
    } catch (e) {
      _loadFailed = true;
      if (kDebugMode) debugPrint('TfliteCropper load failed: $e');
      return null;
    }
  }

  /// Detects the meter in [imagePath] and writes a cropped temp PNG.
  /// Returns null if the model is unavailable or no meter is detected.
  Future<String?> cropMeter(String imagePath) async {
    final interp = await _getInterpreter();
    if (interp == null) return null;

    final bytes = await File(imagePath).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final src = frame.image;
    try {
      final origW = src.width.toDouble();
      final origH = src.height.toDouble();
      if (origW < 32 || origH < 32) return null;

      final inShape = interp.getInputTensor(0).shape;
      final outShape = interp.getOutputTensor(0).shape; // [1, 5, N] or [1, N, 5]
      final nchw = inShape.length == 4 && inShape[1] == 3;
      final input = await _imageToInput(src, nchw: nchw);
      final output = _allocOutput(outShape);
      interp.run(input, output);

      final box = _bestBox(output, outShape);
      if (kDebugMode && box == null) {
        debugPrint('TfliteCropper no box: in=$inShape out=$outShape');
      }
      if (box == null) return null;

      // Pad by 5% so screen edges and unit labels stay inside the crop.
      final padW = box.w * 0.05;
      final padH = box.h * 0.05;
      final left = ((box.cx - box.w / 2 - padW) * origW).clamp(0.0, origW - 32);
      final top = ((box.cy - box.h / 2 - padH) * origH).clamp(0.0, origH - 32);
      final right = ((box.cx + box.w / 2 + padW) * origW).clamp(left + 32, origW);
      final bottom = ((box.cy + box.h / 2 + padH) * origH).clamp(top + 32, origH);
      final cw = right - left;
      final ch = bottom - top;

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
        final out = File('${Directory.systemTemp.path}/ocr_yolo_${DateTime.now().microsecondsSinceEpoch}.png');
        await out.writeAsBytes(png.buffer.asUint8List(), flush: true);
        if (kDebugMode) debugPrint('TfliteCropper cropped (${cw.toInt()}x${ch.toInt()}) conf=${box.conf.toStringAsFixed(2)}');
        return out.path;
      } finally {
        cropped.dispose();
      }
    } catch (e) {
      if (kDebugMode) debugPrint('TfliteCropper run failed: $e');
      return null;
    } finally {
      src.dispose();
      codec.dispose();
    }
  }

  Future<List<List<List<List<double>>>>> _imageToInput(ui.Image src, {required bool nchw}) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawImageRect(
      src,
      ui.Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, _inputSize.toDouble(), _inputSize.toDouble()),
      ui.Paint(),
    );
    final resized = await recorder.endRecording().toImage(_inputSize, _inputSize);
    final ByteData? rgba;
    try {
      rgba = await resized.toByteData(format: ui.ImageByteFormat.rawRgba);
    } finally {
      resized.dispose();
    }
    final bytes = rgba!.buffer.asUint8List();
    if (nchw) {
      return [
        List.generate(3, (c) {
          return List.generate(_inputSize, (y) {
            return List.generate(_inputSize, (x) => bytes[(y * _inputSize + x) * 4 + c] / 255.0);
          });
        }),
      ];
    }
    return [
      List.generate(_inputSize, (y) {
        return List.generate(_inputSize, (x) {
          final i = (y * _inputSize + x) * 4;
          return [bytes[i] / 255.0, bytes[i + 1] / 255.0, bytes[i + 2] / 255.0];
        });
      }),
    ];
  }

  List<List<List<double>>> _allocOutput(List<int> shape) => [
        List.generate(shape[1], (_) => List.filled(shape[2], 0.0)),
      ];

  _Box? _bestBox(List<List<List<double>>> output, List<int> shape) {
    final rows = output[0];
    final transposed = shape[1] == 5; // [1, 5, N] vs [1, N, 5]
    final count = transposed ? shape[2] : shape[1];
    _Box? best;
    for (var i = 0; i < count; i++) {
      final cx = transposed ? rows[0][i] : rows[i][0];
      final cy = transposed ? rows[1][i] : rows[i][1];
      final w = transposed ? rows[2][i] : rows[i][2];
      final h = transposed ? rows[3][i] : rows[i][3];
      final conf = transposed ? rows[4][i] : rows[i][4];
      if (conf < _minConf) continue;
      if (best == null || conf > best.conf) {
        final scale = math.max(cx, math.max(cy, math.max(w, h))) > 2.0 ? _inputSize.toDouble() : 1.0;
        best = _Box(cx / scale, cy / scale, w / scale, h / scale, conf);
      }
    }
    return best;
  }

  void close() {
    _interpreter?.close();
    _interpreter = null;
  }
}

class _Box {
  const _Box(this.cx, this.cy, this.w, this.h, this.conf);
  final double cx, cy, w, h, conf;
}
