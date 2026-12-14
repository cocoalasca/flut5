import 'package:flutter/painting.dart';

/// The tint paint for one text pass: [of]'s source colour applied to the
/// white glyph raster, with its blend mode and filters. Rebuilt only when
/// the source paint or the glyph quality changes — queued paints are
/// immutable snapshots, so identity stands for content, and the colour
/// filter is a native object not worth rebuilding on every draw.
class Flut5GlyphTint() {
  this {
    _tints[_paint] = this;
  }

  static final Expando<Flut5GlyphTint> _tints = Expando();

  /// The colour that [paint] gives a white raster if it is one of these tints.
  /// Its colour filter doesn't tell.
  static Color? colorOf(Paint paint) => _tints[paint]?._source?.color;

  Paint? _source;
  FilterQuality? _quality;
  final Paint _paint = Paint();

  Paint of(Paint source, FilterQuality quality) {
    if (identical(source, _source) && quality == _quality) return _paint;
    _source = source;
    _quality = quality;
    return _paint
      ..colorFilter = ColorFilter.mode(source.color, BlendMode.srcIn)
      ..blendMode = source.blendMode
      ..maskFilter = source.maskFilter
      ..imageFilter = source.imageFilter
      ..filterQuality = quality;
  }
}
