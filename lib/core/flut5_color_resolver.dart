import 'dart:typed_data' show Uint32List;
import 'dart:ui' show Color, ColorSpace;

/// Result of resolving a multi-argument color call (`fill`, `stroke`,
/// `background`, `tint`, `shadowFill`, `color`, `Flut5Image.set`).
///
/// Exactly one of [color] or [argb] is set on success:
/// - [color] is populated when the resolved value is an existing [Color]
///   instance (preserving non-sRGB color spaces like Display P3 and avoiding
///   unnecessary `Color` allocations).
/// - [argb] is populated for newly parsed sRGB colors (numeric channels, hex /
///   CSS `rgb()`/`rgba()` strings, or numeric lists), letting callers skip
///   `Color` allocation on unchanged-state fast paths.
///
/// When [error] is non-null, resolution failed and no color was produced.
/// When [warning] is non-null, a color *was* resolved, but extra trailing
/// arguments were ignored and should be reported to the user.
typedef Flut5ColorResolution = ({
  Color? color,
  int? argb,
  String? warning,
  String? error,
});

/// Clamps a channel value to `[0, 255]` and rounds to an integer byte.
/// `NaN` maps safely to `0`.
int flut5ClampByte(num value) {
  if (value.isNaN || value <= 0) return 0;
  if (value >= 255) return 255;
  return value.round();
}

/// Packs sRGB byte channels into an unsigned 32-bit `0xAARRGGBB` integer
/// across Dart VM, Wasm, and JS backends.
int flut5PackArgb(int a, int r, int g, int b) =>
    ((a << 24) | (r << 16) | (g << 8) | b) >>> 0;

const Color _internedTransparent = Color(0x00000000);
const Color _internedBlack = Color(0xFF000000);
const int _argbInternSlots = 256;
final Uint32List _argbKeyCache = Uint32List(_argbInternSlots);
final List<Color?> _argbColorCache = List<Color?>.filled(
  _argbInternSlots,
  null,
);

/// Whether [a] and [b] are the same colour.
///
/// [Color.==] also compares their types, which takes long in debug mode in the
/// browser: 6 % of the time of a sketch with 20,000 points in many colours.
@pragma('vm:prefer-inline')
bool flut5IsSameColor(Color a, Color b) =>
    identical(a, b) ||
    a.r == b.r &&
        a.g == b.g &&
        a.b == b.b &&
        a.a == b.a &&
        a.colorSpace == b.colorSpace;

/// [color] as an unsigned 32-bit number, or `-1` if its space isn't sRGB.
///
/// The same as [Color.toARGB32], which keeps every channel in its limits with
/// a [num.clamp] that takes long in debug mode in the browser.
int flut5ArgbOf(Color color) {
  if (color.colorSpace != ColorSpace.sRGB) return -1;
  final a = color.a, r = color.r, g = color.g, b = color.b;
  if (a >= 0 &&
      a <= 1 &&
      r >= 0 &&
      r <= 1 &&
      g >= 0 &&
      g <= 1 &&
      b >= 0 &&
      b <= 1) {
    return ((a * 255).round() << 24 |
            (r * 255).round() << 16 |
            (g * 255).round() << 8 |
            (b * 255).round()) >>>
        0;
  }
  return color.toARGB32();
}

/// Returns a canonical [Color] instance for an unsigned 32-bit sRGB [argb]
/// value using a small fixed direct-mapped table.
///
/// Repeated numeric `fill(...)` / `stroke(...)` calls (e.g. quantized alpha
/// trails or per-particle palettes) reuse the identical [Color] object,
/// eliminating per-call `Color` allocations and letting paint snapshot caches
/// hit their `identical()` fast path without `Color.==`.
@pragma('vm:prefer-inline')
Color flut5InternArgbColor(int argb) {
  if (argb == 0) return _internedTransparent;
  if (argb == 0xFF000000) return _internedBlack;
  final slot = ((argb * 0x9E3779B1) >>> 24) & (_argbInternSlots - 1);
  final kept = _argbColorCache[slot];
  if (kept != null && _argbKeyCache[slot] == argb) return kept;
  final fresh = Color(argb);
  _argbKeyCache[slot] = argb;
  _argbColorCache[slot] = fresh;
  return fresh;
}

/// The colours of a [palette] given to [method], each of them anything that
/// [flut5TryResolveSingleColor] takes.
List<Color>? flut5ResolvePalette(String method, List<Object>? palette) {
  if (palette == null || palette is List<Color>) return palette as List<Color>?;
  return List<Color>.generate(palette.length, (i) {
    final resolved = flut5TryResolveSingleColor(palette[i]);
    if (resolved == null) {
      throw ArgumentError.value(
        palette[i],
        'palette[$i]',
        '$method() palette entries must be a Color, hex/rgb String, '
            'grayscale num, or 1–4 element List<num>',
      );
    }
    return resolved;
  }, growable: false);
}

/// Resolves a single-value color specification into a [Color], or `null` if
/// [input] is not a supported color value.
///
/// Supported forms:
/// - [Color] — returned as-is
/// - [num] — grayscale `0..255`, opaque
/// - [String] — hex (`#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`) or CSS
///   `rgb(...)` / `rgba(...)`
/// - [List] of 1–4 [num]s — `[gray]`, `[gray, a]`, `[r, g, b]`, `[r, g, b, a]`
Color? flut5TryResolveSingleColor(Object? input) {
  if (input == null) return null;
  if (input is Color) return input;
  if (input is num) {
    final g = flut5ClampByte(input);
    return Color(flut5PackArgb(255, g, g, g));
  }
  if (input is String) {
    final argb = flut5TryParseColorString(input);
    return argb == null ? null : Color(argb);
  }
  if (input is List) {
    final argb = flut5TryResolveNumericList(input);
    return argb == null ? null : Color(argb);
  }
  return null;
}

/// Resolves a p5-style color call with up to 4 color arguments (plus an
/// optional 5th trailing [d] slot used by `fill`/`stroke`/`background` to
/// detect mistaken gradient-bounds calls).
///
/// Supported forms:
/// - `(Color)` or `(Color, alpha)`
/// - `(gray)`, `(gray, alpha)`, `(r, g, b)`, `(r, g, b, alpha)` (`0..255`)
/// - `(hexOrRgbString)` or `(hexOrRgbString, alpha)`
/// - `([gray, ...])` or `([r, g, b], alpha)`
Flut5ColorResolution flut5ResolveColorArgs(
  String methodName,
  Object input, [
  num? a,
  num? b,
  num? c,
  num? d,
  bool allowGradientInError = false,
]) {
  if (input is Color) {
    if (a == null && b == null && c == null && d == null) {
      return (color: input, argb: null, warning: null, error: null);
    }
    if (a != null && b == null && c == null && d == null) {
      return (
        color: input.withAlpha(flut5ClampByte(a)),
        argb: null,
        warning: null,
        error: null,
      );
    }
    return (
      color: input,
      argb: null,
      warning:
          '$methodName(): extra arguments are ignored when the first argument is a Color',
      error: null,
    );
  }

  if (input is num) {
    final argb = flut5TryResolveNumericChannels(input, a, b, c);
    if (argb == null) {
      return (
        color: null,
        argb: null,
        warning: null,
        error:
            '$methodName(): invalid numeric color arguments (null gap between channels)',
      );
    }
    final warning = d != null
        ? '$methodName(): expected at most 4 numeric arguments (r, g, b, alpha) — 5th argument ignored'
        : null;
    return (color: null, argb: argb, warning: warning, error: null);
  }

  if (input is String) {
    final parsed = flut5TryParseColorString(input);
    if (parsed == null) {
      return (
        color: null,
        argb: null,
        warning: null,
        error:
            '$methodName(): invalid color string "$input" — expected hex '
            '(#RGB, #RGBA, #RRGGBB, #RRGGBBAA) or rgb()/rgba()',
      );
    }
    if (a == null && b == null && c == null && d == null) {
      return (color: null, argb: parsed, warning: null, error: null);
    }
    if (a != null && b == null && c == null && d == null) {
      final overridden = ((flut5ClampByte(a) << 24) | (parsed & 0x00FFFFFF)) >>> 0;
      return (color: null, argb: overridden, warning: null, error: null);
    }
    return (
      color: null,
      argb: parsed,
      warning:
          '$methodName(): extra arguments are ignored when the first argument is a String',
      error: null,
    );
  }

  if (input is List) {
    final parsed = flut5TryResolveNumericList(input);
    if (parsed == null) {
      return (
        color: null,
        argb: null,
        warning: null,
        error:
            '$methodName(): color list must contain 1 to 4 numeric values',
      );
    }
    if (a == null && b == null && c == null && d == null) {
      return (color: null, argb: parsed, warning: null, error: null);
    }
    if (a != null && b == null && c == null && d == null) {
      final overridden = ((flut5ClampByte(a) << 24) | (parsed & 0x00FFFFFF)) >>> 0;
      return (color: null, argb: overridden, warning: null, error: null);
    }
    return (
      color: null,
      argb: parsed,
      warning:
          '$methodName(): extra arguments are ignored when the first argument is a List',
      error: null,
    );
  }

  final expected = allowGradientInError
      ? 'Color, Gradient, num, String, or List<num>'
      : 'Color, num, String, or List<num>';
  return (
    color: null,
    argb: null,
    warning: null,
    error: '$methodName(): expected $expected, got ${input.runtimeType}',
  );
}

/// Resolves 1–4 p5 numeric RGB/grayscale channels (`0..255`) into an unsigned
/// `0xAARRGGBB` integer, or `null` if there is a `null` gap between arguments.
int? flut5TryResolveNumericChannels(num v1, [num? v2, num? v3, num? v4]) {
  if (v2 == null) {
    if (v3 != null || v4 != null) return null;
    final g = flut5ClampByte(v1);
    return flut5PackArgb(255, g, g, g);
  }
  if (v3 == null) {
    if (v4 != null) return null;
    final g = flut5ClampByte(v1);
    final a = flut5ClampByte(v2);
    return flut5PackArgb(a, g, g, g);
  }
  final r = flut5ClampByte(v1);
  final g = flut5ClampByte(v2);
  final b = flut5ClampByte(v3);
  final a = v4 == null ? 255 : flut5ClampByte(v4);
  return flut5PackArgb(a, r, g, b);
}

/// Resolves a list of 1–4 [num] values into an unsigned `0xAARRGGBB` integer,
/// or `null` if the list is empty, has more than 4 elements, or contains any
/// non-numeric entry.
int? flut5TryResolveNumericList(List<Object?> values) {
  final len = values.length;
  if (len < 1 || len > 4) return null;
  final v1 = values[0];
  if (v1 is! num) return null;
  if (len == 1) {
    final g = flut5ClampByte(v1);
    return flut5PackArgb(255, g, g, g);
  }
  final v2 = values[1];
  if (v2 is! num) return null;
  if (len == 2) {
    final g = flut5ClampByte(v1);
    final a = flut5ClampByte(v2);
    return flut5PackArgb(a, g, g, g);
  }
  final v3 = values[2];
  if (v3 is! num) return null;
  final r = flut5ClampByte(v1);
  final g = flut5ClampByte(v2);
  final b = flut5ClampByte(v3);
  if (len == 3) {
    return flut5PackArgb(255, r, g, b);
  }
  final v4 = values[3];
  if (v4 is! num) return null;
  return flut5PackArgb(flut5ClampByte(v4), r, g, b);
}

/// Parses a CSS/p5 color string into an unsigned `0xAARRGGBB` integer, or
/// `null` if [raw] is not a recognized format.
///
/// Supported formats (case-insensitive, surrounding whitespace ignored):
/// - `#RGB`
/// - `#RGBA`
/// - `#RRGGBB`
/// - `#RRGGBBAA`
/// - `rgb(r, g, b)` / `rgba(r, g, b, a)` (CSS alpha in `0..1` or `0%..100%`)
int? flut5TryParseColorString(String raw) {
  var start = 0;
  var end = raw.length;
  while (start < end && raw.codeUnitAt(start) <= 0x20) {
    start++;
  }
  while (end > start && raw.codeUnitAt(end - 1) <= 0x20) {
    end--;
  }
  final len = end - start;
  if (len < 4) return null;

  final first = raw.codeUnitAt(start);
  if (first == 0x23) {
    // '#'
    return _parseHex(raw, start + 1, len - 1);
  }
  if (first == 0x72 || first == 0x52) {
    // 'r' or 'R'
    final plain = _tryParsePlainRgbFunction(raw, start, end);
    return plain != _notPlainRgb ? plain : _parseRgbFunction(raw, start, end);
  }
  return null;
}

/// What [_tryParsePlainRgbFunction] answers for a string it leaves to
/// [_parseRgbFunction]. No colour is negative.
const int _notPlainRgb = -1;

/// Most digits of a whole-number channel that [_tryParsePlainRgbFunction]
/// reads itself.
const int _mostPlainChannelDigits = 9;

/// Most digits of an alpha that [_plainAlphaByte] reads itself. A whole
/// number of this many digits and the power of ten under it are both exact
/// as doubles, so dividing them rounds the way parsing the text does.
const int _mostPlainAlphaDigits = 15;

const List<double> _powersOfTen = [
  1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, //
  1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15,
];

/// Reads `rgb(12, 34, 56)` and `rgba(12, 34, 56, 0.5)` written the plain way,
/// with whole numbers for the channels and a plain decimal for the alpha,
/// without making a single string. Sketches build such strings per element,
/// thousands a frame.
///
/// Anything else (percentages, signs, exponents, other blanks) is answered
/// with [_notPlainRgb] and goes through [_parseRgbFunction], which gives the
/// same colour for every string this function reads.
int _tryParsePlainRgbFunction(String raw, int start, int end) {
  // 'rgb' in either case; `| 0x20` lowers an ASCII letter.
  if ((raw.codeUnitAt(start + 1) | 0x20) != 0x67) return _notPlainRgb;
  if ((raw.codeUnitAt(start + 2) | 0x20) != 0x62) return _notPlainRgb;
  var index = start + 3;
  if ((raw.codeUnitAt(index) | 0x20) == 0x61) index++; // 'a'
  if (index >= end || raw.codeUnitAt(index) != 0x28) return _notPlainRgb; // '('
  index++;
  final bodyEnd = end - 1;
  if (bodyEnd < index || raw.codeUnitAt(bodyEnd) != 0x29) {
    return _notPlainRgb; // ')'
  }

  var rgb = 0;
  for (var channel = 0; channel < 3; channel++) {
    index = _skipBlanks(raw, index, bodyEnd);
    var value = 0;
    var digitCount = 0;
    for (; index < bodyEnd; index++) {
      final digit = raw.codeUnitAt(index) - 0x30;
      if (digit < 0 || digit > 9) break;
      value = value * 10 + digit;
      digitCount++;
    }
    if (digitCount == 0 || digitCount > _mostPlainChannelDigits) {
      return _notPlainRgb;
    }
    rgb = (rgb << 8) | flut5ClampByte(value);
    index = _skipBlanks(raw, index, bodyEnd);
    if (channel == 2) break;
    if (index >= bodyEnd || raw.codeUnitAt(index) != 0x2C) {
      return _notPlainRgb; // ','
    }
    index++;
  }

  if (index == bodyEnd) return (0xFF000000 | rgb) >>> 0;
  if (raw.codeUnitAt(index) != 0x2C) return _notPlainRgb; // ','
  final alpha = _plainAlphaByte(raw, index + 1, bodyEnd);
  if (alpha == _notPlainRgb) return _notPlainRgb;
  return ((alpha << 24) | rgb) >>> 0;
}

/// The alpha byte of a plain decimal (`1`, `0.5`, `.25`) that fills [raw]
/// from [from] up to [end], blanks around it allowed; [_notPlainRgb] for
/// anything else.
int _plainAlphaByte(String raw, int from, int end) {
  var index = _skipBlanks(raw, from, end);
  var digits = 0;
  var digitCount = 0;
  var fractionDigitCount = 0;
  var afterPoint = false;
  for (; index < end; index++) {
    final unit = raw.codeUnitAt(index);
    if (unit == 0x2E) {
      // '.'
      if (afterPoint) return _notPlainRgb;
      afterPoint = true;
      continue;
    }
    final digit = unit - 0x30;
    if (digit < 0 || digit > 9) break;
    digits = digits * 10 + digit;
    digitCount++;
    if (afterPoint) fractionDigitCount++;
  }
  if (digitCount == 0 || digitCount > _mostPlainAlphaDigits) {
    return _notPlainRgb;
  }
  // "1." is left to the full parser.
  if (afterPoint && fractionDigitCount == 0) return _notPlainRgb;
  if (_skipBlanks(raw, index, end) != end) return _notPlainRgb;
  final value = digits / _powersOfTen[fractionDigitCount];
  return flut5ClampByte(value * 255.0);
}

/// The first index from [from] on that holds neither a space nor a tab.
int _skipBlanks(String raw, int from, int end) {
  var index = from;
  while (index < end) {
    final unit = raw.codeUnitAt(index);
    if (unit != 0x20 && unit != 0x09) break;
    index++;
  }
  return index;
}

int? _parseHex(String s, int offset, int digits) {
  switch (digits) {
    case 3:
      final r = _hexDigit(s.codeUnitAt(offset));
      final g = _hexDigit(s.codeUnitAt(offset + 1));
      final b = _hexDigit(s.codeUnitAt(offset + 2));
      if ((r | g | b) >= _noHexDigit) return null;
      return flut5PackArgb(255, r * 17, g * 17, b * 17);
    case 4:
      final r = _hexDigit(s.codeUnitAt(offset));
      final g = _hexDigit(s.codeUnitAt(offset + 1));
      final b = _hexDigit(s.codeUnitAt(offset + 2));
      final a = _hexDigit(s.codeUnitAt(offset + 3));
      if ((r | g | b | a) >= _noHexDigit) return null;
      return flut5PackArgb(a * 17, r * 17, g * 17, b * 17);
    case 6:
      final r1 = _hexDigit(s.codeUnitAt(offset));
      final r2 = _hexDigit(s.codeUnitAt(offset + 1));
      final g1 = _hexDigit(s.codeUnitAt(offset + 2));
      final g2 = _hexDigit(s.codeUnitAt(offset + 3));
      final b1 = _hexDigit(s.codeUnitAt(offset + 4));
      final b2 = _hexDigit(s.codeUnitAt(offset + 5));
      if ((r1 | r2 | g1 | g2 | b1 | b2) >= _noHexDigit) return null;
      return flut5PackArgb(
        255,
        (r1 << 4) | r2,
        (g1 << 4) | g2,
        (b1 << 4) | b2,
      );
    case 8:
      final r1 = _hexDigit(s.codeUnitAt(offset));
      final r2 = _hexDigit(s.codeUnitAt(offset + 1));
      final g1 = _hexDigit(s.codeUnitAt(offset + 2));
      final g2 = _hexDigit(s.codeUnitAt(offset + 3));
      final b1 = _hexDigit(s.codeUnitAt(offset + 4));
      final b2 = _hexDigit(s.codeUnitAt(offset + 5));
      final a1 = _hexDigit(s.codeUnitAt(offset + 6));
      final a2 = _hexDigit(s.codeUnitAt(offset + 7));
      if ((r1 | r2 | g1 | g2 | b1 | b2 | a1 | a2) >= _noHexDigit) return null;
      return flut5PackArgb(
        (a1 << 4) | a2,
        (r1 << 4) | r2,
        (g1 << 4) | g2,
        (b1 << 4) | b2,
      );
    default:
      return null;
  }
}

/// What [_hexDigit] returns for any other character. Above every digit, also
/// once it is combined with some. Not negative: `|` makes a negative number a
/// large positive one in a browser.
const int _noHexDigit = 16;

int _hexDigit(int c) {
  if (c >= 0x30 && c <= 0x39) return c - 0x30; // '0'..'9'
  if (c >= 0x41 && c <= 0x46) return c - 0x37; // 'A'..'F'
  if (c >= 0x61 && c <= 0x66) return c - 0x57; // 'a'..'f'
  return _noHexDigit;
}

int? _parseRgbFunction(String raw, int start, int end) {
  if (raw.codeUnitAt(end - 1) != 0x29) return null; // ')'
  final trimmed = raw.substring(start, end);
  final lower = trimmed.toLowerCase();
  int bodyStart;
  if (lower.startsWith('rgb(')) {
    bodyStart = 4;
  } else if (lower.startsWith('rgba(')) {
    bodyStart = 5;
  } else {
    return null;
  }
  final parts = trimmed.substring(bodyStart, trimmed.length - 1).split(',');
  if (parts.length != 3 && parts.length != 4) return null;

  final r = _parseCssRgbChannel(parts[0]);
  final g = _parseCssRgbChannel(parts[1]);
  final b = _parseCssRgbChannel(parts[2]);
  if (r == null || g == null || b == null) return null;

  var a = 255;
  if (parts.length == 4) {
    final parsedAlpha = _parseCssAlphaChannel(parts[3]);
    if (parsedAlpha == null) return null;
    a = parsedAlpha;
  }
  return flut5PackArgb(a, r, g, b);
}

int? _parseCssRgbChannel(String token) {
  final s = token.trim();
  if (s.isEmpty) return null;
  if (s.endsWith('%')) {
    final pct = double.tryParse(s.substring(0, s.length - 1).trim());
    if (pct == null || !pct.isFinite) return null;
    return flut5ClampByte((pct * 255.0) / 100.0);
  }
  final val = double.tryParse(s);
  if (val == null || !val.isFinite) return null;
  return flut5ClampByte(val);
}

int? _parseCssAlphaChannel(String token) {
  final s = token.trim();
  if (s.isEmpty) return null;
  if (s.endsWith('%')) {
    final pct = double.tryParse(s.substring(0, s.length - 1).trim());
    if (pct == null || !pct.isFinite) return null;
    return flut5ClampByte((pct * 255.0) / 100.0);
  }
  final val = double.tryParse(s);
  if (val == null || !val.isFinite) return null;
  return flut5ClampByte(val * 255.0);
}
