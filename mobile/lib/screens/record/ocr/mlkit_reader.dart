// On-device text recognition with Google ML Kit (Owner: Phak).
// Turns a photo into OcrTokens; glucose_parser.dart decides what they mean.
// Runs offline on the phone, so no photo leaves the device (NFR-03).

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'ocr_token.dart';

class MlkitReader {
  final TextRecognizer _recognizer = TextRecognizer(script: TextRecognitionScript.latin);

  /// One token per word (ML Kit "element"), like Tesseract's words in the bench.
  Future<List<OcrToken>> read(String path) async {
    final result = await _recognizer.processImage(InputImage.fromFilePath(path));
    return [
      for (final block in result.blocks)
        for (final line in block.lines)
          for (final e in line.elements)
            if (e.text.trim().isNotEmpty)
              OcrToken(
                e.text,
                e.boundingBox.left,
                e.boundingBox.top,
                e.boundingBox.width,
                e.boundingBox.height,
                // ML Kit gives 0–1 on Android and nothing on iOS; the parser uses 0–100.
                e.confidence == null ? null : e.confidence! * 100,
              ),
    ];
  }

  Future<void> close() => _recognizer.close();
}
