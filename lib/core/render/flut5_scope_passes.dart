import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/widgets.dart';

import 'flut5_block_sheet.dart';
import 'flut5_coarse_blur_pass.dart';
import 'flut5_glyph_grid.dart';
import 'flut5_palettes.dart';
import 'flut5_pixelate_pass.dart';
import 'flut5_render_item.dart';
import 'flut5_scope_pass.dart';
import 'items/flut5_blur_render_item.dart';
import 'items/flut5_pixelate_render_item.dart';
import 'items/flut5_scope_marker_render_item.dart';

/// The pixelate and blur scopes that a replay of the queue is in.
///
/// It is told of every marker it comes across, and says which canvas to draw on
/// from there.
class Flut5ScopePasses(
  /// What the scope that starts at an index of the queue paints, in the
  /// coordinates active there. `null` if that can't be told.
  final Rect? Function(int beginIndex) _contentBoundsOf,
) {
  final Flut5Palettes _palettes = Flut5Palettes();
  final List<_OpenScope> _open = [];
  _OpenScope _outside = _OpenScope(null, Matrix4.identity(), 0, false);

  /// Whether scopes may be layers of the canvas with larger pixels: where Skia
  /// draws, so in browsers. Impeller draws such layers at full size, and makes
  /// images from pictures at no cost.
  static bool get usesLayers => debugUsesLayers ?? kIsWeb;

  /// Stands in for [kIsWeb] in tests.
  @visibleForTesting
  static bool? debugUsesLayers;

  /// Whether circles smaller than a pixel give off the right light: only meshes
  /// see to that.
  bool _drawsMeshes = false;

  /// How many scopes of the frame take the colours of a palette or of shades.
  int recolouredScopes = 0;
  Flut5BlockSheet? _sheet;

  /// Starts a replay of [items] on [canvas] with [pixelRatio] pixels in a logical one,
  /// which [liesOnPixels] of the screen or not and [drawsMeshes] or not.
  void start(
    Canvas canvas,
    List<Flut5RenderItem> items, {
    required double pixelRatio,
    required bool liesOnPixels,
    required bool drawsMeshes,
  }) {
    _open.clear();
    _drawsMeshes = drawsMeshes;
    _outside = _OpenScope(
      null,
      Matrix4.fromFloat64List(canvas.getTransform()),
      pixelRatio,
      usesLayers && liesOnPixels,
    );
    _sheet = Flut5BlockSheet.forReplay(canvas, items, scopes: recolouredScopes);
  }

  /// Ends the replay: draws what had to wait.
  void finish() {
    _sheet?.end();
    _sheet = null;
  }

  _OpenScope get _innermost => _open.isEmpty ? _outside : _open.last;

  /// The pass of the scope that was opened last, or `null` if that is drawn on
  /// the same pixels as what is around it.
  Flut5ScopePass? get latest => _open.isEmpty ? null : _open.last.pass;

  /// How many scopes the replay is in.
  int get depth => _open.length;

  /// Whether the replay is in a pixelate scope.
  bool get isPixelated => _innermost.isPixelated;

  /// Whether what comes next is drawn on larger pixels than the screen's.
  bool get isCoarse => _innermost.isCoarse;

  /// How many pixels there are in a logical one where the replay is.
  double get pixelRatio => _innermost.pixelRatio;

  /// Opens or closes the scope that the [marker] at [index] stands for, and
  /// returns what to draw on from there instead of [canvas].
  Canvas follow(Canvas canvas, ScopeMarkerRenderItem marker, int index) {
    Flut5GlyphGrid.beforeItem(false);
    final target = switch (marker) {
      PixelateBeginRenderItem() => _beginPixelate(canvas, marker, index),
      BlurBeginRenderItem() => _beginBlur(canvas, marker),
      _ => _end(canvas, marker, index),
    };
    Flut5GlyphGrid.pixelating = isCoarse;
    return target;
  }

  Canvas _beginPixelate(
    Canvas canvas,
    PixelateBeginRenderItem marker,
    int index,
  ) {
    final around = _innermost;
    final pass = Flut5PixelatePass(
      marker,
      canvas,
      around.logical,
      around.pixelRatio,
      _palettes,
      liesOnPixels: around.mayHaveLayers,
      contentBounds: _contentBoundsOf(index),
    );
    _open.add(
      _OpenScope(pass, pass.logical, pass.pixelRatio, around.mayHaveLayers)
        ..isCoarse = true
        ..isPixelated = true,
    );
    return pass.canvas;
  }

  Canvas _beginBlur(Canvas canvas, BlurBeginRenderItem marker) {
    final around = _innermost;
    final pixelsPerUnit = !around.mayHaveLayers || around.isPixelated
        ? null
        : around.evenPixelsPerUnit(canvas);
    final pass = pixelsPerUnit == null
        ? null
        : Flut5CoarseBlurPass.open(
            marker,
            canvas,
            around.logical,
            around.pixelRatio,
            pixelsPerUnit: pixelsPerUnit,
            isRough: !_drawsMeshes || marker.holdsSharpImage,
          );
    if (pass != null) {
      _open.add(
        _OpenScope(pass, pass.logical, pass.pixelRatio, true)..isCoarse = true,
      );
      return pass.canvas;
    }
    // The layer of a blur on a turned canvas has pixels that are turned too.
    final transform = canvas.getTransform();
    final isUpright = transform[1] == 0 && transform[4] == 0;
    marker.execute(canvas);
    _open.add(
      _OpenScope(
          null,
          around.logical,
          around.pixelRatio,
          around.mayHaveLayers && isUpright,
        )
        ..isCoarse = around.isCoarse
        ..isPixelated = around.isPixelated,
    );
    return canvas;
  }

  Canvas _end(Canvas canvas, ScopeMarkerRenderItem marker, int index) {
    if (_open.isEmpty) return canvas;
    final pass = _open.removeLast().pass;
    if (pass != null) {
      final sheet = _sheet;
      if (sheet != null &&
          _open.isEmpty &&
          pass is Flut5PixelatePass &&
          pass.isRecoloured) {
        final blocks = pass.endPicture();
        if (blocks != null) return sheet.add(pass, blocks, index);
      }
      pass.end();
      return pass.parent;
    }
    marker.execute(canvas);
    return canvas;
  }

  void noteFrameEnded() => _palettes.endFrame();
}

class _OpenScope(
  final Flut5ScopePass? pass,

  /// Takes logical pixels to those of the scope's canvas.
  final Matrix4 logical,

  /// Pixels in a logical one, each way.
  final double pixelRatio,

  /// Whether a scope in this one may be a layer with larger pixels.
  final bool mayHaveLayers,
) {
  bool isCoarse = false;

  /// How many of its pixels there are in a unit of [canvas], which is its own.
  /// `null` if that isn't the same both ways.
  double? evenPixelsPerUnit(Canvas canvas) {
    final scale = Flut5GlyphGrid.evenScaleOf(canvas);
    if (scale == null) return null;
    final along = logical.storage[0], across = logical.storage[1];
    final unitsPerLogical = math.sqrt(along * along + across * across);
    return scale / unitsPerLogical * pixelRatio;
  }

  /// Whether it is a pixelate scope or in one.
  bool isPixelated = false;
}
