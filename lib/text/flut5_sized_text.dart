part of 'flut5_text_cache.dart';

/// All sizes of one font, and how to get from one of them to another.
///
/// Fonts scale evenly: at twice the size every letter, every kerning pair and
/// the baseline are twice as large. So what was measured in one size doesn't
/// have to be measured again in the next, and a line that was laid out once can
/// be drawn in all of them. Not every font does. Some have other letters for
/// small sizes, or set them further apart. So each is tried first, and one that
/// fails is measured and laid out in every size, as if there was none of this.
///
/// `test/text_sizes_test.dart` compares all of it with the platform's own text.
final class _Typeface(
  final String _family,
  final FontWeight _weight,
  final FontStyle _style,
  final List<FontVariation>? _variations,
  final String _variationKey,

  /// The first size asked for. A font that stays in it is only measured in that.
  final double _firstSize,
) {
  /// The size everything is measured in. Large, so rounding is of no account.
  static const double _referenceSize = 64;

  /// The size lines are laid out in to be drawn in others. The renderer makes
  /// letters for their size on the screen, in steps of about a thousandth of the
  /// size they were laid out in. From a small one nobody can see those.
  static const double _lineSize = 8;

  /// Text of more pixels than this is laid out in its own size. Renderers draw
  /// letters as large as that from their outlines, and those of small letters
  /// may be rounded. There is never so much of it that laying it out takes long.
  static const double _mostPixels = 192;

  /// Where a line height is precise enough to tell which way it is rounded.
  static const double _metricsSize = 8192;

  // What a font is tried with. Letters it doesn't have come from another one, so
  // each group only stands for itself.
  static const List<double> _triedSizes = [11.5, 27.25];
  static const double _tolerance = 1e-4;
  static const int _firstLatin = 0xC0, _lastLatin = 0xFF;
  static final String _ascii =
      'AVATAR office To. ${_charactersBetween(0x20, 0x7E)}';
  static final String _latin =
      'À Çé ${_charactersBetween(_firstLatin, _lastLatin)}';

  static String _charactersBetween(int first, int last) =>
      String.fromCharCodes([for (var c = first; c <= last; c++) c]);

  late final bool _scalesAscii = _scalesEvenly(_ascii);
  late final bool _scalesLatin = _scalesEvenly(_latin);

  Flut5GlyphFont? _reference;
  Flut5GlyphFont? _lineFont;

  bool _isOf(Flut5GlyphFont font) =>
      identical(_weight, font.weight) &&
      identical(_style, font.style) &&
      _family == font.family &&
      _variationKey == font.variationKey;

  Flut5GlyphFont _sized(double size) => Flut5TextCache.instance.fontFor(
    _family,
    size,
    _weight,
    _style,
    _variations,
    _variationKey,
  );

  /// The font to measure [text] in for a size of [size], or `null` if that is
  /// the one in this size.
  Flut5GlyphFont? _referenceFor(String text, double size) {
    if (size == _firstSize || size == _referenceSize) return null;
    if (!_scales(text)) return null;
    final kept = _reference;
    if (kept != null && Flut5TextCache.instance.isInUse(kept)) return kept;
    return _reference = _sized(_referenceSize);
  }

  /// The font to lay out [text] in as a line to draw in [font], which makes
  /// letters of so many [pixels].
  Flut5GlyphFont _lineFontFor(String text, Flut5GlyphFont font, double pixels) {
    if (font.size == _firstSize || !(pixels <= _mostPixels)) return font;
    if (!_scales(text)) return font;
    final kept = _lineFont;
    if (kept != null && Flut5TextCache.instance.isInUse(kept)) return kept;
    return _lineFont = _sized(_lineSize);
  }

  /// Whether [text] is twice as large at twice the size.
  bool _scales(String text) {
    var isAscii = true;
    for (var i = 0; i < text.length; i++) {
      final code = text.codeUnitAt(i);
      if (code >= 0x20 && code < 0x7F) continue;
      if (code < _firstLatin || code > _lastLatin) return false;
      isAscii = false;
    }
    return _scalesAscii && (isAscii || _scalesLatin);
  }

  bool _scalesEvenly(String text) {
    final reference = _measure(text, _referenceSize);
    for (final size in _triedSizes) {
      final tried = _measure(text, size);
      final height = _lineHeightAt(size);
      final isEven =
          (tried.width / reference.width - 1).abs() <= _tolerance &&
          (tried.baseline - reference.baseline).abs() <= _tolerance &&
          (height == null || height == (tried.height * size).roundToDouble());
      if (!isEven) return false;
    }
    return true;
  }

  /// The line height of the font in [size], or `null` if it can't be told: the
  /// platform rounds it to whole units, and here that could go either way.
  double? _lineHeightAt(double size) {
    if (!(size > 0 && size <= _metricsSize)) return null;
    final exact = _lineHeightPerUnit * size;
    if ((exact - exact.floorToDouble() - 0.5).abs() < 0.02) return null;
    return exact.roundToDouble();
  }

  late final double _lineHeightPerUnit = _measure('M', _metricsSize).height;

  /// The measurements of [text] in a font of [size], per unit of that size.
  ({double width, double height, double baseline}) _measure(
    String text,
    double size,
  ) {
    final line = _layOutLine(_sized(size), text, null, 0);
    final factor = Flut5TextCache.debugWidthFactor?.call(size) ?? 1;
    final measured = (
      width: line.maxIntrinsicWidth * factor / size,
      height: line.height / size,
      baseline: line.alphabeticBaseline / size,
    );
    line.dispose();
    return measured;
  }
}

/// Lays out [text] on one line, as a [TextPainter] does.
ui.Paragraph _layOutLine(
  Flut5GlyphFont font,
  String text,
  Paint? foreground,
  double spacing,
) {
  final style = font.textStyle(
    foreground: foreground,
    letterSpacing: spacing == 0 ? null : spacing,
  );
  final builder = ui.ParagraphBuilder(font._paragraphStyle)
    ..pushStyle(style.getTextStyle())
    ..addText(text);
  return builder.build()
    ..layout(const ui.ParagraphConstraints(width: double.infinity));
}

typedef _SizedLineKey = (
  Flut5GlyphFont font,
  String text,
  double spacing,
  int color,
  double? strokeWidth,
);

/// A line of text as the platform laid it out in [_font], in the colour it is
/// drawn in.
///
/// Drawn smaller or larger it looks as if it had been laid out in that size: the
/// platform makes its letters for the pixels they end up on.
final class _SizedLine(
  final Flut5GlyphFont _font,
  final ui.Paragraph _paragraph,
) {
  final double _width = _paragraph.maxIntrinsicWidth;
  final double _baseline = _paragraph.alphabeticBaseline;

  /// How far down the line belongs when it is drawn [scale] times as large.
  ///
  /// The platform puts a baseline on the nearest whole unit of the size it laid
  /// the line out in. That is another place than in the size it is drawn in.
  double _shiftAt(double scale) =>
      (_baseline * scale + 0.5).floorToDouble() -
      (_baseline + 0.5).floorToDouble() * scale;
}
