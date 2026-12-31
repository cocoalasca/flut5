import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'flut5_blend_canvas.dart';
import 'flut5_dither.dart';
import 'flut5_picture_images.dart';
import 'flut5_pixelate_pass.dart';
import 'flut5_render_item.dart';
import 'items/flut5_clip_render_item.dart';
import 'items/flut5_pixelate_render_item.dart';
import 'items/flut5_scope_marker_render_item.dart';
import 'items/flut5_transform_render_item.dart';

/// Makes one image of the blocks of all pixelate and dithering scopes in a
/// frame that take the colours of a palette or of shades.
///
/// Their shader needs the blocks as an image, and CanvasKit reads the pixels of
/// every image it makes from a picture back from the GPU. It has to wait for that,
/// 0.5 to 1 ms, however small the image is. Twenty dithered figures took as long
/// as thousands of shapes.
///
/// The image has to be there before anything is drawn with it. So what comes
/// after such a scope goes into a picture of its own until the last one is
/// known, and only then onto the canvas, in order.
class Flut5BlockSheet._(
  final Canvas _canvas,
  final List<Flut5RenderItem> _items,
) {
  this : _baseline = _canvas.getSaveCount(), _root = _canvas.getTransform();

  /// The sheet for a replay of [items] on [canvas], [scopes] of which want to be
  /// recoloured. `null` if they are better off alone.
  static Flut5BlockSheet? forReplay(
    Canvas canvas,
    List<Flut5RenderItem> items, {
    required int scopes,
  }) {
    // One that helps with blend modes has to know what is on it.
    if (scopes < 2 || !_isUsed || canvas is Flut5BlendCanvas) return null;
    var depth = 0, count = 0;
    for (final item in items) {
      if (item is ScopeMarkerRenderItem) {
        if (depth == 0 && takes(item)) count++;
        depth += item.begins ? 1 : -1;
      } else if (depth == 0 && item is ClipRenderItem) {
        // The pictures would have to be clipped as well.
        return null;
      }
    }
    return count < 2 ? null : Flut5BlockSheet._(canvas, items);
  }

  static bool get _isUsed => debugIsUsed ?? pictureImagesResize;

  /// Whether images are read back, for tests.
  @visibleForTesting
  static bool? debugIsUsed;

  /// Whether the scope that [marker] opens needs its blocks as an image.
  static bool takes(ScopeMarkerRenderItem marker) =>
      marker is PixelateBeginRenderItem &&
      (marker.palette != null || marker.dither != null);

  final int _baseline;

  /// The transform of the canvas before the first item.
  final Float64List _root;

  final List<_Sheeted> _scopes = [];

  /// The picture of what comes after the last of [_scopes].
  ui.PictureRecorder? _recorder;

  // ── Following the frame ───────────────────────────────────────────────

  /// The transforms since the start that are still in place, with their saves.
  final List<TransformRenderItem> _placed = [];
  int _seen = 0;

  void _followTo(int index) {
    var depth = 0;
    for (; _seen < index; _seen++) {
      final item = _items[_seen];
      if (item is ScopeMarkerRenderItem) {
        depth += item.begins ? 1 : -1;
      } else if (depth == 0 && item is TransformRenderItem) {
        if (item.type != TransformType.pop) {
          _placed.add(item);
        } else {
          final push = _placed.lastIndexWhere(
            (placed) => placed.type == TransformType.push,
          );
          if (push >= 0) _placed.length = push;
        }
      }
    }
  }

  /// Takes the blocks of [pass] as a [picture]. Returns the canvas for what comes
  /// after the marker at [endIndex], which closes the scope.
  Canvas add(Flut5PixelatePass pass, ui.Picture picture, int endIndex) {
    _endPicture();
    _scopes.add(_Sheeted(pass, picture));
    _followTo(endIndex + 1);
    final canvas = Canvas(_recorder = ui.PictureRecorder())..transform(_root);
    for (final item in _placed) {
      item.execute(canvas);
    }
    return canvas;
  }

  void _endPicture() {
    final recorder = _recorder;
    if (recorder == null) return;
    _scopes.last.after = recorder.endRecording();
    _recorder = null;
  }

  // ── Drawing ───────────────────────────────────────────────────────────

  /// Longer than this, and some GPUs can't take the image.
  static const int _longestSide = 4096;

  /// Draws the scopes and what came after each of them.
  void end() {
    if (_scopes.isEmpty) return;
    _endPicture();
    _canvas.restoreToCount(_baseline);
    for (var from = 0; from < _scopes.length;) {
      from = _drawFrom(from);
    }
    _scopes.clear();
  }

  /// Draws as many scopes from the one at [from] on as fit into one image.
  /// Returns where the next one is.
  int _drawFrom(int from) {
    var area = 0, widest = 0;
    for (var i = from; i < _scopes.length; i++) {
      area += _scopes[i].width * _scopes[i].height;
      widest = math.max(widest, _scopes[i].width);
    }
    final most = math.min(
      _longestSide,
      math.max(widest, math.sqrt(area * _spare).ceil()),
    );
    // In rows, each as high as the highest in it.
    var x = 0, y = 0, rowHeight = 0, width = 0, to = from;
    for (; to < _scopes.length; to++) {
      final scope = _scopes[to];
      if (x > 0 && x + scope.width > most) {
        x = 0;
        y += rowHeight;
        rowHeight = 0;
      }
      if (to > from && y + scope.height > _longestSide) break;
      scope
        ..x = x
        ..y = y;
      x += scope.width;
      width = math.max(width, x);
      rowHeight = math.max(rowHeight, scope.height);
    }
    final image = _imageOf(from, to, width, y + rowHeight);
    for (var i = from; i < to; i++) {
      final scope = _scopes[i];
      scope.pass.drawFromSheet(_canvas, image, scope.x, scope.y);
      final after = scope.after!;
      _canvas.save();
      if (_isMoved) _canvas.transform(_toRoot!.storage);
      _canvas
        ..drawPicture(after)
        ..restore();
      after.dispose();
      scope.blocks.dispose();
    }
    image.dispose();
    return to;
  }

  /// How much larger the image may be than what is in it.
  static const double _spare = 1.3;

  ui.Image _imageOf(int from, int to, int width, int height) {
    final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
    for (var i = from; i < to; i++) {
      final scope = _scopes[i];
      canvas
        ..save()
        ..translate(scope.x.toDouble(), scope.y.toDouble())
        ..clipRect(scope.pass.cells, doAntiAlias: false)
        ..drawPicture(scope.blocks)
        ..restore();
    }
    final picture = recorder.endRecording();
    final (roomyWidth, roomyHeight) = Flut5PictureImages.roomySize(
      width,
      height,
    );
    final image = Flut5PictureImages.make(picture, roomyWidth, roomyHeight);
    picture.dispose();
    return image;
  }

  /// Takes back the transform the pictures start with: they go onto a canvas that
  /// has it already.
  late final Matrix4? _toRoot = Matrix4.tryInvert(Matrix4.fromList(_root));
  late final bool _isMoved =
      _toRoot != null && !Matrix4.fromList(_root).isIdentity();
}

/// A scope and where its blocks are in the image of all.
class _Sheeted(final Flut5PixelatePass pass, final ui.Picture blocks) {
  int x = 0;
  int y = 0;

  /// The pattern of a dither goes by where a block is in the image.
  late final int width = _padded(pass.cells.width);
  late final int height = _padded(pass.cells.height);

  static int _padded(double size) =>
      (size / Flut5Dither.period).ceil() * Flut5Dither.period;

  /// What is drawn between this scope and the next.
  ui.Picture? after;
}
