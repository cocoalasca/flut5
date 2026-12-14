import 'package:flutter/painting.dart';

/// What sets some blend modes apart from the others. A set of them has one bit
/// for each [BlendMode.index].
abstract final class Flut5BlendModes() {
  static int setOf(Iterable<BlendMode> modes) =>
      modes.fold(0, (bits, mode) => bits | bitOf(mode));

  static int bitOf(BlendMode mode) => 1 << mode.index;

  /// Those that can leave less than there was: opaque pixels may not be opaque
  /// any more.
  static final int clearing = setOf(const [
    BlendMode.clear,
    BlendMode.src,
    BlendMode.srcIn,
    BlendMode.dstIn,
    BlendMode.srcOut,
    BlendMode.dstOut,
    BlendMode.dstATop,
    BlendMode.xor,
    BlendMode.modulate,
  ]);

  /// Those in which even what is fully transparent changes the canvas. Only the
  /// outline of a shape tells them where to stop.
  static final int boundless = setOf(const [
    BlendMode.clear,
    BlendMode.src,
    BlendMode.srcIn,
    BlendMode.dstIn,
    BlendMode.srcOut,
    BlendMode.dstATop,
    BlendMode.modulate,
  ]);
}
