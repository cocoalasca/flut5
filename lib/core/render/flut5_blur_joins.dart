import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'flut5_coarse_blur_pass.dart';
import 'flut5_paint_bounds.dart';
import 'flut5_placement.dart';
import 'flut5_render_item.dart';
import 'items/flut5_background_render_item.dart';
import 'items/flut5_blur_render_item.dart';
import 'items/flut5_clip_render_item.dart';
import 'items/flut5_marks_render_item.dart';
import 'items/flut5_scope_marker_render_item.dart';
import 'items/flut5_transform_render_item.dart';

/// Puts `beginBlur()` scopes that lie side by side into one, before the items of
/// a frame are drawn.
///
/// Each scope is a layer that a browser has to set up, blur and draw back, which
/// takes as long as a hundred shapes, even around a single one. Ten small glows
/// in ten places can just as well be blurred together.
///
/// The picture stays the same because a scope only joins an earlier one if
/// neither its shapes nor their halos meet those of the other, nor anything that
/// is drawn between the two and would now come after it.
class Flut5BlurJoins._(
  final List<Flut5RenderItem> _items,
  final double _pixelRatio,
) {
  /// Joins the scopes in [items] that can be. It takes those out and puts what
  /// they hold into the scopes they join. There are [pixelRatio] pixels in a
  /// unit of the canvas.
  static void join(List<Flut5RenderItem> items, {required double pixelRatio}) {
    if (!debugIsUsed) return;
    Flut5BlurJoins._(items, pixelRatio)
      .._findAll()
      .._moveAll();
  }

  /// Off, each scope stays by itself, for tests to compare with.
  @visibleForTesting
  static bool debugIsUsed = true;

  /// How far a scope's halo reaches, in blur radii: three, and what the larger
  /// pixels of a coarse layer spill.
  static const double _reach = 4;

  /// How many pixels between the scopes a joined layer may hold for each layer
  /// it saves. To clear and blur more takes a slow GPU as long as a layer.
  static const double _mostWaste = 128 * 1024;

  /// More items than this between two scopes, or marks in one of them, take
  /// longer to look at than a layer.
  static const int _mostBetween = 48;
  static const int _mostMarks = 256;

  /// The scopes that others joined, in order.
  final List<_JoinedScope> _joined = [];

  /// The scope that the next ones may join.
  _JoinedScope? _open;

  /// What was drawn since then outside of the scopes that joined, each in the
  /// coordinates of the canvas.
  final List<Rect> _between = [];

  Flut5Placement _now = Flut5Placement.none;
  final List<Flut5Placement> _saved = [];

  /// How many placements were saved when the canvas was clipped.
  final List<int> _clipDepths = [];

  void _findAll() {
    for (var at = 0; at < _items.length; at++) {
      final item = _items[at];
      if (item is TransformRenderItem) {
        _follow(item);
      } else if (item is BlurBeginRenderItem) {
        at = _passScope(item, at);
      } else if (item is ClipRenderItem) {
        _open = null;
        _clipDepths.add(_saved.length);
      } else if (item is ScopeMarkerRenderItem) {
        _open = null;
        at = _endOf(at);
      } else if (_open != null) {
        _passItem(item);
      }
    }
  }

  void _follow(TransformRenderItem item) {
    _now = _now.changedBy(item, _saved);
    // What is clipped no longer may not join what was, nor the other way round.
    while (_clipDepths.isNotEmpty && _saved.length < _clipDepths.last) {
      _clipDepths.removeLast();
      _open = null;
    }
  }

  void _passItem(Flut5RenderItem item) {
    final isLong = item is MarksRenderItem && item.count > _mostMarks;
    final box = isLong || item is BackgroundRenderItem
        ? null
        : flut5PaintBounds(item, 1);
    if (box == null || _between.length == _mostBetween) {
      _open = null;
    } else {
      _between.add(_now.boxOf(box));
    }
  }

  /// Joins the scope of [marker] at [begin] or has the next ones join it.
  /// Returns where it ends.
  int _passScope(BlurBeginRenderItem marker, int begin) {
    final end = _endOf(begin), content = marker.contentBounds;
    if (marker.emptyScope) return end;
    final halo = content == null
        ? Rect.largest
        : _now.boxOf(content.inflate(_reach * marker.sigma));
    if (!halo.isFinite || content == null || _holdsScope(begin, end)) {
      _open = null;
      return end;
    }
    final scope = _Scope(
      begin,
      end,
      marker,
      _now,
      halo,
      _pixelsIn(halo, marker.sigma),
    );
    if (_open case final open? when open.takes(scope) && _isClear(halo)) {
      if (open.others.isEmpty) _joined.add(open);
      open.add(scope);
    } else {
      _open = _JoinedScope(scope);
      _between.clear();
    }
    return end;
  }

  /// How many pixels a layer has for [box] that is blurred by [sigma], if
  /// something in it can't be drawn any smaller.
  double _pixelsIn(Rect box, double sigma) {
    final area = (_now.xx * _now.yy - _now.xy * _now.yx).abs();
    final coarseness = Flut5CoarseBlurPass.coarsenessOf(
      sigma * math.sqrt(area) * _pixelRatio,
      most: Flut5CoarseBlurPass.mostIfRough,
    );
    final perUnit = _pixelRatio / coarseness;
    return box.width * box.height * perUnit * perUnit;
  }

  bool _isClear(Rect halo) {
    for (final box in _between) {
      if (box.overlaps(halo)) return false;
    }
    return true;
  }

  /// The index of the marker that ends the scope which begins at [begin].
  int _endOf(int begin) {
    var depth = 0;
    for (var at = begin; at < _items.length; at++) {
      final item = _items[at];
      if (item is! ScopeMarkerRenderItem) continue;
      depth += item.begins ? 1 : -1;
      if (depth == 0) return at;
    }
    return _items.length - 1;
  }

  bool _holdsScope(int begin, int end) {
    for (var at = begin + 1; at < end; at++) {
      if (_items[at] is ScopeMarkerRenderItem) return true;
    }
    return false;
  }

  void _moveAll() {
    if (_joined.isEmpty) return;
    final before = List.of(_items);
    final moved = {
      for (final joined in _joined)
        for (final scope in joined.others) scope.begin: scope,
    };
    final byBegin = {for (final joined in _joined) joined.first.begin: joined};
    _items.clear();
    for (var at = 0; at < before.length; at++) {
      if (moved[at] case final scope?) {
        at = scope.end;
      } else if (byBegin[at] case final joined?) {
        final first = joined.first;
        _items.add(before[at]);
        _addContent(before, first, first);
        for (final scope in joined.others) {
          _addContent(before, scope, first);
        }
        _items.add(before[first.end]);
        joined.widen();
        at = first.end;
      } else {
        _items.add(before[at]);
      }
    }
  }

  /// Adds what [scope] holds, placed as it was, to a scope that begins where
  /// [first] does.
  void _addContent(List<Flut5RenderItem> items, _Scope scope, _Scope first) {
    final offset = scope.offsetFrom(first);
    var isSaved = offset != Offset.zero;
    for (var at = scope.begin + 1; at < scope.end && !isSaved; at++) {
      isSaved = items[at] is TransformRenderItem || items[at] is ClipRenderItem;
    }
    if (isSaved) _items.add(TransformRenderItem.push());
    if (offset != Offset.zero) {
      _items.add(TransformRenderItem.translate(offset.dx, offset.dy));
    }
    _items.addAll(items.getRange(scope.begin + 1, scope.end));
    if (isSaved) _items.add(TransformRenderItem.pop());
  }
}

/// A blur scope among the items of a frame.
class _Scope(
  final int begin,
  final int end,
  final BlurBeginRenderItem marker,

  /// Where it lies.
  final Flut5Placement placement,

  /// All it may draw on, in the coordinates of the canvas.
  final Rect halo,

  /// How many pixels a layer has for that.
  final double pixels,
) {
  /// How far it lies from [other], in the coordinates of both. Only of use if
  /// neither is turned or scaled against the other.
  Offset offsetFrom(_Scope other) {
    final way = placement.after(other.placement.inverse!);
    return Offset(way.dx, way.dy);
  }

  bool isMovedOnlyFrom(_Scope other) =>
      placement.xx == other.placement.xx &&
      placement.yx == other.placement.yx &&
      placement.xy == other.placement.xy &&
      placement.yy == other.placement.yy &&
      other.placement.inverse != null;
}

/// A scope and those that join it.
class _JoinedScope(final _Scope first) {
  final List<_Scope> others = [];
  late Rect _around = first.halo;
  late double _pixels = first.pixels;

  static double _areaOf(Rect box) => box.width * box.height;

  bool takes(_Scope scope) {
    final marker = scope.marker, own = first.marker;
    if (marker.sigma != own.sigma ||
        marker.layerPaint.blendMode != BlendMode.srcOver ||
        own.layerPaint.blendMode != BlendMode.srcOver ||
        !scope.isMovedOnlyFrom(first) ||
        scope.halo.overlaps(first.halo)) {
      return false;
    }
    for (final other in others) {
      if (scope.halo.overlaps(other.halo)) return false;
    }
    final around = _areaOf(_around.expandToInclude(scope.halo));
    final perArea = scope.pixels / _areaOf(scope.halo);
    final waste = around * perArea - _pixels - scope.pixels;
    return waste <= Flut5BlurJoins._mostWaste * (others.length + 1);
  }

  void add(_Scope scope) {
    others.add(scope);
    _around = _around.expandToInclude(scope.halo);
    _pixels += scope.pixels;
  }

  /// Has the marker of the first stand for them all.
  void widen() {
    for (final scope in others) {
      first.marker.takeIn(scope.marker, scope.offsetFrom(first));
    }
  }
}
