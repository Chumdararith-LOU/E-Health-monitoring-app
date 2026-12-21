// Offline 7-segment digit classifier using assets/models/seven_seg_digit.tflite (Owner: Phak).
// Input: 24x24 grayscale patch (0..1); Output: digit 0..9 + confidence (0..1).

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:tflite_flutter/tflite_flutter.dart';

class SevenSegPrediction {
  const SevenSegPrediction(this.digit, this.confidence);
  final int digit;
  final double confidence;
}

class SevenSegClassifier {
  static const _asset = 'assets/models/seven_seg_digit.tflite';
  static const inputSize = 24;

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
      if (kDebugMode) debugPrint('SevenSegClassifier load failed: $e');
      return null;
    }
  }

  /// Classifies a normalized 24x24 grayscale patch ([0.0..1.0]).
  Future<SevenSegPrediction?> classify(List<List<double>> gray24x24) async {
    final interp = await _getInterpreter();
    if (interp == null) return null;
    final input = [
      [
        for (var y = 0; y < inputSize; y++)
          [
            for (var x = 0; x < inputSize; x++) [gray24x24[y][x]],
          ],
      ],
    ];
    final output = [List.filled(10, 0.0)];
    interp.run(input, output);
    var bestIdx = 0;
    var bestConf = output[0][0];
    for (var i = 1; i < 10; i++) {
      if (output[0][i] > bestConf) {
        bestConf = output[0][i];
        bestIdx = i;
      }
    }
    return SevenSegPrediction(bestIdx, bestConf);
  }

  void close() {
    _interpreter?.close();
    _interpreter = null;
  }
}
