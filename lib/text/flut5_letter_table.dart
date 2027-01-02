part of 'flut5_text_cache.dart';

/// The widths of a font's ASCII letters and the kerning between any two, at
/// hand as plain numbers.
///
/// Most texts that change all the time are made of these, such as counters and
/// labels of values. Putting one together from here takes a fraction of the time
/// it takes to split it into words and look up its letters one by one.
final class _LetterTable(final Flut5GlyphFont _font) {
  static const int _first = 0x20;
  static const int _count = 0x7F - _first;

  /// A font gets a table once so many texts were laid out in it: it takes as
  /// much memory as a few letters' images.
  static const int _fewTexts = 24;

  /// Stands for what hasn't been measured yet.
  static const double _unknown = double.nan;

  /// Stands for two letters that the font joins into one glyph.
  static const double _joined = double.infinity;

  final Float64List _widths = Float64List(_count)
    ..fillRange(0, _count, _unknown);
  final Float64List _kerns = Float64List(_count * _count)
    ..fillRange(0, _count * _count, _unknown);

  /// The size from which on two of the letters measured so far are joined. What
  /// an "fi" in one piece differs by from two letters may be too little to tell
  /// in the size of the table, and enough in a larger one.
  double _joinedFrom = double.infinity;

  /// The table for [text] in [font], or `null` if there is none: its own, or
  /// that of the font it is measured in.
  ///
  /// A font that doesn't scale evenly has none, nor has a text with letters that
  /// may come from another font. They would need one for each size.
  static _LetterTable? of(Flut5GlyphFont font, String text) {
    final source = font._typeface._referenceFor(text, font.size) ?? font;
    final kept = source._letters;
    if (kept != null) return kept;
    if (++source._textsLaidOut < _fewTexts) return null;
    if (!font._typeface._scales(text)) return null;
    return source._letters = _LetterTable(source);
  }

  double _measureWidth(int letter) => _widths[letter] = Flut5TextCache.instance
      .widthOf(_font, Flut5TextCache._asciiStrings[_first + letter]);

  double _measureKern(int first, int second) {
    final metrics = Flut5TextCache.instance._pairMetrics(
      _font,
      Flut5TextCache._asciiStrings[_first + first],
      Flut5TextCache._asciiStrings[_first + second],
      true,
    );
    var alone = _widths[second];
    if (alone.isNaN) alone = _measureWidth(second);
    final difference = (metrics.secondWidth - alone).abs();
    final isJoined = difference > Flut5TextCache._joinTolerance;
    if (!isJoined) {
      final joinedFrom =
          _font.size * Flut5TextCache._joinTolerance / difference;
      _joinedFrom = math.min(_joinedFrom, joinedFrom);
    }
    return _kerns[first * _count + second] = isJoined ? _joined : metrics.kern;
  }

  /// The width of [text] in [font], or `null` if something in it isn't a letter
  /// from here, is joined or hasn't been measured. To measure a text it takes
  /// one layout, and to get to know its letters one for each pair.
  double? widthOf(Flut5GlyphFont font, String text) {
    var width = 0.0;
    var previous = -1;
    for (var i = 0; i < text.length; i++) {
      final letter = text.codeUnitAt(i) - _first;
      if (letter < 0 || letter >= _count) return null;
      if (previous >= 0) width += _kerns[previous * _count + letter];
      width += _widths[letter];
      previous = letter;
    }
    if (!width.isFinite || font.size > _joinedFrom) return null;
    return width * (font.size / _font.size);
  }

  /// [text] in [font] as a line, or `null` if something in it isn't a letter
  /// from here or is joined.
  Flut5TextLine? lineOf(Flut5GlyphFont font, String text) {
    final length = text.length;
    var spaces = 0;
    for (var i = 0; i < length; i++) {
      final letter = text.codeUnitAt(i) - _first;
      if (letter < 0 || letter >= _count) return null;
      if (letter == 0) spaces++;
    }
    final scale = font.size / _font.size;
    final glyphs = List.filled(length - spaces, '');
    final offsets = Float64List(glyphs.length);
    final places = Int32List(glyphs.length);
    var pen = 0.0;
    var glyph = 0;
    var previous = -1;
    for (var i = 0; i < length; i++) {
      final letter = text.codeUnitAt(i) - _first;
      if (previous >= 0) {
        var kern = _kerns[previous * _count + letter];
        if (kern.isNaN) kern = _measureKern(previous, letter);
        if (kern == _joined) return null;
        pen += kern;
      }
      if (letter != 0) {
        glyphs[glyph] = Flut5TextCache._asciiStrings[_first + letter];
        offsets[glyph] = pen * scale;
        places[glyph] = i;
        glyph++;
      }
      var width = _widths[letter];
      if (width.isNaN) width = _measureWidth(letter);
      pen += width;
      previous = letter;
    }
    if (font.size > _joinedFrom) return null;
    return Flut5TextLine._(
      glyphs,
      offsets,
      pen * scale,
      length > 0,
      places,
      math.max(length - 1, 0),
      null,
      text,
    );
  }
}
