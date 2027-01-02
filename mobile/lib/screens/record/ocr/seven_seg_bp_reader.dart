// Offline 7-segment BP monitor reader using assets/models/seven_seg_digit.tflite (Owner: Phak).
// Segments dark 7-segment LCD digits with local-mean thresholding + connected components,
// classifies each 24x24 inverted patch with SevenSegClassifier, and returns OcrTokens for parseBp().

import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

import 'bp_parser.dart';
import 'ocr_token.dart';
import 'seven_seg_classifier.dart';

class SevenSegBpReader {
  SevenSegBpReader([SevenSegClassifier? classifier]) : _classifier = classifier ?? SevenSegClassifier();

  final SevenSegClassifier _classifier;

  Future<List<OcrToken>> read(String imagePath, {bool singleValue = false}) async {
    final bytes = await File(imagePath).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final src = frame.image;
    try {
      final scale = 240.0 / math.max(src.width, src.height);
      final w = math.max(32, (src.width * scale).round());
      final h = math.max(32, (src.height * scale).round());
      final gray = await _toGrayscale(src, w, h);
      if (gray == null) return const [];

      var tokens = await _readFromGray(gray, w, h, singleValue: singleValue, offset: 18.0, radiusDiv: 8, rx: 0);
      // Retry with tighter local window / lower offset / 1px horizontal bridge when BP parsing falls back.
      if (!singleValue && parseBp(tokens).fallback) {
        for (final (off, rDiv, rx) in const [(10.0, 12, 0), (12.0, 10, 1)]) {
          final retry = await _readFromGray(gray, w, h, singleValue: singleValue, offset: off, radiusDiv: rDiv, rx: rx);
          if (!parseBp(retry).fallback) {
            tokens = retry;
            break;
          }
          if (retry.length > tokens.length) tokens = retry;
        }
      }
      return tokens;
    } catch (e) {
      if (kDebugMode) debugPrint('SevenSegBpReader failed: $e');
      return const [];
    } finally {
      src.dispose();
      codec.dispose();
    }
  }

  Future<List<OcrToken>> _readFromGray(
    Float32List gray,
    int w,
    int h, {
    required bool singleValue,
    required double offset,
    required int radiusDiv,
    required int rx,
  }) async {
    final mask = _adaptiveThreshold(gray, w, h, offset: offset, radiusDiv: radiusDiv);
    final dil = _dilate(mask, w, h, rx: rx, ry: 2);
    final boxes = _connectedDigitBoxes(dil, w, h, singleValue: singleValue);
    if (boxes.isEmpty) return const [];

    final rows = groupDigitRows(boxes);
    final tokens = <OcrToken>[];
    for (final rawRow in rows) {
      final row = alignRowBaseline(cleanRowBoxes(rawRow, imageWidth: w));
      if (row.length < 2) continue;
      final buf = StringBuffer();
      var confSum = 0.0;
      var valid = true;
      for (final b in row) {
        if (isNarrowOne(b)) {
          buf.write('1');
          confSum += 85.0;
          continue;
        }
        final patch = _extractPatch24(gray, w, h, b);
        final pred = await _classifier.classify(patch);
        if (pred == null) {
          valid = false;
          break;
        }
        buf.write(pred.digit);
        confSum += pred.confidence * 100.0;
      }
      if (!valid) continue;
      final text = buf.toString();
      // Real 7-segment BP/glucose readings never start with '0' (filters buttons like "02" or upside-down "011").
      if (text.startsWith('0')) continue;
      final minX = row.map((b) => b.x).reduce(math.min).toDouble();
      final minY = row.map((b) => b.y).reduce(math.min).toDouble();
      final maxX = row.map((b) => b.x + b.w).reduce(math.max).toDouble();
      final maxY = row.map((b) => b.y + b.h).reduce(math.max).toDouble();
      tokens.add(OcrToken(text, minX, minY, maxX - minX, maxY - minY, confSum / row.length));
    }
    if (kDebugMode) {
      debugPrint(
        'SevenSegBpReader(single=$singleValue, off=$offset) ${w}x$h boxes=${boxes.length} '
        'rows=${rows.map((r) => r.length).toList()} tokens=$tokens',
      );
    }
    return tokens;
  }

  Future<Float32List?> _toGrayscale(ui.Image src, int w, int h) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawImageRect(
      src,
      ui.Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      ui.Paint(),
    );
    final resized = await recorder.endRecording().toImage(w, h);
    final ByteData? rgba;
    try {
      rgba = await resized.toByteData(format: ui.ImageByteFormat.rawRgba);
    } finally {
      resized.dispose();
    }
    if (rgba == null) return null;
    final b = rgba.buffer.asUint8List();
    final out = Float32List(w * h);
    for (var i = 0; i < w * h; i++) {
      final p = i * 4;
      out[i] = 0.299 * b[p] + 0.587 * b[p + 1] + 0.114 * b[p + 2];
    }
    return out;
  }

  Uint8List _adaptiveThreshold(Float32List gray, int w, int h, {double offset = 18.0, int radiusDiv = 8}) {
    final r = math.max(6, math.min(w, h) ~/ radiusDiv);
    final ii = Float64List((h + 1) * (w + 1));
    for (var y = 0; y < h; y++) {
      var rowSum = 0.0;
      for (var x = 0; x < w; x++) {
        rowSum += gray[y * w + x];
        ii[(y + 1) * (w + 1) + (x + 1)] = ii[y * (w + 1) + (x + 1)] + rowSum;
      }
    }
    final mask = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      final y0 = math.max(0, y - r);
      final y1 = math.min(h, y + r + 1);
      for (var x = 0; x < w; x++) {
        final x0 = math.max(0, x - r);
        final x1 = math.min(w, x + r + 1);
        final sum = ii[y1 * (w + 1) + x1] -
            ii[y0 * (w + 1) + x1] -
            ii[y1 * (w + 1) + x0] +
            ii[y0 * (w + 1) + x0];
        final mean = sum / ((y1 - y0) * (x1 - x0));
        if (gray[y * w + x] < mean - offset) mask[y * w + x] = 1;
      }
    }
    return mask;
  }

  Uint8List _dilate(Uint8List src, int w, int h, {required int rx, required int ry}) {
    final tmp = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (src[y * w + x] == 0) continue;
        final y0 = math.max(0, y - ry);
        final y1 = math.min(h - 1, y + ry);
        for (var ny = y0; ny <= y1; ny++) {
          tmp[ny * w + x] = 1;
        }
      }
    }
    final out = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (tmp[y * w + x] == 0) continue;
        final x0 = math.max(0, x - rx);
        final x1 = math.min(w - 1, x + rx);
        for (var nx = x0; nx <= x1; nx++) {
          out[y * w + nx] = 1;
        }
      }
    }
    return out;
  }

  List<DigitBox> _connectedDigitBoxes(Uint8List mask, int w, int h, {bool singleValue = false}) {
    final vis = Uint8List(w * h);
    final raw = <DigitBox>[];
    final q = Queue<int>();
    final minH = h * (singleValue ? 0.14 : 0.10);
    final fragMinH = h * 0.05;
    final maxH = h * (singleValue ? 0.90 : 0.48);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final idx = y * w + x;
        if (mask[idx] == 0 || vis[idx] != 0) continue;
        vis[idx] = 1;
        q.add(idx);
        var minX = x, maxX = x, minY = y, maxY = y;
        while (q.isNotEmpty) {
          final cur = q.removeFirst();
          final cy = cur ~/ w;
          final cx = cur % w;
          if (cx < minX) minX = cx;
          if (cx > maxX) maxX = cx;
          if (cy < minY) minY = cy;
          if (cy > maxY) maxY = cy;
          if (cy > 0) {
            final n = cur - w;
            if (mask[n] != 0 && vis[n] == 0) {
              vis[n] = 1;
              q.add(n);
            }
          }
          if (cy + 1 < h) {
            final n = cur + w;
            if (mask[n] != 0 && vis[n] == 0) {
              vis[n] = 1;
              q.add(n);
            }
          }
          if (cx > 0) {
            final n = cur - 1;
            if (mask[n] != 0 && vis[n] == 0) {
              vis[n] = 1;
              q.add(n);
            }
          }
          if (cx + 1 < w) {
            final n = cur + 1;
            if (mask[n] != 0 && vis[n] == 0) {
              vis[n] = 1;
              q.add(n);
            }
          }
        }
        final bw = maxX - minX + 1;
        final bh = maxY - minY + 1;
        final aspect = bw / bh;
        // Reject full-frame borders by size instead of pixel edge, so rightmost digits (e.g. pulse) are kept.
        final notBorder = singleValue ? (bw < w * 0.65 && bh < h * 0.95) : (bw < w * 0.45 && bh < h * 0.48);
        if (bh >= fragMinH && bh <= maxH && notBorder && aspect >= 0.12 && aspect <= 1.85) {
          raw.add(DigitBox(minX, minY, bw, bh));
        }
      }
    }
    final merged = mergeVerticalFragments(raw, imageHeight: h, maxH: maxH);
    final boxes = <DigitBox>[];
    for (final b in merged) {
      if (b.h < minH || b.h > maxH) continue;
      final aspect = b.w / b.h;
      if (aspect >= 0.12 && aspect <= 0.95) {
        boxes.add(b);
      } else if (aspect > 0.95 && aspect <= 1.85) {
        // Two touching digits (e.g. "85" or "97"): split horizontally into two boxes.
        final half = b.w ~/ 2;
        boxes.add(DigitBox(b.x, b.y, half, b.h));
        boxes.add(DigitBox(b.x + half, b.y, b.w - half, b.h));
      }
    }
    return boxes;
  }

  /// Extracts a 24x24 inverted (white-on-black) patch matching seven_seg_digit.tflite.
  /// Suppresses LCD background grain below the patch's 45th-percentile so off segments stay pure 0.0.
  List<List<double>> _extractPatch24(Float32List gray, int w, int h, DigitBox b) {
    final bh = (b.h + 2).toDouble();
    final bw = math.max((b.w + 2).toDouble(), bh * 0.55);
    final x0 = b.x + b.w / 2.0 - bw / 2.0;
    final y0 = (b.y - 1).toDouble();
    const sz = SevenSegClassifier.inputSize;
    final vals = <double>[];
    for (var y = math.max(0, b.y); y < math.min(h, b.y + b.h); y++) {
      for (var x = math.max(0, b.x); x < math.min(w, b.x + b.w); x++) {
        vals.add(gray[y * w + x]);
      }
    }
    vals.sort();
    final minV = vals.isEmpty ? 0.0 : vals[(vals.length * 0.05).floor()];
    // Median/55th-percentile represents bright LCD background; anything brighter becomes 0.0 (off).
    final bgV = vals.isEmpty ? 255.0 : vals[(vals.length * 0.55).floor()];
    final span = math.max(12.0, bgV - minV);
    return List.generate(sz, (py) {
      final sy = (y0 + (py + 0.5) * bh / sz).round();
      return List.generate(sz, (px) {
        final sx = (x0 + (px + 0.5) * bw / sz).round();
        if (sx < b.x || sx >= b.x + b.w || sy < b.y || sy >= b.y + b.h || sx < 0 || sx >= w || sy < 0 || sy >= h) {
          return 0.0; // clean black padding, never bleed from adjacent digits
        }
        final norm = (bgV - gray[sy * w + sx]) / span;
        return norm <= 0.15 ? 0.0 : norm.clamp(0.0, 1.0);
      });
    });
  }

  void close() => _classifier.close();
}

class DigitBox {
  const DigitBox(this.x, this.y, this.w, this.h);
  final int x, y, w, h;
  double get cy => y + h / 2.0;
}

/// Reconnects vertically split 7-segment digits (e.g. "7" whose top hook and bottom bar
/// separated across a 4–6px gap) without merging separate rows.
List<DigitBox> mergeVerticalFragments(List<DigitBox> boxes, {required int imageHeight, required double maxH}) {
  final list = [...boxes]..sort((a, b) => a.y.compareTo(b.y));
  final maxGap = imageHeight * 0.055;
  final fragCap = imageHeight * 0.18;
  var changed = true;
  while (changed) {
    changed = false;
    outer:
    for (var i = 0; i < list.length; i++) {
      final a = list[i];
      for (var j = i + 1; j < list.length; j++) {
        final b = list[j];
        final gap = b.y - (a.y + a.h);
        if (gap > maxGap) break;
        if (gap < -2) continue;
        // Both pieces must be partial fragments so a full-height digit never absorbs a fragment from another row.
        if (a.h > fragCap || b.h > fragCap) continue;
        final overlapX = math.min(a.x + a.w, b.x + b.w) - math.max(a.x, b.x);
        if (overlapX < 0.45 * math.min(a.w, b.w)) continue;
        final nx = math.min(a.x, b.x);
        final ny = math.min(a.y, b.y);
        final nr = math.max(a.x + a.w, b.x + b.w);
        final nb = math.max(a.y + a.h, b.y + b.h);
        final nw = nr - nx;
        final nh = nb - ny;
        if (nh <= maxH && (nw / nh) <= 0.95) {
          list[i] = DigitBox(nx, ny, nw, nh);
          list.removeAt(j);
          changed = true;
          break outer;
        }
      }
    }
  }
  return list;
}

/// On 7-segment LCDs, only digit "1" is narrower than 0.27 * height (wider boxes go to the CNN).
bool isNarrowOne(DigitBox b) => b.h > 0 && (b.w / b.h) < 0.27;

/// Groups digit boxes into horizontal rows sorted top-to-bottom, digits left-to-right.
List<List<DigitBox>> groupDigitRows(List<DigitBox> boxes) {
  final sorted = [...boxes]..sort((a, b) => a.cy.compareTo(b.cy));
  final rows = <List<DigitBox>>[];
  for (final b in sorted) {
    var placed = false;
    for (final row in rows) {
      final rcy = row.map((x) => x.cy).reduce((a, c) => a + c) / row.length;
      final rh = row.map((x) => x.h).reduce(math.max);
      if ((b.cy - rcy).abs() < 0.5 * math.max(rh, b.h)) {
        row.add(b);
        placed = true;
        break;
      }
    }
    if (!placed) rows.add([b]);
  }
  for (final r in rows) {
    r.sort((a, b) => a.x.compareTo(b.x));
  }
  return rows;
}

/// Filters a digit row: drops small labels/icons, trims far-left indicator bars, and picks the
/// tightest centered 2-3 digit cluster when bezels or background blobs add extra boxes.
List<DigitBox> cleanRowBoxes(List<DigitBox> rawRow, {int? imageWidth}) {
  if (rawRow.isEmpty) return const [];
  final maxH = rawRow.map((b) => b.h).reduce(math.max);
  var row = rawRow.where((b) => b.h >= 0.72 * maxH).toList();
  while (row.length >= 2 && (row[1].x - (row[0].x + row[0].w)) > 0.75 * maxH) {
    row.removeAt(0);
  }
  // Drop a leading icon (e.g. heart symbol before 2-digit pulse) when it sits noticeably farther
  // from the digits than the digits sit from each other. Never drop a narrow leading digit "1".
  if (row.length == 3) {
    final g1 = math.max(0, row[1].x - (row[0].x + row[0].w));
    final g2 = math.max(0, row[2].x - (row[1].x + row[1].w));
    final a0 = row[0].h > 0 ? row[0].w / row[0].h : 1.0;
    if (a0 >= 0.30 && g1 > 0.45 * maxH && g1 > g2 * 1.8) {
      row.removeAt(0);
    }
  }
  if (row.length > 3) {
    var bestStart = 0;
    var bestCost = double.infinity;
    final imgCenter = imageWidth != null ? imageWidth / 2.0 : null;
    for (var i = 0; i <= row.length - 3; i++) {
      final w3 = row.sublist(i, i + 3);
      final g1 = math.max(0, w3[1].x - (w3[0].x + w3[0].w)).toDouble();
      final g2 = math.max(0, w3[2].x - (w3[1].x + w3[1].w)).toDouble();
      final hMin = w3.map((b) => b.h).reduce(math.min);
      final hMax = w3.map((b) => b.h).reduce(math.max);
      final heightSpread = (hMax - hMin) / maxH;
      final gapCost = math.max(g1, g2) / maxH + 0.5 * (g1 + g2) / maxH;
      var centerCost = 0.0;
      if (imgCenter != null && imageWidth! > 0) {
        final cx = (w3.first.x + w3.last.x + w3.last.w) / 2.0;
        centerCost = ((cx - imgCenter).abs() / imageWidth) * 1.5;
      }
      final cost = gapCost + heightSpread + centerCost;
      if (cost < bestCost) {
        bestCost = cost;
        bestStart = i;
      }
    }
    row = row.sublist(bestStart, bestStart + 3);
    while (row.length >= 2 && (row[1].x - (row[0].x + row[0].w)) > 0.85 * maxH) {
      row.removeAt(0);
    }
    while (row.length >= 2 && (row[row.length - 1].x - (row[row.length - 2].x + row[row.length - 2].w)) > 0.85 * maxH) {
      row.removeLast();
    }
  }
  return row;
}

/// Clips any digit in a row whose top/bottom bled into an adjacent label (e.g. "mmHg" between
/// DIA and PULSE) back to the row's shared digit baseline.
List<DigitBox> alignRowBaseline(List<DigitBox> row) {
  if (row.length < 2) return row;
  // Pick the shortest non-narrow sibling (or shortest box) as the clean baseline reference.
  final wide = row.where((b) => !isNarrowOne(b)).toList();
  final refList = wide.isNotEmpty ? wide : row;
  final ref = refList.reduce((a, b) => a.h <= b.h ? a : b);
  final refTop = ref.y;
  final refBot = ref.y + ref.h;
  final pad = math.max(2, (ref.h * 0.08).round());
  return [
    for (final b in row)
      if (b.h > ref.h * 1.12)
        DigitBox(
          b.x,
          math.max(b.y, refTop - pad),
          b.w,
          math.max(ref.h, math.min(b.y + b.h, refBot + pad) - math.max(b.y, refTop - pad)),
        )
      else
        b,
  ];
}
