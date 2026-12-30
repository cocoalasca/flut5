import 'dart:math' as math;
import 'dart:ui';

import 'flut5_shaders.dart';

/// The images that the sprites of a mesh are from.
class Flut5MeshImages() {
  /// How many the shader has room for.
  static const int most = 12;

  final List<Image?> _images = List.filled(most, null);
  Image imageAt(int place) => _images[place]!;
  FilterQuality qualityAt(int place) => _qualities[place];
  final List<FilterQuality> _qualities = List.filled(most, FilterQuality.none);
  int count = 0;

  /// Where [image], drawn with [quality], is among them. The next free place
  /// if it is new, and [most] if there is none.
  int placeOf(Image image, FilterQuality quality) {
    for (var i = 0; i < count; i++) {
      if (identical(_images[i], image) && _qualities[i] == quality) return i;
    }
    if (count == most) return most;
    _images[count] = image;
    _qualities[count] = quality;
    return count++;
  }

  /// Forgets all but the first [count].
  void cutTo(int count) {
    for (var i = count; i < this.count; i++) {
      _images[i] = null;
    }
    this.count = count;
  }

  void take(Flut5MeshImages other) {
    _images.setAll(0, other._images);
    _qualities.setAll(0, other._qualities);
    count = other.count;
  }

  bool isSameAs(Flut5MeshImages other) =>
      count == other.count && startsWith(other);

  /// Whether the first ones are those of [other], in the same places.
  bool startsWith(Flut5MeshImages other) {
    if (count < other.count) return false;
    for (var i = 0; i < other.count; i++) {
      if (!identical(_images[i], other._images[i]) ||
          _qualities[i] != other._qualities[i]) {
        return false;
      }
    }
    return true;
  }
}

/// The paints that draw the meshes of one sketch.
///
/// CanvasKit reads a shader's numbers when a picture is drawn, not when it is
/// recorded, and a trail keeps pictures for some frames. So a paint never
/// changes, and it stays for a while after its last use. The frames are the
/// sketch's own: one that is paused goes on being shown as it was last drawn,
/// however many frames another sketch draws in the meantime.
class Flut5MeshPaints() {
  static const int _framesToKeep = 240;

  /// How many paints can be made at once, and in every frame from then on. A
  /// sketch that uses new images all the time is better off without meshes.
  static const int _mostAtOnce = 64;
  static const int _morePerFrame = 1;
  int _allowance = _mostAtOnce;

  /// How much of images that are no longer drawn the paints may hold on to.
  static const int _mostIdleBytes = 64 << 20;

  final List<_SpritePaint> _kept = [];
  int _frame = 0;
  int _idleBytes = 0;

  int get count => _kept.length;

  /// The paint for meshes of shapes only. Its shader has no numbers to set, so
  /// one does for all.
  static final Paint ofShapes = Paint()
    ..shader = Flut5Shaders.shapes!.fragmentShader()
    ..isAntiAlias = false;

  /// The same for shapes that only add light.
  static final Paint ofLight = Paint()
    ..shader = Flut5Shaders.shapesOfLight!.fragmentShader()
    ..blendMode = BlendMode.plus
    ..isAntiAlias = false;

  /// The paint for a mesh with sprites from [images].
  Paint of(Flut5MeshImages images) {
    if (images.count == 0) return ofShapes;
    for (final kept in _kept) {
      if (kept.images.isSameAs(images)) {
        return (kept..lastFrame = _frame).paint;
      }
    }
    final made = _SpritePaint(images)..lastFrame = _frame;
    _kept.add(made);
    _allowance--;
    return made.paint;
  }

  /// Whether the paint for [images] is there.
  bool has(Flut5MeshImages images) =>
      images.count == 0 || _kept.any((kept) => kept.images.isSameAs(images));

  /// Whether [count] more can be made.
  bool canMake(int count) =>
      count <= _allowance && (count == 0 || _idleBytes <= _mostIdleBytes);

  void noteFrameEnded() {
    _frame++;
    _allowance = math.min(_allowance + _morePerFrame, _mostAtOnce);
    if (_kept.isEmpty) return;
    _idleBytes = 0;
    _kept.removeWhere((kept) {
      final idleFrames = _frame - kept.lastFrame;
      if (idleFrames > _framesToKeep) {
        kept.dispose();
        return true;
      }
      if (idleFrames > 1) _idleBytes += kept.bytes;
      return false;
    });
  }
}

class _SpritePaint(Flut5MeshImages of) {
  this {
    images.take(of);
    for (var i = 0; i < Flut5MeshImages.most; i++) {
      final image = images._images[i] ?? _clearPixel;
      bytes += image.width * image.height * 4;
      _shader
        ..setFloat(2 * i, image.width.toDouble())
        ..setFloat(2 * i + 1, image.height.toDouble())
        ..setImageSampler(i, image, filterQuality: images._qualities[i]);
    }
  }

  final Flut5MeshImages images = Flut5MeshImages();
  final FragmentShader _shader = Flut5Shaders.sprites!.fragmentShader();
  int bytes = 0;
  int lastFrame = 0;

  late final Paint paint = Paint()
    ..shader = _shader
    ..isAntiAlias = false;

  /// Stands in for the images a mesh doesn't have.
  static final Image _clearPixel = _makeClearPixel();

  static Image _makeClearPixel() {
    final recorder = PictureRecorder();
    Canvas(recorder);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(1, 1);
    picture.dispose();
    return image;
  }

  void dispose() => _shader.dispose();
}
