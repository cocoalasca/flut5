import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'flut5_blend_modes.dart';
import 'flut5_coarse_blur_pass.dart';
import 'flut5_neon_ink.dart';
import 'flut5_neon_look.dart';
import 'flut5_neon_passes.dart';
import 'flut5_placement.dart';
import 'flut5_render_item.dart';
import 'flut5_scope_pass.dart';
import 'items/flut5_blur_render_item.dart';
import 'items/flut5_clip_render_item.dart';
import 'items/flut5_neon_render_item.dart';
import 'items/flut5_pixelate_render_item.dart';
import 'items/flut5_scope_marker_render_item.dart';
import 'items/flut5_transform_render_item.dart';

/// Ends the blur scope that begins at [beginIndex] of [items] and holds
/// everything after that. It lies in no other scope if it [isOutermost]. [scale]
/// is how much larger what comes before it makes everything in it, `null` if that
/// isn't the same in every direction.
typedef Flut5BlurCloser = void Function(
  List<Flut5RenderItem> items,
  int beginIndex, {
  required bool isOutermost,
  required double? scale,
});

/// Draws `beginNeon()` groups with what there is already: puts plain items and
/// `beginBlur()` scopes in place of them, before the items of a frame are drawn.
///
/// A group becomes its fills, the light of all strokes as one or two blurred
/// scopes, and all tubes on top. So however many shapes it holds, it costs two
/// layers at most, and whatever makes blurred scopes faster does so here: few
/// plain shapes need no layer, wide blurs are drawn small, and groups side by
/// side share layers. The shapes themselves are not worked out anew, only drawn
/// again with other paints. Batches stay batches.
class Flut5NeonGroups._(
  final Flut5NeonInks _inks,
  final Flut5BlurCloser _closeBlur,
) {
  /// Replaces the groups in [items].
  static void replaceAll(
    List<Flut5RenderItem> items, {
    required Flut5NeonInks inks,
    required Flut5BlurCloser closeBlur,
  }) {
    final drawn = Flut5NeonGroups._(inks, closeBlur)._drawnWithout(items);
    items
      ..clear()
      ..addAll(drawn);
  }

  List<Flut5RenderItem> _drawnWithout(List<Flut5RenderItem> items) {
    final drawn = <Flut5RenderItem>[];
    final walk = _Walk(1);
    for (var at = 0; at < items.length; at++) {
      final item = items[at];
      if (item is NeonBeginRenderItem) {
        final end = _endOf(items, at);
        final content = _contentOf(
          items,
          at + 1,
          end,
          walk.scale,
          evenScale: walk.isOutermost ? walk.now.evenScale : null,
        );
        _addGroup(
          drawn,
          content,
          item,
          scale: walk.scale,
          evenScale: walk.now.evenScale,
          isOutermost: walk.isOutermost,
        );
        at = end;
      } else {
        walk.follow(item);
        drawn.add(item);
      }
    }
    return drawn;
  }

  /// The index of the marker that ends the group which begins at [begin].
  static int _endOf(List<Flut5RenderItem> items, int begin) {
    var depth = 0;
    for (var at = begin; at < items.length; at++) {
      final item = items[at];
      if (item is! ScopeMarkerRenderItem) continue;
      depth += item.begins ? 1 : -1;
      if (depth == 0) return at;
    }
    return items.length;
  }

  /// What a group holds from [begin] to [end], with the groups inside of it
  /// drawn already: they go by settings of their own. What comes before makes
  /// everything [scale] times as large.
  List<Flut5RenderItem> _contentOf(
    List<Flut5RenderItem> items,
    int begin,
    int end,
    double scale, {
    required double? evenScale,
  }) {
    final content = <Flut5RenderItem>[];
    final walk = _Walk(scale);
    for (var at = begin; at < end; at++) {
      final item = items[at];
      if (item is NeonBeginRenderItem) {
        final innerEnd = _endOf(items, at);
        final inner = <Flut5RenderItem>[];
        // The group itself is no layer, so one in it can do without as well.
        final own = walk.now.evenScale;
        final innerScale = walk.isOutermost && evenScale != null && own != null
            ? evenScale * own
            : null;
        final innerContent = _contentOf(
          items,
          at + 1,
          innerEnd,
          walk.scale,
          evenScale: innerScale,
        );
        _addGroup(
          inner,
          innerContent,
          item,
          scale: walk.scale,
          evenScale: innerScale,
          isOutermost: innerScale != null,
        );
        content.add(_DrawnGroup(inner));
        at = innerEnd;
      } else {
        walk.follow(item);
        content.add(item);
      }
    }
    return content;
  }

  void _addGroup(
    List<Flut5RenderItem> drawn,
    List<Flut5RenderItem> content,
    NeonBeginRenderItem marker, {
    required double scale,
    required double? evenScale,
    required bool isOutermost,
  }) {
    final look = marker.look, pixels = marker.pixelRatio * scale;
    final strokes = Flut5NeonStrokes(look, _inks, pixelRatio: pixels);
    final survey = _survey(content, strokes);

    _addPass(drawn, content, (item, _, out) {
      if (item is _DrawnGroup) return;
      final fills = strokes.fillsOf(item);
      if (fills != null) out.add(fills);
    });
    if (survey.widest >= 0) {
      void addGlow(double blur, double strong) {
        if (strong <= 0) return;
        final coarseness = Flut5CoarseBlurPass.coarsenessOf(
          blur * pixels,
          most: Flut5CoarseBlurPass.mostIfFull,
        );
        final begin = drawn.length;
        if (blur > 0) {
          drawn.add(
            BlurBeginRenderItem(
              _layerPaint(blur, survey.mode, strong),
              sigma: blur,
            )..holdsPixelate = survey.holdsPixelate,
          );
        }
        _addPass(drawn, content, (item, scale, out) {
          strokes.addGlowTo(
            out,
            item,
            scale,
            leastPixels: pixels / coarseness,
            blur: blur,
          );
        });
        if (blur > 0) {
          _closeBlur(drawn, begin, isOutermost: isOutermost, scale: evenScale);
        }
      }

      if (look.glows) addGlow(look.blur, 1);
      if (look.blur > 0) addGlow(look.closeBlur, look.closeStrength(pixels));
      final rounds = look.brightness == 0
          ? 1
          : Flut5NeonSteps.of(survey.widest * pixels).count;
      _addTubes(drawn, content, strokes, rounds, 1);
    }
    if (survey.holdsGroups) {
      _addPass(drawn, content, (item, _, out) {
        if (item is _DrawnGroup) out.addAll(item.items);
      });
    }
  }

  /// How wide the widest stroke is as the group shows it, or -1 if there is
  /// none, and what the light blends with: the mode of the strokes if they all
  /// have the same.
  ({
    double widest,
    BlendMode mode,
    bool holdsGroups,
    bool holdsPixelate,
  })
  _survey(List<Flut5RenderItem> content, Flut5NeonStrokes strokes) {
    var widest = -1.0, holdsGroups = false, holdsPixelate = false;
    BlendMode? mode;
    final walk = _Walk(1);
    for (final item in content) {
      holdsPixelate |= item is PixelateBeginRenderItem;
      if (item is _DrawnGroup) {
        holdsGroups = true;
        continue;
      }
      if (walk.follow(item)) continue;
      final width = strokes.widestIn(item);
      if (width < 0) continue;
      widest = math.max(widest, width * walk.scale);
      final own = strokes.modeOf(item)!;
      mode = mode == null || mode == own ? own : BlendMode.srcOver;
    }
    // A mode in which what is transparent changes the canvas as well would empty
    // the whole layer.
    final isBoundless =
        mode != null &&
        Flut5BlendModes.boundless & Flut5BlendModes.bitOf(mode) != 0;
    return (
      widest: widest,
      mode: mode == null || isBoundless ? BlendMode.srcOver : mode,
      holdsGroups: holdsGroups,
      holdsPixelate: holdsPixelate,
    );
  }

  /// The layer fades the light to as [strong] as it is to be. See-through
  /// outlines take a browser far longer to draw than opaque ones, and would show
  /// where they lie over each other.
  static Paint _layerPaint(double blur, BlendMode mode, double strong) =>
      Paint()
        ..color = Color.from(alpha: strong, red: 0, green: 0, blue: 0)
        ..blendMode = mode
        ..imageFilter = Flut5ScopePass.filterFor(
          ('neon', blur),
          // As for `beginBlur()`.
          () => ui.ImageFilter.blur(
            sigmaX: blur,
            sigmaY: blur,
            tileMode: TileMode.decal,
          ),
        );

  /// Adds the tubes of all strokes in [content], which the group shows [scale]
  /// times as large, step by step in as many [rounds].
  ///
  /// A scope inside of the group takes all its steps at once. It would have to
  /// be drawn once for each of them otherwise.
  void _addTubes(
    List<Flut5RenderItem> drawn,
    List<Flut5RenderItem> content,
    Flut5NeonStrokes strokes,
    int rounds,
    double scale,
  ) {
    for (var round = 0; round < rounds; round++) {
      _addPass(
        drawn,
        content,
        (item, scale, out) =>
            strokes.addTubesTo(out, item, scale, round, rounds),
        scale: scale,
        drawScope: (inner, scale, out) {
          if (round == 0) _addTubes(out, inner, strokes, rounds, scale);
        },
      );
    }
  }

  /// Adds what [draw] makes of each thing in [content] to [drawn], where it lies
  /// in the group, which shows it [scale] times as large. Nothing is added if
  /// that is nothing at all, and nothing that only moves or clips what isn't
  /// there. Returns whether anything was added.
  ///
  /// What is in a scope is drawn by [drawScope], or like the rest without it.
  bool _addPass(
    List<Flut5RenderItem> drawn,
    List<Flut5RenderItem> content,
    _Draw<Flut5RenderItem> draw, {
    double scale = 1,
    _Draw<List<Flut5RenderItem>>? drawScope,
  }) {
    drawScope ??= (inner, scale, out) =>
        _addPass(out, inner, draw, scale: scale);
    final start = drawn.length;
    final isMoved = content.any(
      (item) => item is TransformRenderItem || item is ClipRenderItem,
    );
    if (isMoved) drawn.add(TransformRenderItem.push());
    final walk = _Walk(scale);
    // Where each push() that is open starts, and how much was drawn before.
    final pushes = <(int, int)>[];
    var drawnCount = 0;
    for (var at = 0; at < content.length; at++) {
      final item = content[at];
      if (item is TransformRenderItem) {
        walk.follow(item);
        if (item.type == TransformType.push) {
          pushes.add((drawn.length, drawnCount));
        } else if (item.type == TransformType.pop) {
          // Without its push() it would end what is around the group.
          if (pushes.isEmpty) continue;
          final (pushedAt, countBefore) = pushes.removeLast();
          if (drawnCount == countBefore) {
            drawn.length = pushedAt;
            continue;
          }
        }
        drawn.add(item);
      } else if (item is ClipRenderItem) {
        drawn.add(item);
      } else if (item is ScopeMarkerRenderItem) {
        final end = _endOf(content, at), begin = drawn.length;
        drawn.add(item is BlurBeginRenderItem ? _anew(item) : item);
        drawScope(content.sublist(at + 1, end), walk.scale, drawn);
        if (drawn.length == begin + 1) {
          drawn.length = begin;
        } else {
          drawnCount++;
          item is BlurBeginRenderItem
              ? _closeBlur(drawn, begin, isOutermost: false, scale: null)
              : drawn.add(content[end]);
        }
        at = end;
      } else {
        final before = drawn.length;
        draw(item, walk.scale, drawn);
        drawnCount += drawn.length - before;
      }
    }
    if (drawnCount == 0) {
      drawn.length = start;
      return false;
    }
    if (isMoved) {
      for (var open = pushes.length; open >= 0; open--) {
        drawn.add(TransformRenderItem.pop());
      }
    }
    return true;
  }

  /// A blur scope like [scope], for something else than that holds.
  static BlurBeginRenderItem _anew(BlurBeginRenderItem scope) =>
      BlurBeginRenderItem(scope.layerPaint, sigma: scope.sigma)
        ..holdsPixelate = scope.holdsPixelate;
}

/// Adds what [thing] looks like to [out], where it is shown [scale] times as
/// large.
typedef _Draw<T> = void Function(
  T thing,
  double scale,
  List<Flut5RenderItem> out,
);

/// Keeps track of where items go while one goes through them.
class _Walk(
  /// How much larger things are at the start.
  final double _scale,
) {
  Flut5Placement now = Flut5Placement.none;
  final List<Flut5Placement> _saved = [];

  /// For each open scope, what was there before it.
  final List<(Flut5Placement, int)> _scopes = [];

  bool get isOutermost => _scopes.isEmpty;

  /// How much larger things are, on average if they are stretched.
  double get scale {
    if (identical(now, Flut5Placement.none)) return _scale;
    final area = (now.xx * now.yy - now.xy * now.yx).abs();
    return area > 0 && area.isFinite ? _scale * math.sqrt(area) : _scale;
  }

  /// Follows [item] if it changes where the next ones go. Returns whether it is
  /// one that only does that.
  bool follow(Flut5RenderItem item) {
    if (item is TransformRenderItem) {
      now = now.changedBy(item, _saved);
      return true;
    }
    if (item is! ScopeMarkerRenderItem) return false;
    if (item.begins) {
      _scopes.add((now, _saved.length));
    } else if (_scopes.isNotEmpty) {
      final (before, depth) = _scopes.removeLast();
      now = before;
      if (_saved.length > depth) _saved.length = depth;
    }
    return true;
  }
}

/// A group inside another, as what it is drawn with.
class _DrawnGroup(final List<Flut5RenderItem> items) extends Flut5RenderItem {
  @override
  void execute(Canvas canvas) {}
}
