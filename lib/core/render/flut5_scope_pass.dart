import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'flut5_blend_canvas.dart';

/// A scope of the render queue whose items are drawn on larger pixels than those
/// around it, for as long as a replay is inside of it.
///
/// They go into a picture of their own, where a unit is one of those pixels.
/// Drawn back, it is scaled up: as an image, or as a layer of the canvas that a
/// filter scales, see [drawInLayer].
abstract class Flut5ScopePass(
  /// The canvas around the scope.
  final Canvas parent,

  /// Takes logical pixels to units of [parent], before any transform.
  final Matrix4 _logicalAround,

  /// How many pixels of [parent] there are in a logical one, each way.
  final double ratioAround, {

  /// How many logical pixels wide and high a pixel of the scope is.
  required final double pixelSize,
}) {
  /// Where the items of the scope draw. It stays [parent] if the scope has
  /// nothing to draw on.
  late Canvas canvas = parent;

  /// Takes logical pixels to units of [canvas], before any transform inside of
  /// the scope.
  late Matrix4 logical = _logicalAround;

  /// How many pixels of [canvas] there are in a logical one, each way.
  late double pixelRatio = ratioAround;

  /// Draws the scope onto [target].
  void end();

  /// Where the scope is drawn. It is [parent] unless it has to wait.
  late Canvas target = parent;

  /// Whether [target] is in logical coordinates already.
  bool isTargetLogical = false;

  ui.PictureRecorder? _recorder;

  /// Takes the coordinates active on [parent] where the scope starts to logical
  /// ones, and back. `null` if it has no plane to draw on.
  late final (Matrix4, Matrix4)? _placement = _placementOf(parent);

  /// The latest [_placement], with what it was worked out from. Scopes that
  /// follow each other mostly lie in the same place.
  static final Float64List _placedAt = Float64List(32);
  static (Matrix4, Matrix4)? _lastPlacement;

  static bool _isLastPlace(Float64List current, Float64List around) {
    for (var i = 0; i < 16; i++) {
      if (_placedAt[i] != current[i] || _placedAt[16 + i] != around[i]) {
        return false;
      }
    }
    return true;
  }

  (Matrix4, Matrix4)? _placementOf(Canvas parent) {
    final transform = parent.getTransform(), around = _logicalAround.storage;
    if (_isLastPlace(transform, around)) return _lastPlacement;
    _placedAt
      ..setAll(0, transform)
      ..setAll(16, around);
    return _lastPlacement = _newPlacement(Matrix4.fromFloat64List(transform));
  }

  (Matrix4, Matrix4)? _newPlacement(Matrix4 current) {
    final fromLogical = Matrix4.zero(), fromCurrent = Matrix4.zero();
    if (fromLogical.copyInverse(_logicalAround) == 0 ||
        fromCurrent.copyInverse(current) == 0) {
      return null;
    }
    return (
      fromLogical..multiply(current),
      fromCurrent..multiply(_logicalAround),
    );
  }

  /// Whether the scope can be drawn at all.
  bool get hasPlane => _placement != null;

  /// Where [box], in the coordinates active where the scope starts, is in the
  /// scope's pixels, counted from the canvas origin. `null` if it is nowhere.
  Rect? cellsOf(Rect box) {
    final placed = MatrixUtils.transformRect(_placement!.$1, box);
    return placed.isFinite
        ? Rect.fromLTRB(
            placed.left / pixelSize,
            placed.top / pixelSize,
            placed.right / pixelSize,
            placed.bottom / pixelSize,
          )
        : null;
  }

  /// Starts the picture of the scope. Its origin is that many whole pixels from
  /// the canvas's.
  void startPicture({int column = 0, int row = 0}) {
    final recorder = _recorder = ui.PictureRecorder();
    final own = Canvas(recorder);
    _markBoundless(own);
    final toPixels = Matrix4.translationValues(
      -column.toDouble(),
      -row.toDouble(),
      0,
    )..scaleByDouble(1 / pixelSize, 1 / pixelSize, 1, 1);
    canvas = Flut5BlendCanvas.like(parent, own)
      ..transform(toPixels.multiplied(_placement!.$1).storage);
    logical = toPixels;
    pixelRatio = 1 / pixelSize;
  }

  /// Ends the picture and returns it, or `null` if none was started.
  ui.Picture? endPicture() {
    final recorder = _recorder;
    if (recorder == null) return null;
    // Items balance their own saves; a push() left open in the scope must
    // not leak into the recording.
    while (canvas.getSaveCount() > 1) {
      canvas.restore();
    }
    return recorder.endRecording();
  }

  /// Draws nothing, anywhere.
  ///
  /// Skia leaves out what it finds to be off the canvas. In a layer with a
  /// filter that scales, it looks in the wrong place: it scales the coordinates
  /// something is drawn at, not where that is on the canvas. What is everywhere
  /// is never left out. So whatever goes into such a layer has to go through a
  /// picture with this in it.
  static void _markBoundless(Canvas canvas) =>
      canvas.drawColor(const Color(0x00000000), BlendMode.srcOver);

  /// A picture for [drawInLayer] of what [draw] draws.
  static ui.Picture pictureOf(void Function(Canvas canvas) draw) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    _markBoundless(canvas);
    draw(canvas);
    return recorder.endRecording();
  }

  static final Map<Object, ui.ImageFilter> _filters = {};
  static const int _mostFilters = 24;

  /// The filter for [key], or the one that [make] makes. A browser takes as long
  /// to set up a filter as to draw a few shapes, and scopes come back in every
  /// frame.
  static ui.ImageFilter filterFor(Object key, ui.ImageFilter Function() make) {
    final filter = _filters.remove(key) ?? make();
    _filters[key] = filter;
    if (_filters.length > _mostFilters) _filters.remove(_filters.keys.first);
    return filter;
  }

  /// The paint of a layer that is blurred by [sigma], as `beginBlur()` does it,
  /// and faded to [opacity].
  static Paint blurPaint(
    double sigma, {
    required double opacity,
    BlendMode mode = BlendMode.srcOver,
  }) => Paint()
    ..color = Color.from(alpha: opacity, red: 0, green: 0, blue: 0)
    ..blendMode = mode
    ..imageFilter = filterFor(
      ('blur', sigma),
      () => ui.ImageFilter.blur(
        sigmaX: sigma,
        sigmaY: sigma,
        tileMode: TileMode.decal,
      ),
    );

  /// Goes back to logical coordinates on [target].
  void placeLogically() {
    target.save();
    if (!isTargetLogical) target.transform(_placement!.$2.storage);
  }

  /// Draws [picture], whose origin is that many of the scope's pixels from the
  /// canvas's, into a layer of [target] with the filter of [paint], which has to
  /// scale it by [pixelsPerPixel]. [bounds] is what the layer has to hold, in the
  /// scope's pixels, or `null` for as much as can be seen.
  void drawInLayer(
    ui.Picture picture,
    Paint paint, {
    required Rect? bounds,
    int column = 0,
    int row = 0,
  }) {
    placeLogically();
    target
      ..scale(1 / ratioAround)
      ..saveLayer(bounds, paint)
      ..translate(column.toDouble(), row.toDouble())
      ..drawPicture(picture)
      ..restore()
      ..restore();
  }

  /// How many pixels of [parent] a pixel of the scope takes, each way.
  double get pixelsPerPixel => pixelSize * ratioAround;
}
