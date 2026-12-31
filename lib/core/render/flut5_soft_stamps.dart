import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'flut5_picture_images.dart';

/// What a shape looks like, apart from where it is and how it is turned.
class Flut5SoftLook(
  /// Where its own coordinates start, and where their x axis points.
  final double x,
  final double y,
  final double cos,
  final double sin,

  /// How large it is along both axes. The same twice if it can't be stretched
  /// one way only.
  final double width,
  final double height,

  /// Everything else that tells it from others: what isn't a length, lengths
  /// along the x axis and the y axis in turns, and [details]: lengths that may be
  /// off by as much as shapes that share a stamp differ in size.
  final List<int> signs, {
  final List<double> lengths = const [],
  final List<double> details = const [],
}) {
  // Shapes that look the same whichever way they come.
  static const List<int> ellipse = [1];
  static const List<int> circle = [2];
  static const List<int> rect = [5];
  static const List<int> card = [6];

  /// The polygon through [corners], `x, y` pairs. Its first edge is its x axis.
  factory Flut5SoftLook.polygon(int kind, Float32List corners) {
    final x = corners[0], y = corners[1];
    var cos = corners[2] - x, sin = corners[3] - y;
    final length = math.sqrt(cos * cos + sin * sin);
    if (length > 0) {
      cos /= length;
      sin /= length;
    } else {
      cos = 1;
      sin = 0;
    }
    final lengths = Float64List(corners.length);
    for (var i = 0; i < corners.length; i += 2) {
      final alongX = corners[i] - x, alongY = corners[i + 1] - y;
      lengths[i] = alongX * cos + alongY * sin;
      lengths[i + 1] = alongY * cos - alongX * sin;
    }
    return Flut5SoftLook.free(x, y, cos, sin, [kind], lengths);
  }

  /// One that is as large as the largest of its [lengths].
  factory Flut5SoftLook.free(
    double x,
    double y,
    double cos,
    double sin,
    List<int> signs,
    List<double> lengths,
  ) {
    var size = 0.0;
    for (var i = 0; i < lengths.length; i++) {
      size = math.max(size, lengths[i].abs());
    }
    return Flut5SoftLook(x, y, cos, sin, size, size, signs, lengths: lengths);
  }

  /// The look of the outline that [stroke] draws of it.
  Flut5SoftLook outlined(Paint stroke) => Flut5SoftLook(
    x,
    y,
    cos,
    sin,
    width,
    height,
    [
      ...signs,
      -1 - stroke.strokeJoin.index - 4 * stroke.strokeCap.index,
      (stroke.strokeMiterLimit * 64).round(),
    ],
    lengths: lengths,
    details: [...details, stroke.strokeWidth],
  );

  /// The look of what [fill] and [stroke] draw of it together, blurred as one
  /// picture. If there is only one of them, any colour will do.
  Flut5SoftLook painted(Paint? fill, Paint? stroke) {
    final outline = stroke == null ? this : outlined(stroke);
    return Flut5SoftLook(
      x,
      y,
      cos,
      sin,
      width,
      height,
      [
        ...outline.signs,
        _painted,
        if (fill != null && stroke != null) ...[
          fill.color.toARGB32(),
          stroke.color.toARGB32(),
        ],
      ],
      lengths: lengths,
      details: outline.details,
    );
  }

  static const int _painted = -1000;

  /// How much of its axes a pixel of its stamp covers. Known once there has
  /// been a stamp for it.
  double unitX = 0;
  double unitY = 0;
}

/// A soft shape that is kept as an image: white, as opaque as the shape covers
/// each pixel. Or one with an outline of another colour, in its own colours.
class Flut5SoftStamp._(
  /// Its pixels, from where the shape's own coordinates start.
  final Rect box,
) {
  late _StampSheet _sheet;

  ui.Image get image => _sheet.image;

  /// Its pixels in [image].
  late Rect source;

  static final Float32List _transform = Float32List(4);
  static final Float32List _rect = Float32List(4);
  static final Int32List _color = Int32List(1);
  static final Paint _paint = Paint()..filterQuality = FilterQuality.low;

  /// Draws it on [canvas] for a shape with this [look], moved by [offset].
  void paint(
    Canvas canvas,
    Flut5SoftLook look,
    Offset offset,
    Color color,
    BlendMode mode,
  ) {
    final cos = look.cos, sin = look.sin;
    final unitX = look.unitX, unitY = look.unitY;
    final left = box.left * unitX, top = box.top * unitY;
    final x = look.x + offset.dx + cos * left - sin * top;
    final y = look.y + offset.dy + sin * left + cos * top;
    _rect[0] = source.left;
    _rect[1] = source.top;
    _rect[2] = source.right;
    _rect[3] = source.bottom;
    _color[0] = color.toARGB32();
    final paint = mode == BlendMode.srcOver
        ? _paint
        : (_blended..blendMode = mode);
    // Sprites are stretched the same both ways.
    final isEven = unitX == unitY;
    _transform[0] = isEven ? cos * unitX : 1;
    _transform[1] = isEven ? sin * unitX : 0;
    _transform[2] = isEven ? x : 0;
    _transform[3] = isEven ? y : 0;
    if (!isEven) {
      canvas
        ..save()
        ..transform(
          _matrix
            ..[0] = cos * unitX
            ..[1] = sin * unitX
            ..[4] = -sin * unitY
            ..[5] = cos * unitY
            ..[12] = x
            ..[13] = y,
        );
    }
    canvas.drawRawAtlas(
      image,
      _transform,
      _rect,
      _color,
      BlendMode.modulate,
      null,
      paint,
    );
    if (!isEven) canvas.restore();
  }

  static final Float64List _matrix = Float64List(16)
    ..[10] = 1
    ..[15] = 1;
  static final Paint _blended = Paint()..filterQuality = FilterQuality.low;
}

/// An image with many stamps.
class _StampSheet(
  final ui.Image image, {

  /// Whether it was made for shapes that may never look like that again.
  required var bool isBrief,
}) {
  final List<_StampEntry> entries = [];
  int get bytes => image.width * image.height * 4;

  void dispose() {
    for (final entry in entries) {
      entry.forgetStamp();
    }
    image.dispose();
  }
}

/// What tells one stamp from another: the signs of its look, how large it and
/// its blur are, in steps, and its lengths in 1/64 of a device pixel.
class _StampKey(final Int32List _numbers) {
  @override
  final int hashCode = _hashOf(_numbers);

  static int _hashOf(Int32List numbers) {
    var hash = 17;
    for (var i = 0; i < numbers.length; i++) {
      // Small enough for the browser to multiply without rounding.
      hash = (hash * 31 + numbers[i]) & 0x3FFFFFF;
    }
    return hash;
  }

  @override
  bool operator ==(Object other) {
    if (other is! _StampKey || other._numbers.length != _numbers.length) {
      return false;
    }
    for (var i = 0; i < _numbers.length; i++) {
      if (_numbers[i] != other._numbers[i]) return false;
    }
    return true;
  }
}

class _StampEntry() {
  Flut5SoftStamp? stamp;

  /// Whether it is to have a stamp, or has one.
  bool isChosen = false;

  /// Draws the shape in its own coordinates with the paint it is given, which
  /// blurs it unless it is drawn [inLayer]: then that is blurred.
  late void Function(Canvas canvas, Paint paint) draw;
  bool inLayer = false;
  late double sigma;

  /// Device pixels per unit of the shape's own axes.
  late double scaleX;
  late double scaleY;
  late Rect box;

  int lastFrame = -1;

  /// How many frames have asked for it, and how often the last one did.
  int frames = 0;
  int uses = 0;

  void forgetStamp() {
    stamp = null;
    isChosen = false;
  }
}

/// Blurred shapes that are kept as images, shared by all sketches.
///
/// The engines have formulas for the blur of circles and rects. Any other shape
/// they draw into a texture of its own, blur that in two passes and throw it
/// away: 0.06 to 0.17 ms each in the browser. But most shapes look the same
/// from frame to frame, or like others next to them, wherever they are and
/// however they are turned. So one that is asked for again is blurred once, by
/// the engine, and then placed like any image. A blur has nothing finer than
/// its own width, so it can lie between pixels.
///
/// Those that are nearly the same size share one, which is stretched to fit. So
/// shapes that grow and shrink need no more than a few. The outline of each is
/// where it belongs. Only its blur is up to 2.6 % too wide or too narrow. That is
/// less than two of 255 levels at an edge, and up to 5 % of the light of a shape
/// that is smaller than its blur.
///
/// A shape that looks different in every frame is left to the engine.
abstract final class Flut5SoftStamps() {
  /// Wider ones cost more memory than time.
  static const int _mostExtent = 512;

  /// Blurs narrower than this, in device pixels, would show that an image of
  /// them lies between pixels.
  static const double _leastSigma = 1.4;

  static const int _sheetWidth = 1024;
  static const int _mostSheetHeight = 2048;
  static const int _sheetStep = 128;

  /// A mesh has room for 12 images in one call.
  static const int _mostSheets = 6;

  /// About 32 MB.
  static const int _mostBytes = 1 << 25;

  /// How long a sheet stays that isn't used. One that is brief only stays for as
  /// long as it takes all sketches on a page to draw a frame.
  static const int _framesToKeep = 240;
  static const int _framesToKeepBrief = 8;

  /// This many shapes that look the same are worth a stamp in the same frame if
  /// none may look like that in the next.
  static const int _manyUses = 8;

  /// What so many shapes looked like in this frame, and until when to expect that
  /// they change all the time.
  static final List<_StampEntry> _many = [];
  static int _changesUntil = 0;
  static const int _framesToExpect = 8;

  /// How long to leave everything to the engine once there has been more to keep
  /// than [_mostBytes].
  static const int _framesToRest = 600;
  static int _restsUntil = 0;

  // Stamps have to pay for the next ones. A sheet takes CanvasKit 2.4 ms, as
  // long as it takes to blur 40 small cards or 15 triangles, and every stamp on
  // it as long as 6 cards. Uses count half of what they save, so that at least
  // as much is won as is spent. Shapes that change slowly look the same for some
  // frames, but not for long enough.

  static const double _sheetCost = 38;
  static const double _stampCost = 6;

  /// What the use of a stamp is worth in place of a small card, and in place of
  /// anything else the engine has no formula for.
  static const double cardWorth = 0.5;
  static const double shapeWorth = 1.3;
  static const double _mostCredit = 2048;
  static const double _firstCredit = 512;

  /// Sooner or later there is another chance.
  static const double _creditPerFrame = 1 / 4;
  static double _credit = _firstCredit;

  static double _costOf(int stamps) => _sheetCost + _stampCost * stamps;

  /// A shape has to look the same in this many frames to get one. It may look
  /// different in between, but not for longer than [_framesPerRound] or two.
  static const int _framesToProve = 4;
  static const int _framesPerRound = 32;

  // A sheet can't be added to. So stamps wait for others, longer if there are
  // several sheets already, and as many as this don't wait at all.
  static const int _enoughForSheet = 32;
  static const int _framesToWait = 4;
  static const int _mostFramesToWait = 16;
  static int _lastMade = 0;

  /// From this many sheets on, their stamps move to the next one.
  static const int _sheetsToMerge = 3;

  // What was asked for in this round, and what was only in the one before. That
  // way what is new in every frame goes without a search for it.
  static HashMap<_StampKey, _StampEntry> _entries = HashMap();
  static HashMap<_StampKey, _StampEntry> _older = HashMap();
  static final List<_StampSheet> _sheets = [];
  static final List<_StampEntry> _wanted = [];
  static int _frame = 0;

  static int get debugCount =>
      _sheets.fold(0, (sum, sheet) => sum + sheet.entries.length);
  static int get debugSheetCount => _sheets.length;

  /// The stamp for a shape with this [look], blurred by [sigma] and drawn
  /// [scale] times as large in device pixels. `null` if there is none yet, or
  /// never will be.
  ///
  /// [box] is where the shape is on the canvas, and [worth] what it saves to
  /// have a stamp. If one is to be made, [drawing] is asked for what draws the
  /// shape there, now or later. It draws more than a fill if that is to be
  /// blurred [inLayer].
  static Flut5SoftStamp? of(
    Flut5SoftLook look,
    double sigma,
    double scale,
    Rect box,
    double worth,
    void Function(Canvas canvas, Paint paint) Function() drawing, {
    bool inLayer = false,
  }) {
    final blur = sigma * scale;
    if (!(blur >= _leastSigma) ||
        _frame < _restsUntil ||
        !((box.longestSide + 6 * sigma) * scale < _mostExtent)) {
      return null;
    }
    if (!(look.width > 0 && look.width * scale < _mostExtent * 64) ||
        !(look.height > 0)) {
      return null;
    }
    final stepX = _stepOf(look.width * scale);
    final stepY = look.width == look.height
        ? stepX
        : _stepOf(look.height * scale);
    final blurStep = (math.log(blur) * _blursPerFold).round();
    final key = _fit(look, scale, stepX, stepY, blurStep);
    final entry = _entryOf(key);
    _noteUse(entry);
    if (entry.uses == _manyUses && worth > 0) _many.add(entry);
    final stamp = entry.stamp;
    if (stamp != null) {
      _credit = math.min(_credit + worth, _mostCredit);
      return stamp;
    }
    if (!entry.isChosen) {
      final isOneOfMany =
          entry.uses >= _manyUses && worth > 0 && _frame < _changesUntil;
      final isProven = entry.frames >= _framesToProve;
      if (isProven || (isOneOfMany && _credit >= _costOf(1))) {
        final draw = drawing();
        entry
          ..isChosen = true
          ..draw = _inOwnCoordinates(look, draw)
          ..inLayer = inLayer
          ..sigma = math.exp(blurStep / _blursPerFold)
          ..scaleX = 1 / look.unitX
          ..scaleY = 1 / look.unitY
          ..box = _boxOf(look, box, 3 * blur + 1);
        if (!isProven) {
          _make([entry], isBrief: true);
          return entry.stamp;
        }
        _wanted.add(entry);
      }
    }
    return _nearest(look, scale, stepX, stepY, blurStep);
  }

  /// The key of the stamp for [look] that is that many steps large, and has
  /// [look] stretched to fit it.
  static _StampKey _fit(
    Flut5SoftLook look,
    double scale,
    int stepX,
    int stepY,
    int blurStep,
  ) {
    look.unitX = look.width / _sizeOf(stepX);
    look.unitY = stepX == stepY && look.width == look.height
        ? look.unitX
        : look.height / _sizeOf(stepY);
    final signs = look.signs, lengths = look.lengths;
    final details = look.details;
    final numbers = Int32List(
      signs.length + 3 + lengths.length + details.length,
    );
    var at = 0;
    for (var i = 0; i < signs.length; i++) {
      numbers[at++] = signs[i];
    }
    numbers[at++] = stepX;
    numbers[at++] = stepY;
    numbers[at++] = blurStep;
    for (var i = 0; i < lengths.length; i++) {
      final pixels = lengths[i] / (i.isEven ? look.unitX : look.unitY);
      numbers[at++] = (pixels * 64).round();
    }
    for (var i = 0; i < details.length; i++) {
      numbers[at++] = (details[i] * scale * 64).round();
    }
    return _StampKey(numbers);
  }

  /// A stamp one step from the one that is missing, with [look] stretched to fit
  /// it. A shape that grows slowly keeps the last one until the next is there:
  /// it would flicker if the engine drew it in between. The blur is off by up to
  /// 5 % then.
  static Flut5SoftStamp? _nearest(
    Flut5SoftLook look,
    double scale,
    int stepX,
    int stepY,
    int blurStep,
  ) {
    if (_sheets.isEmpty) return null;
    final isEven = look.width == look.height;
    for (final (x, y, blur) in _neighbours) {
      if (isEven && x != y) continue;
      final key = _fit(look, scale, stepX + x, stepY + y, blurStep + blur);
      final entry = _entries[key] ?? _older[key];
      if (entry?.stamp == null) continue;
      _noteUse(_entryOf(key));
      return entry!.stamp;
    }
    return null;
  }

  static const List<(int, int, int)> _neighbours = [
    (1, 1, 0),
    (-1, -1, 0),
    (0, 0, 1),
    (0, 0, -1),
    (1, 0, 0),
    (-1, 0, 0),
    (0, 1, 0),
    (0, -1, 0),
  ];

  static void _noteUse(_StampEntry entry) {
    if (entry.lastFrame != _frame) {
      entry
        ..lastFrame = _frame
        ..frames += 1
        ..uses = 0;
    }
    entry.uses++;
  }

  static _StampEntry _entryOf(_StampKey key) {
    final entry = _entries[key];
    if (entry != null) return entry;
    return _entries[key] = _older.remove(key) ?? _StampEntry();
  }

  /// Sizes that share a stamp are within 1 % of the one it was made for.
  static const double _sizesPerFold = 48;

  /// The same for blurs: 1.6 %. The engines' own blurs grow in steps as large.
  /// With finer ones, glows that breathe need so many stamps that they make new
  /// sheets all the time: 400 of them took 20 ms a frame in place of 1.3, still
  /// with 64 steps, and 5 with 48.
  static const double _blursPerFold = 32;

  /// An image that lies between pixels is blurred by that, on average like this
  /// one, squared.
  static const double _blurOfPlacing = 1 / 6;

  static int _stepOf(double size) => (math.log(size) * _sizesPerFold).round();
  static double _sizeOf(int step) => math.exp(step / _sizesPerFold);

  static void Function(Canvas, Paint) _inOwnCoordinates(
    Flut5SoftLook look,
    void Function(Canvas canvas, Paint paint) draw,
  ) => (canvas, paint) {
    canvas
      ..save()
      ..transform(
        Float64List(16)
          ..[0] = look.cos
          ..[1] = -look.sin
          ..[4] = look.sin
          ..[5] = look.cos
          ..[10] = 1
          ..[15] = 1,
      )
      ..translate(-look.x, -look.y);
    draw(canvas, paint);
    canvas.restore();
  };

  /// The pixels of a stamp for the shape inside [box] whose blur reaches that
  /// many pixels further.
  static Rect _boxOf(Flut5SoftLook look, Rect box, double reach) {
    var left = double.infinity, top = double.infinity;
    var right = double.negativeInfinity, bottom = double.negativeInfinity;
    for (final corner in [
      box.topLeft,
      box.topRight,
      box.bottomLeft,
      box.bottomRight,
    ]) {
      final dx = corner.dx - look.x, dy = corner.dy - look.y;
      final x = dx * look.cos + dy * look.sin;
      final y = dy * look.cos - dx * look.sin;
      left = math.min(left, x);
      right = math.max(right, x);
      top = math.min(top, y);
      bottom = math.max(bottom, y);
    }
    return Rect.fromLTRB(
      (left / look.unitX - reach).floorToDouble() - 2,
      (top / look.unitY - reach).floorToDouble() - 2,
      (right / look.unitX + reach).ceilToDouble() + 2,
      (bottom / look.unitY + reach).ceilToDouble() + 2,
    );
  }

  /// Draws [entries] onto new sheets.
  static void _make(List<_StampEntry> entries, {bool isBrief = false}) {
    _credit = math.max(_credit - _costOf(entries.length), 0);
    entries.sort((a, b) => b.box.height.compareTo(a.box.height));
    var next = 0;
    while (next < entries.length) {
      final first = next;
      var x = 0, y = 0, rowHeight = 0, right = 0;
      for (; next < entries.length; next++) {
        final entry = entries[next];
        final width = entry.box.width.toInt();
        final height = entry.box.height.toInt();
        if (x + width > _sheetWidth) {
          x = 0;
          y += rowHeight;
          rowHeight = 0;
        }
        if (y + height > _mostSheetHeight && next > first) break;
        entry.stamp = Flut5SoftStamp._(entry.box)
          ..source = Rect.fromLTWH(
            x.toDouble(),
            y.toDouble(),
            width.toDouble(),
            height.toDouble(),
          );
        x += width;
        right = math.max(right, x);
        rowHeight = math.max(rowHeight, height);
      }
      _drawSheet(
        entries.sublist(first, next),
        _stepUp(right),
        _stepUp(y + rowHeight),
        isBrief: isBrief,
      );
    }
  }

  static int _stepUp(int size) =>
      (size + _sheetStep - 1) ~/ _sheetStep * _sheetStep;

  static void _drawSheet(
    List<_StampEntry> entries,
    int width,
    int height, {
    required bool isBrief,
  }) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (final entry in entries) {
      final stamp = entry.stamp!, box = entry.box;
      canvas
        ..save()
        ..clipRect(stamp.source)
        ..translate(stamp.source.left - box.left, stamp.source.top - box.top)
        ..scale(entry.scaleX, entry.scaleY);
      final sigma = math.sqrt(entry.sigma * entry.sigma - _blurOfPlacing);
      final white = Paint()..color = const Color(0xFFFFFFFF);
      if (entry.inLayer) {
        final sigmaX = sigma / entry.scaleX, sigmaY = sigma / entry.scaleY;
        canvas.saveLayer(
          Rect.fromLTRB(
            box.left / entry.scaleX,
            box.top / entry.scaleY,
            box.right / entry.scaleX,
            box.bottom / entry.scaleY,
          ),
          Paint()
            ..imageFilter = ui.ImageFilter.blur(
              sigmaX: sigmaX,
              sigmaY: sigmaY,
              tileMode: TileMode.decal,
            ),
        );
        entry.draw(canvas, white);
        canvas.restore();
      } else {
        final scale = math.sqrt(entry.scaleX * entry.scaleY);
        white.maskFilter = MaskFilter.blur(BlurStyle.normal, sigma / scale);
        entry.draw(canvas, white);
      }
      canvas.restore();
    }
    final picture = recorder.endRecording();
    final (roomyWidth, roomyHeight) = Flut5PictureImages.roomySize(
      width,
      height,
    );
    final sheet = _StampSheet(
      Flut5PictureImages.make(picture, roomyWidth, roomyHeight),
      isBrief: isBrief,
    )..entries.addAll(entries);
    picture.dispose();
    _sheets.add(sheet);
    for (final entry in entries) {
      entry.stamp!._sheet = sheet;
    }
  }

  /// Makes the stamps that the frame asked for.
  static void noteFrameEnded() {
    if (_entries.isEmpty && _older.isEmpty) return;
    _credit = math.min(_credit + _creditPerFrame, _mostCredit);
    if (_frame % _framesPerRound == 0) {
      // Stamps stay for as long as their sheets.
      _older.removeWhere((key, entry) => entry.stamp == null);
      _entries.addAll(_older);
      _older = _entries;
      _entries = HashMap();
    }
    _noteChanges();
    _dropIdleSheets();
    _makeWanted();
    if (_lastingSheets > _mostSheets || _bytes > _mostBytes) _makeRoom();
    _frame++;
  }

  /// Looks for shapes that many had in common, but in one frame only.
  static void _noteChanges() {
    _many.removeWhere((entry) {
      if (entry.frames > 1) return true;
      if (_frame - entry.lastFrame <= _framesToExpect) return false;
      _changesUntil = _frame + 2 * _framesToExpect;
      return true;
    });
  }

  static int get _bytes => _sheets.fold(0, (sum, sheet) => sum + sheet.bytes);
  static int get _lastingSheets =>
      _sheets.where((sheet) => !sheet.isBrief).length;

  static void _dropIdleSheets() {
    _sheets.removeWhere((sheet) {
      var lastFrame = 0, isProven = false;
      for (final entry in sheet.entries) {
        lastFrame = math.max(lastFrame, entry.lastFrame);
        if (entry.frames >= _framesToProve) isProven = true;
      }
      if (isProven) sheet.isBrief = false;
      final idleFrames = _frame - lastFrame;
      if (idleFrames <= (sheet.isBrief ? _framesToKeepBrief : _framesToKeep)) {
        return false;
      }
      sheet.dispose();
      return true;
    });
  }

  static void _makeWanted() {
    if (_wanted.isEmpty) return;
    final sheets = _lastingSheets;
    final wait = sheets == 0
        ? 0
        : math.min(_framesToWait << sheets, _mostFramesToWait);
    if (_wanted.length < _enoughForSheet && _frame - _lastMade < wait) return;
    // Some may have changed in the meantime.
    _wanted.removeWhere((entry) {
      final isGone = _frame - entry.lastFrame > _framesPerRound;
      if (isGone) entry.forgetStamp();
      return isGone;
    });
    final most = (_credit - _sheetCost) ~/ _stampCost;
    final count = math.min(_wanted.length, most);
    if (count <= 0 || count < _wanted.length && count < _enoughForSheet) return;
    final next = _wanted.sublist(0, count);
    _wanted.removeRange(0, count);
    _lastMade = _frame;
    if (sheets < _sheetsToMerge || !_merge(next)) _make(next);
  }

  static bool _isInUse(_StampEntry entry) =>
      _frame - entry.lastFrame <= _framesPerRound;

  /// Puts the stamps in use on as few sheets as possible, with [more], and
  /// forgets the others. Returns whether that is worth it.
  static bool _merge(List<_StampEntry> more) {
    final entries = [
      for (final sheet in _sheets) ...sheet.entries.where(_isInUse),
      ...more,
    ];
    if (_credit < _costOf(entries.length)) return false;
    for (final sheet in _sheets) {
      sheet.entries.removeWhere(_isInUse);
      sheet.dispose();
    }
    _sheets.clear();
    if (entries.isNotEmpty) _make(entries);
    return true;
  }

  static void _makeRoom() {
    if (!_merge(const [])) {
      int usesOf(_StampSheet sheet) => sheet.entries
          .where(_isInUse)
          .fold(0, (sum, entry) => sum + entry.uses);
      final least = _sheets.reduce((a, b) => usesOf(b) < usesOf(a) ? b : a);
      _sheets.remove(least);
      least.dispose();
    } else if (_bytes > _mostBytes) {
      clear();
      _restsUntil = _frame + _framesToRest;
    }
  }

  static void clear() {
    for (final sheet in _sheets) {
      sheet.dispose();
    }
    _sheets.clear();
    _entries.clear();
    _older.clear();
    _wanted.clear();
    _many.clear();
    _changesUntil = 0;
    _credit = _firstCredit;
    _lastMade = 0;
    _restsUntil = 0;
  }
}
