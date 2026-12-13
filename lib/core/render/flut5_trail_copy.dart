import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// Turns a snapshot of a trail into plain pixels, strip by strip, while the
/// sketch draws on.
///
/// It is for snapshots that go on replaying what they were made from (see
/// [pictureImagesReplay]): the pixels hold on to nothing. Together with the
/// frames drawn in the meantime, which the copy collects, they can take the
/// place of the trail.
class Flut5TrailCopy(
  ui.Image snapshot, {

  /// The strips it is copied in, one per frame at most.
  required final int strips,
}) {
  static final Paint _copyPaint = Paint()
    ..filterQuality = FilterQuality.none
    ..isAntiAlias = false;

  /// A handle of its own: the trail lets go of the snapshot with the next one.
  final ui.Image _snapshot;

  final List<ui.Image> _pixels = [];
  final List<ui.Picture> _laterFrames = [];
  bool _isCopying = false;
  bool _hasFailed = false;
  bool _isDisposed = false;

  this : _snapshot = snapshot.clone();

  int get width => _snapshot.width;
  int get height => _snapshot.height;

  /// How many frames were drawn over the snapshot since.
  int get laterFrameCount => _laterFrames.length;

  /// Whether all of it is there.
  bool get isReady => _pixels.length == strips;

  /// Whether a strip couldn't be read, so that there will be no copy.
  bool get hasFailed => _hasFailed;

  /// Adds [frames] that were drawn over the snapshot. They belong to the copy
  /// from now on.
  void addLaterFrames(Iterable<ui.Picture> frames) =>
      _laterFrames.addAll(frames);

  /// Starts on the next strip, unless one is still under way.
  void advance() {
    if (_isCopying || _hasFailed || isReady) return;
    _isCopying = true;
    final strip = _pixels.length;
    _copy(
      top: _topOf(strip),
      bottom: _topOf(strip + 1),
    ).then(_keep, onError: (Object _) => _fail());
  }

  /// Draws the snapshot and the later frames over it, on a canvas that stores
  /// the trail at [scaleX] and [scaleY] pixels per logical pixel.
  void drawOn(Canvas canvas, {required double scaleX, required double scaleY}) {
    canvas
      ..save()
      ..scale(1 / scaleX, 1 / scaleY);
    for (var strip = 0; strip < strips; strip++) {
      canvas.drawImage(
        _pixels[strip],
        Offset(0, _topOf(strip).toDouble()),
        _copyPaint,
      );
    }
    canvas.restore();
    _laterFrames.forEach(canvas.drawPicture);
  }

  void dispose() {
    _isDisposed = true;
    _snapshot.dispose();
    for (final strip in _pixels) {
      strip.dispose();
    }
    for (final frame in _laterFrames) {
      frame.dispose();
    }
    _pixels.clear();
    _laterFrames.clear();
  }

  int _topOf(int strip) => height * strip ~/ strips;

  void _keep(ui.Image strip) {
    _isCopying = false;
    if (_isDisposed) {
      strip.dispose();
    } else {
      _pixels.add(strip);
    }
  }

  void _fail() {
    _isCopying = false;
    _hasFailed = true;
  }

  /// An image of the rows of pixels from [top] to [bottom].
  Future<ui.Image> _copy({required int top, required int bottom}) async {
    final rows = bottom - top;
    final size = Size(width.toDouble(), rows.toDouble());
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      _snapshot,
      Offset(0, top.toDouble()) & size,
      Offset.zero & size,
      _copyPaint,
    );
    final picture = recorder.endRecording();
    final strip = picture.toImageSync(width, rows);
    picture.dispose();
    final ByteData? bytes;
    try {
      bytes = await strip.toByteData();
    } finally {
      strip.dispose();
    }
    if (bytes == null) throw StateError('The trail could not be read.');
    final decoded = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      width,
      rows,
      ui.PixelFormat.rgba8888,
      decoded.complete,
    );
    return decoded.future;
  }
}
