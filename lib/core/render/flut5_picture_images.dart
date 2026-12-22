import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show kIsWasm, kIsWeb, visibleForTesting;

/// Whether an image made from a picture goes on replaying that picture each
/// time the GPU needs its pixels.
///
/// Other engines turn the picture into pixels once. skwasm keeps it, with
/// everything it draws, for as long as the image lives. An image drawn into a
/// picture that becomes the next image then makes a chain, and replaying a
/// chain of twelve to twenty overflows the 64 KB stack of skwasm's render worker:
/// it dies, and nothing is drawn from then on. So never let a chain grow.
bool get pictureImagesReplay => debugPictureImagesReplay ?? kIsWasm;

/// Stands in for [kIsWasm] in tests.
@visibleForTesting
bool? debugPictureImagesReplay;

/// Whether an image of another size than the last one takes longer to make.
///
/// CanvasKit draws every image on one hidden canvas. For another size it
/// resizes that canvas and sets up its drawing surface again, which takes 0.4
/// to 0.8 ms: as long as making a small image does.
bool get pictureImagesResize => debugPictureImagesResize ?? kIsWeb && !kIsWasm;

/// Stands in for [kIsWeb] and [kIsWasm] in tests.
@visibleForTesting
bool? debugPictureImagesResize;

/// Makes images from pictures, and counts what they hold on to while
/// [pictureImagesReplay].
abstract final class Flut5PictureImages() {
  /// Bytes of all images made so far, with their pictures. How much this has
  /// grown tells how much the frames drawn in the meantime hold on to at most.
  static int get bytesMade => _bytesMade;
  static int _bytesMade = 0;

  /// An image of [width] × [height] pixels of what [picture] draws.
  static ui.Image make(ui.Picture picture, int width, int height) {
    if (pictureImagesReplay) {
      _bytesMade += picture.approximateBytesUsed + width * height * 4;
    }
    return noteMade(picture.toImageSync(width, height));
  }

  /// Remembers that [image] was made from a picture, and returns it.
  static ui.Image noteMade(ui.Image image) {
    if (kIsWeb) _made[image] = true;
    return image;
  }

  static final Expando<bool> _made = Expando();

  /// Whether [image] is one of these. In a browser, the pixels of others may
  /// not be premultiplied when they are read: it has decoded those itself.
  static bool isMade(ui.Image image) => _made[image] ?? false;

  /// Images up to this many pixels take about as long to make as tiny ones.
  static const int _smallImage = 1 << 14;
  static const int _sizeStep = 32;

  static int _roomyWidth = 0;
  static int _roomyHeight = 0;

  /// The size to [make] an image in that needs [width] × [height] pixels and
  /// is gone by the end of the frame.
  ///
  /// The same as asked for, except while [pictureImagesResize]: then the size
  /// of the last one that came from here if this one fits, so that images made
  /// one after the other rarely change size. What isn't needed stays empty.
  static (int width, int height) roomySize(int width, int height) {
    if (!pictureImagesResize) return (width, height);
    final most = math.max(_smallImage, width * height * 4);
    if (width <= _roomyWidth &&
        height <= _roomyHeight &&
        _roomyWidth * _roomyHeight <= most) {
      return (_roomyWidth, _roomyHeight);
    }
    var roomyWidth = _stepUp(width), roomyHeight = _stepUp(height);
    // Make room for the last one too if both fit into a small image.
    final bothWidth = math.max(roomyWidth, _roomyWidth);
    final bothHeight = math.max(roomyHeight, _roomyHeight);
    if (bothWidth * bothHeight <= _smallImage) {
      roomyWidth = bothWidth;
      roomyHeight = bothHeight;
    }
    _roomyWidth = roomyWidth;
    _roomyHeight = roomyHeight;
    return (roomyWidth, roomyHeight);
  }

  static int _stepUp(int size) =>
      (size + _sizeStep - 1) ~/ _sizeStep * _sizeStep;
}
