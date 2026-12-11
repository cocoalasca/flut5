import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:material_ui/material_ui.dart';

/// Deterministic procedural sprites created synchronously via
/// [ui.PictureRecorder] + `toImageSync` so image benchmarks need zero external
/// binary assets and work identically in `testWidgets`, CanvasKit, skwasm, and
/// native apps without async `decodeImageFromPixels` stalls.
class BenchSprites({
  required final Flut5Image opaque64,
  required final Flut5Image alpha128,
  required final Flut5Image sheet128,
  required final Flut5Image grad96,
}) {
  List<Flut5Image> get all => [opaque64, alpha128, sheet128, grad96];

  void dispose() {
    opaque64.dispose();
    alpha128.dispose();
    sheet128.dispose();
    grad96.dispose();
  }

  static Future<BenchSprites> create() async => createSync();

  static BenchSprites createSync() {
    return BenchSprites(
      opaque64: _bake(
        64,
        64,
        _paintOpaque64,
        source: 'bench:opaque64',
        transparentBorder: false,
      ),
      alpha128: _bake(
        128,
        128,
        _paintAlpha128,
        source: 'bench:alpha128',
        transparentBorder: true,
      ),
      sheet128: _bake(
        128,
        128,
        _paintSheet128,
        source: 'bench:sheet128',
        transparentBorder: false,
      ),
      grad96: _bake(
        96,
        96,
        _paintGrad96,
        source: 'bench:grad96',
        transparentBorder: true,
      ),
    );
  }

  static Flut5Image _bake(
    int w,
    int h,
    void Function(Canvas c, double w, double h) paint, {
    required String source,
    required bool transparentBorder,
  }) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
    paint(c, w.toDouble(), h.toDouble());
    final pic = rec.endRecording();
    final img = pic.toImageSync(w, h);
    pic.dispose();
    return Flut5Image.fromUiImage(
      img,
      source: source,
      transparentBorder: transparentBorder,
    );
  }

  static void _paintOpaque64(Canvas c, double w, double h) {
    final bg = Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(w, h),
        const [Color(0xFF1E3A8A), Color(0xFF0EA5E9), Color(0xFFF59E0B)],
        const [0.0, 0.5, 1.0],
      );
    c.drawRect(Rect.fromLTWH(0, 0, w, h), bg);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = const Color(0xFFFFFFFF);
    for (var r = 8.0; r < w * 0.5; r += 8.0) {
      c.drawCircle(Offset(w / 2, h / 2), r, ring);
    }
  }

  static void _paintAlpha128(Canvas c, double w, double h) {
    // 2px transparent border around the perimeter for transparentBorder=true.
    c.clipRect(Rect.fromLTRB(2, 2, w - 2, h - 2), doAntiAlias: false);
    final cx = w / 2, cy = h / 2;
    final maxR = (w / 2) - 4;
    final glow = Paint()
      ..shader = ui.Gradient.radial(
        Offset(cx, cy),
        maxR,
        const [Color(0xF0FFF59D), Color(0xC0FF7043), Color(0x00AB47BC)],
        const [0.0, 0.55, 1.0],
      );
    c.drawCircle(Offset(cx, cy), maxR, glow);
    final petal = Paint()..color = const Color(0xAA4FC3F7);
    for (var i = 0; i < 6; i++) {
      final a = i * (math.pi / 3);
      c.drawCircle(
        Offset(cx + math.cos(a) * maxR * 0.45, cy + math.sin(a) * maxR * 0.45),
        maxR * 0.22,
        petal,
      );
    }
  }

  static void _paintSheet128(Canvas c, double w, double h) {
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xFFFFFFFF);
    final fill = Paint();
    for (var ty = 0; ty < 4; ty++) {
      for (var tx = 0; tx < 4; tx++) {
        final tile = ty * 4 + tx;
        final rect = Rect.fromLTWH(tx * 32.0 + 2, ty * 32.0 + 2, 28, 28);
        fill.color = Color.fromARGB(
          225,
          (40 + tile * 13) & 255,
          (220 - tile * 11) & 255,
          (90 + tile * 15) & 255,
        );
        c.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(6)), fill);
        c.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(6)), border);
      }
    }
  }

  static void _paintGrad96(Canvas c, double w, double h) {
    // 2px transparent outer border.
    final inner = Rect.fromLTRB(2, 2, w - 2, h - 2);
    final grad = Paint()
      ..shader = ui.Gradient.linear(
        inner.topLeft,
        inner.bottomRight,
        const [Color(0xEBEC4899), Color(0xEB8B5CF6), Color(0xEB10B981)],
        const [0.0, 0.5, 1.0],
      );
    c.drawRRect(RRect.fromRectAndRadius(inner, const Radius.circular(14)), grad);
    final dot = Paint()..color = const Color(0x88FFFFFF);
    for (var y = 16.0; y < h - 12; y += 16.0) {
      for (var x = 16.0; x < w - 12; x += 16.0) {
        c.drawCircle(Offset(x, y), 4, dot);
      }
    }
  }
}
