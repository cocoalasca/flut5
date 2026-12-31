part of 'flut5_text_cache.dart';

/// Draws text from cached glyph rasters, as sprites of the images they share:
/// one `Canvas.drawRawAtlas` call for each run from the same one.
///
/// Glyphs are queued in the order they are painted and leave together with
/// [flush]. Skia and Impeller copy the arrays they are given, so one blitter
/// and its buffers serve every draw.
///
/// Part of the text cache's library because its loops run for every glyph of
/// every frame. What they read there are private fields, which debug builds
/// read directly; the public ones go through a checked getter.
final class Flut5GlyphAtlasBlitter._() {
  /// The one blitter all text draws through.
  static final Flut5GlyphAtlasBlitter instance = Flut5GlyphAtlasBlitter._();

  final Flut5TextCache _cache = Flut5TextCache.instance;

  // ── Queued sprites ────────────────────────────────────────────────────

  Float32List _transforms = Float32List(128 * 4);
  Float32List _rects = Float32List(128 * 4);
  Int32List _colors = Int32List(128);
  int _queued = 0;

  // The images the queued sprites are drawn from. Sprites from the same one in
  // a row are a run, and these are the sources of the runs and the places in
  // the queue where they start.
  final List<_SpriteImage> _runSources = [];
  final List<int> _runStarts = [];

  /// The source of the last run.
  _SpriteImage? _source;

  /// Whether the queued sprites are tinted to their colours. Off, they stay
  /// white, as a mask for a gradient.
  bool _isTinted = true;

  final Paint _atlasPaint = Paint();

  /// Draws the queued sprites, a call for each run.
  ///
  /// None is drawn before: a sheet of new rasters is made when the first
  /// sprite from it is drawn, and by then should hold all that the queue
  /// needs. Letters and their shadows, say, take turns and are on different
  /// sheets.
  void flush(Canvas canvas) {
    final runs = _runSources.length;
    if (runs > 0) {
      try {
        for (var run = 0; run < runs; run++) {
          final end = run + 1 < runs ? _runStarts[run + 1] : _queued;
          _drawRun(canvas, _runSources[run], _runStarts[run], end);
        }
      } finally {
        // Making an image can fail. The next frame must not draw these again.
        _runSources.clear();
        _runStarts.clear();
        _source = null;
        _queued = 0;
      }
    }
    if (_roomRight > _roomLeft) _drawRoom(canvas);
  }

  /// Draws the queued sprites from [start] up to [end] out of [source].
  void _drawRun(Canvas canvas, _SpriteImage source, int start, int end) {
    canvas.drawRawAtlas(
      source._made(),
      Float32List.sublistView(_transforms, start * 4, end * 4),
      Float32List.sublistView(_rects, start * 4, end * 4),
      _isTinted ? Int32List.sublistView(_colors, start, end) : null,
      _isTinted ? BlendMode.modulate : null,
      null,
      _atlasPaint,
    );
    if (source is _RasterSheet) _cache._atlas._noteRunFromSheet(end - start);
  }

  void _startRun(_SpriteImage source) {
    _source = source;
    _runSources.add(source);
    _runStarts.add(_queued);
  }

  /// Makes room for [sprites] more, so a loop that queues them needn't look.
  void _reserveSprites(int sprites) {
    final needed = _queued + sprites;
    if (needed <= _colors.length) return;
    var capacity = _colors.length * 2;
    while (capacity < needed) {
      capacity *= 2;
    }
    _transforms = Float32List(capacity * 4)
      ..setRange(0, _queued * 4, _transforms);
    _rects = Float32List(capacity * 4)..setRange(0, _queued * 4, _rects);
    _colors = Int32List(capacity)..setRange(0, _queued, _colors);
  }

  /// Queues the pixels of [slot], each [unitsPerPixel] large, with their top
  /// left corner at ([x], [y]) on the canvas.
  void _queueSprite(
    Canvas canvas,
    Flut5GlyphAtlasSlot slot,
    double unitsPerPixel,
    double x,
    double y,
    int color,
  ) {
    final source = slot._source;
    if (!identical(source, _source)) _startRun(source);
    final sprite = _queued++;
    final offset = sprite * 4;
    final transforms = _transforms;
    transforms[offset] = _foldA * unitsPerPixel;
    transforms[offset + 1] = _foldB * unitsPerPixel;
    transforms[offset + 2] = x;
    transforms[offset + 3] = y;
    final rects = _rects;
    rects[offset] = slot._left;
    rects[offset + 1] = slot._top;
    rects[offset + 2] = slot._right;
    rects[offset + 3] = slot._bottom;
    _colors[sprite] = color;
    if (_openLayers > 0) _keepRoom(slot, unitsPerPixel, x, y);
  }

  // ── Room in blurred layers ────────────────────────────────────────────

  /// How many layers are open that the engine sizes by what is drawn into them
  /// and then blurs.
  int _openLayers = 0;

  // What the whole rasters of the queued sprites cover.
  double _roomLeft = double.infinity;
  double _roomTop = double.infinity;
  double _roomRight = double.negativeInfinity;
  double _roomBottom = double.negativeInfinity;

  final Paint _roomPaint = Paint();

  /// An image, because see-through shapes don't count for a layer's size.
  late final ui.Image _clearPixel = _makeClearPixel();

  static ui.Image _makeClearPixel() {
    final recorder = ui.PictureRecorder();
    Canvas(recorder);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(1, 1);
    picture.dispose();
    return image;
  }

  /// Tells that a layer was opened which the engine sizes by what is drawn
  /// into it and then blurs. [closeLayer] follows.
  ///
  /// What such a layer holds comes out a little differently depending on where
  /// it begins: Impeller moves it onto whole pixels, by up to half of one, and
  /// Skia blurs it on a coarser grid that starts at its corner. Glyphs are
  /// cropped a few frames after they are first drawn, so blurred text would
  /// change then. To keep it as it is, text goes on taking the room of its
  /// whole rasters.
  void openLayer() => _openLayers++;

  void closeLayer() => _openLayers--;

  /// Adds the whole raster of [slot] to the room the queued sprites take. Its
  /// cropped pixels have their corner at ([x], [y]).
  void _keepRoom(
    Flut5GlyphAtlasSlot slot,
    double unitsPerPixel,
    double x,
    double y,
  ) {
    final a = _foldA * unitsPerPixel;
    final b = _foldB * unitsPerPixel;
    final left = -slot._cropLeft / unitsPerPixel;
    final top = -slot._cropTop / unitsPerPixel;
    final right = left + slot._raster._pixelWidth;
    final bottom = top + slot._raster._pixelHeight;
    _roomLeft = math.min(
      _roomLeft,
      x + math.min(a * left, a * right) - math.max(b * top, b * bottom),
    );
    _roomTop = math.min(
      _roomTop,
      y + math.min(b * left, b * right) + math.min(a * top, a * bottom),
    );
    _roomRight = math.max(
      _roomRight,
      x + math.max(a * left, a * right) - math.min(b * top, b * bottom),
    );
    _roomBottom = math.max(
      _roomBottom,
      y + math.max(b * left, b * right) + math.max(a * top, a * bottom),
    );
  }

  void _drawRoom(Canvas canvas) {
    canvas.drawImageRect(
      _clearPixel,
      const Rect.fromLTWH(0, 0, 1, 1),
      Rect.fromLTRB(_roomLeft, _roomTop, _roomRight, _roomBottom),
      _roomPaint,
    );
    _roomLeft = _roomTop = double.infinity;
    _roomRight = _roomBottom = double.negativeInfinity;
  }

  // ── Where the text being queued goes ──────────────────────────────────
  // Set for each block of text and read for each of its glyphs.

  late Flut5GlyphGrid _grid;
  late Flut5GlyphFont _font;

  /// The part of the transform that isn't on the canvas: a rotation and
  /// scale, then a move.
  double _foldA = 1;
  double _foldB = 0;
  double _foldDx = 0;
  double _foldDy = 0;

  double _spacing = 0;
  double _requestedScale = 1;
  double _rasterScale = 1;

  /// Whether glyphs land upright on the device's pixels, and so are placed
  /// on whole ones.
  bool _isAligned = false;

  /// Whether rasters are drawn whole, with their empty margins.
  ///
  /// Impeller weakens a pixel by how much of it a sprite leaves uncovered;
  /// Skia only asks whether its middle is covered. Cropped, a sprite ends
  /// right at the letter. Where a pixel is many of the raster's wide, that
  /// fades the letter's edges, and they would fade a few frames after the
  /// text first showed, when the cropping is done.
  bool _keepsWhole = false;
  static final bool _weakensEdges = ui.ImageFilter.isShaderFilterSupported;

  /// Stands in for the engine's answer in tests.
  static bool? debugWeakensEdges;

  /// Where the pixels of [raster] come from while [_keepsWhole]. Large ones
  /// are drawn alone, which keeps their neighbours out of them: a pixel may
  /// be wider than the room between two rasters.
  Flut5GlyphAtlasSlot? _wholeSlotOf(_Raster raster) =>
      raster._pixelWidth * raster._pixelHeight >= _largeRaster
      ? null
      : raster._wholeSlot;

  static const int _largeRaster = 8192;

  /// Reads how [canvas] stands, before text is drawn on it.
  void _begin(Canvas canvas, [BlendMode blendMode = BlendMode.srcOver]) {
    final cache = _cache;
    _atlasPaint.blendMode = blendMode;
    _emojiBlitPaint.blendMode = blendMode;
    _grid = Flut5GlyphGrid.of(canvas, cache.pixelRatio);
    _keepsWhole = (debugWeakensEdges ?? _weakensEdges) && _grid.shrinksRasters;
    _atlasPaint.filterQuality = cache.textBlitQuality;
    // The last text may have been the mask of a gradient.
    _isTinted = true;
  }

  void _place(
    Flut5GlyphFont font,
    double spacing,
    double foldA,
    double foldB,
    double foldDx,
    double foldDy,
    double foldScale,
  ) {
    final grid = _grid;
    _font = font;
    _spacing = spacing;
    _foldA = foldA;
    _foldB = foldB;
    _foldDx = foldDx;
    _foldDy = foldDy;
    _requestedScale = foldScale * grid.canvasScale;
    _rasterScale = _cache.rasterScaleOf(font, _requestedScale);
    _isAligned = grid.isAligned(foldA, foldB);
  }

  void _placeEntry(Flut5TextDynamicEntry entry) => _place(
    entry._font,
    entry.spacing,
    entry._foldA,
    entry._foldB,
    entry._foldDx,
    entry._foldDy,
    entry._foldScale,
  );

  // ── Whole blocks of text ──────────────────────────────────────────────

  final Flut5OverlapIndex _groupBoxes = Flut5OverlapIndex();

  /// Whether text filled with [paint] can share a call with more in the same
  /// blend mode: it is nothing but a colour, and in this mode sprites that
  /// overlap are blended one after the other, as single images are.
  static bool canShareCalls(Paint paint) {
    final mode = paint.blendMode;
    return (mode == BlendMode.srcOver ||
            mode == BlendMode.plus ||
            mode == BlendMode.screen) &&
        _isOnlyColor(paint);
  }

  /// Draws [entries] one over the other, all blended with [blendMode].
  void drawBatch(
    Canvas canvas,
    List<Flut5TextDynamicEntry> entries, [
    BlendMode blendMode = BlendMode.srcOver,
  ]) {
    _begin(canvas, blendMode);
    if (_cache.atlasPageCount > 1 && _anyIsLayered(entries)) {
      _queueGrouped(canvas, entries);
    } else {
      for (var e = 0; e < entries.length; e++) {
        _queueEntry(canvas, entries[e]);
      }
    }
    flush(canvas);
  }

  /// Draws [entry] on its own.
  void drawEntry(Canvas canvas, Flut5TextDynamicEntry entry) {
    _begin(canvas);
    _queueEntry(canvas, entry);
    flush(canvas);
  }

  static bool _anyIsLayered(List<Flut5TextDynamicEntry> entries) {
    for (var e = 0; e < entries.length; e++) {
      if (entries[e]._isLayered) return true;
    }
    return false;
  }

  /// Queues [entry] in the order it is painted: its shadow, then each line's
  /// outline and letters.
  void _queueEntry(Canvas canvas, Flut5TextDynamicEntry entry) {
    _placeEntry(entry);
    final shadow = entry._shadow;
    if (shadow == null) {
      if (_goesNative(entry)) {
        flush(canvas);
        _paintNatively(canvas, entry);
        return;
      }
    } else {
      _queueShadow(canvas, entry, shadow);
    }
    _queueGlyphs(canvas, entry, entry._strokePaint, entry._fillPaint);
  }

  /// Queues [entries] so that those not touching each other are drawn layer
  /// by layer: all their shadows, all their outlines, all their letters. The
  /// layers tend to sit on atlas pages of their own, and every change of page
  /// is another call.
  void _queueGrouped(Canvas canvas, List<Flut5TextDynamicEntry> entries) {
    var start = 0;
    final boxes = _groupBoxes..clear();
    for (var e = 0; e < entries.length; e++) {
      final entry = entries[e];
      if (entry._shadow == null) {
        // Asked before the entry's box is: text that is drawn natively
        // doesn't need the layout that takes.
        _placeEntry(entry);
        if (_goesNative(entry)) {
          _queueGroup(canvas, entries, start, e);
          flush(canvas);
          _placeEntry(entry);
          _paintNatively(canvas, entry);
          start = e + 1;
          boxes.clear();
          continue;
        }
      }
      final box = entry.inkBounds();
      if (boxes.overlaps(box.left, box.top, box.right, box.bottom)) {
        _queueGroup(canvas, entries, start, e);
        start = e;
        boxes.clear();
      }
      boxes.add(box.left, box.top, box.right, box.bottom);
    }
    _queueGroup(canvas, entries, start, entries.length);
    boxes.clear();
  }

  void _queueGroup(
    Canvas canvas,
    List<Flut5TextDynamicEntry> entries,
    int start,
    int end,
  ) {
    for (var e = start; e < end; e++) {
      final entry = entries[e];
      final shadow = entry._shadow;
      if (shadow == null) continue;
      _placeEntry(entry);
      _queueShadow(canvas, entry, shadow);
    }
    for (var e = start; e < end; e++) {
      final entry = entries[e];
      if (!_hasOutlineApart(entry)) continue;
      _placeEntry(entry);
      _queueGlyphs(canvas, entry, entry._strokePaint, null);
    }
    for (var e = start; e < end; e++) {
      final entry = entries[e];
      _placeEntry(entry);
      final stroke = _hasOutlineApart(entry) ? null : entry._strokePaint;
      _queueGlyphs(canvas, entry, stroke, entry._fillPaint);
    }
  }

  /// Whether the outline of [entry] can be drawn ahead of its letters. Not
  /// with several lines, where a line's outline goes over the letters of the
  /// line before.
  static bool _hasOutlineApart(Flut5TextDynamicEntry entry) =>
      entry._strokePaint != null &&
      entry._fillPaint != null &&
      entry.lines.length == 1;

  /// Queues the glyphs of [entry], each line first in [stroke] and then in
  /// [fill], whichever are given.
  void _queueGlyphs(
    Canvas canvas,
    Flut5TextDynamicEntry entry,
    Paint? stroke,
    Paint? fill,
  ) {
    final lines = entry.lines;
    var y = entry._y;
    for (var l = 0; l < lines.length; l++) {
      if (l > 0) y += entry.lineHeight;
      final line = lines[l];
      final x = entry.startXOf(line);
      if (stroke != null) {
        final width = entry._strokeWidth, color = entry._strokeArgb;
        final pass = entry._strokePass;
        _queueLine(canvas, line, x, y, pass, width, color, stroke, null);
      }
      if (fill != null) {
        _queueLine(canvas, line, x, y, 0, 0, entry._fillArgb, fill, null);
      }
    }
  }

  /// Queues [shadow] under all lines of [entry]: that of its letters, or of
  /// its outline when it is only that.
  void _queueShadow(
    Canvas canvas,
    Flut5TextDynamicEntry entry,
    Flut5ShadowSpec shadow,
  ) {
    final style = entry._fillPaint == null ? 1 : 0;
    final strokeWidth = style == 0 ? 0.0 : entry._strokeWidth;
    final lines = entry.lines;
    var y = entry._y;
    for (var l = 0; l < lines.length; l++) {
      if (l > 0) y += entry.lineHeight;
      final line = lines[l];
      final x = entry.startXOf(line);
      _queueShadowLine(canvas, line, x, y, style, strokeWidth, shadow);
    }
  }

  // ── Single lines ──────────────────────────────────────────────────────

  /// Starts text that is drawn line by line because it needs layers, a clip
  /// or a paint of its own in between. Returns the density its glyphs are
  /// rasterized at. The caller ends with [flush], and calls it before
  /// anything else is drawn.
  double beginLines(Canvas canvas, Flut5GlyphFont font, double spacing) {
    _begin(canvas);
    _place(font, spacing, 1, 0, 0, 0, 1);
    return _rasterScale;
  }

  /// Has the styles of [entry] count as seen this frame, without being asked
  /// to draw them natively: its paint wouldn't allow that.
  void countStyles(Flut5TextDynamicEntry entry) => _goesNative(entry);

  /// Queues [line] with its pen starting at ([x], [y]), as [paint] colours
  /// it. A paint an atlas can't apply is drawn with glyph by glyph.
  void drawLine(
    Canvas canvas,
    Flut5TextLine line,
    double x,
    double y,
    int paintingStyle,
    double strokeWidth,
    Paint paint,
  ) {
    _setTinted(canvas, true);
    if (isPlainPaint(paint)) {
      final color = paint.color.toARGB32();
      _queueLine(
        canvas,
        line,
        x,
        y,
        paintingStyle,
        strokeWidth,
        color,
        paint,
        null,
      );
    } else {
      _drawLineAlone(canvas, line, x, y, paintingStyle, strokeWidth, paint);
    }
  }

  /// Queues [line] in white, for a layer to mask a gradient with.
  void drawMask(
    Canvas canvas,
    Flut5TextLine line,
    double x,
    double y,
    int paintingStyle,
    double strokeWidth,
  ) {
    _setTinted(canvas, false);
    _queueLine(
      canvas,
      line,
      x,
      y,
      paintingStyle,
      strokeWidth,
      0xFFFFFFFF,
      null,
      null,
    );
  }

  /// Queues the shadow of [line].
  void drawShadow(
    Canvas canvas,
    Flut5TextLine line,
    double x,
    double y,
    int paintingStyle,
    double strokeWidth,
    Flut5ShadowSpec shadow,
  ) {
    _setTinted(canvas, true);
    _queueShadowLine(canvas, line, x, y, paintingStyle, strokeWidth, shadow);
  }

  void _setTinted(Canvas canvas, bool isTinted) {
    if (isTinted == _isTinted) return;
    flush(canvas);
    _isTinted = isTinted;
  }

  /// Queues the glyphs of [line] with its pen starting at ([startX], [y]),
  /// tinted to [color].
  ///
  /// [paint] or [shadow] is where the colour comes from, for the glyphs the
  /// atlas can't take.
  void _queueLine(
    Canvas canvas,
    Flut5TextLine line,
    double startX,
    double y,
    int paintingStyle,
    double strokeWidth,
    int color,
    Paint? paint,
    Flut5ShadowSpec? shadow,
  ) {
    final glyphCount = line._glyphs.length;
    if (glyphCount == 0) return;
    _reserveSprites(glyphCount);
    final cache = _cache;
    final rasters = cache
        ._rastersOf(line, paintingStyle, strokeWidth, _rasterScale)
        ._rasters;
    final atlas = cache._atlas;
    final atlasGeneration = atlas._generation;
    final keepsWhole = _keepsWhole;
    final offsets = line._offsets;
    final spacing = _spacing;
    final foldA = _foldA, foldB = _foldB;
    final foldDx = _foldDx, foldDy = _foldDy;
    final grid = _grid;
    final isAligned = _isAligned;
    final snappedY = isAligned ? grid.snapY(foldA * y + foldDy) : 0.0;
    final colorEmoji = paintingStyle == 0 && paint != null
        ? line._colorEmoji
        : null;
    for (var i = 0; i < glyphCount; i++) {
      final offset = spacing == 0
          ? offsets[i]
          : line.offsetWithSpacing(i, spacing);
      final penX = startX + offset;
      var snappedX = 0.0;
      var phase = 0;
      if (isAligned) {
        snappedX = grid.snapX(foldA * penX + foldDx);
        phase = grid.phase;
      }
      final place = i * Flut5TextCache.subpixelPhases + phase;
      var raster = rasters[place];
      if (raster == null || raster._hasLeftCache) {
        raster = rasters[place] = cache._rasterOf(
          line._glyphs[i],
          _font,
          paintingStyle,
          strokeWidth,
          phase,
          _rasterScale,
        );
      } else {
        cache._countUse(raster);
      }
      var slot = raster._atlasSlot;
      if (keepsWhole) {
        slot = _wholeSlotOf(raster);
      } else if (slot == null || slot._generation != atlasGeneration) {
        slot = atlas.slotOf(raster);
      }
      final keepsColors = colorEmoji != null && colorEmoji[i];
      if (slot == null) {
        final own = keepsColors
            ? _emojiPaint(color)
            : _tintPaint(paintingStyle, paint, shadow);
        _drawAlone(canvas, raster, penX, y, snappedX, snappedY, own);
        continue;
      }
      final double x, top;
      if (isAligned) {
        x = snappedX - foldA * (raster._rasterLeft - slot._cropLeft);
        top = snappedY - foldA * (raster._rasterTop - slot._cropTop);
      } else {
        final glyphX = penX - raster._rasterLeft + slot._cropLeft;
        final glyphY = y - raster._rasterTop + slot._cropTop;
        x = foldA * glyphX - foldB * glyphY + foldDx;
        top = foldB * glyphX + foldA * glyphY + foldDy;
      }
      _queueSprite(
        canvas,
        slot,
        raster._unitsPerPixel,
        x,
        top,
        keepsColors ? color | 0x00FFFFFF : color,
      );
    }
  }

  /// Queues the shadow of [line]. A hard shadow is a recoloured copy of the
  /// glyphs and lands on the pixel grid as they do. A soft one blits its
  /// baked silhouette where it falls: blurred, it has no edge to keep sharp.
  void _queueShadowLine(
    Canvas canvas,
    Flut5TextLine line,
    double startX,
    double y,
    int paintingStyle,
    double strokeWidth,
    Flut5ShadowSpec shadow,
  ) {
    _readShadow(shadow);
    final offsetX = _shadowX, offsetY = _shadowY, color = _shadowColor;
    if (!_shadowIsSoft) {
      _queueLine(
        canvas,
        line,
        startX + offsetX,
        y + offsetY,
        paintingStyle,
        strokeWidth,
        color,
        null,
        shadow,
      );
      return;
    }
    final glyphCount = line._glyphs.length;
    if (glyphCount == 0) return;
    _reserveSprites(glyphCount);
    final cache = _cache;
    final rasters = cache
        ._rastersOf(line, paintingStyle, strokeWidth, _rasterScale)
        ._rasters;
    final atlas = cache._atlas;
    final atlasGeneration = atlas._generation;
    final keepsWhole = _keepsWhole;
    final offsets = line._offsets;
    final spacing = _spacing;
    final foldA = _foldA, foldB = _foldB;
    final foldDx = _foldDx, foldDy = _foldDy;
    for (var i = 0; i < glyphCount; i++) {
      final offset = spacing == 0
          ? offsets[i]
          : line.offsetWithSpacing(i, spacing);
      final place = i * Flut5TextCache.subpixelPhases;
      var raster = rasters[place];
      if (raster == null || raster._hasLeftCache) {
        raster = rasters[place] = cache._rasterOf(
          line._glyphs[i],
          _font,
          paintingStyle,
          strokeWidth,
          0,
          _rasterScale,
        );
      } else {
        cache._countUse(raster);
      }
      final baked = identical(raster._lastShadow, shadow)
          ? raster._lastShadowRaster!
          : _bakedShadowOf(raster, shadow);
      var slot = baked._atlasSlot;
      if (keepsWhole) {
        slot = _wholeSlotOf(baked);
      } else if (slot == null || slot._generation != atlasGeneration) {
        slot = atlas.slotOf(baked);
      }
      final glyphX =
          startX +
          offset +
          offsetX -
          raster._rasterLeft -
          baked._pad +
          (slot == null ? 0.0 : slot._cropLeft);
      final glyphY =
          y +
          offsetY -
          raster._rasterTop -
          baked._pad +
          (slot == null ? 0.0 : slot._cropTop);
      final x = foldA * glyphX - foldB * glyphY + foldDx;
      final top = foldB * glyphX + foldA * glyphY + foldDy;
      if (slot != null) {
        _queueSprite(canvas, slot, raster._unitsPerPixel, x, top, color);
      } else {
        flush(canvas);
        _drawImage(
          canvas,
          baked.image,
          baked.srcRect,
          x,
          top,
          baked.size.width,
          baked.size.height,
          shadow.textTintPaint,
        );
      }
    }
  }

  // What the loops need of the shadow last drawn. A shadow is the same object
  // for as long as the sketch leaves it alone.
  Flut5ShadowSpec? _shadow;
  double _shadowX = 0;
  double _shadowY = 0;
  int _shadowColor = 0;
  bool _shadowIsSoft = false;

  void _readShadow(Flut5ShadowSpec shadow) {
    if (identical(shadow, _shadow)) return;
    _shadow = shadow;
    _shadowX = shadow.offset.dx;
    _shadowY = shadow.offset.dy;
    _shadowColor = shadow.color.toARGB32();
    _shadowIsSoft = shadow.blur > 0 || shadow.spread > 0;
  }

  Flut5ShadowRaster _bakedShadowOf(
    Flut5CachedText raster,
    Flut5ShadowSpec shadow,
  ) {
    final baked = shadow.resolveBakedShadow(raster)!;
    raster._lastShadow = shadow;
    return baked;
  }

  // ── Glyphs drawn on their own ─────────────────────────────────────────

  final Paint _maskPaint = Paint();
  final Paint _emojiBlitPaint = Paint();
  int _emojiAlpha = 255;
  final Flut5GlyphTint _fillTint = Flut5GlyphTint();
  final Flut5GlyphTint _strokeTint = Flut5GlyphTint();

  static final Float64List _matrix = Float64List(16)
    ..[10] = 1
    ..[15] = 1;

  /// The last paint [isPlainPaint] said yes to. Queued paints are never
  /// changed, so the same object means the same answer.
  static Paint? _lastPlainPaint;

  /// Whether [paint] is nothing but a colour blended over what is there, as
  /// far as an atlas can go.
  static bool isPlainPaint(Paint paint) {
    if (identical(paint, _lastPlainPaint)) return true;
    final isPlain = paint.blendMode == BlendMode.srcOver && _isOnlyColor(paint);
    if (isPlain) _lastPlainPaint = paint;
    return isPlain;
  }

  static bool _isOnlyColor(Paint paint) =>
      paint.shader == null &&
      paint.maskFilter == null &&
      paint.colorFilter == null &&
      paint.imageFilter == null;

  /// The paint that gives a white raster the colour of [shadow] or [paint],
  /// or leaves it white when there is neither.
  Paint _tintPaint(int paintingStyle, Paint? paint, Flut5ShadowSpec? shadow) {
    if (shadow != null) return shadow.textTintPaint;
    final quality = _cache.textBlitQuality;
    if (paint == null) return _maskPaint..filterQuality = quality;
    return (paintingStyle == 0 ? _fillTint : _strokeTint).of(paint, quality);
  }

  /// The paint that draws an emoji in its own colours at the opacity of
  /// [color].
  Paint _emojiPaint(int color) {
    final alpha = (color >> 24) & 0xFF;
    if (alpha != _emojiAlpha) {
      _emojiAlpha = alpha;
      _emojiBlitPaint.colorFilter = alpha == 255
          ? null
          : ColorFilter.mode(
              Color.fromARGB(alpha, 255, 255, 255),
              BlendMode.modulate,
            );
    }
    return _emojiBlitPaint..filterQuality = _cache.textBlitQuality;
  }

  /// Draws [line] a glyph at a time, for a [paint] an atlas can't apply.
  void _drawLineAlone(
    Canvas canvas,
    Flut5TextLine line,
    double startX,
    double y,
    int paintingStyle,
    double strokeWidth,
    Paint paint,
  ) {
    final snappedY = _isAligned ? _grid.snapY(_foldA * y + _foldDy) : 0.0;
    for (var i = 0; i < line._glyphs.length; i++) {
      final penX = startX + line.offsetWithSpacing(i, _spacing);
      var snappedX = 0.0;
      var phase = 0;
      if (_isAligned) {
        snappedX = _grid.snapX(_foldA * penX + _foldDx);
        phase = _grid.phase;
      }
      final raster = _cache.lineGlyph(
        line,
        i,
        _font,
        paintingStyle,
        strokeWidth,
        phase,
        _rasterScale,
      );
      final tint = _tintPaint(paintingStyle, paint, null);
      _drawAlone(canvas, raster, penX, y, snappedX, snappedY, tint);
    }
  }

  /// Draws [raster] in a call of its own, with its pen at ([penX], [y]): it
  /// is too big for the atlas, found no room on it, or has a [paint] of its
  /// own.
  void _drawAlone(
    Canvas canvas,
    Flut5CachedText raster,
    double penX,
    double y,
    double snappedX,
    double snappedY,
    Paint paint,
  ) {
    flush(canvas);
    final double x, top;
    if (_isAligned) {
      x = snappedX - _foldA * raster._rasterLeft;
      top = snappedY - _foldA * raster._rasterTop;
    } else {
      final glyphX = penX - raster._rasterLeft;
      final glyphY = y - raster._rasterTop;
      x = _foldA * glyphX - _foldB * glyphY + _foldDx;
      top = _foldB * glyphX + _foldA * glyphY + _foldDy;
    }
    _drawImage(
      canvas,
      raster.image,
      raster.srcRect,
      x,
      top,
      raster.blitWidth,
      raster.blitHeight,
      paint,
    );
  }

  /// Draws [image] with its corner at ([x], [y]) under the fold's rotation
  /// and scale.
  void _drawImage(
    Canvas canvas,
    ui.Image image,
    Rect source,
    double x,
    double y,
    double width,
    double height,
    Paint paint,
  ) {
    if (_foldB == 0 && _foldA > 0) {
      canvas.drawImageRect(
        image,
        source,
        Rect.fromLTWH(x, y, width * _foldA, height * _foldA),
        paint,
      );
      return;
    }
    canvas.save();
    canvas.transform(_foldMatrix(x, y));
    canvas.drawImageRect(
      image,
      source,
      Rect.fromLTWH(0, 0, width, height),
      paint,
    );
    canvas.restore();
  }

  /// The fold's rotation and scale, [scale] times as large and moving to
  /// ([x], [y]), as a matrix.
  Float64List _foldMatrix(double x, double y, [double scale = 1]) => _matrix
    ..[0] = _foldA * scale
    ..[1] = _foldB * scale
    ..[4] = -_foldB * scale
    ..[5] = _foldA * scale
    ..[12] = x
    ..[13] = y;

  // ── Text the platform draws ───────────────────────────────────────────

  final Paint _nativeFill = Paint();
  final Paint _nativeStroke = Paint()..style = PaintingStyle.stroke;

  /// Whether [entry], which has no shadow, skips the glyph cache. Both passes
  /// are asked, so each counts as seen this frame.
  ///
  /// Not in a blend mode: Impeller draws the edges of the platform's letters
  /// differently in SCREEN, and they would change when a size starts to animate.
  bool _goesNative(Flut5TextDynamicEntry entry) {
    final fillIsNative =
        entry._fillPaint != null &&
        _cache.drawsNatively(_font, 0, 0, _rasterScale, _requestedScale);
    final strokeIsNative =
        entry._strokePaint != null &&
        _cache.drawsNatively(
          _font,
          entry._strokePass,
          entry._strokeWidth,
          _rasterScale,
          _requestedScale,
        );
    return (fillIsNative || strokeIsNative) &&
        _atlasPaint.blendMode == BlendMode.srcOver;
  }

  /// Draws [entry] through the platform's text renderer, each line's outline
  /// beneath its letters.
  void _paintNatively(Canvas canvas, Flut5TextDynamicEntry entry) {
    if (canvas is Flut5MeshCanvas) return canvas.fail();
    final stroke = entry._strokePaint, fill = entry._fillPaint;
    if (fill != null) _nativeFill.color = fill.color;
    final foregrounds = [
      if (stroke != null)
        ...Flut5LetterPass.paintsOf(
          entry._strokePass,
          _nativeStroke..color = stroke.color,
          entry._strokeWidth,
          _cache.pixelRatio * _requestedScale,
        ),
      if (fill != null) _nativeFill,
    ];
    if (entry._maxWidth == null) {
      _paintAsWritten(canvas, entry, foregrounds);
    } else {
      _paintWrapped(canvas, entry, foregrounds);
    }
  }

  /// Draws a paragraph for each line of text that has no wrapping. Works
  /// without the per-glyph layout, which for a size that animates would be
  /// measured to be used once.
  void _paintAsWritten(
    Canvas canvas,
    Flut5TextDynamicEntry entry,
    List<Paint> foregrounds,
  ) {
    final spacing = entry.spacing;
    final align = entry._align;
    final text = entry._text;
    final lines = text.contains('\n') ? text.split('\n') : [text];
    var y = entry._y;
    for (var l = 0; l < lines.length; l++) {
      if (l > 0) y += entry.lineHeight;
      final line = lines[l];
      if (line.isEmpty) continue;
      var startX = entry._x;
      for (var p = 0; p < foregrounds.length; p++) {
        final sized = _sizedLineOf(line, foregrounds[p], spacing);
        if (p == 0) {
          // The paragraph counts spacing after the last glyph too; the
          // line's width, which alignment goes by, doesn't.
          final width = sized._width * _scaleOf(sized) - spacing;
          if (align == TextAlign.center) {
            startX -= width / 2;
          } else if (align == TextAlign.right || align == TextAlign.end) {
            startX -= width;
          }
        }
        // A paragraph puts half the spacing before each glyph; the glyph
        // route starts its first glyph on the pen.
        _drawSized(canvas, sized, startX - spacing / 2, y);
      }
    }
  }

  void _paintWrapped(
    Canvas canvas,
    Flut5TextDynamicEntry entry,
    List<Paint> foregrounds,
  ) {
    final spacing = entry._letterSpacing ?? 0;
    final lines = entry.lines;
    var y = entry._y;
    for (var l = 0; l < lines.length; l++) {
      if (l > 0) y += entry.lineHeight;
      final line = lines[l];
      if (line._glyphs.isEmpty) continue;
      final startX = entry.startXOf(line);
      for (final foreground in foregrounds) {
        final sized = _sizedLineOf(line.sourceText, foreground, spacing);
        _drawSized(canvas, sized, startX - spacing / 2, y);
      }
    }
  }

  /// [text] laid out as a line, in the size it is drawn in or one that does for
  /// many. Outlines and spacing don't grow with the letters, so with them it is
  /// the size it is drawn in.
  _SizedLine _sizedLineOf(String text, Paint foreground, double spacing) {
    final isScalable = spacing == 0 && foreground.style == PaintingStyle.fill;
    final pixels = _font.size * _requestedScale * _cache.pixelRatio;
    final font = isScalable
        ? _font._typeface._lineFontFor(text, _font, pixels)
        : _font;
    return _cache._sizedLineOf(font, text, foreground, spacing);
  }

  /// How much larger than it was laid out [line] is drawn, before the fold.
  double _scaleOf(_SizedLine line) => _font.size / line._font.size;

  /// Draws [line] in the size of the text, with its corner at ([x], [y]) before
  /// the fold.
  void _drawSized(Canvas canvas, _SizedLine line, double x, double y) {
    final scale = _scaleOf(line);
    if (scale == 1 && _foldA == 1 && _foldB == 0) {
      canvas.drawParagraph(line._paragraph, Offset(x + _foldDx, y + _foldDy));
      return;
    }
    final top = y + line._shiftAt(scale);
    canvas
      ..save()
      ..transform(
        _foldMatrix(
          _foldA * x - _foldB * top + _foldDx,
          _foldB * x + _foldA * top + _foldDy,
          scale,
        ),
      )
      ..drawParagraph(line._paragraph, Offset.zero)
      ..restore();
  }
}
