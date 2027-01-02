// Interactive ROI (Region of Interest) selector for OCR (Owner: Phak).
// Lets the user drag and resize a rectangle tightly around the LCD digits
// before running ML Kit + 7-segment TFLite, stripping logos/buttons/background.

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../theme/tokens.dart';

class RoiCropView extends StatefulWidget {
  const RoiCropView({
    super.key,
    required this.imagePath,
    required this.initialRect,
    required this.onChanged,
    this.quarterTurns = 0,
    this.showBpGuides = false,
  });

  final String imagePath;

  /// Normalized 0..1 rectangle on the actual image.
  final Rect initialRect;
  final ValueChanged<Rect> onChanged;
  final int quarterTurns;

  /// When true, draws subtle 3-row (SYS / DIA / PUL) guide lines inside the crop box.
  final bool showBpGuides;

  @override
  State<RoiCropView> createState() => _RoiCropViewState();
}

enum _Handle { none, move, tl, tr, bl, br }

class _RoiCropViewState extends State<RoiCropView> {
  late Rect _roi = widget.initialRect;
  double? _aspect; // natural width / height
  _Handle _active = _Handle.none;
  Offset? _lastPos;

  @override
  void initState() {
    super.initState();
    _loadAspect();
  }

  Future<void> _loadAspect() async {
    try {
      final bytes = await File(widget.imagePath).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final a = img.width / img.height;
      img.dispose();
      codec.dispose();
      if (mounted) setState(() => _aspect = a);
    } catch (_) {}
  }

  _Handle _hitTest(Offset p, Rect box) {
    const r = 28.0;
    if ((p - box.topLeft).distance <= r) return _Handle.tl;
    if ((p - box.topRight).distance <= r) return _Handle.tr;
    if ((p - box.bottomLeft).distance <= r) return _Handle.bl;
    if ((p - box.bottomRight).distance <= r) return _Handle.br;
    if (box.contains(p)) return _Handle.move;
    return _Handle.none;
  }

  void _updateDrag(Offset pos, Size imgSize) {
    if (_active == _Handle.none || _lastPos == null) return;
    final dx = (pos.dx - _lastPos!.dx) / imgSize.width;
    final dy = (pos.dy - _lastPos!.dy) / imgSize.height;
    _lastPos = pos;

    const minSize = 0.12;
    var l = _roi.left;
    var t = _roi.top;
    var r = _roi.right;
    var b = _roi.bottom;

    switch (_active) {
      case _Handle.move:
        final w = r - l;
        final h = b - t;
        l = (l + dx).clamp(0.0, 1.0 - w);
        t = (t + dy).clamp(0.0, 1.0 - h);
        r = l + w;
        b = t + h;
      case _Handle.tl:
        l = (l + dx).clamp(0.0, r - minSize);
        t = (t + dy).clamp(0.0, b - minSize);
      case _Handle.tr:
        r = (r + dx).clamp(l + minSize, 1.0);
        t = (t + dy).clamp(0.0, b - minSize);
      case _Handle.bl:
        l = (l + dx).clamp(0.0, r - minSize);
        b = (b + dy).clamp(t + minSize, 1.0);
      case _Handle.br:
        r = (r + dx).clamp(l + minSize, 1.0);
        b = (b + dy).clamp(t + minSize, 1.0);
      case _Handle.none:
        return;
    }

    final next = Rect.fromLTRB(l, t, r, b);
    setState(() => _roi = next);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final rawAspect = _aspect ?? 0.75;
    final turns = ((widget.quarterTurns % 4) + 4) % 4;
    final aspect = turns.isOdd ? (1.0 / rawAspect) : rawAspect;
    return SizedBox(
      height: 340,
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF0E1318),
          borderRadius: BorderRadius.circular(R.lg),
        ),
        child: Center(
          child: AspectRatio(
            aspectRatio: aspect,
            child: LayoutBuilder(builder: (context, constraints) {
              final sz = constraints.biggest;
              final box = Rect.fromLTRB(
                _roi.left * sz.width,
                _roi.top * sz.height,
                _roi.right * sz.width,
                _roi.bottom * sz.height,
              );
              return GestureDetector(
                onPanStart: (d) {
                  _active = _hitTest(d.localPosition, box);
                  _lastPos = d.localPosition;
                },
                onPanUpdate: (d) => _updateDrag(d.localPosition, sz),
                onPanEnd: (_) {
                  _active = _Handle.none;
                  _lastPos = null;
                },
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RotatedBox(
                      quarterTurns: turns,
                      child: Image.file(File(widget.imagePath), fit: BoxFit.fill),
                    ),
                    CustomPaint(painter: _RoiPainter(box, showBpGuides: widget.showBpGuides)),
                  ],
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

class _RoiPainter extends CustomPainter {
  _RoiPainter(this.box, {required this.showBpGuides});
  final Rect box;
  final bool showBpGuides;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Offset.zero & size;
    final scrim = Path()
      ..addRect(full)
      ..addRect(box)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(scrim, Paint()..color = const Color(0x99000000));

    // Subtle 3-row horizontal guides for BP monitors (SYS / DIA / PUL).
    if (showBpGuides && box.height > 40) {
      final guidePaint = Paint()
        ..color = const Color(0x664ADE80)
        ..strokeWidth = 1.2;
      for (final frac in const [1 / 3, 2 / 3]) {
        final y = box.top + box.height * frac;
        canvas.drawLine(Offset(box.left + 8, y), Offset(box.right - 8, y), guidePaint);
      }
    }

    final border = Paint()
      ..color = const Color(0xAA4ADE80)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    canvas.drawRect(box, border);

    // Bold scanner-style L-brackets at all 4 corners for clear framing.
    final bracket = Paint()
      ..color = const Color(0xFF4ADE80)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round;
    final len = math.min(22.0, math.min(box.width, box.height) / 3);
    // Top-left
    canvas.drawLine(box.topLeft, box.topLeft + Offset(len, 0), bracket);
    canvas.drawLine(box.topLeft, box.topLeft + Offset(0, len), bracket);
    // Top-right
    canvas.drawLine(box.topRight, box.topRight + Offset(-len, 0), bracket);
    canvas.drawLine(box.topRight, box.topRight + Offset(0, len), bracket);
    // Bottom-left
    canvas.drawLine(box.bottomLeft, box.bottomLeft + Offset(len, 0), bracket);
    canvas.drawLine(box.bottomLeft, box.bottomLeft + Offset(0, -len), bracket);
    // Bottom-right
    canvas.drawLine(box.bottomRight, box.bottomRight + Offset(-len, 0), bracket);
    canvas.drawLine(box.bottomRight, box.bottomRight + Offset(0, -len), bracket);

    // Corner handles for easy finger dragging.
    final handlePaint = Paint()..color = const Color(0xFF4ADE80);
    final radius = math.min(7.0, math.min(box.width, box.height) / 5);
    for (final pt in [box.topLeft, box.topRight, box.bottomLeft, box.bottomRight]) {
      canvas.drawCircle(pt, radius, handlePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _RoiPainter old) => old.box != box || old.showBpGuides != showBpGuides;
}
