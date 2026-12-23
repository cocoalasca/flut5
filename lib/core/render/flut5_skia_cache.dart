import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../image/flut5_image_handles.dart';
import '../../text/flut5_text_cache.dart';
import 'flut5_gpu_trail.dart';
import 'flut5_picture_images.dart';
import 'flut5_trail_chain.dart';

/// Has the browser's GPU give back what a sketch no longer draws.
///
/// In a browser, Skia keeps the textures of images nobody draws any more, for
/// others of the same size to come: up to 256 MB in every context, of which
/// CanvasKit has two. Nothing but its limit makes it let go of them. So after
/// a lot has become unused, this lowers the limit for a moment.
///
/// Skia then frees what hasn't been drawn for the longest time first. What the
/// sketch does draw would have to be sent to the GPU again, so the limit stays
/// above that: see [bytesToKeep].
///
/// With skwasm, an image made from a picture replays that when its pixels are
/// gone, and those of the images in it. A long chain of them overflows the
/// renderer's stack, which ends the app. So it leaves everything as it is while
/// there may be one, see [_isSafe].
///
/// Native apps get the memory of an image back with the image.
abstract final class Flut5SkiaCache() {
  /// What Skia sets itself. It can't be asked for the limit.
  static const int _usualLimit = 256 << 20;

  /// The least that has to be unused.
  static const int _worthIt = 16 << 20;

  /// Room for what isn't counted, like layers and the corners of shapes.
  ///
  /// More where images replay their pictures, to be on the safe side.
  static int get _room => (pictureImagesReplay ? 32 : 16) << 20;

  /// How long it watches what is drawn before it lowers the limit, and how many
  /// frames there are from one time to the next at least.
  static const int _framesToWatch = 60;
  static const int _framesBetween = 600;

  /// The same after it wasn't safe to do.
  static const int _framesToRetry = 60;

  static bool get _isNeeded => debugIsNeeded ?? kIsWeb;

  /// Stands in for [kIsWeb] in tests.
  @visibleForTesting
  static bool? debugIsNeeded;

  static int _unused = 0;

  /// Frames since it last had a reason to lower the limit, until there have
  /// been [_framesBetween].
  static int _frames = 0;
  static bool _isCounting = false;

  /// Whether it [_isSafe] and has been since it started to watch. A trail draws
  /// the last image of its chain for some frames after that has ended.
  static bool _wasSafe = true;

  /// Tells that images of so many [bytes] on the GPU aren't drawn any more.
  static void noteUnused(int bytes) {
    if (!_isNeeded) return;
    _unused += bytes;
    if (_isCounting || _unused < _worthIt) return;
    _isCounting = _wasSafe = true;
    Flut5ImageHandles.startWatching();
    SchedulerBinding.instance.addPostFrameCallback(_countFrame);
  }

  static void _countFrame(Duration _) {
    _frames++;
    if (!_isSafe) _wasSafe = false;
    if (_frames == _framesToWatch) {
      final drawnImageBytes = Flut5ImageHandles.stopWatching();
      if (_wasSafe) {
        _lowerLimit(bytesToKeep(drawnImageBytes));
      } else {
        _frames = _framesBetween - _framesToRetry;
      }
    }
    if (_frames < _framesBetween) {
      SchedulerBinding.instance.addPostFrameCallback(_countFrame);
      return;
    }
    _frames = 0;
    _isCounting = false;
    // There may have been more in the meantime.
    noteUnused(0);
  }

  /// Whether every image could be made again.
  static bool get _isSafe =>
      !pictureImagesReplay ||
      !Flut5TrailChain.isAnyGoing && !Flut5PictureImages.mayHaveLongChains;

  /// What may be drawn again soon, when images of [drawnImageBytes] have been
  /// drawn lately.
  @visibleForTesting
  static int bytesToKeep(int drawnImageBytes) =>
      _room +
      drawnImageBytes +
      // The pages of letters are drawn by the trail then, in its own context.
      Flut5TextCache.instance.gpuBytesInUse(
        withPages: !Flut5GpuTrail.isAnyRunning,
      ) +
      // Those the app draws besides the sketch.
      PaintingBinding.instance.imageCache.currentSizeBytes;

  static void _lowerLimit(int bytes) {
    _unused = 0;
    if (bytes >= _usualLimit) return;
    for (final limit in [bytes, _usualLimit]) {
      unawaited(
        SystemChannels.skia.invokeMethod<void>(
          'Skia.setResourceCacheMaxBytes',
          limit,
        ),
      );
    }
  }
}
