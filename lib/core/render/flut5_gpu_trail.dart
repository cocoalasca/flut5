import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'flut5_figure_cache.dart';
import 'flut5_image_sheet.dart';
import 'flut5_mesh_paints.dart';
import 'flut5_picture_images.dart';
import 'flut5_render_queue.dart';
import 'flut5_shape_mesh.dart';
import 'flut5_snapshot_size.dart';
import 'flut5_trail_surface.dart';

/// A picture of a trail, and the number of the last frame in it.
typedef Flut5GpuTrailPicture = ({ui.Image image, int lastFrame});

/// The trail of a sketch on a [Flut5TrailSurface].
///
/// It takes frames that consist of simple shapes, whole images and text. The
/// pixels of an image have to be read before anything can be drawn with it, so
/// it gets ready first, see [prepare]. Frames with an image that is new later on
/// wait for its pixels, a frame or so, and until then the sketch shows them as
/// any trail does: the last picture and the newer frames over it. So nothing is
/// ever missing on the screen.
///
/// The WebAssembly renderer gets each picture one frame late. A sketch whose
/// frames are large, see [isHeavy], shows that one: drawing the newer frame
/// over it takes the GPU as long as the trail itself.
///
/// A frame with something else in it ends this. The trail goes on from the last
/// picture without a surface, and after a while there is another try.
class Flut5GpuTrail({
  /// Gets the premultiplied pixels of the picture a trail has [start]ed with.
  final void Function(ui.Image base, Uint8List pixels)? _onBaseRead,
}) {
  Flut5TrailSurface? _surface;

  /// Whether the surface holds the trail, but for frames that wait.
  bool get isRunning => _running.contains(this);

  /// Those of all sketches that are.
  static final Set<Flut5GpuTrail> _running = Set.identity();
  static bool get isAnyRunning => _running.isNotEmpty;

  // ── Starting and stopping ─────────────────────────────────────────────

  static const int _firstPause = 30;
  static const int _longestPause = 960;
  int _pause = _firstPause;
  int _framesToPause = 0;

  /// Frames after which a trail is taken to be fine on the surface.
  static const int _steadyFrames = 600;

  /// Whether a surface could draw the frame in [queue]. Asked before there is
  /// one: getting it takes a while, and memory of the GPU.
  bool suits(Flut5RenderQueue queue) {
    if (_surface != null || _framesToPause > 0) return true;
    final frame = _emptyFrame();
    final isTaken = queue.collectInto(frame);
    _spare.add(frame..clear());
    if (!isTaken) _rest();
    return isTaken;
  }

  /// Whether this is the time to [start]. Called once in each frame without a
  /// surface.
  bool canStart(Flut5SnapshotSize pixels) {
    if (_framesToPause > 0) {
      _framesToPause--;
      return false;
    }
    final surface = _surface ??= Flut5TrailSurface.claim();
    if (surface == null || surface.isBroken) {
      _surface = null;
      _rest();
      return false;
    }
    return surface.isReady &&
        math.max(pixels.width, pixels.height) <= surface.longestSide;
  }

  /// Images whose pixels are read at a time while it gets ready. Each keeps the
  /// app and the GPU busy for some milliseconds.
  static const int _readsWhilePreparing = 2;

  /// Frames in which it has to be ready, or [_rest]s. A sketch that draws a new
  /// image in every frame never is.
  static const int _framesToPrepare = 120;
  int _framesPreparing = 0;

  /// Has the pixels read that the frame in [queue] needs. Returns whether they
  /// are all there, for a trail to [start] with it.
  bool prepare(Flut5RenderQueue queue) {
    final frame = _emptyFrame();
    final canTake = _take(queue, frame, mostReads: _readsWhilePreparing);
    final isReady = canTake && _hasImagesOf(frame);
    _spare.add(frame..clear());
    if (!canTake || ++_framesPreparing > _framesToPrepare) {
      _framesPreparing = 0;
      _rest();
      return false;
    }
    if (isReady) _framesPreparing = 0;
    return isReady;
  }

  /// Starts with a trail that looks like [base], or is empty, for a canvas of
  /// this [size] that is stored in so many [pixels].
  void start(
    ui.Image? base, {
    required ui.Size size,
    required Flut5SnapshotSize pixels,
  }) {
    _dropFrames();
    _running.add(this);
    _isHeavy = false;
    _framesOfOtherWeight = 0;
    _delays = 0;
    _lastFrame = 0;
    _drawnFrames = 0;
    _size = size;
    _area = pixels.area;
    _width = pixels.width;
    _height = pixels.height;
    final surface = _surface!..resize(_width, _height);
    _framesBefore = surface.frameCount;
    if (base != null) _fetchBase(base);
  }

  ui.Size _size = ui.Size.zero;

  /// What the surface covers, in logical pixels.
  ui.Size _area = ui.Size.zero;
  int _width = 0;
  int _height = 0;

  /// Whether the canvas has become another one, which ends the trail here.
  bool isOfOtherSize(ui.Size size, Flut5SnapshotSize pixels) =>
      isRunning &&
      (size != _size || pixels.width != _width || pixels.height != _height);

  /// Leaves the surface. The trail has to go on from the last picture, with the
  /// frames that came after it. The next try is after a while, or as soon as
  /// everything is there that it [isMissing].
  void stop({bool isMissing = false}) {
    if (!isRunning) return;
    if (_drawnFrames > _steadyFrames) _pause = _firstPause;
    _running.remove(this);
    _dropFrames();
    if (!isMissing) _rest();
  }

  void _rest() {
    _framesToPause = _pause;
    _pause = math.min(2 * _pause, _longestPause);
  }

  /// Ends the trail. The next one may [start] right away.
  void end() {
    if (!isRunning) return;
    _running.remove(this);
    _dropFrames();
  }

  /// Gives the surface back, for another sketch.
  void dispose() {
    _running.remove(this);
    _dropFrames();
    _images.clear();
    _bytes = 0;
    _disposeSources(_frame);
    _surface?.release();
    _surface = null;
  }

  void _dropFrames() {
    _baseIsMissing = false;
    _run++;
    for (final frame in _waiting) {
      _spare.add(frame..clear());
    }
    _waiting.clear();
  }

  /// Tells what was asked for in this run from what comes too late.
  int _run = 0;

  // ── Frames ────────────────────────────────────────────────────────────

  /// Frames that aren't drawn yet, oldest first, and meshes for new ones.
  final List<Flut5ShapeMesh> _waiting = [];
  final List<Flut5ShapeMesh> _spare = [];

  /// The number of the last frame, counted from the start, and of the last one
  /// that is drawn.
  int get lastFrame => _lastFrame;
  int _lastFrame = 0;
  int _drawnFrames = 0;

  /// What the surface had counted by the start.
  int _framesBefore = 0;

  /// Corners a frame may have. The lists for them take 20 MB then.
  static const int _mostVertices = 1 << 20;

  /// Adds the frame in [queue]. Returns whether it could be added, and
  /// otherwise [stop]s.
  bool add(Flut5RenderQueue queue) {
    if (_surface!.isBroken) {
      stop();
      return false;
    }
    final frame = _emptyFrame();
    if (!_take(queue, frame)) {
      _spare.add(frame..clear());
      stop();
      return false;
    }
    _delays = math.max(0, _delays + (_hasImagesOf(frame) ? -1 : 2));
    final mostWaiting = _baseIsMissing ? _mostWaitingForBase : _mostWaiting;
    if (_waiting.length >= mostWaiting || _delays > _mostDelays) {
      _spare.add(frame..clear());
      stop(isMissing: !_baseIsMissing && _delays <= _mostDelays);
      return false;
    }
    _lastFrame++;
    _waiting.add(frame);
    _weigh(frame);
    return true;
  }

  /// Frames that may wait for pixels. All of them are drawn for each picture on
  /// the screen, which can keep the GPU too busy to ever read the pixels.
  static const int _mostWaiting = 6;
  static const int _mostWaitingForBase = 30;

  /// How often frames had to wait lately. Reading pixels for most of the frames
  /// costs more than the surface saves.
  static const int _mostDelays = 60;
  int _delays = 0;

  Flut5ShapeMesh _emptyFrame() => _spare.isEmpty
      ? Flut5ShapeMesh(isFrame: true, paints: _paints, figures: _figures)
      : _spare.removeLast();

  bool _take(Flut5RenderQueue queue, Flut5ShapeMesh frame, {int? mostReads}) =>
      queue.collectInto(frame) &&
      frame.vertexCount <= _mostVertices &&
      _fetchImages(frame, mostReads: mostReads);

  /// Whether the frame just added draws something past where its picture ends.
  bool get newFrameReachesOut => _waiting.last.reachesOutOf(_area);

  /// Corners from which it shows in the frame rate that a frame is drawn twice,
  /// about 2,000 letters.
  static const int _heavyCorners = 8000;
  static const int _framesToGetHeavy = 30;
  static const int _framesToGetLight = 120;

  /// Whether the frames have been large for a while. It changes rarely, since
  /// the sketch halts or skips for a frame when its pictures become late or stop
  /// to be.
  bool get isHeavy => _isHeavy;
  bool _isHeavy = false;
  int _framesOfOtherWeight = 0;

  void _weigh(Flut5ShapeMesh frame) {
    if ((frame.cornerCount >= _heavyCorners) == _isHeavy) {
      _framesOfOtherWeight = 0;
      return;
    }
    final enough = _isHeavy ? _framesToGetLight : _framesToGetHeavy;
    if (++_framesOfOtherWeight < enough) return;
    _isHeavy = !_isHeavy;
    _framesOfOtherWeight = 0;
  }

  /// Whether [draw] will return a picture with the frame just added in it.
  bool get showsNewFrame =>
      !_baseIsMissing &&
      _surface!.hasPictureAtOnce &&
      _waiting.every(_hasImagesOf);

  /// Draws the frame just added on [canvas] with Flutter, if that is possible
  /// from what was prepared for the surface.
  bool drawNewFrame(ui.Canvas canvas) {
    final frame = _waiting.last;
    if (!frame.canDrawParts) return false;
    frame.drawParts(canvas);
    return true;
  }

  final Flut5MeshPaints _paints = Flut5MeshPaints();
  final Flut5FigureCache _figures = Flut5FigureCache();

  /// Draws the frames that wait, if everything for them is there, and returns
  /// the newest picture that wasn't returned yet, if there is one. It is for the
  /// caller to dispose of.
  ///
  /// If the surface fails, it [stop]s: a sketch goes on without one then.
  Flut5GpuTrailPicture? draw() {
    try {
      return _draw(_surface!);
    } catch (error) {
      _surface!.giveUp(error);
      stop();
      return null;
    }
  }

  Flut5GpuTrailPicture? _draw(Flut5TrailSurface surface) {
    while (!_baseIsMissing &&
        _waiting.isNotEmpty &&
        _hasImagesOf(_waiting.first)) {
      surface.draw(_waiting.first, _area);
      _spare.add(_waiting.removeAt(0)..clear());
      _drawnFrames++;
    }
    final picture = surface.takePicture();
    if (picture == null) return null;
    final lastFrame = picture.frameCount - _framesBefore;
    if (lastFrame < 1) {
      picture.image.dispose();
      return null;
    }
    return (image: picture.image, lastFrame: lastFrame);
  }

  // ── Images ────────────────────────────────────────────────────────────

  static const int _framesToKeep = 240;

  /// How much the images may take on the GPU, in bytes.
  static const int _mostBytes = 256 << 20;
  int _bytes = 0;

  final Map<ui.Image, _FetchedImage> _images = Map.identity();
  int _readsInFlight = 0;
  int _frame = 0;

  @visibleForTesting
  int get debugImageCount => _images.length;

  /// Asks for the pixels of images in [frame] that weren't there before, up to
  /// [mostReads] at a time. Returns whether there is room for them.
  bool _fetchImages(Flut5ShapeMesh frame, {int? mostReads}) {
    Flut5ImageSheet? sheet;
    bool isBusy() =>
        mostReads != null &&
        _readsInFlight + (sheet == null ? 0 : 1) >= mostReads;
    for (var i = 0; i < frame.partCount; i++) {
      final images = frame.partAt(i).images;
      for (var place = 0; place < images.count; place++) {
        final image = images.imageAt(place);
        final fetched = _images[image];
        if (fetched != null) {
          fetched.lastFrame = _frame;
          continue;
        }
        final isSmall = Flut5ImageSheet.suits(image);
        if (!(isSmall && sheet != null) && isBusy()) continue;
        final bytes = image.width * image.height * 4;
        if (_bytes + bytes > _mostBytes) {
          _fetchSheet(sheet);
          return false;
        }
        if (!isSmall) {
          _fetch(image);
        } else {
          sheet ??= Flut5ImageSheet();
          if (!sheet.add(image)) {
            _fetchSheet(sheet);
            sheet = null;
            if (isBusy()) continue;
            sheet = Flut5ImageSheet()..add(image);
          }
        }
        _bytes += bytes;
        _images[image] = _FetchedImage(bytes)..lastFrame = _frame;
      }
    }
    _fetchSheet(sheet);
    return true;
  }

  bool _hasImagesOf(Flut5ShapeMesh frame) {
    for (var i = 0; i < frame.partCount; i++) {
      final images = frame.partAt(i).images;
      for (var place = 0; place < images.count; place++) {
        if (!(_images[images.imageAt(place)]?.isThere ?? false)) return false;
      }
    }
    return true;
  }

  Future<void> _fetch(ui.Image image) async {
    _readsInFlight++;
    final pixels = await _pixelsOf(image);
    _readsInFlight--;
    final fetched = _images[image];
    if (fetched == null || _surface == null) return;
    if (pixels == null) {
      _images.remove(image);
      _bytes -= fetched.bytes;
      stop();
      return;
    }
    _surface!.addImage(image, pixels);
    fetched.isThere = true;
  }

  Future<void> _fetchSheet(Flut5ImageSheet? sheet) async {
    if (sheet == null || sheet.isEmpty) return;
    _readsInFlight++;
    List<Uint8List>? pixels;
    try {
      pixels = await sheet.read();
    } catch (_) {
      // Then there is no trail with them.
    }
    _readsInFlight--;
    for (final clone in sheet.clones) {
      _sources.add((image: clone, frame: _frame));
    }
    for (final (place, image) in sheet.images.indexed) {
      final fetched = _images[image];
      if (fetched == null || _surface == null) continue;
      if (pixels == null) {
        _images.remove(image);
        _bytes -= fetched.bytes;
        continue;
      }
      _surface!.addImage(image, pixels[place]);
      fetched.isThere = true;
    }
    if (pixels == null) stop();
    if (_surface == null) _disposeSources(_frame);
  }

  bool _baseIsMissing = false;

  Future<void> _fetchBase(ui.Image base) async {
    final width = base.width, height = base.height;
    _baseIsMissing = true;
    final run = _run;
    final pixels = await _pixelsOf(base);
    if (run != _run) return;
    if (pixels == null) {
      stop();
      return;
    }
    _surface!.drawPicture(pixels, width, height);
    _baseIsMissing = false;
    _onBaseRead?.call(base, pixels);
  }

  /// The premultiplied pixels of [image].
  ///
  /// `toByteData` alone doesn't do for images that a browser has decoded: it
  /// gives colours that aren't premultiplied. But a copy of every image would
  /// push older pictures of the trail out of the GPU's cache.
  Future<Uint8List?> _pixelsOf(ui.Image image) async {
    final source = image.clone();
    ui.Image? copy;
    try {
      if (!Flut5PictureImages.isMade(image)) copy = await _copyOf(source);
      final pixels = await (copy ?? source).toByteData();
      return pixels?.buffer.asUint8List(
        pixels.offsetInBytes,
        pixels.lengthInBytes,
      );
    } catch (_) {
      return null;
    } finally {
      copy?.dispose();
      _sources.add((image: source, frame: _frame));
      if (_surface == null) _disposeSources(_frame);
    }
  }

  static Future<ui.Image> _copyOf(ui.Image image) {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImage(image, ui.Offset.zero, _copyPaint);
    final picture = recorder.endRecording();
    return picture
        .toImage(image.width, image.height)
        .whenComplete(picture.dispose);
  }

  /// Images whose pixels were read. The WebAssembly renderer's thread holds each
  /// a moment longer than it takes to read it, and must not be the last to let
  /// go: it can't free an image that a browser has made.
  final List<({ui.Image image, int frame})> _sources = [];
  static const int _framesToKeepSources = 3;

  void _disposeSources(int upTo) {
    _sources.removeWhere((source) {
      if (source.frame > upTo) return false;
      source.image.dispose();
      return true;
    });
  }

  static final ui.Paint _copyPaint = ui.Paint()
    ..blendMode = ui.BlendMode.src
    ..filterQuality = ui.FilterQuality.none
    ..isAntiAlias = false;

  /// Lets go of images that weren't drawn for a while.
  void noteFrameEnded() {
    _frame++;
    _paints.noteFrameEnded();
    _figures.noteFrameEnded();
    if (_sources.isNotEmpty) _disposeSources(_frame - _framesToKeepSources);
    if (_frame % 60 != 0) return;
    _images.removeWhere((image, fetched) {
      if (_frame - fetched.lastFrame <= _framesToKeep || !fetched.isThere) {
        return false;
      }
      _surface?.removeImage(image);
      _bytes -= fetched.bytes;
      return true;
    });
  }
}

class _FetchedImage(final int bytes) {
  bool isThere = false;
  int lastFrame = 0;
}
