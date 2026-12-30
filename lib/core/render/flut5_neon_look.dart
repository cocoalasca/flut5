import 'dart:math' as math;

import 'package:flutter/painting.dart';

/// The settings of a `beginNeon()` group.
///
/// Three things make up a neon tube: a wide faint glow around it, a narrow
/// strong one close to it, and the tube, which is white in the middle and turns
/// to its colour towards its edges. A single glow looks like a highlighter, and
/// a tube of one colour like a sticker on top of it.
class const Flut5NeonLook({
  /// How far the light reaches, as the sigma of a Gaussian blur.
  required final double blur,

  /// How much wider than the stroke the light is before it is blurred, to each
  /// side.
  required final double spread,

  /// How white the middle of the tube is, from 0 to 1.
  required final double brightness,
}) {
  /// Whether there is any light around the tubes.
  bool get glows => blur > 0 || spread > 0;

  /// Whether it changes nothing.
  bool get isNone => !glows && brightness == 0;

  /// The blur of the glow close to the tube.
  double get closeBlur => blur * _closeShare;
  static const double _closeShare = .3;

  /// How strong the glow close to the tube is where there are [pixels] in a
  /// unit. A blur of less than a pixel or two is none: there the wide glow is
  /// close enough by itself. The one turns into the other step by step, so that
  /// nothing jumps while the blur changes.
  double closeStrength(double pixels) =>
      .8 * ((closeBlur * pixels - 1.5) / 1.5).clamp(0.0, 1.0);

  /// How wide the light of a stroke of [width] is before it is blurred.
  double glowWidth(double width, double scale) => width + 2 * spread / scale;

  @override
  bool operator ==(Object other) =>
      other is Flut5NeonLook &&
      other.blur == blur &&
      other.spread == spread &&
      other.brightness == brightness;

  @override
  int get hashCode => Object.hash(blur, spread, brightness);
}

/// How a tube is drawn: as strokes on top of each other, each narrower and
/// whiter than the one below.
///
/// White fades slowly around the middle and quickly at the edge: at a share `r`
/// of the way there, it is down by `0.85 * r^2.5`. The strokes are as wide as
/// it takes for each to be whiter by the same amount.
class Flut5NeonSteps._(final int count) {
  /// The steps for a stroke that is so many [pixels] wide. More than one for
  /// every two or three pixels can't be told apart.
  static Flut5NeonSteps of(double pixels) {
    final count = pixels.isFinite ? (pixels / _pixelsPerStep).round() : _most;
    return _all[count.clamp(1, _most) - 1];
  }

  static Flut5NeonSteps withCount(int count) => _all[count - 1];

  static const double _pixelsPerStep = 2.5;
  static const int _most = 12;
  static final List<Flut5NeonSteps> _all = [
    for (var count = 1; count <= _most; count++) Flut5NeonSteps._(count),
  ];

  static const double _fall = .85;
  static const double _power = 2.5;

  /// How wide each stroke is, as a share of the first.
  late final List<double> widths = [
    for (var step = 0; step < count; step++) _edgeOf(step),
  ];

  /// How white what is seen of each stroke is on average, for a brightness of 1.
  late final List<double> whites = [
    for (var step = 0; step < count; step++)
      _whiteBetween(_edgeOf(step + 1), _edgeOf(step)),
  ];

  double _edgeOf(int step) => math.pow(1 - step / count, 1 / _power).toDouble();

  static double _whiteBetween(double inner, double outer) {
    double fallenUpTo(double edge) => math.pow(edge, _power + 1) / (_power + 1);
    final fallen = (fallenUpTo(outer) - fallenUpTo(inner)) / (outer - inner);
    return 1 - _fall * fallen;
  }

  /// How much of what is missing to white has to be added to get from
  /// [whiteBefore] to [white].
  static double shareToAdd(double white, double whiteBefore) =>
      whiteBefore >= 1 ? 0 : 1 - (1 - white) / (1 - whiteBefore);

  /// Which of its strokes is drawn in [round] of as many [rounds] as the tube
  /// with the most steps in a group has. `-1` if none is.
  ///
  /// All tubes of a group take their steps together, so that those that cross
  /// run into each other instead of one having the coloured edge of another
  /// across it.
  int stepIn(int round, int rounds) {
    final step = (round * count + rounds - 1) ~/ rounds;
    return step < count && step * rounds ~/ count == round ? step : -1;
  }
}

/// How the stroke of a step gets the tube from the colour it has to the one it
/// should have.
enum Flut5NeonBlend() {
  /// By covering it.
  cover,

  /// By adding what is missing. Covering a see-through stroke with another makes
  /// it less so.
  add,

  /// By adding light the way [BlendMode.screen] does.
  screen,

  /// Not at all, so that it keeps its colour: in other modes one stroke on
  /// another is something else.
  none;

  /// Whether its steps only add to each other, in any order.
  bool get addsLight => this == add;

  static Flut5NeonBlend of(BlendMode mode, bool isOpaque) => switch (mode) {
    BlendMode.srcOver => isOpaque ? cover : add,
    BlendMode.plus => add,
    BlendMode.screen => screen,
    _ => none,
  };
}
