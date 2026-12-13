// OCR spike (#70), debug builds only: save the ML Kit tokens of each photo as
// one JSON line, in the format `python3 bench.py from-tokens` reads:
//   {"photo": "glu_01.jpg", "tokens": [{"text": "118", "x": .., "y": .., "w": .., "h": .., "conf": ..}]}
// Then share the file to the laptop (Telegram, Drive, email…). Owner: Phak.

import 'dart:convert';
import 'dart:io';

import 'package:share_plus/share_plus.dart';

import 'ocr_token.dart';

class TokenDump {
  TokenDump._();

  static File get _file => File('${Directory.systemTemp.path}/tokens_mlkit.jsonl');

  /// Starts a new dump (call before a benchmark run).
  static Future<void> clear() async {
    if (await _file.exists()) await _file.delete();
  }

  static Future<void> add(String photoName, List<OcrToken> tokens) async {
    final line = jsonEncode({
      'photo': photoName,
      'tokens': [for (final t in tokens) t.toJson()],
    });
    await _file.writeAsString('$line\n', mode: FileMode.append, flush: true);
  }

  static Future<int> count() async {
    if (!await _file.exists()) return 0;
    return (await _file.readAsLines()).where((l) => l.trim().isNotEmpty).length;
  }

  static Future<void> share() async {
    if (!await _file.exists()) return;
    await SharePlus.instance.share(ShareParams(files: [XFile(_file.path)], text: 'tokens_mlkit.jsonl'));
  }
}
