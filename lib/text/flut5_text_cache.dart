import 'dart:collection' show HashMap;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/foundation.dart' show kIsWasm, visibleForTesting;
import 'package:flutter/scheduler.dart';

import 'flut5_expiring_cache.dart';
import 'flut5_text_shaping.dart';

import '../core/flut5_console.dart';
import '../core/flut5_shadow.dart';
import '../core/render/flut5_glyph_grid.dart';
import '../core/render/flut5_overlap_index.dart';
import '../core/render/flut5_paint_bounds.dart';
import '../core/render/flut5_picture_images.dart';

part 'flut5_glyph_blitter.dart';
part 'flut5_glyph_font.dart';
part 'flut5_text_dynamic_entry.dart';

// The fields read for every glyph of every frame are private, with a public
// getter for other libraries. Debug builds read a private field directly, and
// a public one through a getter that checks it is set.

/// One laid-out line of dynamic text.
///
/// Holds only the drawable (non-whitespace) glyphs with their pen offsets —
/// letter spacing and kerning are already baked into [offsets], so drawing a
/// line is a flat loop with no measurement work. Whitespace still contributes
/// to [width] and to the offsets of the glyphs that follow it.
class Flut5TextLine._(
  final List<String> _glyphs,
  final Float64List _offsets,
  final double _width,

  /// Whether the source line had any characters at all. `false` only for
  /// truly empty lines (e.g. between consecutive `\n`), which still advance
  /// the cursor but carry no width.
  final bool hasChars,
  final Int32List? _spacingIndices,
  final int _spacingGaps,
  final List<_MeasuredToken>? _sourceTokens,
) {
  // Source character positions include whitespace, unlike the drawable
  // glyph list. They let unwrapped text apply spacing without retaining a
  // different layout for every animation value.
  Flut5TextLine(
    List<String> glyphs,
    Float64List offsets,
    double width,
    bool hasChars,
  ) : this._(glyphs, offsets, width, hasChars, null, 0, null);

  // The rasters of [glyphs] as drawn, for the fill pass and the stroke pass
  // — see [Flut5TextCache._rastersOf].
  _LineRasters? _fillRasters;
  _LineRasters? _strokeRasters;

  /// Which glyphs are emoji with colours of their own, which a fill must
  /// leave alone. `null` when none is.
  final List<bool>? _colorEmoji = _glyphs.any(flut5HasColorEmoji)
      ? [for (final glyph in _glyphs) flut5HasColorEmoji(glyph)]
      : null;

  /// Drawable glyphs in draw order. Whitespace is excluded (never blitted).
  /// A glyph is one character, or several the font shapes into one, like an
  /// "fi" ligature.
  List<String> get glyphs => _glyphs;

  /// Pen x-offset of each glyph in [glyphs], relative to the line start.
  Float64List get offsets => _offsets;

  /// Full advance width of the line, including whitespace.
  double get width => _width;

  /// Internal: width after adding composition-time spacing to this layout.
  double widthWithSpacing(double spacing) => spacing == 0 || _spacingGaps == 0
      ? _width
      : _width + _spacingGaps * spacing;

  /// Internal: glyph offset after adding composition-time spacing.
  @pragma('vm:prefer-inline')
  double offsetWithSpacing(int index, double spacing) {
    final offset = _offsets[index];
    if (spacing == 0) return offset;
    final position = _spacingIndices?[index] ?? 0;
    return position == 0 ? offset : offset + position * spacing;
  }

  /// The line's characters in order, whitespace included.
  late final String sourceText = _readSourceText();

  String _readSourceText() {
    final tokens = _sourceTokens;
    if (tokens == null) return glyphs.join();
    final text = StringBuffer();
    for (final token in tokens) {
      text.writeAll(token.chars);
    }
    return text.toString();
  }
}

/// A line's glyph rasters for one pass and density: one place per glyph and
/// subpixel phase. A raster found here still has to be in the cache.
final class _LineRasters(
  int glyphCount,
  final double _strokeWidth,
  final double _rasterScale,
) {
  final List<Flut5CachedText?> _rasters = List.filled(
    glyphCount * Flut5TextCache.subpixelPhases,
    null,
  );
}

/// Cached word-wrap layout for one (text, style, spacing, maxWidth) tuple.
///
/// Deliberately stores no [Flut5CachedText] references — texture eviction in
/// the main cache can never leave a stale image inside a layout. Glyph
/// advances are font metrics, so they stay valid even after eviction.
class Flut5TextLayout(
  final List<Flut5TextLine> lines, {
  final bool hasLigatures = false,
}) {
  /// This layout's entry in the layout cache, so a use of it can be counted
  /// without looking it up.
  Flut5ExpiringEntry<_LayoutKey, Flut5TextLayout>? _entry;

  /// LRU bookkeeping — last [Flut5TextCache._accessTick] this layout was used.
  int _lastUsedTick = 0;

  /// The last frame that asked for this layout, and whether one after the
  /// frame it was made in has — see [Flut5TextCache._newLayouts].
  int _usedFrame = 0;
  bool _usedAgain = false;
}

// The cache's keys. A [Flut5GlyphFont] is the same object for the same style,
// so it stands for the whole style in them.

typedef _LayoutKey = ({
  Flut5GlyphFont font,
  String text,
  double spacing,
  double? maxWidth,
  bool joinsLigatures,
});

typedef _TokenKey = (Flut5GlyphFont font, String text, bool joinsLigatures);

typedef _WidthKey = (Flut5GlyphFont font, String text);

typedef _PairKey = (
  Flut5GlyphFont font,
  String first,
  String second,
  bool joinsLigatures,
);

/// The kerning between two glyphs, and the width the second takes up right
/// after the first, which tells whether the font joins them.
typedef _PairMetrics = ({double kern, double secondWidth});

class Flut5CachedText(
  final ui.Image image,
  final double width,
  final double height,
  final double drawWidth,
  final double leftPad,

  /// The size to draw [image] at, in logical pixels: its pixel size over
  /// the device pixel ratio it was rasterized for, so every texel lands on
  /// one device pixel. [image] is a whole number of pixels, rounded up from
  /// [drawWidth] × [height], so this is a fraction of a pixel larger than
  /// they are — drawn into those instead, the raster would be squeezed by
  /// that fraction and resampled.
  final double blitWidth,
  final double blitHeight, {

  final double _rasterLeft = 0,
  final double _rasterTop = 0,

  /// Pixels of [image] per logical pixel of text.
  final double pixelsPerUnit = 1,

  /// Which quarter of a device pixel past a whole pixel this raster's pen
  /// sits at, as in `0..3`.
  final int subpixelPhase = 0,
}) {
  // advance width used for character spacing
  // image logical width; wider than width when glyphs overhang right
  // shift (logical px) to apply when drawing; non-zero for left overhang

  /// How far left of the text's pen origin the raster starts, in logical
  /// pixels: a whole number of device pixels, so the raster stays on the
  /// pixel grid when the origin is.
  double get rasterLeft => _rasterLeft;

  /// How far above the top of the text's line box the raster starts, for
  /// the ink that reaches past it: accents, swashes, a thick outline.
  double get rasterTop => _rasterTop;

  final double _unitsPerPixel = 1 / pixelsPerUnit;

  /// This raster's entry in the texture cache, so a caller already holding
  /// the raster can count a use of it without looking it up.
  Flut5ExpiringEntry<_TextCacheKey, Flut5CachedText>? _entry;

  /// The last frame that drew this raster.
  int _usedFrame = -1;

  /// Whether this raster has left the cache. Lines that keep it find out
  /// here that its image may be gone.
  bool _hasLeftCache = false;

  /// Pre-computed source rect for `drawImageRect` — avoids per-frame allocation.
  late final Rect srcRect = Rect.fromLTWH(
    0,
    0,
    image.width.toDouble(),
    image.height.toDouble(),
  );

  /// Decoded size of [image] and of its baked shadows in bytes, assuming
  /// RGBA. [ui.Image.width] and [ui.Image.height] are pixel dimensions —
  /// already scaled by the device pixel ratio — so this is the real GPU cost
  /// of the entry.
  int get bytes => _imageBytes + _shadowBytes;
  final int _imageBytes;
  int _shadowBytes = 0;

  /// Shadow silhouettes baked from [image], oldest first — see
  /// [Flut5TextCache.bakedShadow]. They live and die with the entry.
  Map<Object, Flut5ShadowRaster>? _shadows;

  /// The silhouette last asked for, with its key in [_shadows] and the shadow
  /// it was for: the same object while a sketch leaves its shadow alone, so
  /// telling it is the same one again takes no hashing.
  Object? _lastShadowKey;
  Flut5ShadowSpec? _lastShadow;
  Flut5ShadowRaster? _lastShadowRaster;

  void _keepLastShadow(Object? key, Flut5ShadowRaster? raster) {
    _lastShadowKey = key;
    _lastShadowRaster = raster;
    _lastShadow = null;
  }

  /// Shelf-packed glyph atlas slot for batched [Canvas.drawRawAtlas] blits,
  /// or `null` until packed (or if oversized). Managed by [Flut5TextCache].
  Flut5GlyphAtlasSlot? _atlasSlot;

  /// LRU bookkeeping — last [Flut5TextCache._accessTick] this entry was used.
  int _lastUsedTick = 0;

  // Tight non-zero alpha sub-rect inside [image] (device pixels + logical
  // offset), populated asynchronously for large glyphs to shrink atlas
  // footprint and GPU fragment overdraw without changing rendered pixels.
  int _cropX = 0;
  int _cropY = 0;
  int _cropW;
  int _cropH;
  double _cropLeft = 0.0;
  double _cropTop = 0.0;
  bool _disposed = false;
  bool _cropScheduled = false;

  this
    : _imageBytes = image.width * image.height * 4,
      _cropW = image.width,
      _cropH = image.height;

  /// Active shelf-packed atlas slot for this glyph, or `null` if not packed.
  Flut5GlyphAtlasSlot? get atlasSlot => _atlasSlot;

  void dispose() {
    _disposed = true;
    _atlasSlot = null;
    _keepLastShadow(null, null);
    image.dispose();
    final shadows = _shadows;
    if (shadows == null) return;
    for (final shadow in shadows.values) {
      shadow._dispose();
    }
  }
}

/// One horizontal shelf inside an expanded [Flut5GlyphAtlasPage].
final class _AtlasShelf(
  var int cursorX,
  final int y,
  final int height,
  final int maxX,
);

/// One shelf-packed page of the dynamic glyph atlas.
///
/// Packs single-glyph white rasters with a transparent [gutter] between slots
/// so bilinear sampling never bleeds across neighbours. Owned and disposed by
/// [Flut5TextCache].
class Flut5GlyphAtlasPage() {
  static const int compactExtent = 1024;
  static const int maxExtent = 4096;
  static const int maxGlyphExtent = 512;
  static const int gutter = 2;

  ui.Image? image;
  int width = 0;
  int height = 0;
  int _cursorX = gutter;
  int _cursorY = gutter;
  int _shelfHeight = 0;
  bool _expanded = false;
  final List<_AtlasShelf> _shelves = [];
  int _rightStripY = gutter;
  int _compactDoneY = compactExtent;
  int _bottomStripY = compactExtent + gutter;
  int _maxUsedX = gutter;
  int _maxUsedY = gutter;
  int _usedPixels = 0;
  int _deadPixels = 0;

  /// The slots whose pixels [image] doesn't hold yet.
  final List<Flut5GlyphAtlasSlot> _waitingSlots = [];

  /// The slots whose pixels it does hold. Kept only where a page is drawn
  /// from scratch each time — see [pictureImagesReplay].
  final List<Flut5GlyphAtlasSlot> _drawnSlots = [];

  /// Sprites drawn from their own rasters since [image] was last drawn,
  /// because their slots were waiting — see [Flut5TextCache.commitPageFor].
  int _spritesDrawnAlone = 0;
}

/// Placement of a [Flut5CachedText] inside a [Flut5GlyphAtlasPage].
class Flut5GlyphAtlasSlot(
  final Flut5GlyphAtlasPage _page,
  final double _left,
  final double _top,
  final double _right,
  final double _bottom,

  /// The generation of the atlas it is on. Clearing the atlas starts another,
  /// which ends every slot there was.
  final int _generation, {

  /// The image the slot's pixels come from, and the part of it they are.
  required final ui.Image raster,
  required final double rasterLeft,
  required final double rasterTop,

  /// The size of [raster], which outlives it.
  required final double _rasterWidth,
  required final double _rasterHeight,

  /// How much was cropped off the left and top of the raster, in logical
  /// pixels.
  final double _cropLeft = 0.0,
  final double _cropTop = 0.0,
}) {
  Flut5GlyphAtlasPage get page => _page;
  double get left => _left;
  double get top => _top;
  double get right => _right;
  double get bottom => _bottom;

  bool get isValid => _generation == Flut5TextCache.instance._atlasGeneration;

  /// Whether the page's image holds this slot's pixels. Until it does, the
  /// sprite is drawn from [raster], where the same pixels start at
  /// ([rasterLeft], [rasterTop]).
  bool get isOnPage => _isOnPage;
  bool _isOnPage = false;

  /// Set when [raster] is freed: there is nothing left to put on the page.
  bool _isDead = false;
}

/// Pre-tokenized word-run representation of a string at a fixed font style,
/// independent of `letterSpacing` and `maxWidth`. Lets wrapped-text
/// `letterSpacing` / `maxWidth` animations re-wrap with pure float arithmetic
/// instead of re-splitting strings, decoding runes, and hashing glyph metrics.
class _MeasuredToken(
  final bool isWhitespace,
  final List<String> chars,
  final Float64List advances,
  final Float64List internalKerns,
  final double baseWidth,
) {
  String get firstChar => chars.first;
  String get lastChar => chars.last;
  int get length => chars.length;
}

class _TokenizedSegment(
  final List<_MeasuredToken> tokens,
  final Float64List joinKerns,
);

class _TokenizedText(
  final List<_TokenizedSegment> segments, {
  final bool hasLigatures = false,
}) {
  int _createdFrame = 0;
  bool _usedAgain = false;
}

/// A text raster's shadow silhouette, baked once — see
/// [Flut5TextCache.bakedShadow].
class Flut5ShadowRaster(
  /// The silhouette, white, padded on every side of the raster by [pad].
  final ui.Image image,

  final double _pad,

  /// Logical size of [image], padding included.
  final Size size, {

  /// Pixels of [image] per logical pixel, matching the source glyph raster.
  final double pixelsPerUnit = 1.0,
}) {
  /// Logical pixels added on each side of the raster's draw rect.
  double get pad => _pad;

  late final Rect srcRect = Rect.fromLTWH(
    0,
    0,
    image.width.toDouble(),
    image.height.toDouble(),
  );

  Flut5GlyphAtlasSlot? _atlasSlot;

  int _cropX = 0;
  int _cropY = 0;
  int _cropW;
  int _cropH;
  double _cropLeft = 0.0;
  double _cropTop = 0.0;
  bool _disposed = false;
  bool _cropScheduled = false;

  this : _cropW = image.width, _cropH = image.height;

  /// Atlas slot holding this baked shadow silhouette, or `null` if not packed
  /// (e.g. oversized blur/spread shadow drawn directly via `drawImageRect`).
  Flut5GlyphAtlasSlot? get atlasSlot => _atlasSlot;

  int get bytes => image.width * image.height * 4;

  void _dispose() {
    _disposed = true;
    _atlasSlot = null;
    image.dispose();
  }
}

/// Composite key for cached rasterized text images.
class _TextCacheKey._(
  var String text,
  var double? maxWidth,
  var double? maxHeight,
  var String fontFamily,
  var double fontSize,
  var FontWeight fontWeight,
  var FontStyle fontStyle,
  var double? textLeading,
  var double? letterSpacing,
  var int alignIndex,
  var int paintingStyle,
  var double strokeWidth,
  var String fontVariationKey,
  var int subpixelPhase,
  var double rasterScale,
  var int _hash,
) {
  @pragma('vm:prefer-inline')
  static int _mix(int h, int v) {
    h = 0x1fffffff & (h + v);
    h = 0x1fffffff & (h + ((0x0007ffff & h) << 10));
    return h ^ (h >> 6);
  }

  static int _computeHash(
    String text,
    double? maxWidth,
    double? maxHeight,
    String fontFamily,
    double fontSize,
    FontWeight fontWeight,
    FontStyle fontStyle,
    double? textLeading,
    double? letterSpacing,
    int alignIndex,
    int paintingStyle,
    double strokeWidth,
    String fontVariationKey,
    int subpixelPhase,
    double rasterScale,
  ) {
    var h = _mix(0, text.hashCode);
    h = _mix(h, fontFamily.hashCode);
    h = _mix(h, fontSize.hashCode);
    h = _mix(
      h,
      (fontWeight.value << 8) ^
          (fontStyle.index << 6) ^
          (alignIndex << 3) ^
          (paintingStyle << 2) ^
          subpixelPhase,
    );
    if (strokeWidth != 0.0) h = _mix(h, strokeWidth.hashCode);
    if (rasterScale != 1.0) h = _mix(h, rasterScale.hashCode);
    if (maxWidth != null) h = _mix(h, maxWidth.hashCode ^ 0x1111111);
    if (maxHeight != null) h = _mix(h, maxHeight.hashCode ^ 0x2222222);
    if (textLeading != null) h = _mix(h, textLeading.hashCode ^ 0x3333333);
    if (letterSpacing != null) h = _mix(h, letterSpacing.hashCode ^ 0x4444444);
    if (fontVariationKey.isNotEmpty) h = _mix(h, fontVariationKey.hashCode);
    h = 0x1fffffff & (h + ((0x03ffffff & h) << 3));
    h = h ^ (h >> 11);
    return 0x1fffffff & (h + ((0x00003fff & h) << 15));
  }

  // 0 = fill, 1 = stroke
  /// Creates a mutable instance for reuse as a lookup key.
  _TextCacheKey._mutable()
    : this._(
        '',
        null,
        null,
        '',
        0,
        FontWeight.normal,
        FontStyle.normal,
        null,
        null,
        0,
        0,
        0,
        '',
        0,
        1,
        0,
      );

  /// Sets all fields in place — avoids allocating a new key for lookups.
  void _set(
    String text,
    double? maxWidth,
    double? maxHeight,
    String fontFamily,
    double fontSize,
    FontWeight fontWeight,
    FontStyle fontStyle,
    double? textLeading,
    double? letterSpacing,
    int alignIndex,
    int paintingStyle,
    double strokeWidth,
    String fontVariationKey,
    int subpixelPhase,
    double rasterScale,
  ) {
    this.text = text;
    this.maxWidth = maxWidth;
    this.maxHeight = maxHeight;
    this.fontFamily = fontFamily;
    this.fontSize = fontSize;
    this.fontWeight = fontWeight;
    this.fontStyle = fontStyle;
    this.textLeading = textLeading;
    this.letterSpacing = letterSpacing;
    this.alignIndex = alignIndex;
    this.paintingStyle = paintingStyle;
    this.strokeWidth = strokeWidth;
    this.fontVariationKey = fontVariationKey;
    this.subpixelPhase = subpixelPhase;
    this.rasterScale = rasterScale;
    _hash = _computeHash(
      text,
      maxWidth,
      maxHeight,
      fontFamily,
      fontSize,
      fontWeight,
      fontStyle,
      textLeading,
      letterSpacing,
      alignIndex,
      paintingStyle,
      strokeWidth,
      fontVariationKey,
      subpixelPhase,
      rasterScale,
    );
  }

  /// Creates an immutable copy for map storage.
  _TextCacheKey._from(_TextCacheKey other)
    : this._(
        other.text,
        other.maxWidth,
        other.maxHeight,
        other.fontFamily,
        other.fontSize,
        other.fontWeight,
        other.fontStyle,
        other.textLeading,
        other.letterSpacing,
        other.alignIndex,
        other.paintingStyle,
        other.strokeWidth,
        other.fontVariationKey,
        other.subpixelPhase,
        other.rasterScale,
        other._hash,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _TextCacheKey &&
          _hash == other._hash &&
          text == other.text &&
          fontSize == other.fontSize &&
          subpixelPhase == other.subpixelPhase &&
          paintingStyle == other.paintingStyle &&
          strokeWidth == other.strokeWidth &&
          rasterScale == other.rasterScale &&
          maxWidth == other.maxWidth &&
          maxHeight == other.maxHeight &&
          fontFamily == other.fontFamily &&
          identical(fontWeight, other.fontWeight) &&
          identical(fontStyle, other.fontStyle) &&
          textLeading == other.textLeading &&
          letterSpacing == other.letterSpacing &&
          alignIndex == other.alignIndex &&
          fontVariationKey == other.fontVariationKey;

  @override
  int get hashCode => _hash;
}

/// Singleton LRU cache for rasterized text [ui.Image]s.
///
/// Shared across all Flut5Engine instances. Evaluates text layout exactly
/// once per permutation in white, offloading actual tinting to the GPU later.
///
/// Recency is tracked with a monotonic tick stamped on each entry rather than
/// by map insertion order, so a cache hit is a single hash read with no
/// allocation. Eviction scans for the stalest entries only when the cache
/// overflows (i.e. on misses), keeping the per-frame hit path flat.
///
/// On overflow the cache prefers to *grow* rather than evict (see [autoGrow]):
/// plain LRU falls off a cliff once a sketch's per-frame working set exceeds
/// the cap, because the entry it evicts is the one wanted next. Growth is
/// bounded by [growthLimit] and [maxCacheBytes]; past those, eviction resumes
/// in amortized batches. Both transitions are reported once via
/// [Flut5Console] with the quantization advice that removes the cause.
class Flut5TextCache._() {
  static final Flut5TextCache instance = Flut5TextCache._();

  int _frame = 0;
  int _timeoutFrames = 600;
  bool _trackingFrames = false;

  /// Counts the frames that use text. A sketch may draw less often than
  /// Flutter does, next to another animation for example, so what its text
  /// does from one frame to the next shows in these only.
  int _textFrame = 0;
  bool _usesTextThisFrame = false;

  /// Sliding lifetime in completed, unused Flutter frames. Shared by sketches.
  int get timeoutFrames => _timeoutFrames;
  set timeoutFrames(int frames) {
    if (frames < 1) throw RangeError.range(frames, 1, null, 'frames');
    _timeoutFrames = frames;
  }

  /// Hooks the shared cache into the existing frame loop exactly once.
  /// Does not request frames or keep the app animating when it is idle.
  void trackFrames() {
    if (_trackingFrames) return;
    _trackingFrames = true;
    SchedulerBinding.instance.addPersistentFrameCallback((_) {
      SchedulerBinding.instance.addPostFrameCallback((_) => finishFrame());
    });
  }

  void _syncCacheFrames(int frame) {
    _cache.syncFrame(frame);
    _pairCache.syncFrame(frame);
    _widthCache.syncFrame(frame);
    _lineHeightCache.syncFrame(frame);
    _ascentDescentCache.syncFrame(frame);
    _blockCache.syncFrame(frame);
    _layoutCache.syncFrame(frame);
    _tokenCache.syncFrame(frame);
    _charStrings.syncFrame(frame);
  }

  /// Internal end-of-frame maintenance, also usable by offscreen renderers.
  /// Expire after all canvases have used their textures, then start a new age.
  void finishFrame() {
    _freeDroppedRasters();
    _followPixelRatio();
    if (_usesTextThisFrame) _finishTextFrame();
    _cache.expire(_timeoutFrames);
    _layoutCache.expire(_timeoutFrames);
    _tokenCache.expire(_timeoutFrames);
    _pairCache.expire(_timeoutFrames);
    _widthCache.expire(_timeoutFrames);
    _lineHeightCache.expire(_timeoutFrames);
    _blockCache.expire(_timeoutFrames);
    _ascentDescentCache.expire(_timeoutFrames);
    _charStrings.expire(_timeoutFrames);
    _dropFontsOutOfUse();
    if (_cache.isEmpty && _atlasPages.isNotEmpty) {
      _clearAtlas();
    } else if (_atlasNeedsCompaction) {
      _atlasNeedsCompaction = false;
      _clearAtlas();
    } else if (_atlasNeedsCropCompaction &&
        ((_cropQueueHead >= _cropQueue.length && _cropInFlight == 0) ||
            (_atlasPages.length > 1 && _croppedSinceCompaction >= 64))) {
      _atlasNeedsCropCompaction = false;
      _clearAtlas();
    }
    _growAtlasIfItFilled();
    // The mutable lookup key is scratch space, not a cache entry. Do not let
    // it retain the last measured string after all actual entries expire.
    _lookupKey.text = '';
    _lookupKey.fontFamily = '';
    _frame++;
    _syncCacheFrames(_frame);
  }

  /// Draws the conclusions from what text this frame used.
  void _finishTextFrame() {
    _dropLayoutsNeverUsedAgain();
    _dropTokensNeverUsedAgain();
    _recentStyles.expire(_styleMemoryFrames);
    _framesWithNewStyles = _newStyleThisFrame ? _framesWithNewStyles + 1 : 0;
    _newStyleThisFrame = false;
    _usesTextThisFrame = false;
    _textFrame++;
    _recentStyles.syncFrame(_textFrame);
  }

  /// Counts all entry categories without refreshing their lifetime.
  @visibleForTesting
  Map<String, int> get debugEntryCounts => {
    'textures': _cache.length,
    'layouts': _layoutCache.length,
    'kerning': _pairCache.length,
    'widths': _widthCache.length,
    'lineHeights': _lineHeightCache.length,
    'ascentDescent': _ascentDescentCache.length,
    'characters': _charStrings.length,
  };

  int _maxCacheSize = 1024;

  /// Current max cached textures before LRU eviction.
  ///
  /// This is a *soft* cap: while [autoGrow] is on it doubles on overflow (up
  /// to [growthLimit] / [maxCacheBytes]) rather than evicting, because LRU is
  /// pessimal when a sketch cycles through more unique entries than the cache
  /// holds — the entry evicted is precisely the one needed next.
  ///
  /// Setting it re-bases growth at [value] and re-arms the one-time overflow
  /// warnings so a later breach of the new limit is reported again.
  int get maxCacheSize => _maxCacheSize;
  set maxCacheSize(int value) {
    _maxCacheSize = value;
    _textureLimitWarned = false;
    _textureGrowthStopWarned = false;
  }

  /// Hard ceiling on how far [maxCacheSize] may auto-grow. Past this the
  /// cache reverts to LRU eviction. Guards against the pathological case of
  /// unbounded unique keys (e.g. an un-quantized animated `textSize`), and
  /// keeps the eviction sort bounded.
  int growthLimit = 16384;

  /// Memory budget for the texture cache, in bytes. Bounds both auto-growth
  /// and residency: entries are evicted once [cacheBytes] exceeds it, even if
  /// the cache is under [maxCacheSize].
  ///
  /// A count alone is a poor proxy for GPU cost — one 300px headline texture
  /// can outweigh a thousand 12px glyphs — so this is the limit that actually
  /// protects memory. Defaults to 128 MB.
  int maxCacheBytes = 128 << 20;

  /// Whether the texture and layout caches double their cap on overflow
  /// instead of immediately evicting. Set `false` for a hard, predictable cap
  /// (e.g. on a memory-constrained target).
  bool autoGrow = true;

  int _cacheBytes = 0;

  /// Total decoded size of all cached textures, in bytes.
  int get cacheBytes => _cacheBytes;

  /// Number of textures currently cached.
  int get cacheLength => _cache.length;

  /// Sampling quality used when the render items blit cached glyph textures
  /// onto the canvas. Global — shared across every Flut5Engine.
  ///
  /// [FilterQuality.low] (default) is bilinear: keeps rotated or scaled text
  /// smooth. [FilterQuality.none] is nearest-neighbor — crisper for
  /// pixel-aligned, unrotated text but aliases ("jitters") under rotation.
  /// The text render items and the text-shadow tint paint read this value.
  FilterQuality textBlitQuality = FilterQuality.low;

  int _maxLayoutCacheSize = 1024;

  /// Current max cached [Flut5TextLayout]s before LRU eviction. Layouts hold
  /// only strings and doubles (no GPU textures), so entries are cheap.
  ///
  /// Defaults to the same count as [maxCacheSize]: a layout entry exists per
  /// unique text/style tuple just like textures do, and a smaller layout cap
  /// would start thrashing before the texture cache does. Auto-grows under
  /// the same [autoGrow] policy, bounded by [layoutGrowthLimit].
  ///
  /// Setting it re-arms the one-time overflow warnings so a later breach of
  /// the new limit is reported again.
  int get maxLayoutCacheSize => _maxLayoutCacheSize;
  set maxLayoutCacheSize(int value) {
    _maxLayoutCacheSize = value;
    _layoutLimitWarned = false;
    _layoutGrowthStopWarned = false;
  }

  /// Hard ceiling on how far [maxLayoutCacheSize] may auto-grow.
  int layoutGrowthLimit = 16384;

  /// Number of layouts currently cached.
  int get layoutCacheLength => _layoutCache.length;

  /// Number of pre-tokenized string entries currently cached. Test-only.
  @visibleForTesting
  int get debugTokenCacheLength => _tokenCache.length;

  /// One-time flags for the cache-overflow warnings. Overflow can happen
  /// thousands of times per frame while thrashing, so each cache warns once
  /// per breach — re-armed when its cap is set or the cache cleared.
  /// `_*GrowthStopWarned` latches the louder message emitted when auto-growth
  /// has run out of room and true LRU eviction begins.
  bool _textureLimitWarned = false;
  bool _layoutLimitWarned = false;
  bool _textureGrowthStopWarned = false;
  bool _layoutGrowthStopWarned = false;

  late final _cache = Flut5ExpiringCache<_TextCacheKey, Flut5CachedText>(
    null,
    onExpire: _releaseTexture,
  );

  /// Counts the room [slot] takes as wasted: its raster is about to go.
  void _markDeadSlot(Flut5GlyphAtlasSlot? slot) {
    if (slot == null) return;
    slot._isDead = true;
    if (slot._generation == _atlasGeneration) {
      final page = slot._page;
      page._deadPixels +=
          ((slot._right - slot._left) * (slot._bottom - slot._top)).round();
      if (page._usedPixels > 0 && page._deadPixels * 2 > page._usedPixels) {
        _atlasNeedsCompaction = true;
      }
    }
  }

  /// Frees a texture already taken out of [_cache].
  void _releaseTexture(Flut5CachedText removed) {
    _cacheBytes -= removed.bytes;
    removed._hasLeftCache = true;
    if (pictureImagesReplay) {
      // Its page may have to be drawn from scratch once more this frame.
      _droppedTexts.add(removed);
    } else {
      _freeTexture(removed);
    }
  }

  void _freeTexture(Flut5CachedText dropped) {
    _markDeadSlot(dropped._atlasSlot);
    final shadows = dropped._shadows;
    if (shadows != null) {
      for (final shadow in shadows.values) {
        _markDeadSlot(shadow._atlasSlot);
      }
    }
    dropped.dispose();
  }

  // Rasters out of the cache that sprites queued for drawing may still need.
  // Freed when the frame ends.
  final List<Flut5CachedText> _droppedTexts = [];
  final List<Flut5ShadowRaster> _droppedShadows = [];

  void _freeDroppedRasters() {
    if (_droppedTexts.isNotEmpty) {
      _droppedTexts.forEach(_freeTexture);
      _droppedTexts.clear();
    }
    if (_droppedShadows.isNotEmpty) {
      for (final shadow in _droppedShadows) {
        _markDeadSlot(shadow._atlasSlot);
        shadow._dispose();
      }
      _droppedShadows.clear();
    }
  }

  // ── Shelf-packed dynamic glyph atlas ──────────────────────────────────
  //
  // Layers GPU batching under the existing per-glyph texture cache so
  // `textDynamic` can blit hundreds of glyphs in a single `Canvas.drawRawAtlas`
  // call while keeping `cacheLength`, `cacheBytes`, `resolvedGlyphs`, and
  // timeout expiration unchanged.
  //
  // Pages are only ever cleared between frames, never during a draw: a
  // glyph that doesn't fit is drawn on its own, and the page limit grows for
  // the next frame.
  static const int _firstAtlasPageLimit = 4;
  static const int _atlasPageBytes =
      Flut5GlyphAtlasPage.maxExtent * Flut5GlyphAtlasPage.maxExtent * 4;
  static const int _framesBetweenAtlasRebuilds = 120;

  /// Page pixels that take as long to redraw as one sprite drawn in a call
  /// of its own. On CanvasKit, where a new page image is read back from the
  /// GPU, a million pixels take around 4 ms and a call around 4 µs.
  static const int _pagePixelsPerSprite = 1024;
  static final Paint _atlasCopyPaint = Paint()
    ..blendMode = BlendMode.src
    ..filterQuality = FilterQuality.none;

  final List<Flut5GlyphAtlasPage> _atlasPages = [];
  int _atlasGeneration = 0;
  bool _atlasNeedsCompaction = false;
  int _atlasPageLimit = _firstAtlasPageLimit;
  bool _atlasFilledThisFrame = false;
  bool _atlasLimitWarned = false;
  int _lastAtlasRebuildFrame = 0;

  static const int _tightCropMinPixels = 8192;

  /// [_tightCropMinPixels] as the size in memory.
  static const int _croppedBytes = _tightCropMinPixels * 4;
  static const int _maxConcurrentCrops = kIsWasm ? 8 : 64;
  final List<Object> _cropQueue = [];
  int _cropQueueHead = 0;
  int _cropInFlight = 0;
  int _cropRunId = 0;
  bool _atlasNeedsCropCompaction = false;
  int _croppedSinceCompaction = 0;

  /// Number of live pages currently allocated in the glyph atlas.
  int get atlasPageCount => _atlasPages.length;

  /// How many pages [maxCacheBytes] allows the atlas.
  int get _atlasPageCeiling =>
      math.max(_firstAtlasPageLimit, maxCacheBytes ~/ _atlasPageBytes);

  /// After a frame with glyphs that didn't fit: more pages, or at the ceiling
  /// a periodic rebuild so the pages hold what is in use now.
  void _growAtlasIfItFilled() {
    if (!_atlasFilledThisFrame) return;
    _atlasFilledThisFrame = false;
    final ceiling = _atlasPageCeiling;
    if (_atlasPageLimit < ceiling) {
      _atlasPageLimit = math.min(_atlasPageLimit * 2, ceiling);
      return;
    }
    if (!_atlasLimitWarned) {
      _atlasLimitWarned = true;
      Flut5Console.printLater(
        'text glyph atlas is full at $ceiling pages, so some glyphs draw one '
        'at a time. $_quantizeAdvice',
      );
    }
    if (_frame - _lastAtlasRebuildFrame >= _framesBetweenAtlasRebuilds) {
      _lastAtlasRebuildFrame = _frame;
      _clearAtlas();
    }
  }

  /// The device pixel ratio the currently cached glyph rasters and atlas pages
  /// were rasterized at.
  double get pixelRatio => _cachedPixelRatio ??= _viewPixelRatio() ?? 1.0;

  /// Drops every page; glyphs are packed again as they are next drawn.
  /// Pictures already recorded hold on to the images they draw.
  void _clearAtlas() {
    for (final page in _atlasPages) {
      page.image?.dispose();
      page.image = null;
      page._waitingSlots.clear();
      page._drawnSlots.clear();
    }
    _atlasPages.clear();
    _atlasNeedsCompaction = false;
    _croppedSinceCompaction = 0;
    _atlasGeneration++;
  }

  void _enqueueTightCropGlyph(Flut5CachedText glyph) {
    if (glyph._cropScheduled || glyph._disposed) return;
    if (glyph.image.width * glyph.image.height < _tightCropMinPixels) return;
    glyph._cropScheduled = true;
    _cropQueue.add(glyph);
    _drainCropQueue();
  }

  void _enqueueTightCropShadow(Flut5ShadowRaster shadow) {
    if (shadow._cropScheduled || shadow._disposed) return;
    if (shadow.image.width * shadow.image.height < _tightCropMinPixels) return;
    shadow._cropScheduled = true;
    _cropQueue.add(shadow);
    _drainCropQueue();
  }

  void _drainCropQueue() {
    while (_cropInFlight < _maxConcurrentCrops &&
        _cropQueueHead < _cropQueue.length) {
      final target = _cropQueue[_cropQueueHead++];
      if (_cropQueueHead >= _cropQueue.length) {
        _cropQueue.clear();
        _cropQueueHead = 0;
      }
      final ui.Image image;
      final double ppu;
      if (target is Flut5CachedText) {
        if (target._disposed) continue;
        image = target.image;
        ppu = target.pixelsPerUnit;
      } else if (target is Flut5ShadowRaster) {
        if (target._disposed) continue;
        image = target.image;
        ppu = target.pixelsPerUnit;
      } else {
        continue;
      }
      final w = image.width;
      final h = image.height;
      final runId = _cropRunId;
      _cropInFlight++;
      image
          .toByteData(format: ui.ImageByteFormat.rawRgba)
          .then((data) {
            if (runId == _cropRunId && _cropInFlight > 0) _cropInFlight--;
            if (data != null) _applyTightCrop(target, data, w, h, ppu);
            if (runId == _cropRunId) _drainCropQueue();
          })
          .catchError((Object _) {
            if (runId == _cropRunId) {
              if (_cropInFlight > 0) _cropInFlight--;
              _drainCropQueue();
            }
          });
    }
  }

  void _applyTightCrop(Object target, ByteData data, int w, int h, double ppu) {
    if (target is Flut5CachedText && target._disposed) return;
    if (target is Flut5ShadowRaster && target._disposed) return;
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    if (bytes.length < w * h * 4) return;
    var minX = w;
    var minY = h;
    var maxX = -1;
    var maxY = -1;
    final stride = w * 4;
    for (var y = 0; y < h; y++) {
      final rowBase = y * stride + 3;
      for (var x = 0; x < w; x++) {
        if (bytes[rowBase + (x << 2)] != 0) {
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }
      }
    }
    final int x0;
    final int y0;
    final int cw;
    final int ch;
    if (maxX < 0) {
      x0 = 0;
      y0 = 0;
      cw = 1;
      ch = 1;
    } else {
      x0 = minX > 0 ? minX - 1 : 0;
      y0 = minY > 0 ? minY - 1 : 0;
      final x1 = maxX + 2 < w ? maxX + 2 : w;
      final y1 = maxY + 2 < h ? maxY + 2 : h;
      cw = x1 - x0;
      ch = y1 - y0;
    }
    if (cw * ch * 4 > w * h * 3) return;
    final cropLeft = x0 / ppu;
    final cropTop = y0 / ppu;
    if (target is Flut5CachedText) {
      target._cropX = x0;
      target._cropY = y0;
      target._cropW = cw;
      target._cropH = ch;
      target._cropLeft = cropLeft;
      target._cropTop = cropTop;
      final slot = target._atlasSlot;
      if (slot != null && slot.isValid) {
        _atlasNeedsCropCompaction = true;
        _croppedSinceCompaction++;
      }
    } else if (target is Flut5ShadowRaster) {
      target._cropX = x0;
      target._cropY = y0;
      target._cropW = cw;
      target._cropH = ch;
      target._cropLeft = cropLeft;
      target._cropTop = cropTop;
      final slot = target._atlasSlot;
      if (slot != null && slot.isValid) {
        _atlasNeedsCropCompaction = true;
        _croppedSinceCompaction++;
      }
    }
  }

  /// The atlas slot of [glyph], reserving one if it has none; `null` when it
  /// is too big for a page or every page is full, and draws on its own.
  ///
  /// The slot's pixels land on the page when the page is next redrawn
  /// ([commitPageFor]), together with those of every other new glyph.
  Flut5GlyphAtlasSlot? atlasSlotFor(Flut5CachedText glyph) {
    final slot = glyph._atlasSlot;
    if (slot != null && slot.isValid) return slot;
    _enqueueTightCropGlyph(glyph);
    final w = glyph._cropW;
    final h = glyph._cropH;
    if (w > Flut5GlyphAtlasPage.maxGlyphExtent ||
        h > Flut5GlyphAtlasPage.maxGlyphExtent) {
      return glyph._atlasSlot = null;
    }
    return glyph._atlasSlot = _reserveAtlasSlot(
      glyph.image,
      w,
      h,
      rasterLeft: glyph._cropX,
      rasterTop: glyph._cropY,
      cropLeft: glyph._cropLeft,
      cropTop: glyph._cropTop,
    );
  }

  /// [atlasSlotFor], for a baked shadow silhouette.
  Flut5GlyphAtlasSlot? atlasSlotForShadow(Flut5ShadowRaster shadow) {
    final slot = shadow._atlasSlot;
    if (slot != null && slot.isValid) return slot;
    _enqueueTightCropShadow(shadow);
    final w = shadow._cropW;
    final h = shadow._cropH;
    if (w > Flut5GlyphAtlasPage.maxGlyphExtent ||
        h > Flut5GlyphAtlasPage.maxGlyphExtent) {
      return shadow._atlasSlot = null;
    }
    return shadow._atlasSlot = _reserveAtlasSlot(
      shadow.image,
      w,
      h,
      rasterLeft: shadow._cropX,
      rasterTop: shadow._cropY,
      cropLeft: shadow._cropLeft,
      cropTop: shadow._cropTop,
    );
  }

  /// Redraws [page] with its waiting slots if that is worth it for
  /// [waitingSprites] more sprites, which otherwise are drawn one by one from
  /// their own rasters. Returns whether the page's image now holds every slot.
  ///
  /// Redrawing a page costs by its size, whatever was added to it, and a
  /// sprite drawn alone costs a call. So the page is redrawn once the calls
  /// made since the last time add up to as much. Text that keeps bringing in
  /// a few new glyphs, or draws them between other shapes, then doesn't
  /// redraw whole pages several times a frame.
  bool commitPageFor(Flut5GlyphAtlasPage page, int waitingSprites) {
    if (page._waitingSlots.isEmpty) return true;
    page._spritesDrawnAlone += waitingSprites;
    final (width, height) = _extentOf(page);
    if (page._spritesDrawnAlone * _pagePixelsPerSprite < width * height) {
      return false;
    }
    _commitAtlasPage(page);
    return true;
  }

  void _commitWaitingSlots() {
    for (var i = 0; i < _atlasPages.length; i++) {
      final page = _atlasPages[i];
      if (page._waitingSlots.isNotEmpty) _commitAtlasPage(page);
    }
  }

  /// The size [page]'s image takes to hold everything reserved on it.
  static (int, int) _extentOf(Flut5GlyphAtlasPage page) => (
    _nextAtlasExtent(math.max(page._maxUsedX, page.width)),
    _nextAtlasExtent(math.max(page._maxUsedY, page.height)),
  );

  static int _nextAtlasExtent(int minSize) {
    int size = 256;
    while (size < minSize && size < Flut5GlyphAtlasPage.maxExtent) {
      size <<= 1;
    }
    return size > Flut5GlyphAtlasPage.maxExtent
        ? Flut5GlyphAtlasPage.maxExtent
        : size;
  }

  static (int, int)? _tryPlaceExpanded(Flut5GlyphAtlasPage page, int w, int h) {
    const compactExtent = Flut5GlyphAtlasPage.compactExtent;
    const maxExtent = Flut5GlyphAtlasPage.maxExtent;
    const gutter = Flut5GlyphAtlasPage.gutter;

    final shelves = page._shelves;
    final maxBand = h + 16;
    _AtlasShelf? best;
    for (var i = 0; i < shelves.length; i++) {
      final shelf = shelves[i];
      if (shelf.cursorX + w + gutter <= shelf.maxX &&
          h <= shelf.height &&
          shelf.height <= maxBand &&
          (best == null || shelf.height < best.height)) {
        best = shelf;
      }
    }
    if (best != null) {
      final left = best.cursorX;
      best.cursorX = left + w + gutter;
      return (left, best.y);
    }

    // 8px height bucket so same-font glyphs differing by a few pixels share
    // one shelf without letting shorter glyphs hijack tall shelves.
    final shelfH = (h + 7) & ~7;
    if (page._rightStripY + shelfH + gutter <= page._compactDoneY &&
        compactExtent + gutter + w + gutter <= maxExtent) {
      final left = compactExtent + gutter;
      final top = page._rightStripY;
      shelves.add(_AtlasShelf(left + w + gutter, top, shelfH, maxExtent));
      page._rightStripY = top + shelfH + gutter;
      return (left, top);
    }
    if (page._bottomStripY + shelfH + gutter <= maxExtent &&
        gutter + w + gutter <= maxExtent) {
      final left = gutter;
      final top = page._bottomStripY;
      shelves.add(_AtlasShelf(left + w + gutter, top, shelfH, maxExtent));
      page._bottomStripY = top + shelfH + gutter;
      return (left, top);
    }

    // Fallback: backfill any existing shelf that fits height h before opening
    // a second atlas page.
    _AtlasShelf? loose;
    for (var i = 0; i < shelves.length; i++) {
      final shelf = shelves[i];
      if (shelf.cursorX + w + gutter <= shelf.maxX &&
          h <= shelf.height &&
          (loose == null || shelf.height < loose.height)) {
        loose = shelf;
      }
    }
    if (loose != null) {
      final left = loose.cursorX;
      loose.cursorX = left + w + gutter;
      return (left, loose.y);
    }
    return null;
  }

  Flut5GlyphAtlasSlot? _reserveAtlasSlot(
    ui.Image raster,
    int w,
    int h, {
    required int rasterLeft,
    required int rasterTop,
    required double cropLeft,
    required double cropTop,
  }) {
    const compactExtent = Flut5GlyphAtlasPage.compactExtent;
    const gutter = Flut5GlyphAtlasPage.gutter;

    Flut5GlyphAtlasPage page;
    if (_atlasPages.isEmpty) {
      page = Flut5GlyphAtlasPage();
      _atlasPages.add(page);
    } else {
      page = _atlasPages.last;
    }

    int left = 0;
    int top = 0;
    var placed = false;

    if (!page._expanded) {
      if (page._cursorX + w + gutter > compactExtent) {
        page._cursorX = gutter;
        page._cursorY += page._shelfHeight + gutter;
        page._shelfHeight = 0;
      }
      if (page._cursorY + h + gutter <= compactExtent) {
        left = page._cursorX;
        top = page._cursorY;
        page._cursorX = left + w + gutter;
        if (h > page._shelfHeight) page._shelfHeight = h;
        placed = true;
      } else {
        final compactDoneY = page._cursorY + page._shelfHeight + gutter;
        page._compactDoneY = compactDoneY < compactExtent
            ? compactDoneY
            : compactExtent;
        page._bottomStripY = page._compactDoneY;
        page._expanded = true;
      }
    }

    if (!placed) {
      // Scan existing expanded pages (oldest first) to backfill before opening
      // another page, keeping single-page locality whenever possible.
      for (var i = 0; i < _atlasPages.length; i++) {
        final candidate = _atlasPages[i];
        if (!candidate._expanded) continue;
        final pos = _tryPlaceExpanded(candidate, w, h);
        if (pos != null) {
          page = candidate;
          left = pos.$1;
          top = pos.$2;
          placed = true;
          break;
        }
      }
    }

    if (!placed) {
      if (_atlasPages.length >= _atlasPageLimit) {
        _atlasFilledThisFrame = true;
        return null;
      }
      page = Flut5GlyphAtlasPage()
        .._expanded = true
        .._compactDoneY = gutter
        .._rightStripY = gutter
        .._bottomStripY = gutter;
      _atlasPages.add(page);
      final pos = _tryPlaceExpanded(page, w, h);
      if (pos == null) return null;
      left = pos.$1;
      top = pos.$2;
    }

    final right = left + w;
    final bottom = top + h;
    if (right + gutter > page._maxUsedX) page._maxUsedX = right + gutter;
    if (bottom + gutter > page._maxUsedY) page._maxUsedY = bottom + gutter;
    page._usedPixels += w * h;

    final slot = Flut5GlyphAtlasSlot(
      page,
      left.toDouble(),
      top.toDouble(),
      right.toDouble(),
      bottom.toDouble(),
      _atlasGeneration,
      raster: raster,
      rasterLeft: rasterLeft.toDouble(),
      rasterTop: rasterTop.toDouble(),
      rasterWidth: raster.width.toDouble(),
      rasterHeight: raster.height.toDouble(),
      cropLeft: cropLeft,
      cropTop: cropTop,
    );
    page._waitingSlots.add(slot);
    return slot;
  }

  /// Draws [page]'s image again with its waiting slots added.
  void _commitAtlasPage(Flut5GlyphAtlasPage page) {
    final (width, height) = _extentOf(page);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );
    final previous = page.image;
    if (pictureImagesReplay) {
      page._drawnSlots.removeWhere((slot) => slot._isDead);
      _drawSlots(canvas, page._drawnSlots);
      page._drawnSlots.addAll(page._waitingSlots);
    } else if (previous != null) {
      canvas.drawImage(previous, Offset.zero, _atlasCopyPaint);
    }
    _drawSlots(canvas, page._waitingSlots);
    final picture = recorder.endRecording();
    page.image = Flut5PictureImages.make(picture, width, height);
    picture.dispose();
    // Pictures already recorded hold on to the image they draw.
    previous?.dispose();
    page.width = width;
    page.height = height;
    page._waitingSlots.clear();
    page._spritesDrawnAlone = 0;
  }

  static void _drawSlots(Canvas canvas, List<Flut5GlyphAtlasSlot> slots) {
    for (final slot in slots) {
      if (slot._isDead) continue;
      final width = slot._right - slot._left;
      final height = slot._bottom - slot._top;
      canvas.drawImageRect(
        slot.raster,
        Rect.fromLTWH(slot.rasterLeft, slot.rasterTop, width, height),
        Rect.fromLTWH(slot._left, slot._top, width, height),
        _atlasCopyPaint,
      );
      slot._isOnPage = true;
    }
  }

  /// How many subpixel positions a glyph is rasterized for, along x. Text
  /// engines place glyphs on quarters of a device pixel, so a raster for
  /// each lands exactly where the engine's own glyph would.
  static const int subpixelPhases = 4;

  /// The rasters [line] keeps for one pass at one density.
  _LineRasters _rastersOf(
    Flut5TextLine line,
    int paintingStyle,
    double strokeWidth,
    double rasterScale,
  ) {
    final isFill = paintingStyle == 0;
    final kept = isFill ? line._fillRasters : line._strokeRasters;
    if (kept != null &&
        kept._rasterScale == rasterScale &&
        (isFill || kept._strokeWidth == strokeWidth)) {
      return kept;
    }
    final fresh = _LineRasters(line._glyphs.length, strokeWidth, rasterScale);
    if (isFill) {
      line._fillRasters = fresh;
    } else {
      line._strokeRasters = fresh;
    }
    return fresh;
  }

  @pragma('vm:prefer-inline')
  void _countUse(Flut5CachedText raster) {
    raster._lastUsedTick = ++_accessTick;
    if (raster._usedFrame == _frame) return;
    raster._usedFrame = _frame;
    _cache.touch(raster._entry!);
  }

  /// The raster of [glyph] on its own, as [getOrCreate] makes it.
  Flut5CachedText _rasterOf(
    String glyph,
    Flut5GlyphFont font,
    int paintingStyle,
    double strokeWidth,
    int phase,
    double rasterScale,
  ) => getOrCreate(
    text: glyph,
    fontFamily: font.family,
    fontSize: font.size,
    fontWeight: font.weight,
    fontStyle: font.style,
    textLeading: null,
    align: TextAlign.left,
    paintingStyle: paintingStyle,
    strokeWidth: strokeWidth,
    fontVariations: font.variations,
    fontVariationKey: font.variationKey,
    subpixelPhase: phase,
    rasterScale: rasterScale,
  );

  /// The raster of glyph [index] of [line] for [phase] and [rasterScale],
  /// counted as used. Kept with the line, so a glyph drawn again costs no
  /// key hash.
  Flut5CachedText lineGlyph(
    Flut5TextLine line,
    int index,
    Flut5GlyphFont font,
    int paintingStyle,
    double strokeWidth,
    int phase,
    double rasterScale,
  ) {
    final rasters = _rastersOf(
      line,
      paintingStyle,
      strokeWidth,
      rasterScale,
    )._rasters;
    final place = index * subpixelPhases + phase;
    final kept = rasters[place];
    if (kept != null && !kept._hasLeftCache) {
      _countUse(kept);
      return kept;
    }
    return rasters[place] = _rasterOf(
      line._glyphs[index],
      font,
      paintingStyle,
      strokeWidth,
      phase,
      rasterScale,
    );
  }

  /// The rasters [line] last drew for the fill pass ([paintingStyle] `0`) or
  /// the stroke pass at [strokeWidth], each counted as used. `null` when it
  /// hasn't drawn that pass, or one of them has left the cache since.
  @visibleForTesting
  List<Flut5CachedText>? resolvedGlyphs(
    Flut5TextLine line,
    int paintingStyle,
    double strokeWidth,
  ) {
    final kept = paintingStyle == 0 ? line._fillRasters : line._strokeRasters;
    if (kept == null) return null;
    if (paintingStyle != 0 && kept._strokeWidth != strokeWidth) return null;
    final rasters = <Flut5CachedText>[];
    for (var i = 0; i < line.glyphs.length; i++) {
      Flut5CachedText? last;
      for (var phase = 0; phase < subpixelPhases; phase++) {
        final raster = kept._rasters[i * subpixelPhases + phase];
        if (raster == null) continue;
        if (last == null || raster._lastUsedTick > last._lastUsedTick) {
          last = raster;
        }
      }
      if (last == null || last._hasLeftCache) return null;
      _countUse(last);
      rasters.add(last);
    }
    return rasters;
  }

  // ── Glyph density and native drawing ─────────────────────────────────

  /// A glyph is rasterized for at most this many device pixels of font size
  /// because of `scale()`; past it, text is drawn natively.
  static const double _largestScaledFontPixels = 512;
  static const double _smallestRasterScale = 1 / 16;

  /// The density, relative to the display's, to rasterize text of [fontSize]
  /// drawn at [scale], so its pixels land 1:1 on the device. In steps of
  /// 1/1024, so rounding noise from a rotating transform doesn't make a new
  /// raster every frame.
  double rasterScaleFor(double fontSize, double scale) {
    if (!scale.isFinite || scale <= 0) return 1;
    var bounded = scale;
    final devicePixels = fontSize * pixelRatio;
    if (devicePixels > 0) {
      final largest = math.max(1.0, _largestScaledFontPixels / devicePixels);
      if (bounded > largest) bounded = largest;
    }
    if (bounded < _smallestRasterScale) bounded = _smallestRasterScale;
    return (bounded * 1024).roundToDouble() / 1024;
  }

  /// [rasterScaleFor] the size of [font], worked out once a frame while
  /// [scale] stays the same.
  double rasterScaleOf(Flut5GlyphFont font, double scale) {
    if (font._scaledFrame == _frame && font._askedScale == scale) {
      return font._rasterScale;
    }
    font
      .._scaledFrame = _frame
      .._askedScale = scale;
    return font._rasterScale = rasterScaleFor(font.size, scale);
  }

  // Sizes that animate make every glyph a new raster, every frame, to be
  // used once. So a sketch that keeps introducing new styles frame after
  // frame has its new ones drawn natively; a style is cached once it has
  // been drawn in an earlier frame too.
  static const int _styleMemoryFrames = 8;
  static const int _framesToCallItAnimated = 3;
  int _framesWithNewStyles = 0;
  bool _newStyleThisFrame = false;

  /// The first frame with text that drew each style: a font, pass, stroke
  /// width and density.
  final Flut5ExpiringCache<(Flut5GlyphFont, int, double, double), int>
  _recentStyles = Flut5ExpiringCache(null);

  /// Whether the sketch has been bringing in new text styles frame after
  /// frame, as a size that animates does.
  bool get stylesAreAnimating =>
      _framesWithNewStyles >= _framesToCallItAnimated;

  /// Whether text in this style should skip the glyph cache and be drawn
  /// natively: because it is too large for a raster at [requestedScale], or
  /// because the sketch's text sizes are animating and this one is new.
  bool drawsNatively(
    Flut5GlyphFont font,
    int paintingStyle,
    double strokeWidth,
    double rasterScale,
    double requestedScale,
  ) {
    if (requestedScale > rasterScale * 1.001) return true;
    // An answer can't change until the frame ends.
    final last = paintingStyle == 0 ? font._fillAnswer : font._strokeAnswer;
    if (last._frame == _frame &&
        last._rasterScale == rasterScale &&
        last._strokeWidth == strokeWidth) {
      return last._isNative;
    }
    final style = (font, paintingStyle, strokeWidth, rasterScale);
    final animated = stylesAreAnimating;
    final firstFrame = _recentStyles[style];
    final bool isNative;
    if (firstFrame == null) {
      _recentStyles[style] = _textFrame;
      _newStyleThisFrame = true;
      isNative = animated;
    } else {
      isNative = animated && firstFrame == _textFrame;
    }
    last
      .._frame = _frame
      .._strokeWidth = strokeWidth
      .._rasterScale = rasterScale;
    return last._isNative = isNative;
  }

  // ── Fonts ─────────────────────────────────────────────────────────────
  //
  // A hash table of chains, hashed by size and weight alone: hashing a whole
  // style for every `text()` call costs more than the rest of the call.

  static const int _fontChainCount = 256;

  /// Past this many fonts, the ones out of use are let go of every frame. A
  /// size that animates makes a new one each time.
  static const int _fontsKeptAnyway = 512;

  final List<Flut5GlyphFont?> _fontChains = List.filled(_fontChainCount, null);
  int _fontCount = 0;

  /// The font object of a style: the same one for as long as it is in use.
  Flut5GlyphFont fontFor(
    String family,
    double size,
    FontWeight weight,
    FontStyle style,
    List<FontVariation>? variations,
    String variationKey,
  ) {
    _usesTextThisFrame = true;
    final chain = _fontChainOf(size, weight);
    for (var font = _fontChains[chain]; font != null; font = font._next) {
      if (font.size == size &&
          identical(font.weight, weight) &&
          identical(font.style, style) &&
          font.family == family &&
          font.variationKey == variationKey) {
        font._usedFrame = _frame;
        return font;
      }
    }
    _fontCount++;
    return _fontChains[chain] =
        Flut5GlyphFont._(family, size, weight, style, variations, variationKey)
          .._next = _fontChains[chain]
          .._usedFrame = _frame;
  }

  /// Whether [font] has been asked for this frame and is still the object
  /// [fontFor] would return. Who keeps one asks for it again once a frame.
  bool isInUse(Flut5GlyphFont font) => font._usedFrame == _frame;

  static int _fontChainOf(double size, FontWeight weight) {
    if (!size.isFinite) return 0;
    final sixteenths = (size * 16).toInt();
    return (sixteenths ^ (sixteenths >> 4) ^ weight.value) &
        (_fontChainCount - 1);
  }

  /// Once there are many fonts, lets go of those no recent frame has used.
  void _dropFontsOutOfUse() {
    if (_fontCount <= _fontsKeptAnyway) return;
    for (var chain = 0; chain < _fontChainCount; chain++) {
      var font = _fontChains[chain];
      Flut5GlyphFont? kept;
      while (font != null) {
        final next = font._next;
        if (font._usedFrame > _frame - _styleMemoryFrames) {
          font._next = kept;
          kept = font;
        } else {
          font._forget();
          _fontCount--;
        }
        font = next;
      }
      _fontChains[chain] = kept;
    }
  }

  void _dropFonts() {
    for (var chain = 0; chain < _fontChainCount; chain++) {
      var font = _fontChains[chain];
      while (font != null) {
        final next = font._next;
        font._forget();
        font = next;
      }
      _fontChains[chain] = null;
    }
    _fontCount = 0;
  }

  /// Monotonic access counter used to stamp entries for LRU eviction.
  int _accessTick = 0;

  /// Reusable key for lookups — avoids allocating a new key on cache hits.
  final _TextCacheKey _lookupKey = _TextCacheKey._mutable();

  /// The device pixel ratio textures are rasterized for. Read when the
  /// first texture is made, then followed frame by frame.
  double? _cachedPixelRatio;

  /// The device pixel ratio of the first view, or `null` when there is none
  /// to ask (no binding yet, no window).
  static double? _viewPixelRatio() {
    try {
      final views = SchedulerBinding.instance.platformDispatcher.views;
      if (views.isNotEmpty) return views.first.devicePixelRatio;
    } catch (_) {
      // No binding: fall through to the engine's own dispatcher.
    }
    try {
      final views = ui.PlatformDispatcher.instance.views;
      if (views.isNotEmpty) return views.first.devicePixelRatio;
    } catch (_) {}
    return null;
  }

  /// Picks up a changed device pixel ratio — the window dragged to another
  /// display, the browser zoomed — and drops every texture rasterized for
  /// the old one: drawn at the new ratio they would be stretched or shrunk.
  /// They are rasterized again as they are next drawn. Widths, kerning and
  /// layouts are in logical pixels and stay.
  void _followPixelRatio() {
    final ratio = _viewPixelRatio();
    if (ratio == null || ratio == _cachedPixelRatio) return;
    if (_cachedPixelRatio != null) _dropTextures();
    _cachedPixelRatio = ratio;
  }

  void _dropTextures() {
    _cropQueue.clear();
    _cropQueueHead = 0;
    _cropInFlight = 0;
    _cropRunId++;
    _atlasNeedsCropCompaction = false;
    _croppedSinceCompaction = 0;
    _clearAtlas();
    for (final texture in _cache.values) {
      texture._hasLeftCache = true;
      texture.dispose();
    }
    _cache.clear();
    _cacheBytes = 0;
  }

  /// Per pair of glyphs, what comes of shaping them together.
  final Flut5ExpiringCache<_PairKey, _PairMetrics> _pairCache =
      Flut5ExpiringCache(
        null,
        onRemove: (entry) {
          final (font, first, second, joinsLigatures) = entry.key;
          final code = Flut5GlyphFont._pairCode(first, second, joinsLigatures);
          font._pairs?.remove(code);
        },
      );

  /// Lightweight width-only cache — stores a plain `double` per string and
  /// font. Used by [measureWidth] to avoid rasterizing a GPU texture just to
  /// read a width.
  final Flut5ExpiringCache<_WidthKey, double> _widthCache = Flut5ExpiringCache(
    null,
    onRemove: (entry) => entry.key.$1._keepWidth(entry.key.$2, null),
  );

  /// Lightweight line-height cache — one `double` per font. Used by
  /// [measureLineHeight] so the dynamic text pipeline never rasterizes a
  /// reference-glyph texture just to read a line height.
  final Flut5ExpiringCache<Flut5GlyphFont, double> _lineHeightCache =
      Flut5ExpiringCache(
        null,
        onRemove: (entry) => entry.key._lineHeight = null,
      );

  /// Lightweight ascent/descent cache — one record per font. Used by
  /// [measureAscentDescent] so [Flut5Text.textAscent] and
  /// [Flut5Text.textDescent] never rasterize a texture just to read metrics.
  final Flut5ExpiringCache<Flut5GlyphFont, (double, double)>
  _ascentDescentCache = Flut5ExpiringCache(null);

  /// Whole-block measurements for [measureBlock].
  final Flut5ExpiringCache<
    (Flut5GlyphFont, String, double?, double?, double?, double?, TextAlign),
    ({double width, double height})
  >
  _blockCache = Flut5ExpiringCache(null);

  /// Cached word-wrap layouts for the dynamic text pipeline, so per-frame
  /// layout is a lookup instead of re-tokenizing and re-measuring every
  /// glyph. A font keeps the ones without wrapping and spacing at hand.
  final Flut5ExpiringCache<_LayoutKey, Flut5TextLayout> _layoutCache =
      Flut5ExpiringCache(
        null,
        onRemove: (entry) {
          final key = entry.key;
          if (_isAsWritten(key)) {
            key.font._dropLayout(key.text, key.joinsLigatures);
          }
        },
      );

  static bool _isAsWritten(_LayoutKey key) =>
      key.maxWidth == null && key.spacing == 0.0;

  /// Pre-tokenized and pre-measured word runs. Speeds up wrapped-text
  /// re-layout when `letterSpacing` or `maxWidth` animates.
  final Flut5ExpiringCache<_TokenKey, _TokenizedText> _tokenCache =
      Flut5ExpiringCache(null);

  // A string that changes every frame — a counter, a timer, a paragraph
  // whose width or wrapped spacing is animated — makes a new layout each
  // frame that is never asked for again. Kept for the full timeout like any
  // other, a few of those fill the cache with hundreds of dead layouts. So
  // a new layout is on trial: [_newLayouts] lists the ones made in each of
  // the last [_newLayoutTrialFrames] frames, and one that no later frame
  // asked for by the end of its trial is dropped then. Text that stays on
  // screen is asked for again the very next frame and lives on as before.
  static const int _newLayoutTrialFrames = 8;
  final List<List<Flut5TextLayout>> _newLayouts = List.generate(
    _newLayoutTrialFrames,
    (_) => [],
  );
  final List<List<(_TokenKey, _TokenizedText)>> _newTokens = List.generate(
    _newLayoutTrialFrames,
    (_) => [],
  );

  /// Ends the trial of the layouts made [_newLayoutTrialFrames] - 1 frames
  /// ago, dropping the ones never used in a later frame.
  void _dropLayoutsNeverUsedAgain() {
    final tried = _newLayouts[(_textFrame + 1) % _newLayoutTrialFrames];
    for (final layout in tried) {
      final entry = layout._entry!;
      // Still in the cache, and not replaced by a newer one.
      if (!layout._usedAgain &&
          entry.list != null &&
          identical(entry.value, layout)) {
        _layoutCache.remove(entry.key);
      }
    }
    tried.clear();
  }

  /// Ends the trial of the tokenizations made [_newLayoutTrialFrames] - 1
  /// frames ago, dropping the ones never used in a later frame.
  void _dropTokensNeverUsedAgain() {
    final tried = _newTokens[(_textFrame + 1) % _newLayoutTrialFrames];
    for (final (key, tokenized) in tried) {
      if (!tokenized._usedAgain &&
          identical(_tokenCache.peek(key), tokenized)) {
        _tokenCache.remove(key);
      }
    }
    tried.clear();
  }

  /// Memoized single-character strings keyed by code point, so layout never
  /// allocates the same one-char string twice.
  final Flut5ExpiringCache<int, String> _charStrings = Flut5ExpiringCache(null);

  String _charString(int codePoint) =>
      _charStrings[codePoint] ??= String.fromCharCode(codePoint);

  /// Whitespace test on code points — fast path for ASCII, falls back to
  /// `trim()` for the Unicode space characters (matches `String.trim`'s
  /// White_Space semantics used by the previous per-char implementation).
  bool _isWhitespaceCodePoint(int codePoint) {
    if (codePoint == 0x20 || (codePoint >= 0x09 && codePoint <= 0x0D)) {
      return true;
    }
    if (codePoint < 0x80) return false;
    return _charString(codePoint).trim().isEmpty;
  }

  /// Returns a cached rasterized white text image, generating it on miss.
  Flut5CachedText getOrCreate({
    required String text,
    double? maxWidth,
    double? maxHeight,
    required String fontFamily,
    required double fontSize,
    required FontWeight fontWeight,
    required FontStyle fontStyle,
    required double? textLeading,
    double? letterSpacing,
    required TextAlign align,
    required int paintingStyle,
    required double strokeWidth,
    List<FontVariation>? fontVariations,
    String fontVariationKey = '',
    int subpixelPhase = 0,
    double rasterScale = 1,
  }) {
    _lookupKey._set(
      text,
      maxWidth,
      maxHeight,
      fontFamily,
      fontSize,
      fontWeight,
      fontStyle,
      textLeading,
      letterSpacing,
      align.index,
      paintingStyle,
      strokeWidth,
      fontVariationKey,
      subpixelPhase,
      rasterScale,
    );

    final existing = _cache[_lookupKey];
    if (existing != null) {
      existing._lastUsedTick = ++_accessTick;
      return existing;
    }

    final key = _TextCacheKey._from(_lookupKey);

    // Generate pure white paint for the texture snapshot
    final paint = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = paintingStyle == 0 ? PaintingStyle.fill : PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: fontFamily,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          fontVariations: fontVariations,
          foreground: paint,
          height: textLeading,
          letterSpacing: letterSpacing,
        ),
      ),
      textAlign: align,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth ?? double.infinity);

    final width = maxWidth ?? painter.width;
    final height = maxHeight ?? painter.height;

    // Measure reported ink bounds for italic/skewed glyphs, and size the
    // texture's horizontal padding from them. Fonts that report *real* ink
    // boxes (bearings inside the advance, or genuine overhang) get a minimal
    // safety pad — padding is texture memory and per-blit fill rate, paid on
    // every draw. Some decorative fonts instead report their advance box as
    // the tight box (ink flush with both edges), hiding any overhang; those
    // keep the generous fudge factor.
    double leftPad = 0.0;
    double drawWidth = width;
    if (maxWidth == null && maxHeight == null && text.isNotEmpty) {
      final boxes = painter.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: text.length),
        boxWidthStyle: ui.BoxWidthStyle.tight,
      );
      double rawLeft = double.infinity;
      double rawRight = double.negativeInfinity;
      for (final box in boxes) {
        if (box.left < rawLeft) rawLeft = box.left;
        if (box.right > rawRight) rawRight = box.right;
      }
      final bool hasBoxes = rawRight != double.negativeInfinity;
      // Suspicious: the reported ink is flush with the advance box on BOTH
      // sides (within half a pixel) — likely an advance box in disguise,
      // telling us nothing about real overhang. A visible bearing or genuine
      // overhang on either side counts as honest metrics.
      final bool suspicious =
          !hasBoxes ||
          (rawLeft.abs() <= 0.5 && (rawRight - width).abs() <= 0.5);
      final double overscan = suspicious
          ? (fontSize * 0.35 + strokeWidth).ceilToDouble()
          : (strokeWidth + 2.0).ceilToDouble();
      final double inkLeft = hasBoxes && rawLeft < 0 ? rawLeft : 0.0;
      final double inkRight = hasBoxes && rawRight > width ? rawRight : width;
      leftPad = -inkLeft + overscan;
      drawWidth = inkRight - inkLeft + overscan * 2;
    }

    final pixelsPerUnit = pixelRatio * rasterScale;

    // The raster reaches past the layout box for the ink that does: a
    // stroke's miter tips (up to twice its width out), and accents or
    // swashes above and below the line. Only a maxHeight box clips it.
    final clipsToBox = maxHeight != null;
    final strokeReach = paintingStyle == 0 ? 0.0 : strokeWidth * 2;
    final double inkLeft;
    final double inkRight;
    final double inkTop;
    final double inkBottom;
    if (clipsToBox) {
      inkLeft = leftPad;
      inkRight = drawWidth - leftPad;
      inkTop = 0;
      inkBottom = height;
    } else {
      final extraStroke = maxWidth == null
          ? math.max(0.0, strokeReach - strokeWidth)
          : strokeReach + 2;
      final verticalInk = fontSize * verticalInkReach + strokeReach + 1;
      inkLeft = leftPad + extraStroke;
      inkRight = drawWidth - leftPad + extraStroke;
      inkTop = verticalInk;
      inkBottom = height + verticalInk;
    }
    // Whole device pixels, so the raster keeps the grid it is drawn on. The
    // spare pixel holds the shift of the last subpixel phase.
    final leftPixels = (inkLeft * pixelsPerUnit).ceil();
    final topPixels = (inkTop * pixelsPerUnit).ceil();
    var iWidth = leftPixels + (inkRight * pixelsPerUnit).ceil() + 1;
    var iHeight = topPixels + (inkBottom * pixelsPerUnit).ceil();
    if (iWidth <= 0) iWidth = 1;
    if (iHeight <= 0) iHeight = 1;
    final rasterLeft = leftPixels / pixelsPerUnit;
    final rasterTop = topPixels / pixelsPerUnit;

    // Rasterize Offline
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    // Scale the canvas up by the pixel ratio for crisp rendering
    canvas.scale(pixelsPerUnit);

    if (clipsToBox) {
      canvas.clipRect(Rect.fromLTWH(0, 0, width, height));
    }

    // The pen goes a whole number of pixels in, plus this raster's phase.
    painter.paint(
      canvas,
      Offset(
        rasterLeft + subpixelPhase / (subpixelPhases * pixelsPerUnit),
        rasterTop,
      ),
    );
    final picture = recorder.endRecording();

    final image = Flut5PictureImages.make(picture, iWidth, iHeight);

    picture.dispose();
    painter.dispose();

    final cachedText = Flut5CachedText(
      image,
      width,
      height,
      drawWidth,
      leftPad,
      iWidth / pixelsPerUnit,
      iHeight / pixelsPerUnit,
      rasterLeft: rasterLeft,
      rasterTop: rasterTop,
      pixelsPerUnit: pixelsPerUnit,
      subpixelPhase: subpixelPhase,
    );
    cachedText._lastUsedTick = ++_accessTick;
    _cache[key] = cachedText;
    cachedText._entry = _cache.entryOf(key);
    _cacheBytes += cachedText.bytes;
    _enforceTextureLimits();

    return cachedText;
  }

  /// How far above and below the line box a raster reserves room for ink,
  /// in ems. Fonts' accents and swashes reach past the line's metrics by up
  /// to about a third of an em (measured across common and display fonts).
  static const double verticalInkReach = 0.4;

  /// Most shadow silhouettes kept per text raster. A shadow that changes
  /// blur or spread every frame bakes anew each time; past this many, the
  /// oldest bake is dropped.
  static const int _shadowsPerText = 4;

  /// [text]'s white raster passed once through [filter] — a shadow's spread
  /// and blur — and kept with the entry under [key], so a shadow blits a
  /// finished silhouette each frame instead of filtering the glyphs again.
  /// Drawing the same shadow again — next frame, or under a new `shadow()`
  /// call with the same [key] — reuses the bake. [reach] is how far
  /// [filter] can spread the raster, in logical pixels.
  ///
  /// The silhouette is baked at the raster's own resolution with the glyphs
  /// where a 1:1 draw puts them, so it lines up with the text exactly. Its
  /// bytes count toward [cacheBytes] and leave with the entry.
  Flut5ShadowRaster bakedShadow(
    Flut5CachedText text,
    Object key,
    Paint filter,
    double reach,
  ) {
    if (identical(key, text._lastShadowKey)) {
      return text._lastShadowRaster!;
    }
    final shadows = text._shadows ??= <Object, Flut5ShadowRaster>{};
    final hit = shadows[key];
    if (hit != null) {
      text._keepLastShadow(key, hit);
      return hit;
    }

    final ratio = text.pixelsPerUnit;
    // Whole pixels, so the glyphs keep the raster's pixel grid; two spare
    // for the filters' edge rounding.
    final padPx = (reach * ratio).ceil() + 2;
    final pad = padPx / ratio;
    final width = text.image.width + 2 * padPx;
    final height = text.image.height + 2 * padPx;
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..scale(ratio)
      ..drawImageRect(
        text.image,
        text.srcRect,
        Rect.fromLTWH(pad, pad, text.blitWidth, text.blitHeight),
        filter,
      );
    final picture = recorder.endRecording();
    final raster = Flut5ShadowRaster(
      Flut5PictureImages.make(picture, width, height),
      pad,
      Size(width / ratio, height / ratio),
      pixelsPerUnit: ratio,
    );
    picture.dispose();

    if (shadows.length >= _shadowsPerText) {
      final oldestKey = shadows.keys.first;
      final oldest = shadows.remove(oldestKey)!;
      if (identical(oldestKey, text._lastShadowKey)) {
        text._keepLastShadow(null, null);
      }
      text._shadowBytes -= oldest.bytes;
      _cacheBytes -= oldest.bytes;
      _droppedShadows.add(oldest);
    }
    shadows[key] = raster;
    text._keepLastShadow(key, raster);
    text._shadowBytes += raster.bytes;
    _cacheBytes += raster.bytes;
    // Newest, so a byte overflow evicts other entries first — this one is
    // about to be drawn.
    text._lastUsedTick = ++_accessTick;
    _enforceTextureLimits();
    return raster;
  }

  /// Grows the texture cap, or evicts, when an insert overflows the cache.
  ///
  /// Growth is preferred: LRU degrades gracefully only while the *working
  /// set* fits. Once a sketch cycles through more unique entries per frame
  /// than the cache holds, the victim LRU picks is exactly the entry needed
  /// next, so the hit rate doesn't decay — it collapses. Doubling the cap
  /// costs nothing by itself (it is a bound, not a preallocation); real
  /// memory is bounded by [maxCacheBytes].
  ///
  /// Runs only on inserts, never on the per-frame hit path.
  void _enforceTextureLimits() {
    if (_cache.length <= _maxCacheSize && _cacheBytes <= maxCacheBytes) return;

    // Over on count only, with room left in both budgets → grow instead of
    // evicting. Growth cannot fix a byte overflow, so that path falls through.
    if (autoGrow &&
        _cacheBytes <= maxCacheBytes &&
        _cache.length > _maxCacheSize &&
        _maxCacheSize < growthLimit) {
      final previous = _maxCacheSize;
      _maxCacheSize = (_maxCacheSize * 2).clamp(1, growthLimit);
      _warnTextureGrowth(previous);
      return;
    }

    // Evicting frees rasters that sprites queued for drawing may still need:
    // get them onto their pages first.
    if (!pictureImagesReplay) _commitWaitingSlots();
    if (!_textureGrowthStopWarned) {
      _textureGrowthStopWarned = true;
      final reason = _cacheBytes > maxCacheBytes
          ? 'memory budget (${_formatBytes(maxCacheBytes)})'
          : 'entry ceiling ($_maxCacheSize)';
      Flut5Console.printLater(
        'text texture cache hit its $reason — least-recently-used entries are '
        'now evicted and re-rasterized on next use. If the sketch touches more '
        'unique text/style/size combinations than this every frame, the hit '
        'rate collapses and every glyph re-rasterizes. $_quantizeAdvice Or '
        'raise the ceiling: textCacheGrowthLimit / textCacheMaxBytes.',
      );
    }
    _evictStaleTextures();
  }

  /// Evicts least-recently-used textures in one batch until both budgets fit.
  ///
  /// Trims to 7/8 of each limit using a heap to select only the victims,
  /// avoiding a full sort while keeping the ordinary cache-hit path unchanged.
  void _evictStaleTextures() {
    final targetCount = _maxCacheSize - (_maxCacheSize >> 3);
    final targetBytes = maxCacheBytes - (maxCacheBytes >> 3);

    // Ticks are unique, so priority selection preserves the exact old LRU
    // order. Keep the newest texture even if it alone exceeds the budget.
    _cache.evictWhile(
      () =>
          _cache.length > 1 &&
          (_cache.length > targetCount || _cacheBytes > targetBytes),
      (a, b) => a._lastUsedTick.compareTo(b._lastUsedTick),
      _releaseTexture,
    );
  }

  void _warnTextureGrowth(int previous) {
    if (!_textureLimitWarned) {
      _textureLimitWarned = true;
      Flut5Console.printLater(
        'text texture cache grew $previous → $_maxCacheSize entries '
        '(${_formatBytes(_cacheBytes)} of ${_formatBytes(maxCacheBytes)}). The '
        'sketch is using more unique text/style/size combinations than the '
        'cache held; growing keeps the hit rate up instead of thrashing, but '
        'every entry is a GPU texture. $_quantizeAdvice Auto-growth stops at '
        '$growthLimit entries or ${_formatBytes(maxCacheBytes)}, then falls '
        'back to LRU eviction — set textCacheAutoGrow = false for a hard cap.',
      );
      return;
    }
    Flut5Console.printLater(
      'text texture cache grew $previous → $_maxCacheSize entries '
      '(${_formatBytes(_cacheBytes)} of ${_formatBytes(maxCacheBytes)}).',
    );
  }

  /// Shared best-practice advice — the cache key is (text, family, size,
  /// weight, style, leading, letterSpacing, align, paintingStyle,
  /// strokeWidth, maxWidth, maxHeight), so any of those varying continuously
  /// mints a fresh entry every frame.
  static const String _quantizeAdvice =
      'To stop the growth at the source: quantize animated values so entries '
      'repeat — textSize((s / 4).round() * 4), and likewise letterSpacing, '
      'textLeading, strokeWeight and the maxWidth passed to text(); and use '
      'textDynamic() for text whose content changes (scores, timers, '
      'counters), which caches per glyph — "Score: 1234" costs a few digit '
      'textures rather than one texture per distinct value — reserving '
      'textStatic() for strings that repeat verbatim.';

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// Returns the pixel width of [text] without rasterizing a GPU texture.
  double measureWidth({
    required String text,
    required String fontFamily,
    required double fontSize,
    required FontWeight fontWeight,
    required FontStyle fontStyle,
    List<FontVariation>? fontVariations,
    String fontVariationKey = '',
  }) => widthOf(
    fontFor(
      fontFamily,
      fontSize,
      fontWeight,
      fontStyle,
      fontVariations,
      fontVariationKey,
    ),
    text,
  );

  /// The pixel width of [text] in [font]. Measured once, or read off its
  /// raster when there is one.
  double widthOf(Flut5GlyphFont font, String text) {
    final known = font._widthOf(text);
    if (known != null) {
      _widthCache.touch(known);
      return known.value;
    }
    final width =
        _rasterizedWidthOf(font, text) ?? _measuredWidthOf(font, text);
    final key = (font, text);
    _widthCache[key] = width;
    font._keepWidth(text, _widthCache.entryOf(key));
    return width;
  }

  double? _rasterizedWidthOf(Flut5GlyphFont font, String text) {
    _lookupKey._set(
      text,
      null,
      null,
      font.family,
      font.size,
      font.weight,
      font.style,
      null,
      null,
      TextAlign.left.index,
      0,
      0.0,
      font.variationKey,
      0,
      1.0,
    );
    final raster = _cache[_lookupKey];
    if (raster == null) return null;
    raster._lastUsedTick = ++_accessTick;
    return raster.width;
  }

  double _measuredWidthOf(Flut5GlyphFont font, String text) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: font.textStyle()),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// The width and height of [text] laid out as one block, as the
  /// whole-string pipeline draws it, without rasterizing a texture.
  ({double width, double height}) measureBlock({
    required String text,
    double? maxWidth,
    double? maxHeight,
    required String fontFamily,
    required double fontSize,
    required FontWeight fontWeight,
    required FontStyle fontStyle,
    required double? textLeading,
    double? letterSpacing,
    required TextAlign align,
    List<FontVariation>? fontVariations,
    String fontVariationKey = '',
  }) {
    final font = fontFor(
      fontFamily,
      fontSize,
      fontWeight,
      fontStyle,
      fontVariations,
      fontVariationKey,
    );
    final key = (
      font,
      text,
      maxWidth,
      maxHeight,
      textLeading,
      letterSpacing,
      align,
    );
    final cached = _blockCache[key];
    if (cached != null) return cached;
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: font.textStyle(
          height: textLeading,
          letterSpacing: letterSpacing,
        ),
      ),
      textAlign: align,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth ?? double.infinity);
    final block = (
      width: maxWidth ?? painter.width,
      height: maxHeight ?? painter.height,
    );
    painter.dispose();
    _blockCache[key] = block;
    final cap = math.max(layoutGrowthLimit, 4096);
    if (_blockCache.length > cap) _blockCache.trimOldest(cap - (cap >> 3));
    return block;
  }

  /// Returns the font's default line height for the given style without
  /// rasterizing a GPU texture.
  ///
  /// Lays out a reference glyph (`'M'`) with [TextPainter] once per style
  /// tuple and caches the resulting height as a plain `double`. Replaces the
  /// old behavior of fetching a full cached texture of `'M'` just to read its
  /// height — which consumed a texture cache slot per distinct font size.
  double measureLineHeight({
    required String fontFamily,
    required double fontSize,
    required FontWeight fontWeight,
    required FontStyle fontStyle,
    List<FontVariation>? fontVariations,
    String fontVariationKey = '',
  }) => lineHeightOf(
    fontFor(
      fontFamily,
      fontSize,
      fontWeight,
      fontStyle,
      fontVariations,
      fontVariationKey,
    ),
  );

  /// [measureLineHeight], for a font already at hand.
  double lineHeightOf(Flut5GlyphFont font) {
    final known = font._lineHeight;
    if (known != null) {
      _lineHeightCache.touch(known);
      return known.value;
    }
    final painter = _layOutReferenceGlyph(font);
    final height = painter.height;
    painter.dispose();
    _lineHeightCache[font] = height;
    font._lineHeight = _lineHeightCache.entryOf(font);
    return height;
  }

  static TextPainter _layOutReferenceGlyph(Flut5GlyphFont font) => TextPainter(
    text: TextSpan(text: 'M', style: font.textStyle()),
    textDirection: TextDirection.ltr,
  )..layout();

  /// Returns the font's `(ascent, descent)` in pixels for the given style.
  ///
  /// Both come from the first line's [LineMetrics] of a reference-glyph
  /// layout — font-wide values independent of which glyphs a string uses.
  /// Cached per style tuple, like [measureLineHeight].
  (double, double) measureAscentDescent({
    required String fontFamily,
    required double fontSize,
    required FontWeight fontWeight,
    required FontStyle fontStyle,
    List<FontVariation>? fontVariations,
    String fontVariationKey = '',
  }) => ascentDescentOf(
    fontFor(
      fontFamily,
      fontSize,
      fontWeight,
      fontStyle,
      fontVariations,
      fontVariationKey,
    ),
  );

  /// [measureAscentDescent] of [font].
  (double, double) ascentDescentOf(Flut5GlyphFont font) {
    final cached = _ascentDescentCache[font];
    if (cached != null) return cached;

    final painter = _layOutReferenceGlyph(font);
    final metrics = painter.computeLineMetrics().first;
    final result = (metrics.ascent, metrics.descent);
    painter.dispose();

    _ascentDescentCache[font] = result;
    return result;
  }

  /// Returns the cached word-wrap layout for [text], computing it on miss.
  ///
  /// Letter spacing and kerning are baked into each line's glyph offsets, so
  /// the dynamic text pipeline draws a cached layout without any per-frame
  /// measurement. [letterSpacing] and [maxWidth] are part of the key, so
  /// spacing stays a composition-time value.
  Flut5TextLayout getOrCreateLayout({
    required String text,
    required String fontFamily,
    required double fontSize,
    required FontWeight fontWeight,
    required FontStyle fontStyle,
    required double letterSpacing,
    double? maxWidth,
    List<FontVariation>? fontVariations,
    String fontVariationKey = '',
    bool? allowLigatures,
  }) {
    final font = fontFor(
      fontFamily,
      fontSize,
      fontWeight,
      fontStyle,
      fontVariations,
      fontVariationKey,
    );
    final joinsLigatures = allowLigatures ?? (letterSpacing == 0.0);
    return maxWidth == null && letterSpacing == 0.0
        ? _layoutAsWritten(font, text, joinsLigatures)
        : _spacedLayout(font, text, letterSpacing, maxWidth, joinsLigatures);
  }

  /// The lines to draw [text] in. Unwrapped text takes its spacing as it is
  /// drawn ([Flut5TextLine.offsetWithSpacing]), so one layout serves every
  /// spacing. Wrapped text has it baked in, as it decides the line breaks.
  List<Flut5TextLine> linesOf(
    Flut5GlyphFont font,
    String text,
    double? letterSpacing,
    double? maxWidth,
  ) {
    final spacing = letterSpacing ?? 0.0;
    if (maxWidth != null) {
      return _spacedLayout(font, text, spacing, maxWidth, spacing == 0.0).lines;
    }
    final layout = _layoutAsWritten(font, text, true);
    // Letters set apart don't join into optional ligatures.
    return spacing != 0.0 && layout.hasLigatures
        ? _layoutAsWritten(font, text, false).lines
        : layout.lines;
  }

  /// The layout of [text] on the lines it is written in, without spacing.
  Flut5TextLayout _layoutAsWritten(
    Flut5GlyphFont font,
    String text,
    bool joinsLigatures,
  ) {
    final kept = font._layoutOf(text, joinsLigatures);
    if (kept != null) {
      _countLayoutUse(kept);
      return kept;
    }
    final layout = _makeLayout((
      font: font,
      text: text,
      spacing: 0.0,
      maxWidth: null,
      joinsLigatures: joinsLigatures,
    ));
    font._keepLayout(text, joinsLigatures, layout);
    return layout;
  }

  /// The layout of [text] with its spacing baked in, wrapped at [maxWidth].
  Flut5TextLayout _spacedLayout(
    Flut5GlyphFont font,
    String text,
    double spacing,
    double? maxWidth,
    bool joinsLigatures,
  ) {
    final key = (
      font: font,
      text: text,
      spacing: spacing,
      maxWidth: maxWidth,
      joinsLigatures: joinsLigatures,
    );
    final existing = _layoutCache[key];
    if (existing == null) return _makeLayout(key);
    _countLayoutUse(existing);
    return existing;
  }

  @pragma('vm:prefer-inline')
  void _countLayoutUse(Flut5TextLayout layout) {
    layout._lastUsedTick = ++_accessTick;
    if (layout._usedFrame == _frame) return;
    layout._usedFrame = _frame;
    layout._usedAgain = true;
    _layoutCache.touch(layout._entry!);
  }

  /// Works out the layout of [key] and puts it in the cache.
  Flut5TextLayout _makeLayout(_LayoutKey key) {
    final layout = _computeLayout(key);
    _layoutCache[key] = layout;
    layout
      .._entry = _layoutCache.entryOf(key)
      .._lastUsedTick = ++_accessTick
      .._usedFrame = _frame;
    _newLayouts[_textFrame % _newLayoutTrialFrames].add(layout);
    _enforceLayoutLimits();
    return layout;
  }

  /// Grows the layout cap, or evicts, when an insert overflows the cache.
  ///
  /// Same rationale as [_enforceTextureLimits], and layouts are the cheaper
  /// of the two to retain (strings and doubles, no GPU memory) — so there is
  /// no byte budget here, only [layoutGrowthLimit].
  void _enforceLayoutLimits() {
    if (_layoutCache.length <= _maxLayoutCacheSize) return;

    if (autoGrow && _maxLayoutCacheSize < layoutGrowthLimit) {
      final previous = _maxLayoutCacheSize;
      _maxLayoutCacheSize = (_maxLayoutCacheSize * 2).clamp(
        1,
        layoutGrowthLimit,
      );
      if (!_layoutLimitWarned) {
        _layoutLimitWarned = true;
        Flut5Console.printLater(
          'text layout cache grew $previous → $_maxLayoutCacheSize entries. '
          'Layouts hold only strings and doubles, so this is far cheaper than '
          'texture growth, but it signals the same cause. $_quantizeAdvice '
          'Auto-growth stops at $layoutGrowthLimit entries — set '
          'textCacheAutoGrow = false for a hard cap.',
        );
      } else {
        Flut5Console.printLater(
          'text layout cache grew $previous → $_maxLayoutCacheSize entries.',
        );
      }
      return;
    }

    if (!_layoutGrowthStopWarned) {
      _layoutGrowthStopWarned = true;
      Flut5Console.printLater(
        'text layout cache hit its entry ceiling ($_maxLayoutCacheSize) — '
        'least-recently-used layouts are now evicted and recomputed on next '
        'use. A recomputed layout re-measures every glyph, so if the sketch '
        'touches more unique combinations than this every frame the cost is '
        'paid per draw. $_quantizeAdvice Or raise textLayoutCacheGrowthLimit.',
      );
    }

    // Keep the batch-eviction target and exact per-access LRU order.
    final targetCount = _maxLayoutCacheSize - (_maxLayoutCacheSize >> 3);
    _layoutCache.evictWhile(
      () => _layoutCache.length > targetCount,
      (a, b) => a._lastUsedTick.compareTo(b._lastUsedTick),
      (_) {},
    );
  }

  _TokenizedText _tokenize(
    Flut5GlyphFont font,
    String text,
    bool joinsLigatures,
  ) {
    final key = (font, text, joinsLigatures);
    final cached = _tokenCache[key];
    if (cached != null) {
      if (cached._createdFrame != _frame) cached._usedAgain = true;
      return cached;
    }

    double kern(String a, String b) =>
        _pairMetrics(font, a, b, joinsLigatures).kern;

    final rawSegments = text.split('\n');
    final segments = <_TokenizedSegment>[];
    var foundLigature = false;
    for (int s = 0; s < rawSegments.length; s++) {
      final segment = rawSegments[s];
      final tokens = <_MeasuredToken>[];
      if (segment.isNotEmpty) {
        final codePoints = segment.runes.toList(growable: false);
        int i = 0;
        while (i < codePoints.length) {
          final tokenIsWhitespace = _isWhitespaceCodePoint(codePoints[i]);
          var chars = <String>[];
          while (i < codePoints.length &&
              _isWhitespaceCodePoint(codePoints[i]) == tokenIsWhitespace) {
            chars.add(_charString(codePoints[i]));
            i++;
          }
          if (!tokenIsWhitespace) {
            final joined = _joinShapedGlyphs(font, chars, joinsLigatures);
            if (joined.hasLigatures) foundLigature = true;
            chars = joined.glyphs;
          }
          final count = chars.length;
          final advances = Float64List(count);
          final internalKerns = count > 1
              ? Float64List(count - 1)
              : Float64List(0);
          double baseWidth = 0.0;
          for (int t = 0; t < count; t++) {
            final adv = widthOf(font, chars[t]);
            advances[t] = adv;
            baseWidth += adv;
            if (t < count - 1) {
              final k = kern(chars[t], chars[t + 1]);
              internalKerns[t] = k;
              baseWidth += k;
            }
          }
          tokens.add(
            _MeasuredToken(
              tokenIsWhitespace,
              chars,
              advances,
              internalKerns,
              baseWidth,
            ),
          );
        }
      }
      final joinKerns = tokens.length > 1
          ? Float64List(tokens.length - 1)
          : Float64List(0);
      for (int t = 0; t < tokens.length - 1; t++) {
        joinKerns[t] = kern(tokens[t].lastChar, tokens[t + 1].firstChar);
      }
      segments.add(_TokenizedSegment(tokens, joinKerns));
    }

    final tokenized = _TokenizedText(segments, hasLigatures: foundLigature)
      .._createdFrame = _frame;
    _tokenCache[key] = tokenized;
    _newTokens[_textFrame % _newLayoutTrialFrames].add((key, tokenized));
    final tokenCap = math.max(layoutGrowthLimit, 4096);
    if (_tokenCache.length > tokenCap) {
      _tokenCache.trimOldest(tokenCap - (tokenCap >> 3));
    }
    return tokenized;
  }

  /// [chars] with the runs the font shapes into one glyph, like an "fi"
  /// ligature or a combining diacritic, merged into one entry — they have to be
  /// rasterized together. When [allowLigatures] is `false`, optional `'liga'`
  /// and `'clig'` joins are disabled so ligatures split under non-zero spacing
  /// while combining marks remain attached to their base glyph.
  ///
  /// Also reports [hasLigatures]: whether any merged run in this token was an
  /// optional ligature (that splits when [allowLigatures] is `false`) rather than
  /// a combining-mark cluster.
  ({List<String> glyphs, bool hasLigatures}) _joinShapedGlyphs(
    Flut5GlyphFont font,
    List<String> chars,
    bool allowLigatures,
  ) {
    if (chars.length < 2) return (glyphs: chars, hasLigatures: false);
    const widthTolerance = 0.02;
    List<bool>? joinsNext;
    for (var i = 0; i + 1 < chars.length; i++) {
      final metrics = _pairMetrics(
        font,
        chars[i],
        chars[i + 1],
        allowLigatures,
      );
      final alone = widthOf(font, chars[i + 1]);
      if ((metrics.secondWidth - alone).abs() <= widthTolerance) continue;
      joinsNext ??= List<bool>.filled(chars.length - 1, false);
      joinsNext[i] = true;
      if (i > 0 && !joinsNext[i - 1]) {
        final withFirst = _pairMetrics(
          font,
          '${chars[i - 1]}${chars[i]}',
          chars[i + 1],
          allowLigatures,
        );
        if ((withFirst.secondWidth - metrics.secondWidth).abs() >
            widthTolerance) {
          joinsNext[i - 1] = true;
        }
      }
    }
    if (joinsNext == null) return (glyphs: chars, hasLigatures: false);
    var hasLigatures = false;
    if (allowLigatures) {
      for (var i = 0; i < joinsNext.length; i++) {
        if (!joinsNext[i]) continue;
        final alone = widthOf(font, chars[i + 1]);
        final noLiga = _pairMetrics(font, chars[i], chars[i + 1], false);
        if ((noLiga.secondWidth - alone).abs() <= widthTolerance) {
          hasLigatures = true;
          break;
        }
        if (i > 0 && joinsNext[i - 1]) {
          final tripleNoLiga = _pairMetrics(
            font,
            '${chars[i - 1]}${chars[i]}',
            chars[i + 1],
            false,
          );
          if ((tripleNoLiga.secondWidth - noLiga.secondWidth).abs() <=
                  widthTolerance &&
              (tripleNoLiga.secondWidth - alone).abs() <= widthTolerance) {
            hasLigatures = true;
            break;
          }
        }
      }
    }
    final glyphs = <String>[];
    var glyph = chars.first;
    for (var i = 1; i < chars.length; i++) {
      if (joinsNext[i - 1]) {
        glyph += chars[i];
      } else {
        glyphs.add(glyph);
        glyph = chars[i];
      }
    }
    glyphs.add(glyph);
    return (glyphs: glyphs, hasLigatures: hasLigatures);
  }

  /// Word-wrap layout over pre-tokenized word runs. Runs only on layout-cache
  /// misses.
  ///
  /// Wrap semantics match the previous per-item implementation: lines break
  /// on whitespace/non-whitespace token boundaries when a non-whitespace
  /// token would overflow [maxWidth], and whitespace tokens are dropped at
  /// the start of wrapped lines.
  Flut5TextLayout _computeLayout(_LayoutKey key) {
    final (:font, :text, :spacing, :maxWidth, :joinsLigatures) = key;
    final tokenized = _tokenize(font, text, joinsLigatures);

    final lines = <Flut5TextLine>[];
    var glyphs = <String>[];
    var offsets = <double>[];
    var spacingIndices = maxWidth == null ? <int>[] : null;
    var lineTokens = <_MeasuredToken>[];
    double penX = 0.0;
    int lineCharCount = 0;

    void flush() {
      lines.add(
        Flut5TextLine._(
          glyphs,
          Float64List.fromList(offsets),
          penX,
          lineCharCount > 0,
          spacingIndices == null ? null : Int32List.fromList(spacingIndices!),
          lineCharCount > 0 ? lineCharCount - 1 : 0,
          lineTokens,
        ),
      );
      lineTokens = <_MeasuredToken>[];
      glyphs = <String>[];
      offsets = <double>[];
      spacingIndices = maxWidth == null ? <int>[] : null;
      penX = 0.0;
      lineCharCount = 0;
    }

    final segments = tokenized.segments;
    for (int s = 0; s < segments.length; s++) {
      final seg = segments[s];
      final tokens = seg.tokens;
      final joinKerns = seg.joinKerns;
      for (int ti = 0; ti < tokens.length; ti++) {
        final token = tokens[ti];
        final tokenLen = token.length;
        final tokenWidth = spacing == 0.0 || tokenLen <= 1
            ? token.baseWidth
            : token.baseWidth + (tokenLen - 1) * spacing;

        if (maxWidth != null && lineCharCount > 0 && !token.isWhitespace) {
          final joinGap = spacing + joinKerns[ti - 1];
          if (penX + joinGap + tokenWidth > maxWidth) flush();
        }
        if (maxWidth != null && token.isWhitespace && lineCharCount == 0) {
          continue;
        }

        if (lineCharCount > 0) {
          penX += spacing + joinKerns[ti - 1];
        }
        lineTokens.add(token);
        final chars = token.chars;
        final advances = token.advances;
        final internalKerns = token.internalKerns;
        for (int t = 0; t < tokenLen; t++) {
          if (!token.isWhitespace) {
            glyphs.add(chars[t]);
            offsets.add(penX);
            spacingIndices?.add(lineCharCount + t);
          }
          penX += advances[t];
          if (t < tokenLen - 1) penX += spacing + internalKerns[t];
        }
        lineCharCount += tokenLen;
      }
      if (s < segments.length - 1) flush();
    }

    if (lineCharCount > 0 || lines.isEmpty) flush();
    return Flut5TextLayout(lines, hasLigatures: tokenized.hasLigatures);
  }

  /// Returns the kerning offset between [a] and [b] for the given font config.
  ///
  /// Measures the pair width via [TextPainter] and subtracts individual character
  /// widths to derive the font's kerning adjustment. Expires after the configured idle-frame timeout.
  /// A negative value means the characters should sit closer together.
  double getKernOffset({
    required String a,
    required String b,
    required String fontFamily,
    required double fontSize,
    required FontWeight fontWeight,
    required FontStyle fontStyle,
    List<FontVariation>? fontVariations,
    String fontVariationKey = '',
  }) => _pairMetrics(
    fontFor(
      fontFamily,
      fontSize,
      fontWeight,
      fontStyle,
      fontVariations,
      fontVariationKey,
    ),
    a,
    b,
    true,
  ).kern;

  /// The kerning between [a] and [b], and the width [b] takes up right after
  /// [a], measured once from the shaped pair.
  _PairMetrics _pairMetrics(
    Flut5GlyphFont font,
    String a,
    String b,
    bool allowLigatures,
  ) {
    final code = Flut5GlyphFont._pairCode(a, b, allowLigatures);
    if (code >= 0) {
      final known = font._pairs?[code];
      if (known != null) {
        _pairCache.touch(known);
        return known.value;
      }
    }
    final key = (font, a, b, allowLigatures);
    final cached = _pairCache[key];
    if (cached != null) return cached;

    // Measure the pair as a single string
    final painter = TextPainter(
      text: TextSpan(
        text: '$a$b',
        style: font.textStyle(
          features: allowLigatures
              ? null
              : const [
                  ui.FontFeature.disable('liga'),
                  ui.FontFeature.disable('clig'),
                ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final pairWidth = painter.width;
    final secondBoxes = painter.getBoxesForSelection(
      TextSelection(baseOffset: a.length, extentOffset: a.length + b.length),
    );
    var secondWidth = 0.0;
    for (final box in secondBoxes) {
      secondWidth += box.right - box.left;
    }
    painter.dispose();

    // Measure individual widths without rasterizing GPU textures (avoids
    // creating blank textures for whitespace or unused fill glyphs for
    // stroke-only dynamic text).
    final aWidth = widthOf(font, a);
    final bWidth = widthOf(font, b);

    final metrics = (
      kern: pairWidth - aWidth - bWidth,
      secondWidth: secondWidth,
    );
    _pairCache[key] = metrics;
    if (code >= 0) {
      (font._pairs ??= HashMap())[code] = _pairCache.entryOf(key)!;
    }
    return metrics;
  }

  void clear() {
    _cropQueue.clear();
    _cropQueueHead = 0;
    _cropInFlight = 0;
    _cropRunId++;
    _atlasNeedsCropCompaction = false;
    _croppedSinceCompaction = 0;
    _clearAtlas();
    for (final texture in _cache.values) {
      texture._hasLeftCache = true;
      texture.dispose();
    }
    _cache.clear();
    _cacheBytes = 0;
    _atlasPageLimit = _firstAtlasPageLimit;
    _atlasFilledThisFrame = false;
    _atlasLimitWarned = false;
    _recentStyles.clear();
    _dropFonts();
    _framesWithNewStyles = 0;
    _newStyleThisFrame = false;
    for (final made in _newLayouts) {
      made.clear();
    }
    for (final made in _newTokens) {
      made.clear();
    }
    _tokenCache.clear();
    _pairCache.clear();
    _widthCache.clear();
    _lineHeightCache.clear();
    _blockCache.clear();
    _ascentDescentCache.clear();
    _layoutCache.clear();
    _charStrings.clear();
    _lookupKey.text = '';
    _lookupKey.fontFamily = '';
    _textureLimitWarned = false;
    _layoutLimitWarned = false;
    _textureGrowthStopWarned = false;
    _layoutGrowthStopWarned = false;
  }
}
