import 'dart:math' as math;
import 'dart:ui' show Canvas;

import '../../text/flut5_text_cache.dart';

/// How a canvas maps text onto the device's pixels, read once per draw.
///
/// Text engines place a glyph on a quarter of a device pixel along x and on
/// a whole pixel along y. Drawing a cached glyph raster anywhere else
/// resamples it, which is what makes bitmap text look soft. So wherever the
/// transform keeps pixels square and upright, a glyph takes the raster for
/// its quarter ([phase]) and is blitted on a whole pixel, which comes out
/// exactly as the engine would have drawn it.
final class Flut5GlyphGrid._() {
  /// The canvas scale when the current replay began: what the display or a
  /// trail capture contributes, as opposed to the sketch's own `scale()`.
  /// `0` outside a replay.
  static double _replayScale = 0;

  /// Set while replaying a pixelate scope: its canvas is block resolution,
  /// and text there is meant to come out averaged. A scope too fine to
  /// pixelate draws on its parent's canvas, so a change here also ends what
  /// was read from that canvas.
  static bool get pixelating => _pixelating;
  static set pixelating(bool value) {
    if (value == _pixelating) return;
    _pixelating = value;
    _lastReadCanvas = null;
  }

  static bool _pixelating = false;

  static final Flut5GlyphGrid _shared = Flut5GlyphGrid._();

  // Reading a canvas's transform is a call into the engine, and most items
  // of a replay leave it alone. So the last read stands while a replay runs
  // items that keep the transform ([beforeItem]); [_lastReadCanvas] is null
  // whenever it can't be trusted.
  static bool _readsStayValid = false;
  static Canvas? _lastReadCanvas;
  static double _lastReadPixelRatio = 0;

  static void beginReplay(Canvas canvas) {
    final m = canvas.getTransform();
    _replayScale = math.sqrt(m[0] * m[0] + m[1] * m[1]);
    _readsStayValid = false;
    _lastReadCanvas = null;
  }

  static void endReplay() {
    _replayScale = 0;
    pixelating = false;
    _readsStayValid = false;
    _lastReadCanvas = null;
  }

  /// Told by a replay before each item, with whether the item puts the
  /// canvas back on the transform it found. Reads made during one that
  /// doesn't are never reused.
  @pragma('vm:prefer-inline')
  static void beforeItem(bool keepsTransform) {
    _readsStayValid = keepsTransform;
    if (!keepsTransform) _lastReadCanvas = null;
  }

  /// The grid of [canvas] as it stands now. One shared object: read it, use
  /// it, and don't hold it across another draw.
  static Flut5GlyphGrid of(Canvas canvas, double pixelRatio) {
    if (_readsStayValid &&
        identical(canvas, _lastReadCanvas) &&
        pixelRatio == _lastReadPixelRatio) {
      return _shared;
    }
    _shared._read(canvas, pixelRatio);
    _lastReadCanvas = _readsStayValid ? canvas : null;
    _lastReadPixelRatio = pixelRatio;
    return _shared;
  }

  /// Sketch-level scale on [canvas] relative to the current replay base,
  /// quantized to 1/64 so rotation noise does not churn offscreen shadow bakes.
  static double effectiveScaleFor(Canvas canvas) {
    final m = canvas.getTransform();
    final a = m[0], b = m[1], c = m[4], d = m[5];
    final sx = math.sqrt(a * a + b * b);
    final sy = math.sqrt(c * c + d * d);
    final mag = math.max(sx, sy);
    if (!mag.isFinite || mag <= 0) return 1.0;
    final base = _replayScale > 0 ? _replayScale : mag;
    final scale = (mag / base).clamp(0.125, 8.0);
    return (scale * 64).roundToDouble() / 64;
  }

  /// Device pixels per unit of [canvas] as it stands now, or `null` if it is
  /// scaled more one way than another, or sheared.
  ///
  /// In a scope with larger pixels it goes by those: they are the units of its
  /// canvas.
  static double? evenPixelsPerUnit(Canvas canvas) {
    final scale = evenScaleOf(canvas);
    if (scale == null || pixelating) return scale;
    final base = _replayScale > 0 ? _replayScale : 1.0;
    return scale / base * Flut5TextCache.instance.pixelRatio;
  }

  /// How much [canvas] enlarges what is drawn on it, or `null` if that isn't the
  /// same both ways or it is sheared.
  static double? evenScaleOf(Canvas canvas) {
    final m = canvas.getTransform();
    final a = m[0], b = m[1], c = m[4], d = m[5];
    if (m[3] != 0 || m[7] != 0 || m[15] != 1) return null;
    final along = a * a + b * b, down = c * c + d * d;
    final tolerance = 1e-4 * math.max(along, down);
    if (!(along > 0 && along.isFinite) ||
        !((along - down).abs() <= tolerance) ||
        !((a * c + b * d).abs() <= tolerance)) {
      return null;
    }
    return math.sqrt(along);
  }

  /// Squared uniform scale added onto [canvas] on top of the current replay
  /// base, or `-1` when the canvas transform is non-uniform or skewed.
  static double canvasLinearScaleSq(Canvas canvas) {
    final m = canvas.getTransform();
    if (m[3] != 0 || m[7] != 0 || m[15] != 1) return -1;
    final a = m[0], b = m[1], c = m[4], d = m[5];
    final sx2 = a * a + b * b;
    final sy2 = c * c + d * d;
    if (!(sx2 > 0) || !sx2.isFinite || !(sy2 > 0) || !sy2.isFinite) return -1;
    final dot = a * c + b * d;
    if (dot.abs() > math.max(sx2, sy2) * 1e-4) return -1;
    if ((sx2 - sy2).abs() > math.max(sx2, sy2) * 1e-4) return -1;
    final base = _replayScale > 0 ? _replayScale : math.sqrt(sx2);
    if (!(base > 0) || !base.isFinite) return -1;
    return sx2 / (base * base);
  }

  /// How much the sketch's transforms on the canvas scale text, so rasters
  /// can be made at that density. `1` when they don't keep it uniform.
  double canvasScale = 1;

  /// Whether a pixel takes in several of a raster's: in a pixelate scope,
  /// and under transforms that squeeze text in one direction, which
  /// [canvasScale] can't make up for.
  bool shrinksRasters = false;

  /// The raster to use for the x last given to [snapX], in quarters of a
  /// device pixel.
  int phase = 0;

  /// Device pixels per unit of the canvas, or 0 if a circle on it isn't round
  /// on the screen or the screen's pixels aren't those of the canvas.
  double devicePixelsPerUnit = 0;

  double _scale = 1;
  double _translateX = 0;
  double _translateY = 0;
  double _canvasToDevice = 1;
  double _deviceToCanvas = 1;
  double _originX = 0;
  bool _isUpright = false;

  void _read(Canvas canvas, double pixelRatio) {
    final m = canvas.getTransform();
    final a = m[0], b = m[1], c = m[4], d = m[5];
    final isFlat = m[3] == 0 && m[7] == 0 && m[15] == 1;
    final magnitude = math.sqrt(a * a + b * b);
    final tolerance = magnitude * 1e-5;
    final isSimilarity =
        isFlat &&
        magnitude > 0 &&
        (a - d).abs() <= tolerance &&
        (b + c).abs() <= tolerance;
    final base = _replayScale > 0
        ? _replayScale
        : (magnitude > 0 ? magnitude : 1.0);
    canvasScale = pixelating || !isSimilarity ? 1 : magnitude / base;
    shrinksRasters =
        pixelating ||
        (!isSimilarity && _narrowestScale(a, b, c, d) < 0.999 * base);
    _scale = a;
    _translateX = m[12];
    _translateY = m[13];
    // On screen the canvas is in logical pixels and the display's ratio is
    // applied after it; a capture canvas already carries the ratio. Any
    // other base puts the device's pixels somewhere this can't tell.
    final baseIsLogical = (base - 1).abs() < 1e-3;
    final baseIsDevice = (base - pixelRatio).abs() < 1e-3;
    _canvasToDevice = baseIsLogical ? pixelRatio : 1;
    devicePixelsPerUnit =
        isSimilarity && !pixelating && (baseIsLogical || baseIsDevice)
        ? magnitude * _canvasToDevice
        : 0;
    _deviceToCanvas = 1 / (_canvasToDevice * a);
    _originX = _translateX / a;
    _isUpright =
        isSimilarity &&
        !pixelating &&
        b == 0 &&
        c == 0 &&
        a > 0 &&
        (baseIsLogical || baseIsDevice);
  }

  /// How far apart two lines of a square one apart can come, at the least,
  /// under the transform with the columns ([a], [b]) and ([c], [d]).
  static double _narrowestScale(double a, double b, double c, double d) {
    final longerSide = math.sqrt(math.max(a * a + b * b, c * c + d * d));
    return longerSide > 0 ? (a * d - b * c).abs() / longerSide : 0;
  }

  /// Whether text transformed by a fold of [foldA], [foldB] lands upright
  /// on the device's pixels, so [snapX] and [snapY] apply.
  bool isAligned(double foldA, double foldB) =>
      _isUpright && foldB == 0 && foldA > 0;

  /// [x], in the canvas's current coordinates, moved to the whole device
  /// pixel of its quarter-pixel position. Sets [phase] to that quarter.
  @pragma('vm:prefer-inline')
  double snapX(double x) {
    final device = (_scale * x + _translateX) * _canvasToDevice;
    if (!device.isFinite) {
      phase = 0;
      return x;
    }
    final quarters = (device * Flut5TextCache.subpixelPhases + 0.5).floor();
    phase = quarters & (Flut5TextCache.subpixelPhases - 1);
    // Not a shift: compiled to JavaScript, that makes a large positive number
    // of a negative one, and glyphs left of the canvas would be gone.
    final whole = (quarters - phase) / Flut5TextCache.subpixelPhases;
    return whole * _deviceToCanvas - _originX;
  }

  /// [y], in the canvas's current coordinates, moved to the nearest whole
  /// device pixel.
  double snapY(double y) {
    final device = (_scale * y + _translateY) * _canvasToDevice;
    if (!device.isFinite) return y;
    return ((device + 0.5).floorToDouble() / _canvasToDevice - _translateY) /
        _scale;
  }
}
