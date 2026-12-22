import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';

/// Holds images made from a browser's canvas until the thread of the
/// WebAssembly renderer is done with them.
///
/// That thread tells that it has drawn a frame just before it lets go of the
/// images in it. If the app has let go of one in the meantime, the thread has to
/// free it. It can't do that with an image made from a canvas: it fails, and the
/// image stays in the GPU's memory for good. So this has to be the last to hold
/// each of them.
class Flut5PictureKeeper({
  /// Has the renderer's thread answer when it has done what it was asked before.
  /// It waits for the GPU first, so this is for the rare case only.
  final Future<void> Function() _hearFromRenderer = _readPixel,

  /// What the images may take on the GPU before it asks instead of waiting for
  /// the timings of frames. These come every 100 ms, so a sketch at 60 frames
  /// per second has six to eight images waiting.
  final int _mostBytes = 256 << 20,
}) {
  /// The image that is on the screen, or below a trail, until there is another.
  ui.Image? _shown;

  /// Images nothing draws anymore, the first frame without them, and [_checks]
  /// at that time.
  final List<({ui.Image image, int frame, int checks})> _retired = [];

  /// How often it looks for images that no timings have come for, because the
  /// sketch draws no more frames.
  static const Duration _timeBetweenChecks = Duration(seconds: 1);
  int _checks = 0;

  int get retiredCount => _retired.length;

  static int _bytesOf(ui.Image image) => image.width * image.height * 4;
  int _bytes = 0;

  Timer? _timer;
  bool _listens = false;
  bool _isAsking = false;

  /// The first frame that can do without an image that is retired now: the one
  /// being painted, or the next.
  static int get _nextFrame {
    final scheduler = SchedulerBinding.instance;
    final frame = scheduler.platformDispatcher.frameData.frameNumber;
    final isPainting =
        scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks;
    return isPainting ? frame : frame + 1;
  }

  /// Holds [image] while it is shown. From the current frame on it takes the
  /// place of the one before.
  void show(ui.Image image) {
    final last = _shown;
    _shown = image.clone();
    if (last != null) retire(last);
  }

  /// Disposes of the image that was shown last, once that is possible.
  void clear() {
    if (_shown case final last?) retire(last);
    _shown = null;
  }

  /// Disposes of [image], which no frame draws from now on, once that is
  /// possible.
  void retire(ui.Image image) {
    _retired.add((image: image, frame: _nextFrame, checks: _checks));
    if (!_listens) {
      _listens = true;
      SchedulerBinding.instance.addTimingsCallback(_noteTimings);
    }
    _timer ??= Timer(_timeBetweenChecks, _check);
    _bytes += _bytesOf(image);
    if (_bytes > _mostBytes) _ask();
  }

  /// The thread draws one frame after the other. When it has drawn one, it is
  /// done with all of those before.
  void _noteTimings(List<ui.FrameTiming> timings) {
    final frame = timings.last.frameNumber;
    var count = 0;
    while (count < _retired.length && _retired[count].frame <= frame) {
      count++;
    }
    _dispose(count);
  }

  void _check() {
    final wasThere = _retired.first.checks < _checks++;
    _timer = Timer(_timeBetweenChecks, _check);
    if (wasThere) _ask();
  }

  /// Asks twice. By the first answer the thread has drawn the frame it was at,
  /// and has been sent the one that may have waited for that. By the second it
  /// has drawn this one too.
  Future<void> _ask() async {
    if (_isAsking) return;
    _isAsking = true;
    final last = _retired.last.image;
    try {
      await _hearFromRenderer();
      await _hearFromRenderer();
    } catch (_) {
      // It has lost the GPU, and everything that was there.
    }
    _isAsking = false;
    _dispose(_retired.indexWhere((kept) => identical(kept.image, last)) + 1);
  }

  void _dispose(int count) {
    for (final kept in _retired.take(count)) {
      _bytes -= _bytesOf(kept.image);
      kept.image.dispose();
    }
    _retired.removeRange(0, count);
    if (_retired.isNotEmpty) return;
    _timer?.cancel();
    _timer = null;
    if (!_listens) return;
    _listens = false;
    SchedulerBinding.instance.removeTimingsCallback(_noteTimings);
  }

  static ui.Image? _pixel;

  static Future<void> _readPixel() async {
    await (_pixel ??= _makePixel()).toByteData();
  }

  static ui.Image _makePixel() {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xFF000000), .src);
    final picture = recorder.endRecording();
    final pixel = picture.toImageSync(1, 1);
    picture.dispose();
    return pixel;
  }
}
