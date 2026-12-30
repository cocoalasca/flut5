part of 'flut5_text_cache.dart';

/// Dynamic text as it is queued: what to draw, its font and paints, and the
/// part of the sketch's transform the render queue folded into it.
///
/// Part of the text cache's library for the same reason as the blitter that
/// draws it, [Flut5GlyphAtlasBlitter], and made with positional arguments: a
/// sketch may queue one for every character of every frame, and in debug
/// builds named ones take longer to pass than the rest of the call.
final class Flut5TextDynamicEntry(
  final String _text,
  final double _x,
  final double _y,
  final Flut5GlyphFont _font,
  final TextAlign _align,

  /// The width to wrap at, or `null` for lines as written.
  final double? _maxWidth,

  /// The line height in multiples of the font size, or `null` for the font's.
  final double? _leading,
  final double? _letterSpacing,

  /// The paint of the letters and of their outline; at least one is set. The
  /// queue never changes a paint it was given.
  final Paint? _fillPaint,
  final Paint? _strokePaint,

  /// The colours of those paints, as sprites are tinted with them.
  final int _fillArgb,
  final int _strokeArgb,
  final double _strokeWidth,
  final Flut5ShadowSpec? _shadow,
  final double _foldA,
  final double _foldB,
  final double _foldDx,
  final double _foldDy,

  /// The fold's scale, tracked apart from [foldA] and [foldB] so rounding in
  /// a rotation can't change the density glyphs are rasterized at.
  final double _foldScale, [

  /// What is drawn with the stroke: [Flut5LetterPass.outline] or
  /// [Flut5LetterPass.core].
  final int _strokePass = Flut5LetterPass.outline,
]) {
  /// The same text with other paints that hold nothing but colours.
  Flut5TextDynamicEntry painted(Paint? fill, Paint? stroke) =>
      _copy(fill, stroke, _strokeWidth, _shadow, _strokePass);

  /// The same text without its outline.
  Flut5TextDynamicEntry get filledOnly => _copy(_fillPaint, null, 0, _shadow);

  /// Only the outline of the text, drawn with [stroke] instead.
  Flut5TextDynamicEntry outlined(
    Paint stroke, {
    int pass = Flut5LetterPass.outline,
  }) => _copy(null, stroke, stroke.strokeWidth, null, pass);

  Flut5TextDynamicEntry _copy(
    Paint? fill,
    Paint? stroke,
    double strokeWidth,
    Flut5ShadowSpec? shadow, [
    int strokePass = Flut5LetterPass.outline,
  ]) => Flut5TextDynamicEntry(
    _text,
    _x,
    _y,
    _font,
    _align,
    _maxWidth,
    _leading,
    _letterSpacing,
    fill,
    stroke,
    fill?.color.toARGB32() ?? 0,
    stroke?.color.toARGB32() ?? 0,
    strokeWidth,
    shadow,
    _foldA,
    _foldB,
    _foldDx,
    _foldDy,
    _foldScale,
    strokePass,
  );

  String get text => _text;
  double get x => _x;
  double get y => _y;
  Flut5GlyphFont get font => _font;
  double get fontSize => _font.size;
  String get fontVariationKey => _font.variationKey;
  List<FontVariation>? get fontVariations => _font.variations;
  TextAlign get textAlign => _align;
  double? get maxWidth => _maxWidth;
  double? get textLeading => _leading;
  double? get letterSpacing => _letterSpacing;
  Paint? get fillPaint => _fillPaint;
  Paint? get strokePaint => _strokePaint;
  double get strokeWidth => _strokeWidth;
  int get strokePass => _strokePass;
  Flut5ShadowSpec? get shadow => _shadow;
  double get foldA => _foldA;
  double get foldB => _foldB;
  double get foldDx => _foldDx;
  double get foldDy => _foldDy;
  double get foldScale => _foldScale;

  /// Spacing applied when composing the glyphs. Wrapped layouts have it
  /// baked in, because it decides their line breaks.
  double get spacing => _maxWidth == null ? _letterSpacing ?? 0 : 0;

  /// The laid-out lines.
  List<Flut5TextLine> get lines => _lines ??= Flut5TextCache.instance.linesOf(
    _font,
    _text,
    _letterSpacing,
    _maxWidth,
  );
  List<Flut5TextLine>? _lines;

  double get lineHeight => _lineHeight ??= _leading == null
      ? Flut5TextCache.instance.lineHeightOf(_font)
      : _font.size * _leading;
  double? _lineHeight;

  /// Whether more than one layer is painted, so that how text overlaps
  /// decides what order they can be drawn in.
  bool get _isLayered =>
      _shadow != null || (_fillPaint != null && _strokePaint != null);

  /// Where [line]'s pen starts along x, after alignment.
  double startXOf(Flut5TextLine line) {
    if (_align == TextAlign.center) {
      return _x - line.widthWithSpacing(spacing) / 2;
    }
    if (_align == TextAlign.right || _align == TextAlign.end) {
      return _x - line.widthWithSpacing(spacing);
    }
    return _x;
  }

  /// The laid-out block before the fold.
  late final Rect _localBox = _computeLocalBox();

  Rect _computeLocalBox() {
    var left = double.infinity, right = double.negativeInfinity;
    for (final line in lines) {
      final start = startXOf(line);
      final end = start + line.widthWithSpacing(spacing);
      if (start < left) left = start;
      if (end > right) right = end;
    }
    if (left > right) left = right = _x;
    return Rect.fromLTRB(left, _y, right, _y + lines.length * lineHeight);
  }

  Rect _folded(Rect rect) {
    if (_foldA == 1 && _foldB == 0) return rect.shift(Offset(_foldDx, _foldDy));
    final x0 = _foldA * rect.left - _foldB * rect.top + _foldDx;
    final y0 = _foldB * rect.left + _foldA * rect.top + _foldDy;
    final x1 = _foldA * rect.right - _foldB * rect.top + _foldDx;
    final y1 = _foldB * rect.right + _foldA * rect.top + _foldDy;
    final x2 = _foldA * rect.right - _foldB * rect.bottom + _foldDx;
    final y2 = _foldB * rect.right + _foldA * rect.bottom + _foldDy;
    final x3 = _foldA * rect.left - _foldB * rect.bottom + _foldDx;
    final y3 = _foldB * rect.left + _foldA * rect.bottom + _foldDy;
    return Rect.fromLTRB(
      math.min(math.min(x0, x1), math.min(x2, x3)),
      math.min(math.min(y0, y1), math.min(y2, y3)),
      math.max(math.max(x0, x1), math.max(x2, x3)),
      math.max(math.max(y0, y1), math.max(y2, y3)),
    );
  }

  late final Rect _layoutBounds = _folded(_localBox);

  late final Rect _inkBounds = _folded(
    flut5TextInkBox(_localBox, _font.size, _strokeWidth, _shadow),
  );

  /// The laid-out text block in queue space, for sizing scroll containers.
  Rect layoutBounds() => _layoutBounds;

  /// Everything this entry can paint, shadow included, in queue space.
  Rect inkBounds() => _inkBounds;
}
