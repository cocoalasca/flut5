import 'package:flutter/widgets.dart';

import 'flut5_color_resolver.dart';
import 'render/flut5_dither.dart';
import 'render/flut5_render_queue.dart';

/// Dithering scopes: everything drawn between [beginDithering] and
/// [endDithering] is shown in a few colours, with patterns of pixels for the
/// tones in between.
mixin Flut5Dithering {
  /// The render queue, provided by [Flut5Engine].
  Flut5RenderQueue get renderQueue;

  /// Canvas size in logical pixels, provided by [Flut5Engine].
  double get width;
  double get height;

  /// The explicit-batch path, provided by [Flut5Engine].
  Path? get batchPath;

  /// The colour that stands for the fill, provided by [Flut5Fill].
  Color get ditherInk;

  /// Starts dithering: everything drawn until the matching [endDithering] is
  /// shown in large pixels of a few colours. Tones in between become a pattern
  /// of two of them that repeats every 4×4 pixels, as on a Game Boy.
  ///
  /// Without any settings the scope has four shades of the fill colour. What is
  /// drawn in that colour stays solid; darker and lighter things, whatever
  /// their hue, take the shades on both sides of it. So patterns show up in
  /// gradients, images, shadows, blurs and see-through shapes, and a plain
  /// opaque shape in the fill colour has none. The fill that counts is the one
  /// the first shape in the scope is drawn with, set before the scope or inside
  /// of it. Of a gradient it is the most vivid colour, and with `noFill()` the
  /// green of a Game Boy.
  ///
  /// - [resolution] is how large the pixels of the pattern are, in logical
  ///   pixels, like the block size of `beginPixelate()`: `2` is fine, `8` is
  ///   coarse. They line up with the canvas origin whatever transform is active.
  ///   A size below `1` draws the scope as it is and costs no more than
  ///   [push]/[pop].
  /// - [levels] is how many colours there are: shades of the fill, from 2 to 16,
  ///   or colours of the [palette], of which it takes that many, evenly spread
  ///   from the first to the last. By default 4 shades or the whole palette.
  /// - [threshold] is how much of the lighter colour a tone needs for half of
  ///   its pixels to take it, from `0` to `1`. A higher one gives a darker
  ///   picture and sparser see-through shapes, a lower one the opposite. Colours
  ///   that need no pattern stay as they are.
  /// - [palette] replaces the shades: every tone is mixed from the two colours
  ///   that come closest to it by eye. In a palette of a single hue, like the
  ///   greens of a Game Boy, lightness alone decides. Takes the same colours as
  ///   `beginPixelate()`, in any order.
  ///
  /// With only two levels the other shade is darker than a light fill and lighter
  /// than a dark one, and nothing on the far side can be told from the fill.
  ///
  /// Every pixel comes out solid or empty, unless it takes a see-through colour
  /// of the palette. Where nothing is behind them, shapes that are half
  /// see-through cover every other pixel, and the edges of round ones are a
  /// little rough. The scope is dithered as one picture, so shapes inside it
  /// still batch, and larger pixels cost less.
  ///
  /// Like [push]/[pop], the scope keeps its transforms to itself. Scopes nest,
  /// also with `beginPixelate()` and `beginBlur()`, but cannot cross. A scope
  /// left open is closed at the end of `draw()`, with a warning.
  ///
  /// ```dart
  /// fill('#9BBC0F');
  /// beginDithering();
  /// image(photo, 0, 0); // four shades of green
  /// endDithering();
  ///
  /// // Small pixels in black and white, on the dark side.
  /// beginDithering(resolution: 2, threshold: 0.7, palette: [0, 255]);
  /// background(LinearGradient(colors: [Colors.black, Colors.white]));
  /// endDithering();
  /// ```
  void beginDithering({
    double resolution = 4,
    int? levels,
    double threshold = 0.5,
    List<Object>? palette,
  }) {
    if (batchPath != null) {
      throw FlutterError(
        'beginDithering() cannot be called inside beginBatch/endBatch',
      );
    }
    renderQueue.beginDithering(
      resolution,
      width,
      height,
      Flut5Dither(
        levels: levels,
        threshold: threshold,
        palette: flut5ResolvePalette('beginDithering', palette),
        ink: ditherInk,
      ),
    );
  }

  /// Ends the innermost [beginDithering] scope.
  void endDithering() {
    if (batchPath != null) {
      throw FlutterError(
        'endDithering() cannot be called inside beginBatch/endBatch',
      );
    }
    renderQueue.endDithering();
  }
}
