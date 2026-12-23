import 'dart:math' as math;
import 'dart:ui' as ui;

import 'flut5_picture_images.dart';
import 'flut5_skia_cache.dart';
import 'flut5_snapshot_size.dart';
import 'flut5_trail_copy.dart';
import 'flut5_trail_fence.dart';

/// Looks after the snapshots of a trail where they go on replaying what they
/// were made from (see [pictureImagesReplay]).
///
/// Each of them draws the one before, so they form a chain. The GPU has to
/// draw it link by link, so the sketch may have to [wait]. And the chain holds
/// on to everything the sketch has drawn, so from time to time it starts over
/// from a copy in plain pixels.
class Flut5TrailChain({
  required final void Function() _onCaughtUp,

  /// The time in milliseconds, for tests.
  final double Function()? _clock,
}) {
  /// Links after which the chain starts over. Letting go of about a thousand
  /// at once overflows the stack.
  static const int _mostLinks = 256;

  /// Bytes after which it starts over, of the frames and the images they draw.
  static const int _mostBytes = 96 << 20;

  /// Frames a copy may take. One that takes longer has got stuck.
  static const int _mostFramesPerCopy = 60;

  /// Pixels per strip of a copy, at least. Each strip keeps the app busy for a
  /// few milliseconds.
  static const int _pixelsPerStrip = 256 * 1024;

  /// Milliseconds the GPU may take to draw the frames again that came while
  /// the trail was copied.
  static const double _catchUpBudget = 30;

  late final Flut5TrailFence _fence = Flut5TrailFence(
    _onCaughtUp,
    clock: _clock,
  );
  Flut5TrailCopy? _copy;
  int _links = 0;
  int _bytesPerLink = 0;

  /// The chains of all sketches that have links.
  static final Set<Flut5TrailChain> _going = Set.identity();

  /// Whether there is one. Its last image can only be drawn while the GPU still
  /// has its pixels: there are too many links to replay at once.
  static bool get isAnyGoing => _going.isNotEmpty;

  /// What the chain holds on to, and how much of it a copy replaces.
  int _bytes = 0;
  int _copiedBytes = 0;

  /// [Flut5PictureImages.bytesMade] when the last snapshot was added.
  int _imageBytesMade = Flut5PictureImages.bytesMade;

  /// How long the next frame has to wait, or the one [afterNext], unless the
  /// GPU catches up before.
  Duration wait({required bool afterNext}) => _fence.wait(afterNext: afterNext);

  /// Whether the GPU is so far behind that it can't take another snapshot.
  bool get isFull => _fence.isFull;

  /// Starts over: the next snapshot draws none of those before it.
  void restart() {
    _dropCopy();
    _going.remove(this);
    _dropLinks();
    _bytes = 0;
    _imageBytesMade = Flut5PictureImages.bytesMade;
  }

  /// Ends the chain, with the trail.
  void end() {
    restart();
    _fence.reset();
  }

  /// Draws the trail from its copy, as the bottom of a new snapshot of
  /// [target]'s size. Returns whether there was one; the chain starts over
  /// with it.
  bool drawCopy(ui.Canvas canvas, Flut5SnapshotSize target) {
    final copy = _copy;
    if (copy == null || !copy.isReady) return false;
    final fits = copy.width == target.width && copy.height == target.height;
    if (fits) {
      copy.drawOn(canvas, scaleX: target.scaleX, scaleY: target.scaleY);
      _dropLinks();
      _bytes -= _copiedBytes;
    }
    _dropCopy();
    return fits;
  }

  /// Adds [snapshot], which draws [frames] over the one before. Returns
  /// whether it keeps the frames, to dispose of them later.
  bool add(ui.Image snapshot, List<ui.Picture> frames) {
    _links++;
    _bytesPerLink = snapshot.width * snapshot.height * 4;
    _going.add(this);
    for (final frame in frames) {
      _bytes += frame.approximateBytesUsed;
    }
    _bytes += Flut5PictureImages.bytesMade - _imageBytesMade;
    _imageBytesMade = Flut5PictureImages.bytesMade;
    _fence.add(snapshot);
    final copy = _copy;
    if (copy == null) {
      if (_links >= _mostLinks || _bytes >= _mostBytes) _startCopy(snapshot);
      return false;
    }
    if (copy.hasFailed || copy.laterFrameCount >= _mostFramesPerCopy) {
      _dropCopy();
      return false;
    }
    copy
      ..addLaterFrames(frames)
      ..advance();
    return true;
  }

  void dispose() {
    _dropCopy();
    _going.remove(this);
    _dropLinks();
  }

  /// The GPU still has the pixels of each link, though only those of the last
  /// one were drawn.
  void _dropLinks() {
    Flut5SkiaCache.noteUnused(_links * _bytesPerLink);
    _links = 0;
  }

  void _startCopy(ui.Image snapshot) {
    _copiedBytes = _bytes;
    _copy = Flut5TrailCopy(
      snapshot,
      strips: _stripsFor(snapshot.width * snapshot.height),
    )..advance();
  }

  void _dropCopy() {
    _copy?.dispose();
    _copy = null;
  }

  /// Many strips are easy on the app, few on the GPU: each takes a frame, and
  /// those frames are drawn again.
  int _stripsFor(int pixels) {
    final most = math.max(1, pixels ~/ _pixelsPerStrip);
    final frameMs = _fence.frameMs;
    // Some browsers only count whole milliseconds, so it can be 0.
    if (frameMs == null || frameMs <= _catchUpBudget / most) return most;
    return (_catchUpBudget / frameMs).floor().clamp(1, most);
  }
}
