import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'flut5_gpu_sdf_atlas.dart';
import 'items/flut5_gpu_batch_render_item.dart';

/// Accumulates varied-color 2D primitives into non-overlapping, analytical-AA
/// triangle meshes backed by [Flut5GpuSdfAtlas], flushing into
/// [Flut5GpuBatchRenderItem]s on blend-mode changes, vertex-chunk limits, or
/// interleaved non-GPU render items.
///
/// Every primitive generates strictly non-overlapping triangles so translucent
/// fills and strokes never double-blend internal seams, and every straight or
/// curved edge uses a 1-physical-pixel AA feather (`1 / (foldScale * dpr)`) so
/// Retina / high-DPR canvases render at full native resolution.
class Flut5GpuBatchBuilder() {
  static const int maxVerticesPerChunk = 60000;
  static const double _miterLimit = 4.0;
  static const double _fillMiterCap = 2.5;
  static const double _sdfMaxPhysicalRadius = 152.0;

  Float32List _positions = Float32List(1024);
  Float32List _texCoords = Float32List(1024);
  Int32List _colors = Int32List(512);
  Uint16List _indices = Uint16List(2048);

  int _vertexCount = 0;
  int _indexCount = 0;
  BlendMode? _blendMode;

  double _minX = double.infinity;
  double _minY = double.infinity;
  double _maxX = double.negativeInfinity;
  double _maxY = double.negativeInfinity;

  // Scratch ring buffers for polygons / rounded rects (reused across calls).
  Float64List _polyX = Float64List(64);
  Float64List _polyY = Float64List(64);
  Float64List _normX = Float64List(64);
  Float64List _normY = Float64List(64);
  Float64List _outX = Float64List(64);
  Float64List _outY = Float64List(64);
  Float64List _inX = Float64List(64);
  Float64List _inY = Float64List(64);

  /// Whether any vertices are currently buffered.
  bool get isNotEmpty => _vertexCount > 0;

  /// Active blend mode of the currently buffered chunk, or `null` when empty.
  BlendMode? get activeBlendMode => _blendMode;

  /// Drops buffered vertices without building a [ui.Vertices] object.
  void reset() {
    _vertexCount = 0;
    _indexCount = 0;
    _blendMode = null;
    _minX = double.infinity;
    _minY = double.infinity;
    _maxX = double.negativeInfinity;
    _maxY = double.negativeInfinity;
  }

  /// Flushes the currently buffered vertices into a [Flut5GpuBatchRenderItem],
  /// or returns `null` when empty.
  Flut5GpuBatchRenderItem? flush() {
    if (_vertexCount == 0 || _indexCount == 0) {
      reset();
      return null;
    }
    final vLen = _vertexCount;
    final iLen = _indexCount;
    final pos = Float32List(vLen * 2)..setRange(0, vLen * 2, _positions);
    final uv = Float32List(vLen * 2)..setRange(0, vLen * 2, _texCoords);
    final col = Int32List(vLen)..setRange(0, vLen, _colors);
    final idx = Uint16List(iLen)..setRange(0, iLen, _indices);
    final mode = _blendMode ?? BlendMode.srcOver;
    final bounds = _minX <= _maxX && _minY <= _maxY
        ? Rect.fromLTRB(_minX, _minY, _maxX, _maxY)
        : null;
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      pos,
      textureCoordinates: uv,
      colors: col,
      indices: idx,
    );
    reset();
    return Flut5GpuBatchRenderItem(vertices, mode, bounds: bounds);
  }

  void _prepare(
    BlendMode blendMode,
    int neededVertices,
    void Function(Flut5GpuBatchRenderItem) onFlush,
  ) {
    if (_vertexCount > 0 &&
        (_blendMode != blendMode ||
            _vertexCount + neededVertices > maxVerticesPerChunk)) {
      final item = flush();
      if (item != null) onFlush(item);
    }
    _blendMode = blendMode;
  }

  void _ensureVertexCapacity(int requiredVertices) {
    if (_colors.length >= requiredVertices) return;
    var cap = _colors.length * 2;
    while (cap < requiredVertices) {
      cap *= 2;
    }
    final nextPos = Float32List(cap * 2)
      ..setRange(0, _vertexCount * 2, _positions);
    final nextUv = Float32List(cap * 2)
      ..setRange(0, _vertexCount * 2, _texCoords);
    final nextCol = Int32List(cap)..setRange(0, _vertexCount, _colors);
    _positions = nextPos;
    _texCoords = nextUv;
    _colors = nextCol;
  }

  void _ensureIndexCapacity(int requiredIndices) {
    if (_indices.length >= requiredIndices) return;
    var cap = _indices.length * 2;
    while (cap < requiredIndices) {
      cap *= 2;
    }
    final next = Uint16List(cap)..setRange(0, _indexCount, _indices);
    _indices = next;
  }

  void _ensurePolyScratch(int n) {
    if (_polyX.length >= n) return;
    var cap = _polyX.length * 2;
    while (cap < n) {
      cap *= 2;
    }
    _polyX = Float64List(cap);
    _polyY = Float64List(cap);
    _normX = Float64List(cap);
    _normY = Float64List(cap);
    _outX = Float64List(cap);
    _outY = Float64List(cap);
    _inX = Float64List(cap);
    _inY = Float64List(cap);
  }

  @pragma('vm:prefer-inline')
  int _addWorldVertex(double wx, double wy, double u, double v, int argb) {
    final idx = _vertexCount;
    _ensureVertexCapacity(idx + 1);
    final p = idx * 2;
    _positions[p] = wx;
    _positions[p + 1] = wy;
    _texCoords[p] = u;
    _texCoords[p + 1] = v;
    _colors[idx] = argb;
    if (wx < _minX) _minX = wx;
    if (wx > _maxX) _maxX = wx;
    if (wy < _minY) _minY = wy;
    if (wy > _maxY) _maxY = wy;
    _vertexCount = idx + 1;
    return idx;
  }

  @pragma('vm:prefer-inline')
  int _addLocalVertex(
    double lx,
    double ly,
    double a,
    double b,
    double dx,
    double dy,
    double u,
    double v,
    int argb,
  ) => _addWorldVertex(a * lx - b * ly + dx, b * lx + a * ly + dy, u, v, argb);

  @pragma('vm:prefer-inline')
  void _addTri(int i0, int i1, int i2) {
    final base = _indexCount;
    _ensureIndexCapacity(base + 3);
    _indices[base] = i0;
    _indices[base + 1] = i1;
    _indices[base + 2] = i2;
    _indexCount = base + 3;
  }

  @pragma('vm:prefer-inline')
  void _addQuad(int i0, int i1, int i2, int i3) {
    final base = _indexCount;
    _ensureIndexCapacity(base + 6);
    _indices[base] = i0;
    _indices[base + 1] = i1;
    _indices[base + 2] = i2;
    _indices[base + 3] = i0;
    _indices[base + 4] = i2;
    _indices[base + 5] = i3;
    _indexCount = base + 6;
  }

  @pragma('vm:prefer-inline')
  static int _zeroAlpha(int argb) => argb & 0x00FFFFFF;

  @pragma('vm:prefer-inline')
  static int _scaleAlpha(int argb, double factor) {
    if (factor >= 1.0) return argb;
    if (factor <= 0.0) return argb & 0x00FFFFFF;
    final a = ((argb >>> 24) * factor).round().clamp(0, 255);
    return (a << 24) | (argb & 0x00FFFFFF);
  }

  @pragma('vm:prefer-inline')
  static double _pxLocal(double foldScale, double dpr) {
    final s = foldScale * (dpr > 0 ? dpr : 1.0);
    return s > 1e-6 ? 1.0 / s : 1.0;
  }

  // ── Circle & Point ────────────────────────────────────────────────────

  void _emitFilledDisc({
    required double cx,
    required double cy,
    required double radius,
    required int argb,
    required BlendMode blendMode,
    required double a,
    required double b,
    required double dx,
    required double dy,
    required double foldScale,
    required double dpr,
    required void Function(Flut5GpuBatchRenderItem) onFlush,
  }) {
    if (radius <= 0) return;
    final physScale = foldScale * (dpr > 0 ? dpr : 1.0);
    final rPhys = radius * physScale;

    if (rPhys <= _sdfMaxPhysicalRadius) {
      _prepare(blendMode, 4, onFlush);
      final tier = Flut5GpuSdfAtlas.tierForRadius(rPhys);
      final double drawRadius;
      final int drawArgb;
      if (rPhys < 0.75) {
        // Hairline sub-pixel disc: keep quad at least 0.75 physical px and
        // scale coverage linearly by area ratio so tiny dots match Skia AA.
        drawRadius = 0.75 / physScale;
        final ratio = (rPhys / 0.75);
        drawArgb = _scaleAlpha(argb, ratio * ratio);
      } else {
        drawRadius = radius;
        drawArgb = argb;
      }
      final quadHalf = drawRadius * (tier.halfExtent / tier.radius);
      final uMin = tier.cx - tier.halfExtent;
      final uMax = tier.cx + tier.halfExtent;
      final vMin = tier.cy - tier.halfExtent;
      final vMax = tier.cy + tier.halfExtent;

      final v0 = _addLocalVertex(
        cx - quadHalf,
        cy - quadHalf,
        a,
        b,
        dx,
        dy,
        uMin,
        vMin,
        drawArgb,
      );
      final v1 = _addLocalVertex(
        cx + quadHalf,
        cy - quadHalf,
        a,
        b,
        dx,
        dy,
        uMax,
        vMin,
        drawArgb,
      );
      final v2 = _addLocalVertex(
        cx + quadHalf,
        cy + quadHalf,
        a,
        b,
        dx,
        dy,
        uMax,
        vMax,
        drawArgb,
      );
      final v3 = _addLocalVertex(
        cx - quadHalf,
        cy + quadHalf,
        a,
        b,
        dx,
        dy,
        uMin,
        vMax,
        drawArgb,
      );
      _addQuad(v0, v1, v2, v3);
      return;
    }

    // Large circle (r_phys > 152): AA-feathered regular polygon fan for exact
    // 1-physical-pixel sharpness at arbitrarily large sizes.
    final segs = (2.0 * math.pi * math.sqrt(rPhys / 0.25)).ceil().clamp(
      64,
      192,
    );
    _prepare(blendMode, segs * 2 + 1, onFlush);
    final h = 0.5 / physScale;
    final rIn = math.max(0.0, radius - h);
    final rOut = radius + h;
    final clearArgb = _zeroAlpha(argb);
    const wu = Flut5GpuSdfAtlas.whiteU;
    const wv = Flut5GpuSdfAtlas.whiteV;

    final centerIdx = _addLocalVertex(cx, cy, a, b, dx, dy, wu, wv, argb);
    final baseIn = _vertexCount;
    final step = (2.0 * math.pi) / segs;
    for (var i = 0; i < segs; i++) {
      final angle = i * step;
      final ca = math.cos(angle);
      final sa = math.sin(angle);
      _addLocalVertex(
        cx + rIn * ca,
        cy + rIn * sa,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        argb,
      );
      _addLocalVertex(
        cx + rOut * ca,
        cy + rOut * sa,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        clearArgb,
      );
    }
    for (var i = 0; i < segs; i++) {
      final next = (i + 1) % segs;
      final in0 = baseIn + i * 2;
      final out0 = in0 + 1;
      final in1 = baseIn + next * 2;
      final out1 = in1 + 1;
      _addTri(centerIdx, in0, in1);
      _addQuad(in0, out0, out1, in1);
    }
  }

  void _emitStrokedCircle({
    required double cx,
    required double cy,
    required double radius,
    required double strokeWeight,
    required int argb,
    required BlendMode blendMode,
    required double a,
    required double b,
    required double dx,
    required double dy,
    required double foldScale,
    required double dpr,
    required void Function(Flut5GpuBatchRenderItem) onFlush,
  }) {
    if (strokeWeight <= 0) return;
    final halfSw = strokeWeight * 0.5;
    final rOut = radius + halfSw;
    final rIn = radius - halfSw;
    if (rIn <= 0) {
      _emitFilledDisc(
        cx: cx,
        cy: cy,
        radius: rOut,
        argb: argb,
        blendMode: blendMode,
        a: a,
        b: b,
        dx: dx,
        dy: dy,
        foldScale: foldScale,
        dpr: dpr,
        onFlush: onFlush,
      );
      return;
    }

    final physScale = foldScale * (dpr > 0 ? dpr : 1.0);
    final h = 0.5 / physScale;
    final swPhys = strokeWeight * physScale;
    final rOutPhys = rOut * physScale;
    final segs = (2.0 * math.pi * math.sqrt(rOutPhys / 0.30)).ceil().clamp(
      28,
      160,
    );
    final clearArgb = _zeroAlpha(argb);
    const wu = Flut5GpuSdfAtlas.whiteU;
    const wv = Flut5GpuSdfAtlas.whiteV;
    final step = (2.0 * math.pi) / segs;

    if (swPhys < 1.0) {
      // Hairline ring: 3 rings (inner-clear, centerline scaled alpha, outer-clear).
      final midArgb = _scaleAlpha(argb, swPhys);
      final rInnerClear = math.max(0.0, radius - h);
      final rOuterClear = radius + h;
      _prepare(blendMode, segs * 3, onFlush);
      final base = _vertexCount;
      for (var i = 0; i < segs; i++) {
        final angle = i * step;
        final ca = math.cos(angle);
        final sa = math.sin(angle);
        _addLocalVertex(
          cx + rInnerClear * ca,
          cy + rInnerClear * sa,
          a,
          b,
          dx,
          dy,
          wu,
          wv,
          clearArgb,
        );
        _addLocalVertex(
          cx + radius * ca,
          cy + radius * sa,
          a,
          b,
          dx,
          dy,
          wu,
          wv,
          midArgb,
        );
        _addLocalVertex(
          cx + rOuterClear * ca,
          cy + rOuterClear * sa,
          a,
          b,
          dx,
          dy,
          wu,
          wv,
          clearArgb,
        );
      }
      for (var i = 0; i < segs; i++) {
        final next = (i + 1) % segs;
        final c0 = base + i * 3;
        final c1 = base + next * 3;
        _addQuad(c0, c0 + 1, c1 + 1, c1);
        _addQuad(c0 + 1, c0 + 2, c1 + 2, c1 + 1);
      }
      return;
    }

    // Standard ring: 4 rings (rIn - h clear, rIn + h solid, rOut - h solid, rOut + h clear).
    final r0 = math.max(0.0, rIn - h);
    final r1 = rIn + h;
    final r2 = rOut - h;
    final r3 = rOut + h;
    _prepare(blendMode, segs * 4, onFlush);
    final base = _vertexCount;
    for (var i = 0; i < segs; i++) {
      final angle = i * step;
      final ca = math.cos(angle);
      final sa = math.sin(angle);
      _addLocalVertex(
        cx + r0 * ca,
        cy + r0 * sa,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        clearArgb,
      );
      _addLocalVertex(cx + r1 * ca, cy + r1 * sa, a, b, dx, dy, wu, wv, argb);
      _addLocalVertex(cx + r2 * ca, cy + r2 * sa, a, b, dx, dy, wu, wv, argb);
      _addLocalVertex(
        cx + r3 * ca,
        cy + r3 * sa,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        clearArgb,
      );
    }
    for (var i = 0; i < segs; i++) {
      final next = (i + 1) % segs;
      final c0 = base + i * 4;
      final c1 = base + next * 4;
      _addQuad(c0, c0 + 1, c1 + 1, c1);
      _addQuad(c0 + 1, c0 + 2, c1 + 2, c1 + 1);
      _addQuad(c0 + 2, c0 + 3, c1 + 3, c1 + 2);
    }
  }

  /// Appends a circle centered at ([cx], [cy]) with [radius].
  bool addCircle({
    required double cx,
    required double cy,
    required double radius,
    required int? fillArgb,
    required int? strokeArgb,
    required double strokeWeight,
    required BlendMode blendMode,
    required double a,
    required double b,
    required double dx,
    required double dy,
    required double foldScale,
    required double dpr,
    required void Function(Flut5GpuBatchRenderItem) onFlush,
  }) {
    final r = radius.abs();
    if (fillArgb != null && r > 0) {
      _emitFilledDisc(
        cx: cx,
        cy: cy,
        radius: r,
        argb: fillArgb,
        blendMode: blendMode,
        a: a,
        b: b,
        dx: dx,
        dy: dy,
        foldScale: foldScale,
        dpr: dpr,
        onFlush: onFlush,
      );
    }
    if (strokeArgb != null && strokeWeight > 0 && r > 0) {
      _emitStrokedCircle(
        cx: cx,
        cy: cy,
        radius: r,
        strokeWeight: strokeWeight,
        argb: strokeArgb,
        blendMode: blendMode,
        a: a,
        b: b,
        dx: dx,
        dy: dy,
        foldScale: foldScale,
        dpr: dpr,
        onFlush: onFlush,
      );
    }
    return true;
  }

  /// Appends a single point at ([x], [y]) sized by [strokeWeight] and [cap].
  bool addPoint({
    required double x,
    required double y,
    required int argb,
    required double strokeWeight,
    required StrokeCap cap,
    required BlendMode blendMode,
    required double a,
    required double b,
    required double dx,
    required double dy,
    required double foldScale,
    required double dpr,
    required void Function(Flut5GpuBatchRenderItem) onFlush,
  }) {
    final sw = strokeWeight > 0 ? strokeWeight : _pxLocal(foldScale, dpr);
    if (cap == StrokeCap.round) {
      _emitFilledDisc(
        cx: x,
        cy: y,
        radius: sw * 0.5,
        argb: argb,
        blendMode: blendMode,
        a: a,
        b: b,
        dx: dx,
        dy: dy,
        foldScale: foldScale,
        dpr: dpr,
        onFlush: onFlush,
      );
    } else {
      final half = sw * 0.5;
      _emitFilledRect(
        x: x - half,
        y: y - half,
        w: sw,
        h: sw,
        argb: argb,
        blendMode: blendMode,
        a: a,
        b: b,
        dx: dx,
        dy: dy,
        foldScale: foldScale,
        dpr: dpr,
        onFlush: onFlush,
      );
    }
    return true;
  }

  // ── Ellipse ───────────────────────────────────────────────────────────

  /// Appends an ellipse centered at ([cx], [cy]) with radii ([rx], [ry]).
  bool addEllipse({
    required double cx,
    required double cy,
    required double rx,
    required double ry,
    required int? fillArgb,
    required int? strokeArgb,
    required double strokeWeight,
    required BlendMode blendMode,
    required double a,
    required double b,
    required double dx,
    required double dy,
    required double foldScale,
    required double dpr,
    required void Function(Flut5GpuBatchRenderItem) onFlush,
  }) {
    final arx = rx.abs();
    final ary = ry.abs();
    if (arx <= 0 || ary <= 0) return true;
    if ((arx - ary).abs() <= 1e-6) {
      return addCircle(
        cx: cx,
        cy: cy,
        radius: arx,
        fillArgb: fillArgb,
        strokeArgb: strokeArgb,
        strokeWeight: strokeWeight,
        blendMode: blendMode,
        a: a,
        b: b,
        dx: dx,
        dy: dy,
        foldScale: foldScale,
        dpr: dpr,
        onFlush: onFlush,
      );
    }

    final physScale = foldScale * (dpr > 0 ? dpr : 1.0);
    final maxR = arx > ary ? arx : ary;
    final minR = arx < ary ? arx : ary;
    final maxRPhys = maxR * physScale;
    final aspect = maxR / minR;

    if (fillArgb != null) {
      if (maxRPhys <= _sdfMaxPhysicalRadius && aspect <= 1.35) {
        // Near-circular ellipse: 4-vert SDF quad has near-uniform 1px AA.
        _prepare(blendMode, 4, onFlush);
        final avgPhys = math.sqrt(arx * ary) * physScale;
        final tier = Flut5GpuSdfAtlas.tierForRadius(avgPhys);
        final scaleRatio = tier.halfExtent / tier.radius;
        final qx = arx * scaleRatio;
        final qy = ary * scaleRatio;
        final uMin = tier.cx - tier.halfExtent;
        final uMax = tier.cx + tier.halfExtent;
        final vMin = tier.cy - tier.halfExtent;
        final vMax = tier.cy + tier.halfExtent;
        final v0 = _addLocalVertex(
          cx - qx,
          cy - qy,
          a,
          b,
          dx,
          dy,
          uMin,
          vMin,
          fillArgb,
        );
        final v1 = _addLocalVertex(
          cx + qx,
          cy - qy,
          a,
          b,
          dx,
          dy,
          uMax,
          vMin,
          fillArgb,
        );
        final v2 = _addLocalVertex(
          cx + qx,
          cy + qy,
          a,
          b,
          dx,
          dy,
          uMax,
          vMax,
          fillArgb,
        );
        final v3 = _addLocalVertex(
          cx - qx,
          cy + qy,
          a,
          b,
          dx,
          dy,
          uMin,
          vMax,
          fillArgb,
        );
        _addQuad(v0, v1, v2, v3);
      } else {
        // Eccentric or large ellipse: exact outward-normal AA-feathered fan.
        final h = 0.5 / physScale;
        final segs = (2.0 * math.pi * math.sqrt(maxRPhys / 0.25)).ceil().clamp(
          36,
          192,
        );
        _prepare(blendMode, segs * 2 + 1, onFlush);
        final clearArgb = _zeroAlpha(fillArgb);
        final minPhys = minR * physScale;
        final innerArgb = minPhys < 0.5
            ? _scaleAlpha(fillArgb, minPhys * 2.0)
            : fillArgb;
        const wu = Flut5GpuSdfAtlas.whiteU;
        const wv = Flut5GpuSdfAtlas.whiteV;
        final centerIdx = _addLocalVertex(
          cx,
          cy,
          a,
          b,
          dx,
          dy,
          wu,
          wv,
          innerArgb,
        );
        final baseIn = _vertexCount;
        final step = (2.0 * math.pi) / segs;
        for (var i = 0; i < segs; i++) {
          final angle = i * step;
          final ca = math.cos(angle);
          final sa = math.sin(angle);
          final px = arx * ca;
          final py = ary * sa;
          // Exact outward unit normal for (x/rx)^2 + (y/ry)^2 = 1.
          var nx = ca / arx;
          var ny = sa / ary;
          final nl = math.sqrt(nx * nx + ny * ny);
          nx /= nl;
          ny /= nl;
          final inset = math.min(h, minR * 0.9);
          _addLocalVertex(
            cx + px - nx * inset,
            cy + py - ny * inset,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            innerArgb,
          );
          _addLocalVertex(
            cx + px + nx * h,
            cy + py + ny * h,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            clearArgb,
          );
        }
        for (var i = 0; i < segs; i++) {
          final next = (i + 1) % segs;
          final in0 = baseIn + i * 2;
          final out0 = in0 + 1;
          final in1 = baseIn + next * 2;
          final out1 = in1 + 1;
          _addTri(centerIdx, in0, in1);
          _addQuad(in0, out0, out1, in1);
        }
      }
    }

    if (strokeArgb != null && strokeWeight > 0) {
      final halfSw = strokeWeight * 0.5;
      if (minR <= halfSw) {
        // Inner hole collapses on an eccentric ellipse — fall back if we
        // didn't already draw a fill, or draw an exact outer filled ellipse
        // when radii are close; for extreme eccentric self-intersecting inner
        // offset, fall back when no fill was emitted yet.
        if (fillArgb == null) return false;
      }
      final h = 0.5 / physScale;
      final swPhys = strokeWeight * physScale;
      final segs = (2.0 * math.pi * math.sqrt((maxR + halfSw) * physScale / 0.25))
          .ceil()
          .clamp(36, 192);
      final clearArgb = _zeroAlpha(strokeArgb);
      const wu = Flut5GpuSdfAtlas.whiteU;
      const wv = Flut5GpuSdfAtlas.whiteV;
      final step = (2.0 * math.pi) / segs;

      if (swPhys < 1.0) {
        final midArgb = _scaleAlpha(strokeArgb, swPhys);
        _prepare(blendMode, segs * 3, onFlush);
        final base = _vertexCount;
        for (var i = 0; i < segs; i++) {
          final angle = i * step;
          final ca = math.cos(angle);
          final sa = math.sin(angle);
          final px = arx * ca;
          final py = ary * sa;
          var nx = ca / arx;
          var ny = sa / ary;
          final nl = math.sqrt(nx * nx + ny * ny);
          nx /= nl;
          ny /= nl;
          _addLocalVertex(
            cx + px - nx * h,
            cy + py - ny * h,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            clearArgb,
          );
          _addLocalVertex(
            cx + px,
            cy + py,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            midArgb,
          );
          _addLocalVertex(
            cx + px + nx * h,
            cy + py + ny * h,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            clearArgb,
          );
        }
        for (var i = 0; i < segs; i++) {
          final next = (i + 1) % segs;
          final c0 = base + i * 3;
          final c1 = base + next * 3;
          _addQuad(c0, c0 + 1, c1 + 1, c1);
          _addQuad(c0 + 1, c0 + 2, c1 + 2, c1 + 1);
        }
      } else {
        // Clamp inner offset on high-curvature tips to avoid self-intersection.
        final maxIn = minR * 0.95;
        _prepare(blendMode, segs * 4, onFlush);
        final base = _vertexCount;
        for (var i = 0; i < segs; i++) {
          final angle = i * step;
          final ca = math.cos(angle);
          final sa = math.sin(angle);
          final px = arx * ca;
          final py = ary * sa;
          var nx = ca / arx;
          var ny = sa / ary;
          final nl = math.sqrt(nx * nx + ny * ny);
          nx /= nl;
          ny /= nl;
          final d0 = -math.min(halfSw + h, maxIn);
          final d1 = -math.min(math.max(0.0, halfSw - h), maxIn);
          final d2 = halfSw - h;
          final d3 = halfSw + h;
          _addLocalVertex(
            cx + px + nx * d0,
            cy + py + ny * d0,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            clearArgb,
          );
          _addLocalVertex(
            cx + px + nx * d1,
            cy + py + ny * d1,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            strokeArgb,
          );
          _addLocalVertex(
            cx + px + nx * d2,
            cy + py + ny * d2,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            strokeArgb,
          );
          _addLocalVertex(
            cx + px + nx * d3,
            cy + py + ny * d3,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            clearArgb,
          );
        }
        for (var i = 0; i < segs; i++) {
          final next = (i + 1) % segs;
          final c0 = base + i * 4;
          final c1 = base + next * 4;
          _addQuad(c0, c0 + 1, c1 + 1, c1);
          _addQuad(c0 + 1, c0 + 2, c1 + 2, c1 + 1);
          _addQuad(c0 + 2, c0 + 3, c1 + 3, c1 + 2);
        }
      }
    }
    return true;
  }

  // ── Rect & Rounded Rect ───────────────────────────────────────────────

  void _emitFilledRect({
    required double x,
    required double y,
    required double w,
    required double h,
    required int argb,
    required BlendMode blendMode,
    required double a,
    required double b,
    required double dx,
    required double dy,
    required double foldScale,
    required double dpr,
    required void Function(Flut5GpuBatchRenderItem) onFlush,
  }) {
    if (w == 0 || h == 0) return;
    final left = w >= 0 ? x : x + w;
    final right = w >= 0 ? x + w : x;
    final top = h >= 0 ? y : y + h;
    final bottom = h >= 0 ? y + h : y;
    final rw = right - left;
    final rh = bottom - top;

    final physScale = foldScale * (dpr > 0 ? dpr : 1.0);
    final feather = 0.5 / physScale;
    final wPhys = rw * physScale;
    final hPhys = rh * physScale;
    final alphaFactor = math.min(1.0, wPhys) * math.min(1.0, hPhys);
    final innerArgb = _scaleAlpha(argb, alphaFactor);
    final clearArgb = _zeroAlpha(argb);
    final inX = math.min(feather, rw * 0.5);
    final inY = math.min(feather, rh * 0.5);

    _prepare(blendMode, 8, onFlush);
    const wu = Flut5GpuSdfAtlas.whiteU;
    const wv = Flut5GpuSdfAtlas.whiteV;

    final i0 = _addLocalVertex(
      left + inX,
      top + inY,
      a,
      b,
      dx,
      dy,
      wu,
      wv,
      innerArgb,
    );
    final i1 = _addLocalVertex(
      right - inX,
      top + inY,
      a,
      b,
      dx,
      dy,
      wu,
      wv,
      innerArgb,
    );
    final i2 = _addLocalVertex(
      right - inX,
      bottom - inY,
      a,
      b,
      dx,
      dy,
      wu,
      wv,
      innerArgb,
    );
    final i3 = _addLocalVertex(
      left + inX,
      bottom - inY,
      a,
      b,
      dx,
      dy,
      wu,
      wv,
      innerArgb,
    );

    final o0 = _addLocalVertex(
      left - feather,
      top - feather,
      a,
      b,
      dx,
      dy,
      wu,
      wv,
      clearArgb,
    );
    final o1 = _addLocalVertex(
      right + feather,
      top - feather,
      a,
      b,
      dx,
      dy,
      wu,
      wv,
      clearArgb,
    );
    final o2 = _addLocalVertex(
      right + feather,
      bottom + feather,
      a,
      b,
      dx,
      dy,
      wu,
      wv,
      clearArgb,
    );
    final o3 = _addLocalVertex(
      left - feather,
      bottom + feather,
      a,
      b,
      dx,
      dy,
      wu,
      wv,
      clearArgb,
    );

    _addQuad(i0, i1, i2, i3);
    _addQuad(o0, o1, i1, i0);
    _addQuad(o1, o2, i2, i1);
    _addQuad(o2, o3, i3, i2);
    _addQuad(o3, o0, i0, i3);
  }

  void _emitStrokedRectMiter({
    required double left,
    required double top,
    required double right,
    required double bottom,
    required double strokeWeight,
    required int argb,
    required BlendMode blendMode,
    required double a,
    required double b,
    required double dx,
    required double dy,
    required double foldScale,
    required double dpr,
    required void Function(Flut5GpuBatchRenderItem) onFlush,
  }) {
    final rw = right - left;
    final rh = bottom - top;
    final halfSw = strokeWeight * 0.5;
    if (rw <= strokeWeight || rh <= strokeWeight) {
      _emitFilledRect(
        x: left - halfSw,
        y: top - halfSw,
        w: rw + strokeWeight,
        h: rh + strokeWeight,
        argb: argb,
        blendMode: blendMode,
        a: a,
        b: b,
        dx: dx,
        dy: dy,
        foldScale: foldScale,
        dpr: dpr,
        onFlush: onFlush,
      );
      return;
    }

    final physScale = foldScale * (dpr > 0 ? dpr : 1.0);
    final feather = 0.5 / physScale;
    final swPhys = strokeWeight * physScale;
    final clearArgb = _zeroAlpha(argb);
    const wu = Flut5GpuSdfAtlas.whiteU;
    const wv = Flut5GpuSdfAtlas.whiteV;

    if (swPhys < 1.0) {
      // Hairline mitered rect: 3 rings (inner-clear, centerline, outer-clear).
      final midArgb = _scaleAlpha(argb, swPhys);
      final inOff = math.min(feather, math.min(rw, rh) * 0.5);
      _prepare(blendMode, 12, onFlush);
      final r0 = _emitRectRing(
        left + inOff,
        top + inOff,
        right - inOff,
        bottom - inOff,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        clearArgb,
      );
      final r1 = _emitRectRing(
        left,
        top,
        right,
        bottom,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        midArgb,
      );
      final r2 = _emitRectRing(
        left - feather,
        top - feather,
        right + feather,
        bottom + feather,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        clearArgb,
      );
      _connectRectRings(r0, r1);
      _connectRectRings(r1, r2);
      return;
    }

    // Standard mitered rect: 4 concentric rings (zero self-overlap).
    final innerEdge = halfSw;
    final outerEdge = halfSw;
    final r0 = math.min(innerEdge + feather, math.min(rw, rh) * 0.5);
    final r1 = innerEdge - feather;
    final r2 = outerEdge - feather;
    final r3 = outerEdge + feather;

    _prepare(blendMode, 16, onFlush);
    final ring0 = _emitRectRing(
      left + r0,
      top + r0,
      right - r0,
      bottom - r0,
      a,
      b,
      dx,
      dy,
      wu,
      wv,
      clearArgb,
    );
    final ring1 = _emitRectRing(
      left + r1,
      top + r1,
      right - r1,
      bottom - r1,
      a,
      b,
      dx,
      dy,
      wu,
      wv,
      argb,
    );
    final ring2 = _emitRectRing(
      left - r2,
      top - r2,
      right + r2,
      bottom + r2,
      a,
      b,
      dx,
      dy,
      wu,
      wv,
      argb,
    );
    final ring3 = _emitRectRing(
      left - r3,
      top - r3,
      right + r3,
      bottom + r3,
      a,
      b,
      dx,
      dy,
      wu,
      wv,
      clearArgb,
    );
    _connectRectRings(ring0, ring1);
    _connectRectRings(ring1, ring2);
    _connectRectRings(ring2, ring3);
  }

  int _emitRectRing(
    double l,
    double t,
    double r,
    double bt,
    double a,
    double b,
    double dx,
    double dy,
    double wu,
    double wv,
    int argb,
  ) {
    final base = _addLocalVertex(l, t, a, b, dx, dy, wu, wv, argb);
    _addLocalVertex(r, t, a, b, dx, dy, wu, wv, argb);
    _addLocalVertex(r, bt, a, b, dx, dy, wu, wv, argb);
    _addLocalVertex(l, bt, a, b, dx, dy, wu, wv, argb);
    return base;
  }

  void _connectRectRings(int innerBase, int outerBase) {
    for (var i = 0; i < 4; i++) {
      final next = (i + 1) & 3;
      _addQuad(innerBase + i, outerBase + i, outerBase + next, innerBase + next);
    }
  }

  /// Appends a plain rectangle. Returns `false` when stroked with a non-miter
  /// join so callers fall back to standard canvas stroke joins.
  bool addRect({
    required double x,
    required double y,
    required double w,
    required double h,
    required int? fillArgb,
    required int? strokeArgb,
    required double strokeWeight,
    required StrokeJoin strokeJoin,
    required BlendMode blendMode,
    required double a,
    required double b,
    required double dx,
    required double dy,
    required double foldScale,
    required double dpr,
    required void Function(Flut5GpuBatchRenderItem) onFlush,
  }) {
    if (strokeArgb != null && strokeWeight > 0 && strokeJoin != StrokeJoin.miter) {
      return false;
    }
    if (w == 0 || h == 0) return true;
    final left = w >= 0 ? x : x + w;
    final right = w >= 0 ? x + w : x;
    final top = h >= 0 ? y : y + h;
    final bottom = h >= 0 ? y + h : y;
    if (fillArgb != null) {
      _emitFilledRect(
        x: left,
        y: top,
        w: right - left,
        h: bottom - top,
        argb: fillArgb,
        blendMode: blendMode,
        a: a,
        b: b,
        dx: dx,
        dy: dy,
        foldScale: foldScale,
        dpr: dpr,
        onFlush: onFlush,
      );
    }
    if (strokeArgb != null && strokeWeight > 0) {
      _emitStrokedRectMiter(
        left: left,
        top: top,
        right: right,
        bottom: bottom,
        strokeWeight: strokeWeight,
        argb: strokeArgb,
        blendMode: blendMode,
        a: a,
        b: b,
        dx: dx,
        dy: dy,
        foldScale: foldScale,
        dpr: dpr,
        onFlush: onFlush,
      );
    }
    return true;
  }

  /// Appends a rounded rectangle (uniform or per-corner radii).
  bool addRRect({
    required double x,
    required double y,
    required double w,
    required double h,
    required double tl,
    required double tr,
    required double br,
    required double bl,
    required int? fillArgb,
    required int? strokeArgb,
    required double strokeWeight,
    required StrokeJoin strokeJoin,
    required BlendMode blendMode,
    required double a,
    required double b,
    required double dx,
    required double dy,
    required double foldScale,
    required double dpr,
    required void Function(Flut5GpuBatchRenderItem) onFlush,
  }) {
    if (w == 0 || h == 0) return true;
    final left = w >= 0 ? x : x + w;
    final right = w >= 0 ? x + w : x;
    final top = h >= 0 ? y : y + h;
    final bottom = h >= 0 ? y + h : y;
    final rw = right - left;
    final rh = bottom - top;

    var rTL = math.max(0.0, tl);
    var rTR = math.max(0.0, tr);
    var rBR = math.max(0.0, br);
    var rBL = math.max(0.0, bl);

    if (rTL <= 0 && rTR <= 0 && rBR <= 0 && rBL <= 0) {
      return addRect(
        x: left,
        y: top,
        w: rw,
        h: rh,
        fillArgb: fillArgb,
        strokeArgb: strokeArgb,
        strokeWeight: strokeWeight,
        strokeJoin: strokeJoin,
        blendMode: blendMode,
        a: a,
        b: b,
        dx: dx,
        dy: dy,
        foldScale: foldScale,
        dpr: dpr,
        onFlush: onFlush,
      );
    }

    // Skia-identical proportional corner radius clamping.
    var scale = 1.0;
    if (rTL + rTR > rw && rTL + rTR > 0) scale = math.min(scale, rw / (rTL + rTR));
    if (rBL + rBR > rw && rBL + rBR > 0) scale = math.min(scale, rw / (rBL + rBR));
    if (rTL + rBL > rh && rTL + rBL > 0) scale = math.min(scale, rh / (rTL + rBL));
    if (rTR + rBR > rh && rTR + rBR > 0) scale = math.min(scale, rh / (rTR + rBR));
    rTL *= scale;
    rTR *= scale;
    rBR *= scale;
    rBL *= scale;

    // If stroked and stroke is thick enough to fold sharp inner corners, or
    // non-miter on a sharp (r == 0) corner, fall back for exact Skia stroke.
    if (strokeArgb != null && strokeWeight > 0) {
      final hasSharpCorner = rTL == 0 || rTR == 0 || rBR == 0 || rBL == 0;
      if (hasSharpCorner && strokeJoin != StrokeJoin.miter) return false;
      if (strokeWeight * 0.5 >= math.min(rw, rh) * 0.5) return false;
    }

    final physScale = foldScale * (dpr > 0 ? dpr : 1.0);
    final feather = 0.5 / physScale;

    int segsFor(double r) {
      if (r <= 0) return 0;
      return (r * physScale * 0.45).ceil().clamp(4, 24);
    }

    final sTL = segsFor(rTL);
    final sTR = segsFor(rTR);
    final sBR = segsFor(rBR);
    final sBL = segsFor(rBL);
    final maxPts = (sTL + 1) + (sTR + 1) + (sBR + 1) + (sBL + 1) + 4;
    _ensurePolyScratch(maxPts);

    // Build clockwise perimeter points + exact outward normals.
    var count = 0;
    void pushPt(double px, double py, double nx, double ny) {
      // Skip duplicate point if coincident with previous.
      if (count > 0 &&
          (px - _polyX[count - 1]).abs() < 1e-6 &&
          (py - _polyY[count - 1]).abs() < 1e-6 &&
          (nx - _normX[count - 1]).abs() < 1e-4 &&
          (ny - _normY[count - 1]).abs() < 1e-4) {
        return;
      }
      _polyX[count] = px;
      _polyY[count] = py;
      _normX[count] = nx;
      _normY[count] = ny;
      count++;
    }

    void addCorner(
      double cx,
      double cy,
      double r,
      int segs,
      double startAngle,
      double sharpNx,
      double sharpNy,
    ) {
      if (segs == 0) {
        pushPt(cx, cy, sharpNx, sharpNy);
        return;
      }
      final step = (math.pi * 0.5) / segs;
      for (var i = 0; i <= segs; i++) {
        final ang = startAngle + i * step;
        final ca = math.cos(ang);
        final sa = math.sin(ang);
        pushPt(cx + r * ca, cy + r * sa, ca, sa);
      }
    }

    // Top-left (pi -> 1.5*pi), Top-right (1.5*pi -> 2*pi),
    // Bottom-right (0 -> 0.5*pi), Bottom-left (0.5*pi -> pi).
    addCorner(left + rTL, top + rTL, rTL, sTL, math.pi, -1.0, -1.0);
    addCorner(right - rTR, top + rTR, rTR, sTR, math.pi * 1.5, 1.0, -1.0);
    addCorner(right - rBR, bottom - rBR, rBR, sBR, 0.0, 1.0, 1.0);
    addCorner(left + rBL, bottom - rBL, rBL, sBL, math.pi * 0.5, -1.0, 1.0);

    // Note: sharp corners have normal length sqrt(2), which automatically
    // produces exact square miter offsets (±1, ±1) when scaled by `feather`!
    final cx = (left + right) * 0.5;
    final cy = (top + bottom) * 0.5;
    const wu = Flut5GpuSdfAtlas.whiteU;
    const wv = Flut5GpuSdfAtlas.whiteV;

    if (fillArgb != null) {
      final clearArgb = _zeroAlpha(fillArgb);
      final minDimPhys = math.min(rw, rh) * physScale;
      final innerArgb = minDimPhys < 1.0
          ? _scaleAlpha(fillArgb, minDimPhys)
          : fillArgb;
      final inset = math.min(feather, math.min(rw, rh) * 0.45);
      _prepare(blendMode, count * 2 + 1, onFlush);
      final centerIdx = _addLocalVertex(
        cx,
        cy,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        innerArgb,
      );
      final base = _vertexCount;
      for (var i = 0; i < count; i++) {
        final px = _polyX[i];
        final py = _polyY[i];
        final nx = _normX[i];
        final ny = _normY[i];
        _addLocalVertex(
          px - nx * inset,
          py - ny * inset,
          a,
          b,
          dx,
          dy,
          wu,
          wv,
          innerArgb,
        );
        _addLocalVertex(
          px + nx * feather,
          py + ny * feather,
          a,
          b,
          dx,
          dy,
          wu,
          wv,
          clearArgb,
        );
      }
      for (var i = 0; i < count; i++) {
        final next = (i + 1) % count;
        final in0 = base + i * 2;
        final out0 = in0 + 1;
        final in1 = base + next * 2;
        final out1 = in1 + 1;
        _addTri(centerIdx, in0, in1);
        _addQuad(in0, out0, out1, in1);
      }
    }

    if (strokeArgb != null && strokeWeight > 0) {
      final halfSw = strokeWeight * 0.5;
      final swPhys = strokeWeight * physScale;
      final clearArgb = _zeroAlpha(strokeArgb);
      final maxIn = math.min(rw, rh) * 0.48;

      if (swPhys < 1.0) {
        final midArgb = _scaleAlpha(strokeArgb, swPhys);
        _prepare(blendMode, count * 3, onFlush);
        final base = _vertexCount;
        final inOff = math.min(feather, maxIn);
        for (var i = 0; i < count; i++) {
          final px = _polyX[i];
          final py = _polyY[i];
          final nx = _normX[i];
          final ny = _normY[i];
          _addLocalVertex(
            px - nx * inOff,
            py - ny * inOff,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            clearArgb,
          );
          _addLocalVertex(px, py, a, b, dx, dy, wu, wv, midArgb);
          _addLocalVertex(
            px + nx * feather,
            py + ny * feather,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            clearArgb,
          );
        }
        for (var i = 0; i < count; i++) {
          final next = (i + 1) % count;
          final c0 = base + i * 3;
          final c1 = base + next * 3;
          _addQuad(c0, c0 + 1, c1 + 1, c1);
          _addQuad(c0 + 1, c0 + 2, c1 + 2, c1 + 1);
        }
      } else {
        final d0 = -math.min(halfSw + feather, maxIn);
        final d1 = -math.min(math.max(0.0, halfSw - feather), maxIn);
        final d2 = halfSw - feather;
        final d3 = halfSw + feather;
        _prepare(blendMode, count * 4, onFlush);
        final base = _vertexCount;
        for (var i = 0; i < count; i++) {
          final px = _polyX[i];
          final py = _polyY[i];
          final nx = _normX[i];
          final ny = _normY[i];
          _addLocalVertex(
            px + nx * d0,
            py + ny * d0,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            clearArgb,
          );
          _addLocalVertex(
            px + nx * d1,
            py + ny * d1,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            strokeArgb,
          );
          _addLocalVertex(
            px + nx * d2,
            py + ny * d2,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            strokeArgb,
          );
          _addLocalVertex(
            px + nx * d3,
            py + ny * d3,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            clearArgb,
          );
        }
        for (var i = 0; i < count; i++) {
          final next = (i + 1) % count;
          final c0 = base + i * 4;
          final c1 = base + next * 4;
          _addQuad(c0, c0 + 1, c1 + 1, c1);
          _addQuad(c0 + 1, c0 + 2, c1 + 2, c1 + 1);
          _addQuad(c0 + 2, c0 + 3, c1 + 3, c1 + 2);
        }
      }
    }
    return true;
  }

  // ── Triangle & Quad ───────────────────────────────────────────────────

  /// Appends a triangle. Returns `false` if stroked with a non-miter join or
  /// if any corner exceeds Skia's miter limit (falling back to standard path).
  bool addTriangle({
    required double x1,
    required double y1,
    required double x2,
    required double y2,
    required double x3,
    required double y3,
    required int? fillArgb,
    required int? strokeArgb,
    required double strokeWeight,
    required StrokeJoin strokeJoin,
    required BlendMode blendMode,
    required double a,
    required double b,
    required double dx,
    required double dy,
    required double foldScale,
    required double dpr,
    required void Function(Flut5GpuBatchRenderItem) onFlush,
  }) {
    _polyX[0] = x1;
    _polyY[0] = y1;
    _polyX[1] = x2;
    _polyY[1] = y2;
    _polyX[2] = x3;
    _polyY[2] = y3;
    return _addConvexPoly(
      3,
      fillArgb: fillArgb,
      strokeArgb: strokeArgb,
      strokeWeight: strokeWeight,
      strokeJoin: strokeJoin,
      blendMode: blendMode,
      a: a,
      b: b,
      dx: dx,
      dy: dy,
      foldScale: foldScale,
      dpr: dpr,
      onFlush: onFlush,
    );
  }

  /// Appends a convex quadrilateral. Returns `false` if concave, degenerate,
  /// self-intersecting, or stroked with a non-miter / miter-exceeding corner.
  bool addQuad({
    required double x1,
    required double y1,
    required double x2,
    required double y2,
    required double x3,
    required double y3,
    required double x4,
    required double y4,
    required int? fillArgb,
    required int? strokeArgb,
    required double strokeWeight,
    required StrokeJoin strokeJoin,
    required BlendMode blendMode,
    required double a,
    required double b,
    required double dx,
    required double dy,
    required double foldScale,
    required double dpr,
    required void Function(Flut5GpuBatchRenderItem) onFlush,
  }) {
    _polyX[0] = x1;
    _polyY[0] = y1;
    _polyX[1] = x2;
    _polyY[1] = y2;
    _polyX[2] = x3;
    _polyY[2] = y3;
    _polyX[3] = x4;
    _polyY[3] = y4;
    return _addConvexPoly(
      4,
      fillArgb: fillArgb,
      strokeArgb: strokeArgb,
      strokeWeight: strokeWeight,
      strokeJoin: strokeJoin,
      blendMode: blendMode,
      a: a,
      b: b,
      dx: dx,
      dy: dy,
      foldScale: foldScale,
      dpr: dpr,
      onFlush: onFlush,
    );
  }

  bool _addConvexPoly(
    int n, {
    required int? fillArgb,
    required int? strokeArgb,
    required double strokeWeight,
    required StrokeJoin strokeJoin,
    required BlendMode blendMode,
    required double a,
    required double b,
    required double dx,
    required double dy,
    required double foldScale,
    required double dpr,
    required void Function(Flut5GpuBatchRenderItem) onFlush,
  }) {
    if (strokeArgb != null &&
        strokeWeight > 0 &&
        strokeJoin != StrokeJoin.miter) {
      return false;
    }

    // Compute signed area (shoelace, in screen coordinates where Y points down:
    // > 0 means clockwise).
    var area2 = 0.0;
    for (var i = 0; i < n; i++) {
      final next = (i + 1) % n;
      area2 += _polyX[i] * _polyY[next] - _polyX[next] * _polyY[i];
    }
    if (area2.abs() < 1e-6) {
      // Degenerate zero-area polygon — fall back so Skia stroke/cap rules apply.
      return false;
    }
    if (area2 < 0) {
      // Reverse to clockwise so right-hand edge normals point outward.
      for (var i = 0; i < n >> 1; i++) {
        final j = n - 1 - i;
        final tx = _polyX[i];
        final ty = _polyY[i];
        _polyX[i] = _polyX[j];
        _polyY[i] = _polyY[j];
        _polyX[j] = tx;
        _polyY[j] = ty;
      }
      area2 = -area2;
    }

    // Compute edge outward unit normals and verify strict convexity (for n > 3).
    var minEdgeLen = double.infinity;
    var perimeter = 0.0;
    for (var i = 0; i < n; i++) {
      final next = (i + 1) % n;
      final ex = _polyX[next] - _polyX[i];
      final ey = _polyY[next] - _polyY[i];
      final len = math.sqrt(ex * ex + ey * ey);
      if (len < 1e-5) return false;
      if (len < minEdgeLen) minEdgeLen = len;
      perimeter += len;
      // For CW in Y-down screen space, outward unit normal is (ey / len, -ex / len).
      _normX[i] = ey / len;
      _normY[i] = -ex / len;
    }
    for (var i = 0; i < n; i++) {
      final prev = (i + n - 1) % n;
      final ex1 = _polyX[i] - _polyX[prev];
      final ey1 = _polyY[i] - _polyY[prev];
      final next = (i + 1) % n;
      final ex2 = _polyX[next] - _polyX[i];
      final ey2 = _polyY[next] - _polyY[i];
      // Cross product in CW Y-down must be > 0 for strictly convex vertices.
      if (ex1 * ey2 - ey1 * ex2 <= 1e-6) return false;
    }

    // Compute per-vertex miter vectors (offset vector for a 1-unit outward shift).
    final hasStroke = strokeArgb != null && strokeWeight > 0;
    for (var i = 0; i < n; i++) {
      final prev = (i + n - 1) % n;
      final n0x = _normX[prev];
      final n0y = _normY[prev];
      final n1x = _normX[i];
      final n1y = _normY[i];
      final bx = n0x + n1x;
      final by = n0y + n1y;
      final denom = 1.0 + n0x * n1x + n0y * n1y;
      if (denom < 1e-4) return false;
      final mx = bx / denom;
      final my = by / denom;
      final miterLen = math.sqrt(mx * mx + my * my);
      if (hasStroke && miterLen > _miterLimit) {
        // Skia switches to bevel past miterLimit — fall back for exact match.
        return false;
      }
      _outX[i] = mx;
      _outY[i] = my;
    }

    // Approximate inradius = area / semiperimeter = area2 / perimeter.
    final inradius = area2 / perimeter;
    final physScale = foldScale * (dpr > 0 ? dpr : 1.0);
    final feather = 0.5 / physScale;

    // If stroked and the inner offset collapses past inradius, fall back so
    // self-intersecting inner stroke corners render cleanly via Skia.
    if (hasStroke && strokeWeight * 0.5 + feather >= inradius * 0.92) {
      return false;
    }

    const wu = Flut5GpuSdfAtlas.whiteU;
    const wv = Flut5GpuSdfAtlas.whiteV;

    if (fillArgb != null) {
      final clearArgb = _zeroAlpha(fillArgb);
      final insetDist = math.min(feather, inradius * 0.85);
      final alphaFactor = inradius * physScale < 0.5
          ? (inradius * physScale * 2.0).clamp(0.0, 1.0)
          : 1.0;
      final innerArgb = _scaleAlpha(fillArgb, alphaFactor);

      _prepare(blendMode, n * 2, onFlush);
      final base = _vertexCount;
      for (var i = 0; i < n; i++) {
        var mx = _outX[i];
        var my = _outY[i];
        final mLen = math.sqrt(mx * mx + my * my);
        if (mLen > _fillMiterCap) {
          final s = _fillMiterCap / mLen;
          mx *= s;
          my *= s;
        }
        _inX[i] = _polyX[i] - mx * insetDist;
        _inY[i] = _polyY[i] - my * insetDist;
        _addLocalVertex(_inX[i], _inY[i], a, b, dx, dy, wu, wv, innerArgb);
        _addLocalVertex(
          _polyX[i] + mx * feather,
          _polyY[i] + my * feather,
          a,
          b,
          dx,
          dy,
          wu,
          wv,
          clearArgb,
        );
      }
      // Interior convex fan from vertex 0 (in0).
      for (var i = 1; i + 1 < n; i++) {
        _addTri(base, base + i * 2, base + (i + 1) * 2);
      }
      // Edge AA fringe quads.
      for (var i = 0; i < n; i++) {
        final next = (i + 1) % n;
        final in0 = base + i * 2;
        final out0 = in0 + 1;
        final in1 = base + next * 2;
        final out1 = in1 + 1;
        _addQuad(in0, out0, out1, in1);
      }
    }

    if (hasStroke) {
      final halfSw = strokeWeight * 0.5;
      final swPhys = strokeWeight * physScale;
      final clearArgb = _zeroAlpha(strokeArgb);
      if (swPhys < 1.0) {
        final midArgb = _scaleAlpha(strokeArgb, swPhys);
        _prepare(blendMode, n * 3, onFlush);
        final base = _vertexCount;
        for (var i = 0; i < n; i++) {
          final mx = _outX[i];
          final my = _outY[i];
          _addLocalVertex(
            _polyX[i] - mx * feather,
            _polyY[i] - my * feather,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            clearArgb,
          );
          _addLocalVertex(
            _polyX[i],
            _polyY[i],
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            midArgb,
          );
          _addLocalVertex(
            _polyX[i] + mx * feather,
            _polyY[i] + my * feather,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            clearArgb,
          );
        }
        for (var i = 0; i < n; i++) {
          final next = (i + 1) % n;
          final c0 = base + i * 3;
          final c1 = base + next * 3;
          _addQuad(c0, c0 + 1, c1 + 1, c1);
          _addQuad(c0 + 1, c0 + 2, c1 + 2, c1 + 1);
        }
      } else {
        final d0 = -(halfSw + feather);
        final d1 = -(halfSw - feather);
        final d2 = halfSw - feather;
        final d3 = halfSw + feather;
        _prepare(blendMode, n * 4, onFlush);
        final base = _vertexCount;
        for (var i = 0; i < n; i++) {
          final mx = _outX[i];
          final my = _outY[i];
          _addLocalVertex(
            _polyX[i] + mx * d0,
            _polyY[i] + my * d0,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            clearArgb,
          );
          _addLocalVertex(
            _polyX[i] + mx * d1,
            _polyY[i] + my * d1,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            strokeArgb,
          );
          _addLocalVertex(
            _polyX[i] + mx * d2,
            _polyY[i] + my * d2,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            strokeArgb,
          );
          _addLocalVertex(
            _polyX[i] + mx * d3,
            _polyY[i] + my * d3,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            clearArgb,
          );
        }
        for (var i = 0; i < n; i++) {
          final next = (i + 1) % n;
          final c0 = base + i * 4;
          final c1 = base + next * 4;
          _addQuad(c0, c0 + 1, c1 + 1, c1);
          _addQuad(c0 + 1, c0 + 2, c1 + 2, c1 + 1);
          _addQuad(c0 + 2, c0 + 3, c1 + 3, c1 + 2);
        }
      }
    }
    return true;
  }

  // ── Line ──────────────────────────────────────────────────────────────

  /// Appends a line segment from ([x1], [y1]) to ([x2], [y2]).
  bool addLine({
    required double x1,
    required double y1,
    required double x2,
    required double y2,
    required int argb,
    required double strokeWeight,
    required StrokeCap cap,
    required BlendMode blendMode,
    required double a,
    required double b,
    required double dx,
    required double dy,
    required double foldScale,
    required double dpr,
    required void Function(Flut5GpuBatchRenderItem) onFlush,
  }) {
    final sw = strokeWeight > 0 ? strokeWeight : _pxLocal(foldScale, dpr);
    final vx = x2 - x1;
    final vy = y2 - y1;
    final len = math.sqrt(vx * vx + vy * vy);
    if (len < 1e-6) {
      if (cap == StrokeCap.butt) return true;
      return addPoint(
        x: x1,
        y: y1,
        argb: argb,
        strokeWeight: sw,
        cap: cap,
        blendMode: blendMode,
        a: a,
        b: b,
        dx: dx,
        dy: dy,
        foldScale: foldScale,
        dpr: dpr,
        onFlush: onFlush,
      );
    }

    final ux = vx / len;
    final uy = vy / len;
    final nx = -uy;
    final ny = ux;
    final halfSw = sw * 0.5;
    final physScale = foldScale * (dpr > 0 ? dpr : 1.0);
    final feather = 0.5 / physScale;
    final swPhys = sw * physScale;
    final clearArgb = _zeroAlpha(argb);
    const wu = Flut5GpuSdfAtlas.whiteU;
    const wv = Flut5GpuSdfAtlas.whiteV;

    if (cap == StrokeCap.butt || cap == StrokeCap.square) {
      final ext = cap == StrokeCap.square ? halfSw : 0.0;
      final sx1 = x1 - ux * ext;
      final sy1 = y1 - uy * ext;
      final sx2 = x2 + ux * ext;
      final sy2 = y2 + uy * ext;
      final totalLen = len + 2.0 * ext;

      final inLat = math.min(feather, halfSw);
      final inLon = math.min(feather, totalLen * 0.5);
      final alphaFactor =
          math.min(1.0, swPhys) * math.min(1.0, totalLen * physScale);
      final innerArgb = _scaleAlpha(argb, alphaFactor);

      _prepare(blendMode, 8, onFlush);
      final latIn = halfSw - inLat;
      final latOut = halfSw + feather;

      final i0 = _addLocalVertex(
        sx1 + ux * inLon - nx * latIn,
        sy1 + uy * inLon - ny * latIn,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        innerArgb,
      );
      final i1 = _addLocalVertex(
        sx2 - ux * inLon - nx * latIn,
        sy2 - uy * inLon - ny * latIn,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        innerArgb,
      );
      final i2 = _addLocalVertex(
        sx2 - ux * inLon + nx * latIn,
        sy2 - uy * inLon + ny * latIn,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        innerArgb,
      );
      final i3 = _addLocalVertex(
        sx1 + ux * inLon + nx * latIn,
        sy1 + uy * inLon + ny * latIn,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        innerArgb,
      );

      final o0 = _addLocalVertex(
        sx1 - ux * feather - nx * latOut,
        sy1 - uy * feather - ny * latOut,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        clearArgb,
      );
      final o1 = _addLocalVertex(
        sx2 + ux * feather - nx * latOut,
        sy2 + uy * feather - ny * latOut,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        clearArgb,
      );
      final o2 = _addLocalVertex(
        sx2 + ux * feather + nx * latOut,
        sy2 + uy * feather + ny * latOut,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        clearArgb,
      );
      final o3 = _addLocalVertex(
        sx1 - ux * feather + nx * latOut,
        sy1 - uy * feather + ny * latOut,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        clearArgb,
      );

      _addQuad(i0, i1, i2, i3);
      _addQuad(o0, o1, i1, i0);
      _addQuad(o1, o2, i2, i1);
      _addQuad(o2, o3, i3, i2);
      _addQuad(o3, o0, i0, i3);
      return true;
    }

    // StrokeCap.round:
    // Non-overlapping body strip (lateral AA only, exact flat ends at p1 & p2)
    // + two non-overlapping semicircle endcaps at p1 & p2.
    final rPhys = halfSw * physScale;
    final useSdfCaps = rPhys <= _sdfMaxPhysicalRadius;
    final capVerts = useSdfCaps
        ? 8
        : (((math.pi * math.sqrt(rPhys / 0.25)).ceil().clamp(16, 64) + 1) * 2 +
                  1) *
              2;
    final bodyVerts = swPhys < 1.0 ? 6 : 8;
    _prepare(blendMode, bodyVerts + capVerts, onFlush);

    // 1. Body strip (strictly between p1 and p2 — zero overlap with caps).
    if (swPhys < 1.0) {
      final midArgb = _scaleAlpha(argb, swPhys);
      final b0 = _addLocalVertex(
        x1 - nx * feather,
        y1 - ny * feather,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        clearArgb,
      );
      final b1 = _addLocalVertex(x1, y1, a, b, dx, dy, wu, wv, midArgb);
      final b2 = _addLocalVertex(
        x1 + nx * feather,
        y1 + ny * feather,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        clearArgb,
      );
      final e0 = _addLocalVertex(
        x2 - nx * feather,
        y2 - ny * feather,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        clearArgb,
      );
      final e1 = _addLocalVertex(x2, y2, a, b, dx, dy, wu, wv, midArgb);
      final e2 = _addLocalVertex(
        x2 + nx * feather,
        y2 + ny * feather,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        clearArgb,
      );
      _addQuad(b0, e0, e1, b1);
      _addQuad(b1, e1, e2, b2);
    } else {
      final latIn = halfSw - feather;
      final latOut = halfSw + feather;
      final b0 = _addLocalVertex(
        x1 - nx * latOut,
        y1 - ny * latOut,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        clearArgb,
      );
      final b1 = _addLocalVertex(
        x1 - nx * latIn,
        y1 - ny * latIn,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        argb,
      );
      final b2 = _addLocalVertex(
        x1 + nx * latIn,
        y1 + ny * latIn,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        argb,
      );
      final b3 = _addLocalVertex(
        x1 + nx * latOut,
        y1 + ny * latOut,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        clearArgb,
      );
      final e0 = _addLocalVertex(
        x2 - nx * latOut,
        y2 - ny * latOut,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        clearArgb,
      );
      final e1 = _addLocalVertex(
        x2 - nx * latIn,
        y2 - ny * latIn,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        argb,
      );
      final e2 = _addLocalVertex(
        x2 + nx * latIn,
        y2 + ny * latIn,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        argb,
      );
      final e3 = _addLocalVertex(
        x2 + nx * latOut,
        y2 + ny * latOut,
        a,
        b,
        dx,
        dy,
        wu,
        wv,
        clearArgb,
      );
      _addQuad(b0, e0, e1, b1);
      _addQuad(b1, e1, e2, b2);
      _addQuad(b2, e2, e3, b3);
    }

    // 2. Semicircle caps at p1 (pointing -u) and p2 (pointing +u).
    if (useSdfCaps) {
      final tier = Flut5GpuSdfAtlas.tierForRadius(rPhys);
      final double capRadius;
      final int capArgb;
      if (rPhys < 0.75) {
        capRadius = 0.75 / physScale;
        capArgb = _scaleAlpha(argb, (rPhys / 0.75).clamp(0.0, 1.0));
      } else {
        capRadius = halfSw;
        capArgb = argb;
      }
      final qHalf = capRadius * (tier.halfExtent / tier.radius);
      final uMin = tier.cx - tier.halfExtent;
      final uMid = tier.cx;
      final uMax = tier.cx + tier.halfExtent;
      final vMin = tier.cy - tier.halfExtent;
      final vMax = tier.cy + tier.halfExtent;

      // Start cap at p1: extends in -u direction, sampling left half [uMin, uMid].
      final s0 = _addLocalVertex(
        x1 - ux * qHalf - nx * qHalf,
        y1 - uy * qHalf - ny * qHalf,
        a,
        b,
        dx,
        dy,
        uMin,
        vMin,
        capArgb,
      );
      final s1 = _addLocalVertex(
        x1 - nx * qHalf,
        y1 - ny * qHalf,
        a,
        b,
        dx,
        dy,
        uMid,
        vMin,
        capArgb,
      );
      final s2 = _addLocalVertex(
        x1 + nx * qHalf,
        y1 + ny * qHalf,
        a,
        b,
        dx,
        dy,
        uMid,
        vMax,
        capArgb,
      );
      final s3 = _addLocalVertex(
        x1 - ux * qHalf + nx * qHalf,
        y1 - uy * qHalf + ny * qHalf,
        a,
        b,
        dx,
        dy,
        uMin,
        vMax,
        capArgb,
      );
      _addQuad(s0, s1, s2, s3);

      // End cap at p2: extends in +u direction, sampling right half [uMid, uMax].
      final t0 = _addLocalVertex(
        x2 - nx * qHalf,
        y2 - ny * qHalf,
        a,
        b,
        dx,
        dy,
        uMid,
        vMin,
        capArgb,
      );
      final t1 = _addLocalVertex(
        x2 + ux * qHalf - nx * qHalf,
        y2 + uy * qHalf - ny * qHalf,
        a,
        b,
        dx,
        dy,
        uMax,
        vMin,
        capArgb,
      );
      final t2 = _addLocalVertex(
        x2 + ux * qHalf + nx * qHalf,
        y2 + uy * qHalf + ny * qHalf,
        a,
        b,
        dx,
        dy,
        uMax,
        vMax,
        capArgb,
      );
      final t3 = _addLocalVertex(
        x2 + nx * qHalf,
        y2 + ny * qHalf,
        a,
        b,
        dx,
        dy,
        uMid,
        vMax,
        capArgb,
      );
      _addQuad(t0, t1, t2, t3);
    } else {
      // Very thick round-capped line (r_phys > 152): AA-feathered semicircle fans.
      final segs = (math.pi * math.sqrt(rPhys / 0.25)).ceil().clamp(16, 64);
      final rIn = math.max(0.0, halfSw - feather);
      final rOut = halfSw + feather;
      void emitSemiFan(double cx, double cy, double dirSign) {
        final centerIdx = _addLocalVertex(cx, cy, a, b, dx, dy, wu, wv, argb);
        final base = _vertexCount;
        final step = math.pi / segs;
        for (var i = 0; i <= segs; i++) {
          final ang = -math.pi * 0.5 + i * step;
          final c = math.cos(ang) * dirSign;
          final s = math.sin(ang);
          final ox = ux * c + nx * s;
          final oy = uy * c + ny * s;
          _addLocalVertex(
            cx + ox * rIn,
            cy + oy * rIn,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            argb,
          );
          _addLocalVertex(
            cx + ox * rOut,
            cy + oy * rOut,
            a,
            b,
            dx,
            dy,
            wu,
            wv,
            clearArgb,
          );
        }
        for (var i = 0; i < segs; i++) {
          final in0 = base + i * 2;
          final out0 = in0 + 1;
          final in1 = base + (i + 1) * 2;
          final out1 = in1 + 1;
          _addTri(centerIdx, in0, in1);
          _addQuad(in0, out0, out1, in1);
        }
      }

      emitSemiFan(x1, y1, -1.0);
      emitSemiFan(x2, y2, 1.0);
    }
    return true;
  }
}
