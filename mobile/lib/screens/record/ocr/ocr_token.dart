// One piece of text an OCR engine found on the photo (Owner: Phak).
// Same shape as Token in tools/ocr-bench/ocrbench/parse.py, so the app and
// the benchmark parse the same tokens the same way.

class OcrToken {
  const OcrToken(this.text, this.x, this.y, this.w, this.h, [this.conf]);

  final String text;

  /// Box in image pixels.
  final double x, y, w, h;

  /// 0–100, or null when the engine gives no confidence.
  final double? conf;

  double get cy => y + h / 2;

  /// One token in the JSON-lines dump read by `bench.py from-tokens`.
  Map<String, Object> toJson() => {
        'text': text,
        'x': x,
        'y': y,
        'w': w,
        'h': h,
        if (conf != null) 'conf': conf!,
      };

  @override
  String toString() => 'OcrToken($text, h=$h${conf == null ? '' : ', conf=$conf'})';
}
