import 'package:flutter/widgets.dart';

import '../../text/flut5_text_cache.dart';
import 'flut5_glyph_grid.dart';
import 'flut5_soft_stamps.dart';

/// Something drawn under `blur()` with a plain [fill], a plain [stroke] or both,
/// for which there may be one of the [Flut5SoftStamps].
class Flut5SoftSubject._(
  /// What it looks like as a whole, in white if it has only one colour.
  final Flut5SoftLook look,

  /// Everything it paints, before the blur.
  final Rect box,
  final Paint? fill,
  final Paint? stroke,

  /// Makes what draws it with other paints in place of [fill] and [stroke].
  final void Function(Canvas canvas) Function(Paint? fill, Paint? stroke)
  _drawing,
) {
  /// One that looks like [look] apart from its paints. `null` if they are more
  /// than colours.
  static Flut5SoftSubject? of(
    Flut5SoftLook look,
    Rect box,
    Paint? fill,
    Paint? stroke,
    void Function(Canvas canvas) Function(Paint? fill, Paint? stroke) drawing,
  ) => _isPlain(fill) && _isPlain(stroke)
      ? Flut5SoftSubject._(
          look.painted(fill, stroke),
          box,
          fill,
          stroke,
          drawing,
        )
      : null;

  static bool _isPlain(Paint? paint) =>
      paint == null ||
      paint.shader == null &&
          paint.maskFilter == null &&
          paint.colorFilter == null &&
          paint.imageFilter == null;

  static const Color _white = Color(0xFFFFFFFF);

  bool get _hasOneColor => fill == null || stroke == null;

  /// What its stamp is multiplied by.
  Color get tint => _hasOneColor ? (fill ?? stroke)!.color : _white;

  /// Its stamp, blurred by [sigma], for [scale] device pixels per unit. `null` if
  /// there is none.
  Flut5SoftStamp? stampAt(double sigma, double scale) => scale > 0
      ? Flut5SoftStamps.of(
          look,
          sigma,
          scale,
          box,
          Flut5SoftStamps.shapeWorth,
          () {
            final draw = _drawing(_inSheet(fill), _inSheet(stroke));
            return (canvas, _) => draw(canvas);
          },
          inLayer: true,
        )
      : null;

  Paint? _inSheet(Paint? paint) {
    if (paint == null) return null;
    final own = Paint.from(paint)..blendMode = BlendMode.srcOver;
    return _hasOneColor ? (own..color = _white) : own;
  }
}

/// Looks of texts for [Flut5SoftSubject].
abstract final class Flut5SoftText() {
  /// A number for each text there has been lately. None is given out twice.
  static final Map<_Text, int> _numbers = {};
  static int _next = 0;
  static const int _mostNumbers = 2048;

  /// Tells text from everything else that has a look.
  static const int _kind = 7;

  /// The look of [text] in letters of [font], laid out in [block]. [isStatic]
  /// says which way it is laid out: letters are not in quite the same places.
  static Flut5SoftLook lookOf(
    String text,
    Flut5GlyphFont font,
    Rect block, {
    required TextAlign align,
    required double? maxWidth,
    required double? leading,
    required double? letterSpacing,
    required bool isStatic,
  }) {
    if (_numbers.length >= _mostNumbers) _numbers.clear();
    final number =
        _numbers[(
              text,
              font,
              align,
              maxWidth,
              leading,
              letterSpacing,
              isStatic,
            )] ??=
            _next++;
    final size = block.longestSide;
    return Flut5SoftLook(block.left, block.top, 1, 0, size, size, [
      _kind,
      number,
    ]);
  }

  /// Runs [draw], which draws text onto a sheet: with the letters there are, not
  /// with new ones for its size.
  static void drawOnSheet(void Function() draw) {
    final wasPixelating = Flut5GlyphGrid.pixelating;
    Flut5GlyphGrid.pixelating = true;
    draw();
    Flut5GlyphGrid.pixelating = wasPixelating;
  }
}

typedef _Text = (
  String text,
  Flut5GlyphFont font,
  TextAlign align,
  double? maxWidth,
  double? leading,
  double? letterSpacing,
  bool isStatic,
);
