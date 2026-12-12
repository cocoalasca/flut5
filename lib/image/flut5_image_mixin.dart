import 'package:flutter/widgets.dart';

import '../core/flut5_color_resolver.dart';
import '../core/flut5_console.dart';
import '../core/render/flut5_wide_gamut.dart';
import '../shape/flut5_fill.dart';
import 'flut5_image.dart';

/// Bitmap loading and drawing for the Flut5 engine.
///
/// Mirrors p5.js's image surface: [loadImage] decodes a file into a
/// [Flut5Image], [image] blits it onto the canvas, and [Flut5Image.resize]
/// reshapes the bitmap itself.
///
/// Images ignore [fill] and `stroke()` — a bitmap carries its own colors — but
/// they do respect `blendMode()`, `shadow()`, and every transform, clip and
/// container the surrounding drawing code sets up.
mixin Flut5ImageMixin on Flut5Fill {
  Color? _imageTint;
  FilterQuality _imageFilterQuality = FilterQuality.medium;

  /// Sets a multiplicative tint colour for subsequent [image] draws, matching
  /// Processing / p5.js `tint()`. Each pixel's RGBA is multiplied by the
  /// resolved colour, so `tint(255, 128)` or `tint(Color(0x80FFFFFF))` draws
  /// images at 50% opacity and `tint(Colors.red)` or `tint('#ff0000')` keeps
  /// only the red channel. Differently-tinted sprites of the same image still
  /// coalesce into a single GPU `drawRawAtlas` call.
  ///
  /// Accepts a [Color], p5-style numeric values (`0..255`), a hex / CSS
  /// `rgb()`/`rgba()` string, or a 1–4 element numeric list.
  void tint(Object input, [num? a, num? b, num? c]) {
    if (input is Color && a == null && b == null && c == null) {
      if (!identical(input, _imageTint)) _setImageTint(input);
      return;
    }
    final res = flut5ResolveColorArgs('tint', input, a, b, c);
    if (res.error != null) {
      Flut5Console.printLater('${res.error} — ignored');
      return;
    }
    if (res.warning != null) {
      Flut5Console.printLater(res.warning!);
    }
    _setImageTint(res.color ?? Color(res.argb!));
  }

  void _setImageTint(Color color) {
    Flut5WideGamut.noteColor(color);
    _imageTint = color;
  }

  /// Clears any active [tint] so subsequent [image] draws render with their
  /// original colours.
  void noTint() {
    _imageTint = null;
  }

  /// Gets or sets the sampling quality used when drawing bitmaps with [image].
  ///
  /// Defaults to [FilterQuality.medium] (smooth downscaling). Set to
  /// [FilterQuality.none] for crisp nearest-neighbour pixel art.
  FilterQuality imageFilterQuality([FilterQuality? quality]) {
    if (quality != null) _imageFilterQuality = quality;
    return _imageFilterQuality;
  }

  /// Loads an image and returns it once decoded.
  ///
  /// Accepts an asset **name** (`'logo'`, `'logo.png'`), an asset **path**
  /// (`'assets/images/logo.png'`), an `http://` / `https://` **URL**, a
  /// `Uint8List` of encoded bytes, an already-decoded `ui.Image`, or any
  /// Flutter `ImageProvider`. Names resolve against the assets declared in
  /// `pubspec.yaml` — the same convenience `textFont()` gives registered font
  /// families. See [Flut5Image.load] for the full resolution rules.
  ///
  /// `setup()` may be `async`, and the first frame does not run until it
  /// completes, so awaiting there is the p5 `preload()` equivalent:
  ///
  /// ```dart
  /// late final Flut5Image logo;
  ///
  /// @override
  /// Future<void> setup() async {
  ///   logo = await loadImage('logo.png');
  /// }
  ///
  /// @override
  /// void draw() => image(logo, 20, 20);
  /// ```
  ///
  /// Throws a [FlutterError] naming the available assets when the source
  /// cannot be read, and an [ArgumentError] for an unsupported source type.
  Future<Flut5Image> loadImage(dynamic source) => Flut5Image.load(source);

  /// Creates a blank, fully transparent image of [width] × [height] pixels to
  /// fill in yourself — p5's `createImage()`.
  ///
  /// Its [Flut5Image.pixels] are ready at once: no `loadPixels()` needed
  /// (calling it anyway is harmless). Edit them directly or with
  /// [Flut5Image.set], then [Flut5Image.updatePixels] to show the result:
  ///
  /// ```dart
  /// late final Flut5Image ramp;
  ///
  /// @override
  /// void setup() {
  ///   ramp = createImage(256, 1);
  ///   for (var x = 0; x < 256; x++) {
  ///     ramp.set(x, 0, Color.fromARGB(255, x, 0, 255 - x));
  ///   }
  ///   ramp.updatePixels();
  /// }
  ///
  /// @override
  /// void draw() => image(ramp, 0, 0, width, 40);  // red-to-blue strip
  /// ```
  ///
  /// Synchronous, so it works anywhere; create it once and edit it as often
  /// as you like. An image created every frame needs [Flut5Image.dispose]
  /// once it's no longer drawn. Throws a [RangeError] for a [width] or
  /// [height] below 1.
  Flut5Image createImage(int width, int height) =>
      Flut5Image.create(width, height);

  /// Draws [img] with its top-left corner at ([x], [y]).
  ///
  /// Position is the corner, matching `rect()` (and p5's default `CORNER`
  /// image mode). With no [width]/[height] the image draws at its own pixel
  /// size; supply them to scale it:
  ///
  /// ```dart
  /// image(logo, 20, 20);            // natural size
  /// image(logo, 20, 20, 120, 60);   // stretched into a 120×60 box
  /// ```
  ///
  /// The trailing four arguments select a sub-rectangle of the source — the
  /// sprite-sheet form, mirroring p5's
  /// `image(img, dx, dy, dWidth, dHeight, sx, sy, sWidth, sHeight)`:
  ///
  /// ```dart
  /// // Draw the 32×32 tile at column 3, row 1 of a sprite sheet, doubled.
  /// image(sheet, x, y, 64, 64, 96, 32, 32, 32);
  /// ```
  ///
  /// [sx]/[sy] default to the image's top-left and [sWidth]/[sHeight] to the
  /// rest of the image. A source rectangle that runs past the image edge is
  /// clamped (with a warning) rather than sampling garbage; a zero or
  /// negative draw size is a no-op.
  ///
  /// Scaling happens on the GPU every frame. Drawing a 4000px photo into a
  /// 300px box resamples 178× more pixels than it needs to — call
  /// [Flut5Image.resize] once at load time instead.
  void image(
    Flut5Image img,
    double x,
    double y, [
    double? width,
    double? height,
    double? sx,
    double? sy,
    double? sWidth,
    double? sHeight,
  ]) {
    if (batchPath != null) {
      // A bitmap is a texture op and cannot merge into the batch `Path`,
      // exactly like rasterized text.
      throw FlutterError('image() cannot be called inside beginBatch/endBatch');
    }
    if (img.isDisposed) {
      Flut5Console.printLater(
        'image() skipped: the image loaded from "${img.source}" was disposed.',
      );
      return;
    }

    final imageWidth = img.width.toDouble();
    final imageHeight = img.height.toDouble();
    if (imageWidth <= 0 || imageHeight <= 0) return;

    double srcL;
    double srcT;
    double srcR;
    double srcB;
    final bool isFullSource;
    if (sx == null && sy == null && sWidth == null && sHeight == null) {
      srcL = 0.0;
      srcT = 0.0;
      srcR = imageWidth;
      srcB = imageHeight;
      isFullSource = true;
    } else {
      srcL = sx ?? 0.0;
      srcT = sy ?? 0.0;
      final sw = sWidth ?? (imageWidth - srcL);
      final sh = sHeight ?? (imageHeight - srcT);
      if (sw <= 0 || sh <= 0) return;
      srcR = srcL + sw;
      srcB = srcT + sh;

      if (srcL < 0 || srcT < 0 || srcR > imageWidth || srcB > imageHeight) {
        final clampedL = srcL < 0.0 ? 0.0 : srcL;
        final clampedT = srcT < 0.0 ? 0.0 : srcT;
        final clampedR = srcR > imageWidth ? imageWidth : srcR;
        final clampedB = srcB > imageHeight ? imageHeight : srcB;
        final clampedW = clampedR - clampedL;
        final clampedH = clampedB - clampedT;
        if (clampedW <= 0 || clampedH <= 0) {
          Flut5Console.printLater(
            'image() skipped: the source rectangle '
            '($srcL, $srcT, $sw, $sh) '
            'lies entirely outside the ${img.width}×${img.height} image '
            '"${img.source}".',
          );
          return;
        }
        Flut5Console.printLater(
          'image(): the source rectangle '
          '($srcL, $srcT, $sw, $sh) '
          'runs past the ${img.width}×${img.height} image "${img.source}" and '
          'was clamped to '
          '($clampedL, $clampedT, $clampedW, $clampedH). '
          'The drawn size is unchanged, so the result is stretched — pass a '
          'source rectangle inside the image to avoid it.',
        );
        srcL = clampedL;
        srcT = clampedT;
        srcR = clampedR;
        srcB = clampedB;
      }
      isFullSource =
          srcL == 0.0 && srcT == 0.0 && srcR == imageWidth && srcB == imageHeight;
    }

    final drawWidth = width ?? (srcR - srcL);
    final drawHeight = height ?? (srcB - srcT);
    if (drawWidth <= 0 || drawHeight <= 0) return;

    renderQueue.appendImageCoords(
      img.uiImage,
      srcL,
      srcT,
      srcR,
      srcB,
      x,
      y,
      drawWidth,
      drawHeight,
      currentBlendMode,
      tint: _imageTint,
      filterQuality: _imageFilterQuality,
      transparentBorder: img.hasTransparentBorder && isFullSource,
    );
  }
}
