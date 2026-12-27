part of 'flut5_text_cache.dart';

/// White pixels that are tinted as they are drawn: a glyph, a whole text, or
/// the silhouette of a shadow.
///
/// They are in an image together with others — see [_RasterSheet].
abstract class _Raster(
  final int _pixelWidth,
  final int _pixelHeight,

  /// Pixels per logical pixel of text.
  final double pixelsPerUnit,
) {
  final double _unitsPerPixel = 1 / pixelsPerUnit;

  late final _RasterSheet _sheet;
  int _sheetX = 0;
  int _sheetY = 0;

  /// The image the pixels are in, at [srcRect].
  ui.Image get image => _sheet._made();

  late final Rect srcRect = Rect.fromLTWH(
    _sheetX.toDouble(),
    _sheetY.toDouble(),
    _pixelWidth.toDouble(),
    _pixelHeight.toDouble(),
  );

  // The part that isn't empty, with a pixel of room around it where there is
  // one. All of it until [_findInk] has looked.
  int _inkLeft = 0;
  int _inkTop = 0;
  int _inkWidth = _pixelWidth;
  int _inkHeight = _pixelHeight;
  bool _inkIsKnown = false;

  /// Where its sprites come from, as [_GlyphAtlas.slotOf] last answered.
  Flut5GlyphAtlasSlot? _atlasSlot;

  /// Its place on a page of the atlas, drawn there yet or not.
  Flut5GlyphAtlasSlot? _pageSlot;

  /// Whether it is among [_GlyphAtlas._newcomers].
  bool _isNewcomer = false;
  bool _isDisposed = false;

  /// Where its sprites come from, or `null` if it has never been drawn as one
  /// or is too big for that.
  Flut5GlyphAtlasSlot? get atlasSlot => _atlasSlot;

  /// All of it, on its sheet.
  late final Flut5GlyphAtlasSlot _wholeSlot = Flut5GlyphAtlasSlot._(
    this,
    _sheet,
    srcRect.left,
    srcRect.top,
    srcRect.right,
    srcRect.bottom,
  );

  int get _pixelBytes => _pixelWidth * _pixelHeight * 4;

  static const int _most = Flut5GlyphAtlasPage.maxGlyphExtent;

  bool get _isTooBigForSprites => _pixelWidth > _most || _pixelHeight > _most;
  bool get _inkIsTooBig => _inkWidth > _most || _inkHeight > _most;

  /// Draws the pixels onto a canvas where a unit is a pixel.
  void _draw(Canvas canvas);

  /// Frees what only [_draw] needs: the image is made.
  void _finishDrawing() {}

  void _dispose() {
    _isDisposed = true;
    _atlasSlot = null;
    _sheet._lose();
  }

  /// The part that isn't empty, on its sheet.
  Rect get _inkRect => Rect.fromLTWH(
    (_sheetX + _inkLeft).toDouble(),
    (_sheetY + _inkTop).toDouble(),
    _inkWidth.toDouble(),
    _inkHeight.toDouble(),
  );

  /// Whether a page has been drawn with it.
  bool get _isOnPage {
    final slot = _pageSlot;
    return slot != null && slot._isDrawn && slot.isValid;
  }

  /// Finds the part that isn't empty in [bytes], the pixels of its sheet,
  /// [stride] of them in a row.
  void _findInk(Uint8List bytes, int stride) {
    _inkIsKnown = true;
    final width = _pixelWidth;
    final firstAlpha = (_sheetY * stride + _sheetX) * 4 + 3;
    final rowBytes = stride * 4;

    bool rowIsEmpty(int y) {
      final row = firstAlpha + y * rowBytes;
      for (var x = 0; x < width; x++) {
        if (bytes[row + x * 4] != 0) return false;
      }
      return true;
    }

    var top = 0;
    var bottom = _pixelHeight;
    while (top < bottom && rowIsEmpty(top)) {
      top++;
    }
    while (bottom > top && rowIsEmpty(bottom - 1)) {
      bottom--;
    }
    var left = width;
    var right = 0;
    for (var y = top; y < bottom; y++) {
      final row = firstAlpha + y * rowBytes;
      for (var x = 0; x < left; x++) {
        if (bytes[row + x * 4] != 0) left = x;
      }
      for (var x = width - 1; x >= right; x--) {
        if (bytes[row + x * 4] != 0) right = x + 1;
      }
    }
    if (left >= right) {
      _inkWidth = _inkHeight = 1;
      return;
    }
    _inkLeft = math.max(left - 1, 0);
    _inkTop = math.max(top - 1, 0);
    _inkWidth = math.min(right + 1, width) - _inkLeft;
    _inkHeight = math.min(bottom + 1, _pixelHeight) - _inkTop;
  }
}

/// An image sprites are drawn from.
abstract class _SpriteImage() {
  ui.Image? image;
  int width = 0;
  int height = 0;
  int get _bytes => width * height * 4;

  /// [image], made first if it hasn't been.
  ui.Image _made();
}

/// The image new rasters are made in: those of a text in a new size, say, all
/// in one.
///
/// Making an image takes about as long for a letter as for a hundred of them;
/// on CanvasKit, which waits for the GPU and copies the pixels back each time,
/// 0.65 ms. So a raster is only given its place here, and the sheet is drawn
/// when the first one on it is needed, with all that were added by then.
///
/// Once all of them are on pages of the atlas, its image is only a copy that
/// takes memory, and most of it is empty. So [_letGoIfIdle] lets go of it, and
/// it is made from the pages if it is needed again.
final class _RasterSheet({required final bool _isShared}) extends _SpriteImage {
  static const int _side = 1024;
  static const int _gutter = Flut5GlyphAtlasPage.gutter;

  /// The rasters on it. Those that are disposed of go now and then.
  final List<_Raster> _rasters = [];
  int _living = 0;

  /// Whether the pages hold what was on [image].
  bool _isOnPages = false;

  /// Whether nothing has asked for [image] since the last look at it.
  bool _isIdle = false;

  /// The last frame that asked for [image], and how many have to go by without
  /// that until it is let go.
  int _usedFrame = 0;
  int _framesToKeep = _firstFramesToKeep;
  static const int _firstFramesToKeep = 60;
  static const int _mostFramesToKeep = 3840;
  int _cursorX = 0;
  int _cursorY = 0;
  int _rowHeight = 0;
  bool _wasRead = false;

  /// Gives [raster] a place. Whether there was one: the first gets it however
  /// big it is.
  bool _add(_Raster raster) {
    if (image != null || _isOnPages) return false;
    final w = raster._pixelWidth, h = raster._pixelHeight;
    if (_rasters.isNotEmpty) {
      if (_cursorX + w > _side) {
        _cursorX = 0;
        _cursorY += _rowHeight + _gutter;
        _rowHeight = 0;
      }
      if (w > _side || _cursorY + h > _side) return false;
    }
    raster
      .._sheet = this
      .._sheetX = _cursorX
      .._sheetY = _cursorY;
    _rasters.add(raster);
    _living++;
    width = math.max(width, _cursorX + w);
    height = math.max(height, _cursorY + h);
    _cursorX += w + _gutter;
    _rowHeight = math.max(_rowHeight, h);
    return true;
  }

  @override
  ui.Image _made() {
    final cache = Flut5TextCache.instance;
    _usedFrame = cache._frame;
    if (_isIdle) {
      _isIdle = false;
      _framesToKeep = math.min(_framesToKeep * 2, _mostFramesToKeep);
    }
    final made = image;
    if (made != null) return made;
    cache._atlas._sheets.add(this);
    return image = _isOnPages ? _drawFromPages() : _draw();
  }

  /// Whether it has no image, or only one that is disposed of.
  bool get _isGone => image == null || _living == 0;

  /// Lets go of the image if nobody needs it: it hasn't been asked for in a
  /// while, and all that is on it is on pages too.
  ///
  /// Not where a page goes on drawing from it, see [pictureImagesReplay]. There
  /// only the GPU can do without its pixels.
  void _letGoIfIdle(int frame) {
    if (_isGone || _isIdle || frame - _usedFrame < _framesToKeep) return;
    _rasters.removeWhere((raster) => raster._isDisposed);
    if (!_rasters.every((raster) => raster._isOnPage)) return;
    _isIdle = true;
    Flut5SkiaCache.noteUnused(_bytes);
    if (pictureImagesReplay) return;
    image?.dispose();
    image = null;
    _isOnPages = true;
  }

  /// Makes the image again if it was let go, before the pages that have its
  /// pixels go.
  void _restore() {
    if (_isOnPages) _made();
  }

  /// The image as it was. Around the ink, which the pages have, it was empty.
  ui.Image _drawFromPages() {
    _isOnPages = false;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (final raster in _rasters) {
      if (raster._isDisposed) continue;
      final slot = raster._pageSlot!;
      canvas.drawImageRect(
        slot.page!.image!,
        slot._rect,
        raster._inkRect,
        _GlyphAtlas._copyPaint,
      );
    }
    final picture = recorder.endRecording();
    try {
      return Flut5PictureImages.make(picture, width, height);
    } finally {
      picture.dispose();
    }
  }

  ui.Image _draw() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    if (_rasters.length == 1) {
      _rasters.single._draw(canvas);
    } else {
      for (final raster in _rasters) {
        if (raster._isDisposed) continue;
        // As cut off as it would be by the edges of an image of its own.
        canvas
          ..save()
          ..clipRect(raster.srcRect)
          ..translate(raster.srcRect.left, raster.srcRect.top);
        raster._draw(canvas);
        canvas.restore();
      }
    }
    final picture = recorder.endRecording();
    final ui.Image made;
    try {
      made = Flut5PictureImages.make(picture, width, height);
    } finally {
      picture.dispose();
    }
    for (final raster in _rasters) {
      raster._finishDrawing();
    }
    return made;
  }

  /// Takes a raster off it, and frees the image with the last.
  void _lose() {
    if (--_living > 0) return;
    if (image != null && !_isIdle) Flut5SkiaCache.noteUnused(_bytes);
    image?.dispose();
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
class Flut5GlyphAtlasPage() extends _SpriteImage {
  static const int compactExtent = 1024;
  static const int maxExtent = 4096;
  static const int maxGlyphExtent = 512;
  static const int gutter = 2;

  int _cursorX = gutter;
  int _cursorY = gutter;
  int _shelfHeight = 0;
  bool _expanded = false;
  final List<_AtlasShelf> _shelves = [];
  int _rightStripY = gutter;

  /// The part filled in rows, before there are shelves next to it and below.
  int _rowsWidth = compactExtent;
  int _rowsHeight = compactExtent;
  int _compactDoneY = compactExtent;
  int _bottomStripY = compactExtent + gutter;
  int _maxUsedX = gutter;
  int _maxUsedY = gutter;
  int _usedPixels = 0;
  int _deadPixels = 0;

  /// The slots whose pixels [image] doesn't hold yet.
  final List<Flut5GlyphAtlasSlot> _waitingSlots = [];

  /// The slots whose pixels it does hold.
  final List<Flut5GlyphAtlasSlot> _drawnSlots = [];

  // Sprites only come from a page once it has been drawn.
  @override
  ui.Image _made() => image!;

  /// The size [image] takes to hold everything reserved on the page.
  (int, int) get _extent => (
    _extentFor(math.max(_maxUsedX, width)),
    _extentFor(math.max(_maxUsedY, height)),
  );

  static const int _extentStep = 128;
  static const int _minExtent = 256;
  static const int _leastPixels = _minExtent * _minExtent;

  static int _extentFor(int minSize) =>
      ((minSize + _extentStep - 1) ~/ _extentStep * _extentStep).clamp(
        _minExtent,
        maxExtent,
      );

  /// Has the rows be [width] pixels wide, and as many as fit on a page.
  void _startRows(int width) {
    _rowsWidth = width;
    _rowsHeight = maxExtent;
  }

  /// Ends the rows with the last one there is.
  void _endRows() => _rowsHeight = _extent.$2;

  /// Finds room for [w] × [h] pixels in rows from the top left corner. `null`
  /// once there is none.
  (int, int)? _placeInRows(int w, int h) {
    if (_cursorX + w + gutter > _rowsWidth) {
      _cursorX = gutter;
      _cursorY += _shelfHeight + gutter;
      _shelfHeight = 0;
    }
    if (_cursorY + h + gutter > _rowsHeight ||
        _cursorX + w + gutter > _rowsWidth) {
      return null;
    }
    final place = (_cursorX, _cursorY);
    _cursorX += w + gutter;
    if (h > _shelfHeight) _shelfHeight = h;
    return place;
  }

  /// Finds room for [w] × [h] pixels on a page that has outgrown its rows.
  (int, int)? _placeOnShelf(int w, int h) {
    final shelves = _shelves;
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
    if (_rightStripY + shelfH + gutter <= _compactDoneY &&
        _rowsWidth + gutter + w + gutter <= maxExtent) {
      final left = _rowsWidth + gutter;
      final top = _rightStripY;
      shelves.add(_AtlasShelf(left + w + gutter, top, shelfH, maxExtent));
      _rightStripY = top + shelfH + gutter;
      return (left, top);
    }
    if (_bottomStripY + shelfH + gutter <= maxExtent &&
        gutter + w + gutter <= maxExtent) {
      const left = gutter;
      final top = _bottomStripY;
      shelves.add(_AtlasShelf(left + w + gutter, top, shelfH, maxExtent));
      _bottomStripY = top + shelfH + gutter;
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

  /// Opens the room past the rows for [_placeOnShelf].
  void _expand() {
    final compactDoneY = _cursorY + _shelfHeight + gutter;
    _compactDoneY = math.min(compactDoneY, _rowsHeight);
    _bottomStripY = _compactDoneY;
    _expanded = true;
  }

  /// Has all its glyphs placed by [_placeOnShelf].
  void _startExpanded() {
    _compactDoneY = _rightStripY = _bottomStripY = gutter;
    _expanded = true;
  }
}

/// Where a sprite's pixels are: the place of a raster on a page of the atlas
/// or, while it is new, on its sheet.
class Flut5GlyphAtlasSlot._(
  final _Raster _raster,
  final _SpriteImage _source,
  final double _left,
  final double _top,
  final double _right,
  final double _bottom, [

  /// How much was left out of the raster's empty margins at the left and the
  /// top, in logical pixels.
  final double _cropLeft = 0.0,
  final double _cropTop = 0.0,
]) {
  /// The page it is on, or `null` while its raster is on the sheet it was made
  /// on.
  Flut5GlyphAtlasPage? get page {
    final source = _source;
    return source is Flut5GlyphAtlasPage ? source : null;
  }

  Rect get _rect => Rect.fromLTRB(_left, _top, _right, _bottom);

  double get left => _left;
  double get top => _top;
  double get right => _right;
  double get bottom => _bottom;

  bool get isValid => _generation == Flut5TextCache.instance._atlas._generation;

  /// The generation of the atlas it was given out for. Clearing the atlas
  /// starts another, which ends every slot there was.
  int _generation = 0;

  /// Set when its raster is gone: there is nothing left to put on the page.
  bool _isDead = false;

  /// Whether its page has been drawn with it.
  bool _isDrawn = false;

  /// The slot on an older page that has its pixels, until this one's page is
  /// drawn.
  Flut5GlyphAtlasSlot? _movedFrom;
}

/// Keeps rasters in few images, so that text takes few calls to draw.
///
/// A new raster is drawn from the sheet it was made on. When the frame ends,
/// the atlas looks for the ink on it, reserves room for that on a page, and
/// once it is worth it draws the page again with all that came in. From the
/// next frame on sprites come from the page, where they are next to each other
/// and without their empty margins, which are most of a letter's pixels.
///
/// Pages change between frames only. A sprite looks the same whether it comes
/// from a page or a sheet.
final class _GlyphAtlas() {
  static const int _firstPageLimit = 4;
  static const int _pageBytes =
      Flut5GlyphAtlasPage.maxExtent * Flut5GlyphAtlasPage.maxExtent * 4;
  static const int _framesBetweenRebuilds = 120;

  /// Page pixels that take as long to redraw as one sprite drawn in a call
  /// of its own. On CanvasKit, where a new page image is read back from the
  /// GPU, a million pixels take around 4 ms and a call around 4 µs.
  static const int _pagePixelsPerSprite = 1024;

  /// How long pages wait for rasters whose ink isn't known yet, so that those
  /// coming in together take one redraw.
  static const int _framesToWait = 30;

  /// How many sheets are read at once where that isn't urgent.
  static const int _calmReads = 2;

  /// Calls that take as long as reading a sheet holds up a frame.
  static const int _runsPerRead = 500;

  static final Paint _copyPaint = Paint()
    ..blendMode = BlendMode.src
    ..filterQuality = FilterQuality.none;

  static Flut5TextCache get _cache => Flut5TextCache.instance;

  final List<Flut5GlyphAtlasPage> _pages = [];
  int _generation = 0;
  int _pageLimit = _firstPageLimit;
  bool _filledThisFrame = false;
  bool _limitWarned = false;
  bool _needsCompaction = false;
  int _lastRebuildFrame = 0;

  /// The sheets that have an image, and some that had one.
  final List<_RasterSheet> _sheets = [];

  /// How many frames go by from one look for sheets nobody needs to the next.
  static const int _framesBetweenLooks = 30;

  /// The sheets new rasters go on. A shadow's silhouette is drawn from the
  /// image of its glyph, so it can't be in the same one.
  _RasterSheet _glyphSheet = _RasterSheet(isShared: true);
  _RasterSheet _shadowSheet = _RasterSheet(isShared: true);

  /// Rasters drawn as sprites that have no room on a page yet.
  final List<_Raster> _newcomers = [];

  /// Sprites drawn from sheets since the pages were last drawn.
  int _spritesFromSheets = 0;
  int _framesWaited = 0;

  /// Calls this frame has taken to draw from sheets.
  int _runsFromSheets = 0;

  // Reads of sheets that haven't answered. Those from before the atlas was
  // last reset don't count any more.
  int _readsInFlight = 0;
  int _resets = 0;

  /// Gives [raster] a place on a sheet, one of its own unless it
  /// [sharesSheet].
  void addToSheet(_Raster raster, {required bool sharesSheet}) {
    if (!sharesSheet) {
      _RasterSheet(isShared: false)
        .._add(raster)
        .._made();
      return;
    }
    final isShadow = raster is Flut5ShadowRaster;
    if ((isShadow ? _shadowSheet : _glyphSheet)._add(raster)) return;
    final next = _RasterSheet(isShared: true).._add(raster);
    if (isShadow) {
      _shadowSheet = next;
    } else {
      _glyphSheet = next;
    }
  }

  /// Where the sprites of [raster] come from. `null` when it is too big and
  /// has to be drawn on its own.
  Flut5GlyphAtlasSlot? slotOf(_Raster raster) {
    final slot = raster._atlasSlot;
    if (slot != null && slot._generation == _generation) return slot;
    // One that is too big for sprites asks in every frame until its page is
    // drawn. Its place there is reserved long before that.
    final hasPlace = raster._pageSlot?._generation == _generation;
    if (!hasPlace &&
        !raster._isNewcomer &&
        !(raster._inkIsKnown && raster._inkIsTooBig)) {
      raster._isNewcomer = true;
      _newcomers.add(raster);
    }
    if (raster._isTooBigForSprites) {
      // Without its empty margins it may not be.
      _noteRunFromSheet(1);
      return raster._atlasSlot = null;
    }
    return raster._atlasSlot = raster._wholeSlot.._generation = _generation;
  }

  /// Counts a call that drew [sprites] from a sheet.
  void _noteRunFromSheet(int sprites) {
    _spritesFromSheets += sprites;
    _runsFromSheets++;
  }

  /// Takes care of the pages once a frame has been drawn.
  void endFrame() {
    if (_needsCompaction && !pictureImagesReplay) {
      _repack();
    } else if (_needsCompaction || _cache._cache.isEmpty && _pages.isNotEmpty) {
      // Every glyph has its sheet then, and goes on a page if it is drawn again.
      clear();
    }
    if (_newcomers.isNotEmpty) {
      _reserveRoom();
      _lookForInk();
    }
    _drawPagesIfWorthIt();
    _growIfFilled();
    _runsFromSheets = 0;
    if (_cache._frame % _framesBetweenLooks == 0) _letGoOfSheets();
  }

  /// Frees the images of sheets nobody needs.
  void _letGoOfSheets() {
    for (final sheet in _sheets) {
      sheet._letGoIfIdle(_cache._frame);
    }
    _sheets.removeWhere((sheet) => sheet._isGone);
  }

  /// Reserves room on the pages for the newcomers whose ink is known.
  void _reserveRoom() {
    final mayGrow = _pageLimit < _pageCeiling;
    var waiting = 0;
    for (var i = 0; i < _newcomers.length; i++) {
      final raster = _newcomers[i];
      if (raster._isDisposed) continue;
      if (raster._inkIsKnown &&
          (raster._inkIsTooBig || _reserve(raster) || !mayGrow)) {
        raster._isNewcomer = false;
      } else {
        _newcomers[waiting++] = raster;
      }
    }
    _newcomers.length = waiting;
  }

  /// Starts reading the sheets of newcomers to find where their ink is.
  ///
  /// Usually a few at a time, so that no frame has to wait long. All at once
  /// when sprites jump between sheets so much that the calls cost more than
  /// the wait.
  void _lookForInk() {
    final most = math.max(_calmReads, _runsFromSheets ~/ _runsPerRead);
    for (final raster in _newcomers) {
      if (_readsInFlight >= most) return;
      if (!raster._sheet._wasRead) _readInk(raster._sheet);
    }
  }

  Future<void> _readInk(_RasterSheet sheet) async {
    sheet._wasRead = true;
    final resets = _resets;
    _readsInFlight++;
    ByteData? pixels;
    try {
      pixels = await sheet._made().toByteData();
    } catch (_) {
      // Without their pixels the rasters go on the pages whole.
    }
    if (resets == _resets) _readsInFlight--;
    final bytes = pixels == null ? null : Uint8List.sublistView(pixels);
    final isWhole = bytes?.length == sheet.width * sheet.height * 4;
    for (final raster in sheet._rasters) {
      if (raster._isDisposed) continue;
      if (isWhole) {
        raster._findInk(bytes!, sheet.width);
      } else {
        raster._inkIsKnown = true;
      }
    }
  }

  /// Draws the pages that rasters are waiting for, if that costs no more than
  /// drawing sprites from sheets has since the last time.
  ///
  /// Redrawing a page costs by its size, whatever was added to it. Text that
  /// keeps bringing in a few new glyphs then doesn't redraw whole pages in
  /// every frame.
  void _drawPagesIfWorthIt() {
    var pixels = 0, allPixels = 0, usedPixels = 0, drawnSlots = 0;
    for (final page in _pages) {
      final (width, height) = page._extent;
      allPixels += width * height;
      usedPixels += page._usedPixels - page._deadPixels;
      drawnSlots += page._drawnSlots.length;
      if (page._waitingSlots.isNotEmpty) pixels += width * height;
    }
    if (pixels == 0) return;
    final enoughPixels = math.max(
      Flut5GlyphAtlasPage._leastPixels,
      _mostPixelsPerUsed * usedPixels,
    );
    final repacks = allPixels > enoughPixels && drawnSlots <= _mostSlotsToMove;
    if (repacks) pixels = math.min(pixels, enoughPixels);
    if (_spritesFromSheets * _pagePixelsPerSprite < pixels) return;
    if (_newcomers.isNotEmpty && ++_framesWaited < _framesToWait) return;
    if (repacks || drawnSlots == 0) {
      _repack();
    } else {
      for (final page in _pages) {
        if (page._waitingSlots.isNotEmpty) _drawPage(page);
      }
    }
    _spritesFromSheets = 0;
    _framesWaited = 0;
  }

  /// How many pixels pages may have for each that is used, before they are
  /// packed again when one of them is drawn.
  static const int _mostPixelsPerUsed = 2;

  /// Rasters that are copied one by one for that at most. A thousand take
  /// around a millisecond.
  static const int _mostSlotsToMove = 2000;

  /// The tallest are placed first, so that those in a row are of about the same
  /// height, in steps of so many pixels. Within a step they stay in the order
  /// they came in: letters drawn one after the other are drawn faster when they
  /// are close to each other.
  static const int _heightStep = 8;

  /// Puts all rasters there are on new pages, next to each other, and without
  /// the room of those that are gone.
  void _repack() {
    final old = _pages.toList();
    final byHeight = <List<_Raster>>[];
    var pixels = 0, widest = 0;
    const gutter = Flut5GlyphAtlasPage.gutter;
    for (final page in old) {
      for (final slot in page._drawnSlots.followedBy(page._waitingSlots)) {
        if (slot._isDead) continue;
        final raster = slot._raster;
        final step = raster._inkHeight ~/ _heightStep;
        while (byHeight.length <= step) {
          byHeight.add([]);
        }
        byHeight[step].add(raster);
        pixels += (raster._inkWidth + gutter) * (raster._inkHeight + gutter);
        widest = math.max(widest, raster._inkWidth);
      }
    }
    _pages.clear();
    _needsCompaction = false;
    _generation++;
    if (byHeight.isEmpty) return old.forEach(_dropPage);

    // About as wide as high. Rows don't end quite at the edge.
    final width = math.max(
      math.sqrt(pixels * 1.05).ceil(),
      widest + 2 * gutter,
    );
    _pages.add(
      Flut5GlyphAtlasPage().._startRows(Flut5GlyphAtlasPage._extentFor(width)),
    );
    final withoutRoom = <_Raster>[];
    for (final raster in byHeight.reversed.expand((step) => step)) {
      final slot = raster._pageSlot!;
      if (!_reserve(raster)) {
        withoutRoom.add(raster);
      } else if (slot._isDrawn && !pictureImagesReplay) {
        // Where images replay their pictures, a page would go on holding the
        // one it is drawn from. There it is drawn from the sheets.
        raster._pageSlot!._movedFrom = slot;
      }
    }
    _pages.first._endRows();
    for (final page in _pages) {
      _drawPage(page);
    }
    // Before any of them loses its old place, which others are made from too.
    for (final raster in withoutRoom) {
      raster._sheet._restore();
    }
    for (final raster in withoutRoom) {
      raster._pageSlot = null;
    }
    old.forEach(_dropPage);
  }

  /// Draws [page]'s image again with its waiting slots added.
  void _drawPage(Flut5GlyphAtlasPage page) {
    final (width, height) = page._extent;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );
    final previous = page.image;
    page._drawnSlots.removeWhere((slot) => slot._isDead);
    if (pictureImagesReplay) {
      _drawSlots(canvas, page._drawnSlots);
    } else if (previous != null) {
      canvas.drawImage(previous, Offset.zero, _copyPaint);
    }
    _drawSlots(canvas, page._waitingSlots);
    page._drawnSlots.addAll(page._waitingSlots);
    final picture = recorder.endRecording();
    page.image = Flut5PictureImages.make(picture, width, height);
    picture.dispose();
    // Pictures already recorded hold on to the image they draw.
    if (previous != null) {
      previous.dispose();
      Flut5SkiaCache.noteUnused(page._bytes);
    }
    page.width = width;
    page.height = height;
    page._waitingSlots.clear();
  }

  static void _drawSlots(Canvas canvas, List<Flut5GlyphAtlasSlot> slots) {
    for (final slot in slots) {
      if (slot._isDead) continue;
      final raster = slot._raster;
      final from = slot._movedFrom;
      if (from == null) {
        canvas.drawImageRect(
          raster.image,
          raster._inkRect,
          slot._rect,
          _copyPaint,
        );
      } else {
        canvas.drawImageRect(
          from.page!.image!,
          from._rect,
          slot._rect,
          _copyPaint,
        );
        slot._movedFrom = null;
      }
      raster._atlasSlot = slot.._isDrawn = true;
    }
  }

  /// Reserves room on a page for the ink of [raster]. `false` when the pages
  /// are full.
  bool _reserve(_Raster raster) {
    final w = raster._inkWidth, h = raster._inkHeight;
    final room = _findRoom(w, h);
    if (room == null) {
      _filledThisFrame = true;
      return false;
    }
    final (page, left, top) = room;
    final right = left + w, bottom = top + h;
    const gutter = Flut5GlyphAtlasPage.gutter;
    page
      .._maxUsedX = math.max(page._maxUsedX, right + gutter)
      .._maxUsedY = math.max(page._maxUsedY, bottom + gutter)
      .._usedPixels += w * h;
    final slot = Flut5GlyphAtlasSlot._(
      raster,
      page,
      left.toDouble(),
      top.toDouble(),
      right.toDouble(),
      bottom.toDouble(),
      raster._inkLeft / raster.pixelsPerUnit,
      raster._inkTop / raster.pixelsPerUnit,
    ).._generation = _generation;
    raster._pageSlot = slot;
    page._waitingSlots.add(slot);
    return true;
  }

  /// Room for [w] × [h] pixels: on the last page while that is compact, then
  /// on any of those past it, oldest first, then on a page of its own.
  (Flut5GlyphAtlasPage, int, int)? _findRoom(int w, int h) {
    if (_pages.isEmpty) _pages.add(Flut5GlyphAtlasPage());
    final last = _pages.last;
    if (!last._expanded) {
      final place = last._placeInRows(w, h);
      if (place != null) return (last, place.$1, place.$2);
      last._expand();
    }
    for (final page in _pages) {
      if (!page._expanded) continue;
      final place = page._placeOnShelf(w, h);
      if (place != null) return (page, place.$1, place.$2);
    }
    if (_pages.length >= _pageLimit) return null;
    final page = Flut5GlyphAtlasPage().._startExpanded();
    final place = page._placeOnShelf(w, h);
    if (place == null) return null;
    _pages.add(page);
    return (page, place.$1, place.$2);
  }

  /// Lets go of the room [raster] has on a page.
  void release(_Raster raster) {
    final slot = raster._pageSlot;
    if (slot == null) return;
    slot._isDead = true;
    if (slot._generation != _generation) return;
    final page = slot.page!;
    page._deadPixels += raster._inkWidth * raster._inkHeight;
    if (page._deadPixels * 2 > page._usedPixels) _needsCompaction = true;
  }

  /// How many pages [Flut5TextCache.maxCacheBytes] allows.
  int get _pageCeiling =>
      math.max(_firstPageLimit, _cache.maxCacheBytes ~/ _pageBytes);

  /// After a frame with glyphs that didn't fit: more pages, or at the ceiling
  /// a periodic rebuild so the pages hold what is in use now.
  void _growIfFilled() {
    if (!_filledThisFrame) return;
    _filledThisFrame = false;
    final ceiling = _pageCeiling;
    if (_pageLimit < ceiling) {
      _pageLimit = math.min(_pageLimit * 2, ceiling);
      return;
    }
    if (!_limitWarned) {
      _limitWarned = true;
      Flut5Console.printLater(
        'text glyph atlas is full at $ceiling pages, so some glyphs draw one '
        'at a time. ${Flut5TextCache._quantizeAdvice}',
      );
    }
    final frame = _cache._frame;
    if (frame - _lastRebuildFrame >= _framesBetweenRebuilds) {
      _lastRebuildFrame = frame;
      clear();
    }
  }

  /// Drops every page; glyphs are packed again as they are next drawn.
  /// Pictures already recorded hold on to the images they draw.
  void clear() {
    // Their sheets have to be there again for that.
    for (final page in _pages) {
      for (final slot in page._drawnSlots) {
        if (!slot._isDead) slot._raster._sheet._restore();
      }
    }
    _pages
      ..forEach(_dropPage)
      ..clear();
    _needsCompaction = false;
    _generation++;
  }

  static void _dropPage(Flut5GlyphAtlasPage page) {
    if (page.image case final image?) {
      image.dispose();
      Flut5SkiaCache.noteUnused(page._bytes);
    }
    page.image = null;
    page._waitingSlots.clear();
    page._drawnSlots.clear();
  }

  /// Forgets about every raster: they have all been disposed of.
  void reset() {
    clear();
    _newcomers.clear();
    _sheets.clear();
    _glyphSheet = _RasterSheet(isShared: true);
    _shadowSheet = _RasterSheet(isShared: true);
    _spritesFromSheets = 0;
    _runsFromSheets = 0;
    _framesWaited = 0;
    _readsInFlight = 0;
    _resets++;
    _pageLimit = _firstPageLimit;
    _filledThisFrame = false;
    _limitWarned = false;
  }
}
