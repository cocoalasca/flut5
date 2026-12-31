import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'flut5_picture_images.dart';

/// Copies of small images and of the frames of sprite sheets, side by side on
/// one image, each with the pixels around it.
///
/// A [Flut5ShapeMesh] draws with it what it can't draw from the images
/// themselves: it has room for a few of them only, so sketches with more would
/// take many meshes. A frame shows a little of its neighbours at its edges, as
/// `Canvas.drawImageRect` and `Canvas.drawRawAtlas` have it. So those come
/// along. Where the image ends, its last pixels are repeated.
///
/// The sheet never changes. With new frames it is made anew, from the images
/// they come from: an image drawn from the last one would have skwasm keep all
/// pictures it was ever made from.
///
/// It keeps no image alive that a sketch has let go of, and goes itself when
/// nothing has been drawn from it for a while.
class Flut5FrameSheet() {
  /// The one all sketches share.
  static final Flut5FrameSheet shared = Flut5FrameSheet();

  /// How many pixels around it come along with a frame. Frames begin at multiples of
  /// it, so the smaller versions of the sheet hold smaller versions of each.
  static const int _margin = 8;

  /// How small a frame may be drawn. Any smaller, and what lies next to it
  /// would come into the smaller version that is drawn then.
  static const double smallestScale = 1 / 4;

  /// Pixels on the longer side of a frame. Larger ones aren't drawn that often.
  static const int _longestFrame = 256;

  static const int _smallestSide = 512;
  static const int _largestSide = 2048;

  /// More frames than this of an image are likely places that move across it.
  static const int _mostFramesOfImage = 512;

  /// Grids up to this many frames are copied whole when the first one is drawn:
  /// the others are about to follow.
  static const int _mostFramesOfGrid = 64;

  /// To copy from an image, CanvasKit uploads all of it once more, and keeps
  /// that. Once the images on the sheet take this many bytes, no other gets on.
  static const int _mostSourceBytes = 1 << 26;

  static const int _framesToKeep = 600;
  static const int _longestRest = 480;

  // Sketches may make new images all the time and leave them to the garbage
  // collector. So nothing here may hold on to one for longer than a frame.
  final Expando<_FramesOfImage> _framesOf = Expando();

  /// Those that have places.
  final Set<_FramesOfImage> _known = Set.identity();
  Image? _lastImage;
  _FramesOfImage? _lastFrames;

  /// The sheet, once there is one.
  Image? get image => _image;
  Image? _image;

  int _now = 0;
  int _lastUse = 0;
  bool _hasNewFrames = false;

  // To make a sheet takes longer than most frames. The first ones are made at
  // once. After that each look for new frames waits twice as long as the one
  // before, until nobody has asked for any for a while.
  int _framesToRest = 0;
  int _rest = 0;
  int _lastLook = 0;

  /// Whether frames may be on the sheet after this frame that aren't yet.
  bool get isAboutToChange => _hasNewFrames && _framesToRest <= 1;

  /// Whether whole images go onto it too, see [takeWholeImages].
  bool get takesWholeImages => _now < _wholeUntil;
  int _wholeUntil = 0;

  /// Has whole images go onto it from now on. Call it when a mesh runs out of
  /// room for images, and whenever one is drawn from here.
  void takeWholeImages() => _wholeUntil = _now + _framesToKeep;

  /// Where the part of [source] between these edges is on the sheet, or `null`
  /// if it isn't yet, or never will be.
  Flut5FramePlace? placeOf(
    Image source,
    double left,
    double top,
    double right,
    double bottom,
  ) {
    var frames = _lastFrames;
    if (!identical(source, _lastImage) || frames == null) {
      frames = _framesOf[source] ??= _FramesOfImage(WeakReference(source));
      _lastImage = source;
      _lastFrames = frames;
    }
    final key = left + top * 16384;
    var place = frames.places[key];
    if (place == null || place.right != right || place.bottom != bottom) {
      if (place != null) return null;
      place = _addPlace(source, frames, left, top, right, bottom);
      if (place == null) return null;
    }
    place.use.note(_now);
    if (!place.isMissing) {
      _lastUse = _now;
      return place;
    }
    if (!place.isRefused) _hasNewFrames = true;
    return null;
  }

  Flut5FramePlace? _addPlace(
    Image source,
    _FramesOfImage frames,
    double left,
    double top,
    double right,
    double bottom,
  ) {
    final wide = right - left, high = bottom - top;
    if (frames.places.length >= _mostFramesOfImage ||
        !(wide > 0 && high > 0) ||
        wide > _longestFrame ||
        high > _longestFrame ||
        left != left.floorToDouble() ||
        top != top.floorToDouble() ||
        right != right.floorToDouble() ||
        bottom != bottom.floorToDouble()) {
      return null;
    }
    _known.add(frames);
    final place = Flut5FramePlace(left, top, right, bottom, Flut5FrameUse());
    frames.places[left + top * 16384] = place;
    final columns = source.width / wide, rows = source.height / high;
    if (columns * rows > 1 &&
        columns * rows <= _mostFramesOfGrid &&
        columns == columns.floorToDouble() &&
        rows == rows.floorToDouble() &&
        left % wide == 0 &&
        top % high == 0) {
      for (var y = 0.0; y < source.height; y += high) {
        for (var x = 0.0; x < source.width; x += wide) {
          frames.places[x + y * 16384] ??= Flut5FramePlace(
            x,
            y,
            x + wide,
            y + high,
            place.use,
          );
        }
      }
    }
    return place;
  }

  /// Forgets [source], which is about to go.
  void forget(Image source) {
    final frames = _framesOf[source];
    if (frames == null) return;
    _known.remove(frames);
    _framesOf[source] = null;
    _lastImage = null;
    _lastFrames = null;
  }

  /// Called once per frame. Makes a new sheet if frames have come up that
  /// aren't on this one, and hands over the last. Also hands it over if nothing
  /// has been drawn from it for a while.
  void noteFrameEnded(void Function(Image last) dispose) {
    _now++;
    _lastImage = null;
    _lastFrames = null;
    if (_image case final unused? when _now - _lastUse > _framesToKeep) {
      _forgetAll();
      dispose(unused);
      return;
    }
    if (_framesToRest > 0) _framesToRest--;
    if (!_hasNewFrames || _framesToRest > 0) return;
    _hasNewFrames = false;
    if (_now - _lastLook > 2 * _longestRest) _rest = 0;
    _lastLook = _now;
    _framesToRest = _rest;
    _rest = math.min(2 * _rest + 1, _longestRest);
    final wanted = <(Image, Flut5FramePlace)>[];
    var bytes = 0;
    _known.removeWhere((frames) {
      final image = frames.image.target;
      if (image == null) return true;
      frames.places.removeWhere(
        (_, place) => _now - place.use.lastFrame > _framesToKeep,
      );
      if (frames.places.isEmpty) return true;
      final hasRoom = bytes < _mostSourceBytes;
      var isWanted = false;
      for (final place in frames.places.values) {
        // What is drawn once may be a new image in every frame.
        if (place.use.frames <= 1) continue;
        if (hasRoom) {
          isWanted = true;
          wanted.add((image, place));
        } else {
          place.refuse();
        }
      }
      if (isWanted) bytes += image.width * image.height * 4;
      return false;
    });
    if (!wanted.any((entry) => entry.$2.isMissing && !entry.$2.isRefused)) {
      return;
    }
    final last = _image;
    _make(wanted);
    _lastUse = _now;
    if (last != null) dispose(last);
  }

  void _make(List<(Image, Flut5FramePlace)> wanted) {
    // Rows of frames that are about as high waste the least.
    wanted.sort((a, b) {
      final byHeight = b.$2.height.compareTo(a.$2.height);
      return byHeight != 0 ? byHeight : b.$2.use.lastFrame - a.$2.use.lastFrame;
    });
    var wide = _smallestSide, high = _smallestSide;
    while (!_arrange(wanted, wide, high) && high < _largestSide) {
      wide > high ? high *= 2 : wide *= 2;
    }
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    for (final (image, place) in wanted) {
      if (!place.isMissing) _copy(canvas, image, place);
    }
    final picture = recorder.endRecording();
    _image = Flut5PictureImages.make(picture, wide, high);
    picture.dispose();
    Flut5PictureImages.shrinkCanvas();
  }

  /// Gives each of [frames] a place on a sheet of this size. Returns whether
  /// there was room for all.
  static bool _arrange(
    List<(Image, Flut5FramePlace)> frames,
    int sheetWidth,
    int sheetHeight,
  ) {
    var x = 0, y = 0, rowHeight = 0;
    var isComplete = true;
    for (final (_, place) in frames) {
      final wide = _roomFor(place.width), high = _roomFor(place.height);
      if (x + wide > sheetWidth) {
        x = 0;
        y += rowHeight;
        rowHeight = 0;
      }
      if (y + high > sheetHeight) {
        place.refuse();
        isComplete = false;
        continue;
      }
      place
        ..x = (x + _margin).toDouble()
        ..y = (y + _margin).toDouble()
        ..isRefused = false;
      x += wide;
      rowHeight = math.max(rowHeight, high);
    }
    return isComplete;
  }

  static int _roomFor(double length) =>
      (length.toInt() + 3 * _margin - 1) ~/ _margin * _margin;

  static final Paint _copyPaint = Paint()
    ..blendMode = BlendMode.src
    ..filterQuality = FilterQuality.none
    ..isAntiAlias = false;

  static void _copy(Canvas canvas, Image image, Flut5FramePlace place) {
    final columns = _spans(place.left, place.right, image.width, place.x);
    final rows = _spans(place.top, place.bottom, image.height, place.y);
    for (final row in rows) {
      for (final column in columns) {
        canvas.drawImageRect(
          image,
          Rect.fromLTWH(column.from, row.from, column.length, row.length),
          Rect.fromLTWH(column.to, row.to, column.toLength, row.toLength),
          _copyPaint,
        );
      }
    }
  }

  /// What is copied one way for a frame from [start] to [end] that goes to
  /// [place]: it with the pixels around it, as far as the image has any. Its
  /// last ones are repeated from there on.
  static List<_Span> _spans(
    double start,
    double end,
    int length,
    double place,
  ) {
    final before = math.min(1.0 * _margin, start);
    final after = math.min(1.0 * _margin, length - end);
    final shift = place - start;
    return [
      if (before < _margin) _Span(0, 1, place - _margin, _margin - before),
      _Span(
        start - before,
        end - start + before + after,
        start - before + shift,
        end - start + before + after,
      ),
      if (after < _margin)
        _Span(length - 1, 1, end + after + shift, _margin - after),
    ];
  }

  /// How many images it knows frames of.
  @visibleForTesting
  int get debugImageCount => _known.length;

  /// Frees the sheet and forgets all frames. Those that are drawn again after
  /// that get a new one.
  void clear() {
    _image?.dispose();
    _forgetAll();
  }

  void _forgetAll() {
    for (final frames in _known) {
      frames.places.clear();
    }
    _known.clear();
    _image = null;
    _lastImage = null;
    _lastFrames = null;
    _hasNewFrames = false;
    _framesToRest = 0;
    _rest = 0;
    _wholeUntil = 0;
  }
}

/// [length] pixels from [from] on that fill [toLength] from [to] on.
class _Span(
  final double from,
  final double length,
  final double to,
  final double toLength,
);

/// When a frame was drawn. All frames of a small grid share one: they are the
/// steps of an animation, or the figures of a game.
class Flut5FrameUse() {
  int lastFrame = -1;
  int frames = 0;

  void note(int now) {
    if (lastFrame == now) return;
    lastFrame = now;
    frames++;
  }
}

class _FramesOfImage(final WeakReference<Image> image) {
  final Map<double, Flut5FramePlace> places = {};
}

/// A part of an image, between [left], [top], [right] and [bottom], and where
/// its copy is on the sheet.
class Flut5FramePlace(
  final double left,
  final double top,
  final double right,
  final double bottom,
  final Flut5FrameUse use,
) {
  double x = -1;
  double y = -1;

  /// Whether there was no room for it.
  bool isRefused = false;

  double get width => right - left;
  double get height => bottom - top;
  bool get isMissing => x < 0;

  void refuse() {
    x = -1;
    isRefused = true;
  }
}
