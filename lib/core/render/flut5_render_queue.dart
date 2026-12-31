import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWasm, kIsWeb;
import 'package:flutter/widgets.dart';

import '../flut5_console.dart';
import '../../image/flut5_image_handles.dart';
import '../../image/flut5_image_shadows.dart';
import '../../text/flut5_font.dart';
import '../../text/flut5_text_cache.dart';
import '../flut5_shadow.dart';
import 'flut5_blend_canvas.dart';
import 'flut5_blur_joins.dart';
import 'flut5_blur_parts.dart';
import 'flut5_blurred_shape.dart';
import 'flut5_blend_modes.dart';
import 'flut5_block_sheet.dart';
import 'flut5_coarse_blur_pass.dart';
import 'flut5_dash.dart';
import 'flut5_dither.dart';
import 'flut5_fill_run.dart';
import 'flut5_frame_sheet.dart';
import 'flut5_glyph_grid.dart';
import 'flut5_overlap_index.dart';
import 'flut5_paint_bounds.dart';
import 'flut5_join_tally.dart';
import 'flut5_mark_list.dart';
import 'flut5_mesh_replay.dart';
import 'flut5_neon_groups.dart';
import 'flut5_neon_ink.dart';
import 'flut5_neon_look.dart';
import 'flut5_rect_outline.dart';
import 'flut5_render_item.dart';
import 'flut5_renderer.dart';
import 'flut5_scope_passes.dart';
import 'flut5_shaders.dart';
import 'flut5_shadow_layers.dart';
import 'flut5_shape_mesh.dart';
import 'flut5_soft_fill.dart';
import 'flut5_soft_stamps.dart';
import 'flut5_traced_path.dart';
import 'flut5_turned_outline.dart';
import 'items/flut5_multi_line_render_item.dart';
import 'items/flut5_multi_point_render_item.dart';
import 'items/flut5_neon_render_item.dart';
import 'items/flut5_path_render_item.dart';
import 'items/flut5_pixelate_render_item.dart';
import 'items/flut5_rect_render_item.dart';
import 'items/flut5_rect_run_render_item.dart';
import 'items/flut5_circle_render_item.dart';
import 'items/flut5_circle_run_render_item.dart';
import 'items/flut5_rect_outline_render_item.dart';
import 'items/flut5_ellipse_render_item.dart';
import 'items/flut5_image_atlas_render_item.dart';
import 'items/flut5_image_render_item.dart';
import 'items/flut5_line_render_item.dart';
import 'items/flut5_marks_render_item.dart';
import 'items/flut5_arc_render_item.dart';
import 'items/flut5_background_render_item.dart';
import 'items/flut5_blur_render_item.dart';
import 'items/flut5_point_render_item.dart';
import 'items/flut5_scope_marker_render_item.dart';
import 'items/flut5_shape_render_item.dart';
import 'items/flut5_soft_stroke_render_item.dart';
import 'items/flut5_text_dynamic_batch_render_item.dart';
import 'items/flut5_text_dynamic_render_item.dart';
import 'items/flut5_text_render_item.dart';
import 'items/flut5_transform_render_item.dart';
import 'items/flut5_turned_render_item.dart';
import 'items/flut5_clip_render_item.dart';
export '../flut5_shadow.dart' show Flut5ShadowSpec;
export 'flut5_render_item.dart';
export 'flut5_shaders.dart';
export 'items/flut5_arc_render_item.dart';
export 'items/flut5_background_render_item.dart';
export 'items/flut5_blur_render_item.dart';
export 'items/flut5_circle_render_item.dart';
export 'flut5_rect_outline.dart' show Flut5RectBatchGeometry;
export 'items/flut5_circle_run_render_item.dart';
export 'items/flut5_rect_outline_render_item.dart';
export 'items/flut5_clip_render_item.dart';
export 'items/flut5_ellipse_render_item.dart';
export 'items/flut5_image_atlas_render_item.dart';
export 'items/flut5_image_render_item.dart';
export 'items/flut5_line_render_item.dart';
export 'items/flut5_path_render_item.dart';
export 'items/flut5_pixelate_render_item.dart';
export 'items/flut5_multi_line_render_item.dart';
export 'items/flut5_multi_point_render_item.dart';
export 'items/flut5_point_render_item.dart';
export 'items/flut5_rect_render_item.dart';
export 'items/flut5_rect_run_render_item.dart';
export 'items/flut5_shape_render_item.dart';
export 'items/flut5_soft_stroke_render_item.dart';
export 'items/flut5_text_dynamic_batch_render_item.dart';
export 'items/flut5_text_dynamic_render_item.dart';
export 'items/flut5_text_render_item.dart';
export 'items/flut5_transform_render_item.dart';
export 'items/flut5_turned_render_item.dart';

/// A centralized queue for all drawing operations in a frame.
///
/// Elements are added to this queue during the `sketch.draw()` loop.
/// The pipeline executes the queue against the actual flutter [Canvas] exactly
/// once at the very end of the pipeline inside the underlying [CustomPainter],
/// allowing deferred rendering strategies (like depth-sorting) in the future.
///
/// The queue auto-batches consecutive same-paint primitives to cut GPU calls:
/// * Points coalesce into one [MultiPointRenderItem] ([Canvas.drawRawPoints]).
/// * Lines coalesce into one [MultiLineRenderItem] ([Canvas.drawRawPoints]
///   with [PointMode.lines]).
/// * Rects, circles, ellipses and arcs merge into a single [Path] rendered
///   with one [Canvas.drawPath] per aspect (fill / stroke).
///
/// Auto-batching preserves draw order: any non-batchable operation (path,
/// text, background, or a primitive of a different kind) flushes the pending
/// batches first. So does an outlined shape drawn over one already in the
/// batch, when fill and stroke differ in colour — its fill has to cover the
/// earlier outline — and a translucent shape that comes within a few pixels
/// of one already in the batch, which one by one would blend over it twice.
///
/// A shape with a different paint closes the batch too, unless both are
/// plain opaque shapes with straight edges or arcs. Then the batch stays
/// open behind a new one, and later shapes of its colour go back into it
/// while they keep clear of everything drawn in between — where the order
/// they are drawn in cannot show — so a sketch of a few colours draws in a
/// few calls however its colours alternate.
///
/// On the web one path of many shapes is the dearest way to draw them, so
/// there simple shapes are drawn one by one, those of one size in a single
/// call: see [_webBatching].
///
/// Translation, rotation and uniform scale are folded into compatible geometry
/// at append time, including across push/pop scopes. Uniform scale adjusts
/// stroke widths; differing widths split batches. Nonuniform scale, matrices,
/// and operations that require canvas-local paint effects still emit transforms.
class Flut5RenderQueue() {
  final List<Flut5RenderItem> _items = [];

  /// Device pixels in a logical one on the display the sketch is drawn for.
  /// The engine passes it on ([Flut5Engine.devicePixelRatio]).
  double pixelRatio = 1;

  /// Whether the canvas lies on whole pixels of the screen, neither scaled
  /// nor turned, so that [pixelRatio] tells which pixels a rect touches. The
  /// painter says so before each `draw()`; without one there is no telling.
  bool get liesOnScreenPixels => _liesOnScreenPixels;
  bool _liesOnScreenPixels = false;
  set liesOnScreenPixels(bool value) {
    _liesOnScreenPixels = value;
    _isFrameForMarks = null;
    _clipsSeen = 0;
  }

  /// Whether a frame that joins the trail is stored with the very pixels it
  /// has on the screen, so that what holds for those holds for the trail as
  /// well. The painter says so along with [liesOnScreenPixels].
  bool trailKeepsScreenPixels = false;

  // ── Pending points (auto-batched via drawRawPoints/PointMode.points) ──
  Float32List _pointBuffer = Float32List(0);
  int _pointCount = 0;
  Paint? _pendingPointPaint;
  Flut5ShadowSpec? _pendingPointShadow;
  final List<_OpenCoordBatch> _openPointBatches = [];
  final Map<Paint, int> _openPointBatchOfPaint = Map.identity();
  final Flut5OverlapIndex _laterPointBoxes = Flut5OverlapIndex();
  int _pointBoxFiledCount = 0;

  final Flut5JoinTally _pointJoinTally = Flut5JoinTally();
  int _restingPointPaintChanges = 0;

  // ── Pending lines (auto-batched via drawRawPoints/PointMode.lines) ────
  Float32List _lineBuffer = Float32List(0);
  int _lineCount = 0;
  Paint? _pendingLinePaint;
  Flut5ShadowSpec? _pendingLineShadow;

  /// Whether the pending lines are rects ([_appendRectAsLine]).
  bool _pendingLineIsRects = false;
  final List<_OpenCoordBatch> _openLineBatches = [];
  final Map<Paint, int> _openLineBatchOfPaint = Map.identity();
  final Flut5OverlapIndex _laterLineBoxes = Flut5OverlapIndex();
  int _lineBoxFiledCount = 0;

  final Flut5JoinTally _lineJoinTally = Flut5JoinTally();
  int _restingLinePaintChanges = 0;

  // How many point (or line) batches stay open behind the newest one before
  // all of them are drawn and batching starts afresh: [_leastOpenCoordBatches]
  // or [_openCoordBatchesPerPaint] for every paint that has a batch open,
  // whichever is more.
  //
  // Drawing them all is what a sketch of a few colours whose lines cross a
  // lot is best served by: what is drawn no longer stands between a new line
  // and its colour's batch. A sketch that goes through dozens of colours and
  // weights in turn needs room for all of them instead, or every colour's
  // batch is closed each time the limit comes up (measured: 20,000 points
  // in 96 styles took 12,300 calls with room for 64, and 2,200 with room
  // for four per style).
  static const int _leastOpenCoordBatches = 64;
  static const int _openCoordBatchesPerPaint = 4;

  // ── Pending dynamic text (coalesced into drawRawAtlas batches) ────────
  //
  // Text waits to draw on top of the shape batches still open, so a sketch
  // that labels its shapes draws all the shapes and then all the labels. A
  // shape drawn after a label goes under it, so it only joins while it keeps
  // clear of every label queued so far ([_keepShapesBeneathText]).
  List<Flut5TextDynamicEntry> _pendingTextEntries = [];

  /// The blend mode all of [_pendingTextEntries] are drawn in.
  BlendMode _pendingTextMode = BlendMode.srcOver;
  final Flut5OverlapIndex _pendingTextBoxes = Flut5OverlapIndex();
  int _textBoxesFiled = 0;

  /// Whether text has been queued since the newest shape batch last grew.
  bool _textCrossedShapes = false;

  // Labels packed so close that most shapes land on the label before them
  // share few batches, and checking costs a layout lookup per label. So each
  // such shape counts against them, and one that keeps clear, saving a draw
  // call, takes [_clearCrossingCredit] off. Past
  // [_fruitlessTextCrossingsLimit], text and shapes draw strictly in turn
  // for the next [_restingTextCrossingCount] shapes. The counts carry over
  // from frame to frame, like [_fruitlessOpenings].
  int _fruitlessTextCrossings = 0;
  int _restingTextCrossings = 0;
  static const int _fruitlessTextCrossingsLimit = 32;
  static const int _clearCrossingCredit = 4;
  static const int _restingTextCrossingCount = 1024;

  // ── Per-frame TypedData arenas & batch pools ──────────────────────────
  // Sliced via sublistView; the queue drops its reference on clear() so items
  // retained past a frame remain immutable.
  Float32List? _frameArena;
  int _frameArenaOffset = 0;
  int _frameArenaTotal = 0;
  int _lastFrameArenaFloats = 0;

  Int32List? _intFrameArena;
  int _intFrameArenaOffset = 0;
  int _intFrameArenaTotal = 0;
  int _lastIntFrameArena = 0;

  static const int _maxPooledCoordBatches = 64;
  static const int _maxPooledImageBatches = 512;
  final List<_OpenCoordBatch> _coordBatchPool = [];
  final List<_OpenImageBatch> _imageBatchPool = [];

  _OpenCoordBatch _takeCoordBatch(Paint paint, Flut5ShadowSpec? shadow) {
    if (_coordBatchPool.isNotEmpty) {
      return _coordBatchPool.removeLast()..reset(paint, shadow);
    }
    return _OpenCoordBatch()..reset(paint, shadow);
  }

  void _releaseCoordBatches(List<_OpenCoordBatch> batches) {
    for (final batch in batches) {
      batch.clearRefs();
      if (_coordBatchPool.length < _maxPooledCoordBatches) {
        _coordBatchPool.add(batch);
      }
    }
    batches.clear();
  }

  _OpenImageBatch _takeImageBatch({
    required ui.Image image,
    required BlendMode blendMode,
    required FilterQuality filterQuality,
    required Rect firstSrc,
    required Rect firstDst,
    required _FoldTransform? firstFold,
    required Color? firstTint,
    required double minX,
    required double minY,
    required double maxX,
    required double maxY,
    required bool hasRotation,
  }) {
    if (_imageBatchPool.isNotEmpty) {
      return _imageBatchPool.removeLast()..reset(
        image: image,
        blendMode: blendMode,
        filterQuality: filterQuality,
        firstSrc: firstSrc,
        firstDst: firstDst,
        firstFold: firstFold,
        firstTint: firstTint,
        minX: minX,
        minY: minY,
        maxX: maxX,
        maxY: maxY,
        hasRotation: hasRotation,
      );
    }
    return _OpenImageBatch()..reset(
      image: image,
      blendMode: blendMode,
      filterQuality: filterQuality,
      firstSrc: firstSrc,
      firstDst: firstDst,
      firstFold: firstFold,
      firstTint: firstTint,
      minX: minX,
      minY: minY,
      maxX: maxX,
      maxY: maxY,
      hasRotation: hasRotation,
    );
  }

  void _releaseImageBatches(List<_OpenImageBatch> batches) {
    for (final batch in batches) {
      batch.clearRefs();
      if (_imageBatchPool.length < _maxPooledImageBatches) {
        _imageBatchPool.add(batch);
      }
    }
    batches.clear();
  }

  Float32List _allocArenaCopy(Float32List src, int length) {
    var arena = _frameArena;
    if (arena == null || _frameArenaOffset + length > arena.length) {
      var cap = _lastFrameArenaFloats;
      if (cap < 256) cap = 256;
      if (cap > 65536) cap = 65536;
      if (length > cap) cap = length;
      arena = _frameArena = Float32List(cap);
      _frameArenaOffset = 0;
    }
    final start = _frameArenaOffset;
    final end = start + length;
    arena.setRange(start, end, src);
    _frameArenaOffset = end;
    _frameArenaTotal += length;
    return Float32List.sublistView(arena, start, end);
  }

  Int32List _allocIntArenaCopy(Int32List src, int length) {
    var arena = _intFrameArena;
    if (arena == null || _intFrameArenaOffset + length > arena.length) {
      var cap = _lastIntFrameArena;
      if (cap < 64) cap = 64;
      if (cap > 16384) cap = 16384;
      if (length > cap) cap = length;
      arena = _intFrameArena = Int32List(cap);
      _intFrameArenaOffset = 0;
    }
    final start = _intFrameArenaOffset;
    final end = start + length;
    arena.setRange(start, end, src);
    _intFrameArenaOffset = end;
    _intFrameArenaTotal += length;
    return Int32List.sublistView(arena, start, end);
  }

  // ── Pending shape path (rects, ovals, arcs merged into one Path) ──────
  Path? _pendingShapePath;
  Paint? _pendingShapeFill;
  Paint? _pendingShapeStroke;
  bool _pendingShapeHasContent = false;
  Flut5ShadowSpec? _pendingShapeShadow;

  /// How a soft shadow blurs the batch, for as long as it is a single shape
  /// this depends on which — see [Flut5SoftFill]. Several in one path blur
  /// right the way they are. Only kept under a shadow.
  Flut5SoftFill? _pendingSoft;

  /// Whether the shape just added opened a batch that a soft shadow blurs, so
  /// that [_pendingSoft] is up to it.
  bool _opensSoftBatch = false;

  // One path is not the same as its shapes drawn one by one where they
  // overlap: it paints every fill and then every stroke, so an earlier outline
  // would show through a later shape ([_stacks]), and it fills by winding, so
  // a counter-clockwise shape would punch a hole in a clockwise one. Batches
  // that can show either keep their shapes' boxes here ([_pendingShapeTracked])
  // and close as soon as a new shape lands where that would happen.
  final Flut5OverlapIndex _pendingShapeBoxes = Flut5OverlapIndex();
  bool _pendingShapeTracked = false;

  // ── Rect batches kept across frames ───────────────────────────────────
  //
  // A `beginBatch()` batch of plain rects keeps its geometry here, by its
  // place among this frame's batches, so the same rects next frame reuse the
  // same paths — see [Flut5RectBatchGeometry]. [clear] starts the count over
  // and lets go of slots this frame didn't reach.
  final List<Flut5RectBatchGeometry> _rectBatches = [];
  int _rectBatchCount = 0;
  final Flut5RectOutline _rectOutline = Flut5RectOutline();

  /// Batches past this many in one frame aren't kept, so a test or a sketch
  /// batching without ever clearing the queue can't grow the cache.
  static const int _maxKeptRectBatches = 64;

  /// The geometry of a batch of the [length] doubles in [rects] (left, top,
  /// width, height per rect): last frame's, when this frame's batch in the
  /// same place draws the same rects. With [outline], also the merged lines
  /// of the rects' edges, when merging pays.
  Flut5RectBatchGeometry rectBatchGeometry(
    Float64List rects,
    int length, {
    required bool outline,
  }) {
    final slot = _rectBatchCount++;
    var geometry = slot < _rectBatches.length ? _rectBatches[slot] : null;
    if (geometry == null || !geometry.matches(rects, length)) {
      geometry = Flut5RectBatchGeometry.of(rects, length);
      if (slot < _rectBatches.length) {
        _rectBatches[slot] = geometry;
      } else if (slot < _maxKeptRectBatches) {
        _rectBatches.add(geometry);
      }
    }
    if (outline) geometry.buildOutline(_rectOutline);
    return geometry;
  }

  // ── Rect runs ─────────────────────────────────────────────────────────
  //
  // While every shape in the newest batch is a plain rect (no corner radii,
  // no folded scale or rotation), the rects are kept here as numbers rather
  // than added to its path. A long run closes as the kept geometry of
  // [rectBatchGeometry] — the same paths as last frame when the same rects
  // were drawn, and on Impeller a stroke drawn as the merged lines of the
  // rects' edges ([RectOutlineRenderItem]). A short run, or one another
  // shape joins, goes into the path in order, exactly as before.

  /// True while the newest batch holds only kept rects.
  bool _rectRunOpen = false;
  Float64List _rectRun = Float64List(256);

  /// Doubles used in [_rectRun]: left, top, right, bottom per rect.
  int _rectRunLength = 0;

  /// Runs shorter than this many rects go into the batch path as before: a
  /// sketch of many colours closes thousands of one-rect batches a frame,
  /// and keeping geometry for each would cost more than it saves.
  static const int _minKeptRectRun = 16;

  /// Whether the canvas sits upright on screen — see
  /// `Flut5Engine.screenUpright`, which sets it.
  bool screenUpright = true;

  // ── Circle runs (Skia only) ───────────────────────────────────────────
  //
  // While every shape in the newest batch is a filled, anti-aliased,
  // unshadowed circle of one radius, the circles are not added to its path:
  // their centres are kept here instead, and the batch is queued as one
  // [CircleRunRenderItem] — round points, which Skia draws exactly as it
  // draws each circle alone, for a fraction of a path's cost. The first
  // shape that breaks the run has the kept circles added to the path, in
  // order, and the batch carries on exactly as it would have.

  /// Whether this backend draws a round point the way it draws a circle —
  /// true on Skia, false on Impeller. See [CircleRunRenderItem].
  static final bool _skiaCircles = !Flut5Renderer.isImpeller;

  /// Forces circle runs on or off regardless of backend, or restores
  /// detection with `null`. Test seam: `flutter test` runs Skia unless
  /// `--enable-impeller` is passed.
  @visibleForTesting
  static bool? debugCirclesAsPoints;

  static bool get _circlesAsPoints => debugCirclesAsPoints ?? _skiaCircles;

  /// Whether shapes batch by the web's rules — see [_drawnAlone] and
  /// [_joinsFillRun].
  ///
  /// On the web (CanvasKit and skwasm) a merged path costs by its bounds as
  /// well as its shapes: without multisampling, Skia draws an anti-aliased
  /// path of many contours by rasterizing a coverage mask of its whole bounds
  /// on the CPU. That is 1 ms or more for ten shapes spread over a canvas of
  /// 2560×1426 pixels, and 2 to 6 µs for each further one, while shapes drawn
  /// one by one go to its GPU ops, which batch them itself. Measured on
  /// CanvasKit, build + raster:
  ///
  /// | scene | merged | web rules |
  /// |---|---|---|
  /// | 3000 circles, fill + stroke | 90 ms | 12 ms |
  /// | 3000 circles / rects, stroke only | 35 / 18 ms | 6 / 6 ms |
  /// | 3000 translucent squares | 41 ms | 6.4 ms |
  /// | 3000 squares in 8 colours, random order | 76 ms | 19 ms |
  /// | 5000 squares / turned bars, one colour | 12 / 30 ms | 4 / 5 ms |
  /// | 5000 circles of many sizes, one colour | 30 ms | 9 ms |
  /// | 1000 triangles, one colour | 7.2 ms | 4.3 ms |
  ///
  /// Every shape the rules take out of a batch draws the way it draws alone,
  /// which on Skia is also the closer picture. What still merges are opaque
  /// shapes of one colour that only look right together
  /// ([Flut5FillRun.findStructures]), and those that are dearer by themselves:
  /// curves, polygons of more than nine corners, shapes of many contours, and
  /// the parts of small figures ([Flut5FillRun.mergeIfSmall]).
  static bool get _webBatching => debugWebBatching ?? kIsWeb;

  /// Forces the web batching rules on or off regardless of platform, or
  /// restores detection with `null`. Test seam.
  @visibleForTesting
  static bool? debugWebBatching;

  /// Whether a path is given a polygon in one call rather than corner by
  /// corner. The outline is the same either way.
  ///
  /// On the web every call on a path crosses into Skia's WebAssembly module,
  /// so one call is cheaper from three corners up: 2,000 shapes of 16 corners
  /// take 5.0 ms to record on CanvasKit instead of 8.1. Natively a call costs
  /// next to nothing and the list of corners is the dearer part.
  static bool get addsWholePolygons => debugWebBatching ?? kIsWeb;

  /// True while the newest batch holds only kept circles, none of them in
  /// its path yet.
  bool _circleRunOpen = false;
  double _circleRunRadius = 0;
  Float64List _circleRun = Float64List(256);

  /// Doubles used in [_circleRun], two per circle.
  int _circleRunLength = 0;
  Float32List _circleRunScratch = Float32List(0);

  // One-entry memo for [_circleRunPaint]: point paints are immutable once
  // queued, so the same fill at the same radius can share one.
  Paint? _circleRunPaintFill;
  double _circleRunPaintRadius = -1;
  Paint? _circleRunPaintMemo;
  Paint? _stacksFill;
  Paint? _stacksStroke;
  bool _stacksResult = false;

  // ── Shape meshes (web only) ───────────────────────────────────────────
  //
  // Shapes that share no paint need a canvas call each, however they are
  // batched, and that is what most frames in a browser spend their time on.
  // So when the queue is drawn there, neighbouring items that are simple
  // shapes go out as one mesh, still in their order — see [Flut5ShapeMesh].

  late final Flut5MeshReplay _meshReplay = Flut5MeshReplay(_passes);

  /// The first [n] poly scratch points, moved by the fold, for a mesh.
  Float32List? _polyForMesh(int n) {
    if (!_usesCorners || n > Flut5ShapeMesh.mostCorners) return null;
    final corners = Float32List(2 * n);
    for (var i = 0; i < n; i++) {
      corners[2 * i] = _polyXs[i] + _foldDx;
      corners[2 * i + 1] = _polyYs[i] + _foldDy;
    }
    return corners;
  }

  /// Whether anything goes by the corners of a polygon: a mesh, or the search
  /// for a stamp.
  bool get _usesCorners => Flut5ShapeMesh.isUsed || _fillSigma > 0;

  /// The first [count] corners of [corners], moved by [off], for a mesh.
  Float32List? _cornersForMesh(List<double> corners, int count, Offset off) {
    if (!_usesCorners || count < 3 || count > Flut5ShapeMesh.mostCorners) {
      return null;
    }
    final moved = Float32List(2 * count);
    for (var i = 0; i < moved.length; i += 2) {
      moved[i] = corners[i] + off.dx;
      moved[i + 1] = corners[i + 1] + off.dy;
    }
    return moved;
  }

  /// Whether the frame can be drawn with meshes. Their edges are made for the
  /// pixels of the screen, so it must not be shown on others.
  bool get _drawsMeshes =>
      Flut5ShapeMesh.isUsed &&
      Flut5ShapeMesh.canDraw &&
      _showsOnScreenPixelsOnly;

  // ── Fill runs (web only) ──────────────────────────────────────────────
  //
  // Shapes with just a plain fill are kept out of the shape batch's path here
  // and drawn one by one, many of them in one canvas call — see
  // [Flut5FillRun]. The run is part of the newest shape batch: shapes of the
  // same paint that need a path join that batch's path as ever, and both are
  // queued together when the batch closes.
  final Flut5FillRun _fillRun = Flut5FillRun();

  /// Corners of the polygon being added to [_fillRun].
  final Float64List _runCorners = Float64List(Flut5FillRun.mostCorners * 2);

  /// The paint of the open fill run, `null` when none is open.
  Paint? _fillRunFill;

  /// Box of the shapes in the batch's path that a fill run may have to keep
  /// with — [Rect.largest] once one of them came without a box.
  Rect? _pathBox;

  // ── Open colour batches ───────────────────────────────────────────────
  //
  // A sketch that gives every particle one of a few colours changes paint
  // with nearly every shape, and closing the batch each time leaves one draw
  // call per shape. So the batch being left stays open instead, and a later
  // shape of its colour goes back into it — as long as that shape keeps
  // clear of everything drawn since, in the batches opened after it. Two
  // shapes that share no pixel look the same in either order, so the frame
  // is unchanged; one that does touch a later shape opens a new batch on
  // top, exactly as before.
  //
  // [_openBatches] holds the batches left open, oldest first, and the
  // `_pendingShape*` fields above are the newest. All of them are plain:
  // opaque, and with nothing to keep off within the batch (no stacking
  // outline, no backwards winding). Anything else closes them all first.
  //
  // Going back into an older batch merges a shape with shapes it did not
  // follow directly, which it would not have shared a path with before.
  // That is invisible for straight-edged shapes and arcs: on Impeller they
  // rasterize the same in a path of their own as in one shared with others
  // (measured identical). Circles, ellipses and rounded rects do not — in a
  // path of their own the canvas draws them with its renderer for that
  // shape, whose edge anti-aliasing differs from a path's by up to a
  // quarter of full scale on edge pixels. So unless
  // [_reordersShapesWithOwnRenderer] is on, they batch exactly as before:
  // with the shapes of their paint drawn right before and after them, and a
  // batch holding one closes at the next change of paint.
  final List<PathRenderItem> _openBatches = [];

  /// Whether the newest batch may have corners under 90 degrees.
  bool _pendingHasSharpCorners = true;

  /// Whether circles, ellipses and rounded rects take part in the open
  /// colour batches too. That would give every one of them in a sketch of
  /// many colours the path-rendered edges they already have in a sketch of
  /// one colour, in place of the canvas's own circle and rounded-rect edges
  /// they keep while each is alone in its batch.
  static const bool _reordersShapesWithOwnRenderer = false;

  /// Where in [_openBatches] the newest batch drawing with a paint is, by
  /// the fill if it has one, else the stroke.
  final Map<Paint, int> _openBatchOfPaint = Map.identity();

  /// The boxes of every shape in an open batch after the first, each grown
  /// as in [_keepsApart] and filed under its batch's place among the open
  /// ones. The first batch needs none: nothing is ever drawn before it.
  final Flut5OverlapIndex _laterShapeBoxes = Flut5OverlapIndex();

  /// Boxes of the newest batch's shapes, four doubles each, not yet filed
  /// in [_laterShapeBoxes]. Filing waits for the next change of colour, so
  /// a long run of one colour pays only for writing them down.
  Float64List _newestShapeBoxes = Float64List(64);
  int _newestShapeBoxCount = 0;

  /// Whether the newest batch may stay open when another colour starts: it
  /// is plain, every shape in it has its box on record, and all of them
  /// merge exactly (see [_beginShape]).
  bool _newestStaysOpen = false;

  /// How many batches stay open behind the newest. One more closes them
  /// all, and the count starts over.
  static const int _mostOpenBatches = 256;

  // A sketch whose every shape has a colour of its own gains nothing from
  // open batches and pays for keeping them (measured: a third more time
  // queueing each shape). So once [_fruitlessOpeningsLimit] batches have
  // been opened in a row without a shape ever going back into one — as many
  // as stay open, so a palette that fits never gets there — paint changes
  // close the batch, as they used to, for the next
  // [_restingPaintChangeCount] changes. The counts carry over from frame to
  // frame: a sketch draws much the same every frame.
  int _fruitlessOpenings = 0;
  int _restingPaintChanges = 0;
  static const int _fruitlessOpeningsLimit = _mostOpenBatches;
  static const int _restingPaintChangeCount = 2048;

  /// Whether shapes may be drawn in another order than the sketch's where
  /// they keep clear of each other. Not under a shadow, on a canvas carrying
  /// a materialized scale or in a pixelate scope, for the reasons given in
  /// [_batchesApart].
  bool get _mayReorderShapes =>
      _activeShadow == null && !_canvasLinear && _pixelateScopes == 0;

  // ── Marks (web only) ──────────────────────────────────────────────────
  //
  // Where a frame is drawn with meshes, a plain point, line, rect, circle or
  // ellipse needs neither a paint nor an item: it goes into [_marks] as numbers,
  // in the order it is drawn. Everything else waits for the marks before it:
  // whatever flushes the points flushes them first. Only an open fill run may
  // wait together with them, and is drawn after them.
  //
  // Opaque shapes of one colour that follow each other are left to the fill run,
  // which knows when they have to share a path. So a shape is only a mark if the
  // one before it has another colour. If the next one turns out to have the
  // same, the mark is taken back and goes into the run with it.

  final Flut5MarkList _marks = Flut5MarkList();
  BlendMode _marksMode = BlendMode.srcOver;

  /// The colour of the shape drawn last, if that was an opaque fill without an
  /// outline: the newest mark, or the open fill run. Otherwise -1.
  int _lastFillArgb = -1;

  // Turned ellipses and cards filled in this frame that became marks, and how
  // many of them the next shape had to take back. The body of a fish and its
  // fin are of one colour: that they share a path is worth more, and trying
  // costs more than it brings.
  int _turnedFills = 0;
  int _turnedFillsTakenBack = 0;
  static const int _turnedFillsToTry = 16;

  /// Whether a turned ellipse or card becomes a mark. A scope around them knows
  /// only the upright ones.
  bool _takesTurned(int fill, int stroke) =>
      _scopes.isEmpty &&
      (stroke != 0 ||
          fill < 0xFF000000 ||
          _turnedFills < _turnedFillsToTry ||
          2 * _turnedFillsTakenBack <= _turnedFills);

  /// Whether this frame takes marks, `null` until someone asks.
  bool? _isFrameForMarks;

  bool _findIfFrameIsForMarks() => _isFrameForMarks =
      Flut5ShapeMesh.isUsed &&
      _liesOnScreenPixels &&
      (_meshReplay.usesMeshes ||
          _stretchedLastFrame && _meshReplay.countsNextFrame);

  // Whether a scale that marks could have taken went to the canvas, in this
  // frame and the last. No mesh takes much of what is drawn with it then, and
  // where that is most of a sketch, meshes rest. A frame that counts if they
  // still should has to have the scale folded, or it would never find out.
  bool _stretchesCanvas = false;
  bool _stretchedLastFrame = false;

  /// Whether [markCircle] and its like may be asked: nothing is set that goes
  /// beyond a plain colour.
  bool get takesMarks =>
      (_isFrameForMarks ?? _findIfFrameIsForMarks()) &&
      _activeShadow == null &&
      _blurLayer == null &&
      _dashPattern == null &&
      _clipRecordingPath == null &&
      !_canvasLinear &&
      _chunkWidth == 0 &&
      _pendingTextEntries.isEmpty &&
      (_blendMode == BlendMode.srcOver ||
          _blendMode == BlendMode.plus ||
          _blendMode == BlendMode.screen ||
          _blendMode == BlendMode.multiply && _meshReplay.multiplies);

  /// The fewest pixels in a logical one that a scope around what is drawn next
  /// may have. The replay decides if it does, so what is left to the marks must
  /// fit the pixels of the screen as well.
  double _scopeRatio = double.infinity;
  double get _leastRatio => _scopeRatio < pixelRatio ? _scopeRatio : pixelRatio;

  /// The same without the neon groups around it: only their light may have
  /// fewer pixels, not the tubes.
  double _tubeRatio = double.infinity;

  // Larger shapes, in device pixels, have triangles of another kind, and
  // smaller ones are worked out pixel by pixel. They stay items.
  static const double _smallestMark = 0.5001;
  static const double _largestMark = 255;

  /// Whether nothing speaks against a mark filled with [fill], a colour as ARGB,
  /// or 0 for none.
  bool _isMark(int fill, int stroke) =>
      stroke != 0 || fill != _lastFillArgb || fill < 0xFF000000;

  void _noteFill(int fill, int stroke) => _lastFillArgb =
      stroke == 0 && fill >= 0xFF000000 && _blendMode == BlendMode.srcOver
      ? fill
      : -1;

  /// Whether the marks are points. In a neon group those don't mix with others:
  /// circles are drawn with the fill, and look the same.
  bool _marksArePoints = false;

  void _startMark({bool isPoint = false}) {
    if (_pendingShapeHasContent ||
        _pendingPointPaint != null ||
        _pendingLinePaint != null ||
        _atlasCount != 0 ||
        _openImageBatches.isNotEmpty) {
      _flushShapes(keepsPointsOpen: true, keepsLinesOpen: true);
      if (_holdsPointsOrLines) {
        _flushPoints();
        _flushLines();
      }
      _flushImages();
    }
    final arePoints = isPoint && _neonGroups > 0;
    if (_marksMode != _blendMode ||
        _marks.isFull ||
        _marksArePoints != arePoints) {
      _flushMarks();
      _marksMode = _blendMode;
      _marksArePoints = arePoints;
    }
  }

  void _flushMarks() {
    if (_marks.isEmpty) return;
    _lastFillArgb = -1;
    _items.add(_marks.take(_marksMode, holdsPoints: _marksArePoints));
  }

  // Each of these draws a shape as a mark and returns `true`, or returns `false`
  // if it has to go the way of the others. Colours are 32-bit numbers, 0 for
  // none. Only to be called if [takesMarks].

  bool markPoint(double x, double y, int color, double weight) {
    if (_foldIsUneven) return false;
    final radius = weight / 2 * _foldScale;
    if (!(radius * _leastRatio >= _smallestMark &&
        radius * pixelRatio <= _largestMark)) {
      return false;
    }
    final px = _foldX(x, y), py = _foldY(x, y);
    if ((px + py) * 0 != 0) return false;
    _startMark(isPoint: true);
    _lastFillArgb = -1;
    _marks.addDot(px, py, radius, color);
    return true;
  }

  bool markLine(
    double x1,
    double y1,
    double x2,
    double y2,
    int color,
    double weight,
    StrokeCap cap,
  ) {
    if (_foldIsUneven) return false;
    final width = weight * _foldScale;
    final ax = _foldX(x1, y1), ay = _foldY(x1, y1);
    final bx = _foldX(x2, y2), by = _foldY(x2, y2);
    final alongX = bx - ax, alongY = by - ay, least = _leastRatio;
    final length = alongX * alongX + alongY * alongY;
    if (!(length * least * least > 1 &&
            length * pixelRatio * pixelRatio < _longestLine * _longestLine) ||
        !(width > 0 && width * pixelRatio <= 2 * _largestMark)) {
      return false;
    }
    _startMark();
    _lastFillArgb = -1;
    _marks.addWide(
      Flut5MarkList.line + cap.index,
      ax,
      ay,
      bx,
      by,
      width,
      color,
    );
    return true;
  }

  static const double _longestLine = 16000;

  bool markCircle(
    double x,
    double y,
    double radius,
    int fill,
    int stroke,
    double weight,
  ) {
    if (!_isMark(fill, stroke)) return false;
    if (_foldIsUneven) {
      return stroke == 0 && _markOval(x, y, radius, radius, fill, 0, 0);
    }
    radius *= _foldScale;
    final width = stroke == 0 ? 0.0 : weight * _foldScale;
    final least = stroke == 0 ? _smallestMark : 1.0;
    if (!((radius - width / 2) * _leastRatio >= least &&
        (radius + width / 2) * pixelRatio <= _largestMark)) {
      return false;
    }
    if (stroke != 0 && !(width > 0)) return false;
    final px = _foldX(x, y), py = _foldY(x, y);
    if ((px + py) * 0 != 0) return false;
    _startMark();
    _noteFill(fill, stroke);
    if (fill != 0) _marks.addDot(px, py, radius, fill);
    if (stroke != 0) _marks.addRing(px, py, radius, width, stroke);
    return true;
  }

  bool markRect(
    double x,
    double y,
    double width,
    double height,
    int fill,
    int stroke,
    double weight,
  ) {
    if (!_isMark(fill, stroke)) return false;
    if (_foldHasLinear) {
      return _markTurnedRect(x, y, width, height, fill, stroke, weight);
    }
    // What is left inside the outline.
    final pixel = 1 / _leastRatio;
    final least = stroke == 0 ? pixel : pixel * 1.001 + math.max(weight, pixel);
    if (!(width >= least && height >= least) ||
        !((width + height) * pixelRatio <= _longestLine) ||
        stroke != 0 && !(weight > 0)) {
      return false;
    }
    final left = x + _foldDx, top = y + _foldDy;
    if ((left + top) * 0 != 0) return false;
    _startMark();
    _noteFill(fill, stroke);
    final right = left + width, bottom = top + height;
    if (fill != 0) {
      _marks.addFilled(Flut5MarkList.box, left, top, right, bottom, fill);
    }
    if (stroke != 0) {
      _marks.addWide(
        Flut5MarkList.frame,
        left,
        top,
        right,
        bottom,
        weight,
        stroke,
      );
    }
    return true;
  }

  bool _markTurnedRect(
    double x,
    double y,
    double width,
    double height,
    int fill,
    int stroke,
    double weight,
  ) {
    if (stroke != 0 && _foldIsUneven) return false;
    final scale = _foldScale, pixel = 1 / _leastRatio, outline = weight * scale;
    final scaleY = scale * _foldRatio.abs();
    final least = stroke == 0
        ? pixel
        : pixel * 1.001 + math.max(outline, pixel);
    if (!(width * scale >= least && height * scaleY >= least) ||
        !((width * scale + height * scaleY) * pixelRatio <= _longestLine) ||
        stroke != 0 && !(outline > 0)) {
      return false;
    }
    final halfWidth = width / 2, halfHeight = height * scaleY / 2;
    final middleX = x + halfWidth, middleY = y + height / 2;
    final px = _foldX(middleX, middleY), py = _foldY(middleX, middleY);
    if ((px + py) * 0 != 0) return false;
    final sideX = _foldA * halfWidth, sideY = _foldB * halfWidth;
    _startMark();
    _noteFill(fill, stroke);
    const box = Flut5MarkList.turnedBox, frame = Flut5MarkList.turnedFrame;
    if (fill != 0) {
      _marks.addFive(box, px, py, sideX, sideY, halfHeight, 0, fill);
    }
    if (stroke != 0) {
      _marks.addFive(frame, px, py, sideX, sideY, halfHeight, outline, stroke);
    }
    return true;
  }

  bool markTriangle(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
    int fill,
    int stroke,
    double weight,
  ) {
    if (stroke != 0 && _foldIsUneven) return false;
    if (!_isMark(fill, stroke)) return false;
    final ax = _foldX(x1, y1), ay = _foldY(x1, y1);
    final bx = _foldX(x2, y2), by = _foldY(x2, y2);
    final cx = _foldX(x3, y3), cy = _foldY(x3, y3);
    final abX = bx - ax, abY = by - ay, acX = cx - ax, acY = cy - ay;
    final bcX = cx - bx, bcY = cy - by;
    final sideA = math.sqrt(bcX * bcX + bcY * bcY);
    final sideB = math.sqrt(acX * acX + acY * acY);
    final sideC = math.sqrt(abX * abX + abY * abY);
    // An outline is cut off at corners with a larger cosine than this.
    const most = 0.874;
    if (!(abX * acX + abY * acY <= most * sideB * sideC &&
        -abX * bcX - abY * bcY <= most * sideA * sideC &&
        acX * bcX + acY * bcY <= most * sideA * sideB)) {
      return false;
    }
    final around = sideA + sideB + sideC, pixel = 1 / _leastRatio;
    final radius = (abX * acY - abY * acX).abs() / around;
    final outline = stroke == 0 ? 0.0 : weight * _foldScale;
    final reach = (stroke == 0 ? pixel : pixel + math.max(outline, pixel)) / 2;
    if (!(radius >= reach * 1.001 && around * pixelRatio <= _longestLine) ||
        stroke != 0 && !(outline > 0)) {
      return false;
    }
    _startMark();
    _noteFill(fill, stroke);
    if (fill != 0) _marks.addTriangle(ax, ay, bx, by, cx, cy, 0, fill);
    if (stroke != 0) {
      _marks.addTriangle(ax, ay, bx, by, cx, cy, outline, stroke);
    }
    return true;
  }

  static final Float64List _markCorners = Float64List(6);

  /// A rect whose corners are all rounded by [radius].
  bool markCard(
    double x,
    double y,
    double width,
    double height,
    double radius,
    int fill,
    int stroke,
    double weight,
  ) {
    if (_foldIsUneven || !_isMark(fill, stroke)) return false;
    final scale = _foldScale;
    final halfWidth = width * scale / 2, halfHeight = height * scale / 2;
    final outline = stroke == 0 ? 0.0 : weight * scale;
    radius = math.min(radius * scale, math.min(halfWidth, halfHeight));
    final pixel = 1 / _leastRatio;
    // How round the outline still is on its inner side.
    final inner = stroke == 0 ? radius : radius - math.max(outline, pixel) / 2;
    if (!(inner >= pixel * 1.001 && radius * pixelRatio <= _largestMark) ||
        !(2 * (halfWidth + halfHeight) * pixelRatio <= _longestLine) ||
        stroke != 0 && !(outline > 0)) {
      return false;
    }
    final isTurned = _foldB != 0;
    if (isTurned && !_takesTurned(fill, stroke)) return false;
    if (isTurned &&
        stroke != 0 &&
        !(outline * pixelRatio <= _widestTurnedOutline &&
            (radius + outline / 2) * pixelRatio <= _largestTurnedOutline)) {
      return false;
    }
    final middleX = x + width / 2, middleY = y + height / 2;
    final px = _foldX(middleX, middleY), py = _foldY(middleX, middleY);
    if ((px + py) * 0 != 0) return false;
    _startMark();
    _noteFill(fill, stroke);
    if (isTurned) {
      if (fill >= 0xFF000000 && stroke == 0) _turnedFills++;
      final sideX = _foldA * width / 2, sideY = _foldB * width / 2;
      if (fill != 0) {
        _marks.addTurnedCard(px, py, sideX, sideY, halfHeight, radius, 0, fill);
      }
      if (stroke != 0) {
        _marks.addTurnedCard(
          px,
          py,
          sideX,
          sideY,
          halfHeight,
          radius,
          outline,
          stroke,
        );
      }
      return true;
    }
    final isMoved = !_foldHasLinear;
    final left = isMoved ? x + _foldDx : px - halfWidth;
    final top = isMoved ? y + _foldDy : py - halfHeight;
    final right = left + 2 * halfWidth, bottom = top + 2 * halfHeight;
    const card = Flut5MarkList.card, frame = Flut5MarkList.cardFrame;
    if (fill != 0) {
      _marks.addFive(card, left, top, right, bottom, radius, 0, fill);
    }
    if (stroke != 0) {
      _marks.addFive(frame, left, top, right, bottom, radius, outline, stroke);
    }
    return true;
  }

  /// The widest outline of a card and the largest radius around it that can be
  /// turned, in device pixels: others are traced as contours.
  static const double _widestTurnedOutline = 3.99;
  static const double _largestTurnedOutline = 63;

  bool markEllipse(
    double x,
    double y,
    double width,
    double height,
    int fill,
    int stroke,
    double weight,
  ) {
    if (width == height && !_foldIsUneven) {
      return stroke != 0 && markCircle(x, y, width / 2, fill, stroke, weight);
    }
    return _isMark(fill, stroke) &&
        (stroke == 0 || !_foldIsUneven) &&
        _markOval(x, y, width / 2, height / 2, fill, stroke, weight);
  }

  bool _markOval(
    double x,
    double y,
    double radiusX,
    double radiusY,
    int fill,
    int stroke,
    double weight,
  ) {
    final scale = _foldScale;
    final outline = stroke == 0 ? 0.0 : weight * scale;
    final halfWidth = radiusX * scale;
    final halfHeight = radiusY * scale * _foldRatio.abs();
    final long = math.max(halfWidth, halfHeight),
        short = math.min(halfWidth, halfHeight);
    // The ends of a thin one bend too sharply for a single band.
    final room = stroke == 0 ? 1.0 : 0.5;
    final isTurned = _foldB != 0;
    if (!((short * short / long - outline / 2) * _leastRatio >= room) ||
        !((long + outline) * pixelRatio <= _largestMark) ||
        isTurned && fill != 0 && !(long * pixelRatio <= _largestTurnedOval) ||
        stroke != 0 && !(outline * _leastRatio >= 1)) {
      return false;
    }
    if (isTurned && !_takesTurned(fill, stroke)) return false;
    final px = _foldX(x, y), py = _foldY(x, y);
    if ((px + py) * 0 != 0) return false;
    _startMark();
    _noteFill(fill, stroke);
    if (isTurned) {
      if (fill >= 0xFF000000 && stroke == 0) _turnedFills++;
      const oval = Flut5MarkList.turnedOval, hoop = Flut5MarkList.turnedHoop;
      final sideX = _foldA * radiusX, sideY = _foldB * radiusX;
      if (fill != 0) {
        _marks.addFive(oval, px, py, sideX, sideY, halfHeight, 0, fill);
      }
      if (stroke != 0) {
        _marks.addFive(hoop, px, py, sideX, sideY, halfHeight, outline, stroke);
      }
      return true;
    }
    final isMoved = !_foldHasLinear;
    final left = isMoved ? x - radiusX + _foldDx : px - halfWidth;
    final top = isMoved ? y - radiusY + _foldDy : py - halfHeight;
    final right = left + 2 * halfWidth, bottom = top + 2 * halfHeight;
    if (fill != 0) {
      _marks.addFilled(Flut5MarkList.oval, left, top, right, bottom, fill);
    }
    if (stroke != 0) {
      _marks.addWide(
        Flut5MarkList.hoop,
        left,
        top,
        right,
        bottom,
        outline,
        stroke,
      );
    }
    return true;
  }

  /// The largest radius of a filled ellipse that can be turned, in device
  /// pixels.
  static const double _largestTurnedOval = 127.9;

  /// Moves the newest mark into the fill run that has just been opened, if it is
  /// a shape of the same colour.
  void _takeBackLastMark(Paint fill) {
    final marks = _marks;
    if (marks.isEmpty ||
        _marksMode != fill.blendMode ||
        _pendingShapePath != null ||
        _lastFillArgb != fill.color.toARGB32()) {
      return;
    }
    final a = marks.lastNumber(0), b = marks.lastNumber(1);
    final c = marks.lastNumber(2);
    if (marks.lastKind == Flut5MarkList.dot) {
      _fillRun.addCircle(a, b, c);
    } else {
      final d = marks.lastNumber(3);
      switch (marks.lastKind) {
        case Flut5MarkList.box:
          _fillRun.addRect(a, b, c, d, 1, 0, 0, 0);
        case Flut5MarkList.turnedBox:
          final halfWidth = math.sqrt(c * c + d * d),
              high = marks.lastNumber(4);
          final cos = c / halfWidth, sin = d / halfWidth;
          _fillRun.addRect(-halfWidth, -high, halfWidth, high, cos, sin, a, b);
        case Flut5MarkList.turnedOval || Flut5MarkList.turnedCard:
          _turnedFillsTakenBack++;
          final halfWidth = math.sqrt(c * c + d * d),
              halfHeight = marks.lastNumber(4);
          final box = Rect.fromLTRB(
            -halfWidth,
            -halfHeight,
            halfWidth,
            halfHeight,
          );
          final shape = marks.lastKind == Flut5MarkList.turnedOval
              ? EllipseRenderItem(box, fill, null)
              : RectRenderItem(
                  Rect.zero,
                  RRect.fromRectAndRadius(
                    box,
                    Radius.circular(marks.lastNumber(5)),
                  ),
                  fill,
                  null,
                );
          _fillRun.addOther(
            TurnedRenderItem(shape, c / halfWidth, d / halfWidth, a, b),
            2 * (halfWidth + halfHeight),
          );
        case Flut5MarkList.triangle:
          final corners = _markCorners;
          for (var i = 0; i < 6; i++) {
            corners[i] = marks.lastNumber(i);
          }
          final turn = (c - a) * (corners[5] - b) - (d - b) * (corners[4] - a);
          _fillRun.addPolygon(corners, 6, reversed: turn < 0);
        case Flut5MarkList.card:
          final radius = Radius.circular(marks.lastNumber(4));
          final card = RRect.fromLTRBR(a, b, c, d, radius);
          _fillRun.addOther(
            RectRenderItem(Rect.zero, card, fill, null),
            c - a + d - b,
          );
        default:
          _fillRun.addOther(
            EllipseRenderItem(Rect.fromLTRB(a, b, c, d), fill, null),
            c - a + d - b,
          );
      }
    }
    marks.removeLast();
  }

  /// Runs of more shapes than this take fewer calls as they are.
  static const int _mostMarksFromRun = 64;

  /// Makes marks of the shapes in the fill run, if they are all to be drawn by
  /// themselves. Returns whether it did.
  bool _makesMarksOfFillRun(Paint fill) {
    if (!takesMarks ||
        _pendingShapePath != null ||
        fill.blendMode != _blendMode ||
        !_fillRun.holdsOnlyLooseCirclesAndUprightRects ||
        _fillRun.count > _mostMarksFromRun ||
        !_fillRun.isBetween(
          _smallestMark / _leastRatio,
          _largestMark / pixelRatio,
        )) {
      return false;
    }
    // Whatever waits there was drawn before this run.
    if (_holdsPointsOrLines) {
      _flushPoints();
      _flushLines();
    }
    if (_marksMode != _blendMode || _marksArePoints) _flushMarks();
    _marksMode = _blendMode;
    _marksArePoints = false;
    final argb = fill.color.toARGB32();
    _fillRun.handCirclesTo((x, y, radius) => _marks.addDot(x, y, radius, argb));
    _fillRun.handRectsTo(
      (left, top, right, bottom) =>
          _marks.addFilled(Flut5MarkList.box, left, top, right, bottom, argb),
    );
    _fillRun.clear();
    return true;
  }

  // ── Pending image atlas (same-source blits merged via drawRawAtlas) ───
  //
  // Consecutive image() calls collapse into one Canvas.drawRawAtlas when they
  // sample the same ui.Image and each scales proportionally. An RSTransform
  // carries a single uniform scale per sprite, so sizes may differ freely
  // between calls, but a non-proportional stretch cannot be expressed and
  // falls out to its own item. A shadowed image opts out too: the silhouette
  // pass would need a second atlas draw beneath, and shadowed sprite floods
  // are rare enough not to justify it.
  ui.Image? _pendingAtlasImage;
  BlendMode _pendingAtlasBlend = BlendMode.srcOver;
  FilterQuality _pendingAtlasFilterQuality = FilterQuality.medium;
  Float32List _atlasTransforms = Float32List(0);
  Float32List _atlasRects = Float32List(0);
  Int32List _atlasColors = Int32List(0);
  int _atlasCount = 0;
  bool _atlasHasRotation = false;
  bool _atlasHasTint = false;
  Color? _atlasFirstTint;
  final List<_OpenImageBatch> _openImageBatches = [];
  final Map<ui.Image, int> _openImageBatchOfImage = Map.identity();
  final Flut5OverlapIndex _laterImageBoxes = Flut5OverlapIndex();
  Float64List _newestAtlasBoxes = Float64List(32);
  int _newestAtlasBoxCount = 0;
  final Flut5JoinTally _imageJoinTally = Flut5JoinTally();
  int _restingImageChanges = 0;

  // How many image batches stay open behind the newest one before all of
  // them are drawn and batching starts afresh: [_leastOpenImageBatches] or
  // [_openBatchesPerImage] for every image that has a batch open, whichever
  // is more, for the reasons given at [_leastOpenCoordBatches]. A map or a
  // crowd of sprites drawn from a hundred files needs room for all of them
  // (measured in Chrome: 2,000 sprites from 100 images took 2,001 calls with
  // room for 32, and 593 with this). The few images of most sketches are
  // better off with less room than points have: 2,000 large sprites of two
  // images took 362 calls with room for 32 and 460 with room for 64.
  //
  // It matters most in Chrome, whose renderer chains images drawn one by one
  // and walks the chain for each that follows: 2,560 map tiles took 41 ms to
  // render as calls of their own, and 0.5 ms as 66 calls.
  static const int _leastOpenImageBatches = 32;
  static const int _openBatchesPerImage = 4;

  /// Running scalar bounds of the destination rects in the open run, so the
  /// flushed item builds one [Rect] on flush instead of allocating per sprite.
  double _atlasMinX = 0.0;
  double _atlasMinY = 0.0;
  double _atlasMaxX = 0.0;
  double _atlasMaxY = 0.0;

  /// Bitmaps this frame's items will paint, held through
  /// [Flut5ImageHandles] so an `updatePixels()`, `resize()` or `dispose()`
  /// later in the frame can't free them first. Released by [clear]. One
  /// entry per standalone blit or atlas run, not per sprite.
  final List<ui.Image> _heldImages = [];

  void _holdImage(ui.Image image) {
    _heldImages.add(image);
    Flut5ImageHandles.hold(image);
  }

  /// First sprite's rects in full double precision, kept as scalars so
  /// multi-sprite runs never allocate `Rect` objects. A run that never grows
  /// past one flushes as a plain [ImageRenderItem] instead, which is both
  /// cheaper and bit-exact — see [_flushImages].
  double _firstSrcL = 0.0;
  double _firstSrcT = 0.0;
  double _firstSrcR = 0.0;
  double _firstSrcB = 0.0;
  double _firstDstL = 0.0;
  double _firstDstT = 0.0;
  double _firstDstR = 0.0;
  double _firstDstB = 0.0;
  _FoldTransform? _atlasFirstFold;

  /// Relative tolerance for calling a blit's x and y scales equal.
  ///
  /// Deliberately tight. Batching must never move a pixel: anything but a
  /// genuinely proportional draw falls out to its own item rather than being
  /// approximated, which keeps the atlas path invisible in the output.
  static const double _atlasScaleTolerance = 1e-6;

  void _ensureAtlasCapacity(int sprites) {
    final needed = sprites * 4;
    if (_atlasTransforms.length >= needed) return;
    int newLen = _atlasTransforms.isEmpty ? 64 : _atlasTransforms.length * 2;
    while (newLen < needed) {
      newLen *= 2;
    }
    final used = _atlasCount * 4;
    _atlasTransforms = Float32List(newLen)..setRange(0, used, _atlasTransforms);
    _atlasRects = Float32List(newLen)..setRange(0, used, _atlasRects);
  }

  void _ensureAtlasColorCapacity(int sprites) {
    if (_atlasColors.length >= sprites) return;
    int newLen = _atlasColors.isEmpty ? 16 : _atlasColors.length * 2;
    while (newLen < sprites) {
      newLen *= 2;
    }
    final next = Int32List(newLen);
    if (_atlasHasTint && _atlasCount > 0) {
      next.setRange(0, _atlasCount, _atlasColors);
    }
    _atlasColors = next;
  }

  // ── Batch paths, reused across frames ─────────────────────────────────
  //
  // Every shape batch draws from a [Path] of its own, and a sketch that
  // changes colour with every shape opens thousands of batches a frame. A
  // new path costs a native allocation and a finalizer; one handed back by
  // [clear] and reset costs a single call. The canvas copies a path's
  // outline when it is drawn, so a frame already recorded — on screen or in
  // a trail capture still rasterizing — is untouched by the reuse.
  final List<Path> _batchPaths = [];
  int _batchPathsInUse = 0;

  // The most paths one frame used since the last trim, so a single busy
  // frame doesn't keep its paths alive for the rest of the sketch.
  int _mostBatchPathsInUse = 0;
  int _framesSincePathTrim = 0;
  static const int _framesBetweenPathTrims = 120;

  /// An empty path for a batch or a shape drawn on its own, kept until
  /// [clear]. Only for paths handed straight to this queue within the current
  /// frame: nothing else may hold on to one past [clear].
  Path takeBatchPath() => _takeBatchPath();

  // Kept, since taking a method as a function is slow in debug mode.
  late final Path Function() _takePath = _takeBatchPath;
  late final bool Function(double, double, double, double) _mayCutHole =
      _landsOnUnwoundShape;

  Path _takeBatchPath() {
    // Flutter 3.50's EnginePath.reset() calls collect() immediately, freeing
    // native SkwasmPath handles while skwasm.worker.js may still be rasterizing
    // the previous frame concurrently. Fresh Path() instances defer collection
    // safely to FrameArena at end-of-frame. A traced path takes care of that.
    if (kIsWasm && !Flut5ShapeMesh.isUsed) return Path();
    if (_batchPathsInUse < _batchPaths.length) {
      return _batchPaths[_batchPathsInUse++]..reset();
    }
    final path = Flut5TracedPath.create();
    _batchPaths.add(path);
    _batchPathsInUse++;
    return path;
  }

  Path _takeTransformPath() =>
      kIsWasm && !Flut5ShapeMesh.isUsed ? Path() : (_transformPath..reset());

  /// Hands every path taken this frame back for the next one.
  void _releaseBatchPaths() {
    if (_batchPathsInUse > _mostBatchPathsInUse) {
      _mostBatchPathsInUse = _batchPathsInUse;
    }
    _batchPathsInUse = 0;
    if (++_framesSincePathTrim < _framesBetweenPathTrims) return;
    if (_batchPaths.length > _mostBatchPathsInUse) {
      _batchPaths.length = _mostBatchPathsInUse;
    }
    _mostBatchPathsInUse = 0;
    _framesSincePathTrim = 0;
  }

  // ── Polygon scratch (triangle/quad appended without list allocations) ─
  //
  // Consumed synchronously by [_appendPoly] before the call returns, so a
  // single reusable pair of buffers is safe.
  Float64List _polyXs = Float64List(8);
  Float64List _polyYs = Float64List(8);

  void _ensurePolyCapacity(int n) {
    if (_polyXs.length >= n) return;
    int len = _polyXs.length * 2;
    while (len < n) {
      len *= 2;
    }
    _polyXs = Float64List(len);
    _polyYs = Float64List(len);
  }

  // ── Custom polygon scratch ────────────────────────────────────────────
  //
  // Single precision, like the corners in a path. Consumed synchronously by
  // [appendCorners].
  Float32List _corners = Float32List(64);
  final Float32List _cornerStep = Float32List(3);

  // ── Geometry transform folding ────────────────────────────────────────
  // Similarities (translation, rotation, uniform scale) are baked into safe
  // geometry. Opaque operations and unsupported paints materialize the state
  // on the canvas. Saved states then become real canvas saves; folding can
  // resume relative to that canvas transform.
  //
  // Kept in plain fields, and what push() saves in objects that are used again,
  // so push()/translate()/rotate()/scale()/pop() in a loop allocate nothing.
  double _foldA = 1.0;
  double _foldB = 0.0;
  double _foldDx = 0.0;
  double _foldDy = 0.0;
  double _foldScale = 1.0;

  /// How much further the y axis reaches than the x axis: 1, unless a sketch
  /// mirrors what it draws, which makes it -1, or stretches it. Only marks and
  /// fill runs can be drawn like that, see [scaleTransform]; everything else has
  /// the canvas do it.
  double _foldRatio = 1.0;

  /// What each open push() saved, up to [_foldDepth]. The rest are spare.
  final List<_SavedFold> _savedFolds = [];
  int _foldDepth = 0;
  int _unmaterializedFolds = 0;

  /// Whether the canvas itself carries a rotation, scale or matrix — one
  /// materialized rather than folded into geometry. Queue coordinates then
  /// stop being logical pixels, so distances measured in them say nothing
  /// about which device pixels two shapes touch.
  bool _canvasLinear = false;

  /// Whether the canvas is scaled more one way than another, or sheared.
  bool _canvasStretched = false;
  final Map<Paint, Map<double, Paint>> _scaledStrokes = Map.identity();
  int _scaledStrokeCount = 0;
  static const int _scaledStrokeCap = 256;
  // addPath consumes these synchronously. Only the destination path is queued.
  final Path _transformPath = Flut5TracedPath.create();
  final Float64List _transformMatrix = Float64List.fromList([
    1,
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    0,
    0,
    1,
  ]);

  bool get _foldHasLinear =>
      _foldA != 1.0 || _foldB != 0.0 || _foldRatio != 1.0;

  /// Whether what is drawn gets wider or narrower, not only larger or smaller.
  bool get _foldIsUneven => _foldRatio != 1.0 && _foldRatio != -1.0;

  /// Whether any rotation, scale, or matrix transform is currently active
  /// (either folded into queue state or materialized onto the canvas).
  bool get hasLinearTransform => _foldHasLinear || _canvasLinear;
  bool get _foldIsIdentity =>
      _foldA == 1.0 &&
      _foldB == 0.0 &&
      _foldDx == 0.0 &&
      _foldDy == 0.0 &&
      _foldRatio == 1.0;
  bool get _hasFoldOffset => _foldDx != 0.0 || _foldDy != 0.0;

  double _foldX(double x, double y) =>
      _foldA * x - _foldB * (y * _foldRatio) + _foldDx;
  double _foldY(double x, double y) =>
      _foldB * x + _foldA * (y * _foldRatio) + _foldDy;

  Rect _foldBounds(Rect rect) {
    final x0 = _foldX(rect.left, rect.top), y0 = _foldY(rect.left, rect.top);
    final x1 = _foldX(rect.right, rect.top), y1 = _foldY(rect.right, rect.top);
    final x2 = _foldX(rect.right, rect.bottom),
        y2 = _foldY(rect.right, rect.bottom);
    final x3 = _foldX(rect.left, rect.bottom),
        y3 = _foldY(rect.left, rect.bottom);
    return Rect.fromLTRB(
      math.min(math.min(x0, x1), math.min(x2, x3)),
      math.min(math.min(y0, y1), math.min(y2, y3)),
      math.max(math.max(x0, x1), math.max(x2, x3)),
      math.max(math.max(y0, y1), math.max(y2, y3)),
    );
  }

  void _writeFoldMatrix(Float64List storage) {
    storage[0] = _foldA;
    storage[1] = _foldB;
    storage[4] = -_foldB;
    storage[5] = _foldA;
    storage[12] = _foldDx;
    storage[13] = _foldDy;
  }

  _FoldTransform _snapshotFold() => _FoldTransform(
    a: _foldA,
    b: _foldB,
    dx: _foldDx,
    dy: _foldDy,
    scale: _foldScale,
  );

  // Shadows, dashes and shaders depend on the original local coordinate
  // system. Keep their existing canvas rendering rather than transforming
  // only the outline and silently changing their appearance.
  //
  // [alone] is the caller's own verdict on whether the shape draws by itself,
  // for shapes [_drawnAlone] alone does not decide.
  void _prepareGeometry(
    Paint? fill,
    Paint? stroke, {
    bool points = false,
    bool? alone,
  }) {
    _layStretch();
    if (!_foldHasLinear) {
      // A shader is laid out in the sketch's coordinates. Moving only the
      // geometry would slide the shape out from under its gradient.
      if (_hasFoldOffset && (fill?.shader != null || stroke?.shader != null)) {
        _materializeTransforms();
      }
      return;
    }
    if (_activeShadow != null ||
        (_hasDash && stroke != null && !points) ||
        (alone ?? _drawnAlone(fill, stroke)) ||
        (points && stroke?.strokeCap != StrokeCap.round)) {
      _materializeTransforms();
    }
  }

  Paint? _foldStroke(Paint? stroke) {
    if (stroke == null || _foldScale == 1.0 || stroke.strokeWidth == 0) {
      return stroke;
    }
    var variants = _scaledStrokes[stroke];
    if (variants != null) {
      final cached = variants[_foldScale];
      if (cached != null) return cached;
    }
    if (_scaledStrokeCount >= _scaledStrokeCap) {
      _scaledStrokes.clear();
      _scaledStrokeCount = 0;
      variants = null;
    }
    variants ??= _scaledStrokes[stroke] = <double, Paint>{};
    _scaledStrokeCount++;
    return variants[_foldScale] = Paint.from(stroke)
      ..strokeWidth = stroke.strokeWidth * _foldScale;
  }

  /// [localBounds] is [path]'s box before the fold; omit it to have the path
  /// measured, which only happens when the batch needs it. [oriented] as in
  /// [_beginShape] — the fold never mirrors, so it carries over unchanged.
  void _appendTransformedPath(
    Path path,
    Paint? fill,
    Paint? stroke, {
    Rect? localBounds,
    bool oriented = true,
    bool mergesExactly = true,
    bool sharp = true,
  }) {
    if (fill == null && stroke == null) return;
    stroke = _foldStroke(stroke);
    // A box that has to be measured is only worth it when the batch can't
    // do without; one handed over is free.
    final wantsBox = localBounds != null
        ? _wantsBox(fill, stroke, oriented)
        : _needsBox(fill, stroke, oriented);
    final bounds = wantsBox
        ? _foldBounds(localBounds ?? path.getBounds())
        : null;
    _writeFoldMatrix(_transformMatrix);
    _beginShape(
      fill,
      stroke,
      bounds,
      oriented: oriented,
      mergesExactly: mergesExactly,
      sharp: sharp,
    ).addPath(path, Offset.zero, matrix4: _transformMatrix);
    _pendingShapeHasContent = true;
  }

  /// The path to add a shape to that is turned as the fold says, not by the
  /// path. [rect] is its box before that, the others as in [_beginShape].
  Path _beginTurnedShape(
    Paint? fill,
    Paint? stroke,
    Rect rect, {
    bool oriented = true,
    bool mergesExactly = false,
    bool sharp = false,
  }) {
    stroke = _foldStroke(stroke);
    return _beginShape(
      fill,
      stroke,
      _wantsBox(fill, stroke, oriented) ? _foldBounds(rect) : null,
      oriented: oriented,
      mergesExactly: mergesExactly,
      sharp: sharp,
    );
  }

  /// The upright square around what the fold makes of the circle in [square].
  Rect _foldedSquare(Rect square) {
    final center = square.center;
    return Rect.fromCircle(
      center: Offset(
        _foldX(center.dx, center.dy),
        _foldY(center.dx, center.dy),
      ),
      radius: square.width / 2 * _foldScale,
    );
  }

  /// True when a rect or oval built from [rect] traces counter-clockwise:
  /// flipped on exactly one axis, by a negative width *or* height.
  static bool _backwards(Rect rect) =>
      (rect.left > rect.right) != (rect.top > rect.bottom);

  /// [rect] sorted so it traces clockwise like every other batched shape.
  ///
  /// Only for geometry that is filled and not stroked: a fill rasterizes
  /// identically either way round, a stroke's anti-aliasing does not. Stroked
  /// shapes are left as given and reported through `oriented` instead.
  static Rect _clockwise(Rect rect) => _backwards(rect)
      ? Rect.fromLTRB(
          math.min(rect.left, rect.right),
          math.min(rect.top, rect.bottom),
          math.max(rect.left, rect.right),
          math.max(rect.top, rect.bottom),
        )
      : rect;

  // ── Background bookkeeping (kept O(1) instead of scanning _items) ─────
  BackgroundRenderItem? _lastBackground;
  bool _hasOpaqueFullCanvasBg = false;

  // ── Transform entry points (called by the transform mixin) ────────────

  /// Records a `push()`. Saves the pending transform without emitting an item.
  void pushTransform() {
    if (_foldDepth == _savedFolds.length) _savedFolds.add(_SavedFold());
    _savedFolds[_foldDepth]
      ..a = _foldA
      ..b = _foldB
      ..dx = _foldDx
      ..dy = _foldDy
      ..scale = _foldScale
      ..ratio = _foldRatio
      ..isReal = false;
    _foldDepth++;
    _unmaterializedFolds++;
  }

  /// Records a `pop()`. Folded entries restore the pending transform silently;
  /// materialized (`real`) entries emit a canvas restore.
  void popTransform() {
    if (_scopes.isNotEmpty && _foldDepth == _scopes.last.depth) {
      final name = _scopes.last.kind.title;
      Flut5Console.printLater(
        'pop() inside begin$name()/end$name() has no push() inside the scope '
        'to match and was ignored.',
      );
      return;
    }
    if (_foldDepth == 0) {
      // Unbalanced pop — legacy behavior: emit a raw restore and let
      // Canvas ignore it at baseline depth.
      if (_clipRecordingPath != null) {
        Flut5Console.printLater(
          'clip(): unbalanced pop() inside clip callback ignored.',
        );
        return;
      }
      _materializeTransforms();
      _addItem(TransformRenderItem.pop());
      return;
    }
    final saved = _savedFolds[_foldDepth - 1];
    if (saved.isReal && _clipRecordingPath != null) {
      Flut5Console.printLater(
        'clip(): pop() of a scope opened outside the clip callback was '
        'ignored inside the callback.',
      );
      return;
    }
    _foldDepth--;
    if (saved.isReal) {
      _addItem(TransformRenderItem.pop());
      _canvasLinear = saved.wasLinear;
      _canvasStretched = saved.wasStretched;
    } else {
      _unmaterializedFolds--;
    }
    _foldA = saved.a;
    _foldB = saved.b;
    _foldDx = saved.dx;
    _foldDy = saved.dy;
    _foldScale = saved.scale;
    _foldRatio = saved.ratio;
  }

  /// Records a `translate()`. Never emits an item — the offset is baked into
  /// geometry at append time, so batches keep accumulating across it.
  void translateTransform(double dx, double dy) {
    final nextDx = _foldX(dx, dy), nextDy = _foldY(dx, dy);
    _foldDx = nextDx;
    _foldDy = nextDy;
  }

  /// Records a 2D rotation in [radians] without allocating a render item when
  /// foldable.
  void rotateTransform(double radians) {
    if (_clipRecordingPath != null) {
      Flut5Console.printLater(
        'clip(): rotate()/scale()/applyMatrix() are not supported inside a '
        'clip callback and were ignored (translate/push/pop do apply).',
      );
      return;
    }
    if (_foldIsUneven) _layStretch();
    if (radians.isFinite) {
      final c = math.cos(radians);
      // In a mirror it turns the other way.
      final s = math.sin(radians) * _foldRatio;
      final nextA = _foldA * c - _foldB * s;
      final nextB = _foldB * c + _foldA * s;
      _foldA = nextA;
      _foldB = nextB;
      return;
    }
    _materializeTransforms();
    _canvasLinear = true;
    _addItem(TransformRenderItem.rotate(radians));
  }

  /// Records a 2D scale ([sx], [sy]) without allocating a render item when
  /// uniform and invertible.
  void scaleTransform(double sx, double sy) {
    if (_clipRecordingPath != null) {
      Flut5Console.printLater(
        'clip(): rotate()/scale()/applyMatrix() are not supported inside a '
        'clip callback and were ignored (translate/push/pop do apply).',
      );
      return;
    }
    if (sx == sy && sx.isFinite && sx != 0) {
      final nextA = _foldA * sx;
      final nextB = _foldB * sx;
      // Keep the folded state invertible for materializing nested saves.
      final determinant = nextA * nextA + nextB * nextB;
      if (determinant.isFinite && determinant > 0) {
        _foldA = nextA;
        _foldB = nextB;
        _foldScale *= sx.abs();
        return;
      }
    }
    if (_takesStretch(sx, sy)) {
      _foldA *= sx;
      _foldB *= sx;
      _foldScale *= sx.abs();
      _foldRatio *= sy / sx;
      return;
    }
    _stretchesCanvas = true;
    _materializeTransforms();
    _canvasLinear = true;
    if (sx.abs() != sy.abs()) _canvasStretched = true;
    _addItem(TransformRenderItem.scale(sx, sy));
  }

  /// Whether a scale that mirrors or stretches can be folded as well: if marks
  /// are likely to be drawn next, which take it. A sketch that turns its y axis
  /// around, or a figure that faces the other way, stays as fast as any other
  /// then.
  bool _takesStretch(double sx, double sy) {
    if (!takesMarks || _scopes.isNotEmpty) return false;
    final ratio = _foldRatio * sy / sx, scale = _foldScale * sx.abs();
    return sx != 0 && ratio != 0 && (ratio + scale).isFinite && scale > 0;
  }

  /// Has the canvas do what [_foldRatio] stands for. All that isn't a mark or
  /// part of a fill run needs this before it reads the fold: shapes, points and
  /// lines get it from [_prepareGeometry], anything else calls it first. What
  /// doesn't is caught in debug mode, where new shapes and items arrive.
  void _layStretch() {
    if (_foldRatio != 1.0) _materializeTransforms();
  }

  static const String _stretchForgotten =
      'Something was drawn without the scale() that mirrors or stretches it: '
      'call _layStretch() before the fold is read.';

  /// Folds rotations and nonzero uniform scales into subsequent geometry.
  /// Other transforms materialize the folded state and close pending batches.
  void applyTransform(TransformRenderItem item) {
    if (_clipRecordingPath != null) {
      Flut5Console.printLater(
        'clip(): rotate()/scale()/applyMatrix() are not supported inside a '
        'clip callback and were ignored (translate/push/pop do apply).',
      );
      return;
    }
    if (item.type == TransformType.rotate) {
      rotateTransform(item.rotation!);
      return;
    }
    if (item.type == TransformType.scale) {
      scaleTransform(item.scaleX!, item.scaleY!);
      return;
    }
    _materializeTransforms();
    if (item.type != TransformType.translate) _canvasLinear = true;
    if (item.matrix != null) _canvasStretched = true;
    _addItem(item);
  }

  /// Moves pending transforms onto the canvas, preserving every saved scope.
  /// Each saved transform is relative to the last materialized canvas state.
  /// Emit the delta between saved states before their corresponding save.
  void _materializeTransforms() {
    if (_foldIsIdentity && _unmaterializedFolds == 0) return;
    flushPending();
    var prevA = 1.0, prevB = 0.0, prevDx = 0.0, prevDy = 0.0, prevRatio = 1.0;
    for (int i = 0; i < _foldDepth; i++) {
      final saved = _savedFolds[i];
      if (saved.isReal) continue;
      _emitFoldDelta(
        prevA,
        prevB,
        prevDx,
        prevDy,
        saved.a,
        saved.b,
        saved.dx,
        saved.dy,
        prevRatio,
        saved.ratio,
      );
      _items.add(TransformRenderItem.push());
      prevA = saved.a;
      prevB = saved.b;
      prevDx = saved.dx;
      prevDy = saved.dy;
      prevRatio = saved.ratio;
      saved
        ..a = 1.0
        ..b = 0.0
        ..dx = 0.0
        ..dy = 0.0
        ..scale = 1.0
        ..ratio = 1.0
        ..isReal = true
        ..wasLinear = _canvasLinear
        ..wasStretched = _canvasStretched;
    }
    _emitFoldDelta(
      prevA,
      prevB,
      prevDx,
      prevDy,
      _foldA,
      _foldB,
      _foldDx,
      _foldDy,
      prevRatio,
      _foldRatio,
    );
    _foldA = 1.0;
    _foldB = 0.0;
    _foldDx = 0.0;
    _foldDy = 0.0;
    _foldScale = 1.0;
    _foldRatio = 1.0;
    _unmaterializedFolds = 0;
  }

  void _emitFoldDelta(
    double fromA,
    double fromB,
    double fromDx,
    double fromDy,
    double toA,
    double toB,
    double toDx,
    double toDy,
    double fromRatio,
    double toRatio,
  ) {
    if (fromA == toA &&
        fromB == toB &&
        fromDx == toDx &&
        fromDy == toDy &&
        fromRatio == toRatio) {
      return;
    }
    final d = fromA * fromA + fromB * fromB;
    final tx = toDx - fromDx;
    final ty = toDy - fromDy;
    final ra = (fromA * toA + fromB * toB) / d;
    final rb = (fromA * toB - fromB * toA) / d;
    final rdx = (fromA * tx + fromB * ty) / d;
    final rdy = (fromA * ty - fromB * tx) / d;
    if (fromRatio != 1.0 || toRatio != 1.0) {
      final stretch = toRatio / fromRatio;
      _items.add(
        TransformRenderItem.matrix([
          ...[ra, rb / fromRatio, 0, 0],
          ...[-rb * toRatio, ra * stretch, 0, 0],
          ...const [0, 0, 1, 0],
          ...[rdx, rdy / fromRatio, 0, 1],
        ]),
      );
      _canvasLinear = true;
      if (stretch != 1.0 && stretch != -1.0) _canvasStretched = true;
      return;
    }
    if (ra == 1.0 && rb == 0.0 && rdx == 0.0 && rdy == 0.0) return;
    if (ra == 1.0 && rb == 0.0) {
      _items.add(TransformRenderItem.translate(rdx, rdy));
    } else {
      _items.add(
        TransformRenderItem.matrix(
          Float64List.fromList([
            ra,
            rb,
            0,
            0,
            -rb,
            ra,
            0,
            0,
            0,
            0,
            1,
            0,
            rdx,
            rdy,
            0,
            1,
          ]),
        ),
      );
      _canvasLinear = true;
    }
  }

  // ── Line dash state ───────────────────────────────────────────────────
  //
  // Mirrors the stroke mixin's dash pattern. Unlike points/lines/shapes this
  // is *persistent* render-setting state, not per-frame content, so it is
  // pushed in by [setDashState] whenever the sketch calls setLineDash() and is
  // deliberately NOT reset by [clear]. When active, stroked geometry is drawn
  // on a dashed copy of its outline (fill stays solid) — see [_emitDashed].
  List<double>? _dashPattern;
  double _dashOffset = 0;
  bool get _hasDash => _dashPattern != null;

  /// Updates the active line-dash pattern. Pass a `null`/empty [pattern] to
  /// disable dashing. Pending batches are flushed first so already-queued
  /// geometry keeps the dash state it was drawn under.
  void setDashState(List<double>? pattern, double offset) {
    _flushShapes();
    _flushLines();
    _dashPattern = (pattern != null && pattern.isNotEmpty) ? pattern : null;
    _dashOffset = offset;
  }

  // ── Drop-shadow state ─────────────────────────────────────────────────
  //
  // Like dash state this is *persistent* render-setting state (set by the
  // sketch's shadow()/noShadow()), not per-frame content, so it is deliberately
  // NOT reset by [clear]. When active, the shadow rides along on the shape /
  // point / line batches (drawn once beneath the whole run — setShadowState
  // flushes, so a run never spans a shadow change); only un-batchable paints
  // fall back to a per-shape item carrying [activeShadow]. `null` means no
  // shadow — the batched fast path runs unchanged.
  Flut5ShadowSpec? _activeShadow;

  /// The active drop shadow, or `null` when shadows are off. Read by the engine
  /// (`endBatch`) and text mixin so explicitly-batched and text draws pick it up.
  Flut5ShadowSpec? get activeShadow => _activeShadow;

  /// Updates the active drop shadow. Pass `null` to disable. Pending batches are
  /// flushed first so already-queued geometry keeps the shadow it was drawn under.
  void setShadowState(Flut5ShadowSpec? shadow) {
    _flushShapes();
    _flushPoints();
    _flushLines();
    _flushImages();
    _activeShadow = shadow;
    _holdsSoftShadows |= _isSoft(shadow);
  }

  static bool _isSoft(Flut5ShadowSpec? shadow) => (shadow?.blur ?? 0) > 0;

  /// Whether something in this frame may have a soft shadow.
  bool _holdsSoftShadows = false;

  void _openShadowLayers() {
    if (!_holdsSoftShadows) return;
    _holdsSoftShadows = false;
    final count = Flut5ShadowLayers.open(_items, pixelRatio: pixelRatio);
    _scopeCount += count;
    _blurScopeCount += count;
  }

  // ── Blend mode ────────────────────────────────────────────────────────

  /// The mode of what is drawn next. Paints and images come with it, this is
  /// for the layers that blur them. Like the blur it is NOT reset by [clear].
  BlendMode _blendMode = BlendMode.srcOver;

  /// The modes this frame may have been drawn with, one bit for each
  /// [BlendMode.index].
  int get usedBlendModes => _usedBlendModes;
  int _usedBlendModes = Flut5BlendModes.bitOf(BlendMode.srcOver);

  void setBlendMode(BlendMode mode) {
    _blendMode = mode;
    _usedBlendModes |= Flut5BlendModes.bitOf(mode);
  }

  // ── Blur state ────────────────────────────────────────────────────────
  //
  // Persistent render-setting state like the shadow (set by the sketch's
  // blur()/noBlur()), so it is deliberately NOT reset by [clear]. While
  // active, every draw is blurred on its own — a plain fill through a mask
  // filter ([_maskBlurredFill]), anything else in its own [BlurRenderItem]
  // layer — and nothing batches: one blurred path is not its shapes blurred one by one wherever
  // their halos meet, and the blur's own sampling depends on what the layer
  // holds. `null` means no blur — the batched fast path runs unchanged.
  Paint? _blurLayer;
  double _blurSigma = 0;

  /// The active blur's Gaussian sigma in logical pixels, `0` when off.
  double get activeBlur => _blurAfterNeon ?? _blurSigma;

  /// The blur to go on with after the open neon group, `null` outside of one.
  /// Nothing in there is blurred by itself: the light is, all at once.
  double? _blurAfterNeon;

  /// Updates the active blur. A [sigma] that is not a positive finite number
  /// turns it off. Unchanged values return early, keeping the layer paint
  /// identity-stable; a change flushes pending batches first, like
  /// [setShadowState].
  void setBlurState(double sigma) {
    if (!(sigma.isFinite && sigma > 0)) sigma = 0;
    if (_blurAfterNeon != null) {
      _blurAfterNeon = sigma;
      return;
    }
    if (sigma == _blurSigma) return;
    flushPending();
    _blurSigma = sigma;
    _maskSource = null;
    _maskPaint = null;
    _blurLayer = sigma == 0 ? null : _layerPaintFor(sigma);
    _blendedBlurLayer = null;
  }

  /// [_blurLayer] with the blend mode it was last needed for.
  Paint? _blendedBlurLayer;

  /// The paint of a layer that blurs one draw: it blends onto the canvas in the
  /// active mode, the way the draw does without a blur.
  ///
  /// A mode in which what is transparent changes the canvas as well would empty
  /// the whole layer. Then the layer blends normally, which for an opaque colour
  /// is the same as [BlendMode.src].
  Paint _blurLayerIn(BlendMode mode) {
    final plain = _blurLayer!;
    if (mode == BlendMode.srcOver || _isBoundless(mode)) return plain;
    final last = _blendedBlurLayer;
    if (last != null && last.blendMode == mode) return last;
    return _blendedBlurLayer = Paint()
      ..imageFilter = plain.imageFilter
      ..blendMode = mode;
  }

  static bool _isBoundless(BlendMode mode) =>
      Flut5BlendModes.boundless & Flut5BlendModes.bitOf(mode) != 0;

  final Flut5BlurNumbers _blurNumbers = Flut5BlurNumbers();
  final Flut5BlurNumbers _figureNumbers = Flut5BlurNumbers(
    program: () => Flut5Shaders.blurredFigure,
  );

  // One-entry memo for [_layerPaintFor], shared by blur() and beginBlur().
  Paint? _layerPaint;
  double _layerPaintSigma = 0;

  /// A layer paint that blurs by [sigma], reused while [sigma] repeats.
  Paint _layerPaintFor(double sigma) {
    final cached = _layerPaint;
    if (cached != null && sigma == _layerPaintSigma) return cached;
    _layerPaintSigma = sigma;
    // Decal, not the default clamp: the layer holds just the drawn content,
    // and clamping would stretch its edge pixels outward instead of fading.
    return _layerPaint = Paint()
      ..imageFilter = ui.ImageFilter.blur(
        sigmaX: sigma,
        sigmaY: sigma,
        tileMode: TileMode.decal,
      );
  }

  /// True when a shape painted with [fill]/[stroke] has to be its own item:
  /// an active blur, or a paint [canBatchPaint] rejects — unless all that
  /// sets it apart is opacity and it may still batch with the shapes it
  /// keeps clear of ([_batchesApart]).
  ///
  /// A translucent rect, oval or arc drawn alone goes through the canvas's
  /// dedicated renderer for that shape; merged into a batch path its edges
  /// are anti-aliased by the path renderer instead, exactly as an opaque
  /// batch already draws them (measured on Impeller: up to 47 levels on
  /// edge pixels, nothing else). Polygons and vertex shapes are paths either
  /// way and come out identical.
  ///
  /// Under [_webBatching], stroked and translucent shapes always draw alone:
  /// their batches are the ones that end up as many canvas-wide paths
  /// (strokes split where an outline would show through, translucent shapes
  /// wherever two come close). A translucent filled [circle] is the
  /// exception while circle runs apply — a run is one point call, cheaper
  /// still, and draws each circle as it draws alone.
  bool _drawnAlone(Paint? fill, Paint? stroke, {bool circle = false}) {
    if (_blurLayer != null || _staysApartInBlur()) return true;
    if (_webBatching &&
        (stroke != null || (fill != null && fill.color.a < 1.0)) &&
        !(circle &&
            stroke == null &&
            _activeShadow == null &&
            _circlesAsPoints)) {
      return true;
    }
    if (canBatchPaint(fill) && canBatchPaint(stroke)) return false;
    return !_batchesApart(fill, stroke);
  }

  /// Whether the light of a circle in a neon group leaves nothing free inside of
  /// it. It is a filled one then, which it can't be in a batch, and Skia leaves a
  /// hole in the middle of an outline that is as wide.
  bool _hasFullLight(double radius, Paint? stroke) =>
      _neonGroups > 0 &&
      stroke != null &&
      !_webBatching &&
      !Flut5SoftFill.onImpeller &&
      2 * radius <= stroke.strokeWidth + _neonSpread / _foldScale;

  /// True when translucent shapes painted with [fill]/[stroke] may share a
  /// batch with the shapes they keep clear of — see [_keepsApart] for what
  /// clear means.
  ///
  /// Not under a shadow (one shadow pass beneath the batch would land under
  /// neighbours a shape-by-shape shadow covers), on a canvas carrying a
  /// materialized scale (the clearance is measured in logical pixels), or in
  /// a pixelate scope (whose pixels are whole blocks).
  bool _batchesApart(Paint? fill, Paint? stroke) =>
      _activeShadow == null &&
      !_canvasLinear &&
      _pixelateScopes == 0 &&
      (fill == null || _plainPaint(fill)) &&
      (stroke == null || _plainPaint(stroke));

  /// [fill] carrying the active blur as a [MaskFilter], or `null` when the
  /// shape needs a [BlurRenderItem] layer instead.
  ///
  /// A plain fill blurs the same either way — it is one colour over one
  /// coverage mask — and the mask route is the cheap one: no offscreen
  /// layer, and Impeller blurs rects, rounded rects and circles
  /// analytically. Measured on Impeller it is also the closer of the two to
  /// an exact Gaussian. A stroke, gradient, shadow or filter keeps the layer:
  /// a stroke blurs together with its fill there, and Impeller's mask blur
  /// misses stroked corners at small radii. So does a
  /// canvas scaled more one way than another, unless on Impeller: a layer's
  /// blur is stretched with everything in it, Skia's mask blur is not.
  Paint? _maskBlurredFill(Paint? fill, Paint? stroke) =>
      fill != null && stroke == null && _masksBlur(fill)
      ? _maskBlurred(fill)
      : null;

  bool _masksBlur(Paint paint) =>
      _blurLayer != null &&
      _activeShadow == null &&
      (!_canvasStretched || Flut5SoftFill.onImpeller) &&
      _hasPlainColor(paint) &&
      !_isBoundless(paint.blendMode);

  // One-entry memo for [_maskBlurred], keyed on the source paint's identity —
  // paint snapshots are immutable once queued and stay identical while the
  // fill or stroke doesn't change. Cleared by [setBlurState].
  Paint? _maskSource;
  Paint? _maskPaint;

  /// Fills with the colour of [paint], a fill or a stroke, and the active
  /// blur.
  Paint _maskBlurred(Paint paint) {
    if (identical(paint, _maskSource)) return _maskPaint!;
    _maskSource = paint;
    return _maskPaint = Paint.from(paint)
      ..style = PaintingStyle.fill
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, _blurSigma);
  }

  /// Adds a line or point under [blur] that [standIn] can be drawn for, in
  /// [box] without its width.
  void _addSoftStroke(Flut5SoftStandIn standIn, Paint stroke, Rect box) =>
      _addItem(
        SoftStrokeRenderItem(
          standIn,
          _maskBlurred(stroke),
          box,
          reach: flut5StrokeReach(stroke, stroke.strokeWidth) + 3 * _blurSigma,
        ),
        blurred: true,
      );

  /// How much the fill of the next shape is blurred, `0` if it isn't. Under a
  /// shadow that is the shadow's copy of it: [blur] then takes a layer.
  double get _fillSigma {
    final shadow = _activeShadow;
    if (shadow == null) return _blurSigma;
    return shadow.blur > 0 ? Shadow.convertRadiusToSigma(shadow.blur) : 0;
  }

  bool _softens(Paint? fill) => fill != null && _fillSigma > 0;

  // How to blur the fill of each kind of shape, `null` where nothing is
  // blurred or nothing is known of it — see [Flut5SoftFill].

  /// For the polygon through the first [n] poly scratch points, which are
  /// still to be moved by the fold.
  Flut5SoftFill? _softPoly(int n, Paint? fill) => _softens(fill)
      ? _softShape(
          Flut5SoftShape.polygon(_polyXs, _polyYs, n),
          Offset(_foldDx, _foldDy),
        )
      : null;

  /// For the polygon through [count] corners, the `x, y` pairs at the start of
  /// [points], moved by [off].
  Flut5SoftFill? _softCorners(
    List<double> points,
    int count,
    Paint? fill,
    Offset off,
  ) => _softens(fill)
      ? _softShape(
          Flut5SoftShape.polygon(points, points, count, firstY: 1, step: 2),
          off,
        )
      : null;

  /// For the shape inside [path], moved by [off]: the polygon through its
  /// [corners] if [count] isn't 0.
  Flut5SoftFill? _softOutline(
    Path path,
    List<double> corners,
    int count,
    Paint? fill,
    Offset off,
  ) => !_softens(fill)
      ? null
      : count > 0
      ? _softCorners(corners, count, fill, off)
      : Flut5SoftFill.ofPath(
          path,
          off,
          _fillSigma,
          stretched: _canvasStretched,
        );

  Flut5SoftFill? _softShape(Flut5SoftShape? shape, Offset off) => shape == null
      ? null
      : Flut5SoftFill.of(
          shape.shift(off),
          _fillSigma,
          stretched: _canvasStretched,
        );

  Flut5SoftFill? _softRect(Rect rect, RRect? card, Paint? fill) =>
      !_softens(fill)
      ? null
      : card == null
      ? Flut5SoftFill.ofRect(rect)
      : Flut5SoftFill.ofCard(card, _fillSigma, stretched: _canvasStretched);

  Flut5SoftFill? _softEllipse(Rect rect, Paint? fill) => _softens(fill)
      ? Flut5SoftFill.ofEllipse(rect, _fillSigma, stretched: _canvasStretched)
      : null;

  // ── Save-stack imbalance warning throttle ─────────────────────────────
  //
  // Tracks whether an "unbalanced canvas stack" warning has already been
  // emitted, so a sketch that leaks a push()/clip() every frame warns once
  // rather than 60×/sec. Reset back to false the first balanced frame.
  bool _warnedSaveImbalance = false;

  // ── Pixelate, dithering and blur scopes ───────────────────────────────
  //
  // A scope is a pair of marker items, which the replay follows. It draws what
  // lies between those of a blur scope into one layer that is blurred as it
  // closes, and between those of a pixelate or dithering scope at block
  // resolution (see [Flut5ScopePasses]). Markers, not a wrapper item, because
  // containers patch queued items by index and a wrapper would have to move the
  // scope's items.
  //
  // All kinds act as push()/pop(): what lies between the markers replays
  // inside a layer or onto the low-resolution canvas, so a transform
  // materialized in there is undone when the scope closes and must not
  // outlive it in the fold either. Scopes nest but cannot cross.
  //
  // A scope that changes nothing, with a blur of 0 or blocks below a pixel,
  // is only a push() and a pop(): it has no markers, so the shapes in it
  // batch with those around it and the frame keeps its fast replay.

  /// Each open scope, innermost last: the fold-stack depth just above its
  /// own entry, its kind, the index of its opening marker in [_items], `null`
  /// for a scope without markers, and what [_scopeRatio] and [_tubeRatio] were
  /// around it.
  final List<
    ({
      int depth,
      _ScopeKind kind,
      int? beginIndex,
      double ratioAround,
      double tubeRatioAround,
    })
  >
  _scopes = [];

  /// How many of [_scopes] are pixelate or dithering scopes with markers.
  int _pixelateScopes = 0;

  /// How many scopes with markers this frame holds, and how many of them blur.
  /// Without any it keeps the plain replay.
  int _scopeCount = 0;
  int _blurScopeCount = 0;
  bool get _hasScopes => _scopeCount > 0;

  /// How many of [_scopes] are neon groups, and whether this frame holds any
  /// that still have to be replaced by what they look like.
  int _neonGroups = 0;
  bool _holdsNeon = false;

  /// How much wider the light of the innermost one is than its strokes, before
  /// it is blurred. Shapes have to keep clear of each other's as well.
  double _neonSpread = 0;
  final List<double> _neonSpreadsAround = [];
  final Flut5NeonInks _neonInks = Flut5NeonInks();

  /// Only where layers are expensive, and blur the same whatever their size.
  bool get _mayJoinBlurs => _blurScopeCount > 1 && Flut5ScopePasses.usesLayers;
  late final Flut5ScopePasses _passes = Flut5ScopePasses(_scopeContentBounds);
  bool _warnedOpenScope = false;
  bool _warnedScopeLeak = false;

  /// Opens a pixelate scope of [blockSize] logical pixels over a canvas of
  /// [width]×[height]. Pending batches flush first, so nothing drawn before
  /// the scope joins a batch inside it.
  ///
  /// A non-empty [palette] snaps every block to its nearest colour. It is
  /// copied, so changing the list afterwards leaves this frame alone.
  ///
  /// A [blockSize] below `1`, or one that isn't finite, pixelates nothing but
  /// still scopes transforms.
  void beginPixelate(
    double blockSize,
    double width,
    double height, {
    List<Color>? palette,
  }) {
    if (!(blockSize >= 1 && blockSize.isFinite)) {
      _beginScope(null, .pixelate);
      return;
    }
    final colors = palette == null || palette.isEmpty
        ? null
        : List<Color>.unmodifiable(palette);
    // Flut5Canvas starts this; it covers queues replayed elsewhere.
    if (colors != null) Flut5Shaders.load();
    _beginBlocks(
      PixelateBeginRenderItem(blockSize, width, height, palette: colors),
      .pixelate,
    );
  }

  void _beginBlocks(PixelateBeginRenderItem blocks, _ScopeKind kind) {
    _beginScope(blocks, kind, pixelRatio: 1 / blocks.blockSize);
    if (Flut5BlockSheet.takes(blocks)) _passes.recolouredScopes++;
    for (final scope in _scopes) {
      final index = scope.beginIndex;
      final marker = index == null ? null : _items[index];
      if (marker is BlurBeginRenderItem) marker.holdsPixelate = true;
    }
  }

  /// Closes the innermost pixelate scope, restoring the transform active at
  /// [beginPixelate]. A push() left open inside the scope is popped here.
  void endPixelate() => _endScope(.pixelate);

  /// Opens a scope like that of [beginPixelate], whose blocks take the colours
  /// of [dither] in a pattern.
  void beginDithering(
    double blockSize,
    double width,
    double height,
    Flut5Dither dither,
  ) {
    if (!(blockSize >= 1 && blockSize.isFinite)) {
      _beginScope(null, .dithering);
      return;
    }
    Flut5Shaders.load();
    _beginBlocks(
      PixelateBeginRenderItem(blockSize, width, height, dither: dither),
      .dithering,
    );
    if (dither.palette == null) _inkless.add(dither);
  }

  /// Closes the innermost dithering scope, as [endPixelate] does.
  void endDithering() => _endScope(.dithering);

  /// The open dithering scopes that make shades of the fill and in which nothing
  /// has been drawn yet, innermost last.
  final List<Flut5Dither> _inkless = [];

  /// Whether to be told of a new fill by [changeInk].
  bool get awaitsInk => _inkless.isNotEmpty;

  /// Has the open dithering scopes make shades of [ink], except those in which
  /// something has been drawn. So it doesn't matter whether a sketch sets its
  /// fill before a scope or inside of it.
  void changeInk(Color ink) {
    flushPending();
    var reached = _inkless.length;
    for (var i = _items.length - 1; i >= 0 && reached > 0; i--) {
      final item = _items[i];
      if (item is PixelateBeginRenderItem &&
          identical(item.dither, _inkless[reached - 1])) {
        _inkless[--reached].ink = ink;
      } else if (item is! BackgroundRenderItem &&
          item is! TransformRenderItem &&
          item is! ClipRenderItem &&
          item is! ScopeMarkerRenderItem) {
        break;
      }
    }
    // Those further out hold something.
    _inkless.removeRange(0, reached);
  }

  /// Opens a blur scope: everything until [endBlur] draws into one layer,
  /// blurred as a whole by a Gaussian of [sigma] when it closes. A [sigma]
  /// that is not a positive finite number blurs nothing but still scopes
  /// transforms. Pending batches flush first, as for [beginPixelate].
  void beginBlur(double sigma) {
    final blurs = sigma.isFinite && sigma > 0;
    _beginScope(
      blurs ? BlurBeginRenderItem(_layerPaintFor(sigma), sigma: sigma) : null,
      .blur,
      pixelRatio: blurs
          ? pixelRatio /
                Flut5CoarseBlurPass.coarsenessOf(
                  sigma * pixelRatio,
                  most: Flut5CoarseBlurPass.mostIfFull,
                )
          : null,
    );
  }

  /// Closes the innermost blur scope, restoring the transform active at
  /// [beginBlur]. A push() left open inside the scope is popped here.
  void endBlur() => _endScope(.blur);

  /// Opens a neon group: every stroke drawn until [endNeon] is a tube that
  /// gives off light, as [look] says. [blur] rests inside of it.
  ///
  /// The items stay as they are until the frame is drawn. Only then does
  /// [Flut5NeonGroups] put the light and the tubes in place of the strokes.
  void beginNeon(Flut5NeonLook look) {
    final coarseness = look.blur == 0
        ? 1.0
        : Flut5CoarseBlurPass.coarsenessOf(
            look.blur * pixelRatio,
            most: Flut5CoarseBlurPass.mostIfFull,
          );
    _beginScope(
      // In another group it still keeps out of the light of that one.
      look.isNone && _neonGroups == 0
          ? null
          : NeonBeginRenderItem(
              look,
              pixelRatio: math.min(_tubeRatio, pixelRatio),
            ),
      .neon,
      pixelRatio: pixelRatio / coarseness,
    );
    if (_neonGroups++ == 0) {
      final blur = _blurSigma;
      setBlurState(0);
      _blurAfterNeon = blur;
    }
    _neonSpreadsAround.add(_neonSpread);
    _setNeonSpread(2 * look.spread);
  }

  /// Closes the innermost neon group, restoring the transform active at
  /// [beginNeon]. A push() left open inside the group is popped here.
  void endNeon() => _endScope(.neon);

  void _setNeonSpread(double spread) {
    // Shapes on both sides of the change are never in one batch.
    if (spread != _neonSpread) flushPending();
    _neonSpread = spread;
    _forgetClearance();
  }

  void _noteNeonEnded() {
    _setNeonSpread(_neonSpreadsAround.removeLast());
    if (--_neonGroups > 0) return;
    final blur = _blurAfterNeon!;
    _blurAfterNeon = null;
    setBlurState(blur);
  }

  /// Puts what they look like in place of the neon groups in this frame.
  void _replaceNeon() {
    if (!_holdsNeon) return;
    _holdsNeon = false;
    Flut5NeonGroups.replaceAll(
      _items,
      inks: _neonInks,
      closeBlur: (items, beginIndex, {required isOutermost, required scale}) =>
          _closeBlur(items, beginIndex, isOutermost ? () => scale : null),
    );
    _scopeCount = 0;
    _blurScopeCount = 0;
    for (final item in _items) {
      if (item is! ScopeMarkerRenderItem || !item.begins) continue;
      _scopeCount++;
      if (item is BlurBeginRenderItem) _blurScopeCount++;
    }
  }

  /// Opens a scope at [marker], or one that only scopes transforms if that is
  /// `null`. There may be as few as [pixelRatio] pixels in a logical one inside
  /// of it.
  void _beginScope(
    ScopeMarkerRenderItem? marker,
    _ScopeKind kind, {
    double? pixelRatio,
  }) {
    if (_clipRecordingPath != null) {
      throw StateError('begin${kind.title}() cannot be used inside a clip().');
    }
    if (marker == null) {
      _layStretch();
      pushTransform();
      _scopes.add((
        depth: _foldDepth,
        kind: kind,
        beginIndex: null,
        ratioAround: _scopeRatio,
        tubeRatioAround: _tubeRatio,
      ));
      return;
    }
    // Put the transforms folded so far on the frame canvas. Left folded, the
    // first materialization inside the scope would emit them between the
    // markers, where closing the scope undoes them, and lose them for
    // everything drawn after it.
    _materializeTransforms();
    flushPending();
    pushTransform();
    final beginIndex = _items.length;
    _scopes.add((
      depth: _foldDepth,
      kind: kind,
      beginIndex: beginIndex,
      ratioAround: _scopeRatio,
      tubeRatioAround: _tubeRatio,
    ));
    _scopeRatio = math.min(_scopeRatio, pixelRatio!);
    if (kind != .neon) _tubeRatio = math.min(_tubeRatio, pixelRatio);
    _shapesToKeepApart =
        !kind.hasBlocks && _scopes.length == 1 && Flut5BlurParts.isUsed
        ? Flut5BlurParts.mostShapes
        : 0;
    switch (kind) {
      case .pixelate || .dithering:
        _pixelateScopes++;
      case .blur:
        _blurScopeCount++;
      case .neon:
        _holdsNeon = true;
    }
    _items.add(marker);
    _scopeCount++;
  }

  void _endScope(_ScopeKind kind) {
    final name = kind.title;
    if (_scopes.isEmpty) {
      throw FlutterError('end$name() called without begin$name()');
    }
    final scope = _scopes.last;
    if (scope.kind != kind) {
      final open = scope.kind.title;
      throw FlutterError(
        'end$name() called while a begin$open() scope is open — close it '
        'with end$open() first. Scopes nest but cannot cross.',
      );
    }
    if (_clipRecordingPath != null) {
      throw StateError('end$name() cannot be used inside a clip().');
    }
    if (_foldDepth > scope.depth && !_warnedScopeLeak) {
      _warnedScopeLeak = true;
      Flut5Console.printLater(
        'end$name() closed ${_foldDepth - scope.depth} push() left '
        'open inside the scope. Add the missing pop() to fix it.',
      );
    }
    while (_foldDepth > scope.depth) {
      popTransform();
    }
    _scopes.removeLast();
    _shapesToKeepApart = 0;
    final beginIndex = scope.beginIndex;
    if (kind.hasBlocks && beginIndex != null) {
      _pixelateScopes--;
      final marker = _items[beginIndex];
      if (marker is PixelateBeginRenderItem) _inkless.remove(marker.dither);
    }
    popTransform();
    if (beginIndex != null) {
      flushPending();
      switch (kind) {
        case .pixelate || .dithering:
          _items.add(PixelateEndRenderItem());
        case .neon:
          _items.add(NeonEndRenderItem());
        case .blur:
          final isApart = _closeBlur(
            _items,
            beginIndex,
            _scopes.isEmpty ? () => _scaleBefore(beginIndex) : null,
          );
          if (isApart) {
            _scopeCount--;
            _blurScopeCount--;
          }
      }
      _scopeRatio = scope.ratioAround;
      _tubeRatio = scope.tubeRatioAround;
    }
    if (kind == .neon) _noteNeonEnded();
  }

  /// How much larger the items make everything from [index] on, or `null` if
  /// that isn't the same in every direction.
  double? _scaleBefore(int index) =>
      _canvasLinear ? Flut5BlurParts.scaleBefore(_items, index) : 1;

  /// Ends the blur scope that begins at [beginIndex] of [items] and holds
  /// everything after that. If it lies in no other, [scaleAround] is how much
  /// larger what comes before makes it. Then it may do without a layer: returns
  /// whether that is so, and there is no scope any more.
  bool _closeBlur(
    List<Flut5RenderItem> items,
    int beginIndex,
    double? Function()? scaleAround,
  ) {
    final marker = items[beginIndex] as BlurBeginRenderItem;
    if (scaleAround != null) {
      final parts = Flut5BlurParts.of(
        items,
        beginIndex + 1,
        sigma: marker.sigma,
        pixelRatio: pixelRatio,
        scaleAround: scaleAround,
        layerPaint: marker.layerPaint,
        numbers: _figureNumbers,
      );
      if (parts != null) {
        items
          ..length = beginIndex
          ..addAll(parts);
        return true;
      }
    }
    if (BlurRenderItem.boundLayers) {
      final result = _blurScopeContentBounds(items, beginIndex);
      marker
        ..emptyScope = result.empty
        ..contentBounds = result.bounds
        ..holdsSharpImage = _holdsSharpImage(items, beginIndex)
        ..smallestOfFew = _smallestOfFew(items, beginIndex);
    }
    items.add(BlurEndRenderItem());
    return false;
  }

  /// How many of the next shapes are drawn alone because they are the first in a
  /// blur scope, which may then do without a layer.
  int _shapesToKeepApart = 0;

  bool _staysApartInBlur() {
    if (_shapesToKeepApart == 0) return false;
    _shapesToKeepApart--;
    return true;
  }

  /// Whether the scope at [beginIndex] of [items] holds one of
  /// [Flut5RenderItem.isFromSharpImage].
  bool _holdsSharpImage(List<Flut5RenderItem> items, int beginIndex) {
    for (var i = beginIndex + 1; i < items.length; i++) {
      if (items[i].isFromSharpImage) return true;
    }
    return false;
  }

  /// How small the smallest mark is in the scope at [beginIndex] of [items] if there are
  /// only a few shapes in it. `0` if there are more.
  double _smallestOfFew(List<Flut5RenderItem> items, int beginIndex) {
    var count = 0, smallest = double.infinity;
    for (var i = beginIndex + 1; i < items.length; i++) {
      final item = items[i];
      switch (item) {
        case MarksRenderItem():
          count += item.count;
          if (count > _fewShapes) return 0;
          smallest = math.min(smallest, item.smallestSize);
        case CircleRunRenderItem():
          count += item.centres.length >> 1;
        case RectRunRenderItem():
          count += item.points.length >> 1;
        case MultiPointRenderItem():
          count += item.coords.length >> 1;
        case MultiLineRenderItem():
          count += item.coords.length >> 2;
        case ShapeRenderItem() ||
            RectOutlineRenderItem() ||
            TurnedRenderItem() ||
            LineRenderItem() ||
            PointRenderItem():
          count++;
        case ClipRenderItem():
          break;
        default:
          return 0;
      }
      if (count > _fewShapes) return 0;
    }
    return smallest;
  }

  static const int _fewShapes = 64;

  /// Paint bounds of everything inside the blur scope at [beginIndex] of [items], in the
  /// scope's entry coordinates, or `(bounds: null, empty: false)` if any child
  /// has unknown/unbounded extent (backgrounds, nested scopes, or items without
  /// bounds). Distinguishes an empty scope from a zero-area hairline whose
  /// stroke/AA/blur still paints.
  ({Rect? bounds, bool empty}) _blurScopeContentBounds(
    List<Flut5RenderItem> items,
    int beginIndex,
  ) {
    final stack = <Matrix4>[];
    Matrix4? current;
    Rect? painted;
    for (var i = beginIndex + 1; i < items.length; i++) {
      final item = items[i];
      if (item is TransformRenderItem) {
        current = _appliedTo(current, item, stack);
        continue;
      }
      if (item is ClipRenderItem) continue;
      if (item is BackgroundRenderItem || item is ScopeMarkerRenderItem) {
        return (bounds: null, empty: false);
      }
      final bounds = flut5PaintBounds(item, 0);
      if (bounds == null) return (bounds: null, empty: false);
      final placed = current == null
          ? bounds
          : MatrixUtils.transformRect(current, bounds);
      painted = painted == null ? placed : painted.expandToInclude(placed);
    }
    return painted == null
        ? (bounds: null, empty: true)
        : (bounds: painted, empty: false);
  }

  /// Closes every scope still open, with a one-time warning — the replay
  /// calls this so a forgotten end*() still draws, mirroring the save-stack
  /// auto-restore in [_balanceSaveStack].
  void _closeOpenScopes() {
    if (_scopes.isEmpty) {
      _warnedOpenScope = false;
      return;
    }
    if (!_warnedOpenScope) {
      _warnedOpenScope = true;
      final name = _scopes.last.kind.title;
      Flut5Console.printLater(
        'begin$name() was left open this frame and was closed at the end of '
        'draw(). Add the missing end$name() to fix it.',
      );
    }
    while (_scopes.isNotEmpty) {
      _endScope(_scopes.last.kind);
    }
  }

  // ── Clip mask recording ───────────────────────────────────────────────
  //
  // While a clip() callback is running, append* calls divert their path
  // geometry into [_clipRecordingPath] instead of producing visible render
  // items. The accumulated path is then handed off to a [ClipRenderItem].
  Path? _clipRecordingPath;

  /// True while a `clip()` callback is recording its mask path. Drawing calls
  /// made during this window contribute to the mask instead of the frame.
  bool get isRecordingClip => _clipRecordingPath != null;

  /// Starts recording subsequent `append*` calls into a fresh mask path.
  /// The folded transform state is materialized first — the resulting
  /// [ClipRenderItem] executes in canvas space, so the canvas transform must
  /// already reflect any folded translation, and the enclosing folded push
  /// must become a real save so the eventual pop lifts the clip. Pending
  /// batched shapes are flushed so they remain visible (they belong to the
  /// pre-clip content, not the mask).
  void beginClipRecording() {
    if (_clipRecordingPath != null) {
      throw StateError('clip() callbacks cannot be nested.');
    }
    _materializeTransforms();
    _flushShapes();
    _flushPoints();
    _flushLines();
    _flushImages();
    _flushText();
    _clipRecordingPath = Path();
  }

  /// Stops clip recording and returns the accumulated mask path.
  Path endClipRecording() {
    final p = _clipRecordingPath;
    if (p == null) {
      throw StateError(
        'endClipRecording() called without beginClipRecording().',
      );
    }
    _clipRecordingPath = null;
    return p;
  }

  /// Appends glyph outline commands (from `textToPaths`) to the active
  /// clip-recording path. Silently no-ops when no clip is being recorded.
  /// The fold offset is applied so `translate()` inside the clip callback
  /// moves text masks the same way it moves shape masks.
  void addTextCommandsToClip(List<PathCommand> commands) {
    final p = _clipRecordingPath;
    if (p == null) return;
    final fdx = _foldDx, fdy = _foldDy;
    for (final c in commands) {
      switch (c) {
        case MoveToCommand(:final x, :final y):
          p.moveTo(x + fdx, y + fdy);
        case LineToCommand(:final x, :final y):
          p.lineTo(x + fdx, y + fdy);
        case QuadToCommand(:final cx, :final cy, :final x, :final y):
          p.quadraticBezierTo(cx + fdx, cy + fdy, x + fdx, y + fdy);
        case CubicToCommand(
          :final cx1,
          :final cy1,
          :final cx2,
          :final cy2,
          :final x,
          :final y,
        ):
          p.cubicTo(
            cx1 + fdx,
            cy1 + fdy,
            cx2 + fdx,
            cy2 + fdy,
            x + fdx,
            y + fdy,
          );
        case CloseCommand():
          p.close();
      }
    }
  }

  /// Returns true when [paint] is safe to merge with others into a single
  /// draw call. Translucent colors, shaders, non-default blend modes, or
  /// image/color/mask filters can produce visibly different output when
  /// many shapes are combined into one path (overlapping regions blend
  /// once instead of per-shape), so those paints fall back to per-shape
  /// render items.
  ///
  /// Translucent shapes still batch with the shapes they keep clear of — see
  /// [_batchesApart].
  static bool canBatchPaint(Paint? paint) =>
      paint == null || (paint.color.a == 1.0 && _plainPaint(paint));

  /// [canBatchPaint] with opacity left out: no shader, blend mode or filter.
  static bool _plainPaint(Paint paint) =>
      paint.blendMode == BlendMode.srcOver && _hasPlainColor(paint);

  static bool _hasPlainColor(Paint paint) =>
      paint.shader == null &&
      paint.maskFilter == null &&
      paint.colorFilter == null &&
      paint.imageFilter == null;

  // ── Append entry points ───────────────────────────────────────────────

  /// True when there are no queued or pending draw operations for this frame.
  bool get isEmpty =>
      _items.isEmpty &&
      _pointCount == 0 &&
      _openPointBatches.isEmpty &&
      _lineCount == 0 &&
      _openLineBatches.isEmpty &&
      _atlasCount == 0 &&
      _openImageBatches.isEmpty &&
      _pendingTextEntries.isEmpty &&
      _marks.isEmpty &&
      !_pendingShapeHasContent;

  /// Whether points painted with [paint] stand apart from the folded
  /// geometry — blurred, or a paint whose shader or filter is laid out in
  /// canvas coordinates. Opacity doesn't count: every point in a
  /// [Canvas.drawRawPoints] run blends on its own, so a translucent run
  /// draws exactly like its points one by one, wherever they overlap.
  bool _pointsAlone(Paint paint) => _blurLayer != null || !_plainPaint(paint);

  /// Whether a line painted with [paint] draws as its own item. Opacity only
  /// counts under a shadow: a run casts its shadow beneath all of its lines,
  /// where one by one each line's shadow would cover the lines before it.
  /// Otherwise a run draws exactly like its segments one by one —
  /// [Canvas.drawRawPoints] strokes and blends every segment on its own,
  /// measured identical on Skia and on Impeller for every cap.
  bool _lineAlone(Paint paint, bool opaque) =>
      _blurLayer != null ||
      !_plainPaint(paint) ||
      (!opaque && _activeShadow != null);

  /// How many point (or line) batches may stay open while [paintCount]
  /// paints have one.
  static int _openCoordBatchLimit(int paintCount) =>
      math.max(_leastOpenCoordBatches, paintCount * _openCoordBatchesPerPaint);

  /// How far a point of [paint] reaches from its centre, with the clearance
  /// two points need to count as apart: half its width if it is round, and
  /// as far as its corners if it is not.
  double _pointPad(Paint paint) =>
      _apartClearance +
      (paint.strokeWidth + _neonSpread) *
          (paint.strokeCap == StrokeCap.round ? 0.5 : 0.5 * math.sqrt2);

  double _linePad(Paint stroke) =>
      _apartClearance +
      flut5StrokeReach(stroke, stroke.strokeWidth + _neonSpread);

  /// Append a point to the auto-batch buffer. Consecutive calls with the same
  /// [paint] reference coalesce; a change in paint identity parks the open
  /// batch when safe so non-overlapping multi-colour points merge back into
  /// their colour's run, preserving exact z-order.
  ///
  /// An active drop shadow rides along on the batch (drawn once beneath the
  /// whole run) instead of forcing one item per point.
  ///
  /// Z-order is preserved: any pending line or shape batch flushes first.
  void appendPoint(double x, double y, Paint paint) {
    if (_clipRecordingPath == null &&
        _blurLayer == null &&
        _foldIsIdentity &&
        // Circles waiting in a fill run come before this point.
        _fillRunFill == null &&
        identical(_pendingPointPaint, paint) &&
        identical(_pendingPointShadow, _activeShadow)) {
      _ensurePointCapacity(_pointCount + 2);
      _pointBuffer[_pointCount++] = x;
      _pointBuffer[_pointCount++] = y;
      return;
    }
    if (_clipRecordingPath != null) {
      Flut5Console.printLater(
        'clip(): point() ignored inside clip callback — points have no area '
        'and cannot bound a mask region. Use circle() for dot-shaped masks.',
      );
      return;
    }
    final alone = _pointsAlone(paint);
    if (_pendingPointPaint == null) _flushMarks();
    _prepareGeometry(null, paint, points: true, alone: alone);
    paint = _foldStroke(paint)!;
    final transformedX = _foldX(x, y);
    y = _foldY(x, y);
    x = transformedX;
    if (_masksBlur(paint) && paint.strokeCap == StrokeCap.round) {
      final dot = Rect.fromLTRB(x, y, x, y);
      final standIn = Flut5SoftFill.ofDot(
        dot.center,
        paint.strokeWidth / 2,
        _blurSigma,
      );
      if (standIn != null) {
        _addSoftStroke(standIn, paint, dot);
        return;
      }
    }
    // Circles waiting in a fill run come before this point: they take their
    // place among the point batches first.
    if (_fillRunFill != null) {
      _flushShapes(keepsPointsOpen: true);
      _flushMarks();
    }
    if (_pendingPointPaint != null && !identical(_pendingPointPaint, paint)) {
      if (_tryJoinOrParkPointBatch(x, y, paint, alone)) return;
    }
    _flushLines();
    _flushShapes();
    _flushImages();
    _flushText();
    _pendingPointPaint = paint;
    _pendingPointShadow = _activeShadow;
    _ensurePointCapacity(_pointCount + 2);
    _pointBuffer[_pointCount++] = x;
    _pointBuffer[_pointCount++] = y;
    // Blurred points draw one by one — the run never grows past this point.
    if (_blurLayer != null) _addItem(_takePoints());
  }

  /// Files any unfiled points from the newest pending point batch into
  /// [_laterPointBoxes] under [batch].
  void _filePendingPointBoxes(int batch) {
    final pendingPaint = _pendingPointPaint;
    if (pendingPaint == null || _pointBoxFiledCount >= _pointCount) return;
    final pad = _pointPad(pendingPaint);
    final buf = _pointBuffer;
    for (int i = _pointBoxFiledCount; i < _pointCount; i += 2) {
      final px = buf[i], py = buf[i + 1];
      _laterPointBoxes.add(
        px - pad,
        py - pad,
        px + pad,
        py + pad,
        batch: batch,
      );
    }
    _pointBoxFiledCount = _pointCount;
  }

  /// Attempts to place `(x, y)` into an older open point batch for [paint]
  /// when clear of intervening batches, or parks the current pending batch
  /// behind a new one. Returns `true` if `(x, y)` was already appended to an
  /// older batch.
  bool _tryJoinOrParkPointBatch(double x, double y, Paint paint, bool alone) {
    if (_restingPointPaintChanges > 0) {
      _restingPointPaintChanges--;
      _flushPoints();
      return false;
    }
    final prevPaint = _pendingPointPaint!;
    if (!_mayReorderShapes || alone || _pointsAlone(prevPaint)) {
      _flushPoints();
      return false;
    }
    final newest = _openPointBatches.length;
    if (newest > 0) _filePendingPointBoxes(newest);

    final pad = _pointPad(paint);
    final left = x - pad;
    final top = y - pad;
    final right = x + pad;
    final bottom = y + pad;

    final older = _openPointBatchOfPaint[paint];
    if (older != null &&
        !_laterPointBoxes.overlaps(
          left,
          top,
          right,
          bottom,
          laterThan: older,
        )) {
      _openPointBatches[older].addPoint(x, y);
      if (older > 0) {
        _laterPointBoxes.add(left, top, right, bottom, batch: older);
      }
      _restingPointPaintChanges = _pointJoinTally.restAfterTry(joined: true);
      return true;
    }

    _restingPointPaintChanges = _pointJoinTally.restAfterTry(joined: false);
    if (_restingPointPaintChanges > 0) {
      _flushPoints();
      return false;
    }
    if (newest + 1 >= _openCoordBatchLimit(_openPointBatchOfPaint.length)) {
      _flushPoints();
      return false;
    }

    final parked = _takeCoordBatch(prevPaint, _pendingPointShadow);
    parked.addSlice(_pointBuffer, _pointCount);
    _openPointBatchOfPaint[prevPaint] = newest;
    _openPointBatches.add(parked);
    _pointCount = 0;
    _pointBoxFiledCount = 0;
    _pendingPointPaint = null;
    _pendingPointShadow = null;
    return false;
  }

  /// Append a line segment to the auto-batch buffer. Consecutive calls with
  /// the same [paint] reference coalesce into a single [MultiLineRenderItem]
  /// rendered with [Canvas.drawRawPoints]/[PointMode.lines]. Non-overlapping
  /// multi-colour lines also coalesce into open batches per paint.
  ///
  /// An active drop shadow rides along on the batch (drawn once beneath the
  /// whole run) instead of forcing one item per segment.
  void appendLine(double x1, double y1, double x2, double y2, Paint paint) {
    if (_clipRecordingPath == null &&
        _blurLayer == null &&
        !_hasDash &&
        _foldIsIdentity &&
        // Rects waiting in a fill run come before this line.
        _fillRunFill == null &&
        identical(_pendingLinePaint, paint) &&
        identical(_pendingLineShadow, _activeShadow)) {
      _ensureLineCapacity(_lineCount + 4);
      _lineBuffer[_lineCount++] = x1;
      _lineBuffer[_lineCount++] = y1;
      _lineBuffer[_lineCount++] = x2;
      _lineBuffer[_lineCount++] = y2;
      return;
    }
    if (_clipRecordingPath != null) {
      Flut5Console.printLater(
        'clip(): line() ignored inside clip callback — strokes have no area '
        'and cannot bound a mask region.',
      );
      return;
    }
    final opaque = paint.color.a == 1.0;
    final alone = _lineAlone(paint, opaque);
    if (_pendingLinePaint == null) _flushMarks();
    _prepareGeometry(null, paint, alone: alone);
    paint = _foldStroke(paint)!;
    final transformedX1 = _foldX(x1, y1);
    final transformedX2 = _foldX(x2, y2);
    y1 = _foldY(x1, y1);
    y2 = _foldY(x2, y2);
    x1 = transformedX1;
    x2 = transformedX2;
    if (_hasDash) {
      _emitDashed(
        _takeBatchPath()
          ..moveTo(x1, y1)
          ..lineTo(x2, y2),
        null,
        paint,
      );
      return;
    }
    if (alone) {
      final a = Offset(x1, y1), b = Offset(x2, y2);
      final standIn = _masksBlur(paint)
          ? Flut5SoftFill.ofLine(a, b, paint, _blurSigma)
          : null;
      if (standIn == null) {
        _addItem(LineRenderItem(a, b, paint, shadow: _activeShadow));
      } else {
        _addSoftStroke(standIn, paint, Rect.fromPoints(a, b));
      }
      return;
    }
    // Merge into an open shape batch that strokes with the identical paint:
    // a 2-point sub-path strokes the same as a PointMode.lines segment (caps
    // apply per sub-path, and its zero area adds nothing to the fill pass),
    // so `rect(); line(); rect();` stays one draw call instead of three
    // items. Exception: a *filled* batch under an active shadow casts its
    // shadow from the fill silhouette, which a zero-area line sub-path adds
    // nothing to — the line's shadow would vanish. Keep the line in the line
    // buffer there, where it casts its own stroke shadow. (Stroke-only
    // batches shadow via the stroke outline, so merging stays safe.)
    // A translucent line stays in the line buffer too: a translucent shape
    // batch only takes shapes that keep clear of each other.
    if (opaque &&
        _lineCount == 0 &&
        _openLineBatches.isEmpty &&
        _pendingTextEntries.isEmpty &&
        _pendingShapeHasContent &&
        identical(_pendingShapeStroke, paint) &&
        (_activeShadow == null || _pendingShapeFill == null)) {
      _addCircleRunToPath();
      _addRectRunToPath();
      _pendingShapePath!
        ..moveTo(x1, y1)
        ..lineTo(x2, y2);
      // The line strokes with the batch, after every fill — a later shape
      // drawn across it has to split off to cover it.
      if (_stacks(_pendingShapeFill, paint)) {
        _pendingShapeBoxes.add(x1, y1, x2, y2);
      } else if (_openBatches.isNotEmpty) {
        _shapePad = _linePad(paint);
        _keepNewestShapeBox(x1, y1, x2, y2);
      }
      return;
    }
    // Rects waiting in a fill run come before this line: they take their
    // place among the line batches first.
    if (_fillRunFill != null) {
      _flushShapes(keepsLinesOpen: true);
      _flushMarks();
    }
    if (_pendingLinePaint != null && !identical(_pendingLinePaint, paint)) {
      if (_tryJoinOrParkLineBatch(x1, y1, x2, y2, paint, alone)) return;
    }
    _flushPoints();
    _flushShapes();
    _flushImages();
    _flushText();
    _pendingLinePaint = paint;
    _pendingLineShadow = _activeShadow;
    _pendingLineIsRects = false;
    _ensureLineCapacity(_lineCount + 4);
    _lineBuffer[_lineCount++] = x1;
    _lineBuffer[_lineCount++] = y1;
    _lineBuffer[_lineCount++] = x2;
    _lineBuffer[_lineCount++] = y2;
  }

  /// Files any unfiled segments from the newest pending line batch into
  /// [_laterLineBoxes] under [batch].
  void _filePendingLineBoxes(int batch) {
    final pendingPaint = _pendingLinePaint;
    if (pendingPaint == null || _lineBoxFiledCount >= _lineCount) return;
    final buf = _lineBuffer;
    if (_pendingLineIsRects) {
      final half = pendingPaint.strokeWidth / 2;
      for (int i = _lineBoxFiledCount; i < _lineCount; i += 4) {
        _placeRectOfLine(buf[i], buf[i + 1], buf[i + 2], buf[i + 3], half);
        _keepRectBox(batch);
      }
    } else {
      final pad = _reachOfLine(pendingPaint);
      for (int i = _lineBoxFiledCount; i < _lineCount; i += 4) {
        final lx1 = buf[i], ly1 = buf[i + 1];
        final lx2 = buf[i + 2], ly2 = buf[i + 3];
        _laterLineBoxes.addSegment(lx1, ly1, lx2, ly2, pad, batch: batch);
      }
    }
    _lineBoxFiledCount = _lineCount;
  }

  /// How far a line of [paint] is kept from what is drawn between it and its
  /// batch. Next to rects, which bring no clearance of their own
  /// ([_placeRectBox]), a line brings theirs as well.
  double _reachOfLine(Paint paint) =>
      _rectsAmongLines ? _linePad(paint) + _apartClearance : _linePad(paint);

  /// Attempts to place `(x1, y1)-(x2, y2)` into an older open line batch for
  /// [paint] when clear of intervening batches, or parks the current pending
  /// batch behind a new one.
  bool _tryJoinOrParkLineBatch(
    double x1,
    double y1,
    double x2,
    double y2,
    Paint paint,
    bool alone, {
    bool isRect = false,
  }) {
    if (_restingLinePaintChanges > 0) {
      _restingLinePaintChanges--;
      _flushLines();
      return false;
    }
    final prevPaint = _pendingLinePaint!;
    if (!_mayReorderShapes ||
        alone ||
        _lineAlone(prevPaint, prevPaint.color.a == 1.0)) {
      _flushLines();
      return false;
    }
    final newest = _openLineBatches.length;
    if (newest > 0) _filePendingLineBoxes(newest);

    final older = _openLineBatchOfPaint[paint];
    if (older != null &&
        (isRect
            ? _rectKeepsClear(x1, y1, x2, y2, paint, older)
            : _lineKeepsClear(x1, y1, x2, y2, paint, older))) {
      _openLineBatches[older].addLine(x1, y1, x2, y2);
      _restingLinePaintChanges = _lineJoinTally.restAfterTry(joined: true);
      return true;
    }

    _restingLinePaintChanges = _lineJoinTally.restAfterTry(joined: false);
    if (_restingLinePaintChanges > 0) {
      _flushLines();
      return false;
    }
    if (newest + 1 >= _openCoordBatchLimit(_openLineBatchOfPaint.length)) {
      _flushLines();
      return false;
    }

    final parked = _takeCoordBatch(prevPaint, _pendingLineShadow);
    parked.addSlice(_lineBuffer, _lineCount);
    _openLineBatchOfPaint[prevPaint] = newest;
    _openLineBatches.add(parked);
    _lineCount = 0;
    _lineBoxFiledCount = 0;
    _pendingLinePaint = null;
    _pendingLineShadow = null;
    _pendingLineIsRects = false;
    return false;
  }

  /// Whether the line lands on nothing drawn since the batch [older] of its
  /// [paint] was parked, and keeps its place among them if so.
  bool _lineKeepsClear(
    double x1,
    double y1,
    double x2,
    double y2,
    Paint paint,
    int older,
  ) {
    final pad = _reachOfLine(paint);
    if (_laterLineBoxes.segmentOverlaps(
      x1,
      y1,
      x2,
      y2,
      pad,
      laterThan: older,
    )) {
      return false;
    }
    if (older > 0) {
      _laterLineBoxes.addSegment(x1, y1, x2, y2, pad, batch: older);
    }
    return true;
  }

  /// [_lineKeepsClear] for a rect drawn as the line down its middle.
  bool _rectKeepsClear(
    double x1,
    double y1,
    double x2,
    double y2,
    Paint paint,
    int older,
  ) {
    _placeRectOfLine(x1, y1, x2, y2, paint.strokeWidth / 2);
    if (_laterLineBoxes.overlaps(
      _rectBoxLeft,
      _rectBoxTop,
      _rectBoxRight,
      _rectBoxBottom,
      laterThan: older,
    )) {
      return false;
    }
    if (older > 0) _keepRectBox(older);
    return true;
  }

  /// Append a rectangle (or rounded rectangle) to the pending shape path.
  ///
  /// Falls back to a per-shape [RectRenderItem] when the paint can't be
  /// safely merged (shader, filter, non-srcOver blend, or translucent and
  /// too close to a shape in the batch).
  void appendRect(Rect rect, RRect? rrect, Paint? fill, Paint? stroke) {
    if (_joinsFillRun(fill, stroke) &&
        (rrect == null
            ? _addRectToFillRun(rect, fill!)
            : _addRRectToFillRun(rrect, fill!))) {
      return;
    }
    _prepareGeometry(fill, stroke);
    if (_foldHasLinear) {
      if (fill == null && stroke == null) return;
      if (rrect == null) {
        stroke = _foldStroke(stroke);
        if (stroke == null) rect = _clockwise(rect);
        final oriented = !_backwards(rect);
        final path = _beginShape(
          fill,
          stroke,
          _wantsBox(fill, stroke, oriented) ? _foldBounds(rect) : null,
          oriented: oriented,
          sharp: false,
        );
        path.moveTo(_foldX(rect.left, rect.top), _foldY(rect.left, rect.top));
        path.lineTo(_foldX(rect.right, rect.top), _foldY(rect.right, rect.top));
        path.lineTo(
          _foldX(rect.right, rect.bottom),
          _foldY(rect.right, rect.bottom),
        );
        path.lineTo(
          _foldX(rect.left, rect.bottom),
          _foldY(rect.left, rect.bottom),
        );
        path.close();
        _pendingShapeHasContent = true;
      } else if (rrect.width >= 0 && rrect.height >= 0) {
        final path = _beginTurnedShape(fill, stroke, rrect.outerRect);
        Flut5TurnedOutline.addRRect(
          path,
          rrect,
          _foldA,
          _foldB,
          _foldDx,
          _foldDy,
        );
        _pendingShapeHasContent = true;
      } else {
        _appendTransformedPath(
          _takeTransformPath()..addRRect(rrect),
          fill,
          stroke,
          localBounds: rrect.outerRect,
          oriented: false,
          mergesExactly: false,
          sharp: false,
        );
      }
      return;
    }
    if (_hasFoldOffset) {
      final off = Offset(_foldDx, _foldDy);
      rect = rect.shift(off);
      rrect = rrect?.shift(off);
    }
    if (_clipRecordingPath != null) {
      if (rrect != null) {
        _clipRecordingPath!.addRRect(rrect);
      } else {
        _clipRecordingPath!.addRect(_clockwise(rect));
      }
      return;
    }
    if (fill == null && stroke == null) return;
    if (_hasDash && stroke != null) {
      final outline = rrect != null
          ? (_takeBatchPath()..addRRect(rrect))
          : (_takeBatchPath()..addRect(rect));
      _emitDashed(outline, fill, stroke);
      return;
    }
    if (_drawnAlone(fill, stroke)) {
      final masked = _maskBlurredFill(fill, stroke);
      _addItem(
        RectRenderItem(
          rect,
          rrect,
          masked ?? fill,
          stroke,
          shadow: _activeShadow,
          soft: _softRect(rect, rrect, fill),
          fillBlur: masked == null ? 0 : _blurSigma,
        ),
        blurred: masked != null,
      );
      return;
    }
    if (rrect != null) {
      _beginShape(
        fill,
        stroke,
        rrect.outerRect,
        oriented: rrect.width >= 0 && rrect.height >= 0,
        mergesExactly: false,
        sharp: false,
      ).addRRect(rrect);
      if (_opensSoftBatch) _pendingSoft = _softRect(rect, rrect, fill);
    } else {
      if (stroke == null) rect = _clockwise(rect);
      final path = _beginShape(
        fill,
        stroke,
        rect,
        oriented: !_backwards(rect),
        sharp: false,
        plainRect: true,
      );
      if (_opensSoftBatch) _pendingSoft = _softRect(rect, null, fill);
      if (_rectRunOpen && identical(path, _pendingShapePath)) {
        _keepRunRect(rect);
      } else {
        path.addRect(rect);
      }
    }
    _pendingShapeHasContent = true;
  }

  /// Append a circle to the pending shape path.
  void appendCircle(Offset center, double radius, Paint? fill, Paint? stroke) {
    appendCircleCoords(center.dx, center.dy, radius, fill, stroke);
  }

  /// Append a circle from raw coordinates without allocating an intermediate
  /// [Offset] on the batched fast path.
  void appendCircleCoords(
    double cx,
    double cy,
    double radius,
    Paint? fill,
    Paint? stroke,
  ) {
    if (_joinsFillRun(fill, stroke) &&
        _addCircleToFillRun(cx, cy, radius, fill!)) {
      return;
    }
    final alone =
        _drawnAlone(fill, stroke, circle: true) ||
        _hasFullLight(radius, stroke);
    _prepareGeometry(fill, stroke, alone: alone);
    if (_foldHasLinear) {
      if (fill == null && stroke == null) return;
      final px = _foldX(cx, cy);
      final py = _foldY(cx, cy);
      final r = radius * _foldScale;
      final oval = Rect.fromLTRB(px - r, py - r, px + r, py + r);
      final path = _beginShape(
        fill,
        _foldStroke(stroke),
        oval,
        mergesExactly: false,
        sharp: false,
        circleRadius: r,
      );
      if (_circleRunOpen && identical(path, _pendingShapePath)) {
        _keepRunCircle(px, py);
      } else {
        path.addOval(oval);
      }
      _pendingShapeHasContent = true;
      return;
    }
    if (_hasFoldOffset) {
      cx += _foldDx;
      cy += _foldDy;
    }
    if (_clipRecordingPath != null) {
      _clipRecordingPath!.addOval(
        Rect.fromLTRB(cx - radius, cy - radius, cx + radius, cy + radius),
      );
      return;
    }
    if (fill == null && stroke == null) return;
    if (_hasDash && stroke != null) {
      _emitDashed(
        _takeBatchPath()..addOval(
          Rect.fromLTRB(cx - radius, cy - radius, cx + radius, cy + radius),
        ),
        fill,
        stroke,
      );
      return;
    }
    if (alone) {
      final masked = _maskBlurredFill(fill, stroke);
      _addItem(
        CircleRenderItem(
          Offset(cx, cy),
          radius,
          masked ?? fill,
          stroke,
          shadow: _activeShadow,
          fillBlur: masked == null ? 0 : _blurSigma,
        ),
        blurred: masked != null,
      );
      return;
    }
    final oval = Rect.fromLTRB(
      cx - radius,
      cy - radius,
      cx + radius,
      cy + radius,
    );
    final path = _beginShape(
      fill,
      stroke,
      oval,
      mergesExactly: false,
      sharp: false,
      circleRadius: radius,
    );
    if (_circleRunOpen && identical(path, _pendingShapePath)) {
      _keepRunCircle(cx, cy);
    } else {
      path.addOval(oval);
    }
    if (_opensSoftBatch) {
      _pendingSoft = Flut5SoftFill.ofCircle(Offset(cx, cy), radius);
    }
    _pendingShapeHasContent = true;
  }

  /// Append an ellipse (oval) to the pending shape path.
  void appendEllipse(Rect rect, Paint? fill, Paint? stroke) {
    if (_joinsFillRun(fill, stroke) && _addEllipseToFillRun(rect, fill!)) {
      return;
    }
    _prepareGeometry(fill, stroke);
    if (_foldHasLinear) {
      if (fill == null && stroke == null) return;
      final path = _beginTurnedShape(fill, stroke, rect);
      if (path is Flut5TracedPath) {
        path.addTurnedOval(rect, _foldA, _foldB, _foldDx, _foldDy);
      } else {
        Flut5TurnedOutline.addOval(
          path,
          rect,
          _foldA,
          _foldB,
          _foldDx,
          _foldDy,
        );
      }
      _pendingShapeHasContent = true;
      return;
    }
    if (_hasFoldOffset) {
      rect = rect.shift(Offset(_foldDx, _foldDy));
    }
    if (_clipRecordingPath != null) {
      _clipRecordingPath!.addOval(_clockwise(rect));
      return;
    }
    if (fill == null && stroke == null) return;
    if (_hasDash && stroke != null) {
      _emitDashed(_takeBatchPath()..addOval(rect), fill, stroke);
      return;
    }
    if (_drawnAlone(fill, stroke)) {
      final masked = _maskBlurredFill(fill, stroke);
      _addItem(
        EllipseRenderItem(
          rect,
          masked ?? fill,
          stroke,
          shadow: _activeShadow,
          soft: _softEllipse(rect, fill),
          fillBlur: masked == null ? 0 : _blurSigma,
        ),
        blurred: masked != null,
      );
      return;
    }
    if (stroke == null) rect = _clockwise(rect);
    _beginShape(
      fill,
      stroke,
      rect,
      oriented: !_backwards(rect),
      mergesExactly: false,
      sharp: false,
    ).addOval(rect);
    if (_opensSoftBatch) _pendingSoft = _softEllipse(rect, fill);
    _pendingShapeHasContent = true;
  }

  /// Append an arc to the pending shape path.
  ///
  /// When [useCenter] is true, the arc is connected to the centre of [rect]
  /// (pie slice). Open arcs are added as a new sub-path via [Path.arcTo] with
  /// `forceMoveTo: true` so they don't connect to the previous sub-path.
  void appendArc(
    Rect rect,
    double startAngle,
    double sweepAngle,
    bool useCenter,
    Paint? fill,
    Paint? stroke,
  ) {
    // A backwards sweep (or a mirrored oval) traces the arc counter-clockwise.
    final oriented = sweepAngle >= 0 && rect.width >= 0 && rect.height >= 0;
    // Blurred it goes as a path, for what stands in for that. Not beyond a full
    // turn though, where a path starts over and an arc stays a full oval.
    if (stroke == null && sweepAngle.abs() < 2 * math.pi && _softens(fill)) {
      final path = _takeBatchPath();
      _addArcTo(path, rect, startAngle, sweepAngle, useCenter);
      appendShapePath(path, fill, null, oriented: oriented);
      return;
    }
    if (oriented &&
        _joinsFillRun(fill, stroke) &&
        _addArcToFillRun(rect, startAngle, sweepAngle, useCenter, fill!)) {
      return;
    }
    _prepareGeometry(fill, stroke);
    if (_foldHasLinear) {
      if (rect.width == rect.height) {
        if (fill == null && stroke == null) return;
        // Turning a round one only moves where it starts.
        _addArcTo(
          _beginTurnedShape(
            fill,
            stroke,
            rect,
            oriented: oriented,
            mergesExactly: true,
            sharp: useCenter,
          ),
          _foldedSquare(rect),
          startAngle + math.atan2(_foldB, _foldA),
          sweepAngle,
          useCenter,
        );
        _pendingShapeHasContent = true;
        return;
      }
      final path = _takeTransformPath();
      _addArcTo(path, rect, startAngle, sweepAngle, useCenter);
      _appendTransformedPath(
        path,
        fill,
        stroke,
        localBounds: rect,
        oriented: oriented,
        sharp: useCenter,
      );
      return;
    }
    if (_hasFoldOffset) {
      rect = rect.shift(Offset(_foldDx, _foldDy));
    }
    if (_clipRecordingPath != null) {
      _addArcTo(_clipRecordingPath!, rect, startAngle, sweepAngle, useCenter);
      return;
    }
    if (fill == null && stroke == null) return;
    if (_hasDash && stroke != null) {
      final outline = _takeBatchPath();
      _addArcTo(outline, rect, startAngle, sweepAngle, useCenter);
      _emitDashed(outline, fill, stroke);
      return;
    }
    if (_drawnAlone(fill, stroke)) {
      final masked = _maskBlurredFill(fill, stroke);
      _addItem(
        ArcRenderItem(
          rect,
          startAngle,
          sweepAngle,
          useCenter,
          masked ?? fill,
          stroke,
          shadow: _activeShadow,
          fillBlur: masked == null ? 0 : _blurSigma,
        ),
        blurred: masked != null,
      );
      return;
    }
    // The whole oval's box: an arc and its pie slice both stay inside it.
    final path = _beginShape(
      fill,
      stroke,
      rect,
      oriented: oriented,
      sharp: useCenter,
    );
    _addArcTo(path, rect, startAngle, sweepAngle, useCenter);
    _pendingShapeHasContent = true;
  }

  static void _addArcTo(
    Path path,
    Rect rect,
    double startAngle,
    double sweepAngle,
    bool useCenter,
  ) {
    if (useCenter) path.moveTo(rect.center.dx, rect.center.dy);
    path.arcTo(rect, startAngle, sweepAngle, !useCenter);
    if (useCenter) path.close();
  }

  /// Append a pre-built [Path] as a new sub-path of the pending shape batch.
  ///
  /// Used by the vertex API to merge custom shapes with surrounding basic
  /// shapes when [paint] identity matches. Falls back to a per-shape
  /// [PathRenderItem] when the paint can't be safely merged.
  ///
  /// Pass [oriented] when every contour of [path] is known to wind clockwise
  /// on screen, the way rects and ovals are added. Without it a filled [path]
  /// only shares a batch with shapes it does not overlap, since opposite
  /// windings would cancel into a hole.
  ///
  /// [path] is copied when it merges and kept when it does not — see
  /// [mergesShapePath] before handing over one that will be reused.
  ///
  /// [corners] are those of a [path] that is a polygon, as [cornerCount] pairs
  /// of `x, y`. A blur is faster for knowing them, and so is a mesh, which also
  /// has to know whether the outline [isClosed].
  void appendShapePath(
    Path path,
    Paint? fill,
    Paint? stroke, {
    bool oriented = false,
    List<double> corners = const [],
    int cornerCount = 0,
    bool isClosed = false,
  }) {
    final alone = _drawnAlone(fill, stroke);
    _prepareGeometry(fill, stroke, alone: alone);
    if (_foldHasLinear) {
      _appendTransformedPath(path, fill, stroke, oriented: oriented);
      return;
    }
    final off = _hasFoldOffset ? Offset(_foldDx, _foldDy) : Offset.zero;
    if (_clipRecordingPath != null) {
      _clipRecordingPath!.addPath(Flut5TracedPath.realOf(path), off);
      return;
    }
    if (fill == null && stroke == null) return;
    if (_hasDash && stroke != null) {
      _emitDashed(
        off == Offset.zero ? path : (_takeBatchPath()..addPath(path, off)),
        fill,
        stroke,
      );
      return;
    }
    if (alone) {
      final masked = _maskBlurredFill(fill, stroke);
      _addItem(
        PathRenderItem(
          off == Offset.zero ? path : (_takeBatchPath()..addPath(path, off)),
          masked ?? fill,
          stroke,
          shadow: _activeShadow,
          soft: _softOutline(path, corners, cornerCount, fill, off),
          fillBlur: masked == null ? 0 : _blurSigma,
          corners: isClosed || stroke == null
              ? _cornersForMesh(corners, cornerCount, off)
              : null,
        ),
        blurred: masked != null,
      );
      return;
    }
    final pending = _beginShape(
      fill,
      stroke,
      _needsBox(fill, stroke, oriented) ? path.getBounds().shift(off) : null,
      oriented: oriented,
    );
    pending.addPath(path, off);
    if (_opensSoftBatch) {
      _pendingSoft = _softOutline(path, corners, cornerCount, fill, off);
    }
    _pendingShapeHasContent = true;
  }

  /// Append the polygon through [count] corners, the `x, y` pairs at the
  /// start of [points], to the pending shape batch: what [appendShapePath]
  /// does with a path of them, without making that path. Copying one costs
  /// more than the corners do, above all on the web, where the copy is a
  /// second native path.
  ///
  /// Only for paints [joinsShapeBatch] accepts. With [reversed] the corners go
  /// in last to first; [oriented] as in [appendShapePath].
  void appendCorners(
    Float64List points,
    int count,
    Paint? fill,
    Paint? stroke, {
    required bool close,
    bool reversed = false,
    bool oriented = false,
  }) {
    final length = count * 2;
    if (oriented &&
        count <= Flut5FillRun.mostCorners &&
        _joinsFillRun(fill, stroke)) {
      _runCorners.setRange(0, length, points);
      if (_addPolygonToFillRun(length, fill!, reversed: reversed)) return;
    }
    _prepareGeometry(fill, stroke, alone: false);
    if (_corners.length < length) _corners = Float32List(length * 2);
    final corners = _corners;
    for (var i = 0; i < length; i++) {
      corners[i] = points[i];
    }
    if (_foldHasLinear) stroke = _foldStroke(stroke);
    final bounds = _wantsBox(fill, stroke, oriented)
        ? _foldedCornerBounds(length)
        : null;
    final path = _beginShape(fill, stroke, bounds, oriented: oriented);
    if (!_foldIsIdentity) _foldCorners(length);
    _addCornersTo(path, length, close: close, reversed: reversed);
    if (_opensSoftBatch) {
      _pendingSoft = _softCorners(corners, count, fill, Offset.zero);
    }
    _pendingShapeHasContent = true;
  }

  /// Moves and turns the first [length] numbers in [_corners] by the fold.
  ///
  /// In single precision and rounding after every step, as a path does when
  /// it is added with a matrix. In doubles a corner would now and then land a
  /// hair's breadth away, and an edge pixel come out a shade off.
  void _foldCorners(int length) {
    final corners = _corners, step = _cornerStep;
    step[0] = _foldDx;
    step[1] = _foldDy;
    final dx = step[0], dy = step[1];
    if (!_foldHasLinear) {
      for (var i = 0; i < length; i += 2) {
        corners[i] += dx;
        corners[i + 1] += dy;
      }
      return;
    }
    step[0] = _foldA;
    step[1] = _foldB;
    final a = step[0], b = step[1];
    for (var i = 0; i < length; i += 2) {
      final x = corners[i], y = corners[i + 1];
      step[0] = x * a;
      step[1] = y * -b;
      step[2] = step[0] + step[1];
      corners[i] = step[2] + dx;
      step[0] = y * a;
      step[1] = x * b;
      step[2] = step[0] + step[1];
      corners[i + 1] = step[2] + dy;
    }
  }

  /// Box of the first [length] numbers in [_corners] once folded, to be read
  /// before [_foldCorners].
  Rect _foldedCornerBounds(int length) {
    final corners = _corners;
    double left = corners[0], top = corners[1];
    double right = left, bottom = top;
    for (var i = 2; i < length; i += 2) {
      final x = corners[i], y = corners[i + 1];
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
    }
    final box = Rect.fromLTRB(left, top, right, bottom);
    return _foldHasLinear ? _foldBounds(box) : box.translate(_foldDx, _foldDy);
  }

  void _addCornersTo(
    Path path,
    int length, {
    required bool close,
    required bool reversed,
  }) {
    final corners = _corners;
    final first = reversed ? length - 2 : 0;
    final step = reversed ? -2 : 2;
    if (addsWholePolygons) {
      path.addPolygon([
        for (var i = first; i >= 0 && i < length; i += step)
          Offset(corners[i], corners[i + 1]),
      ], close);
      return;
    }
    path.moveTo(corners[first], corners[first + 1]);
    for (var i = first + step; i >= 0 && i < length; i += step) {
      path.lineTo(corners[i], corners[i + 1]);
    }
    if (close) path.close();
  }

  /// True when a shape painted with [fill] and [stroke] goes into the pending
  /// shape batch, rather than into a clip mask or an item of its own.
  bool joinsShapeBatch(Paint? fill, Paint? stroke) =>
      _clipRecordingPath == null &&
      (fill != null || stroke != null) &&
      !(_hasDash && stroke != null) &&
      !_drawnAlone(fill, stroke);

  /// True when [appendShapePath] would copy a path painted with [fill] and
  /// [stroke] into a batch or clip mask rather than keep the [Path] object —
  /// i.e. when the caller may reuse one scratch path for every shape.
  bool mergesShapePath(Paint? fill, Paint? stroke) {
    if (_clipRecordingPath != null) return true;
    if (fill == null && stroke == null) return true;
    if (_hasDash && stroke != null) return false;
    return !_drawnAlone(fill, stroke);
  }

  /// Append a bitmap blit sampling [src] (image pixels) into [dst] (user
  /// coordinates).
  ///
  /// Compatible same-image runs use an atlas, baking folded translation,
  /// rotation and uniform scale into each sprite. Other operations preserve
  /// draw order by closing the run. Shadows and non-proportional sizes keep
  /// their individual canvas rendering.
  void appendImage(
    ui.Image image,
    Rect src,
    Rect dst,
    BlendMode blendMode, {
    Color? tint,
    FilterQuality filterQuality = FilterQuality.medium,
    bool transparentBorder = false,
  }) {
    appendImageCoords(
      image,
      src.left,
      src.top,
      src.right,
      src.bottom,
      dst.left,
      dst.top,
      dst.width,
      dst.height,
      blendMode,
      tint: tint,
      filterQuality: filterQuality,
      transparentBorder: transparentBorder,
    );
  }

  /// Zero-allocation scalar variant of [appendImage] used by `Flut5ImageMixin`.
  ///
  /// Avoids intermediate [Rect] and [Offset] allocations on the hot atlas
  /// batching path by tracking destination bounds and first-sprite coordinates
  /// as plain doubles until flush.
  void appendImageCoords(
    ui.Image image,
    double srcL,
    double srcT,
    double srcR,
    double srcB,
    double dstX,
    double dstY,
    double dstW,
    double dstH,
    BlendMode blendMode, {
    Color? tint,
    FilterQuality filterQuality = FilterQuality.medium,
    bool transparentBorder = false,
  }) {
    if (_clipRecordingPath != null) {
      Flut5Console.printLater(
        'clip(): image() ignored inside clip callback — a bitmap has no '
        'outline to build a mask from. Use rect() to mask the region the '
        'image occupies.',
      );
      return;
    }
    _layStretch();
    final srcW = srcR - srcL;
    final srcH = srcB - srcT;
    if (!_canAtlasCoords(srcW, srcH, dstW, dstH)) {
      if (_foldHasLinear) _materializeTransforms();
      final placed = _hasFoldOffset
          ? Rect.fromLTWH(dstX + _foldDx, dstY + _foldDy, dstW, dstH)
          : Rect.fromLTWH(dstX, dstY, dstW, dstH);
      _holdImage(image);
      _addItem(
        ImageRenderItem(
          image: image,
          src: Rect.fromLTRB(srcL, srcT, srcR, srcB),
          dst: placed,
          blendMode: blendMode,
          shadow: _activeShadow,
          tint: tint,
          filterQuality: filterQuality,
        ),
      );
      return;
    }

    final dstR = dstX + dstW;
    final dstB = dstY + dstH;
    final double pL, pT, pR, pB;
    if (_foldHasLinear) {
      final x0 = _foldX(dstX, dstY), y0 = _foldY(dstX, dstY);
      final x1 = _foldX(dstR, dstY), y1 = _foldY(dstR, dstY);
      final x2 = _foldX(dstR, dstB), y2 = _foldY(dstR, dstB);
      final x3 = _foldX(dstX, dstB), y3 = _foldY(dstX, dstB);
      pL = math.min(math.min(x0, x1), math.min(x2, x3));
      pT = math.min(math.min(y0, y1), math.min(y2, y3));
      pR = math.max(math.max(x0, x1), math.max(x2, x3));
      pB = math.max(math.max(y0, y1), math.max(y2, y3));
    } else if (_hasFoldOffset) {
      pL = dstX + _foldDx;
      pT = dstY + _foldDy;
      pR = dstR + _foldDx;
      pB = dstB + _foldDy;
    } else {
      pL = dstX;
      pT = dstY;
      pR = dstR;
      pB = dstB;
    }
    final ratio = dstW / srcW;
    final scos = _foldA * ratio;
    final ssin = _foldB * ratio;
    final tx = _foldX(dstX, dstY);
    final ty = _foldY(dstX, dstY);
    final hasRot = _foldB != 0 && !transparentBorder;

    final endsRun =
        _pendingAtlasImage != null &&
        (!identical(_pendingAtlasImage, image) ||
            _pendingAtlasBlend != blendMode ||
            _pendingAtlasFilterQuality != filterQuality);
    // Only batches that stay open ask for the box.
    if (_openImageBatches.isNotEmpty ||
        (endsRun && _restingImageChanges == 0)) {
      _placeImageBox(pL, pT, pR, pB, isUpright: _foldB == 0);
    }
    if (endsRun) {
      if (_tryJoinOrParkImageBatchCoords(
        image,
        srcL,
        srcT,
        srcR,
        srcB,
        pL,
        pT,
        pR,
        pB,
        blendMode,
        tint,
        filterQuality,
        scos,
        ssin,
        tx,
        ty,
        hasRot,
      )) {
        return;
      }
    }
    // Before anything else works out a box of its own.
    if (_openImageBatches.isNotEmpty) _keepNewestImageBox();
    _flushPoints();
    _flushLines();
    _flushShapes();
    _flushText();

    // A new run holds its bitmap once; sprites joining it ride on that hold.
    if (_pendingAtlasImage == null) _holdImage(image);
    _pendingAtlasImage = image;
    _pendingAtlasBlend = blendMode;
    _pendingAtlasFilterQuality = filterQuality;
    _ensureAtlasCapacity(_atlasCount + 1);
    final i = _atlasCount * 4;
    _atlasTransforms[i] = scos;
    _atlasTransforms[i + 1] = ssin;
    if (hasRot) _atlasHasRotation = true;
    _atlasTransforms[i + 2] = tx;
    _atlasTransforms[i + 3] = ty;
    _atlasRects[i] = srcL;
    _atlasRects[i + 1] = srcT;
    _atlasRects[i + 2] = srcR;
    _atlasRects[i + 3] = srcB;
    if (tint != null || _atlasHasTint) {
      _ensureAtlasColorCapacity(_atlasCount + 1);
      if (!_atlasHasTint) {
        _atlasColors.fillRange(0, _atlasCount, 0xFFFFFFFF);
        _atlasHasTint = true;
      }
      _atlasColors[_atlasCount] = tint?.toARGB32() ?? 0xFFFFFFFF;
    }
    if (_atlasCount == 0) {
      _firstSrcL = srcL;
      _firstSrcT = srcT;
      _firstSrcR = srcR;
      _firstSrcB = srcB;
      if (_foldHasLinear) {
        _firstDstL = dstX;
        _firstDstT = dstY;
        _firstDstR = dstR;
        _firstDstB = dstB;
        _atlasFirstFold = _snapshotFold();
      } else {
        _firstDstL = pL;
        _firstDstT = pT;
        _firstDstR = pR;
        _firstDstB = pB;
        _atlasFirstFold = null;
      }
      _atlasFirstTint = tint;
      _atlasMinX = pL;
      _atlasMinY = pT;
      _atlasMaxX = pR;
      _atlasMaxY = pB;
    } else {
      if (pL < _atlasMinX) _atlasMinX = pL;
      if (pT < _atlasMinY) _atlasMinY = pT;
      if (pR > _atlasMaxX) _atlasMaxX = pR;
      if (pB > _atlasMaxY) _atlasMaxY = pB;
    }
    _atlasCount++;
  }

  /// Works out the box an image with these bounds may share with nothing
  /// drawn between it and its batch: that of a rect of the same place when
  /// the image is upright, so that the tiles of a map, which touch, can share
  /// calls ([_placeRectBox]), and its bounds with the clearance of every
  /// shape around them when it is turned.
  void _placeImageBox(
    double pL,
    double pT,
    double pR,
    double pB, {
    required bool isUpright,
  }) {
    final left = math.min(pL, pR), right = math.max(pL, pR);
    final top = math.min(pT, pB), bottom = math.max(pT, pB);
    if (isUpright) {
      _placeRectBox(left, top, right, bottom);
      return;
    }
    _rectBoxLeft = left - _apartClearance;
    _rectBoxTop = top - _apartClearance;
    _rectBoxRight = right + _apartClearance;
    _rectBoxBottom = bottom + _apartClearance;
  }

  /// Keeps the box that [_placeImageBox] worked out for the image that just
  /// joined the newest batch, to be filed once another batch asks.
  void _keepNewestImageBox() {
    final offset = _newestAtlasBoxCount * 4;
    if (offset == _newestAtlasBoxes.length) {
      _newestAtlasBoxes = Float64List(offset * 2)
        ..setRange(0, offset, _newestAtlasBoxes);
    }
    _newestAtlasBoxes[offset] = _rectBoxLeft;
    _newestAtlasBoxes[offset + 1] = _rectBoxTop;
    _newestAtlasBoxes[offset + 2] = _rectBoxRight;
    _newestAtlasBoxes[offset + 3] = _rectBoxBottom;
    _newestAtlasBoxCount++;
  }

  void _fileNewestAtlasBoxes(int batch) {
    final boxes = _newestAtlasBoxes;
    for (int o = 0, end = _newestAtlasBoxCount * 4; o < end; o += 4) {
      _laterImageBoxes.add(
        boxes[o],
        boxes[o + 1],
        boxes[o + 2],
        boxes[o + 3],
        batch: batch,
      );
    }
    _newestAtlasBoxCount = 0;
  }

  bool _tryJoinOrParkImageBatchCoords(
    ui.Image image,
    double srcL,
    double srcT,
    double srcR,
    double srcB,
    double pL,
    double pT,
    double pR,
    double pB,
    BlendMode blendMode,
    Color? tint,
    FilterQuality filterQuality,
    double scos,
    double ssin,
    double tx,
    double ty,
    bool hasRot,
  ) {
    if (_restingImageChanges > 0) {
      _restingImageChanges--;
      _flushImages();
      return false;
    }
    if (!_mayReorderShapes ||
        blendMode != BlendMode.srcOver ||
        _pendingAtlasBlend != BlendMode.srcOver) {
      _flushImages();
      return false;
    }
    final newest = _openImageBatches.length;
    if (newest > 0) _fileNewestAtlasBoxes(newest);

    final left = _rectBoxLeft, top = _rectBoxTop;
    final right = _rectBoxRight, bottom = _rectBoxBottom;

    final older = _openImageBatchOfImage[image];
    if (older != null &&
        _openImageBatches[older].filterQuality == filterQuality &&
        !_laterImageBoxes.overlaps(
          left,
          top,
          right,
          bottom,
          laterThan: older,
        )) {
      _openImageBatches[older].addSpriteCoords(
        scos,
        ssin,
        tx,
        ty,
        srcL,
        srcT,
        srcR,
        srcB,
        pL,
        pT,
        pR,
        pB,
        hasRot,
        tint,
      );
      if (older > 0) {
        _laterImageBoxes.add(left, top, right, bottom, batch: older);
      }
      _restingImageChanges = _imageJoinTally.restAfterTry(joined: true);
      return true;
    }

    _restingImageChanges = _imageJoinTally.restAfterTry(joined: false);
    if (_restingImageChanges > 0) {
      _flushImages();
      return false;
    }
    if (newest + 1 >=
        math.max(
          _leastOpenImageBatches,
          _openImageBatchOfImage.length * _openBatchesPerImage,
        )) {
      _flushImages();
      return false;
    }

    final prevImage = _pendingAtlasImage!;
    final parked = _takeImageBatch(
      image: prevImage,
      blendMode: _pendingAtlasBlend,
      filterQuality: _pendingAtlasFilterQuality,
      firstSrc: Rect.fromLTRB(_firstSrcL, _firstSrcT, _firstSrcR, _firstSrcB),
      firstDst: Rect.fromLTRB(_firstDstL, _firstDstT, _firstDstR, _firstDstB),
      firstFold: _atlasFirstFold,
      firstTint: _atlasFirstTint,
      minX: _atlasMinX,
      minY: _atlasMinY,
      maxX: _atlasMaxX,
      maxY: _atlasMaxY,
      hasRotation: _atlasHasRotation,
    );
    parked.addSlices(
      _atlasTransforms,
      _atlasRects,
      _atlasHasTint ? _atlasColors : null,
      _atlasCount,
    );
    _openImageBatchOfImage[prevImage] = newest;
    _openImageBatches.add(parked);
    _atlasCount = 0;
    _atlasHasRotation = false;
    _atlasHasTint = false;
    _atlasFirstTint = null;
    _pendingAtlasImage = null;
    _atlasFirstFold = null;
    return false;
  }

  /// Whether a blit of [srcW]×[srcH] into [dstW]×[dstH] can join an atlas run.
  bool _canAtlasCoords(double srcW, double srcH, double dstW, double dstH) {
    if (_activeShadow != null || _blurLayer != null) return false;
    if (srcW <= 0 || srcH <= 0) return false;
    if (!dstW.isFinite || !dstH.isFinite) return false;
    final scaleX = dstW / srcW;
    final scaleY = dstH / srcH;
    final absX = scaleX.abs();
    final absY = scaleY.abs();
    final larger = absX > absY ? absX : absY;
    return (scaleX - scaleY).abs() <= _atlasScaleTolerance * larger;
  }

  /// Materializes open and pending image runs.
  ///
  /// A run of one keeps drawImageRect and its original double coordinates.
  /// Its folded transform, if any, is captured in an owned wrapper.
  void _flushImages() {
    _newestAtlasBoxCount = 0;
    if (_openImageBatches.isNotEmpty) {
      for (final batch in _openImageBatches) {
        if (batch.count == 1) {
          final item = ImageRenderItem(
            image: batch.image!,
            src: batch.firstSrc!,
            dst: batch.firstDst!,
            blendMode: batch.blendMode,
            tint: batch.firstTint,
            filterQuality: batch.filterQuality,
          );
          final fold = batch.firstFold;
          _items.add(
            fold == null ? item : _TransformedImageRenderItem(item, fold),
          );
        } else {
          final len = batch.count * 4;
          _items.add(
            ImageAtlasRenderItem(
              image: batch.image!,
              transforms: _allocArenaCopy(batch.transforms, len),
              preserveRotatedEdges: batch.hasRotation,
              rects: _allocArenaCopy(batch.rects, len),
              blendMode: batch.blendMode,
              colors: batch.hasTint
                  ? _allocIntArenaCopy(batch.colors, batch.count)
                  : null,
              filterQuality: batch.filterQuality,
              bounds: batch.boundsRect,
            ),
          );
        }
      }
      _releaseImageBatches(_openImageBatches);
      _openImageBatchOfImage.clear();
      _laterImageBoxes.clear();
    }
    if (_atlasCount == 0) return;
    final image = _pendingAtlasImage!;
    if (_atlasCount == 1) {
      final item = ImageRenderItem(
        image: image,
        src: Rect.fromLTRB(_firstSrcL, _firstSrcT, _firstSrcR, _firstSrcB),
        dst: Rect.fromLTRB(_firstDstL, _firstDstT, _firstDstR, _firstDstB),
        blendMode: _pendingAtlasBlend,
        tint: _atlasFirstTint,
        filterQuality: _pendingAtlasFilterQuality,
      );
      final fold = _atlasFirstFold;
      _items.add(fold == null ? item : _TransformedImageRenderItem(item, fold));
    } else {
      final len = _atlasCount * 4;
      _items.add(
        ImageAtlasRenderItem(
          image: image,
          transforms: _allocArenaCopy(_atlasTransforms, len),
          preserveRotatedEdges: _atlasHasRotation,
          rects: _allocArenaCopy(_atlasRects, len),
          blendMode: _pendingAtlasBlend,
          colors: _atlasHasTint
              ? _allocIntArenaCopy(_atlasColors, _atlasCount)
              : null,
          filterQuality: _pendingAtlasFilterQuality,
          bounds: Rect.fromLTRB(_atlasMinX, _atlasMinY, _atlasMaxX, _atlasMaxY),
        ),
      );
    }
    _atlasCount = 0;
    _atlasHasRotation = false;
    _atlasHasTint = false;
    _atlasFirstTint = null;
    _pendingAtlasImage = null;
    _atlasFirstFold = null;
  }

  /// Bulk-append a packed `(x, y)` coordinate list to the auto-batch point
  /// buffer. Consecutive calls with the same [paint] reference coalesce into
  /// a single [MultiPointRenderItem]. Z-order is preserved: any pending line
  /// or shape batch flushes first.
  ///
  /// An active drop shadow rides along on the batch (drawn once beneath the
  /// whole run) instead of forcing a standalone item.
  void appendPoints(Float32List coords, Paint paint) {
    if (coords.isEmpty) return;
    if (_clipRecordingPath != null) {
      Flut5Console.printLater(
        'clip(): point() ignored inside clip callback — points have no area '
        'and cannot bound a mask region. Use circle() for dot-shaped masks.',
      );
      return;
    }
    _prepareGeometry(null, paint, points: true, alone: _pointsAlone(paint));
    paint = _foldStroke(paint)!;
    if (_pendingPointPaint != null && !identical(_pendingPointPaint, paint)) {
      _flushPoints();
    }
    _flushLines();
    _flushShapes();
    _flushMarks();
    _flushImages();
    _flushText();
    _pendingPointPaint = paint;
    _pendingPointShadow = _activeShadow;
    _ensurePointCapacity(_pointCount + coords.length);
    if (!_foldIsIdentity) {
      for (int i = 0; i + 1 < coords.length; i += 2) {
        _pointBuffer[_pointCount++] = _foldX(coords[i], coords[i + 1]);
        _pointBuffer[_pointCount++] = _foldY(coords[i], coords[i + 1]);
      }
    } else {
      _pointBuffer.setRange(_pointCount, _pointCount + coords.length, coords);
      _pointCount += coords.length;
    }
    // One call is one draw: under blur its points share a layer, alone.
    if (_blurLayer != null) _addItem(_takePoints());
  }

  /// Append a closed polygon (triangle, quad, etc.) defined by a sequence of
  /// (x, y) pairs as a new sub-path of the pending shape path.
  ///
  /// The first coordinate becomes a `moveTo`, the rest become `lineTo`, and
  /// the sub-path is closed.
  void appendPolyPath(
    List<double> xs,
    List<double> ys,
    Paint? fill,
    Paint? stroke,
  ) {
    assert(xs.length == ys.length && xs.length >= 2);
    final n = xs.length;
    _ensurePolyCapacity(n);
    for (int i = 0; i < n; i++) {
      _polyXs[i] = xs[i];
      _polyYs[i] = ys[i];
    }
    _appendPoly(n, fill, stroke);
  }

  /// Append a triangle without allocating coordinate lists — the hot-path
  /// variant of [appendPolyPath] used by `triangle()`.
  void appendTriangle(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
    Paint? fill,
    Paint? stroke,
  ) {
    _polyXs[0] = x1;
    _polyXs[1] = x2;
    _polyXs[2] = x3;
    _polyYs[0] = y1;
    _polyYs[1] = y2;
    _polyYs[2] = y3;
    _appendPoly(3, fill, stroke);
  }

  /// Append a quadrilateral without allocating coordinate lists — the
  /// hot-path variant of [appendPolyPath] used by `quad()`.
  void appendQuad(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
    double x4,
    double y4,
    Paint? fill,
    Paint? stroke,
  ) {
    _polyXs[0] = x1;
    _polyXs[1] = x2;
    _polyXs[2] = x3;
    _polyXs[3] = x4;
    _polyYs[0] = y1;
    _polyYs[1] = y2;
    _polyYs[2] = y3;
    _polyYs[3] = y4;
    _appendPoly(4, fill, stroke);
  }

  static const int _unitCircleCacheLimit = 64;
  static final List<Float64List?> _unitCircleCos = List.filled(
    _unitCircleCacheLimit + 1,
    null,
  );
  static final List<Float64List?> _unitCircleSin = List.filled(
    _unitCircleCacheLimit + 1,
    null,
  );

  static (Float64List, Float64List) _unitCircleTable(int n) {
    var cosTab = _unitCircleCos[n];
    var sinTab = _unitCircleSin[n];
    if (cosTab != null && sinTab != null) return (cosTab, sinTab);
    cosTab = Float64List(n);
    sinTab = Float64List(n);
    const start = -math.pi / 2;
    final step = 2 * math.pi / n;
    cosTab[0] = 0.0;
    sinTab[0] = -1.0;
    for (int i = 1; i < n; i++) {
      final a = start + i * step;
      cosTab[i] = math.cos(a);
      sinTab[i] = math.sin(a);
    }
    _unitCircleCos[n] = cosTab;
    _unitCircleSin[n] = sinTab;
    return (cosTab, sinTab);
  }

  /// Append a regular polygon with [sides] vertices on the circle of
  /// [radius] around ([cx], [cy]), first vertex pointing up — the hot-path
  /// variant of [appendPolyPath] used by `polygon()`.
  void appendRegularPolygon(
    double cx,
    double cy,
    double radius,
    int sides,
    Paint? fill,
    Paint? stroke,
  ) {
    assert(sides >= 3);
    _ensurePolyCapacity(sides);
    _polyXs[0] = cx;
    _polyYs[0] = cy - radius;
    if (sides <= _unitCircleCacheLimit) {
      final (cosTab, sinTab) = _unitCircleTable(sides);
      for (int i = 1; i < sides; i++) {
        _polyXs[i] = cx + radius * cosTab[i];
        _polyYs[i] = cy + radius * sinTab[i];
      }
    } else {
      const start = -math.pi / 2;
      final step = 2 * math.pi / sides;
      for (int i = 1; i < sides; i++) {
        final a = start + i * step;
        _polyXs[i] = cx + radius * math.cos(a);
        _polyYs[i] = cy + radius * math.sin(a);
      }
    }
    // Generated clockwise — no need to measure it.
    _appendPoly(sides, fill, stroke, turn: 1);
  }

  /// Append a [points]-pointed star centered at ([cx], [cy]), outer vertices
  /// on the circle of [outerRadius] and inner vertices on [innerRadius],
  /// first point up — the hot-path variant of [appendPolyPath] used by
  /// `star()`.
  void appendStar(
    double cx,
    double cy,
    double innerRadius,
    double outerRadius,
    int points,
    Paint? fill,
    Paint? stroke,
  ) {
    assert(points >= 3);
    final n = points * 2;
    _ensurePolyCapacity(n);
    _polyXs[0] = cx;
    _polyYs[0] = cy - outerRadius;
    if (n <= _unitCircleCacheLimit) {
      final (cosTab, sinTab) = _unitCircleTable(n);
      for (int i = 1; i < n; i++) {
        final r = i.isEven ? outerRadius : innerRadius;
        _polyXs[i] = cx + r * cosTab[i];
        _polyYs[i] = cy + r * sinTab[i];
      }
    } else {
      const start = -math.pi / 2;
      final step = math.pi / points;
      for (int i = 1; i < n; i++) {
        final r = i.isEven ? outerRadius : innerRadius;
        final a = start + i * step;
        _polyXs[i] = cx + r * math.cos(a);
        _polyYs[i] = cy + r * math.sin(a);
      }
    }
    // Clockwise as generated unless a negative radius folds it over itself.
    _appendPoly(
      n,
      fill,
      stroke,
      turn: innerRadius > 0 && outerRadius > 0 ? 1 : null,
    );
  }

  /// Shared polygon implementation reading the first [n] points from the
  /// poly scratch buffers. Applies the fold offset while building the path.
  ///
  /// [turn] is the polygon's winding as [_polyTurn] reports it, for callers
  /// that already know; left out, it is measured when a fill needs it.
  void _appendPoly(int n, Paint? fill, Paint? stroke, {int? turn}) {
    if (n <= Flut5FillRun.mostCorners && _joinsFillRun(fill, stroke)) {
      turn ??= _polyTurn(n);
      if (turn != 0) {
        for (var i = 0; i < n; i++) {
          _runCorners[i * 2] = _polyXs[i];
          _runCorners[i * 2 + 1] = _polyYs[i];
        }
        if (_addPolygonToFillRun(n * 2, fill!, reversed: turn < 0)) return;
      }
    }
    final alone = _drawnAlone(fill, stroke);
    _prepareGeometry(fill, stroke, alone: alone);
    stroke = _foldStroke(stroke);
    if (_clipRecordingPath != null) {
      _addPolyTo(_clipRecordingPath!, n, reversed: (turn ?? _polyTurn(n)) < 0);
      return;
    }
    if (fill == null && stroke == null) return;
    if (_hasDash && stroke != null) {
      final p = _takeBatchPath();
      _addPolyTo(p, n);
      _emitDashed(p, fill, stroke);
      return;
    }
    if (alone) {
      final p = _takeBatchPath();
      _addPolyTo(p, n);
      final masked = _maskBlurredFill(fill, stroke);
      _addItem(
        PathRenderItem(
          p,
          masked ?? fill,
          stroke,
          shadow: _activeShadow,
          soft: _softPoly(n, fill),
          fillBlur: masked == null ? 0 : _blurSigma,
          corners: _polyForMesh(n),
        ),
        blurred: masked != null,
      );
      return;
    }
    // Winding only matters to a fill, and not at all to a stacking or
    // translucent batch, which keeps every shape off every other anyway.
    if (fill != null && !_stacks(fill, stroke) && !_keepsApart(fill, stroke)) {
      turn ??= _polyTurn(n);
    }
    // A counter-clockwise polygon goes in backwards — the same fill, pixel
    // for pixel, and it now adds to the shapes it overlaps instead of
    // cancelling them. A stroke's anti-aliasing does depend on direction, so
    // a stroked one is left as given and kept off whatever it overlaps.
    final reversed = turn == -1 && stroke == null;
    final oriented = turn == null || turn == 1 || reversed;
    _addPolyTo(
      _beginShape(
        fill,
        stroke,
        _wantsBox(fill, stroke, oriented) ? _polyBounds(n) : null,
        oriented: oriented,
      ),
      n,
      reversed: reversed,
    );
    if (_opensSoftBatch) _pendingSoft = _softPoly(n, fill);
    _pendingShapeHasContent = true;
  }

  /// Which way the first [n] scratch points wind: `1` clockwise on screen
  /// (the direction rects and ovals are added in), `-1` counter-clockwise,
  /// `0` when the polygon does not keep turning one way around the average
  /// of its points — it may cross itself, so no single direction describes it.
  ///
  /// Sweeping one way around a point is what makes every region the polygon
  /// encloses wind with the same sign, which is all a batch needs. It holds
  /// for every triangle and convex polygon, and for stars and blobs.
  int _polyTurn(int n) {
    double cx = 0, cy = 0;
    for (int i = 0; i < n; i++) {
      cx += _polyXs[i];
      cy += _polyYs[i];
    }
    cx /= n;
    cy /= n;
    bool cw = false, ccw = false;
    double px = _polyXs[n - 1] - cx, py = _polyYs[n - 1] - cy;
    for (int i = 0; i < n; i++) {
      final qx = _polyXs[i] - cx, qy = _polyYs[i] - cy;
      final cross = px * qy - py * qx;
      if (cross > 0) {
        cw = true;
      } else if (cross < 0) {
        ccw = true;
      }
      px = qx;
      py = qy;
    }
    if (cw && ccw) return 0;
    return ccw ? -1 : 1;
  }

  /// Folded box of the first [n] points in the poly scratch buffers.
  Rect _polyBounds(int n) {
    double l = double.infinity, t = double.infinity;
    double r = double.negativeInfinity, b = double.negativeInfinity;
    final xs = _polyXs, ys = _polyYs;
    if (_foldIsIdentity) {
      for (int i = 0; i < n; i++) {
        final x = xs[i], y = ys[i];
        if (x < l) l = x;
        if (x > r) r = x;
        if (y < t) t = y;
        if (y > b) b = y;
      }
    } else if (!_foldHasLinear) {
      final dx = _foldDx, dy = _foldDy;
      for (int i = 0; i < n; i++) {
        final x = xs[i] + dx, y = ys[i] + dy;
        if (x < l) l = x;
        if (x > r) r = x;
        if (y < t) t = y;
        if (y > b) b = y;
      }
    } else {
      for (int i = 0; i < n; i++) {
        final x = _foldX(xs[i], ys[i]);
        final y = _foldY(xs[i], ys[i]);
        if (x < l) l = x;
        if (x > r) r = x;
        if (y < t) t = y;
        if (y > b) b = y;
      }
    }
    return Rect.fromLTRB(l, t, r, b);
  }

  void _addPolyTo(Path p, int n, {bool reversed = false}) {
    final xs = _polyXs, ys = _polyYs;
    if (addsWholePolygons) {
      final first = reversed ? n - 1 : 0;
      final step = reversed ? -1 : 1;
      final asGiven = _foldIsIdentity, onlyMoved = !_foldHasLinear;
      p.addPolygon([
        for (int i = first; i >= 0 && i < n; i += step)
          if (asGiven)
            Offset(xs[i], ys[i])
          else if (onlyMoved)
            Offset(xs[i] + _foldDx, ys[i] + _foldDy)
          else
            Offset(_foldX(xs[i], ys[i]), _foldY(xs[i], ys[i])),
      ], true);
      return;
    }
    if (_foldIsIdentity) {
      if (reversed) {
        final last = n - 1;
        p.moveTo(xs[last], ys[last]);
        for (int i = last - 1; i >= 0; i--) {
          p.lineTo(xs[i], ys[i]);
        }
      } else {
        p.moveTo(xs[0], ys[0]);
        for (int i = 1; i < n; i++) {
          p.lineTo(xs[i], ys[i]);
        }
      }
      p.close();
      return;
    }
    if (!_foldHasLinear) {
      final dx = _foldDx, dy = _foldDy;
      if (reversed) {
        final last = n - 1;
        p.moveTo(xs[last] + dx, ys[last] + dy);
        for (int i = last - 1; i >= 0; i--) {
          p.lineTo(xs[i] + dx, ys[i] + dy);
        }
      } else {
        p.moveTo(xs[0] + dx, ys[0] + dy);
        for (int i = 1; i < n; i++) {
          p.lineTo(xs[i] + dx, ys[i] + dy);
        }
      }
      p.close();
      return;
    }
    if (reversed) {
      final last = n - 1;
      p.moveTo(_foldX(xs[last], ys[last]), _foldY(xs[last], ys[last]));
      for (int i = last - 1; i >= 0; i--) {
        p.lineTo(_foldX(xs[i], ys[i]), _foldY(xs[i], ys[i]));
      }
      p.close();
      return;
    }
    p.moveTo(_foldX(xs[0], ys[0]), _foldY(xs[0], ys[0]));
    for (int i = 1; i < n; i++) {
      p.lineTo(_foldX(xs[i], ys[i]), _foldY(xs[i], ys[i]));
    }
    p.close();
  }

  /// Current count of finalized items in the queue. Excludes pending
  /// shape/point/line batches — call [flushPending] first if those need
  /// to be counted.
  int get itemCount => _items.length;

  /// Read-only view over finalized items. Used by `endContainer()` to walk
  /// the queue and compute bounding boxes from already-queued geometry.
  /// Excludes pending batches — call [flushPending] first if needed.
  ///
  /// The items are this frame's: [clear] takes the batches' paths back to
  /// draw the next frame with, so an item must not be drawn after it.
  List<Flut5RenderItem> get items => List.unmodifiable(_items);

  /// Inserts [item] at [index] in the finalized items list. Used by
  /// `endContainer()` to back-fill the scroll translate at the slot
  /// `beginContainer()` remembered, once the content's bounds are known.
  /// Does NOT flush pending batches.
  void insertAt(int index, Flut5RenderItem item) {
    _items.insert(index, item);
    if (item is BackgroundRenderItem) _recomputeBackgroundFlags();
  }

  /// Replaces the item at [index] in place — O(1), unlike [insertAt], and
  /// shifts no indices. Used by the layout's align/justify pass to patch the
  /// placeholder translate it reserved at container open once the line's
  /// metrics are known. Intended for transform-for-transform swaps; it does
  /// not recompute background flags.
  void replaceAt(int index, Flut5RenderItem item) {
    _items[index] = item;
  }

  /// Appends a dynamic text draw. Consecutive plain solid-colour calls —
  /// across different strings, colours, sizes, translations, rotations, and
  /// uniform scales — coalesce into a single [TextDynamicBatchRenderItem]
  /// drawn via `Canvas.drawRawAtlas`. Pure translations are also folded for
  /// non-batched dynamic text without materializing canvas transforms.
  ///
  /// [leading] is in multiples of the font size. [fillArgb] and [strokeArgb]
  /// are the colours of the paints, and [isPlain] says the paints hold
  /// nothing but those: no shader, filter or blend mode. A gradient given
  /// here is fitted to the text when it is drawn.
  ///
  /// What every call passes is positional, as a sketch may make one for every
  /// character: in debug builds, named arguments cost more than the rest of
  /// the call.
  void appendTextDynamic(
    String text,
    double x,
    double y,
    Flut5GlyphFont font,
    TextAlign align,
    double? maxWidth,
    double? leading,
    double? letterSpacing,
    Paint? fillPaint,
    Paint? strokePaint,
    int fillArgb,
    int strokeArgb,
    bool isPlain, {
    double? maxHeight,
    Gradient? fillGradient,
    Gradient? strokeGradient,
  }) {
    _layStretch();
    if (text.isEmpty) return;

    final strokeWidth = strokePaint?.strokeWidth ?? 0;
    final mode = isPlain
        ? BlendMode.srcOver
        : _sharedTextMode(fillPaint, strokePaint, fillGradient);
    if (mode != null && maxHeight == null && _blurLayer == null) {
      _makeWayForText(mode);
      _pendingTextEntries.add(
        Flut5TextDynamicEntry(
          text,
          x,
          y,
          font,
          align,
          maxWidth,
          leading,
          letterSpacing,
          fillPaint,
          strokePaint,
          fillArgb,
          strokeArgb,
          strokeWidth,
          _activeShadow,
          _foldA,
          _foldB,
          _foldDx,
          _foldDy,
          _foldScale,
        ),
      );
      return;
    }

    if (_foldHasLinear ||
        fillPaint?.shader != null ||
        strokePaint?.shader != null) {
      _materializeTransforms();
    } else {
      x += _foldDx;
      y += _foldDy;
    }
    _addItem(
      TextDynamicRenderItem.of(
        Flut5TextDynamicEntry(
          text,
          x,
          y,
          font,
          align,
          maxWidth,
          leading,
          letterSpacing,
          fillPaint,
          strokePaint,
          fillArgb,
          strokeArgb,
          strokeWidth,
          _activeShadow,
          1,
          0,
          0,
          0,
          1,
        ),
        maxHeight: maxHeight,
        fillGradient: fillGradient,
        strokeGradient: strokeGradient,
      ),
    );
  }

  /// The blend mode in which text that isn't plain can wait for more in the
  /// same one, or `null` if it has to be an item of its own.
  BlendMode? _sharedTextMode(
    Paint? fillPaint,
    Paint? strokePaint,
    Gradient? fillGradient,
  ) {
    final hasOnlyFill =
        strokePaint == null && fillGradient == null && _activeShadow == null;
    return hasOnlyFill &&
            fillPaint != null &&
            Flut5GlyphAtlasBlitter.canShareCalls(fillPaint)
        ? fillPaint.blendMode
        : null;
  }

  /// Closes the batches that text in [mode] can't wait behind.
  void _makeWayForText(BlendMode mode) {
    if (mode != _pendingTextMode) {
      if (_pendingTextEntries.isNotEmpty) {
        _flushShapes();
        _flushText();
      }
      _pendingTextMode = mode;
    }
    if (_pendingTextEntries.isEmpty) {
      // While text is queued none of these is open: each queues the text
      // before it starts.
      _flushPoints();
      _flushLines();
      _flushImages();
    } else if (!_pendingShapeHasContent) {
      return;
    }
    if (_pendingShapeHasContent && _textMayCrossShapes) {
      _textCrossedShapes = true;
    } else {
      _flushShapes();
    }
  }

  /// Appends a static text draw, folding pure 2D translations directly into
  /// `(x, y)` whenever no canvas-space shader is active so translated text
  /// emits zero `TransformRenderItem`s.
  void appendTextStatic({
    required String text,
    required double x,
    required double y,
    double? maxWidth,
    double? maxHeight,
    required String fontFamily,
    required double fontSize,
    required FontWeight fontWeight,
    required FontStyle fontStyle,
    required TextAlign textAlign,
    required double? textLeading,
    double? letterSpacing,
    Paint? fillPaint,
    Paint? strokePaint,
    Gradient? fillGradient,
    Gradient? strokeGradient,
    List<FontVariation>? fontVariations,
    String fontVariationKey = '',
  }) {
    _layStretch();
    final hasCanvasShader =
        fillPaint?.shader != null || strokePaint?.shader != null;
    if (!_foldHasLinear && !hasCanvasShader) {
      _addItem(
        TextRenderItem(
          text: text,
          x: x + _foldDx,
          y: y + _foldDy,
          maxWidth: maxWidth,
          maxHeight: maxHeight,
          fontFamily: fontFamily,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          textAlign: textAlign,
          textLeading: textLeading,
          letterSpacing: letterSpacing,
          fillPaint: fillPaint,
          strokePaint: strokePaint,
          fillGradient: fillGradient,
          strokeGradient: strokeGradient,
          shadow: _activeShadow,
          fontVariations: fontVariations,
          fontVariationKey: fontVariationKey,
        ),
      );
      return;
    }

    _materializeTransforms();
    _addItem(
      TextRenderItem(
        text: text,
        x: x,
        y: y,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        fontFamily: fontFamily,
        fontSize: fontSize,
        fontWeight: fontWeight,
        fontStyle: fontStyle,
        textAlign: textAlign,
        textLeading: textLeading,
        letterSpacing: letterSpacing,
        fillPaint: fillPaint,
        strokePaint: strokePaint,
        fillGradient: fillGradient,
        strokeGradient: strokeGradient,
        shadow: _activeShadow,
        fontVariations: fontVariations,
        fontVariationKey: fontVariationKey,
      ),
    );
  }

  /// Whether queued text may wait on top of the shape batches still open.
  /// Not while text sizes animate: finding where such text lands would take
  /// the per-glyph layout it otherwise skips ([Flut5TextCache.drawsNatively]).
  bool get _textMayCrossShapes =>
      _mayReorderShapes &&
      _restingTextCrossings == 0 &&
      !Flut5TextCache.instance.stylesAreAnimating;

  /// Makes way for a shape while text is queued. The text draws after every
  /// open shape batch, so this shape would go under it: it stays that way
  /// only if it lands on none of it, else the shapes and the text both go
  /// out first and the shape starts afresh on top.
  void _keepShapesBeneathText(Rect? bounds, bool mergesExactly) {
    if (_restingTextCrossings > 0) _restingTextCrossings--;
    if (bounds == null || !_textMayCrossShapes) {
      _flushShapes();
      _flushText();
      return;
    }
    if (_landsOnPendingText(bounds)) {
      if (++_fruitlessTextCrossings >= _fruitlessTextCrossingsLimit) {
        _fruitlessTextCrossings = 0;
        _restingTextCrossings = _restingTextCrossingCount;
      }
      _flushShapes();
      _flushText();
      return;
    }
    _fruitlessTextCrossings = math.max(
      0,
      _fruitlessTextCrossings - _clearCrossingCredit,
    );
    if (!_textCrossedShapes) return;
    _textCrossedShapes = false;
    // Shapes on either side of the text would have been separate paths.
    // Merging them is only invisible for shapes that rasterize the same in
    // a shared path, so the others keep theirs.
    if (!mergesExactly || !_pendingMergesExactly) _flushShapes();
  }

  bool _landsOnPendingText(Rect bounds) {
    final entries = _pendingTextEntries;
    for (var i = _textBoxesFiled; i < entries.length; i++) {
      final box = entries[i].inkBounds();
      _pendingTextBoxes.add(box.left, box.top, box.right, box.bottom);
    }
    _textBoxesFiled = entries.length;
    final box = _grown(bounds, _shapePad);
    return _pendingTextBoxes.overlaps(box.left, box.top, box.right, box.bottom);
  }

  void _flushText() {
    if (_pendingTextEntries.isEmpty) return;
    _pendingTextBoxes.clear();
    _textBoxesFiled = 0;
    if (_pendingTextEntries.length == 1) {
      final entry = _pendingTextEntries.removeLast();
      _items.add(
        _pendingTextMode == BlendMode.srcOver &&
                entry.foldA == 1.0 &&
                entry.foldB == 0.0
            ? TextDynamicRenderItem.of(entry)
            : TextDynamicBatchRenderItem([entry], blendMode: _pendingTextMode),
      );
      return;
    }
    _items.add(
      TextDynamicBatchRenderItem(
        _pendingTextEntries,
        blendMode: _pendingTextMode,
      ),
    );
    _pendingTextEntries = [];
  }

  /// Forces pending batches (shapes/points/lines/images/text) to materialize
  /// as `Flut5RenderItem`s appended to the queue. Call before reading
  /// [items]/[itemCount] when you need an accurate snapshot.
  void flushPending() {
    _flushShapes();
    // Whoever asks may note where the queue ends now: nothing queued so far
    // is taken back out after this.
    _lastLooseCircles = null;
    _lastLooseCirclesFill = null;
    _lastLooseRects = null;
    _lastLooseRectsFill = null;
    _flushPoints();
    _flushLines();
    _flushImages();
    _flushText();
  }

  /// Axis-aligned bounding box of every item drawn at [startIndex] and beyond,
  /// expressed in the coordinate space active *at* [startIndex] — i.e. before
  /// any transform queued from that point onward is applied.
  ///
  /// Walks the queue maintaining a [Matrix4] stack that mirrors the canvas save
  /// stack, so content moved by nested `push`/`translate`/`scale`/`matrix` is
  /// measured in the right place. Each item's local [Flut5RenderItem.bounds] is
  /// transformed by the accumulated matrix and unioned. Items with `null`
  /// bounds (transforms, clips, backgrounds) contribute nothing. Clips no
  /// longer `save()` on their own — the enclosing `push`/`pop` drives the
  /// stack — and are not intersected into the result, so the scrollable area
  /// is a slight over-estimate, which is fine for sizing a scroll-mode
  /// container scope.
  ///
  /// Returns `null` when nothing measurable was drawn. Call [flushPending]
  /// first so batched shapes are materialized as items.
  Rect? contentBoundsFrom(int startIndex) {
    Rect? result;
    // Fast path: pure translations are folded into geometry at append time,
    // so most measured ranges contain no [TransformRenderItem] at all. Union
    // local bounds directly — no Matrix4 stack, no per-item transformRect —
    // until the first transform item requires the matrix walk. The matrix is
    // identity up to that point, so the accumulated union carries over.
    int i = startIndex;
    for (; i < _items.length; i++) {
      final item = _items[i];
      if (item is TransformRenderItem) break;
      if (item is ClipRenderItem) continue;
      final b = item.bounds;
      if (b == null) continue;
      result = result == null ? b : result.expandToInclude(b);
    }
    if (i >= _items.length) return result;
    final stack = <Matrix4>[];
    var current = Matrix4.identity();
    for (; i < _items.length; i++) {
      final item = _items[i];
      if (item is TransformRenderItem) {
        switch (item.type) {
          case TransformType.push:
            stack.add(current.clone());
          case TransformType.pop:
            if (stack.isNotEmpty) current = stack.removeLast();
          case TransformType.translate:
            current.translateByDouble(item.dx!, item.dy!, 0, 1);
          case TransformType.scale:
            current.scaleByDouble(item.scaleX!, item.scaleY!, 1, 1);
          case TransformType.rotate:
            current.rotateZ(item.rotation!);
          case TransformType.matrix:
            current.multiply(Matrix4.fromFloat64List(item.matrix!));
        }
        continue;
      }
      // A clip() narrows the current layer without its own save() — the
      // enclosing push()/pop() (handled above) drives the matrix stack, so
      // the clip item itself is skipped here. It doesn't move the origin and
      // contributes no bounds.
      if (item is ClipRenderItem) continue;
      final b = item.bounds;
      if (b == null) continue;
      final transformed = MatrixUtils.transformRect(current, b);
      result = result == null
          ? transformed
          : result.expandToInclude(transformed);
    }
    return result;
  }

  // ── Scroll-container culling ──────────────────────────────────────────
  //
  // A scroll container shows a window onto content that can be far larger,
  // and everything outside the window is clipped away. [cullOutside] drops
  // those draws once the final scroll offset is known, which saves replaying
  // and rasterizing them. A batch is only dropped whole, so inside a scroll
  // container batches are also kept to about one window of content each: a
  // long list then becomes a few batches, of which one or two are visible.

  /// The largest batch extent inside the innermost scroll container, or `0`
  /// outside any. See [beginScrollContent].
  double _chunkWidth = 0;
  double _chunkHeight = 0;
  final List<(double, double)> _outerChunkSizes = [];

  // Box around every shape in the open batches, for [_limitBatchExtent].
  double _chunkLeft = double.infinity;
  double _chunkTop = double.infinity;
  double _chunkRight = double.negativeInfinity;
  double _chunkBottom = double.negativeInfinity;

  /// Whether every shape in the newest batch rasterizes the same in a path of
  /// its own as in a shared one, so the batch can be split without a change.
  bool _pendingMergesExactly = true;

  /// Called when a scroll container's content starts: keeps batches to about
  /// [viewWidth] × [viewHeight] until [endScrollContent].
  void beginScrollContent(double viewWidth, double viewHeight) {
    _layStretch();
    _outerChunkSizes.add((_chunkWidth, _chunkHeight));
    _chunkWidth = viewWidth > 1 ? viewWidth : 1;
    _chunkHeight = viewHeight > 1 ? viewHeight : 1;
    _resetBatchExtent();
  }

  /// Closes [beginScrollContent]. Call it with no shape batch open.
  void endScrollContent() {
    final (width, height) = _outerChunkSizes.removeLast();
    _chunkWidth = width;
    _chunkHeight = height;
    _resetBatchExtent();
  }

  void _resetBatchExtent() {
    _chunkLeft = double.infinity;
    _chunkTop = double.infinity;
    _chunkRight = double.negativeInfinity;
    _chunkBottom = double.negativeInfinity;
  }

  /// Closes the open batches when a shape at [bounds] would stretch them past
  /// the size [beginScrollContent] set — unless a split could show, which
  /// keeps circles and rounded rects in the one batch they'd share anyway.
  void _limitBatchExtent(Rect? bounds, bool mergesExactly) {
    if (bounds == null) return;
    final left = math.min(bounds.left, bounds.right);
    final top = math.min(bounds.top, bounds.bottom);
    final right = math.max(bounds.left, bounds.right);
    final bottom = math.max(bounds.top, bounds.bottom);
    if (_pendingShapeHasContent &&
        mergesExactly &&
        _pendingMergesExactly &&
        (math.max(right, _chunkRight) - math.min(left, _chunkLeft) >
                _chunkWidth ||
            math.max(bottom, _chunkBottom) - math.min(top, _chunkTop) >
                _chunkHeight)) {
      _flushShapes();
    }
    if (left < _chunkLeft) _chunkLeft = left;
    if (top < _chunkTop) _chunkTop = top;
    if (right > _chunkRight) _chunkRight = right;
    if (bottom > _chunkBottom) _chunkBottom = bottom;
  }

  // A clip that nothing in it reaches changes nothing, but what is inside can't
  // be drawn together with what comes before and after. So it is taken away
  // again. Where something does reach it, looking is a waste: that clip, told by
  // its number within the frame, is left alone for a while.

  int _clipsSeen = 0;

  /// For each clip of a frame, how many more frames it is left alone.
  final List<int> _clipRests = [];
  static const int _framesClipRests = 60;

  /// The number of the clip recorded last, for [dropClipIfIdle].
  int get lastClipNumber => _clipsSeen - 1;

  /// Where the clip recorded last is, for [dropClipIfIdle], or -1 if it is to be
  /// left alone. The edge of a turned or scaled one is not as many pixels away
  /// as the numbers say.
  int findClipToDrop() {
    if (!Flut5ShapeMesh.isUsed || !_meshReplay.triesMeshes) return -1;
    final number = _clipsSeen++;
    if (number == _clipRests.length) _clipRests.add(0);
    if (_clipRests[number] > 0) {
      _clipRests[number]--;
      return -1;
    }
    if (_items.isEmpty || _canvasLinear || _foldScale != 1) return -1;
    final clip = _items.last;
    return clip is ClipRenderItem && clip.keepsWithin != null
        ? _items.length - 1
        : -1;
  }

  /// With more items than this in a clip, taking it away saves little.
  static const int _mostItemsInIdleClip = 48;

  /// Takes the clip at [index] with that [number] away, see [findClipToDrop], if
  /// everything drawn since stays clear of its edge.
  void dropClipIfIdle(int index, int number) {
    flushPending();
    if (_isClipIdle(index)) {
      _items.removeAt(index);
    } else {
      // Not all of them are looked at again in the same frame.
      _clipRests[number] = _framesClipRests + number % 16;
    }
  }

  bool _isClipIdle(int index) {
    final items = _items;
    if (items.length - index > _mostItemsInIdleClip) return false;
    final area = (items[index] as ClipRenderItem).keepsWithin!;
    final stack = <Matrix4>[];
    Matrix4? current;
    for (var i = index + 1; i < items.length; i++) {
      final item = items[i];
      if (item is TransformRenderItem) {
        current = _appliedTo(current, item, stack);
        continue;
      }
      // A clip inside only takes more away.
      if (item is ClipRenderItem) continue;
      final box = flut5PaintBounds(item, 1 + _neonSpread * math.sqrt1_2);
      if (box == null) return false;
      final placed = current == null
          ? box
          : MatrixUtils.transformRect(current, box);
      if (!(area.contains(placed.topLeft) &&
          area.contains(placed.topRight) &&
          area.contains(placed.bottomLeft) &&
          area.contains(placed.bottomRight))) {
        return false;
      }
    }
    return true;
  }

  /// Drops the items from [startIndex] on that can't show through [viewport]
  /// — a rect in the coordinates active at [startIndex], the content's clip.
  /// Call it with nothing pending. Text batches are filtered entry by entry.
  ///
  /// Items are kept when their extent isn't known, inside blur, pixelate and
  /// neon scopes (whose content spreads), and when they aren't draws at all.
  void cullOutside(int startIndex, Rect viewport) {
    final items = _items;
    // In a neon group what is drawn is wider than it is here. The spread is on
    // both sides, and reaches further at the corners of a rect.
    final paddedViewport = viewport.inflate(
      _cullPad + _neonSpread * math.sqrt1_2,
    );
    final stack = <Matrix4>[];
    final pushStarts = <int>[];
    final pushHasContent = <bool>[];
    Matrix4? current;
    var scopeDepth = 0;
    var kept = startIndex;
    for (var i = startIndex; i < items.length; i++) {
      final item = items[i];
      var survivor = item;
      if (item is TransformRenderItem) {
        current = _appliedTo(current, item, stack);
        if (scopeDepth == 0) {
          if (item.type == TransformType.push) {
            pushStarts.add(kept);
            pushHasContent.add(false);
            items[kept++] = item;
            continue;
          }
          if (item.type == TransformType.pop && pushStarts.isNotEmpty) {
            final pushAt = pushStarts.removeLast();
            final hasContent = pushHasContent.removeLast();
            if (!hasContent) {
              kept = pushAt;
              continue;
            }
            if (pushHasContent.isNotEmpty) {
              pushHasContent[pushHasContent.length - 1] = true;
            }
          }
        }
      } else if (item is ScopeMarkerRenderItem) {
        if (item.begins && scopeDepth == 0 && pushHasContent.isNotEmpty) {
          pushHasContent[pushHasContent.length - 1] = true;
        }
        scopeDepth += item.begins ? 1 : -1;
      } else if (scopeDepth == 0 &&
          item is! ClipRenderItem &&
          item is! BackgroundRenderItem) {
        final visible = _inViewport(item, paddedViewport, current);
        if (visible == null) continue;
        survivor = visible;
        if (pushHasContent.isNotEmpty) {
          pushHasContent[pushHasContent.length - 1] = true;
        }
      } else if (item is BackgroundRenderItem &&
          scopeDepth == 0 &&
          pushHasContent.isNotEmpty) {
        pushHasContent[pushHasContent.length - 1] = true;
      }
      items[kept++] = survivor;
    }
    items.length = kept;
  }

  /// [item] if any of it can land in [paddedViewport], a narrowed batch if
  /// only some of its entries/sprites/points/lines can, or `null` when none can.
  Flut5RenderItem? _inViewport(
    Flut5RenderItem item,
    Rect paddedViewport,
    Matrix4? transform,
  ) {
    bool shows(Rect? paint) {
      if (paint == null) return true;
      final placed = transform == null
          ? paint
          : MatrixUtils.transformRect(transform, paint);
      return placed.overlaps(paddedViewport);
    }

    bool whollyInside(Rect? paint) {
      if (paint == null) return false;
      final placed = transform == null
          ? paint
          : MatrixUtils.transformRect(transform, paint);
      return placed.left >= paddedViewport.left &&
          placed.right <= paddedViewport.right &&
          placed.top >= paddedViewport.top &&
          placed.bottom <= paddedViewport.bottom;
    }

    if (item is TextDynamicBatchRenderItem) {
      final entries = item.entries;
      var showing = 0;
      final visible = <Flut5TextDynamicEntry>[];
      for (var i = 0; i < entries.length; i++) {
        if (shows(entries[i].inkBounds())) {
          visible.add(entries[i]);
          showing++;
        }
      }
      if (showing == 0) return null;
      return showing == entries.length
          ? item
          : TextDynamicBatchRenderItem(visible, blendMode: item.blendMode);
    }
    if (item is ImageAtlasRenderItem) {
      final box = item.bounds;
      if (box != null) {
        if (!shows(box)) return null;
        if (item.spriteCount <= 2 || whollyInside(box)) return item;
      }
      final t = item.transforms;
      final r = item.rects;
      final c = item.colors;
      final count = item.spriteCount;
      final keepIndices = <int>[];
      Rect? nextBounds;
      for (var s = 0; s < count; s++) {
        final o = s * 4;
        final scos = t[o];
        final ssin = t[o + 1];
        final tx = t[o + 2];
        final ty = t[o + 3];
        final sw = r[o + 2] - r[o];
        final sh = r[o + 3] - r[o + 1];
        final Rect spriteBox;
        if (ssin == 0.0) {
          final x1 = tx + scos * sw;
          final y1 = ty + scos * sh;
          spriteBox = Rect.fromLTRB(
            math.min(tx, x1),
            math.min(ty, y1),
            math.max(tx, x1),
            math.max(ty, y1),
          );
        } else {
          final ux = scos * sw, uy = ssin * sw;
          final vx = -ssin * sh, vy = scos * sh;
          final x1 = tx + ux, y1 = ty + uy;
          final x2 = tx + ux + vx, y2 = ty + uy + vy;
          final x3 = tx + vx, y3 = ty + vy;
          spriteBox = Rect.fromLTRB(
            math.min(math.min(tx, x1), math.min(x2, x3)),
            math.min(math.min(ty, y1), math.min(y2, y3)),
            math.max(math.max(tx, x1), math.max(x2, x3)),
            math.max(math.max(ty, y1), math.max(y2, y3)),
          );
        }
        if (shows(spriteBox)) {
          keepIndices.add(s);
          nextBounds = nextBounds == null
              ? spriteBox
              : nextBounds.expandToInclude(spriteBox);
        }
      }
      if (keepIndices.isEmpty) return null;
      if (keepIndices.length == count) return item;
      final keptCount = keepIndices.length;
      final outT = Float32List(keptCount * 4);
      final outR = Float32List(keptCount * 4);
      final outC = c == null ? null : Int32List(keptCount);
      for (var k = 0; k < keptCount; k++) {
        final srcIdx = keepIndices[k];
        final sOff = srcIdx * 4;
        final dOff = k * 4;
        outT[dOff] = t[sOff];
        outT[dOff + 1] = t[sOff + 1];
        outT[dOff + 2] = t[sOff + 2];
        outT[dOff + 3] = t[sOff + 3];
        outR[dOff] = r[sOff];
        outR[dOff + 1] = r[sOff + 1];
        outR[dOff + 2] = r[sOff + 2];
        outR[dOff + 3] = r[sOff + 3];
        if (outC != null) outC[k] = c![srcIdx];
      }
      return ImageAtlasRenderItem(
        image: item.image,
        transforms: outT,
        rects: outR,
        preserveRotatedEdges: item.preserveRotatedEdges,
        blendMode: item.blendMode,
        colors: outC,
        filterQuality: item.filterQuality,
        bounds: nextBounds!,
      );
    }
    if (item is MultiPointRenderItem) {
      final paintBox = flut5PaintBounds(item, 0);
      if (paintBox == null) return item;
      if (!shows(paintBox)) return null;
      final coords = item.coords;
      if (coords.length <= 2 || whollyInside(paintBox)) return item;
      final (offL, offT, offR, offB) = _coordReachOffsets(
        item.pointPaint,
        item.shadow,
      );
      final out = Float32List(coords.length);
      var outLen = 0;
      for (var idx = 0; idx + 1 < coords.length; idx += 2) {
        final px = coords[idx];
        final py = coords[idx + 1];
        if (shows(Rect.fromLTRB(px + offL, py + offT, px + offR, py + offB))) {
          out[outLen++] = px;
          out[outLen++] = py;
        }
      }
      if (outLen == 0) return null;
      if (outLen == coords.length) return item;
      return MultiPointRenderItem(
        _allocArenaCopy(out, outLen),
        item.pointPaint,
        shadow: item.shadow,
      );
    }
    if (item is MultiLineRenderItem) {
      final paintBox = flut5PaintBounds(item, 0);
      if (paintBox == null) return item;
      if (!shows(paintBox)) return null;
      final coords = item.coords;
      if (coords.length <= 4 || whollyInside(paintBox)) return item;
      final (offL, offT, offR, offB) = _coordReachOffsets(
        item.linePaint,
        item.shadow,
      );
      final out = Float32List(coords.length);
      var outLen = 0;
      for (var idx = 0; idx + 3 < coords.length; idx += 4) {
        final x1 = coords[idx];
        final y1 = coords[idx + 1];
        final x2 = coords[idx + 2];
        final y2 = coords[idx + 3];
        if (shows(
          Rect.fromLTRB(
            math.min(x1, x2) + offL,
            math.min(y1, y2) + offT,
            math.max(x1, x2) + offR,
            math.max(y1, y2) + offB,
          ),
        )) {
          out[outLen++] = x1;
          out[outLen++] = y1;
          out[outLen++] = x2;
          out[outLen++] = y2;
        }
      }
      if (outLen == 0) return null;
      if (outLen == coords.length) return item;
      return MultiLineRenderItem(
        _allocArenaCopy(out, outLen),
        item.linePaint,
        shadow: item.shadow,
      );
    }
    return shows(flut5PaintBounds(item, 0)) ? item : null;
  }

  static (double, double, double, double) _coordReachOffsets(
    Paint stroke,
    Flut5ShadowSpec? shadow,
  ) {
    final reach = flut5StrokeReach(stroke, stroke.strokeWidth);
    if (shadow == null) return (-reach, -reach, reach, reach);
    final spreadReach = flut5StrokeReach(
      stroke,
      stroke.strokeWidth + shadow.spread * 2,
    );
    final halo = shadow.blur > 0
        ? 3 * Shadow.convertRadiusToSigma(shadow.blur)
        : 0.0;
    final totalShadow = spreadReach + halo;
    return (
      math.min(-reach, shadow.offset.dx - totalShadow),
      math.min(-reach, shadow.offset.dy - totalShadow),
      math.max(reach, shadow.offset.dx + totalShadow),
      math.max(reach, shadow.offset.dy + totalShadow),
    );
  }

  /// Anti-aliasing margin for [cullOutside], in logical pixels.
  static const double _cullPad = 2;

  /// The matrix after [item], keeping saved states in [stack]; `null` is the
  /// identity.
  static Matrix4? _appliedTo(
    Matrix4? current,
    TransformRenderItem item,
    List<Matrix4> stack,
  ) {
    switch (item.type) {
      case TransformType.push:
        stack.add(current?.clone() ?? Matrix4.identity());
        return current;
      case TransformType.pop:
        return stack.isEmpty ? current : stack.removeLast();
      case TransformType.translate:
        return (current ?? Matrix4.identity())
          ..translateByDouble(item.dx!, item.dy!, 0, 1);
      case TransformType.scale:
        return (current ?? Matrix4.identity())
          ..scaleByDouble(item.scaleX!, item.scaleY!, 1, 1);
      case TransformType.rotate:
        return (current ?? Matrix4.identity())..rotateZ(item.rotation!);
      case TransformType.matrix:
        return (current ?? Matrix4.identity())
          ..multiply(Matrix4.fromFloat64List(item.matrix!));
    }
  }

  /// Add a new rendering operation to the queue. The folded transform state
  /// is materialized first (the item's coordinates are canvas-space, not
  /// baked by this queue), then pending batches flush to preserve draw order.
  void enqueue(Flut5RenderItem item) {
    if (_clipRecordingPath != null) {
      Flut5Console.printLater(
        'clip(): unsupported operation inside clip callback ignored '
        '(only filled shapes and text contribute to a mask).',
      );
      return;
    }
    _materializeTransforms();
    _addItem(item);
  }

  /// [enqueue] for one draw the caller had to split into several [items] —
  /// a dashed shape's solid fill and dashed stroke. Under blur they share a
  /// single layer, so they still blur as one shape.
  void enqueueAll(List<Flut5RenderItem> items) {
    if (_clipRecordingPath != null) {
      enqueue(items.first);
      return;
    }
    _materializeTransforms();
    _addItems(items);
  }

  /// Internal add: flushes pending batches and appends [item]. Used by the
  /// append* fallback branches, whose item coordinates already carry the
  /// fold offset — materializing here would apply the translation twice.
  ///
  /// Under blur a draw is wrapped in its own [BlurRenderItem], unless it is
  /// [blurred] already (see [_maskBlurredFill]). Backgrounds, clips and
  /// transforms are not draws: they stay bare, where the trail bookkeeping,
  /// the container's placeholder patching and the canvas save stack expect
  /// them.
  void _addItem(Flut5RenderItem item, {bool blurred = false}) {
    assert(_foldRatio == 1.0 || item is TransformRenderItem, _stretchForgotten);
    _flushShapes();
    _flushPoints();
    _flushLines();
    _flushImages();
    _flushText();
    if (item is BackgroundRenderItem) {
      _lastBackground = item;
      if (item.isOpaqueFullCanvas) _hasOpaqueFullCanvasBg = true;
    }
    final layer = _blurLayer;
    if (layer != null &&
        !blurred &&
        item is! BackgroundRenderItem &&
        item is! TransformRenderItem &&
        item is! ClipRenderItem) {
      _items.add(
        BlurRenderItem(
          [item],
          _blurLayerIn(_blendMode),
          sigma: _blurSigma,
          numbers: _blurNumbers,
        ),
      );
    } else {
      _items.add(item);
    }
  }

  /// [_addItem] for the parts of one draw, which share a blur layer.
  void _addItems(List<Flut5RenderItem> items) {
    final layer = _blurLayer;
    if (layer == null || items.length == 1) {
      items.forEach(_addItem);
      return;
    }
    _flushShapes();
    _flushPoints();
    _flushLines();
    _flushImages();
    _flushText();
    _items.add(
      BlurRenderItem(items, _blurLayerIn(_blendMode), sigma: _blurSigma),
    );
  }

  /// Returns `true` when the last [BackgroundRenderItem] enqueued in this
  /// frame fully clears the canvas with an opaque fill — i.e. a solid color
  /// with alpha 1.0, or a full-canvas paint/shader (no `rect` restriction).
  /// Used by the painter to decide whether to keep a frame snapshot for
  /// trail accumulation: an opaque clear means previous-frame content is
  /// invisible anyway, so the snapshot can be dropped (or skipped).
  ///
  /// A shader background restricted to a sub-`rect` is **not** treated as a
  /// clear — it doesn't cover the whole canvas. Shader/gradient backgrounds
  /// that cover the full canvas only count when their colors are known opaque.
  ///
  /// O(1): tracked incrementally as backgrounds are enqueued.
  bool get lastBackgroundIsOpaqueFullCanvas =>
      _lastBackground?.isOpaqueFullCanvas ?? false;

  /// True when this frame contains any opaque full-canvas background.
  ///
  /// Once such a background executes, older trail content underneath it can no
  /// longer contribute to the final frame, even if later drawing keeps trails
  /// active for subsequent frames.
  ///
  /// O(1): tracked incrementally as backgrounds are enqueued.
  bool get hasOpaqueFullCanvasBackground => _hasOpaqueFullCanvasBg;

  /// True when every [BackgroundRenderItem] in this frame appears before any
  /// non-background item — the p5-shaped `background()`-at-the-top-of-`draw()`
  /// case.
  ///
  /// Only under this ordering are [executeBackground] followed by
  /// [executeForeground] together equivalent to a single in-order [execute],
  /// so the split-replay capture path in the painter checks this before
  /// taking its fast route and falls back to two full replays otherwise.
  ///
  /// Pending point/line/shape batches are deliberately not flushed here: they
  /// always append at the tail, which can only add content *after* every
  /// existing background and so can never invalidate a `true` result.
  ///
  /// O(n) in queued items, but only pointer reads and type checks — a small
  /// fraction of one replay, and consulted at most once per capture frame.
  bool get backgroundsPrecedeContent {
    var seenContent = false;
    for (final item in _items) {
      if (item is BackgroundRenderItem) {
        if (seenContent) return false;
      } else {
        seenContent = true;
      }
    }
    return true;
  }

  /// The translucent full-canvas fill this frame uses as its trail fade, or
  /// `null` when the frame has no such background.
  ///
  /// Returns a color only for the plain-color `drawColor` background form
  /// with alpha below 1 and no `rect` restriction — the case whose repeated
  /// application compounds predictably as `1 - (1 - a)^k`, which is what
  /// [Flut5Engine.smoothTrailFade] relies on to synthesize the fade for
  /// frames between snapshot captures. Shader and sub-rect backgrounds have
  /// no such closed form and return `null`.
  Color? get trailFadeColor {
    final bg = _lastBackground;
    if (bg == null) return null;
    if (bg.isOpaqueFullCanvas) return null;
    final color = bg.color;
    if (color == null || bg.rect != null) return null;
    return color.a < 1.0 ? color : null;
  }

  /// Rebuilds the incremental background flags after an out-of-order insert.
  void _recomputeBackgroundFlags() {
    _lastBackground = null;
    _hasOpaqueFullCanvasBg = false;
    for (final item in _items) {
      if (item is! BackgroundRenderItem) continue;
      _lastBackground = item;
      if (item.isOpaqueFullCanvas) _hasOpaqueFullCanvasBg = true;
    }
  }

  /// Iterates through and draws all queued operations to the Canvas.
  ///
  /// The canvas save stack is rebalanced afterwards via [_balanceSaveStack]:
  /// if the frame's items left more `save()` open than they `restore()`d —
  /// typically a sketch calling `push()` (often the `push()` that scopes a
  /// `clip*()`) without a matching `pop()` — the surplus is popped back to the
  /// entry depth so the host `CustomPainter` (or `PictureRecorder`) doesn't
  /// throw.
  ///
  /// The canvas [isOpaque] if what it will be drawn over fills it, see
  /// [Flut5BlendCanvas.over].
  void execute(Canvas canvas, {bool isOpaque = false}) {
    _closeOpenScopes();
    _flushShapes();
    _flushPoints();
    _flushLines();
    _flushImages();
    _flushText();
    _replaceNeon();
    _openShadowLayers();
    if (_mayJoinBlurs) Flut5BlurJoins.join(_items, pixelRatio: pixelRatio);
    final baseline = canvas.getSaveCount();
    canvas = Flut5BlendCanvas.over(canvas, _usedBlendModes, isOpaque: isOpaque);
    if (!kIsWeb && _hasBackgroundInScope) canvas.drawPaint(_nearlyNothing);
    Flut5GlyphGrid.beginReplay(canvas);
    if (_drawsMeshes) {
      _meshReplay.draw(canvas, _items, pixelRatio: pixelRatio);
    } else if (_hasScopes) {
      _replayScopes(canvas, skipBackgrounds: false);
    } else {
      for (final item in _items) {
        Flut5GlyphGrid.beforeItem(item.keepsCanvasTransform);
        item.execute(canvas);
      }
    }
    Flut5GlyphGrid.endReplay();
    _balanceSaveStack(canvas, baseline);
  }

  /// Whether the frame starts with a scope that holds its background.
  bool get _hasBackgroundInScope {
    if (!_hasScopes || !lastBackgroundIsOpaqueFullCanvas) return false;
    for (final item in _items) {
      if (item is BackgroundRenderItem) return false;
      if (item is ScopeMarkerRenderItem) return true;
    }
    return false;
  }

  /// Fills the canvas without being seen.
  ///
  /// Desktop engines add up which parts of the window a picture covers, shape by
  /// shape: 1 to 2 ms for 3,000 of them, also for those in layers. They stop at
  /// something that covers all of it, as a background does unless it is in a
  /// layer itself. A colour that is any fainter is left out.
  static final Paint _nearlyNothing = Paint()
    ..color = const Color.from(alpha: 1e-6, red: 0, green: 0, blue: 0);

  /// Puts the whole frame into [mesh], for a trail that is kept in a texture.
  /// Returns whether that takes everything in it. If not, the frame can still
  /// be drawn with [execute].
  bool collectInto(Flut5ShapeMesh mesh) {
    if (_hasScopes) return false;
    _closeOpenScopes();
    flushPending();
    return _meshReplay.collect(_items, mesh, pixelRatio: pixelRatio);
  }

  /// Draws *only* the [BackgroundRenderItem]s in the queue, skipping all
  /// content. The complement of [executeForeground].
  ///
  /// Used by the painter's split-replay capture path: the snapshot recording
  /// needs the background fade, while the foreground picture — replayed into
  /// both the recording and the screen — must not carry it. Together the two
  /// halves reproduce [execute] exactly, but only when
  /// [backgroundsPrecedeContent] holds; the painter checks that first.
  ///
  /// No save-stack rebalancing: backgrounds neither `save()` nor `restore()`,
  /// so the surrounding [executeForeground] owns the baseline.
  void executeBackground(Canvas canvas) {
    for (final item in _items) {
      if (item is BackgroundRenderItem) item.execute(canvas);
    }
  }

  /// Like [execute] but skips every [BackgroundRenderItem] in the queue. Used
  /// by the split-layer foreground painter so the live display doesn't double-
  /// apply the translucent background fade (the snapshot rebuild already
  /// incorporates it).
  void executeForeground(Canvas canvas) {
    _closeOpenScopes();
    _flushShapes();
    _flushPoints();
    _flushLines();
    _flushImages();
    _flushText();
    _replaceNeon();
    _openShadowLayers();
    if (_mayJoinBlurs) Flut5BlurJoins.join(_items, pixelRatio: pixelRatio);
    final baseline = canvas.getSaveCount();
    canvas = Flut5BlendCanvas.over(canvas, _usedBlendModes);
    Flut5GlyphGrid.beginReplay(canvas);
    if (_drawsMeshes) {
      _meshReplay.draw(
        canvas,
        _items,
        pixelRatio: pixelRatio,
        skips: (item) => item is BackgroundRenderItem,
      );
    } else if (_hasScopes) {
      _replayScopes(canvas, skipBackgrounds: true);
    } else {
      for (final item in _items) {
        if (item is BackgroundRenderItem) continue;
        Flut5GlyphGrid.beforeItem(item.keepsCanvasTransform);
        item.execute(canvas);
      }
    }
    Flut5GlyphGrid.endReplay();
    _balanceSaveStack(canvas, baseline);
  }

  /// The replay for a frame holding scopes: items between a pair of markers draw
  /// onto what [Flut5ScopePasses] says.
  ///
  /// A background inside a scope is pixelated like any other draw here. The
  /// split replay never sees that case: the opening marker counts as content
  /// for [backgroundsPrecedeContent], so the painter falls back to [execute].
  void _replayScopes(Canvas canvas, {required bool skipBackgrounds}) {
    _passes.start(
      canvas,
      _items,
      pixelRatio: pixelRatio,
      liesOnPixels: _showsOnScreenPixelsOnly,
      drawsMeshes: false,
    );
    var target = canvas;
    for (var index = 0; index < _items.length; index++) {
      final item = _items[index];
      if (item is ScopeMarkerRenderItem) {
        target = _passes.follow(target, item, index);
      } else if (!skipBackgrounds || item is! BackgroundRenderItem) {
        Flut5GlyphGrid.beforeItem(item.keepsCanvasTransform);
        item.execute(target);
      }
    }
    _passes.finish();
  }

  /// What the pixelate scope opened at [beginIndex] paints, in the coordinates
  /// active at its marker, so its pass can cover just those blocks. `null`
  /// when that can't be told: it holds a background, a nested scope (whose
  /// blocks or blur spread past their content), or a paint of unknown extent.
  Rect? _scopeContentBounds(int beginIndex) {
    final stack = <Matrix4>[];
    Matrix4? current;
    Rect? painted;
    for (var i = beginIndex + 1; i < _items.length; i++) {
      final item = _items[i];
      if (item is PixelateEndRenderItem) return painted ?? Rect.zero;
      if (item is TransformRenderItem) {
        current = _appliedTo(current, item, stack);
      } else if (item is! ClipRenderItem) {
        final bounds = item is BackgroundRenderItem
            ? null
            : flut5PaintBounds(item, _cullPad);
        if (bounds == null) return null;
        final placed = current == null
            ? bounds
            : MatrixUtils.transformRect(current, bounds);
        painted = painted == null ? placed : painted.expandToInclude(placed);
      }
    }
    return null;
  }

  /// Pops the canvas save stack back down to [baseline] when the frame's
  /// render items left it unbalanced — i.e. more `save()` (`push()`) than
  /// `restore()` (`pop()`). Clips no longer `save()` on their own, so a leak
  /// always traces back to an unmatched `push()` — most often the `push()`
  /// meant to scope a `clip*()` whose closing `pop()` was forgotten. Without
  /// this the host [Canvas] (a `CustomPainter`'s, or a `PictureRecorder`'s
  /// during snapshot capture) throws on completion: "called
  /// canvas.save()/saveLayer() … more time than … restore()".
  ///
  /// Mirrors p5.js, which auto-resets an unbalanced `push()` at the end of
  /// `draw()`. A one-shot warning ([_warnedSaveImbalance]) reports the leak
  /// once instead of every frame; it re-arms after a balanced frame.
  ///
  /// [Canvas.getSaveCount] starts at 1 (the implicit base state) and the loop
  /// never restores past [baseline] ≥ 1, so the base state is never popped.
  void _balanceSaveStack(Canvas canvas, int baseline) {
    final leaked = canvas.getSaveCount() - baseline;
    if (leaked <= 0) {
      _warnedSaveImbalance = false;
      return;
    }
    while (canvas.getSaveCount() > baseline) {
      canvas.restore();
    }
    if (!_warnedSaveImbalance) {
      _warnedSaveImbalance = true;
      Flut5Console.printLater(
        'Flut5: the canvas save stack was left unbalanced this frame — '
        '$leaked more push() than pop(). It has been auto-restored, but add '
        'the missing pop() to fix it. Note: a clip*() needs an enclosing '
        'push() / pop() — the pop() is what lifts the clip.',
      );
    }
  }

  /// Restores the queue to an empty state for the next frame.
  /// Uses [List.clear] which resets the length to zero while keeping
  /// the backing store allocated, avoiding re-growth on subsequent frames.
  /// The point, line and image-atlas [Float32List] backing buffers are also
  /// kept alive, and the batches' paths are kept for the next frame to reuse.
  void clear() {
    _items.clear();
    _usedBlendModes = Flut5BlendModes.bitOf(_blendMode);
    ImageAtlasRenderItem.noteFrameEnded();
    Flut5FrameSheet.shared.noteFrameEnded(
      Flut5ImageHandles.disposeWhenReleased,
    );
    Flut5ImageShadows.noteFrameEnded();
    Flut5SoftStamps.noteFrameEnded();
    final joinsTrail = !lastBackgroundIsOpaqueFullCanvas;
    _blurNumbers.noteFrameEnded(joinsTrail: joinsTrail);
    _figureNumbers.noteFrameEnded(joinsTrail: joinsTrail);
    _neonInks.noteFrameEnded();
    // A shadow stays on from frame to frame.
    _holdsSoftShadows = _isSoft(_activeShadow);
    if (Flut5ShapeMesh.isUsed) _meshReplay.noteFrameEnded();
    if (_heldImages.isNotEmpty) {
      for (final image in _heldImages) {
        Flut5ImageHandles.release(image);
      }
      _heldImages.clear();
    }
    _releaseBatchPaths();
    _pointCount = 0;
    _pointBoxFiledCount = 0;
    _marks.clear();
    _marksArePoints = false;
    _lastFillArgb = -1;
    _isFrameForMarks = null;
    _clipsSeen = 0;
    _pendingPointPaint = null;
    _pendingPointShadow = null;
    _circlesAmongPoints = false;
    _lastLooseCircles = null;
    _lastLooseCirclesFill = null;
    _releaseCoordBatches(_openPointBatches);
    _openPointBatchOfPaint.clear();
    _laterPointBoxes.clear();
    _lineCount = 0;
    _lineBoxFiledCount = 0;
    _pendingLinePaint = null;
    _pendingLineShadow = null;
    _pendingLineIsRects = false;
    _rectsAmongLines = false;
    _lastLooseRects = null;
    _lastLooseRectsFill = null;
    _releaseCoordBatches(_openLineBatches);
    _openLineBatchOfPaint.clear();
    _laterLineBoxes.clear();
    _pendingShapePath = null;
    _pendingShapeFill = null;
    _pendingShapeStroke = null;
    _pendingShapeHasContent = false;
    _pendingShapeShadow = null;
    _circleRunOpen = false;
    _circleRunLength = 0;
    _rectRunOpen = false;
    _rectRunLength = 0;
    if (_fillRunFill != null) _fillRun.clear();
    _fillRunFill = null;
    _pathBox = null;
    if (_rectBatchCount < _rectBatches.length) {
      _rectBatches.length = _rectBatchCount;
    }
    _rectBatchCount = 0;
    _pendingShapeBoxes.clear();
    _pendingShapeTracked = false;
    _pendingMergesExactly = true;
    _chunkWidth = 0;
    _chunkHeight = 0;
    _outerChunkSizes.clear();
    _resetBatchExtent();
    _openBatches.clear();
    _openBatchOfPaint.clear();
    _laterShapeBoxes.clear();
    _newestShapeBoxCount = 0;
    _newestStaysOpen = false;
    // Atlas run: drop the sprites but keep the Float32List backing buffers,
    // same bargain as the point/line buffers above.
    _atlasCount = 0;
    _atlasHasRotation = false;
    _atlasHasTint = false;
    _atlasFirstTint = null;
    _pendingAtlasImage = null;
    _atlasFirstFold = null;
    _releaseImageBatches(_openImageBatches);
    _openImageBatchOfImage.clear();
    _laterImageBoxes.clear();
    _newestAtlasBoxCount = 0;
    _pendingTextEntries.clear();
    _pendingTextBoxes.clear();
    _textBoxesFiled = 0;
    _textCrossedShapes = false;
    _clipRecordingPath = null;
    _turnedFills = _turnedFillsTakenBack = 0;
    _stretchedLastFrame = _stretchesCanvas;
    _stretchesCanvas = false;
    // Fold state is per-frame — the canvas transform resets with the frame.
    _foldRatio = 1.0;
    _foldA = 1.0;
    _foldB = 0.0;
    _foldDx = 0.0;
    _foldDy = 0.0;
    _foldScale = 1.0;
    _foldDepth = 0;
    _unmaterializedFolds = 0;
    _canvasLinear = false;
    _canvasStretched = false;
    // Drop the frame arena references so retained items remain immutable.
    _lastFrameArenaFloats = _frameArenaTotal;
    _frameArena = null;
    _frameArenaOffset = 0;
    _frameArenaTotal = 0;
    _lastIntFrameArena = _intFrameArenaTotal;
    _intFrameArena = null;
    _intFrameArenaOffset = 0;
    _intFrameArenaTotal = 0;
    _lastBackground = null;
    _hasOpaqueFullCanvasBg = false;
    _scopes.clear();
    _holdsNeon = false;
    if (_neonGroups > 0) {
      // An error in draw() kept the groups from being closed.
      _neonGroups = 1;
      _neonSpreadsAround.length = 1;
      _noteNeonEnded();
      _items.clear();
    }
    _inkless.clear();
    _scopeRatio = double.infinity;
    _tubeRatio = double.infinity;
    _pixelateScopes = 0;
    _scopeCount = 0;
    _blurScopeCount = 0;
    _passes
      ..recolouredScopes = 0
      ..noteFrameEnded();
  }

  // ── Internals ─────────────────────────────────────────────────────────

  /// Emits a dashed shape: the fill (if any) is drawn solid on [outline], and
  /// the stroke is drawn on a dashed copy of [outline]. Render items stay dumb
  /// (plain [PathRenderItem]s) — the dashing happens here, at enqueue time.
  /// Dashed shapes don't merge into the shape batch; each emits on its own,
  /// which is fine since dashing is never a hot path.
  void _emitDashed(Path outline, Paint? fill, Paint stroke) {
    final shadow = _activeShadow;
    final dashed = dashPath(outline, _dashPattern!, _dashOffset);
    // Attach the shadow to the solid silhouette (the fill outline) when present,
    // otherwise to the dashed stroke — so a dashed shape casts a single coherent
    // shadow instead of one per pass. Callers pass fold-baked outlines, so no
    // transform materialization here (_addItem, not enqueue).
    if (fill != null) {
      _addItems([
        PathRenderItem(outline, fill, null, shadow: shadow),
        PathRenderItem(dashed, null, stroke),
      ]);
    } else {
      _addItem(PathRenderItem(dashed, null, stroke, shadow: shadow));
    }
  }

  /// True when a batch painted with [fill] and [stroke] can show its
  /// all-fills-then-all-strokes order: both are drawn and they differ in
  /// colour. Fill-only, stroke-only and single-colour batches look the same
  /// in either order, so they never need to split on overlap.
  ///
  /// Memoized on paint identity — queued paints are immutable snapshots.
  bool _stacks(Paint? fill, Paint? stroke) {
    if (fill == null || stroke == null) return false;
    if (!identical(fill, _stacksFill) || !identical(stroke, _stacksStroke)) {
      _stacksFill = fill;
      _stacksStroke = stroke;
      _stacksResult = fill.color != stroke.color;
    }
    return _stacksResult;
  }

  /// Half the clearance, in logical pixels, kept between the drawn extents
  /// of shapes in a translucent batch ([_keepsApart]).
  ///
  /// Measured on Impeller (Metal): translucent polygons two device pixels
  /// apart render identically merged into one path and drawn one by one;
  /// one pixel apart, shared edge pixels move by up to 4 levels. Three
  /// logical pixels keep two device pixels down to a 0.67 trail capture
  /// scale.
  static const double _apartClearance = 1.5;

  // One-entry memo for [_keepsApart], on paint identity like [_stacks].
  Paint? _apartFill;
  Paint? _apartStroke;
  bool _apartResult = false;
  double _bluntPad = _apartClearance;
  double _sharpPad = _apartClearance;
  double _tipReach = 0;

  /// How far around the box of the shape or line being added others have to
  /// stay clear of it.
  double _shapePad = 0;

  void _forgetClearance() {
    _apartFill = _apartStroke = null;
    _apartResult = false;
    _bluntPad = _sharpPad = _apartClearance;
    _tipReach = 0;
  }

  /// True when shapes painted with [fill]/[stroke] may only share a batch
  /// with shapes they keep clear of — a translucent paint, which blends
  /// twice where two shapes drawn one by one overlap and once where a
  /// single path covers both. Clear means not sharing a device pixel, edge
  /// anti-aliasing included: such a batch files every shape's box grown by
  /// its stroke's reach and [_apartClearance], and closes as soon as a new
  /// one lands on any of them.
  bool _keepsApart(Paint? fill, Paint? stroke) {
    if (!identical(fill, _apartFill) || !identical(stroke, _apartStroke)) {
      _apartFill = fill;
      _apartStroke = stroke;
      _apartResult =
          (fill != null && fill.color.a != 1.0) ||
          (stroke != null && stroke.color.a != 1.0);
      var blunt = 0.0, sharp = 0.0, width = 0.0;
      if (stroke != null) {
        width = stroke.strokeWidth + _neonSpread;
        blunt = flut5StrokeReach(stroke, width);
        sharp = flut5StrokeReach(stroke, width, sharp: true);
      }
      _bluntPad = _apartClearance + blunt;
      _sharpPad = _apartClearance + sharp;
      _tipReach = sharp - width / 2;
    }
    return _apartResult;
  }

  /// [box] with [by] more on each side. Sorted first: a shape of negative size
  /// has an inverted box, which growing would shrink.
  static Rect _grown(Rect box, double by) => Rect.fromLTRB(
    math.min(box.left, box.right) - by,
    math.min(box.top, box.bottom) - by,
    math.max(box.left, box.right) + by,
    math.max(box.top, box.bottom) + by,
  );

  /// True when [_beginShape] has to read the box of a shape painted with
  /// [fill]/[stroke] to batch it correctly.
  bool _needsBox(Paint? fill, Paint? stroke, bool oriented) =>
      _chunkWidth > 0 ||
      _pendingTextEntries.isNotEmpty ||
      _pendingShapeTracked ||
      (fill != null && !oriented) ||
      _stacks(fill, stroke) ||
      _keepsApart(fill, stroke);

  /// True when [_beginShape] will read the box of a shape painted with
  /// [fill]/[stroke], so callers that would have to work it out can skip
  /// it otherwise. Besides [_needsBox], that is whenever several batches
  /// are open, or this shape's change of paint may open another, or a fill
  /// run may have to know where it is ([_pathBox]).
  bool _wantsBox(Paint? fill, Paint? stroke, bool oriented) =>
      _needsBox(fill, stroke, oriented) ||
      _openBatches.isNotEmpty ||
      (_webBatching && stroke == null) ||
      (_pendingShapePath != null &&
          _newestStaysOpen &&
          _restingPaintChanges == 0 &&
          (!identical(fill, _pendingShapeFill) ||
              !identical(stroke, _pendingShapeStroke)));

  /// Opens (or continues) the shape batch for [fill]/[stroke] and returns its
  /// path. Besides a change of paint, two things close the open batch, both
  /// because one path is not its shapes drawn one by one:
  ///
  /// * [_stacks] holds and the new shape lands on any shape in the batch —
  ///   its fill has to cover their outlines.
  /// * the new shape, or one it lands on, is filled and not [oriented] — its
  ///   contours may wind counter-clockwise, and opposite windings cancel into
  ///   a hole where they overlap. Shapes that all wind clockwise only add up.
  /// * the paint is translucent ([_keepsApart]) and the new shape comes
  ///   within the clearance of any shape in the batch.
  ///
  /// [bounds] is the box of the geometry about to be added, in queue space
  /// and without stroke width; it is only read when [_wantsBox] holds, so
  /// callers that would have to compute it may pass `null` otherwise.
  ///
  /// The unstroked box is enough: the part of an earlier outline that reaches
  /// into a shape it merely touches lies under that shape's own outline.
  ///
  /// [mergesExactly] is whether the shape rasterizes the same in a path
  /// shared with other shapes as in a path of its own — true of everything
  /// but circles, ellipses and rounded rects. Only such shapes go back into
  /// an older open batch, or share a batch that stays open; see the notes
  /// on [_openBatches].
  ///
  /// [sharp] is whether it may have corners under 90 degrees: its outline
  /// can then reach much further past its box ([flut5StrokeReach]).
  ///
  /// A change of paint does not always open a new batch: the path returned
  /// may be an older open batch's.
  ///
  /// [circleRadius] is set by circles, which may then be kept out of the
  /// path as a circle run: when [_circleRunOpen] holds afterwards and the
  /// path returned is the newest batch's, the caller keeps the circle with
  /// [_keepRunCircle] instead of adding it to the path. Any other shape
  /// joining the batch has the kept circles added to the path first.
  Path _beginShape(
    Paint? fill,
    Paint? stroke,
    Rect? bounds, {
    bool oriented = true,
    bool mergesExactly = true,
    bool sharp = true,
    double? circleRadius,
    bool plainRect = false,
  }) {
    assert(_foldRatio == 1.0, _stretchForgotten);
    final apart = _keepsApart(fill, stroke);
    _shapePad = sharp ? _sharpPad : _bluntPad;
    if (_pendingTextEntries.isNotEmpty) {
      _keepShapesBeneathText(bounds, mergesExactly);
    }
    if (_chunkWidth > 0) _limitBatchExtent(bounds, mergesExactly);
    if (_fillRunFill != null &&
        (!identical(fill, _fillRunFill) || stroke != null)) {
      _flushShapes();
    }
    final stacks = _stacks(fill, stroke);
    final unwound = fill != null && !oriented;
    if (apart) bounds = _grown(bounds!, _shapePad);
    // Nothing in its own batch that this shape has to be kept off.
    final plain = !stacks && !unwound && !apart;
    final reorders = mergesExactly || _reordersShapesWithOwnRenderer;
    if (_pendingShapePath != null) {
      final bool split;
      if (!identical(_pendingShapeFill, fill) ||
          !identical(_pendingShapeStroke, stroke)) {
        // Another colour: the shape goes back into an older open batch, or
        // the newest batch is left open or closed to make way for a new one.
        final olderBatch = _changeColourBatch(
          fill,
          stroke,
          bounds,
          plain && reorders,
          sharp,
        );
        if (olderBatch != null) return olderBatch;
        split = false;
      } else if (_pendingShapeTracked) {
        // A clockwise shape in a non-stacking batch only has the unwound
        // shapes to avoid; everything else has every shape to avoid.
        split = _pendingShapeBoxes.overlaps(
          bounds!.left,
          bounds.top,
          bounds.right,
          bounds.bottom,
          markedOnly: !stacks && !unwound && !apart,
        );
      } else {
        // The batch kept no boxes, so a shape that must be tested can't
        // join it. (A translucent batch always keeps them.)
        split = unwound;
      }
      if (split) _flushShapes();
    }
    if (_pendingShapePath == null) {
      _pendingHasSharpCorners = false;
      _pendingShapeTracked = !plain;
      _pendingMergesExactly = mergesExactly;
      // The first open batch needs no boxes; a later one needs every one.
      _newestStaysOpen =
          plain &&
          reorders &&
          _mayReorderShapes &&
          // On the web a colour batch kept open spans the canvas, and each
          // one is a canvas-wide coverage mask — see [_webBatching].
          !_webBatching &&
          (_openBatches.isEmpty || bounds != null);
    } else {
      if (!mergesExactly) _pendingMergesExactly = false;
      if (!reorders) _newestStaysOpen = false;
    }
    _pendingHasSharpCorners |= sharp;
    if (_pendingShapeTracked) {
      // The tips of this outline may reach further into a later shape than
      // that one's own outline covers them.
      final box = stacks && sharp && !apart
          ? _grown(bounds!, _tipReach)
          : bounds!;
      _pendingShapeBoxes.add(
        box.left,
        box.top,
        box.right,
        box.bottom,
        marked: unwound,
      );
    } else if (_openBatches.isNotEmpty) {
      if (bounds != null) {
        _keepNewestShapeBox(
          bounds.left,
          bounds.top,
          bounds.right,
          bounds.bottom,
        );
      } else {
        _newestStaysOpen = false;
      }
    }
    _flushPoints();
    _flushLines();
    _flushImages();
    final opening = _pendingShapePath == null;
    final path = _pendingShapePath ??= _takeBatchPath();
    if (opening && path is Flut5TracedPath) path.isKeptApart = apart;
    if (_webBatching && stroke == null) _growPathBox(opening, bounds);
    _pendingShapeFill = fill;
    _pendingShapeStroke = stroke;
    // Rides along on the batch — setShadowState flushes on change, so an open
    // batch always matches the current shadow.
    _pendingShapeShadow = _activeShadow;
    _opensSoftBatch = false;
    if (_activeShadow != null) {
      _pendingSoft = opening ? null : Flut5SoftFill.asIs;
      _opensSoftBatch = opening && _softens(fill);
    }
    _continueCircleRun(opening, fill, stroke, circleRadius);
    if (opening) {
      _rectRunLength = 0;
      _rectRunOpen = plainRect;
    } else if (_rectRunOpen && !plainRect) {
      _addRectRunToPath();
    }
    return path;
  }

  /// Whether a plain shape painted with [fill] and [stroke] goes into the
  /// fill run: one with just a plain fill, on the web. Not under a blur or
  /// shadow, which need it as a shape; in a clip; on a canvas carrying a scale
  /// of its own, which measures distances differently; or in a pixelate scope,
  /// whose blocks average what one path covers.
  bool _joinsFillRun(Paint? fill, Paint? stroke) {
    if (fill == null || stroke != null || !_webBatching) return false;
    // Whatever else is asked below closes the run when it changes.
    if (identical(fill, _fillRunFill)) return true;
    return _activeShadow == null &&
        _blurLayer == null &&
        _clipRecordingPath == null &&
        !_canvasLinear &&
        _pixelateScopes == 0 &&
        fill.isAntiAlias &&
        _plainPaint(fill);
  }

  // Each of these adds a shape to the fill run and returns `true`, unless it
  // has no size or isn't anywhere: it then goes the way of every other shape.

  bool _addCircleToFillRun(double cx, double cy, double radius, Paint fill) {
    if (_foldIsUneven) {
      final box = Rect.fromLTRB(
        cx - radius,
        cy - radius,
        cx + radius,
        cy + radius,
      );
      return radius > 0 && _addEllipseToFillRun(box, fill);
    }
    final x = _foldX(cx, cy), y = _foldY(cx, cy), r = radius * _foldScale;
    if (!(r > 0) || !(x + y + r).isFinite) return false;
    if (!_continuesFillRun(fill)) {
      _openFillRun(
        fill,
        _placesFills ? Rect.fromLTRB(x - r, y - r, x + r, y + r) : null,
      );
    }
    _fillRun.addCircle(x, y, r);
    return true;
  }

  bool _addRectToFillRun(Rect rect, Paint fill) {
    if (rect.width == 0 || rect.height == 0 || !_isFinite(rect)) return false;
    if (!_continuesFillRun(fill)) {
      _openFillRun(fill, _placesFills ? _foldBounds(rect) : null);
    }
    rect = _stretched(rect);
    return _fillRun.addRect(
      rect.left,
      rect.top,
      rect.right,
      rect.bottom,
      _foldA,
      _foldB,
      _foldDx,
      _foldDy,
    );
  }

  /// Whether [rect] and the fold are made of numbers an edge can be at.
  bool _isFinite(Rect rect) =>
      (rect.left +
              rect.top +
              rect.right +
              rect.bottom +
              _foldDx +
              _foldDy +
              _foldScale)
          .isFinite;

  /// The rect that [rect] is to be drawn as where [_foldRatio] isn't known.
  Rect _stretched(Rect rect) {
    final ratio = _foldRatio;
    if (ratio == 1.0) return rect;
    final top = rect.top * ratio, bottom = rect.bottom * ratio;
    return ratio > 0
        ? Rect.fromLTRB(rect.left, top, rect.right, bottom)
        : Rect.fromLTRB(rect.left, bottom, rect.right, top);
  }

  bool _addEllipseToFillRun(Rect rect, Paint fill) {
    final width = rect.width.abs(), height = rect.height.abs();
    if (!(width > 0 && height > 0)) return false;
    final uneven = width - height;
    if (uneven < 1e-9 && uneven > -1e-9 && !_foldIsUneven) {
      final center = rect.center;
      if (!_addCircleToFillRun(center.dx, center.dy, width / 2, fill)) {
        return false;
      }
      _fillRun.keepCirclesTogether();
      return true;
    }
    rect = _clockwise(rect);
    final shape = _movesOnly ? _moved(rect) : _stretched(rect);
    return _addOtherToFillRun(
      EllipseRenderItem(shape, fill, null),
      rect,
      fill,
      folded: _movesOnly,
    );
  }

  bool _addRRectToFillRun(RRect rrect, Paint fill) {
    if (!(rrect.width > 0 && rrect.height > 0)) return false;
    if (_foldRatio != 1.0) return false;
    final placed = _movesOnly && _hasFoldOffset
        ? rrect.shift(Offset(_foldDx, _foldDy))
        : rrect;
    return _addOtherToFillRun(
      RectRenderItem(Rect.zero, placed, fill, null),
      rrect.outerRect,
      fill,
      folded: _movesOnly,
    );
  }

  bool _addArcToFillRun(
    Rect rect,
    double startAngle,
    double sweepAngle,
    bool useCenter,
    Paint fill,
  ) {
    if (!(rect.width > 0 && rect.height > 0 && sweepAngle > 0)) return false;
    if (_foldRatio != 1.0) return false;
    // A scroll container's content ends where the arc does, not its oval, and
    // only a path knows where that is.
    if (_chunkWidth > 0 || !(startAngle + sweepAngle).isFinite) return false;
    // Beyond a full turn a path starts over, while an arc stays a full oval.
    if (sweepAngle > 2 * math.pi) return false;
    final isRound = rect.width == rect.height;
    return _addOtherToFillRun(
      _movesOnly || !isRound
          ? ArcRenderItem(
              _movesOnly ? _moved(rect) : rect,
              startAngle,
              sweepAngle,
              useCenter,
              fill,
              null,
            )
          // Turning a round one only moves where it starts.
          : ArcRenderItem(
              _foldedSquare(rect),
              startAngle + math.atan2(_foldB, _foldA),
              sweepAngle,
              useCenter,
              fill,
              null,
            ),
      rect,
      fill,
      folded: _movesOnly || isRound,
    );
  }

  /// Adds the polygon through the corners in [_runCorners], the `x, y` pairs
  /// that make up its first [length] numbers.
  bool _addPolygonToFillRun(int length, Paint fill, {required bool reversed}) {
    if (length < 6) return false;
    final corners = _runCorners;
    double sum = 0;
    for (var i = 0; i < length; i += 2) {
      final x = corners[i], y = corners[i + 1];
      sum += corners[i] = _foldX(x, y);
      sum += corners[i + 1] = _foldY(x, y);
    }
    if (!sum.isFinite) return false;
    if (!_continuesFillRun(fill)) {
      _openFillRun(fill, _placesFills ? _runCornerBounds(length) : null);
    }
    final isMirrored = _foldRatio < 0;
    _fillRun.addPolygon(corners, length, reversed: reversed != isMirrored);
    return true;
  }

  Rect _runCornerBounds(int length) {
    final corners = _runCorners;
    double left = corners[0], top = corners[1];
    double right = left, bottom = top;
    for (var i = 2; i < length; i += 2) {
      left = math.min(left, corners[i]);
      right = math.max(right, corners[i]);
      top = math.min(top, corners[i + 1]);
      bottom = math.max(bottom, corners[i + 1]);
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  /// Whether the fold leaves shapes the size and way round they were drawn.
  bool get _movesOnly => !_foldHasLinear;

  Rect _moved(Rect rect) =>
      _hasFoldOffset ? rect.translate(_foldDx, _foldDy) : rect;

  /// Adds [item], which draws a shape with the box [rect] in the sketch's own
  /// coordinates. [folded] when the fold is baked in already.
  bool _addOtherToFillRun(
    Flut5RenderItem item,
    Rect rect,
    Paint fill, {
    required bool folded,
  }) {
    if (!_isFinite(rect)) return false;
    if (!_continuesFillRun(fill)) {
      _openFillRun(fill, _placesFills ? _foldBounds(rect) : null);
    }
    _fillRun.addOther(
      folded ? item : TurnedRenderItem(item, _foldA, _foldB, _foldDx, _foldDy),
      (rect.width + rect.height * _foldRatio.abs()) * _foldScale,
    );
    return true;
  }

  bool _continuesFillRun(Paint fill) =>
      identical(fill, _fillRunFill) && !_placesFills;

  /// Whether a shape's place decides if it can join the open fill run: under
  /// text that waits to be drawn on top, or in a scroll container, which
  /// keeps its batches small.
  bool get _placesFills => _pendingTextEntries.isNotEmpty || _chunkWidth > 0;

  /// Makes way for a shape at [bounds] in the fill run of [fill], opening it
  /// if need be: as [_beginShape] does for one in the batch's path. [bounds]
  /// may be left out unless [_placesFills].
  void _openFillRun(Paint fill, Rect? bounds) {
    if (_pendingTextEntries.isNotEmpty) {
      _shapePad = _apartClearance;
      _keepShapesBeneathText(bounds, true);
    }
    if (_chunkWidth > 0) _limitBatchExtent(bounds, true);
    if (identical(fill, _fillRunFill)) return;
    if (_pendingShapeHasContent &&
        (!identical(fill, _pendingShapeFill) || _pendingShapeStroke != null)) {
      _flushShapes(keepsPointsOpen: true, keepsLinesOpen: true);
    }
    // The point and line batches stay open: this run may join them when it
    // is queued ([_queueFillRun]), and is queued after them if it does not.
    _flushImages();
    if (!_pendingShapeHasContent) {
      _pendingShapeFill = fill;
      _pendingMergesExactly = true;
      _pendingShapeHasContent = true;
    }
    _fillRunFill = fill;
    _takeBackLastMark(fill);
    _lastFillArgb = fill.color.toARGB32();
  }

  /// Grows [_pathBox] by the box of a shape just added to the batch's path,
  /// the first one when [opening].
  void _growPathBox(bool opening, Rect? bounds) {
    if (bounds == null) {
      _pathBox = Rect.largest;
      return;
    }
    final box = Rect.fromLTRB(
      math.min(bounds.left, bounds.right),
      math.min(bounds.top, bounds.bottom),
      math.max(bounds.left, bounds.right),
      math.max(bounds.top, bounds.bottom),
    );
    _pathBox = opening ? box : _pathBox!.expandToInclude(box);
  }

  /// Queues the open fill run. What has to share a path joins the batch's, or
  /// makes one if there is none.
  ///
  /// A run of nothing but circles joins the point batches instead where it
  /// can ([_fillRunMayJoinPointBatches]), and one of nothing but upright
  /// rects the line batches ([_fillRunMayJoinLineBatches]). Those stay open
  /// after that only if [keepsPointsOpen] or [keepsLinesOpen]: for a caller
  /// that queues nothing itself.
  void _queueFillRun({
    required bool keepsPointsOpen,
    required bool keepsLinesOpen,
  }) {
    final fill = _fillRunFill!;
    _fillRunFill = null;
    final merges =
        fill.color.a == 1.0 &&
        (_fillRun.mergeIfSmall(_pathBox, pixelRatio) ||
            _fillRun.findStructures(_pathBox));
    _lastFillArgb = -1;
    if (!merges && _makesMarksOfFillRun(fill)) {
      _pendingShapeHasContent = false;
      if (!keepsPointsOpen && !keepsLinesOpen) _flushMarks();
      return;
    }
    _flushMarks();
    final looseCircles = !merges && _fillRunMayJoinPointBatches;
    if (looseCircles && _makesWayAmongPointBatches()) {
      assert(_lineCount == 0 && _openLineBatches.isEmpty);
      _circlePointPaint = _circlePointPaints.of(fill, _fillRun.firstRadius * 2);
      _fillRun.handCentresTo(_takeCircleCentre);
      _circlesAmongPoints = true;
      if (!keepsPointsOpen) _flushPoints();
      if (_pendingShapePath == null) _pendingShapeHasContent = false;
      return;
    }
    final looseRects = !merges && !looseCircles && _fillRunMayJoinLineBatches;
    if (looseRects && _makesWayAmongLineBatches()) {
      assert(_pointCount == 0 && _openPointBatches.isEmpty);
      _rectLineFill = fill;
      _fillRun.handRectsTo(_takeRectEdges);
      _fillRun.clear();
      _rectsAmongLines = true;
      if (!keepsLinesOpen) _flushLines();
      if (_pendingShapePath == null) _pendingShapeHasContent = false;
      return;
    }
    // Whatever waits in the point or line batches was drawn before this run.
    _flushPoints();
    _flushLines();
    final itemsBefore = _items.length;
    final radius = looseCircles ? _fillRun.firstRadius : 0.0;
    // Not while the line batches rest: nothing takes the rects back then.
    final remembersRects =
        looseRects &&
        _restingLinePaintChanges == 0 &&
        _fillRun.rectCount <= _mostRememberedRects;
    if (remembersRects) {
      _lastLooseRectCount = 0;
      _fillRun.handRectsTo(_rememberRectEdges);
    }
    if (merges) {
      if (_pendingShapeTracked && _fillRun.anyMerging(_mayCutHole)) {
        final path = _takeBatchPath();
        _mergeFillRunInto(path);
        _items.add(PathRenderItem(path, fill, null));
      } else {
        _addCircleRunToPath();
        _addRectRunToPath();
        _mergeFillRunInto(_pendingShapePath ??= _takeBatchPath());
      }
    }
    _fillRun.queueOn(_items, fill, _takePath);
    if (_pendingShapePath == null) _pendingShapeHasContent = false;
    if (looseCircles && _items.length == itemsBefore + 1) {
      _lastLooseCircles = _items.last;
      _lastLooseCirclesFill = fill;
      _lastLooseCirclesRadius = radius;
    }
    if (remembersRects && _items.length == itemsBefore + 1) {
      _lastLooseRects = _items.last;
      _lastLooseRectsFill = fill;
    }
  }

  void _mergeFillRunInto(Path path) {
    final isOnlyRun = path is Flut5TracedPath && path.isEmpty;
    _fillRun.mergeInto(path);
    if (isOnlyRun) path.crossesClearly = _fillRun.crossesClearly;
  }

  // ── Circles among the point batches (Skia) ────────────────────────────
  //
  // A sketch that changes colour or size from one circle to the next ends a
  // fill run with every circle, and each went out as a call of its own. On
  // Skia such a circle is a round point, though (see [CircleRunRenderItem]),
  // and points of many paints share calls already: a point goes back into
  // the latest batch of its paint when it lands on nothing drawn since
  // ([_tryJoinOrParkPointBatch]). So a run of loose circles of one radius is
  // handed to the point batches, as points of a paint made from its fill.
  //
  // Only circles that follow circles go that way. A circle between shapes of
  // other kinds has nothing to share a call with, so the first run of
  // circles is queued as ever and only remembered ([_lastLooseCircles]): if
  // the very next thing queued is another such run, the first is taken back
  // out of the queue and both go to the point batches, where every further
  // run joins them for as long as nothing else is drawn.
  //
  // What comes out is a [CircleRunRenderItem] per batch, or the
  // [CircleRenderItem] a lone circle has always been.

  final _FillStrokePaints _circlePointPaints = _FillStrokePaints(
    StrokeCap.round,
  );

  /// The point paint of the circles [_takeCircleCentre] is being handed.
  Paint? _circlePointPaint;

  /// Whether circles are among the point batches that are open now.
  bool _circlesAmongPoints = false;

  /// The item of the last fill run that was nothing but loose circles of one
  /// radius, with the run's fill and radius, for as long as it is the last
  /// item in the queue.
  Flut5RenderItem? _lastLooseCircles;
  Paint? _lastLooseCirclesFill;
  double _lastLooseCirclesRadius = 0;

  /// Whether the fill run, about to be queued, is one the point batches
  /// could take. Not under text that waits on top or in a scroll container,
  /// which place shapes by their own rules, or where points have to keep
  /// their order ([_mayReorderShapes]).
  bool get _fillRunMayJoinPointBatches =>
      _circlesAsPoints &&
      _neonGroups == 0 &&
      _fillRun.holdsOnlyLooseCirclesOfOneRadius &&
      _pendingShapePath == null &&
      !_placesFills &&
      _blurLayer == null &&
      _mayReorderShapes;

  /// Whether a run of loose circles goes to the point batches: when circles
  /// are among them already, or once the run queued just before, which is
  /// moved there with it, was one too. Not while the batches rest after
  /// joining too rarely.
  bool _makesWayAmongPointBatches() {
    if (_restingPointPaintChanges > 0) {
      _restingPointPaintChanges--;
      return false;
    }
    return _circlesAmongPoints || _takesBackLastLooseCircles();
  }

  /// Moves the circles of [_lastLooseCircles] from the queue to the point
  /// batches, if they are still the last thing queued and no point or line
  /// waits that was drawn after them.
  bool _takesBackLastLooseCircles() {
    final item = _lastLooseCircles;
    if (item == null ||
        _items.isEmpty ||
        !identical(_items.last, item) ||
        _holdsPointsOrLines) {
      return false;
    }
    _items.removeLast();
    _lastLooseCircles = null;
    _circlePointPaint = _circlePointPaints.of(
      _lastLooseCirclesFill!,
      _lastLooseCirclesRadius * 2,
    );
    _lastLooseCirclesFill = null;
    if (item is CircleRenderItem) {
      _appendCircleAsPoint(item.center.dx, item.center.dy);
    } else if (item is CircleRunRenderItem) {
      final centres = item.centres;
      for (var i = 0; i + 1 < centres.length; i += 2) {
        _appendCircleAsPoint(centres[i], centres[i + 1]);
      }
    }
    return true;
  }

  late final void Function(double x, double y) _takeCircleCentre =
      _appendCircleAsPoint;

  /// Adds a circle at ([x], [y]), already folded, to the point batches as a
  /// point of [_circlePointPaint].
  void _appendCircleAsPoint(double x, double y) {
    final paint = _circlePointPaint!;
    if (!identical(_pendingPointPaint, paint)) {
      if (_pendingPointPaint != null &&
          _tryJoinOrParkPointBatch(x, y, paint, false)) {
        return;
      }
      _pendingPointPaint = paint;
      _pendingPointShadow = null;
    }
    _ensurePointCapacity(_pointCount + 2);
    _pointBuffer[_pointCount++] = x;
    _pointBuffer[_pointCount++] = y;
  }

  /// The item that draws the first [count] numbers of [coords] as points of
  /// [paint]: circles when the paint was made for them.
  Flut5RenderItem _pointItem(
    Float32List coords,
    int count,
    Paint paint,
    Flut5ShadowSpec? shadow,
  ) {
    final fill = _circlePointPaints.fillOf(paint);
    if (fill == null) {
      return MultiPointRenderItem(
        _allocArenaCopy(coords, count),
        paint,
        shadow: shadow,
      );
    }
    final radius = paint.strokeWidth / 2;
    if (count == 2) {
      return CircleRenderItem(Offset(coords[0], coords[1]), radius, fill, null);
    }
    return CircleRunRenderItem(_allocArenaCopy(coords, count), radius, paint);
  }

  /// Whether a point or a line waits to be queued.
  bool get _holdsPointsOrLines =>
      _pendingPointPaint != null ||
      _openPointBatches.isNotEmpty ||
      _pendingLinePaint != null ||
      _openLineBatches.isNotEmpty;

  // ── Rects among the line batches (web) ────────────────────────────────
  //
  // A grid whose cells change colour from one to the next (a noise map,
  // pixel art, a game of life) ends a fill run with nearly every cell, and
  // each went out as a call of its own. A rect that isn't turned is a thick
  // line with flat ends, though (see [RectRunRenderItem]), and lines of many
  // paints share calls already: a line goes back into the latest batch of
  // its paint when it lands on nothing drawn since
  // ([_tryJoinOrParkLineBatch]). So a run of loose upright rects is handed
  // to the line batches, as lines of a paint made from its fill, by the
  // rules circles join the point batches by: only rects that follow rects.
  //
  // What a rect may not land on is measured in pixels of the screen where
  // the frame is shown on those and nowhere else
  // ([_showsOnScreenPixelsOnly]). The cells of a grid touch, or nearly, and
  // two rects that touch no pixel in common come out the same in either
  // order however close they are. Elsewhere they keep the clearance of
  // every other shape.
  //
  // What comes out is a [RectRunRenderItem] per batch, or the
  // [RectRenderItem] a lone rect has always been. That one is not a matter
  // of taste: lines that share a call draw the pixels of their rects at any
  // size, but Chrome draws a line that is alone in its call another way,
  // which differs from the rect at its corners and edges by up to 60 of 255
  // (measured on CanvasKit and skwasm).

  final _FillStrokePaints _rectLinePaints = _FillStrokePaints(
    StrokeCap.butt,
    sizeTolerance: _rectSizeTolerance,
  );

  /// Rects whose shorter sides differ by less than this share a paint: far
  /// too little to show, and more than `(left + width) - left` ever loses
  /// (the tolerance a fill run has for the sizes of its rects).
  static const double _rectSizeTolerance = 1 / 65536;

  /// How close to the line between two pixels an edge counts as on it. An
  /// edge that close gives the pixel beyond it less than a 256th of its
  /// colour, which no screen shows.
  static const double _onPixelEdgeTolerance = 1 / 256;

  /// A run of more rects than this is not remembered for joining the line
  /// batches later ([_lastLooseRects]): it draws in one call as it is.
  static const int _mostRememberedRects = 64;

  /// Keeps loose rects out of the line batches, or lets them in again with
  /// `null`. Test seam: the picture has to be the same either way.
  @visibleForTesting
  static bool? debugRectsJoinLines;

  /// The fill of the rects [_takeRectEdges] is being handed.
  Paint? _rectLineFill;

  /// Whether rects are among the line batches that are open now.
  bool _rectsAmongLines = false;

  /// The item of the last fill run that was nothing but loose upright rects,
  /// with the run's fill and the edges of its rects, for as long as it is
  /// the last item in the queue.
  Flut5RenderItem? _lastLooseRects;
  Paint? _lastLooseRectsFill;
  Float64List _lastLooseRectEdges = Float64List(4 * 16);
  int _lastLooseRectCount = 0;

  /// Whether the fill run, about to be queued, is one the line batches could
  /// take: as [_fillRunMayJoinPointBatches] for circles.
  bool get _fillRunMayJoinLineBatches =>
      debugRectsJoinLines != false &&
      _neonGroups == 0 &&
      _fillRun.holdsOnlyLooseUprightRects &&
      _pendingShapePath == null &&
      !_placesFills &&
      _blurLayer == null &&
      _mayReorderShapes;

  /// Whether a run of loose rects goes to the line batches: when rects are
  /// among them already, or once the run queued just before, which is moved
  /// there with it, was one too. Not while the batches rest after joining
  /// too rarely.
  bool _makesWayAmongLineBatches() {
    if (_restingLinePaintChanges > 0) {
      _restingLinePaintChanges--;
      return false;
    }
    return _rectsAmongLines || _takesBackLastLooseRects();
  }

  /// Moves the rects of [_lastLooseRects] from the queue to the line
  /// batches, if they are still the last thing queued and no point or line
  /// waits that was drawn after them.
  bool _takesBackLastLooseRects() {
    final item = _lastLooseRects;
    if (item == null ||
        _items.isEmpty ||
        !identical(_items.last, item) ||
        _holdsPointsOrLines) {
      return false;
    }
    _items.removeLast();
    _lastLooseRects = null;
    _rectLineFill = _lastLooseRectsFill;
    _lastLooseRectsFill = null;
    final edges = _lastLooseRectEdges;
    for (var at = 0, end = _lastLooseRectCount * 4; at < end; at += 4) {
      _appendRectAsLine(edges[at], edges[at + 1], edges[at + 2], edges[at + 3]);
    }
    return true;
  }

  late final void Function(double, double, double, double) _rememberRectEdges =
      _keepRectEdges;

  /// Notes the edges of a rect of the run that [_lastLooseRects] will stand
  /// for.
  void _keepRectEdges(double left, double top, double right, double bottom) {
    final at = _lastLooseRectCount * 4;
    if (at == _lastLooseRectEdges.length) {
      _lastLooseRectEdges = Float64List(at * 2)
        ..setRange(0, at, _lastLooseRectEdges);
    }
    final edges = _lastLooseRectEdges;
    edges[at] = left;
    edges[at + 1] = top;
    edges[at + 2] = right;
    edges[at + 3] = bottom;
    _lastLooseRectCount++;
  }

  late final void Function(double, double, double, double) _takeRectEdges =
      _appendRectAsLine;

  /// Adds the rect with these edges, already folded, to the line batches as
  /// the line down its middle, along its longer side, in a paint of
  /// [_rectLineFill] as wide as its shorter one.
  void _appendRectAsLine(double left, double top, double right, double bottom) {
    final width = right - left, height = bottom - top;
    final lengthwise = width >= height;
    final paint = _rectLinePaints.of(
      _rectLineFill!,
      lengthwise ? height : width,
    );
    double x1 = left, y1 = top, x2 = right, y2 = bottom;
    if (lengthwise) {
      y1 = y2 = (top + bottom) / 2;
    } else {
      x1 = x2 = (left + right) / 2;
    }
    if (!identical(_pendingLinePaint, paint)) {
      if (_pendingLinePaint != null &&
          _tryJoinOrParkLineBatch(x1, y1, x2, y2, paint, false, isRect: true)) {
        return;
      }
      _pendingLinePaint = paint;
      _pendingLineShadow = null;
      _pendingLineIsRects = true;
    }
    _ensureLineCapacity(_lineCount + 4);
    _lineBuffer[_lineCount++] = x1;
    _lineBuffer[_lineCount++] = y1;
    _lineBuffer[_lineCount++] = x2;
    _lineBuffer[_lineCount++] = y2;
  }

  // The box that stands for a rect among the line batches, as
  // [_placeRectBox] left it, or for an image among the image batches
  // ([_placeImageBox]).
  double _rectBoxLeft = 0;
  double _rectBoxTop = 0;
  double _rectBoxRight = 0;
  double _rectBoxBottom = 0;

  /// Works out the box of the rect that a line from ([x1], [y1]) to
  /// ([x2], [y2]) draws, [half] its width to either side: one that
  /// [_appendRectAsLine] made, so it runs along x or along y.
  void _placeRectOfLine(
    double x1,
    double y1,
    double x2,
    double y2,
    double half,
  ) {
    if (y1 == y2) {
      _placeRectBox(x1, y1 - half, x2, y1 + half);
    } else {
      _placeRectBox(x1 - half, y1, x1 + half, y2);
    }
  }

  /// Whether this frame is only ever shown on the pixels [pixelRatio] tells
  /// of: the canvas lies on those of the screen, and the trail, if the frame
  /// joins one, is stored with the same. A frame whose latest background
  /// covers the canvas joins none.
  ///
  /// A trail stored coarser gives two rects that touch on the screen a pixel
  /// in common, where the one drawn later shows.
  bool get _showsOnScreenPixelsOnly =>
      liesOnScreenPixels &&
      (trailKeepsScreenPixels || lastBackgroundIsOpaqueFullCanvas);

  /// Works out the box a rect with these edges may share with nothing drawn
  /// between it and its batch.
  ///
  /// On the pixels of the screen that is the pixels it touches: a rect's
  /// edge is smoothed within the pixel it crosses and no further, so rects
  /// with no pixel in common can't show which was drawn first. Edges count
  /// as on the line between two pixels within [_onPixelEdgeTolerance].
  /// Elsewhere it is the rect with the clearance of every shape around it.
  void _placeRectBox(double left, double top, double right, double bottom) {
    if (!_showsOnScreenPixelsOnly) {
      _rectBoxLeft = left - _apartClearance;
      _rectBoxTop = top - _apartClearance;
      _rectBoxRight = right + _apartClearance;
      _rectBoxBottom = bottom + _apartClearance;
      return;
    }
    final ratio = pixelRatio;
    const tolerance = _onPixelEdgeTolerance;
    _rectBoxLeft = (left * ratio + tolerance).floorToDouble() / ratio;
    _rectBoxTop = (top * ratio + tolerance).floorToDouble() / ratio;
    _rectBoxRight = (right * ratio - tolerance).ceilToDouble() / ratio;
    _rectBoxBottom = (bottom * ratio - tolerance).ceilToDouble() / ratio;
  }

  /// Files the box that [_placeRectBox] worked out under [batch].
  void _keepRectBox(int batch) => _laterLineBoxes.add(
    _rectBoxLeft,
    _rectBoxTop,
    _rectBoxRight,
    _rectBoxBottom,
    batch: batch,
  );

  /// The item that draws the first [count] numbers of [coords] as lines of
  /// [paint]: rects when the paint was made for them, and then a rect that is
  /// alone goes out as the rect it is, never as a line.
  Flut5RenderItem _lineItem(
    Float32List coords,
    int count,
    Paint paint,
    Flut5ShadowSpec? shadow,
  ) {
    final fill = _rectLinePaints.fillOf(paint);
    if (fill == null) {
      return MultiLineRenderItem(
        _allocArenaCopy(coords, count),
        paint,
        shadow: shadow,
      );
    }
    final half = paint.strokeWidth / 2;
    double left = double.infinity, top = double.infinity;
    double right = double.negativeInfinity, bottom = double.negativeInfinity;
    for (var i = 0; i < count; i += 4) {
      final x1 = coords[i], y1 = coords[i + 1];
      final x2 = coords[i + 2], y2 = coords[i + 3];
      final alongX = y1 == y2;
      final rectLeft = alongX ? x1 : x1 - half;
      final rectTop = alongX ? y1 - half : y1;
      final rectRight = alongX ? x2 : x1 + half;
      final rectBottom = alongX ? y1 + half : y2;
      if (rectLeft < left) left = rectLeft;
      if (rectTop < top) top = rectTop;
      if (rectRight > right) right = rectRight;
      if (rectBottom > bottom) bottom = rectBottom;
    }
    final bounds = Rect.fromLTRB(left, top, right, bottom);
    if (count == 4) return RectRenderItem(bounds, null, fill, null);
    return RectRunRenderItem(
      _allocArenaCopy(coords, count),
      ui.PointMode.lines,
      paint,
      bounds,
    );
  }

  /// Whether a box reaches into that of a shape in the batch's path which may
  /// wind counter-clockwise, and would cut a hole into whatever it overlaps.
  bool _landsOnUnwoundShape(
    double left,
    double top,
    double right,
    double bottom,
  ) => _pendingShapeBoxes.overlaps(left, top, right, bottom, markedOnly: true);

  /// Keeps one rect of the open run.
  void _keepRunRect(Rect rect) {
    final offset = _rectRunLength;
    if (offset + 4 > _rectRun.length) {
      _rectRun = Float64List(_rectRun.length * 2)
        ..setRange(0, offset, _rectRun);
    }
    _rectRun[offset] = rect.left;
    _rectRun[offset + 1] = rect.top;
    _rectRun[offset + 2] = rect.right;
    _rectRun[offset + 3] = rect.bottom;
    _rectRunLength = offset + 4;
  }

  /// Ends the open rect run by adding its rects to the newest batch's path,
  /// in the order they were drawn.
  void _addRectRunToPath() {
    if (!_rectRunOpen) return;
    _rectRunOpen = false;
    final path = _pendingShapePath;
    if (path != null) {
      final run = _rectRun;
      for (var i = 0; i < _rectRunLength; i += 4) {
        path.addRect(Rect.fromLTRB(run[i], run[i + 1], run[i + 2], run[i + 3]));
      }
    }
    _rectRunLength = 0;
  }

  /// Queues the open rect run from its kept geometry: as merged lines where
  /// [RectOutlineRenderItem] allows them, as the rects' path otherwise.
  Flut5RenderItem _takeRectRun() {
    final fill = _pendingShapeFill;
    final stroke = _pendingShapeStroke;
    final shadow = _pendingShapeShadow;
    final lines =
        stroke != null &&
        shadow == null &&
        screenUpright &&
        RectOutlineRenderItem.linesAllowed &&
        RectOutlineRenderItem.strokes(stroke);
    final geometry = rectBatchGeometry(
      _rectRun,
      _rectRunLength,
      outline: lines,
    );
    _rectRunOpen = false;
    _rectRunLength = 0;
    if (lines && geometry.outline != null) {
      return RectOutlineRenderItem(geometry, fill, stroke);
    }
    return PathRenderItem(
      geometry.rects,
      fill,
      stroke,
      shadow: shadow,
      soft: Flut5SoftFill.asIs,
      hasSharpCorners: false,
    );
  }

  /// Opens, extends or ends the newest batch's circle run for a shape that
  /// has just joined it — see the notes on [_circleRunOpen]. [radius] is the
  /// shape's when it is a circle, `null` otherwise.
  void _continueCircleRun(
    bool opening,
    Paint? fill,
    Paint? stroke,
    double? radius,
  ) {
    final runs =
        radius != null &&
        radius > 0 &&
        fill != null &&
        stroke == null &&
        fill.isAntiAlias &&
        _activeShadow == null &&
        _circlesAsPoints;
    if (opening) {
      _circleRunLength = 0;
      _circleRunOpen = runs;
      if (runs) _circleRunRadius = radius;
      return;
    }
    if (!_circleRunOpen || (runs && radius == _circleRunRadius)) return;
    _addCircleRunToPath();
  }

  /// Keeps one circle of the open run, centred on ([x], [y]).
  void _keepRunCircle(double x, double y) {
    if (_circleRunLength + 2 > _circleRun.length) {
      _circleRun = Float64List(_circleRun.length * 2)
        ..setRange(0, _circleRunLength, _circleRun);
    }
    _circleRun[_circleRunLength++] = x;
    _circleRun[_circleRunLength++] = y;
  }

  /// Ends the open circle run by adding its circles to the newest batch's
  /// path, in the order they were drawn — the path they would have been in
  /// all along.
  void _addCircleRunToPath() {
    if (!_circleRunOpen) return;
    _circleRunOpen = false;
    final path = _pendingShapePath;
    if (path != null) {
      final r = _circleRunRadius;
      final run = _circleRun;
      for (var i = 0; i < _circleRunLength; i += 2) {
        final x = run[i];
        final y = run[i + 1];
        path.addOval(Rect.fromLTRB(x - r, y - r, x + r, y + r));
      }
    }
    _circleRunLength = 0;
  }

  /// Queues the open circle run as one [CircleRunRenderItem].
  CircleRunRenderItem _takeCircleRun(Paint fill) {
    final length = _circleRunLength;
    if (_circleRunScratch.length < length) {
      _circleRunScratch = Float32List(_circleRun.length);
    }
    final scratch = _circleRunScratch;
    final run = _circleRun;
    for (var i = 0; i < length; i++) {
      scratch[i] = run[i];
    }
    final radius = _circleRunRadius;
    _circleRunOpen = false;
    _circleRunLength = 0;
    return CircleRunRenderItem(
      _allocArenaCopy(scratch, length),
      radius,
      _circleRunPaint(fill, radius),
    );
  }

  /// [fill] as a point paint for circles of [radius]: a round point
  /// `2 * radius` wide.
  Paint _circleRunPaint(Paint fill, double radius) {
    if (identical(fill, _circleRunPaintFill) &&
        radius == _circleRunPaintRadius) {
      return _circleRunPaintMemo!;
    }
    _circleRunPaintFill = fill;
    _circleRunPaintRadius = radius;
    return _circleRunPaintMemo = Paint()
      ..color = fill.color
      ..blendMode = fill.blendMode
      ..isAntiAlias = fill.isAntiAlias
      ..invertColors = fill.invertColors
      ..strokeWidth = radius * 2
      ..strokeCap = StrokeCap.round;
  }

  /// Makes way for a shape whose paints are not the newest batch's — see
  /// the notes on [_openBatches].
  ///
  /// Returns the path of the older open batch the shape goes back into,
  /// when one draws with its paints and the shape keeps clear of everything
  /// in the batches opened after that one. Otherwise returns `null` with the
  /// newest batch either left open, when it can be, or closed along with
  /// every other open batch — so the caller opens a new one.
  ///
  /// [bounds] is the shape's box and [reorders] whether the shape may be
  /// drawn out of order at all: it has nothing to keep off in its own batch
  /// and merges exactly. A shape that may not, or has no box, closes every
  /// open batch.
  Path? _changeColourBatch(
    Paint? fill,
    Paint? stroke,
    Rect? bounds,
    bool reorders,
    bool sharp,
  ) {
    if (_restingPaintChanges > 0) {
      _restingPaintChanges--;
      _flushShapes();
      return null;
    }
    if (!reorders || bounds == null || !_newestStaysOpen) {
      _flushShapes();
      return null;
    }

    // The newest batch's place among the open ones, once it joins them.
    final newest = _openBatches.length;
    _fileNewestShapeBoxes(newest);

    final pad = _shapePad;
    final left = math.min(bounds.left, bounds.right) - pad;
    final top = math.min(bounds.top, bounds.bottom) - pad;
    final right = math.max(bounds.left, bounds.right) + pad;
    final bottom = math.max(bounds.top, bounds.bottom) + pad;

    final older = _openBatchOfPaint[fill ?? stroke!];
    if (older != null) {
      final batch = _openBatches[older];
      if (identical(batch.fillPaint, fill) &&
          identical(batch.strokePaint, stroke) &&
          !_laterShapeBoxes.overlaps(
            left,
            top,
            right,
            bottom,
            laterThan: older,
          )) {
        if (older > 0) {
          _laterShapeBoxes.add(left, top, right, bottom, batch: older);
        }
        _fruitlessOpenings = 0;
        batch.hasSharpCorners |= sharp;
        return batch.path;
      }
    }

    if (++_fruitlessOpenings > _fruitlessOpeningsLimit) {
      _fruitlessOpenings = 0;
      _restingPaintChanges = _restingPaintChangeCount;
      _flushShapes();
      return null;
    }
    if (newest + 1 >= _mostOpenBatches) {
      _flushShapes();
      return null;
    }

    // Leave the newest batch open, behind the one about to be opened.
    _addCircleRunToPath();
    _addRectRunToPath();
    _openBatchOfPaint[_pendingShapeFill ?? _pendingShapeStroke!] = newest;
    _openBatches.add(
      PathRenderItem(
        _pendingShapePath!,
        _pendingShapeFill,
        _pendingShapeStroke,
        hasSharpCorners: _pendingHasSharpCorners,
      ),
    );
    _pendingShapePath = null;
    _pendingShapeFill = null;
    _pendingShapeStroke = null;
    _pendingShapeHasContent = false;
    return null;
  }

  /// Writes down the box of a shape just added to the newest batch, grown
  /// by [_shapePad].
  void _keepNewestShapeBox(double x1, double y1, double x2, double y2) {
    final offset = _newestShapeBoxCount * 4;
    if (offset == _newestShapeBoxes.length) {
      _newestShapeBoxes = Float64List(offset * 2)
        ..setRange(0, offset, _newestShapeBoxes);
    }
    final pad = _shapePad;
    final boxes = _newestShapeBoxes;
    boxes[offset] = math.min(x1, x2) - pad;
    boxes[offset + 1] = math.min(y1, y2) - pad;
    boxes[offset + 2] = math.max(x1, x2) + pad;
    boxes[offset + 3] = math.max(y1, y2) + pad;
    _newestShapeBoxCount++;
  }

  /// Files the boxes written down for the newest batch in
  /// [_laterShapeBoxes], under [batch] — its place among the open batches.
  void _fileNewestShapeBoxes(int batch) {
    final boxes = _newestShapeBoxes;
    for (int o = 0, end = _newestShapeBoxCount * 4; o < end; o += 4) {
      _laterShapeBoxes.add(
        boxes[o],
        boxes[o + 1],
        boxes[o + 2],
        boxes[o + 3],
        batch: batch,
      );
    }
    _newestShapeBoxCount = 0;
  }

  /// Queues every batch left open behind the newest, oldest first.
  void _closeOpenBatches() {
    _newestShapeBoxCount = 0;
    if (_openBatches.isEmpty) return;
    _items.addAll(_openBatches);
    _openBatches.clear();
    _openBatchOfPaint.clear();
    _laterShapeBoxes.clear();
  }

  void _flushPoints() {
    _flushMarks();
    _circlesAmongPoints = false;
    if (_openPointBatches.isNotEmpty) {
      for (final batch in _openPointBatches) {
        _items.add(
          _pointItem(batch.coords, batch.count, batch.paint!, batch.shadow),
        );
      }
      _releaseCoordBatches(_openPointBatches);
      _openPointBatchOfPaint.clear();
      _laterPointBoxes.clear();
    }
    _pointBoxFiledCount = 0;
    if (_pointCount == 0) return;
    _items.add(_takePoints());
  }

  /// Closes the open point run and returns it as an item. The run must hold
  /// at least one point.
  Flut5RenderItem _takePoints() {
    final item = _pointItem(
      _pointBuffer,
      _pointCount,
      _pendingPointPaint!,
      _pendingPointShadow,
    );
    _pointCount = 0;
    _pointBoxFiledCount = 0;
    _pendingPointPaint = null;
    _pendingPointShadow = null;
    return item;
  }

  void _flushLines() {
    _rectsAmongLines = false;
    if (_openLineBatches.isNotEmpty) {
      for (final batch in _openLineBatches) {
        _items.add(
          _lineItem(batch.coords, batch.count, batch.paint!, batch.shadow),
        );
      }
      _releaseCoordBatches(_openLineBatches);
      _openLineBatchOfPaint.clear();
      _laterLineBoxes.clear();
    }
    _lineBoxFiledCount = 0;
    if (_lineCount == 0) return;
    _items.add(
      _lineItem(
        _lineBuffer,
        _lineCount,
        _pendingLinePaint!,
        _pendingLineShadow,
      ),
    );
    _lineCount = 0;
    _pendingLinePaint = null;
    _pendingLineShadow = null;
    _pendingLineIsRects = false;
  }

  /// Queues the newest shape batch. [keepsPointsOpen] or [keepsLinesOpen]
  /// when the caller queues nothing itself, so circles that joined the point
  /// batches, or rects that joined the line batches, may wait there for more
  /// of their kind — see [_queueFillRun].
  void _flushShapes({
    bool keepsPointsOpen = false,
    bool keepsLinesOpen = false,
  }) {
    _textCrossedShapes = false;
    if (_pendingShapePath != null) _flushMarks();
    _closeOpenBatches();
    if (_chunkWidth > 0) _resetBatchExtent();
    if (_fillRunFill != null) {
      _queueFillRun(
        keepsPointsOpen: keepsPointsOpen,
        keepsLinesOpen: keepsLinesOpen,
      );
    }
    _pendingShapeBoxes.clear();
    _pathBox = null;
    _pendingShapeTracked = false;
    _newestStaysOpen = false;
    if (!_pendingShapeHasContent) {
      _circleRunOpen = false;
      _circleRunLength = 0;
      _rectRunOpen = false;
      _rectRunLength = 0;
      _pendingShapePath = null;
      _pendingShapeFill = null;
      _pendingShapeStroke = null;
      _pendingShapeShadow = null;
      return;
    }
    if (_circleRunOpen && _circleRunLength > 0) {
      _items.add(_takeCircleRun(_pendingShapeFill!));
    } else if (_rectRunOpen && _rectRunLength >= _minKeptRectRun * 4) {
      _items.add(_takeRectRun());
    } else {
      _addCircleRunToPath();
      _addRectRunToPath();
      _items.add(
        PathRenderItem(
          _pendingShapePath!,
          _pendingShapeFill,
          _pendingShapeStroke,
          shadow: _pendingShapeShadow,
          soft: _pendingShapeShadow == null ? null : _pendingSoft,
          hasSharpCorners: _pendingHasSharpCorners,
        ),
      );
    }
    _pendingShapePath = null;
    _pendingShapeFill = null;
    _pendingShapeStroke = null;
    _pendingShapeHasContent = false;
    _pendingShapeShadow = null;
  }

  void _ensurePointCapacity(int needed) {
    if (_pointBuffer.length >= needed) return;
    int newLen = _pointBuffer.isEmpty ? 64 : _pointBuffer.length * 2;
    while (newLen < needed) {
      newLen *= 2;
    }
    final grown = Float32List(newLen);
    grown.setRange(0, _pointCount, _pointBuffer);
    _pointBuffer = grown;
  }

  void _ensureLineCapacity(int needed) {
    if (_lineBuffer.length >= needed) return;
    int newLen = _lineBuffer.isEmpty ? 128 : _lineBuffer.length * 2;
    while (newLen < needed) {
      newLen *= 2;
    }
    final grown = Float32List(newLen);
    grown.setRange(0, _lineCount, _lineBuffer);
    _lineBuffer = grown;
  }
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

extension Flut5PaintCloner on Paint {
  /// Deep-copies the Paint object to safely queue State snapshots
  /// without being mutated by subsequent draw calls in the frame loop.
  Paint clone() {
    return Paint()
      ..color = color
      ..style = style
      ..strokeWidth = strokeWidth
      ..strokeCap = strokeCap
      ..strokeJoin = strokeJoin
      ..blendMode = blendMode
      ..shader = shader
      ..maskFilter = maskFilter
      ..colorFilter = colorFilter
      ..imageFilter = imageFilter
      ..isAntiAlias = isAntiAlias
      ..filterQuality = filterQuality;
  }
}

/// The transform a push() saved, for its pop().
final class _SavedFold() {
  double a = 1.0;
  double b = 0.0;
  double dx = 0.0;
  double dy = 0.0;
  double scale = 1.0;
  double ratio = 1.0;

  /// Whether the canvas itself was saved as well. How it stood then follows.
  bool isReal = false;
  bool wasLinear = false;
  bool wasStretched = false;
}

/// The stroke paints that draw plain shapes as points or lines with [_cap]
/// ends: round points for circles, lines with flat ends for rects. One per
/// fill and width, kept for as long as the fill is, so shapes of one colour
/// and size share a paint from frame to frame, and a batch with it.
///
/// Widths that differ by [sizeTolerance] or less share a paint.
class _FillStrokePaints(
  final StrokeCap _cap, {
  final double sizeTolerance = 0,
}) {
  /// Most widths kept per fill. A sketch whose sizes never repeat would
  /// otherwise fill the list for nothing; past this it starts over.
  static const int _mostWidthsPerFill = 32;

  final Expando<_FillStrokeWidths> _widthsOfFill = Expando();
  final Expando<Paint> _fillOfStroke = Expando();

  Paint? _lastFill;
  double _lastWidth = -1;
  Paint? _lastPaint;

  /// [fill] as a stroke [width] wide.
  Paint of(Paint fill, double width) {
    if (identical(fill, _lastFill) && width == _lastWidth) return _lastPaint!;
    final widths = _widthsOfFill[fill] ??= _FillStrokeWidths();
    var paint = widths.find(width, sizeTolerance);
    if (paint == null) {
      paint = Paint()
        ..color = fill.color
        ..blendMode = fill.blendMode
        ..isAntiAlias = fill.isAntiAlias
        ..invertColors = fill.invertColors
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = _cap;
      if (widths.count >= _mostWidthsPerFill) widths.clear();
      widths.add(width, paint);
      _fillOfStroke[paint] = fill;
    }
    _lastFill = fill;
    _lastWidth = width;
    return _lastPaint = paint;
  }

  /// The fill that [stroke] was made from by [of], or `null` for the paint
  /// of real points or lines.
  Paint? fillOf(Paint stroke) => _fillOfStroke[stroke];
}

/// The stroke paints of one fill, by width.
class _FillStrokeWidths() {
  final List<double> _widths = [];
  final List<Paint> _paints = [];

  int get count => _widths.length;

  /// The paint of a width no more than [tolerance] from [width].
  Paint? find(double width, double tolerance) {
    final widths = _widths;
    for (var i = 0; i < widths.length; i++) {
      final off = widths[i] - width;
      if (off <= tolerance && off >= -tolerance) return _paints[i];
    }
    return null;
  }

  void add(double width, Paint paint) {
    _widths.add(width);
    _paints.add(paint);
  }

  void clear() {
    _widths.clear();
    _paints.clear();
  }
}

/// Parked point or line batch kept open behind newer paint batches so
/// non-overlapping multi-colour points and lines coalesce into one draw call
/// per paint. Pooled across flushes so multi-colour point/line frames avoid
/// per-flush object and typed-array churn.
class _OpenCoordBatch() {
  Paint? paint;
  Flut5ShadowSpec? shadow;
  Float32List coords = Float32List(16);
  int count = 0;

  void reset(Paint paint, Flut5ShadowSpec? shadow) {
    this.paint = paint;
    this.shadow = shadow;
    count = 0;
  }

  void clearRefs() {
    paint = null;
    shadow = null;
    count = 0;
  }

  void _ensure(int needed) {
    if (coords.length >= needed) return;
    int len = coords.length * 2;
    while (len < needed) {
      len *= 2;
    }
    coords = Float32List(len)..setRange(0, count, coords);
  }

  void addSlice(Float32List src, int length) {
    _ensure(count + length);
    coords.setRange(count, count + length, src);
    count += length;
  }

  void addPoint(double x, double y) {
    _ensure(count + 2);
    coords[count++] = x;
    coords[count++] = y;
  }

  void addLine(double x1, double y1, double x2, double y2) {
    _ensure(count + 4);
    coords[count++] = x1;
    coords[count++] = y1;
    coords[count++] = x2;
    coords[count++] = y2;
  }
}

/// Parked image atlas batch kept open behind newer texture batches so
/// non-overlapping interleaved sprites of the same [ui.Image] coalesce.
/// Pooled across flushes; [clearRefs] drops image/fold/tint handles on return.
class _OpenImageBatch() {
  ui.Image? image;
  BlendMode blendMode = BlendMode.srcOver;
  FilterQuality filterQuality = FilterQuality.medium;
  Rect? firstSrc;
  Rect? firstDst;
  _FoldTransform? firstFold;
  Color? firstTint;
  double minX = 0.0;
  double minY = 0.0;
  double maxX = 0.0;
  double maxY = 0.0;
  bool hasRotation = false;
  Float32List transforms = Float32List(16);
  Float32List rects = Float32List(16);
  Int32List colors = Int32List(0);
  bool hasTint = false;
  int count = 0;

  Rect get boundsRect => Rect.fromLTRB(minX, minY, maxX, maxY);

  void reset({
    required ui.Image image,
    required BlendMode blendMode,
    required FilterQuality filterQuality,
    required Rect firstSrc,
    required Rect firstDst,
    required _FoldTransform? firstFold,
    required Color? firstTint,
    required double minX,
    required double minY,
    required double maxX,
    required double maxY,
    required bool hasRotation,
  }) {
    this.image = image;
    this.blendMode = blendMode;
    this.filterQuality = filterQuality;
    this.firstSrc = firstSrc;
    this.firstDst = firstDst;
    this.firstFold = firstFold;
    this.firstTint = firstTint;
    this.minX = minX;
    this.minY = minY;
    this.maxX = maxX;
    this.maxY = maxY;
    this.hasRotation = hasRotation;
    hasTint = false;
    count = 0;
  }

  void clearRefs() {
    image = null;
    firstSrc = null;
    firstDst = null;
    firstFold = null;
    firstTint = null;
    hasRotation = false;
    hasTint = false;
    count = 0;
  }

  void _ensure(int sprites) {
    final needed = sprites * 4;
    if (transforms.length >= needed) return;
    int len = transforms.length * 2;
    while (len < needed) {
      len *= 2;
    }
    final used = count * 4;
    transforms = Float32List(len)..setRange(0, used, transforms);
    rects = Float32List(len)..setRange(0, used, rects);
  }

  void _ensureColors(int sprites) {
    if (colors.length >= sprites) return;
    int len = colors.isEmpty ? 8 : colors.length * 2;
    while (len < sprites) {
      len *= 2;
    }
    final next = Int32List(len);
    if (hasTint && count > 0) {
      next.setRange(0, count, colors);
    }
    colors = next;
  }

  void addSlices(
    Float32List srcTransforms,
    Float32List srcRects,
    Int32List? srcColors,
    int sprites,
  ) {
    _ensure(count + sprites);
    final used = count * 4;
    final len = sprites * 4;
    transforms.setRange(used, used + len, srcTransforms);
    rects.setRange(used, used + len, srcRects);
    if (srcColors != null) {
      _ensureColors(count + sprites);
      if (!hasTint) {
        colors.fillRange(0, count, 0xFFFFFFFF);
        hasTint = true;
      }
      colors.setRange(count, count + sprites, srcColors);
    } else if (hasTint) {
      _ensureColors(count + sprites);
      colors.fillRange(count, count + sprites, 0xFFFFFFFF);
    }
    count += sprites;
  }

  void addSpriteCoords(
    double scos,
    double ssin,
    double tx,
    double ty,
    double srcL,
    double srcT,
    double srcR,
    double srcB,
    double pL,
    double pT,
    double pR,
    double pB,
    bool rotated,
    Color? tint,
  ) {
    _ensure(count + 1);
    final i = count * 4;
    transforms[i] = scos;
    transforms[i + 1] = ssin;
    transforms[i + 2] = tx;
    transforms[i + 3] = ty;
    rects[i] = srcL;
    rects[i + 1] = srcT;
    rects[i + 2] = srcR;
    rects[i + 3] = srcB;
    if (tint != null || hasTint) {
      _ensureColors(count + 1);
      if (!hasTint) {
        colors.fillRange(0, count, 0xFFFFFFFF);
        hasTint = true;
      }
      colors[count] = tint?.toARGB32() ?? 0xFFFFFFFF;
    }
    if (rotated) hasRotation = true;
    if (pL < minX) minX = pL;
    if (pT < minY) minY = pT;
    if (pR > maxX) maxX = pR;
    if (pB > maxY) maxY = pB;
    count++;
  }
}

/// An invertible 2D similarity: `[a -b dx; b a dy; 0 0 1]`.
/// The scale magnitude is tracked separately so rotation rounding cannot
/// create slightly different stroke widths and accidentally split a batch.
class const _FoldTransform({
  final double a = 1,
  final double b = 0,
  final double dx = 0,
  final double dy = 0,
  final double scale = 1,
}) {
  bool get hasLinear => a != 1 || b != 0;
  bool get isIdentity => !hasLinear && dx == 0 && dy == 0;

  double x(double x, double y) => a * x - b * y + dx;
  double y(double x, double y) => b * x + a * y + dy;

  Rect bounds(Rect rect) {
    final x0 = x(rect.left, rect.top), y0 = y(rect.left, rect.top);
    final x1 = x(rect.right, rect.top), y1 = y(rect.right, rect.top);
    final x2 = x(rect.right, rect.bottom), y2 = y(rect.right, rect.bottom);
    final x3 = x(rect.left, rect.bottom), y3 = y(rect.left, rect.bottom);
    return Rect.fromLTRB(
      math.min(math.min(x0, x1), math.min(x2, x3)),
      math.min(math.min(y0, y1), math.min(y2, y3)),
      math.max(math.max(x0, x1), math.max(x2, x3)),
      math.max(math.max(y0, y1), math.max(y2, y3)),
    );
  }

  _FoldTransform translated(double x, double y) => _FoldTransform(
    a: a,
    b: b,
    dx: this.x(x, y),
    dy: this.y(x, y),
    scale: scale,
  );

  _FoldTransform rotated(double angle) {
    final c = math.cos(angle), s = math.sin(angle);
    return _FoldTransform(
      a: a * c - b * s,
      b: b * c + a * s,
      dx: dx,
      dy: dy,
      scale: scale,
    );
  }

  _FoldTransform scaled(double factor) => _FoldTransform(
    a: a * factor,
    b: b * factor,
    dx: dx,
    dy: dy,
    scale: scale * factor.abs(),
  );

  _FoldTransform relativeTo(_FoldTransform previous) {
    if (identical(this, previous)) return const _FoldTransform();
    final d = previous.a * previous.a + previous.b * previous.b;
    final tx = dx - previous.dx, ty = dy - previous.dy;
    return _FoldTransform(
      a: (previous.a * a + previous.b * b) / d,
      b: (previous.a * b - previous.b * a) / d,
      dx: (previous.a * tx + previous.b * ty) / d,
      dy: (previous.a * ty - previous.b * tx) / d,
      scale: scale / previous.scale,
    );
  }

  void writeMatrix(Float64List storage) {
    storage[0] = a;
    storage[1] = b;
    storage[4] = -b;
    storage[5] = a;
    storage[12] = dx;
    storage[13] = dy;
  }

  Float64List get matrix =>
      Float64List.fromList([a, b, 0, 0, -b, a, 0, 0, 0, 0, 1, 0, dx, dy, 0, 1]);
}

/// Owns a lone blit's folded transform without changing the surrounding canvas
/// state. Multi-sprite runs instead carry these transforms in their atlas data.
class _TransformedImageRenderItem(
  final ImageRenderItem item,
  final _FoldTransform fold,
) extends Flut5RenderItem {
  @override
  late final Rect? bounds = fold.bounds(item.dst);

  @override
  Rect? get inkBounds => bounds;

  @override
  bool get keepsCanvasTransform => true;

  late final Float64List _matrix = fold.matrix;

  @override
  void execute(Canvas canvas) {
    canvas.save();
    canvas.transform(_matrix);
    item.execute(canvas);
    canvas.restore();
  }

  @override
  int addToMesh(Flut5ShapeMesh mesh) {
    mesh.enter(fold.a, fold.b, fold.dx, fold.dy);
    final saves = item.addToMesh(mesh);
    mesh.leave();
    return saves == 0 ? 0 : saves + 1;
  }
}

/// The kinds of scopes, by what comes after `begin` and `end` in their names.
enum _ScopeKind(final String title) {
  pixelate('Pixelate'),
  dithering('Dithering'),
  blur('Blur'),
  neon('Neon');

  /// Whether the pixels in it are larger.
  bool get hasBlocks => this == pixelate || this == dithering;
}
