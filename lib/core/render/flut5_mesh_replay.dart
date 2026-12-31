import 'dart:math' as math;
import 'dart:ui' show Canvas, PictureRecorder, RRect, Radius, Rect;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'flut5_blend_canvas.dart';
import 'flut5_frame_sheet.dart';
import 'flut5_glyph_grid.dart';
import 'flut5_mesh_balance.dart';
import 'flut5_placement.dart';
import 'flut5_render_item.dart';
import 'flut5_scope_passes.dart';
import 'flut5_shape_mesh.dart';
import 'items/flut5_background_render_item.dart';
import 'items/flut5_clip_render_item.dart';
import 'items/flut5_scope_marker_render_item.dart';
import 'items/flut5_transform_render_item.dart';

/// Draws the items of a frame in order, neighbours that a [Flut5ShapeMesh] can
/// take in one canvas call together.
///
/// The transforms between them don't get in the way: the mesh takes the shapes
/// where those put them.
class Flut5MeshReplay([Flut5ScopePasses? passes]) {
  final Flut5ScopePasses _passes = passes ?? Flut5ScopePasses((_) => null);

  Flut5ShapeMesh _mesh = Flut5ShapeMesh();

  /// As much as preparing text in vain.
  static const int _callsPerFailure = 2;

  /// The canvas's transform as the items have changed it, and what `push()`
  /// saved of it.
  Flut5Placement _now = Flut5Placement.none;
  final List<Flut5Placement> _saved = [];

  /// Pixels in a unit of the canvas before the first item: those of the screen,
  /// or in a pixelate or blur scope, the larger ones it may have.
  double _pixelRatio = 1;
  double _canvasRatio = 1;

  /// The canvas's own transform before the first item.
  Flut5Placement _host = Flut5Placement.none;

  // Edges come out a little different in meshes. What stands still must not
  // flicker, so how a shape is drawn can't depend on what is next to it: all
  // that a mesh can take go into one, however few there are in a row.
  //
  // A frame whose shapes take turns with things no mesh can take loses time to
  // that. After one like it, the sketch goes without meshes altogether. Now and
  // then a frame counts again how it would go, without drawing any. A sketch
  // that goes back and forth would flicker too. So it takes a clear gain to end
  // such a rest, and each is longer.
  int _savedCalls = 0;
  int _wastedCalls = 0;
  int _refusals = 0;
  bool _isUndecided = true;
  bool _isResting = false;

  /// Whether the last frame went into meshes, so the next one likely does too.
  ///
  /// Where a [Flut5MeshBalance] times one way against the other, it is always
  /// false: both have to draw the same items.
  bool get usesMeshes => _usesMeshes;
  bool _usesMeshes = false;

  /// Whether the next frame is tried with meshes: always, except in a rest.
  bool get triesMeshes => !_isResting || _framesToCount <= 1;

  /// Whether the next frame counts if it is time to end a rest.
  bool get countsNextFrame =>
      _isResting && _framesToCount <= 1 && _balance == null;

  /// Whether a mesh could have taken [BlendMode.multiply] at the end of the last
  /// frame, so the next one likely can too.
  bool get multiplies => _multiplies;
  bool _multiplies = false;

  static bool _canMultiply(Canvas canvas) =>
      canvas is Flut5BlendCanvas && canvas.multipliesInOneCall;

  int _framesToCount = 0;
  int _framesBetweenCounts = 0;
  static const int _firstFramesBetweenCounts = 30;
  static const int _mostFramesBetweenCounts = 1920;

  /// How many times as many calls have to be saved as wasted to end a rest.
  static const int _clearGain = 2;

  /// Items that turn out not to fit a mesh in the time of one canvas call.
  static const int _refusalsPerCall = 4;

  /// Calls that may be wasted in every frame. They take a tenth of a
  /// millisecond, and the sketch may be about to draw more.
  static const int _callsToSpare = 64;

  /// Whether meshes can still take images in this frame. Once the paint for
  /// one can't be made, only shapes go into them.
  bool _takesImages = true;

  final Flut5MeshMark _beforeItem = Flut5MeshMark();
  final Flut5MeshMark _atRest = Flut5MeshMark();
  final Flut5MeshMark _atEnd = Flut5MeshMark();

  /// Draws [items] except those that [skips] says to leave out, on a [canvas]
  /// with [pixelRatio] device pixels per unit.
  void draw(
    Canvas canvas,
    List<Flut5RenderItem> items, {
    required double pixelRatio,
    bool Function(Flut5RenderItem item)? skips,
  }) {
    _canvasRatio = pixelRatio;
    if (_isUndecided) {
      // This frame counts before it is drawn.
      _isResting = true;
      _drawHidden(canvas, (hidden) => _drawMeshes(hidden, items, skips));
      _isUndecided = _savedCalls + _wastedCalls + _refusals == 0;
      _isResting = false;
      _decide();
    }
    _usesMeshes = false;
    if (_isResting && --_framesToCount > 0) {
      _drawEach(canvas, items, skips);
      return;
    }
    final balance = _balance;
    if (balance == null || _isResting) {
      _drawMeshes(canvas, items, skips);
      _usesMeshes = balance == null && !_isResting;
      _multiplies = _canMultiply(canvas);
      return;
    }
    _stopwatch
      ..reset()
      ..start();
    if (balance.usesMeshes) {
      _drawMeshes(canvas, items, skips);
    } else {
      _drawEach(canvas, items, skips);
    }
    final ms = (_stopwatch..stop()).elapsedMicroseconds / 1000;
    balance.addReplay(ms);
    if (balance.wantsComparison) {
      balance.addComparison(
        meshMs: ms,
        callsMs: _timeCalls(canvas, items, skips),
      );
    }
  }

  /// How many milliseconds it takes to draw [items] on [canvas] one by one. It
  /// draws them into a picture that nobody sees.
  double _timeCalls(
    Canvas canvas,
    List<Flut5RenderItem> items,
    bool Function(Flut5RenderItem item)? skips,
  ) {
    _drawHidden(canvas, (hidden) {
      _stopwatch
        ..reset()
        ..start();
      _drawEach(hidden, items, skips);
      _stopwatch.stop();
    });
    return _stopwatch.elapsedMicroseconds / 1000;
  }

  /// Runs [draw] with a canvas like [canvas] that nobody sees.
  void _drawHidden(Canvas canvas, void Function(Canvas hidden) draw) {
    final recorder = PictureRecorder();
    final hidden = Flut5BlendCanvas.like(canvas, Canvas(recorder))
      ..transform(canvas.getTransform());
    Flut5GlyphGrid.beforeItem(false);
    draw(hidden);
    Flut5GlyphGrid.beforeItem(false);
    recorder.endRecording().dispose();
  }

  final Flut5MeshBalance? _balance = debugBalance ?? Flut5MeshBalance.ofPage;
  final Stopwatch _stopwatch = Stopwatch();

  /// Stands in for the page's in tests.
  @visibleForTesting
  static Flut5MeshBalance? debugBalance;

  void _drawEach(
    Canvas canvas,
    List<Flut5RenderItem> items,
    bool Function(Flut5RenderItem item)? skips,
  ) {
    _startPasses(canvas, items, drawsMeshes: false);
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (skips != null && skips(item)) continue;
      if (item is ScopeMarkerRenderItem) {
        canvas = _passes.follow(canvas, item, i);
        continue;
      }
      Flut5GlyphGrid.beforeItem(item.keepsCanvasTransform);
      item.execute(canvas);
    }
    _passes.finish();
  }

  void _startPasses(
    Canvas canvas,
    List<Flut5RenderItem> items, {
    required bool drawsMeshes,
  }) => _passes.start(
    canvas,
    items,
    pixelRatio: _canvasRatio,
    liesOnPixels: true,
    drawsMeshes: drawsMeshes,
  );

  void _drawMeshes(
    Canvas canvas,
    List<Flut5RenderItem> items,
    bool Function(Flut5RenderItem item)? skips,
  ) {
    _savedCalls = 0;
    _wastedCalls = 0;
    _refusals = 0;
    _takesImages = true;
    _pixelRatio = _canvasRatio;
    _host = Flut5Placement.of(canvas);
    _now = Flut5Placement.none;
    _saved.clear();
    _scopes.clear();
    _startPasses(canvas, items, drawsMeshes: !_isResting);
    var at = 0;
    while (at < items.length) {
      final item = items[at];
      if (item is ScopeMarkerRenderItem) {
        canvas = _followScope(canvas, item, at);
        at++;
      } else if (skips != null && skips(item)) {
        at++;
      } else {
        at = _drawStretch(canvas, items, at, skips);
      }
    }
    _passes.finish();
    _mesh
      ..clear()
      ..addsTiny = false
      ..showsPixels = false
      ..pixelRatio = 0;
    if (!_isUndecided) _decide();
  }

  /// The scopes that are open, with what they go back to.
  final List<_Outside> _scopes = [];

  /// Goes into or out of the scope that [marker] stands for, and returns the
  /// canvas to draw on from there.
  Canvas _followScope(Canvas canvas, ScopeMarkerRenderItem marker, int index) {
    final depth = _passes.depth;
    canvas = _passes.follow(canvas, marker, index);
    if (_passes.depth > depth) {
      _scopes.add(
        _Outside(_now, _saved.length, _host, _pixelRatio, _mesh.pixelRatio),
      );
      if (_passes.latest != null) _enterPixels(canvas);
    } else if (_passes.depth < depth) {
      final outside = _scopes.removeLast();
      _now = outside.now;
      _host = outside.host;
      _pixelRatio = outside.pixelRatio;
      _mesh.pixelRatio = outside.meshRatio;
      if (_saved.length > outside.depth) _saved.length = outside.depth;
    }
    _mesh
      ..addsTiny = _passes.isCoarse
      ..showsPixels = _passes.isPixelated;
    return canvas;
  }

  /// Goes by the pixels of the scope that has just been opened. [canvas] is its.
  void _enterPixels(Canvas canvas) {
    _pixelRatio = _passes.pixelRatio;
    final toItems = _now.inverse ?? Flut5Placement.unknown;
    _host = toItems.after(Flut5Placement.of(canvas));
    _mesh.pixelRatio = _pixelRatio;
  }

  /// Decides by what the frame saved and wasted how the next ones are drawn.
  void _decide() {
    final wasted = _wastedCalls + _refusals ~/ _refusalsPerCall;
    if (_isResting) {
      _isResting = _savedCalls < (wasted + _callsToSpare) * _clearGain;
    } else if (wasted > _savedCalls + _callsToSpare) {
      _isResting = true;
      _framesBetweenCounts = _framesBetweenCounts == 0
          ? _firstFramesBetweenCounts
          : math.min(_framesBetweenCounts * 2, _mostFramesBetweenCounts);
    }
    // Until they are on this one, a mesh refuses the frames of sprite sheets.
    _framesToCount = Flut5FrameSheet.shared.isAboutToChange
        ? 1
        : _framesBetweenCounts;
  }

  /// Puts all [items] into [frame], a mesh for whole frames. Returns whether
  /// that takes every one of them. If not, [frame] is of no use.
  ///
  /// It takes [BlendMode.multiply]: such frames only get here once the trail
  /// below them is opaque.
  bool collect(
    List<Flut5RenderItem> items,
    Flut5ShapeMesh frame, {
    required double pixelRatio,
  }) {
    final mesh = _mesh;
    _mesh = frame
      ..canMultiply = true
      ..pixelRatio = pixelRatio;
    _pixelRatio = pixelRatio;
    _host = Flut5Placement.none;
    _now = Flut5Placement.none;
    _saved.clear();
    final isComplete = _collectAll(items);
    _usesMeshes = _multiplies = isComplete;
    _mesh = mesh;
    return isComplete;
  }

  bool _collectAll(List<Flut5RenderItem> items) {
    var isPlaced = false;
    _savedClips.clear();
    for (final item in items) {
      if (item is TransformRenderItem) {
        _follow(item);
        _followClip(item);
        isPlaced = false;
      } else if (item is ClipRenderItem) {
        final clip = _clipWithin(_mesh.clip, item);
        if (clip == null) return false;
        _mesh.clip = clip;
      } else if (item is BackgroundRenderItem) {
        final color = item.color;
        if (color == null) return false;
        if (color.a > 0) {
          _mesh.addFill(color, replaces: item.isOpaqueFullCanvas);
        }
      } else {
        if (!isPlaced && !_place(_now)) return false;
        isPlaced = true;
        if (item.addToMesh(_mesh) == 0) return false;
      }
    }
    return true;
  }

  /// The clips that `push()` saved, in a frame that is collected.
  final List<RRect?> _savedClips = [];

  void _followClip(TransformRenderItem item) {
    if (item.type == TransformType.push) {
      _savedClips.add(_mesh.clip);
    } else if (item.type == TransformType.pop && _savedClips.isNotEmpty) {
      _mesh.clip = _savedClips.removeLast();
    }
  }

  /// What [item] leaves of [outer], on the canvas, or `null` if that isn't an
  /// upright rect whose corners are equally round.
  RRect? _clipWithin(RRect? outer, ClipRenderItem item) {
    final area = item.keepsWithin, place = _now;
    final scale = place.xx;
    final isUpright =
        scale > 0 && place.yy == scale && place.xy == 0 && place.yx == 0;
    if (area == null || !item.antiAlias || !isUpright || !area.isFinite) {
      return null;
    }
    final radius = Radius.circular(area.tlRadiusX);
    if (area != RRect.fromRectAndRadius(area.outerRect, radius)) return null;
    final rect = Rect.fromLTRB(
      area.left * scale + place.dx,
      area.top * scale + place.dy,
      area.right * scale + place.dx,
      area.bottom * scale + place.dy,
    );
    if (outer == null) return RRect.fromRectAndRadius(rect, radius * scale);
    // Two with sharp corners leave another one.
    if (radius != Radius.zero || outer.tlRadius != Radius.zero) return null;
    final shared = outer.outerRect.intersect(rect);
    return RRect.fromRectAndRadius(
      shared.width > 0 && shared.height > 0 ? shared : Rect.zero,
      Radius.zero,
    );
  }

  /// Draws the items from [start] on for as long as the mesh can take them, or
  /// one it can't. Returns where the next one is.
  int _drawStretch(
    Canvas canvas,
    List<Flut5RenderItem> items,
    int start,
    bool Function(Flut5RenderItem item)? skips,
  ) {
    final before = _now;
    final depth = _saved.length;
    final toStart = before.inverse;
    var calls = 0;
    // Just past the last shape, and past the last place after a shape where
    // the canvas was back as it had been at the start.
    var end = start;
    var restEnd = start;
    var restCalls = 0;
    var isPlaced = false;
    // Whole pixels are only known in the units of the canvas before the first
    // item, so then the shapes are placed in those.
    final toMesh = _mesh.pixelRatio > 0 ? Flut5Placement.none : toStart;
    // The first item, if only a part of it goes into the mesh.
    Flut5RenderItem? split;
    _mesh
      ..clear()
      ..takesImages = _takesImages
      ..canMultiply = _canMultiply(canvas);
    var at = start;
    for (; toStart != null && at < items.length; at++) {
      final item = items[at];
      if (item is TransformRenderItem) {
        if (item.type == TransformType.pop && _saved.length <= depth) break;
        _follow(item);
        isPlaced = false;
      } else {
        if (item is ScopeMarkerRenderItem) break;
        if (skips != null && skips(item)) break;
        if (!isPlaced && !_place(_now.after(toMesh!))) break;
        isPlaced = true;
        var saves = _addItem(item);
        if (saves == 0 && at == start && !_isResting) {
          saves = _addItem(item, onlyRest: true);
          split = item;
        }
        if (saves == 0) break;
        calls += saves;
        end = at + 1;
      }
      if (calls > restCalls &&
          _saved.length == depth &&
          _now.isSameAs(before)) {
        restEnd = at + 1;
        restCalls = calls;
        _atRest.take(_mesh);
      }
      if (_mesh.isFull) {
        at++;
        break;
      }
    }

    _atEnd.take(_mesh);
    final gain = _gain(calls, _atEnd);
    if (gain == null && _atEnd.hasOwnEdges && _takesImages && !_isResting) {
      _takesImages = false;
      _goBack(before, depth);
      return _drawStretch(canvas, items, start, skips);
    }
    final restGain = _gain(restCalls, _atRest);
    final isRestDrawn = _isDrawn(restGain, _atRest);
    final isDrawn = _isDrawn(gain, _atEnd);
    if (_isResting && (isRestDrawn || isDrawn)) {
      _noteGain(math.max(restGain ?? gain!, gain ?? restGain!));
      calls = 0;
    } else if (isRestDrawn && (restGain! > 0 || !isDrawn || gain! <= 0)) {
      _mesh.goBackTo(_atRest);
      end = restEnd;
      _noteGain(restGain);
      _drawMesh(canvas, split, toStart);
      _goBack(before, depth);
      return end;
    } else if (isDrawn) {
      // It ends in the middle of a push().
      _noteGain(gain!);
      _drawMesh(canvas, split, toStart);
      _goBack(before, depth);
      Flut5GlyphGrid.beforeItem(false);
      for (var i = start; i < end; i++) {
        final item = items[i];
        if (item is! TransformRenderItem) continue;
        _follow(item);
        item.execute(canvas);
      }
      return end;
    }
    _wastedCalls += calls;
    _goBack(before, depth);
    if (at == start) at++;
    for (var i = start; i < at; i++) {
      final item = items[i];
      if (item is TransformRenderItem) _follow(item);
      Flut5GlyphGrid.beforeItem(item.keepsCanvasTransform);
      item.execute(canvas);
    }
    return at;
  }

  /// How many calls it saves to draw the mesh up to [mark] instead of that
  /// many [calls]. Negative if it takes longer, and `null` if it can't be
  /// drawn or there is nothing in it.
  int? _gain(int calls, Flut5MeshMark mark) {
    if (calls == 0) return null;
    final cost = _mesh.costOf(mark);
    return cost == null ? null : calls - cost;
  }

  /// Whether the mesh up to [mark] is drawn, with that [gain].
  bool _isDrawn(int? gain, Flut5MeshMark mark) =>
      gain != null && (gain > 0 || mark.hasOwnEdges);

  void _noteGain(int gain) {
    if (gain > 0) {
      _savedCalls += gain;
    } else {
      _wastedCalls -= gain;
    }
  }

  /// Draws the mesh and what is left of [split] below it. [toStart] takes back
  /// what the items before it did to the [canvas].
  void _drawMesh(
    Canvas canvas,
    Flut5RenderItem? split,
    Flut5Placement? toStart,
  ) {
    Flut5GlyphGrid.beforeItem(true);
    split?.executeUnderRest(canvas);
    if (_mesh.pixelRatio == 0 || toStart!.isSameAs(Flut5Placement.none)) {
      _mesh.draw(canvas);
      return;
    }
    canvas
      ..save()
      ..transform(toStart.storage);
    _mesh.draw(canvas);
    canvas.restore();
  }

  void noteFrameEnded() => _mesh.noteFrameEnded();

  int _addItem(Flut5RenderItem item, {bool onlyRest = false}) {
    _beforeItem.take(_mesh);
    final saves = onlyRest ? item.addRestToMesh(_mesh) : item.addToMesh(_mesh);
    if (saves == 0) {
      if (!onlyRest) _refusals++;
      _mesh.goBackTo(_beforeItem);
      if (_mesh.canvas.takeFailure()) _wastedCalls += _callsPerFailure;
    }
    return saves;
  }

  // ── Following the transforms ──────────────────────────────────────────

  void _follow(TransformRenderItem item) => _now = _now.changedBy(item, _saved);

  /// Undoes what [_follow] did since the canvas was placed as [before], with
  /// [depth] saved placements. None of those is gone.
  void _goBack(Flut5Placement before, int depth) {
    _now = before;
    _saved.length = depth;
  }

  /// Has the mesh place shapes as [placement] says. Returns whether it keeps
  /// circles round and rects rectangular.
  bool _place(Flut5Placement placement) {
    final scale = _now.evenScale;
    if (scale == null) return false;
    _mesh.place(
      placement.xx,
      placement.yx,
      placement.xy,
      placement.yy,
      placement.dx,
      placement.dy,
      scale: scale * _pixelRatio,
    );
    final onScreen = _now.after(_host);
    _mesh.canvas.place(
      onScreen.xx,
      onScreen.yx,
      onScreen.xy,
      onScreen.yy,
      onScreen.dx,
      onScreen.dy,
    );
    return true;
  }
}

/// What a scope goes back to when it ends.
class const _Outside(
  final Flut5Placement now,
  final int depth,
  final Flut5Placement host,
  final double pixelRatio,
  final double meshRatio,
);
