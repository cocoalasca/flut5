import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWasm, visibleForTesting;

/// Whether an image made from a picture goes on replaying that picture each
/// time the GPU needs its pixels.
///
/// Other engines turn the picture into pixels once. skwasm keeps it, with
/// everything it draws, for as long as the image lives. An image drawn into a
/// picture that becomes the next image then makes a chain, and replaying a
/// chain of about twenty overflows the 64 KB stack of skwasm's render worker:
/// it dies, and nothing is drawn from then on. So never let a chain grow.
bool get pictureImagesReplay => debugPictureImagesReplay ?? kIsWasm;

/// Stands in for [kIsWasm] in tests.
@visibleForTesting
bool? debugPictureImagesReplay;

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
    return picture.toImageSync(width, height);
  }
}
