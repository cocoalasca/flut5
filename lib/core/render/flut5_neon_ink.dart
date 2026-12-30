import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/painting.dart';

import 'flut5_light.dart';
import 'flut5_neon_look.dart';

/// What becomes of one stroke paint in a `beginNeon()` group: the paints for its
/// light and for its tube.
class Flut5NeonInk._(
  final Paint _source,
  final Flut5NeonLook _look,

  /// How much larger the group shows what is drawn with it.
  final double _scale,

  /// How many pixels there are in a unit of what is drawn with it.
  final double _pixels,

  /// The one for the same stroke that was used before, at another scale.
  var Flut5NeonInk? _older,
) {
  bool _isFor(Flut5NeonLook look, double scale, double pixels) =>
      _look == look && _scale == scale && _pixels == pixels;

  /// The canvas draws a line of no width a pixel wide.
  late final double _width = math.max(_source.strokeWidth, 1 / _pixels);

  late final Flut5NeonBlend _blend = Flut5NeonBlend.of(
    _source.blendMode,
    _source.color.a == 1 && _source.shader == null,
  );

  late final Flut5NeonSteps _steps =
      _look.brightness == 0 || _blend == Flut5NeonBlend.none
      ? Flut5NeonSteps.of(0)
      : Flut5NeonSteps.of(_source.strokeWidth * _pixels);

  // ── Light ─────────────────────────────────────────────────────────────

  final Map<bool, Paint> _glows = {};

  /// The light before it is blurred. Its corners are round, as far from the
  /// stroke as its sides are: a sharp one would reach four times as far. Those of
  /// a rect don't, so all are as they were if it [keepsCorners].
  Paint glow({required bool keepsCorners}) =>
      _glows[keepsCorners] ??= _newGlow(keepsCorners);

  Paint _newGlow(bool keepsCorners) {
    final paint = Paint.from(_source)
      ..blendMode = BlendMode.srcOver
      ..strokeWidth = _look.glowWidth(_width, _scale);
    if (!keepsCorners) paint.strokeJoin = StrokeJoin.round;
    return paint;
  }

  /// [glow] for letters with outlines that are kept in this [width].
  Paint letterGlow(double width) => _letterGlow ??=
      Paint.from(glow(keepsCorners: false))..strokeWidth = width;
  Paint? _letterGlow;

  // ── Tube ──────────────────────────────────────────────────────────────

  final Map<int, Paint> _tubes = {};

  double _whiteOf(int step) => _look.brightness * _steps.whites[step];

  /// Calls [draw] with what to draw the stroke with in [round] of [rounds].
  void drawTubes(int round, int rounds, void Function(Paint paint) draw) {
    if (_blend.addsLight) {
      if (round == 0) draw(_tubeOf(0));
      if (round < rounds - 1) return;
      for (var step = 1; step < _steps.count; step++) {
        draw(_tubeOf(step));
      }
      return;
    }
    final step = _steps.stepIn(round, rounds);
    if (step >= 0) draw(_tubeOf(step));
  }

  Paint _tubeOf(int step) => _tubes[step] ??= _newTube(step);

  Paint _newTube(int step) {
    final source = _source, color = source.color;
    if (_look.brightness == 0 || _blend == Flut5NeonBlend.none) return source;
    final white = _whiteOf(step);
    if (step == 0 || _blend == Flut5NeonBlend.cover) {
      return _narrowed(step)..color = _whitened(color, white);
    }
    final before = _whiteOf(step - 1);
    if (_blend == Flut5NeonBlend.screen) {
      return _narrowed(step)
        ..color = Color.from(
          alpha: color.a * Flut5NeonSteps.shareToAdd(white, before),
          red: 1,
          green: 1,
          blue: 1,
        );
    }
    return _shining(step, before, white);
  }

  /// A step that adds what the stroke is missing on its way from [before] to
  /// [white]. Covering a see-through stroke would make it less so.
  Paint _shining(int step, double before, double white) {
    final color = _source.color, more = white - before;
    final paint = _narrowed(step);
    if (Flut5Light.canDraw) {
      final share = color.a * more;
      Flut5Light.shine(
        paint,
        (1 - color.r) * share,
        (1 - color.g) * share,
        (1 - color.b) * share,
        argb: Flut5Light.missing(color.toARGB32(), before, white),
      );
      return paint;
    }
    return paint
      ..blendMode = BlendMode.plus
      ..color = color.withValues(
        red: (1 - color.r) * more,
        green: (1 - color.g) * more,
        blue: (1 - color.b) * more,
      );
  }

  Paint _narrowed(int step) =>
      Paint.from(_source)
        ..strokeWidth = _source.strokeWidth * _steps.widths[step];

  static Color _whitened(Color color, double white) => color.withValues(
    red: color.r + (1 - color.r) * white,
    green: color.g + (1 - color.g) * white,
    blue: color.b + (1 - color.b) * white,
  );

  // ── Tubes with a gradient ─────────────────────────────────────────────

  /// White to lay over the stroke in [round] of [rounds] if it has a gradient,
  /// whose colours aren't known here. `null` if there is none.
  Paint? veilIn(int round, int rounds) {
    if (_look.brightness == 0 || _blend == Flut5NeonBlend.none) return null;
    final step = _steps.stepIn(round, rounds);
    return step < 0 ? null : _veils[step] ??= _newVeil(step);
  }

  final Map<int, Paint> _veils = {};

  Paint _newVeil(int step) {
    final before = step == 0 ? 0.0 : _whiteOf(step - 1);
    final share = Flut5NeonSteps.shareToAdd(_whiteOf(step), before);
    return _narrowed(step)
      ..blendMode = BlendMode.srcOver
      ..colorFilter = _whiteWith(share);
  }

  /// White that is as see-through as what it is used on, times [share].
  static ColorFilter _whiteWith(double share) => ColorFilter.matrix(<double>[
    ...const [0, 0, 0, 0, 255],
    ...const [0, 0, 0, 0, 255],
    ...const [0, 0, 0, 0, 255],
    ...[0, 0, 0, share, 0],
  ]);

  // ── Letters ───────────────────────────────────────────────────────────

  /// White for the middle of the outlines of letters, which are kept as images:
  /// one of all steps takes less room than one for each. `null` if there is
  /// none.
  late final Paint? core =
      _look.brightness == 0 || _blend == Flut5NeonBlend.none
      ? null
      : (Paint.from(_source)
          ..color = Color.from(
            alpha: _source.color.a * _look.brightness,
            red: 1,
            green: 1,
            blue: 1,
          )
          ..blendMode = _blend == Flut5NeonBlend.screen
              ? BlendMode.screen
              : BlendMode.srcOver);

  /// [core] for an outline with a gradient.
  late final Paint? gradientCore = core == null
      ? null
      : (Paint.from(_source)
          ..blendMode = BlendMode.srcOver
          ..colorFilter = _whiteWith(_look.brightness));
}

/// The inks of a sketch's strokes. They are kept from frame to frame, as the
/// paints of strokes are.
class Flut5NeonInks() {
  static const int _most = 2048;

  /// How many scales one stroke can be drawn at in every frame before its inks
  /// are made anew.
  static const int _mostPerStroke = 4;

  final Map<Paint, Flut5NeonInk> _inks = HashMap.identity();
  bool _isUsed = false;

  /// The ink for [stroke], which must not change any more, where there are
  /// [pixels] in a unit of what is drawn with it and the group shows that
  /// [scale] times as large.
  Flut5NeonInk of(
    Paint stroke,
    Flut5NeonLook look,
    double scale,
    double pixels,
  ) {
    _isUsed = true;
    final newest = _inks[stroke];
    var count = 0;
    Flut5NeonInk? last;
    for (var ink = newest; ink != null; ink = ink._older) {
      if (ink._isFor(look, scale, pixels)) return ink;
      if (++count == _mostPerStroke - 1) last = ink;
    }
    last?._older = null;
    if (newest == null && _inks.length >= _most) _inks.clear();
    return _inks[stroke] = Flut5NeonInk._(stroke, look, scale, pixels, newest);
  }

  /// Forgets them all if the last frame needed none.
  void noteFrameEnded() {
    if (!_isUsed && _inks.isNotEmpty) _inks.clear();
    _isUsed = false;
  }
}
