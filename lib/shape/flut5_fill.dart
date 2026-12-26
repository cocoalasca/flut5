import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../core/flut5_color_resolver.dart';
import '../core/flut5_engine_colors.dart';
import '../core/flut5_console.dart';
import '../core/flut5_slot_hash.dart';
import '../core/render/flut5_render_queue.dart';
import '../core/render/flut5_wide_gamut.dart';

/// Fill color state and background drawing.
mixin Flut5Fill {
  Canvas get canvas;
  Flut5RenderQueue get renderQueue;

  /// Current canvas dimensions, used as the default gradient shader rect.
  /// Provided by [Flut5Engine].
  Size get canvasSize;

  /// The active batch path, or `null` when not batching.
  /// Provided by [Flut5Engine].
  Path? get batchPath;

  /// Current compositing mode for subsequent fill paints.
  /// Provided by [Flut5Color].
  BlendMode get currentBlendMode;

  /// Current blend-mode state version.
  /// Provided by [Flut5Color].
  int get blendVersion;

  /// Called by primitives after they append geometry to [batchPath].
  /// Provided by [Flut5Engine].
  void markBatchDirty();

  /// Current fill color. When a gradient is active this stays opaque so
  /// `fillColor != Colors.transparent` still signals "has fill" downstream.
  Color fillColor = flut5Black;

  /// Current fill gradient, or `null` when filling with a solid color.
  Gradient? fillGradient;

  /// Explicit rect the gradient shader is built against, or `null` to fall
  /// back to the full canvas rect.
  Rect? fillGradientRect;

  /// Incremented whenever fill state changes, used by primitives to avoid
  /// redundant Paint clones when the state hasn't changed between shapes.
  int _fillVersion = 0;
  int get fillVersion => _fillVersion;

  /// The color [fill] / [noFill] last wrote into the paint. Lets a repeated
  /// call with the same value return early without trusting [fillColor],
  /// which is a public field a sketch can assign directly.
  Color _appliedFillColor = flut5Black;
  int _appliedFillArgb = 0xFF000000;

  final Paint _fillPaint = Paint()
    ..color = flut5Black
    ..style = PaintingStyle.fill;
  int _fillPaintSyncedVersion = 0;

  void _syncFillPaint() {
    if (_fillPaintSyncedVersion == _fillVersion) return;
    _fillPaintSyncedVersion = _fillVersion;
    _fillPaint.color = _appliedFillColor;
    // A gradient's shader stays: [getFillPaint] only rebuilds it when the
    // gradient or its rect changes.
    if (fillGradient == null) _fillPaint.shader = null;
  }

  Gradient? _shaderGradient;
  Rect? _shaderRect;

  Paint? _snapshotFillClone;
  int _snapshotFillVersion = -1;
  int _snapshotFillBlendVersion = -1;

  /// Snapshots of plain colour fills, one per colour, so `fill(c)` hands the
  /// render queue the very same [Paint] every time `c` comes round again.
  /// The queue recognises a colour it has an open batch for by that
  /// identity, and a palette sketch stops cloning a paint per shape.
  ///
  /// A fixed table rather than a map, so a sketch with a colour of its own
  /// per shape pays a few comparisons and nothing grows: a colour is looked
  /// for in [_plainFillSnapshotProbes] slots starting at its hash, and when
  /// they all hold other colours it replaces one of them. Emptied when the
  /// blend mode changes, which every snapshot carries.
  final List<Color?> _plainFillSnapshotColors = List.filled(
    _plainFillSnapshotSlots,
    null,
  );
  final Uint32List _plainFillArgbs = Uint32List(_plainFillSnapshotSlots);
  final Uint8List _plainFillBlendModes = Uint8List(_plainFillSnapshotSlots);
  final List<Paint?> _plainFillSnapshots = List.filled(
    _plainFillSnapshotSlots,
    null,
  );
  int _plainFillSnapshotsReplaced = 0;
  static const int _plainFillSnapshotSlotBits = 10;
  static const int _plainFillSnapshotSlots = 1 << _plainFillSnapshotSlotBits;
  static const int _plainFillSnapshotProbes = 4;

  Paint? _snapshotFillNoShaderClone;
  int _snapshotFillNoShaderVersion = -1;
  int _snapshotFillNoShaderBlendVersion = -1;

  /// Per-shape gradient paints for the auto-bounds path, keyed by shape rect
  /// for the one gradient in [_autoGradientFillSource] — hashing the gradient
  /// itself on every shape cost more than the rest of the draw call.
  /// `createShader` allocates a native Skia object,
  /// so shapes whose bounds repeat across frames (static geometry) reuse one
  /// paint instead of allocating a shader per shape per frame. Cleared when
  /// fill/blend state changes; capped so animated bounds (all-miss workloads)
  /// can't grow it without bound. Cached paints are never mutated after
  /// creation, so queued render items can hold them safely across frames.
  final Map<Rect, Paint> _autoGradientFillPaints = {};
  Gradient? _autoGradientFillSource;
  int _autoGradientFillVersion = -1;
  int _autoGradientFillBlendVersion = -1;
  static const int _autoGradientPaintCacheCap = 256;

  Gradient? _backgroundShaderGradient;
  Rect? _backgroundShaderRect;
  ui.Shader? _backgroundShader;

  /// Sets the fill used for subsequent shapes.
  ///
  /// Accepts:
  /// - A [Color], optionally with an alpha (`0..255`) override:
  ///   `fill(Colors.red)`, `fill(Colors.red, 128)`
  /// - p5-style numeric values (`0..255`):
  ///   `fill(gray)`, `fill(gray, alpha)`, `fill(r, g, b)`, `fill(r, g, b, alpha)`
  /// - A hex or CSS `rgb()`/`rgba()` string (with optional alpha override):
  ///   `fill('#ff00aa')`, `fill('#f0a8')`, `fill('#ff00aa80')`, `fill('#f0a', 128)`
  /// - A 1–4 element numeric list: `fill([255, 0, 170])`, `fill([255, 0, 170, 128])`
  /// - A [Gradient] (linear/radial/sweep); optional [a], [b], [c], [d] specify
  ///   the shader rect `(x, y, w, h)` (otherwise built against the full canvas).
  /// ```dart
  /// flut5.fill(Colors.red);
  /// flut5.fill(255, 100, 50);
  /// flut5.fill('#ff6432');
  /// flut5.fill(LinearGradient(colors: [Colors.red, Colors.blue]));
  /// flut5.fill(RadialGradient(colors: [...]), 10, 10, 100, 100);
  /// ```
  void fill(Object input, [num? a, num? b, num? c, num? d]) {
    if (batchPath != null) {
      throw FlutterError('fill() cannot be called inside beginBatch/endBatch');
    }
    if (input is Color && a == null && b == null && c == null && d == null) {
      if (fillGradient == null &&
          identical(input, _appliedFillColor) &&
          identical(fillColor, _appliedFillColor)) {
        return;
      }
      _applyFillColor(input);
      return;
    }
    if (input is num && d == null) {
      final argb = flut5TryResolveNumericChannels(input, a, b, c);
      if (argb != null) {
        _applyFillArgb(argb);
        return;
      }
    }
    if (input is Gradient) {
      final rect = (a != null && b != null && c != null && d != null)
          ? Rect.fromLTWH(
              a.toDouble(),
              b.toDouble(),
              c.toDouble(),
              d.toDouble(),
            )
          : null;
      // Unchanged: keeping the version also keeps the per-shape shader cache,
      // so `fill(gradient)` every frame stops rebuilding every shader.
      if (fillGradient == input &&
          fillGradientRect == rect &&
          fillColor == flut5Black &&
          _appliedFillColor == flut5Black) {
        return;
      }
      fillGradient = input;
      fillGradientRect = rect;
      _appliedFillColor = flut5Black;
      _appliedFillArgb = 0xFF000000;
      fillColor = flut5Black;
      if (rect == null) {
        _shaderGradient = null;
        _shaderRect = null;
      }
      _fillVersion++;
      return;
    }
    final res = flut5ResolveColorArgs('fill', input, a, b, c, d, true);
    if (res.error != null) {
      Flut5Console.printLater('${res.error} — ignored');
      return;
    }
    if (res.warning != null) {
      Flut5Console.printLater(res.warning!);
    }
    if (res.color != null) {
      _applyFillColor(res.color!);
    } else {
      _applyFillArgb(res.argb!);
    }
  }

  void _applyFillArgb(int argb) {
    // Unchanged sRGB color: skip Color allocation and preserve paint snapshot
    // identity for render-queue batching.
    if (fillGradient == null &&
        _appliedFillArgb == argb &&
        identical(fillColor, _appliedFillColor)) {
      return;
    }
    _applyFillColor(flut5InternArgbColor(argb), knownArgb: argb);
  }

  void _applyFillColor(Color color, {int? knownArgb}) {
    // Unchanged: keep the version, and with it the paint snapshot the render
    // queue batches by — `fill(c)` inside a loop must not split the batch.
    if (fillGradient == null) {
      if (identical(fillColor, color) && identical(_appliedFillColor, color)) {
        return;
      }
      final skipEq =
          knownArgb != null &&
          _appliedFillArgb >= 0 &&
          knownArgb != _appliedFillArgb &&
          identical(fillColor, _appliedFillColor);
      if (!skipEq &&
          flut5IsSameColor(fillColor, color) &&
          flut5IsSameColor(_appliedFillColor, color)) {
        return;
      }
    }
    _appliedFillColor = color;
    if (knownArgb == null) Flut5WideGamut.noteColor(color);
    _appliedFillArgb =
        knownArgb ??
        (color.colorSpace == ui.ColorSpace.sRGB ? color.toARGB32() : -1);
    fillColor = color;
    fillGradient = null;
    fillGradientRect = null;
    _shaderGradient = null;
    _shaderRect = null;
    _fillVersion++;
  }

  /// Disables fill — shapes will be drawn outline-only.
  void noFill() {
    if (batchPath != null) {
      throw FlutterError(
        'noFill() cannot be called inside beginBatch/endBatch',
      );
    }
    if (fillGradient == null) {
      if (identical(fillColor, flut5Transparent) &&
          identical(_appliedFillColor, flut5Transparent)) {
        return;
      }
      if (fillColor == flut5Transparent &&
          _appliedFillColor == flut5Transparent) {
        return;
      }
    }
    _appliedFillColor = flut5Transparent;
    _appliedFillArgb = 0;
    fillColor = flut5Transparent;
    fillGradient = null;
    fillGradientRect = null;
    _shaderGradient = null;
    _shaderRect = null;
    _fillVersion++;
  }

  @pragma('vm:prefer-inline')
  bool get _hasFill {
    final c = fillColor;
    if (identical(c, flut5Transparent)) return false;
    if (identical(c, _appliedFillColor)) return _appliedFillArgb != 0;
    return c != flut5Transparent;
  }

  /// Internal: the fill as a 32-bit number if it is nothing but a colour, 0 if
  /// there is none, and -1 if it is anything else.
  int get plainFillArgb =>
      fillGradient == null && identical(fillColor, _appliedFillColor)
      ? _appliedFillArgb
      : -1;

  /// Internal: the colour of [snapshotFillPaint] as a 32-bit number.
  int get snapshotFillArgb =>
      _appliedFillArgb >= 0 ? _appliedFillArgb : _appliedFillColor.toARGB32();

  /// Like [snapshotFillPaint] but builds the gradient shader against
  /// [shapeBounds] when no explicit [fillGradientRect] has been set.
  /// Gradient shapes never batch, but the per-shape paint (and its shader)
  /// is reused from [_autoGradientFillPaints] whenever the same gradient and
  /// bounds recur — static geometry pays for `createShader` only once.
  Paint? snapshotFillPaintForShape(Rect shapeBounds) {
    if (!_hasFill) {
      return null;
    }
    final gradient = fillGradient;
    if (gradient == null || fillGradientRect != null) {
      return snapshotFillPaint();
    }
    if (_autoGradientFillVersion != _fillVersion ||
        _autoGradientFillBlendVersion != blendVersion ||
        !identical(_autoGradientFillSource, gradient)) {
      _autoGradientFillPaints.clear();
      _autoGradientFillSource = gradient;
      _autoGradientFillVersion = _fillVersion;
      _autoGradientFillBlendVersion = blendVersion;
    }
    final cached = _autoGradientFillPaints[shapeBounds];
    if (cached != null) return cached;
    if (_autoGradientFillPaints.length >= _autoGradientPaintCacheCap) {
      _autoGradientFillPaints.clear();
    }
    _syncFillPaint();
    _fillPaint.blendMode = currentBlendMode;
    final clone = _fillPaint.clone()
      ..shader = Flut5WideGamut.shaderOf(gradient, shapeBounds);
    _autoGradientFillPaints[shapeBounds] = clone;
    return clone;
  }

  /// Returns an identity-stable clone of the active fill paint, or `null`
  /// when fill is transparent. The same [Paint] instance is returned across
  /// calls until fill state changes (version bump), allowing the render
  /// queue to auto-batch by paint identity. A plain colour gets the same
  /// instance back whenever it is set again, too, so the paint is shared
  /// with shapes already queued: never change it.
  Paint? snapshotFillPaint() {
    if (!_hasFill) {
      return null;
    }
    if (fillGradient == null) {
      if (_snapshotFillVersion == _fillVersion &&
          _snapshotFillBlendVersion == blendVersion) {
        return _snapshotFillClone;
      }
      final snap = _plainFillSnapshot();
      _snapshotFillClone = snap;
      _snapshotFillVersion = _fillVersion;
      _snapshotFillBlendVersion = blendVersion;
      return snap;
    }
    final paint = getFillPaint();
    if (_snapshotFillVersion != _fillVersion ||
        _snapshotFillBlendVersion != blendVersion) {
      _snapshotFillClone = paint.clone();
      _snapshotFillVersion = _fillVersion;
      _snapshotFillBlendVersion = blendVersion;
    }
    return _snapshotFillClone;
  }

  /// The snapshot of the fill paint as it is now with a plain colour and blend
  /// mode: the one kept for that `(color, blendMode)`, or a new clone kept
  /// from here on.
  Paint _plainFillSnapshot() {
    final colors = _plainFillSnapshotColors;
    final argbs = _plainFillArgbs;
    final blendModes = _plainFillBlendModes;
    final snapshots = _plainFillSnapshots;
    // What the paint holds, not [fillColor], which a sketch can assign.
    final color = _appliedFillColor;
    final knownArgb = _appliedFillArgb;
    final argb = knownArgb >= 0 ? knownArgb : color.toARGB32();
    final blendIdx = currentBlendMode.index;
    final tag = blendIdx | (knownArgb >= 0 ? 0x80 : 0);
    // Spread out, so colours a step apart don't crowd neighbouring slots.
    // Adding a blend-mode stride rotates the table cyclically, preserving
    // single-mode probe distances while separating different blend modes.
    final home =
        flut5HomeSlot(argb, _plainFillSnapshotSlotBits) + blendIdx * 131;
    var slot = 0;
    for (var probe = 0; probe < _plainFillSnapshotProbes; probe++) {
      slot = (home + probe) & (_plainFillSnapshotSlots - 1);
      final kept = colors[slot];
      if (kept == null) break;
      if (blendModes[slot] == tag &&
          (identical(kept, color) ||
              ((knownArgb < 0 || argbs[slot] == knownArgb) &&
                  flut5IsSameColor(kept, color)))) {
        return snapshots[slot]!;
      }
      if (probe == _plainFillSnapshotProbes - 1) {
        // All taken: replace them in turn, not always the same one.
        slot =
            (home + _plainFillSnapshotsReplaced++ % _plainFillSnapshotProbes) &
            (_plainFillSnapshotSlots - 1);
      }
    }
    final snapshot = getFillPaint().clone();
    colors[slot] = color;
    argbs[slot] = knownArgb >= 0 ? knownArgb : 0;
    blendModes[slot] = tag;
    snapshots[slot] = snapshot;
    return snapshot;
  }

  /// Like [snapshotFillPaint] but with any gradient shader stripped.
  /// Identity-stable across calls until fill state changes. Used by the text
  /// pipeline when an auto-bounds gradient is active: the render item builds
  /// the shader against the laid-out text bounds at draw time, so the queued
  /// paint must carry everything *except* the shader.
  Paint? snapshotFillPaintNoShader() {
    if (!_hasFill) {
      return null;
    }
    if (fillGradient == null &&
        _snapshotFillNoShaderVersion == _fillVersion &&
        _snapshotFillNoShaderBlendVersion == blendVersion) {
      return _snapshotFillNoShaderClone;
    }
    final paint = getFillPaint();
    if (_snapshotFillNoShaderVersion != _fillVersion ||
        _snapshotFillNoShaderBlendVersion != blendVersion) {
      _snapshotFillNoShaderClone = paint.clone()..shader = null;
      _snapshotFillNoShaderVersion = _fillVersion;
      _snapshotFillNoShaderBlendVersion = blendVersion;
    }
    return _snapshotFillNoShaderClone;
  }

  /// Returns the cached fill [Paint], rebuilding its shader if the active
  /// gradient or target rect has changed since the last call.
  Paint getFillPaint() {
    _syncFillPaint();
    final gradient = fillGradient;
    if (gradient != null) {
      final rect =
          fillGradientRect ??
          Rect.fromLTWH(0, 0, canvasSize.width, canvasSize.height);
      if (_shaderGradient != gradient || _shaderRect != rect) {
        _fillPaint.shader = Flut5WideGamut.shaderOf(gradient, rect);
        _shaderGradient = gradient;
        _shaderRect = rect;
        _fillVersion++;
        _fillPaintSyncedVersion = _fillVersion;
      }
    }
    _fillPaint.blendMode = currentBlendMode;
    return _fillPaint;
  }

  /// Clears the entire canvas with [input], accepting a [Color], p5-style
  /// numeric channels (`0..255`), a hex / CSS `rgb()`/`rgba()` string, a 1–4
  /// element numeric list, or a [Gradient].
  ///
  /// When passing a [Gradient], optional [a], [b], [c], [d] specify the shader
  /// rect `(x, y, w, h)`; otherwise it is built against the full canvas.
  ///
  /// Call at the start of `draw()` to redraw the background each frame.
  /// ```dart
  /// flut5.background(Colors.white);
  /// flut5.background(220);
  /// flut5.background(0, 25); // translucent trail fade
  /// flut5.background('#1a1a2e');
  /// flut5.background(LinearGradient(colors: [Colors.black, Colors.blue]));
  /// flut5.background(RadialGradient(colors: [...]), 0, 0, 200, 200);
  /// ```
  void background(Object input, [num? a, num? b, num? c, num? d]) {
    if (input is Color && a == null && b == null && c == null && d == null) {
      Flut5WideGamut.noteColor(input);
      renderQueue.enqueue(BackgroundRenderItem(input));
      return;
    }
    if (input is Gradient) {
      final hasRect = a != null && b != null && c != null && d != null;
      final rect = hasRect
          ? Rect.fromLTWH(
              a.toDouble(),
              b.toDouble(),
              c.toDouble(),
              d.toDouble(),
            )
          : Rect.fromLTWH(0, 0, canvasSize.width, canvasSize.height);
      final isOpaque = _gradientIsOpaque(input);
      final paint = Paint()..shader = _backgroundShaderFor(input, rect);
      if (!hasRect && isOpaque) {
        paint.blendMode = BlendMode.src;
      }
      renderQueue.enqueue(
        BackgroundRenderItem.shader(
          paint,
          hasRect ? rect : null,
          isOpaque: isOpaque,
        ),
      );
      return;
    }
    final res = flut5ResolveColorArgs('background', input, a, b, c, d, true);
    if (res.error != null) {
      Flut5Console.printLater('${res.error} — ignored');
      return;
    }
    if (res.warning != null) {
      Flut5Console.printLater(res.warning!);
    }
    final color = res.color ?? Color(res.argb!);
    Flut5WideGamut.noteColor(color);
    renderQueue.enqueue(BackgroundRenderItem(color));
  }

  ui.Shader _backgroundShaderFor(Gradient gradient, Rect rect) {
    if (_backgroundShaderGradient != gradient ||
        _backgroundShaderRect != rect) {
      _backgroundShader = Flut5WideGamut.shaderOf(gradient, rect);
      _backgroundShaderGradient = gradient;
      _backgroundShaderRect = rect;
    }
    return _backgroundShader!;
  }

  bool _gradientIsOpaque(Gradient gradient) {
    for (final color in gradient.colors) {
      if (color.a != 1.0) return false;
    }
    return true;
  }
}
