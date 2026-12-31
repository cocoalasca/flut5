import 'dart:typed_data';
import 'dart:ui' as ui;

import 'flut5_shape_mesh.dart';
import 'flut5_trail_surface_stub.dart'
    if (dart.library.js_interop) 'flut5_trail_surface_web.dart'
    as platform;

/// A picture on the GPU that frames are drawn onto, one over the other.
///
/// In a browser, a stored frame costs a trip: Flutter's renderers draw it on a
/// canvas and read its pixels back, only to send them to the GPU again with the
/// next frame. A surface keeps them there, in a WebGL texture that belongs to
/// this library. It has 16 bits per channel where the browser can do that, so a
/// trail fades out completely instead of leaving a shade behind.
abstract interface class Flut5TrailSurface() {
  /// The surface of this page, for one sketch to use until it calls [release].
  /// `null` if this platform has none, or if another sketch uses it: browsers
  /// limit how many WebGL contexts a page can have, and take away the oldest,
  /// Flutter's own.
  static Flut5TrailSurface? claim() => (debugClaim ?? platform.claimSurface)();

  /// Stands in for the platform's in tests.
  static Flut5TrailSurface? Function()? debugClaim;

  /// Whether it can be used. It can't before the browser has shown that its
  /// pictures arrive as they should, nor after the GPU has dropped them.
  bool get isReady;

  /// Whether it never will be again.
  bool get isBroken;

  /// Makes it [isBroken] for good, after an [error] in [draw] or [takePicture].
  void giveUp(Object error);

  /// The longest side a picture can have.
  int get longestSide;

  /// Makes it [width] by [height] pixels, all of them clear.
  void resize(int width, int height);
  void clear();

  /// Fills it with the picture of [width] by [height] pixels in [rgba], which
  /// are premultiplied.
  void drawPicture(Uint8List rgba, int width, int height);

  /// Keeps [image], whose premultiplied pixels are [rgba], to draw sprites
  /// from it.
  void addImage(ui.Image image, Uint8List rgba);
  void removeImage(ui.Image image);

  /// Draws a [frame] that is made for a canvas of this [size], in logical
  /// pixels. All images in it have to be there.
  void draw(Flut5ShapeMesh frame, ui.Size size);

  /// How many frames were drawn since the start.
  int get frameCount;

  /// Asks for a picture of everything drawn up to now. Returns the newest one
  /// that is there and wasn't returned yet, for the caller to dispose of, and
  /// what [frameCount] was for it. Depending on the browser's renderer that is
  /// the one just asked for, or one from before.
  ({ui.Image image, int frameCount})? takePicture();

  /// Whether [takePicture] would return the one it asks for right now.
  bool get hasPictureAtOnce;

  /// Lets the next sketch use it.
  void release();
}
