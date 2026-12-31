part of 'flut5_text_cache.dart';

/// The font a run of text is drawn in: everything about its style that picks
/// a glyph's measurements and raster, apart from the pass, phase and density.
///
/// The cache hands out one object per style ([Flut5TextCache.fontFor]) and
/// keeps on it what text in that style asks for over and over. So a width or
/// a layout is found from the font and the text alone, without hashing or
/// comparing the whole style each time.
final class Flut5GlyphFont._(
  final String family,
  final double size,
  final FontWeight weight,
  final FontStyle style,
  final List<FontVariation>? variations,
  final String variationKey,
) {
  factory Flut5GlyphFont({
    required String family,
    required double size,
    required FontWeight weight,
    required FontStyle style,
    List<FontVariation>? variations,
    String variationKey = '',
  }) => Flut5TextCache.instance.fontFor(
    family,
    size,
    weight,
    style,
    variations,
    variationKey,
  );

  /// The next font in the same chain of the cache's table.
  Flut5GlyphFont? _next;

  /// The last frame this font was asked for, or `-1` once the cache has let
  /// go of it.
  int _usedFrame = -1;

  // Everything below indexes entries of the cache's own maps, which decide
  // how long they live: what leaves those maps leaves here too. A single
  // ASCII character is listed by its code, as sketches that place text
  // character by character ask for little else.
  static const int _characterCodes = 128;

  List<Flut5TextLayout?>? _characterLayouts;
  HashMap<String, Flut5TextLayout>? _layouts;

  /// Layouts with the font's optional ligatures split, for spaced-out text.
  HashMap<String, Flut5TextLayout>? _splitLayouts;

  List<Flut5ExpiringEntry<_WidthKey, double>?>? _characterWidths;
  HashMap<String, Flut5ExpiringEntry<_WidthKey, double>>? _widths;
  HashMap<int, Flut5ExpiringEntry<_PairKey, _PairMetrics>>? _pairs;
  Flut5ExpiringEntry<Flut5GlyphFont, double>? _lineHeight;

  /// This font in all sizes.
  late final _Typeface _typeface = Flut5TextCache.instance._typefaceOf(this);

  late final ui.ParagraphStyle _paragraphStyle = textStyle().getParagraphStyle(
    textDirection: TextDirection.ltr,
  );

  /// What new texts in this font are put together from.
  _LetterTable? _letters;
  int _textsLaidOut = 0;

  /// The filled raster last used for each character and subpixel phase.
  List<Flut5CachedText?>? _characterRasters;
  int _rastersAskedFor = 0;

  /// A font gets [_characterRasters] once it was asked for so many: one in a
  /// size that is only there for a frame isn't worth it.
  static const int _fewRasters = 256;

  /// Where the raster of character [code] is in [_characterRasters], or -1 if
  /// it isn't kept there.
  int _placeOfRaster(int code, int phase) {
    if (code >= _characterCodes) return -1;
    if (_characterRasters == null) {
      if (++_rastersAskedFor < _fewRasters) return -1;
      _characterRasters = List.filled(
        _characterCodes * Flut5TextCache.subpixelPhases,
        null,
      );
    }
    return code * Flut5TextCache.subpixelPhases + phase;
  }

  // What [Flut5TextCache.rasterScaleFor] and [Flut5TextCache.drawsNatively]
  // last answered for this font. Neither answer changes within a frame.
  int _scaledFrame = -1;
  double _askedScale = 1;
  double _rasterScale = 1;
  final _NativeAnswer _fillAnswer = _NativeAnswer();
  final _NativeAnswer _strokeAnswer = _NativeAnswer();
  final _NativeAnswer _coreAnswer = _NativeAnswer();

  /// The style for a text painter, with what the text adds to the font.
  TextStyle textStyle({
    Paint? foreground,
    double? height,
    double? letterSpacing,
    List<ui.FontFeature>? features,
  }) => TextStyle(
    fontFamily: family,
    fontSize: size,
    fontWeight: weight,
    fontStyle: style,
    fontVariations: variations,
    foreground: foreground,
    height: height,
    letterSpacing: letterSpacing,
    fontFeatures: features,
  );

  Flut5TextLayout? _layoutOf(String text, bool joinsLigatures) {
    if (!joinsLigatures) return _splitLayouts?[text];
    if (text.length == 1) {
      final code = text.codeUnitAt(0);
      if (code < _characterCodes) return _characterLayouts?[code];
    }
    return _layouts?[text];
  }

  void _keepLayout(String text, bool joinsLigatures, Flut5TextLayout layout) {
    if (!joinsLigatures) {
      (_splitLayouts ??= HashMap())[text] = layout;
      return;
    }
    if (text.length == 1) {
      final code = text.codeUnitAt(0);
      if (code < _characterCodes) {
        (_characterLayouts ??= List.filled(_characterCodes, null))[code] =
            layout;
        return;
      }
    }
    (_layouts ??= HashMap())[text] = layout;
  }

  void _dropLayout(String text, bool joinsLigatures) {
    if (!joinsLigatures) {
      _splitLayouts?.remove(text);
      return;
    }
    if (text.length == 1) {
      final code = text.codeUnitAt(0);
      if (code < _characterCodes) {
        _characterLayouts?[code] = null;
        return;
      }
    }
    _layouts?.remove(text);
  }

  Flut5ExpiringEntry<_WidthKey, double>? _widthOf(String text) {
    if (text.length == 1) {
      final code = text.codeUnitAt(0);
      if (code < _characterCodes) return _characterWidths?[code];
    }
    return _widths?[text];
  }

  void _keepWidth(String text, Flut5ExpiringEntry<_WidthKey, double>? width) {
    if (text.length == 1) {
      final code = text.codeUnitAt(0);
      if (code < _characterCodes) {
        (_characterWidths ??= List.filled(_characterCodes, null))[code] = width;
        return;
      }
    }
    if (width == null) {
      _widths?.remove(text);
    } else {
      (_widths ??= HashMap())[text] = width;
    }
  }

  /// A pair of single UTF-16 units as one number, or `-1` for longer text.
  static int _pairCode(String a, String b, bool joinsLigatures) {
    if (a.length != 1 || b.length != 1) return -1;
    final pair = a.codeUnitAt(0) * 0x10000 + b.codeUnitAt(0);
    return pair * 2 + (joinsLigatures ? 1 : 0);
  }

  /// Lets go of everything kept, for a font the cache no longer hands out.
  void _forget() {
    _next = null;
    _usedFrame = -1;
    _scaledFrame = -1;
    _fillAnswer._frame = -1;
    _strokeAnswer._frame = -1;
    _coreAnswer._frame = -1;
    _characterLayouts = null;
    _layouts = null;
    _splitLayouts = null;
    _characterWidths = null;
    _characterRasters = null;
    _widths = null;
    _pairs = null;
    _lineHeight = null;
    _letters = null;
  }
}

/// The last answer of [Flut5TextCache.drawsNatively] for one pass of a font.
final class _NativeAnswer() {
  int _frame = -1;
  double _strokeWidth = 0;
  double _rasterScale = 0;
  bool _isNative = false;
}
